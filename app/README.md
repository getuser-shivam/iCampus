# iCampus Dart Web App

iCampus is a Firebase-first attendance, Darshan Shastra coursework, Learning, Loksewa, and AI-ready study app for RRM Campus Janakpur.

Primary production backend:

- Firebase Hosting: `https://kitab-53359.web.app/`
- Firebase Authentication: Google Sign-in for CourseWork/Learning only
- Firestore: user-owned learning state only
- Firebase Functions: separate secure Campus HRM gateway and authenticated Learning AI gateway

The Dart server in `bin/server.dart` remains a development-only tool. The Android app and hosted web app do not depend on any `192.168.x.x` PC URL.
