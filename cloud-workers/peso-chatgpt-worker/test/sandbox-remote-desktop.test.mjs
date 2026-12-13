import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createSandboxManager } from '../src/sandbox-manager.mjs';

const secret = 'remote-worker-control-secret-0123456789';

test('opens an admin remote desktop with a one-time high-entropy credential and closes it on request', async () => {
  const commands = [];
  const requests = [];
  const sandbox = {
    domain: (port) => 'https://sandbox-' + port + '.example',
    async runCommand(options) {
      commands.push(options);
      return {};
    },
  };
  const ready = {
    status: 'ok', service: 'peso-chatgpt-sandbox-worker', authenticated: false, composerFound: false,
    thinkingEnabled: false, busy: false, ready: false, queueDepth: 0,
  };
  const manager = createSandboxManager({
    Sandbox: { async getOrCreate(options) {
      await options.onCreate(sandbox);
      return sandbox;
    } },
    Drive: { async getOrCreate() { return { name: 'profile-drive' }; } },
    env: { WORKER_CONTROL_SECRET: secret },
    bootstrapFresh: async () => {},
    bootstrapResume: async () => {},
    fetchImpl: async (url, init = {}) => {
      requests.push({ url: String(url), init });
      if (String(url).endsWith('/health')) {
        return { ok: true, status: 200, async json() { return ready; } };
      }
      if (String(url).includes('/vnc.html')) {
        return { ok: true, status: 200, async json() { return {}; } };
      }
      return { ok: true, status: 200, async json() { return { ok: true }; } };
    },
    sleep: async () => {},
  });

  const session = await manager.openRemoteDesktopSession();
  assert.match(session.url, /^https:\/\/sandbox-6080\.example\/vnc\.html/);
  assert.equal(session.username, 'jobkonek-admin');
  assert.equal(session.password.length >= 32, true);
  assert.equal(commands.length, 1);
  assert.equal(commands[0].detached, true);
  assert.equal(commands[0].env.PESO_REMOTE_DESKTOP_PASSWORD, session.password);
  assert.equal(String(commands[0].args.join(' ')).includes(session.password), false);

  const basicHeader = requests.find((item) => item.url.includes('/vnc.html'))?.init.headers.Authorization;
  assert.equal(basicHeader.startsWith('Basic '), true);
  const decoded = Buffer.from(basicHeader.slice(6), 'base64').toString('utf8');
  assert.equal(decoded, session.username + ':' + session.password);

  const closed = await manager.closeRemoteDesktopSession();
  assert.deepEqual(closed, { closed: true });
  assert.equal(commands.length, 2);
  assert.equal(commands[1].detached, undefined);
  assert.ok(requests.some((item) => item.url.endsWith('/v1/admin/remote-desktop/show')));
  assert.ok(requests.some((item) => item.url.endsWith('/v1/admin/remote-desktop/hide')));
});
