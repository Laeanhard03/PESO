function noStore(res) {
  res.setHeader?.('Cache-Control', 'private, no-store, no-cache, max-age=0, must-revalidate');
  res.setHeader?.('Pragma', 'no-cache');
  res.setHeader?.('Expires', '0');
  res.setHeader?.('X-Robots-Tag', 'noindex, nofollow');
  res.setHeader?.('X-Content-Type-Options', 'nosniff');
}

function send(res, status, payload) {
  noStore(res);
  if (typeof res.status === 'function' && typeof res.json === 'function') {
    return res.status(status).json(payload);
  }

  const body = Buffer.from(JSON.stringify(payload));
  res.writeHead(status, {
    'content-type': 'application/json; charset=utf-8',
    'content-length': body.length,
    'cache-control': 'private, no-store, no-cache, max-age=0, must-revalidate',
    pragma: 'no-cache',
    expires: '0',
    'x-robots-tag': 'noindex, nofollow',
    'x-content-type-options': 'nosniff',
  });
  res.end(body);
  return undefined;
}

function safeStatus(status = {}) {
  if (!status || typeof status !== 'object') status = {};
  const queueDepth = Number(status.queueDepth);
  return {
    authenticated: status.authenticated === true,
    composerFound: status.composerFound === true,
    thinkingEnabled: status.thinkingEnabled === true,
    busy: status.busy === true,
    ready: status.ready === true,
    queueDepth: Number.isFinite(queueDepth) ? Math.max(0, Math.floor(queueDepth)) : 0,
  };
}

function sendMethodNotAllowed(res) {
  res.setHeader?.('Allow', 'GET');
  return send(res, 405, { error: 'method_not_allowed' });
}

const SAFE_PROVIDER_ERRORS = new Set([
  'chatgpt_login_required',
  'chatgpt_thinking_not_enabled',
  'chatgpt_session_busy',
  'chatgpt_provider_not_ready',
]);

export function createOperatorWakeHandler({ manager, env = process.env } = {}) {
  if (!manager || typeof manager.ensureWorkerReady !== 'function') {
    throw new TypeError('A ChatGPT worker manager with ensureWorkerReady() is required.');
  }

  return async function operatorWake(req, res) {
    noStore(res);
    if (req.method !== 'GET') return sendMethodNotAllowed(res);

    // This administrative wake route is deliberately unavailable outside Preview.
    // Vercel Authentication is the access-control boundary for Preview deployments.
    if (String(env.VERCEL_ENV || '') !== 'preview') {
      return send(res, 404, { error: 'not_found' });
    }

    try {
      const result = await manager.ensureWorkerReady();
      const chatgpt = safeStatus(result?.status);
      if (!chatgpt.authenticated || !chatgpt.composerFound ||
          !chatgpt.thinkingEnabled || chatgpt.busy || !chatgpt.ready) {
        return send(res, 503, {
          ok: false,
          error: 'chatgpt_provider_not_ready',
          retryable: true,
          chatgpt,
        });
      }

      return send(res, 200, { ok: true, workerReady: true, chatgpt });
    } catch (error) {
      const code = String(error?.code || '');
      const safeError = SAFE_PROVIDER_ERRORS.has(code) ? code : 'worker_start_failed';
      return send(res, 503, {
        ok: false,
        error: safeError,
        retryable: true,
        chatgpt: safeStatus(manager.getLastStatus?.()),
      });
    }
  };
}
