import assert from 'node:assert/strict';
import { test } from 'node:test';
import { isSelectInputEvent } from './flutterBridge.js';

test('a dropdown choice is saved on its change event, not its input event', () => {
  // Reacting to the select's input event re-rendered it with the old value,
  // so the first choice was lost and applicants had to pick twice.
  assert.equal(isSelectInputEvent({ type: 'input', target: { tagName: 'SELECT' } }), true);
  assert.equal(isSelectInputEvent({ type: 'change', target: { tagName: 'SELECT' } }), false);
  assert.equal(isSelectInputEvent({ type: 'input', target: { tagName: 'INPUT' } }), false);
  assert.equal(isSelectInputEvent({ type: 'input', target: null }), false);
  assert.equal(isSelectInputEvent(undefined), false);
});
