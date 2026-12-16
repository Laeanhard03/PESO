import { authorizeControlRequest } from './auth.mjs';

function noStore(res) {
  res.setHeader?.('Cache-Control', 'private, no-store, no-cache, max-age=0, must-revalidate');
  res.setHeader?.('Pragma', 'no-cache');
  res.setHeader?.('Expires', '0');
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
    'x-content-type-options': 'nosniff',
  });
  res.end(body);
  return undefined;
}

function methodNotAllowed(res, allow) {
  res.setHeader?.('Allow', allow);
  return send(res, 405, { error: 'method_not_allowed' });
}

function bodyObject(req) {
  if (req.body && typeof req.body === 'object' && !Array.isArray(req.body)) return req.body;
  if (typeof req.body === 'string') {
    try {
      const value = JSON.parse(req.body);
      return value && typeof value === 'object' && !Array.isArray(value) ? value : null;
    } catch {
      return null;
    }
  }
  return null;
}

function authorized(req, env, keyName) {
  return authorizeControlRequest(req.headers?.authorization, env[keyName]).ok;
}

function safeStatus(status = {}) {
  return {
    authenticated: status.authenticated === true,
    composerFound: status.composerFound === true,
    thinkingEnabled: status.thinkingEnabled === true,
    busy: status.busy === true,
    ready: status.ready === true,
    queueDepth: Number.isFinite(Number(status.queueDepth)) ? Number(status.queueDepth) : 0,
  };
}

export function createWorkerApi({ manager, env = process.env } = {}) {
  if (!manager) throw new TypeError('A Sandbox manager is required.');

  return Object.freeze({
    async health(req, res) {
      if (req.method !== 'GET') return methodNotAllowed(res, 'GET');
      return send(res, 200, {
        ok: true,
        service: 'peso-chatgpt-sandbox-worker-controller',
        sandboxName: String(env.WORKER_SANDBOX_NAME || 'peso-chatgpt-worker'),
        region: String(env.WORKER_REGION || 'sin1'),
      });
    },

    async wake(req, res) {
      if (req.method !== 'POST') return methodNotAllowed(res, 'POST');
      if (!authorized(req, env, 'WORKER_SERVICE_SECRET')) {
        return send(res, 401, { error: 'unauthorized' });
      }
      try {
        const state = await manager.ensureSandboxRunning();
        return send(res, 200, {
          ok: true,
          processReady: true,
          chatgpt: safeStatus(state.status),
        });
      } catch {
        return send(res, 503, { error: 'worker_start_failed', retryable: true });
      }
    },

    async jobs(req, res) {
      if (req.method !== 'POST') return methodNotAllowed(res, 'POST');
      if (!authorized(req, env, 'WORKER_SERVICE_SECRET')) {
        return send(res, 401, { error: 'unauthorized' });
      }

      const body = bodyObject(req);
      const jobId = String(body?.jobId || '').trim();
      const instructions = String(body?.instructions || '').trim();
      if (!jobId || !/^[A-Za-z0-9._-]{1,128}$/.test(jobId) ||
          Object.hasOwn(body || {}, 'capabilityToken') ||
          !instructions || instructions.length > 30_000) {
        return send(res, 400, { error: 'invalid_job_payload' });
      }

      try {
        // The app already returned the Mongo job ID. Wait only for gateway
        // admission so authentication failures reach the durable dispatcher.
        // The Sandbox processes the admitted job in the background.
        const admitted = await manager.dispatchJob({ jobId, instructions });
        return send(res, 202, {
          ok: true, jobId, status: admitted.status, duplicate: admitted.duplicate === true,
        });
      } catch (error) {
        const code = String(error?.code || '');
        if (code === 'worker_busy') return send(res, 429, { error: code, retryable: true });
        if (code === 'chatgpt_login_required' || code === 'chatgpt_thinking_not_enabled' ||
            code === 'chatgpt_session_busy' || code === 'chatgpt_provider_not_ready') {
          return send(res, 503, { error: code, retryable: true });
        }
        return send(res, 503, { error: 'job_dispatch_failed', retryable: true });
      }
    },

    async idleStop(req, res) {
      if (req.method !== 'POST') return methodNotAllowed(res, 'POST');
      if (!authorized(req, env, 'WORKER_SERVICE_SECRET')) {
        return send(res, 401, { error: 'unauthorized' });
      }
      try {
        const result = await manager.stopSandboxIfIdle();
        return send(res, 200, { ok: true, ...result });
      } catch {
        return send(res, 503, { error: 'worker_idle_stop_failed', retryable: true });
      }
    },

    async jobStatus(req, res) {
      if (req.method !== 'GET') return methodNotAllowed(res, 'GET');
      if (!authorized(req, env, 'WORKER_SERVICE_SECRET')) {
        return send(res, 401, { error: 'unauthorized' });
      }
      const jobId = String(req.query?.jobId || '').trim();
      if (!/^[A-Za-z0-9._-]{1,128}$/.test(jobId)) {
        return send(res, 400, { error: 'invalid_job_id' });
      }
      try {
        const status = await manager.getJobStatus(jobId);
        return send(res, 200, status);
      } catch (error) {
        if (error?.status === 404 || error?.code === 'job_not_found') {
          return send(res, 404, { error: 'job_not_found' });
        }
        return send(res, 503, { error: 'job_status_unavailable', retryable: true });
      }
    },

    async remoteLogin(req, res) {
      if (req.method !== 'POST') return methodNotAllowed(res, 'POST');
      if (!authorized(req, env, 'WORKER_ADMIN_SECRET')) {
        return send(res, 401, { error: 'unauthorized' });
      }
      try {
        const session = await manager.openRemoteDesktopSession();
        return send(res, 200, {
          ok: true,
          remoteDesktop: session,
        });
      } catch {
        return send(res, 503, { error: 'remote_login_session_unavailable' });
      }
    },

    async remoteLoginClose(req, res) {
      if (req.method !== 'POST') return methodNotAllowed(res, 'POST');
      if (!authorized(req, env, 'WORKER_ADMIN_SECRET')) {
        return send(res, 401, { error: 'unauthorized' });
      }
      try {
        await manager.closeRemoteDesktopSession();
        return send(res, 200, { ok: true, closed: true });
      } catch {
        return send(res, 503, { error: 'remote_login_close_failed' });
      }
    },
  });
}
