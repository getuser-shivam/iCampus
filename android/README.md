# iCampus Android Shell

Android bundles the compiled iCampus web app and serves its assets from the iCampus HTTPS origin. The catalog and interface open without Hosting. Live Firebase and Campus HRM features require network access.

Build from the repository root.

```powershell
Set-Location app
dart compile js web/main.dart -O2 -o web/main.dart.js
Set-Location ../android
.\gradlew.bat assembleDebug
```

Install to a paired Android device using its Wireless debugging connect address.

```powershell
adb connect <address>:<connect-port>
adb -s <address>:<connect-port> install -r app/build/outputs/apk/debug/app-debug.apk
```

Campus HRM can remember an existing session for up to eight hours when the lecturer chooses to remember it. Android Keystore protects the saved session, and sign-out removes it. An expired HRM session requires a new sign-in.

For Google sign-in in the APK, enable Google in Firebase Authentication and register the Android signing certificate's SHA-1 fingerprint for `np.edu.tu.icampus`. Build with the Web OAuth client ID for the same Firebase project. Run `./gradlew signingReport` to find the fingerprint for each build type.

```powershell
.\gradlew.bat assembleDebug -PicampusGoogleWebClientId=<web-oauth-client-id>
```
