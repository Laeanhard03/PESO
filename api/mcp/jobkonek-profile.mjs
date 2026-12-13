import { createSyntheticJobkonekProfileMcpHandler } from '../../backend/src/jobkonek-profile-mcp-synthetic.js';

let syntheticHandler;

export default async function handler(req, res) {
  if (process.env.VERCEL_ENV === 'preview') {
    if (process.env.JOBKONEK_MCP_SYNTHETIC_MODE !== '1') {
      res.statusCode = 404;
      res.setHeader('Cache-Control', 'private, no-store');
      res.end('Not found');
      return;
    }
    syntheticHandler ||= createSyntheticJobkonekProfileMcpHandler();
    if (!syntheticHandler) {
      res.statusCode = 503;
      res.setHeader('Cache-Control', 'private, no-store');
      res.end(JSON.stringify({ error: 'synthetic_mcp_not_configured' }));
      return;
    }
    return syntheticHandler(req, res);
  }

  const { default: app } = await import('../../backend/server.js');
  return app(req, res);
}