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
      ]).then(([appMod, authMod, firestoreMod]) => ({ appMod, authMod, firestoreMod }));
    }
    return modulesPromise;
  }

  async function ensureInit() {
    const { appMod, authMod, firestoreMod } = await modules();
    if (!app) {
      const config = window.iCampusFirebaseConfig;
      if (!config || !config.projectId) {
        throw new Error("Missing Firebase web config.");
      }
      app = appMod.initializeApp(config);
      auth = authMod.getAuth(app);
      db = firestoreMod.getFirestore(app);
      auth.useDeviceLanguage();
      if (typeof authMod.authStateReady === "function") {
        await authMod.authStateReady(auth);
      } else {
        await new Promise((resolve) => {
          const unsubscribe = authMod.onAuthStateChanged(
            auth,
            () => {
              unsubscribe();
              resolve();
            },
            () => {
              unsubscribe();
              resolve();
            }
          );
        });
      }
    }
    return { authMod, firestoreMod };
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
        const popupCodes = new Set([
          "auth/popup-blocked",
          "auth/popup-closed-by-user",
          "auth/cancelled-popup-request",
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

    async loadUserState() {
      const user = await requireUser();
      if (!user) return ok({ ok: false, state: defaultState() });
      const { firestoreMod } = await ensureInit();
      const ref = firestoreMod.doc(db, "users", user.uid, "state", "learning");
      const snap = await firestoreMod.getDoc(ref);
      if (!snap.exists()) return ok({ ok: true, state: defaultState() });
      return ok({ ok: true, state: { ...defaultState(), ...snap.data() } });
    },

    async saveUserState(stateText) {
      const user = await requireUser();
      if (!user) throw new Error("Sign in required.");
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
