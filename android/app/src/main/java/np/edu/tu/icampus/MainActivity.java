package np.edu.tu.icampus;

import android.app.Activity;
import android.annotation.SuppressLint;
import android.content.Intent;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;

import androidx.webkit.WebViewAssetLoader;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;

import java.io.ByteArrayInputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;

public class MainActivity extends Activity {
    private static final String CAMPUS_HOST = "kitab-53359.web.app";
    private static final String CAMPUS_ORIGIN = "https://" + CAMPUS_HOST;
    private static final String BRIDGE_PATH = "/android-campus.js";

    private WebView webView;
    private ProgressBar progressBar;
    private FrameLayout root;
    private CampusBridge campusBridge;
    private boolean campusBridgeAvailable;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        root = new FrameLayout(this);
        root.setBackgroundColor(getColor(R.color.workspace_background));
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            root.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets padding = insets.getInsets(WindowInsets.Type.systemBars()
                        | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                view.setPadding(padding.left, padding.top, padding.right, padding.bottom);
                return insets;
            });
        }

        webView = new WebView(this);
        progressBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        progressBar.setMax(100);

        root.addView(webView, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));
        root.addView(progressBar, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                8
        ));
        setContentView(root);

        campusBridge = new CampusBridge(getSharedPreferences("campus-session", MODE_PRIVATE), new GoogleAccountSignIn(this));
        configureWebView();
        loadICampus();
    }

    private void loadICampus() {
        while (root.getChildCount() > 2) root.removeViewAt(2);
        webView.setVisibility(View.VISIBLE);
        webView.loadUrl(BuildConfig.ICAMPUS_URL);
    }

    @SuppressLint("SetJavaScriptEnabled") // The WebView runs the bundled Dart application.
    private void configureWebView() {
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setLoadWithOverviewMode(true);
        settings.setUseWideViewPort(true);
        settings.setBuiltInZoomControls(false);
        settings.setDisplayZoomControls(false);
        settings.setCacheMode(WebSettings.LOAD_DEFAULT);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setSupportMultipleWindows(false);
        if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
            campusBridgeAvailable = true;
            WebViewCompat.addWebMessageListener(webView, "AndroidCampusChannel",
                    Collections.singleton(CAMPUS_ORIGIN), (view, message, sourceOrigin, isMainFrame, reply) -> {
                        if (isMainFrame && isTrustedCampusUrl(sourceOrigin)) {
                            campusBridge.onMessage(message.getData(), reply);
                        }
                    });
        }

        WebViewAssetLoader assets = new WebViewAssetLoader.Builder()
                .setDomain(CAMPUS_HOST)
                .addPathHandler("/", this::bundledAsset)
                .build();

        webView.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                Uri uri = request.getUrl();
                if ("GET".equals(request.getMethod()) && isTrustedCampusUrl(uri) && isBundledPath(uri.getPath())) {
                    return assets.shouldInterceptRequest(uri);
                }
                return null;
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                if (request == null || !request.isForMainFrame()) return false;
                Uri uri = request.getUrl();
                if (isTrustedCampusUrl(uri) && isIndexPath(uri.getPath())) return false;
                String scheme = uri.getScheme();
                if (!"https".equalsIgnoreCase(scheme) && !"http".equalsIgnoreCase(scheme)
                        && !"mailto".equalsIgnoreCase(scheme)) return true;
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, uri));
                } catch (Exception ignored) {
                    // The current page remains usable when no external browser is available.
                }
                return true;
            }

            @Override
            public void onReceivedError(
                    WebView view,
                    WebResourceRequest request,
                    WebResourceError error
            ) {
                if (request != null && request.isForMainFrame()) {
                    showReconnectScreen(error == null ? "iCampus is unreachable" : error.getDescription().toString());
                    return;
                }
                super.onReceivedError(view, request, error);
            }

            @Override
            public void onReceivedHttpError(
                    WebView view,
                    WebResourceRequest request,
                    WebResourceResponse response
            ) {
                if (request.isForMainFrame()) showReconnectScreen("Could not open the iCampus workspace.");
            }
        });

        webView.setWebChromeClient(new WebChromeClient() {
            @Override
            public void onProgressChanged(WebView view, int newProgress) {
                progressBar.setProgress(newProgress);
                progressBar.setVisibility(newProgress >= 100 ? ProgressBar.GONE : ProgressBar.VISIBLE);
            }
        });
    }

    private boolean isTrustedCampusUrl(Uri uri) {
        return uri != null && "https".equalsIgnoreCase(uri.getScheme())
                && CAMPUS_HOST.equalsIgnoreCase(uri.getHost())
                && (uri.getPort() == -1 || uri.getPort() == 443);
    }

    private boolean isBundledPath(String path) {
        if (path == null || path.contains("..") || path.contains("\\")) return false;
        return isIndexPath(path) || path.equals(BRIDGE_PATH)
                || path.equals("/manifest.webmanifest") || path.endsWith(".css") && path.lastIndexOf('/') == 0
                || path.endsWith(".js") && path.lastIndexOf('/') == 0
                || path.startsWith("/assets/") || path.startsWith("/data/");
    }

    private boolean isIndexPath(String path) {
        return "/".equals(path) || "/index.html".equals(path);
    }

    private WebResourceResponse bundledAsset(String path) {
        String mime = assetMimeType(path);
        try {
            InputStream body;
            if (path.isEmpty() || path.equals("index.html")) {
                try (InputStream html = getAssets().open("web/index.html")) {
                    String page = CampusBridge.readText(html);
                    if (campusBridgeAvailable) {
                        String google = GoogleAccountSignIn.isConfigured() ? "<meta name=\"icampus-native-google\">" : "";
                        page = page.replace("</head>", google + "<script src=\"" + BRIDGE_PATH + "\"></script></head>");
                    }
                    body = new ByteArrayInputStream(page.getBytes(StandardCharsets.UTF_8));
                }
            } else if (path.equals(BRIDGE_PATH.substring(1))) {
                body = getAssets().open(path);
            } else {
                body = getAssets().open("web/" + path);
            }
            Map<String, String> headers = new HashMap<>();
            headers.put("Cache-Control", "no-store");
            headers.put("X-Content-Type-Options", "nosniff");
            headers.put("Referrer-Policy", "strict-origin-when-cross-origin");
            if (mime.equals("text/html")) {
                headers.put("Content-Security-Policy", "default-src 'self'; base-uri 'self'; object-src 'none'; "
                        + "frame-ancestors 'none'; script-src 'self' https://www.gstatic.com; "
                        + "style-src 'self' 'unsafe-inline'; "
                        + "connect-src 'self' https://*.googleapis.com https://*.firebaseio.com wss://*.firebaseio.com; "
                        + "img-src 'self' data: https:; font-src 'self'; "
                        + "frame-src https://accounts.google.com https://kitab-53359.firebaseapp.com");
            }
            String encoding = mime.startsWith("text/") || mime.startsWith("application/") && mime.endsWith("json")
                    ? "UTF-8" : null;
            return new WebResourceResponse(mime, encoding, 200, "OK", headers, body);
        } catch (Exception error) {
            return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", null, null);
        }
    }

    private static String assetMimeType(String path) {
        if (path.isEmpty() || path.endsWith(".html")) return "text/html";
        if (path.endsWith(".js")) return "text/javascript";
        if (path.endsWith(".css")) return "text/css";
        if (path.endsWith(".json")) return "application/json";
        if (path.endsWith(".webmanifest")) return "application/manifest+json";
        if (path.endsWith(".woff2")) return "font/woff2";
        if (path.endsWith(".webp")) return "image/webp";
        if (path.endsWith(".svg")) return "image/svg+xml";
        String detected = java.net.URLConnection.guessContentTypeFromName(path);
        return detected == null ? "application/octet-stream" : detected;
    }

    private void showReconnectScreen(String detail) {
        webView.setVisibility(View.GONE);
        progressBar.setVisibility(View.GONE);
        while (root.getChildCount() > 2) {
            root.removeViewAt(2);
        }

        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setGravity(Gravity.CENTER);
        panel.setPadding(48, 48, 48, 48);

        TextView title = new TextView(this);
        title.setText(R.string.workspace_load_error);
        title.setTextColor(getColor(R.color.workspace_text));
        title.setTextSize(24);
        title.setGravity(Gravity.CENTER);

        TextView message = new TextView(this);
        message.setText(getString(R.string.workspace_retry_description, detail));
        message.setTextColor(getColor(R.color.workspace_muted_text));
        message.setTextSize(15);
        message.setGravity(Gravity.CENTER);
        message.setPadding(0, 20, 0, 24);

        Button retry = new Button(this);
        retry.setText(R.string.workspace_retry);
        retry.setOnClickListener(v -> loadICampus());

        panel.addView(title, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));
        panel.addView(message, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));
        panel.addView(retry, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        root.addView(panel, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));
    }

    @Override
    public void onBackPressed() {
        if (webView != null && webView.getVisibility() == View.VISIBLE && webView.canGoBack()) {
            webView.goBack();
            return;
        }
        super.onBackPressed();
    }

    @Override
    protected void onDestroy() {
        if (campusBridge != null) campusBridge.close();
        if (webView != null) {
            root.removeView(webView);
            webView.destroy();
        }
        super.onDestroy();
    }
}
