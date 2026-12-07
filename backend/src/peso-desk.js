/**
 * The PESO Walk-in & LRA Desk details shown to job seekers (Job Feed and
 * Settings). IT Admin edits them; job seekers only read them. No personal
 * data is stored here.
 */
const COLLECTION = 'landingSiteContent';
const KEY = 'pesoDesk';
const MODES = ['schedule', 'open', 'closed'];

export const DEFAULT_PESO_DESK = Object.freeze({
  name: 'PESO Walk-in & LRA Desk',
  location: '2nd Flr, Montalban Municipal Hall',
  days: [1, 2, 3, 4, 5],
  opensAt: '08:00',
  closesAt: '17:00',
  mode: 'schedule',
  notice: '',
});

export class PesoDeskError extends Error {
  constructor(message) {
    super(message);
    this.name = 'PesoDeskError';
  }
}

function text(value, field, max, { required = false } = {}) {
  const clean = typeof value === 'string' ? value.replace(/\s+/g, ' ').trim() : '';
  if (required && !clean) throw new PesoDeskError(field + ' is required.');
  if (clean.length > max) throw new PesoDeskError(field + ' must be ' + max + ' characters or fewer.');
  if (/[<>]/.test(clean)) throw new PesoDeskError(field + ' cannot contain < or >.');
  return clean;
}

function time(value, field) {
  const clean = String(value || '').trim();
  if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(clean)) throw new PesoDeskError(field + ' must be a time like 08:00.');
  return clean;
}

/** Validate an admin update. Days are ISO weekdays: 1 = Monday … 7 = Sunday. */
export function sanitizePesoDesk(body) {
  const input = body && typeof body === 'object' && !Array.isArray(body) ? body : {};
  const days = Array.isArray(input.days) ? input.days.map(Number) : [];
  if (!days.length || days.some((day) => !Number.isInteger(day) || day < 1 || day > 7)) {
    throw new PesoDeskError('Choose at least one open day.');
  }
  const opensAt = time(input.opensAt, 'Opening time');
  const closesAt = time(input.closesAt, 'Closing time');
  if (closesAt <= opensAt) throw new PesoDeskError('Closing time must be later than opening time.');
  const mode = MODES.includes(input.mode) ? input.mode : null;
  if (!mode) throw new PesoDeskError('Choose how the open status is set.');
  return {
    name: text(input.name, 'Desk name', 80, { required: true }),
    location: text(input.location, 'Location', 160, { required: true }),
    days: [...new Set(days)].sort((a, b) => a - b),
    opensAt,
    closesAt,
    mode,
    notice: text(input.notice, 'Notice', 160),
  };
}

function publicDesk(saved) {
  if (!saved) return { ...DEFAULT_PESO_DESK, days: [...DEFAULT_PESO_DESK.days], updatedAt: null };
  try {
    return {
      ...sanitizePesoDesk(saved),
      updatedAt: saved.updatedAt instanceof Date ? saved.updatedAt.toISOString() : null,
    };
  } catch {
    return { ...DEFAULT_PESO_DESK, days: [...DEFAULT_PESO_DESK.days], updatedAt: null };
  }
}

export function installPesoDeskRoutes(app, { getDb, requireAuth, requireAdmin, requireMongo, now = () => new Date() }) {
  const read = async () => publicDesk(await getDb().collection(COLLECTION).findOne({ key: KEY }));

  app.get('/api/public/peso-desk', requireMongo, async (_req, res, next) => {
    try {
      res.set('Cache-Control', 'no-store');
      return res.json({ ok: true, desk: await read() });
    } catch (error) { return next(error); }
  });

  app.get('/api/admin/peso-desk', requireAuth, requireAdmin, requireMongo, async (_req, res, next) => {
    try {
      return res.json({ ok: true, desk: await read() });
    } catch (error) { return next(error); }
  });

  app.put('/api/admin/peso-desk', requireAuth, requireAdmin, requireMongo, async (req, res, next) => {
    try {
      let desk;
      try {
        desk = sanitizePesoDesk(req.body);
      } catch (error) {
        if (!(error instanceof PesoDeskError)) throw error;
        return res.status(400).json({ ok: false, error: 'peso_desk_invalid', message: error.message });
      }
      const updatedAt = now();
      await getDb().collection(COLLECTION).updateOne(
        { key: KEY },
        { $set: { key: KEY, ...desk, updatedAt, updatedBy: String(req.user?.uid || '').slice(0, 128) } },
        { upsert: true },
      );
      return res.json({ ok: true, desk: { ...desk, updatedAt: updatedAt.toISOString() } });
    } catch (error) { return next(error); }
  });
}
