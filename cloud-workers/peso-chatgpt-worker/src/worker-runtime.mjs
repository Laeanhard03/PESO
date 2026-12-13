import { Sandbox } from '@vercel/sandbox';
import { createSandboxManager } from './sandbox-manager.mjs';
import {
  bootstrapFreshSandbox,
  bootstrapResumedSandbox,
} from './sandbox-bootstrap.mjs';
import { createWorkerApi } from './routes.mjs';

let manager;
let api;

export function getWorkerManager() {
  if (!manager) {
    manager = createSandboxManager({
      Sandbox,
      env: process.env,
      bootstrapFresh: bootstrapFreshSandbox,
      bootstrapResume: bootstrapResumedSandbox,
    });
  }
  return manager;
}

export function getWorkerApi() {
  if (!api) api = createWorkerApi({ manager: getWorkerManager(), env: process.env });
  return api;
}
