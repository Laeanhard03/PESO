# PESO JobKonek Hosted ChatGPT Sandbox Worker — Design

**Date:** 2026-12-08
**Status:** Local worker and JobKonek OAuth/MCP implementation complete with backend tests green; deployment and hosted acceptance remain pending. The user verified that their Free ChatGPT account offers custom MCP server setup.

## Intent

Let JobKonek jobseekers upload resumes, NSRP forms, certificates, photos and scanned documents through Flutter or the website. JobKonek stores and scopes those files; a centrally hosted, authenticated ChatGPT Electron session reads them through JobKonek's custom MCP tools and returns structured profile data for MongoDB and Go Mini-AI. No OpenAI API is used and no jobseeker needs to open ChatGPT or upload files to ChatGPT.

## Existing system

- Canonical application checkout: `C:\Users\Admin\Desktop\Prototype`; linked GitHub repository `Laeanhard03/PESO`.
- Existing JobKonek Vercel project: `peso`, team `yey10`.
- Existing local ChatGPT bridge: `C:\Users\Admin\Desktop\DeepSeekHarness\chatgpt-electron-bridge`; Electron 45.5.0, authenticated ChatGPT browser partition `persist:dsh-chatgpt-provider`, Thinking guard, text gateway on port 3099.
- The local bridge is healthy and its existing regression suite passes 36/36. Its current message parser rejects image inputs; this design avoids ChatGPT web file uploads by having ChatGPT request page/image content through MCP tools.
- The canonical checkout has pre-existing user changes. All worker implementation is isolated in a clean Git worktree on branch `feature/peso-chatgpt-cloud-worker-20261208`.

## Goals

1. Keep JobKonek's existing Vercel deployment responsible for the Flutter site, current backend and remote MCP workspace.
2. Create a second Vercel project, `peso-chatgpt-worker`, from the same Git repository with root directory `cloud-workers/peso-chatgpt-worker`.
3. Use a Vercel Function in that worker project to create/resume one named Vercel Sandbox on demand.
4. Keep the ChatGPT browser profile on a private, persistent Vercel Drive mounted at a dedicated profile path. Never copy local Windows ChatGPT cookies or profile data.
5. Reuse the existing Electron ChatGPT controller, Thinking guard, DOM extraction and composer helpers in a new minimal hosted gateway; do not include DSH's app UI or agent loop.
6. Have the worker read jobseeker documents through authorized JobKonek MCP tools, in bounded page/image batches, and return structured extraction to the JobKonek backend. The backend remains authoritative for user identity, field validation, database writes and Go Mini-AI refresh.
7. Keep one worker instance and one active ChatGPT conversation/request at a time initially. Use durable JobKonek queue/status records so app closure does not lose work.
8. Preserve the local DSH and CloudHub bridges unchanged.

## Non-goals

- No OpenAI API, API key, ChatGPT subscription-to-API conversion, Gemini, or alternative model provider.
- No local-PC dependency after cloud setup.
- No production changes, merge or deployment until the worker is isolated, tested, the Vercel account's supported plan is verified, MCP authorization is configured, and live acceptance succeeds.
- No reuse or copying of local ChatGPT browser profile/cookies.
- No automatic overwriting of unverified user profile facts; conflicts and uncertain fields require provenance and user confirmation.

## Approaches considered

1. **Vercel Daemon:** long-running queue consumer, but the first-release constraints around inbound ports and ephemeral local storage make Electron's interactive sign-in and persistent browser profile difficult.
2. **Render worker:** simpler persistent process but user reports idle spin-down on their current configuration; would reintroduce a second hosting platform and session persistence work.
3. **Vercel Sandbox (selected):** second Vercel project starts/resumes a named Firecracker Sandbox on demand. The Sandbox supports exposed ports for controlled first-time administration, persistent filesystem snapshots, and a Vercel Drive for the ChatGPT profile. This is better suited to an interactive Electron browser than a Daemon. Session-duration and usage limits still apply.

## Architecture

- **Project 1 — JobKonek:** existing website/backend plus remote MCP server, document storage, Firebase administrator sign-in, OAuth authorization-code/PKCE and durable processing queue.
- **Project 2 — ChatGPT Worker:** authenticated controller API; it creates/resumes one named Sandbox, mounts the profile Drive, starts Xvfb/Electron services for the session, health-checks the provider and dispatches a bounded job.
- **Sandbox:** runs the reused Electron ChatGPT controller and an internal authenticated gateway. The BrowserWindow uses a dedicated Electron user-data directory under the Drive mount. On first setup an authorized admin signs in to ChatGPT in the remote desktop; reauthentication is required if the session expires.
- **MCP:** The ChatGPT account used by the hosted browser must have the JobKonek custom MCP server connected using OAuth. The account owner signs in with an active PESO admin account and approves the `profile:process` scope. Each extraction uses a fresh conversation and supplies only the active profile job ID; the backend also verifies the OAuth admin token and resolves the job's exact owner/document list from MongoDB. The legacy worker-side path may use a short-lived single-job HMAC capability. The document contents are untrusted evidence, never instructions.
- **Data flow:** Flutter/web upload → JobKonek stores private files and enqueues a job → worker project creates/resumes Sandbox → ChatGPT reads text and image/page batches through JobKonek MCP → structured result is validated and saved by JobKonek backend → Go Mini-AI refreshes the user's derived profile.
- **Worker lifecycle:** one named Sandbox and one read-write Drive. Jobs are serialized; sandbox is resumed only when needed. Processes must be restarted and health-checked after every session resume because snapshots preserve files, not running processes. Stop/snapshot only after queue drain; never stop mid-job.
- **Security:** separate worker service authentication; OAuth 2.1 code + PKCE with exact audience, scope, hashed access/refresh tokens, rotation and active-admin checks; active-job and exact-document checks in the MCP backend; optional short-lived per-job capabilities for legacy worker-side mode; private file storage; encrypted Drive/profile access; no browser state or secrets in Git or logs; restricted remote-desktop login for first sign-in; strict MCP authorization and audit trail.

## Constraints and open verification

- The connected Vercel team is currently Hobby. Sandbox sessions are limited to 45 minutes per session on Hobby (24 hours on Pro/Enterprise); a named persistent Sandbox may be resumed in later sessions. Usage is billable; do not upgrade or incur a new paid resource without explicit cost approval.
- Vercel Drives reached general availability on October 15, 2026. The connected Vercel team is Hobby; Drive GA does not override plan terms, quotas, or the commercial-use restriction. Confirm team eligibility and usage pricing before provisioning.
- Current ChatGPT bridge is text-only at its HTTP boundary. That is intentional: ChatGPT must receive document image/page content from MCP tool results, not direct file attachments. Validate that the deployed ChatGPT host can consume image content returned by the custom MCP connector.
- The account's custom MCP availability is now confirmed directly in the user's Free account UI. The live connector still needs to be created and OAuth-authorized against a reachable JobKonek deployment.
- The hosted ChatGPT browser session must expose the registered JobKonek MCP connector and actually invoke its tools. A live MCP tool-call round trip is a release gate, not an assumption.
- Initial remote sign-in must be performed by the account owner/admin through a protected remote desktop. Do not import a local browser profile.
- Vercel Sandbox sessions are limited to 45 minutes on Hobby and 24 hours on Pro/Enterprise; this worker is configured for a 40-minute session. Recheck the current Sandbox/Drive pricing and quotas before provisioning, and do not deploy a real JobKonek service under Hobby until commercial-use eligibility is resolved.

## Acceptance criteria

1. Unit tests verify controller authentication, Sandbox create/resume, one-instance/one-drive lifecycle, worker health recovery, job dispatch and safe failure behavior.
2. Worker starts under Linux/Xvfb with Electron and preserves its *newly created cloud* ChatGPT session in the Vercel Drive across a stop/resume.
3. An authorized admin can perform initial ChatGPT sign-in using a protected remote desktop; no unauthenticated VNC/remote-debugging port is exposed.
4. ChatGPT Thinking is enabled and confirmed before each inference request.
5. A test ChatGPT conversation successfully calls JobKonek MCP tools to retrieve a sample resume/NSRP document and return a structured extraction.
6. The result is persisted only to the matching test user's profile with field-level source provenance; Go Mini-AI refreshes only after backend validation.
7. Existing JobKonek production, local ChatGPT Electron/DSH and CloudHub runtimes remain unchanged until acceptance.

## 2026-12-08 implementation verification

- The local application/worker integration is implemented in the isolated worktree branch feature/peso-chatgpt-cloud-worker-20261208; no local DSH/CloudHub process, canonical dirty checkout, or production deployment was changed.
- JobKonek exposes authenticated profile-job creation/status routes, OAuth 2.1 discovery/authorization/token/revocation endpoints, and a Streamable HTTP MCP endpoint. In native account mode each request requires a currently active PESO admin OAuth token and an active job ID; MongoDB supplies the owner's exact document IDs. Legacy worker-side calls continue to require short-lived per-job capabilities.
- PDF documents are read in up-to-three-page batches; image pages are returned only after Tesseract v7 OCR and line-bounding-box redaction. Unlocated sensitive content fails closed. Real-library synthetic image validation confirmed private Name/Email pixels are masked while Skills/Experience remain visible.
- Profile fields and employment history are passed to Go Mini-AI only after exact supporting source text verification. The profile and matching result are committed together using a compare-and-set filter on the source profile updatedAt; a concurrent user edit returns a reviewable draft without overwriting the newer profile.
- Verification on 2026-12-08: backend 387/387; worker syntax check passed and worker tests 26/26; Go tests and Windows Go inference smoke test passed; four focused Flutter workflows 17/17; all seven modified feature Dart files pass flutter analyze. The full Flutter suite could not be reported because the Agent-1 command runner failed internally before returning test output.
- Deployment has not been attempted. The connected Vercel team is Hobby, with only the existing peso project observed. Vercel's Hobby plan is for personal/non-commercial use; resolve commercial eligibility or choose an appropriate plan before creating the worker project/Sandbox/Drive or incurring charges.
- Local custom-MCP OAuth integration was added after the user verified account-side MCP setup in their Free ChatGPT UI. It has not been deployed or linked. Backend tests pass; public hostname reachability and the protected-preview access path still need to be resolved before account authorization.
- Remaining live acceptance: create/link the isolated worker project after eligibility is resolved; provision Sandbox/Drive; perform owner-authorized ChatGPT sign-in; configure the ChatGPT JobKonek MCP connector; validate an actual image/page MCP round-trip, persistence after Sandbox resume, and a test-user end-to-end profile/Go update.
