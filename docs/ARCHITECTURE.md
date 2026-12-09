# iCampus Architecture

Reviewed: 2026-12-09. Product: `iCampus` for RRM Campus Janakpur. Android package: `np.edu.tu.icampus`. Firebase project: `kitab-53359` (`893270238418`).

## Product boundary

The start route is a workspace selector, not an authentication portal. It opens one of two independent domains:

```text
iCampus Android shell / Firebase Hosting web app
  ├─ Campus workspace
  │    Android native HRM connector -> http://202.70.90.7:801
  │    Identity: HRM employee 315037; no Firebase/Google identity
  │    Data: profile, attendance, calendar, HRM application records
  └─ Course workspace
       Firebase Authentication (Google) -> user's learning identity
       Firestore users/{uid}/state/learning -> private learning state
       HTTPS Cloud Functions -> shared class/ERP and authenticated AI APIs
       Bundled public catalog -> offline-capable syllabus and study material
```

**Campus** is an official, read-only viewer. On Android, `CampusBridge` communicates with the upstream HRM directly; the computer does not host a required backend. The native session store encrypts credentials and cookies using AES-GCM with an Android Keystore key. First connection is one-time per phone; sign-out deletes the remembered session. The upstream is plain HTTP. At-rest encryption does not protect the network path; the HRM operator must provide HTTPS for that risk to be removed. The Android network security config permits cleartext only to `202.70.90.7`.

The browser-only Campus path is separate: it uses `/api/campus` and a server-sealed session from Cloud Functions. That path is not operational until Functions and `CAMPUS_SESSION_KEY` are deployed. HRM data and credentials must never be written to Firestore or exposed to the Course workspace.

**Course** uses Firebase Authentication with Google. Public bundled material and local planner/study state can be used without signing in. Authenticated Firestore state is scoped to `users/{uid}/state/learning`; shared classes and lecturer/student workflows use the authenticated ERP API. Campus identity is not a fallback for Course profile or dashboard personalization. Google identity is never used for Campus HRM.

**Public information** is a dated, attributed catalog of official links and snapshots. Public TU/RRM/PSC announcements are educational reference material; they are not HRM attendance records. A live feed is optional and must preserve the last successful snapshot on failure.

## Components

- `app/web/index.html`: shell, workspace-specific navigation, page mount.
- `app/web/main.dart`: route selection, Firebase learning state, native Campus bridge client, attendance views and shared render helpers.
- `app/web/entry.dart`: workspace chooser, Campus setup/error states, and Campus-only profile.
- `app/web/workspace.dart`: Course classes, planner, resources, course dashboard, and shared class workflows.
- `app/web/official.dart`: Campus record, public notices, and official-source links.
- `app/web/firebase-bridge.js`: Firebase Authentication and owner-scoped Firestore SDK calls.
- `app/web/data/`: public, bundled syllabus, learning, resource, notice, and endpoint catalogs.
- `android/app/src/main/java/np/edu/tu/icampus/`: WebView shell, native Google credential flow, and HRM client/session store.
- `functions/index.js`, `functions/workspace.js`, `functions/official_notices.js`, `functions/groq_client.js`: deployable server code for Campus browser gateway, ERP/class operations, public feeds, and authenticated Groq requests.
- `firestore.rules`: owner-only validation for private learning state. Shared ERP writes are not open to clients.

## Auth and data contracts

| Data | Authoritative owner | App persistence | Not allowed |
| --- | --- | --- | --- |
| HRM credentials/session | RRM HRM user | Android Keystore-encrypted phone storage; server-sealed browser token only if deployed | Firebase Auth, Firestore, local analytics, source control |
| Staff attendance/profile/apps | RRM HRM | In-memory app view only | Course profile, Firebase learning document |
| Google identity | Firebase Auth | Firebase-managed auth persistence | Campus HRM username/password substitution |
| Notes, bookmarks, lesson progress, settings, quiz summaries | Individual learner | Per-user local cache and `users/{uid}/state/learning` | Cross-user reads or HRM records |
| Shared courses, roster, assignments, grading | iCampus ERP API with verified user/role | Cloud data only when the API is deployed | Unauthenticated client writes or fabricated campus records |
| Notices, syllabus metadata, source links | Issuing official authority | Dated public catalog; optional server cache | AI-generated deadlines presented as official |

The Android HRM credential is fixed to the requested employee mapping `315037`; it is not a shared-campus user directory. Multi-user institutional attendance requires the HRM owner to support per-user mapping and authorizations.

## Cloud APIs

Cloud Functions source currently defines:

- `/api/campus/health`, `/session`, `/export` for browser HRM access.
- `/api/erp/*` for authenticated class, roster, assignment, submissions, and planning workflows.
- `/api/learning/health`, `/official/notices`, `/youtube/references`, and authenticated `/ai/ask`, `/ai/translate`, `/ai/generate-test`, `/ai/grade-answer`.

The source is not the same as a deployed service. The project currently uses Firebase Spark, which does not provide the required Cloud Functions/Secret Manager deployment. Until an authorized billing upgrade and deployment, expect those URLs to return unavailable/404; do not claim remote classes, AI, live notice ingestion, or browser HRM are live. Firebase Hosting can deploy independently. AI keys stay server-side as `GROQ_API_KEY`; never put a Groq key in Dart, JavaScript, Android resources, or the Git repository. Respect provider quotas and retry-after signals.

## Security and content integrity

- Firestore rules allow only the authenticated owner to read/write their own bounded learning state and deny all other direct access.
- Verify email and roles on server APIs. Client UI role checks are presentation only.
- Keep HRM and learning requests, caches, error reporting, and account actions separate.
- Never log secrets, access tokens, HRM credentials, private notes, or full attendance exports.
- Cite and link official sources. Check any current deadline at the issuing source.
- Use only open, licensed, or link-only educational material. Do not bulk-scrape access-controlled, private, or terms-restricted websites/social networks. Add each source only after a permissions, quota, copyright, and retention review.

## Build and acceptance

Commands and environment setup are in [DEVELOPMENT.md](DEVELOPMENT.md). Release readiness requires automated tests, Firebase deployment checks, separate-account security tests, and visual/interaction tests on the target Android phone. `dart analyze` alone does not establish end-to-end operation.
