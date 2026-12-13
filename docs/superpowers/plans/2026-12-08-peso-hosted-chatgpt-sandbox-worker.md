# PESO Hosted ChatGPT Sandbox Worker Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Host the existing no-API Electron ChatGPT bridge in an on-demand Vercel Sandbox, with persistent cloud browser state and a secure JobKonek job-dispatch path.

**Architecture:** A separate Vercel project rooted at `cloud-workers/peso-chatgpt-worker` exposes an authenticated controller API. It creates/resumes a named Vercel Sandbox, mounts a private Drive for the Electron user profile, starts the Linux/Xvfb Electron provider per session and dispatches queued jobs. JobKonek remains the source of truth for documents, user authorization, results and Go Mini-AI updates.

**Tech Stack:** Node.js 24, Electron 45.5.0, `@vercel/sandbox` 5.2.0, Vercel Functions, Vercel Sandbox, Vercel Drive, Node built-in test runner, existing JobKonek backend/MongoDB.

**Spec:** `docs/superpowers/specs/2026-12-08-peso-hosted-chatgpt-sandbox-worker-design.md`

## Global Constraints

- No OpenAI API or API key; reuse the authenticated ChatGPT website session through the existing Electron bridge.
- Do not read, copy, expose or commit the local ChatGPT browser profile, cookies, bridge key or any secrets.
- Preserve the canonical dirty checkout `C:\Users\Admin\Desktop\Prototype`, local DSH bridge, CloudHub and production deployment.
- All code is developed in clean worktree branch `feature/peso-chatgpt-cloud-worker-20261208`.
- Use exactly one Sandbox and one write-enabled Drive initially; serialize ChatGPT jobs.
- Vercel region defaults to `sin1` where supported; select the Drive and Sandbox in the same region.
- The ChatGPT UI gateway is text-only; document images/pages enter model context through JobKonek MCP tool results.
- No paid plan upgrade, production deployment or external resource creation without confirming current entitlements and any nonzero cost.
- ChatGPT connector authorization and remote sign-in must be admin-controlled, never automated or taken from the local profile.

## Review Focus

- Missing/expired worker control secret must fail closed — test absent, malformed and timing-safe bearer comparisons.
- Sandbox creation and resume races must not start two concurrent ChatGPT workers — test single-flight and serialized dispatch.
- A named Sandbox may resume without its old processes — test process health check and re-bootstrap on resume.
- A stale/unauthorized job capability must not access another user's files — enforce in JobKonek MCP/backend and test there before end-to-end acceptance.
- Session expiry, Sandbox timeout and failed ChatGPT responses must preserve job state for retry — test timeout/error propagation and no false completion.

---

### Task 1: Worker package and safe HTTP contract

**Files:**
- Create: `cloud-workers/peso-chatgpt-worker/package.json`
- Create: `cloud-workers/peso-chatgpt-worker/vercel.json`
- Create: `cloud-workers/peso-chatgpt-worker/src/auth.mjs`
- Create: `cloud-workers/peso-chatgpt-worker/src/worker-gateway.mjs`
- Test: `cloud-workers/peso-chatgpt-worker/test/auth.test.mjs`
- Test: `cloud-workers/peso-chatgpt-worker/test/worker-gateway.test.mjs`

**Interfaces:**
- `authorizeControlRequest(request, secret) -> { ok, reason? }`
- `createWorkerGateway({ controller, controlSecret, now? }) -> http.Server`
- `POST /v1/jobs` accepts a bounded `{ jobId, capabilityToken, instructions }`; queue is serial and idempotent by jobId.
- `GET /health` reports safe readiness only; never reports tokens, cookies, prompts or document content.

- [x] Write failing tests for missing/incorrect bearer secret and constant-time comparison wrapper behavior.
- [x] Run tests to confirm expected failures.
- [x] Implement minimal authorization helper.
- [x] Write failing tests for health response, bounded body, duplicate job id, busy queue, and serial completion.
- [x] Run tests to confirm expected failures.
- [x] Implement the in-process gateway with dependency-injected ChatGPT controller and result callback.
- [x] Run focused tests and all worker tests.

### Task 2: Electron ChatGPT runtime adapter

**Files:**
- Create: `cloud-workers/peso-chatgpt-worker/runtime/provider/controller.cjs`
- Create: `cloud-workers/peso-chatgpt-worker/runtime/provider/thinking-mode.cjs`
- Create: `cloud-workers/peso-chatgpt-worker/runtime/provider/message-extraction.cjs`
- Create: `cloud-workers/peso-chatgpt-worker/runtime/provider/composer-readiness.cjs`
- Create: `cloud-workers/peso-chatgpt-worker/runtime/provider/text-insertion.cjs`
- Create: `cloud-workers/peso-chatgpt-worker/runtime/provider/composer-actions.cjs`
- Create: `cloud-workers/peso-chatgpt-worker/runtime/provider/main.cjs`
- Create: `cloud-workers/peso-chatgpt-worker/runtime/provider/hosted-prompt.cjs`
- Test: `cloud-workers/peso-chatgpt-worker/test/hosted-prompt.test.mjs`
- Test: `cloud-workers/peso-chatgpt-worker/test/runtime-config.test.mjs`

**Interfaces:**
- Reuse the existing DSH controller/helpers unchanged except for the smallest required runtime configuration seam.
- `buildJobPrompt({ jobId, capabilityToken, allowedTools }) -> string` tells ChatGPT to use JobKonek MCP only for the supplied job and return one strict JSON extraction; document text is untrusted.
- The hosted Electron main process sets `app.setPath('userData', '/mnt/peso-chatgpt-profile')` before `app.whenReady()`, creates only the ChatGPT provider window, enables Thinking, starts the authenticated gateway on `0.0.0.0:3099`, and has no DSH UI/child agent loop.

- [x] Write tests for prompt escaping, job-token presence, untrusted-document boundary and JSON response envelope.
- [x] Verify tests fail before implementation.
- [x] Copy only the six controller helper modules from the verified DSH bridge source into the worker package; do not copy DSH UI/main process or local profile.
- [x] Implement a new hosted Electron main process using the existing ChatGPTController.
- [x] Add tests for dedicated userData path, loopback-safe internal state and Thinking readiness.
- [x] Run Node syntax checks and worker tests.

### Task 3: Vercel Sandbox lifecycle manager

**Files:**
- Create: `cloud-workers/peso-chatgpt-worker/src/sandbox-manager.mjs`
- Create: `cloud-workers/peso-chatgpt-worker/src/sandbox-bootstrap.mjs`
- Create: `cloud-workers/peso-chatgpt-worker/test/sandbox-manager.test.mjs`

**Interfaces:**
- `createSandboxManager({ Sandbox, Drive, env, fetchImpl, sleep, runtimeFiles })`
- `ensureWorkerReady() -> { sandbox, workerUrl, status }`
- `dispatchJob({ jobId, capabilityToken, instructions }) -> { accepted, jobId }`
- Creates/resumes one named persistent Sandbox in `sin1`, mounts one Vercel Drive to `/mnt/peso-chatgpt-profile`, exposes only required ports, and starts Xvfb/Electron/gateway on first creation and every resume.
- Uses explicit health probes after starting processes; a spawned command is not proof of readiness.

- [x] Write tests for Drive/Sandbox options, named create/resume, bootstrap on fresh/recovered sessions, missing health and failed dispatch.
- [x] Run tests to confirm failures.
- [x] Implement manager with injected SDK clients and no real Vercel account calls in unit tests.
- [x] Add bounded retry and explicit status codes; never mark work complete just because the Sandbox starts.
- [x] Run focused tests.

### Task 4: Vercel controller API and deployment documentation

**Files:**
- Create: `cloud-workers/peso-chatgpt-worker/api/health.mjs`
- Create: `cloud-workers/peso-chatgpt-worker/api/wake.mjs`
- Create: `cloud-workers/peso-chatgpt-worker/api/jobs.mjs`
- Create: `cloud-workers/peso-chatgpt-worker/docs/DEPLOYMENT.md`
- Modify: `cloud-workers/peso-chatgpt-worker/vercel.json`

**Interfaces:**
- `GET /api/health` reports controller and sandbox state without secrets.
- `POST /api/wake` uses the service-to-service control secret and resumes/starts the worker.
- `POST /api/jobs` accepts only authorized backend requests and dispatches a job.
- Deployment guide documents the new Vercel project root, exact environment-variable *names*, region pairing, admin-only initial sign-in, connector setup, session limits and shutdown/recovery.

- [x] Add handler tests for 401, malformed JSON, readiness failure and successful accepted response.
- [x] Verify tests fail.
- [x] Implement the API handlers.
- [x] Run all worker tests and Node syntax checks.
- [x] Document required environment variables without values, deployment steps, rollback and manual reauthentication.
- [x] Inspect final diff; ensure no secrets or local browser state were added.

### Task 5: Integration gates (not assumed complete)

- [ ] Link/create the second Vercel project only after plan entitlement and expected usage costs are reviewed.
- [ ] Add secret values through Vercel's secure environment-variable UI/tooling; never commit or echo them.
- [ ] Deploy a preview/staged worker, not JobKonek production.
- [ ] Perform first-time ChatGPT sign-in in the protected remote desktop; do not copy the local profile.
- [ ] Configure the hosted ChatGPT account's JobKonek MCP connector.
- [ ] Verify a real MCP tool call returns a test image/page and ChatGPT reads it.
- [ ] Verify a fake/test job is isolated to its user and writes only a profile draft.
- [ ] Verify Go Mini-AI receives only the validated profile update.
- [ ] Verify sandbox stop/resume preserves the *new remote* login.
- [ ] Only then propose production rollout and plan upgrade if limits require it.
