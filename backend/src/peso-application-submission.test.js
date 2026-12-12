import assert from 'node:assert/strict';
import { test } from 'node:test';
import express from 'express';
import { ObjectId } from 'mongodb';
import { PDFDocument, StandardFonts } from 'pdf-lib';

import {
  applicantDetails, buildPesoApplicationEmail, fileNamePart, installPesoSubmissionRoutes,
  isUsablePdf, publicSubmission, resolvePesoSubmissionConfig, STALE_SENDING_MS,
} from './peso-application-submission.js';

const PDF = Buffer.from('%PDF-1.7\n' + 'x'.repeat(400) + '\n%%EOF\n', 'latin1');
const ENV = {
  PESO_SMTP_USER: 'jobkonek.sender@example.test', PESO_SMTP_PASS: 'app-password',
  PESO_RECIPIENT_EMAIL: 'peso.inbox@example.test',
};

test('config needs sender credentials and a recipient from env', () => {
  assert.throws(() => resolvePesoSubmissionConfig({}), { code: 'email_not_configured' });
  assert.throws(() => resolvePesoSubmissionConfig({ ...ENV, PESO_RECIPIENT_EMAIL: '' }), { code: 'email_not_configured' });
  const config = resolvePesoSubmissionConfig(ENV);
  assert.equal(config.to, 'peso.inbox@example.test');
  assert.equal(config.fromAddress, 'jobkonek.sender@example.test');
  assert.equal(config.secure, true);
});

test('only complete PDFs count', () => {
  assert.equal(isUsablePdf(PDF), true);
  assert.equal(isUsablePdf(Buffer.from('%PDF-1.7 short')), false);
  assert.equal(isUsablePdf(Buffer.from('PK' + 'x'.repeat(400) + '%%EOF')), false);
  assert.equal(isUsablePdf(Buffer.from('%PDF-1.7' + 'x'.repeat(400))), false); // cut off
  assert.equal(isUsablePdf(null), false);
});

test('name and phone come from the saved NSRP form, email from the account', () => {
  const details = applicantDetails({
    displayName: 'acct name', phoneNumber: '0999',
    pesoFormData: { entries: [
      { label: 'Surname', value: 'DELA CRUZ' }, { label: 'First name', value: 'JUAN' },
      { label: 'Middle name or N/A', value: 'N/A' }, { label: 'Cellphone number', value: '0917 123 4567' },
    ] },
  }, { email: 'Juan@Example.test' });
  assert.deepEqual(details, { fullName: 'Juan Dela Cruz', email: 'juan@example.test', phone: '0917 123 4567' });
  assert.equal(fileNamePart('Juan Dela Cruz'), 'Juan_Dela_Cruz');
  assert.equal(fileNamePart('José Ñuñez\r\nBcc: x'), 'Jose_Nunez_Bcc_x');
});

test('email has the subject format, the details table and escaped values', () => {
  const email = buildPesoApplicationEmail({
    applicant: { fullName: 'Ana <b>Reyes</b>', email: 'ana@example.test', phone: '0917' },
    jobTitle: 'Office Clerk', employer: 'ABC', matchScore: 73.4, date: new Date('2026-12-08T02:00:00Z'),
  });
  assert.equal(email.subject, 'Job Application – Ana <b>Reyes</b> – Office Clerk');
  assert.match(email.html, /Ana &lt;b&gt;Reyes&lt;\/b&gt;/);
  assert.doesNotMatch(email.html, /<b>Reyes/);
  for (const label of ['Name', 'Email', 'Contact Number', 'Job Applied For', 'Match Percentage', 'Date']) {
    assert.match(email.html, new RegExp('>' + label + '<'));
    assert.match(email.text, new RegExp('^' + label + ': ', 'm'));
  }
  assert.match(email.text, /Match Percentage: 73%/);
  assert.match(email.text, /RA 10173/);
  assert.match(email.text, /December 8, 2026/);
  assert.doesNotMatch(email.html, /<img/i);
});

test('a send that never finished shows as failed so it can be retried', () => {
  const old = new Date(Date.now() - STALE_SENDING_MS - 1000);
  assert.equal(publicSubmission({ pesoSubmission: { status: 'sending', attemptedAt: old } }).status, 'failed');
  assert.equal(publicSubmission({ pesoSubmission: { status: 'sending', attemptedAt: new Date() } }).status, 'sending');
  assert.equal(publicSubmission({}).status, 'not_sent');
});

// ---- Routes, with a small in-memory Mongo stand-in ----

function get(record, path) {
  return path.split('.').reduce((value, key) => value?.[key], record);
}
function matchesFilter(record, filter) {
  return Object.entries(filter).every(([key, cond]) => {
    if (key === '$or') return cond.some((part) => matchesFilter(record, part));
    const value = get(record, key);
    if (cond instanceof ObjectId) return String(value) === String(cond);
    if (cond && typeof cond === 'object' && !(cond instanceof Date)) {
      if ('$exists' in cond) return (value !== undefined) === cond.$exists;
      if ('$in' in cond) return cond.$in.includes(value);
      if ('$lt' in cond) return value instanceof Date && value < cond.$lt;
    }
    return value === cond;
  });
}
function setPath(record, path, value) {
  const keys = path.split('.');
  let target = record;
  for (const key of keys.slice(0, -1)) target = target[key] ??= {};
  target[keys.at(-1)] = value;
}
function collection(rows) {
  return {
    rows,
    async findOne(filter) {
      const row = rows.find((item) => matchesFilter(item, filter));
      return row ? { ...row, pesoSubmission: structuredClone(row.pesoSubmission) } : null;
    },
    find(filter) {
      let list = rows.filter((row) => matchesFilter(row, filter));
      const cursor = { sort() { list = [...list].reverse(); return cursor; }, async toArray() { return list; } };
      return cursor;
    },
    async updateOne(filter, update) {
      const row = rows.find((item) => matchesFilter(item, filter));
      if (!row) return { matchedCount: 0 };
      for (const [path, value] of Object.entries(update.$set || {})) setPath(row, path, value);
      for (const [path, value] of Object.entries(update.$inc || {})) setPath(row, path, (get(row, path) || 0) + value);
      for (const [path, value] of Object.entries(update.$push || {})) {
        setPath(row, path, [...(get(row, path) || []), ...value.$each].slice(value.$slice));
      }
      return { matchedCount: 1 };
    },
  };
}

function harness({ files: fileRows, sendMail, env = ENV } = {}) {
  const jobId = new ObjectId();
  const appId = new ObjectId();
  const otherAppId = new ObjectId();
  const blobs = new Map();
  const fileList = fileRows ?? [
    { category: 'resume_builder', bytes: PDF }, { category: 'nsrp_form', bytes: PDF },
  ];
  const files = fileList.map((item, index) => {
    const _id = new ObjectId();
    blobs.set(String(_id), item.bytes);
    return { _id, length: item.bytes.length, uploadDate: new Date(2026, 0, index + 1),
      metadata: { ownerUid: item.owner || 'seeker', category: item.category, mimeType: item.mimeType || 'application/pdf' } };
  });
  const applications = collection([
    { _id: appId, uid: 'seeker', jobId: String(jobId), jobTitle: 'Office Clerk', employer: 'ABC', status: 'submitted' },
    { _id: otherAppId, uid: 'someone-else', jobId: String(jobId), jobTitle: 'Office Clerk', status: 'submitted' },
  ]);
  const users = collection([{ uid: 'seeker', pesoFormData: { entries: [
    { label: 'First name', value: 'JUAN' }, { label: 'Surname', value: 'CRUZ' },
    { label: 'Cellphone number', value: '0917' }] } }]);
  const sent = [];
  const db = {
    collection(name) {
      if (name === 'profileArtifacts.files') return collection(files);
      if (name === 'jobPostings') return collection([{ _id: jobId, title: 'Office Clerk', company: 'ABC' }]);
      throw new Error('unexpected ' + name);
    },
  };
  const state = { db, bucket: { async *openDownloadStream(id) { yield blobs.get(String(id)); } } };
  const app = express();
  app.use(express.json());
  const requireAuth = (req, _res, next) => {
    req.user = { uid: req.get('x-uid') || 'seeker', email: 'juan@example.test', name: 'Juan' };
    next();
  };
  installPesoSubmissionRoutes({
    app, requireAuth, requireMongo: (_req, _res, next) => next(), state,
    usersCollection: () => users, applicationsCollection: () => applications,
    matchScoreFor: async () => 73, env,
    mailer: { createTransport: () => ({ sendMail: async (message) => {
      sent.push(message);
      return sendMail ? sendMail(message) : { messageId: '<m1@example.test>', accepted: [ENV.PESO_RECIPIENT_EMAIL] };
    } }) },
  });
  return { app, appId, otherAppId, applications, sent };
}

async function withServer(app, run) {
  const server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  const base = 'http://127.0.0.1:' + server.address().port;
  const call = async (path, { method = 'GET', body, uid } = {}) => {
    const response = await fetch(base + path, { method,
      headers: { 'content-type': 'application/json', ...(uid ? { 'x-uid': uid } : {}) },
      body: body ? JSON.stringify(body) : undefined });
    return { status: response.status, body: await response.json() };
  };
  try { await run(call); } finally { server.close(); }
}

test('preview, confirm, send once, then refuse a second send', async () => {
  const h = harness();
  await withServer(h.app, async (call) => {
    const preview = await call('/api/applications/' + h.appId + '/peso-submission');
    assert.equal(preview.status, 200);
    assert.equal(preview.body.ready, true);
    assert.equal(preview.body.submission.status, 'not_sent');
    assert.equal(preview.body.preview.subject, 'Job Application – Juan Cruz – Office Clerk');
    assert.deepEqual(preview.body.attachments.map((a) => a.fileName), ['Juan_Cruz_Resume.pdf', 'Juan_Cruz_PESO_Form.pdf']);

    assert.equal((await call('/api/applications/' + h.appId + '/peso-submission', { method: 'POST', body: {} })).status, 400);

    const [first, second] = await Promise.all([
      call('/api/applications/' + h.appId + '/peso-submission', { method: 'POST', body: { confirm: true } }),
      call('/api/applications/' + h.appId + '/peso-submission', { method: 'POST', body: { confirm: true } }),
    ]);
    const statuses = [first.status, second.status].sort();
    assert.deepEqual(statuses, [200, 409]);
    assert.equal(h.sent.length, 1);
    const message = h.sent[0];
    assert.deepEqual(message.from, { name: 'Juan Cruz via JobKonek', address: ENV.PESO_SMTP_USER });
    assert.deepEqual(message.replyTo, { name: 'Juan Cruz', address: 'juan@example.test' });
    assert.equal(message.to.address, ENV.PESO_RECIPIENT_EMAIL);
    assert.deepEqual(message.attachments.map((a) => a.filename), ['Juan_Cruz_Resume.pdf', 'Juan_Cruz_PESO_Form.pdf']);
    assert.ok(message.attachments.every((a) => a.contentType === 'application/pdf'));

    const saved = h.applications.rows[0].pesoSubmission;
    assert.equal(saved.status, 'sent');
    assert.equal(saved.messageId, '<m1@example.test>');
    assert.equal(saved.recipient, ENV.PESO_RECIPIENT_EMAIL);
    assert.ok(saved.sentAt instanceof Date);
    const again = await call('/api/applications/' + h.appId + '/peso-submission', { method: 'POST', body: { confirm: true } });
    assert.equal(again.status, 409);
    assert.equal(again.body.error, 'already_sent');
    assert.equal(h.sent.length, 1);
  });
});

async function onePagePdf(label) {
  const doc = await PDFDocument.create();
  const page = doc.addPage([200, 200]);
  const font = await doc.embedFont(StandardFonts.Helvetica);
  page.drawText(label, { x: 12, y: 100, size: 12, font });
  return Buffer.from(await doc.save());
}

test('the email attaches one PDF that combines the resume and the PESO form', async () => {
  const resumePdf = await onePagePdf('Resume');
  const formPdf = await onePagePdf('PESO Form');
  const h = harness({ files: [
    { category: 'resume_builder', bytes: resumePdf },
    { category: 'nsrp_form', bytes: formPdf },
  ] });
  await withServer(h.app, async (call) => {
    const result = await call('/api/applications/' + h.appId + '/peso-submission', {
      method: 'POST', body: { confirm: true },
    });
    assert.equal(result.status, 200);
    assert.equal(h.sent.length, 1);
    const message = h.sent[0];
    assert.equal(message.attachments.length, 1);
    assert.equal(message.attachments[0].filename, 'Juan_Cruz_Resume_and_PESO_Form.pdf');
    assert.equal(message.attachments[0].contentType, 'application/pdf');
    const combined = await PDFDocument.load(message.attachments[0].content);
    assert.equal(combined.getPageCount(), 2);
  });
});

test('a job seeker cannot see or send another applicant\'s application', async () => {
  const h = harness();
  await withServer(h.app, async (call) => {
    assert.equal((await call('/api/applications/' + h.otherAppId + '/peso-submission')).status, 404);
    assert.equal((await call('/api/applications/' + h.otherAppId + '/peso-submission',
      { method: 'POST', body: { confirm: true } })).status, 404);
    assert.equal((await call('/api/applications/not-an-id/peso-submission')).status, 404);
    assert.equal(h.sent.length, 0);
  });
});

test('missing, picture or damaged documents block the send with a reason', async () => {
  const h = harness({ files: [
    { category: 'resume_upload', bytes: Buffer.from('jpeg'), mimeType: 'image/jpeg' },
    { category: 'nsrp_form', bytes: Buffer.from('%PDF-1.4 broken') },
    { category: 'resume_builder', bytes: PDF, owner: 'someone-else' },
  ] });
  await withServer(h.app, async (call) => {
    const preview = await call('/api/applications/' + h.appId + '/peso-submission');
    assert.equal(preview.body.ready, false);
    assert.deepEqual(preview.body.problems.map((p) => p.code).sort(), ['nsrp_pdf_damaged', 'resume_not_pdf']);
    const send = await call('/api/applications/' + h.appId + '/peso-submission', { method: 'POST', body: { confirm: true } });
    assert.equal(send.status, 409);
    assert.equal(send.body.error, 'documents_incomplete');
    assert.equal(h.sent.length, 0);
  });
  const none = harness({ files: [] });
  await withServer(none.app, async (call) => {
    const preview = await call('/api/applications/' + none.appId + '/peso-submission');
    assert.deepEqual(preview.body.problems.map((p) => p.target), ['resume', 'nsrp']);
  });
});

test('a provider failure is saved as failed and can be retried', async () => {
  let fail = true;
  const h = harness({ sendMail: async () => {
    if (fail) throw Object.assign(new Error('535 bad credentials'), { code: 'EAUTH', responseCode: 535 });
    return { messageId: '<m2@example.test>', accepted: [ENV.PESO_RECIPIENT_EMAIL] };
  } });
  await withServer(h.app, async (call) => {
    const failed = await call('/api/applications/' + h.appId + '/peso-submission', { method: 'POST', body: { confirm: true } });
    assert.equal(failed.status, 502);
    assert.equal(failed.body.submission.status, 'failed');
    assert.equal(failed.body.error, 'email_auth_failed');
    assert.doesNotMatch(JSON.stringify(failed.body), /bad credentials|app-password/);
    fail = false;
    const retried = await call('/api/applications/' + h.appId + '/peso-submission', { method: 'POST', body: { confirm: true } });
    assert.equal(retried.status, 200);
    assert.equal(retried.body.submission.status, 'sent');
    assert.equal(retried.body.submission.attempts, 2);
    assert.deepEqual(retried.body.submission.history.map((item) => item.status), ['failed', 'sent']);
  });
});

test('not "sent" unless the provider accepted the PESO address', async () => {
  const h = harness({ sendMail: async () => ({ messageId: '<m3@example.test>', accepted: [], rejected: [ENV.PESO_RECIPIENT_EMAIL] }) });
  await withServer(h.app, async (call) => {
    const result = await call('/api/applications/' + h.appId + '/peso-submission', { method: 'POST', body: { confirm: true } });
    assert.equal(result.status, 502);
    assert.equal(h.applications.rows[0].pesoSubmission.status, 'failed');
  });
});

test('without email settings nothing is sent and the status stays "not sent"', async () => {
  const h = harness({ env: {} });
  await withServer(h.app, async (call) => {
    const preview = await call('/api/applications/' + h.appId + '/peso-submission');
    assert.equal(preview.body.configured, false);
    const result = await call('/api/applications/' + h.appId + '/peso-submission', { method: 'POST', body: { confirm: true } });
    assert.equal(result.status, 503);
    assert.equal(result.body.error, 'email_not_configured');
    assert.equal(h.applications.rows[0].pesoSubmission, undefined);
    assert.equal(h.sent.length, 0);
  });
});
