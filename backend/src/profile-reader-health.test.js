import test from 'node:test';
import assert from 'node:assert/strict';
import { profileReaderRuntimeCheck } from './profile-reader-health.js';

test('real renderer runtime smoke test returns JPEG and short-batch page count', async () => {
  const first = profileReaderRuntimeCheck();
  assert.equal(profileReaderRuntimeCheck(), first);
  assert.deepEqual(await first, { ok: true, pages: 1, jpeg: true });
});
