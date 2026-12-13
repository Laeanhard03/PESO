'use strict';
const path = require('node:path');
const fs = require('node:fs');
const { ChatGPTController } = require('./hosted-controller.cjs');
const PROFILE_DIR = String(process.env.PESO_CHATGPT_PROFILE_DIR || '/vercel/sandbox/peso-chatgpt-profile').trim();
const USER_DATA_DIR = String(process.env.PESO_CHATGPT_USER_DATA_DIR || path.join(PROFILE_DIR, 'chrome-user-data')).trim();
if (!path.isAbsolute(PROFILE_DIR) || !path.isAbsolute(USER_DATA_DIR) || !USER_DATA_DIR.startsWith(PROFILE_DIR + path.sep)) {
  throw new Error('The hosted Chrome profile must be inside the persistent Sandbox filesystem.');
}
fs.mkdirSync(USER_DATA_DIR, { recursive: true, mode: 0o700 });
let controller;
let gateway;
let closing = false;
function safeLog(event, details = {}) {
  process.stdout.write(JSON.stringify({ event, at: new Date().toISOString(), ...details }) + '\n');
}
async function start() {
  const { getHostedRuntimeConfig } = await import('./runtime-config.mjs');
  const { createWorkerGateway } = await import('./worker-gateway.mjs');
  const runtime = getHostedRuntimeConfig(process.env);
  const controlSecret = String(process.env.WORKER_CONTROL_SECRET || '');
  if (controlSecret.length < 32) throw new Error('WORKER_CONTROL_SECRET is missing or invalid.');
  controller = new ChatGPTController();
  await controller.initialize();
  const remoteDesktopEnabled = process.env.PESO_WORKER_REMOTE_DESKTOP_ENABLED === '1';
  if (remoteDesktopEnabled && controller.window && !controller.window.isDestroyed()) await controller.window.show();
  gateway = createWorkerGateway({
    controller,
    controlSecret,
    maxQueueDepth: 4,
    nativeAccountMcp: process.env.PESO_CHATGPT_MCP_EXECUTION_MODE !== 'worker_side_legacy',
    jobkonekMcp: {
      endpoint: process.env.JOBKONEK_MCP_URL,
      sharedToken: process.env.JOBKONEK_MCP_SHARED_TOKEN,
      protectionBypass: process.env.JOBKONEK_MCP_VERCEL_BYPASS,
    },
  });
  gateway.listen(runtime.port, runtime.host, () => {
    safeLog('worker_gateway_listening', {
      host: runtime.host, port: runtime.port, remoteDesktopEnabled,
      profileMounted: fs.existsSync(PROFILE_DIR), browserProfileMounted: fs.existsSync(USER_DATA_DIR),
    });
  });
  const initial = await controller.refreshStatus();
  safeLog('chatgpt_provider_initialized', {
    authenticated: initial?.loggedIn === true, composerFound: initial?.composerFound === true,
    thinkingVisible: Array.isArray(initial?.thinkControls) && initial.thinkControls.some((item) => /think/i.test(String(item.text || ''))),
  });
}
async function closeProvider(reason) {
  if (closing) return;
  closing = true;
  safeLog('worker_closing', { reason });
  if (gateway) await new Promise((resolve) => gateway.close(() => resolve())).catch(() => {});
  if (controller?.window && !controller.window.isDestroyed()) controller.window.destroy();
}
process.on('SIGTERM', () => { void closeProvider('SIGTERM'); });
process.on('SIGINT', () => { void closeProvider('SIGINT'); });
process.on('uncaughtException', () => { void closeProvider('uncaught_exception'); process.exitCode = 1; });
process.on('unhandledRejection', () => { void closeProvider('unhandled_rejection'); process.exitCode = 1; });
void start().catch((error) => {
  const errorName = String(error?.name || 'Error').replace(/[^A-Za-z0-9_]/g, '').slice(0, 48) || 'Error';
  const rawCode = String(error?.code || '');
  const errorCode = /^[A-Z0-9_]{1,48}$/.test(rawCode) ? rawCode : undefined;
  const rawStage = String(controller?.lastCompletionStage || error?.providerStage || '');
  const providerStage = /^[a-z0-9_]{1,64}$/.test(rawStage) ? rawStage : undefined;
  const rawMessage = String(error?.message || '');
  const safeMessage = rawMessage
    .replace(/Bearer\s+[^\s]+/ig, 'Bearer [redacted]')
    .replace(/((?:token|secret|password)\s*[:=]\s*)[^\s,;]+/ig, '$1[redacted]')
    .replace(/(https?:\/\/[^?\s]+)\?[^\s]+/ig, '$1?[redacted]')
    .slice(0, 240);
  safeLog('worker_start_failed', { errorName, errorCode, providerStage, safeMessage });
  process.exitCode = 1;
});
