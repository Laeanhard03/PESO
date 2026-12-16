import { getWorkerApi } from '../src/worker-runtime.mjs';

export const config = { maxDuration: 30 };

export default async function handler(req, res) {
  return getWorkerApi().idleStop(req, res);
}
