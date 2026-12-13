import path from 'node:path';

export function getHostedRuntimeConfig(env = process.env) {
  const profileDir = String(env.PESO_CHATGPT_PROFILE_DIR || '/vercel/sandbox/peso-chatgpt-profile').trim();
  if (!path.posix.isAbsolute(profileDir) || profileDir === '/' ||
      profileDir.split('/').includes('..')) {
    throw new TypeError('PESO_CHATGPT_PROFILE_DIR must be a safe absolute path.');
  }

  const host = String(env.PESO_CHATGPT_WORKER_HOST || '0.0.0.0').trim();
  if (host !== '0.0.0.0') {
    throw new TypeError('The hosted worker must bind to 0.0.0.0 for Sandbox port exposure.');
  }

  const rawPort = String(env.PESO_CHATGPT_WORKER_PORT || '3099');
  if (!/^\d{1,5}$/.test(rawPort)) throw new TypeError('Worker port must be a valid TCP port.');
  const port = Number(rawPort);
  if (!Number.isInteger(port) || port < 1024 || port > 65535) {
    throw new TypeError('Worker port must be between 1024 and 65535.');
  }

  const display = String(env.DISPLAY || ':99').trim();
  if (!/^:\d{1,3}$/.test(display)) throw new TypeError('DISPLAY must use an X server display number.');

  return Object.freeze({
    profileDir,
    userDataDir: path.posix.join(profileDir, 'chrome-user-data'),
    host,
    port,
    display,
  });
}
