import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
import {
  createSyntheticJobkonekProfileMcpHandler,
  SYNTHETIC_PAGE_TRANSCRIPTS,
  SYNTHETIC_PROFILE_JOB_ID,
} from './jobkonek-profile-mcp-synthetic.js';

const SHARED = 'synthetic-jobkonek-shared-bearer-token-0123456789';
const JOB_SECRET = 'synthetic-jobkonek-capability-secret-0123456789';

async function withSyntheticClient(run, authorization = SHARED, oauthAccessTokenVerifier) {
  const handler = createSyntheticJobkonekProfileMcpHandler({
    env: {
      VERCEL_ENV: 'preview',
      JOBKONEK_MCP_SYNTHETIC_MODE: '1',
      JOBKONEK_MCP_SHARED_TOKEN: SHARED,
      PESO_JOBKONEK_MCP_JOB_SECRET: JOB_SECRET,
    },
    oauthAccessTokenVerifier,
  });
  assert.equal(typeof handler, 'function');
  const server = createServer((req, res) => void handler(req, res));
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const transport = new StreamableHTTPClientTransport(
    new URL('http://127.0.0.1:' + server.address().port + '/api/mcp/jobkonek-profile'),
    { requestInit: { headers: { Authorization: 'Bearer ' + authorization } } },
  );
  const client = new Client({ name: 'jobkonek-synthetic-preview-test', version: '1.0.0' }, { capabilities: {} });
  try {
    await client.connect(transport);
    await run(client);
  } finally {
    await client.close().catch(() => {});
    await new Promise((resolve) => server.close(resolve));
  }
}

test('synthetic MCP is disabled unless Vercel is Preview with explicit synthetic mode', () => {
  assert.equal(createSyntheticJobkonekProfileMcpHandler({ env: { VERCEL_ENV: 'production', JOBKONEK_MCP_SYNTHETIC_MODE: '1', JOBKONEK_MCP_SHARED_TOKEN: SHARED, PESO_JOBKONEK_MCP_JOB_SECRET: JOB_SECRET } }), null);
  assert.equal(createSyntheticJobkonekProfileMcpHandler({ env: { VERCEL_ENV: 'preview', JOBKONEK_MCP_SYNTHETIC_MODE: '0', JOBKONEK_MCP_SHARED_TOKEN: SHARED, PESO_JOBKONEK_MCP_JOB_SECRET: JOB_SECRET } }), null);
  assert.equal(createSyntheticJobkonekProfileMcpHandler({ env: { VERCEL_ENV: 'preview', JOBKONEK_MCP_SYNTHETIC_MODE: '1', JOBKONEK_MCP_SHARED_TOKEN: 'short', PESO_JOBKONEK_MCP_JOB_SECRET: JOB_SECRET } }), null);
});

test('synthetic Preview MCP lists tools, reads all pages and accepts a draft without touching a real database', async () => {
  await withSyntheticClient(async (client) => {
    const tools = await client.listTools();
    assert.deepEqual(
      tools.tools.map((tool) => tool.name).sort(),
      [
        'jobkonek_get_mini_ai_schema',
        'jobkonek_get_profile_job_context',
        'jobkonek_list_profile_documents',
        'jobkonek_read_profile_document_pages',
        'jobkonek_record_profile_document_page_transcript',
        'jobkonek_report_profile_processing_error',
        'jobkonek_save_profile_extraction_draft',
      ].sort(),
    );
    for (const tool of tools.tools) {
      assert.equal(Object.hasOwn(tool.inputSchema?.properties || {}, 'capabilityToken'), false);
    }

    const context = await client.callTool({
      name: 'jobkonek_get_profile_job_context',
      arguments: { jobId: SYNTHETIC_PROFILE_JOB_ID },
    });
    assert.equal(context.isError, undefined);
    assert.match(context.content.find((item) => item.type === 'text').text, /Synthetic Senior High School/);

    const schema = await client.callTool({
      name: 'jobkonek_get_mini_ai_schema',
      arguments: { jobId: SYNTHETIC_PROFILE_JOB_ID },
    });
    assert.equal(schema.isError, undefined);
    assert.match(schema.content.find((item) => item.type === 'text').text, /peso-mini-ai-applicant-v1/);

    const listed = await client.callTool({
      name: 'jobkonek_list_profile_documents',
      arguments: { jobId: SYNTHETIC_PROFILE_JOB_ID },
    });
    assert.equal(listed.isError, undefined);
    const docs = JSON.parse(listed.content.find((item) => item.type === 'text').text);
    assert.equal(docs.length, 1);
    assert.equal(docs[0].fileName, 'SYNTHETIC-resume-example.pdf');
    const documentId = docs[0].documentId;

    const pages = await client.callTool({
      name: 'jobkonek_read_profile_document_pages',
      arguments: { jobId: SYNTHETIC_PROFILE_JOB_ID, documentId, pageStart: 1, pageCount: 2 },
    });
    assert.equal(pages.isError, undefined);
    const pageText = pages.content.filter((item) => item.type === 'text').map((item) => item.text).join('\n');
    assert.match(pageText, /page_image_for_chatgpt_reading/);
    assert.equal(pages.content.filter((item) => item.type === 'text').length, 2);
    assert.equal(pages.content.filter((item) => item.type === 'image').length, 2);

    for (const pageNumber of [1, 2]) {
      const transcript = await client.callTool({
        name: 'jobkonek_record_profile_document_page_transcript',
        arguments: {
          jobId: SYNTHETIC_PROFILE_JOB_ID,
          documentId,
          pageNumber,
          transcript: SYNTHETIC_PAGE_TRANSCRIPTS[pageNumber],
        },
      });
      assert.equal(transcript.isError, undefined);
      assert.match(transcript.content.find((item) => item.type === 'text').text, /transcript_recorded/);
    }

    const save = await client.callTool({
      name: 'jobkonek_save_profile_extraction_draft',
      arguments: {
        jobId: SYNTHETIC_PROFILE_JOB_ID,
        profile: { skills: ['Microsoft Excel', 'Customer service'], education: [], occupationCategories: [] },
        fieldEvidence: [
          { field: 'skills', documentId, pageNumber: 1, quote: 'Microsoft Excel' },
          { field: 'skills', documentId, pageNumber: 2, quote: 'Customer service' },
        ],
        conflicts: [],
      },
    });
    assert.equal(save.isError, undefined);
    const saved = JSON.parse(save.content.find((item) => item.type === 'text').text);
    assert.equal(saved.status, 'draft_ready');
    assert.equal(saved.persisted, false);
    assert.match(saved.goMiniAi, /synthetic_preview_only_not_persisted/);

    const duplicate = await client.callTool({
      name: 'jobkonek_save_profile_extraction_draft',
      arguments: {
        jobId: SYNTHETIC_PROFILE_JOB_ID,
        profile: { skills: ['Microsoft Excel'], education: [], occupationCategories: [] },
        fieldEvidence: [
          { field: 'skills', documentId, pageNumber: 1, quote: 'Microsoft Excel' },
        ],
        conflicts: [],
      },
    });
    assert.equal(duplicate.isError, undefined);
    assert.match(duplicate.content.find((item) => item.type === 'text').text, /duplicate/);
  });
});

test('synthetic Preview MCP rejects a wrong bearer token', async () => {
  await assert.rejects(
    withSyntheticClient(async () => {
      assert.fail('Unauthenticated MCP client must not initialize.');
    }, 'wrong-bearer-token'),
  );
});

test('synthetic Preview MCP accepts the native ChatGPT OAuth bearer', async () => {
  let verified = false;
  await withSyntheticClient(async (client) => {
    const tools = await client.listTools();
    assert.ok(tools.tools.some((tool) => tool.name === 'jobkonek_get_profile_job_context'));
    assert.equal(verified, true);
  }, 'chatgpt-oauth-access-token', async (token) => {
    verified = token === 'chatgpt-oauth-access-token';
    return verified ? { role: 'admin', scopes: ['profile:process'] } : null;
  });
});
