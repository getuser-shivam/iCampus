(() => {
  const channel = window.AndroidCampusChannel;
  if (window !== window.top || !channel) return;

  let sequence = 0;
  const request = (method, payload = "{}") => {
    const requestId = String(++sequence);
    channel.postMessage(JSON.stringify({ requestId, method, payload }));
    return requestId;
  };

  channel.onmessage = ({ data }) => {
    const { requestId, payload } = JSON.parse(data);
    window.__iCampusCampusResult?.(requestId, payload);
  };

  window.AndroidCampus = Object.freeze({
    canSignInWithGoogle: () => document.querySelector('meta[name="icampus-native-google"]') !== null,
    googleSignIn: () => request("googleSignIn"),
    status: () => request("status"),
    signIn: (payload) => request("signIn", payload),
    exportAttendance: (payload) => request("exportAttendance", payload),
    signOut: () => request("signOut")
  });
})();
