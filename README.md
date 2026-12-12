# PESO JobKonek

PESO JobKonek is a jobseeker-focused employment and career-discovery platform prototype for the Municipality of Rodriguez (Montalban), Rizal. It combines a Flutter application with an embedded React NSRP and resume workspace.

**Public application links**
- **Vercel application:** https://peso-jobkonek.vercel.app/
- **Independent Render fallback:** https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com

The app supports two account roles: **Jobseekers** and **IT Admin**. It is not a PESO Admin account system. Jobseekers can build their profile and NSRP/resume information, explore published opportunities, and review evidence-based career guidance. IT Admins maintain the application's administrative functions.

**Architecture:** Flutter frontend + embedded React/Vite NSRP/resume workspace; authenticated Node.js/Express API; MongoDB Atlas for application records and GridFS for private documents; Firebase Authentication for sign-in and identity verification only; and the Go/ISCO-08 Mini-AI for explainable career discovery. Gemini may assist with intake and explanations, but it must not invent applicant qualifications or replace employer/PESO human review.

The Vercel and Render deployments are two hosting entry points for this same project. The Render URL is the independently hosted fallback. The Render Free service may sleep after inactivity, so its first request can require a cold start; it is not an always-on hosting guarantee.

## Working notes

- SYSTEM_STATUS.md tracks source features, local test evidence, and what's still required for online production.
- GEMINI_GATEWAY_SETUP.md contains setup notes for the earlier Firebase Function Gemini gateway; the current local desktop data path is documented in backend/MONGODB_BACKEND_SETUP.md.
- ONBOARDING_DATA_SYNC.md and PATCH_README.md document the data-sync integration.
- docs/DEVELOPMENT_SETUP.md documents clean-clone setup, package-manager checks, and CI.
- docs/SECURITY_POSTURE.md explains Firebase client-key handling, server-side credentials, and access-control boundaries.
- compose.yaml and Dockerfiles provide a loopback-only local stack; see docs/DEVELOPMENT_SETUP.md.

## Explainable JobKonek career discovery

JobKonek uses **two complementary stages** rather than treating one AI score
as an employment decision:

1. The existing Go/ISCO-08 Mini-AI compares independently saved job-relevant
   NSRP/resume evidence with career categories and, where supported, each
   employer's attributable requirements. Unattributed vacancy notices must
   not create mandatory qualifications. Gemini may help with intake/explanations,
   but cannot invent qualifications or re-score a role.
2. The authenticated API adds an evidence-aware, transparent **career-discovery
   rank** using shared career fields, controlled transferable-skill relationships
   and explicitly named trainee/helper/apprentice roles. Every signal retains a
   reason, uncertainty, and any requirement gaps. This rank is NOT hiring
   probability, candidate eligibility, or a substitute for human review.
   Incomplete profiles may receive cautious training suggestions; all other
   published openings remain discoverable regardless of ranking.

The UI prioritizes supported career directions and labels uncertain results
as exploration paths. It never converts the discovery rank into a misleading
percentage match. The Go inference result is retained separately for audit.
The full job feed is evaluated in bounded batches rather than truncating to
the Go CLI's top 30 outputs.

**Evaluation:** Run Node tests in backend, Flutter tests at the root, and
read-only synthetic-applicant comparisons against active job listings (do not
create applicants or submit applications). Synthetic agreement is not real-world
matching accuracy. No model promotion should occur without human-verified
role requirements and applicant-outcome evaluation.

## Repeated job-seeker experience checks (development branch)

The matching development branch includes an automated test that plays **20
fictional job-seeker profiles** through **12 simulated openings**, repeated
**20 times** (400 profile runs; 4,800 role checks). Applicants include
people with no work history, apprentices, retail/food/office beginners,
technical workers changing careers, people with an explicit skills gap,
Tagalog/Taglish skill descriptions, and people with unrelated skills.

The tests check that the same facts produce the same results, protected
personal details do not affect ranking, beginners can explore relevant
training roles, unrelated jobs are not falsely promoted, and employers'
known requirements are not silently treated as met. They also check
that every job remains available and no misleading hiring percentages,
promises, or automatic disqualifications appear in the main advice.
The job-check dialog has phone/tablet/desktop and larger-text tests.

Feedback is intentionally short: **why this job, what to check next, and
whether the applicant can still apply**. Employers and PESO make
qualification decisions. The independent live-data audit previously
processed 244 eligible role records using only synthetic applicants;
synthetic tests do not establish real hiring outcomes or user
comprehension. Run the PR #15 checks and perform a signed-in review with
human readers before production release.

## Facebook poster-image OCR review

Admin > Jobs > Facebook Jobs accepts public Facebook post permalinks and original post text, with an optional on-demand official Page Feed sync. IT Admin can attach one JPG, PNG or WEBP poster per queued post (maximum 5 MB).

Original poster images are stored privately in the existing MongoDB GridFS profileArtifacts bucket. The Admin-only preview verifies the image-to-queue ownership metadata and uses private, no-store response headers. OCR reuses the existing server-side Tesseract/canvas resume-image pipeline and reports status, extracted text, timestamp and confidence; an administrator can retry a scan.

The original post and poster transcription are shown as source evidence in the review dialog, separately from the blank job-description field. OCR does not fill verified job facts or publish a vacancy. IT Admin must compare the transcription with the original image and verify the employer and every job field before deliberately publishing into the existing jobPostings collection. Internal source provenance is excluded from the public job serializer.

Automatic Page sync remains on-demand and requires an authorized server-side Meta Page ID/token. This implementation does not process videos/Reels, run background scraping or treat OCR as independent verification. See docs/FACEBOOK_JOB_INGESTION.md for storage, Meta access and setup details.

Production deployment verified on 2026-12-05: the Facebook poster/OCR feature is live on both https://peso-jobkonek.vercel.app/ and the Render failover https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com/. Both cache-busted Flutter bundles contain the Facebook Job Intake, poster-upload and OCR-evidence UI. Both hosts return HTTP 200 for API health, public jobs and /nsrp/; Render /healthz is HTTP 200. The new Facebook Admin status endpoint returns HTTP 401 without authentication as intended.

## Application data and AI backend

The primary desktop/local development path is the authenticated Node API in
backend/. It owns the MongoDB/Atlas and GridFS data path; Firebase is not the
profile/document database. Gemini credentials stay server-side and must never be
embedded in Flutter, React, .env examples, or committed files.

Follow backend/MONGODB_BACKEND_SETUP.md to configure the API and local
dependencies. The setup guide explains the required MongoDB URI, private
Firebase Admin credential file (used only to verify auth tokens/read legacy
profile data), local health checks, and the optional Gemini provider. The
launcher starts the API only when the local configuration, dependencies, and
credential file are present and its health endpoint confirms dependencies are
ready. It never generates credentials, prints .env values, or deploys cloud
services.

GEMINI_GATEWAY_SETUP.md documents the earlier Firebase Function gateway path;
use it only for that legacy/deployed integration, not as the source of truth for
profile/onboarding/outcome/document persistence. SYSTEM_STATUS.md,
ONBOARDING_DATA_SYNC.md, and PATCH_README.md retain related historical and
feature notes. No live backend deployment is performed by the desktop launcher.

## Windows desktop app-mode launcher

To open JobKonek in a separate desktop-style Edge window, double-click
`launch_peso_desktop.bat` from the project root (or run it from File Explorer).
The launcher starts or reuses only the verified local services required by this
project, waits for both to respond, and then opens the Edge app window.

Prerequisites are Flutter on `PATH`, Node.js/npm, the already-installed
`react_workspace/node_modules` packages, and Microsoft Edge. The launcher does
not install packages, call `dev.bat`, edit `.env`/Firebase settings, or change
global Git configuration.

- Flutter Web shell: `http://127.0.0.1:5237/`
- Embedded NSRP form: `http://localhost:5173/`
- Embedded resume builder: `http://localhost:5173/resume`
- Launcher state: `%LOCALAPPDATA%\PESOJobKonek\launcher-state.json`
- Service logs: `%LOCALAPPDATA%\PESOJobKonek\logs\`

All launcher services bind to loopback only. The optional MongoDB API uses
port 3000 when configured; the Flutter shell uses 5237 and the React forms use
5173. If an enabled port is occupied by a process the launcher cannot verify as
belonging to this exact project, launch stops without terminating or adopting
that process. Review the port owner and the relevant log before trying again;
do not kill broad process-name matches.

**This is an interim Edge app-mode launcher, not a native Windows `.exe`.**
A native Flutter Windows build still needs the Visual Studio “Desktop
development with C++” workload and a validated native strategy for the embedded
React forms.


## Public hosting and deployment

Last documentation update: **2026-11-30**.

This repository powers one PESO JobKonek application with two public hosting entry points:

| Purpose | URL |
| --- | --- |
| Primary Vercel application | https://peso-jobkonek.vercel.app/ |
| Independent Render fallback | https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com |

Use the Vercel URL as the normal application link. Use the Render URL when the Vercel host is unavailable. These links reflect the maintainer's confirmation and the deployment records below; editing this documentation does not independently verify current host health.

### Vercel primary

- Vercel application URL: https://peso-jobkonek.vercel.app/
- The deployment record identifies the Vercel project as `peso-jobkonek`, owned by the separate `ferrerajoshlander-1268` Hobby team.
- Production source branch: `deploy/render-failover` (see the dated November 12 deployment record below).
- Flutter serves at `/`; the embedded React NSRP/resume workspace is served at `/nsrp/` and `/nsrp/resume`; the same-origin Express API is routed under `/api/`.
- Production credentials remain in the Vercel project's server-side environment, never in Git or client-side Flutter/React code.

### Render independent fallback

- Public fallback URL: https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com
- Render service: `peso-jobkonek-failover-jlf-2026-tlgb`.
- Source branch: `deploy/render-failover`.
- Region/plan in the deployment record: Singapore / Free.
- Health routes: `/healthz` and `/api/health`.
- The service packages the Flutter web app, embedded React/Vite NSRP/resume workspace, and the existing Node/Express API into the same Render deployment.
- It reuses the existing MongoDB Atlas database and Firebase project; it does not create a second applicant database.
- Render Free can sleep after inactivity and need time to wake. It is a fallback tier, not an always-on guarantee.
- The most recent detailed health and UI smoke records in this file are dated November 15, 2026. Re-run the health checks before describing the service as currently healthy.

### Automatic deployment and release coordination

The Vercel and Render projects are independent services, even though they use the same repository. The documented Render service watches `deploy/render-failover`; do not assume a push to `main` updates it. Verify the exact deployed commit on each platform after a release.

The source folder `react_workspace/` is embedded in the Flutter application; it is not a separate hosting project. The build scripts `scripts/vercel_install_flutter.sh` and `scripts/vercel_build_flutter.sh` build Flutter, React/Vite, and the backend dependency bundle.

### Deployment smoke checks

After a release, verify the following on both hosting URLs:
- `/` — Flutter application.
- `/nsrp/` — embedded React NSRP/resume workspace.
- `/api/health` — API health.

Also verify Render `/healthz`. Protected applicant/admin routes require an authenticated acceptance check; an unauthenticated HTTP 401 only confirms the route is guarded.

### Historical hostname

Older records refer to `https://peso-psi.vercel.app/`. It is a legacy hostname and is not the preferred public app link. Use the maintainer-confirmed `https://peso-jobkonek.vercel.app/` URL above.

### Application build layout

The source folder `react_workspace/` is not a separate Vercel or Render project; it provides the NSRP and resume screens embedded inside the Flutter app. The build scripts `scripts/vercel_install_flutter.sh` and `scripts/vercel_build_flutter.sh` install the required Flutter/React/backend dependencies, build Flutter into `build/web`, build Vite with `/nsrp/` as its public base, and copy the generated assets into `build/web/nsrp`.

The Node/Express backend lives in `backend/`. Vercel routes `/api/:path*` through `api/index.mjs`; the Render service starts the same backend from the repository. MongoDB, Firebase service-account, and Gemini secrets remain in hosting environment settings, never in source control.

### Rollback and operational safety

1. Review and test changes before updating either deployment branch.
2. Roll back with a reviewed revert commit; do not force-push `main` or move `backup/stable` automatically.
3. Preserve uncommitted local changes and never create duplicate backend, React, or database projects to work around a hosting issue.
4. Keep Firebase Authentication for identity only. MongoDB Atlas/GridFS remains the application profile and private-document data path.

## Admin Development Notepad

The Admin dashboard includes a shared Development Notepad for the PESO programming team. Administrators can record bugs, improvements, and development tasks; assign a programmer; set priority and tags; add step-by-step checklists; attach private screenshots; discuss findings in comments; and archive or restore resolved items. Completing every checklist item automatically marks bugs as Fixed and improvements/tasks as Implemented. The workspace stores notes in MongoDB, screenshots in private GridFS storage, and uses revision checks to prevent concurrent edits from silently overwriting one another. The Admin view refreshes shared notes every 20 seconds when no search term is active. See backend/ADMIN_API.md for the protected API contract.


## Vercel pause and failover status (2026-11-12)

The Vercel dashboard project is yey10/peso; https://peso-psi.vercel.app/ is its production app domain. The dashboard showed the yey10 team paused since November 11, 2026 for **Fluid Active CPU** Hobby fair-use overage (not CDN bandwidth), with a displayed pause end date of December 11, 2026. The public app domain and multiple production/preview deployment URLs returned HTTP 402 (DEPLOYMENT_DISABLED) during the November 12 check. The team-level pause banner was also visible on the team's other projects.

A redirect script served by the paused Vercel deployment cannot recover this outage: Vercel returns HTTP 402 before serving the app's HTML, so browser JavaScript never runs. A second deployment in the same yey10 team is not an independent fallback; the team's deployments are paused together. The Vercel project dashboard URL is not a second application URL.

**Failover is not yet deployed.** No independent working PESO deployment URL was found in the yey10 team's project deployments or the other currently connected Vercel account. A resilient entry point requires an independent host/router and an independently available app/API origin, or moving the project to an eligible active Vercel team. The peso-psi.vercel.app hostname itself cannot be redirected by code inside the paused deployment. Do not claim failover is active until an external entry point and fallback origin are configured and tested.

The Render integration is connected. A local render.yaml now defines a free Singapore web service on the dedicated deploy/render-failover branch, with a same-origin Flutter/NSRP/Express build and an external health-checked failover router. The Render account exposes one workspace named My Workspace; no Render service has been created yet because the workspace must be confirmed. Secret values remain outside Git and must be configured in Render.


## Independent Render backup and failover gateway

The source now includes a Render deployment definition at render.yaml. It is designed as one same-origin Node web service that builds the existing Flutter app and React NSRP/resume workspace, then runs the existing Express API and serves the generated build/web assets. The backup uses the same MongoDB database, Firebase project, and packaged Go matching runtime; it does not create a second database or separate API.

The planned Render service is peso-jobkonek-failover-jlf-2026 in Singapore on the Free plan. Its public entry point will be https://peso-jobkonek-failover-jlf-2026.onrender.com if that service name is available. The service checks both the primary Vercel page and /api/health; it only redirects to Vercel when the site, MongoDB connection, and required adminDevelopmentNotes feature are healthy. Otherwise it serves the Render copy. A session cookie keeps the current browser on the fallback while its Flutter, NSRP, and API requests are in progress. API requests are never redirected.

The required-feature check prevents the gateway from sending users back to an older Vercel build that does not yet contain the Development Notepad. Once the Vercel deployment includes the feature and reports it from /api/health, new browser sessions can automatically return to Vercel.

The Render backup disables automatic public-PDF background re-reading with PESO_SKIP_AUTOMATIC_JOB_SYNC=1; already stored public recruitment data remains available, while the backup avoids duplicating the CPU-heavy scheduled ingestion that contributed to the Vercel team's pause. Manual refresh remains available through the Admin workflow.

Before the first live deploy, configure these server-side values in Render without committing them: a freshly rotated MONGODB_URI, FIREBASE_ADMIN_SERVICE_ACCOUNT_B64, INITIAL_ADMIN_EMAIL, and GEMINI_KEY_ENCRYPTION_SECRET. Render generates independent FILE_LINK_SECRET and PESO_EXPORT_SECRET values. GEMINI_API_KEY is not required when the existing MongoDB managed-key pool is active; the encryption secret must remain identical to the one used for the existing encrypted records. Also allow the Render service's outbound IP addresses in MongoDB Atlas and add the Render hostname to Firebase Authentication's authorized domains.

The Free web service sleeps after 15 minutes without inbound traffic and takes about one minute to wake. Render documents 750 free instance hours per workspace per calendar month. This is a cost-free backup tier, not an always-on production guarantee. The old peso-psi.vercel.app hostname cannot redirect while Vercel returns HTTP 402 before serving application code; once the backup is deployed, users must enter through the new Render URL during the pause. The deploy/render-failover branch has been pushed to GitHub; no Render resource, DNS change, paid plan, or Vercel deployment has been applied yet.


## Production credential discovery and safe Render handoff

The Vercel yey10/peso Production environment has the required database, Firebase Admin, admin-email, file-link, Gemini API, and Gemini encryption variables. These are Vercel Secret-type values. The Vercel API and CLI list their names but explicitly return no decrypted values; Vercel's Secret type is designed not to be readable after saving. Do not try to recover them from deployment logs or expose them through a temporary endpoint.

The local backend/.env MongoDB URI still connects to the existing peso_jobkonek database, but the setup documentation flags the previous URI as exposed in chat. It must not be copied into Render. Create a separate least-privilege MongoDB Atlas database user for Render (readWrite on peso_jobkonek only), or rotate the existing user after all consumers are ready to migrate. Keep the old Vercel credential intact until the new URI is safely configured in Render and Vercel.

A read-only audit confirmed the local Firebase Admin service-account JSON is valid for capstone-4th-year-peso-ai; INITIAL_ADMIN_EMAIL matches the existing MongoDB admin account; and the local GEMINI_KEY_ENCRYPTION_SECRET decrypts both existing encrypted Gemini key records. The MongoDB managed key pool is active with two enabled records; both are currently cooling_down with expired cooldown timestamps and can be retried. No database documents were modified by this audit.

The Render Blueprint generates new FILE_LINK_SECRET and PESO_EXPORT_SECRET values, so they do not need to be copied from Vercel. GEMINI_API_KEY is not required for the Render backup while the MongoDB managed-key pool remains active. The remaining manual Render inputs are MONGODB_URI, FIREBASE_ADMIN_SERVICE_ACCOUNT_B64, INITIAL_ADMIN_EMAIL, and GEMINI_KEY_ENCRYPTION_SECRET.

## Render failover deployment update (2026-11-12)

This section supersedes earlier status notes that described the Render failover as planned or not yet deployed. The failover is now deployed and passed its production smoke checks.

- **Live service:** https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com
- **Render service:** `peso-jobkonek-failover-jlf-2026-tlgb` (`srv-dbqbn6142hec73cvcotg`)
- **Blueprint:** `exs-dbqanl08v5cc739k9jq0`
- **Region / plan:** Singapore / Free
- **Source:** GitHub `Laeanhard03/PESO`, branch `deploy/render-failover`
- **Deployed code commit:** `4687ddb` (`Fix Render React build dependency install`)
- **Health check:** `/healthz`

### Database and credentials

A dedicated Atlas database user, `peso_render_failover`, was created with `readWrite` access scoped to the `peso_jobkonek` database. Existing administrator and `peso_app_user` accounts were not modified. The Render service uses the same existing Atlas cluster and database; no data migration or second database was created.

The service environment is configured with the MongoDB URI, Firebase Admin service-account credential, existing administrator email, Gemini key-encryption secret, and Blueprint-generated file/export secrets. The Render hostname was added to Firebase Authentication's authorized domains.

Render's Singapore shared outbound ranges (`74.220.52.0/24` and `74.220.60.0/24`) were added to the Atlas IP access list. The pre-existing `0.0.0.0/0` rule was deliberately retained because the Vercel Hobby primary still relies on dynamic egress. Consequently, the network allowlist is not yet restrictive; the database account's database-scoped permissions remain the principal access boundary. Revisit this when Vercel can use static/private egress.

### Build correction

The first Render build reached the React bundle step but failed because `NODE_ENV=production` caused npm to omit Vite, which is a build-time devDependency. `scripts/vercel_install_flutter.sh` now runs `npm ci --include=dev --prefix react_workspace`. This preserves the existing package lock and build flow while ensuring build tooling is installed in Render's production build environment.

### Production verification

- Render build and deployment: **successful / live**
- `/healthz`: HTTP 200; database reports ready
- `/api/health`: HTTP 200; `mongoDbConnected=true`, `firebaseTokenVerificationReady=true`, `geminiConfigured=true`, and `adminDevelopmentNotes=true`
- `/` and `/nsrp/`: HTTP 200
- Unauthenticated `/api/jobs` and `/api/admin/users`: HTTP 401 as expected
- Vercel primary `https://peso-psi.vercel.app/`: HTTP 402 at verification time; Render backup root: HTTP 200, confirming the fallback can serve while the primary is unavailable
- React workspace: 17 tests passed; ESLint passed; production NSRP bundle built successfully

The Render Free instance may spin down after inactivity; its first request after sleep can have a cold-start delay. The Vercel primary remains unchanged.

## Independent Vercel primary deployment (2026-11-12)

- Created the independent Vercel project `peso-jobkonek` under the `ferrerajoshlander-1268` Hobby team. Production domain: `https://peso-jobkonek.vercel.app/`; project dashboard: `https://vercel.com/ferrerajoshlander-1268/peso-jobkonek`.
- Connected GitHub `Laeanhard03/PESO` and set `deploy/render-failover` as the Vercel production branch. The deployed source is commit `9dc1718` (`Merge main into Render failover deployment`) in Singapore (`sin1`). Production is public; preview deployments retain Vercel SSO protection.
- The single-project build publishes Flutter at `/`, React NSRP/resume at `/nsrp/` and `/nsrp/resume`, and the Express API through `api/index.mjs` under `/api/*`. The API function is configured for a 300-second maximum duration.
- Verified from the public production domain: `/`, `/nsrp/`, and `/nsrp/resume` return HTTP 200; `/api/health` returns JSON; unauthenticated `/api/jobs` and `/api/admin/users` return HTTP 401.
- **Backend readiness is incomplete:** the latest `/api/health` check reports `mongoDbConnected=false`, `databaseName=null`, and `geminiConfigured=false`. Vercel Production still needs `MONGODB_URI`, `FIREBASE_ADMIN_SERVICE_ACCOUNT_B64`, `INITIAL_ADMIN_EMAIL`, and `GEMINI_KEY_ENCRYPTION_SECRET`. The current environment already contains `FIREBASE_PROJECT_ID`, `MONGODB_DB_NAME`, `PESO_PUBLIC_PDF_OCR_LANGS`, and `CLIENT_ALLOWED_ORIGINS`.
- `FILE_LINK_SECRET` and `PESO_EXPORT_SECRET` were generated as new shared signing secrets and configured in both Vercel Production and Render. Previously issued signed file/export links may need to be regenerated after this coordinated secret rotation.
- Updated Render's `PESO_FAILOVER_PRIMARY_URL` to `https://peso-jobkonek.vercel.app`. The Render gateway redirects new visitors to Vercel only when the primary page, MongoDB-backed `/api/health`, and required `adminDevelopmentNotes` feature are healthy. Otherwise it serves the Render fallback. Use the Render service URL as the independent entry point; a failed Vercel deployment cannot redirect requests that go directly to its own unavailable hostname.
- **Credential safety:** do not reuse the old `backend/.env` MongoDB URI; the previous URI was exposed and must be rotated. Configure a fresh least-privilege Atlas URI for `peso_jobkonek`. The Firebase Admin service-account JSON and Gemini encryption secret were validated locally; transfer them to Vercel through its Production environment settings without pasting secrets into chat.
- **Release gate:** after the remaining Production variables are configured, redeploy Vercel and require `/api/health` to report MongoDB connected and Gemini configured. Then verify that the Render gateway returns HTTP 302 to Vercel when healthy and serves the Render copy when Vercel is unhealthy.

## Vercel environment follow-up (2026-11-12)

- `INITIAL_ADMIN_EMAIL` is now configured in Vercel Production and matches the existing MongoDB admin account.
- `FILE_LINK_SECRET` and `PESO_EXPORT_SECRET` are configured as sensitive Production variables in Vercel and synchronized to Render using the same newly generated values.
- The remaining Vercel Production blockers are exactly: `MONGODB_URI`, `FIREBASE_ADMIN_SERVICE_ACCOUNT_B64`, and `GEMINI_KEY_ENCRYPTION_SECRET`.
- The current Vercel production deployment for commit `bcebfaa` is Ready. Public checks: `/`, `/nsrp/`, `/nsrp/resume`, and `/api/health` return HTTP 200; unauthenticated `/api/jobs` and `/api/admin/users` return HTTP 401.
- Latest Vercel API health remains `mongoDbConnected=false`, `databaseName=null`, `geminiConfigured=false`; Render remains healthy with MongoDB, Gemini, and `adminDevelopmentNotes` enabled. The Render gateway therefore correctly continues to serve the backup until Vercel's database-backed health check passes.

## Vercel primary activation and dual-host recovery (2026-11-12)

This section supersedes the earlier Vercel-pause deployment status for the new **peso-jobkonek** project. The legacy **peso-psi.vercel.app** project remains paused and returned HTTP 402 during the final check. Use the new production hostname below.

### New production primary

- **Primary URL:** https://peso-jobkonek.vercel.app
- **Vercel project:** **peso-jobkonek** (project ID **prj_sgDlHa6OgqMfpIFVKHcMRHhxi7kS**), owner/team **ferrerajoshlander-1268**
- **Production deployment:** **dpl_DPXLeUbUwgmJ8VGjqjFt59fV8HUW** ΓÇö **READY**
- **Deployed source:** GitHub **Laeanhard03/PESO**, branch **deploy/render-failover**, commit **3758dfe81dd8dff3f58692fdae727972d7d73434** (Align Render gateway with Vercel primary)
- **Build:** successful; React NSRP tests 17/17 passed; ESLint passed; Flutter and NSRP production bundles built successfully.

### Production environment and database

- Configured 11 Production environment variables in the new Vercel project. Sensitive values are stored as Vercel secrets and are not recorded in this file.
- Added a dedicated MongoDB Atlas account, **peso_vercel_primary**, with **readWrite** limited to **peso_jobkonek**. The existing **peso_render_failover**, **peso_app_user**, and administrator accounts were not changed.
- Added the server-side Firebase Admin service-account payload for **capstone-4th-year-peso-ai**, the existing 32-byte Gemini key-encryption secret, and **PUBLIC_API_BASE_URL=https://peso-jobkonek.vercel.app**.
- Firebase Authentication authorized domains now include **peso-jobkonek.vercel.app**. The prior eight domains were preserved, including the Render failover and legacy Vercel hostnames.
- Atlas AI-client access was temporarily enabled for provisioning, then restricted again. After a page reload the organization setting reported Off, and ChatGPT/Codex CLI entries showed Restricted. This setting affects user-delegated Atlas App Connections, not the application's Atlas programmatic connection.

### Production smoke checks

- **GET /api/health:** HTTP 200; **mongoDbConnected=true**; **firebaseTokenVerificationReady=true**; **geminiConfigured=true**; **features.adminDevelopmentNotes=true**; database **peso_jobkonek**.
- **/** and **/nsrp/**: HTTP 200.
- Anonymous **/api/jobs**, **/api/admin/users**, and **/api/admin/development-notes**: HTTP 401 (missing_bearer_token) as expected.
- Browser smoke: Flutter view loaded at desktop and mobile widths; the first-visit Privacy Notice / Terms tab dialog rendered; no JavaScript errors or failed network requests. The notice was not accepted by automation.
- Read-only administrator identity check: Firebase account exists, email verified, Google provider present; MongoDB user record exists with matching UID and **role=admin**, and is not disabled/deleted. A separate authenticated production admin-API request check remains pending owner approval; no production applicant or application records were created or changed.

### Failover and known limits

- Render backup remains live at https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com.
- Render **/healthz** and **/api/health**: HTTP 200 with MongoDB, Firebase token verification, Gemini, and **adminDevelopmentNotes** ready.
- With Vercel healthy, Render **/** and **/nsrp/** return HTTP 302 to the new **peso-jobkonek.vercel.app** primary. API and health requests are never redirected. The earlier HTTP 402 outage test verified that Render serves the fallback when the primary is unavailable; the failover-router regression suite passed 9/9 in this final run.
- The legacy **peso-psi.vercel.app** hostname still returns HTTP 402. Do not use it as the new primary URL.
- The Render Free instance can cold-start after inactivity.
- Atlas network access remains broader than ideal because the Vercel Hobby primary uses dynamic egress; the existing **0.0.0.0/0** rule was not changed in this deployment pass. Revisit only when a stable/private egress option is available.
- Existing uncommitted local project work was preserved. This deployment was a redeploy of the recorded Git commit; no Git reset, commit, push, or destructive data operation was performed in this pass.

### Authenticated production administrator acceptance (2026-11-12)

The owner-approved, read-only production acceptance check completed successfully using a temporary Firebase custom token for the existing verified administrator. Firebase Admin verified the exchanged ID token and confirmed its UID matches the existing MongoDB administrator record before any API requests were sent.

All five production GET checks returned HTTP 200 with ok=true and the expected CORS origin (https://peso-jobkonek.vercel.app):

- /api/jobs?limit=1 ΓÇö authenticated job feed returned one record.
- /api/admin/jobs?limit=1 ΓÇö administrator job management returned one record.
- /api/admin/development-notes?limit=1 ΓÇö shared Development Notepad list returned successfully (zero notes at the time of the check).
- /api/admin/users?limit=500 ΓÇö 13 users returned from firebase_auth+mongodb; the existing administrator UID and role=admin were present.
- /api/admin/applications?limit=1 ΓÇö administrator applications read returned one record.

**Result: 5/5 checks passed; zero failures.** The check used GET requests only. It created no applicants, modified no user/job/application records, and did not accept the Privacy Notice on the user's behalf. Temporary Firebase tokens were not written to files or printed.
## Local implementation pass - 2026-11-14 (implementation in progress; checklist intentionally open)

This entry records the local continuation of the shared Admin Development Notepad checklist. It does not replace earlier deployment notes and does not imply a production release.

### Checklist boundary
- Exactly 2 of 14 checklist entries are marked complete: the verified Firebase/MongoDB administrator account and the Admin session-restoration regression fix.
- The remaining 12 entries are implementation work in this pass. They remain unchecked so fellow developers can independently verify the completed implementation afterward, including production acceptance.
- No checklist item is marked complete merely because a local implementation or automated test passed.

### Local changes applied
- Admin dashboard restores an existing Firebase session only after the protected MongoDB Admin API confirms the administrator role.
- Digital NSRP Form 1 follows the September 2020 reference structure and two-page layout, including OFW details, education, vocational training, eligibility, work experience, other skills, certification, and PESO-only referrals.
- Civil status uses a single-select radio group; cellphone input warns on incomplete Philippine mobile numbers; NSRP completion enforces age 18+ in both client and server.
- NSRP signature and date controls are bottom-aligned.
- Email registration and password changes require at least 8 characters, an uppercase letter, and a special character.
- Resume generation requires a verified applicant portrait. The exported applicant resume no longer receives the sample-content warning; a previously verified photo remains usable if a replacement upload fails.
- Admin account list includes Online/Offline presence and refreshes the presence snapshot periodically. Jobseeker sessions send a heartbeat; backend presence is derived from a bounded last-seen window.
- Admin job management supports authenticated JPG/PNG/WEBP company-logo and job-image uploads into private GridFS storage. Images are served publicly only when linked to an active job. Google Photos sharing URLs are rejected.
- Landing and Admin job cards reserve consistent image/content space and use minimum card heights to reduce uneven rows.

### Verification
- Backend npm test: 305/305 passed.
- React NSRP/resume npm test: 25/25 passed; ESLint passed; Vite production build passed.
- Flutter full test suite: 270/270 passed.
- Focused Admin session-restoration tests: 5/5 passed.
- Flutter release web build passed. React output was copied into build/web/nsrp; both build/web/index.html and build/web/nsrp/index.html exist.
- Flutter analyzer: 0 errors, 0 warnings, 104 info-level lint findings remain in the project.
- Vite build emits a non-fatal main JavaScript chunk-size warning (approximately 736 kB before gzip); build completed successfully.

### Peer review and release boundary
- The 12 open checklist entries are being implemented in this pass. They remain unchecked so fellow developers can independently verify the completed work against real accounts, browsers, and deployment targets; they are not delegated implementation tasks.
- No Git commit, push, Vercel deployment, or Render deployment was performed in this pass.
- Production acceptance and failover verification remain pending.

### NSRP reference
- September 2020 NSRP Form 1 reference PDF (LGU-hosted copy): https://aritao.gov.ph/wp-content/uploads/2020/09/NSRP_Form1-2020.pdf


## 2026-11-14 - Implementation continuation after source synchronization

- Fast-forwarded the existing deploy/render-failover branch from 72d6482 to 3758dfe. Preserved the original worktree in a Git stash, restored its changes, and reconciled the overlapping README, status, backend, landing-card, and NSRP-test edits. No local work was discarded; the stash remains retained until final verification.
- Continued the existing 12 open Admin Development Notepad implementation tasks. They remain unchecked for independent developer verification; none are delegated to peers.
- NSRP browser flow passed: 20 required fields initially flagged; all official fields and applicant career basics completed; signature captured; under-18 completion blocked; exact age-18 boundary accepted; two-page PDF downloaded; bridge payload saved; form reopened and prefilled; mobile career selectors retained their values. No browser JavaScript errors.
- Pointer regression passed for mouse and touch: single tap creates signature ink and Clear signature resets the canvas.
- Native keyboard selector regression passed at 1260px, 510px, and 390px. The desktop flow downloaded NSRP_Form1.pdf after all official fields and signature were completed.
- Fixed the resume photo gate: PDF export is now disabled until a verified portrait is available, while a previously verified photo remains usable if a replacement upload fails. The button exposes the photo requirement through aria-describedby.
- Fixed Change Password validation so the account dialog enforces the same shared 8-character, uppercase, and special-character rule as registration and AuthService. The dialog now explains the rule and separately reports missing current password or mismatched confirmation.
- Resume browser check passed: registered first/last name and email prefill correctly, export stays disabled without a verified photo, the old sample-name warning is absent, and no JavaScript errors occur.
- Backend suite: 325/325 passed. React/NSRP/resume: 25/25 passed; ESLint and Vite production build passed. Flutter suite: 287/287 passed.
- Flutter analyze --no-fatal-infos passed with 105 info-level lint findings and no warnings or errors.
- Flutter release web build passed. The latest React workspace bundle is copied into build/web/nsrp; the Flutter root and NSRP workspace indexes are present.
- Vite reports a non-fatal main JavaScript chunk of approximately 733 kB before gzip. Build succeeds.
- Read the new Admin Development Notepad report `bug fixes ilaya` and its attached mobile screenshot. Implemented both unchecked items locally: saved-document cards now use a stacked mobile layout and horizontal tablet/desktop layout with wrapped filenames/actions; shared header pills now wrap safely; validated Go Mini-AI role-attributed field-similarity scores are displayed as percentages with a non-hiring-probability explanation. Added regression coverage at 320, 360, 390, 560, 768 and 1366 logical pixels, plus score-evidence gating tests. The new note's two checkboxes and status were not changed.
- No Git commit, push, Vercel deployment, or Render deployment was performed.

## 2026-11-14 - Deployment result and acceptance boundary

- Commit e30a5b2 was pushed to deploy/render-failover. Vercel production is READY on e30a5b2; live API health, public jobs, and the /nsrp/ workspace returned HTTP 200. The deployed Flutter bundle includes the new field-similarity percentage, admin presence, job/company image upload controls, and strong password policy. The deployed React bundle includes the September 2020 NSRP title and the verified-photo resume gate, with the legacy sample-name warning absent.
- Render failover remains healthy but is still running 9dc1718. Its service reports auto-deploy on commit, but no Render deployment event appeared after the push. The current failover health endpoints return HTTP 200; code synchronization and production acceptance remain open until Render runs e30a5b2. No manual redeploy was forced.
- Read-only administrator audit: 7 distinct administrator emails all resolve to verified Firebase Auth accounts; the requested marcelinoedward4@gmail.com account is already a verified Google administrator. MongoDB has one additional stale profile with an old UID duplicating an active admin email; no user records were modified.
- The original Admin Development Notepad remains 2/14 completed and 12/14 unchecked. The new bug fixes ilaya note still has both items unchecked. No Notepad note, checkbox, or status field was changed.
- Agent 1 MCP server and primary tunnel client are running and health-checked on ports 8765 and 8766 respectively.

## 2026-11-14 - Render failover synchronized and production smoke-tested

This entry supersedes the immediately preceding Render-stale deployment note. It does not change any Admin Development Notepad checklist status.

- Vercel primary and Render failover are both deployed from branch deploy/render-failover at commit 4939dd63e7f6882040482ec18b1771cb5eda1abd. Vercel production deployment dpl_35K5vUWkfG41GEynUB9EGZsHLvCe is READY. Render deployment dep-dbrqrbbl550s73eiirdg is LIVE.
- Render initially did not auto-deploy after the branch push. After verifying the branch, commit and service configuration, a manual deployment was started because no automatic deployment had been created. Render checked out commit 4939dd63e7f6882040482ec18b1771cb5eda1abd, built successfully, and activated the new service instance.
- Both public production hosts returned HTTP 200 for /api/health (MongoDB connected to peso_jobkonek), /api/public/jobs (30 jobs), and /nsrp/. Render /healthz also returned HTTP 200.
- Production asset inspection on BOTH Vercel and Render confirmed: field-similarity percentage UI, Online/Offline Admin presence, job image upload, company logo upload, strong password policy, September 2020 NSRP Form 1 title, verified-resume-photo gate and accessible requirement text; legacy sample-name warning absent.
- Render build verification: Flutter web compilation passed; NSRP export guard confirmed exactly two original sheets; React node test suite 25/25 passed; ESLint passed; Vite production build passed. Non-fatal warnings: Vite's main JavaScript chunk is 733.35 kB before gzip; npm audit reported one low-severity vulnerability in the installed frontend dependencies. No automatic dependency upgrade was applied.
- Local full verification remains backend 325/325, React 25/25, Flutter 287/287; Flutter analyze --no-fatal-infos passed with 105 info-level findings and zero warnings/errors.
- Agent 1 MCP server is authenticated and healthy on 127.0.0.1:8765; primary tunnel client/UI is healthy on 127.0.0.1:8766.
- The original Admin Development Notepad remains 2/14 completed and 12/14 unchecked. The additional bug note bug fixes ilaya remains open with both of its items unchecked. No note, checklist item, or status field was changed.
- The 11 feature implementation items and both additional bug items have been implemented and deployed. The read-only seven-admin production API access matrix has since passed on both hosts using ephemeral custom-token sessions for the existing UIDs. Independent peer acceptance of real human sign-in and role persistence remains a separate open checklist item; no identity records were changed.
- Requested administrator marcelinoedward4@gmail.com is already an enabled, verified Google administrator. Read-only audit found 7 distinct verified/enabled admin identities across 8 MongoDB admin profiles; one duplicate old-UID profile was left untouched.
- Git deployment commit 4939dd6 is live on both hosts. The original local worktree stash remains retained; unrelated untracked local files were not staged. README and SYSTEM_STATUS have been extended locally after deployment; this status addendum is not committed/pushed.


## 2026-11-14 - Backend dependency security patch

- Updated the backend lockfile's transitive fast-xml-parser dependency from 5.11.2 to 5.12.1 through npm audit fix. The backend manifest was unchanged; the package tree was checked and the backend suite passed 325/325. npm audit now reports zero vulnerabilities.
- Commit 2813b528f3de053b1323b88073b2f79f873c3c3f (Patch low-severity XML parser dependency) was pushed to deploy/render-failover.
- Vercel production deployment dpl_9t54Qphx8vX9KeFyw4j6tjEuCZmg is READY on this commit.
- Render deployment dep-dbrqvoei0phs73b8bdv0 is LIVE on this commit and passed its Flutter web compilation, NSRP two-sheet build guard, React tests and npm audit (zero vulnerabilities). It is the sole new Render deployment for this commit; the prior deployment was deactivated after the update.
- Final public smoke tests after the dependency patch: both Vercel and Render returned HTTP 200 for /api/health (MongoDB connected to peso_jobkonek), /api/public/jobs (30 jobs), and /nsrp/.
- Production Admin access matrix passed for all 7 distinct administrator identities on BOTH Vercel and Render: 7/7 verified/enabled Firebase accounts; 7/7 custom-token exchanges; 7/7 ID-token UID claims matched; 7/7 `/api/profile` responses returned the matching UID and `admin` role; 7/7 protected `/api/admin/development-notes` requests were authorized on each host. The first QA attempt was a false negative because the Firebase `signInWithCustomToken` REST response does not return `localId`; the corrected reusable QA script validates the ID token's `user_id`/`sub` claim instead. Tokens were ephemeral and never logged or persisted; all seven sign-ins returned isNewUser=false, no Firebase accounts were created, and no user records changed.
- Original checklist remains 2/14 complete, 12/14 unchecked. Additional bug note bug fixes ilaya remains 0/2 complete. No note/checklist/status field was modified.


## 2026-11-14 - Final production verification and Admin QA harness correction

- Corrected backend/scripts/qa_live_authenticated_api.mjs. Firebase signInWithCustomToken's REST response does not include localId; the QA harness now validates the returned ID token's user_id/sub claim against the Firebase Admin UID, then exercises both /api/profile and the protected /api/admin/development-notes endpoint on both production hosts.
- The corrected read-only production access matrix passed: 7/7 distinct administrator identities verified/enabled, 7/7 token exchanges succeeded, 7/7 token UID claims matched, 7/7 profile responses confirmed matching UID plus role=admin, and 7/7 protected Admin endpoint requests were authorized on BOTH Vercel and Render. No tokens were persisted or logged; no user records changed.
- Admin UID reconciliation: all 7 distinct administrator emails have at least one MongoDB profile matching the Firebase Auth UID; all are verified and enabled. One extra duplicate old-UID profile remains untouched. marcelinoedward4@gmail.com is an active verified Google administrator.
- Vercel deployment dpl_9t54Qphx8vX9KeFyw4j6tjEuCZmg is READY on commit 2813b528f3de053b1323b88073b2f79f873c3c3f. Render deployment dep-dbrqvoei0phs73b8bdv0 is LIVE on the same commit.
- Both production hosts returned HTTP 200 for /api/health with MongoDB connected to peso_jobkonek, /api/public/jobs with 30 jobs, and /nsrp/. Both deployed Flutter bundles contain field-similarity percentage UI, admin Online/Offline presence, job/company image upload controls, and strong-password policy. Both deployed React bundles contain the September 2020 NSRP Form 1 and verified-resume-photo gate; the legacy sample-name warning is absent.
- Backend transitive fast-xml-parser is patched to 5.12.1; npm audit reports zero vulnerabilities. Backend tests 325/325; React tests 25/25; Flutter tests 287/287. ESLint passed. flutter analyze --no-fatal-infos passed with 105 info-level findings, zero warnings/errors. Flutter web and Vite release builds passed.
- Known non-fatal build note: Vite's main JavaScript chunk is 733.35 kB before gzip. No broad dependency upgrade was applied.
- Agent 1 MCP server remains authenticated/healthy on 127.0.0.1:8765; primary tunnel UI remains HTTP 200 on 127.0.0.1:8766.
- Original Admin Development Notepad checklist remains 2/14 completed, 12/14 unchecked. Additional bug note bug fixes ilaya remains 0/2 completed. No checklist item, note status, or bug checkbox was changed.
- All 11 original feature implementations and both additional bug fixes are deployed to both production environments. The remaining 12 original checklist entries and 2 new bug entries are left unchecked for independent peer verification.


## 2026-11-14 - Enhanced read-only Admin production matrix (final)

- Re-ran the corrected QA harness after strengthening it to verify every returned Firebase ID token cryptographically with Firebase Admin SDK (`verifyIdToken(..., true)`), including revocation/disabled-account checks, rather than decoding JWT claims only.
- Result: exit code 0. All 7 distinct admin identities were verified/enabled in Firebase; all 7 matched a MongoDB profile with the same UID and `role=admin`; all 7 ephemeral custom-token exchanges succeeded; all 7 ID tokens passed signature/revocation verification and matched the expected UID/email; `isNewUser` was false for all 7 (zero new Firebase accounts).
- BOTH production hosts passed all 7 `/api/profile` role/UID checks and all 7 protected `/api/admin/development-notes?limit=1` GET requests. CORS OPTIONS preflight passed on each host (HTTP 204, exact allowed origin, credentials, GET method and Authorization header); CORS response headers passed for all 7 profile responses and all 7 protected Admin responses per host. Failures: 0.
- The run performed read-only MongoDB queries, Firebase token exchange/verification, CORS preflight, and authenticated GET requests only. No account/profile/Notepad data was modified; no token was logged or persisted.
- `backend/scripts/qa_live_authenticated_api.mjs` is a tracked test-only harness; it is not invoked by the application runtime and does not change production authentication behavior. At this checkpoint Vercel had already deployed commit 3430c4847af4e3fc009ebb7624074eec0a0bea78, while Render was still running commit 2813b528f3de053b1323b88073b2f79f873c3c3f. The enhanced harness and aligned release record are included in the follow-up commit.
- This verifies API authorization for test sessions representing the existing admin UIDs. It does not replace the separate peer acceptance requirement for each administrator to sign in interactively with their own credentials. Admin Notepad checklist remains 2/14 complete; `bug fixes ilaya` remains 0/2 complete. No checklist state was changed.

## 2026-11-14 - Shared green surface texture treatment

- Added `lib/peso_ui/Reusable_Designs/peso_green_texture.dart`, a shared Flutter CustomPainter overlay with three calibrated tones: dark, brand, and pale. The pattern combines low-contrast organic contour rings and sparse micro-grain; it uses no raster assets, animation, blur, or pointer interception.
- Applied the texture to the shared jobseeker page header, public landing hero and jobs introduction, public PESO services section, scrolled navigation bars, login/registration backdrop, admin verification backdrop and sidebar, privacy-notice header, AI onboarding ambience/orb, job-feed search panel, account profile panel, outcomes cards, and readiness recommendation panels.
- Preserved the existing PESO green palette, typography, logos, control labels, content, and responsive layouts. Rounded surfaces clip the texture to their existing edges; interactive controls remain tappable.
- Added `test/peso_green_texture_test.dart` to verify all three tones, disabled rendering, and button hit testing through the overlay.
- Verification: Flutter tests 289/289 passed; `flutter analyze --no-fatal-infos --no-pub` exited successfully with 105 existing info-level lint findings and zero warnings/errors. Desktop (1440px) and mobile (390px) local browser previews returned HTTP 200 with no JavaScript errors.
- Release build: pinned Flutter 3.47.1 web build passed. React NSRP workspace tests 25/25 passed, ESLint passed, and Vite production build passed with the required `/nsrp/` asset base. `build/web/index.html` and `build/web/nsrp/index.html` are present.
- The pre-change production baseline is Vercel deployment `dpl_3G7fzRAdLoM3Duz5v2sFHyAiKh1W` and Render deployment `dep-dbrrphe1egvs73c2mjc0`, both on commit `f49b057`. The texture changes are locally verified and awaiting the release push.

## 2026-11-14 - Production release confirmation

- Supersedes the earlier awaiting-push note: commit `e6f5f6d99ac88e43139269d778a8c3c00b5b1c4b` is on `deploy/render-failover`. Vercel production deployment `dpl_EApfNH5tWeyWcsh9qRNJXMvNvoRT` is **READY** and owns `https://peso-jobkonek.vercel.app`.
- Live production smoke checks: `/` HTTP 200; `/api/health` HTTP 200 with MongoDB, Firebase token verification, and Gemini ready; `/api/public/jobs` HTTP 200; `/nsrp/` HTTP 200 with `/nsrp/assets/` references. Playwright desktop/mobile checks recorded zero JavaScript errors and zero failed requests.
- Render failover `srv-dbqbn6142hec73cvcotg` remains healthy: `/healthz` and `/api/health` return HTTP 200, and `/` redirects to the healthy Vercel primary. It is still on `f49b057`; despite `autoDeploy=yes` on `deploy/render-failover`, no Render build/deploy event for `e6f5f6d` appeared after the push. The failover UI therefore remains on its previous build if the primary becomes unavailable; no manual deploy was forced while auto-deploy is enabled.

## 2026-11-14 - NSRP date/dropdown and registration login follow-up

- Fixed the NSRP saved-form date issue: the manually typed DOB fallback is now explicitly identified as a fallback, excluded from schema-v2 draft/completion entries, and removed from the PDF clone. The PDF text replacement also preserves the source field's text alignment, borders, padding, and typography so signature/date values stay aligned on the official line.
- Added `controlSchemaVersion: 2` to new NSRP drafts and completed form data. Legacy entries without a version restore using their original control ordering (including the old DOB fallback), preventing previously saved drafts from shifting fields after this change.
- Hardened all five controlled NSRP dropdowns (Sex, Religion, Highest education, Work experience status, Skills stage) to commit on the first native `input` event as well as the normal `change` event. State updates are idempotent.
- Clarified registration sign-in behavior: Firebase `createUserWithEmailAndPassword` already signs the new account in; the verification screen now says the session is active, labels the action `Verify and continue`, and provides `Go to login instead` (signs out cleanly, then opens the login view). Email verification remains mandatory before workspace access; no security gate was removed.
- Added regression tests: React/NSRP suite 27/27; ESLint clean; Vite production build passed. Playwright input-only dropdown events passed at 390px, 510px and 1250px. Production-build PDF E2E passed: one canonical DOB entry (`1988-03-14`), one signature date (`2026-11-14`), schema v2, valid two-page PDF, zero browser errors. PDF visual inspection confirmed one DOB and aligned signature date.
- Flutter: full suite 290/290 passed; targeted login tests 3/3 passed; analyzer completed with 0 warnings/errors and 105 existing info-level lint findings. Backend `npm run check`: 325/325 passed. Flutter release web build and `/nsrp/` asset bundle both built and validated.
- The code and verification are complete locally. Production release and Admin Development Notepad closure are the remaining steps.

## 2026-11-14 - Resume photo upload and completion guards

- Raised the React resume-builder JPG/PNG upload ceiling from 2 MB to 5 MiB. The original image is still checked locally for exactly one clear, prominent face before any conversion.
- Accepted images are resized to a maximum 1600 px edge and JPEG-encoded locally with `canvas.toBlob()` until the stored image is at most 1.9 MB. This keeps the base64 draft data URI below the 3 MB encrypted-draft bridge limit; saved drafts remain compatible and revalidate on restore. A failed replacement keeps the previous verified photo.
- Resume generation remains blocked without a verified photo. Highest education, work-experience status, and skills/readiness selection are also validated before PDF generation; explicit `No formal schooling` and `No previous work experience` choices remain valid applicant answers.
- Verification: React tests 30/30; ESLint clean; Vite production build passed. Real-browser test accepted a 3,717,424-byte JPG, optimized it to 1,273,405 bytes at 1600x1152, and kept its data URI at 1,697,899 characters (below 3,000,000). Production-build resume route checks passed at 390px and 1250px; export remained disabled without a verified photo and education was required.
- Admin Development Notepad: registration login checklist 1/1 completed (`implemented`); NSRP date/dropdown checklist 2/2 completed (`fixed`). The resume-photo and resume-education notes are ready to close after production deployment verification. The IT Admin Salary removal item remains pending explicit confirmation of the exact financial record and deletion scope.
- Deployment: release commit and Vercel/Render production verification pending.

## 2026-11-14 - Production release verification and Admin checklist closure

- Release commit `48bd88dc8b50693d72a709ab0ee97472f8c3f375` is deployed: Vercel production is READY and the Render Singapore failover deployment is LIVE.
- Both production hosts passed direct resume-route checks at 390 px and 1250 px: no-photo resume export remains disabled, education remains required, and the 5 MB upload guidance is present. Both hosts also passed first-event NSRP dropdown checks, registration/login UI bundle checks, API health (MongoDB connected), and public jobs endpoint checks.
- Admin Development Notepad verified: main requested-upgrades checklist 14/14 implemented; `bug fixes ilaya` 2/2 fixed; `login` 1/1 implemented; `bug fixes` 2/2 fixed; `CANT UPLOAD ANY PHOTOS IN RESUME` 1/1 fixed; `RESUME PROCESS WITHOUT ANY UPLOAD PHOTOS` 1/1 fixed.
- Only remaining unchecked Admin item is `IT ADMIN SALARY` / `REMOVE MUNAYONG SALARY`. It remains open because it targets an individual salary record; confirm whether the row should be permanently deleted or only hidden/archived before any financial-data mutation.

## 2026-11-14 - Gemini profile extraction, key rotation, and matching timeout fix

- Production diagnostics confirmed the managed Gemini key pool is active with four enabled keys and no active model-quota record. Two keys last passed the small connectivity test; two last failed with a transient upstream error. All four remain enabled because transient failures do not prove invalid credentials.
- Vercel recorded an authenticated POST /api/ai/profile function that reached the 300-second serverless timeout. The previous rotator allowed a fresh 180-second profile-extraction attempt after the first attempt had already consumed most of its 210-second budget; the provider call itself did not receive the remaining deadline. The request could therefore outlive the intended budget and be killed by Vercel.
- Fix: the Gemini provider accepts a request-scoped timeout that can only shorten its operation ceiling. The rotator now passes the remaining budget to each provider call, reserves a 3-second finalization buffer, and shares one deadline across primary/fallback model work. Default attempt ceiling increased from three to four distinct keys so the current four-key pool can be reached when earlier failures are fast.
- Quota safety is unchanged: HTTP 429 / RESOURCE_EXHAUSTED still stops key rotation because Gemini RPM/TPM/RPD limits are project-scoped, not key-scoped. No cross-key quota bypass was introduced.
- The matching flow remains: authenticated Gemini extraction persists verified profile evidence, then best-effort Go Mini-AI matching is saved. The separate GET /api/ai/job-recommendations endpoint can also recompute Go matches from saved NSRP/resume evidence without calling Gemini.
- Vercel production currently has no GEMINI_FALLBACK_MODEL configured. No fallback model was enabled automatically because model choice changes latency, quality, and usage.
- Verification: backend npm run check passed, 328/328 tests; Node syntax checks passed. Added regression coverage for four-key failover, bounded sequential provider timeouts, request-scoped AbortSignal handling, and persistence of post-extraction Go matching status.
- Release status at this checkpoint: code/tests complete; production deployment and post-deploy smoke checks pending. No live Gemini request was issued during diagnostics; provider usage was not consumed by the read-only checks.

## 2026-11-14 - Gemini release FINALIZED on both production hosts

- Render deployment dep-dbs14vek1f9s7380cv9g is LIVE on commit 5720e945c0dcf6444ef6309c5138c1524149e535 (branch deploy/render-failover). The Render build completed successfully, the app connected to MongoDB, and the service announced itself live.
- Vercel deployment dpl_CdL9zrdL83T6hQYFpa7ZQdfMx6HY is READY on the same commit. Both primary and failover now run the same Gemini key-rotation release.
- Render production smoke passed: /healthz, /api/health, /api/public/jobs?limit=1, /nsrp/ returned HTTP 200. Health reports MongoDB connected, Firebase token verification ready, Gemini configured. Protected unauthenticated /api/ai/profile, /api/ai/job-recommendations, /api/admin/gemini-keys correctly returned HTTP 401.
- Render browser regression passed at 390px and 1250px: all five NSRP dropdowns update on the first input event. Resume export remains disabled without a verified photo, education is required, 5 MB photo guidance is visible. Registration login UI includes the auto-sign-in explanation, Verify and continue, and Go to login instead.
- Vercel had already passed the equivalent smoke checks and production readiness checks on the same commit.
- The remote Render build executed the NSRP/resume suite: 30/30 passed, then ESLint and Vite production build passed; Flutter web release build and deployment packaging completed successfully.
- No real applicant profile was submitted to Gemini during release verification; no production applicant records were changed. Real full-size Gemini extraction remains to be confirmed using a controlled synthetic/test applicant, without overwriting a real applicant profile.
- This final note supersedes the earlier deployment pending entry above.



## 2026-11-14 - Resume builder selection and large resume scan repair

- React Resume Builder career fields now track applicant interaction for the current editing session. A delayed Flutter draft restore fills untouched fields only and cannot replace education, work-experience, skills-stage or skills values the applicant has already selected/entered.
- Native education, work-experience and skills-stage selections commit through both React input/change handlers. Choosing the new-entrant path clears stale optional skills and prevents a later draft restore from silently bringing those skills back.
- Large resume files no longer have to fit inside one Vercel Function JSON request. Vercel Functions cap request and response bodies at 4.5 MB; the upload client now keeps small files on the existing direct endpoint and transfers larger files as authenticated 1 MiB chunks (up to three concurrent requests, with transient retry) into the same private MongoDB GridFS bucket. See Vercel's [Function payload limit](https://vercel.com/docs/errors/function_payload_too_large).
- Chunk upload sessions are UID-scoped, validate MIME/size/index/decoded-byte length, expire after 30 minutes, and retain a short-lived completion reference so a lost HTTP acknowledgement can be retried without duplicating the stored document. Both session and chunk records have TTL cleanup indexes.
- Gemini extraction accepts owner-checked GridFS artifact IDs. The backend verifies the Firebase UID, resume_upload category, MIME type and file size before reading bytes and passing the original file to the existing Gemini key rotator. NSRP PDFs and template-filled resume-builder PDFs remain excluded from Gemini file attachments.
- Registration now reuses the already uploaded GridFS ID for the preview and final AI-processing stage, avoiding a second full resume upload. If the early preview upload fails but the final document save succeeds, AIProcessingScreen now attaches the returned GridFS ID before extraction and preserves it for retry. User-profile resume replacement also passes the stored artifact ID into extraction.
- Regression coverage: React late-prefill helper tests; authenticated chunked upload tests for anonymous rejection, 20 MB boundary, incomplete sessions, out-of-order chunk assembly, owner isolation, GridFS persistence, Gemini handoff and idempotent completion/cleanup. Browser QA at 390px and 1250px confirms single-selection persistence across delayed draft restoration and prevents stale optional skills from reappearing.
- Local release validation: backend 330/330 tests; React 33/33 tests; ESLint passed; Vite production build passed; Flutter 291/291 tests; Flutter analyzer exited 0 with 104 info-level findings and no warnings/errors.

## 2026-11-14 - Resume document camera capture, OCR and verified matching

- Added a live camera preview/capture dialog for resume pages using the Flutter camera plugin. The web camera path uses the browser camera stream on HTTPS, prefers the rear camera when available, requests no audio, and provides permission/retry feedback. Camera hardware is optional; existing PDF/JPG/PNG file selection remains available for multi-page documents and devices without a camera.
- Captured JPG/PNG pages enter the same authenticated `resume_upload` artifact pipeline as selected files. Existing 20 MB artifact limit and chunked GridFS upload remain in effect.
- Added server-side Tesseract OCR for resume JPEG/PNG pages, using the existing public-PDF trained-data cache and `eng+fil` language configuration. Images are bounded to 48 MP source pixels, resized to a maximum 2,800 px edge / 8 MP, normalized to JPEG quality 90, and considered readable only at confidence >=65 with at least 24 text characters. Up to eight pages are OCR-processed per request.
- Gemini receives normalized JPEGs within a 14 MiB aggregate visual-image budget plus independent OCR text. If a page exceeds the visual budget, its OCR transcription remains available to Gemini; unreadable/low-confidence claims are not promoted into matching evidence.
- `verifyGeminiFacts` now checks Gemini skills, education, certifications, title and occupation evidence against applicant-entered form text plus readable OCR text. `aiMatchingExtraction.sourceEvidenceTypes` records `applicant_form_text` and/or `resume_image_ocr`; OCR status, readable page count, confidence, text length and visual-image count are stored without persisting raw OCR transcription. Empty/low-confidence evidence remains `needs_review`.
- Flutter surfaces a scan result after the resume preview and warns when photo text cannot be independently verified. The final onboarding pass repeats OCR and persists the verified evidence before best-effort Go matching.
- Privacy notice version updated to `prototype-2026-11-14` to disclose server-side OCR, Gemini image/text processing and low-confidence review. iOS camera/microphone usage descriptions were added; Android camera hardware is declared optional.
- Verification: backend `npm run check` 337/337; Flutter tests 291/291; Flutter analyzer exit 0 with 104 info-level findings and no warnings/errors; Flutter web release build passed. Actual synthetic image OCR returned 93% confidence and a 194,526-byte normalized JPEG; Data Entry, MS Excel and Office Administration were recognized. A low-confidence/incorrect certificate transcription was not treated as verified evidence.
- Production deployment and live smoke verification pending.

## 2026-11-14 - Firebase verification-email device rate-limit fix

- Screenshot diagnosis: Firebase Auth returned `auth/too-many-requests` with the explicit device-level unusual-activity block. This is Firebase Authentication abuse protection, not a Gemini, OCR, or MongoDB failure. The account is created and remains signed in; the existing verification link can still be used, and `Verify and continue` only reloads the verification state.
- Root cause in the app: registration correctly sends one initial verification email, but `_resendVerificationEmail()` did not set `_verificationBusy` before the network call and had no cooldown. Rapid taps could issue overlapping Firebase `sendEmailVerification()` calls. The UI also exposed the raw Firebase error.
- Fix: added `EmailVerificationThrottle` with a 60-second normal device-wide interval, single-flight protection, and a 15-minute local backoff after Firebase `too-many-requests`. The deadline is persisted through `SharedPreferencesAsync` (native preferences / browser local storage) so reloads and other tabs on the same origin observe it. Storage failures fall back to an in-memory guard.
- `AuthService.sendEmailVerification()` is now the single throttled path for email registration, Google registration fallback, and resend. The verification screen loads and displays a live resend countdown, disables the button while sending/cooling down, and maps Firebase rate-limit/network errors to clear guidance. Successful verification clears the local cooldown; checking verification never sends another email.
- Existing account/session behavior is preserved: failure to send the email does not delete the account or sign the applicant out. Applicants can use an earlier inbox link and then select Verify and continue.
- Verification: full Flutter suite 300/300; focused auth/throttle suite 13/13; targeted Dart analysis exit 0 with only existing info-level findings in `auth_service.dart`; full analyzer and web release build are being checked before deployment.
- Important limitation: app code cannot clear Firebase's already-active device/IP abuse block. If no earlier verification link arrived, the applicant must wait for Firebase to lift it; the new cooldown prevents the app from repeatedly hitting the same block.

## Render GitHub auto-deploy and Flutter compilation

The independent Render backup is linked directly to `https://github.com/Laeanhard03/PESO`, branch `deploy/render-failover`, and uses the same Git commit as the Vercel production release. Its Blueprint (`exs-dbqanl08v5cc739k9jq0`) has `autoSync: true`; the web service (`srv-dbqbn6142hec73cvcotg`) has `autoDeployTrigger: commit`. The service's root directory is the repository root.

Every qualifying push should run `bash scripts/vercel_install_flutter.sh && bash scripts/vercel_build_flutter.sh`, which pins Flutter 3.47.1, resolves Flutter packages, installs React/Vite and backend Node dependencies, builds the Flutter web app, builds the embedded NSRP/resume screens, and then starts the Node/Express API. Health check: `/healthz`. Start command remains `cd backend && CLIENT_ALLOWED_ORIGINS="https://$RENDER_EXTERNAL_HOSTNAME" PUBLIC_API_BASE_URL="https://$RENDER_EXTERNAL_HOSTNAME" npm start`.

If a GitHub push is missing from Render's Deploys history even though both auto-deploy settings are enabled, inspect Render's GitHub App installation and the service's Git Credentials. Confirm the Render app is authorized for `Laeanhard03/PESO` and that the service creator still has repository access. Render documents these as causes of missing GitHub-triggered deploys. Do not create a duplicate service or change the database/secret environment to repair a webhook.

Verified on 2026-11-15: service settings and Blueprint both point to the correct branch and enable commit deploys; the Blueprint plan reports `no_changes`; no Render event was recorded for commit `f4d74c8` until a manual recovery deploy was requested. Manual recovery deploy `dep-dbse328n74is739jp3eg` is building commit `f4d74c80dc02373e665ba026198e22515160a0ca`. Automatic GitHub event delivery still requires a fresh push smoke test; if it does not start a deploy, reconnect the Render GitHub App in Render's Git Credentials / GitHub integration.

## Render GitHub auto-deploy verification result (2026-11-15)

The recovery deploy for `f4d74c80dc02373e665ba026198e22515160a0ca` completed successfully as Render deploy `dep-dbse328n74is739jp3eg` and is now **LIVE**. Build logs confirm the Render GitHub repository clone, checkout of `deploy/render-failover`, Flutter 3.47.1, Flutter package resolution, React/backend dependency installation, and successful build. Runtime logs confirm MongoDB connected to `peso_jobkonek`, the Express API listening on `0.0.0.0:10000`, and Render reporting the service live.

Automatic GitHub delivery is **not yet repaired**. A subsequent documentation-only commit `1bc98d4e08829c6c0c79c2650833af583a6a7924` was pushed to the same branch. Vercel immediately created a production build for that exact SHA, but Render created no deploy or build event and remained on `f4d74c8`. The Render service settings still report `autoDeployTrigger: commit`, and the Blueprint reports `autoSync: true`; toggling Blueprint autoSync off/on did not restore delivery. The Blueprint plan reports `no_changes` and its status remains `error` from its earlier failed sync.

This isolates the remaining fault to Render's GitHub App / service Git Credentials integration rather than the Flutter build command or branch configuration. Render's troubleshooting guidance is to confirm the Render GitHub App installation includes `Laeanhard03/PESO` and that the service creator retains repository access. Reconnect/authorize the Render GitHub App at `https://github.com/apps/render/installations/new`, selecting the `Laeanhard03/PESO` repository. After that authorization, manually deploy the current branch head if necessary, then verify the next GitHub push starts a Render build without using the manual deploy endpoint.

## Render GitHub push verification (2026-11-15)

The user re-authorized the Render GitHub App for the `Laeanhard03/PESO` repository. The Render service was manually synchronized to commit `5de5ed7a0eed6d075f758a2a0e2f1e8b8fe285ef`; its Flutter 3.47.1 web compilation succeeded, the React/NSRP suite passed 33/33, ESLint completed without reported errors, Vite built the `/nsrp/` bundle, and the service health endpoint returned `{"ok":true,"service":"peso-jobkonek","database":"ready"}`. Render reported deploy `dep-dbse5loae00c73es6470` as `live`.

A post-authorization GitHub push is now being sent to verify that Render's GitHub App integration starts a deployment automatically, without calling the manual deploy endpoint. The branch remains `deploy/render-failover`; service auto-deploy is `yes` / `commit`; Blueprint auto-sync is `true`.

## Render GitHub auto-deploy verified (2026-11-15)

The Render GitHub App repository authorization is restored and push-based deployments are now verified. After authorization, commit `e315d9b9304f32e8f3a5d184fea71c4da487219a` was pushed to `deploy/render-failover`. Without a manual deploy request, Render created deploy `dep-dbse76h5efls73emrsgg` with trigger `new_commit`, cloned the same GitHub repository, checked out that exact SHA, compiled Flutter 3.47.1, passed the React/NSRP tests (33/33), completed ESLint, built the Vite `/nsrp/` bundle, and deployed successfully to **LIVE**. The same commit also produced a Vercel production deployment in **READY** state.

### Verified Render production checks

- `GET /healthz` -> HTTP 200, `{ "ok": true, "service": "peso-jobkonek", "database": "ready" }`.
- `GET /api/health` -> HTTP 200.
- `GET /` (Flutter) -> HTTP 200.
- `GET /nsrp/` (embedded React NSRP/resume workspace) -> HTTP 200.
- Runtime logs confirm MongoDB `peso_jobkonek` connected and Express API listening on `0.0.0.0:10000`.

### Permanent automatic deployment configuration

- Git repository: `https://github.com/Laeanhard03/PESO`.
- Branch: `deploy/render-failover`.
- Render service auto-deploy: `yes`, trigger `commit`, root directory `/`.
- Render Blueprint auto-sync: `true`, path `render.yaml`, same branch/repository.
- Build command: `bash scripts/vercel_install_flutter.sh && bash scripts/vercel_build_flutter.sh`.
- Runtime command: `cd backend && CLIENT_ALLOWED_ORIGINS="https://$RENDER_EXTERNAL_HOSTNAME" PUBLIC_API_BASE_URL="https://$RENDER_EXTERNAL_HOSTNAME" npm start`.
- Build includes the pinned Flutter SDK, Flutter Web app, embedded NSRP/resume React/Vite app, and backend Node dependencies; it starts the existing Express/MongoDB service after build.

**Result:** a GitHub push now starts builds automatically on both Vercel and Render. No routine manual Render deploy is required. Keep this Render service as the Singapore backup; do not create a duplicate service or separate database.

## 2026-11-15 - Public Jobs card row alignment regression

- The supplied screenshot showed cards in the same public Jobs row with unequal heights, misaligned bottom edges, and `View and apply` actions at different vertical positions.
- Added reusable `EqualHeightCardGrid` to `lib/peso_ui/Reusable_Designs/responsive_layout.dart`. It gives cards fixed column widths, measures each row's tallest card, and stretches sibling cards to the same height. The Landing page now uses this helper instead of flex-based `Expanded` children inside `IntrinsicHeight`; each row keeps its own content-driven height.
- Changed the tag-chip area from a fixed 42 px height to a 42 px minimum so wrapped chips expand the card instead of being clipped. The existing card `spaceBetween` layout now keeps every action at the shared bottom baseline.
- Added a regression widget test in `test/peso_featured_listing_layout_test.dart` for equal same-row card dimensions, bottom-aligned actions, and independent heights between rows.
- Local verification: `dart format` on the three changed files; `dart analyze` on the three changed files reported no issues; `flutter test test/peso_featured_listing_layout_test.dart test/peso_landing_user_image_test.dart` passed 12/12.
- The previous generic Admin checklist item `Correct job-listing card alignment and visual consistency` was already marked complete, so a new regression-specific checklist item was added to the existing requested-upgrades note. It remains open until the production release and smoke checks pass.
- Production deployment and final checklist closure pending.

## 2026-11-15 - Public Jobs card alignment production verification

- Code commit `dac8342d801f778962665f978bfa971fb87a699c` is live on Render and READY on Vercel from the same GitHub push (`new_commit` auto-deploy).
- Render deployment: `dep-dbsfv5eq1p3s73eq4so0`, status `live`. Vercel production deployment: `dpl_5qAWcqtYGRRzLtP9wG9woxxV2L4G`, status `READY`.
- Production HTTP smoke checks on both hosts: `/` -> 200, `/nsrp/` -> 200, `/api/health` -> 200. Render `/healthz` -> 200 and reports MongoDB ready.
- Playwright visual verification at 1030 x 647 on both Render and Vercel loaded 60 job actions with no browser JavaScript errors. The first two `View and apply` action bounds were identical (`y = 335.3125 px`, `40 px` height), giving a `0 px` vertical alignment delta. The screenshot shows both cards ending at the same baseline and the next row starting evenly below.
- Admin Development Notepad: the previous generic card-alignment item was already complete. A new regression-specific item was added to the same requested-upgrades note. Its completion write is awaiting the user's Run action in the Desktop Commander review panel; do not report it complete until the API confirms the completed state.

## 2026-11-15 - Public Jobs card alignment checklist closed

- The regression-specific Admin Development Notepad item `141b7c1d-b01d-4ae9-869e-ffe5365d5573` is now officially completed through the authenticated Admin Development Notepad API.
- Parent note: `PESO JobKonek - Admin Access Recovery and Requested Upgrades`; revision advanced from 28 to 29; status `implemented`.
- Final checklist count: 15/15 completed. The row-aligned Jobs card fix is production-verified on Render and Vercel, with the first two same-row `View and apply` controls measured at the same vertical coordinate (0 px delta) at 1030 x 647.
- This closure supersedes the earlier checkpoint note that said the item was awaiting approval.