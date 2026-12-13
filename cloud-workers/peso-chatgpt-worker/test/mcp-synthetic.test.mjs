import test from 'node:test';
import assert from 'node:assert/strict';
import { createSyntheticMcpHandler } from '../api/mcp-synthetic.mjs';

function responseHarness() {
  return {
    headers: {}, statusCode: 200, body: null,
    setHeader(name, value) { this.headers[name.toLowerCase()] = value; },
    status(code) { this.statusCode = code; return this; },
    json(value) { this.body = value; return this; },
    end(value = '') { this.body = value; return this; },
  };
}

async function send(handler, body, method = 'POST') {
  const res = responseHarness();
  await handler({ method, body }, res);
  return res;
}

test('MCP synthetic endpoint initializes statelessly and advertises only smoke-test tools', async () => {
  const handler = createSyntheticMcpHandler();
  const init = await send(handler, { jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-03-26' } });
  assert.equal(init.statusCode, 200);
  assert.equal(init.body.result.protocolVersion, '2025-03-26');
  assert.match(init.body.result.instructions, /fictional/i);

  const list = await send(handler, { jsonrpc: '2.0', id: 2, method: 'tools/list' });
  assert.deepEqual(list.body.result.tools.map((tool) => tool.name), [
    'jobkonek_get_profile_job_context',
    'jobkonek_list_profile_documents',
    'jobkonek_read_profile_document_pages',
    'jobkonek_save_profile_extraction_draft',
  ]);
  assert.equal(list.headers['cache-control'], 'no-store, max-age=0');
});

test('MCP synthetic endpoint returns only fictional two-page resume content', async () => {
  const handler = createSyntheticMcpHandler();
  const result = await send(handler, {
    jsonrpc: '2.0', id: 3, method: 'tools/call',
    params: {
      name: 'jobkonek_read_profile_document_pages',
      arguments: { jobId: 'jobkonek-synthetic-mcp-smoke-v1', documentId: 'synthetic-resume-001', pageStart: 1, pageCount: 2 },
    },
  });
  const pages = result.body.result.content.map((item) => JSON.parse(item.text));
  assert.equal(pages.length, 2);
  assert.match(pages[0].extractedText, /Alex Demo/);
  assert.match(pages[1].extractedText, /Power BI/);
  assert.equal(result.headers['access-control-allow-origin'], '*');
});

test('MCP synthetic draft tool confirms immediate discard and stores nothing', async () => {
  const handler = createSyntheticMcpHandler();
  const result = await send(handler, {
    jsonrpc: '2.0', id: 4, method: 'tools/call',
    params: {
      name: 'jobkonek_save_profile_extraction_draft',
      arguments: { jobId: 'jobkonek-synthetic-mcp-smoke-v1', profile: { name: 'Alex Demo' }, fieldEvidence: [{ field: 'name' }], conflicts: [] },
    },
  });
  const saved = JSON.parse(result.body.result.content[0].text);
  assert.equal(saved.persisted, false);
  assert.equal(saved.discarded, true);
  assert.equal(saved.syntheticOnly, true);
  assert.equal(saved.acceptedFieldCount, 1);
});

test('MCP synthetic endpoint rejects non-synthetic jobs, unsupported methods, and unknown tools', async () => {
  const handler = createSyntheticMcpHandler();
  const wrongJob = await send(handler, {
    jsonrpc: '2.0', id: 5, method: 'tools/call',
    params: { name: 'jobkonek_get_profile_job_context', arguments: { jobId: 'real-user-job' } },
  });
  assert.equal(wrongJob.body.result.isError, true);
  assert.match(wrongJob.body.result.content[0].text, /synthetic_job_not_found/);

  const unknown = await send(handler, { jsonrpc: '2.0', id: 6, method: 'tools/call', params: { name: 'jobkonek_real_user_data', arguments: {} } });
  assert.equal(unknown.body.result.isError, true);
  assert.match(unknown.body.result.content[0].text, /synthetic_tool_not_found/);

  const get = await send(handler, null, 'GET');
  assert.equal(get.statusCode, 405);
});
