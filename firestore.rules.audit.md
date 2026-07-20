# iCampus Firestore Rules Audit

## Codebase Analysis

- Client SDK usage is isolated in `app/web/firebase-bridge.js`.
- Firestore paths used by the app:
  - `users/{uid}/state/learning`: private learning settings, progress, notes, bookmarks, quiz attempts.
- Queries: no `where`, `orderBy`, or collection `list` queries are used. The app only performs direct `getDoc` and `setDoc` on fixed user-owned document paths.
- Auth pattern: Firebase Authentication with Google Sign-in. Writes require a signed-in user, must be scoped to `request.auth.uid`, and require an immutable matching `uid` field.
- PII: user email/name lives in Firebase Auth only. Firestore documents are private and scoped below `users/{uid}`.

## Devil's Advocate Checks

- Public list exploit: rules deny all unauthenticated reads and all collection listing by default.
- Unauthorized read/write: a user can only access documents below their own `users/{uid}` path.
- Update bypass/resource exhaustion: rules validate allowed fields and limit string/list/map sizes for the one writable Learning-state document.
- Ownership hijacking/removal: required `uid` must equal the authenticated uid on create and exactly match the existing uid on every update.
- Schema pollution: strict allowed field checks reject undefined fields.
- Query mismatch: direct document reads/writes are allowed for owners; no collection query is required by the app.

These checks are a prototype audit for the current client paths. Re-run the audit whenever new Firestore collections or queries are added.

```json
{
  "score": 5,
  "summary": "Owner-only Learning state with default-deny rules, strict top-level schema validation, required immutable ownership, and no delete path.",
  "findings": []
}
```
