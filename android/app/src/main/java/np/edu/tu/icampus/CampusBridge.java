package np.edu.tu.icampus;

import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;

import androidx.webkit.JavaScriptReplyProxy;
import androidx.webkit.WebViewFeature;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLDecoder;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

final class CampusBridge {
    private static final ExecutorService EXECUTOR = Executors.newSingleThreadExecutor();
    private final Handler mainThread = new Handler(Looper.getMainLooper());
    private final CampusSessionStore sessionStore;
    private final GoogleAccountSignIn googleSignIn;
    private volatile boolean closed;
    private CampusHrmClient client;

    CampusBridge(SharedPreferences preferences, GoogleAccountSignIn googleSignIn) {
        sessionStore = new CampusSessionStore(preferences);
        this.googleSignIn = googleSignIn;
        EXECUTOR.execute(() -> client = sessionStore.restore());
    }

    void onMessage(String data, JavaScriptReplyProxy reply) {
        if (closed || data == null || data.length() > 12000) return;
        try {
            JSONObject request = new JSONObject(data);
            String requestId = request.getString("requestId");
            String method = request.optString("method");
            if (method.equals("googleSignIn")) {
                googleSignIn.request((idToken, cancelled, error) -> {
                    try {
                        deliver(reply, requestId, object("ok", idToken != null,
                                "idToken", idToken, "cancelled", cancelled, "error", error));
                    } catch (JSONException ignored) {
                        deliver(reply, requestId, errorJson("Could not read the Google sign-in result."));
                    }
                });
                return;
            }
            EXECUTOR.execute(() -> {
                try {
                    deliver(reply, requestId, handle(method, request.optString("payload", "{}")));
                } catch (JSONException error) {
                    deliver(reply, requestId, errorJson("Could not read the Campus HRM request."));
                }
            });
        } catch (JSONException ignored) {
            // No request ID can be used for malformed messages.
        }
    }

    private void deliver(JavaScriptReplyProxy reply, String requestId, JSONObject result) {
        String response = "{\"requestId\":" + JSONObject.quote(requestId)
                + ",\"payload\":" + JSONObject.quote(result.toString()) + "}";
        mainThread.post(() -> {
            if (!closed && WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
                reply.postMessage(response);
            }
        });
    }

    private JSONObject handle(String method, String payload) throws JSONException {
        switch (method) {
            case "status":
                return object("ok", true, "signedIn", hasSession(),
                        "remembered", sessionStore.hasSavedSession());
            case "signIn":
                return signIn(payload);
            case "exportAttendance":
                return exportAttendance(payload);
            case "signOut":
                clearSession();
                return object("ok", true);
            default:
                return errorJson("Unknown Campus HRM request.");
        }
    }

    private JSONObject signIn(String payload) {
        try {
            JSONObject input = new JSONObject(payload);
            String username = input.optString("username", "").trim();
            String password = input.optString("password", "");
            if (username.isEmpty() || username.length() > 80 || password.isEmpty() || password.length() > 200) {
                return errorJson("Enter a valid Campus HRM username and password.");
            }
            CampusHrmClient next = new CampusHrmClient();
            next.login(username, password);
            Object profile = next.postJson("/hrm/report/getemployeeprofile", null);
            JSONObject detail = firstMap(firstMap(profile).opt("EmployeeDetail"));
            clearSession();
            client = next;
            boolean remembered = input.optBoolean("remember") && sessionStore.save(next, username, password);
            return object("ok", true, "remembered", remembered, "employee", object(
                    "name", stringValue(detail, "Name"),
                    "employeeNo", fallback(stringValue(detail, "EmployeeNo"), username),
                    "office", stringValue(detail, "OfficeName")
            ));
        } catch (Exception error) {
            return errorJson("Campus HRM sign-in failed. Check the username, password, and connection.");
        }
    }

    private JSONObject exportAttendance(String payload) throws JSONException {
        try {
            if (!hasSession()) throw new CampusSessionExpiredException();
            JSONObject input = new JSONObject(payload);
            String path = input.optString("path", "/export");
            return CampusBridge.exportAttendance(client, queryFromPath(path));
        } catch (CampusSessionExpiredException error) {
            client = sessionStore.restore(true);
            if (client != null && client.isAuthenticated()) {
                try {
                    JSONObject input = new JSONObject(payload);
                    String path = input.optString("path", "/export");
                    return CampusBridge.exportAttendance(client, queryFromPath(path));
                } catch (CampusSessionExpiredException retryError) {
                    clearSession();
                    return object("ok", false, "status", 401, "error", "Campus HRM session expired. Sign in again.");
                } catch (Exception retryError) {
                    return errorJson("Campus attendance could not be loaded. Check your connection and try again.");
                }
            }
            client = null;
            if (sessionStore.hasSavedSession()) {
                return object("ok", false, "status", 503,
                        "error", "Campus HRM could not reconnect. The saved sign-in will be retried when the network is available.");
            }
            return object("ok", false, "status", 401, "error", "Campus HRM session expired. Sign in again.");
        } catch (Exception error) {
            return errorJson("Campus attendance could not be loaded. Check your connection and try again.");
        }
    }

    private boolean hasSession() {
        if (client != null && client.isAuthenticated()) return true;
        client = sessionStore.restore();
        return client != null && client.isAuthenticated();
    }

    private void clearSession() {
        client = null;
        sessionStore.clear();
    }

    void close() {
        closed = true;
        googleSignIn.close();
    }

    private static final class CampusSessionStore {
        private static final String SESSION = "encrypted_session";
        private static final String KEY_ALIAS = "icampus.campus-session.v1";
        private static final String ALGORITHM = "AES/GCM/NoPadding";
        private static final long SESSION_LIFETIME_MS = 8 * 60 * 60 * 1000L;
        private final SharedPreferences preferences;

        CampusSessionStore(SharedPreferences preferences) {
            this.preferences = preferences;
        }

        boolean save(CampusHrmClient session, String username, String password) {
            try {
                JSONObject value = object("expiresAt", System.currentTimeMillis() + SESSION_LIFETIME_MS,
                        "cookies", new JSONObject(session.cookies),
                        "username", username,
                        "password", password);
                Cipher cipher = Cipher.getInstance(ALGORITHM);
                cipher.init(Cipher.ENCRYPT_MODE, key(true));
                String encrypted = Base64.encodeToString(cipher.getIV(), Base64.NO_WRAP) + "."
                        + Base64.encodeToString(cipher.doFinal(value.toString().getBytes(StandardCharsets.UTF_8)), Base64.NO_WRAP);
                return preferences.edit().putString(SESSION, encrypted).commit();
            } catch (Exception error) {
                return false;
            }
        }

        CampusHrmClient restore() {
            return restore(false);
        }

        CampusHrmClient restore(boolean renewNow) {
            String saved = preferences.getString(SESSION, null);
            if (saved == null) return null;
            JSONObject data;
            try {
                String[] values = saved.split("\\.", 2);
                if (values.length != 2) throw new IllegalArgumentException("Invalid saved session.");
                Cipher cipher = Cipher.getInstance(ALGORITHM);
                cipher.init(Cipher.DECRYPT_MODE, key(false),
                        new GCMParameterSpec(128, Base64.decode(values[0], Base64.NO_WRAP)));
                String decrypted = new String(cipher.doFinal(Base64.decode(values[1], Base64.NO_WRAP)), StandardCharsets.UTF_8);
                data = new JSONObject(decrypted);
            } catch (Exception invalidSession) {
                clear();
                return null;
            }
            long expiresAt = data.optLong("expiresAt", 0L);
            String username = data.optString("username", "");
            String password = data.optString("password", "");
            try {
                if (!renewNow && expiresAt > System.currentTimeMillis()) {
                    CampusHrmClient recovered = new CampusHrmClient();
                    recovered.expiresAt = expiresAt;
                    JSONObject cookies = data.getJSONObject("cookies");
                    JSONArray names = cookies.names();
                    if (names != null) {
                        for (int index = 0; index < names.length(); index++) {
                            String name = names.getString(index);
                            recovered.cookies.put(name, cookies.getString(name));
                        }
                    }
                    if (recovered.isAuthenticated()) return recovered;
                }
                if (!username.isEmpty() && !password.isEmpty()) {
                    CampusHrmClient renewed = new CampusHrmClient();
                    renewed.login(username, password);
                    if (renewed.isAuthenticated()) {
                        save(renewed, username, password);
                        return renewed;
                    }
                }
            } catch (CampusLoginFailedException invalidCredentials) {
                clear();
                return null;
            } catch (Exception temporarilyUnavailable) {
                // Keep the encrypted credentials so the next connection can retry.
                return null;
            }
            clear();
            return null;
        }

        boolean hasSavedSession() {
            return preferences.contains(SESSION);
        }

        @android.annotation.SuppressLint("ApplySharedPref") // Sign-out must be durable before it is acknowledged.
        void clear() {
            if (preferences.contains(SESSION)) preferences.edit().remove(SESSION).commit();
        }

        private SecretKey key(boolean create) throws Exception {
            KeyStore keyStore = KeyStore.getInstance("AndroidKeyStore");
            keyStore.load(null);
            KeyStore.Entry entry = keyStore.getEntry(KEY_ALIAS, null);
            if (entry instanceof KeyStore.SecretKeyEntry) return ((KeyStore.SecretKeyEntry) entry).getSecretKey();
            if (!create) throw new IllegalStateException("Campus session key is unavailable.");
            KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
            generator.init(new KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build());
            return generator.generateKey();
        }
    }

    private static final class CampusSessionExpiredException extends Exception {}
    private static final class CampusLoginFailedException extends Exception {}

    private static final class CampusHrmClient {
        private static final String BASE_URL = "http://202.70.90.7:801/";
        private static final String AUTH_COOKIE = ".AspNetCore.Cookies";
        private final Map<String, String> cookies = new LinkedHashMap<>();
        private long expiresAt = Long.MAX_VALUE;

        boolean isAuthenticated() {
            String authCookie = cookies.get(AUTH_COOKIE);
            return authCookie != null && !authCookie.isEmpty() && expiresAt > System.currentTimeMillis();
        }

        void login(String username, String password) throws Exception {
            HttpURLConnection connection = raw("POST", "/user/login", null, form("UserName", username, "Password", password), true);
            try {
                int status = connection.getResponseCode();
                rememberCookies(connection);
                readText(connection);
                if (status >= 500) throw new java.io.IOException("Campus HRM is temporarily unavailable.");
                if (status == 401 || status == 403 || isLoginRedirect(connection, status)) {
                    throw new CampusLoginFailedException();
                }
                if (!isAuthenticated()) throw new CampusLoginFailedException();
            } finally {
                connection.disconnect();
            }
        }

        Object getJson(String path, JSONObject query) throws Exception {
            return requestJson("GET", path, query, null);
        }

        Object postJson(String path, JSONObject form) throws Exception {
            return requestJson("POST", path, null, form);
        }

        private Object requestJson(String method, String path, JSONObject query, JSONObject form) throws Exception {
            if (!isAuthenticated()) throw new CampusSessionExpiredException();
            HttpURLConnection connection = raw(method, path, query, form, false);
            try {
                int status = connection.getResponseCode();
                if (status == 401 || isLoginRedirect(connection, status)) throw new CampusSessionExpiredException();
                rememberCookies(connection);
                String text = readText(connection);
                if (status < 200 || status >= 300) {
                    throw new IllegalStateException("Campus HRM returned " + status + ".");
                }
                return decodePayload(text);
            } finally {
                connection.disconnect();
            }
        }

        private HttpURLConnection raw(
                String method,
                String path,
                JSONObject query,
                JSONObject form,
                boolean anonymous
        ) throws Exception {
            URL url = new URL(buildUrl(path, query));
            HttpURLConnection connection = (HttpURLConnection) url.openConnection();
            connection.setRequestMethod(method);
            connection.setConnectTimeout(20000);
            connection.setReadTimeout(30000);
            connection.setInstanceFollowRedirects(false);
            connection.setRequestProperty("Accept", "application/json, text/html;q=0.8");
            connection.setRequestProperty("User-Agent", "iCampus-Android/1.0");
            if (!anonymous && !cookies.isEmpty()) {
                connection.setRequestProperty("Cookie", cookieHeader());
            }
            if (form != null) {
                byte[] bytes = encodeForm(form).getBytes(StandardCharsets.UTF_8);
                connection.setDoOutput(true);
                connection.setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=utf-8");
                connection.setFixedLengthStreamingMode(bytes.length);
                try (OutputStream output = connection.getOutputStream()) {
                    output.write(bytes);
                }
            }
            return connection;
        }

        private String buildUrl(String path, JSONObject query) throws Exception {
            StringBuilder value = new StringBuilder(BASE_URL);
            value.append(path.startsWith("/") ? path.substring(1) : path);
            if (query == null || query.length() == 0) return value.toString();
            boolean first = !value.toString().contains("?");
            JSONArray names = query.names();
            if (names == null) return value.toString();
            for (int index = 0; index < names.length(); index++) {
                String key = names.getString(index);
                String item = stringValue(query, key);
                if (item.isEmpty()) continue;
                value.append(first ? '?' : '&');
                first = false;
                value.append(URLEncoder.encode(key, "UTF-8"));
                value.append('=');
                value.append(URLEncoder.encode(item, "UTF-8"));
            }
            return value.toString();
        }

        private String encodeForm(JSONObject values) throws Exception {
            List<String> parts = new ArrayList<>();
            JSONArray names = values.names();
            if (names == null) return "";
            for (int index = 0; index < names.length(); index++) {
                String key = names.getString(index);
                parts.add(URLEncoder.encode(key, "UTF-8") + "=" + URLEncoder.encode(stringValue(values, key), "UTF-8"));
            }
            return join(parts, "&");
        }

        private void rememberCookies(HttpURLConnection connection) {
            Map<String, List<String>> headers = connection.getHeaderFields();
            for (Map.Entry<String, List<String>> entry : headers.entrySet()) {
                if (entry.getKey() == null || !"set-cookie".equalsIgnoreCase(entry.getKey())) continue;
                for (String header : entry.getValue()) {
                    String pair = header.split(";", 2)[0];
                    int equals = pair.indexOf('=');
                    if (equals > 0) cookies.put(pair.substring(0, equals), pair.substring(equals + 1));
                }
            }
        }

        private String cookieHeader() {
            List<String> pairs = new ArrayList<>();
            for (Map.Entry<String, String> item : cookies.entrySet()) {
                pairs.add(item.getKey() + "=" + item.getValue());
            }
            return join(pairs, "; ");
        }

        private boolean isLoginRedirect(HttpURLConnection connection, int status) {
            if (status != 301 && status != 302 && status != 303) return false;
            String location = connection.getHeaderField("Location");
            return location != null && location.contains("/user/login");
        }
    }

    private static JSONObject exportAttendance(CampusHrmClient client, JSONObject query) throws Exception {
        Object dashboard = client.postJson("/hrm/report/getemployeedashboard", null);
        Object profile = client.postJson("/hrm/report/getemployeeprofile", null);
        Object fiscalYearsRaw = client.postJson("/hrm/setup/getfiscalyear", null);
        Object offices = client.postJson("/hrm/setup/getoffice", null);

        JSONArray fiscalYears = asArray(fiscalYearsRaw);
        JSONObject activeYear = findActive(fiscalYears);
        JSONObject officeData = firstMap(offices);
        JSONArray officeList = asArray(officeData.opt("OfficeDetail"));
        JSONObject selectedOffice = firstMap(officeList);
        JSONObject employeeDetail = firstMap(firstMap(profile).opt("EmployeeDetail"));
        if (employeeDetail.length() == 0) employeeDetail = firstMap(firstMap(dashboard).opt("EmployeeDetail"));

        String year = fallback(stringValue(query, "year"), stringValue(activeYear, "Id"));
        String month = fallback(stringValue(query, "month"), String.valueOf(defaultNepaliMonth()));
        String office = fallback(stringValue(query, "office"), stringValue(selectedOffice, "Id"));
        Object employees = client.getJson("/hrm/employee/LoadEmployeeDropdown", object(
                "nYearValue", year,
                "nMonthValue", month,
                "officeId", office
        ));
        String employee = fallback(
                stringValue(query, "employee"),
                fallback(stringValue(employeeDetail, "Id"), stringValue(firstMap(employees), "Id"))
        );

        Object attendanceReport = client.postJson("/hrm/report/getemployeeattendancereport", object(
                "Year", year,
                "Month", month,
                "OfficeId", office,
                "EmployeeId", employee
        ));
        JSONObject report = firstMap(firstMap(attendanceReport).opt("employeeAttendanceReport"));
        JSONObject basic = firstMap(report.opt("BasicDetail"));
        String dateFrom = fallback(stringValue(query, "datefrom"), dateOnly(stringValue(basic, "FromDate")));
        String dateTo = fallback(stringValue(query, "dateto"), dateOnly(stringValue(basic, "ToDate")));

        Object calendar = (dateFrom.isEmpty() || dateTo.isEmpty())
                ? JSONObject.NULL
                : client.getJson("/hrm/report/getemployeeattendancereportforcalendar", object("datefrom", dateFrom, "dateto", dateTo));
        Object leave = client.getJson("/hrm/leaveapplication/getemployeeleaveapplication", null);
        Object visit = client.getJson("/hrm/visitapplication/getemployeevisitapplication", null);
        Object field = client.getJson("/hrm/fieldapplication/getemployeefieldapplication", null);
        Object forgetEntry = client.getJson("/hrm/forgetentryapplication/getemployeeforgetentryapplication", null);

        JSONObject defaults = object(
                "year", year,
                "month", month,
                "monthName", monthName(month),
                "office", office,
                "employee", employee,
                "datefrom", dateFrom,
                "dateto", dateTo
        );
        JSONObject applications = object(
                "leave", asArray(leave),
                "visit", asArray(visit),
                "field", asArray(field),
                "forgetEntry", asArray(forgetEntry)
        );
        return object(
                "generatedAt", String.valueOf(System.currentTimeMillis()),
                "source", "Campus HRM",
                "defaults", defaults,
                "monthNames", monthNames(),
                "dashboard", dashboard,
                "profile", profile,
                "fiscalYears", fiscalYears,
                "offices", offices,
                "employees", employees,
                "attendanceReport", attendanceReport,
                "calendar", calendar,
                "applications", applications
        );
    }

    private static Object decodePayload(String text) throws Exception {
        Object decoded = text.trim().startsWith("[") ? new JSONArray(text) : new JSONObject(text);
        if (!(decoded instanceof JSONObject)) return decoded;
        JSONObject map = (JSONObject) decoded;
        if (!map.has("Response")) return map;
        if (map.optBoolean("HasError", false)) throw new IllegalStateException(map.optString("Message", "Campus HRM returned an error."));
        Object response = map.opt("Response");
        if (response == null || response == JSONObject.NULL) return JSONObject.NULL;
        if (!(response instanceof String)) return response;
        String trimmed = ((String) response).trim();
        if (trimmed.isEmpty()) return JSONObject.NULL;
        try {
            return trimmed.startsWith("[") ? new JSONArray(trimmed) : new JSONObject(trimmed);
        } catch (JSONException ignored) {
            return response;
        }
    }

    private static String readText(HttpURLConnection connection) throws Exception {
        InputStream input = connection.getResponseCode() >= 400 ? connection.getErrorStream() : connection.getInputStream();
        if (input == null) return "";
        try (InputStream stream = input) {
            return readText(stream);
        }
    }

    static String readText(InputStream stream) throws Exception {
        try (ByteArrayOutputStream output = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[4096];
            int count;
            while ((count = stream.read(buffer)) != -1) output.write(buffer, 0, count);
            return output.toString("UTF-8");
        }
    }

    private static JSONObject queryFromPath(String path) throws Exception {
        JSONObject query = new JSONObject();
        int question = path.indexOf('?');
        if (question < 0 || question == path.length() - 1) return query;
        String[] pairs = path.substring(question + 1).split("&");
        for (String pair : pairs) {
            int equals = pair.indexOf('=');
            String key = URLDecoder.decode(equals < 0 ? pair : pair.substring(0, equals), "UTF-8");
            String value = URLDecoder.decode(equals < 0 ? "" : pair.substring(equals + 1), "UTF-8");
            query.put(key, value);
        }
        return query;
    }

    private static JSONObject object(Object... pairs) throws JSONException {
        JSONObject value = new JSONObject();
        for (int index = 0; index + 1 < pairs.length; index += 2) value.put(String.valueOf(pairs[index]), pairs[index + 1]);
        return value;
    }

    private static JSONObject form(String keyA, String valueA, String keyB, String valueB) throws JSONException {
        return object(keyA, valueA, keyB, valueB);
    }

    private static JSONObject errorJson(String message) {
        try {
            return object("ok", false, "error", message);
        } catch (JSONException ignored) {
            return new JSONObject();
        }
    }

    private static JSONArray asArray(Object value) {
        if (value == null || value == JSONObject.NULL) return new JSONArray();
        if (value instanceof JSONArray) return (JSONArray) value;
        return new JSONArray().put(value);
    }

    private static JSONObject firstMap(Object value) {
        if (value instanceof JSONObject) return (JSONObject) value;
        JSONArray array = asArray(value);
        if (array.length() > 0 && array.opt(0) instanceof JSONObject) return array.optJSONObject(0);
        return new JSONObject();
    }

    private static JSONObject findActive(JSONArray years) {
        for (int index = 0; index < years.length(); index++) {
            JSONObject item = years.optJSONObject(index);
            if (item != null && item.optBoolean("IsActive", false)) return item;
        }
        return firstMap(years);
    }

    private static int defaultNepaliMonth() {
        Calendar calendar = Calendar.getInstance();
        int monthDay = (calendar.get(Calendar.MONTH) + 1) * 100 + calendar.get(Calendar.DAY_OF_MONTH);
        if (monthDay >= 414 && monthDay < 515) return 1;
        if (monthDay >= 515 && monthDay < 615) return 2;
        if (monthDay >= 615 && monthDay < 717) return 3;
        if (monthDay >= 717 && monthDay < 817) return 4;
        if (monthDay >= 817 && monthDay < 917) return 5;
        if (monthDay >= 917 && monthDay < 1018) return 6;
        if (monthDay >= 1018 && monthDay < 1117) return 7;
        if (monthDay >= 1117 && monthDay < 1216) return 8;
        if (monthDay >= 1216 || monthDay < 115) return 9;
        if (monthDay >= 115 && monthDay < 213) return 10;
        if (monthDay >= 213 && monthDay < 315) return 11;
        return 12;
    }

    private static JSONObject monthNames() throws JSONException {
        return object(
                "1", "Baisakh", "2", "Jestha", "3", "Aashaadh", "4", "Shrawan",
                "5", "Bhadra", "6", "Ashwin", "7", "Kartik", "8", "Mangsir",
                "9", "Poush", "10", "Magh", "11", "Falgun", "12", "Chaitra"
        );
    }

    private static String monthName(String month) {
        try {
            return stringValue(monthNames(), month);
        } catch (JSONException ignored) {
            return "";
        }
    }

    private static String dateOnly(String value) {
        return value.length() >= 10 ? value.substring(0, 10) : value;
    }

    private static String stringValue(JSONObject map, String key) {
        if (map == null || !map.has(key)) return "";
        Object value = map.opt(key);
        return value == null || value == JSONObject.NULL ? "" : String.valueOf(value);
    }

    private static String fallback(String first, String second) {
        return first == null || first.trim().isEmpty() ? (second == null ? "" : second) : first;
    }

    private static String join(List<String> values, String separator) {
        StringBuilder text = new StringBuilder();
        for (int index = 0; index < values.size(); index++) {
            if (index > 0) text.append(separator);
            text.append(values.get(index));
        }
        return text.toString();
    }
}
