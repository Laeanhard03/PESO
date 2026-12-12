import assert from 'node:assert/strict';
import { after, before, beforeEach, describe, test } from 'node:test';
import express from 'express';

import { DEFAULT_PESO_DESK, installPesoDeskRoutes, sanitizePesoDesk } from './peso-desk.js';

let saved = null;
let role = 'admin';
const db = {
  collection: () => ({
    findOne: async () => (saved ? structuredClone(saved) : null),
    updateOne: async (_filter, update) => { saved = { ...(saved || {}), ...update.$set }; return { matchedCount: 1 }; },
  }),
};

let server;
let base;
before(async () => {
  const app = express();
  app.use(express.json());
  installPesoDeskRoutes(app, {
    getDb: () => db,
    requireAuth: (req, res, next) => (req.get('authorization') === 'Bearer test'
      ? ((req.user = { uid: 'admin-uid', role }), next())
      : res.status(401).json({ ok: false })),
    requireAdmin: (req, res, next) => (req.user.role === 'admin' ? next() : res.status(403).json({ ok: false })),
    requireMongo: (_req, _res, next) => next(),
    now: () => new Date('2026-12-07T01:00:00.000Z'),
  });
  await new Promise((resolve) => { server = app.listen(0, '127.0.0.1', resolve); });
  base = 'http://127.0.0.1:' + server.address().port;
});
after(() => new Promise((resolve) => server.close(resolve)));
beforeEach(() => { saved = null; role = 'admin'; });

const call = (method, path, body, auth = true) => fetch(base + path, {
  method,
  headers: { 'content-type': 'application/json', ...(auth ? { authorization: 'Bearer test' } : {}) },
  body: body === undefined ? undefined : JSON.stringify(body),
}).then(async (res) => ({ status: res.status, body: await res.json() }));

const valid = { name: 'PESO Walk-in & LRA Desk', location: 'Ground Flr, New Municipal Hall', days: [5, 1, 2, 2],
  opensAt: '08:30', closesAt: '16:00', mode: 'schedule', notice: 'Closed on Dec 8 (holiday).' };

describe('PESO desk details', () => {
  test('job seekers see the current desk details before any edit', async () => {
    const res = await call('GET', '/api/public/peso-desk', undefined, false);
    assert.equal(res.status, 200);
    assert.equal(res.body.desk.location, DEFAULT_PESO_DESK.location);
    assert.deepEqual(res.body.desk.days, [1, 2, 3, 4, 5]);
  });

  test('only admins can change them, and job seekers then see the change', async () => {
    assert.equal((await call('PUT', '/api/admin/peso-desk', valid, false)).status, 401);
    role = 'jobseeker';
    assert.equal((await call('PUT', '/api/admin/peso-desk', valid)).status, 403);
    role = 'admin';
    const saved = await call('PUT', '/api/admin/peso-desk', valid);
    assert.equal(saved.status, 200);
    assert.deepEqual(saved.body.desk.days, [1, 2, 5]);
    const pub = await call('GET', '/api/public/peso-desk', undefined, false);
    assert.equal(pub.body.desk.location, 'Ground Flr, New Municipal Hall');
    assert.equal(pub.body.desk.notice, 'Closed on Dec 8 (holiday).');
    assert.equal(pub.body.desk.opensAt, '08:30');
  });

  test('rejects unclear or unsafe values', () => {
    for (const bad of [
      { ...valid, name: '' },
      { ...valid, days: [] },
      { ...valid, days: [0] },
      { ...valid, opensAt: '8am' },
      { ...valid, closesAt: '08:00' },
      { ...valid, mode: 'maybe' },
      { ...valid, notice: '<script>' },
      { ...valid, location: 'x'.repeat(161) },
    ]) {
      assert.throws(() => sanitizePesoDesk(bad), { name: 'PesoDeskError' }, JSON.stringify(bad));
    }
  });

  test('a bad save answers 400 with a clear message', async () => {
    const res = await call('PUT', '/api/admin/peso-desk', { ...valid, closesAt: '07:00' });
    assert.equal(res.status, 400);
    assert.equal(res.body.message, 'Closing time must be later than opening time.');
  });
});
