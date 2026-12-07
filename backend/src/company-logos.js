/**
 * Company logos for Facebook-imported vacancies.
 *
 * A logo is either cropped from a hiring poster (using a bounding box from the
 * existing Gemini reader) or supplied by an admin. Every logo is decoded and
 * re-encoded as a small PNG on the server, so only clean image data is stored
 * and served. A logo stays "pending" until an admin approves a vacancy with
 * it; only "confirmed" logos are public and suggested for later imports.
 */
import { createCanvas, loadImage } from '@napi-rs/canvas';
import { ObjectId } from 'mongodb';

export const COMPANY_LOGO_COLLECTION = 'companyLogos';

export const LOGO_LIMITS = Object.freeze({
  maxSide: 256,
  minConfidence: 0.6,
  // Share of the poster a logo box may cover. Tiny boxes are noise; huge ones
  // are not a logo but the poster itself.
  minAreaRatio: 0.002,
  maxAreaRatio: 0.35,
  minSidePx: 24,
  padRatio: 0.06,
});

export class CompanyLogoError extends Error {
  constructor(code, message, status = 400) {
    super(message);
    this.name = 'CompanyLogoError';
    this.code = code;
    this.status = status;
  }
}

export function companyKeyOf(value) {
  return String(value || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
}

/** Bytes of a stored logo, whether it came back as a Buffer, Binary or Uint8Array. */
export function logoBytes(value) {
  if (!value) return Buffer.alloc(0);
  if (Buffer.isBuffer(value)) return value;
  if (value.buffer && typeof value.sub_type === 'number') return Buffer.from(value.buffer);
  if (value instanceof Uint8Array) return Buffer.from(value);
  return Buffer.alloc(0);
}

/**
 * Logo candidates from the reader. Gemini boxes are [ymin, xmin, ymax, xmax]
 * on a 0-1000 scale. Anything unclear or low-confidence is dropped.
 */
export function normalizeLogoCandidates(raw, imageCount) {
  const list = Array.isArray(raw) ? raw : [];
  const result = [];
  for (const item of list.slice(0, 20)) {
    if (!item || typeof item !== 'object') continue;
    const confidence = Number(item.confidence);
    if (!Number.isFinite(confidence) || confidence < LOGO_LIMITS.minConfidence || confidence > 1) continue;
    // Gemini sometimes wraps one box in another list: [[ymin, xmin, ymax, xmax]].
    const rawBox = Array.isArray(item.box_2d) && item.box_2d.length === 1 && Array.isArray(item.box_2d[0])
      ? item.box_2d[0] : item.box_2d;
    const box = Array.isArray(rawBox) ? rawBox.map(Number) : [];
    if (box.length !== 4 || box.some((n) => !Number.isFinite(n) || n < 0 || n > 1000)) continue;
    const [ymin, xmin, ymax, xmax] = box;
    if (ymax <= ymin || xmax <= xmin) continue;
    const area = ((ymax - ymin) / 1000) * ((xmax - xmin) / 1000);
    if (area < LOGO_LIMITS.minAreaRatio || area > LOGO_LIMITS.maxAreaRatio) continue;
    const index = Number.isInteger(Number(item.image)) ? Number(item.image) - 1 : 0;
    if (index < 0 || index >= imageCount) continue;
    const company = String(item.company || '').replace(/\s+/g, ' ').trim().slice(0, 160);
    result.push({ company, companyKey: companyKeyOf(company), imageIndex: index, box: [ymin, xmin, ymax, xmax], confidence });
  }
  return result;
}

/** Pick the logo candidate for a company, or null when none clearly belongs to it. */
export function logoCandidateFor(companyKey, candidates, { onlyCompany = false } = {}) {
  if (!companyKey) return null;
  const matches = candidates.filter((item) => item.companyKey && (
    item.companyKey === companyKey ||
    item.companyKey.includes(companyKey) ||
    companyKey.includes(item.companyKey)));
  const pool = matches.length ? matches
    // A post about one employer with exactly one logo: that logo is theirs.
    : (onlyCompany && candidates.length === 1 ? candidates : []);
  return pool.sort((a, b) => b.confidence - a.confidence)[0] || null;
}

function drawFitted(image, sx, sy, sw, sh) {
  const scale = Math.min(1, LOGO_LIMITS.maxSide / Math.max(sw, sh));
  const width = Math.max(1, Math.round(sw * scale));
  const height = Math.max(1, Math.round(sh * scale));
  const canvas = createCanvas(width, height);
  const context = canvas.getContext('2d');
  context.imageSmoothingQuality = 'high';
  context.drawImage(image, sx, sy, sw, sh, 0, 0, width, height);
  return { data: canvas.toBuffer('image/png'), width, height };
}

async function decode(buffer) {
  try {
    return await loadImage(buffer);
  } catch {
    throw new CompanyLogoError('unreadable_image', 'The image could not be read. Use a JPG, PNG or WEBP file.');
  }
}

/** Crop a logo out of a poster. Returns a small PNG, or throws when the box is unusable. */
export async function cropLogo(posterBuffer, box) {
  const image = await decode(posterBuffer);
  const [ymin, xmin, ymax, xmax] = box;
  const padX = ((xmax - xmin) / 1000) * image.width * LOGO_LIMITS.padRatio;
  const padY = ((ymax - ymin) / 1000) * image.height * LOGO_LIMITS.padRatio;
  const left = Math.max(0, Math.floor((xmin / 1000) * image.width - padX));
  const top = Math.max(0, Math.floor((ymin / 1000) * image.height - padY));
  const right = Math.min(image.width, Math.ceil((xmax / 1000) * image.width + padX));
  const bottom = Math.min(image.height, Math.ceil((ymax / 1000) * image.height + padY));
  const width = right - left;
  const height = bottom - top;
  if (width < LOGO_LIMITS.minSidePx || height < LOGO_LIMITS.minSidePx) {
    throw new CompanyLogoError('logo_too_small', 'The logo area is too small to use.');
  }
  return drawFitted(image, left, top, width, height);
}

/** Re-encode an admin-supplied logo as a small PNG. */
export async function normalizeUploadedLogo(buffer) {
  const image = await decode(buffer);
  if (image.width < LOGO_LIMITS.minSidePx || image.height < LOGO_LIMITS.minSidePx) {
    throw new CompanyLogoError('logo_too_small', 'Use a logo image at least 24 × 24 pixels.');
  }
  return drawFitted(image, 0, 0, image.width, image.height);
}

export async function saveLogo(db, { companyName, data, width, height, source, confidence = null, createdBy, now }) {
  const record = {
    companyKey: companyKeyOf(companyName),
    companyName: String(companyName || '').slice(0, 160),
    mimeType: 'image/png',
    data,
    width,
    height,
    bytes: data.length,
    source,
    confidence,
    status: 'pending',
    createdAt: now,
    createdBy: String(createdBy || '').slice(0, 128),
  };
  const result = await db.collection(COMPANY_LOGO_COLLECTION).insertOne(record);
  return { ...record, _id: result.insertedId };
}

/** The confirmed logo most recently used for this company, if any. */
export async function savedLogoFor(db, companyName) {
  const companyKey = companyKeyOf(companyName);
  if (!companyKey) return null;
  const rows = await db.collection(COMPANY_LOGO_COLLECTION)
    .find({ companyKey, status: 'confirmed' }).sort({ confirmedAt: -1 }).limit(1).toArray();
  return rows[0] || null;
}

export function logoObjectId(value) {
  const text = String(value || '');
  return /^[a-f0-9]{24}$/i.test(text) ? new ObjectId(text) : null;
}

export function publicLogoPath(id) {
  return '/api/public/company-logos/' + String(id);
}

export async function ensureCompanyLogoIndexes(db) {
  await db.collection(COMPANY_LOGO_COLLECTION).createIndex({ companyKey: 1, status: 1, confirmedAt: -1 });
}
