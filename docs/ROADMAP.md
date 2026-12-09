# iCampus Delivery Roadmap

This is the staged product plan. Current implementation and blockers are listed in [DELIVERY_STATUS.md](DELIVERY_STATUS.md). Items are not complete merely because code exists; each needs a test against its real service.

## Milestone 1: Two trustworthy workspaces

- [x] Start screen selects Campus or Course.
- [x] Separate navigation, data routes, and profile views; remove Campus records from Course dashboard/settings.
- [x] Configure employee `315037` as the personal HRM mapping; Android can encrypt remembered credentials with Keystore.
- [ ] Rebuild, install, and visually accept the workspace chooser, attendance, and Course dashboard on the target Android phone.
- [ ] Verify HRM login, renewal, sign-out, month/office controls, and error recovery on the target network.
- [ ] Obtain HTTPS support or a trusted TLS endpoint from the campus HRM owner.

## Milestone 2: Firebase Course account and cloud workflows

- [x] Configure Firebase project and Android app identity; Google sign-in and Firestore client code are present.
- [x] Add owner-only Firestore rules for private learning state.
- [ ] Verify Google sign-in, restart persistence, per-user data isolation, offline edits, and conflict/retry behavior on device.
- [ ] Enable the required Firebase billing/services with the project owner; configure `CAMPUS_SESSION_KEY` and `GROQ_API_KEY` through Secret Manager.
- [ ] Deploy Hosting, Functions, and rules; smoke-test ERP APIs and confirm no endpoint depends on a developer PC.
- [ ] Run student and lecturer acceptance tests for class creation/join, announcements, assignment submission, grading, and permissions.

## Milestone 3: Learning content and AI

- [x] Bundle initial TU Philosophy/Darshan Shastra, Loksewa, official links, and local study/planner features.
- [x] Add a local-first lesson-to-test loop: bilingual reading, tagged MCQs, answer explanations, submission scoring, persisted attempt history, and dashboard resume to the next lesson.
- [ ] Review and align every lesson and question against the current official TU syllabus; add Nepali translations with academic review.
- [ ] Build a source-indexed book/reference shelf using open-licensed content or official links; attach provenance and license.
- [ ] Deploy and test AI ask, translation, test generation, and grading with authenticated calls, quota handling, safe fallbacks, and visible citations.
- [ ] Add timed/editable mock-test sessions, written-answer drafts, and reliable resume/review behavior for unfinished attempts.
- [ ] Review accessibility, Devanagari fonts, screen-reader semantics, offline mode, and responsive layouts.

## Milestone 4: CRM/ERP discovery with RRM

Institution-wide CRM/ERP is a separate project requiring written campus sponsorship and source-system access. Scope and acceptance must be approved before storing real student/staff records.

- [ ] Agree on authorized modules, user roles, data owners, retention, consent, audit, recovery, and support.
- [ ] Model admissions/enquiries and student records only after RRM confirms source systems and field definitions.
- [ ] Add finance/fees, exams/results, transcripts, library, room scheduling, HR/payroll, inventory, and reporting only with approved integrations and field-level permissions.
- [ ] Threat-model, privacy-review, migrate test data, and run department acceptance before production.

## Release gate

Ship only when builds and unit/integration tests pass, rules are audited, cloud endpoints are deployed and monitored, data boundaries are verified with two distinct accounts, secrets are absent from artifacts, and the installed Android app passes real-device checks. Keep an explicit known-issues list and rollback plan with every release.
