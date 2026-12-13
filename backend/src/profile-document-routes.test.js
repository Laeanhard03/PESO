import test from 'node:test';
import assert from 'node:assert/strict';
import { ObjectId } from 'mongodb';
import { createProfileDocumentRouteHandlers, sanitizeSupplementalProfileEvidence } from './profile-document-routes.js';

const JOB_SECRET = 'job-secret-123456789012345678901234567890';

function responseRecorder() {
  return {
    statusCode: 200,
    payload: null,
    headers: {},
    setHeader(name, value) { this.headers[name.toLowerCase()] = value; },
    status(code) { this.statusCode = code; return this; },
    json(value) { this.payload = value; return this; },
  };
}

function fakeDb(files = []) {
  return {
    collection(name) {
      assert.equal(name, 'profileArtifacts.files');
      return {
        find(filter) {
          assert.equal(filter['metadata.ownerUid'], 'user-a');
          return { toArray: async () => files };
        },
      };
    },
  };
}

test('supplemental profile evidence is filtered again on the backend', () => {
  const safe = sanitizeSupplementalProfileEvidence([
    'Skills: Excel',
    'Education: Senior High School',
    'Email: applicant@example.com',
    'SSS number: 1234567890',
    'Address: Private Road',
    'Experience: Retail cashier',
    'Skills: Call 0917 123 4567',
  ].join('\n'));
  assert.match(safe, /Skills: Excel/);
  assert.match(safe, /Education: Senior High School/);
  assert.match(safe, /Experience: Retail cashier/);
  assert.doesNotMatch(safe, /applicant@example.com|1234567890|Private Road|0917 123 4567/);
});
test('profile job route rejects unauthenticated requests and invalid ids', async () => {
  const handlers = createProfileDocumentRouteHandlers({
    getDb: () => fakeDb(),
    getBucket: () => ({}),
    env: { PESO_JOBKONEK_MCP_JOB_SECRET: JOB_SECRET },
    onDraftReady: async () => ({ saved: false }),
    createJob: async () => ({ jobId: 'unused' }),
  });
  const unauth = responseRecorder();
  await handlers.create({ user: null, body: { rawText: 'skills: Excel' } }, unauth);
  assert.equal(unauth.statusCode, 401);

  const invalid = responseRecorder();
  await handlers.create({
    user: { uid: 'user-a' },
    body: { artifactIds: ['not-an-object-id'] },
  }, invalid);
  assert.equal(invalid.statusCode, 400);
  assert.equal(invalid.payload.error, 'invalid_profile_document_id');
});

test('profile job route verifies ownership, category, MIME and file size before enqueueing', async () => {
  const id = new ObjectId();
  const db = fakeDb([{
    _id: id,
    length: 1200,
    contentType: 'application/pdf',
    metadata: { ownerUid: 'user-a', category: 'nsrp_form', mimeType: 'application/pdf' },
  }]);
  let created;
  const handlers = createProfileDocumentRouteHandlers({
    getDb: () => db,
    getBucket: () => ({}),
    env: {
      PESO_JOBKONEK_MCP_JOB_SECRET: JOB_SECRET,
      PESO_CHATGPT_WORKER_URL: 'https://worker.example',
      PESO_CHATGPT_WORKER_SERVICE_SECRET: 'worker-secret',
      PESO_CHATGPT_WORKER_VERCEL_BYPASS: 'worker-preview-bypass-test-secret-0123456789',
    },
    onDraftReady: async () => ({ saved: false }),
    createJob: async (args) => { created = args; return { jobId: 'job-1', status: 'queued' }; },
  });
  const response = responseRecorder();
  await handlers.create({
    user: { uid: 'user-a' },
    body: {
      artifactIds: [String(id)],
      rawText: 'Skills: Excel' + String.fromCharCode(10) +
        'Email: hidden@example.com' + String.fromCharCode(10) +
        'Education: Senior High School',
      persist: false,
    },
  }, response);

  assert.equal(response.statusCode, 202);
  assert.equal(response.payload.job.jobId, 'job-1');
  assert.equal(created.uid, 'user-a');
  assert.deepEqual(created.documentIds, [String(id)]);
  assert.equal(created.persist, false);
  assert.equal(created.workerProtectionBypass, 'worker-preview-bypass-test-secret-0123456789');
  assert.equal(created.supplementalText, 'Skills: Excel' + String.fromCharCode(10) + 'Education: Senior High School');
  assert.match(response.headers['cache-control'], /no-store/);
});

test('profile job route does not enqueue another user’s document', async () => {
  const handlers = createProfileDocumentRouteHandlers({
    getDb: () => fakeDb([]),
    getBucket: () => ({}),
    env: { PESO_JOBKONEK_MCP_JOB_SECRET: JOB_SECRET },
    onDraftReady: async () => ({ saved: false }),
    createJob: async () => { throw new Error('must_not_enqueue'); },
  });
  const response = responseRecorder();
  await handlers.create({
    user: { uid: 'user-a' },
    body: { artifactIds: [String(new ObjectId())] },
  }, response);
  assert.equal(response.statusCode, 404);
  assert.equal(response.payload.error, 'profile_document_not_found');
});

test('profile job status is scoped to the authenticated UID', async () => {
  let args;
  const handlers = createProfileDocumentRouteHandlers({
    getDb: () => fakeDb(),
    getBucket: () => ({}),
    env: {},
    onDraftReady: async () => ({ saved: false }),
    getJob: async (value) => { args = value; return { jobId: value.jobId, status: 'processing' }; },
  });
  const response = responseRecorder();
  await handlers.status({
    user: { uid: 'user-a' },
    params: { jobId: 'job-1' },
  }, response);
  assert.equal(response.statusCode, 200);
  assert.equal(args.uid, 'user-a');
  assert.equal(response.payload.job.status, 'processing');
});

test('MCP route fails closed when shared server secrets are absent', async () => {
  let called = false;
  const handlers = createProfileDocumentRouteHandlers({
    getDb: () => fakeDb(),
    getBucket: () => ({}),
    env: {},
    onDraftReady: async () => ({ saved: false }),
    createMcpHandler: () => { called = true; return async () => {}; },
  });
  const response = responseRecorder();
  await handlers.mcp({ method: 'POST' }, response);
  assert.equal(response.statusCode, 503);
  assert.equal(response.payload.error, 'profile_mcp_not_configured');
  assert.equal(called, false);
});
