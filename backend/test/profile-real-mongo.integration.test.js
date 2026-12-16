import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID, randomBytes } from 'node:crypto';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, mkdir } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createServer } from 'node:net';
import { setTimeout as delay } from 'node:timers/promises';
import { MongoClient, GridFSBucket } from 'mongodb';
import express from 'express';
import { PDFDocument } from 'pdf-lib';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
import { createJobkonekProfileMcpHandler } from '../src/jobkonek-profile-mcp.js';
import { createProfileDocumentRouteHandlers } from '../src/profile-document-routes.js';
import { dispatchDueProfileJobs } from '../src/profile-document-jobs.js';

// Opt-in: a fresh loopback-only mongod and fictional records, never a configured
// production MongoDB URI. Model transcriptions and OAuth identity are fixtures;
// HTTP MCP, page rendering, GridFS, persistence and Go scoring are real.
test('isolated real MongoDB/GridFS resume + NSRP MCP persistence and Go refresh', {
  skip: !process.env.PESO_TEST_MONGOD_EXE,
  timeout: 120_000,
}, async t => {
  const probe = createServer();
  probe.listen(0, '127.0.0.1');
  await once(probe, 'listening');
  const port = probe.address().port;
  await new Promise(resolve => probe.close(resolve));
  const dir = await mkdtemp(join(tmpdir(), 'peso-mcp-real-mongo-'));
  const dbpath = join(dir, 'db');
  await mkdir(dbpath);
  const child = spawn(process.env.PESO_TEST_MONGOD_EXE, [
    '--bind_ip', '127.0.0.1', '--port', String(port), '--dbpath', dbpath,
    '--logpath', join(dir, 'mongod.log'), '--wiredTigerCacheSizeGB', '0.25',
  ], { stdio: 'ignore', windowsHide: true });
  let childError;
  child.on('error', e => { childError = e; });
  const mongo = new MongoClient('mongodb://127.0.0.1:' + port + '/?directConnection=true', {
    serverSelectionTimeoutMS: 750,
  });
  let server;
  let client;
  let previous;
  let state;
  t.after(async () => {
    if (state) state.db = previous;
    await client?.close().catch(() => {});
    if (server) {
      server.closeAllConnections?.();
      await new Promise(resolve => server.close(resolve));
    }
    // Shut down only the newly spawned, private test mongod. Never stop a service.
    if (child.pid && child.exitCode === null) {
      await mongo.db('admin').command({ shutdown: 1, force: true }).catch(() => {});
      for (let i = 0; i < 30 && child.exitCode === null; i++) await delay(100);
      if (child.exitCode === null) child.kill();
    }
    await mongo.close().catch(() => {});
    console.log('Isolated synthetic database and mongod log:', dir);
  });
  let ready = false;
  let lastError;
  for (let i = 0; i < 90; i++) {
    if (childError || child.exitCode !== null) break;
    const candidate = new MongoClient('mongodb://127.0.0.1:' + port + '/?directConnection=true', { serverSelectionTimeoutMS: 1500 });
    try { await candidate.connect(); await candidate.db('admin').command({ ping: 1 }); ready = true; break; }
    catch (error) { lastError = error; await delay(350); }
    finally { await candidate.close().catch(() => {}); }
  }
  assert.ok(ready, 'Private test MongoDB failed to start: ' + (childError?.message || lastError?.message || dir));
  await mongo.connect();
  const db = mongo.db('peso_integration_' + randomUUID().replaceAll('-', ''));
  const bucket = new GridFSBucket(db, { bucketName: 'profileArtifacts' });
  const uid = 'synthetic-local-applicant';
  const now = new Date();
  const lines = ['Skills: Microsoft Excel', 'Education: Senior High School'];
  await db.collection('users').insertOne({
    uid, updatedAt: now, profileDocumentProcessingConsentAt: now,
    pesoFormData: { entries: [{ fieldKey: 'applicant.skills', value: 'Welding', verified: true, index: 74 }] },
  });
  await db.collection('jobPostings').insertOne({
    title: 'Office clerk', category: 'walk_in_application', status: 'active', createdAt: now,
  });
  async function upload(name, category, mimeType, bytes) {
    const stream = bucket.openUploadStream(name, { metadata: {
      ownerUid: uid, category, mimeType, originalFileName: name,
    } });
    stream.end(bytes);
    await once(stream, 'finish');
    return String(stream.id);
  }
  const resumeId = await upload('resume.txt', 'resume_upload', 'text/plain', Buffer.from(lines[0]));
  const pdf = await PDFDocument.create();
  const page = pdf.addPage([480, 320]);
  page.drawText('NSRP Form 1', { x: 24, y: 280 });
  const education = pdf.getForm().createTextField('Education');
  education.addToPage(page, { x: 24, y: 160, width: 420, height: 32 });
  education.setText(lines[1]);
  pdf.getForm().updateFieldAppearances();
  const nsrpId = await upload('nsrp.pdf', 'nsrp_form', 'application/pdf', Buffer.from(await pdf.save()));
  const documentIds = [resumeId, nsrpId];
  // Exercise the real admission + dispatch code. The external worker response
  // is a fixture; all job claims, locks, status and data are stored in MongoDB.
  const pending = [];
  const dispatched = [];
  const capabilitySecret = randomBytes(32).toString('hex');
  const workerSecret = randomBytes(32).toString('hex');
  const routes = createProfileDocumentRouteHandlers({
    getDb: () => db, getBucket: () => bucket,
    env: {
      PESO_JOBKONEK_MCP_JOB_SECRET: capabilitySecret,
      PESO_CHATGPT_WORKER_URL: 'https://fixture-worker.example',
      PESO_CHATGPT_WORKER_SERVICE_SECRET: workerSecret,
    },
    fetchImpl: async (url, request) => {
      assert.equal(url, 'https://fixture-worker.example/api/jobs');
      assert.equal(request.headers.Authorization, 'Bearer ' + workerSecret);
      const payload = JSON.parse(request.body);
      assert.deepEqual(Object.keys(payload).sort(), ['instructions', 'jobId']);
      assert.doesNotMatch(request.body, /synthetic-local-applicant|Microsoft Excel|Senior High School/);
      dispatched.push(payload.jobId);
      return Response.json({ jobId: payload.jobId, status: 'queued' }, { status: 202 });
    },
    scheduleBackground: promise => pending.push(promise),
    onDraftReady: async () => { throw new Error('Fixture uses real MCP handler below'); },
  });
  await db.collection('users').updateOne({ uid }, { $unset: { profileDocumentProcessingConsentAt: '' } });
  assert.equal(await routes.enqueueForUser({ uid }), null);
  await db.collection('users').updateOne({ uid }, { $set: { profileDocumentProcessingConsentAt: now } });
  const [first, retry] = await Promise.all([
    routes.enqueueForUser({ uid }), routes.enqueueForUser({ uid }),
  ]);
  const jobId = first.jobId;
  assert.equal(retry.jobId, jobId);
  await Promise.all(pending);
  assert.deepEqual(dispatched, [jobId]);
  const claimed = await db.collection('aiProfileProcessingJobs').findOne({ jobId });
  assert.equal(claimed.status, 'processing');
  assert.equal(claimed.dispatchAttempts, 1);
  assert.deepEqual(claimed.documentIds, documentIds);
  const backend = await import('../server.js');
  state = backend.state;
  previous = state.db;
  state.db = db;
  const bearer = randomBytes(32).toString('hex');
  const handler = createJobkonekProfileMcpHandler({
    db, bucket, capabilitySecret,
    oauthAccessTokenVerifier: async token => token === bearer
      ? { uid: 'synthetic-admin', role: 'admin', scopes: ['profile:process'] } : null,
    onDraftReady: backend.persistHostedChatGptProfileDraft,
  });
  const app = express();
  app.use(express.json());
  app.post('/api/mcp', handler);
  server = app.listen(0, '127.0.0.1');
  await once(server, 'listening');
  client = new Client({ name: 'peso-real-mongo-fixture', version: '1.0.0' }, { capabilities: {} });
  await client.connect(new StreamableHTTPClientTransport(
    new URL('http://127.0.0.1:' + server.address().port + '/api/mcp'),
    { requestInit: { headers: { Authorization: 'Bearer ' + bearer } } },
  ));
  const call = (tool, args = {}) => client.callTool({
    name: 'jobkonek_' + tool, arguments: { jobId, ...args },
  });
  const read = documentId => call('read_profile_document_pages', { documentId, pageStart: 1, pageCount: 3 });
  const tools = await client.listTools();
  assert.ok(tools.tools.some(tool => tool.name === 'jobkonek_save_profile_extraction_draft'));
  // Consent is required even for an authenticated admin.
  const deniedId = 'synthetic-denied-' + randomUUID();
  await db.collection('aiProfileProcessingJobs').insertOne({
    uid, jobId: deniedId, fingerprint: deniedId, documentIds, status: 'processing', persist: true,
    processingConsentAt: now, expiresAt: new Date(Date.now() + 300_000),
  });
  await db.collection('users').updateOne({ uid }, { $unset: { profileDocumentProcessingConsentAt: '' } });
  const denied = await client.callTool({ name: 'jobkonek_get_profile_job_context', arguments: { jobId: deniedId } });
  assert.equal(denied.isError, true);
  assert.equal((await db.collection('aiProfileProcessingJobs').findOne({ jobId: deniedId })).status, 'failed');
  await db.collection('users').updateOne({ uid }, { $set: { profileDocumentProcessingConsentAt: now } });
  for (const name of ['get_profile_job_context', 'list_profile_documents', 'get_mini_ai_schema']) {
    const result = await call(name);
    assert.ok(!result.isError, result.content[0].text);
  }
  assert.equal((await read(nsrpId)).isError, true, 'resume must be read first');
  for (const [index, documentId] of documentIds.entries()) {
    const response = await read(documentId);
    assert.ok(!response.isError, response.content[0].text);
    assert.equal(response.content.filter(part => part.type === 'image').length, 1);
    assert.equal(JSON.parse(response.content.find(part => part.type === 'text').text).pageCount, 1);
    assert.ok(response.content.find(part => part.type === 'image')?.data.length > 500);
    const recorded = await call('record_profile_document_page_transcript', {
      documentId, pageNumber: 1, transcript: lines[index],
    });
    assert.ok(!recorded.isError, recorded.content[0].text);
    if (index === 0) {
      // Reproduce production race: worker says completed while MCP is active.
      await dispatchDueProfileJobs({db, capabilitySecret, workerUrl:'https://fixture-worker.example',
        workerServiceSecret:workerSecret, fetchImpl:async()=>Response.json({jobId,status:'completed'})});
      assert.equal((await db.collection('aiProfileProcessingJobs').findOne({jobId})).status,'processing');
      const replay = await call('record_profile_document_page_transcript', {
        documentId,pageNumber:1,transcript:'Skills: different retry wording',
      });
      assert.ok(!replay.isError,replay.content[0].text);
      assert.equal(JSON.parse(replay.content[0].text).alreadyRecorded,true);
      assert.equal(JSON.parse(replay.content[0].text).retainedTranscript,lines[index]);
    }
  }
  const draft = {
    profile: { skills: ['Microsoft Excel'], education: ['Senior High School'] },
    fieldEvidence: documentIds.map((documentId, index) => ({
      field: index ? 'education' : 'skills', documentId, pageNumber: 1, quote: lines[index],
    })), conflicts: [],
  };
  const bad = structuredClone(draft);
  bad.fieldEvidence[0].quote = 'Invented qualification';
  assert.equal((await call('save_profile_extraction_draft', bad)).isError, true);
  assert.equal((await db.collection('users').findOne({ uid })).lastProfileExtractionJobId, undefined);
  const saved = await call('save_profile_extraction_draft', draft);
  assert.ok(!saved.isError, saved.content[0].text);
  assert.equal(JSON.parse(saved.content[0].text).persisted, true);
  const persisted = await db.collection('users').findOne({ uid });
  const job = await db.collection('aiProfileProcessingJobs').findOne({ jobId });
  assert.equal(job.completionResult.saved, true);
  const status = { statusCode: 0, payload: null, status(n) { this.statusCode = n; return this; }, json(value) { this.payload = value; return this; } };
  await routes.status({ user: { uid }, params: { jobId } }, status);
  assert.equal(status.statusCode, 200);
  assert.equal(status.payload.job.saved, true);
  assert.equal(status.payload.job.jobMatching.status, 'ready');
  assert.equal(status.payload.job.mcpActivity.caller, 'chatgpt_account_plugin');
  assert.deepEqual(dispatched, [jobId], 'status must not dispatch or wake worker');
  assert.equal(job.progressStage, 'completed');
  assert.equal(job.pagesReadCount, 2);
  assert.equal(persisted.lastProfileExtractionJobId, jobId);
  assert.ok(persisted.aiProfile);
  assert.equal(persisted.pesoFormData.entries[0].value, 'Welding');
  assert.equal(persisted.pesoFormData.applicantEssentials.education, 'Senior High School');
  assert.ok(persisted.profileExtractionConflicts.some(message => message.includes('NSRP skills')));
  assert.deepEqual(persisted.aiMatchingExtraction.skills, ['Microsoft Excel']);
  assert.equal(persisted.latestAiJobMatch.status, 'ready');
  assert.equal(persisted.latestAiJobMatch.modelVersion, 'peso-mini-ai-v1');
  assert.equal(persisted.latestAiJobMatch.results.length, 1);
  const duplicate = await call('save_profile_extraction_draft', draft);
  assert.equal(JSON.parse(duplicate.content[0].text).duplicate, true);
  assert.equal(+((await db.collection('users').findOne({ uid })).updatedAt), +persisted.updatedAt);
  // A newer original invalidates the older job's authorized document scope.
  const replacementId = await upload('replacement.txt', 'resume_upload', 'text/plain', Buffer.from('Skills: Bookkeeping'));
  assert.notEqual(replacementId, resumeId);
  const staleId = 'synthetic-stale-' + randomUUID();
  await db.collection('aiProfileProcessingJobs').insertOne({
    uid, jobId: staleId, fingerprint: staleId, documentIds, status: 'processing', persist: true,
    processingConsentAt: now, expiresAt: new Date(Date.now() + 300_000),
  });
  const stale = await client.callTool({ name: 'jobkonek_get_profile_job_context', arguments: { jobId: staleId } });
  assert.equal(stale.isError, true);
  console.log('Verified real database readback: consent-gated admission, concurrent dispatch dedupe, passive status, two page images, evidence rejection, saved profile, refreshed Go match, duplicate retry, stale replacement rejection.');
});
