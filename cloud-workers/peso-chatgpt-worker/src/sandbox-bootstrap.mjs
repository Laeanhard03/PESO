import path from 'node:path';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';

const SANDBOX_PROVIDER_ROOT = '/vercel/sandbox/provider';
const PROVIDER_FILES = Object.freeze([
  'package.json',
  'package-lock.json',
  'main.cjs',
  'hosted-controller.cjs',
  'auth.mjs',
  'worker-gateway.mjs',
  'hosted-prompt.mjs',
  'jobkonek-mcp-client.mjs',
  'runtime-config.mjs',
  'thinking-mode.cjs',
  'message-extraction.cjs',
  'composer-readiness.cjs',
  'text-insertion.cjs',
  'composer-actions.cjs',
  'websockify_auth.py',
  'chrome-window.cjs',
]);

const INSTALL_PACKAGES_SCRIPT = String.raw`set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update
curl -fsSL https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb -o /tmp/google-chrome-stable_current_amd64.deb
apt-get install -y --no-install-recommends /tmp/google-chrome-stable_current_amd64.deb
if apt-cache show libasound2t64 >/dev/null 2>&1; then ASOUND=libasound2t64; else ASOUND=libasound2; fi
if apt-cache show libgtk-3-0t64 >/dev/null 2>&1; then GTK=libgtk-3-0t64; else GTK=libgtk-3-0; fi
if apt-cache show libatk1.0-0t64 >/dev/null 2>&1; then ATK=libatk1.0-0t64; else ATK=libatk1.0-0; fi
if apt-cache show libatk-bridge2.0-0t64 >/dev/null 2>&1; then ATK_BRIDGE=libatk-bridge2.0-0t64; else ATK_BRIDGE=libatk-bridge2.0-0; fi
if apt-cache show libatspi2.0-0t64 >/dev/null 2>&1; then ATSPI=libatspi2.0-0t64; else ATSPI=libatspi2.0-0; fi
if apt-cache show libglib2.0-0t64 >/dev/null 2>&1; then GLIB=libglib2.0-0t64; else GLIB=libglib2.0-0; fi
apt-get install -y --no-install-recommends \
  ca-certificates curl fonts-liberation fonts-noto-color-emoji \
  xvfb x11vnc novnc websockify \
  "$ASOUND" "$GTK" "$ATK" "$ATK_BRIDGE" "$ATSPI" "$GLIB" \
  libnss3 libx11-xcb1 libxss1 libxtst6 libgbm1 libdrm2 \
  libxdamage1 libxcomposite1 libxfixes3 libxrandr2 libxkbcommon0 \
  libxshmfence1 libdbus-1-3 libexpat1 libfontconfig1 libfreetype6 \
  libpango-1.0-0 libcairo2 libcups2 libxcb1 libxext6 libxi6
`;

const INSTALL_PROVIDER_SCRIPT = String.raw`set -euo pipefail
cd /vercel/sandbox/provider
npm ci --omit=dev --no-audit --no-fund
test -d node_modules/puppeteer-core
test -s main.cjs
test -s jobkonek-mcp-client.mjs
`;

const START_SERVICES_SCRIPT = String.raw`set -euo pipefail
umask 077
: "\${WORKER_CONTROL_SECRET:?missing worker control secret}"
: "\${PESO_CHATGPT_PROFILE_DIR:?missing persistent profile mount}"
: "\${PESO_CHATGPT_USER_DATA_DIR:?missing Chrome user-data directory}"
mkdir -p "$PESO_CHATGPT_PROFILE_DIR" "$PESO_CHATGPT_USER_DATA_DIR" /tmp/.X11-unix
# Restore the standard X11 socket directory permissions after a Sandbox snapshot.
# Xvfb expects root ownership and the sticky bit even though it runs as ubuntu.
sudo install -d -m 1777 -o root -g root /tmp/.X11-unix
# A snapshot can preserve Chrome singleton links from an older host or a reused PID.
# Keep the markers only when the referenced PID is actually Chrome using this profile.
PROFILE_LOCK="$PESO_CHATGPT_USER_DATA_DIR/SingletonLock"
if [ -e "$PROFILE_LOCK" ] || [ -L "$PROFILE_LOCK" ]; then
  PROFILE_LOCK_TARGET="$(readlink "$PROFILE_LOCK" 2>/dev/null || true)"
  PROFILE_LOCK_PID="\${PROFILE_LOCK_TARGET##*-}"
  PROFILE_LOCK_HOST="\${PROFILE_LOCK_TARGET%-*}"
  PROFILE_LOCK_ACTIVE=0
  if [[ "$PROFILE_LOCK_PID" =~ ^[0-9]+$ ]] && [ "$PROFILE_LOCK_HOST" = "$(hostname)" ] && [ -r "/proc/$PROFILE_LOCK_PID/cmdline" ]; then
    PROFILE_LOCK_COMMAND="$(tr '\0' ' ' < "/proc/$PROFILE_LOCK_PID/cmdline" 2>/dev/null || true)"
    if [[ "$PROFILE_LOCK_COMMAND" == *"chrome"* ]] && [[ "$PROFILE_LOCK_COMMAND" == *"--user-data-dir=$PESO_CHATGPT_USER_DATA_DIR"* ]]; then
      PROFILE_LOCK_ACTIVE=1
    fi
  fi
  if [ "$PROFILE_LOCK_ACTIVE" -ne 1 ]; then
    rm -f "$PESO_CHATGPT_USER_DATA_DIR/SingletonLock" "$PESO_CHATGPT_USER_DATA_DIR/SingletonCookie" "$PESO_CHATGPT_USER_DATA_DIR/SingletonSocket" "$PESO_CHATGPT_USER_DATA_DIR/DevToolsActivePort"
  fi
fi
export DISPLAY="\${DISPLAY:-:99}"
XVFB_SOCKET="/tmp/.X11-unix/X\${DISPLAY#:}"
XVFB_RUNNING=0
for xvfb_pid in $(pgrep -x Xvfb 2>/dev/null || true); do
  if [ -r "/proc/$xvfb_pid/cmdline" ]; then
    XVFB_COMMAND="$(tr '\0' ' ' < "/proc/$xvfb_pid/cmdline" 2>/dev/null || true)"
    if [[ "$XVFB_COMMAND" == *"Xvfb $DISPLAY"* ]]; then XVFB_RUNNING=1; break; fi
  fi
done
if [ "$XVFB_RUNNING" -ne 1 ]; then
  [ -S "$XVFB_SOCKET" ] && rm -f "$XVFB_SOCKET"
  nohup Xvfb "$DISPLAY" -screen 0 1440x900x24 -nolisten tcp -ac >/tmp/peso-chatgpt-xvfb.log 2>&1 </dev/null &
fi
for attempt in $(seq 1 40); do
  if [ -S "$XVFB_SOCKET" ] && [ "$XVFB_RUNNING" -eq 1 -o -n "$(pgrep -x Xvfb 2>/dev/null || true)" ]; then break; fi
  sleep 0.25
done
test -S "$XVFB_SOCKET"
cd /vercel/sandbox/provider
nohup node main.cjs >/tmp/peso-chatgpt-worker.log 2>&1 </dev/null &
`;

function validateBootstrapOptions(options = {}) {
  const controlSecret = String(options.controlSecret || '');
  const profileDir = String(options.profileDir || '').trim();
  const userDataDir = String(options.userDataDir || '').trim();
  const host = String(options.host || '');
  const port = Number(options.port);
  const display = String(options.display || '');
  if (controlSecret.length < 32) throw new TypeError('Worker control secret must contain at least 32 characters.');
  if (!path.posix.isAbsolute(profileDir) || !path.posix.isAbsolute(userDataDir)) {
    throw new TypeError('Persistent profile and user-data paths must be absolute.');
  }
  if (!userDataDir.startsWith(profileDir + '/')) {
    throw new TypeError('Chrome user-data must live inside the persistent Sandbox filesystem.');
  }
  if (host !== '0.0.0.0') throw new TypeError('Hosted worker must bind to 0.0.0.0.');
  if (!Number.isInteger(port) || port < 1024 || port > 65535) throw new TypeError('Invalid hosted worker port.');
  if (!/^:\d{1,3}$/.test(display)) throw new TypeError('Invalid X server display number.');
  const jobkonekMcpUrl = String(options.jobkonekMcpUrl || '').trim();
  const jobkonekMcpSharedToken = String(options.jobkonekMcpSharedToken || '').trim();
  const jobkonekMcpProtectionBypass = String(options.jobkonekMcpProtectionBypass || '').trim();
  if (jobkonekMcpUrl || jobkonekMcpSharedToken || jobkonekMcpProtectionBypass) {
    let parsedMcpUrl;
    try { parsedMcpUrl = new URL(jobkonekMcpUrl); } catch {
      throw new TypeError('JobKonek MCP URL must be an absolute HTTPS URL.');
    }
    if (parsedMcpUrl.protocol !== 'https:' || jobkonekMcpSharedToken.length < 32 ||
        jobkonekMcpProtectionBypass.length < 24) {
      throw new TypeError('JobKonek MCP Preview configuration is incomplete or invalid.');
    }
  }  const vncPassword = String(options.remoteDesktopPassword || '');
  if (vncPassword && !/^[A-Za-z0-9]{8}$/.test(vncPassword)) {
    throw new TypeError('Remote desktop password must be exactly eight ASCII letters or digits.');
  }
  return { controlSecret, profileDir, userDataDir, host, port, display, vncPassword, jobkonekMcpUrl, jobkonekMcpSharedToken, jobkonekMcpProtectionBypass };
}

async function runChecked(sandbox, cmd, args, options = {}) {
  const result = await sandbox.runCommand({
    cmd,
    args,
    cwd: options.cwd,
    env: options.env,
    sudo: options.sudo === true,
  });
  if (result.exitCode !== 0) {
    // Never include command output here: npm/apt output can contain sensitive
    // registry URLs or environment diagnostics.
    throw new Error(options.failureCode || 'chatgpt_worker_bootstrap_command_failed');
  }
  return result;
}

async function loadRuntimeFiles() {
  const roots = new Set();
  const bases = [process.cwd(), path.dirname(fileURLToPath(import.meta.url))];
  for (const base of bases) {
    let directory = path.resolve(base);
    for (let depth = 0; depth < 6; depth += 1) {
      roots.add(path.resolve(directory, 'runtime', 'provider'));
      const parent = path.dirname(directory);
      if (parent === directory) break;
      directory = parent;
    }
  }

  let lastMissingFile = '';
  for (const root of roots) {
    const files = [];
    let complete = true;
    for (const name of PROVIDER_FILES) {
      try {
        const content = await readFile(path.join(root, name));
        files.push({ path: path.posix.join(SANDBOX_PROVIDER_ROOT, name), content });
      } catch (error) {
        if (error?.code !== 'ENOENT') throw error;
        lastMissingFile = name;
        complete = false;
        break;
      }
    }
    if (complete) return files;
  }

  const error = new Error('chatgpt_worker_runtime_files_missing');
  error.code = 'chatgpt_worker_runtime_files_missing';
  if (/^[A-Za-z0-9._-]{1,100}$/.test(lastMissingFile)) error.file = lastMissingFile;
  throw error;
}

function validateRuntimeFiles(runtimeFiles) {
  if (!Array.isArray(runtimeFiles) || runtimeFiles.length === 0 ||
      runtimeFiles.some((file) => !file || typeof file.path !== 'string' ||
        !Buffer.isBuffer(file.content))) {
    throw new TypeError('Runtime files must be supplied as path/Buffer pairs.');
  }
  for (const file of runtimeFiles) {
    const normalizedPath = path.posix.normalize(file.path);
    if (!path.posix.isAbsolute(file.path) ||
        !normalizedPath.startsWith(SANDBOX_PROVIDER_ROOT + '/') ||
        normalizedPath !== file.path) {
      throw new TypeError('Runtime file paths must be normalized absolute paths under ' + SANDBOX_PROVIDER_ROOT + '.');
    }
  }
  return runtimeFiles;
}

async function startSession(sandbox, options) {
  const config = validateBootstrapOptions(options);
  const env = {
    WORKER_CONTROL_SECRET: config.controlSecret,
    PESO_CHATGPT_PROFILE_DIR: config.profileDir,
    PESO_CHATGPT_USER_DATA_DIR: config.userDataDir,
    PESO_CHATGPT_WORKER_HOST: config.host,
    PESO_CHATGPT_WORKER_PORT: String(config.port),
    DISPLAY: config.display,
  };
  if (config.jobkonekMcpUrl) {
    env.JOBKONEK_MCP_URL = config.jobkonekMcpUrl;
    env.JOBKONEK_MCP_SHARED_TOKEN = config.jobkonekMcpSharedToken;
    env.JOBKONEK_MCP_VERCEL_BYPASS = config.jobkonekMcpProtectionBypass;
  }  if (config.vncPassword) env.PESO_WORKER_VNC_PASSWORD = config.vncPassword;

  const command = await sandbox.runCommand({
    cmd: 'bash',
    args: ['-lc', START_SERVICES_SCRIPT.replaceAll('\\${','${')],
    cwd: '/vercel/sandbox/provider',
    env,
    detached: true,
  });
  if (!command) throw new Error('chatgpt_worker_process_start_failed');
  return { started: true, remoteDesktopEnabled: Boolean(config.vncPassword) };
}

export async function bootstrapFreshSandbox(sandbox, options = {}) {
  if (!sandbox || typeof sandbox.writeFiles !== 'function' || typeof sandbox.runCommand !== 'function') {
    throw new TypeError('A Vercel Sandbox execution context is required.');
  }
  const config = validateBootstrapOptions(options);
  const runtimeFiles = Array.isArray(options.runtimeFiles) ? options.runtimeFiles : await loadRuntimeFiles();
  validateRuntimeFiles(runtimeFiles);

  await sandbox.writeFiles(runtimeFiles);
  await runChecked(sandbox, 'bash', ['-lc', INSTALL_PACKAGES_SCRIPT], {
    sudo: true,
    failureCode: 'chatgpt_worker_system_dependencies_failed',
  });
  await runChecked(sandbox, 'bash', ['-lc', INSTALL_PROVIDER_SCRIPT], {
    cwd: '/vercel/sandbox/provider',
    failureCode: 'chatgpt_worker_browser_runtime_install_failed',
  });

  return startSession(sandbox, config);
}

export async function bootstrapResumedSandbox(sandbox, options = {}) {
  if (!sandbox || typeof sandbox.runCommand !== 'function' || typeof sandbox.writeFiles !== 'function') {
    throw new TypeError('A Vercel Sandbox execution context is required.');
  }
  let phase = 'validate_options';
  try {
    const config = validateBootstrapOptions(options);
    phase = 'load_runtime_files';
    const runtimeFiles = Array.isArray(options.runtimeFiles) ? options.runtimeFiles : await loadRuntimeFiles();
    validateRuntimeFiles(runtimeFiles);
    phase = 'write_runtime_files';
    await sandbox.writeFiles(runtimeFiles);
    phase = 'check_provider_dependencies';
    const providerCheck = await sandbox.runCommand({
      cmd: 'bash',
      args: ['-lc', 'test -d /vercel/sandbox/provider/node_modules/puppeteer-core'],
      cwd: '/vercel/sandbox/provider',
    });
    if (providerCheck?.exitCode !== 0) {
      phase = 'install_provider_dependencies';
      await runChecked(sandbox, 'bash', ['-lc', INSTALL_PROVIDER_SCRIPT], {
        cwd: '/vercel/sandbox/provider',
        failureCode: 'chatgpt_worker_browser_runtime_install_failed',
      });
    }
    phase = 'check_chrome_runtime';
    await runChecked(sandbox, 'bash', ['-lc', 'command -v google-chrome-stable >/dev/null && test -s /vercel/sandbox/provider/main.cjs'], {
      cwd: '/vercel/sandbox/provider',
      failureCode: 'chatgpt_worker_snapshot_missing_chrome',
    });
    phase = 'start_services';
    return await startSession(sandbox, config);
  } catch (error) {
    const rawCode = String(error?.code || error?.message || '');
    const safeCode = /^[A-Za-z0-9][A-Za-z0-9_.:-]{0,79}$/.test(rawCode) ? rawCode : 'unclassified';
    const rawName = String(error?.name || 'Error');
    const errorName = /^[A-Za-z][A-Za-z0-9]{0,39}$/.test(rawName) ? rawName : 'Error';
    const file = /^[A-Za-z0-9._-]{1,100}$/.test(String(error?.file || '')) ? String(error.file) : undefined;
    console.error(JSON.stringify({ event: 'sandbox_resume_bootstrap_failed', phase, errorName, safeCode, file }));
    throw error;
  }
}

export const SANDBOX_BOOTSTRAP_SCRIPTS = Object.freeze({
  installPackages: INSTALL_PACKAGES_SCRIPT,
  installProvider: INSTALL_PROVIDER_SCRIPT,
  startServices: START_SERVICES_SCRIPT.replaceAll('\\${','${'),
});
