import { createSyntheticWorkerSmokeHandler } from '../../backend/src/jobkonek-profile-worker-smoke.js';

export const config = { maxDuration: 60 };

const handler = createSyntheticWorkerSmokeHandler({ env: process.env });

export default handler;