# Firestore Rules Analysis - iCampus

Date: 2026-07-10

## Firestore Paths In Use

- `users/{uid}/state/learning`
  - Read: current signed-in owner only.
  - Create/update: current signed-in owner only, strict allowed fields, required immutable `uid`.
  - Delete: denied.
  - Used by `app/web/firebase-bridge.js` through `loadUserState()` and `saveUserState()`.

## Explicit Non-Goal

- Attendance is not a Firestore model.
- Campus attendance is fetched through the separate Firebase-hosted Campus HRM gateway only.
- Google Sign-in is only for CourseWork/Learning/Loksewa progress, notes, bookmarks, tests, and settings.

## App Query Pattern

- No collection queries.
- One owner-scoped document read:
  - `doc(db, "users", user.uid, "state", "learning")`
- One owner-scoped document write:
  - `setDoc(doc(db, "users", user.uid, "state", "learning"), state, { merge: true })`

## Attack Review

- Public list/read: denied by default catch-all rule.
- Unauthorized owner read/write: denied because `request.auth.uid` must equal `{userId}`.
- Schema pollution: denied by `hasOnlyAllowedFields`.
- UID hijacking or removal on create: denied because required `uid` must equal `request.auth.uid`.
- UID hijacking or removal on update: denied because required `uid` must exactly match the stored `uid`.
- Oversized top-level lists/maps: limited by field validators.
- Oversized top-level strings: `lastOpened` and `updatedAt` limited to 40 characters.
- Delete/corruption by deletion: explicit document delete denied.
- Attendance leak through Firestore: no attendance rule exists; default deny applies.
