package app.omux.android;

import org.bouncycastle.tls.BasicTlsPSKIdentity;
import org.bouncycastle.tls.CipherSuite;
import org.bouncycastle.tls.PSKTlsClient;
import org.bouncycastle.tls.ProtocolVersion;
import org.bouncycastle.tls.TlsClientProtocol;
import org.bouncycastle.tls.crypto.impl.bc.BcTlsCrypto;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.Closeable;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.UUID;

final class TerminalClient implements Closeable {
    private static final int TIMEOUT_MS = 8000;
    private static final int FRAME_LIMIT = 1_048_576;
    private final Socket socket = new Socket();
    private InputStream input;
    private OutputStream output;

    record Terminal(String id, String title, String directory, boolean running) {}

    void connect(Pairing pairing) throws IOException {
        socket.connect(new InetSocketAddress(pairing.host(), pairing.port()), TIMEOUT_MS);
        socket.setSoTimeout(TIMEOUT_MS);
        socket.setTcpNoDelay(true);

        TlsClientProtocol tls = new TlsClientProtocol(socket.getInputStream(), socket.getOutputStream());
        tls.connect(new PSKTlsClient(new BcTlsCrypto(new SecureRandom()),
                new BasicTlsPSKIdentity("omux-mobile-v1", pairing.key())) {
            @Override
            protected ProtocolVersion[] getSupportedVersions() {
                return ProtocolVersion.TLSv12.only();
            }

            @Override
            protected int[] getSupportedCipherSuites() {
                return new int[] {CipherSuite.TLS_PSK_WITH_AES_128_GCM_SHA256};
            }
        });

        input = new BufferedInputStream(tls.getInputStream());
        output = tls.getOutputStream();
    }

    List<Terminal> sessions() throws IOException, JSONException {
        JSONArray items = request("list", null, null).getJSONArray("sessions");
        List<Terminal> terminals = new ArrayList<>(items.length());
        for (int index = 0; index < items.length(); index++) {
            JSONObject item = items.getJSONObject(index);
            String title = item.getString("title");
            terminals.add(new Terminal(item.getString("id"), title.isEmpty() ? "Terminal" : title,
                    item.getString("directory"), item.getBoolean("isRunning")));
        }
        return terminals;
    }

    String screen(String id) throws IOException, JSONException {
        JSONArray lines = request("screen", id, null).getJSONObject("screen").getJSONArray("lines");
        int end = lines.length();
        while (end > 0 && lines.getString(end - 1).isEmpty()) end--;
        StringBuilder screen = new StringBuilder();
        for (int index = 0; index < end; index++) {
            if (index != 0) screen.append('\n');
            screen.append(lines.getString(index));
        }
        return screen.toString();
    }

    void send(String id, String value) throws IOException, JSONException {
        byte[] bytes = value.getBytes(StandardCharsets.UTF_8);
        if (bytes.length == 0 || bytes.length > 65_536) {
            throw new Rejected("Terminal input must be between 1 and 65,536 bytes.");
        }
        request("input", id, Base64.getEncoder().encodeToString(bytes));
    }

    private JSONObject request(String operation, String sessionId, String bytes) throws IOException, JSONException {
        String id = UUID.randomUUID().toString();
        JSONObject request = new JSONObject().put("id", id).put("operation", operation)
                .put("sessionID", sessionId).put("bytes", bytes);
        output.write((request + "\n").getBytes(StandardCharsets.UTF_8));
        output.flush();

        ByteArrayOutputStream frame = new ByteArrayOutputStream();
        for (int value; (value = input.read()) != '\n'; ) {
            if (value == -1) throw new EOFException();
            if (frame.size() == FRAME_LIMIT) throw new IOException("Reply too large");
            frame.write(value);
        }

        JSONObject reply = new JSONObject(new String(frame.toByteArray(), StandardCharsets.UTF_8));
        if (!id.equalsIgnoreCase(reply.getString("id"))) throw new IOException("Unexpected reply");
        if (reply.has("error")) throw new Rejected(reply.getString("error"));
        return reply;
    }

    @Override
    public void close() {
        try {
            socket.close();
        } catch (IOException ignored) {
            // Closing is best effort. The socket is never reused.
        }
    }

    static final class Rejected extends IOException {
        Rejected(String message) {
            super(message);
        }
    }
}
