import { getWorkerApi } from '../src/worker-runtime.mjs';

export const config = { maxDuration: 300 };

export default async function handler(req, res) {
  return getWorkerApi().jobs(req, res);
}
