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
      artifactIds: [String(id)], profileProcessingConsent: true,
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

test('auto-queue requires recorded consent and follows replacements on both sides in resume-first order', async () => {
  let consent = null;
  const order = [];
  const files = [];
  const upload = (category, ownerUid = 'user-a') => {
    const file = { _id: new ObjectId(), length: 80, metadata: { ownerUid, category, mimeType:'application/pdf' } };
    files.unshift(file);
    return String(file._id);
  };
  const db = { collection(name) {
    if (name === 'users') return {
      findOne: async () => ({profileDocumentProcessingConsentAt:consent}),
      updateOne: async (query, update) => {
        assert.equal(query.uid,'user-a');
        consent = update.$set.profileDocumentProcessingConsentAt;
        order.push('consent');
        return {matchedCount:1};
      },
    };
    assert.equal(name,'profileArtifacts.files');
    const matching = filter => files.filter(f => f.metadata.ownerUid === filter['metadata.ownerUid'] &&
      filter['metadata.category'].$in.includes(f.metadata.category));
    return {
      findOne:async (filter,opts) => { assert.equal(opts.sort.uploadDate,-1); return matching(filter)[0]; },
      find:filter => ({toArray:async () => matching(filter).filter(f => filter._id.$in.some(id => id.equals(f._id)))}),
    };
  }};
  const handlers = createProfileDocumentRouteHandlers({
    getDb:()=>db,getBucket:()=>({}),env:{PESO_JOBKONEK_MCP_JOB_SECRET:JOB_SECRET},
    onDraftReady:async()=>({}),dispatchJob:null,
    createJob:async opts => { assert.ok(consent); order.push(opts.documentIds); return {jobId:'job'}; },
  });
  const resume = upload('resume_upload'), nsrp = upload('nsrp_form');
  const user = {uid:'user-a'};
  assert.equal(await handlers.enqueueForUser(user),null);
  const req = {user,body:{artifactIds:[nsrp,resume,resume]}};
  const res = responseRecorder();
  await handlers.create(req,res);
  assert.equal(res.statusCode,403);
  req.body.profileProcessingConsent = true;
  await handlers.create(req,res);
  assert.equal(res.statusCode,202);
  const second = upload('resume_upload');
  upload('nsrp_form','other-user');
  await handlers.enqueueForUser(user);
  const revised = upload('nsrp_form');
  await handlers.enqueueForUser(user);
  assert.deepEqual(order,['consent',[resume,nsrp],[second,nsrp],[second,revised]]);
  await handlers.create(req,res);
  assert.equal(res.statusCode,409);
});

test('cron authentication is mandatory even if the scheduler is misconfigured', async () => {
  for (const secret of ['', 'x'.repeat(32)]) {
    const handlers = createProfileDocumentRouteHandlers({getDb:()=>assert.fail(),getBucket:()=>({}),
      env:{CRON_SECRET:secret},onDraftReady:async()=>({})});
    const res = responseRecorder();
    await handlers.dispatch({headers:{authorization:'Bearer bad'}},res);
    assert.equal(res.statusCode,401);
  }
});

test('recovery takes the admission lock and rechecks for a job before stopping the worker', async () => {
  let locked = false, stops = 0, newArrival = false;
  const db = { collection(name) {
    if (name === 'profileWorkerLocks') return {
      async updateOne() { locked = true; return { matchedCount: 1 }; },
      async deleteOne() { locked = false; },
    };
    assert.equal(name, 'aiProfileProcessingJobs');
    return { async countDocuments() { return locked && newArrival ? 1 : 0; } };
  } };
  const handlers = createProfileDocumentRouteHandlers({
    getDb: () => db, getBucket: () => ({}), onDraftReady: async () => ({}),
    env: { CRON_SECRET: JOB_SECRET }, dispatchDueJobs: async () => ({ scanned: 0 }),
    stopWorkerWhenIdle: async () => { assert.ok(locked); stops++; return { stopped: true }; },
  });
  const req = { headers: { authorization: 'Bearer ' + JOB_SECRET } };
  const res = responseRecorder();
  newArrival = true;
  await handlers.dispatch(req, res);
  assert.equal(res.statusCode, 200);
  assert.equal(stops, 0);
  newArrival = false;
  await handlers.dispatch(req, res);
  assert.equal(stops, 1);
  assert.equal(locked, false);
});
