package app.omux.android;

import java.net.URI;
import java.util.Base64;
import java.util.HashMap;
import java.util.Map;

record Pairing(String host, int port, byte[] key, boolean invitation) {
    static Pairing parse(String link) {
        try {
            if (link.length() > 1024) throw new IllegalArgumentException();
            URI uri = URI.create(link.trim());
            if (!"omux-remote".equals(uri.getScheme()) || !"pair".equals(uri.getRawAuthority())
                    || !"".equals(uri.getRawPath()) || uri.getQuery() == null) {
                throw new IllegalArgumentException();
            }
            Map<String, String> fields = new HashMap<>();
            for (String field : uri.getQuery().split("&", -1)) {
                String[] entry = field.split("=", 2);
                if (entry.length != 2 || fields.putIfAbsent(entry[0], entry[1]) != null) {
                    throw new IllegalArgumentException();
                }
            }

            String host = fields.getOrDefault("host", "");
            String secret = uri.getFragment();
            int port = Integer.parseInt(fields.getOrDefault("port", ""));
            String version = fields.get("v");
            if (fields.size() != 3 || !("4".equals(version) || "3".equals(version))
                    || host.length() > 253 || !host.matches("[a-zA-Z0-9-]{1,63}(\\.[a-zA-Z0-9-]{1,63})*")
                    || port < 1 || port > 65535 || secret == null || !secret.matches("[A-Za-z0-9_-]{43}")) {
                throw new IllegalArgumentException();
            }
            byte[] key = Base64.getUrlDecoder().decode(secret);
            if (key.length != 32) throw new IllegalArgumentException();
            return new Pairing(host, port, key, "3".equals(version));
        } catch (IllegalArgumentException error) {
            throw new IllegalArgumentException("Use the pairing link shown in Mobile Access on your Mac.");
        }
    }

    String link() {
        return "omux-remote://pair?v=" + (invitation ? 3 : 4) + "&host=" + host + "&port=" + port
                + "#" + Base64.getUrlEncoder().withoutPadding().encodeToString(key);
    }
}
