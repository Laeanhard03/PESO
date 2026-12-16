import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { Readable } from 'node:stream';
import express from 'express';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
import {
  createProfileJobCapability,
  createJobkonekProfileMcpHandler,
  sanitizeChatGptProfileExtraction,
  sanitizeProfilePageEvidenceText,
  verifyProfileJobCapability,
} from './jobkonek-profile-mcp.js';

const SECRET = 'profile-job-capability-secret-01234567890123456789';
const SHARED = 'jobkonek-mcp-shared-bearer-token-0123456789';

function fakeDb(job, files = []) {
  if (!Object.hasOwn(job, 'processingConsentAt')) job.processingConsentAt = new Date();
  const setPath = (target, dottedPath, value) => {
    const parts = dottedPath.split('.');
    let cursor = target;
    for (const part of parts.slice(0, -1)) {
      cursor[part] ||= {};
      cursor = cursor[part];
    }
    cursor[parts.at(-1)] = value;
  };
  const getPath = (target, dottedPath) => dottedPath.split('.').reduce((value, part) => value?.[part], target);
  return {
    collection(name) {
      if (name === 'users') return { findOne: async () => ({ uid: job.uid, profileDocumentProcessingConsentAt: new Date() }) };
      if (name === 'aiProfileProcessingJobs') {
        return {
          async findOne(query) {
            if (query.jobId !== job.jobId) return null;
            if (query.uid && query.uid !== job.uid) return null;
            if (typeof query.status === 'string' && query.status !== job.status) return null;
            if (Array.isArray(query.status?.$in) && !query.status.$in.includes(job.status)) return null;
            if (query.expiresAt?.$gt && (!(job.expiresAt instanceof Date) ||
                job.expiresAt.getTime() <= new Date(query.expiresAt.$gt).getTime())) return null;
            if (Array.isArray(query.documentIds?.$all) &&
                !query.documentIds.$all.every((id) => job.documentIds.map(String).includes(String(id)))) return null;
            if (Number.isInteger(query.documentIds?.$size) && job.documentIds.length !== query.documentIds.$size) return null;
            return job;
          },
          async updateOne(filter, update) {
            if (typeof filter.status === 'string' && filter.status !== job.status) return { matchedCount: 0 };
            if (filter.saveToken && filter.saveToken !== job.saveToken) return { matchedCount: 0 };
            if (filter.$or?.some(x => 'saveUntil' in x) && job.saveUntil > new Date()) return { matchedCount: 0 };
            for (const [key, value] of Object.entries(update.$set || {})) {
              setPath(job, key, value);
            }
            for (const [key, amount] of Object.entries(update.$inc || {})) {
              setPath(job, key, Number(getPath(job, key) || 0) + amount);
            }
            for (const [key, value] of Object.entries(update.$addToSet || {})) {
              const current = getPath(job, key);
              const next = Array.isArray(current) ? current : [];
              if (!next.includes(value)) next.push(value);
              setPath(job, key, next);
            }
            return { matchedCount: 1 };
          },
        };
      }
      if (name === 'profileArtifacts.files') {
        return {
          find(filter) {
            assert.deepEqual(filter['metadata.category'].$in.includes('nsrp_form'), true);
            return { toArray: async () => files };
          },
          async findOne(filter) {
            if (!filter._id) return files.find(file => filter['metadata.category'].$in.includes(file.metadata.category));
            return files.find((file) =>
              String(file._id) === String(filter._id.$in?.[0] || filter._id) &&
              file.metadata?.ownerUid === filter['metadata.ownerUid']) || null;
          },
        };
      }
      throw new Error('unexpected_collection');
    },
  };
}

function fakeBucket(files = []) {
  return {
    openDownloadStream(id) {
      const file = files.find((item) => String(item._id) === String(id));
      if (!file?.bytes) throw new Error('gridfs_file_not_found');
      return Readable.from([Buffer.from(file.bytes)]);
    },
  };
}

async function withMcpServer({
  job, onDraftReady, clientAuth = SHARED, capabilityHeader, files = [], imagePreparer, pdfPageRenderer,
  oauthAccessTokenVerifier,
}, run) {
  if (!job.expiresAt) job.expiresAt = new Date(Date.now() + 60_000);
  const db = fakeDb(job, files);
  const handler = createJobkonekProfileMcpHandler({
    db,
    bucket: fakeBucket(files),
    sharedToken: oauthAccessTokenVerifier ? '' : SHARED,
    capabilitySecret: SECRET,
    oauthAccessTokenVerifier,
    oauthChallenge: () => 'Bearer resource_metadata="https://peso.example/.well-known/oauth-protected-resource/api/mcp/jobkonek-profile", scope="profile:process"',
    onDraftReady: onDraftReady || (async () => ({ saved: false })),
    now: () => Date.now(),
    imagePreparer,
    pdfPageRenderer,
  });
  const app = express();
  app.use(express.json());
  app.post('/api/mcp', handler);
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  const baseUrl = new URL('http://127.0.0.1:' + server.address().port + '/api/mcp');
  const client = new Client({ name: 'jobkonek-mcp-test', version: '1.0.0' }, { capabilities: {} });
  const transport = new StreamableHTTPClientTransport(baseUrl, {
    requestInit: { headers: { Authorization: 'Bearer ' + clientAuth, ...(capabilityHeader ? { 'X-JobKonek-Capability': capabilityHeader } : {}) } },
  });
  try {
    await client.connect(transport);
    await run(client);
  } finally {
    await client.close().catch(() => {});
    await new Promise((resolve) => server.close(resolve));
  }
}

test('job capability is scoped to UID, job, documents, scopes and expiry', () => {
  let now = 1_800_000_000_000;
  const token = createProfileJobCapability({
    jobId: 'job-a',
    uid: 'firebase-user-a',
    documentIds: ['doc-1', 'doc-2', 'doc-1'],
  }, SECRET, { now: () => now, ttlSeconds: 120 });
  const valid = verifyProfileJobCapability(token, SECRET, 'job-a', { now: () => now });
  assert.equal(valid.uid, 'firebase-user-a');
  assert.deepEqual(valid.documentIds, ['doc-1', 'doc-2']);
  assert.equal(verifyProfileJobCapability(token, SECRET, 'job-b', { now: () => now }), null);
  assert.equal(verifyProfileJobCapability(token, SECRET + 'x', 'job-a', { now: () => now }), null);
  now += 121_000;
  assert.equal(verifyProfileJobCapability(token, SECRET, 'job-a', { now: () => now }), null);
});

test('profile extraction keeps review-only NSRP fields while dropping identifiers and unsupported occupation codes', () => {
  const profile = sanitizeChatGptProfileExtraction({
    fullName: 'Applicant Name',
    skills: ['MS Excel', 'Customer Service'],
    education: ['Senior High School'],
    employmentHistory: ['Retail cashier'],
    certifications: ['NC II'],
    yearsExperience: 12,
    tin: '123-456-789',
    sss: '123456789',
    sex: 'Female',
    dateOfBirth: '1990-01-01',
    address: 'Private address',
    bilingualBio: 'Email: applicant@example.test; writes 1234567890',
    yearsExperience: 12,
    employmentHistory: ['Clerk at Sample Co. — ID number 1234567890'],
    occupationCategories: [
      { field: 'office_administration', iscoMajorGroup: '4', evidenceQuote: 'office clerk' },
      { field: 'made_up_field', iscoMajorGroup: '4', evidenceQuote: 'invented' },
    ],
  });
  assert.equal(profile.fullName, 'Applicant Name');
  assert.deepEqual(profile.skills, ['MS Excel', 'Customer Service']);
  assert.equal(profile.tin, undefined);
  assert.equal(profile.sss, undefined);
  assert.equal(profile.sex, 'Female');
  assert.equal(profile.dateOfBirth, '1990-01-01');
  assert.equal(profile.address, 'Private address');
  assert.equal(profile.bilingualBio, '');
  assert.equal(profile.yearsExperience, 0);
  assert.deepEqual(profile.employmentHistory, []);
  assert.deepEqual(profile.occupationCategories, [
    { field: 'office_administration', iscoMajorGroup: '4', evidenceQuote: 'office clerk' },
  ]);
});

test('page evidence redacts contact details and long identifiers before retention', () => {
  const safe = sanitizeProfilePageEvidenceText([
    'Name: Maria Sample',
    'Email: maria@example.com',
    'Phone: 09171234567',
    'Skills: Microsoft Excel, Customer Service, 1234567890',
    'Education: Senior High School',
    'Experience: Retail cashier',
  ].join('\n'));
  assert.doesNotMatch(safe, /Maria Sample|maria@example.com|09171234567|1234567890/);
  assert.match(safe, /Skills: Microsoft Excel/);
  assert.match(safe, /Education: Senior High School/);
  assert.match(safe, /Experience: Retail cashier/);
  assert.match(safe, /\[redacted\]/);
});
test('MCP server rejects missing shared authentication before exposing tools', async () => {
  const job = {
    _id: 'job-object-id',
    jobId: 'job-a',
    uid: 'firebase-user-a',
    documentIds: [],
    supplementalText: 'Education: Senior High School. Skills: MS Excel.',
    status: 'processing',
  };
  const handler = createJobkonekProfileMcpHandler({
    db: fakeDb(job), bucket: fakeBucket(), sharedToken: SHARED,
    capabilitySecret: SECRET, onDraftReady: async () => ({ saved: false }),
  });
  const server = createServer((req, res) => void handler(req, res));
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  try {
    const response = await fetch('http://127.0.0.1:' + server.address().port + '/api/mcp', {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: 'Bearer wrong' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'initialize', params: {
        protocolVersion: '2025-03-26', capabilities: {}, clientInfo: { name: 'test', version: '1.0' },
      } }),
    });
    assert.equal(response.status, 401);
    assert.equal(response.headers.get('cache-control').includes('no-store'), true);
    const bareTokenResponse = await fetch('http://127.0.0.1:' + server.address().port + '/api/mcp', {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: SHARED },
      body: JSON.stringify({ jsonrpc: '2.0', id: 2, method: 'initialize', params: {
        protocolVersion: '2025-03-26', capabilities: {}, clientInfo: { name: 'test', version: '1.0' },
      } }),
    });
    assert.equal(bareTokenResponse.status, 401);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('MCP sends image pages to ChatGPT and stores only its sanitized transcription', async () => {
  const documentId = '64b000000000000000000002';
  const originalBytes = Buffer.from('original-private-gridfs-image');
  const file = {
    _id: documentId,
    filename: 'resume-page.png',
    length: originalBytes.length,
    contentType: 'image/png',
    bytes: originalBytes,
    metadata: {
      ownerUid: 'firebase-user-a',
      category: 'resume_upload',
      mimeType: 'image/png',
      originalFileName: 'resume-page.png',
    },
  };
  const job = {
    _id: 'job-object-id-image',
    jobId: 'job-image',
    uid: 'firebase-user-a',
    documentIds: [documentId],
    supplementalText: '',
    status: 'processing',
    persist: false,
    pagesReadCount: 0,
    pageEvidence: {},
  };
  const token = createProfileJobCapability({
    jobId: 'job-image',
    uid: 'firebase-user-a',
    documentIds: [documentId],
  }, SECRET);
  let imagePreparationCalls = 0;
  await withMcpServer({
    job,
    files: [file],
    imagePreparer: async (images, options) => {
      imagePreparationCalls++;
      assert.equal(images.length, 1);
      assert.equal(images[0].bytes.toString(), originalBytes.toString());
      assert.equal(options.maxImages, 3);
      return [{
        image: Buffer.from('normalized-page-image'),
        mimeType: 'image/jpeg',
      }];
    },
  }, async (client) => {
    const pageResult = await client.callTool({
      name: 'jobkonek_read_profile_document_pages',
      arguments: {
        jobId: 'job-image',
        documentId,
        pageStart: 1,
        pageCount: 1,
      },
    });
    assert.equal(pageResult.isError, undefined);
    const pageText = pageResult.content.find((item) => item.type === 'text').text;
    const parsed = JSON.parse(pageText);
    assert.equal(parsed.representation, 'page_image_for_chatgpt_reading');
    assert.equal(parsed.extractedText, undefined);
    assert.equal(imagePreparationCalls, 1);
    const imagePart = pageResult.content.find((item) => item.type === 'image');
    assert.equal(Buffer.from(imagePart.data, 'base64').toString(), 'normalized-page-image');
    assert.equal(job.pagesReadCount, 1);
    assert.equal(job.pageEvidence[documentId + '_1'], '');
    assert.equal(job.pageManifest[documentId].pageCount, 1);

    const transcript = await client.callTool({
      name: 'jobkonek_record_profile_document_page_transcript',
      arguments: {
        jobId: 'job-image', documentId, pageNumber: 1,
        transcript: 'Name: Maria Sample\nEmail: maria@example.com\nPhone: 09171234567\nSkills: Microsoft Excel and customer service experience',
      },
    });
    assert.match(transcript.content.find((item) => item.type === 'text').text, /transcript_recorded/);
    assert.equal(job.pageEvidence[documentId + '_1'], 'Skills: Microsoft Excel and customer service experience');
    assert.equal(job.pageTranscriptRecorded[documentId + '_1'], true);
    const repeat = await client.callTool({name:'jobkonek_record_profile_document_page_transcript',arguments:{jobId:'job-image',documentId,pageNumber:1,transcript:'Skills: Changed wording'}});
    assert.ok(!repeat.isError,repeat.content[0].text);
    const canonical = JSON.parse(repeat.content[0].text);
    assert.equal(canonical.alreadyRecorded,true);
    assert.equal(canonical.retainedTranscript,'Skills: Microsoft Excel and customer service experience');
    assert.equal(job.pageEvidence[documentId + '_1'],canonical.retainedTranscript);

    const saved = await client.callTool({
      name: 'jobkonek_save_profile_extraction_draft',
      arguments: {
        jobId: 'job-image',
        profile: {
          skills: ['Microsoft Excel', 'Customer service'],
          education: [],
          occupationCategories: [],
        },
        fieldEvidence: [{
          field: 'skills',
          documentId,
          pageNumber: 1,
          quote: 'Skills: Microsoft Excel and customer service experience',
        }],
        conflicts: [],
      },
    });
    assert.match(saved.content.find((item) => item.type === 'text').text, /draft_ready/);
  });
});
test('MCP refuses to mark a draft ready until all attached document pages are read', async () => {
  const documentId = '64b000000000000000000003';
  const job = {
    _id: 'job-object-id-incomplete',
    jobId: 'job-incomplete',
    uid: 'firebase-user-a',
    documentIds: [documentId],
    supplementalText: 'Skills: Excel',
    status: 'processing',
    persist: false,
    pagesReadCount: 1,
    pageEvidence: { [documentId + '_1']: 'Skills: Excel' },
    pageManifest: { [documentId]: { pageCount: 2 } },
  };
  const token = createProfileJobCapability({
    jobId: 'job-incomplete',
    uid: 'firebase-user-a',
    documentIds: [documentId],
  }, SECRET);
  let persisted = false;
  await withMcpServer({
    job,
    onDraftReady: async () => { persisted = true; return { saved: false }; },
  }, async (client) => {
    const result = await client.callTool({
      name: 'jobkonek_save_profile_extraction_draft',
      arguments: {
        jobId: 'job-incomplete',
        profile: {
          skills: ['Excel'],
          education: [],
          occupationCategories: [],
        },
        fieldEvidence: [{
          field: 'skills',
          documentId,
          pageNumber: 1,
          quote: 'Skills: Excel',
        }],
        conflicts: [],
      },
    });
    assert.equal(result.isError, true);
    assert.match(result.content.find((item) => item.type === 'text').text, /Read every page/);
  });
  assert.equal(persisted, false);
  assert.notEqual(job.status, 'draft_ready');
});
test('MCP renders a three-page PDF for ChatGPT and validates its page transcriptions', async () => {
  const documentId = '64b000000000000000000004';
  const originalBytes = Buffer.from('original-pdf-gridfs-bytes');
  const file = {
    _id: documentId,
    filename: 'resume.pdf',
    length: originalBytes.length,
    contentType: 'application/pdf',
    bytes: originalBytes,
    metadata: {
      ownerUid: 'firebase-user-a',
      category: 'resume_upload',
      mimeType: 'application/pdf',
      originalFileName: 'resume.pdf',
    },
  };
  const job = {
    _id: 'job-object-id-pdf',
    jobId: 'job-pdf',
    uid: 'firebase-user-a',
    documentIds: [documentId],
    supplementalText: '',
    status: 'processing',
    persist: false,
    pagesReadCount: 0,
    pageEvidence: {},
    pageManifest: {},
  };
  const token = createProfileJobCapability({
    jobId: 'job-pdf',
    uid: 'firebase-user-a',
    documentIds: [documentId],
  }, SECRET);
  let renderCalls = 0;
  let imagePreparationCalls = 0;

  await withMcpServer({
    job,
    files: [file],
    pdfPageRenderer: async (bytes, pageNumbers) => {
      renderCalls++;
      assert.equal(bytes.toString(), originalBytes.toString());
      assert.deepEqual(pageNumbers, [1, 2, 3]);
      return pageNumbers.map((pageNumber) => ({
        pageNumber,
        pageCount: 3,
        text: 'Skills: Microsoft Excel page ' + pageNumber,
        image: Buffer.from('rendered-pdf-page-' + pageNumber),
      }));
    },
    imagePreparer: async (images, options) => {
      imagePreparationCalls++;
      assert.equal(images.length, 3);
      assert.equal(options.maxImages, 3);
      return images.map((_image, index) => ({
        image: Buffer.from('normalized-pdf-page-' + (index + 1)),
        mimeType: 'image/jpeg',
      }));
    },
  }, async (client) => {
    const read = await client.callTool({
      name: 'jobkonek_read_profile_document_pages',
      arguments: {
        jobId: 'job-pdf',
        documentId,
        pageStart: 1,
        pageCount: 3,
      },
    });
    assert.equal(read.isError, undefined);
    assert.equal(renderCalls, 1);
    assert.equal(imagePreparationCalls, 1);
    const textParts = read.content.filter((item) => item.type === 'text');
    const imageParts = read.content.filter((item) => item.type === 'image');
    assert.equal(textParts.length, 3);
    assert.equal(imageParts.length, 3);
    assert.equal(JSON.parse(textParts[0].text).pageCount, 3);
    assert.deepEqual(imageParts.map((item) => Buffer.from(item.data, 'base64').toString()), [
      'normalized-pdf-page-1',
      'normalized-pdf-page-2',
      'normalized-pdf-page-3',
    ]);
    assert.equal(job.pagesReadCount, 3);
    assert.equal(job.pageManifest[documentId].pageCount, 3);
    assert.equal(Object.keys(job.pageEvidence).length, 3);

    for (let pageNumber = 1; pageNumber <= 3; pageNumber++) {
      const transcript = await client.callTool({
        name: 'jobkonek_record_profile_document_page_transcript',
        arguments: {
          jobId: 'job-pdf', documentId, pageNumber,
          transcript: 'Skills: Microsoft Excel page ' + pageNumber,
        },
      });
      assert.match(transcript.content.find((item) => item.type === 'text').text, /transcript_recorded/);
    }

    const saved = await client.callTool({
      name: 'jobkonek_save_profile_extraction_draft',
      arguments: {
        jobId: 'job-pdf',
        profile: {
          skills: ['Microsoft Excel'],
          education: [],
          occupationCategories: [],
        },
        fieldEvidence: [{
          field: 'skills',
          documentId,
          pageNumber: 1,
          quote: 'Skills: Microsoft Excel page 1',
        }],
        conflicts: [],
      },
    });
    assert.match(saved.content.find((item) => item.type === 'text').text, /draft_ready/);
    assert.equal(job.extractionDraft.fieldEvidence[0].verified, true);
    assert.equal(job.extractionDraft.fieldEvidence[0].verificationMethod, 'chatgpt_page_transcript_match');
  });
});
test('ChatGPT can retrieve only the current job context and save a scoped profile draft', async () => {
  const nsrpArtifactId = '64b000000000000000000001';
  const job = {
    _id: 'job-object-id',
    jobId: 'job-a',
    uid: 'firebase-user-a',
    documentIds: [nsrpArtifactId],
    supplementalText: 'NSRP education: Senior High School. Skills: Microsoft Excel.',
    status: 'processing',
    persist: false,
    pageEvidence: {
      [nsrpArtifactId + '_1']: 'Education: Senior High School\nTraining: TESDA Cookery NC II\nSkills: Microsoft Excel',
    },
    pageTranscriptRecorded: { [nsrpArtifactId + '_1']: true },
    pageManifest: {
      [nsrpArtifactId]: { pageCount: 1 },
    },
    pagesReadCount: 1,
  };
  const token = createProfileJobCapability({
    jobId: 'job-a', uid: 'firebase-user-a', documentIds: [nsrpArtifactId],
  }, SECRET);
  let saved;
  const nsrpFile = {
    _id: nsrpArtifactId,
    filename: 'NSRP.pdf',
    length: 4096,
    contentType: 'application/pdf',
    metadata: {
      ownerUid: 'firebase-user-a',
      category: 'nsrp_form',
      mimeType: 'application/pdf',
      originalFileName: 'NSRP.pdf',
    },
  };
  await withMcpServer({
    job,
    files: [nsrpFile],
    onDraftReady: async (value) => {
      saved = value;
      return { saved: false, conflicts: ['Review a differing previous professional title.'] };
    },
  }, async (client) => {
    const tools = await client.listTools();
    const names = tools.tools.map((tool) => tool.name);
    assert.ok(names.includes('jobkonek_get_profile_job_context'));
    assert.ok(names.includes('jobkonek_list_profile_documents'));
    assert.ok(names.includes('jobkonek_read_profile_document_pages'));
    assert.ok(names.includes('jobkonek_record_profile_document_page_transcript'));
    assert.ok(names.includes('jobkonek_get_mini_ai_schema'));
    assert.ok(names.includes('jobkonek_save_profile_extraction_draft'));
    assert.ok(names.includes('jobkonek_report_profile_processing_error'));

    const listed = await client.callTool({
      name: 'jobkonek_list_profile_documents',
      arguments: { jobId: 'job-a', },
    });
    const listedText = listed.content.find((item) => item.type === 'text').text;
    assert.ok(listedText.includes('NSRP.pdf'));
    assert.match(listedText, /nsrp_form/);

    const context = await client.callTool({
      name: 'jobkonek_get_profile_job_context',
      arguments: { jobId: 'job-a', },
    });
    const contextText = context.content.find((item) => item.type === 'text').text;
    assert.match(contextText, /Senior High School/);
    assert.match(contextText, /resume_nsrp_profile_extraction/);

    const schema = await client.callTool({
      name: 'jobkonek_get_mini_ai_schema',
      arguments: { jobId: 'job-a' },
    });
    const schemaText = schema.content.find((item) => item.type === 'text').text;
    assert.match(schemaText, /peso-mini-ai-applicant-v1/);
    assert.match(schemaText, /occupationCategories/);

    const draft = await client.callTool({
      name: 'jobkonek_save_profile_extraction_draft',
      arguments: {
        jobId: 'job-a',
        profile: {
          skills: ['Microsoft Excel'],
          education: ['Senior High School'],
          occupationCategories: [],
          governmentId: 'should-not-be-stored',
        },
        fieldEvidence: [{
          field: 'skills',
          documentId: 'supplemental-form',
          pageNumber: 1,
          quote: 'Skills: Microsoft Excel',
        }, {
          field: 'education',
          documentId: nsrpArtifactId,
          pageNumber: 1,
          quote: 'Education: Senior High School',
        }, {
          field: 'education',
          documentId: nsrpArtifactId,
          pageNumber: 1,
          quote: 'Education: Doctor of Medicine',
        }, {
          field: 'SSS number',
          documentId: 'supplemental-form',
          pageNumber: 1,
          quote: 'SSS number: 1234567890',
        }, {
          field: 'email',
          documentId: 'supplemental-form',
          pageNumber: 1,
          quote: 'email: applicant@example.com',
        }],
        conflicts: [],
      },
    });
    const resultText = draft.content.find((item) => item.type === 'text').text;
    assert.match(resultText, /draft_ready/);
  });
  assert.deepEqual(saved.draft.profile.skills, ['Microsoft Excel']);
  assert.equal(saved.draft.profile.governmentId, undefined);
  assert.equal(job.status, 'draft_ready');
  assert.equal(job.extractionDraft.profile.skills[0], 'Microsoft Excel');
  assert.equal(job.extractionDraft.fieldEvidence.length, 2);
  assert.deepEqual(job.extractionDraft.fieldEvidence.map((item) => item.field), ['skills', 'education']);
  assert.ok(job.extractionDraft.fieldEvidence.every((item) => item.verified === true));
  assert.ok(job.extractionDraft.conflicts.includes('Review a differing previous professional title.'));
  assert.ok(job.extractionDraft.conflicts.some((item) => item.includes('citations did not match')));
  assert.equal(job.mcpActivity.lastCaller, 'chatgpt_account_plugin');
  assert.ok(job.mcpActivity.tools.includes('jobkonek_get_mini_ai_schema'));
  assert.ok(job.mcpActivity.tools.includes('jobkonek_save_profile_extraction_draft'));
  assert.ok(job.mcpActivity.toolCallCount >= 4);
});

test('ChatGPT connector tools use only the opaque active job ID, never a model-visible capability token', async () => {
  const job = {
    _id: 'job-object-id-direct',
    jobId: 'job-direct',
    uid: 'firebase-user-direct',
    documentIds: [],
    supplementalText: 'Skills: Excel and customer service.',
    status: 'processing',
    persist: false,
  };
  await withMcpServer({ job }, async (client) => {
    const listed = await client.listTools();
    for (const tool of listed.tools) {
      assert.equal(Object.hasOwn(tool.inputSchema?.properties || {}, 'capabilityToken'), false, tool.name);
    }
    const context = await client.callTool({
      name: 'jobkonek_get_profile_job_context',
      arguments: { jobId: 'job-direct' },
    });
    assert.equal(context.isError, undefined);
    assert.match(context.content.find((item) => item.type === 'text').text, /Excel/);

    const otherJob = await client.callTool({
      name: 'jobkonek_get_profile_job_context',
      arguments: { jobId: 'job-not-attached' },
    });
    assert.equal(otherJob.isError, true);
  });
});

test('ChatGPT connector OAuth bearer opens tools only after the active admin token is verified', async () => {
  const job = {
    _id: 'job-object-id',
    jobId: 'job-oauth-a',
    uid: 'firebase-user-a',
    documentIds: [],
    supplementalText: 'Skills: MS Excel. Education: Senior High School.',
    status: 'processing',
  };
  let verifiedBearer = '';
  await withMcpServer({
    job,
    clientAuth: 'scoped-oauth-token',
    oauthAccessTokenVerifier: async (token) => {
      verifiedBearer = token;
      return token === 'scoped-oauth-token'
        ? { uid: 'peso-admin', role: 'admin', scopes: ['profile:process'] }
        : null;
    },
  }, async (client) => {
    const tools = await client.listTools();
    assert.ok(tools.tools.some((tool) => tool.name === 'jobkonek_get_profile_job_context'));
    const result = await client.callTool({
      name: 'jobkonek_get_profile_job_context',
      arguments: { jobId: 'job-oauth-a' },
    });
    assert.match(result.content[0].text, /Education: Senior High School/);
  });
  assert.equal(verifiedBearer, 'scoped-oauth-token');
});

test('unauthenticated ChatGPT tool calls receive the OAuth resource challenge', async () => {
  const job = {
    _id: 'job-object-id',
    jobId: 'job-oauth-b',
    uid: 'firebase-user-a',
    documentIds: [],
    supplementalText: '',
    status: 'processing',
  };
  const handler = createJobkonekProfileMcpHandler({
    db: fakeDb(job), bucket: fakeBucket(), sharedToken: '', capabilitySecret: SECRET,
    oauthAccessTokenVerifier: async () => null,
    oauthChallenge: () => 'Bearer resource_metadata="https://peso.example/.well-known/oauth-protected-resource/api/mcp/jobkonek-profile", scope="profile:process"',
    onDraftReady: async () => ({ saved: false }),
  });
  const app = express();
  app.use(express.json());
  app.post('/api/mcp', handler);
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  try {
    const response = await fetch('http://127.0.0.1:' + server.address().port + '/api/mcp', {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: 'Bearer expired' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 7, method: 'tools/call', params: {
        name: 'jobkonek_get_profile_job_context', arguments: { jobId: 'job-oauth-b' },
      } }),
    });
    assert.equal(response.status, 401);
    assert.equal((await response.json()).error, 'invalid_token');
    assert.match(response.headers.get('www-authenticate'), /resource_metadata=/);
    const anonymous = await fetch('http://127.0.0.1:' + server.address().port + '/api/mcp', {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 8, method: 'tools/call', params: {
        name: 'jobkonek_get_profile_job_context', arguments: { jobId: 'job-oauth-b' },
      } }),
    });
    assert.equal(anonymous.status, 200);
    const payload = await anonymous.json();
    assert.equal(payload.result.isError, true);
    assert.match(payload.result._meta['mcp/www_authenticate'][0], /resource_metadata=/);
    const discovery = await fetch('http://127.0.0.1:' + server.address().port + '/api/mcp', {
      method: 'POST', headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 9, method: 'tools/list', params: {} }),
    });
    assert.equal(discovery.status, 200);
    const wire = await discovery.text();
    const listed = JSON.parse(wire.startsWith('{') ? wire : wire.split('\n').find(line => line.startsWith('data:')).slice(5));
    assert.equal(listed.result.tools.length, 7);
    for (const tool of listed.result.tools) {
      assert.deepEqual(tool.securitySchemes, [{ type: 'oauth2', scopes: ['profile:process'] }]);
      assert.deepEqual(tool._meta.securitySchemes, tool.securitySchemes);
    }
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('native MCP error reporting marks only the scoped active job failed without storing free-form applicant data', async () => {
  const job = {
    _id: 'job-object-id-error',
    jobId: 'job-error',
    uid: 'firebase-user-error',
    documentIds: [],
    supplementalText: 'Synthetic facts only.',
    status: 'processing',
    persist: false,
    expiresAt: new Date(Date.now() + 60_000),
  };
  await withMcpServer({ job }, async (client) => {
    const result = await client.callTool({
      name: 'jobkonek_report_profile_processing_error',
      arguments: {
        jobId: 'job-error',
        errorCode: 'unreadable_document',
        stage: 'document_reading',
      },
    });
    const text = result.content.find((item) => item.type === 'text').text;
    assert.match(text, /profile_unreadable_document/);
    assert.equal(job.status, 'failed');
    assert.equal(job.safeErrorCode, 'profile_unreadable_document');
    assert.equal(job.failureStage, 'document_reading');
    assert.equal(job.failureDetails, undefined);
    assert.equal(job.mcpActivity.lastCaller, 'chatgpt_account_plugin');
    assert.ok(job.mcpActivity.tools.includes('jobkonek_report_profile_processing_error'));
  });
});

test('ChatGPT connector cannot access expired or non-processing jobs', async () => {
  const job = {
    _id: 'job-object-id-expired',
    jobId: 'job-expired',
    uid: 'firebase-user-expired',
    documentIds: [],
    supplementalText: 'Skills: Excel.',
    status: 'processing',
    persist: false,
    expiresAt: new Date(Date.now() - 1000),
  };
  await withMcpServer({ job }, async (client) => {
    const expired = await client.callTool({
      name: 'jobkonek_get_profile_job_context',
      arguments: { jobId: 'job-expired' },
    });
    assert.equal(expired.isError, true);

    job.expiresAt = new Date(Date.now() + 60_000);
    job.status = 'failed';
    const failed = await client.callTool({
      name: 'jobkonek_get_profile_job_context',
      arguments: { jobId: 'job-expired' },
    });
    assert.equal(failed.isError, true);
  });
});

test('worker-side HMAC capability remains private in an HTTP header and is checked against job scope', async () => {
  const documentId = '64b000000000000000000009';
  const job = {
    _id: 'job-object-id-worker-header',
    jobId: 'job-worker-header',
    uid: 'firebase-user-header',
    documentIds: [documentId],
    supplementalText: '',
    status: 'processing',
    persist: false,
  };
  const token = createProfileJobCapability({
    jobId: 'job-worker-header',
    uid: 'firebase-user-header',
    documentIds: [documentId],
  }, SECRET);
  await withMcpServer({ job, capabilityHeader: token }, async (client) => {
    const context = await client.callTool({
      name: 'jobkonek_get_profile_job_context',
      arguments: { jobId: 'job-worker-header' },
    });
    assert.equal(context.isError, undefined);
  });
  await withMcpServer({ job, capabilityHeader: token + 'tampered' }, async (client) => {
    const context = await client.callTool({
      name: 'jobkonek_get_profile_job_context',
      arguments: { jobId: 'job-worker-header' },
    });
    assert.equal(context.isError, true);
  });
});

// Exercise the HTTP MCP transport, page renderers, evidence checks, persistence
// callback and Go executable. Only storage and the model's transcript are fixtures.
for (const scanned of [false, true]) {
  test('synthetic ' + (scanned ? 'scanned' : 'digital') + ' resume and NSRP reach one verified profile write', async t => {
    const { createCanvas } = await import('@napi-rs/canvas');
    const { PDFDocument } = await import('pdf-lib');
    const { state, persistHostedChatGptProfileDraft } = await import('../server.js');
    const previous = state.db;
    t.after(() => { state.db = previous; });
    const uid = 'synthetic-mcp-applicant';
    const documentIds = ['64b000000000000000000001', '64b000000000000000000002'];
    const job = { uid, _id: 'test-job', jobId: 'synthetic-review', status: 'processing', persist: true,
      documentIds, pagesReadCount: 0, processingConsentAt: new Date() };
    const lines = ['Skills: Microsoft Excel', 'Education: Senior High School'];
    function scan(line) {
      const page = createCanvas(960, 640);
      const ctx = page.getContext('2d');
      ctx.fillStyle = 'white';
      ctx.fillRect(0, 0, page.width, page.height);
      ctx.fillStyle = 'black';
      ctx.font = '30px Arial';
      ctx.fillText(line, 40, 140);
      return page.toBuffer('image/png');
    }
    const pdf = await PDFDocument.create();
    const page = pdf.addPage([480, 320]);
    if (scanned) {
      page.drawImage(await pdf.embedPng(scan('NSRP Form 1 - ' + lines[1])), { x: 0, y: 0, width: 480, height: 320 });
    } else {
      page.drawText('NSRP Form 1', { x: 24, y: 280 });
      const education = pdf.getForm().createTextField('Education');
      education.addToPage(page, { x: 24, y: 160, width: 420, height: 32 });
      education.setText(lines[1]);
      pdf.getForm().updateFieldAppearances();
    }
    function file(i, category, mimeType, name, bytes) {
      return { _id: documentIds[i], length: bytes.length, bytes, contentType: mimeType,
        metadata: { ownerUid: uid, category, mimeType, originalFileName: name } };
    }
    const files = [
      scanned ? file(0, 'resume_upload', 'image/png', 'resume.png', scan(lines[0]))
        : file(0, 'resume_upload', 'text/plain', 'resume.txt', Buffer.from(lines[0])),
      file(1, 'nsrp_form', 'application/pdf', 'nsrp.pdf', Buffer.from(await pdf.save())),
    ];
    const owner = { uid, profileDocumentProcessingConsentAt: new Date(),
      pesoFormData: { entries: [{ fieldKey: 'applicant.skills', value: 'Welding', verified: true, index: 74 }] } };
    const storage = fakeDb(job, files);
    let writes = 0;
    state.db = { collection(name) {
      if (name === 'users') return {
        findOne: async filter => filter.uid === uid ? owner : null,
        updateOne: async (filter, update) => {
          assert.equal(filter.uid, uid);
          assert.equal(filter.profileDocumentProcessingConsentAt.$type, 'date');
          writes++;
          Object.assign(owner, update.$set);
          return { matchedCount: 1 };
        },
      };
      if (name === 'jobPostings') return { find: () => ({
        sort() { return this; }, limit() { return this; },
        toArray: async () => [{ _id: 'test-role-1', title: 'Office clerk', category: 'walk_in_application', status: 'active' }],
      }) };
      return storage.collection(name);
    } };
    await withMcpServer({ job, files, onDraftReady: persistHostedChatGptProfileDraft }, async client => {
      const call = (tool, args = {}) => client.callTool({ name: 'jobkonek_' + tool, arguments: { jobId: job.jobId, ...args } });
      const read = documentId => call('read_profile_document_pages', { documentId, pageStart: 1, pageCount: 3 });
      assert.equal((await call('get_profile_job_context')).isError, undefined);
      assert.equal((await call('list_profile_documents')).isError, undefined);
      assert.equal((await read(documentIds[1])).isError, true);
      for (const [i, documentId] of documentIds.entries()) {
        const result = await read(documentId);
        assert.ok(!result.isError, result.content[0].text);
        assert.equal(result.content.filter(part => part.type === 'image').length, 1);
        assert.equal(JSON.parse(result.content.find(part => part.type === 'text').text).pageCount, 1);
        assert.ok(result.content.find(part => part.type === 'image')?.data.length > 500);
        assert.equal(job.progressStage, i ? 'reading_nsrp' : 'reading_resume');
        const transcript = await call('record_profile_document_page_transcript', { documentId, pageNumber: 1, transcript: lines[i] });
        assert.ok(!transcript.isError, transcript.content[0].text);
      }
      const draft = { profile: { skills: ['Microsoft Excel'], education: ['Senior High School'] },
        fieldEvidence: documentIds.map((documentId, i) => ({
          field: i ? 'education' : 'skills', documentId, pageNumber: 1, quote: lines[i],
        })) };
      const invalid = structuredClone(draft);
      invalid.fieldEvidence[0].quote = 'Unsupported welding qualification';
      assert.equal((await call('save_profile_extraction_draft', invalid)).isError, true);
      assert.equal(writes, 0);
      const result = await call('save_profile_extraction_draft', draft);
      assert.ok(!result.isError, result.content[0].text);
      assert.equal(JSON.parse(result.content[0].text).persisted, true);
      const again = await call('save_profile_extraction_draft', draft);
      assert.equal(JSON.parse(again.content[0].text).duplicate, true);
      assert.equal(writes, 1);
      assert.equal(job.progressStage, 'completed');
      assert.equal(job.mcpActivity.lastTool, 'jobkonek_save_profile_extraction_draft');
      assert.equal(owner.pesoFormData.entries[0].value, 'Welding');
      assert.equal(owner.pesoFormData.entries[0].index, 74);
      assert.equal(owner.pesoFormData.applicantEssentials.education, 'Senior High School');
      assert.ok(owner.profileExtractionConflicts.some(message => message.includes('NSRP skills')));
      assert.deepEqual(owner.aiMatchingExtraction.skills, ['Microsoft Excel']);
      assert.equal(owner.latestAiJobMatch.status, 'ready');
      assert.equal(owner.latestAiJobMatch.results.length, 1);
      assert.equal(owner.latestAiJobMatch.modelVersion, 'peso-mini-ai-v1');
    });
  });
}

 test('MCP diagnostics never expose private request payloads or raw errors', async () => {
  const { safeMcpDiagnostic } = await import('./jobkonek-profile-mcp.js');
  const good = safeMcpDiagnostic({method:'tools/call',tool:'jobkonek_get_profile_job_context',jobId:'65654708-f576-4f4d-861a-42aa49235fb3',auth:'oauth',outcome:'rejected',reason:'profile_job_not_found',token:'PRIVATE'});
  assert.equal(good.reason,'profile_job_not_found');
  assert.equal(good.auth,'oauth');
  assert.equal(good.jobId,'65654708-f576-4f4d-861a-42aa49235fb3');
  assert.doesNotMatch(JSON.stringify(good),/PRIVATE/);
  const bad = safeMcpDiagnostic({method:'PRIVATE',tool:'PRIVATE',jobId:'PRIVATE',auth:'PRIVATE',outcome:'PRIVATE',reason:'PRIVATE'});
  assert.doesNotMatch(JSON.stringify(bad),/PRIVATE/);
  assert.equal(bad.reason,'tool_rejected');
});
