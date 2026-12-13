import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createWorkerGateway } from '../src/worker-gateway.mjs';

const secret = 'worker-control-secret-for-tests-0123456789';

async function withServer(controller, run) {
  const server = createWorkerGateway({ controller, controlSecret: secret });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  try { await run('http://127.0.0.1:' + address.port); }
  finally { await new Promise((resolve) => server.close(resolve)); }
}

test('remote desktop visibility routes require the worker control bearer and call only show/hide', async () => {
  const calls = [];
  const controller = {
    window: {
      isDestroyed: () => false,
      show: () => calls.push('show'),
      hide: () => calls.push('hide'),
    },
    status: async () => ({}),
    complete: async () => ({ text: '{}' }),
  };
  await withServer(controller, async (base) => {
    const unauth = await fetch(base + '/v1/admin/remote-desktop/show', { method: 'POST' });
    assert.equal(unauth.status, 401);

    const show = await fetch(base + '/v1/admin/remote-desktop/show', {
      method: 'POST', headers: { Authorization: 'Bearer ' + secret },
    });
    assert.equal(show.status, 200);
    assert.deepEqual(await show.json(), { ok: true, visible: true });

    const hide = await fetch(base + '/v1/admin/remote-desktop/hide', {
      method: 'POST', headers: { Authorization: 'Bearer ' + secret },
    });
    assert.equal(hide.status, 200);
    assert.deepEqual(await hide.json(), { ok: true, visible: false });
  });
  assert.deepEqual(calls, ['show', 'hide']);
});
