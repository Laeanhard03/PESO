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

test('creates one persistent named Sandbox and stores Chrome user data in its snapshot filesystem', async () => {
  const calls = { sandbox: [], fresh: 0, resume: 0 };
  const sandbox = fakeSandbox();
  const Sandbox = { async getOrCreate(options) {
    calls.sandbox.push(options);
    await options.onCreate(sandbox);
    return sandbox;
  } };
  const manager = createSandboxManager({
    Sandbox,
    env: { WORKER_CONTROL_SECRET: secret, WORKER_SANDBOX_NAME: 'peso-chatgpt', WORKER_PROFILE_DRIVE: 'legacy-drive-setting-is-ignored', JOBKONEK_MCP_URL: 'https://peso-jobkonek-preview.example/api/mcp/jobkonek-profile', JOBKONEK_MCP_SHARED_TOKEN: 'synthetic-shared-token-for-manager-tests-0123456789', JOBKONEK_MCP_VERCEL_BYPASS: 'deployment-preview-bypass-token-0123456789' },
    fetchImpl: readyFetch,
    bootstrapFresh: async (_instance, options) => { calls.fresh++; calls.freshOptions = options; },
    bootstrapResume: async () => { calls.resume++; },
    sleep: async () => {},
  });
  const result = await manager.ensureWorkerReady();
  assert.equal(calls.sandbox.length, 1);
  assert.equal(calls.sandbox[0].name, 'peso-chatgpt');
  assert.equal(calls.sandbox[0].region, 'sin1');
  assert.equal(calls.sandbox[0].persistent, true);
  assert.deepEqual(calls.sandbox[0].ports, [3099, 6080]);
  assert.equal(calls.sandbox[0].mounts, undefined);
  assert.equal(calls.sandbox[0].snapshotExpiration, 604800000);
  assert.deepEqual(calls.sandbox[0].keepLastSnapshots, { count: 1, expiration: 604800000, deleteEvicted: true });
  assert.equal(manager.config.profileStorage, 'sandbox-snapshot');
  assert.equal(calls.fresh, 1);
  assert.equal(calls.freshOptions.jobkonekMcpUrl, 'https://peso-jobkonek-preview.example/api/mcp/jobkonek-profile');
  assert.equal(calls.freshOptions.jobkonekMcpSharedToken, 'synthetic-shared-token-for-manager-tests-0123456789');
  assert.equal(calls.freshOptions.jobkonekMcpProtectionBypass, 'deployment-preview-bypass-token-0123456789');
  assert.equal(calls.resume, 0);
  assert.equal(result.status.ready, true);
});

test('restarts provider processes after an existing Sandbox resumes', async () => {
  const calls = { resume: 0 };
  const sandbox = fakeSandbox();
  const Sandbox = { async getOrCreate(options) {
    await options.onResume(sandbox);
    return sandbox;
  } };
  const manager = createSandboxManager({
    Sandbox,
    env: { WORKER_CONTROL_SECRET: secret, JOBKONEK_MCP_URL: 'https://peso-jobkonek-preview.example/api/mcp/jobkonek-profile', JOBKONEK_MCP_SHARED_TOKEN: 'synthetic-shared-token-for-manager-tests-0123456789', JOBKONEK_MCP_VERCEL_BYPASS: 'deployment-preview-bypass-token-0123456789' },
    fetchImpl: readyFetch,
    bootstrapFresh: noOpBootstrap,
    bootstrapResume: async (_instance, options) => { calls.resume++; calls.resumeOptions = options; },
    sleep: async () => {},
  });
  await manager.ensureWorkerReady();
  assert.equal(calls.resume, 1);
  assert.equal(calls.resumeOptions.jobkonekMcpUrl, 'https://peso-jobkonek-preview.example/api/mcp/jobkonek-profile');
  assert.equal(calls.resumeOptions.jobkonekMcpSharedToken, 'synthetic-shared-token-for-manager-tests-0123456789');
  assert.equal(calls.resumeOptions.jobkonekMcpProtectionBypass, 'deployment-preview-bypass-token-0123456789');
});

test('dispatches only after the hosted ChatGPT session is ready and forwards the scoped job', async () => {
  const sandbox = fakeSandbox();
  const seen = [];
  const Sandbox = { async getOrCreate(options) { await options.onCreate(sandbox); return sandbox; } };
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
    capabilityToken: 'job-scoped-capability-token-123456',
    instructions: 'Read resume and NSRP.',
  });
  assert.equal(result.status, 'queued');
  assert.equal(seen.length, 3);
  assert.match(seen[2].url, /\/v1\/jobs$/);
  assert.equal(seen[2].init.headers.Authorization, 'Bearer ' + secret);
  assert.equal(JSON.parse(seen[2].init.body).jobId, 'profile-1');
});

test('does not dispatch when ChatGPT is logged out or Thinking is unavailable', async () => {
  const sandbox = fakeSandbox();
  let jobPosted = false;
  const manager = createSandboxManager({
    Sandbox: { async getOrCreate(options) { await options.onCreate(sandbox); return sandbox; } },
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
    jobId: 'profile-2', capabilityToken: 'job-scoped-capability-token-123456', instructions: 'Read.'
  }), /not ready/i);
  assert.equal(jobPosted, false);
});
