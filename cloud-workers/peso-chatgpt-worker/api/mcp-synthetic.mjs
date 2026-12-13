const protocolVersion = '2025-03-26';
const jobId = 'jobkonek-synthetic-mcp-smoke-v1';
const documentId = 'synthetic-resume-001';
const pageText = Object.freeze({
  1: [
    'FICTIONAL DEMO RESUME',
    'Name: Alex Demo',
    'Email: alex.demo@example.invalid',
    'Location: Sample City, Philippines',
    'Summary: Business operations analyst with experience in reporting and process improvement.',
    'Experience: Operations Assistant at Example Services, 2022–2024.',
  ].join('\n'),
  2: [
    'Education: Bachelor of Science in Information Systems, Example College, 2020.',
    'Training: TESDA Cookery NC II (synthetic sample).',
    'Skills: Microsoft Excel, SQL, Power BI, customer service, data reporting.',
  ].join('\n'),
});

const text = (value) => ({ type: 'text', text: JSON.stringify(value) });
const ok = (id, result) => ({ jsonrpc: '2.0', id, result });
const fail = (id, code, message) => ({ jsonrpc: '2.0', id, error: { code, message } });

const toolDefinitions = [
  {
    name: 'jobkonek_get_profile_job_context',
    description: 'Get the fixed synthetic applicant context for the MCP connection smoke test.',
    inputSchema: { type: 'object', properties: { jobId: { type: 'string' } }, required: ['jobId'], additionalProperties: false },
  },
  {
    name: 'jobkonek_list_profile_documents',
    description: 'List the single fixed synthetic two-page resume used by the MCP smoke test.',
    inputSchema: { type: 'object', properties: { jobId: { type: 'string' } }, required: ['jobId'], additionalProperties: false },
  },
  {
    name: 'jobkonek_read_profile_document_pages',
    description: 'Read pages from the fixed synthetic resume. Only pages 1 and 2 are available.',
    inputSchema: {
      type: 'object',
      properties: {
        jobId: { type: 'string' }, documentId: { type: 'string' },
        pageStart: { type: 'integer', minimum: 1, maximum: 2 },
        pageCount: { type: 'integer', minimum: 1, maximum: 2 },
      },
      required: ['jobId', 'documentId', 'pageStart', 'pageCount'], additionalProperties: false,
    },
  },
  {
    name: 'jobkonek_save_profile_extraction_draft',
    description: 'Accept a synthetic extraction draft for the smoke test and immediately discard it; nothing is stored.',
    inputSchema: {
      type: 'object',
      properties: {
        jobId: { type: 'string' }, profile: { type: 'object' },
        fieldEvidence: { type: 'array' }, conflicts: { type: 'array' },
      },
      required: ['jobId', 'profile', 'fieldEvidence', 'conflicts'], additionalProperties: false,
    },
  },
];

function syntheticTool(name, args) {
  if (args?.jobId !== jobId) return { isError: true, content: [text({ error: 'synthetic_job_not_found' })] };

  if (name === 'jobkonek_get_profile_job_context') {
    return { content: [text({
      jobId,
      supplementalFormEvidence: 'Fictional demo only. This fixed fixture is for testing the custom MCP connection.',
    })] };
  }
  if (name === 'jobkonek_list_profile_documents') {
    return { content: [text([{
      documentId,
      fileName: 'synthetic-resume.pdf',
      mimeType: 'application/pdf',
      category: 'resume_pdf',
      pageCount: 2,
    }])] };
  }
  if (name === 'jobkonek_read_profile_document_pages') {
    if (args.documentId !== documentId || !Number.isInteger(args.pageStart) ||
        !Number.isInteger(args.pageCount) || args.pageStart < 1 || args.pageCount < 1 ||
        args.pageStart + args.pageCount > 3) {
      return { isError: true, content: [text({ error: 'synthetic_page_range_invalid' })] };
    }
    const pages = Array.from({ length: args.pageCount }, (_, offset) => {
      const pageNumber = args.pageStart + offset;
      return {
        documentId,
        fileName: 'synthetic-resume.pdf',
        pageNumber,
        pageCount: 2,
        extractedText: pageText[pageNumber],
        ocrConfidence: 1,
        redactedRegions: 0,
      };
    });
    return { content: pages.map(text) };
  }
  if (name === 'jobkonek_save_profile_extraction_draft') {
    const fieldCount = args?.profile && typeof args.profile === 'object'
      ? Object.keys(args.profile).length
      : 0;
    const evidenceCount = Array.isArray(args?.fieldEvidence) ? args.fieldEvidence.length : 0;
    return { content: [text({
      status: 'draft_ready',
      persisted: false,
      syntheticOnly: true,
      discarded: true,
      acceptedFieldCount: fieldCount,
      evidenceCount,
    })] };
  }
  return { isError: true, content: [text({ error: 'synthetic_tool_not_found' })] };
}

export function createSyntheticMcpHandler() {
  return async function handler(req, res) {
    res.setHeader('Cache-Control', 'no-store, max-age=0');
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'POST, GET, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Accept, MCP-Protocol-Version, MCP-Session-Id, Last-Event-ID');

    if (req.method === 'OPTIONS') {
      res.statusCode = 204;
      return res.end();
    }
    if (req.method === 'GET') {
      res.statusCode = 405;
      res.setHeader('Allow', 'POST, OPTIONS');
      return res.end();
    }
    if (req.method !== 'POST') {
      res.statusCode = 405;
      res.setHeader('Allow', 'POST, OPTIONS');
      return res.end();
    }

    let body = req.body;
    if (typeof body === 'string') {
      try { body = JSON.parse(body); } catch { body = null; }
    }
    if (!body || typeof body !== 'object' || typeof body.method !== 'string') {
      res.statusCode = 400;
      return res.end(JSON.stringify(fail(null, -32700, 'Invalid JSON-RPC request.')));
    }

    const { id = null, method, params = {} } = body;
    if (method === 'notifications/initialized' || method.startsWith('notifications/')) {
      res.statusCode = 202;
      return res.end();
    }
    if (method === 'initialize') {
      return res.status(200).json(ok(id, {
        protocolVersion,
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: 'peso-synthetic-mcp-smoke', version: '1.0.0' },
        instructions: 'Synthetic smoke test only. All information is fictional. Draft submissions are immediately discarded.',
      }));
    }
    if (method === 'ping') return res.status(200).json(ok(id, {}));
    if (method === 'tools/list') return res.status(200).json(ok(id, { tools: toolDefinitions }));
    if (method === 'tools/call') {
      if (!toolDefinitions.some((tool) => tool.name === params?.name)) {
        return res.status(200).json(ok(id, { isError: true, content: [text({ error: 'synthetic_tool_not_found' })] }));
      }
      return res.status(200).json(ok(id, syntheticTool(params.name, params.arguments || {})));
    }
    return res.status(200).json(fail(id, -32601, 'Method not found.'));
  };
}

export default createSyntheticMcpHandler();
