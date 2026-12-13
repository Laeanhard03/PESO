import test from 'node:test';
import assert from 'node:assert/strict';
import { createOperatorWakeHandler } from '../src/operator-wake.mjs';
import { createSandboxManager } from '../src/sandbox-manager.mjs';

const controlSecret = 'sandbox-control-secret-for-operator-wake-tests-0123456789';

function responseHarness() {
  return {
    code: 0,
    headers: {},
    body: undefined,
    setHeader(name, value) { this.headers[name.toLowerCase()] = value; },
    status(code) { this.code = code; return this; },
    json(value) { this.body = value; return this; },
    writeHead(code, headers) { this.code = code; this.headers = { ...this.headers, ...headers }; },
    end(body) { this.body = JSON.parse(String(body)); },
  };
}

function readyStatus(overrides = {}) {
  return {
    authenticated: true,
    composerFound: true,
    thinkingEnabled: true,
    busy: false,
    ready: true,
    queueDepth: 0,
    ...overrides,
  };
}

test('operator wake is GET-only and does not touch the worker for other methods', async () => {
  let calls = 0;
  const handler = createOperatorWakeHandler({
    manager: { async ensureWorkerReady() { calls++; return { status: readyStatus() }; } },
    env: { VERCEL_ENV: 'preview' },
  });
  const res = responseHarness();
  await handler({ method: 'POST' }, res);
  assert.equal(res.code, 405);
  assert.equal(res.headers.allow, 'GET');
  assert.deepEqual(res.body, { error: 'method_not_allowed' });
  assert.equal(calls, 0);
});

test('operator wake is unavailable outside Vercel Preview', async () => {
  let calls = 0;
  const handler = createOperatorWakeHandler({
    manager: { async ensureWorkerReady() { calls++; return { status: readyStatus() }; } },
    env: { VERCEL_ENV: 'production' },
  });
  const res = responseHarness();
  await handler({ method: 'GET' }, res);
  assert.equal(res.code, 404);
  assert.equal(calls, 0);
});

test('Preview operator wake verifies the complete ChatGPT readiness contract and exposes no controls', async () => {
  const calls = [];
  const handler = createOperatorWakeHandler({
    manager: {
      async ensureWorkerReady() { calls.push('ensure-ready'); return { status: readyStatus({ queueDepth: 2 }) }; },
      async dispatchJob() { calls.push('dispatch'); },
      async getJobStatus() { calls.push('job-status'); },
    },
    env: { VERCEL_ENV: 'preview' },
  });
  const res = responseHarness();
  await handler({ method: 'GET' }, res);
  assert.equal(res.code, 200);
  assert.equal(res.body.ok, true);
  assert.equal(res.body.workerReady, true);
  assert.deepEqual(res.body.chatgpt, readyStatus({ queueDepth: 2 }));
  assert.deepEqual(Object.keys(res.body), ['ok', 'workerReady', 'chatgpt']);
  assert.deepEqual(calls, ['ensure-ready']);
  assert.match(res.headers['cache-control'], /no-store/);
  assert.equal(res.headers['x-robots-tag'], 'noindex, nofollow');
  assert.equal(JSON.stringify(res.body).includes('https://'), false);
});

test('Preview operator wake refuses an incomplete readiness response', async () => {
  const handler = createOperatorWakeHandler({
    manager: { async ensureWorkerReady() { return { status: readyStatus({ thinkingEnabled: false, ready: false }) }; } },
    env: { VERCEL_ENV: 'preview' },
  });
  const res = responseHarness();
  await handler({ method: 'GET' }, res);
  assert.equal(res.code, 503);
  assert.equal(res.body.error, 'chatgpt_provider_not_ready');
  assert.equal(res.body.chatgpt.thinkingEnabled, false);
  assert.equal(res.body.chatgpt.ready, false);
});

test('Preview operator wake returns only allowlisted error codes and hides provider exception text', async () => {
  const failure = Object.assign(new Error('sensitive internal detail'), { code: 'chatgpt_login_required' });
  const handler = createOperatorWakeHandler({
    manager: { async ensureWorkerReady() { throw failure; }, getLastStatus() { return readyStatus({ authenticated: false, ready: false }); } },
    env: { VERCEL_ENV: 'preview' },
  });
  const res = responseHarness();
  await handler({ method: 'GET' }, res);
  assert.equal(res.code, 503);
  assert.equal(res.body.error, 'chatgpt_login_required');
  assert.equal(JSON.stringify(res.body).includes('sensitive internal detail'), false);
});

test('concurrent manager wake checks coalesce into one named Sandbox resume/bootstrap', async () => {
  let sandboxCalls = 0;
  let resumeCalls = 0;
  let releaseBootstrap;
  const bootstrapGate = new Promise((resolve) => { releaseBootstrap = resolve; });
  const sandbox = {
    domain: () => 'https://worker-sandbox.example',
    runCommand: async () => ({ exitCode: 0 }),
  };
  const manager = createSandboxManager({
    Sandbox: {
      async getOrCreate(options) {
        sandboxCalls++;
        await options.onResume(sandbox);
        return sandbox;
      },
    },
    env: { WORKER_CONTROL_SECRET: controlSecret },
    fetchImpl: async () => ({
      ok: true,
      status: 200,
      async json() {
        return {
          status: 'ok',
          service: 'peso-chatgpt-sandbox-worker',
          authenticated: true,
          composerFound: true,
          thinkingEnabled: true,
          busy: false,
          ready: true,
          queueDepth: 0,
        };
      },
    }),
    bootstrapFresh: async () => {},
    bootstrapResume: async () => { resumeCalls++; await bootstrapGate; },
    sleep: async () => {},
  });

  const first = manager.ensureWorkerReady();
  const second = manager.ensureWorkerReady();
  releaseBootstrap();
  const [a, b] = await Promise.all([first, second]);
  assert.equal(sandboxCalls, 1);
  assert.equal(resumeCalls, 1);
  assert.equal(a.status.ready, true);
  assert.equal(b.status.ready, true);
});
