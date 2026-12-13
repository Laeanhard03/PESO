import test from 'node:test';
import assert from 'node:assert/strict';
import { getHostedRuntimeConfig } from '../src/runtime-config.mjs';
import { getHostedRuntimeConfig as getProviderRuntimeConfig } from '../runtime/provider/runtime-config.mjs';

test('uses a dedicated profile directory inside the persistent Sandbox filesystem', () => {
  const config = getHostedRuntimeConfig({});
  assert.equal(config.profileDir, '/vercel/sandbox/peso-chatgpt-profile');
  assert.equal(config.userDataDir, '/vercel/sandbox/peso-chatgpt-profile/chrome-user-data');
  const providerConfig = getProviderRuntimeConfig({});
  assert.equal(providerConfig.profileDir, config.profileDir);
  assert.equal(providerConfig.userDataDir, config.userDataDir);
  assert.equal(config.host, '0.0.0.0');
  assert.equal(config.port, 3099);
  assert.equal(config.display, ':99');
});

test('accepts explicit sandbox runtime values and validates the profile path', () => {
  const config = getHostedRuntimeConfig({
    PESO_CHATGPT_PROFILE_DIR: '/vercel/sandbox/private-profile',
    PESO_CHATGPT_WORKER_HOST: '0.0.0.0',
    PESO_CHATGPT_WORKER_PORT: '4100',
    DISPLAY: ':7',
  });
  assert.equal(config.profileDir, '/vercel/sandbox/private-profile');
  assert.equal(config.userDataDir, '/vercel/sandbox/private-profile/chrome-user-data');
  assert.equal(config.port, 4100);
  assert.equal(config.display, ':7');
  assert.throws(() => getHostedRuntimeConfig({ PESO_CHATGPT_PROFILE_DIR: 'relative/path' }),
    /absolute/);
  assert.throws(() => getHostedRuntimeConfig({ PESO_CHATGPT_WORKER_PORT: '99999' }),
    /port/);
});
