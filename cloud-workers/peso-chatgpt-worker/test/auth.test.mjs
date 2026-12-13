import test from 'node:test';
import assert from 'node:assert/strict';
import { authorizeControlRequest } from '../src/auth.mjs';

const secret = 'worker-control-secret-for-tests-0123456789';

test('authorizes only an exact Bearer token with the configured secret', () => {
  assert.deepEqual(authorizeControlRequest('Bearer ' + secret, secret), { ok: true });
  assert.equal(authorizeControlRequest('Bearer wrong-secret', secret).ok, false);
  assert.equal(authorizeControlRequest(secret, secret).ok, false);
  assert.equal(authorizeControlRequest('bearer ' + secret, secret).ok, false);
});

test('fails closed when the configured secret is missing or too short', () => {
  assert.equal(authorizeControlRequest('Bearer ' + secret, '').ok, false);
  assert.equal(authorizeControlRequest('Bearer ' + secret, 'short').ok, false);
  assert.equal(authorizeControlRequest('', secret).ok, false);
});
