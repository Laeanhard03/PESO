# Google registration and email verification Implementation Plan

> **For agentic workers:** Use native inline implementation in the existing production worktree; do not delegate this task.

**Goal:** Make Google registration autofill verified identity and avatar, move residency collection to immediately after email verification, and distinguish verification from later setup failures.

**Architecture:** Keep Firebase Auth as the source of verified identity and the Node API as the owner-scoped profile/residency store. Add a registration residency step in the existing AuthPage, then carry the trusted Google photo URL to the existing profile avatar UI with the private uploaded artifact taking precedence.

**Tech Stack:** Flutter/Dart, Firebase Auth, Express/MongoDB, Vercel Git deployment.

**Spec:** `docs/superpowers/specs/2026-12-13-google-registration-and-email-verification.md`

## Global Constraints

- Preserve explicit Terms and Privacy consent.
- Keep the backend verified-token requirement.
- Collect barangay and full address immediately after verification.
- Do not overwrite an existing private photo artifact with Google profile data.

## Review Focus

- A verification link clicked in another tab/device is detected after user reload, app resume, and polling.
- Automatic polling reports post-verification API failures as account-setup failures, not unverified email.
- Google account registration skips password/avatar upload but preserves required consent and residency.
- Google accounts without a photo fall back to the selected default avatar.
- Email/password registration retains custom uploaded photos.

---

### Task 1: Registration entry and verified transition

**Files:** `lib/peso_ui/Login_register_pages/register_ui.dart`, `lib/peso_ui/Login_register_pages/auth_ui.dart`, and focused Flutter tests.

- [x] Remove barangay/address requirements from pre-auth registration and Google sign-in.
- [x] Carry identity, consent timestamps, manual avatar bytes, and Google photo URL into the post-verification step.
- [x] Advance Google users directly when Firebase reports verified; keep email/password users on the verification screen.
- [x] Add regression assertions for no location requirement before auth and post-verification routing.

### Task 2: Residency and setup error state

**Files:** `lib/peso_ui/Login_register_pages/auth_ui.dart`, a focused residency widget if needed, `lib/peso_services/auth_service.dart`, and auth tests.

- [x] Add a validated barangay/address view shown immediately after verification.
- [x] Save profile, consent, and residency there, then continue existing onboarding.
- [x] Separate `email not yet verified` from visible retryable profile/consent/residency errors.
- [x] Ensure refreshed Firebase user and ID token state are used before authenticated API calls.
- [x] Add regression assertions for the verification state transition and visible setup failure behavior.

### Task 3: Google profile photo

**Files:** `backend/server.js`, `lib/peso_ui/User/user_profile_avatar.dart`, `lib/peso_ui/User/user_ui.dart`, `lib/peso_ui/User/user_job_feed_tab.dart`, `lib/peso_ui/User/user_account_tab.dart`, and focused tests.

- [x] Set new Google-backed profiles to use the provider photo as their avatar when present.
- [x] Render a validated Google photo URL as an avatar fallback; keep private uploaded bytes first and show a safe icon on image-load failure.
- [x] Verify the registration preview and existing profile surfaces use the same photo behavior.

### Task 4: Verification and release

**Files:** existing focused Flutter/backend tests and deployment refs.

- [x] Format, analyze, run the focused backend route test, and build the Flutter web app. Flutter widget tests were attempted but the Windows PDFium hook stopped before assertions because no C++ compiler is configured.
- [x] Review the diff and confirm no unrelated working-tree changes are included.
- [ ] Commit and push the resulting commit to GitHub `main` and the Vercel production branch `deploy/render-failover`.
- [ ] Confirm a READY production deployment built from the pushed commit and verify the live site responds.
