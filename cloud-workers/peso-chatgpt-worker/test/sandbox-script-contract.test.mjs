import test from 'node:test';
import assert from 'node:assert/strict';
import { SANDBOX_BOOTSTRAP_SCRIPTS } from '../src/sandbox-bootstrap.mjs';
import { REMOTE_DESKTOP_SCRIPTS } from '../src/sandbox-manager.mjs';

const escapedExpansion = String.fromCharCode(92) + '${';

test('bootstrap script contains executable shell expansions and no legacy unauthenticated VNC startup', () => {
  const script = SANDBOX_BOOTSTRAP_SCRIPTS.startServices;
  assert.equal(script.includes('${WORKER_CONTROL_SECRET:?'), true);
  assert.equal(script.includes('${PESO_CHATGPT_PROFILE_DIR:?'), true);
  assert.equal(script.includes('${DISPLAY:-:99}'), true);
  assert.equal(script.includes(escapedExpansion), false);
  assert.equal(script.includes('Xvfb'), true);
  assert.equal(script.includes('node main.cjs'), true);
  assert.equal(script.includes('PROFILE_LOCK="$PESO_CHATGPT_USER_DATA_DIR/SingletonLock"'), true);
  assert.equal(script.includes('readlink "$PROFILE_LOCK"'), true);
  assert.equal(script.includes('PROFILE_LOCK_ACTIVE=0'), true);
  assert.equal(script.includes('PROFILE_LOCK_COMMAND'), true);
  assert.equal(script.includes('--user-data-dir=$PESO_CHATGPT_USER_DATA_DIR'), true);
  assert.equal(script.includes('sudo install -d -m 1777 -o root -g root /tmp/.X11-unix'), true);
  assert.equal(script.includes('pgrep -x Xvfb'), true);
  assert.equal(script.includes('[ -S "$XVFB_SOCKET" ] && rm -f "$XVFB_SOCKET"'), true);
  assert.equal(script.includes('rm -f "$PESO_CHATGPT_USER_DATA_DIR/SingletonLock"'), true);
  assert.equal(script.includes('rm -rf'), false);
  assert.equal(script.includes('google-chrome'), false);
  assert.equal(script.includes('PESO_WORKER_VNC_PASSWORD'), false);
});

test('remote desktop is protected by the custom websockify HTTP auth plugin and VNC stays loopback-only', () => {
  const script = REMOTE_DESKTOP_SCRIPTS.start;
  assert.equal(script.includes('${PESO_REMOTE_DESKTOP_PASSWORD:?'), true);
  assert.equal(script.includes('--web-auth'), true);
  assert.equal(script.includes('websockify_auth.FileBasicHTTPAuth'), true);
  assert.equal(script.includes('--auth-source=/dev/shm/peso-chatgpt-http-auth'), true);
  assert.equal(script.includes('-localhost'), true);
  assert.equal(script.includes('-nopw'), true);
  assert.equal(script.includes('0.0.0.0:6080 localhost:5900'), true);
  assert.equal(script.includes(escapedExpansion), false);
  assert.equal(script.includes('PESO_REMOTE_DESKTOP_PASSWORD='), false);
});
