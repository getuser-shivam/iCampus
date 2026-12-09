# iCampus

iCampus is the academic workspace for RRM Campus Janakpur, Tribhuvan University. The Android app bundles the same interface and course catalog as the web app.

| Workspace | Features |
| --- | --- |
| Students | Join classes with an invite code, follow announcements and deadlines, submit text or HTTPS links, and view grades and feedback. |
| Lecturers | Create courses, manage rosters, publish or archive assignments, links, announcements and events, and grade submissions. |
| Open study | Read the BA Philosophy syllabus, study lessons, take notes, open bundled practice questions, and prepare for Loksewa. |
| Personal tools | Search and bookmark resources, plan tasks on the device, and choose a light, dark, or device theme. |
| Staff attendance | Use a Campus HRM account to load an attendance report, calendar, and staff profile. |

The dashboards show teaching or student activity according to the verified academic account. Google sign-in restores the learning account on subsequent visits and can sync study progress. Campus HRM uses a separate account. Android can retain the HRM session for up to eight hours using Android Keystore, with opt-in and sign-out controls. The campus's existing direct HRM endpoint uses HTTP.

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
- The device-local syllabus, notes, practice questions, resource catalog, and planner can open without a cloud deployment. Shared class activity, web HRM access, and AI require their APIs. Android Google sign-in also requires the package's signing certificate and OAuth clients to be registered in Firebase.

After the project is on Blaze and the Cloud Functions API is available, configure the `CAMPUS_SESSION_KEY` and `GROQ_API_KEY` secrets in Firebase. The campus session key must be a random 32-byte value. Keep both secrets in Secret Manager.

```powershell
npm --prefix functions ci
npm --prefix functions run check
npx firebase-tools deploy --only functions,hosting,firestore:rules --project kitab-53359
```
