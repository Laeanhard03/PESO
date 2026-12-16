import { QueueClient } from '@vercel/queue';

// Messages contain no document data or identifiers. Mongo owns all claims,
// deadlines and results. A daily authenticated scan covers a lost queue publish.
export const RECOVERY_TOPIC = 'profile-document-recovery';
const queue = new QueueClient();

export async function scheduleRecovery({ now = Date.now(), idleRetries = 0, send = queue.send } = {}) {
  const minute = Math.floor(now / 60_000);
  return send(RECOVERY_TOPIC, { kind: 'scan', idleRetries }, {
    delaySeconds: 60,
    idempotencyKey: 'profile-scan-' + minute,
  });
}

export function makeRecoveryConsumer({ recover, schedule = scheduleRecovery }) {
  return async message => {
    if (message?.kind !== 'scan') return;
    const result = await recover();
    if (result.activeWork) return schedule();
    // A finishing browser may still be busy after the write. Don't keep
    // sending messages indefinitely for a stuck browser or an operator.
    const retries = Number.isSafeInteger(message.idleRetries) && message.idleRetries > 0 ? message.idleRetries : 0;
    if (result.idleStop?.reason === 'worker_has_activity' && retries < 3) {
      await schedule({ idleRetries: retries + 1 });
    }
  };
}

export const recoveryHandler = queue.handleNodeCallback(makeRecoveryConsumer({
  recover: async () => {
    const { recoverProfileJobs } = await import('../server.js');
    return recoverProfileJobs();
  },
}), { visibilityTimeoutSeconds: 300 });
