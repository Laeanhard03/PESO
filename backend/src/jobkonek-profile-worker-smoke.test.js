import test from 'node:test';
import assert from 'node:assert/strict';
import { createSyntheticWorkerSmokeHandler, SYNTHETIC_WORKER_JOB } from './jobkonek-profile-worker-smoke.js';

function recorder() {
  return {
    statusCode: 200, payload: null, headers: {},
    setHeader(name, value) { this.headers[name.toLowerCase()] = value; },
    status(code) { this.statusCode = code; return this; },
    json(value) { this.payload = value; return this; },
  };
}
const env = {
  VERCEL_ENV: 'preview',
  JOBKONEK_MCP_SYNTHETIC_MODE: '1',
  PESO_CHATGPT_WORKER_URL: 'https://worker.preview.example',
  PESO_CHATGPT_WORKER_SERVICE_SECRET: 'worker-service-secret-for-preview-tests-012345',
  PESO_CHATGPT_WORKER_VERCEL_BYPASS: 'worker-preview-bypass-secret-for-tests-012345',
  PESO_JOBKONEK_MCP_JOB_SECRET: 'jobkonek-capability-secret-for-preview-tests-012345',
};

test('synthetic worker smoke verifies protected dispatch, status and non-persistent MCP draft save', async () => {
  const calls = [];
  const handler = createSyntheticWorkerSmokeHandler({
    env,
    now: () => 1_800_000_000_000,
    sleep: async () => {},
    fetchImpl: async (url, options) => {
      calls.push({ url: String(url), options });
      if (String(url).endsWith('/api/jobs')) {
        const body = JSON.parse(options.body);
        assert.equal(body.jobId, SYNTHETIC_WORKER_JOB.jobId);
        assert.equal(typeof body.capabilityToken, 'string');
        assert.doesNotMatch(body.instructions, /capabilityToken|worker-service-secret|worker-preview-bypass/);
        return new Response(JSON.stringify({ status: 'queued' }), { status: 202 });
      }
      return new Response(JSON.stringify({
        jobId: SYNTHETIC_WORKER_JOB.jobId,
        status: 'completed',
        result: {
          fieldEvidence: [{ field: 'skills', pageNumber: 1 }],
          draftSave: { status: 'draft_ready', persisted: false, duplicate: false },
        },
      }), { status: 200 });
    },
  });
  const res = recorder();
  await handler({ method: 'GET' }, res);
  assert.equal(res.statusCode, 200);
  assert.equal(res.payload.ok, true);
  assert.equal(res.payload.syntheticOnly, true);
  assert.equal(res.payload.worker.draftSaveStatus, 'draft_ready');
  assert.equal(res.payload.worker.persisted, false);
  assert.equal(res.payload.worker.evidenceFieldCount, 1);
  assert.equal(calls.length, 3);
  assert.ok(String(calls[0].url).endsWith('/api/health'));
  for (const call of calls) {
    assert.equal(call.options.headers.Authorization, 'Bearer ' + env.PESO_CHATGPT_WORKER_SERVICE_SECRET);
    assert.equal(call.options.headers['x-vercel-protection-bypass'], env.PESO_CHATGPT_WORKER_VERCEL_BYPASS);
  }
  assert.doesNotMatch(JSON.stringify(res.payload), /worker-service-secret|worker-preview-bypass|capability/);
  assert.match(res.headers['cache-control'], /no-store/);
});

test('synthetic worker smoke refuses Production and non-GET requests', async () => {
  let calls = 0;
  const production = recorder();
  await createSyntheticWorkerSmokeHandler({
    env: { ...env, VERCEL_ENV: 'production' },
    fetchImpl: async () => { calls++; throw new Error('must not call'); },
  })({ method: 'GET' }, production);
  assert.equal(production.statusCode, 404);
  const method = recorder();
  await createSyntheticWorkerSmokeHandler({
    env, fetchImpl: async () => { calls++; throw new Error('must not call'); },
  })({ method: 'POST' }, method);
  assert.equal(method.statusCode, 405);
  assert.equal(calls, 0);
});

test('synthetic worker smoke fails closed when Preview service configuration is incomplete', async () => {
  let calls = 0;
  const res = recorder();
  await createSyntheticWorkerSmokeHandler({
    env: { ...env, PESO_CHATGPT_WORKER_VERCEL_BYPASS: '' },
    fetchImpl: async () => { calls++; throw new Error('must not call'); },
  })({ method: 'GET' }, res);
  assert.equal(res.statusCode, 503);
  assert.equal(res.payload.error, 'synthetic_worker_not_configured');
  assert.equal(calls, 0);
});
test('synthetic dispatch timeout is bounded and surfaced without raw error text', async () => {
  const originalTimeout = AbortSignal.timeout;
  const timeouts = [];
  AbortSignal.timeout = (ms) => {
    timeouts.push(ms);
    return originalTimeout(ms);
  };
  try {
    const handler = createSyntheticWorkerSmokeHandler({
      env,
      now: () => 1_800_000_000_000,
      sleep: async () => {},
      fetchImpl: async (url) => {
        if (String(url).endsWith('/api/jobs')) {
          return new Response(JSON.stringify({ status: 'queued' }), { status: 202 });
        }
        return new Response(JSON.stringify({
          status: 'completed',
          result: { draftSave: { status: 'draft_ready', persisted: false } },
        }), { status: 200 });
      },
    });
    const res = recorder();
    await handler({ method: 'GET' }, res);
    assert.equal(res.statusCode, 200);
    assert.deepEqual(timeouts, [5000, 25000, 4000]);
  } finally {
    AbortSignal.timeout = originalTimeout;
  }
});

test('synthetic dispatch failure exposes only a bounded error type and code', async () => {
  const failure = new TypeError('private endpoint detail must not be returned');
  failure.cause = { code: 'UND_ERR_CONNECT_TIMEOUT' };
  const handler = createSyntheticWorkerSmokeHandler({
    env,
    fetchImpl: async (url) => { if (String(url).endsWith('/api/health')) return new Response('{}', { status: 200 }); throw failure; },
  });
  const res = recorder();
  await handler({ method: 'GET' }, res);
  assert.equal(res.statusCode, 503);
  assert.equal(res.payload.error, 'synthetic_worker_unavailable');
  assert.equal(res.payload.dispatchStage, 'job_dispatch');
  assert.equal(res.payload.dispatchErrorType, 'TypeError');
  assert.equal(res.payload.dispatchErrorCode, 'UND_ERR_CONNECT_TIMEOUT');
  assert.doesNotMatch(JSON.stringify(res.payload), /private endpoint detail/);
});