import test from 'node:test';
import assert from 'node:assert/strict';
import { createJobkonekMcpClient } from '../src/jobkonek-mcp-client.mjs';

const token = 'test-shared-bearer-token-that-is-long-enough-012345';
const capability = 'per-job-private-capability-token-0123456789';
const jobId = 'job-synthetic-17';
const documentId = 'doc-synthetic-1';

function response(value, status = 200) {
  return new Response(value === null ? null : JSON.stringify(value), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

test('worker MCP client keeps both secrets in headers and collects every page before saving', async () => {
  const requests = [];
  const fetchImpl = async (_url, options) => {
    const body = JSON.parse(options.body);
    requests.push({ method: body.method, params: body.params, headers: options.headers });
    if (body.method === 'notifications/initialized') return response(null, 202);
    if (body.method === 'initialize') return response({ jsonrpc: '2.0', id: body.id, result: { protocolVersion: '2025-03-26' } });
    if (body.method === 'tools/list') return response({
      jsonrpc: '2.0', id: body.id,
      result: { tools: [
        { name: 'jobkonek_get_profile_job_context', inputSchema: { properties: { jobId: {} } } },
        { name: 'jobkonek_list_profile_documents', inputSchema: { properties: { jobId: {} } } },
        { name: 'jobkonek_read_profile_document_pages', inputSchema: { properties: { jobId: {} } } },
        { name: 'jobkonek_save_profile_extraction_draft', inputSchema: { properties: { jobId: {}, profile: {} } } },
      ] },
    });
    if (body.method !== 'tools/call') throw new Error('unexpected method ' + body.method);
    const { name, arguments: args } = body.params;
    let text;
    if (name === 'jobkonek_get_profile_job_context') {
      text = JSON.stringify({ jobId, supplementalFormEvidence: 'Synthetic education: Senior High School.' });
    } else if (name === 'jobkonek_list_profile_documents') {
      text = JSON.stringify([{ documentId, fileName: 'synthetic.pdf', mimeType: 'application/pdf', category: 'resume_pdf' }]);
    } else if (name === 'jobkonek_read_profile_document_pages') {
      const count = Math.min(args.pageCount, 3);
      const pages = Array.from({ length: count }, (_, i) => ({
        documentId,
        fileName: 'synthetic.pdf',
        pageNumber: args.pageStart + i,
        pageCount: 4,
        extractedText: 'Synthetic evidence page ' + (args.pageStart + i),
        ocrConfidence: 0.99,
        redactedRegions: 1,
      }));
      text = pages.map((p) => JSON.stringify(p));
    } else if (name === 'jobkonek_save_profile_extraction_draft') {
      assert.deepEqual(args.profile.skills, ['Excel']);
      assert.equal(args.fieldEvidence.length, 1);
      text = JSON.stringify({ status: 'draft_ready', persisted: true, conflicts: 0, duplicate: false });
    } else {
      throw new Error('unexpected tool ' + name);
    }
    const content = Array.isArray(text)
      ? text.map((value) => ({ type: 'text', text: value }))
      : [{ type: 'text', text }];
    return response({ jsonrpc: '2.0', id: body.id, result: { content } });
  };

  const client = createJobkonekMcpClient({
    endpoint: 'https://mcp.example.test/api/mcp/jobkonek-profile',
    sharedToken: token,
    capabilityToken: capability,
    protectionBypass: 'preview-bypass-only',
    fetchImpl,
  });
  const evidence = await client.collectEvidence(jobId);
  assert.equal(evidence.pages.length, 4);
  assert.deepEqual(evidence.pageCoverage, [{ documentId, pageCount: 4, pagesRead: 4 }]);
  assert.equal(evidence.pages[3].pageNumber, 4);

  const promptBoundary = JSON.stringify(evidence);
  assert.match(promptBoundary, /Synthetic evidence page 4/);
  assert.doesNotMatch(promptBoundary, /private-capability-token|test-shared-bearer-token/);

  const saved = await client.saveDraft(jobId, {
    profile: { skills: ['Excel'] },
    fieldEvidence: [{ field: 'skills', documentId, pageNumber: 1, quote: 'Excel' }],
    conflicts: [],
  });
  assert.equal(saved.status, 'draft_ready');
  assert.equal(saved.persisted, true);

  const toolCalls = requests.filter((r) => r.method === 'tools/call');
  assert.deepEqual(toolCalls.map((r) => r.params.name), [
    'jobkonek_get_profile_job_context',
    'jobkonek_list_profile_documents',
    'jobkonek_read_profile_document_pages',
    'jobkonek_read_profile_document_pages',
    'jobkonek_save_profile_extraction_draft',
  ]);
  for (const request of requests) {
    assert.equal(request.headers.Authorization, 'Bearer ' + token);
    assert.equal(request.headers['X-JobKonek-Capability'], capability);
    assert.equal(request.headers['x-vercel-protection-bypass'], 'preview-bypass-only');
    assert.doesNotMatch(JSON.stringify(request.params), /private-capability-token|test-shared-bearer-token|preview-bypass-only/);
  }
});

test('worker MCP client refuses incomplete page batches rather than saving partial evidence', async () => {
  const fetchImpl = async (_url, options) => {
    const body = JSON.parse(options.body);
    if (body.method === 'notifications/initialized') return response(null, 202);
    if (body.method === 'initialize') return response({ jsonrpc: '2.0', id: body.id, result: { protocolVersion: '2025-03-26' } });
    if (body.method === 'tools/list') return response({
      jsonrpc: '2.0', id: body.id,
      result: { tools: ['jobkonek_get_profile_job_context','jobkonek_list_profile_documents','jobkonek_read_profile_document_pages','jobkonek_save_profile_extraction_draft'].map(name => ({ name, inputSchema: { properties: {} } })) },
    });
    const { name } = body.params;
    const value = name === 'jobkonek_get_profile_job_context'
      ? { jobId, supplementalFormEvidence: '' }
      : name === 'jobkonek_list_profile_documents'
        ? [{ documentId, fileName: 'synthetic.pdf' }]
        : [{ documentId, pageNumber: 1, pageCount: 2, extractedText: 'only page one' }];
    return response({ jsonrpc: '2.0', id: body.id, result: { content: [{ type: 'text', text: JSON.stringify(value) }] } });
  };
  const client = createJobkonekMcpClient({ endpoint: 'https://mcp.example.test', sharedToken: token, capabilityToken: capability, fetchImpl });
  await assert.rejects(client.collectEvidence(jobId), { code: 'jobkonek_mcp_page_incomplete' });
});

test('worker MCP client requires HTTPS except for loopback test endpoints', () => {
  assert.throws(() => createJobkonekMcpClient({ endpoint: 'http://example.test/mcp', sharedToken: token, capabilityToken: capability }), /HTTPS/);
});
test('allows a supplemental-only profile job and still saves its evidence-backed draft', async () => {
  const called = [];
  const fetchImpl = async (_url, options) => {
    const body = JSON.parse(options.body);
    if (body.method === 'notifications/initialized') return response(null, 202);
    if (body.method === 'initialize') return response({ jsonrpc: '2.0', id: body.id, result: { protocolVersion: '2025-03-26' } });
    if (body.method === 'tools/list') return response({
      jsonrpc: '2.0', id: body.id,
      result: { tools: [
        'jobkonek_get_profile_job_context',
        'jobkonek_list_profile_documents',
        'jobkonek_read_profile_document_pages',
        'jobkonek_save_profile_extraction_draft',
      ].map(name => ({ name, inputSchema: { properties: { jobId: {} } } })) },
    });
    const { name } = body.params;
    called.push(name);
    const value = name === 'jobkonek_get_profile_job_context'
      ? { jobId, supplementalFormEvidence: 'Skills: Excel' }
      : name === 'jobkonek_list_profile_documents'
        ? []
        : { status: 'draft_ready', persisted: false, conflicts: 0, duplicate: false };
    return response({ jsonrpc: '2.0', id: body.id, result: { content: [{ type: 'text', text: JSON.stringify(value) }] } });
  };
  const client = createJobkonekMcpClient({
    endpoint: 'https://mcp.example.test',
    sharedToken: token,
    capabilityToken: capability,
    fetchImpl,
  });
  const evidence = await client.collectEvidence(jobId);
  assert.equal(evidence.documents.length, 0);
  assert.equal(evidence.pages.length, 0);
  assert.equal(evidence.supplementalFormEvidence, 'Skills: Excel');
  const saved = await client.saveDraft(jobId, { profile: { skills: ['Excel'] }, fieldEvidence: [], conflicts: [] });
  assert.equal(saved.status, 'draft_ready');
  assert.deepEqual(called, [
    'jobkonek_get_profile_job_context',
    'jobkonek_list_profile_documents',
    'jobkonek_save_profile_extraction_draft',
  ]);
});

test('worker MCP client rejects a page batch whose page numbers do not match the requested range', async () => {
  const fetchImpl = async (_url, options) => {
    const body = JSON.parse(options.body);
    if (body.method === 'notifications/initialized') return response(null, 202);
    if (body.method === 'initialize') return response({ jsonrpc: '2.0', id: body.id, result: { protocolVersion: '2025-03-26' } });
    if (body.method === 'tools/list') return response({
      jsonrpc: '2.0', id: body.id,
      result: { tools: ['jobkonek_get_profile_job_context','jobkonek_list_profile_documents','jobkonek_read_profile_document_pages','jobkonek_save_profile_extraction_draft'].map(name => ({ name, inputSchema: { properties: {} } })) },
    });
    const { name } = body.params;
    const value = name === 'jobkonek_get_profile_job_context'
      ? { jobId, supplementalFormEvidence: '' }
      : name === 'jobkonek_list_profile_documents'
        ? [{ documentId, fileName: 'synthetic.pdf' }]
        : { documentId, pageNumber: 2, pageCount: 2, extractedText: 'page two returned for page one' };
    return response({ jsonrpc: '2.0', id: body.id, result: { content: [{ type: 'text', text: JSON.stringify(value) }] } });
  };
  const client = createJobkonekMcpClient({ endpoint: 'https://mcp.example.test', sharedToken: token, capabilityToken: capability, fetchImpl });
  await assert.rejects(client.collectEvidence(jobId), { code: 'jobkonek_mcp_page_mismatch' });
});