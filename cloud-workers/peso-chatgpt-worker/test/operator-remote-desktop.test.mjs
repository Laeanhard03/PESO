import test from 'node:test';
import assert from 'node:assert/strict';
import { createOperatorRemoteDesktopHandlers } from '../src/operator-remote-desktop.mjs';

function harness() {
  return {
    statusCode: 0,
    headers: {},
    body: '',
    setHeader(name, value) { this.headers[name.toLowerCase()] = value; },
    writeHead(code, headers) {
      this.statusCode = code;
      for (const [key, value] of Object.entries(headers)) this.headers[key.toLowerCase()] = value;
    },
    end(body) { this.body = String(body); },
  };
}

const details = {
  url: 'https://sb-example.vercel.run/vnc.html?autoconnect=1&resize=remote',
  username: 'jobkonek-admin',
  password: 'one-time-viewer-password',
};

test('remote viewer handoff is GET-only and does not start on other methods', async () => {
  let opened = 0;
  const handlers = createOperatorRemoteDesktopHandlers({
    manager: {
      async openRemoteDesktopSession() { opened++; return details; },
      async closeRemoteDesktopSession() { return { closed: true }; },
    },
    env: { VERCEL_ENV: 'preview' },
  });
  const res = harness();
  await handlers.open({ method: 'POST' }, res);
  assert.equal(res.statusCode, 405);
  assert.equal(res.headers.allow, 'GET');
  assert.equal(opened, 0);
});

test('remote viewer handoff is disabled outside Preview', async () => {
  let opened = 0;
  const handlers = createOperatorRemoteDesktopHandlers({
    manager: {
      async openRemoteDesktopSession() { opened++; return details; },
      async closeRemoteDesktopSession() { return { closed: true }; },
    },
    env: { VERCEL_ENV: 'production' },
  });
  const res = harness();
  await handlers.open({ method: 'GET' }, res);
  assert.equal(res.statusCode, 404);
  assert.equal(opened, 0);
});

test('remote viewer credentials are presented only in a no-store Vercel-authenticated Preview page', async () => {
  let opened = 0;
  const handlers = createOperatorRemoteDesktopHandlers({
    manager: {
      async openRemoteDesktopSession() { opened++; return details; },
      async closeRemoteDesktopSession() { return { closed: true }; },
    },
    env: { VERCEL_ENV: 'preview' },
  });
  const res = harness();
  await handlers.open({ method: 'GET' }, res);
  assert.equal(res.statusCode, 200);
  assert.match(res.headers['content-type'], /text\/html/);
  assert.match(res.headers['cache-control'], /no-store/);
  assert.equal(res.headers['referrer-policy'], 'no-referrer');
  assert.equal(res.headers['x-frame-options'], 'DENY');
  assert.match(res.body, /one-time-viewer-password/);
  assert.match(res.body, /https:\/\/sb-example\.vercel\.run\/vnc\.html/);
  assert.equal(opened, 1);
});

test('remote viewer handoff escapes HTML-like credential text safely', async () => {
  const bad = { ...details, username: '<img src=x onerror=alert(1)>' };
  const handlers = createOperatorRemoteDesktopHandlers({
    manager: {
      async openRemoteDesktopSession() { return bad; },
      async closeRemoteDesktopSession() { return { closed: true }; },
    },
    env: { VERCEL_ENV: 'preview' },
  });
  const res = harness();
  await handlers.open({ method: 'GET' }, res);
  assert.equal(res.statusCode, 200);
  assert.equal(res.body.includes('<img'), false);
  assert.equal(res.body.includes('&lt;img src=x onerror=alert(1)&gt;'), true);
});

test('remote viewer handoff rejects an unexpected viewer origin', async () => {
  const bad = { ...details, url: 'https://evil.example/vnc.html' };
  const handlers = createOperatorRemoteDesktopHandlers({
    manager: {
      async openRemoteDesktopSession() { return bad; },
      async closeRemoteDesktopSession() { return { closed: true }; },
    },
    env: { VERCEL_ENV: 'preview' },
  });
  const res = harness();
  await handlers.open({ method: 'GET' }, res);
  assert.equal(res.statusCode, 503);
  assert.equal(res.body.includes('evil.example'), false);
});

test('remote desktop close is GET-only and confirms closure', async () => {
  let closed = 0;
  const handlers = createOperatorRemoteDesktopHandlers({
    manager: {
      async openRemoteDesktopSession() { return details; },
      async closeRemoteDesktopSession() { closed++; return { closed: true }; },
    },
    env: { VERCEL_ENV: 'preview' },
  });
  const res = harness();
  await handlers.close({ method: 'GET' }, res);
  assert.equal(res.statusCode, 200);
  assert.deepEqual(JSON.parse(res.body), { ok: true, closed: true });
  assert.equal(closed, 1);
});
