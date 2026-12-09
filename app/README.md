# iCampus Dart Web App

iCampus keeps two data domains separate: the official RRM Campus HRM account (profile, attendance, and applications) and the iCampus learning workspace (classes, planner, resources, and course progress). A third, public notice board aggregates official RRM, TU FoHSS, and PSC source links.

Primary production backend:

- Firebase Hosting: `https://kitab-53359.web.app/`
- Firebase Authentication: Google Sign-in for CourseWork/Learning only
- Firestore: user-owned learning state only
- Firebase Functions: separate secure Campus HRM gateway and authenticated Learning AI gateway

The Android HRM connector can save the personalized account's credentials encrypted with Android Keystore and automatically renew the HRM session after first sign-in. The HRM server is currently HTTP. Device encryption protects credentials at rest but does not protect them in transit; the server must support HTTPS to remove that risk. The password is never hardcoded or committed.

The Dart server in `bin/server.dart` remains a development-only tool. The Android app and hosted web app do not depend on any `192.168.x.x` PC URL.
