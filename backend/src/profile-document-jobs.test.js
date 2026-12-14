import test from 'node:test';
import assert from 'node:assert/strict';
import { createOrReuseProfileJob, getProfileJobForUser } from './profile-document-jobs.js';

const CAPABILITY_SECRET = 'profile-job-capability-secret-01234567890123456789';
const SERVICE_SECRET = 'worker-service-secret-012345678901234567890123';

function clone(value) { return structuredClone(value); }

function fakeDb() {
  const records = [];
  function matches(record, filter) {
    return Object.entries(filter).every(([key, value]) => {
      if (key === '$and') return value.every((part) => matches(record, part));
      if (key === '$or') return value.some((part) => matches(record, part));
      if (key === '_id') return String(record._id) === String(value);
      if (value && typeof value === 'object' && !(value instanceof Date)) {
        if ('$exists' in value) return (record[key] !== undefined) === value.$exists;
        if ('$lte' in value) return record[key] instanceof Date && record[key] <= value.$lte;
        if ('$lt' in value) return typeof record[key] === 'number' && record[key] < value.$lt;
        if ('$in' in value) return value.$in.includes(record[key]);
      }
      if (value instanceof Date) return record[key] instanceof Date && record[key].getTime() === value.getTime();
      return record[key] === value;
    });
  }
  const jobs = {
    async createIndex() { return 'test-index'; },
    async findOne(filter) {
      return clone(records.find((record) => matches(record, filter)) || null);
    },
    async insertOne(record) {
      if (records.some((item) => item.uid === record.uid && item.fingerprint === record.fingerprint)) {
        throw Object.assign(new Error('duplicate_key'), { code: 11000 });
      }
      const stored = { ...clone(record), _id: 'job-doc-' + (records.length + 1) };
      records.push(stored);
      return { insertedId: stored._id };
    },
    async updateOne(filter, update) {
      const record = records.find((item) => matches(item, filter));
      if (!record) return { matchedCount: 0 };
      Object.assign(record, clone(update.$set || {}));
      for (const [key, amount] of Object.entries(update.$inc || {})) {
        record[key] = Number(record[key] || 0) + amount;
      }
      return { matchedCount: 1 };
    },
  };
  return {
    records,
    collection(name) {
      assert.equal(name, 'aiProfileProcessingJobs');
      return jobs;
    },
  };
}

test('profile jobs fail closed to a queued state when the hosted worker is not configured', async () => {
  const db = fakeDb();
  const job = await createOrReuseProfileJob({
    db,
    uid: 'user-a',
    supplementalText: 'Skills: Excel',
    capabilitySecret: CAPABILITY_SECRET,
    workerUrl: '',
    workerServiceSecret: '',
    now: () => 1_800_000_000_000,
  });
  assert.equal(job.status, 'queued');
  assert.equal(db.records.length, 1);
  assert.equal(db.records[0].safeErrorCode, 'worker_not_configured');
});

test('native-MCP profile jobs dispatch only the request ID and instructions and reuse duplicate requests', async () => {
  const db = fakeDb();
  const calls = [];
  const fetchImpl = async (url, options) => {
    calls.push({ url, options });
    return new Response(JSON.stringify({ status: 'queued', jobId: 'job-a' }), {
      status: 202,
      headers: { 'content-type': 'application/json' },
    });
  };
  const args = {
    db,
    uid: 'user-a',
    documentIds: ['document-a'],
    supplementalText: 'NSRP employment status: employed',
    persist: false,
    capabilitySecret: CAPABILITY_SECRET,
    workerUrl: 'https://worker.example/',
    workerServiceSecret: SERVICE_SECRET,
    workerProtectionBypass: 'worker-preview-bypass-test-secret-0123456789',
    mcpExecutionMode: 'native_account_mcp',
    fetchImpl,
    now: () => 1_800_000_000_000,
  };
  const first = await createOrReuseProfileJob(args);
  const second = await createOrReuseProfileJob(args);

  assert.equal(first.jobId, second.jobId);
  assert.equal(first.status, 'processing');
  assert.equal(calls.length, 1);
  assert.equal(calls[0].url, 'https://worker.example/api/jobs');
  assert.equal(calls[0].options.headers.Authorization, 'Bearer ' + SERVICE_SECRET);
  assert.equal(calls[0].options.headers['x-vercel-protection-bypass'], 'worker-preview-bypass-test-secret-0123456789');
  const payload = JSON.parse(calls[0].options.body);
  assert.equal(payload.jobId, first.jobId);
  assert.equal(Object.hasOwn(payload, 'capabilityToken'), false);
  assert.match(payload.instructions, /@JobKonek/);
  assert.match(payload.instructions, /jobkonek_read_profile_document_pages/);
  assert.match(payload.instructions, /Go Mini-AI input schema/);
});

test('profile jobs never send applicant file capabilities to the worker', async () => {
  const db = fakeDb();
  let posted;
  await createOrReuseProfileJob({
    db,
    uid: 'user-legacy',
    documentIds: ['document-legacy'],
    supplementalText: 'Synthetic NSRP facts.',
    capabilitySecret: CAPABILITY_SECRET,
    workerUrl: 'https://worker.example',
    workerServiceSecret: SERVICE_SECRET,
    mcpExecutionMode: 'worker_side_legacy',
    fetchImpl: async (_url, options) => {
      posted = JSON.parse(options.body);
      return new Response(JSON.stringify({ status: 'queued' }), { status: 202 });
    },
    now: () => 1_800_000_000_000,
  });
  assert.equal(Object.hasOwn(posted, 'capabilityToken'), false);
  assert.match(posted.instructions, /visually read the page images/i);
});

test('concurrent duplicate profile requests claim and dispatch one worker job', async () => {
  const db = fakeDb();
  let dispatches = 0;
  const args = {
    db,
    uid: 'user-a',
    documentIds: ['doc-concurrent'],
    supplementalText: 'Skills: Excel',
    capabilitySecret: CAPABILITY_SECRET,
    workerUrl: 'https://worker.example',
    workerServiceSecret: SERVICE_SECRET,
    workerProtectionBypass: 'worker-preview-bypass-test-secret-0123456789',
    fetchImpl: async (_url, options) => {
      dispatches++;
      const payload = JSON.parse(options.body);
      await new Promise((resolve) => setTimeout(resolve, 20));
      return new Response(JSON.stringify({ status: 'queued', jobId: payload.jobId }), {
        status: 202,
        headers: { 'content-type': 'application/json' },
      });
    },
  };
  const [first, second] = await Promise.all([
    createOrReuseProfileJob(args),
    createOrReuseProfileJob(args),
  ]);
  assert.equal(first.jobId, second.jobId);
  assert.equal(db.records.length, 1);
  assert.equal(dispatches, 1);
  assert.equal(db.records[0].dispatchAttempts, 1);
});
test('profile job status cannot be read using another Firebase UID', async () => {
  const db = fakeDb();
  const job = await createOrReuseProfileJob({
    db,
    uid: 'user-a',
    supplementalText: 'Education: Senior High School',
    capabilitySecret: CAPABILITY_SECRET,
    workerUrl: '',
    workerServiceSecret: '',
  });
  assert.equal(await getProfileJobForUser({
    db, uid: 'user-b', jobId: job.jobId, capabilitySecret: CAPABILITY_SECRET,
  }), null);
  const own = await getProfileJobForUser({
    db, uid: 'user-a', jobId: job.jobId, capabilitySecret: CAPABILITY_SECRET,
  });
  assert.equal(own.jobId, job.jobId);
  assert.equal(own.status, 'queued');
});

test('profile job status exposes bounded MCP execution evidence without document content', async () => {
  const db = fakeDb();
  db.records.push({
    _id: 'audit-job-doc',
    jobId: 'audit-job',
    uid: 'user-a',
    status: 'draft_ready',
    extractionDraft: { profile: {}, fieldEvidence: [], conflicts: [] },
    completionResult: { saved: false },
    mcpActivity: {
      lastCaller: 'chatgpt_account_plugin',
      toolCallCount: 6,
      tools: ['jobkonek_get_profile_job_context', 'jobkonek_get_mini_ai_schema', 'private-unexpected-value'],
      lastTool: 'jobkonek_save_profile_extraction_draft',
      lastToolAt: new Date('2026-12-13T00:00:00Z'),
      privateDocumentText: 'must not be returned',
    },
  });
  const result = await getProfileJobForUser({ db, uid: 'user-a', jobId: 'audit-job' });
  assert.equal(result.mcpActivity.caller, 'chatgpt_account_plugin');
  assert.equal(result.mcpActivity.toolCallCount, 6);
  assert.deepEqual(result.mcpActivity.tools, [
    'jobkonek_get_profile_job_context',
    'jobkonek_get_mini_ai_schema',
  ]);
  assert.equal(result.mcpActivity.lastTool, 'jobkonek_save_profile_extraction_draft');
  assert.doesNotMatch(JSON.stringify(result), /private-unexpected-value|must not be returned/);
});

test('worker result completed without the MCP save is marked failed instead of hanging', async () => {
  const db = fakeDb();
  let time = 1_800_000_000_000;
  const capabilitySecret = CAPABILITY_SECRET;
  const workerServiceSecret = SERVICE_SECRET;
  const workerProtectionBypass = 'worker-preview-bypass-test-secret-0123456789';
  const workerUrl = 'https://worker.example';
  const initial = await createOrReuseProfileJob({
    db,
    uid: 'user-a',
    supplementalText: 'Education: Senior High School',
    capabilitySecret,
    workerUrl,
    workerServiceSecret,
    workerProtectionBypass,
    fetchImpl: async (url) => {
      assert.equal(url, workerUrl + '/api/jobs');
      return new Response(JSON.stringify({ status: 'queued', jobId: 'job-a' }), {
        status: 202,
        headers: { 'content-type': 'application/json' },
      });
    },
    now: () => time,
  });
  assert.equal(initial.status, 'processing');
  time += 12_000;

  const reconciled = await getProfileJobForUser({
    db,
    uid: 'user-a',
    jobId: initial.jobId,
    capabilitySecret,
    workerUrl,
    workerServiceSecret,
    workerProtectionBypass,
    fetchImpl: async (url, options) => {
      assert.ok(url.includes('/api/jobs-status?jobId='));
      assert.equal(options.headers.Authorization, 'Bearer ' + workerServiceSecret);
      assert.equal(options.headers['x-vercel-protection-bypass'], workerProtectionBypass);
      return new Response(JSON.stringify({ status: 'completed', jobId: initial.jobId }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      });
    },
    now: () => time,
  });

  assert.equal(reconciled.status, 'failed');
  assert.equal(reconciled.error, 'profile_draft_missing');
});
test('retrying the same failed profile scan creates a fresh worker job ID', async () => {
  const db = fakeDb();
  let dispatches = 0;
  const args = {
    db,
    uid: 'user-a',
    supplementalText: 'Skills: Excel',
    capabilitySecret: CAPABILITY_SECRET,
    workerUrl: 'https://worker.example',
    workerServiceSecret: SERVICE_SECRET,
    workerProtectionBypass: 'worker-preview-bypass-test-secret-0123456789',
    fetchImpl: async (_url, options) => {
      dispatches++;
      const body = JSON.parse(options.body);
      return new Response(JSON.stringify({ status: 'queued', jobId: body.jobId }), {
        status: 202,
        headers: { 'content-type': 'application/json' },
      });
    },
  };
  const first = await createOrReuseProfileJob(args);
  db.records[0].status = 'failed';
  db.records[0].safeErrorCode = 'worker_job_failed';
  db.records[0].failedAt = new Date();

  const second = await createOrReuseProfileJob(args);
  assert.notEqual(second.jobId, first.jobId);
  assert.equal(second.status, 'processing');
  assert.equal(db.records.length, 1);
  assert.equal(dispatches, 2);
  assert.equal(db.records[0].safeErrorCode, null);
});


test('surfaces a ChatGPT login requirement as a recoverable profile-job state', async () => {
  const db = fakeDb();
  const job = await createOrReuseProfileJob({
    db,
    uid: 'user-auth',
    supplementalText: 'Skills: Excel',
    capabilitySecret: CAPABILITY_SECRET,
    workerUrl: 'https://worker.example',
    workerServiceSecret: SERVICE_SECRET,
    workerProtectionBypass: 'worker-preview-bypass-test-secret-0123456789',
    fetchImpl: async () => new Response(JSON.stringify({ error: 'chatgpt_login_required', retryable: true }), {
      status: 503,
      headers: { 'content-type': 'application/json' },
    }),
  });
  assert.equal(job.status, 'needs_authentication');
  assert.equal(job.retryable, true);
  assert.equal(job.error, 'chatgpt_login_required');
  assert.equal(db.records[0].status, 'queued');
  assert.equal(db.records[0].safeErrorCode, 'chatgpt_login_required');
});

test('reconciles an expired ChatGPT session back to a recoverable queued state', async () => {
  const db = fakeDb();
  let time = 1_800_000_100_000;
  const initial = await createOrReuseProfileJob({
    db,
    uid: 'user-auth-reconcile',
    supplementalText: 'Education: Senior High School',
    capabilitySecret: CAPABILITY_SECRET,
    workerUrl: 'https://worker.example',
    workerServiceSecret: SERVICE_SECRET,
    workerProtectionBypass: 'worker-preview-bypass-test-secret-0123456789',
    fetchImpl: async (_url, options) => {
      assert.match(options.headers.Authorization, /^Bearer /);
      return new Response(JSON.stringify({ status: 'queued' }), { status: 202 });
    },
    now: () => time,
  });
  assert.equal(initial.status, 'processing');
  time += 12_000;
  const reconciled = await getProfileJobForUser({
    db,
    uid: 'user-auth-reconcile',
    jobId: initial.jobId,
    capabilitySecret: CAPABILITY_SECRET,
    workerUrl: 'https://worker.example',
    workerServiceSecret: SERVICE_SECRET,
    workerProtectionBypass: 'worker-preview-bypass-test-secret-0123456789',
    fetchImpl: async (url) => {
      assert.ok(url.includes('/api/jobs-status?jobId='));
      return new Response(JSON.stringify({
        status: 'needs_authentication',
        errorCode: 'chatgpt_login_required',
      }), { status: 200 });
    },
    now: () => time,
  });
  assert.equal(reconciled.status, 'needs_authentication');
  assert.equal(reconciled.retryable, true);
  assert.equal(reconciled.error, 'chatgpt_login_required');
  assert.equal(db.records[0].status, 'queued');
  assert.equal(db.records[0].safeErrorCode, 'chatgpt_login_required');
  assert.equal(db.records[0].workerLeaseUntil, null);
  assert.ok(db.records[0].nextDispatchAt instanceof Date);
});
