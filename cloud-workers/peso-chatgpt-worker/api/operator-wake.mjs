import { getWorkerManager } from '../src/worker-runtime.mjs';
import { createOperatorWakeHandler } from '../src/operator-wake.mjs';

export const config = { maxDuration: 60 };

const handler = createOperatorWakeHandler({
  manager: { ensureWorkerReady: (...args) => getWorkerManager().ensureWorkerReady(...args),
    getLastStatus: () => getWorkerManager().getLastStatus?.() },
  env: process.env,
});

export default handler;
