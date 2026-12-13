import { getWorkerApi } from '../src/worker-runtime.mjs';

export const config = { maxDuration: 10 };

export default async function handler(req, res) {
  return getWorkerApi().health(req, res);
}
