# PESO JobKonek Hosted ChatGPT Sandbox Worker

**Status:** Local worker code and tests are complete, and an isolated worker Preview/Sandbox exists. The JobKonek OAuth changes are still local; account linking and live ChatGPT/MCP acceptance have not been performed.

This project is the hosted execution side of the no-OpenAI-API ChatGPT document-reading design. It reuses the existing authenticated Electron ChatGPT browser bridge, but it does not copy a local browser profile, cookie, ChatGPT credential, or bridge key.

## Architecture

- **Project 1 — JobKonek:** Existing Flutter website/backend, MongoDB/GridFS, Firebase authentication, Go Mini-AI, and its implemented JobKonek MCP endpoint at /api/mcp/jobkonek-profile, plus authenticated profile-job create/status routes.
- **Project 2 — peso-chatgpt-worker:** This project. Vercel Functions authenticate JobKonek service requests and create/resume the named Sandbox.
- **Vercel Sandbox:** Runs Xvfb + Electron + the existing ChatGPT web controller. The named persistent Sandbox filesystem holds the new remote ChatGPT browser profile and is retained in its automatic snapshot. No Vercel Drive is used.
- **ChatGPT:** Runs through the owner-authorized ChatGPT website session in Electron. It is not called with an OpenAI API key.
- **JobKonek MCP:** Add the JobKonek custom MCP server to the ChatGPT account used by the worker at `https://JOBKONEK_API_HOST/api/mcp/jobkonek-profile`, choose OAuth, then sign in and authorize with an active PESO administrator account. OAuth uses authorization code + PKCE and the `profile:process` scope. Each tool call must name an active JobKonek profile job; the backend resolves its owner and exact document list from MongoDB before reading anything. The legacy `worker_side_legacy` path still uses a shared bearer plus a short-lived per-job capability.

## Request flow

1. A jobseeker uploads a resume/NSRP/certificates through Flutter or the website. JobKonek stores the originals in the user's private GridFS records and creates a durable job in the JobKonek database.
2. Flutter calls the Firebase-authenticated /api/ai/profile/jobs endpoint; JobKonek validates document ownership/category/MIME/size and stores a durable MongoDB job. The default native-account mode dispatches the job ID and instructions to this worker. Legacy worker-side MCP mode additionally sends a short-lived, one-job capability.
3. The worker creates/resumes the named Sandbox, restarts Xvfb/Electron after every session start and checks health.
4. The ChatGPT session reads the job's documents through JobKonek MCP tools, in bounded page/image batches.
5. ChatGPT submits a structured extraction draft with field-level source evidence and conflicts through the JobKonek MCP tool.
6. JobKonek validates and stores the draft under the matching user. Confirmed profile data is not silently overwritten.
7. Go Mini-AI reads the validated/confirmed profile data and adapts matching/career recommendations.

The JobKonek database remains the source of truth for the durable queue and user records. The worker gateway's in-memory map is only a session-local transport/status convenience.

## Vercel project setup

Create a separate Vercel project from the existing GitHub repository:

- Repository: `Laeanhard03/PESO`
- Project name: `peso-chatgpt-worker`
- Root Directory: `cloud-workers/peso-chatgpt-worker`
- Framework preset: Other / no framework
- Node.js: 22 or newer
- Region: `sin1` (Sandbox and Drive are both configured for the same region)
- Deploy target: preview first; do not connect a production domain.

Do **not** change the existing `peso` project root or its production deployment.

### Account/plan gate

The connected Vercel account was re-checked on 2026-12-08 through its authenticated team/project context:

- Team yey10 is currently on the Hobby plan.
- The team has the existing Git-linked peso project for Laeanhard03/PESO.
- No peso-chatgpt-worker project, Sandbox, or Drive was found in that linked-project context.

**Commercial-use gate:** Vercel describes Hobby as intended for personal, non-commercial use. JobKonek is intended to serve real jobseekers, so do not create or deploy this worker under the current Hobby team for that service until Vercel eligibility is confirmed or the account owner chooses an appropriate plan. Do not upgrade the plan, provision a paid resource, or incur usage charges without the account owner's explicit decision.

**Current Sandbox/Drive behavior (checked 2026-12-08):**

- A Sandbox session is limited to 45 minutes on Hobby and 24 hours on Pro/Enterprise. The worker is configured for a 40-minute session ceiling to leave a safety margin below the Hobby limit; this does not override Hobby's commercial-use restriction.
- A named persistent Sandbox can be snapshotted and resumed in later sessions. Processes must still be restarted and health-checked after resume; persistence of the new remote ChatGPT browser profile must be proven in a live acceptance test.
- Vercel Drives reached general availability on October 15, 2026, including Hobby, Pro and Enterprise. This supersedes older beta-only wording in some documentation. Drive availability does not waive the team's plan terms or usage limits.
- Sandbox/Drive use is subject to the team's included quotas and usage-based charges. Review the current Vercel pricing page and the team's billing view before provisioning; do not assume the included allowance will cover Electron, Xvfb, snapshots, and network use.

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
| POST /api/mcp/jobkonek-profile (legacy mode) | `JOBKONEK_MCP_SHARED_TOKEN` plus per-job HMAC capability | Internal worker-side MCP mode; not used by the default native-account plugin mode |

MCP document reads currently accept PDF, JPEG and PNG within configured limits. PDFs are rendered in batches of up to three pages per MCP call; a PDF is opened once per batch, its native text is retained when available, and its page images are OCR-processed and redacted before being returned. Uploaded image documents are OCR-read and returned only as safe, redacted JPEG content. Tesseract v7 block geometry is explicitly requested; private name/contact/identity lines are masked using their actual line bounding boxes, and an unlocated private region fails closed. A text-based PDF may continue with sanitized native text if safe visual redaction is unavailable; scanned PDFs and image-only documents cannot be returned unredacted. Each job is capped at 120 page reads, repeat reads are idempotent, and a draft cannot become ready until every page of every authorized document is represented in its page manifest. Only the resume/NSRP employment-document category allowlist is readable. For native-account OAuth calls, the verified PESO admin and `profile:process` scope are checked on every request, while the supplied job ID must resolve to an active unexpired record and its owner/documents are loaded from the backend. Legacy worker-side calls additionally validate the signed one-job capability. Private identifiers/contact fields are filtered from retained evidence and Go Mini-AI input.

Add these environment variables to Project 1 â€” JobKonek backend using its encrypted environment UI:

| Name | Purpose |
|---|---|
| PESO_JOBKONEK_MCP_JOB_SECRET | At least 32 random characters; required for profile-job security and legacy one-job HMAC capabilities |
| JOBKONEK_MCP_SHARED_TOKEN | Optional legacy worker-side MCP bearer (at least 32 random characters); the native ChatGPT account plugin uses OAuth instead |
| PESO_JOBKONEK_MCP_PUBLIC_ORIGIN | Optional canonical HTTPS origin when the public API host is not covered by Vercel's deployment host variables |
| FIREBASE_WEB_API_KEY / FIREBASE_WEB_APP_ID / FIREBASE_MESSAGING_SENDER_ID / FIREBASE_AUTH_DOMAIN / FIREBASE_STORAGE_BUCKET / FIREBASE_WEB_MEASUREMENT_ID | Optional overrides for the public Firebase Web Auth configuration used on the OAuth administrator sign-in page |
| PESO_CHATGPT_MCP_EXECUTION_MODE | Defaults to `native_account_mcp`; keep the backend and worker values aligned. Set both to `worker_side_legacy` only when intentionally using the legacy shared-token/capability MCP path |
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
| `POST /api/jobs` | `WORKER_SERVICE_SECRET` | Submit a job with `jobId`, short-lived `capabilityToken`, and `instructions` |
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
- **OAuth is implemented locally; live account linking is still pending:** Project 1 now includes OAuth discovery and authorization-code/PKCE routes, an administrator sign-in/approval page, short-lived access tokens, rotating refresh tokens, revocation, and an OAuth challenge on the MCP endpoint. The user confirmed that their Free ChatGPT account exposes the Add custom MCP server flow. The backend has not yet been deployed or linked from that account.
- **Documents remain in JobKonek:** MCP reads are available only after OAuth for an active PESO administrator, and each call must resolve a current job record before the backend loads its owner-bound GridFS documents. Legacy worker-side mode also checks its HMAC capability. PDF pages are rendered into bounded images; image content is returned as MCP ImageContent, not inserted into a giant prompt or sent as a consumer file upload.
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

## 2026-12-13 — Free account custom MCP and OAuth integration

- The user verified in their Free ChatGPT account that the Add custom MCP server form is available. Plan eligibility should be based on the account's actual UI, not an assumed plan restriction.
- JobKonek now has local OAuth 2.1 authorization-code/PKCE support for the ChatGPT account connector. It uses Firebase sign-in, requires a verified active PESO administrator, issues hashed opaque tokens scoped to the exact MCP resource and `profile:process`, rotates refresh tokens, and checks the administrator role on each use.
- OAuth-authenticated MCP calls require both the admin token and an active, unexpired profile job ID. Job owner and exact attached document IDs come from the JobKonek database; IDs alone do not authorize access. Legacy worker-side capability mode remains optional.
- Focused MCP/OAuth tests pass 24/24. Full backend suite passes 409/409. A local Express round-trip verified both OAuth discovery URLs, the resource metadata alias, and the ChatGPT CORS preflight.
- Not deployed, pushed or connected to the ChatGPT account yet. Next acceptance step needs an externally reachable OAuth host; do not place a Vercel deployment bypass secret in the MCP server URL.

## 2026-12-08 — second-account Sandbox preview and provider bootstrap

- Project: peso-chatgpt-worker, second Vercel account only; project ID prj_eFtJL4SAFdN5bwj4vmEvr1ZEo0aP.
- Latest deployed preview: https://peso-chatgpt-worker-l5z2onbxq-ferrerajoshlander-1268.vercel.app, deployment dpl_CpS1SczgCqTQg5o93irxBwNBWmpa, state READY.
- Worker preview SSO protection is disabled only on this isolated worker project so authenticated service calls can reach its API. Controller wake/jobs/status routes still enforce worker bearer secrets; unauthenticated status probe returned 401. Health returned 200 with safe deployment metadata.
- Named Sandbox peso-chatgpt-worker is running in sin1, 2 vCPU, 4096 MB, 40-minute session timeout, persistent filesystem snapshot, on
