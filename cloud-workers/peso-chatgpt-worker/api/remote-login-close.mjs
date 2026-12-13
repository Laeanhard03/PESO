import { getWorkerApi } from '../src/worker-runtime.mjs';

export const config = { maxDuration: 60 };

export default async function handler(req, res) {
  return getWorkerApi().remoteLoginClose(req, res);
}
