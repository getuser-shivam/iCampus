# iCampus

iCampus is a secure attendance and learning platform for RRM Campus Janakpur.
It deliberately treats the two domains as different systems:

- **Campus Attendance:** sign in with Campus HRM. A Firebase-hosted gateway uses an encrypted, eight-hour browser-session token to retrieve attendance on demand from the HRM source. Campus credentials are never committed, stored in Firestore, or mixed with Google Sign-in.
- **CourseWork, Learning, and Loksewa:** public course catalog plus Google Sign-in, Firebase Authentication, and Firestore for the learner's notes, progress, bookmarks, tests, and preferences.
- **Learning AI:** an authenticated Firebase Function uses a server-side Groq secret for Ask, translation, practice tests, and answer feedback. The key never reaches the browser or Android app.

## Production services

- Hosting: `https://kitab-53359.web.app/`
- Firebase project: `kitab-53359` (project number `893270238418`)
- Android package: `np.edu.tu.icampus`
- Cloud routes: `/api/campus/*` and `/api/learning/*`

## Build and deploy

```powershell
Set-Location C:\Users\xxixw\Desktop\Projects\iCampus
Set-Location .\app
dart analyze
dart compile js web/main.dart -O2 -o web/main.dart.js
Set-Location ..
npm --prefix functions ci
npx -y firebase-tools@latest deploy --only functions,hosting,firestore:rules,auth --project kitab-53359
Set-Location .\android
.\gradlew.bat assembleDebug
```

The first cloud deployment needs two Firebase Secret Manager values: `CAMPUS_SESSION_KEY` (a random 32-byte secret) and `GROQ_API_KEY`. They are intentionally not part of this repository.
