import { Sandbox } from '@vercel/sandbox';
import { Drive } from '@vercel/drives';
import { createSandboxManager } from '../../src/sandbox-manager.mjs';
import {
  bootstrapFreshSandbox,
  bootstrapResumedSandbox,
} from '../../src/sandbox-bootstrap.mjs';
import { createWorkerApi } from '../../src/routes.mjs';

let manager;
let api;

export function getWorkerManager() {
  if (!manager) {
    manager = createSandboxManager({
      Sandbox,
      Drive,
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
