import test from 'node:test';
import assert from 'node:assert/strict';
import { bootstrapFreshSandbox, bootstrapResumedSandbox } from '../src/sandbox-bootstrap.mjs';

const runtime = [{ path: '/vercel/sandbox/provider/main.cjs', content: Buffer.from('console.log("ready")') }];
const config = {
  controlSecret: 'bootstrap-control-secret-0123456789012345',
  profileDir: '/vercel/sandbox/peso-chatgpt-profile',
  userDataDir: '/vercel/sandbox/peso-chatgpt-profile/chrome-user-data',
  host: '0.0.0.0',
  port: 3099,
  display: ':99',
  jobkonekMcpUrl: 'https://peso-jobkonek-preview.example/api/mcp/jobkonek-profile',
  jobkonekMcpSharedToken: 'synthetic-shared-token-for-bootstrap-tests-0123456789',
  jobkonekMcpProtectionBypass: 'deployment-preview-bypass-token-0123456789',
};

function fakeSandbox() {
  const calls = { files: [], commands: [] };
  return {
    calls,
    async writeFiles(files) { calls.files.push(...files); },
    async runCommand(options) {
      calls.commands.push(options);
      return { exitCode: 0, stdout: async () => '', stderr: async () => '' };
    },
  };
}

test('fresh bootstrap copies only supplied runtime files, installs Chrome and Puppeteer, then starts Xvfb and the Node worker', async () => {
  const sandbox = fakeSandbox();
  await bootstrapFreshSandbox(sandbox, { ...config, runtimeFiles: runtime });
  assert.equal(sandbox.calls.files.length, 1);
  assert.equal(sandbox.calls.files[0].path, '/vercel/sandbox/provider/main.cjs');
  const commands = sandbox.calls.commands;
  assert.ok(commands.some((item) => String(item.args?.join(' ')).includes('apt-get update')));
  assert.ok(commands.some((item) => String(item.args?.join(' ')).includes('npm ci')));
  assert.ok(commands.some((item) => String(item.args?.join(' ')).includes('google-chrome-stable_current_amd64.deb')));
  assert.ok(commands.some((item) => String(item.args?.join(' ')).includes('puppeteer-core')));
  const start = commands.find((item) => String(item.args?.join(' ')).includes('node main.cjs'));
  assert.ok(start);
  assert.equal(start.detached, true);
  assert.equal(start.env.WORKER_CONTROL_SECRET, config.controlSecret);
  assert.equal(start.env.JOBKONEK_MCP_URL, config.jobkonekMcpUrl);
  assert.equal(start.env.JOBKONEK_MCP_SHARED_TOKEN, config.jobkonekMcpSharedToken);
  assert.equal(start.env.JOBKONEK_MCP_VERCEL_BYPASS, config.jobkonekMcpProtectionBypass);
  assert.equal(String(start.args.join(' ')).includes(config.jobkonekMcpSharedToken), false);
  assert.equal(String(start.args.join(' ')).includes(config.controlSecret), false);
});

test('resume bootstrap restarts only the per-session processes and reuses the persistent Sandbox filesystem', async () => {
  const sandbox = fakeSandbox();
  await bootstrapResumedSandbox(sandbox, config);
  assert.ok(sandbox.calls.files.some((item) => item.path === '/vercel/sandbox/provider/chrome-window.cjs'));
  assert.ok(sandbox.calls.files.some((item) => item.path === '/vercel/sandbox/provider/jobkonek-mcp-client.mjs'));
  assert.ok(sandbox.calls.files.every((item) => item.path.startsWith('/vercel/sandbox/provider/')));
  assert.equal(sandbox.calls.commands.length, 3);
  const start = sandbox.calls.commands[2];
  assert.equal(start.detached, true);
  assert.equal(start.env.PESO_CHATGPT_PROFILE_DIR, config.profileDir);
  assert.equal(start.env.PESO_CHATGPT_USER_DATA_DIR, config.userDataDir);
  assert.equal(start.env.JOBKONEK_MCP_URL, config.jobkonekMcpUrl);
  assert.equal(start.env.JOBKONEK_MCP_SHARED_TOKEN, config.jobkonekMcpSharedToken);
  assert.equal(start.env.JOBKONEK_MCP_VERCEL_BYPASS, config.jobkonekMcpProtectionBypass);
});

test('requires the persistent Sandbox profile path and control secret before starting processes', async () => {
  const sandbox = fakeSandbox();
  await assert.rejects(bootstrapResumedSandbox(sandbox, { ...config, controlSecret: '' }), /control secret/i);
  assert.equal(sandbox.calls.commands.length, 0);
});

test('fresh bootstrap bundles every module required by the hosted Chrome entry point', async () => {
  const sandbox = fakeSandbox();
  await bootstrapFreshSandbox(sandbox, config);
  const paths = sandbox.calls.files.map((item) => item.path);
  for (const required of [
    '/vercel/sandbox/provider/main.cjs',
    '/vercel/sandbox/provider/hosted-controller.cjs',
    '/vercel/sandbox/provider/chrome-window.cjs',
    '/vercel/sandbox/provider/auth.mjs',
    '/vercel/sandbox/provider/worker-gateway.mjs',
    '/vercel/sandbox/provider/jobkonek-mcp-client.mjs',
    '/vercel/sandbox/provider/runtime-config.mjs',
    '/vercel/sandbox/provider/thinking-mode.cjs',
    '/vercel/sandbox/provider/message-extraction.cjs',
    '/vercel/sandbox/provider/composer-readiness.cjs',
    '/vercel/sandbox/provider/text-insertion.cjs',
    '/vercel/sandbox/provider/composer-actions.cjs',
    '/vercel/sandbox/provider/websockify_auth.py',
    '/vercel/sandbox/provider/package-lock.json',
  ]) {
    assert.equal(paths.includes(required), true, 'missing runtime file: ' + required);
  }
});
test('resume bootstrap rejects relative paths so refreshed files cannot land outside the runtime directory', async () => {
  const sandbox = fakeSandbox();
  await assert.rejects(bootstrapResumedSandbox(sandbox, {
    ...config,
    runtimeFiles: [{ path: 'provider/hosted-controller.cjs', content: Buffer.from('stale-risk') }],
  }), /normalized absolute paths under \/vercel\/sandbox\/provider/i);
  assert.equal(sandbox.calls.commands.length, 0);
  assert.equal(sandbox.calls.files.length, 0);
});

test('rejects partial or insecure JobKonek MCP environment handoff before starting the provider', async () => {
  const sandbox = fakeSandbox();
  await assert.rejects(bootstrapResumedSandbox(sandbox, {
    ...config,
    jobkonekMcpUrl: 'http://jobkonek.example/mcp',
  }), /HTTPS|incomplete/i);
  await assert.rejects(bootstrapResumedSandbox(sandbox, {
    ...config,
    jobkonekMcpSharedToken: '',
  }), /incomplete/i);
  assert.equal(sandbox.calls.commands.length, 0);
  assert.equal(sandbox.calls.files.length, 0);
});