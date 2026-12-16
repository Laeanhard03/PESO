# PESO JobKonek Hosted ChatGPT Sandbox Worker

**Status:** Native JobKonek OAuth/MCP support is implemented. The persistent worker sandbox and ChatGPT account connector exist; a fresh end-to-end resume/NSRP extraction still needs verification against the deployed build.

This project is the hosted execution side of the no-OpenAI-API ChatGPT document-reading design. It reuses the existing authenticated ChatGPT browser bridge, but it does not copy a local browser profile, cookie, ChatGPT credential, or bridge key.

## Architecture

- **Project 1 — JobKonek:** Existing Flutter website/backend, MongoDB/GridFS, Firebase authentication, Go Mini-AI, and its implemented JobKonek MCP endpoint at /api/mcp/jobkonek-profile, plus authenticated profile-job create/status routes.
- **Project 2 — peso-chatgpt-worker:** This project. Vercel Functions authenticate JobKonek service requests and resume the existing named Sandbox.
- **Vercel Sandbox:** Runs Xvfb + Chrome + the existing ChatGPT web controller. The named persistent Sandbox filesystem holds the new remote ChatGPT browser profile and is retained in its automatic snapshot. No Vercel Drive is used.
- **ChatGPT:** Runs through the owner-authorized ChatGPT website session in Chrome. It is not called with an OpenAI API key.
- **JobKonek MCP:** The worker's ChatGPT account must have the JobKonek custom MCP server at `https://JOBKONEK_API_HOST/api/mcp/jobkonek-profile`, configured with OAuth and authorized by an active PESO administrator account. OAuth uses authorization code + PKCE and the `profile:process` scope. Each tool call must name an active JobKonek profile job; the backend resolves its owner and exact document list from MongoDB before reading anything. ChatGPT receives page images and reads them directly; this profile flow does not use OCR or a local resume-field extractor.

## Request flow

1. JobKonek stores original applicant files in private GridFS. A persisted scan requires recorded consent. A preview authorizes one scan only. Replacements use the newest owner-scoped resume followed by the newest NSRP Form 1.
2. The app returns a durable MongoDB job ID before contacting the worker. A background dispatch sends only that ID and instructions. Status requests are passive.
3. The worker resumes the existing named Sandbox and starts the browser services in its configured profile. A missing or expired browser snapshot may require the owner to sign in again.
4. ChatGPT reads the page images through MCP and returns job-relevant transcripts and citations. The backend validates the pages, citations, current documents, consent and owner before committing the profile and Go results together.
5. Verify the job's page reads, transcript calls, accepted draft, saved flag and persisted owner profile. The fixed Preview smoke fixture has persistence disabled.

## Recovery and operator checks

- Configure the encrypted production CRON_SECRET on the app. Its daily Cron scan is a fallback. The profile-document-recovery Queue uses delayed, coalesced messages and MongoDB dispatcher leases. Confirm queue delivery and Cron authorization on the selected Vercel team before rollout.
- Use the existing protected worker Preview for operator sign-in. Verify the connector in the Sandbox profile, then close the viewer. If Google redirects fail, check the project-specific Firebase Auth handler and iframe paths in the browser navigation policy. Do not log OAuth URLs, credentials or the viewer response.
- The worker requests retention of one non-expiring snapshot. Check the actual policy after resume. A sandbox_retention_update_failed event requires operator review.
- When no active work remains, the dispatcher calls the service-authenticated /api/idle-stop endpoint. It checks passive health and the viewer marker before stopping the Sandbox. Test an idle stop followed by a new synthetic request.

## Vercel project setup

Use the existing worker project and its linked Sandbox.

- Repository: `Laeanhard03/PESO`
- Project name: `peso-chatgpt-worker`
- Root Directory: `cloud-workers/peso-chatgpt-worker`
- Framework preset: Other / no framework
- Node.js: 22 or newer
- Region: `sin1` (Sandbox and Drive are both configured for the same region)
- Deploy target: preview first; do not connect a production domain.

Do **not** change the existing `peso` project root or its production deployment.

### Current Vercel setup

The JobKonek app and `peso-chatgpt-worker` already exist as separate Git-linked Vercel projects under the user's second Vercel account. The named persistent `peso-chatgpt-worker` Sandbox is the intended ChatGPT session. Deploy updates to these existing projects; do not create a duplicate project or use the unrelated Yey10 account.

The current worker and app project deployments are Preview builds from `feature/peso-chatgpt-cloud-worker-20261208`. Check the active Vercel project settings and usage before any action that could create paid resources or a new Sandbox.

Official references: https://vercel.com/sandbox, https://vercel.com/changelog/vercel-drives-is-now-generally-available, https://vercel.com/pricing.
## JobKonek MCP and profile-job endpoints

The isolated JobKonek backend now implements:

| Route | Auth | Purpose |
|---|---|---|
| POST /api/ai/profile/jobs | Firebase user token | Validate the signed-in user's GridFS resume/NSRP artifacts and queue a ChatGPT scan |
| GET /api/ai/profile/jobs/:jobId | Firebase user token | Read only that same user's job and trigger safe dispatch/status reconciliation |
| GET /.well-known/oauth-authorization-server | Public discovery metadata | Publish OAuth authorization, token and revocation endpoints |
| GET /.well-known/oauth-protected-resource/api/mcp/jobkonek-profile | Public discovery metadata | Publish the MCP resource URL, issuer and supported scope |
| POST /api/mcp/jobkonek-profile | ChatGPT OAuth bearer (`profile:process`) | Streamable HTTP MCP: get active job context, list/read only that job's documents, and submit its structured extraction draft |
MCP document reads accept PDF, JPEG, PNG, WebP, BMP and GIF within configured limits. PDFs are rendered into page images in batches of up to three pages per MCP call; uploaded images are normalized to JPEG. ChatGPT reads each image and records a sanitized page transcript. No applicant OCR, embedded-text extraction or local resume-field extraction runs in this path. The backend checks the verified PESO admin and `profile:process` scope on every request, and each supplied job ID must resolve to an active unexpired job; the owner and exact document list come from MongoDB. Each job is capped at 120 pages, repeated reads are idempotent, and a draft cannot become ready until every authorized page was read and transcribed. Private identifiers/contact fields are filtered from retained evidence and Go Mini-AI input.

Add these environment variables to Project 1 â€” JobKonek backend using its encrypted environment UI:

| Name | Purpose |
|---|---|
| PESO_JOBKONEK_MCP_JOB_SECRET | At least 32 random characters; required for scoped profile-job security |
| JOBKONEK_MCP_SHARED_TOKEN | Optional synthetic Preview MCP smoke-test bearer; normal applicant processing uses OAuth |
| PESO_JOBKONEK_MCP_PUBLIC_ORIGIN | Optional canonical HTTPS origin when the public API host is not covered by Vercel's deployment host variables |
| FIREBASE_WEB_API_KEY / FIREBASE_WEB_APP_ID / FIREBASE_MESSAGING_SENDER_ID / FIREBASE_AUTH_DOMAIN / FIREBASE_STORAGE_BUCKET / FIREBASE_WEB_MEASUREMENT_ID | Optional overrides for the public Firebase Web Auth configuration used on the OAuth administrator sign-in page |
| PESO_CHATGPT_WORKER_URL | HTTPS URL of Project 2 deployment |
| PESO_CHATGPT_WORKER_SERVICE_SECRET | Must match Project 2's WORKER_SERVICE_SECRET |

If worker secrets are absent, the API deliberately leaves the scan queued and returns an actionable status; it does not fall back to Gemini.
## Required Vercel environment variable names

Set these on the new worker project using Vercel's encrypted environment-variable UI. Use different cryptographically random values for each secret. Never commit values or put them in browser-visible variables.

| Name | Purpose |
|---|---|
| `WORKER_CONTROL_SECRET` | Vercel Function ↔ Sandbox HTTP bearer secret |
| `WORKER_SERVICE_SECRET` | JobKonek backend ↔ worker service routes |
| `WORKER_ADMIN_SECRET` | Owner/admin-only remote sign-in and close routes |
| `WORKER_SANDBOX_NAME` | Defaults to `peso-chatgpt-worker` |
| `WORKER_PROFILE_DRIVE (legacy; ignored by the Sandbox-only runtime)` | Defaults to `peso-chatgpt-profile` |
| `WORKER_REGION` | Defaults to `sin1` |
| `PESO_CHATGPT_PROFILE_DIR` | Defaults to `/vercel/sandbox/peso-chatgpt-profile`; Preview may point to `/vercel/sandbox/peso-chatgpt-profile-alt` for a separate account |
| `PESO_CHATGPT_WORKER_HOST` | Defaults to `0.0.0.0` |
| `PESO_CHATGPT_WORKER_PORT` | Defaults to `3099` |
| `DISPLAY` | Defaults to `:99` |

Never set or import a Windows Electron user-data folder, local ChatGPT cookies, local bridge key or another desktop app's browser profile.

## Worker controller routes

All controller routes are hosted on the worker project deployment URL.

| Route | Auth | Purpose |
|---|---|---|
| `GET /api/health` | Public, safe status only | Controller deployment metadata; not a credential check |
| `POST /api/wake` | `WORKER_SERVICE_SECRET` | Start/resume Sandbox + Electron even when ChatGPT is not signed in |
| `POST /api/jobs` | `WORKER_SERVICE_SECRET` | Submit a job with only `jobId` and `instructions`; document access happens through the account's authorized JobKonek MCP connector |
| `GET /api/jobs-status?jobId=...` | `WORKER_SERVICE_SECRET` | Read current worker-session job status |
| `GET /api/operator-remote-login` | Vercel Authentication (Preview only) | Open the protected noVNC viewer and show its one-time Basic Auth username/password on a no-store page |
| `GET /api/operator-remote-login-close` | Vercel Authentication (Preview only) | Remove temporary viewer credentials, stop noVNC/x11vnc and hide the ChatGPT window |
| `POST /api/remote-login` | `WORKER_ADMIN_SECRET` (legacy path) | Open one-time protected noVNC desktop |
| `POST /api/remote-login-close` | `WORKER_ADMIN_SECRET` (legacy path) | Close the protected remote desktop |

Every API response is sent with private no-store headers. The remote-login response contains a one-time Basic-auth username/password; do not copy it into logs, a ticket or a public channel. The noVNC HTML and websocket handshakes are guarded by the custom websockify authentication plugin. The VNC server is bound only to localhost inside the Sandbox.

## First-time remote ChatGPT sign-in

This must be performed by the account owner/admin, not an applicant.

The preferred Preview handoff uses Vercel Authentication as the access boundary. Do not call the legacy admin route or expose the `WORKER_ADMIN_SECRET` merely to open the viewer. The one-time Basic Auth password is returned only in the Vercel-authenticated, `Cache-Control: no-store` handoff page; never paste it into ChatGPT, logs or task notes.

1. Deploy the worker Preview and confirm the project has Vercel Authentication enabled for Preview deployments only.
2. Open `GET /api/operator-remote-login` in a browser signed in to the authorized Vercel team. The route is intentionally unavailable outside Preview.
3. The no-store handoff page displays a one-time Basic Auth username/password and a link to the HTTPS noVNC viewer. Enter those values into the viewer's native browser authentication prompt; they are not copied into a log, environment variable or task note.
4. In the cloud browser, open `https://chatgpt.com/auth/login` and manually sign in to the intended ChatGPT account. Do not copy a local PC browser profile or automate account credentials.
5. Configure/authorize the deployed JobKonek remote MCP connector in that exact ChatGPT session.
6. Verify a synthetic test conversation can call a JobKonek MCP tool and can read a returned page/image result.
7. Open `GET /api/operator-remote-login-close`; this removes the temporary auth file, stops both remote-desktop processes and hides the ChatGPT window.
8. Call `GET /api/operator-wake` and the worker `/health` endpoint; verify authentication, composer readiness, Thinking mode and idle state before processing a synthetic job.

If ChatGPT requires account verification or the session expires, repeat the owner-only sign-in flow. Never automate password entry or extract cookies.

## Important limitations and release gates

- **No OpenAI API:** this service automates an owner-authorized ChatGPT website session using the pre-existing Electron controller. It is not a supported model API and can be affected by UI/account/usage changes.
- **One serialized ChatGPT session:** initial implementation only; do not run multiple concurrent browser sessions against the same Drive/profile.
- **Usage limits still apply:** no unlimited ChatGPT throughput is implied.
- **Native MCP acceptance remains a release gate:** The persistent worker sandbox and the ChatGPT account connector exist. A fresh live test that calls the connector, reads a resume/NSRP page image and accepts a draft is still required before claiming end-to-end success.
- **Documents remain in JobKonek:** MCP reads are available only after OAuth for an active PESO administrator, and each call must resolve a current job record before the backend loads its owner-bound GridFS documents. The worker receives only the job ID and instructions; it never receives a document capability or file contents. PDF pages are rendered into bounded images; image content is returned as MCP ImageContent, not inserted into a giant prompt or sent as a consumer file upload.
- **Profile updates are drafts:** every extracted field needs its source document/page. Conflicts and missing facts must be explicit. Never overwrite confirmed profile facts until backend validation and user confirmation.
- **Durability:** MongoDB aiProfileProcessingJobs is authoritative for job status, retries, profile drafts and results. The worker's in-memory job map is transport-only; Project 1 reconciles it against the worker status endpoint and marks a worker response without an MCP draft save as a failure rather than hanging.
- **Sandbox setup timeout:** first-time apt/Electron install is currently performed during Sandbox creation. The real Vercel function duration has not been tested on an actual project; if it exceeds the allowed route duration, bake a prebuilt runtime image or split setup into bounded resumable steps.
- **Session persistence:** the Drive should persist the Electron user-data directory, but only a live Sandbox acceptance test can prove ChatGPT cookies/local storage survive stop/resume and that the hosted session remains authenticated.
- **Remote desktop plugin:** script/auth tests pass locally, but a live TLS/noVNC/WebSocket test is still required on the existing isolated worker Preview/Sandbox.
- **Billing and terms:** do not upgrade the plan, add paid resources or run real-job workloads until the worker account's plan and commercial eligibility are established.

## Local checks

From this directory:

```powershell
npm ci
npm run check
npm test
```

The worker-only unit suite exercises auth, prompt boundaries, serial job handling, Sandbox create/resume, first-login with ChatGPT logged out, remote desktop auth routes, route authentication and runtime-file bundling. It does not create Vercel resources and does not replace live Sandbox/MCP acceptance.

## Current implementation record

**Historical implementation notes below are snapshots and may describe superseded behavior. The current status and release gate are recorded in the 2026-12-14 entry below.**

- Local worker project scaffold exists in this directory; an isolated worker Preview/Sandbox was deployed separately as recorded below.
- SDK pins: @vercel/sandbox 5.2.0, @vercel/drives 1.2.2.
- Electron runtime: 45.5.0.
- Worker verification: npm run check passed; 26/26 worker tests passed.
- Backend verification: 409/409 backend tests passed, including OAuth discovery/PKCE/token rotation and revocation behavior, authenticated MCP tool calls and auth challenges, profile queue, ownership/auth boundaries, page-manifest completeness, citation verification, PDF batch reads, OCR privacy masking, source-verified employment history for Go Mini-AI, atomic profile-plus-match persistence, stale-profile conflict handling, and existing admin/job routes.
- OCR live-library verification: Tesseract.js v7 was checked against its installed type/runtime defaults. Its blocks output is explicitly enabled; a real eng+fil synthetic-document smoke test returned a readable result, masked the Name and Email pixels white, and kept Skills and Experience pixels visible.
- Flutter verification: profile_document_workflow_test.dart (2), ai_onboarding_fallback_test.dart (6), onboarding_draft_sync_test.dart (6), and user_qualifications_editor_test.dart (4) all passed â€” 18/18 targeted tests. The onboarding test includes the review-only response for a profile changed during extraction. The full Flutter suite was not completed because the all-tests runner returned an internal tool error. The seven changed Flutter feature files pass targeted analysis with no issues. A wider analysis including peso_api_client.dart also reported eight info-level style lints on unchanged lines in that file.
- Windows Go Mini-AI: go test ./... passed; the expected local Windows executable was built from existing Go source in the ignored mini_ai/bin directory, and a real predict smoke test returned peso-mini-ai-v1. No weights or inference logic were changed.
- Connected Vercel context: team yey10 is Hobby and its linked project list contains the existing peso app only. Do not provision or deploy a real JobKonek service under Hobby until commercial eligibility is confirmed or the owner chooses an appropriate plan.
- A separate worker preview project and named Sandbox now exist under the selected second Vercel account. The worker preview is isolated from the primary production PESO project. No JobKonek backend environment connection, applicant-data request, ChatGPT owner sign-in, MCP connector authorization, Git commit or push has been performed. Verified employment history is passed into Go only when the model claim is supported by exact extracted page/form text. The final profile plus Go matching result is written in one compare-and-set operation against the source profile updatedAt; if the applicant edits their profile while extraction is running, the newer record is kept intact, the AI draft is returned for review without persistence, and onboarding displays a warning instead of claiming the save succeeded. Live ChatGPT-to-MCP image round-trip, remote profile persistence, and end-to-end user-job acceptance remain release gates.

## 2026-12-13 — Free account custom MCP and OAuth integration (historical)

- The user verified in their Free ChatGPT account that the Add custom MCP server form is available. Plan eligibility should be based on the account's actual UI, not an assumed plan restriction.
- JobKonek now has local OAuth 2.1 authorization-code/PKCE support for the ChatGPT account connector. It uses Firebase sign-in, requires a verified active PESO administrator, issues hashed opaque tokens scoped to the exact MCP resource and `profile:process`, rotates refresh tokens, and checks the administrator role on each use.
- OAuth-authenticated MCP calls require an admin token and an active, unexpired profile job ID. Job owner and exact attached document IDs come from the JobKonek database; IDs alone do not authorize access.
- Focused MCP/OAuth tests pass 24/24. Full backend suite passes 409/409. A local Express round-trip verified both OAuth discovery URLs, the resource metadata alias, and the ChatGPT CORS preflight.
- At the time of this historical entry, the code had not been deployed or connected. See the current status below.

## 2026-12-14 — Applicant document processing moved to native ChatGPT MCP

- Applicant resume and NSRP OCR/field-extractor modules are removed from the profile-processing path. JobKonek validates and stores files, renders PDF pages or normalizes uploaded images to bounded JPEGs, and returns page images through OAuth-authenticated MCP tools. ChatGPT reads the pages and records sanitized job-relevant transcripts; the backend verifies page coverage and evidence before saving a reviewable profile draft and passing job-relevant facts to Go Mini-AI.
- The app dispatches only a profile job ID and instructions. The Vercel controller, Sandbox manager and in-Sandbox gateway now accept this native account-side dispatch and reject legacy capability-token payloads. Worker-side MCP secrets are no longer copied into the Sandbox environment.
- JobKonek and worker Preview deployments existed before these changes. The ChatGPT account connector exists in the persistent worker profile, but a fresh native MCP tool call and resume/NSRP upload-to-draft smoke test have not yet been confirmed.
- Focused Node checks passed after the dispatch change. Flutter static analysis passed earlier; its widget test runner is blocked on this host because the PDFium plugin requires a Windows C compiler that is not configured. A production deployment is not verified by these Preview checks.

## 2026-12-08 — second-account Sandbox preview and provider bootstrap

- Project: peso-chatgpt-worker, second Vercel account only; project ID prj_eFtJL4SAFdN5bwj4vmEvr1ZEo0aP.
- Latest deployed preview: https://peso-chatgpt-worker-l5z2onbxq-ferrerajoshlander-1268.vercel.app, deployment dpl_CpS1SczgCqTQg5o93irxBwNBWmpa, state READY.
- Worker preview SSO protection is disabled only on this isolated worker project so authenticated service calls can reach its API. Controller wake/jobs/status routes still enforce worker bearer secrets; unauthenticated status probe returned 401. Health returned 200 with safe deployment metadata.
- Named Sandbox peso-chatgpt-worker is running in sin1, 2 vCPU, 4096 MB, 40-minute session timeout, persistent filesystem snapshot, on
