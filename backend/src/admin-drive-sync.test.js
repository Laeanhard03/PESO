import test from 'node:test';
import assert from 'node:assert/strict';

import {
  createDriveExcelSync,
  resolveDriveSyncConfig,
  shouldSyncAfterRequest,
  DRIVE_EXCEL_FILENAME,
} from './admin-drive-sync.js';

const ENV = {
  PESO_DRIVE_WEBAPP_URL: 'https://script.google.com/macros/s/abc/exec',
  PESO_DRIVE_SYNC_SECRET: 'shared-secret',
};

function okFetch(calls, result = {}) {
  return async (url, init) => {
    calls.push({ url, body: JSON.parse(init.body) });
    return new Response(JSON.stringify({
      ok: true, fileId: 'f1', fileUrl: 'https://drive/f1', folderUrl: 'https://drive/folder', ...result,
    }), { status: 200 });
  };
}

test('config requires both an Apps Script URL and a secret', () => {
  assert.equal(resolveDriveSyncConfig({}), null);
  assert.equal(resolveDriveSyncConfig({ PESO_DRIVE_WEBAPP_URL: ENV.PESO_DRIVE_WEBAPP_URL }), null);
  assert.equal(resolveDriveSyncConfig({ ...ENV, PESO_DRIVE_WEBAPP_URL: 'https://evil.example/exec' }), null);
  assert.deepEqual(resolveDriveSyncConfig(ENV), { url: ENV.PESO_DRIVE_WEBAPP_URL, secret: 'shared-secret' });
});

test('only successful data-changing requests trigger a sync', () => {
  assert.equal(shouldSyncAfterRequest('POST', '/api/profile/ensure', 200), true);
  assert.equal(shouldSyncAfterRequest('PUT', '/api/profile', 200), true);
  assert.equal(shouldSyncAfterRequest('PATCH', '/api/profile/onboarding', 200), true);
  assert.equal(shouldSyncAfterRequest('POST', '/api/applications', 201), true);
  assert.equal(shouldSyncAfterRequest('PATCH', '/api/admin/applications/abc/status', 200), true);
  assert.equal(shouldSyncAfterRequest('DELETE', '/api/admin/users/u1', 200), true);
  assert.equal(shouldSyncAfterRequest('DELETE', '/api/account/me', 200), true);

  assert.equal(shouldSyncAfterRequest('GET', '/api/profile', 200), false);
  assert.equal(shouldSyncAfterRequest('PUT', '/api/profile', 400), false);
  assert.equal(shouldSyncAfterRequest('POST', '/api/presence', 200), false);
  assert.equal(shouldSyncAfterRequest('POST', '/api/admin/applications/email-report', 200), false);
  assert.equal(shouldSyncAfterRequest('POST', '/api/admin/users/u1/resume-link', 200), false);
  assert.equal(shouldSyncAfterRequest('POST', '/api/admin/users/document-status', 200), false);
});

test('syncNow uploads the workbook and saves the Drive links', async () => {
  const calls = [];
  const saved = [];
  const sync = createDriveExcelSync({
    env: ENV,
    buildWorkbook: async () => Buffer.from('xlsx-bytes'),
    fetchImpl: okFetch(calls),
    saveStatus: async (status) => saved.push(status),
    now: () => new Date('2026-12-14T00:00:00Z'),
  });
  const result = await sync.syncNow();
  assert.equal(calls.length, 1);
  assert.equal(calls[0].body.secret, 'shared-secret');
  assert.equal(calls[0].body.filename, DRIVE_EXCEL_FILENAME);
  assert.equal(Buffer.from(calls[0].body.data, 'base64').toString(), 'xlsx-bytes');
  assert.equal(result.fileUrl, 'https://drive/f1');
  assert.equal(result.lastSyncedAt, '2026-12-14T00:00:00.000Z');
  assert.equal(saved[0].ok, true);
});

test('a rejected upload records the failure and throws', async () => {
  const saved = [];
  const sync = createDriveExcelSync({
    env: ENV,
    buildWorkbook: async () => Buffer.from('x'),
    fetchImpl: async () => new Response(JSON.stringify({ ok: false, error: 'unauthorized' }), { status: 200 }),
    saveStatus: async (status) => saved.push(status),
  });
  await assert.rejects(sync.syncNow(), { code: 'drive_sync_failed' });
  assert.equal(saved[0].ok, false);
  assert.equal(saved[0].lastError, 'unauthorized');
});

test('syncNow explains when Drive is not configured', async () => {
  const sync = createDriveExcelSync({ env: {}, buildWorkbook: async () => Buffer.from('x') });
  assert.equal(sync.enabled(), false);
  assert.equal(sync.schedule(), null);
  await assert.rejects(sync.syncNow(), { code: 'drive_sync_not_configured' });
});

test('a burst of changes becomes a single upload', async () => {
  const calls = [];
  const kept = [];
  const sync = createDriveExcelSync({
    env: ENV,
    delayMs: 10,
    buildWorkbook: async () => Buffer.from('x'),
    fetchImpl: okFetch(calls),
    waitUntil: (promise) => kept.push(promise),
  });
  const first = sync.schedule();
  sync.schedule();
  sync.schedule();
  await first;
  assert.equal(calls.length, 1);
  assert.equal(kept.length, 3);
});

test('emailWorkbook asks the Apps Script to send the Excel', async () => {
  const calls = [];
  const sync = createDriveExcelSync({
    env: ENV,
    buildWorkbook: async () => Buffer.from('x'),
    fetchImpl: async (url, init) => {
      calls.push(JSON.parse(init.body));
      return new Response(JSON.stringify({ ok: true, recipient: 'pesoprototype@gmail.com' }), { status: 200 });
    },
  });
  const result = await sync.emailWorkbook({
    workbook: Buffer.from('xlsx'), subject: 'S', text: 'T', filename: 'r.xlsx',
  });
  assert.equal(calls[0].action, 'email');
  assert.equal(calls[0].secret, 'shared-secret');
  assert.equal(Buffer.from(calls[0].data, 'base64').toString(), 'xlsx');
  assert.equal(result.recipient, 'pesoprototype@gmail.com');
});

test('emailWorkbook reports a Google refusal', async () => {
  const sync = createDriveExcelSync({
    env: ENV,
    fetchImpl: async () => new Response(JSON.stringify({ ok: false, error: 'quota' }), { status: 200 }),
  });
  await assert.rejects(
    sync.emailWorkbook({ workbook: Buffer.from('x'), subject: 'S', text: 'T', filename: 'r.xlsx' }),
    { code: 'drive_email_failed' },
  );
});
