# iCampus Architecture

Last reviewed: 2026-12-09.

## Product boundaries

- **Campus HRM** owns employee 315037's attendance, profile, calendar and application history. Android talks to the campus HRM service through its native, origin-restricted bridge. Its credentials and records are not learning data and must not be copied to Firestore.
- **Learning** owns personal study progress, coursework, notes, bookmarks and class activity. The Android application bundles the interface and reference catalog. Firebase Authentication identifies the learning account; Firestore stores private progress under `users/{uid}/state/learning`. Shared class records go through the authorization-checked ERP API.
- **Public information** contains clearly attributed links and dated snapshots of public campus, TU and PSC notices. An optional server-side feed checks supported official sites; source pages remain authoritative.
- **AI** is a server-side service. The client sends a learning request with a Firebase ID token. The service reads `GROQ_API_KEY` from Secret Manager, validates the caller and calls Groq. It must never ship a provider key in the app or expose HRM credentials to the model.

The bundled Android UI uses the Firebase Hosting origin for consistent same-origin API calls and Firebase authentication. This does not mean the user should need to visit a separate Firebase page. The debug build uses the project's public Web OAuth client ID, and its SHA-1 is registered with the Firebase Android app; a release signing certificate must be registered separately. Native sign-in must still be verified on the target device. Firestore is not a substitute for a server holding third-party API secrets.

## Deployment and dependencies

Firebase project: `kitab-53359` (`893270238418`); Android package: `np.edu.tu.icampus`. Firebase Hosting serves the web build. Cloud Functions provide `/api/learning`, `/api/erp` and the browser's campus gateway. Functions and Secret Manager require a project with the relevant services and billing enabled. Without these deployed APIs, the bundled catalog works, while shared classes, live server notice refresh, web HRM and Groq AI cannot be claimed as operational.

Android HRM has a separate device connector and can remember credentials using Android Keystore. The official HRM upstream is HTTP: local encryption does not encrypt credentials or records over the network. The campus operator must provide HTTPS or a trusted secure connection to remove that risk.

## Data and AI integrity

- Every notice includes its source URL and last successful retrieval date. A failed refresh must preserve the old date and indicate stale data.
- Official deadlines, syllabi and eligibility come from the issuing authority. AI is a study aid and must not present invented dates as facts.
- Groq requests use bounded timeouts and one short retry only when the provider explicitly supplies a short `Retry-After`. Longer rate limits are surfaced to the caller. Do not rotate keys or providers to circumvent limits.
- Offline practice is identified as catalog material. A generic revision checklist is not a grade; the server must never invent a numeric score when AI is unavailable.
- Do not log API keys, HRM passwords, bearer tokens, private answers or HRM records. Provider keys supplied in chats should be rotated and entered through the secret manager, not committed.

## Code map

- `android/app/src/main/java/np/edu/tu/icampus/`: Android shell, native sign-in, and HRM connector.
- `app/web/main.dart`, `workspace.dart`, `official.dart`: interface and domain-specific actions.
- `app/web/firebase-bridge.js`: Firebase Auth and user-owned Firestore learning state.
- `app/web/data/`: bundled study catalog and dated public source metadata.
- `functions/index.js`, `workspace.js`, `official_notices.js`, `groq_client.js`: authenticated APIs, public notice ingestion and provider client.
- `firestore.rules`: owner-scoped learning-state access; shared ERP data is accessed via the API.

## Validation

Run `dart analyze` and compile `web/main.dart` from `app/`; run `npm --prefix functions run check` and `npm --prefix functions test`; build `android/` with `gradlew.bat assembleDebug lintDebug`. Test auth, cloud sync, HRM and AI end to end against actual configured services before declaring them live. Test the installed APK on the target device after every bundled web change.
