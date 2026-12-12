# PESO JobKonek ? Functionality and Verification Status

Last review: 2026-11-30

## Current project and deployment summary (2026-11-30)

This dated summary supersedes older deployment links and architecture statements below wherever they conflict.

### Public application links

- **Vercel application (maintainer-confirmed):** https://peso-jobkonek.vercel.app/
- **Independent Render fallback:** https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com
- The former `https://peso-psi.vercel.app/` address appears in older notes and is a legacy hostname, not the preferred public app link.

The Vercel URL was explicitly confirmed by the project maintainer on 2026-11-30. The Render service's latest detailed successful production health checks recorded in this repository are dated 2026-11-15. This documentation update does not independently establish either host's current runtime health.

### Current architecture correction

- Application roles are **Jobseekers** and **IT Admin**. This is not a PESO Admin account system.
- Flutter is the main application UI; `react_workspace/` supplies the embedded React/Vite NSRP and resume workspace.
- The authenticated Node.js/Express API in `backend/` owns application persistence.
- MongoDB Atlas stores application records and GridFS stores private resume/document files.
- Firebase Authentication is used for sign-in and identity verification; it is not the application's profile/document database.
- The Go/ISCO-08 Mini-AI supplies explainable career-discovery signals. Gemini can assist intake/explanations but must not invent qualifications or replace employer/PESO human decisions.

**Superseded historical statements:** Older sections below may describe Firestore profiles or Firebase Storage as the active persistence layer, or present `peso-psi.vercel.app` as the public application URL. Those descriptions are historical and do not override the current architecture and links above.

### Hosting and branch ownership

- Vercel application: https://peso-jobkonek.vercel.app/ (the detailed deployment record below identifies its project as `peso-jobkonek`, using `deploy/render-failover`).
- Render fallback: https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com (service `peso-jobkonek-failover-jlf-2026-tlgb`, branch `deploy/render-failover`).
- The independent services share the repository and existing Atlas database, but deployments must be checked separately.
- Render health checks: `/healthz` and `/api/health`; shared application checks: `/` and `/nsrp/`.
- Render Free may sleep after inactivity and require a cold start; it is a fallback, not an always-on guarantee.

**Status labels:** **Implemented, not live-verified** means source/configuration is present but the deployed service or real data path has not been tested. **Locally verified** means the named local test/build passed. **Demo/mock** means the screen is illustrative or changes remain local/in-memory and should not be described as production functionality.

## Authentication, profiles, and documents

- **Implemented, not live-verified:** Firebase Authentication integration for email/password and Google sign-in; email password reset; account profile creation and profile persistence. Phone numbers are optional profile data only; SMS authentication is removed.
- **Implemented, not live-verified:** Firestore user profiles under users/{uid}, profile editing, saved preferences, resume/NSRP form intake, AI profile fields, and assessment outcomes.
- **Implemented, not live-verified:** Firebase Storage uploads and per-user artifact metadata for PDF/JPEG/PNG documents. The actual project bucket, deployed rules, and a real upload/download round trip still need testing.
- **Implemented, not live-verified:** Firestore and Storage rule files are present. Confirm their deployed versions and test cross-user isolation before production.
- **Removed:** The mistaken end-user notepad UI and its Firestore read/write methods are removed. The intended feature is this functionality/verification note, not an in-app personal notepad.

## Admin security gate and images

- **Implemented in source; Firebase verification pending:** AdminDashboard stays locked until either a fresh Firebase email/password sign-in or verification of the already-authenticated Firebase session succeeds and a refreshed ID token contains the `admin: true` custom claim. A missing claim denies access. Admin logout signs out of Firebase. The `admin/admin` debug shortcut only opens the lock screen and cannot bypass this blocker.
- **Implemented:** `lib/assets/josh.png`, `edward.png`, and `cesneros.png` are registered as Flutter assets and mapped to Josh Lander Ferrera, Edward Marcelino, and John Paul Cesneros on the Project Developers cards. Lovely Anne C. Ilaya uses initials until a matching named photo is supplied; unrelated placeholder portraits were removed.
- **Implemented in source:** Network images share a cache manager configured for a 365-day stale period and 500 cached objects. On native builds, a background preloader downloads the app's built-in public images in small batches after startup. The Flutter web app registers `web/peso-image-cache-worker.js`, which pre-caches built-in public imagery and caches later public cross-origin image requests, excluding token/signed-URL query strings. The separate React workspace has its own registered worker at `react_workspace/public/peso-image-cache-worker.js` for the resume-builder portrait set and subsequent public image requests.
- **Locally verified:** Flutter analyze passes with 27 info-level style/deprecation lints, both Flutter widget tests pass including the Admin security gate, React lint/build pass, and both image-worker scripts pass `node --check`. **Not yet verified end-to-end:** Confirm offline image rendering in a browser after each service worker activates and on a native target after images download. A first-ever visit still needs a connection to fetch remote imagery; bundled developer photos are always local. Browser storage can be cleared or evicted by the platform.
## Gemini service and credential security

- **Implemented, not live-verified:** Firebase Functions v2 geminiGateway source with server-side GEMINI_API_KEY Secret Manager binding. The app source no longer bundles .env or secrets.json and no longer uses the old source-coded AES key.
- **Implemented, not live-verified:** Firebase ID-token verification, request validation, 8 MB overall JSON request limit, supported PDF/JPEG/PNG attachment validation, per-user application request limit of 20 requests per rolling hour, and bounded retry/backoff for transient network/502/503/504 errors.
- **Implemented, not live-verified:** Profile-extraction and generic query operations; model instructions are separated from untrusted user content.
- **Policy:** Gemini 429 quota responses are returned with retry guidance. The gateway does not rotate coworkers' personal API keys or switch projects to evade project-level quota limits.
- **Not done:** No API key was created, read, published, or inserted by this task. The cloud function was not deployed and no live Gemini request was made. Revoke any old key that may have been stored with the old client-side cipher; deleting it from the latest source does not remove historic Git blobs.
- **Not yet verified:** Production origin allowlist, Secret Manager setup, billing, App Check, quota/cost alerts, live auth rejection, usage limits, transient retry behavior, and live profile extraction/query responses.

## Admin account management (2026-10-30)

- **Implemented:** The production admin account page lists Firebase Authentication identities joined with MongoDB PESO profiles through the same-origin Node/Express API. The API verifies Firebase ID tokens and authorizes admin operations from the MongoDB admin role.
- **Implemented:** Editing profile details, changing PESO access, and promoting roles remain protected for administrator accounts and the currently signed-in administrator.
- **Implemented:** User Management can delete another account even when its role is `admin`, including the configured bootstrap administrator. The delete button is disabled only for the currently signed-in UID, an empty UID, an account operation already in progress, or an unavailable MongoDB profile store; the target's admin role alone does not disable deletion.
- **Implemented:** The User Management confirmation identifies administrator deletion and states that its Firebase Authentication account, PESO profile, and stored documents will also be removed.
- **Implemented:** The Admin top-bar settings and profile icons navigate to dedicated Admin Settings and My Administrator Profile pages. Settings displays session/security information and links to Profile and sign-out. Profile displays the Firebase identity and provides a confirmed `Delete your account` action.
- **Implemented:** `DELETE /api/admin/users/:uid` deletes another account; `DELETE /api/account/me` is the self-service administrator deletion route. Both use the shared server-side deletion routine: revoke PESO access, scrub private MongoDB profile fields, delete the Firebase Authentication user through Firebase Admin SDK, and remove owned GridFS documents. A failed Firebase deletion leaves a retryable pending tombstone; incomplete document cleanup remains visible to another administrator for retry. A self-deleting admin is signed out after Firebase deletion is confirmed.
- **Safety behavior:** Self-deletion is intentionally not available from the User Management row. The current administrator uses My Profile instead. A non-admin cannot call the self-deletion endpoint, and an administrator cannot delete a different account through the self endpoint.
- **Locally verified:** Backend admin-route tests cover deleting another admin, deleting the bootstrap admin by a different admin, self-deletion, rejecting non-admin self-deletion, and retry after Firebase or GridFS cleanup failure. Flutter tests cover Settings/Profile actions, destructive confirmation, and the account-action policy that permits deleting another admin while retaining edit/access restrictions.
- **Deployment boundary:** Source changes are committed to `main` and automatically deploy through the existing `peso` Vercel project. Live authenticated acceptance still requires an owner-account test with a disposable administrator account; no real administrator account is deleted during automated tests.

## UI areas that still contain demo or in-memory behavior

- **Demo/mock:** Applicant KPIs, candidate records, concerns/feedback, job-ingestion batch history, DOLE SPRS export, and several platform analytics values are seeded or simulated in the current admin UI. The visible toast for generating an Excel export is not proof an Excel file was written; the handoff action is local state.
- **Demo/mock:** Some job-feed/matching values shown by the UI may come from local samples rather than live marketplace queries. Verify each source before treating displayed counts as real production metrics.
- **Locally verified:** The React workspace lint and production build pass after registering the resume-builder public-image worker. The build retains a Vite advisory that the largest JavaScript chunk is about 680 kB.
- **Known build note:** The React production build previously warned that the main JavaScript bundle exceeded Vite's 500 kB advisory threshold. That warning is a performance optimization concern, not proof the build failed.

## Still required before production

1. Rotate any Gemini key previously exposed by the old client-side key flow.
2. In a trusted terminal, set GEMINI_API_KEY interactively with firebase functions:secrets:set GEMINI_API_KEY; do not put it in source, .env, command arguments, chat, or GitHub.
3. Set GEMINI_MODEL and GEMINI_ALLOWED_ORIGINS to approved values in the ignored project-specific Functions parameter file.
4. Confirm Firebase project ownership, plan/billing, enabled APIs, budgets and quota expectations; deploy Functions only after that review.
5. Deploy the current Functions and Firestore/Storage rules. Confirm that the intended administrator has the Firebase Authentication custom claim `admin: true`, then test list/edit/disable/enable/delete on a disposable test account.
6. Run the app's auth, profile, React bridge, artifact upload/download, gateway and deletion flows against the deployed Firebase project.
7. Replace/complete mock admin analytics, concerns, ingestion, export and job-feed data paths before presenting them as live operational functions.
8. Review AI consent, resume-processing notice, retention/deletion behavior, monitoring and billing alerts.

## Recent local verification record

Verified locally on 2026-10-16 after the admin-gate and offline-image-cache changes:

- **Passed:** `functions`: `npm test` (16/16 tests), `npm run lint`, and module export checks for `geminiGateway`, `adminListUsers`, `adminUpdateUser`, and `adminDeleteUser`. The gateway and Flutter client timeouts now allow the bounded three-attempt upstream retry window.
- **Passed:** `flutter analyze --no-fatal-infos` after the admin/cache edits (27 info-level style/deprecation lints remain; no errors or warnings were reported).
- **Passed:** `flutter test` (2/2 widget tests, including the Admin Firebase security-gate test).
- **Passed:** Fresh `flutter build web --release --no-wasm-dry-run` after the security-gate and image-cache changes; the built output contains `peso-image-cache-worker.js` and the three named developer portraits.
- **Passed:** `git diff --check` for task-owned changes when excluding the pre-existing, out-of-scope `watcher.ps1` edit.
- **Passed:** targeted source scan found no legacy notepad references or old cipher-key marker in tracked source. Both image-worker scripts pass `node --check`, and both workers were copied into their respective built web outputs. No files named `.env`, `secrets.json`, service-account key, or PEM files were found in the earlier fresh Flutter web output. Browser offline integration is still pending.
- **Not done:** No Firebase Functions deployment, live Gemini request, admin-claim grant, real-user edit/deletion, Firestore rules deployment, or Storage test was performed. These require separate production/project verification.
- **Environment note:** Local Node was v25.2.1 while `functions/package.json` targets Node 22. Unit/lint checks passed locally; use Node 22 for deployment/runtime parity.

A local pass does not establish that Firebase Functions, Gemini, Authentication providers, Firestore, or Storage are deployed and working online.

## Admin Development Notepad (2026-11-11)

- Implemented in source: A shared Admin-only Development Notepad for bug reports, improvements, and development tasks, integrated into the existing Flutter Admin navigation.
- Implemented in source: MongoDB-backed notes with title/description, type, priority, assignee, tags, initial and editable checklists, comments, activity history, archive/restore, and revision-based conflict protection.
- Implemented in source: Checklist completion derives the parent status (fixed for bugs; implemented for improvements/tasks). Reopening checklist items moves the note back to in_progress or open.
- Implemented in source: Screenshot upload, private GridFS storage, admin-only inline retrieval, and removal. Accepted formats: JPEG, PNG, WEBP, GIF; 5 MB per image and up to 10 screenshots per note. Shared note screenshots intentionally do not use applicant metadata.ownerUid, so deleting an administrator account does not purge shared team evidence.
- Implemented in source: The Flutter view polls every 20 seconds while the search field is empty, applies local successful changes immediately, and reloads after stale-revision conflicts.
- Locally verified: New backend regression suite backend/test/admin-development-notes.test.js passes 9/9, including admin-only authorization, create/list data, automatic status transitions, stale-write rejection, comments, private screenshot upload/read/delete, archive/restore, and validation.
- Locally verified: Full backend suite passed with MongoDB deliberately isolated to 127.0.0.1:1 and automatic job synchronization disabled. Targeted Flutter analysis completed with zero errors/warnings; informational lints remain. Admin navigation and workspace responsive tests passed.
- Not yet verified: Production MongoDB behavior, authenticated browser acceptance with multiple real administrator sessions, production deployment, and Vercel failover behavior. No commit, push, or deployment is implied by these local checks.


## Vercel pause and failover diagnosis (2026-11-12)

- **Confirmed in the owner's Chrome session:** Vercel project yey10/peso; production app domain https://peso-psi.vercel.app/; production deployment peso-fzkg7yeee-yey10.vercel.app (commit c035ef2, branch main, marked Ready before the pause).
- **Pause cause:** The Vercel dashboard states the team exceeded the Hobby fair-use limit for **Fluid Active CPU**, paused November 11, 2026, with a displayed pause end date of December 11, 2026. This is not the CDN bandwidth limit the user initially suspected.
- **HTTP verification:** The custom production domain, both listed production deployment URLs, and multiple preview deployment URLs returned HTTP 402 (Payment Required) during the November 12 check.
- **Scope:** The pause banner is team-level and is also shown on other projects in the yey10 team. A second deployment URL in the same team is not an independent failover target.
- **Other connected Vercel account:** The ferrerajoshlander-1268 team currently lists no projects through the connected Vercel account. No separate active PESO deployment was found.
- **Architecture constraint:** A client-side redirect in web/index.html cannot handle this pause because the Vercel edge returns HTTP 402 before delivering HTML/JavaScript. The vercel.com/yey10/peso URL is the project dashboard, not a second public app URL. The existing *.vercel.app hostname cannot be rerouted by code inside the paused project.
- **Not performed:** No Vercel redeployment was attempted, no project was transferred, no push/merge to main was made, no DNS or domain ownership was changed, and no billing-plan/payment change was made. The independent Render deployment source was pushed only to deploy/render-failover.
- **Next requirement:** Supply a genuinely independent, working PESO app URL or authorize an independent host. Render integration is connected. The local failover source and render.yaml are committed and pushed on deploy/render-failover. The only listed Render workspace is My Workspace, and user confirmation is pending before any service is created. Before live failover, validate MongoDB Atlas connectivity, Firebase Admin credentials, allowed CORS origins, Firebase authorized domains, and the unchanged Go inference runtime on the fallback host.
- **Deployment status:** Failover remains **not implemented/live** until the independent entry point and backup app/API origin are configured and externally verified.


## Final local web bundle verification (2026-11-12)

- **Passed:** Flutter production web build after the Development Notepad integration (flutter build web --release --no-pub --no-wasm-dry-run).
- **Passed:** React NSRP/resume production build (npm run build --prefix react_workspace -- --base=/nsrp/) and copied the generated Vite output into build/web/nsrp.
- **Verified:** build/web/index.html exists, build/web/nsrp/index.html exists, and the compiled Flutter bundle contains the Development Notepad label.
- **Boundary:** This is a local production bundle only. It has not been pushed to GitHub or deployed to the paused Vercel team.


## Independent Render failover preparation (2026-11-12)

- Implemented in source: an external-origin failover middleware checks both the primary Vercel page and its /api/health endpoint. It only returns traffic to Vercel when the page is healthy, MongoDB is connected, and required feature flags are present.
- Implemented in source: Render fallback sessions are pinned with a secure, HttpOnly session cookie; API requests are never redirected. The fallback serves the existing Flutter bundle, React NSRP/resume workspace, and Express API from one same-origin web service.
- Implemented in source: /healthz reports readiness only when the MongoDB connection and GridFS bucket are available. The Render health check uses this endpoint.
- Implemented in source: the Vercel /api/health response advertises adminDevelopmentNotes so the gateway does not redirect users to an older Vercel build that lacks the Admin Development Notepad.
- Implemented in source: render.yaml defines a Free Singapore web service on branch deploy/render-failover, builds the existing Flutter and React applications, and disables automatic public-PDF background re-reading to avoid duplicating CPU-heavy work on the backup.
- Locally verified: failover-router unit tests cover healthy-primary redirects, Vercel 402 fallback, MongoDB readiness, required feature gates, API bypass, session pinning, cache behavior, network failure, and invalid/unset primary URLs. New failover and Notepad backend tests pass 18/18.
- Locally verified: the full backend suite passes 298/298 with MongoDB isolated to 127.0.0.1:1 and automatic job synchronization disabled.
- Not yet done: the Render Blueprint is created and its first sync is planned, but no Render service has been applied; no production secrets have been copied; no MongoDB Atlas allowlist or Firebase authorized-domain change has been made; no Vercel deployment has been triggered. The deploy/render-failover branch is pushed to GitHub.
- Required before deploy: confirm the Render workspace (the only listed workspace is My Workspace), provide the existing server-side environment values through Render's secret fields, allow Render outbound IPs in MongoDB Atlas, and add the new Render hostname to Firebase Authentication authorized domains.
- Availability caveat: Render Free web services spin down after 15 minutes idle and take about one minute to wake; they also have a monthly 750 free instance-hour workspace limit. This is a no-cost backup, not an always-on service.


- **Local smoke-test note:** A brief local Express startup loaded the existing backend/.env because an empty MONGODB_URI did not override dotenv. Startup ran the existing idempotent ensureJobFeedIndexes routine, which creates five named job/application indexes if absent. No applicant, job, or application records were written. The process was stopped. Future local smoke tests use a non-empty isolated MongoDB URI.


## Credential discovery for Render deployment (2026-11-12)

- **Local files found:** root .env, backend/.env, backend/.env.example, and a Firebase Admin service-account JSON file referenced by backend/.env. The service-account JSON exists, parses correctly, contains a private key, and its project_id matches capstone-4th-year-peso-ai. It can be base64-encoded for Render without displaying or committing the private key.
- **Local MongoDB URI:** the local backend/.env URI connects to the peso_jobkonek database, but backend/MONGODB_BACKEND_SETUP.md explicitly warns that the previous connection string was exposed in chat and instructs the owner to rotate the Atlas database user's password. Do not copy this URI into Render; retrieve the current Vercel Production value through the owner account or use a newly rotated least-privilege Atlas URI.
- **Local file-link secret:** backend/.env contains the documented REPLACE_WITH_RANDOM_SECRET placeholder and must not be reused. The Render Blueprint now uses generateValue for FILE_LINK_SECRET and PESO_EXPORT_SECRET so Render creates independent stable secrets.
- **Gemini managed pool:** a read-only MongoDB audit confirmed managedPoolActivated=true, two enabled Gemini key records, and both records decrypt successfully using the local GEMINI_KEY_ENCRYPTION_SECRET. Both records are currently in cooling_down state with expired cooldown timestamps; the app can retry them. GEMINI_API_KEY is therefore not a required Render secret while the managed pool remains active. No database documents were changed.
- **Admin identity:** the local INITIAL_ADMIN_EMAIL matches an existing MongoDB admin account.
- **Required Render manual values after reducing the Blueprint:** MONGODB_URI (freshly rotated/current production value), FIREBASE_ADMIN_SERVICE_ACCOUNT_B64 (from the validated local service-account file), INITIAL_ADMIN_EMAIL (validated against MongoDB), and GEMINI_KEY_ENCRYPTION_SECRET (validated against both encrypted MongoDB key records).
- **Vercel access:** the browser is signed into the correct laeanhard03 account and shows the Production variables. The Vercel MCP connector's linked accounts do not own team yey10. A Vercel CLI device-auth flow is waiting for owner approval so the production MONGODB_URI can be retrieved using the supported CLI path. Device code was shown in chat for owner approval; no Vercel environment values have been changed.


## Vercel Secret retrieval and MongoDB credential safety (2026-11-12)

- Vercel CLI authenticated as laeanhard03, team yey10; local repo linked to existing project yey10/peso. .vercel/ and .env.local are ignored by Git.
- Production env audit: 15 Vercel Production environment records were listed. MONGODB_URI, FIREBASE_ADMIN_SERVICE_ACCOUNT_B64, INITIAL_ADMIN_EMAIL, FILE_LINK_SECRET, GEMINI_API_KEY, and GEMINI_KEY_ENCRYPTION_SECRET exist as sensitive Secret-type variables. Vercel's current API returns decrypted=false for the sensitive records, and the CLI reports that 13 Secret values cannot be pulled. No secret values were extracted or printed.
- Firebase Admin: local service-account JSON exists, parses, has a private key, and matches Firebase project capstone-4th-year-peso-ai.
- Admin identity: local INITIAL_ADMIN_EMAIL matches an existing MongoDB admin record.
- Gemini encryption: read-only MongoDB audit passed. geminiKeySettings.managedPoolActivated=true; two enabled geminiApiKeys records are present; both decrypt successfully with local GEMINI_KEY_ENCRYPTION_SECRET. Both are in cooling_down with expired cooldown timestamps. No database documents were modified.
- MongoDB credential warning: local backend/.env MONGODB_URI connects successfully but is not safe to reuse because backend/MONGODB_BACKEND_SETUP.md says the prior connection string was exposed in chat and must be rotated. No password rotation was recorded in prior project history. Do not copy the local URI into Render.
- Blueprint reduced to four manual variables: MONGODB_URI, FIREBASE_ADMIN_SERVICE_ACCOUNT_B64, INITIAL_ADMIN_EMAIL, GEMINI_KEY_ENCRYPTION_SECRET. Render generates FILE_LINK_SECRET and PESO_EXPORT_SECRET; no standalone GEMINI_API_KEY is required while the managed key pool remains active.
- Latest pushed branch commit: a3ffe13 Prepare Render secrets and credential-safe failover. Render Blueprint re-plan succeeded with this commit and still proposes one Free Singapore web service only.
- Remaining blocker: create or rotate a MongoDB Atlas database user to obtain a fresh URI for the backup. The MongoDB Atlas login page is open in Chrome but not authenticated. No Atlas account changes have been made.

## 2026-11-12 - Render failover live

- Created and deployed `peso-jobkonek-failover-jlf-2026-tlgb` on Render Singapore Free; service ID `srv-dbqbn6142hec73cvcotg`; Blueprint `exs-dbqanl08v5cc739k9jq0`.
- Pushed `4687ddb` on `deploy/render-failover`. Fixed production build omission of Vite by adding `--include=dev` to the React workspace `npm ci` command in `scripts/vercel_install_flutter.sh`.
- Added dedicated Atlas user `peso_render_failover` with `readWrite` on `peso_jobkonek` only; no existing DB users changed. Configured Render's MongoDB, Firebase Admin, admin-email, Gemini encryption, and generated file/export secrets. Added Render hostname to Firebase Auth authorized domains.
- Added Render Singapore shared egress ranges `74.220.52.0/24` and `74.220.60.0/24` to Atlas. Kept existing `0.0.0.0/0` for Vercel Hobby dynamic egress; network allowlist therefore remains broad and is a known follow-up hardening item.
- Verified `/healthz` reports database ready; `/api/health` reports MongoDB connected, Firebase token verification ready, Gemini configured, and `adminDevelopmentNotes` enabled. `/` and `/nsrp/` return HTTP 200; unauthenticated `/api/jobs` and `/api/admin/users` return HTTP 401.
- At verification time Vercel primary returned HTTP 402 while the Render backup returned HTTP 200. Vercel was not modified.
- React tests 17/17 passed, ESLint passed, production NSRP bundle passed. Render Free cold-start delay remains expected after inactivity.
## 2026-11-01 ? Job-seeker matching robustness audit (isolated review branch)

- Used **read-only** MongoDB access to inspect 326 active job records: 81 hiring notices and 244 currently model-eligible, visible roles (one additional non-notice record is excluded from the current eligible feed). No real applicant record or application was read or modified.
- Tested five **fictional** candidate profiles against all 244 eligible roles using the shipped Go occupation model, in bounded batches. No-skill entrant: 244 low-confidence outputs and no scores >=50; retail novice: 59 scores >=90; office applicant: 83; trades: 14; food service novice: 58. Scores are career-category similarity, **not qualification accuracy**.
- Root causes: 132 roles lack safely attributable employer qualifications; low-confidence category similarities sometimes score 100/100; the frontend previously displayed these as `100% Match` and feedback could incorrectly congratulate or discourage seekers. Existing Go inference CLI truncates each invocation to 30, so a single all-jobs call omitted most roles.
- Isolated implementation: a neutral `needs_review` feedback outcome for uncertain evidence, explicit verification wording, non-probabilistic badges, discovery inclusion without eligibility claims, and API-side bounded batches to retain the current Go model while evaluating **every** role. No model retraining or production writes.
- Verified on the development workstation: 244 unique roles returned from one API-level call in about 1.6 s; targeted backend and Flutter regressions passed; full Flutter suite 263 passed. Full backend suite passes with explicit expected test bootstrap admin and Go paths.
- **Evaluation limitations:** no human-verified employer-qualification labels, real candidate outcome labels, or prospective hiring outcomes; synthetic held-out F1 cannot establish real matching performance. Production changes require dedicated acceptance review and release; branch is not deployed.

## 2026-11-01 ? Continued Mini-AI career-discovery improvement

- Continued the same isolated matching branch after the initial audit; no new trained
  model artifacts or replacement versions were created.
- Added a transparent post-model career rank (direct fields, controlled portable
  skill links, and explicitly advertised trainee/helper titles). The score from
  the trained Go model stays unchanged; the discovery rank never claims
  eligibility. A verified mandatory gap remains a warning, not an auto-rejection.
- Integrated ranking with the authenticated job-recommendations flow, visible
  job-feed ordering and badges, and alternative-job feedback. Unverified Gemini
  claims, demographic facts and raw applicant-provided skill text are not
  introduced as recommendations.
- Read-only DB evaluation on 326 active records and 244 model-eligible visible
  roles: 9 beginner training pathways, 95 retail, 110 office, 27 construction,
  and 87 food-service positions with at least one career-discovery signal.
  These figures are *candidate exploration signals*, not validated matches
  and not equivalent to real-world accuracy or confirmed vacancies.
- The existing model, database, applicant records and production deployment are
  unchanged. Acceptance on the real signed-in job-seeker screen and expert
  evaluation of employer requirements remain necessary before production rollout.

## 2026-11-12 ΓÇö Vercel primary restored; Render failback verified

- New primary: **https://peso-jobkonek.vercel.app** (Vercel project **peso-jobkonek**, owner **ferrerajoshlander-1268**).
- Production deployment **dpl_DPXLeUbUwgmJ8VGjqjFt59fV8HUW** is **READY**, built from **deploy/render-failover** commit **3758dfe81dd8dff3f58692fdae727972d7d73434**.
- Configured 11 Vercel Production variables, including a new Atlas **peso_vercel_primary** credential with **readWrite** only on **peso_jobkonek**, Firebase Admin credential, Gemini encryption key, and canonical public API URL. No secret values are included here.
- Firebase Auth authorized domain **peso-jobkonek.vercel.app** added; previous domains preserved. Atlas AI-client App Connections access was disabled after provisioning and verified Off after reload.
- Vercel **/api/health** HTTP 200: MongoDB connected, Firebase token verification ready, Gemini configured, Development Notepad enabled. **/** and **/nsrp/** HTTP 200. Anonymous protected jobs/admin routes return 401.
- Render **/healthz** and **/api/health** HTTP 200. Render root and **/nsrp/** redirect to the new Vercel primary when healthy; API requests stay on Render. Prior fallback test confirmed Render serves when Vercel returns 402. Local failover-router tests: 9/9 pass.
- Legacy **peso-psi.vercel.app** remains HTTP 402; use **peso-jobkonek.vercel.app**.
- Read-only admin identity check passed (verified Google Firebase account, matching MongoDB UID, admin role, active account). Authenticated admin API acceptance remains pending the owner-approved read-only check; no applicant test data or application writes were made in production.
- Known hardening item: Atlas still retains the broad **0.0.0.0/0** access-list rule for Vercel dynamic egress. Do not remove until a stable/private Vercel egress path is available.
- Existing uncommitted worktree changes were preserved; no reset, commit, push, or production data mutation was performed.

## 2026-11-12 ΓÇö Authenticated production administrator acceptance passed

- Owner-approved read-only check used a temporary Firebase custom token for the existing verified Google administrator. Firebase Admin verified the exchanged ID token and confirmed its UID matches the existing administrator record before API calls.
- Production GET checks: /api/jobs?limit=1 **200** (1 record); /api/admin/jobs?limit=1 **200** (1 record); /api/admin/development-notes?limit=1 **200** (0 notes); /api/admin/users?limit=500 **200** (13 users, source firebase_auth+mongodb, matching administrator UID and role); /api/admin/applications?limit=1 **200** (1 record).
- All responses returned ok=true and the expected production CORS origin. **5/5 passed; zero failures.**
- Read-only only: no applicants created, no production records edited/deleted, no Privacy Notice acknowledgement submitted, and no temporary token written to disk or printed.
## 2026-11-14 - Implementation in progress; checklist intentionally open

- Continued the existing PESO project in place; no replacement project or parallel prototype was created.
- Shared Admin Development Notepad: exactly 2/14 checklist entries completed (verified administrator account and Admin session-restoration regression fix). The remaining 12 entries are implementation work in this pass; their statuses remain open for independent developer verification after implementation.
- Applied local changes across NSRP Form 1 alignment/validation, resume photo gating, password policy, administrator presence, job image upload/validation, and job-card layout consistency.
- Verification: backend 305/305; React 25/25, ESLint passed, Vite build passed; Flutter 270/270; focused Admin restoration 5/5.
- Flutter release web build passed and includes the React NSRP workspace at build/web/nsrp. Flutter analyzer reports zero errors/warnings and 104 info-level lints.
- Known build note: Vite reports the main JS bundle at approximately 736 kB before gzip; build still succeeds.
- No commit, push, Vercel deployment, or Render deployment was performed. The 12 open checklist items remain intentionally unchecked while their implementations are completed for subsequent peer verification.
- NSRP reference: https://aritao.gov.ph/wp-content/uploads/2020/09/NSRP_Form1-2020.pdf


## 2026-11-14 - Implementation continuation after source synchronization

- Fast-forwarded deploy/render-failover from 72d6482 to 3758dfe after preserving the prior local worktree in a retained stash. Restored the local changes and resolved overlapping files without discarding either the newer upstream work or the local implementation.
- The 12 remaining Admin Development Notepad checklist entries are being implemented in this pass and remain unchecked for subsequent independent developer verification.
- NSRP browser E2E: all official required fields completed; under-18 submission blocked; exact age-18 submission accepted; two-page PDF exported; Flutter bridge payload emitted; saved form reopened and prefilled; mobile selection remained stable; no JavaScript errors.
- Signature pointer regression: mouse and touch single-tap, ink capture, and clear all passed.
- Native keyboard selection: desktop, tablet, and phone widths passed; desktop NSRP PDF export passed.
- Resume photo gate fixed and browser-verified: export disabled until a verified applicant portrait exists; applicant name/email prefill correctly; no sample-name warning or JavaScript errors. Failed replacement upload preserves the previous verified photo.
- Change Password now enforces the shared 8-character, uppercase, and special-character policy in the account dialog, displays the complete requirement, and distinguishes missing current password from mismatched confirmation.
- Backend: 325/325 tests passed. React: 25/25 passed; ESLint and Vite build passed. Flutter: 287/287 passed.
- Flutter analyze --no-fatal-infos passed with 105 info-level findings, zero warnings, and zero errors.
- Flutter release web build passed. React NSRP/resume workspace copied to build/web/nsrp; both root and nested index files verified. Vite's 733 kB pre-gzip main chunk warning is non-fatal.
- Read the new Admin Development Notepad report `bug fixes ilaya` and reviewed its attached mobile screenshot. Implemented both unchecked items locally: responsive saved-document cards, wrapped header pills, and validated Go Mini-AI field-similarity percentages with an explicit non-hiring-probability tooltip. Added regression tests across 320/360/390/560/768/1366px and score evidence gating. Both new bug checkboxes and note status remain unchanged.
- No commit, push, Vercel deployment, or Render deployment was performed.

## 2026-11-14 - Deployment result and acceptance boundary

- Commit e30a5b2 pushed to deploy/render-failover. Vercel production READY on e30a5b2; /api/health, /api/public/jobs, and /nsrp/ returned HTTP 200. Production bundle string checks confirmed the field-similarity percentage, admin presence, job/company image uploads, strong password policy, NSRP Form 1, verified-photo gate, and removal of the legacy sample-name warning.
- Render failover remains healthy but is still on 9dc1718. Service auto-deploy is configured for commits, but no Render deployment event appeared after the push. Health endpoints return HTTP 200; failover code synchronization and production acceptance remain open. No manual redeploy was forced.
- Read-only admin audit: 7 distinct admin emails resolve to verified Firebase Auth accounts; marcelinoedward4@gmail.com is already an active verified Google admin. One extra MongoDB profile is a stale duplicate old UID for an already-active email; no data cleanup performed.
- Original checklist: 2/14 complete, 12/14 unchecked. Additional bug note bug fixes ilaya: both items implemented, both unchecked. No Admin Notepad statuses were changed.
- Agent 1 MCP server and primary tunnel client are running and health-checked on 8765 and 8766.

## 2026-11-14 - Render failover synchronized and production smoke-tested

- Supersedes the preceding stale-Render deployment note. Vercel primary and Render failover now both run deploy/render-failover commit 4939dd63e7f6882040482ec18b1771cb5eda1abd. Vercel deployment dpl_35K5vUWkfG41GEynUB9EGZsHLvCe READY; Render deployment dep-dbrqrbbl550s73eiirdg LIVE.
- Render auto-deploy did not create a deployment after the branch push. After confirming no automatic deploy existed and verifying the exact branch/commit, a manual deployment was started. Render checked out the correct commit, built successfully, and activated the new instance.
- Both hosts: /api/health HTTP 200 with MongoDB connected to peso_jobkonek; /api/public/jobs HTTP 200 with 30 jobs; /nsrp/ HTTP 200. Render /healthz HTTP 200.
- Both deployed asset bundles contain field-similarity percentage UI, Admin presence, job image/company logo uploads, strong password policy, September 2020 NSRP Form 1, verified-resume-photo gate and accessible requirement; legacy sample-name warning absent.
- Render build: Flutter web compilation passed; NSRP export guard passed (two original sheets); React 25/25 passed; ESLint passed; Vite build passed. Non-fatal Vite chunk warning: 733.35 kB before gzip. npm audit reports one low-severity dependency vulnerability; no broad upgrade applied.
- Full local tests: backend 325/325, React 25/25, Flutter 287/287; Flutter analyze --no-fatal-infos passed with 105 info-level findings, zero warnings/errors.
- Agent 1 MCP 127.0.0.1:8765 healthy/authenticated; tunnel UI 127.0.0.1:8766 HTTP 200.
- Original checklist remains 2/14 completed, 12/14 unchecked. Additional bug note bug fixes ilaya remains open, both items unchecked. No checklist/status fields modified.
- 11 feature items and both additional bug items implemented and deployed. The seven-admin read-only production API access matrix has passed on Vercel and Render using ephemeral custom-token sessions for existing UIDs. Independent peer acceptance of real human administrator sign-in/role persistence remains open.
- marcelinoedward4@gmail.com is an enabled, verified Google administrator. Read-only audit: 7 distinct verified/enabled admin identities across 8 MongoDB profiles; one duplicate stale old-UID profile left untouched.
- Git commit 4939dd6 was the previous live baseline on both hosts. The original worktree stash remains retained. Unrelated untracked files were not staged. Later release and verification outcomes are recorded in the dated entries below.


## 2026-11-14 - Backend dependency security patch

- Patched backend lockfile transitive fast-xml-parser to 5.12.1 using npm audit fix. backend/package.json unchanged. Backend tests 325/325 passed; npm audit zero vulnerabilities.
- Commit 2813b528f3de053b1323b88073b2f79f873c3c3f pushed to deploy/render-failover.
- Vercel production dpl_9t54Qphx8vX9KeFyw4j6tjEuCZmg READY on the patch commit.
- Render dep-dbrqvoei0phs73b8bdv0 LIVE on the patch commit; Flutter web compile, NSRP two-sheet guard, React tests and npm audit zero vulnerabilities. This is the sole new Render deployment for this commit; the prior deployment was deactivated.
- Both production hosts smoke-tested after the patch: /api/health HTTP 200 with MongoDB connected, /api/public/jobs HTTP 200 with 30 jobs, /nsrp/ HTTP 200.
- Production Admin access matrix passed for all 7 distinct administrator identities on BOTH Vercel and Render: 7/7 verified/enabled Firebase accounts, 7/7 custom-token exchanges, 7/7 ID-token UID claims matched, 7/7 `/api/profile` responses confirmed matching UID plus `admin` role, and 7/7 protected `/api/admin/development-notes` requests were authorized on each host. The initial QA false negative expected a `localId` field that the Firebase `signInWithCustomToken` REST response does not return; the reusable QA script now validates the ID token `user_id`/`sub` claim. Tokens were ephemeral, not logged or persisted; all seven sign-ins returned isNewUser=false, no Firebase accounts were created, and no account records changed.
- Original checklist 2/14 complete, 12/14 unchecked. bug fixes ilaya 0/2 complete. No checklist or note status changed.


## 2026-11-14 - Final production verification and Admin QA harness correction

- Corrected backend/scripts/qa_live_authenticated_api.mjs to validate the Firebase ID token user_id/sub claim. The signInWithCustomToken REST response does not include localId.
- Corrected authenticated production matrix passed on BOTH Vercel and Render: 7/7 verified/enabled admin identities, 7/7 token UID matches, 7/7 /api/profile role=admin checks, and 7/7 protected /api/admin/development-notes requests authorized per host. Tokens were ephemeral; no user records changed.
- UID reconciliation: all 7 distinct admin emails have a matching MongoDB UID profile and a verified/enabled Firebase Auth account. One duplicate old-UID profile was left untouched. marcelinoedward4@gmail.com is an active verified Google administrator.
- Vercel dpl_9t54Qphx8vX9KeFyw4j6tjEuCZmg READY; Render dep-dbrqvoei0phs73b8bdv0 LIVE; both run commit 2813b528f3de053b1323b88073b2f79f873c3c3f.
- Both hosts: /api/health HTTP 200 with MongoDB connected to peso_jobkonek; /api/public/jobs HTTP 200 with 30 jobs; /nsrp/ HTTP 200. Both deployed bundles contain the intended updated UI features and verified NSRP/resume content.
- Backend fast-xml-parser 5.12.1 patch; npm audit zero vulnerabilities. Tests: backend 325/325, React 25/25, Flutter 287/287. ESLint and Flutter/Vite release builds passed. Flutter analyzer: 105 info-level findings, zero warnings/errors.
- Vite non-fatal main bundle warning: 733.35 kB before gzip. Agent 1 MCP 8765 and tunnel UI 8766 remain healthy.
- Original checklist 2/14 complete, 12/14 unchecked. Additional bug fixes ilaya 0/2 complete. No Admin Notepad statuses were modified. All 11 original features and both new bug fixes implemented and deployed; items remain open for independent peer verification.


## 2026-11-14 - Enhanced read-only Admin production matrix (final)

- Enhanced `backend/scripts/qa_live_authenticated_api.mjs` to use Firebase Admin SDK `verifyIdToken(idToken, true)` for signature, audience/issuer/expiry, revocation and disabled-account verification; verify MongoDB UID + `role=admin`; check CORS preflight and CORS response headers.
- Final run exit code 0: 7/7 verified/enabled Firebase identities; 7/7 matching MongoDB admin profiles; 7/7 custom-token exchanges; 7/7 cryptographically verified matching ID-token UID/email claims; zero unexpected new accounts (`isNewUser=false` for all).
- On BOTH Vercel and Render: 7/7 `/api/profile` role/UID checks; 7/7 protected Admin Development Notepad GET requests; CORS preflight passed (HTTP 204, origin/credentials/GET/Authorization); 7/7 profile CORS responses and 7/7 Admin CORS responses. Zero failures.
- Read-only run only; no account, profile, job, or Notepad data changed. Tokens were neither logged nor persisted. The QA harness is tracked test-only code and is not invoked by the production runtime. At this checkpoint Vercel was READY on commit 3430c4847af4e3fc009ebb7624074eec0a0bea78; Render was LIVE on commit 2813b528f3de053b1323b88073b2f79f873c3c3f.
- Separate peer acceptance of real human administrator sign-in remains open. Admin Notepad remains 2/14 complete and `bug fixes ilaya` remains 0/2; no checklist state was modified.

## 2026-11-14 - Green surface texture implementation

- Created a reusable static texture layer with dark/brand/pale tones; organic contour paths and sparse grain are painted at runtime and ignore pointer input.
- Integrated across public landing/services, jobseeker shared headers and cards, authentication, Admin verification/sidebar, AI onboarding, privacy notice, and readiness/outcome surfaces. Original palette and layout retained.
- Regression coverage added for all tones, disabled mode, and interaction pass-through. Full Flutter suite: **289/289 passed**. Flutter analyzer: **0 warnings, 0 errors**; 105 info-level lints remain.
- Local browser preview at 1440x1000 and 390x844: HTTP 200, zero JavaScript exceptions. Release build outputs include Flutter root and `/nsrp/` workspace; React NSRP tests 25/25 and ESLint pass.
- Production baseline before release: Vercel READY and Render LIVE on `f49b057`. Texture release push/deployment is the remaining step.

## 2026-11-14 - Production release confirmation

- Vercel production: **READY**, deployment `dpl_EApfNH5tWeyWcsh9qRNJXMvNvoRT`, commit `e6f5f6d99ac88e43139269d778a8c3c00b5b1c4b`, alias `peso-jobkonek.vercel.app`. Homepage, public jobs, API health, and `/nsrp/` all return HTTP 200. MongoDB, Firebase verification, and Gemini are ready; desktop/mobile browser smoke has zero JavaScript errors and failed requests.
- Render failover remains healthy on `f49b057` and redirects its root to Vercel while the primary is healthy. Render reports `autoDeploy=yes`, but no deployment event for `e6f5f6d` was created after the push; the backup UI is not yet synchronized. No manual deployment was forced while automatic deployment is enabled.

## 2026-11-14 - NSRP and registration follow-up fixes (release pending)

- NSRP DOB fallback is excluded from new schema-v2 serialized entries and the exported PDF clone; date-value spans preserve source text alignment, border rules, padding and typography. Legacy unversioned drafts still restore with the original control ordering.
- All five controlled NSRP dropdowns now update from the first native `input` event, retaining `change` as a fallback; state writes are idempotent.
- Registration verification UI now clearly states that Firebase has already signed in the new account, uses `Verify and continue`, and offers `Go to login instead` with a safe sign-out. Email verification is still required before protected workspace access.
- Tests: React 27/27, lint clean, Vite build passed; Playwright first-input tests at 390/510/1250px; production-build PDF E2E shows one DOB and correctly aligned signature date. Flutter 290/290; login tests 3/3; analyzer 0 warnings/errors (105 info-level findings). Backend 325/325. Flutter + NSRP production build artifacts validated.
- Deployment and Admin checklist closure are pending.

## 2026-11-14 - Resume photo upload and completion guards (release pending)

- Resume photo uploads now accept JPG/PNG up to 5 MiB, verify the original for one clear face, then resize to 1600 px max edge and locally JPEG-compress to <=1.9 MB. The resulting data URI remains below the 3 MB encrypted draft bridge limit. Failed replacements preserve the previous verified photo.
- Resume export remains blocked without a verified photo and validates education, work experience, and skills/readiness before PDF generation. Explicit no-formal-schooling and no-previous-experience choices are valid.
- Tests: React 30/30; ESLint clean; Vite build passed. Browser optimization: 3,717,424-byte JPG -> 1,273,405-byte JPEG at 1600x1152; data URI 1,697,899 chars. Production-build route checks passed at mobile/desktop widths.
- Checklist: registration login 1/1 complete; NSRP date/dropdown 2/2 complete. Resume upload/gating items await production release check. IT Admin Salary removal remains pending clarification before altering a personal financial record.

## 2026-11-14 - Production release verified

- Release `48bd88dc8b50693d72a709ab0ee97472f8c3f375`: Vercel READY; Render Singapore failover LIVE.
- Both hosts passed production resume gate checks at 390/1250 px, first-event NSRP dropdown tests, registration/login UI verification, API health with MongoDB connected, and public jobs response.
- Admin checklist: 14/14 main task implemented; `bug fixes ilaya` 2/2 fixed; login 1/1 implemented; NSRP bug fixes 2/2 fixed; resume upload 1/1 fixed; resume photo/education gates 1/1 fixed.
- One item remains open: `IT ADMIN SALARY` / `REMOVE MUNAYONG SALARY`. No salary record was changed pending confirmation of permanent deletion versus hide/archive.

## 2026-11-14 - Gemini key rotation and AI matching deadline fix (release pending)

- Diagnosed a Vercel POST /api/ai/profile runtime timeout at 300 seconds. The managed pool was active with four enabled keys; there was no active model quota record. Two keys last passed connectivity tests and two last failed transiently; all remain enabled.
- Fixed provider per-call timeout overrides and the rotator's shared 210-second default / 240-second ceiling. Each attempt is clamped to remaining time with a 3-second finalization buffer; fallback-model attempts share the same deadline. The attempt ceiling is now four distinct keys.
- 429 quota behavior remains project-safe: stop on project/model quota instead of rotating API keys to bypass it. Vercel has no GEMINI_FALLBACK_MODEL configured; no alternate model was selected automatically.
- Confirmed POST /api/ai/profile runs best-effort Go matching after successful extraction; GET /api/ai/job-recommendations independently runs Go matching from saved NSRP/resume evidence.
- Added timeout, four-key failover, provider AbortSignal and matching-persistence regression tests. Backend npm run check: 328/328 passed; syntax checks passed.
- Production release and post-deploy smoke verification pending. No real Gemini call was made during read-only diagnostics.

## 2026-11-14 - FINAL RELEASE STATE: BOTH HOSTS LIVE

- Vercel READY: dpl_CdL9zrdL83T6hQYFpa7ZQdfMx6HY.
- Render LIVE: dep-dbs14vek1f9s7380cv9g.
- Both hosts run commit 5720e945c0dcf6444ef6309c5138c1524149e535 on deploy/render-failover.
- Render smoke: health, public jobs, and NSRP HTTP 200; MongoDB/Firebase/Gemini ready; protected AI/admin routes correctly 401 without auth; NSRP first-event dropdown tests pass at 390/1250px; resume photo/education gates pass; login UI verified.
- Render build: NSRP/resume 30/30, ESLint, Vite, Flutter release web build, deployment package all passed.
- No live applicant AI extraction or applicant-data write was used for the deployment smoke. A controlled synthetic end-to-end Gemini extraction/matching test remains a separate validation item.

## 2026-11-14 - Resume Builder persistence and large resume upload (release pending)

- Career-field selections now commit on the first native input event and are protected from delayed Flutter draft restoration; the new-entrant path clears stale optional skills.
- Resume documents above 3 MiB use authenticated 1 MiB chunks (maximum 20 MiB) and assemble into the existing owner-scoped GridFS bucket; Gemini receives verified owner-scoped artifact IDs rather than oversized inline request bodies.
- Registration reuses the saved GridFS artifact ID for preview/final extraction; AIProcessingScreen attaches IDs returned by a successful retry upload; profile resume replacement also reuses its stored ID.
- Validation: backend 330/330; React 33/33; ESLint and Vite build passed; Flutter 291/291; Flutter analyzer exited 0 with 104 info-level findings, zero warnings/errors.
- Vercel and Render deployment plus production smoke checks are pending.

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


## 2026-12-05 - Facebook poster-image upload and OCR review

- Extended the existing facebookJobPosts review queue with optional one-image poster attachment (JPG/PNG/WEBP, maximum 5 MiB), private original-image preview, OCR status/text/confidence and OCR retry.
- Original image bytes are stored in the existing private profileArtifacts GridFS bucket with category=facebook_job_poster, the exact Facebook queue record ID and uploader UID in metadata. Preview verifies ownership metadata, is Admin-only, and returns private, no-store/nosniff headers.
- Reused extractResumeImageTexts / Tesseract / canvas; no new OCR dependency or external OCR provider was added. Invalid signatures and oversized images are rejected; replacement removes the previous stored image after the new record is saved.
- OCR output remains unverified evidence. The review dialog shows the original Facebook text and poster transcription separately; the actual job-description field starts blank. IT Admin must independently verify all published facts. Existing public serialization excludes internal Facebook source text, poster metadata and OCR transcription.
- Added regression tests for private GridFS ownership, preview, OCR retry, low-confidence and null-confidence behavior, oversized/mismatched image rejection, replacement cleanup, cross-post isolation, protected routes and public-feed privacy.
- Scoped feature commit: 32713ad (feat(facebook): add private poster image OCR review), applied directly to production deploy/render-failover tip ff554ef after a concurrent remote update. This keeps the newer production README/deployment and Jobs-card fixes and excludes nine unrelated commits from the original local sync branch.
- Verification before release: backend suite 358/358 passed; Flutter full suite 301/301 passed; Admin responsive-navigation test 1/1 passed; focused Facebook tests 21/21 passed; new Facebook screen analyzer reported no issues. The combined analyzer has only eight info-level notices in older shared API-client code.
- Production deployment verified 2026-12-05: feature commit 32713ad and release/docs commit 1ac8b43 are on deploy/render-failover. GitHub reports the Vercel peso-jobkonek deployment check Success (deployment record BP4ceDvyo5Vt1CgMDvrAZXyjihX4).
- Cache-busted production main.dart.js bundles on both Vercel primary and Render failover contain Facebook Job Intake, poster upload and OCR evidence UI.
- Production smoke on both hosts: /api/health HTTP 200 (MongoDB connected), /api/public/jobs?limit=1 HTTP 200, /nsrp/ HTTP 200. Render /healthz HTTP 200. Unauthenticated /api/admin/facebook/jobs/status returns HTTP 401 on both hosts, as expected.
- No authenticated live poster upload was performed because no Admin session was used for this deployment check. Local tests cover upload, private preview, OCR retry and ownership validation. No Meta Page credentials were configured or live-synced.
- No Meta Page credentials were configured or live-synced. Video/Reels ingestion and AI extraction are not implemented. No credentials or secrets were added to Git.