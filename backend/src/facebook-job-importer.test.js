import assert from 'node:assert/strict';
import { after, before, beforeEach, describe, test } from 'node:test';
import express from 'express';
import { createCanvas, loadImage } from '@napi-rs/canvas';
import { ObjectId } from 'mongodb';

import {
  blockingMissingFields,
  explainReaderFailure,
  buildFacebookJobRecord,
  installFacebookImportRoutes,
  missingDraftFields,
  normalizeExtractedPositions,
  normalizeFacebookPostUrl,
  validatePosterImage,
  validatePosterImages,
} from './facebook-job-importer.js';
import { isJobPostingVisible, publicJobPosting } from './job_postings.js';

// ---------------------------------------------------------------- fake Mongo
function matches(row, filter = {}) {
  return Object.entries(filter).every(([key, expected]) => {
    const actual = row[key];
    if (expected instanceof ObjectId) return String(actual) === String(expected);
    if (expected && typeof expected === 'object' && !(expected instanceof Date)) {
      if ('$ne' in expected && actual === expected.$ne) return false;
      if ('$in' in expected && !expected.$in.some((item) => String(item) === String(actual))) return false;
      if ('$regex' in expected && !expected.$regex.test(String(actual ?? ''))) return false;
      return true;
    }
    return actual === expected;
  });
}

const clone = (row) => ({ ...structuredClone({ ...row, _id: undefined }), _id: row._id });

function fakeCollection() {
  const rows = new Map();
  return {
    rows,
    find(filter = {}) {
      let list = [...rows.values()].filter((row) => matches(row, filter));
      const cursor = {
        sort(order) {
          const [[field, dir]] = Object.entries(order);
          list = list.sort((a, b) => (new Date(a[field]) - new Date(b[field])) * (dir < 0 ? -1 : 1));
          return cursor;
        },
        limit(n) { list = list.slice(0, n); return cursor; },
        async toArray() { return list.map(clone); },
      };
      return cursor;
    },
    async findOne(filter) {
      const row = [...rows.values()].find((item) => matches(item, filter));
      return row ? clone(row) : null;
    },
    async insertOne(record) {
      const _id = new ObjectId();
      rows.set(String(_id), clone({ ...record, _id }));
      return { insertedId: _id };
    },
    async updateOne(filter, update) {
      const row = [...rows.values()].find((item) => matches(item, filter));
      if (!row) return { matchedCount: 0, modifiedCount: 0 };
      Object.assign(row, structuredClone(update.$set || {}));
      for (const key of Object.keys(update.$unset || {})) delete row[key];
      return { matchedCount: 1, modifiedCount: 1 };
    },
  };
}

let collections;
const db = { collection: (name) => (collections[name] ||= fakeCollection()) };

// ---------------------------------------------------------------- test server
let server;
let baseUrl;
let role = 'admin';
let readCalls = [];
let nextRead = null;
const logged = [];

const POST_URL = 'https://www.facebook.com/PESOMontalban/posts/pfbid0abc123';
const PNG = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13]).toString('base64');

function twoPositions() {
  return {
    ok: true,
    result: {
      document: {
        positions: [
          { title: 'Service Crew', company: 'Jollibee Rodriguez', location: 'Rodriguez, Rizal',
            vacancies: 5, employmentType: 'Full-time', salary: '', description: 'Serve customers.',
            qualifications: ['At least 18 years old', 'Senior high school graduate'], education: 'Senior high school',
            experience: 'Not stated', skills: ['Customer service'], deadline: '2027-01-15',
            contact: 'hr@example.com', applicationMethod: 'Walk in at PESO Montalban.' },
          { title: 'Cashier', company: 'Jollibee Rodriguez', location: '', vacancies: null,
            employmentType: '', salary: 'N/A', description: 'Handle payments.', qualifications: [],
            education: '', experience: '', skills: [], deadline: '', contact: '', applicationMethod: '' },
        ],
      },
    },
  };
}

before(async () => {
  const app = express();
  app.use(express.json({ limit: '32mb' }));
  installFacebookImportRoutes(app, {
    getDb: () => db,
    requireAuth: (req, res, next) => {
      if (req.get('authorization') !== 'Bearer test') return res.status(401).json({ ok: false, error: 'missing_bearer_token' });
      req.user = { uid: 'admin-uid', role, authType: 'firebase' };
      return next();
    },
    requireAdmin: (req, res, next) => (req.user.role === 'admin'
      ? next() : res.status(403).json({ ok: false, error: 'admin_required' })),
    requireMongo: (_req, _res, next) => next(),
    readPost: async (payload) => { readCalls.push(payload); return nextRead ?? twoPositions(); },
    now: () => new Date('2026-12-06T02:00:00.000Z'),
    logger: { warn: (line) => logged.push(line), error: (line) => logged.push(line) },
  });
  await new Promise((resolve) => { server = app.listen(0, '127.0.0.1', resolve); });
  baseUrl = 'http://127.0.0.1:' + server.address().port;
});

after(() => new Promise((resolve) => server.close(resolve)));

beforeEach(() => {
  collections = {};
  role = 'admin';
  readCalls = [];
  nextRead = null;
});

async function call(method, path, body, { auth = true } = {}) {
  const response = await fetch(baseUrl + path, {
    method,
    headers: { 'content-type': 'application/json', ...(auth ? { authorization: 'Bearer test' } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: response.status, body: await response.json() };
}

async function importPost(extra = {}) {
  return call('POST', '/api/admin/facebook-imports', { sourceUrl: POST_URL, pageName: 'PESO Montalban', postText: 'WE ARE HIRING! Service crew and cashier.', ...extra });
}

function completeFields(overrides = {}) {
  return { title: 'Cashier', company: 'Jollibee Rodriguez', location: 'Rodriguez, Rizal', vacancies: 2,
    employmentType: 'Full-time', salary: 'Minimum wage', description: 'Handle payments.', ...overrides };
}

// ---------------------------------------------------------------- unit tests
describe('Facebook post links', () => {
  test('accepts public post links and drops tracking parameters', () => {
    assert.equal(normalizeFacebookPostUrl('https://m.facebook.com/PESOMontalban/posts/123/?mibextid=abc#x'),
      'https://www.facebook.com/PESOMontalban/posts/123');
    assert.equal(normalizeFacebookPostUrl('https://www.facebook.com/permalink.php?story_fbid=99&id=42&fbclid=zz'),
      'https://www.facebook.com/permalink.php?story_fbid=99&id=42');
    assert.equal(normalizeFacebookPostUrl('https://fb.watch/abc123/'), 'https://fb.watch/abc123');
  });

  test('rejects other sites, the home page and login screens', () => {
    for (const url of ['https://example.com/post/1', 'https://facebook.com.evil.test/a', 'https://www.facebook.com/',
      'https://www.facebook.com/login/?next=x', 'javascript:alert(1)', 'facebook.com/posts/1', '',
      'https://user:pass@www.facebook.com/posts/1']) {
      assert.throws(() => normalizeFacebookPostUrl(url), { name: 'FacebookImportError' }, url);
    }
  });
});

describe('poster uploads', () => {
  test('accepts JPG, PNG and WEBP by file signature', () => {
    assert.equal(validatePosterImage({ mimeType: 'image/png', data: PNG }).mimeType, 'image/png');
    const jpg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2]).toString('base64');
    assert.equal(validatePosterImage({ mimeType: 'image/jpg', data: jpg }).mimeType, 'image/jpeg');
    const webp = Buffer.concat([Buffer.from('RIFF'), Buffer.alloc(4), Buffer.from('WEBP')]).toString('base64');
    assert.equal(validatePosterImage({ data: webp }).mimeType, 'image/webp');
  });

  test('rejects other files, mismatched types and oversized images', () => {
    const pdf = Buffer.from('%PDF-1.7 hello').toString('base64');
    assert.throws(() => validatePosterImage({ mimeType: 'image/png', data: pdf }), { code: 'unsupported_image' });
    assert.throws(() => validatePosterImage({ mimeType: 'image/jpeg', data: PNG }), { code: 'unsupported_image' });
    assert.throws(() => validatePosterImage({ mimeType: 'image/png', data: 'not base64!' }), { code: 'invalid_image' });
    const huge = Buffer.alloc(8 * 1024 * 1024 + 10, 1);
    huge.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    assert.throws(() => validatePosterImage({ mimeType: 'image/png', data: huge.toString('base64') }), { code: 'image_too_large' });
  });
});

describe('several posters', () => {
  test('accepts up to five and rejects more, naming the bad one', () => {
    assert.equal(validatePosterImages([{ data: PNG }, { data: PNG }]).length, 2);
    assert.deepEqual(validatePosterImages(null), []);
    assert.throws(() => validatePosterImages(Array(6).fill({ data: PNG })), { code: 'too_many_images' });
    const pdf = Buffer.from('%PDF-1.7 hello').toString('base64');
    assert.throws(() => validatePosterImages([{ data: PNG }, { data: pdf }]), /^FacebookImportError: Poster 2:/);
  });

  test('caps the total size of all posters', () => {
    const big = Buffer.alloc(6 * 1024 * 1024, 1);
    big.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    const data = big.toString('base64');
    assert.throws(() => validatePosterImages([{ data }, { data }, { data }]), { code: 'images_too_large' });
  });
});

describe('draft fields', () => {
  test('one draft per position, with nothing invented and gaps reported', () => {
    const drafts = normalizeExtractedPositions(twoPositions().result.document);
    assert.equal(drafts.length, 2);
    assert.equal(drafts[0].experience, '', '"Not stated" is left blank, not kept as data');
    assert.equal(drafts[1].salary, '');
    assert.equal(drafts[1].vacancies, null);
    assert.deepEqual(blockingMissingFields(drafts[1]), ['location', 'vacancies']);
    assert.deepEqual(blockingMissingFields({ title: 'X', company: 'Y', location: 'Z', vacancies: 1, employmentType: 'Full-time' }),
      ['description'], 'a job needs some description or qualifications');
    assert.deepEqual(blockingMissingFields({ title: 'X', company: 'Y', location: 'Z', vacancies: 1, employmentType: 'Full-time',
      qualifications: ['Senior high school graduate'] }), [], 'qualifications alone are enough');
    assert.ok(missingDraftFields(drafts[0]).includes('salary'));
    assert.ok(!missingDraftFields(drafts[0]).includes('title'));
  });

  test('approved job keeps existing job fields and adds Facebook source fields', () => {
    const importedAt = new Date('2026-12-01T00:00:00.000Z');
    const record = buildFacebookJobRecord({
      _id: new ObjectId(), sourceUrl: POST_URL, pageName: 'PESO Montalban', createdAt: importedAt,
      fields: completeFields({ qualifications: ['18 years old and above'], skills: ['Cash handling'], contact: '0917 000 0000' }),
    }, 'admin-uid', new Date('2026-12-06T00:00:00.000Z'));
    assert.equal(record.status, 'active');
    assert.equal(record.sourceType, 'facebook');
    assert.equal(record.sourceUrl, POST_URL);
    assert.equal(record.importedAt, importedAt);
    assert.deepEqual(record.requirements, ['18 years old and above', 'Cash handling']);
    assert.match(record.description, /Contact: 0917 000 0000/);
    const view = publicJobPosting({ ...record, _id: new ObjectId() });
    assert.equal(view.sourceType, 'facebook');
    assert.equal(view.sourceUrl, POST_URL);
    assert.equal(view.sourcePageName, 'PESO Montalban');
  });

  test('a post without a salary can still be published', () => {
    const record = buildFacebookJobRecord({
      _id: new ObjectId(), sourceUrl: POST_URL, createdAt: new Date('2026-12-01T00:00:00.000Z'),
      fields: completeFields({ salary: '' }),
    }, 'admin-uid', new Date('2026-12-06T00:00:00.000Z'));
    assert.equal(record.salary, 'Salary not stated');
    assert.equal(record.status, 'active');
  });

  test('a post without an employment type can still be published', () => {
    assert.deepEqual(blockingMissingFields(completeFields({ employmentType: '' })), []);
    assert.ok(missingDraftFields(completeFields({ employmentType: '' })).includes('employmentType'),
      'still shown to the admin as not found');
    const record = buildFacebookJobRecord({
      _id: new ObjectId(), sourceUrl: POST_URL, createdAt: new Date('2026-12-01T00:00:00.000Z'),
      fields: completeFields({ employmentType: '' }),
    }, 'admin-uid', new Date('2026-12-06T00:00:00.000Z'));
    assert.equal(record.employmentType, 'Not stated');
    assert.equal(record.status, 'active');
  });

  test('a poster without a description paragraph is described by what it states', () => {
    const record = buildFacebookJobRecord({
      _id: new ObjectId(), sourceUrl: POST_URL, createdAt: new Date('2026-12-01T00:00:00.000Z'),
      fields: completeFields({ salary: '', description: '', qualifications: ['Senior high school graduate'],
        applicationMethod: 'Walk-in at PESO Montalban' }),
    }, 'admin-uid', new Date('2026-12-06T00:00:00.000Z'));
    assert.match(record.description, /^Qualifications:\n• Senior high school graduate/);
    assert.match(record.description, /How to apply: Walk-in at PESO Montalban/);
  });

  test('ordinary jobs do not gain source fields', () => {
    const view = publicJobPosting({ _id: new ObjectId(), title: 'Clerk', status: 'active' });
    assert.equal('sourceType' in view, false);
  });
});

// ---------------------------------------------------------------- routes
describe('admin routes', () => {
  test('require a signed-in admin', async () => {
    assert.equal((await call('GET', '/api/admin/facebook-imports', undefined, { auth: false })).status, 401);
    role = 'jobseeker';
    assert.equal((await call('GET', '/api/admin/facebook-imports')).status, 403);
    assert.equal((await importPost()).status, 403);
    assert.equal(readCalls.length, 0);
  });

  test('reading a post creates one draft per position and publishes nothing', async () => {
    const result = await importPost({ image: { mimeType: 'image/png', data: PNG } });
    assert.equal(result.status, 201);
    assert.equal(result.body.imports.length, 2);
    assert.ok(result.body.imports.every((item) => item.status === 'draft' && item.extractedBy === 'gemini'));
    assert.deepEqual(result.body.imports[1].blockingMissingFields, ['location', 'vacancies']);
    assert.equal(collections.jobPostings?.rows.size ?? 0, 0, 'no job is written before approval');
    const parts = readCalls[0].parts;
    assert.ok(parts.some((part) => part.inlineData?.mimeType === 'image/png'));
    assert.ok(parts.some((part) => part.text?.includes('WE ARE HIRING')));
  });

  test('all posters of one post are read together', async () => {
    const result = await importPost({ postText: '', images: [{ mimeType: 'image/png', data: PNG }, { mimeType: 'image/png', data: PNG }] });
    assert.equal(result.status, 201);
    const parts = readCalls[0].parts;
    assert.equal(parts.filter((part) => part.inlineData).length, 2);
    assert.match(parts[0].text, /2 hiring poster images from the same post/);
    assert.ok(result.body.imports.every((item) => item.imageCount === 2));
  });

  test('needs a valid link and some content', async () => {
    assert.equal((await importPost({ sourceUrl: 'https://example.com/x' })).body.error, 'not_facebook_url');
    assert.equal((await importPost({ postText: '' })).body.error, 'post_content_required');
    assert.equal(readCalls.length, 0);
  });

  test('a missing Gemini key gets a plain message and a full server log', async () => {
    nextRead = { ok: false, code: 'gemini_not_configured', statusCode: 503,
      message: 'No usable Gemini API key is configured.', attempts: 0, providerErrors: [] };
    const failed = await importPost({ image: { mimeType: 'image/png', data: PNG } });
    assert.equal(failed.status, 503);
    assert.equal(failed.body.error, 'gemini_not_configured');
    assert.match(failed.body.message, /^Missing Gemini API key/);
    const line = logged.find((item) => item.includes('AI reading failed'));
    assert.ok(line, 'the failure is logged');
    assert.match(line, /"code":"gemini_not_configured"/);
    assert.match(line, /"mimeType":"image\/png"/);
    assert.ok(!line.includes('WE ARE HIRING'), 'post text is not logged');
    assert.ok(!line.includes(PNG), 'image data is not logged');
  });

  test('every reader failure code has a clear message', () => {
    assert.match(explainReaderFailure({ code: 'gemini_rate_limited', retryAfterSeconds: 90 }), /quota reached.*2 minute/);
    assert.match(explainReaderFailure({ code: 'gemini_key_needs_attention' }), /key was rejected/);
    assert.match(explainReaderFailure({ code: 'gemini_response_unusable' }), /invalid JSON/);
    assert.match(explainReaderFailure({ code: 'invalid_upstream_request' }), /GEMINI_MODEL/);
    assert.match(explainReaderFailure({ code: 'something_new' }), /something_new/);
  });

  test('an AI failure offers a blank draft instead', async () => {
    nextRead = { ok: false, code: 'gemini_rate_limited', statusCode: 429, retryAfterSeconds: 30 };
    const failed = await importPost();
    assert.equal(failed.status, 429);
    assert.equal(failed.body.canCreateManualDraft, true);
    const manual = await importPost({ mode: 'manual' });
    assert.equal(manual.status, 201);
    assert.equal(manual.body.imports.length, 1);
    assert.equal(manual.body.imports[0].extractedBy, 'manual');
    assert.equal(manual.body.imports[0].fields.description, 'WE ARE HIRING! Service crew and cashier.');
  });

  test('approve needs the required fields, then writes one active Facebook job', async () => {
    const { body } = await importPost();
    const cashier = body.imports[1];
    const blocked = await call('POST', `/api/admin/facebook-imports/${cashier.id}/approve`, {});
    assert.equal(blocked.status, 422);
    assert.deepEqual(blocked.body.missingFields, ['location', 'vacancies']);

    const edited = await call('PATCH', `/api/admin/facebook-imports/${cashier.id}`, { fields: completeFields() });
    assert.equal(edited.status, 200);
    assert.deepEqual(edited.body.import.blockingMissingFields, []);

    const approved = await call('POST', `/api/admin/facebook-imports/${cashier.id}/approve`, {});
    assert.equal(approved.status, 200);
    assert.equal(approved.body.import.status, 'approved');
    const jobs = [...collections.jobPostings.rows.values()];
    assert.equal(jobs.length, 1);
    assert.equal(jobs[0].sourceType, 'facebook');
    assert.equal(jobs[0].sourceUrl, POST_URL);
    assert.equal(jobs[0].title, 'Cashier');
    assert.ok(isJobPostingVisible(jobs[0], new Date('2026-12-06T03:00:00.000Z')));

    const again = await call('POST', `/api/admin/facebook-imports/${cashier.id}/approve`, {});
    assert.equal(again.status, 409);
    assert.equal(collections.jobPostings.rows.size, 1, 'never published twice');
    assert.equal((await call('PATCH', `/api/admin/facebook-imports/${cashier.id}`, { fields: { title: 'X' } })).status, 409);
  });

  test('warns about duplicates before approving', async () => {
    const first = await importPost();
    const cashier = first.body.imports[1];
    await call('PATCH', `/api/admin/facebook-imports/${cashier.id}`, { fields: completeFields() });
    await call('POST', `/api/admin/facebook-imports/${cashier.id}/approve`, {});

    // Same link imported again in a new batch.
    const second = await importPost();
    assert.ok(second.body.imports[0].duplicates.some((item) => item.type === 'same_link'));
    const repeat = second.body.imports[1];
    assert.ok(repeat.duplicates.some((item) => item.type === 'same_position_company' && item.where === 'job'));
    await call('PATCH', `/api/admin/facebook-imports/${repeat.id}`, { fields: completeFields({ title: 'cashier ' }) });
    const warned = await call('POST', `/api/admin/facebook-imports/${repeat.id}/approve`, {});
    assert.equal(warned.status, 409);
    assert.equal(warned.body.error, 'duplicate_warning');
    assert.equal(collections.jobPostings.rows.size, 1);
    const confirmed = await call('POST', `/api/admin/facebook-imports/${repeat.id}/approve`, { confirmDuplicate: true });
    assert.equal(confirmed.status, 200);
    assert.equal(collections.jobPostings.rows.size, 2);
  });

  test('positions from the same post are not flagged as duplicates of each other', async () => {
    const { body } = await importPost();
    assert.deepEqual(body.imports[0].duplicates, []);
    assert.deepEqual(body.imports[1].duplicates, []);
  });

  test('reject and archive never publish, and archiving hides an approved job', async () => {
    const { body } = await importPost();
    const [crew, cashier] = body.imports;
    const rejected = await call('POST', `/api/admin/facebook-imports/${crew.id}/reject`, { reason: 'Expired post' });
    assert.equal(rejected.body.import.status, 'rejected');
    assert.equal((await call('POST', `/api/admin/facebook-imports/${crew.id}/approve`, {})).status, 409);

    await call('PATCH', `/api/admin/facebook-imports/${cashier.id}`, { fields: completeFields() });
    const approved = await call('POST', `/api/admin/facebook-imports/${cashier.id}/approve`, {});
    const archived = await call('POST', `/api/admin/facebook-imports/${cashier.id}/archive`, {});
    assert.equal(archived.body.import.status, 'archived');
    const job = collections.jobPostings.rows.get(approved.body.jobId);
    assert.equal(job.status, 'inactive');
    assert.equal(isJobPostingVisible(job), false);
  });

  test('history search and filters', async () => {
    const { body } = await importPost();
    await call('POST', `/api/admin/facebook-imports/${body.imports[0].id}/reject`, {});
    const all = await call('GET', '/api/admin/facebook-imports');
    assert.equal(all.body.imports.length, 2);
    assert.equal((await call('GET', '/api/admin/facebook-imports?status=rejected')).body.imports.length, 1);
    assert.equal((await call('GET', '/api/admin/facebook-imports?q=cashier')).body.imports.length, 1);
    assert.equal((await call('GET', '/api/admin/facebook-imports?q=pfbid0abc')).body.imports.length, 2);
    assert.equal((await call('GET', '/api/admin/facebook-imports?from=2026-12-07')).body.imports.length, 0);
    assert.equal((await call('GET', '/api/admin/facebook-imports?from=2026-12-06&to=2026-12-06')).body.imports.length, 2);
    assert.equal((await call('POST', '/api/admin/facebook-imports/zzz/approve', {})).status, 404);
  });

  test('check-link validates without saving', async () => {
    const ok = await call('POST', '/api/admin/facebook-imports/check-link', { sourceUrl: POST_URL + '?fbclid=1' });
    assert.equal(ok.body.sourceUrl, POST_URL);
    assert.equal(collections.facebookJobImports?.rows.size ?? 0, 0);
    assert.equal((await call('POST', '/api/admin/facebook-imports/check-link', { sourceUrl: 'nope' })).status, 400);
  });
});

// ---------------------------------------------------------------- company logos
function posterWithLogo() {
  const canvas = createCanvas(800, 1000);
  const g = canvas.getContext('2d');
  g.fillStyle = '#ffffff'; g.fillRect(0, 0, 800, 1000);
  g.fillStyle = '#c0392b'; g.fillRect(40, 40, 160, 120); // the "logo" at x 40-200, y 40-160
  g.fillStyle = '#000000'; g.font = 'bold 48px sans-serif'; g.fillText('HIRING', 260, 120);
  return canvas.toBuffer('image/png').toString('base64');
}

function readWithLogo(logos) {
  const read = twoPositions();
  read.result.document.logos = logos;
  return read;
}

const LOGO_BOX = { company: 'Jollibee Rodriguez', image: 1, box_2d: [40, 50, 160, 250], confidence: 0.92 };

describe('company logos from posters', () => {
  test('crops a confident logo box, shows it on every draft of that company, and keeps it pending', async () => {
    nextRead = readWithLogo([LOGO_BOX]);
    const res = await importPost({ images: [{ mimeType: 'image/png', data: posterWithLogo() }] });
    assert.equal(res.status, 201);
    const [first, second] = res.body.imports;
    assert.equal(first.logo.source, 'poster');
    assert.equal(first.logo.id, second.logo.id);
    const logo = await loadImage(Buffer.from(first.logo.data, 'base64'));
    assert.ok(logo.width >= 150 && logo.width <= 256, 'cropped to the logo, not the poster: ' + logo.width);
    const stored = [...collections.companyLogos.rows.values()];
    assert.equal(stored.length, 1);
    assert.equal(stored[0].status, 'pending');
    // Pending logos are not public.
    const pub = await fetch(baseUrl + '/api/public/company-logos/' + first.logo.id);
    assert.equal(pub.status, 404);
  });

  test('accepts a box wrapped in an extra list, as Gemini sometimes returns it', async () => {
    nextRead = readWithLogo([{ ...LOGO_BOX, box_2d: [LOGO_BOX.box_2d] }]);
    const res = await importPost({ images: [{ mimeType: 'image/png', data: posterWithLogo() }] });
    assert.equal(res.body.imports[0].logo.source, 'poster');
  });

  test('makes no logo when confidence is low, the box is unclear, or there is no poster', async () => {
    for (const logos of [
      [{ ...LOGO_BOX, confidence: 0.3 }],
      [{ ...LOGO_BOX, box_2d: [0, 0, 1000, 1000] }],
      [{ ...LOGO_BOX, box_2d: [10, 10, 12, 12] }],
      [{ ...LOGO_BOX, image: 3 }],
      [],
    ]) {
      collections = {};
      nextRead = readWithLogo(logos);
      const res = await importPost({ images: [{ mimeType: 'image/png', data: posterWithLogo() }] });
      assert.equal(res.status, 201);
      assert.equal(res.body.imports[0].logo, null, JSON.stringify(logos));
    }
    collections = {};
    nextRead = readWithLogo([LOGO_BOX]);
    const textOnly = await importPost();
    assert.equal(textOnly.body.imports[0].logo, null);
  });

  test('approving needs an explicit logo decision; only "use" puts it on the vacancy and makes it public', async () => {
    nextRead = readWithLogo([LOGO_BOX]);
    const created = await importPost({ images: [{ mimeType: 'image/png', data: posterWithLogo() }] });
    const draft = created.body.imports[0];
    const path = '/api/admin/facebook-imports/' + draft.id + '/approve';

    const undecided = await call('POST', path, { fields: completeFields({ title: 'Service Crew' }) });
    assert.equal(undecided.status, 422);
    assert.equal(undecided.body.error, 'logo_decision_required');

    const stale = await call('POST', path, { fields: completeFields({ title: 'Service Crew' }), useLogo: true, logoId: new ObjectId().toHexString() });
    assert.equal(stale.status, 409);
    assert.equal(stale.body.error, 'logo_changed');

    const approved = await call('POST', path, { fields: completeFields({ title: 'Service Crew' }), useLogo: true, logoId: draft.logo.id });
    assert.equal(approved.status, 200);
    const job = [...collections.jobPostings.rows.values()][0];
    assert.equal(job.companyLogoId, draft.logo.id);
    assert.equal(publicJobPosting(job).companyLogoPath, '/api/public/company-logos/' + draft.logo.id);
    const pub = await fetch(baseUrl + '/api/public/company-logos/' + draft.logo.id);
    assert.equal(pub.status, 200);
    assert.equal(pub.headers.get('content-type'), 'image/png');
    assert.equal(pub.headers.get('x-content-type-options'), 'nosniff');

    // "Remove" publishes the other position without a logo.
    const other = created.body.imports[1];
    const removed = await call('POST', '/api/admin/facebook-imports/' + other.id + '/approve',
      { fields: completeFields(), useLogo: false, confirmDuplicate: true });
    assert.equal(removed.status, 200);
    const plain = [...collections.jobPostings.rows.values()].find((row) => row.title === 'Cashier');
    assert.equal(plain.companyLogoId, undefined);
    assert.equal(publicJobPosting(plain).companyLogoPath, undefined);
  });

  test('a confirmed logo is suggested next time without cropping again, unless the admin asks', async () => {
    nextRead = readWithLogo([LOGO_BOX]);
    const first = await importPost({ images: [{ mimeType: 'image/png', data: posterWithLogo() }] });
    const draft = first.body.imports[0];
    await call('POST', '/api/admin/facebook-imports/' + draft.id + '/approve',
      { fields: completeFields({ title: 'Service Crew' }), useLogo: true, logoId: draft.logo.id });

    nextRead = readWithLogo([LOGO_BOX]);
    const again = await importPost({ sourceUrl: POST_URL + 'x', images: [{ mimeType: 'image/png', data: posterWithLogo() }] });
    assert.equal(again.body.imports[0].logo.source, 'saved');
    assert.equal(again.body.imports[0].logo.id, draft.logo.id);
    assert.equal(collections.companyLogos.rows.size, 1, 'no new crop');

    nextRead = readWithLogo([LOGO_BOX]);
    const recrop = await importPost({ sourceUrl: POST_URL + 'y', recropLogo: true, images: [{ mimeType: 'image/png', data: posterWithLogo() }] });
    assert.equal(recrop.body.imports[0].logo.source, 'poster');
    assert.equal(collections.companyLogos.rows.size, 2);
  });

  test('admins can replace a logo with a validated upload, use the saved one, or remove it', async () => {
    const created = await importPost();
    const id = created.body.imports[0].id;
    const path = '/api/admin/facebook-imports/' + id + '/logo';

    const fake = await call('POST', path, { action: 'upload', image: { mimeType: 'image/png', data: Buffer.from('<svg onload=x>').toString('base64') } });
    assert.equal(fake.status, 400);
    assert.equal(fake.body.error, 'unsupported_image');

    const broken = await call('POST', path, { action: 'upload', image: { mimeType: 'image/png', data: PNG } });
    assert.equal(broken.status, 400);
    assert.equal(broken.body.error, 'unreadable_image');

    const uploaded = await call('POST', path, { action: 'upload', image: { mimeType: 'image/png', data: posterWithLogo() } });
    assert.equal(uploaded.status, 200);
    assert.equal(uploaded.body.import.logo.source, 'upload');
    const resized = await loadImage(Buffer.from(uploaded.body.import.logo.data, 'base64'));
    assert.ok(resized.width <= 256 && resized.height <= 256);

    const noSaved = await call('POST', path, { action: 'saved' });
    assert.equal(noSaved.status, 404);

    const removed = await call('POST', path, { action: 'remove' });
    assert.equal(removed.body.import.logo, null);
    // With no logo, approving needs no logo decision.
    const approved = await call('POST', '/api/admin/facebook-imports/' + id + '/approve', { fields: completeFields({ title: 'Service Crew' }) });
    assert.equal(approved.status, 200);
  });
});
