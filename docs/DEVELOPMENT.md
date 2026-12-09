# Development Guide

## Prerequisites

- Dart SDK compatible with `app/pubspec.yaml`.
- JDK 17 and Android SDK for APK builds.
- Node.js compatible with `functions/package.json` for function checks.
- Firebase CLI authenticated to the authorized `kitab-53359` project for Hosting/rules deployment.
- A paired Android device or emulator for native Google and HRM bridge tests.

Do not place private credentials in `.env` files that are tracked, Dart constants, Android resources, or browser storage. Server secrets belong in Firebase Secret Manager. The HRM password is entered directly into the app and only retained in Android Keystore-encrypted local storage when its connector succeeds.

## Local checks

```powershell
Set-Location app
dart pub get
dart analyze
dart compile js web/main.dart -O2 -o web/main.dart.js
```

```powershell
Set-Location functions
npm ci
npm run check
npm test
```

```powershell
Set-Location android
./gradlew.bat assembleDebug lintDebug
```

For a browser preview of compiled files, run a static server from `app/web`; Campus HRM's Android native connector is only available inside the Android shell. Cloud-dependent pages require deployed Functions and Firebase configuration.

## Firebase environments

The selected Firebase project is recorded in `.firebaserc`; the public web config is in `app/web/firebase-config.js`. Verify the active project before deployment:

```powershell
npx -y firebase-tools@latest --version
npx firebase-tools projects:list
npx firebase-tools use kitab-53359
```

Deploy Hosting and Firestore rules independently from Functions:

```powershell
npx firebase-tools deploy --only hosting,firestore:rules --project kitab-53359
```

Cloud Functions need a billing-enabled project and secrets provisioned by the project owner. Never pass a provider secret in a shell command that could be recorded in history. After authorization:

```powershell
npm --prefix functions ci
npm --prefix functions run check
npm --prefix functions test
npx firebase-tools deploy --only functions --project kitab-53359
```

Before a real release, confirm Google provider and authorized domains in Firebase Authentication, Android package/SHA registration, Firestore rules, HTTPS Hosting, and API quotas. Debug signing does not authorize a release signing certificate automatically.

## Android phone test

Pairing and connecting use separate ports. Pair with the one-time code shown by the phone, connect to its current debug endpoint, then install:

```powershell
adb pair <phone-ip>:<pairing-port>
adb connect <phone-ip>:<debug-port>
adb devices -l
adb -s <phone-ip>:<debug-port> install -r android/app/build/outputs/apk/debug/app-debug.apk
```

Acceptance cases:

1. Fresh launch shows Campus and Course choices; no Campus HRM request runs before Campus is opened.
2. Campus connects with employee `315037`, displays live HRM report, survives app close/reopen, renews an expired session, and clears saved credentials on sign-out.
3. Course opens without exposing Campus identity; Google restores on relaunch; each user can read/write only their Firestore learning document.
4. Course classes, AI, and live notices show explicit unavailable states if Functions are not deployed; no fake success or invented official deadline appears.
5. Test portrait phone width, landscape, keyboard-visible Campus form, Devanagari text, offline/timeout states, and external links.

Record build commit, device model, Android version, backend deployment revision, test outcome, and remaining defects in the release notes. Do not include passwords, tokens, or private attendance output in test artifacts.
