import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createWorkerGateway } from '../src/worker-gateway.mjs';
import { createWorkerGateway as createRuntimeWorkerGateway } from '../runtime/provider/worker-gateway.mjs';
import { createJobkonekMcpClient } from '../src/jobkonek-mcp-client.mjs';
import { createJobkonekMcpClient as createRuntimeJobkonekMcpClient } from '../runtime/provider/jobkonek-mcp-client.mjs';

const secret = 'worker-control-secret-for-tests-0123456789';

async function withServer(options, run, gatewayFactory = createWorkerGateway) {
  const controller = {
    status: async () => ({}),
    complete: async () => ({ text: JSON.stringify({ type: 'job_result', jobId: 'unused' }) }),
    ...options.controller,
  };
  const server = gatewayFactory({ jobkonekMcp: { endpoint: 'https://jobkonek.test/api/mcp/jobkonek-profile', sharedToken: 'test-jobkonek-shared-token-01234567890123456789' }, jobkonekMcpClientFactory: defaultMcpFactory, ...options, controller, controlSecret: secret });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  try {
    await run('http://127.0.0.1:' + address.port);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

const defaultMcpFactory = ({ capabilityToken }) => ({
  async collectEvidence(jobId) {
    return {
      jobId,
      supplementalFormEvidence: 'Synthetic education: Senior High School.',
      documents: [{ documentId: 'synthetic-doc-1', fileName: 'synthetic-resume.pdf', mimeType: 'application/pdf', category: 'resume_pdf' }],
      pages: [{ documentId: 'synthetic-doc-1', fileName: 'synthetic-resume.pdf', pageNumber: 1, pageCount: 1, extractedText: 'Skills: Microsoft Excel.', ocrConfidence: 0.99, redactedRegions: 0 }],
      pageCoverage: [{ documentId: 'synthetic-doc-1', pageCount: 1, pagesRead: 1 }],
    };
  },
  async saveDraft(jobId, draft) {
    return { status: 'draft_ready', persisted: true, syntheticOnly: false, conflicts: draft.conflicts.length, duplicate: false, goMiniAi: 'not_requested' };
  },
});
const auth = { Authorization: 'Bearer ' + secret, 'Content-Type': 'application/json' };

test('health reports only safe provider readiness and no secrets', async () => {
  await withServer({
    controller: { status: async () => ({
      loggedIn: true, composerFound: true, busy: false,
      thinkControls: [{ tag: 'button', text: 'Think', pressed: 'true' }],
      url: 'https://chatgpt.com/c/secret-conversation',
    }) },
  }, async (base) => {
    const response = await fetch(base + '/health');
    const body = await response.json();
    assert.equal(response.status, 200);
    assert.equal(body.authenticated, true);
    assert.equal(body.thinkingEnabled, true);
    assert.equal(body.ready, true);
    assert.equal(JSON.stringify(body).includes('secret-conversation'), false);
    assert.equal(JSON.stringify(body).includes(secret), false);
  });
});

test('rejects job submission without a valid control bearer token', async () => {
  await withServer({}, async (base) => {
    const response = await fetch(base + '/v1/jobs', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ jobId: 'job-1', capabilityToken: 'capability-1', instructions: 'Parse documents.' }),
    });
    assert.equal(response.status, 401);
  });
});

test('rejects malformed job payloads and over-sized requests', async () => {
  await withServer({ maxBodyBytes: 128 }, async (base) => {
    const invalid = await fetch(base + '/v1/jobs', {
      method: 'POST', headers: auth, body: JSON.stringify({ jobId: '', capabilityToken: 'x', instructions: '' }),
    });
    assert.equal(invalid.status, 400);
    const oversized = await fetch(base + '/v1/jobs', {
      method: 'POST', headers: auth, body: JSON.stringify({
        jobId: 'job-1', capabilityToken: 'x'.repeat(80), instructions: 'p'.repeat(500),
      }),
    });
    assert.equal(oversized.status, 413);
  });
});

test('processes accepted jobs serially and treats duplicate job ids idempotently', async () => {
  const active = [];
  const started = [];
  const finished = [];
  const prompts = [];
  let releaseFirst;
  const firstGate = new Promise((resolve) => { releaseFirst = resolve; });
  const controller = {
    async status() {
      return { loggedIn: true, composerFound: true, busy: false,
        thinkControls: [{ tag: 'button', text: 'Think', pressed: 'true' }] };
    },
    async complete(prompt) {
      prompts.push(prompt);
      const jobId = prompt.match(/JOB_ID: (.+)/)?.[1];
      active.push(jobId);
      started.push(jobId);
      if (jobId === 'job-1') await firstGate;
      active.splice(active.indexOf(jobId), 1);
      finished.push(jobId);
      return { text: JSON.stringify({ type: 'job_result', jobId, profile: { skills: ['Excel'] }, fieldEvidence: [{ field: 'skills', documentId: 'synthetic-doc-1', pageNumber: 1, quote: 'Microsoft Excel' }], conflicts: [] }) };
    },
  };
  const saved = [];
  await withServer({ controller, onJobResult: async (result) => { saved.push(result); } }, async (base) => {
    const post = (jobId) => fetch(base + '/v1/jobs', {
      method: 'POST', headers: auth,
      body: JSON.stringify({ jobId, capabilityToken: 'scoped-capability-' + jobId, instructions: 'Read this user profile.' }),
    });
    const r1 = await post('job-1');
    const r2 = await post('job-2');
    const duplicate = await post('job-1');
    assert.equal(r1.status, 202);
    assert.equal(r2.status, 202);
    assert.equal(duplicate.status, 200);
    assert.deepEqual(started, ['job-1']);
    assert.equal(active.length, 1);
    releaseFirst();
    const deadline = Date.now() + 3000;
    while (finished.length < 2 && Date.now() < deadline) await new Promise((resolve) => setTimeout(resolve, 10));
    assert.deepEqual(started, ['job-1', 'job-2']);
    assert.deepEqual(finished, ['job-1', 'job-2']);
    assert.equal(saved.length, 2);
    assert.match(prompts[0], /JOB_ID: job-1/);
    assert.match(prompts[0], /Microsoft Excel/);
    assert.doesNotMatch(prompts.join('\n'), /JOB_CAPABILITY|scoped-capability-job-/);
    assert.equal(saved[0].result.profile.skills[0], 'Excel');
    assert.equal(saved[0].draftSave.status, 'draft_ready');
  });
});

test('native account-side MCP mode sends only job ID and instructions and never reads or saves documents in the worker', async () => {
  const prompts = [];
  let workerMcpCalls = 0;
  let resultCallbacks = 0;
  const controller = {
    status: async () => ({}),
    async complete(prompt) {
      prompts.push(prompt);
      return { text: 'JobKonek accepted the extraction draft.' };
    },
  };
  await withServer({
    controller,
    nativeAccountMcp: true,
    jobkonekMcp: undefined,
    jobkonekMcpClientFactory: () => {
      workerMcpCalls += 1;
      throw new Error('native mode must not initialize a worker-side MCP client');
    },
    onJobResult: async () => { resultCallbacks += 1; },
  }, async (base) => {
    const response = await fetch(base + '/v1/jobs', {
      method: 'POST',
      headers: auth,
      body: JSON.stringify({
        jobId: 'native-mcp-synthetic-1',
        instructions: 'Read the authorized synthetic resume and NSRP through @JobKonek.',
      }),
    });
    assert.equal(response.status, 202);

    let status;
    const deadline = Date.now() + 3000;
    while (Date.now() < deadline) {
      status = await (await fetch(base + '/v1/jobs/native-mcp-synthetic-1', { headers: auth })).json();
      if (status.status === 'completed' || status.status === 'failed') break;
      await new Promise((resolve) => setTimeout(resolve, 10));
    }

    assert.equal(status.status, 'completed');
    assert.equal(status.result, undefined);
    assert.equal(status.completionObserved, true);
    assert.equal(workerMcpCalls, 0);
    assert.equal(resultCallbacks, 0);
    assert.equal(prompts.length, 1);
    assert.match(prompts[0], /JOB_ID: native-mcp-synthetic-1/);
    assert.match(prompts[0], /TASK_INSTRUCTIONS_JSON:/);
    assert.match(prompts[0], /PESO JobKonek Cloud Worker/);
    assert.doesNotMatch(prompts[0], /synthetic-resume-private-canary|REDACTED_MCP_EVIDENCE_JSON|base64|data:image/i);

    const capRejected = await fetch(base + '/v1/jobs', {
      method: 'POST',
      headers: auth,
      body: JSON.stringify({
        jobId: 'native-mcp-capability-rejected',
        capabilityToken: 'must-not-enter-native-worker-payload-0123456789',
        instructions: 'Use @JobKonek.',
      }),
    });
    assert.equal(capRejected.status, 400);
  });
});

test('bundled runtime native account-side mode also sends no document evidence to ChatGPT', async () => {
  const prompts = [];
  let workerMcpCalls = 0;
  const controller = {
    status: async () => ({}),
    async complete(prompt) {
      prompts.push(prompt);
      return { text: 'JobKonek accepted the extraction draft.' };
    },
  };
  await withServer({
    controller,
    nativeAccountMcp: true,
    jobkonekMcp: undefined,
    jobkonekMcpClientFactory: () => {
      workerMcpCalls += 1;
      throw new Error('native mode must not initialize a worker-side MCP client');
    },
  }, async (base) => {
    const response = await fetch(base + '/v1/jobs', {
      method: 'POST', headers: auth,
      body: JSON.stringify({ jobId: 'runtime-native-mcp-1', instructions: 'Read via @JobKonek.' }),
    });
    assert.equal(response.status, 202);
    let status;
    const deadline = Date.now() + 3000;
    while (Date.now() < deadline) {
      status = await (await fetch(base + '/v1/jobs/runtime-native-mcp-1', { headers: auth })).json();
      if (status.status === 'completed' || status.status === 'failed') break;
      await new Promise((resolve) => setTimeout(resolve, 10));
    }
    assert.equal(status.status, 'completed');
    assert.equal(status.result, undefined);
    assert.equal(workerMcpCalls, 0);
    assert.match(prompts[0], /JOB_ID: runtime-native-mcp-1/);
    assert.equal(status.completionObserved, true);
    assert.doesNotMatch(prompts[0], /REDACTED_MCP_EVIDENCE_JSON|base64|data:image/i);
  }, createRuntimeWorkerGateway);
});

test('reports an expired ChatGPT login as needs_authentication instead of a generic failure', async () => {
  const controller = {
    status: async () => ({ loggedIn: true, composerFound: true, busy: false,
      thinkControls: [{ tag: 'button', text: 'Think', pressed: 'true' }] }),
    async complete() {
      throw Object.assign(new Error('ChatGPT session expired.'), { code: 'chatgpt_login_required' });
    },
  };
  await withServer({ controller }, async (base) => {
    const accepted = await fetch(base + '/v1/jobs', {
      method: 'POST', headers: auth,
      body: JSON.stringify({ jobId: 'auth-expired-1', capabilityToken: 'scoped-capability-auth-123456', instructions: 'Read the profile.' }),
    });
    assert.equal(accepted.status, 202);
    let status;
    const deadline = Date.now() + 3000;
    while (Date.now() < deadline) {
      const response = await fetch(base + '/v1/jobs/auth-expired-1', { headers: auth });
      status = await response.json();
      if (status.status === 'needs_authentication') break;
      await new Promise((resolve) => setTimeout(resolve, 20));
    }
    assert.equal(status.status, 'needs_authentication');
    assert.equal(status.errorCode, 'chatgpt_login_required');
  });
});
test('bundled Chrome runtime also preserves the needs_authentication state', async () => {
  const controller = {
    status: async () => ({ loggedIn: true, composerFound: true, busy: false,
      thinkControls: [{ tag: 'button', text: 'Think', pressed: 'true' }] }),
    async complete() {
      throw Object.assign(new Error('ChatGPT sign-in is required.'), { code: 'chatgpt_login_required' });
    },
  };
  const server = createRuntimeWorkerGateway({ jobkonekMcp: { endpoint: 'https://jobkonek.test/api/mcp/jobkonek-profile', sharedToken: 'test-jobkonek-shared-token-01234567890123456789' }, jobkonekMcpClientFactory: defaultMcpFactory, controller, controlSecret: secret });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const base = 'http://127.0.0.1:' + server.address().port;
  try {
    const accepted = await fetch(base + '/v1/jobs', {
      method: 'POST', headers: auth,
      body: JSON.stringify({ jobId: 'runtime-auth-1', capabilityToken: 'scoped-capability-runtime-123456', instructions: 'Read the profile.' }),
    });
    assert.equal(accepted.status, 202);
    let status;
    const deadline = Date.now() + 3000;
    while (Date.now() < deadline) {
      const response = await fetch(base + '/v1/jobs/runtime-auth-1', { headers: auth });
      status = await response.json();
      if (status.status === 'needs_authentication') break;
      await new Promise((resolve) => setTimeout(resolve, 20));
    }
    assert.equal(status.status, 'needs_authentication');
    assert.equal(status.errorCode, 'chatgpt_login_required');
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
test('rejects JobKonek job dispatch when the MCP connection is not configured', async () => {
  const controller = { status: async () => ({}), complete: async () => ({ text: '' }) };
  const server = createWorkerGateway({ controller, controlSecret: secret });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const base = 'http://127.0.0.1:' + server.address().port;
  try {
    const response = await fetch(base + '/v1/jobs', {
      method: 'POST',
      headers: auth,
      body: JSON.stringify({ jobId: 'mcp-missing-1', capabilityToken: 'scoped-capability-missing-12345', instructions: 'Read this profile.' }),
    });
    assert.equal(response.status, 503);
    assert.equal((await response.json()).error, 'jobkonek_mcp_not_configured');
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
test('worker failure status exposes only an allowlisted pipeline stage and error type', async () => {
  await withServer({
    jobkonekMcpClientFactory: () => {
      const error = new Error('private synthetic test detail must not be returned');
      error.providerStage = 'fresh_chat_wait_empty_conversation';
      throw error;
    },
    controller: {
      status: async () => ({ loggedIn: true, composerFound: true, busy: false,
        thinkControls: [{ tag: 'button', text: 'Think', pressed: 'true' }] }),
      complete: async () => { throw new Error('must_not_reach_chatgpt'); },
    },
  }, async (base) => {
    const accepted = await fetch(base + '/v1/jobs', {
      method: 'POST',
      headers: auth,
      body: JSON.stringify({
        jobId: 'job-stage-test',
        capabilityToken: 'scoped-capability-stage-test-12345',
        instructions: 'Synthetic-only stage test.',
      }),
    });
    assert.equal(accepted.status, 202);
    let status = {};
    const deadline = Date.now() + 2000;
    while (Date.now() < deadline) {
      const response = await fetch(base + '/v1/jobs/job-stage-test', { headers: auth });
      status = await response.json();
      if (status.status === 'failed') break;
      await new Promise((resolve) => setTimeout(resolve, 10));
    }
    assert.equal(status.status, 'failed');
    assert.equal(status.errorCode, 'worker_job_failed');
    assert.equal(status.errorStage, 'mcp_client_init');
    assert.equal(status.errorProviderStage, 'fresh_chat_wait_empty_conversation');
    assert.equal(status.errorType, 'Error');
    assert.doesNotMatch(JSON.stringify(status), /private synthetic test detail/);
  });
});
test('worker status returns only an allowlisted hosted ChatGPT controller stage', async () => {
  await withServer({
    controller: {
      status: async () => ({ loggedIn: true, composerFound: true, busy: false,
        thinkControls: [{ tag: 'button', text: 'Think', pressed: 'true' }] }),
      complete: async () => {
        const error = new Error('private controller failure detail');
        error.providerStage = 'send_prompt';
        throw error;
      },
    },
  }, async (base) => {
    const accepted = await fetch(base + '/v1/jobs', {
      method: 'POST', headers: auth,
      body: JSON.stringify({
        jobId: 'job-provider-stage-test',
        capabilityToken: 'scoped-capability-provider-stage-12345',
        instructions: 'Synthetic-only controller stage test.',
      }),
    });
    assert.equal(accepted.status, 202);
    let status = {};
    const deadline = Date.now() + 2000;
    while (Date.now() < deadline) {
      status = await (await fetch(base + '/v1/jobs/job-provider-stage-test', { headers: auth })).json();
      if (status.status === 'failed') break;
      await new Promise((resolve) => setTimeout(resolve, 10));
    }
    assert.equal(status.status, 'failed');
    assert.equal(status.errorStage, 'chatgpt_completion');
    assert.equal(status.errorProviderStage, 'send_prompt');
    assert.doesNotMatch(JSON.stringify(status), /private controller failure detail/);
  });
});

test('worker status rejects an unrecognized hosted ChatGPT controller stage', async () => {
  await withServer({
    controller: {
      status: async () => ({ loggedIn: true, composerFound: true, busy: false,
        thinkControls: [{ tag: 'button', text: 'Think', pressed: 'true' }] }),
      complete: async () => {
        const error = new Error('private controller detail');
        error.providerStage = 'private/path/prompt';
        throw error;
      },
    },
  }, async (base) => {
    await fetch(base + '/v1/jobs', {
      method: 'POST', headers: auth,
      body: JSON.stringify({
        jobId: 'job-provider-stage-invalid-test',
        capabilityToken: 'scoped-capability-provider-invalid-12345',
        instructions: 'Synthetic-only controller stage test.',
      }),
    });
    let status = {};
    const deadline = Date.now() + 2000;
    while (Date.now() < deadline) {
      status = await (await fetch(base + '/v1/jobs/job-provider-stage-invalid-test', { headers: auth })).json();
      if (status.status === 'failed') break;
      await new Promise((resolve) => setTimeout(resolve, 10));
    }
    assert.equal(status.status, 'failed');
    assert.equal(status.errorProviderStage, null);
    assert.doesNotMatch(JSON.stringify(status), /private controller detail/);
  });
});

for (const [gatewayName, gatewayFactory, clientFactory] of [
  ['source gateway', createWorkerGateway, createJobkonekMcpClient],
  ['bundled runtime gateway', createRuntimeWorkerGateway, createRuntimeJobkonekMcpClient],
]) {
  test(gatewayName + ' + actual MCP client completes a synthetic two-page job and saves a non-persistent draft', async () => {
    const jobId = 'job-synthetic-e2e-two-page';
    const documentId = 'doc-synthetic-e2e-001';
    const sharedToken = 'synthetic-shared-token-for-integration-test-0123456789';
    const capabilityToken = 'synthetic-per-job-capability-for-integration-test-0123456789';
    const protectionBypass = 'synthetic-preview-bypass-only';
    const rpcCalls = [];
    const savedDrafts = [];
    const callbacks = [];

    const fetchImpl = async (url, options) => {
      assert.equal(new URL(url).pathname, '/api/mcp/jobkonek-profile');
      assert.equal(options.method, 'POST');
      assert.equal(options.headers.Authorization, 'Bearer ' + sharedToken);
      assert.equal(options.headers['X-JobKonek-Capability'], capabilityToken);
      assert.equal(options.headers['x-vercel-protection-bypass'], protectionBypass);
      const request = JSON.parse(options.body);
      rpcCalls.push({ method: request.method, params: request.params || null });
      assert.doesNotMatch(JSON.stringify(request.params || {}), /synthetic-shared-token|synthetic-per-job-capability|synthetic-preview-bypass/);

      if (request.method === 'notifications/initialized') return new Response(null, { status: 202 });
      if (request.method === 'initialize') {
        return new Response(JSON.stringify({ jsonrpc: '2.0', id: request.id, result: { protocolVersion: '2025-03-26', capabilities: { tools: {} }, serverInfo: { name: 'jobkonek-synthetic', version: 'test' } } }), { status: 200, headers: { 'Content-Type': 'application/json' } });
      }
      if (request.method === 'tools/list') {
        return new Response(JSON.stringify({ jsonrpc: '2.0', id: request.id, result: { tools: [
          'jobkonek_get_profile_job_context',
          'jobkonek_list_profile_documents',
          'jobkonek_read_profile_document_pages',
          'jobkonek_save_profile_extraction_draft',
        ].map((name) => ({ name, inputSchema: { type: 'object', properties: { jobId: { type: 'string' } } } })) } }), { status: 200, headers: { 'Content-Type': 'application/json' } });
      }
      if (request.method !== 'tools/call') throw new Error('Unexpected MCP method: ' + request.method);
      const { name, arguments: args } = request.params;
      assert.equal(args.jobId, jobId);
      if (name === 'jobkonek_get_profile_job_context') {
        return new Response(JSON.stringify({ jsonrpc: '2.0', id: request.id, result: { content: [{ type: 'text', text: JSON.stringify({ jobId, supplementalFormEvidence: 'Synthetic applicant form: education level is Senior High School.' }) }] } }), { status: 200, headers: { 'Content-Type': 'application/json' } });
      }
      if (name === 'jobkonek_list_profile_documents') {
        return new Response(JSON.stringify({ jsonrpc: '2.0', id: request.id, result: { content: [{ type: 'text', text: JSON.stringify([{ documentId, fileName: 'synthetic-two-page-resume.pdf', mimeType: 'application/pdf', category: 'resume_pdf' }]) }] } }), { status: 200, headers: { 'Content-Type': 'application/json' } });
      }
      if (name === 'jobkonek_read_profile_document_pages') {
        assert.equal(args.documentId, documentId);
        assert.equal(args.pageCount, 1);
        const pageNumber = args.pageStart;
        assert.ok(pageNumber === 1 || pageNumber === 2);
        const page = {
          documentId,
          fileName: 'synthetic-two-page-resume.pdf',
          pageNumber,
          pageCount: 2,
          extractedText: pageNumber === 1
            ? 'SYNTHETIC PAGE 1: Applicant skills include Microsoft Excel.'
            : 'SYNTHETIC PAGE 2: Applicant education is Senior High School.',
          ocrConfidence: 0.99,
          redactedRegions: 1,
        };
        return new Response(JSON.stringify({ jsonrpc: '2.0', id: request.id, result: { content: [{ type: 'text', text: JSON.stringify(page) }] } }), { status: 200, headers: { 'Content-Type': 'application/json' } });
      }
      if (name === 'jobkonek_save_profile_extraction_draft') {
        savedDrafts.push(args);
        return new Response(JSON.stringify({ jsonrpc: '2.0', id: request.id, result: { content: [{ type: 'text', text: JSON.stringify({ status: 'draft_ready', persisted: false, conflicts: args.conflicts.length, duplicate: false, goMiniAi: 'not_requested' }) }] } }), { status: 200, headers: { 'Content-Type': 'application/json' } });
      }
      throw new Error('Unexpected JobKonek MCP tool: ' + name);
    };

    const controller = {
      status: async () => ({ loggedIn: true, composerFound: true, busy: false, thinkControls: [{ tag: 'button', text: 'Think', pressed: 'true' }] }),
      async complete(prompt) {
        assert.match(prompt, new RegExp('JOB_ID: ' + jobId));
        assert.match(prompt, /SYNTHETIC PAGE 1: Applicant skills include Microsoft Excel/);
        assert.match(prompt, /SYNTHETIC PAGE 2: Applicant education is Senior High School/);
        assert.match(prompt, /pageCoverage/);
        assert.doesNotMatch(prompt, /synthetic-shared-token|synthetic-per-job-capability|synthetic-preview-bypass/);
        return { text: JSON.stringify({
          type: 'job_result',
          jobId,
          profile: { skills: ['Microsoft Excel'], education: 'Senior High School' },
          fieldEvidence: [
            { field: 'skills', documentId, pageNumber: 1, quote: 'Applicant skills include Microsoft Excel' },
            { field: 'education', documentId, pageNumber: 2, quote: 'Applicant education is Senior High School' },
          ],
          conflicts: [],
        }) };
      },
    };

    const server = gatewayFactory({
      controller,
      controlSecret: secret,
      jobkonekMcp: { endpoint: 'https://jobkonek.synthetic.test/api/mcp/jobkonek-profile', sharedToken, protectionBypass },
      jobkonekMcpClientFactory: (config) => clientFactory({ ...config, fetchImpl }),
      onJobResult: async (value) => { callbacks.push(value); },
    });
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const base = 'http://127.0.0.1:' + server.address().port;
    try {
      const accepted = await fetch(base + '/v1/jobs', {
        method: 'POST',
        headers: auth,
        body: JSON.stringify({ jobId, capabilityToken, instructions: 'Read this synthetic applicant profile and cite each field.' }),
      });
      assert.equal(accepted.status, 202);
      assert.equal((await accepted.json()).status, 'queued');

      let status = {};
      const deadline = Date.now() + 3000;
      while (Date.now() < deadline) {
        status = await (await fetch(base + '/v1/jobs/' + jobId, { headers: auth })).json();
        if (status.status === 'completed' || status.status === 'failed' || status.status === 'needs_authentication') break;
        await new Promise((resolve) => setTimeout(resolve, 10));
      }

      assert.equal(status.status, 'completed', JSON.stringify(status));
      assert.equal(status.result.profile.skills[0], 'Microsoft Excel');
      assert.equal(status.result.profile.education, 'Senior High School');
      assert.equal(status.result.fieldEvidence.length, 2);
      assert.equal(status.result.draftSave.status, 'draft_ready');
      assert.equal(status.result.draftSave.persisted, false);
      assert.equal(status.result.draftSave.syntheticOnly, true);
      assert.equal(status.result.draftSave.duplicate, false);
      assert.equal(savedDrafts.length, 1);
      assert.equal(savedDrafts[0].profile.education, 'Senior High School');
      assert.equal(savedDrafts[0].fieldEvidence.length, 2);
      assert.equal(callbacks.length, 1);
      assert.equal(callbacks[0].jobId, jobId);
      assert.equal(callbacks[0].draftSave.persisted, false);

      const toolNames = rpcCalls.filter((call) => call.method === 'tools/call').map((call) => call.params.name);
      assert.deepEqual(toolNames, [
        'jobkonek_get_profile_job_context',
        'jobkonek_list_profile_documents',
        'jobkonek_read_profile_document_pages',
        'jobkonek_read_profile_document_pages',
        'jobkonek_save_profile_extraction_draft',
      ]);
      const pageRequests = rpcCalls.filter((call) => call.params?.name === 'jobkonek_read_profile_document_pages');
      assert.deepEqual(pageRequests.map((call) => call.params.arguments.pageStart), [1, 2]);
    } finally {
      await new Promise((resolve) => server.close(resolve));
    }
  });
}
