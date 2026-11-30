# PESO JobKonek ? Functionality and Verification Status

Last review: 2026-11-30

## Current project and deployment summary (2026-11-30)

This dated summary supersedes older deployment links and architecture statements below wherever they conflict.

### Public application links

- **Vercel application (maintainer-confirmed):** https://peso-jobkonek.vercel.app/
- **Independent Render fallback:** https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com
- The former `https://peso-psi.vercel.app/` address appears in older notes and metadata; it is not the preferred public link.

The Vercel URL was explicitly confirmed by the project maintainer on 2026-11-30. The Render service's last detailed successful production health checks recorded in this repository are dated 2026-11-15. This documentation update does not independently establish either host's current runtime health.

### Current architecture correction

- Application roles are **Jobseekers** and **IT Admin**. This is not a PESO Admin system.
- Flutter is the main application UI; `react_workspace/` supplies the embedded React/Vite NSRP and resume workspace.
- The authenticated Node.js/Express API in `backend/` owns application persistence.
- MongoDB Atlas stores application records and GridFS stores private resume/document files.
- Firebase Authentication is used for sign-in and identity verification; it is not the application's profile/document database.
- The Go/ISCO-08 Mini-AI supplies explainable career-discovery signals. Gemini can assist intake/explanations but must not invent qualifications or replace employer/PESO human decisions.

**Superseded historical statements:** Older sections below may describe Firestore profiles or Firebase Storage as the active persistence layer, or present `peso-psi.vercel.app` as the public application URL. Those descriptions are historical and do not override the current architecture and links above.

### Hosting and branch ownership

- Vercel project: `peso-jobkonek`; Vercel team/account in the deployment record: `ferrerajoshlander-1268`; production source branch: `deploy/render-failover`; URL: https://peso-jobkonek.vercel.app/
- Render fallback service: `peso-jobkonek-failover-jlf-2026-tlgb`; source branch: `deploy/render-failover`; URL: https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com
- Both current services are documented as following `deploy/render-failover`. The repository's default `main` branch is not the production source for these two current services.
- The older Vercel project `peso` and `peso-psi.vercel.app` hostname are legacy and not the preferred app link.
- Verify the deployed commit on each host after a release.
- Render health checks: `/healthz` and `/api/health`. Shared app checks: `/` and `/nsrp/`.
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

## Admin registered-user management

- **Implemented in source; deployment/live test pending:** The admin account page now uses paginated Firebase Authentication user records joined with profile fields.
- **Implemented in source; deployment/live test pending:** Callable functions require the verified Firebase Authentication custom claim `admin: true`. The deployed admin UID must be explicitly configured; a Firestore profile role alone is not sufficient. User-facing clients cannot set their own custom claim.
- **Implemented in source; deployment/live test pending:** Edit name/email/phone/location/education/employment/title/bio; disable or enable a job-seeker account; permanently delete a job-seeker auth account and attempt to clean its Storage prefix and Firestore document tree.
- **Safety behavior:** The current administrator cannot delete or edit their own account from this screen. Accounts with the admin role/custom claim cannot be edited or deleted through these endpoints. Role changes are intentionally excluded from the edit payload.
- **Local UI-only preview:** Flutter debug runs accept username admin and password admin only to open the Admin security gate. Firebase verification is still required before any Admin tab appears; the shortcut creates no Firebase session and is disabled in release builds.
- **Not yet verified:** These admin functions require deployment before they can be called. The existing administrator must have the Firebase Authentication custom claim `admin: true`. Run the one-time claim script only from a trusted workstation with credentials authorized to administer the project. No real account has been edited, disabled, or deleted as part of the source implementation. Deletion can return a cleanup warning if Cloud Storage or Firestore cleanup fails; review audit logs if that happens.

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
