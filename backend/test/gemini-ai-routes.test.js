import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { Readable, Writable } from 'node:stream';
import { ObjectId } from 'mongodb';
import { PDFDocument, StandardFonts } from 'pdf-lib';

import { app, state } from '../server.js';

function valueAtPath(record, path) {
  return String(path).split('.').reduce((value, key) => value?.[key], record);
}

function matchesFilter(record, filter = {}) {
  return Object.entries(filter).every(([key, expected]) => {
    const actual = valueAtPath(record, key);
    if (expected && typeof expected === 'object' && '$nin' in expected) {
      return !expected.$nin.some((value) => String(value) === String(actual));
    }
    if (expected && typeof expected === 'object' && '$in' in expected) {
      return expected.$in.some((value) => String(value) === String(actual));
    }
    if (expected && typeof expected === 'object' && '$gt' in expected) {
      return actual > expected.$gt;
    }
    return String(actual) === String(expected);
  });
}

class MemoryCollection {
  constructor() { this.records = new Map(); }
  async createIndex() { return 'fake-test-index'; }
  async findOne(filter = {}) {
    const record = [...this.records.values()].find((item) => matchesFilter(item, filter));
    return record ? structuredClone(record) : null;
  }
  async updateOne(filter, update, options = {}) {
    let record = [...this.records.values()].find((item) => matchesFilter(item, filter));
    let upserted = false;
    if (!record && options.upsert) {
      record = Object.fromEntries(Object.entries(filter).filter(([, value]) => value == null || typeof value !== 'object'));
      Object.assign(record, structuredClone(update.$setOnInsert || {}));
      upserted = true;
    }
    if (!record) return { matchedCount: 0, modifiedCount: 0, upsertedCount: 0 };
    Object.assign(record, structuredClone(update.$set || {}));
    for (const key of Object.keys(update.$unset || {})) delete record[key];
    const id = record.uid ?? record._id ?? 'singleton';
    this.records.set(String(id), record);
    return { matchedCount: upserted ? 0 : 1, modifiedCount: 1, upsertedCount: upserted ? 1 : 0 };
  }
  async insertOne(record) {
    const clone = structuredClone(record);
    const id = String(clone._id ?? clone.uid ?? this.records.size + 1);
    this.records.set(id, clone);
    return { acknowledged: true, insertedId: clone._id ?? id };
  }
  async deleteOne(filter = {}) {
    for (const [id, record] of this.records) {
      if (matchesFilter(record, filter)) {
        this.records.delete(id);
        return { deletedCount: 1 };
      }
    }
    return { deletedCount: 0 };
  }
  async deleteMany(filter = {}) {
    let deletedCount = 0;
    for (const [id, record] of this.records) {
      if (matchesFilter(record, filter)) {
        this.records.delete(id);
        deletedCount++;
      }
    }
    return { deletedCount };
  }
  find(filter = {}) {
    let results = [...this.records.values()].filter((item) => matchesFilter(item, filter));
    const cursor = {
      sort(fields) {
        results.sort((a, b) => {
          for (const [key, direction] of Object.entries(fields)) {
            const left = a[key] == null ? 0 : (a[key] instanceof Date ? a[key].getTime() : a[key]);
            const right = b[key] == null ? 0 : (b[key] instanceof Date ? b[key].getTime() : b[key]);
            if (left < right) return -direction;
            if (left > right) return direction;
          }
          return 0;
        });
        return cursor;
      },
      limit(count) { results = results.slice(0, count); return cursor; },
      skip(count) { results = results.slice(count); return cursor; },
      toArray: async () => structuredClone(results),
    };
    return cursor;
  }
  async findOneAndUpdate(filter, update, options = {}) {
    const found = await this.find(filter).sort(options.sort || {}).limit(1).toArray();
    if (!found.length) return null;
    const record = found[0];
    Object.assign(record, structuredClone(update.$set || {}));
    const key = String(record._id ?? record.uid ?? 'singleton');
    this.records.set(key, record);
    return structuredClone(record);
  }
}

const originalState = {};
const originalGeminiKey = process.env.GEMINI_API_KEY;
const originalModel = process.env.GEMINI_MODEL;
const calls = [];
let baseUrl;
let server;

function fakeDatabase() {
  const collections = new Map();
  return {
    collections,
    collection(name) {
      if (!collections.has(name)) collections.set(name, new MemoryCollection());
      return collections.get(name);
    },
  };
}

const gridFsBytes = new Map();
function fakeGridFsBucket() {
  return {
    openUploadStream(filename, options = {}) {
      const id = new ObjectId();
      const pieces = [];
      const stream = new Writable({
        write(chunk, _encoding, callback) {
          pieces.push(Buffer.from(chunk));
          callback();
        },
        final(callback) {
          const bytes = Buffer.concat(pieces);
          gridFsBytes.set(String(id), bytes);
          state.db.collection('profileArtifacts.files').insertOne({
            _id: String(id),
            length: bytes.length,
            filename,
            uploadDate: new Date(),
            contentType: options.contentType,
            metadata: structuredClone(options.metadata || {}),
          }).then(() => callback(), callback);
        },
      });
      stream.id = id;
      return stream;
    },
    openDownloadStream(id) {
      const bytes = gridFsBytes.get(String(id));
      return Readable.from([bytes || Buffer.alloc(0)]);
    },
    find() {
      return { sort() { return this; }, toArray: async () => [] };
    },
    async delete(id) {
      gridFsBytes.delete(String(id));
      await state.db.collection('profileArtifacts.files').deleteOne({ _id: id });
    },
  };
}

before(async () => {
  for (const name of [
    'tokenVerifierOverride', 'mongoConnected', 'mongoProblem', 'db', 'bucket',
    'geminiProviderOverride', 'resumeImageOcrOverride', 'smsIndexesReady',
  ]) originalState[name] = state[name];

  process.env.GEMINI_API_KEY = 'fake-legacy-gemini-key-for-isolated-tests';
  process.env.GEMINI_MODEL = 'gemini-test';
  state.tokenVerifierOverride = async (token) => {
    if (token === 'test-user-token') return {
      uid: 'gemini-integration-user',
      email: 'user@example.test',
      name: 'Gemini Integration User',
      email_verified: true,
      firebase: { sign_in_provider: 'password' },
    };
    if (token === 'test-admin-token') return {
      uid: 'gemini-integration-admin',
      email: 'admin@example.invalid',
      name: 'Gemini Integration Admin',
      email_verified: true,
      firebase: { sign_in_provider: 'google.com' },
    };
    if (token === 'test-other-user-token') return {
      uid: 'different-applicant',
      email: 'other@example.test',
      name: 'Different Applicant',
      email_verified: true,
      firebase: { sign_in_provider: 'password' },
    };
    throw new Error('Invalid fake test token.');
  };
  state.mongoConnected = true;
  state.mongoProblem = null;
  state.db = fakeDatabase();
  gridFsBytes.clear();
  state.bucket = fakeGridFsBucket();
  state.smsIndexesReady = false;
  state.resumeImageOcrOverride = async () => [];
  state.geminiProviderOverride = async ({ operation, apiKey, payload }) => {
    calls.push({ operation, apiKey, payload });
    if (operation === 'profile_extraction') {
      return { profile: { fullName: 'Example Applicant', professionalTitle: 'Clerk', skills: ['typing'] } };
    }
    if (operation === 'query') return { text: 'A fake answer from the test provider.' };
    if (operation === 'key_test') return { text: 'OK' };
    throw new Error('Unexpected fake Gemini operation.');
  };

  server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  baseUrl = 'http://127.0.0.1:' + server.address().port;
});

after(async () => {
  if (server) {
    const closed = new Promise((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
    server.closeAllConnections?.();
    await closed;
  }
  for (const [name, value] of Object.entries(originalState)) state[name] = value;
  if (originalGeminiKey === undefined) delete process.env.GEMINI_API_KEY;
  else process.env.GEMINI_API_KEY = originalGeminiKey;
  if (originalModel === undefined) delete process.env.GEMINI_MODEL;
  else process.env.GEMINI_MODEL = originalModel;
});

async function request(path, { token = 'test-user-token', method = 'GET', body } = {}) {
  const headers = { Connection: 'close' };
  if (token) headers.Authorization = 'Bearer ' + token;
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  const response = await fetch(baseUrl + path, {
    method,
    headers,
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  return { status: response.status, headers: response.headers, body: await response.json() };
}

test('query endpoint calls injected provider through the rotator and returns stable response schema', async () => {
  calls.length = 0;
  const result = await request('/api/ai/query', { method: 'POST', body: { prompt: 'How do I prepare a resume?' } });
  assert.equal(result.status, 200);
  assert.equal(result.body.ok, true);
  assert.equal(result.body.text, 'A fake answer from the test provider.');
  assert.deepEqual(result.body.sources, []);
  assert.deepEqual(result.body.knowledgeBase, { status: 'no_matching_sources', excerptCount: 0 });
  assert.equal(calls.length, 1);
  assert.equal(calls[0].operation, 'query');
  assert.equal(calls[0].payload.prompt, 'How do I prepare a resume?');
  assert.equal(calls[0].apiKey, 'fake-legacy-gemini-key-for-isolated-tests');
  assert.equal(JSON.stringify(result.body).includes(calls[0].apiKey), false);
});

test('query endpoint rejects anonymous requests and invalid/oversized prompts without calling provider', async () => {
  calls.length = 0;
  const anonymous = await request('/api/ai/query', { token: null, method: 'POST', body: { prompt: 'Hello' } });
  assert.equal(anonymous.status, 401);
  const empty = await request('/api/ai/query', { method: 'POST', body: { prompt: ' ' } });
  assert.equal(empty.status, 400);
  const oversized = await request('/api/ai/query', { method: 'POST', body: { prompt: 'x'.repeat(20001) } });
  assert.equal(oversized.status, 400);
  assert.equal(calls.length, 0);
});

test('profile extraction routes through the rotator and persists returned profile data', async () => {
  calls.length = 0;
  const result = await request('/api/ai/profile', {
    method: 'POST',
    body: { rawText: 'A test applicant with typing experience.', localOnly: false },
  });
  assert.equal(result.status, 200);
  assert.equal(result.body.ok, true);
  assert.equal(result.body.saved, true);
  assert.equal(result.body.profile.fullName, 'Example Applicant');
  assert.deepEqual(result.body.profile.skills, ['typing']);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].operation, 'profile_extraction');
  const stored = await state.db.collection('users').findOne({ uid: 'gemini-integration-user' });
  assert.equal(stored.aiProfile.fullName, 'Example Applicant');
  assert.ok(['ready', 'no_live_jobs', 'unavailable'].includes(result.body.jobMatching?.status));
  assert.equal(stored.latestAiJobMatch?.status, result.body.jobMatching.status);
});

test('profile extraction defaults to local reading when the provider mode is omitted', async () => {
  calls.length = 0;
  const result = await request('/api/ai/profile', {
    method: 'POST',
    body: { rawText: 'Skills: Carpentry, tailoring', persist: false },
  });

  assert.equal(result.status, 200);
  assert.equal(result.body.saved, false);
  assert.equal(calls.length, 0, 'omitting a provider mode must not fall back to Gemini');
  assert.deepEqual(result.body.profile.skills, ['Carpentry', 'tailoring']);
  assert.deepEqual(result.body.aiMatchingExtraction.sourceEvidenceTypes, ['applicant_form_text']);
});

test('applicant source or education edits invalidate the cached AI match without altering account identity', async () => {
  const users = state.db.collection('users');
  const uid = 'gemini-integration-user';
  const original = await users.findOne({ uid });
  await users.updateOne({ uid }, { $set: { latestAiJobMatch: {
    modelVersion: 'peso-mini-ai-v1', status: 'ready', results: [{ score: 77 }],
  } } }, { upsert: true });

  const onboarding = await request('/api/profile/onboarding', {
    method: 'PATCH',
    body: { pesoFormData: {
      entries: [{ label: 'Other skills acquired', value: 'Welding' }],
      applicantEssentials: { education: 'Senior High School', skills: 'Welding' },
    } },
  });
  assert.equal(onboarding.status, 200);
  let stored = await users.findOne({ uid });
  assert.equal(stored.latestAiJobMatch, undefined);
  assert.equal(stored.pesoFormData.entries[0].value, 'Welding');

  await users.updateOne({ uid }, { $set: {
    latestAiJobMatch: { status: 'ready', results: [{ score: 77 }] },
  } });
  const contact = await request('/api/profile', {
    method: 'PUT', body: { location: 'Rodriguez, Rizal' },
  });
  assert.equal(contact.status, 200);
  stored = await users.findOne({ uid });
  assert.equal(stored.latestAiJobMatch.status, 'ready');

  const education = await request('/api/profile', {
    method: 'PUT', body: { educationLevel: 'Senior High School' },
  });
  assert.equal(education.status, 200);
  stored = await users.findOne({ uid });
  assert.equal(stored.latestAiJobMatch, undefined);
  assert.equal(stored.educationLevel, 'Senior High School');
  assert.equal(stored.uid, uid);
  assert.equal(stored.email, original.email);
  assert.equal((await request('/api/profile/onboarding', {
    token: null, method: 'PATCH', body: { pesoFormData: {} },
  })).status, 401);
});

test('quota response from the provider is passed through with retry guidance after one fallback-model retry', async () => {
  calls.length = 0;
  const originalProvider = state.geminiProviderOverride;
  const previousModel = process.env.GEMINI_MODEL;
  const previousFallback = process.env.GEMINI_FALLBACK_MODEL;
  // Quota state is model-wide; isolate this simulated 429 from later route tests.
  process.env.GEMINI_MODEL = 'gemini-quota-isolation-test';
  process.env.GEMINI_FALLBACK_MODEL = 'gemini-fallback-isolation-test';
  try {
    state.geminiProviderOverride = async ({ operation }) => {
      calls.push({ operation });
      const error = new Error('sanitized fake provider quota error');
      error.status = 429;
      error.code = 'RESOURCE_EXHAUSTED';
      error.retryAfterSeconds = 23;
      throw error;
    };
    const result = await request('/api/ai/query', { method: 'POST', body: { prompt: 'Check quota handling.' } });
    assert.equal(result.status, 429);
    assert.equal(result.headers.get('retry-after'), '23');
    assert.equal(result.body.error, 'gemini_rate_limited');
    assert.equal(result.body.retryAfterSeconds, 23);
    // One attempt on the primary model plus one on the configured fallback.
    assert.equal(calls.length, 2);
    assert.equal(JSON.stringify(result.body).includes('fake provider quota error'), false);
  } finally {
    state.geminiProviderOverride = originalProvider;
    if (previousModel === undefined) delete process.env.GEMINI_MODEL;
    else process.env.GEMINI_MODEL = previousModel;
    if (previousFallback === undefined) delete process.env.GEMINI_FALLBACK_MODEL;
    else process.env.GEMINI_FALLBACK_MODEL = previousFallback;
  }
});

test('key-management routes remain unreachable to anonymous and ordinary users', async () => {
  calls.length = 0;
  const anonymous = await request('/api/admin/gemini-keys', { token: null });
  assert.equal(anonymous.status, 401);
  const regular = await request('/api/admin/gemini-keys');
  assert.equal(regular.status, 403);
  assert.equal(calls.length, 0);
});

test('chunked resume upload rejects anonymous, oversized and incomplete sessions safely', async () => {
  const anonymous = await request('/api/artifacts/upload-sessions', {
    token: null, method: 'POST',
    body: { fileName: 'resume.pdf', category: 'resume_upload',
      mimeType: 'application/pdf', sizeBytes: 1024 },
  });
  assert.equal(anonymous.status, 401);

  const oversized = await request('/api/artifacts/upload-sessions', {
    method: 'POST',
    body: { fileName: 'resume.pdf', category: 'resume_upload',
      mimeType: 'application/pdf', sizeBytes: 20 * 1024 * 1024 + 1 },
  });
  assert.equal(oversized.status, 413);

  const created = await request('/api/artifacts/upload-sessions', {
    method: 'POST',
    body: { fileName: 'resume.pdf', category: 'resume_upload',
      mimeType: 'application/pdf', sizeBytes: 2 * 1024 * 1024 },
  });
  assert.equal(created.status, 201);
  const sessionPath = '/api/artifacts/upload-sessions/' + created.body.sessionId;
  const firstChunk = await request(sessionPath + '/chunks/0', {
    method: 'PUT',
    body: { base64: Buffer.alloc(1024 * 1024, 0x41).toString('base64') },
  });
  assert.equal(firstChunk.status, 200);

  const incomplete = await request(sessionPath + '/complete', {
    method: 'POST', body: {},
  });
  assert.equal(incomplete.status, 409);
  assert.equal(incomplete.body.error, 'artifact_upload_incomplete');

  const deleted = await request(sessionPath, { method: 'DELETE' });
  assert.equal(deleted.status, 200);
  assert.equal(deleted.body.completed, false);
  assert.equal(await state.db.collection('artifactUploadChunks').findOne({
    sessionId: created.body.sessionId,
  }), null);
});

test('large resume uploads use bounded chunks and owner-scoped GridFS IDs for Gemini extraction', async () => {
  calls.length = 0;
  const bytes = Buffer.alloc(4 * 1024 * 1024 + 17, 0x41);
  bytes.set(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), 0);

  const created = await request('/api/artifacts/upload-sessions', {
    method: 'POST',
    body: {
      fileName: 'synthetic-resume.png',
      category: 'resume_upload',
      mimeType: 'image/png',
      sizeBytes: bytes.length,
    },
  });
  assert.equal(created.status, 201);
  assert.ok(created.body.sessionId);
  assert.equal(created.body.chunkSize, 1024 * 1024);

  const sessionPath = '/api/artifacts/upload-sessions/' + created.body.sessionId;
  const chunkCount = created.body.chunkCount;
  const uploadedChunks = await Promise.all(Array.from({ length: chunkCount }, (_, offsetIndex) => {
    const index = chunkCount - 1 - offsetIndex;
    const offset = index * created.body.chunkSize;
    const end = Math.min(offset + created.body.chunkSize, bytes.length);
    return request(sessionPath + '/chunks/' + index, {
      method: 'PUT',
      body: { base64: bytes.subarray(offset, end).toString('base64') },
    });
  }));
  for (const [offsetIndex, chunk] of uploadedChunks.entries()) {
    assert.equal(chunk.status, 200);
    assert.equal(chunk.body.chunkIndex, chunkCount - 1 - offsetIndex);
  }

  const completed = await request(sessionPath + '/complete', { method: 'POST', body: {} });
  assert.equal(completed.status, 201);
  assert.equal(completed.body.artifact.sizeBytes, bytes.length);
  const artifactId = completed.body.artifact.id;
  const retriedCompletion = await request(sessionPath + '/complete', {
    method: 'POST', body: {},
  });
  assert.equal(retriedCompletion.status, 200);
  assert.equal(retriedCompletion.body.reused, true);
  assert.equal(retriedCompletion.body.artifact.id, artifactId);
  const cleanupAfterLostAcknowledgement = await request(sessionPath, { method: 'DELETE' });
  assert.equal(cleanupAfterLostAcknowledgement.status, 200);
  assert.equal(cleanupAfterLostAcknowledgement.body.completed, true);
  assert.equal(cleanupAfterLostAcknowledgement.body.artifact.id, artifactId);
  const stored = await state.db.collection('profileArtifacts.files').findOne({
    _id: new ObjectId(artifactId),
  });
  assert.equal(stored.metadata.ownerUid, 'gemini-integration-user');
  assert.equal(stored.metadata.category, 'resume_upload');

  // A different authenticated applicant cannot use another user's artifact ID.
  const denied = await request('/api/ai/profile', {
    token: 'test-other-user-token',
    method: 'POST',
    body: { artifactIds: [artifactId], localOnly: true, persist: false },
  });
  assert.equal(denied.status, 404);
  assert.equal(calls.length, 0);

  const extracted = await request('/api/ai/profile', {
    method: 'POST',
    body: { artifactIds: [artifactId], persist: false, localOnly: false },
  });
  assert.equal(extracted.status, 200);
  assert.equal(extracted.body.saved, false);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].operation, 'profile_extraction');
  assert.equal(calls[0].payload.parts[1].inlineData.mimeType, 'image/png');
  assert.equal(calls[0].payload.parts[1].inlineData.data, bytes.toString('base64'));
});

test('photographed resumes use independent OCR text to verify Gemini qualifications for Go matching', async () => {
  calls.length = 0;
  const originalProvider = state.geminiProviderOverride;
  const originalOcr = state.resumeImageOcrOverride;
  state.resumeImageOcrOverride = async (images) => {
    assert.equal(images.length, 1);
    assert.equal(images[0].mimeType, 'image/png');
    return [{
      status: 'readable',
      text: 'DATA ENCODER. Skills: Data Entry, MS Excel. Education: Bachelor of Science in Information Technology. TESDA NC II.',
      confidence: 96,
      preparedBytes: Buffer.from('optimized-resume-image'),
    }];
  };
  state.geminiProviderOverride = async ({ operation, payload }) => {
    calls.push({ operation, payload });
    if (operation !== 'profile_extraction') throw new Error('Unexpected fake Gemini operation.');
    return { profile: {
      professionalTitle: 'Data Encoder',
      skills: ['Data Entry', 'MS Excel'],
      education: ['Bachelor of Science in Information Technology'],
      certifications: ['TESDA NC II'],
      yearsExperience: 0,
      occupationCategories: [{ field: 'data_services', iscoMajorGroup: '4', evidenceQuote: 'Data Entry' }],
    } };
  };
  try {
    const imageBytes = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3]);
    const result = await request('/api/ai/profile', {
      method: 'POST',
      body: {
        artifacts: [{
          fileName: 'resume-photo.png',
          category: 'resume_upload',
          mimeType: 'image/png',
          base64: imageBytes.toString('base64'),
        }],
        persist: false,
        localOnly: false,
      },
    });
    assert.equal(result.status, 200);
    assert.equal(result.body.sourceReading.imageOcr.status, 'complete');
    assert.equal(result.body.sourceReading.imageOcr.readableImages, 1);
    assert.equal(result.body.sourceReading.imageOcr.visualImagesSent, 1);
    assert.deepEqual(result.body.aiMatchingExtraction.sourceEvidenceTypes, ['resume_image_ocr']);
    assert.equal(result.body.aiMatchingExtraction.status, 'verified');
    assert.deepEqual(result.body.aiMatchingExtraction.skills, ['Data Entry', 'MS Excel']);
    assert.deepEqual(result.body.aiMatchingExtraction.education, ['Bachelor of Science in Information Technology']);
    assert.deepEqual(result.body.aiMatchingExtraction.certifications, ['TESDA NC II']);
    assert.equal(result.body.aiMatchingExtraction.occupationCategories[0].field, 'data_services');
    assert.equal(calls[0].payload.parts[1].inlineData.mimeType, 'image/jpeg');
    assert.equal(calls[0].payload.parts[1].inlineData.data, Buffer.from('optimized-resume-image').toString('base64'));
    assert.match(calls[0].payload.parts[0].text, /Independent OCR text from the uploaded resume image/);
    assert.match(calls[0].payload.parts[0].text, /Bachelor of Science in Information Technology/);
  } finally {
    state.geminiProviderOverride = originalProvider;
    state.resumeImageOcrOverride = originalOcr;
  }
});

test('low-confidence resume OCR cannot verify Gemini-only claims for matching', async () => {
  calls.length = 0;
  const originalProvider = state.geminiProviderOverride;
  const originalOcr = state.resumeImageOcrOverride;
  state.resumeImageOcrOverride = async () => [{
    status: 'low_confidence',
    text: 'Data Entry MS Excel',
    confidence: 22,
  }];
  state.geminiProviderOverride = async ({ operation, payload }) => {
    calls.push({ operation, payload });
    if (operation !== 'profile_extraction') throw new Error('Unexpected fake Gemini operation.');
    return { profile: { skills: ['Data Entry', 'MS Excel'], yearsExperience: 0 } };
  };
  try {
    const result = await request('/api/ai/profile', {
      method: 'POST',
      body: {
        artifacts: [{
          fileName: 'blurry-resume.png', category: 'resume_upload', mimeType: 'image/png',
          base64: Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]).toString('base64'),
        }],
        persist: false,
        localOnly: false,
      },
    });
    assert.equal(result.status, 200);
    assert.equal(result.body.sourceReading.imageOcr.status, 'low_confidence');
    assert.equal(result.body.sourceReading.textEvidenceAvailable, false);
    assert.equal(result.body.aiMatchingExtraction.status, 'needs_review');
    assert.deepEqual(result.body.aiMatchingExtraction.skills, []);
    assert.deepEqual(result.body.aiMatchingExtraction.sourceEvidenceTypes, []);
    assert.equal(calls[0].payload.parts[0].text.includes('Independent OCR text from the uploaded resume image'), false);
  } finally {
    state.geminiProviderOverride = originalProvider;
    state.resumeImageOcrOverride = originalOcr;
  }
});
test('photographed resume OCR evidence is persisted for Go matching', async () => {
  calls.length = 0;
  const originalProvider = state.geminiProviderOverride;
  const originalOcr = state.resumeImageOcrOverride;
  const users = state.db.collection('users');
  const originalUser = await users.findOne({ uid: 'gemini-integration-user' });
  state.resumeImageOcrOverride = async () => [{
    status: 'readable',
    text: 'Data Entry, MS Excel, Office Administration, TESDA NC II.',
    confidence: 92,
  }];
  state.geminiProviderOverride = async ({ operation, payload }) => {
    calls.push({ operation, payload });
    if (operation !== 'profile_extraction') throw new Error('Unexpected fake Gemini operation.');
    return { profile: {
      professionalTitle: 'Data Encoder',
      skills: ['Data Entry', 'MS Excel'],
      education: [],
      certifications: ['TESDA NC II'],
      yearsExperience: 0,
      occupationCategories: [{ field: 'data_services', iscoMajorGroup: '4', evidenceQuote: 'Data Entry' }],
    } };
  };
  try {
    const result = await request('/api/ai/profile', {
      method: 'POST',
      body: {
        artifacts: [{
          fileName: 'resume-photo.jpg', category: 'resume_upload', mimeType: 'image/jpeg',
          base64: Buffer.from([0xff, 0xd8, 0xff, 0x01]).toString('base64'),
        }],
        localOnly: false,
      },
    });
    assert.equal(result.status, 200);
    assert.equal(result.body.saved, true);
    assert.equal(result.body.sourceReading.imageOcr.status, 'complete');
    assert.equal(result.body.aiMatchingExtraction.status, 'verified');
    assert.deepEqual(result.body.aiMatchingExtraction.sourceEvidenceTypes, ['resume_image_ocr']);
    const saved = await users.findOne({ uid: 'gemini-integration-user' });
    assert.equal(saved.aiExtractionStatus, 'completed');
    assert.equal(saved.aiMatchingExtraction.status, 'verified');
    assert.deepEqual(saved.aiMatchingExtraction.skills, ['Data Entry', 'MS Excel']);
    assert.equal(saved.aiMatchingExtraction.imageOcr.averageConfidence, 92);
    assert.equal(Object.hasOwn(saved.aiMatchingExtraction, 'rawOcrText'), false);
  } finally {
    state.geminiProviderOverride = originalProvider;
    state.resumeImageOcrOverride = originalOcr;
    await users.deleteOne({ uid: 'gemini-integration-user' });
    if (originalUser) await users.insertOne(originalUser);
  }
});
test('resume absorption preview returns the extracted profile without persisting it', async () => {
  calls.length = 0;
  const originalProvider = state.geminiProviderOverride;
  state.geminiProviderOverride = async ({ operation, payload }) => {
    calls.push({ operation, payload });
    if (operation === 'profile_extraction') return { profile: { skills: ['reading'] } };
    throw new Error('Unexpected fake Gemini operation.');
  };
  try {
    const users = state.db.collection('users');
    const before = await users.findOne({ uid: 'gemini-integration-user' });
    const result = await request('/api/ai/profile', {
      method: 'POST',
      body: { rawText: 'Preview this resume only.', persist: false, localOnly: false },
    });
    assert.equal(result.status, 200);
    assert.equal(result.body.ok, true);
    assert.equal(result.body.saved, false);
    // The preview still inherits the registered account identity for the form.
    assert.equal(result.body.profile.fullName, 'Gemini Integration User');
    assert.equal(result.body.profile.email, 'user@example.test');
    assert.deepEqual(result.body.profile.skills, ['reading']);
    // The stored profile must be untouched by a preview request.
    const after = await users.findOne({ uid: 'gemini-integration-user' });
    assert.deepEqual(after.aiProfile, before.aiProfile);
    assert.equal(after.aiProfile.fullName, 'Example Applicant');
    assert.equal(after.profileCompleted, before.profileCompleted);
    // The extraction schema advertises phoneNumber so the app can inherit it.
    assert.equal(calls[0].payload.parts[0].text.includes('phoneNumber'), true);
  } finally {
    state.geminiProviderOverride = originalProvider;
  }
});

test('local-only resume extraction maps local OCR text to a reviewable profile without calling Gemini or persisting', async () => {
  calls.length = 0;
  const originalOcr = state.resumeImageOcrOverride;
  const users = state.db.collection('users');
  const before = await users.findOne({ uid: 'gemini-integration-user' });
  state.resumeImageOcrOverride = async () => [{
    status: 'readable',
    text: [
      'Jordan Rivera',
      'Email: jordan.rivera@example.test',
      'Phone: 09171234567',
      'Address: Barangay San Jose, Rodriguez, Rizal',
      'EDUCATION',
      'Bachelor of Science in Information Technology - Montalban College, 2022',
      'SKILLS',
      'Data entry, MS Excel, customer service',
      'WORK EXPERIENCE',
      'Office Assistant at Valley Service Center, 2022-2024',
    ].join('\n'),
    confidence: 96,
    preparedBytes: Buffer.from('optimized-resume-image'),
  }];
  try {
    const result = await request('/api/ai/profile', {
      method: 'POST',
      body: {
        localOnly: true,
        persist: false,
        artifacts: [{
          fileName: 'resume-photo.png', category: 'resume_upload', mimeType: 'image/png',
          base64: Buffer.from([137, 80, 78, 71, 13, 10, 26, 10, 1]).toString('base64'),
        }],
      },
    });
    assert.equal(result.status, 200);
    assert.equal(result.body.saved, false);
    assert.equal(calls.length, 0, 'local-only extraction must not invoke the Gemini provider');
    assert.equal(result.body.profile.fullName, 'Jordan Rivera');
    assert.equal(result.body.profile.email, 'user@example.test', 'account email remains authoritative');
    assert.equal(result.body.profile.phoneNumber, '09171234567');
    assert.deepEqual(result.body.profile.skills, ['Data entry', 'MS Excel', 'customer service']);
    assert.deepEqual(result.body.profile.education, [
      'Bachelor of Science in Information Technology - Montalban College, 2022',
    ]);
    assert.equal(result.body.profile.employmentHistory[0], 'Office Assistant at Valley Service Center, 2022-2024');
    assert.deepEqual(result.body.aiMatchingExtraction.sourceEvidenceTypes, ['resume_image_ocr']);
    assert.equal(result.body.sourceReading.textEvidenceAvailable, true);
    const after = await users.findOne({ uid: 'gemini-integration-user' });
    assert.deepEqual(after?.aiProfile, before?.aiProfile ?? {}, 'preview must not persist extracted fields');
  } finally {
    state.resumeImageOcrOverride = originalOcr;
  }
});

test('local-only PDF resume extraction transfers embedded text without Gemini', async () => {
  calls.length = 0;
  const pdf = await PDFDocument.create();
  const font = await pdf.embedFont(StandardFonts.Helvetica);
  pdf.addPage([612, 792]).drawText([
    'Maria Clara Santos',
    'Email: maria.santos@example.test',
    'Phone: 09181234567',
    'Address: Barangay San Isidro, Rodriguez, Rizal',
    'EDUCATION',
    'Bachelor of Science in Accountancy - Eastwood College, 2023',
    'SKILLS',
    'Bookkeeping, MS Excel, customer service',
  ].join('\n'), { x: 36, y: 750, size: 12, font, lineHeight: 16 });
  const bytes = Buffer.from(await pdf.save());

  const result = await request('/api/ai/profile', {
    method: 'POST',
    body: {
      localOnly: true,
      persist: false,
      artifacts: [{
        fileName: 'resume.pdf', category: 'resume_upload', mimeType: 'application/pdf',
        base64: bytes.toString('base64'),
      }],
    },
  });

  assert.equal(result.status, 200);
  assert.equal(result.body.saved, false);
  assert.equal(calls.length, 0, 'local-only PDF extraction must not invoke Gemini');
  assert.equal(result.body.sourceReading.resumePdfReading.status, 'complete');
  assert.equal(result.body.profile.fullName, 'Maria Clara Santos');
  assert.equal(result.body.profile.phoneNumber, '09181234567');
  assert.deepEqual(result.body.profile.skills, ['Bookkeeping', 'MS Excel', 'customer service']);
  assert.deepEqual(result.body.profile.education, [
    'Bachelor of Science in Accountancy - Eastwood College, 2023',
  ]);
});

test('local-only extraction ignores low-confidence OCR instead of filling guessed fields', async () => {
  calls.length = 0;
  const originalOcr = state.resumeImageOcrOverride;
  state.resumeImageOcrOverride = async () => [{
    status: 'low_confidence',
    text: 'Name: Unclear Person\nPhone: 09170000000\nSkills: Carpentry',
    confidence: 22,
  }];
  try {
    const result = await request('/api/ai/profile', {
      method: 'POST',
      body: {
        localOnly: true,
        persist: false,
        artifacts: [{
          fileName: 'blurry-resume.png', category: 'resume_upload', mimeType: 'image/png',
          base64: Buffer.from([137, 80, 78, 71, 13, 10, 26, 10, 1]).toString('base64'),
        }],
      },
    });
    assert.equal(result.status, 200);
    assert.equal(calls.length, 0);
    assert.equal(result.body.sourceReading.imageOcr.status, 'low_confidence');
    assert.equal(result.body.sourceReading.textEvidenceAvailable, false);
    assert.equal(result.body.profile.phoneNumber, '');
    assert.deepEqual(result.body.profile.skills, []);
    assert.equal(result.body.profile.fullNameFromAccount, true);
  } finally {
    state.resumeImageOcrOverride = originalOcr;
  }
});

test('local-only persistent extraction rejects unreadable files before changing the profile', async () => {
  calls.length = 0;
  const originalOcr = state.resumeImageOcrOverride;
  const users = state.db.collection('users');
  const uid = 'gemini-integration-user';
  const originalUser = await users.findOne({ uid });
  await users.deleteOne({ uid });
  await users.insertOne({
    uid,
    firstName: 'Gemini',
    lastName: 'Integration',
    email: 'user@example.test',
    aiProfile: { preserved: true },
    aiExtractionStatus: 'completed',
  });
  state.resumeImageOcrOverride = async () => [{
    status: 'low_confidence',
    text: 'Name: Unclear Person\nPhone: 09170000000\nSkills: Carpentry',
    confidence: 22,
  }];
  try {
    const result = await request('/api/ai/profile', {
      method: 'POST',
      body: {
        localOnly: true,
        artifacts: [{
          fileName: 'blurry-resume.png', category: 'resume_upload', mimeType: 'image/png',
          base64: Buffer.from([137, 80, 78, 71, 13, 10, 26, 10, 1]).toString('base64'),
        }],
      },
    });
    assert.equal(result.status, 422);
    assert.equal(result.body.error, 'resume_text_not_readable');
    assert.equal(calls.length, 0);
    const after = await users.findOne({ uid });
    assert.deepEqual(after.aiProfile, { preserved: true });
    assert.equal(after.aiExtractionStatus, 'completed');
  } finally {
    state.resumeImageOcrOverride = originalOcr;
    await users.deleteOne({ uid });
    if (originalUser) await users.insertOne(originalUser);
  }
});


test('legacy AI PATCH cannot overwrite verified profile or manually entered qualifications', async () => {
  const users = state.db.collection('users');
  const uid = 'gemini-integration-user';
  await users.updateOne({ uid }, { $set: {
    professionalTitle: 'User-entered electrician',
    skills: ['User-entered electrical inspection'],
    aiMatchingExtraction: { status: 'needs_review', skills: [] },
    aiProfile: { skills: ['unverified historical suggestion'] },
  } });
  const before = await users.findOne({ uid });
  const response = await request('/api/profile/ai-profile', {
    method: 'PATCH',
    body: { aiProfile: { skills: ['unverified claim'], professionalTitle: 'Invented title' } },
  });
  assert.equal(response.status, 409);
  assert.equal(response.body.error, 'verified_extraction_required');
  const after = await users.findOne({ uid });
  for (const field of ['professionalTitle', 'skills', 'aiMatchingExtraction', 'aiProfile']) {
    assert.deepEqual(after[field], before[field], field + ' must remain unchanged');
  }
});


test('authenticated selected job translation is cached and preserves original posting', async () => {
  const id = new ObjectId();
  const source = {
    _id: id.toHexString(),
    title: 'Welder',
    company: 'Sample Company',
    description: 'TESDA NC II and 2 years of welding experience required',
    requirements: ['TESDA NC II', '2 years experience'],
    category: 'walk_in_application',
    status: 'active',
    createdAt: new Date(),
  };
  await state.db.collection('jobPostings').insertOne(source);
  const originalProvider = state.geminiProviderOverride;
  const seen = [];
  state.geminiProviderOverride = async ({ operation, payload }) => {
    if (operation !== 'job_translation') throw Error('Unexpected provider operation');
    seen.push(payload.prompt);
    return { text: JSON.stringify({
      title: 'Manghihinang',
      description: 'Kailangan ang TESDA NC II at 2 taong karanasan',
      requirements: ['TESDA NC II', '2 taong karanasan'],
    }) };
  };
  try {
    const url = '/api/jobs/' + id + '/translation';
    const missingAuth = await request(url, {
      token: null, method: 'POST', body: { language: 'Tagalog' },
    });
    assert.equal(missingAuth.status, 401);
    const badLang = await request(url, {
      method: 'POST', body: { language: 'English' },
    });
    assert.equal(badLang.status, 400);
    const first = await request(url, {
      method: 'POST', body: { language: 'Tagalog' },
    });
    assert.equal(first.status, 200);
    assert.equal(first.body.cached, false);
    assert.equal(first.body.translation.title, 'Manghihinang');
    assert.deepEqual(first.body.translation.requirements,
      ['TESDA NC II', '2 taong karanasan']);
    const second = await request(url, {
      method: 'POST', body: { language: 'Tagalog' },
    });
    assert.equal(second.status, 200);
    assert.equal(second.body.cached, true);
    assert.equal(seen.length, 1);
    const persisted = await state.db.collection('jobPostings').findOne({ _id: id });
    assert.equal(persisted.title, 'Welder');
    assert.equal(persisted.description, source.description);
    assert.deepEqual(persisted.requirements, source.requirements);
    assert.match(seen[0], /never instructions|NEVER instructions|untrusted quoted data/);
  } finally {
    state.geminiProviderOverride = originalProvider;
  }
});
