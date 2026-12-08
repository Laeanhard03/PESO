// Job seeker concerns ("Help & Concerns" in Settings) and the admin's
// Job Concerns page. A job seeker sees only their own concerns; the admin
// reads all of them, replies and marks them resolved.
import { ObjectId } from 'mongodb';

const COLLECTION = 'concerns';
export const CONCERN_TOPICS = Object.freeze({
  job_match: 'No job match / job suggestions',
  application: 'My job application',
  peso_submission: 'Sending my application to PESO',
  residency: 'Residency verification',
  account: 'My account',
  other: 'Other',
});
const MESSAGE_MIN = 10;
const MESSAGE_MAX = 2000;
const REPLY_MAX = 2000;
// Stops one account from flooding the admin.
const DAILY_LIMIT = 5;

function clean(value, max) {
  return String(value ?? '').replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]+/g, ' ')
    .trim().slice(0, max);
}

function iso(value) {
  return value instanceof Date ? value.toISOString() : (value || null);
}

export function concernApplicantName(profile = {}, user = {}) {
  const parts = [profile.firstName, profile.lastName].map((part) => clean(part, 80)).filter(Boolean);
  return clean(parts.join(' ') || profile.displayName || user.name || 'Job seeker', 120);
}

export function validateConcernInput(body = {}) {
  const topic = String(body.topic || '');
  if (!Object.hasOwn(CONCERN_TOPICS, topic)) {
    return { error: 'invalid_concern_topic', message: 'Choose what your concern is about.' };
  }
  const message = clean(body.message, MESSAGE_MAX + 1);
  if (message.length < MESSAGE_MIN) {
    return { error: 'concern_message_too_short', message: 'Please describe your concern in at least 10 characters.' };
  }
  if (message.length > MESSAGE_MAX) {
    return { error: 'concern_message_too_long', message: 'Please keep your concern under 2,000 characters.' };
  }
  return { topic, message, jobTitle: clean(body.jobTitle, 160) };
}

/** What a job seeker sees (no admin ids, no other people's data). */
export function publicConcern(row = {}) {
  return {
    id: String(row._id ?? ''),
    topic: String(row.topic || 'other'),
    topicLabel: CONCERN_TOPICS[row.topic] || CONCERN_TOPICS.other,
    jobTitle: String(row.jobTitle || ''),
    message: String(row.message || ''),
    status: row.status === 'resolved' ? 'resolved' : 'open',
    reply: String(row.reply || ''),
    repliedAt: iso(row.repliedAt),
    resolvedAt: iso(row.resolvedAt),
    createdAt: iso(row.createdAt),
  };
}

/** What the admin sees: the concern plus who sent it. */
export function adminConcern(row = {}) {
  return {
    ...publicConcern(row),
    uid: String(row.uid || ''),
    applicantName: String(row.applicantName || 'Job seeker'),
    email: String(row.email || ''),
    barangay: String(row.barangay || ''),
  };
}

export function installConcernRoutes({
  app, requireAuth, requireAdmin, requireMongo, db, usersCollection, notifier,
}) {
  const collection = () => db().collection(COLLECTION);
  let indexed = null;
  const ensureIndexes = () => {
    indexed ??= Promise.all([
      collection().createIndex({ uid: 1, createdAt: -1 }),
      collection().createIndex({ status: 1, createdAt: -1 }),
    ]).catch((error) => { indexed = null; throw error; });
    return indexed;
  };

  app.post('/api/concerns', requireAuth, requireMongo, async (req, res, next) => {
    try {
      const input = validateConcernInput(req.body || {});
      if (input.error) return res.status(400).json({ ok: false, ...input });
      await ensureIndexes();
      const since = new Date(Date.now() - 24 * 60 * 60 * 1000);
      const recent = await collection().countDocuments({ uid: req.user.uid, createdAt: { $gte: since } });
      if (recent >= DAILY_LIMIT) {
        return res.status(429).json({ ok: false, error: 'concern_limit_reached',
          message: 'You have sent 5 concerns today. Please wait for PESO to reply.' });
      }
      const profile = await usersCollection().findOne({ uid: req.user.uid }) || {};
      const now = new Date();
      const row = {
        uid: req.user.uid,
        applicantName: concernApplicantName(profile, req.user),
        email: clean(profile.email || req.user.email, 200),
        barangay: clean(profile.barangay, 120),
        topic: input.topic, jobTitle: input.jobTitle, message: input.message,
        status: 'open', reply: '', createdAt: now, updatedAt: now,
      };
      const result = await collection().insertOne(row);
      row._id = result.insertedId;
      await notifier?.notify({
        kind: 'concern', key: 'concern:' + String(result.insertedId),
        title: 'New concern', uid: req.user.uid,
        message: row.applicantName + ' — ' + (CONCERN_TOPICS[row.topic] || 'Concern'),
      });
      return res.status(201).json({ ok: true, concern: publicConcern(row) });
    } catch (error) { return next(error); }
  });

  app.get('/api/concerns', requireAuth, requireMongo, async (req, res, next) => {
    try {
      const rows = await collection().find({ uid: req.user.uid })
        .sort({ createdAt: -1, _id: -1 }).limit(50).toArray();
      res.set('Cache-Control', 'no-store');
      return res.json({ ok: true, concerns: rows.map(publicConcern) });
    } catch (error) { return next(error); }
  });

  app.get('/api/admin/concerns', requireAuth, requireAdmin, requireMongo, async (req, res, next) => {
    try {
      const status = String(req.query.status || 'all');
      const filter = status === 'open' || status === 'resolved' ? { status } : {};
      const [rows, open, resolved] = await Promise.all([
        collection().find(filter).sort({ createdAt: -1, _id: -1 }).limit(200).toArray(),
        collection().countDocuments({ status: 'open' }),
        collection().countDocuments({ status: 'resolved' }),
      ]);
      res.set('Cache-Control', 'no-store');
      return res.json({ ok: true, concerns: rows.map(adminConcern), counts: { open, resolved } });
    } catch (error) { return next(error); }
  });

  // Body: { reply?: string, resolved?: boolean }
  app.patch('/api/admin/concerns/:id', requireAuth, requireAdmin, requireMongo, async (req, res, next) => {
    try {
      const id = String(req.params.id || '');
      if (!ObjectId.isValid(id)) return res.status(404).json({ ok: false, error: 'concern_not_found' });
      const body = req.body || {};
      const changes = { updatedAt: new Date() };
      if (body.reply !== undefined) {
        const reply = clean(body.reply, REPLY_MAX + 1);
        if (!reply || reply.length > REPLY_MAX) {
          return res.status(400).json({ ok: false, error: 'invalid_concern_reply',
            message: 'Write a reply of up to 2,000 characters.' });
        }
        Object.assign(changes, { reply, repliedAt: new Date(), repliedBy: req.user.uid });
      }
      if (body.resolved !== undefined) {
        if (typeof body.resolved !== 'boolean') {
          return res.status(400).json({ ok: false, error: 'invalid_concern_status' });
        }
        changes.status = body.resolved ? 'resolved' : 'open';
        changes.resolvedAt = body.resolved ? new Date() : null;
      }
      if (Object.keys(changes).length === 1) {
        return res.status(400).json({ ok: false, error: 'nothing_to_update' });
      }
      const row = await collection().findOneAndUpdate(
        { _id: new ObjectId(id) }, { $set: changes }, { returnDocument: 'after' });
      const updated = row?.value !== undefined && row?.ok !== undefined ? row.value : row;
      if (!updated) return res.status(404).json({ ok: false, error: 'concern_not_found' });
      return res.json({ ok: true, concern: adminConcern(updated) });
    } catch (error) { return next(error); }
  });

  return { collection };
}
