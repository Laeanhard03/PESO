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

Use the Vercel URL as the normal application link. Use the Render URL when the Vercel host is unavailable. These URLs were recorded from the project maintainer's confirmation and existing deployment records; updating this README does not itself verify either host's live health.

### Vercel primary

- Vercel project: `peso-jobkonek`.
- Vercel team/account in the deployment record: `ferrerajoshlander-1268`.
- GitHub repository: `Laeanhard03/PESO`.
- Production source branch recorded for this project: `deploy/render-failover`.
- Canonical app URL confirmed by the maintainer: https://peso-jobkonek.vercel.app/
- Flutter serves at `/`; the embedded React NSRP/resume workspace is served at `/nsrp/` and `/nsrp/resume`; the same-origin Express API is routed under `/api/`.
- The separate legacy Vercel project named `peso` and its old `peso-psi.vercel.app` hostname are not the preferred production entry point.
- MongoDB, Firebase Admin, and Gemini credentials belong in this project's server-side Production environment. Never commit credentials or expose them to Flutter/React client code.

### Render independent fallback

- Public fallback URL: https://peso-jobkonek-failover-jlf-2026-tlgb.onrender.com
- Render service: `peso-jobkonek-failover-jlf-2026-tlgb`.
- Source branch: `deploy/render-failover`.
- Region/plan in the deployment record: Singapore / Free.
- Service health route: `/healthz`; API health route: `/api/health`.
- The recorded deployment packages the Flutter web app, embedded React/Vite NSRP/resume workspace, and the existing Node/Express API into the same Render service.
- The fallback uses the existing MongoDB Atlas database and Firebase project. It does not create a second applicant database.
- Render Free services can sleep after inactivity and need time to wake. Treat this as a fallback tier, not an always-on guarantee.
- The latest detailed deployment verification retained in `SYSTEM_STATUS.md` is dated 2026-11-15. Re-run the health checks before describing the fallback as currently healthy.

### Branch and release coordination

The current independent Vercel primary and Render fallback are both documented as following `deploy/render-failover`:
- Vercel project `peso-jobkonek`: production branch `deploy/render-failover`.
- Render service `peso-jobkonek-failover-jlf-2026-tlgb`: source branch `deploy/render-failover`.
- The repository's default `main` branch is not the production source branch for these two current services. A push to `main` alone does not update them.
- Verify the deployed commit on both platforms after a release.
- The `backup/stable` branch is a rollback checkpoint, not a production deployment branch.

### Deployment smoke checks

After a release, verify the following endpoints on both hosting URLs:
- `/` — Flutter application.
- `/nsrp/` — embedded React NSRP/resume workspace.
- `/api/health` — API health.

Also verify `/healthz` on Render. For authenticated acceptance, test with an authorized account; an unauthenticated HTTP 401 only confirms that a protected route is guarded.

### Historical hostname

Older deployment notes and Vercel project metadata reference `https://peso-psi.vercel.app/`. That is not the preferred public link in this README. Use the maintainer-confirmed Vercel URL and the Render fallback listed above. Do not treat the old hostname as proof that the new Vercel URL is configured as a domain alias.

### Application build layout

The source folder `react_workspace/` is not a separate Vercel or Render project; it provides the NSRP and resume screens embedded inside the Flutter app. The build scripts `scripts/vercel_install_flutter.sh` and `scripts/vercel_build_flutter.sh` install the required Flutter/React/backend dependencies, build Flutter into `build/web`, build Vite with `/nsrp/` as its public base, and copy the generated assets into `build/web/nsrp`.

The Node/Express backend lives in `backend/`. Vercel routes `/api/:path*` through `api/index.mjs`; the Render service starts the same backend from the repository. MongoDB, Firebase service-account, and Gemini secrets remain in hosting environment settings, never in source control.

### Rollback and operational safety

1. Review and test changes before updating either deployment branch.
2. Roll back with a reviewed revert commit; do not force-push `main` or move `backup/stable` automatically.
3. Preserve uncommitted local changes and never create duplicate backend, React, or database projects to work around a hosting issue.
4. Keep Firebase Authentication for identity only. MongoDB Atlas/GridFS remains the application profile and private-document data path.
