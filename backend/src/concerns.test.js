import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import { ObjectId } from 'mongodb';
import { installConcernRoutes, validateConcernInput, publicConcern } from './concerns.js';

function matches(row, filter) {
  return Object.entries(filter).every(([key, cond]) => {
    if (key === '$or') return cond.some((part) => matches(row, part));
    const value = row[key];
    if (cond && typeof cond === 'object' && !(cond instanceof ObjectId) && !(cond instanceof Date)) {
      if ('$gte' in cond) return value >= cond.$gte;
      if ('$gt' in cond) return value > cond.$gt;
    }
    return String(value) === String(cond);
  });
}

function fakeCollection() {
  const rows = [];
  return {
    rows,
    async createIndex() {},
    async countDocuments(filter) { return rows.filter((row) => matches(row, filter)).length; },
    async insertOne(doc) { const _id = new ObjectId(); rows.push({ ...doc, _id }); return { insertedId: _id }; },
    find(filter) {
      let list = rows.filter((row) => matches(row, filter));
      const cursor = {
        sort() { list = [...list].reverse(); return cursor; },
        limit(n) { list = list.slice(0, n); return cursor; },
        async toArray() { return list.map((row) => ({ ...row })); },
      };
      return cursor;
    },
    async findOneAndUpdate(filter, update) {
      const row = rows.find((item) => matches(item, filter));
      if (!row) return null;
      Object.assign(row, update.$set);
      return { ...row };
    },
  };
}

async function setup() {
  const concerns = fakeCollection();
  const notices = [];
  const app = express();
  app.use(express.json());
  const requireAuth = (req, res, next) => {
    const token = req.get('authorization') || '';
    if (token === 'admin') req.user = { uid: 'admin-1', admin: true };
    else if (token.startsWith('user-')) req.user = { uid: token, email: token + '@example.test' };
    else return res.status(401).json({ ok: false });
    return next();
  };
  const requireAdmin = (req, res, next) => (req.user.admin ? next() : res.status(403).json({ ok: false }));
  installConcernRoutes({
    app, requireAuth, requireAdmin, requireMongo: (_req, _res, next) => next(),
    db: () => ({ collection: () => concerns }),
    usersCollection: () => ({ findOne: async ({ uid }) => ({ uid, firstName: 'Juan', lastName: 'Dela Cruz', barangay: 'San Jose' }) }),
    notifier: { notify: async (notice) => { notices.push(notice); return true; } },
  });
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  const base = 'http://127.0.0.1:' + server.address().port;
  const call = async (path, { token, method = 'GET', body } = {}) => {
    const response = await fetch(base + path, {
      method, headers: { 'content-type': 'application/json', ...(token ? { authorization: token } : {}) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, body: await response.json() };
  };
  return { call, concerns, notices, close: () => new Promise((resolve) => server.close(resolve)) };
}

test('concern input is validated', () => {
  assert.equal(validateConcernInput({ topic: 'nope', message: 'long enough message' }).error, 'invalid_concern_topic');
  assert.equal(validateConcernInput({ topic: 'other', message: 'short' }).error, 'concern_message_too_short');
  assert.equal(validateConcernInput({ topic: 'other', message: 'x'.repeat(2001) }).error, 'concern_message_too_long');
  const ok = validateConcernInput({ topic: 'job_match', message: '  I have no job match yet.  ', jobTitle: 'Clerk' });
  assert.deepEqual(ok, { topic: 'job_match', message: 'I have no job match yet.', jobTitle: 'Clerk' });
  assert.equal(publicConcern({ status: 'weird' }).status, 'open');
});

test('job seeker sends a concern, sees only their own, admin replies and resolves', async () => {
  const t = await setup();
  try {
    assert.equal((await t.call('/api/concerns', { method: 'POST', body: {} })).status, 401);
    const sent = await t.call('/api/concerns', { token: 'user-a', method: 'POST',
      body: { topic: 'job_match', message: 'Wala pa akong job match, ano po ang gagawin ko?' } });
    assert.equal(sent.status, 201);
    assert.equal(sent.body.concern.status, 'open');
    assert.equal(t.notices.length, 1);
    assert.equal(t.notices[0].kind, 'concern');
    await t.call('/api/concerns', { token: 'user-b', method: 'POST',
      body: { topic: 'account', message: 'Another user concern here.' } });

    const mine = await t.call('/api/concerns', { token: 'user-a' });
    assert.equal(mine.body.concerns.length, 1);
    assert.equal(mine.body.concerns[0].uid, undefined, 'no uid in the job seeker view');

    assert.equal((await t.call('/api/admin/concerns', { token: 'user-a' })).status, 403);
    const all = await t.call('/api/admin/concerns', { token: 'admin' });
    assert.equal(all.body.concerns.length, 2);
    assert.equal(all.body.counts.open, 2);
    assert.equal(all.body.concerns.find((c) => c.uid === 'user-a').applicantName, 'Juan Dela Cruz');

    const id = sent.body.concern.id;
    assert.equal((await t.call('/api/admin/concerns/' + id, { token: 'admin', method: 'PATCH', body: {} })).status, 400);
    assert.equal((await t.call('/api/admin/concerns/' + id, { token: 'admin', method: 'PATCH',
      body: { resolved: 'yes' } })).status, 400);
    const replied = await t.call('/api/admin/concerns/' + id, { token: 'admin', method: 'PATCH',
      body: { reply: 'I-update po ang inyong resume para makita ang mga trabaho.', resolved: true } });
    assert.equal(replied.status, 200);
    assert.equal(replied.body.concern.status, 'resolved');
    const after = await t.call('/api/concerns', { token: 'user-a' });
    assert.match(after.body.concerns[0].reply, /resume/);
    assert.equal((await t.call('/api/admin/concerns/' + new ObjectId(), { token: 'admin', method: 'PATCH',
      body: { resolved: true } })).status, 404);
  } finally { await t.close(); }
});

test('a job seeker can send at most 5 concerns a day', async () => {
  const t = await setup();
  try {
    for (let i = 0; i < 5; i += 1) {
      const r = await t.call('/api/concerns', { token: 'user-a', method: 'POST',
        body: { topic: 'other', message: 'Concern number ' + i + ' here.' } });
      assert.equal(r.status, 201);
    }
    const blocked = await t.call('/api/concerns', { token: 'user-a', method: 'POST',
      body: { topic: 'other', message: 'One too many concerns.' } });
    assert.equal(blocked.status, 429);
  } finally { await t.close(); }
});
