import { randomBytes } from 'node:crypto';
import { getHostedRuntimeConfig } from './runtime-config.mjs';

const DEFAULT_REGION = 'sin1';
const DEFAULT_HEALTH_ATTEMPTS = 30;
const DEFAULT_HEALTH_DELAY_MS = 1_000;
const REMOTE_DESKTOP_USERNAME = 'jobkonek-admin';

const REMOTE_DESKTOP_START_SCRIPT = String.raw`set -euo pipefail
umask 077
: "\${PESO_REMOTE_DESKTOP_PASSWORD:?missing one-time remote desktop password}"
: "\${PESO_REMOTE_DESKTOP_USERNAME:?missing remote desktop username}"
mkdir -p /dev/shm
printf '%s:%s\n' "$PESO_REMOTE_DESKTOP_USERNAME" "$PESO_REMOTE_DESKTOP_PASSWORD" > /dev/shm/peso-chatgpt-http-auth
chmod 600 /dev/shm/peso-chatgpt-http-auth
stop_existing() {
  local pid_file="$1"
  local expected="$2"
  if [ -f "$pid_file" ]; then
    local pid
    pid="$(cat "$pid_file" 2>/dev/null || true)"
    if [[ "$pid" =~ ^[0-9]+$ ]] && [ -r "/proc/$pid/cmdline" ]; then
      local command_line
      command_line="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
      case "$command_line" in *"$expected"*) kill "$pid" 2>/dev/null || true ;; esac
    fi
    rm -f "$pid_file"
  fi
}
stop_existing /dev/shm/peso-chatgpt-x11vnc.pid x11vnc
stop_existing /dev/shm/peso-chatgpt-websockify.pid websockify
nohup x11vnc -display "\${DISPLAY:-:99}" -rfbport 5900 -localhost -forever -shared \
  -nopw -noxdamage >/tmp/peso-chatgpt-vnc.log 2>&1 </dev/null &
echo $! > /dev/shm/peso-chatgpt-x11vnc.pid
nohup env PYTHONPATH=/vercel/sandbox/provider websockify --web=/usr/share/novnc --web-auth \
  --auth-plugin=websockify_auth.FileBasicHTTPAuth --auth-source=/dev/shm/peso-chatgpt-http-auth \
  --heartbeat=30 --timeout=2700 0.0.0.0:6080 localhost:5900 \
  >/tmp/peso-chatgpt-novnc.log 2>&1 </dev/null &
echo $! > /dev/shm/peso-chatgpt-websockify.pid
`;

const REMOTE_DESKTOP_STOP_SCRIPT = String.raw`set -euo pipefail
stop_existing() {
  local pid_file="$1"
  local expected="$2"
  if [ -f "$pid_file" ]; then
    local pid
    pid="$(cat "$pid_file" 2>/dev/null || true)"
    if [[ "$pid" =~ ^[0-9]+$ ]] && [ -r "/proc/$pid/cmdline" ]; then
      local command_line
      command_line="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
      case "$command_line" in *"$expected"*) kill "$pid" 2>/dev/null || true ;; esac
    fi
    rm -f "$pid_file"
  fi
}
stop_existing /dev/shm/peso-chatgpt-websockify.pid websockify
stop_existing /dev/shm/peso-chatgpt-x11vnc.pid x11vnc
rm -f /dev/shm/peso-chatgpt-http-auth
`;

function requiredSecret(env) {
  const value = String(env.WORKER_CONTROL_SECRET || '');
  if (value.length < 32) {
    throw new TypeError('WORKER_CONTROL_SECRET must contain at least 32 characters.');
  }
  return value;
}

function parseJson(response) {
  return response.json().catch(() => ({}));
}

function isReady(status) {
  return status?.status === 'ok' &&
    status?.authenticated === true &&
    status?.composerFound === true &&
    status?.thinkingEnabled === true &&
    status?.busy !== true &&
    status?.ready === true;
}

async function requireOk(response, message) {
  if (!response.ok) throw new Error(message + ' (' + response.status + ').');
  return parseJson(response);
}

export function createSandboxManager({
  Sandbox,
  env = process.env,
  fetchImpl = globalThis.fetch,
  bootstrapFresh,
  bootstrapResume,
  sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
  healthAttempts = DEFAULT_HEALTH_ATTEMPTS,
  healthDelayMs = DEFAULT_HEALTH_DELAY_MS,
} = {}) {
  if (!Sandbox || typeof Sandbox.get !== 'function') {
    throw new TypeError('The Vercel Sandbox SDK is required.');
  }
  if (typeof fetchImpl !== 'function') throw new TypeError('fetchImpl is required.');
  if (typeof bootstrapFresh !== 'function' || typeof bootstrapResume !== 'function') {
    throw new TypeError('Fresh and resume bootstrap functions are required.');
  }
  if (!Number.isInteger(healthAttempts) || healthAttempts < 1 || healthAttempts > 90) {
    throw new TypeError('healthAttempts must be between 1 and 90.');
  }

  const controlSecret = requiredSecret(env);
  const sandboxName = String(env.WORKER_SANDBOX_NAME || 'peso-chatgpt-worker').trim();
  const region = String(env.WORKER_REGION || DEFAULT_REGION).trim();
  const runtime = getHostedRuntimeConfig(env);
  if (!sandboxName || !region) throw new TypeError('Worker Sandbox name and region are required.');

  let managerFlight = null;
  const dispatchFlights = new Map();
  let activeSandbox = null;
  let lastReadyStatus = null;
  let lastWorkerUrl = null;

  async function waitForProcess(sandbox) {
    const waitStartedAt = Date.now();
    console.info(JSON.stringify({ event: 'sandbox_process_health_wait_started', sandboxName, attempts: healthAttempts }));
    const workerUrl = sandbox.domain(runtime.port);
    let validUrl = false;
    try { validUrl = new URL(workerUrl).protocol === 'https:'; } catch {}
    console.info(JSON.stringify({ event: 'sandbox_process_health_domain_checked', validUrl, portConfigured: Number.isInteger(runtime.port) }));
    if (!validUrl) throw new Error('Sandbox returned an invalid worker URL.');

    for (let attempt = 0; attempt < healthAttempts; attempt += 1) {
      const attemptStartedAt = Date.now();
      try {
        const baseUrl = workerUrl.endsWith('/') ? workerUrl.slice(0, -1) : workerUrl;
        const response = await fetchImpl(baseUrl + '/health', {
          method: 'GET',
          headers: { Accept: 'application/json' },
          signal: AbortSignal.timeout(5_000),
        });
        const status = await parseJson(response);
        const serviceReady = status?.service === 'peso-chatgpt-sandbox-worker';
        const statusOk = status?.status === 'ok';
        console.info(JSON.stringify({
          event: 'sandbox_process_health_attempt',
          attempt: attempt + 1,
          elapsedMs: Date.now() - attemptStartedAt,
          httpStatus: response.status,
          serviceReady,
          statusOk,
        }));
        if (response.ok && statusOk && serviceReady) {
          lastWorkerUrl = workerUrl;
          activeSandbox = sandbox;
          console.info(JSON.stringify({ event: 'sandbox_process_health_ready', elapsedMs: Date.now() - waitStartedAt, attempt: attempt + 1 }));
          return {
            sandbox,
            workerUrl,
            status: {
              authenticated: status.authenticated === true,
              composerFound: status.composerFound === true,
              thinkingEnabled: status.thinkingEnabled === true,
              busy: status.busy === true,
              ready: status.ready === true,
              queueDepth: Number.isFinite(Number(status.queueDepth)) ? Number(status.queueDepth) : 0,
            },
          };
        }
      } catch (error) {
        const rawCode = String(error?.cause?.code || error?.code || '');
        const errorCode = /^[A-Z0-9_]{1,48}$/.test(rawCode) ? rawCode : undefined;
        console.info(JSON.stringify({ event: 'sandbox_process_health_error', attempt: attempt + 1, elapsedMs: Date.now() - attemptStartedAt, errorType: String(error?.name || 'Error'), errorCode }));
      }
      if (attempt + 1 < healthAttempts) await sleep(healthDelayMs);
    }
    console.info(JSON.stringify({ event: 'sandbox_process_health_timeout', elapsedMs: Date.now() - waitStartedAt, attempts: healthAttempts }));
    throw new Error('Hosted ChatGPT worker process did not become available.');
  }

  async function waitForWorker(sandbox) {
    const waitStartedAt = Date.now();
    console.info(JSON.stringify({ event: 'hosted_worker_health_wait_started', sandboxName, attempts: healthAttempts }));
    const workerUrl = sandbox.domain(runtime.port);
    if (typeof workerUrl !== 'string' || !/^https:\/\//i.test(workerUrl)) {
      throw new Error('Sandbox returned an invalid worker URL.');
    }

    let lastError = 'worker_health_timeout';
    for (let attempt = 0; attempt < healthAttempts; attempt += 1) {
      const attemptStartedAt = Date.now();
      try {
        const response = await fetchImpl(workerUrl.replace(/\/$/, '') + '/health', {
          method: 'GET',
          headers: {
            Accept: 'application/json',
            Authorization: 'Bearer ' + controlSecret,
          },
          signal: AbortSignal.timeout(5_000),
        });
        const status = await parseJson(response);
        const ready = response.ok && isReady(status);
        console.info(JSON.stringify({
          event: 'hosted_worker_health_attempt',
          attempt: attempt + 1,
          elapsedMs: Date.now() - attemptStartedAt,
          httpStatus: response.status,
          authenticated: status?.authenticated === true,
          thinkingEnabled: status?.thinkingEnabled === true,
          busy: status?.busy === true,
          ready,
        }));
        if (ready) {
          lastReadyStatus = {
            authenticated: true,
            composerFound: true,
            thinkingEnabled: true,
            ready: true,
            queueDepth: Number.isFinite(Number(status.queueDepth)) ? Number(status.queueDepth) : 0,
          };
          lastWorkerUrl = workerUrl;
          activeSandbox = sandbox;
          console.info(JSON.stringify({ event: 'hosted_worker_health_ready', elapsedMs: Date.now() - waitStartedAt, attempt: attempt + 1 }));
          return { sandbox, workerUrl, status: lastReadyStatus };
        }
        if (response.status === 401) {
          throw new Error('Hosted worker rejected its configured control credential.');
        }
        lastError = status?.authenticated !== true
          ? 'chatgpt_login_required'
          : status?.thinkingEnabled !== true
            ? 'chatgpt_thinking_not_enabled'
            : status?.busy === true
              ? 'chatgpt_session_busy'
              : 'chatgpt_provider_not_ready';
      } catch (error) {
        const rawCode = String(error?.cause?.code || error?.code || '');
        const errorCode = /^[A-Z0-9_]{1,48}$/.test(rawCode) ? rawCode : undefined;
        console.info(JSON.stringify({ event: 'hosted_worker_health_error', attempt: attempt + 1, elapsedMs: Date.now() - attemptStartedAt, errorType: String(error?.name || 'Error'), errorCode }));
        if (String(error?.message || '').includes('rejected its configured')) throw error;
        lastError = 'worker_health_unavailable';
      }
      if (attempt + 1 < healthAttempts) await sleep(healthDelayMs);
    }

    console.info(JSON.stringify({ event: 'hosted_worker_health_timeout', elapsedMs: Date.now() - waitStartedAt, attempts: healthAttempts, lastError }));
    const error = new Error('Hosted ChatGPT worker is not ready: ' + lastError);
    error.code = lastError;
    throw error;
  }
  async function ensureSandboxRunning() {
    if (managerFlight) return managerFlight;

    managerFlight = (async () => {
      const started = Date.now();
      // A missing worker is an operator issue. Never provision a substitute
      // with a blank browser profile or select another ChatGPT account.
      const sandbox = await Sandbox.get({
        name: sandboxName,
        resume: true,
        onResume: async (instance) => {
          const resumeStartedAt = Date.now();
          console.info(JSON.stringify({ event: 'sandbox_on_resume_started' }));
          const options = {
            controlSecret,
            profileDir: runtime.profileDir,
            userDataDir: runtime.userDataDir,
            host: runtime.host,
            port: runtime.port,
            display: runtime.display,
          };
          try {
            await bootstrapResume(instance, options);
          } catch (error) {
            if (![error.code, error.message].includes('chatgpt_worker_snapshot_missing_chrome')) throw error;
            await bootstrapFresh(instance, options);
          }
          console.info(JSON.stringify({ event: 'sandbox_on_resume_completed', elapsedMs: Date.now() - resumeStartedAt }));
        },
      });
      // Apply retention to the existing worker, including its next stopped session.
      if (typeof sandbox.update === 'function' && (sandbox.snapshotExpiration !== 0 ||
          sandbox.keepLastSnapshots?.count !== 1 || sandbox.keepLastSnapshots?.expiration !== 0)) {
        try {
          await sandbox.update({
            snapshotExpiration: 0,
            keepLastSnapshots: { count: 1, expiration: 0, deleteEvicted: true },
          });
        } catch {
          // An unsupported retention policy must not disable a healthy worker.
          console.warn(JSON.stringify({ event: 'sandbox_retention_update_failed' }));
        }
      }
      console.info(JSON.stringify({ event: 'sandbox_retrieved', elapsedMs: Date.now() - started }));

      return waitForProcess(sandbox);
    })();

    try {
      return await managerFlight;
    } finally {
      managerFlight = null;
    }
  }

  async function ensureWorkerReady() {
    const running = await ensureSandboxRunning();
    return waitForWorker(running.sandbox);
  }
  async function postWorkerControl(workerUrl, pathname) {
    const response = await fetchImpl(workerUrl.replace(/\/$/, '') + pathname, {
      method: 'POST',
      headers: {
        Authorization: 'Bearer ' + controlSecret,
        Accept: 'application/json',
      },
      signal: AbortSignal.timeout(10_000),
    });
    return requireOk(response, 'Hosted ChatGPT worker control action failed');
  }

  async function runDispatchJob({ jobId, instructions } = {}) {
    const normalizedJobId = String(jobId || '').trim();
    const normalizedInstructions = String(instructions || '').trim();
    if (!normalizedJobId || !normalizedInstructions) {
      throw new TypeError('jobId and instructions are required.');
    }

    console.info(JSON.stringify({ event: 'worker_dispatch_readiness_started', jobId: normalizedJobId }));
    const { workerUrl } = await ensureWorkerReady();
    console.info(JSON.stringify({ event: 'worker_dispatch_readiness_completed', jobId: normalizedJobId }));
    const response = await fetchImpl(workerUrl.replace(/\/$/, '') + '/v1/jobs', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer ' + controlSecret,
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify({
        jobId: normalizedJobId,
        instructions: normalizedInstructions,
      }),
      signal: AbortSignal.timeout(15_000),
    });
    const payload = await parseJson(response);
    if (!response.ok) {
      const error = new Error('Hosted ChatGPT worker rejected the job (' + response.status + ').');
      error.code = response.status === 429 ? 'worker_busy' : 'worker_dispatch_failed';
      error.status = response.status;
      throw error;
    }
    return payload;
  }

  async function dispatchJob({ jobId, instructions } = {}) {
    const normalizedJobId = String(jobId || '').trim();
    if (!normalizedJobId) throw new TypeError('jobId is required.');
    if (dispatchFlights.has(normalizedJobId)) return dispatchFlights.get(normalizedJobId);
    const flight = runDispatchJob({ jobId: normalizedJobId, instructions });
    dispatchFlights.set(normalizedJobId, flight);
    try { return await flight; }
    finally {
      if (dispatchFlights.get(normalizedJobId) === flight) dispatchFlights.delete(normalizedJobId);
    }
  }

  async function getJobStatus(jobId) {
    const normalizedJobId = String(jobId || "").trim();
    if (!/^[A-Za-z0-9._-]{1,128}$/.test(normalizedJobId)) throw new TypeError("jobId is invalid.");
    // Only inspect the existing session. A new function instance may have
    // no process-local state. Never run a Sandbox command from a status read.
    const running = await passiveSession();
    if (!running) return { jobId: normalizedJobId, status: 'unknown', workerAvailable: false };
    const workerUrl = running.domain(runtime.port);
    const baseUrl = workerUrl.endsWith("/") ? workerUrl.slice(0, -1) : workerUrl;
    const response = await fetchImpl(baseUrl + "/v1/jobs/" + encodeURIComponent(normalizedJobId), {
      method: "GET",
      headers: { Authorization: "Bearer " + controlSecret, Accept: "application/json" },
      signal: AbortSignal.timeout(10_000),
    });
    const payload = await parseJson(response);
    if (!response.ok) {
      const error = new Error(response.status === 404 ? "Job was not found." : "Could not read hosted worker job status.");
      error.status = response.status;
      error.code = response.status === 404 ? "job_not_found" : "job_status_unavailable";
      throw error;
    }
    return payload;
  }

  async function passiveSession() {
    const sandbox = await Sandbox.get({ name: sandboxName, resume: false });
    try {
      return sandbox.currentSession().status === 'running' ? sandbox : null;
    } catch { return null; }
  }

  async function stopSandboxIfIdle() {
    if (managerFlight || dispatchFlights.size) return { stopped: false, reason: 'worker_has_activity' };
    const sandbox = await passiveSession();
    if (!sandbox) return { stopped: false, reason: 'sandbox_not_running' };
    const workerUrl = sandbox.domain(runtime.port);
    let health;
    try {
      const response = await fetchImpl(workerUrl.replace(/\/$/, '') + '/health', {
        method: 'GET',
        headers: { Accept: 'application/json', Authorization: 'Bearer ' + controlSecret },
        signal: AbortSignal.timeout(5_000),
      });
      if (!response.ok) return { stopped: false, reason: 'worker_health_unavailable' };
      health = await parseJson(response);
    } catch { return { stopped: false, reason: 'worker_health_unavailable' }; }
    if (health?.queueDepth !== 0 || health?.busy === true || health?.ready !== true) {
      return { stopped: false, reason: 'worker_has_activity' };
    }
    // A viewer can belong to another function while the composer is idle.
    try {
      const check = await sandbox.runCommand({
        cmd: 'test', args: ['!', '-s', '/dev/shm/peso-chatgpt-websockify.pid'],
      });
      if (check.exitCode !== 0) return { stopped: false, reason: 'operator_session_active' };
    } catch { return { stopped: false, reason: 'operator_session_unknown' }; }
    await sandbox.stop();
    if (activeSandbox) {
      activeSandbox = null;
      lastWorkerUrl = null;
      lastReadyStatus = null;
    }
    return { stopped: true, reason: 'idle' };
  }
  async function openRemoteDesktopSession() {
    const { sandbox, workerUrl } = await ensureSandboxRunning();
    const password = randomBytes(32).toString('base64url');
    const username = REMOTE_DESKTOP_USERNAME;
    const access = await sandbox.runCommand({
      cmd: 'bash',
      args: ['-lc', REMOTE_DESKTOP_START_SCRIPT.replaceAll(String.fromCharCode(92) + '${','${')],
      cwd: '/vercel/sandbox/provider',
      env: {
        DISPLAY: runtime.display,
        PYTHONPATH: '/vercel/sandbox/provider',
        PESO_REMOTE_DESKTOP_USERNAME: username,
        PESO_REMOTE_DESKTOP_PASSWORD: password,
      },
      detached: true,
    });
    if (!access) throw new Error('Could not start the protected remote desktop session.');

    await postWorkerControl(workerUrl, '/v1/admin/remote-desktop/show');

    const baseUrl = sandbox.domain(6080).replace(/\/$/, '');
    const url = baseUrl + '/vnc.html?autoconnect=1&resize=remote';
    const authorization = 'Basic ' + Buffer.from(username + ':' + password, 'utf8').toString('base64');
    let ready = false;
    for (let attempt = 0; attempt < 12; attempt += 1) {
      try {
        const response = await fetchImpl(url, {
          method: 'GET',
          headers: { Authorization: authorization, Accept: 'text/html' },
          signal: AbortSignal.timeout(5_000),
        });
        if (response.ok) {
          ready = true;
          break;
        }
      } catch {}
      if (attempt < 11) await sleep(500);
    }
    if (!ready) {
      await closeRemoteDesktopSession().catch(() => {});
      throw new Error('Protected noVNC endpoint did not become ready.');
    }

    return Object.freeze({
      url,
      username,
      password,
      note: 'This one-time password protects the remote desktop. Do not share or log it; close the remote desktop after ChatGPT sign-in.',
    });
  }

  async function closeRemoteDesktopSession() {
    const { sandbox, workerUrl } = await ensureSandboxRunning();
    await sandbox.runCommand({
      cmd: 'bash',
      args: ['-lc', REMOTE_DESKTOP_STOP_SCRIPT],
      cwd: '/vercel/sandbox/provider',
    });
    await postWorkerControl(workerUrl, '/v1/admin/remote-desktop/hide');
    return { closed: true };
  }

  return Object.freeze({
    ensureSandboxRunning,
    ensureWorkerReady,
    dispatchJob,
    getJobStatus,
    stopSandboxIfIdle,
    openRemoteDesktopSession,
    closeRemoteDesktopSession,
    getLastStatus: () => lastReadyStatus,
    getWorkerUrl: () => lastWorkerUrl,
    config: Object.freeze({
      sandboxName,
      profileStorage: 'sandbox-snapshot',
      snapshotRetention: 'indefinite; keep one latest snapshot',
      region,
      profileDir: runtime.profileDir,
      workerPort: runtime.port,
      remoteDesktopPort: 6080,
    }),
  });
}

export const REMOTE_DESKTOP_SCRIPTS = Object.freeze({
  start: REMOTE_DESKTOP_START_SCRIPT.replaceAll(String.fromCharCode(92) + '${','${'),
  stop: REMOTE_DESKTOP_STOP_SCRIPT,
});
