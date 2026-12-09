package np.edu.tu.icampus;

import android.app.Activity;
import android.os.CancellationSignal;

import androidx.credentials.Credential;
import androidx.credentials.CredentialManager;
import androidx.credentials.CredentialManagerCallback;
import androidx.credentials.CustomCredential;
import androidx.credentials.GetCredentialRequest;
import androidx.credentials.GetCredentialResponse;
import androidx.credentials.exceptions.GetCredentialCancellationException;
import androidx.credentials.exceptions.GetCredentialException;

import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption;
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential;

final class GoogleAccountSignIn {
    private final Activity activity;
    private CancellationSignal pending;

    GoogleAccountSignIn(Activity activity) {
        this.activity = activity;
    }

    static boolean isConfigured() {
        return !BuildConfig.GOOGLE_WEB_CLIENT_ID.isEmpty();
    }

    void request(Result result) {
        if (!isConfigured()) {
            result.complete(null, false, "Google sign-in is unavailable for this build.");
            return;
        }
        if (pending != null) {
            result.complete(null, false, "Google sign-in is already open.");
            return;
        }

        CancellationSignal cancellation = new CancellationSignal();
        pending = cancellation;
        try {
            GetCredentialRequest request = new GetCredentialRequest.Builder()
                    .addCredentialOption(new GetSignInWithGoogleOption.Builder(BuildConfig.GOOGLE_WEB_CLIENT_ID).build())
                    .build();
            CredentialManager.create(activity).getCredentialAsync(activity, request, cancellation,
                    activity::runOnUiThread, new CredentialManagerCallback<GetCredentialResponse, GetCredentialException>() {
                        @Override
                        public void onResult(GetCredentialResponse response) {
                            if (pending != cancellation) return;
                            pending = null;
                            try {
                                Credential credential = response.getCredential();
                                if (credential instanceof CustomCredential && GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL.equals(credential.getType())) {
                                    String idToken = GoogleIdTokenCredential.createFrom(credential.getData()).getIdToken();
                                    result.complete(idToken, false, null);
                                    return;
                                }
                            } catch (Exception ignored) {
                                // The Google ID library can throw a parsing exception without declaring it for Java callers.
                            }
                            result.complete(null, false, "Could not read the Google account. Try signing in again.");
                        }

                        @Override
                        public void onError(GetCredentialException error) {
                            if (pending != cancellation) return;
                            pending = null;
                            boolean cancelled = error instanceof GetCredentialCancellationException;
                            result.complete(null, cancelled, cancelled ? null : "Could not open a Google account. Try again.");
                        }
                    });
        } catch (RuntimeException error) {
            pending = null;
            result.complete(null, false, "Google sign-in is unavailable on this device.");
        }
    }

    void close() {
        if (pending == null) return;
        CancellationSignal cancellation = pending;
        pending = null;
        cancellation.cancel();
    }

    interface Result {
        void complete(String idToken, boolean cancelled, String error);
    }
}
