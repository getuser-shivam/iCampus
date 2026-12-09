# iCampus

iCampus has two intentionally separate workspaces. It is designed for RRM Campus Janakpur and Tribhuvan University.

| Workspace | Account and source | Scope |
| --- | --- | --- |
| **Campus** | Official RRM Campus HRM account and endpoints | Employee `315037`, attendance, monthly report, calendar, profile, and HRM application history. HRM credentials and records do not enter Firebase. |
| **Course** | Google sign-in through Firebase Authentication; private study state in Firestore | Classes, coursework, planner, resources, TU BA Philosophy / दर्शनशास्त्र study, Loksewa preparation, notes, and progress. |

The app opens on a workspace chooser. Campus and Course use different navigation, identities, and data services. Course's public study material works without an account; Google sign-in is needed for account sync, class participation, and authenticated AI services. Returning Google sessions are restored by Firebase. Campus credentials are entered once on the phone, encrypted with Android Keystore for renewal, and removed when the user signs out. The HRM service currently uses HTTP, so credentials and data are not protected in transit; use a trusted network and request HTTPS from the HRM operator.

## Honest delivery state

- The web UI, Android WebView shell, Firebase Auth/Firestore client, learning catalog, local planner, and native Campus HRM connector are in the repository.
- Firebase project `kitab-53359` (project number `893270238418`) is configured in the app. Firebase Hosting is the app origin; a PC is not required to serve the app.
- Cloud Functions source exists for the ERP, campus web gateway, AI, and live notice feed. The project is on the Spark plan, so these functions and Secret Manager-backed AI are not deployed. Shared online classes, server AI, web HRM, and live notice refresh must not be presented as working until deployed and tested.
- This is a personal attendance + learning product, not a complete institution-wide CRM/ERP. Admissions, student information system, finance, exams, transcripts, payroll, and campus-wide reporting require campus-approved data and integrations.
- The workspace chooser and account boundary changes in this branch have passed `dart analyze`; Android installation and visual acceptance on the target phone still need a reachable wireless-debugging connection.

The exact feature state, dependencies, and acceptance criteria are tracked in [docs/DELIVERY_STATUS.md](docs/DELIVERY_STATUS.md), the architecture in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), and the staged plan in [docs/ROADMAP.md](docs/ROADMAP.md). Developer commands are in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Build

From the repository root in PowerShell:

```powershell
Set-Location app
dart pub get
dart analyze
dart compile js web/main.dart -O2 -o web/main.dart.js
Set-Location ../android
./gradlew.bat assembleDebug lintDebug
```

The Android WebView loads the Firebase Hosting origin (`https://kitab-53359.web.app/`) and uses a native connector for Google sign-in and Campus HRM on Android. Firebase web configuration and OAuth client IDs are public identifiers, not server secrets. Never commit HRM passwords, Campus session tokens, Groq keys, Firebase service-account keys, or signing keys.

## Android install

Pair from Android **Developer options → Wireless debugging → Pair device with pairing code**, then:

```powershell
adb pair <pairing-host>:<pairing-port>
adb connect <device-host>:<debug-port>
adb -s <device-host>:<debug-port> install -r android/app/build/outputs/apk/debug/app-debug.apk
```

The pairing and debug ports are different. On-device sign-in, report freshness, offline states, and small-screen layout must be checked after install; a successful build alone is not an acceptance test.

## Sources

The catalog links to [TU FoHSS](https://fohss.tu.edu.np/), [RRM Campus](https://rrmc.tu.edu.np/), and [Lok Sewa Aayog](https://psc.gov.np/). Official sources remain authoritative for syllabus revisions, announcements, deadlines, and eligibility. iCampus does not scrape private or access-controlled services and must respect each source's terms and copyright.
