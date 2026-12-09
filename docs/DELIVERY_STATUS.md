# Delivery Status

Updated: 2026-12-09. This is a candid implementation ledger, not a marketing checklist.

## Available in the repository

| Area | Implemented | Verified / limitation |
| --- | --- | --- |
| Workspace entry | Campus and Course selector; separate nav and route scopes | Desktop and 360/390px browser smoke passed with no horizontal overflow or JavaScript errors. Phone screenshot and tap-through still pending. |
| Campus attendance | Native Android HRM client for employee `315037`; report, calendar, profile, and application views | Uses the real upstream HTTP service. Current device connection and live HRM credentials must be tested on the target phone. HTTP transport is a known security risk. |
| Campus persistence | Android Keystore-encrypted remembered session; sign-out clears it | Source path implemented; renewal/sign-out acceptance on phone pending. No Campus credential is in Firebase. |
| Course identity | Firebase Google Auth bridge; Android native Google credential exchange | Firebase project/app configuration is in source. Real-device Google login/restart acceptance pending. |
| Personal learning data | Firestore owner path plus local cache and security rules | Client/rules are implemented. Cloud sync and cross-user isolation need live Firebase tests. |
| Local Course tools | Five bilingual philosophy lessons with readings, source links, objectives and notes; a 10-item tagged MCQ bank; scored tests, answer explanations, attempt history, bookmarks, and lesson progress | End-to-end dashboard → lesson → test → review → saved attempt/reload passed in a desktop browser. Phone viewport check is recorded below. Initial content is a study aid, not an officially reviewed TU syllabus transcription. |
| Shared classes / lecturer workflow | ERP API implementation exists in Functions source | Not operational while Functions are undeployed. Do not claim real class collaboration is live. |
| Groq AI | Server-side ask/translate/test/grade code and fallback logic exist | Not operational until Cloud Functions and Secret Manager are enabled, secrets are set, and API calls are verified. No provider key should be in app source. |
| Official notice feed | Dated bundled source catalog and Functions feed code | Snapshot is usable; live refresh requires deployed Functions. Verify deadlines at official sources. |
| Android package | WebView shell and Firebase Hosting URL configured | Version `1.3.0` previously built and linted. Target phone installation and visual acceptance remain. |
| Campus CRM/ERP | Not implemented | Admissions, student records, fees, exams, transcripts, HR/payroll, library circulation, inventory, and campus-wide reporting need authorized scope and integrations. |

## Current service constraints

- Firebase project: `kitab-53359`, project number `893270238418`.
- Current static app is deployed at `https://kitab-53359.web.app/`; the developer PC is not the production app server. Hosting deploy warned that the Campus, Learning, and ERP function endpoints do not exist yet.
- The project is currently on Spark. Functions/Secret Manager-backed services cannot be considered deployed or available. A project-owner billing decision and actual deployment are pending.
- HRM endpoint: `http://202.70.90.7:801/`. Credentials are exposed to the upstream network path because HTTP is not encrypted. Android storage encryption only protects the saved local copy.
- Employee mapping `315037` is personal. Scaling Campus attendance to many people requires per-user HRM mapping and explicit authorization from RRM.
- Target Android phone is currently advertised by ADB mDNS at `192.168.1.227:36331`, but the TCP connection is refused. Obtain the phone's current wireless-debugging connect port, install `android/app/build/outputs/apk/debug/app-debug.apk`, and repeat visual and interaction tests.

## Study Studio acceptance (2026-12-09)

- Five core lessons now contain bilingual reading sections, exam-writing guidance, and references. Each unit links to an open philosophy reference; the official FoHSS syllabus remains the authority for current course scope.
- Bundled practice contains 10 tagged MCQs across Pramana/Nyaya, Carvaka, ethics/Loksewa, Buddhist philosophy, Vedanta, and Western philosophy. Tests include distractors, answer keys, and explanations and remain usable with the AI service offline.
- A test attempt is recorded only after submission. Objective questions are scored; written questions from AI-generated tests are presented for rubric-based self-review and are not given a fabricated numeric score. Attempt history is stored with learning state and is excluded from Campus HRM data.
- Local and production Firebase Hosting browser acceptance: dashboard continuation opens the next lesson; a five-question set submits and reviews; state survives reload; no browser exceptions. Mobile-width layout was checked at 390px with no horizontal overflow. This is browser emulation, not a target-device acceptance test.

## Next actions, in order

1. Compile JavaScript, build Android APK, run lint, and inspect the workspace selector, lesson reader, and quiz at desktop and phone viewport sizes.
2. Install to the reachable Android phone and validate the two choices, one-time Campus connect, saved-session reopen, sign-out, Google course sign-in, and no cross-domain leakage.
3. Ask the Firebase project owner to enable the required plan/services before deploying Functions and secrets.
4. Test remote class data, AI, notice refresh, and security rules using distinct student/lecturer accounts.
5. Do not label the application enterprise CRM/ERP until the separate campus discovery scope has been approved and delivered.
