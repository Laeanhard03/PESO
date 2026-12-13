# Google registration and email verification

## Goal

Let applicants use Google to fill their PESO identity and profile photo, while making email verification reliably advance registration and collecting Montalban residency details immediately afterward.

## User flow

- Terms and privacy choices remain explicit and required before either registration method.
- Google registration takes the verified name and email from Firebase and the profile photo from the Google identity. It skips manual name, email, password, and avatar setup.
- Email/password registration keeps its existing name, email, password, and optional phone inputs, then waits for the Firebase verification link.
- Once Firebase reports a verified email, registration advances to a residency step for barangay and full address. These fields are collected immediately after verification and before resume/NSRP onboarding.
- Successful residency save continues to the existing resume and NSRP onboarding flow.
- Verification state and subsequent account-setup errors are shown separately. A profile/consent/residency API failure must not be described as an email-verification failure; it must remain visible and retryable.
- Google photo is used as the default account avatar when present. A user-uploaded private profile artifact continues to take precedence.

## Constraints

- Firebase remains the identity and email-verification authority; the backend continues requiring a verified Firebase ID token.
- Do not infer or auto-accept Terms, Privacy Notice, or personal-data consent from Google sign-in.
- Do not claim Google supplies a phone number, barangay, or street address.
- Preserve the existing account session, profile ownership, and applicant onboarding behavior.
- Do not replace an existing private uploaded photo with a provider photo when refreshing an existing account.
