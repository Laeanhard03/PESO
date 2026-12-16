import test from 'node:test';
import assert from 'node:assert/strict';
import { createSandboxManager } from '../src/sandbox-manager.mjs';

const secret = 'sandbox-control-secret-for-tests-0123456789';

function fakeSandbox({ domain = () => 'https://worker-sandbox.example' } = {}) {
  return {
    domain,
    runCommand: async () => ({ exitCode: 0, stdout: async () => 'ok', stderr: async () => '' }),
  };
}

const readyFetch = async () => ({ ok: true, status: 200, async json() {
  return { status: 'ok', service: 'peso-chatgpt-sandbox-worker', authenticated: true, composerFound: true, thinkingEnabled: true, ready: true };
} });
const noOpBootstrap = async () => {};

test('concurrent cold callers resume only the named sandbox and retain one snapshot', async () => {
  const calls = [];
  const updates = [];
  const sandbox = { ...fakeSandbox(), update: async opts => updates.push(opts) };
  const manager = createSandboxManager({
    Sandbox: { async get(options) { calls.push(options); return sandbox; } },
    env: { WORKER_CONTROL_SECRET: secret }, fetchImpl: readyFetch,
    bootstrapFresh: assert.fail, bootstrapResume: noOpBootstrap,
  });
  await Promise.all([manager.ensureWorkerReady(), manager.ensureWorkerReady()]);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].name, 'peso-chatgpt-worker');
  assert.equal(calls[0].resume, true);
  assert.equal(calls[0].onCreate, undefined);
  assert.deepEqual(updates, [{ snapshotExpiration: 0,
    keepLastSnapshots: { count: 1, expiration: 0, deleteEvicted: true } }]);
});

test('passive status and idle checks never resume, and busy or uncertain workers are preserved', async () => {
  let state = 'stopped', depth = 1, stops = 0;
  const sandbox = { ...fakeSandbox(), currentSession: () => ({status: state}), stop: async () => stops++ };
  const manager = createSandboxManager({
    Sandbox: { async get(options) { assert.equal(options.resume, false); return sandbox; } },
    env: { WORKER_CONTROL_SECRET: secret }, bootstrapFresh: assert.fail, bootstrapResume: assert.fail,
    fetchImpl: async url => Response.json(url.endsWith('/health') ?
      { ready: true, busy: false, queueDepth: depth } : { jobId:'j', status:'running' }),
  });
  assert.equal((await manager.getJobStatus('j')).workerAvailable, false);
  assert.equal((await manager.stopSandboxIfIdle()).stopped, false);
  state = 'running';
  assert.equal((await manager.getJobStatus('j')).status, 'running');
  assert.equal((await manager.stopSandboxIfIdle()).stopped, false);
  depth = 0;
  sandbox.runCommand = async () => ({ exitCode: 1 });
  assert.equal((await manager.stopSandboxIfIdle()).reason, 'operator_session_active');
  sandbox.runCommand = async () => { throw new Error('unavailable'); };
  assert.equal((await manager.stopSandboxIfIdle()).stopped, false);
  sandbox.runCommand = async () => ({ exitCode: 0 });
  assert.equal((await manager.stopSandboxIfIdle()).stopped, true);
  assert.equal(stops, 1);
});

test('restarts provider processes after an existing Sandbox resumes', async () => {
  const calls = { resume: 0 };
  const sandbox = fakeSandbox();
  const Sandbox = { async get(options) {
    await options.onResume(sandbox);
    return sandbox;
  } };
  const manager = createSandboxManager({
    Sandbox,
    env: { WORKER_CONTROL_SECRET: secret },
    fetchImpl: readyFetch,
    bootstrapFresh: noOpBootstrap,
    bootstrapResume: async (_instance, options) => { calls.resume++; calls.resumeOptions = options; },
    sleep: async () => {},
  });
  await manager.ensureWorkerReady();
  assert.equal(calls.resume, 1);
  assert.equal(Object.hasOwn(calls.resumeOptions, 'jobkonekMcpUrl'), false);
});

test('dispatches only after the hosted ChatGPT session is ready and forwards the scoped job', async () => {
  const sandbox = fakeSandbox();
  const seen = [];
  const Sandbox = { async get(options) { return sandbox; } };
  const fetchImpl = async (url, init = {}) => {
    seen.push({ url: String(url), init });
    if (String(url).endsWith('/health')) {
      return { ok: true, status: 200, async json() {
        return { status: 'ok', service: 'peso-chatgpt-sandbox-worker', authenticated: true, composerFound: true, thinkingEnabled: true, ready: true };
      } };
    }
    return { ok: true, status: 202, async json() { return { jobId: 'profile-1', status: 'queued' }; } };
  };
  const manager = createSandboxManager({
    Sandbox,
    env: { WORKER_CONTROL_SECRET: secret },
    fetchImpl,
    bootstrapFresh: noOpBootstrap,
    bootstrapResume: noOpBootstrap,
    sleep: async () => {},
  });
  const result = await manager.dispatchJob({
    jobId: 'profile-1',
    instructions: 'Read resume and NSRP.',
  });
  assert.equal(result.status, 'queued');
  assert.equal(seen.length, 3);
  assert.match(seen[2].url, /\/v1\/jobs$/);
  assert.equal(seen[2].init.headers.Authorization, 'Bearer ' + secret);
  assert.deepEqual(JSON.parse(seen[2].init.body), { jobId: 'profile-1', instructions: 'Read resume and NSRP.' });
});

test('does not dispatch when ChatGPT is logged out or Thinking is unavailable', async () => {
  const sandbox = fakeSandbox();
  let jobPosted = false;
  const manager = createSandboxManager({
    Sandbox: { async get(options) { return sandbox; } },
    env: { WORKER_CONTROL_SECRET: secret },
    fetchImpl: async (url) => {
      if (String(url).endsWith('/health')) {
        return { ok: true, status: 200, async json() {
          return { status: 'ok', service: 'peso-chatgpt-sandbox-worker', authenticated: false, composerFound: false, thinkingEnabled: false, ready: false };
        } };
      }
      jobPosted = true;
      return { ok: true, status: 202, async json() { return {}; } };
    },
    bootstrapFresh: noOpBootstrap,
    bootstrapResume: noOpBootstrap,
    healthAttempts: 1,
    sleep: async () => {},
  });
  await assert.rejects(manager.dispatchJob({
    jobId: 'profile-2', instructions: 'Read.'
  }), /not ready/i);
  assert.equal(jobPosted, false);
});

test('retention policy rejection does not prevent recovery of the existing browser', async () => {
  let resumes = 0;
  const manager = createSandboxManager({
    Sandbox: { async get({ name, resume, onResume }) {
      assert.equal(name, 'peso-chatgpt-worker');
      assert.equal(resume, true);
      const instance = { ...fakeSandbox(), update: async () => { throw new Error('retention unavailable'); } };
      await onResume(instance);
      return instance;
    } },
    env: { WORKER_CONTROL_SECRET: secret }, fetchImpl: readyFetch,
    bootstrapFresh: assert.fail, bootstrapResume: async () => { resumes++; },
  });
  await manager.ensureWorkerReady();
  assert.equal(resumes, 1);
});
