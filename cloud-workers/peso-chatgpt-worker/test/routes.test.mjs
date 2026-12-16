import test from 'node:test';
import assert from 'node:assert/strict';
import { createWorkerApi } from '../src/routes.mjs';

const serviceSecret = 'jobkonek-worker-service-secret-0123456789';
const adminSecret = 'jobkonek-worker-admin-secret-0123456789';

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

function req(method, authorization, body = undefined, query = undefined) {
  return { method, headers: { authorization }, body, query };
}

function makeApi(overrides = {}) {
  const calls = [];
  const manager = {
    async ensureSandboxRunning() {
      calls.push('wake');
      return { status: { authenticated: false, composerFound: false, thinkingEnabled: false, ready: false } };
    },
    async dispatchJob(job) {
      calls.push({ dispatch: job });
      return { jobId: job.jobId, status: 'queued', duplicate: false };
    },
    async getJobStatus(jobId) {
      calls.push({ status: jobId });
      if (jobId === 'missing') {
        const error = new Error('missing');
        error.status = 404;
        error.code = 'job_not_found';
        throw error;
      }
      return { jobId, status: 'completed', result: { type: 'job_result' } };
    },
    async openRemoteDesktopSession() {
      calls.push('remote-open');
      return { url: 'https://protected.example/vnc.html', username: 'jobkonek-admin', password: 'one-time-secret' };
    },
    async closeRemoteDesktopSession() {
      calls.push('remote-close');
      return { closed: true };
    },
    ...overrides,
  };
  const api = createWorkerApi({
    manager,
    env: { WORKER_SERVICE_SECRET: serviceSecret, WORKER_ADMIN_SECRET: adminSecret },
  });
  return { api, calls };
}

test('wake requires service authentication and reports a safe process state even before ChatGPT login', async () => {
  const { api, calls } = makeApi();
  const denied = responseHarness();
  await api.wake(req('POST', 'Bearer wrong'), denied);
  assert.equal(denied.code, 401);
  const ok = responseHarness();
  await api.wake(req('POST', 'Bearer ' + serviceSecret), ok);
  assert.equal(ok.code, 200);
  assert.equal(ok.body.processReady, true);
  assert.equal(ok.body.chatgpt.authenticated, false);
  assert.deepEqual(calls, ['wake']);
  assert.equal(ok.headers['cache-control'].includes('no-store'), true);
});

test('job dispatch validates the payload and calls only the service-authenticated worker', async () => {
  const { api, calls } = makeApi();
  const denied = responseHarness();
  await api.jobs(req('POST', 'Bearer ' + adminSecret, {
    jobId: 'job-1', capabilityToken: 'capability-12345678', instructions: 'Read a resume.',
  }), denied);
  assert.equal(denied.code, 401);

  const invalid = responseHarness();
  await api.jobs(req('POST', 'Bearer ' + serviceSecret, { jobId: '../other', instructions: 'Read.' }), invalid);
  assert.equal(invalid.code, 400);

  const legacy = responseHarness();
  await api.jobs(req('POST', 'Bearer ' + serviceSecret, {
    jobId: 'profile-job-legacy', capabilityToken: 'capability-token-for-one-job-123456', instructions: 'Read.'
  }), legacy);
  assert.equal(legacy.code, 400);

  const accepted = responseHarness();
  await api.jobs(req('POST', 'Bearer ' + serviceSecret, {
    jobId: 'profile-job-1',
    instructions: 'Read this jobseeker resume and NSRP form.',
  }), accepted);
  assert.equal(accepted.code, 202);
  assert.equal(accepted.body.jobId, 'profile-job-1');
  assert.deepEqual(calls, [{
    dispatch: {
      jobId: 'profile-job-1',
      instructions: 'Read this jobseeker resume and NSRP form.',
    },
  }]);
});

test('job status is service-authenticated and returns 404 for unknown jobs', async () => {
  const { api, calls } = makeApi();
  const ok = responseHarness();
  await api.jobStatus(req('GET', 'Bearer ' + serviceSecret, undefined, { jobId: 'profile-job-1' }), ok);
  assert.equal(ok.code, 200);
  assert.equal(ok.body.status, 'completed');
  assert.deepEqual(calls, [{ status: 'profile-job-1' }]);

  const missing = responseHarness();
  await api.jobStatus(req('GET', 'Bearer ' + serviceSecret, undefined, { jobId: 'missing' }), missing);
  assert.equal(missing.code, 404);
});

test('remote sign-in desktop is admin-only and responses are not cacheable', async () => {
  const { api, calls } = makeApi();
  const denied = responseHarness();
  await api.remoteLogin(req('POST', 'Bearer ' + serviceSecret), denied);
  assert.equal(denied.code, 401);

  const opened = responseHarness();
  await api.remoteLogin(req('POST', 'Bearer ' + adminSecret), opened);
  assert.equal(opened.code, 200);
  assert.equal(opened.body.remoteDesktop.password, 'one-time-secret');
  assert.equal(opened.headers['cache-control'].includes('no-store'), true);

  const closed = responseHarness();
  await api.remoteLoginClose(req('POST', 'Bearer ' + adminSecret), closed);
  assert.equal(closed.code, 200);
  assert.deepEqual(calls, ['remote-open', 'remote-close']);
});

test('background admission surfaces provider authorization and protects idle stop', async () => {
  const {api} = makeApi({
    dispatchJob: async () => { throw Object.assign(new Error(), {code:'chatgpt_login_required'}); },
    stopSandboxIfIdle: async () => ({stopped:true}),
  });
  const result = responseHarness();
  await api.jobs(req('POST', 'Bearer ' + serviceSecret, {jobId:'j', instructions:'Read.'}), result);
  assert.equal(result.code, 503);
  assert.equal(result.body.error, 'chatgpt_login_required');
  await api.idleStop(req('POST','Bearer wrong'), result);
  assert.equal(result.code, 401);
  await api.idleStop(req('POST','Bearer ' + serviceSecret), result);
  assert.equal(result.body.stopped, true);
});
