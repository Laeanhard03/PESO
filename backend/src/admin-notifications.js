// Admin notifications (bell): a new job seeker registered, or an applicant
// applied for a job / sent their application to PESO. Admin-only.
//
// - One record per event, keyed (for example "registration:<uid>"), so a
//   repeated sign-in or a retried request never adds a duplicate.
// - Read state is per admin (readBy), so one admin reading does not hide it
//   from another.
// - Only what the admin needs to find the record: name, job title, ids.
import { ObjectId } from 'mongodb';

const COLLECTION = 'adminNotifications';
const KINDS = new Set(['registration', 'application', 'peso_submission', 'concern']);
const MAX_LIMIT = 100;

function clean(value, max) {
  return String(value ?? '').replace(/[\u0000-\u001f\u007f]+/g, ' ').trim().slice(0, max);
}

export function createAdminNotifier({ db, log = () => {} }) {
  const collection = () => db().collection(COLLECTION);
  let indexed = null;
  function ensureIndexes() {
    indexed ??= Promise.all([
      collection().createIndex({ key: 1 }, { unique: true }),
      collection().createIndex({ createdAt: -1 }),
    ]).catch((error) => { indexed = null; throw error; });
    return indexed;
  }

  /** Never throws: a notification must not break registration or applying. */
  async function notify({ kind, key, title, message, uid = '', applicationId = '', jobId = '' }) {
    if (!KINDS.has(kind) || !key) return false;
    try {
      await ensureIndexes();
      const result = await collection().updateOne({ key: clean(key, 200) }, {
        $setOnInsert: {
          key: clean(key, 200), kind, title: clean(title, 160), message: clean(message, 300),
          uid: clean(uid, 128), applicationId: clean(applicationId, 64), jobId: clean(jobId, 64),
          createdAt: new Date(), readBy: [],
        },
      }, { upsert: true });
      return Boolean(result.upsertedCount);
    } catch (error) {
      if (error?.code === 11000) return false; // same event, already recorded
      log('[Admin notifications] could not record', error);
      return false;
    }
  }

  return { notify, collection, ensureIndexes };
}

export function publicAdminNotification(row, adminUid) {
  const created = row?.createdAt instanceof Date ? row.createdAt.toISOString() : (row?.createdAt || null);
  return {
    id: String(row?._id || ''),
    kind: String(row?.kind || ''),
    title: String(row?.title || ''),
    message: String(row?.message || ''),
    uid: String(row?.uid || ''),
    applicationId: String(row?.applicationId || ''),
    jobId: String(row?.jobId || ''),
    createdAt: created,
    read: Array.isArray(row?.readBy) && row.readBy.includes(adminUid),
  };
}

export function installAdminNotificationRoutes({ app, requireAuth, requireAdmin, requireMongo, notifier }) {
  app.get('/api/admin/notifications', requireAuth, requireAdmin, requireMongo, async (req, res, next) => {
    try {
      const requested = Number.parseInt(String(req.query.limit || '50'), 10);
      const limit = Number.isFinite(requested) ? Math.max(1, Math.min(MAX_LIMIT, requested)) : 50;
      const filter = req.query.unread === '1' ? { readBy: { $ne: req.user.uid } } : {};
      const [rows, unreadCount] = await Promise.all([
        notifier.collection().find(filter).sort({ createdAt: -1, _id: -1 }).limit(limit).toArray(),
        notifier.collection().countDocuments({ readBy: { $ne: req.user.uid } }),
      ]);
      res.set('Cache-Control', 'no-store');
      return res.json({ ok: true, unreadCount,
        notifications: rows.map((row) => publicAdminNotification(row, req.user.uid)) });
    } catch (error) { return next(error); }
  });

  // Body: { ids: [..] } to mark some, or { all: true } to mark everything read.
  app.post('/api/admin/notifications/read', requireAuth, requireAdmin, requireMongo, async (req, res, next) => {
    try {
      const all = req.body?.all === true;
      const ids = Array.isArray(req.body?.ids)
        ? req.body.ids.slice(0, MAX_LIMIT).map(String).filter((id) => ObjectId.isValid(id))
        : [];
      if (!all && !ids.length) {
        return res.status(400).json({ ok: false, error: 'notification_ids_required' });
      }
      const filter = all ? {} : { _id: { $in: ids.map((id) => new ObjectId(id)) } };
      await notifier.collection().updateMany(filter, { $addToSet: { readBy: req.user.uid } });
      const unreadCount = await notifier.collection().countDocuments({ readBy: { $ne: req.user.uid } });
      return res.json({ ok: true, unreadCount });
    } catch (error) { return next(error); }
  });

  // Delete notifications so the list does not pile up.
  // Body: { ids: [..] } for some, or { allRead: true } for every one this
  // admin has already read. Deleting removes it for every admin.
  app.post('/api/admin/notifications/delete', requireAuth, requireAdmin, requireMongo, async (req, res, next) => {
    try {
      const allRead = req.body?.allRead === true;
      const ids = Array.isArray(req.body?.ids)
        ? req.body.ids.slice(0, MAX_LIMIT).map(String).filter((id) => ObjectId.isValid(id))
        : [];
      if (!allRead && !ids.length) {
        return res.status(400).json({ ok: false, error: 'notification_ids_required' });
      }
      const filter = allRead
        ? { readBy: req.user.uid }
        : { _id: { $in: ids.map((id) => new ObjectId(id)) } };
      const result = await notifier.collection().deleteMany(filter);
      const unreadCount = await notifier.collection().countDocuments({ readBy: { $ne: req.user.uid } });
      return res.json({ ok: true, deleted: result.deletedCount || 0, unreadCount });
    } catch (error) { return next(error); }
  });
}
