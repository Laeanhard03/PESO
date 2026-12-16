import test from 'node:test';
import assert from 'node:assert/strict';
import { createOrReuseProfileJob, getProfileJobForUser, dispatchDueProfileJobs, dispatchProfileJobById } from './profile-document-jobs.js';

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
      if (key.includes('.')) { const actual = key.split('.').reduce((v, k) => v?.[k], record); return value instanceof Date ? actual instanceof Date && actual.getTime() === value.getTime() : value === null ? actual == null : actual === value; }
      if (value && typeof value === 'object' && !(value instanceof Date)) {
        if ('$ne' in value) return record[key] !== value.$ne;
        if ('$gt' in value) return record[key] > value.$gt;
        if ('$exists' in value) return (record[key] !== undefined) === value.$exists;
        if ('$lte' in value) return record[key] instanceof Date && record[key] <= value.$lte;
        if ('$lt' in value) return typeof record[key] === 'number' && record[key] < value.$lt;
        if ('$in' in value) return value.$in.includes(record[key]);
      }
      if (value instanceof Date) return record[key] instanceof Date && record[key].getTime() === value.getTime();
      return value === null ? record[key] == null : record[key] === value;
    });
  }
  const jobs = {
    find(filter) {
      const rows = records.filter(item => matches(item, filter));
      return { sort() { return this; }, limit(n) { this.n = n; return this; },
        async toArray() { return clone(rows.slice(0, this.n)); } };
    },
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
  let lock;
  const locks = {
    async updateOne(filter, update) {
      if (lock && lock.until > filter.until.$lte) throw Object.assign(new Error(), { code: 11000 });
      lock = update.$set;
      return { matchedCount: 1 };
    },
    async deleteOne(filter) { if (lock?.token === filter.token) lock = null; },
  };
  return {
    records,
    collection(name) {
      if (name === 'profileWorkerLocks') return locks;
      if (name === 'users') return { findOne: async () => ({ profileDocumentProcessingConsentAt: new Date() }) };
      assert.equal(name, 'aiProfileProcessingJobs');
      return jobs;
    },
  };
}

function fixture() {
  const db = fakeDb();
  let time = 1_800_000_000_000;
  const calls = [];
  const options = {
    db, uid: 'user-a', supplementalText: 'Skills: Microsoft Excel',
    documentIds: ['document-a'], persist: false, processingConsentAt: new Date(time),
    workerUrl: 'https://worker.example/', workerServiceSecret: SERVICE_SECRET,
    workerProtectionBypass: 'test-bypass', capabilitySecret: CAPABILITY_SECRET, now: () => time,
    fetchImpl: async (url, request) => {
      calls.push({url, request});
      if (!request.body) return Response.json({status:'unknown'});
      return Response.json({jobId: JSON.parse(request.body).jobId, status: 'queued'}, {status: 202});
    },
  };
  return { db, options, calls, advance: ms => { time += ms; } };
}

test('persist first, close frontend, then concurrent dispatchers submit one opaque job', async () => {
  const { db, options, calls } = fixture();
  const [a, b] = await Promise.all([createOrReuseProfileJob(options), createOrReuseProfileJob(options)]);
  assert.equal(a.status, 'queued');
  assert.equal(a.jobId, b.jobId);
  assert.equal(db.records.length, 1);
  assert.equal(calls.length, 0);
  await Promise.all([dispatchDueProfileJobs(options), dispatchDueProfileJobs(options),
    dispatchProfileJobById({...options, jobId:a.jobId})]);
  assert.equal(calls.length, 1);
  assert.equal(db.records[0].dispatchAttempts, 1);
  const { request, url } = calls[0];
  assert.equal(url, 'https://worker.example/api/jobs');
  assert.equal(request.headers.Authorization, 'Bearer ' + SERVICE_SECRET);
  assert.equal(request.headers['x-vercel-protection-bypass'], 'test-bypass');
  const payload = JSON.parse(request.body);
  assert.deepEqual(Object.keys(payload).sort(), ['instructions','jobId']);
  assert.equal(payload.jobId, a.jobId);
  assert.match(payload.instructions, /PESO JobKonek Cloud Worker/);
  assert.match(payload.instructions, /jobkonek_read_profile_document_pages/);
  assert.match(payload.instructions, /Go Mini-AI input schema/);
  assert.doesNotMatch(request.body, /Microsoft Excel|document-a|user-a/);
  assert.equal((await getProfileJobForUser({...options, jobId:a.jobId})).status, 'processing');
  assert.equal(calls.length, 1);
});

test('lost ACK and expired lease recover without a poll or a second job ID', async () => {
  const { options, db, calls, advance } = fixture();
  const job = await createOrReuseProfileJob(options);
  await dispatchDueProfileJobs({...options, fetchImpl:async () => { throw new Error('timeout'); }});
  assert.equal(db.records[0].safeErrorCode, 'worker_unavailable');
  advance(61000);
  await dispatchDueProfileJobs(options);
  advance(16*60_000);
  await dispatchDueProfileJobs(options);
  assert.deepEqual(calls.map(c => JSON.parse(c.request.body).jobId), [job.jobId,job.jobId]);
  assert.equal(db.records[0].dispatchAttempts, 3);
});

test('retry backoff, missing configuration and bounded exhaustion', async () => {
  const { options, db, advance } = fixture();
  await createOrReuseProfileJob(options);
  await dispatchDueProfileJobs({...options,workerUrl:''});
  assert.equal(db.records[0].safeErrorCode, 'worker_not_configured');
  assert.equal((await dispatchDueProfileJobs(options)).scanned, 0);
  for (let i=0; i<10; i++) {
    advance(700_000);
    await dispatchDueProfileJobs({...options,fetchImpl:async () => Response.json({}, {status:503})});
  }
  assert.equal(db.records[0].dispatchAttempts,8);
  assert.equal(db.records[0].safeErrorCode,'dispatch_retry_limit');
  assert.equal(db.records[0].status,'failed');
});

test('auth pauses until an explicit retry and completion without a save fails', async () => {
  const { options, db, advance } = fixture();
  const { jobId } = await createOrReuseProfileJob(options);
  await dispatchDueProfileJobs({...options,fetchImpl:async () => Response.json({error:'chatgpt_login_required'}, {status:503})});
  advance(900_000);
  assert.equal((await dispatchDueProfileJobs(options)).scanned,0);
  assert.equal((await getProfileJobForUser({...options,jobId})).status,'needs_authentication');
  const fresh = await createOrReuseProfileJob({...options,retryAuthentication:true});
  assert.notEqual(fresh.jobId, jobId);
  await dispatchProfileJobById({...options,jobId:fresh.jobId});
  const terminal = {...options,fetchImpl:async () => Response.json({jobId:fresh.jobId,status:'completed'})};
  await dispatchDueProfileJobs(terminal);
  assert.equal(db.records[0].status,'processing');
  advance(181_000);
  await dispatchDueProfileJobs(terminal);
  assert.equal(db.records[0].safeErrorCode,'mcp_tools_not_confirmed');
  assert.equal(db.records[0].status,'failed');
  db.records[0].pageTranscriptRecorded = {previous:true};
  const retry = await createOrReuseProfileJob(options);
  assert.notEqual(retry.jobId, jobId);
  assert.deepEqual(db.records[0].pageTranscriptRecorded,{});
});

test('fast MCP save beats a delayed worker acknowledgement', async () => {
  const { options, db } = fixture();
  await createOrReuseProfileJob(options);
  await dispatchDueProfileJobs({...options,fetchImpl:async () => {
    assert.equal(db.records[0].status,'processing');
    db.records[0].status='draft_ready';
    db.records[0].progressStage='completed';
    return Response.json({jobId:db.records[0].jobId,status:'queued'});
  }});
  assert.equal(db.records[0].status,'draft_ready');
  assert.equal(db.records[0].progressStage,'completed');
});

test('profile job status cannot be read using another Firebase UID', async () => {
  const db = fakeDb();
  const job = await createOrReuseProfileJob({
    db,
    uid: 'user-a', processingConsentAt: new Date(),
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

test('automatic admission and retry share the latest stored pair and keep queued evidence', async () => {
  const { options, db } = fixture();
  const pair = { ...options, persist: true, documentIds: ['resume', 'nsrp'] };
  const upload = await createOrReuseProfileJob({ ...pair, supplementalText: '' });
  const retry = await createOrReuseProfileJob(pair);
  assert.equal(upload.jobId, retry.jobId);
  assert.equal(db.records.length, 1);
  assert.equal(db.records[0].supplementalText, options.supplementalText);
  const replacement = await createOrReuseProfileJob({ ...pair, documentIds: ['resume', 'new-nsrp'] });
  assert.notEqual(upload.jobId, replacement.jobId);
});

test('explicit retry restarts an unsaved persistent draft, but passive admission does not', async () => {
  const { options, db } = fixture();
  const pair = { ...options, persist: true, documentIds: ['resume', 'nsrp'] };
  const first = await createOrReuseProfileJob(pair);
  Object.assign(db.records[0], {
    status: 'draft_ready', progressStage: 'action_required',
    completionResult: { saved: false }, extractionDraft: { profile: {} },
    pageTranscriptRecorded: { old: true }, saveToken: 'old-claim',
  });
  assert.equal((await createOrReuseProfileJob(pair)).jobId, first.jobId);
  const retry = await createOrReuseProfileJob({ ...pair, retryAuthentication: true });
  assert.notEqual(retry.jobId, first.jobId);
  assert.equal(retry.status, 'queued');
  assert.equal(db.records.length, 1);
  assert.equal(db.records[0].completionResult, null);
  assert.equal(db.records[0].saveToken, null);
  assert.deepEqual(db.records[0].pageTranscriptRecorded, {});
  assert.equal(await getProfileJobForUser({ ...pair, jobId: first.jobId }), null);
  Object.assign(db.records[0], { status: 'draft_ready', completionResult: { saved: true } });
  assert.equal((await createOrReuseProfileJob({ ...pair, retryAuthentication: true })).jobId, retry.jobId);
});

test('explicit retry does not rerun an accepted nonpersistent review draft', async () => {
  const { options, db } = fixture();
  const first = await createOrReuseProfileJob(options);
  Object.assign(db.records[0], {
    status: 'draft_ready', completionResult: { saved: false },
    extractionDraft: { profile: {} },
  });
  assert.equal((await createOrReuseProfileJob({ ...options, retryAuthentication: true })).jobId, first.jobId);
});

test('completed chat response with no audited tools is distinguished from an unfinished MCP save', async () => {
  for (const count of [0, 3]) {
    const { options, db, advance } = fixture();
    const { jobId } = await createOrReuseProfileJob(options);
    await dispatchProfileJobById({ ...options, jobId });
    db.records[0].mcpActivity = { toolCallCount: count };
    const terminal = { ...options, fetchImpl: async () => Response.json({ jobId, status: 'completed', completionObserved: true }) };
    await dispatchDueProfileJobs(terminal);
    assert.equal(db.records[0].status, 'processing');
    advance(181_000);
    await dispatchDueProfileJobs(terminal);
    assert.equal(db.records[0].status, 'failed');
    assert.equal(db.records[0].safeErrorCode, count ? 'mcp_draft_not_saved' : 'mcp_tools_not_confirmed');
  }
});

test('duplicate completed acknowledgement does not terminate an in-flight MCP save', async () => {
  const { options, db } = fixture();
  const { jobId } = await createOrReuseProfileJob(options);
  await dispatchProfileJobById({ ...options, jobId, fetchImpl: async () => {
    db.records[0].progressStage = 'updating_profile';
    db.records[0].mcpActivity = { toolCallCount: 5 };
    return Response.json({ jobId, status: 'completed' });
  } });
  assert.equal(db.records[0].status, 'processing');
  assert.equal(db.records[0].progressStage, 'updating_profile');
  assert.equal(db.records[0].dispatchClaimToken, null);
});

test('late MCP tool activity after browser completion extends the grace and a verified save wins', async () => {
  const { options, db, advance } = fixture();
  const { jobId } = await createOrReuseProfileJob(options);
  await dispatchProfileJobById({ ...options, jobId });
  const terminal = { ...options, fetchImpl: async () => Response.json({jobId,status:'completed'}) };
  await dispatchDueProfileJobs(terminal);
  advance(170_000);
  db.records[0].mcpActivity = {toolCallCount: 7,lastToolAt:new Date(options.now())};
  advance(20_000);
  await dispatchDueProfileJobs(terminal);
  assert.equal(db.records[0].status,'processing');
  Object.assign(db.records[0],{status:'draft_ready',progressStage:'completed',completionResult:{saved:false},extractionDraft:{profile:{skills:['Excel']}}});
  advance(181_000);
  await dispatchDueProfileJobs(terminal);
  assert.equal(db.records[0].status,'draft_ready');
});
test('a duplicate terminal dispatch acknowledgement leaves the exact job open for late tools', async () => {
  const { options, db, advance } = fixture();
  const {jobId} = await createOrReuseProfileJob(options);
  const terminal = {...options,fetchImpl:async()=>Response.json({jobId,status:'completed'})};
  await dispatchProfileJobById({...terminal,jobId});
  assert.equal(db.records[0].status,'processing');
  assert.ok(db.records[0].workerTerminalObservedAt instanceof Date);
  advance(181_000);
  await dispatchDueProfileJobs(terminal);
  assert.equal(db.records[0].status,'failed');
});
