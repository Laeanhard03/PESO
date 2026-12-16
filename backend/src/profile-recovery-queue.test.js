import assert from 'node:assert/strict';
import test from 'node:test';
import { scheduleRecovery, makeRecoveryConsumer, RECOVERY_TOPIC } from './profile-recovery-queue.js';

test('recovery coalesces each minute without sending applicant data', async () => {
  const send = (...args) => args;
  const result = await scheduleRecovery({ now: 60100, send });
  assert.deepEqual(result, [RECOVERY_TOPIC, { kind: 'scan', idleRetries: 0 },
    { delaySeconds: 60, idempotencyKey: 'profile-scan-1' }]);
  assert.deepEqual(result, await scheduleRecovery({ now: 119999, send }));
  assert.notDeepEqual(result, await scheduleRecovery({ now: 120001, send }));
});

test('scan follows durable work, bounds busy checks, and stops after idle', async () => {
  const sends = [];
  let work = { activeWork: 1 };
  const consume = makeRecoveryConsumer({ recover: async () => work, schedule: arg => sends.push(arg) });
  await consume({ kind: 'ignore' });
  await consume({ kind: 'scan' });
  work = { activeWork: 0, idleStop: { reason: 'worker_has_activity' } };
  for (let i = 0; i <= 3; i++) await consume({ kind: 'scan', idleRetries: i });
  work = { activeWork: 0, idleStop: { stopped: true } };
  await consume({ kind: 'scan' });
  assert.deepEqual(sends, [undefined, { idleRetries: 1 }, { idleRetries: 2 }, { idleRetries: 3 }]);
});
