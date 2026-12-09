# iCampus Delivery Roadmap

This is a prioritized engineering plan, not a claim that all features exist.

## 1. Make the current paths work end to end

1. Test native Google sign-in with the configured debug certificate and project Web OAuth client, restart restoration, per-user Firestore isolation, offline writes and recovery. Register the release signing certificate before distributing a release build.
2. Deploy and test the three Cloud Functions and their required secrets after the project supports Functions/Secret Manager. Verify the authenticated learning API and independent ERP class workflows with real accounts.
3. Install the Android build and test the real HRM connection for employee 315037, saved credential renewal, sign-out, changing month and errors. Obtain an HTTPS endpoint from the campus operator.
4. Verify Groq ask, translation, generated tests and answer feedback with a rotated server-side key, and confirm behavior on exhausted quota and downtime. Track request and token usage without logging content or secrets.

## 2. Research and content ingestion

1. Begin with RRM, TU FoHSS, TU examinations and PSC official sources. Store source, URL, publication date, retrieval date and license/usage information. Keep snapshots and show stale or failed source status.
2. Add permitted discovery APIs and public/open resources individually, with per-source quotas, conditional requests, content-size limits, clear provenance, deduplication and a removal process. Prefer metadata and links over copying full text.
3. Add librarian/lecturer review for high-impact official information. Index only sources whose terms permit the intended use. Reddit and social sources require their own access and usage rights and must never be represented as official notices.
4. Moodle integration requires an institution-provided instance and authorized credentials; its available web-service functions are instance specific. It is not an open endpoint catalog that can be scraped indiscriminately.

## 3. Learning experience

Add syllabus-aligned lesson coverage, properly licensed books and citations, topic search, completed-lesson progress, interactive quizzes with saved attempts, answer review, lecturer-authored classes, assignments and deadlines. Test Nepali and English across phone and desktop, accessibility and offline states. AI answers should cite supplied source material and state when verification is needed.

## 4. Institutional ERP, only with campus authority

Admissions, finance, exams, transcripts, payroll and other institution-wide workflows need authorization, data ownership, roles, integrations, audit trails, retention policies and acceptance tests with RRM. Do not populate them with fabricated data or imply campus approval.

## Completion gates

Every milestone needs a documented data contract, access rules, automated tests, deployment instructions, rollback path and on-device acceptance check. Preserve the separation between campus HRM and learning accounts throughout.
