/**
 * Facebook Job Importer (admin only).
 *
 * PESO admins paste the link of a public Facebook hiring post, then paste its
 * text and/or upload the hiring poster. The existing Gemini reader turns that
 * into one draft per position. Nothing is scraped from Facebook and no Facebook
 * login is used: the admin supplies the content.
 *
 * Drafts live in their own `facebookJobImports` collection. Only an admin's
 * explicit Approve writes a job into the existing `jobPostings` collection
 * (with sourceType "facebook"), so drafts, rejected and archived imports never
 * reach job seekers or matching.
 */
import { ObjectId } from 'mongodb';
import { createJobPostingRecord, JOB_POSTING_CATEGORIES } from './job_postings.js';
import {
  COMPANY_LOGO_COLLECTION, CompanyLogoError, companyKeyOf, cropLogo, logoBytes, logoCandidateFor,
  ensureCompanyLogoIndexes, logoObjectId, normalizeLogoCandidates, normalizeUploadedLogo, saveLogo, savedLogoFor,
} from './company-logos.js';

export const FACEBOOK_IMPORT_COLLECTION = 'facebookJobImports';
export const FACEBOOK_IMPORT_STATUSES = Object.freeze(['draft', 'approved', 'rejected', 'archived']);

export const FACEBOOK_IMPORT_LIMITS = Object.freeze({
  maxPostTextChars: 20_000,
  maxImageBytes: 8 * 1024 * 1024,
  maxImages: 5,
  // Gemini reads inline images from one request, so the whole set is capped.
  maxTotalImageBytes: 15 * 1024 * 1024,
  maxPositionsPerPost: 20,
  maxListRows: 500,
});

/** Fields an admin reviews on every draft, in display order. */
export const FACEBOOK_DRAFT_FIELDS = Object.freeze([
  'title', 'company', 'location', 'vacancies', 'employmentType', 'salary',
  'description', 'qualifications', 'education', 'experience', 'skills',
  'deadline', 'contact', 'applicationMethod',
]);

/**
 * Fields an admin must fill before publishing. Salary and employment type
 * are optional: PESO Facebook posts often leave them out, so the job says
 * "not stated" instead.
 */
export const FACEBOOK_REQUIRED_FIELDS = Object.freeze([
  'title', 'company', 'location', 'vacancies',
]);
// A poster often has no paragraph description. The job description is then
// built from what the poster does state, so one of these is enough.
const DESCRIPTION_SOURCES = Object.freeze([
  'description', 'qualifications', 'education', 'experience', 'skills', 'applicationMethod',
]);
export const SALARY_NOT_STATED = 'Salary not stated';
export const EMPLOYMENT_TYPE_NOT_STATED = 'Not stated';

const TEXT_LIMITS = Object.freeze({
  title: 160, company: 160, location: 240, employmentType: 80, salary: 120,
  description: 6000, education: 400, experience: 400, deadline: 120,
  contact: 400, applicationMethod: 600, pageName: 160,
});
const LIST_LIMITS = Object.freeze({ qualifications: 20, skills: 20 });
const CATEGORIES = Object.freeze(Object.values(JOB_POSTING_CATEGORIES));

const FACEBOOK_HOSTS = new Set([
  'facebook.com', 'www.facebook.com', 'm.facebook.com', 'web.facebook.com',
  'mbasic.facebook.com', 'business.facebook.com', 'fb.com', 'www.fb.com', 'fb.watch',
]);
// Query parameters that identify a post; tracking parameters are dropped.
const POST_QUERY_KEYS = ['story_fbid', 'id', 'fbid', 'v', 'set'];
const NON_POST_PATHS = /^\/(login|checkpoint|home\.php|recover|signup|settings|messages)(\/|$|\.)/i;

export class FacebookImportError extends Error {
  constructor(code, message, status = 400, extra = {}) {
    super(message);
    this.name = 'FacebookImportError';
    this.code = code;
    this.status = status;
    Object.assign(this, extra);
  }
}

/**
 * Validate a Facebook post link and return its canonical form. Only public
 * facebook.com / fb.watch links are accepted; the link is never fetched.
 */
export function normalizeFacebookPostUrl(raw) {
  const text = typeof raw === 'string' ? raw.trim() : '';
  if (!text) throw new FacebookImportError('facebook_url_required', 'Paste the Facebook post link.');
  if (text.length > 2048) throw new FacebookImportError('invalid_facebook_url', 'The link is too long.');
  let url;
  try {
    url = new URL(text);
  } catch {
    throw new FacebookImportError('invalid_facebook_url', 'Paste a full link that starts with https://');
  }
  if (!['https:', 'http:'].includes(url.protocol) || url.username || url.password) {
    throw new FacebookImportError('invalid_facebook_url', 'Paste a full link that starts with https://');
  }
  const host = url.hostname.toLowerCase();
  if (!FACEBOOK_HOSTS.has(host)) {
    throw new FacebookImportError('not_facebook_url', 'Use a link from facebook.com or fb.watch.');
  }
  const pathname = url.pathname.replace(/\/+$/, '');
  if (!pathname || NON_POST_PATHS.test(pathname)) {
    throw new FacebookImportError('not_facebook_post', 'Paste the link of the post itself, not a Facebook page or login screen.');
  }
  const canonical = new URL('https://' + (host === 'fb.watch' ? 'fb.watch' : 'www.facebook.com') + pathname);
  for (const key of POST_QUERY_KEYS) {
    const value = url.searchParams.get(key);
    if (value && /^[A-Za-z0-9._:-]{1,120}$/.test(value)) canonical.searchParams.set(key, value);
  }
  return canonical.toString();
}

/**
 * Check an uploaded poster. The declared type must match the file's own
 * signature; the image is only forwarded to the AI reader, never stored.
 */
export function validatePosterImage(image) {
  if (image == null) return null;
  if (typeof image !== 'object' || Array.isArray(image)) {
    throw new FacebookImportError('invalid_image', 'The poster upload is invalid.');
  }
  const data = typeof image.data === 'string' ? image.data.replace(/\s+/g, '') : '';
  if (!data || !/^[A-Za-z0-9+/]+={0,2}$/.test(data)) {
    throw new FacebookImportError('invalid_image', 'The poster upload is invalid.');
  }
  if (Math.floor(data.length * 3 / 4) > FACEBOOK_IMPORT_LIMITS.maxImageBytes + 3) {
    throw new FacebookImportError('image_too_large', 'Use an image of 8 MB or less.', 413);
  }
  const bytes = Buffer.from(data, 'base64');
  if (!bytes.length || bytes.length > FACEBOOK_IMPORT_LIMITS.maxImageBytes) {
    throw new FacebookImportError('image_too_large', 'Use an image of 8 MB or less.', 413);
  }
  const detected = detectImageType(bytes);
  if (!detected) {
    throw new FacebookImportError('unsupported_image', 'Upload a JPG, PNG or WEBP image.');
  }
  const declared = String(image.mimeType || '').toLowerCase().replace('image/jpg', 'image/jpeg');
  if (declared && declared !== detected) {
    throw new FacebookImportError('unsupported_image', 'The file type does not match its contents. Upload a JPG, PNG or WEBP image.');
  }
  return { mimeType: detected, data };
}

/** Validate up to five posters from one post (the old single `image` still works). */
export function validatePosterImages(images) {
  if (images == null) return [];
  if (!Array.isArray(images)) {
    throw new FacebookImportError('invalid_image', 'The poster upload is invalid.');
  }
  if (images.length > FACEBOOK_IMPORT_LIMITS.maxImages) {
    throw new FacebookImportError('too_many_images', 'Upload at most ' + FACEBOOK_IMPORT_LIMITS.maxImages + ' posters per post.');
  }
  const valid = images.map((image, index) => {
    try {
      return validatePosterImage(image);
    } catch (error) {
      if (error instanceof FacebookImportError && images.length > 1) {
        error.message = 'Poster ' + (index + 1) + ': ' + error.message;
      }
      throw error;
    }
  }).filter(Boolean);
  const total = valid.reduce((sum, image) => sum + Math.floor(image.data.length * 3 / 4), 0);
  if (total > FACEBOOK_IMPORT_LIMITS.maxTotalImageBytes) {
    throw new FacebookImportError('images_too_large', 'The posters together are over 15 MB. Use fewer or smaller images.', 413);
  }
  return valid;
}

function detectImageType(bytes) {
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return 'image/jpeg';
  if (bytes.length >= 8 && bytes.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) {
    return 'image/png';
  }
  if (bytes.length >= 12 && bytes.toString('latin1', 0, 4) === 'RIFF' &&
      bytes.toString('latin1', 8, 12) === 'WEBP') return 'image/webp';
  return null;
}

function cleanText(value, maxLength, { multiline = false } = {}) {
  if (typeof value !== 'string' && typeof value !== 'number') return '';
  let text = String(value);
  text = multiline
    ? text.replace(/\r\n?/g, '\n').replace(/[ \t]+/g, ' ').replace(/\n{3,}/g, '\n\n')
    : text.replace(/\s+/g, ' ');
  text = text.trim();
  // Models sometimes spell out "unknown" instead of leaving a field empty.
  if (/^(n\/?a|none|null|unknown|not (stated|specified|indicated|mentioned|readable)|-+)$/i.test(text)) return '';
  return text.slice(0, maxLength);
}

function cleanList(value, maxItems) {
  const items = Array.isArray(value) ? value : typeof value === 'string' ? value.split(/\r?\n|;/) : [];
  const seen = new Set();
  const result = [];
  for (const item of items) {
    const text = cleanText(String(item ?? '').replace(/^[\s•*\-–]+/, ''), 200);
    if (!text || seen.has(text.toLowerCase())) continue;
    seen.add(text.toLowerCase());
    result.push(text);
    if (result.length >= maxItems) break;
  }
  return result;
}

function cleanVacancies(value) {
  if (value === null || value === undefined || value === '') return null;
  const number = Number(value);
  return Number.isInteger(number) && number >= 1 && number <= 100000 ? number : null;
}

/** Normalize draft fields from the AI reader or from an admin's edit. */
export function normalizeDraftFields(input = {}, base = {}) {
  const source = input && typeof input === 'object' && !Array.isArray(input) ? input : {};
  const pick = (key) => (Object.prototype.hasOwnProperty.call(source, key) ? source[key] : base[key]);
  const fields = {};
  for (const key of Object.keys(TEXT_LIMITS)) {
    if (key === 'pageName') continue;
    fields[key] = cleanText(pick(key), TEXT_LIMITS[key], {
      multiline: key === 'description' || key === 'applicationMethod',
    });
  }
  for (const key of Object.keys(LIST_LIMITS)) fields[key] = cleanList(pick(key), LIST_LIMITS[key]);
  fields.vacancies = cleanVacancies(pick('vacancies'));
  const category = String(pick('category') || '').trim();
  fields.category = CATEGORIES.includes(category) ? category : JOB_POSTING_CATEGORIES.WALK_IN;
  const recruitmentDate = String(pick('recruitmentDate') || '').trim();
  fields.recruitmentDate = /^\d{4}-\d{2}-\d{2}$/.test(recruitmentDate) ? recruitmentDate : '';
  return fields;
}

function isBlank(fields, key) {
  const value = fields?.[key];
  if (Array.isArray(value)) return value.length === 0;
  return value === null || value === undefined || String(value).trim() === '';
}

/** Every reviewable field that is still empty, so the admin sees what is missing. */
export function missingDraftFields(fields) {
  return FACEBOOK_DRAFT_FIELDS.filter((key) => isBlank(fields, key));
}

/** Required fields that block Approve. */
export function blockingMissingFields(fields) {
  const missing = FACEBOOK_REQUIRED_FIELDS.filter((key) => isBlank(fields, key));
  if (DESCRIPTION_SOURCES.every((key) => isBlank(fields, key))) missing.push('description');
  if (fields?.category === JOB_POSTING_CATEGORIES.LOCAL_RECRUITMENT_ACTIVITY && isBlank(fields, 'recruitmentDate')) {
    missing.push('recruitmentDate');
  }
  return missing;
}

/** One draft per position the reader found. Never adds facts of its own. */
export function normalizeExtractedPositions(document) {
  const list = Array.isArray(document?.positions) ? document.positions : [];
  return list
    .slice(0, FACEBOOK_IMPORT_LIMITS.maxPositionsPerPost)
    .map((item) => normalizeDraftFields(item))
    .filter((fields) => fields.title || fields.company || fields.description);
}

export function readerPrompt({ sourceUrl, pageName, hasText, imageCount = 0 }) {
  return [
    'Read this Facebook hiring post and list every job position it announces.',
    pageName ? 'Facebook Page (as typed by the PESO admin): ' + pageName : '',
    'Post link (for reference only, do not open it): ' + sourceUrl,
    imageCount === 1 ? 'A hiring poster image from the post is attached.' : '',
    imageCount > 1
      ? imageCount + ' hiring poster images from the same post are attached. Read all of them; a position may continue across images, so list each position once.'
      : '',
    hasText ? 'The post text follows between the markers.' : '',
  ].filter(Boolean).join('\n');
}

function positionKey(value) {
  return String(value || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
}

function escapeRegex(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

/**
 * Warnings, not blocks: the same link imported in another batch or already
 * published, or the same position + company already pending or published.
 */
export async function findFacebookDuplicates(db, { sourceUrl, title, company, excludeId = null, batchId = null }) {
  const imports = db.collection(FACEBOOK_IMPORT_COLLECTION);
  const jobs = db.collection('jobPostings');
  const warnings = [];
  const seen = new Set();
  const add = (type, where, row) => {
    const id = String(row?._id || '');
    if (!id || id === String(excludeId || '') || seen.has(type + where + id)) return;
    seen.add(type + where + id);
    warnings.push({
      type, where, id,
      title: String(row.fields?.title ?? row.title ?? ''),
      company: String(row.fields?.company ?? row.company ?? ''),
      status: String(row.status || ''),
    });
  };
  if (sourceUrl) {
    const linked = await imports.find({ sourceUrl, status: { $in: ['draft', 'approved'] } }).limit(20).toArray();
    for (const row of linked) {
      if (batchId && String(row.batchId || '') === String(batchId)) continue;
      add('same_link', 'import', row);
    }
    const published = await jobs.find({ sourceUrl, status: { $ne: 'deleted' } }).limit(20).toArray();
    for (const row of published) {
      if (String(row.facebookImportId || '') === String(excludeId || '')) continue;
      add('same_link', 'job', row);
    }
  }
  const titleKey = positionKey(title);
  const companyKey = positionKey(company);
  if (titleKey && companyKey) {
    const pending = await imports.find({ titleKey, companyKey, status: { $in: ['draft', 'approved'] } }).limit(20).toArray();
    for (const row of pending) add('same_position_company', 'import', row);
    const exact = (value) => ({ $regex: new RegExp('^\\s*' + escapeRegex(String(value).trim()) + '\\s*$', 'i') });
    const live = await jobs.find({ title: exact(title), company: exact(company), status: 'active' }).limit(20).toArray();
    for (const row of live) {
      if (String(row.facebookImportId || '') === String(excludeId || '')) continue;
      add('same_position_company', 'job', row);
    }
  }
  return warnings;
}

function iso(value) {
  if (!value) return null;
  const date = value instanceof Date ? value : new Date(value);
  return Number.isNaN(date.getTime()) ? null : date.toISOString();
}

/** The admin-facing shape of an import record. */
export function publicFacebookImport(row, duplicates = undefined) {
  const fields = normalizeDraftFields(row?.fields || {});
  return {
    id: String(row?._id || ''),
    batchId: String(row?.batchId || ''),
    sourceUrl: String(row?.sourceUrl || ''),
    pageName: String(row?.pageName || ''),
    postText: String(row?.postText || ''),
    hadImage: Boolean(row?.hadImage),
    imageCount: Number.isInteger(row?.imageCount) ? row.imageCount : (row?.hadImage ? 1 : 0),
    extractedBy: row?.extractedBy === 'gemini' ? 'gemini' : 'manual',
    status: FACEBOOK_IMPORT_STATUSES.includes(row?.status) ? row.status : 'draft',
    fields,
    missingFields: missingDraftFields(fields),
    blockingMissingFields: blockingMissingFields(fields),
    jobId: row?.jobId ? String(row.jobId) : null,
    // Logo shown to the admin for review; data is attached by withLogoPreviews.
    logo: row?.logo?.id ? {
      id: String(row.logo.id),
      source: ['poster', 'saved', 'upload'].includes(row.logo.source) ? row.logo.source : 'poster',
      confidence: typeof row.logo.confidence === 'number' ? row.logo.confidence : null,
      ...(row.logo.data ? { mimeType: 'image/png', data: row.logo.data } : {}),
    } : null,
    logoUsed: Boolean(row?.companyLogoId),
    rejectReason: String(row?.rejectReason || ''),
    createdAt: iso(row?.createdAt),
    updatedAt: iso(row?.updatedAt),
    approvedAt: iso(row?.approvedAt),
    rejectedAt: iso(row?.rejectedAt),
    archivedAt: iso(row?.archivedAt),
    ...(duplicates ? { duplicates } : {}),
  };
}

function sectionText(label, value) {
  if (Array.isArray(value)) return value.length ? label + ':\n' + value.map((item) => '• ' + item).join('\n') : '';
  return value ? label + ': ' + value : '';
}

/** Map a reviewed draft onto the existing job model, plus Facebook source fields. */
export function buildFacebookJobRecord(importRow, createdBy, now = new Date()) {
  const fields = normalizeDraftFields(importRow.fields || {});
  const description = [
    fields.description,
    sectionText('Qualifications', fields.qualifications),
    sectionText('Education', fields.education),
    sectionText('Experience', fields.experience),
    sectionText('Skills', fields.skills),
    sectionText('Application deadline', fields.deadline),
    sectionText('How to apply', fields.applicationMethod),
    sectionText('Contact', fields.contact),
  ].filter(Boolean).join('\n\n');
  const requirements = [
    ...fields.qualifications,
    ...(fields.education ? ['Education: ' + fields.education] : []),
    ...(fields.experience ? ['Experience: ' + fields.experience] : []),
    ...fields.skills,
  ];
  const record = createJobPostingRecord({
    title: fields.title,
    company: fields.company,
    location: fields.location,
    salary: fields.salary || SALARY_NOT_STATED,
    employmentType: fields.employmentType || EMPLOYMENT_TYPE_NOT_STATED,
    description: description.slice(0, 12000),
    requirements,
    vacancies: fields.vacancies ?? undefined,
    category: fields.category,
    recruitmentDate: fields.recruitmentDate || undefined,
  }, createdBy, now);
  return {
    ...record,
    sourceType: 'facebook',
    sourceUrl: String(importRow.sourceUrl || ''),
    sourcePageName: String(importRow.pageName || ''),
    importedAt: importRow.createdAt instanceof Date ? importRow.createdAt : new Date(importRow.createdAt || now),
    facebookImportId: String(importRow._id || ''),
    // Only set when the admin confirmed the logo while approving.
    ...(importRow.companyLogoId ? { companyLogoId: String(importRow.companyLogoId) } : {}),
  };
}

/**
 * Plain admin-facing explanation for an AI reader failure. Never includes a
 * key or other secret; the full detail goes to the server log instead.
 */
export function explainReaderFailure(read) {
  const code = String(read?.code || 'ai_reading_failed');
  const wait = Number.isInteger(read?.retryAfterSeconds) && read.retryAfterSeconds > 0
    ? ' Try again in about ' + Math.max(1, Math.ceil(read.retryAfterSeconds / 60)) + ' minute(s).'
    : ' Try again later.';
  switch (code) {
    case 'gemini_not_configured':
      return 'Missing Gemini API key. Add a key in AI & Platform → Gemini API Keys, or set GEMINI_API_KEY in backend/.env and restart the server.';
    case 'gemini_key_encryption_not_configured':
      return 'Gemini keys are saved but cannot be unlocked: GEMINI_KEY_ENCRYPTION_SECRET is missing on the server.';
    case 'gemini_key_needs_attention':
    case 'gemini_configuration_error':
      return 'The Gemini API key was rejected. Check or replace it in AI & Platform → Gemini API Keys.';
    case 'gemini_rate_limited':
    case 'gemini_pool_exhausted':
      return 'Gemini quota reached.' + wait;
    case 'gemini_no_eligible_key':
    case 'gemini_key_unavailable':
      return 'No Gemini key is available right now (all keys are disabled or cooling down).' + wait;
    case 'gemini_request_timed_out':
    case 'gemini_temporarily_unavailable':
      return 'Gemini did not answer in time. Try again.';
    case 'gemini_response_incomplete':
      return 'Gemini stopped before finishing its answer. Try again, or use a clearer, smaller poster.';
    case 'gemini_response_unusable':
      return 'Gemini answered, but not with valid job data (invalid JSON). Try again.';
    case 'invalid_upstream_request':
      return 'Gemini rejected the request. Check the GEMINI_MODEL name on the server and that the poster is a JPG, PNG or WEBP image.';
    case 'gemini_key_store_unavailable':
      return 'The Gemini key list could not be read from the database. Check the MongoDB connection.';
    default:
      return 'The AI reader could not read this post (' + code + ').';
  }
}

function sendError(res, error) {
  const status = Number.isInteger(error?.status) ? error.status : 400;
  const body = { ok: false, error: error.code || 'invalid_request', message: String(error.message || 'Invalid request.') };
  for (const key of ['missingFields', 'duplicates']) if (error[key]) body[key] = error[key];
  if (error instanceof CompanyLogoError) body.error = error.code;
  return res.status(status).json(body);
}

function objectIdOrNull(value) {
  return ObjectId.isValid(String(value || '')) && /^[a-f0-9]{24}$/i.test(String(value)) ? new ObjectId(String(value)) : null;
}

/**
 * Install the admin routes. `readPost({ parts })` must resolve to the Gemini
 * rotator's result shape: { ok, result: { document }, code, message, statusCode }.
 */
export function installFacebookImportRoutes(app, {
  getDb,
  requireAuth,
  requireAdmin,
  requireMongo,
  readPost,
  now = () => new Date(),
  logger = { warn: () => {} },
  diagnostics = () => ({}),
} = {}) {
  if (!app || typeof app.get !== 'function' || typeof app.post !== 'function' || typeof app.patch !== 'function') {
    throw new TypeError('An Express-compatible app is required.');
  }
  for (const [name, fn] of Object.entries({ getDb, requireAuth, requireAdmin, requireMongo, readPost })) {
    if (typeof fn !== 'function') throw new TypeError(name + ' is required.');
  }
  const guard = [requireAuth, requireAdmin, requireMongo];
  const imports = () => getDb().collection(FACEBOOK_IMPORT_COLLECTION);

  const logos = () => getDb().collection(COMPANY_LOGO_COLLECTION);

  /** Attach the small PNG of each draft's logo so the admin can see it. */
  async function withLogoPreviews(items) {
    const ids = [...new Set(items.filter((item) => item.status === 'draft' && item.logo?.id)
      .map((item) => item.logo.id))].map(logoObjectId).filter(Boolean);
    if (!ids.length) return items;
    const rows = await logos().find({ _id: { $in: ids } }).toArray();
    const byId = new Map(rows.map((row) => [String(row._id), logoBytes(row.data).toString('base64')]));
    return items.map((item) => (item.logo && byId.has(item.logo.id)
      ? { ...item, logo: { ...item.logo, mimeType: 'image/png', data: byId.get(item.logo.id) } }
      : item));
  }

  /**
   * Logos for a new batch, per company: a confirmed saved logo is suggested
   * first (no new crop), unless the admin asked to read it again from the
   * poster. A crop is only made for a clear, confident logo box.
   */
  async function logosForBatch(positions, document, images, { recrop, uid, at }) {
    const result = new Map();
    const companies = [...new Set(positions.map((fields) => companyKeyOf(fields.company)).filter(Boolean))];
    const candidates = images.length ? normalizeLogoCandidates(document?.logos, images.length) : [];
    for (const key of companies) {
      const name = positions.find((fields) => companyKeyOf(fields.company) === key).company;
      if (!recrop) {
        const saved = await savedLogoFor(getDb(), name);
        if (saved) { result.set(key, { id: String(saved._id), source: 'saved', confidence: null }); continue; }
      }
      const candidate = logoCandidateFor(key, candidates, { onlyCompany: companies.length === 1 });
      if (!candidate) continue;
      try {
        const crop = await cropLogo(Buffer.from(images[candidate.imageIndex].data, 'base64'), candidate.box);
        const saved = await saveLogo(getDb(), { companyName: name, ...crop, source: 'poster',
          confidence: candidate.confidence, createdBy: uid, now: at });
        result.set(key, { id: String(saved._id), source: 'poster', confidence: candidate.confidence });
      } catch (error) {
        // An unusable box means no logo, never a failed import.
        logger.warn('[Facebook importer] Logo crop skipped: ' + String(error?.code || error?.message || 'unknown'));
      }
    }
    return result;
  }

  async function loadImport(req) {
    const id = objectIdOrNull(req.params.id);
    const row = id ? await imports().findOne({ _id: id }) : null;
    if (!row) throw new FacebookImportError('import_not_found', 'This import no longer exists.', 404);
    return row;
  }

  app.get('/api/admin/facebook-imports', ...guard, async (req, res, next) => {
    try {
      const status = String(req.query.status || '').trim();
      const filter = FACEBOOK_IMPORT_STATUSES.includes(status) ? { status } : {};
      const rows = await imports().find(filter).sort({ createdAt: -1 })
        .limit(FACEBOOK_IMPORT_LIMITS.maxListRows).toArray();
      const q = String(req.query.q || '').trim().toLowerCase().slice(0, 120);
      const from = /^\d{4}-\d{2}-\d{2}$/.test(String(req.query.from || '')) ? String(req.query.from) : '';
      const to = /^\d{4}-\d{2}-\d{2}$/.test(String(req.query.to || '')) ? String(req.query.to) : '';
      const items = (await withLogoPreviews(rows.map((row) => publicFacebookImport(row)))).filter((item) => {
        if (q && ![item.fields.title, item.fields.company, item.sourceUrl, item.pageName]
          .some((value) => value.toLowerCase().includes(q))) return false;
        // Dates are compared as Philippine calendar days.
        const day = item.createdAt ? new Date(Date.parse(item.createdAt) + 8 * 3600_000).toISOString().slice(0, 10) : '';
        if (from && day < from) return false;
        if (to && day > to) return false;
        return true;
      });
      res.set('Cache-Control', 'no-store');
      return res.json({ ok: true, imports: items });
    } catch (error) { return next(error); }
  });

  // Validate a link without saving anything (used while the admin types).
  app.post('/api/admin/facebook-imports/check-link', ...guard, async (req, res, next) => {
    try {
      const sourceUrl = normalizeFacebookPostUrl(req.body?.sourceUrl);
      const duplicates = await findFacebookDuplicates(getDb(), { sourceUrl });
      return res.json({ ok: true, sourceUrl, duplicates });
    } catch (error) {
      return error instanceof FacebookImportError ? sendError(res, error) : next(error);
    }
  });

  app.post('/api/admin/facebook-imports', ...guard, async (req, res, next) => {
    try {
      const body = req.body && typeof req.body === 'object' ? req.body : {};
      const sourceUrl = normalizeFacebookPostUrl(body.sourceUrl);
      const pageName = cleanText(body.pageName, TEXT_LIMITS.pageName);
      const rawText = typeof body.postText === 'string' ? body.postText : '';
      if (rawText.length > FACEBOOK_IMPORT_LIMITS.maxPostTextChars) {
        throw new FacebookImportError('post_text_too_long', 'Paste at most 20,000 characters of post text.');
      }
      const postText = rawText.replace(/\r\n?/g, '\n').trim();
      const images = validatePosterImages(body.images ?? (body.image ? [body.image] : null));
      const manual = body.mode === 'manual';
      const recropLogo = body.recropLogo === true;
      let document = null;
      if (!manual && !postText && !images.length) {
        throw new FacebookImportError('post_content_required', 'Paste the post text or upload the hiring poster first.');
      }

      let positions;
      if (manual) {
        positions = [normalizeDraftFields({ description: postText })];
      } else {
        const parts = [{ text: readerPrompt({ sourceUrl, pageName, hasText: Boolean(postText), imageCount: images.length }) }];
        if (postText) parts.push({ text: '<<<POST TEXT\n' + postText + '\nPOST TEXT>>>' });
        for (const image of images) parts.push({ inlineData: { mimeType: image.mimeType, data: image.data } });
        let read;
        try {
          read = await readPost({ parts });
        } catch (error) {
          read = { ok: false, code: 'ai_reader_crashed', statusCode: 502,
            message: String(error?.message || 'Unknown error'), providerErrors: [] };
        }
        if (!read?.ok) {
          if (Number.isInteger(read?.retryAfterSeconds)) res.setHeader('Retry-After', String(read.retryAfterSeconds));
          // Full detail for debugging. Post text, image data and keys are never logged.
          let setup = {};
          try { setup = diagnostics() || {}; } catch { setup = {}; }
          const log = typeof logger.error === 'function' ? logger.error : logger.warn;
          log('[Facebook importer] AI reading failed ' + JSON.stringify({
            code: String(read?.code || 'unknown'),
            httpStatus: read?.statusCode ?? null,
            message: String(read?.message || ''),
            attempts: read?.attempts ?? null,
            retryAfterSeconds: read?.retryAfterSeconds ?? null,
            providerErrors: Array.isArray(read?.providerErrors) ? read.providerErrors : [],
            input: {
              textChars: postText.length,
              images: images.map((image) => ({ mimeType: image.mimeType, bytes: Math.floor(image.data.length * 3 / 4) })),
            },
            setup,
          }));
          return res.status(read?.statusCode && read.statusCode >= 400 ? read.statusCode : 502).json({
            ok: false, error: read?.code || 'ai_reading_failed',
            message: explainReaderFailure(read),
            canCreateManualDraft: true,
          });
        }
        document = read.result?.document;
        positions = normalizeExtractedPositions(document);
        if (!positions.length) {
          return res.status(422).json({
            ok: false, error: 'no_positions_found',
            message: 'No job position was found in this post. Check the text or poster, or create a blank draft.',
            canCreateManualDraft: true,
          });
        }
      }

      const createdAt = now();
      const batchId = new ObjectId().toHexString();
      const db = getDb();
      const created = [];
      const uid = String(req.user?.uid || '').slice(0, 128);
      const batchLogos = await logosForBatch(positions, document, manual ? [] : images,
        { recrop: recropLogo, uid, at: createdAt });
      for (let index = 0; index < positions.length; index += 1) {
        const fields = positions[index];
        const logo = batchLogos.get(companyKeyOf(fields.company)) || null;
        const record = {
          batchId, positionIndex: index, sourceUrl, pageName,
          postText: postText.slice(0, FACEBOOK_IMPORT_LIMITS.maxPostTextChars),
          hadImage: images.length > 0,
          imageCount: images.length,
          extractedBy: manual ? 'manual' : 'gemini',
          status: 'draft', fields, logo,
          titleKey: positionKey(fields.title), companyKey: positionKey(fields.company),
          createdAt, createdBy: uid,
          updatedAt: createdAt,
        };
        const duplicates = await findFacebookDuplicates(db, { sourceUrl, title: fields.title, company: fields.company, batchId });
        const result = await imports().insertOne(record);
        created.push(publicFacebookImport({ ...record, _id: result.insertedId }, duplicates));
      }
      return res.status(201).json({ ok: true, batchId, imports: await withLogoPreviews(created) });
    } catch (error) {
      return error instanceof FacebookImportError ? sendError(res, error) : next(error);
    }
  });

  app.patch('/api/admin/facebook-imports/:id', ...guard, async (req, res, next) => {
    try {
      const row = await loadImport(req);
      if (row.status !== 'draft') {
        throw new FacebookImportError('import_not_editable', 'Only drafts can be edited.', 409);
      }
      const fields = normalizeDraftFields(req.body?.fields || {}, row.fields || {});
      const updatedAt = now();
      let logo = row.logo || null;
      if (!logo && !row.logoRemoved && companyKeyOf(fields.company) !== companyKeyOf(row.fields?.company)) {
        const saved = await savedLogoFor(getDb(), fields.company);
        if (saved) logo = { id: String(saved._id), source: 'saved', confidence: null };
      }
      await imports().updateOne({ _id: row._id, status: 'draft' }, {
        $set: { fields, logo, titleKey: positionKey(fields.title), companyKey: positionKey(fields.company),
          updatedAt, updatedBy: String(req.user?.uid || '').slice(0, 128) },
      });
      const duplicates = await findFacebookDuplicates(getDb(), {
        sourceUrl: row.sourceUrl, title: fields.title, company: fields.company, excludeId: row._id, batchId: row.batchId,
      });
      const [item] = await withLogoPreviews([publicFacebookImport({ ...row, fields, logo, updatedAt }, duplicates)]);
      return res.json({ ok: true, import: item });
    } catch (error) {
      return error instanceof FacebookImportError ? sendError(res, error) : next(error);
    }
  });

  app.post('/api/admin/facebook-imports/:id/approve', ...guard, async (req, res, next) => {
    try {
      const row = await loadImport(req);
      if (row.status !== 'draft') {
        throw new FacebookImportError('import_not_draft', 'Only drafts can be approved.', 409);
      }
      const fields = req.body?.fields
        ? normalizeDraftFields(req.body.fields, row.fields || {})
        : normalizeDraftFields(row.fields || {});
      const missing = blockingMissingFields(fields);
      if (missing.length) {
        throw new FacebookImportError('missing_required_fields', 'Fill in the highlighted fields before approving.', 422, { missingFields: missing });
      }
      const duplicates = await findFacebookDuplicates(getDb(), {
        sourceUrl: row.sourceUrl, title: fields.title, company: fields.company, excludeId: row._id, batchId: row.batchId,
      });
      if (duplicates.length && req.body?.confirmDuplicate !== true) {
        throw new FacebookImportError('duplicate_warning', 'This looks like a job that was already imported or published.', 409, { duplicates });
      }
      // A logo reaches a live vacancy only when the admin saw it and chose it.
      if (row.logo?.id && typeof req.body?.useLogo !== 'boolean') {
        throw new FacebookImportError('logo_decision_required', 'Choose "Use logo" or "Remove logo" before approving.', 422);
      }
      const useLogo = req.body?.useLogo === true && row.logo?.id && String(req.body?.logoId || '') === String(row.logo.id);
      if (req.body?.useLogo === true && !useLogo) {
        throw new FacebookImportError('logo_changed', 'The logo changed. Check it again before approving.', 409);
      }
      const uid = String(req.user?.uid || '').slice(0, 128);
      const at = now();
      const companyLogoId = useLogo ? String(row.logo.id) : null;
      const job = buildFacebookJobRecord({ ...row, fields, companyLogoId }, uid, at);

      // Claim the draft first so two admins cannot publish it twice.
      const claim = await imports().updateOne({ _id: row._id, status: 'draft' }, {
        $set: { status: 'approved', fields, titleKey: positionKey(fields.title), companyKey: positionKey(fields.company),
          approvedAt: at, approvedBy: uid, updatedAt: at, updatedBy: uid, companyLogoId },
      });
      if (!claim.matchedCount) {
        throw new FacebookImportError('import_not_draft', 'This draft was already handled by another admin.', 409);
      }
      let inserted;
      try {
        inserted = await getDb().collection('jobPostings').insertOne(job);
      } catch (error) {
        await imports().updateOne({ _id: row._id }, {
          $set: { status: 'draft', updatedAt: at }, $unset: { approvedAt: '', approvedBy: '' },
        });
        throw error;
      }
      await imports().updateOne({ _id: row._id }, { $set: { jobId: String(inserted.insertedId) } });
      if (companyLogoId) {
        // Confirmed logos become public and are suggested for this company next time.
        await logos().updateOne({ _id: logoObjectId(companyLogoId) }, {
          $set: { status: 'confirmed', companyKey: companyKeyOf(fields.company), companyName: fields.company,
            confirmedAt: at, confirmedBy: uid },
        });
      }
      return res.json({
        ok: true,
        import: publicFacebookImport({ ...row, fields, status: 'approved', approvedAt: at, updatedAt: at, jobId: inserted.insertedId, companyLogoId }),
        jobId: String(inserted.insertedId),
      });
    } catch (error) {
      if (error instanceof FacebookImportError) return sendError(res, error);
      if (error?.status === 400 && error?.message) {
        return res.status(422).json({ ok: false, error: 'invalid_job_fields', message: String(error.message) });
      }
      return next(error);
    }
  });

  // Replace (paste or upload), use the saved logo, or remove a draft's logo.
  app.post('/api/admin/facebook-imports/:id/logo', ...guard, async (req, res, next) => {
    try {
      const row = await loadImport(req);
      if (row.status !== 'draft') {
        throw new FacebookImportError('import_not_editable', 'Only drafts can be edited.', 409);
      }
      const action = String(req.body?.action || '');
      const uid = String(req.user?.uid || '').slice(0, 128);
      const at = now();
      let logo;
      if (action === 'remove') {
        logo = null;
      } else if (action === 'upload') {
        const image = validatePosterImage(req.body?.image);
        if (!image) throw new FacebookImportError('invalid_image', 'Paste or upload a logo image.');
        const clean = await normalizeUploadedLogo(Buffer.from(image.data, 'base64'));
        const saved = await saveLogo(getDb(), { companyName: row.fields?.company, ...clean, source: 'upload', createdBy: uid, now: at });
        logo = { id: String(saved._id), source: 'upload', confidence: null };
      } else if (action === 'saved') {
        const saved = await savedLogoFor(getDb(), row.fields?.company);
        if (!saved) throw new FacebookImportError('no_saved_logo', 'There is no saved logo for this company yet.', 404);
        logo = { id: String(saved._id), source: 'saved', confidence: null };
      } else {
        throw new FacebookImportError('invalid_logo_action', 'Choose upload, saved or remove.');
      }
      await imports().updateOne({ _id: row._id, status: 'draft' }, {
        $set: { logo, logoRemoved: action === 'remove', updatedAt: at, updatedBy: uid },
      });
      const [item] = await withLogoPreviews([publicFacebookImport({ ...row, logo, updatedAt: at })]);
      return res.json({ ok: true, import: item });
    } catch (error) {
      if (error instanceof FacebookImportError || error instanceof CompanyLogoError) return sendError(res, error);
      return next(error);
    }
  });

  // Confirmed company logos are public; pending ones are never served here.
  app.get('/api/public/company-logos/:id', requireMongo, async (req, res, next) => {
    try {
      const id = logoObjectId(req.params.id);
      const row = id ? await logos().findOne({ _id: id, status: 'confirmed' }) : null;
      if (!row) return res.status(404).json({ ok: false, error: 'logo_not_found' });
      res.set('Content-Type', 'image/png');
      res.set('X-Content-Type-Options', 'nosniff');
      res.set('Cache-Control', 'public, max-age=86400');
      return res.send(logoBytes(row.data));
    } catch (error) { return next(error); }
  });

  app.post('/api/admin/facebook-imports/:id/reject', ...guard, async (req, res, next) => {
    try {
      const row = await loadImport(req);
      if (row.status !== 'draft') {
        throw new FacebookImportError('import_not_draft', 'Only drafts can be rejected.', 409);
      }
      const at = now();
      const rejectReason = cleanText(req.body?.reason, 300);
      await imports().updateOne({ _id: row._id, status: 'draft' }, {
        $set: { status: 'rejected', rejectReason, rejectedAt: at, rejectedBy: String(req.user?.uid || '').slice(0, 128), updatedAt: at },
      });
      return res.json({ ok: true, import: publicFacebookImport({ ...row, status: 'rejected', rejectReason, rejectedAt: at, updatedAt: at }) });
    } catch (error) {
      return error instanceof FacebookImportError ? sendError(res, error) : next(error);
    }
  });

  app.post('/api/admin/facebook-imports/:id/archive', ...guard, async (req, res, next) => {
    try {
      const row = await loadImport(req);
      if (row.status === 'archived') {
        return res.json({ ok: true, import: publicFacebookImport(row) });
      }
      const at = now();
      const uid = String(req.user?.uid || '').slice(0, 128);
      await imports().updateOne({ _id: row._id }, {
        $set: { status: 'archived', archivedFrom: row.status, archivedAt: at, archivedBy: uid, updatedAt: at },
      });
      // An archived import must not stay visible to job seekers.
      const jobId = objectIdOrNull(row.jobId);
      if (jobId) {
        await getDb().collection('jobPostings').updateOne({ _id: jobId, status: 'active' }, {
          $set: { status: 'inactive', updatedAt: at, updatedBy: uid },
        });
      }
      return res.json({ ok: true, import: publicFacebookImport({ ...row, status: 'archived', archivedAt: at, updatedAt: at }) });
    } catch (error) {
      return error instanceof FacebookImportError ? sendError(res, error) : next(error);
    }
  });
}

export async function ensureFacebookImportIndexes(db) {
  await ensureCompanyLogoIndexes(db);
  const collection = db.collection(FACEBOOK_IMPORT_COLLECTION);
  await collection.createIndex({ createdAt: -1 });
  await collection.createIndex({ sourceUrl: 1, status: 1 });
  await collection.createIndex({ titleKey: 1, companyKey: 1, status: 1 });
}
