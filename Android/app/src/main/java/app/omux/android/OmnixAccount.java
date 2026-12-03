package app.omux.android;

import android.content.Context;
import android.net.Uri;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.UUID;

final class OmnixAccount {
    static final String CALLBACK_SCHEME = "app.omux.android";

    record Session(String access, String refresh, long expiresAt, String email, String userID) {
        static Session restore(String json) throws JSONException {
            JSONObject data = new JSONObject(json);
            return new Session(data.getString("access"), data.getString("refresh"),
                    data.getLong("expiresAt"), data.getString("email"), data.optString("userID"));
        }

        String serialize() throws JSONException {
            return new JSONObject().put("access", access).put("refresh", refresh)
                    .put("expiresAt", expiresAt).put("email", email).put("userID", userID).toString();
        }
    }

    record Mac(String id, String name, List<String> links) {}

    private final PairingStore store;
    private final PairingStore pending;
    private final String origin;
    private final String publicKey;

    OmnixAccount(Context context) throws IOException, JSONException {
        store = new PairingStore(context, "omux-omnix-account");
        pending = new PairingStore(context, "omux-omnix-sign-in");
        try (InputStream file = context.getAssets().open("OmnixAccount.json")) {
            JSONObject config = new JSONObject(read(file, 4096));
            origin = config.getString("url");
            publicKey = config.getString("publicKey");
        }
    }

    Session restore() throws JSONException {
        String saved = store.load();
        return saved.isEmpty() ? null : Session.restore(saved);
    }

    Uri begin() throws IOException, JSONException {
        byte[] bytes = new byte[32];
        new SecureRandom().nextBytes(bytes);
        String verifier = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
        String path = "/callback/" + UUID.randomUUID();
        JSONObject attempt = new JSONObject().put("path", path).put("verifier", verifier)
                .put("expires", System.currentTimeMillis() + 600_000);
        if (!pending.save(attempt.toString())) throw new IOException("Couldn’t save the browser sign-in request.");
        return Uri.parse(origin + "/auth/v1/authorize").buildUpon()
                .appendQueryParameter("provider", "google")
                .appendQueryParameter("redirect_to", CALLBACK_SCHEME + "://auth" + path)
                .appendQueryParameter("code_challenge", challenge(verifier))
                .appendQueryParameter("code_challenge_method", "s256").build();
    }

    boolean accepts(Uri callback) {
        try {
            return attemptFor(callback) != null;
        } catch (JSONException error) {
            return false;
        }
    }

    private JSONObject attemptFor(Uri callback) throws JSONException {
        if (!CALLBACK_SCHEME.equals(callback.getScheme()) || !"auth".equals(callback.getAuthority())) {
            return null;
        }
        String saved = pending.load();
        if (saved.isEmpty()) return null;
        JSONObject attempt = new JSONObject(saved);
        if (!attempt.getString("path").equals(callback.getEncodedPath())
                || attempt.getLong("expires") <= System.currentTimeMillis()) {
            return null;
        }
        return attempt;
    }

    Session finish(Uri callback) throws IOException, JSONException {
        JSONObject attempt = attemptFor(callback);
        if (attempt == null) throw new IOException("Start Omnix sign-in again.");
        if (!pending.forget()) throw new IOException("Couldn’t clear the completed sign-in request.");
        List<String> codes = callback.getQueryParameters("code");
        if (callback.getFragment() != null || codes.size() != 1 || !codes.get(0).matches("[!-~]{1,2048}")) {
            throw new IOException("Sign-in wasn’t completed in the browser.");
        }
        return tokens("pkce", new JSONObject().put("auth_code", codes.get(0))
                .put("code_verifier", attempt.getString("verifier")));
    }

    Session refresh(Session session) throws IOException, JSONException {
        return tokens("refresh_token", new JSONObject().put("refresh_token", session.refresh()));
    }

    void save(Session session) throws IOException, JSONException {
        if (!store.save(session.serialize())) throw new IOException("Couldn’t save account sign-in.");
    }

    void forget() throws IOException {
        if (!store.forget()) throw new IOException("Couldn’t clear the saved sign-in.");
        pending.forget();
    }

    void revoke(Session session) throws IOException {
        request("/auth/v1/logout?scope=local", "POST", session.access(), null);
    }

    List<Mac> devices(Session session) throws IOException, JSONException {
        Uri request = Uri.parse("/rest/v1/omux_account_devices").buildUpon()
                .appendQueryParameter("select", "id,name,pairing_links")
                .appendQueryParameter("seen_at", "gt." + Instant.now().minusSeconds(90))
                .appendQueryParameter("order", "seen_at.desc")
                .appendQueryParameter("limit", "50").build();
        JSONArray response = new JSONArray(request(request.toString(), "GET", session.access(), null));
        List<Mac> devices = new ArrayList<>();
        for (int index = 0; index < response.length(); index++) {
            JSONObject item = response.getJSONObject(index);
            JSONArray links = item.getJSONArray("pairing_links");
            List<String> addresses = new ArrayList<>();
            for (int entry = 0; entry < links.length() && entry < 8; entry++) addresses.add(links.getString(entry));
            devices.add(new Mac(item.getString("id"), item.getString("name"), addresses));
        }
        return devices;
    }

    private Session tokens(String grant, JSONObject body) throws IOException, JSONException {
        JSONObject result = new JSONObject(request("/auth/v1/token?grant_type=" + grant, "POST", null, body));
        String access = result.getString("access_token");
        String refresh = result.getString("refresh_token");
        long seconds = result.getLong("expires_in");
        if (access.isEmpty() || refresh.isEmpty() || seconds < 1 || seconds > 604_800) {
            throw new IOException("Invalid session response.");
        }
        JSONObject user = result.getJSONObject("user");
        return new Session(access, refresh, System.currentTimeMillis() + seconds * 1000,
                user.optString("email", "Omnix account"), user.getString("id"));
    }

    private String request(String path, String method, String token, JSONObject body) throws IOException {
        HttpURLConnection connection = (HttpURLConnection) new URL(origin + path).openConnection();
        connection.setInstanceFollowRedirects(false);
        connection.setConnectTimeout(8000);
        connection.setReadTimeout(8000);
        connection.setRequestMethod(method);
        connection.setRequestProperty("apikey", publicKey);
        if (token != null) connection.setRequestProperty("Authorization", "Bearer " + token);
        try {
            if (body != null) {
                connection.setDoOutput(true);
                connection.setRequestProperty("Content-Type", "application/json");
                try (var output = connection.getOutputStream()) {
                    output.write(body.toString().getBytes(StandardCharsets.UTF_8));
                }
            }
            int status = connection.getResponseCode();
            if (status < 200 || status >= 300) throw new ResponseError(status);
            try (InputStream input = connection.getInputStream()) {
                return read(input, 1_048_576);
            }
        } finally {
            connection.disconnect();
        }
    }

    private static String read(InputStream input, int limit) throws IOException {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        byte[] buffer = new byte[4096];
        for (int count; (count = input.read(buffer)) != -1; ) {
            if (bytes.size() + count > limit) throw new IOException("Response too large.");
            bytes.write(buffer, 0, count);
        }
        return new String(bytes.toByteArray(), StandardCharsets.UTF_8);
    }

    private static String challenge(String verifier) {
        try {
            byte[] hash = MessageDigest.getInstance("SHA-256").digest(verifier.getBytes(StandardCharsets.UTF_8));
            return Base64.getUrlEncoder().withoutPadding().encodeToString(hash);
        } catch (NoSuchAlgorithmException error) {
            throw new IllegalStateException(error);
        }
    }

    static final class ResponseError extends IOException {
        final int status;
        ResponseError(int status) {
            super("Omnix returned HTTP " + status);
            this.status = status;
        }
    }
}
