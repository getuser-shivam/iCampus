(function () {
  const sdkVersion = "12.0.0";
  const defaultState = () => ({
    version: 2,
    settings: { language: "both", compactMode: false },
    completedLessons: [],
    bookmarks: [],
    notes: {},
    quizAttempts: [],
    lastOpened: "dashboard",
    updatedAt: new Date().toISOString()
  });

  let app;
  let auth;
  let db;
  let modulesPromise;
  let initialization;

  function ok(value) {
    return JSON.stringify(value);
  }

  function userJson(user) {
    if (!user) return {};
    return {
      uid: user.uid,
      email: user.email || "",
      displayName: user.displayName || "",
      photoURL: user.photoURL || ""
    };
  }

  async function modules() {
    if (!modulesPromise) {
      modulesPromise = Promise.all([
        import(`https://www.gstatic.com/firebasejs/${sdkVersion}/firebase-app.js`),
        import(`https://www.gstatic.com/firebasejs/${sdkVersion}/firebase-auth.js`),
        import(`https://www.gstatic.com/firebasejs/${sdkVersion}/firebase-firestore.js`)
      ]).then(([appMod, authMod, firestoreMod]) => ({ appMod, authMod, firestoreMod })).catch((error) => {
        modulesPromise = undefined;
        throw error;
      });
    }
    return modulesPromise;
  }

  async function ensureInit() {
    if (!initialization) {
      initialization = (async () => {
        const { appMod, authMod, firestoreMod } = await modules();
        const config = window.iCampusFirebaseConfig;
        if (!config?.projectId) throw new Error("Missing Firebase web config.");
        app = app ?? appMod.initializeApp(config);
        auth = authMod.getAuth(app);
        db = firestoreMod.getFirestore(app);
        auth.useDeviceLanguage();
        await auth.authStateReady();
        await authMod.getRedirectResult(auth).catch(() => null);
        return { authMod, firestoreMod };
      })().catch((error) => {
        initialization = undefined;
        throw error;
      });
    }
    return initialization;
  }

  async function requireUser() {
    await ensureInit();
    if (!auth.currentUser) return null;
    return auth.currentUser;
  }

  window.iCampusFirebase = {
    async init() {
      await ensureInit();
      return ok({ ok: true, user: userJson(auth.currentUser) });
    },

    async getAuthState() {
      await ensureInit();
      return ok({ ok: true, user: userJson(auth.currentUser) });
    },

    async getIdToken() {
      const user = await requireUser();
      if (!user) return ok({ ok: false, token: "" });
      return ok({ ok: true, token: await user.getIdToken() });
    },

    async signIn() {
      const { authMod } = await ensureInit();
      const provider = new authMod.GoogleAuthProvider();
      provider.setCustomParameters({ prompt: "select_account" });
      try {
        await authMod.signInWithPopup(auth, provider);
      } catch (error) {
        if (error.code === "auth/popup-closed-by-user" || error.code === "auth/cancelled-popup-request") {
          return ok({ ok: false, cancelled: true });
        }
        const popupCodes = new Set([
          "auth/popup-blocked",
          "auth/operation-not-supported-in-this-environment"
        ]);
        if (popupCodes.has(error.code)) {
          await authMod.signInWithRedirect(auth, provider);
        } else {
          throw error;
        }
      }
      return ok({ ok: true, user: userJson(auth.currentUser) });
    },

    async signOut() {
      const { authMod } = await ensureInit();
      await authMod.signOut(auth);
      return ok({ ok: true, user: {} });
    },

    async signInWithGoogleIdToken(idToken) {
      const { authMod } = await ensureInit();
      const credential = authMod.GoogleAuthProvider.credential(idToken);
      const result = await authMod.signInWithCredential(auth, credential);
      return ok({ ok: true, user: userJson(result.user) });
    },

    async loadUserState() {
      const user = await requireUser();
      if (!user) return ok({ ok: false, state: defaultState() });
      const { firestoreMod } = await ensureInit();
      const ref = firestoreMod.doc(db, "users", user.uid, "state", "learning");
      const snap = await firestoreMod.getDoc(ref);
      if (!snap.exists()) return ok({ ok: true, exists: false, state: defaultState() });
      return ok({ ok: true, exists: true, state: { ...defaultState(), ...snap.data() } });
    },

    async saveUserState(stateText, expectedUid) {
      const user = await requireUser();
      if (!user || user.uid !== expectedUid) throw new Error("Sign in required.");
      const { firestoreMod } = await ensureInit();
      const incoming = JSON.parse(stateText || "{}");
      const state = {
        ...defaultState(),
        ...incoming,
        uid: user.uid,
        updatedAt: new Date().toISOString()
      };
      await firestoreMod.setDoc(
        firestoreMod.doc(db, "users", user.uid, "state", "learning"),
        state,
        { merge: true }
      );
      return ok({ ok: true, state });
    }
  };
})();
