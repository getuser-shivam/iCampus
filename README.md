# iCampus

Architecture and deployment boundaries are documented in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), the delivery plan in [docs/ROADMAP.md](docs/ROADMAP.md), and reviewed integration candidates in [docs/SOURCE_RESEARCH.md](docs/SOURCE_RESEARCH.md).

iCampus is the academic workspace for RRM Campus Janakpur, Tribhuvan University. The Android app bundles the same interface and course catalog as the web app.

| Workspace | Features |
| --- | --- |
| Students | Join classes with an invite code, follow announcements and deadlines, submit text or HTTPS links, and view grades and feedback. |
| Lecturers | Create courses, manage rosters, publish or archive assignments, links, announcements and events, and grade submissions. |
| Open study | Read the BA Philosophy syllabus, study lessons, take notes, open bundled practice questions, and prepare for Loksewa. |
| Personal tools | Search and bookmark official and academic resources, plan tasks on the device, and choose a light, dark, or device theme. |
| Official public information | Search dated RRM Campus, TU FoHSS, and PSC notices, open source notices, and reach official syllabus, examination, library, and application portals. |
| Official staff workspace | View the personalized Campus HRM profile, monthly attendance and calendar, and leave, visit, field, and forgot-entry application history. |

The dashboards show teaching or student activity according to the verified academic account. Google sign-in restores the learning account on subsequent visits and syncs learning progress and shared class activity through Firebase. Campus HRM is a separate, read-only data domain; HRM records are never copied into Firestore. The public notice catalog is independent of both accounts and links to the issuing authority as its source of truth.

On Android, enter the HRM password once and leave **Keep this phone signed in** enabled to renew expired sessions automatically. The password and session cookies are stored together using AES-GCM with a key held in Android Keystore; sign out erases the stored record. The personalized employee ID is `315037`. Never add an HRM password to source code or Git. **The official HRM endpoint is HTTP, not HTTPS; credentials and data can be observed or changed in transit.** The on-device encryption protects stored data only and cannot protect this network connection. A secure deployment requires the HRM owner to provide HTTPS or a trusted HTTPS gateway.

The notice screen displays a checked snapshot in `app/web/data/official_notices.json`. `/api/learning/official/notices` can refresh the RRM and FoHSS feeds from a fixed host allowlist; PSC sources remain linked to the live PSC portal and bulletin. Verify every deadline in the original notice.

## Build and install on Android

Run from the repository root with Dart, the Android SDK, and JDK 17 installed.

```powershell
Set-Location app
dart pub get
dart analyze
dart compile js web/main.dart -O2 -o web/main.dart.js
Set-Location ../android
.\gradlew.bat assembleDebug lintDebug
adb connect <address>:<wireless-debug-port>
adb -s <address>:<wireless-debug-port> install -r app/build/outputs/apk/debug/app-debug.apk
```

Wireless debugging uses a separate pairing address and one-time code. If needed, open **Pair device with pairing code** on the phone and run `adb pair <address>:<pairing-port>` before connecting to the regular debug port.

## Shared services

- Firebase project `kitab-53359` serves the hosted site and `/api/erp`, `/api/campus`, and `/api/learning`. The Android package is `np.edu.tu.icampus`.
- Shared class records are managed by the ERP API. Firestore rules reserve direct client writes for each user's private study state.
- Grant staff access through Firebase Admin by adding the custom claim `lecturer: true` to the verified account while preserving its existing claims. Sign in again to refresh the role. To remove lecturer access, remove the claim and revoke that account's refresh tokens.
- The device-local syllabus, notes, practice questions, resource catalog, and planner can open without a cloud deployment. Shared class activity, web HRM access, and AI require their APIs. The debug signing SHA and project Web OAuth client are configured; a release signing SHA must be registered separately.

After the project is on Blaze and the Cloud Functions API is available, configure the `CAMPUS_SESSION_KEY` and `GROQ_API_KEY` secrets in Firebase. The campus session key must be a random 32-byte value. Keep both secrets in Secret Manager.

```powershell
npm --prefix functions ci
npm --prefix functions run check
npx firebase-tools deploy --only functions,hosting,firestore:rules --project kitab-53359
```
