#!/usr/bin/env python3
"""A dependency-free, loopback-only HTTP fixture for Omux screenshots."""

from __future__ import annotations

import argparse
import errno
import json
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

PAGE = """<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Omux screenshot demo</title>
  <style>
    :root { color-scheme: dark; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
    * { box-sizing: border-box; }
    body { margin: 0; min-height: 100vh; background: #0b1120; color: #e2e8f0; }
    main { max-width: 880px; margin: 0 auto; padding: 64px 28px; }
    .badge { display: inline-block; padding: 5px 10px; border: 1px solid #14b8a6; border-radius: 999px; color: #5eead4; font: 12px ui-monospace, monospace; letter-spacing: .08em; }
    h1 { margin: 24px 0 12px; font-size: clamp(34px, 6vw, 58px); line-height: 1.05; }
    p { color: #94a3b8; line-height: 1.6; }
    .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 16px; margin-top: 36px; }
    .card { padding: 20px; border: 1px solid #1e293b; border-radius: 14px; background: #111827; }
    .card span { display: block; margin-bottom: 10px; color: #64748b; font: 12px ui-monospace, monospace; text-transform: uppercase; }
    code, pre { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
    pre { margin-top: 24px; padding: 18px; overflow: auto; border-radius: 12px; background: #020617; color: #5eead4; }
    footer { margin-top: 36px; color: #64748b; font-size: 13px; }
  </style>
</head>
<body>
  <main>
    <div class="badge">LOCAL FIXTURE · 127.0.0.1</div>
    <h1>Acme API<br>workspace preview</h1>
    <p>This page and its JSON endpoint contain sample data only. Refresh the browser or wait for the next status poll to create terminal request logs.</p>
    <section class="grid">
      <div class="card"><span>Service</span><strong>omux-screenshot-demo</strong></div>
      <div class="card"><span>Environment</span><strong>loopback / offline</strong></div>
      <div class="card"><span>Status</span><strong id="status">checking…</strong></div>
    </section>
    <pre id="response">GET /api/status → waiting for response</pre>
    <footer>No account data, pairing links, QR codes, or real customer records.</footer>
  </main>
  <script>
    const response = document.querySelector('#response');
    const status = document.querySelector('#status');
    async function check() {
      try {
        const result = await fetch('/api/status', { cache: 'no-store' });
        const body = await result.json();
        status.textContent = body.status;
        response.textContent = `GET /api/status → ${JSON.stringify(body)}`;
      } catch (error) {
        status.textContent = 'offline';
        response.textContent = String(error);
      }
    }
    check();
    setInterval(check, 2000);
  </script>
</body>
</html>
"""


class DemoHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt: str, *args: object) -> None:
        timestamp = datetime.now().strftime("%H:%M:%S")
        print(f"[{timestamp}] {fmt % args}", flush=True)

    def send_bytes(self, status: int, body: bytes, content_type: str) -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802 - BaseHTTPRequestHandler API
        path = urlsplit(self.path).path
        if path == "/":
            self.send_bytes(200, PAGE.encode("utf-8"), "text/html; charset=utf-8")
        elif path in ("/api/status", "/health"):
            body = json.dumps({"status": "ok", "service": "omux-screenshot-demo"}).encode("utf-8")
            self.send_bytes(200, body, "application/json; charset=utf-8")
        elif path == "/favicon.ico":
            self.send_response(204)
            self.end_headers()
        else:
            self.send_bytes(404, b"Not found\n", "text/plain; charset=utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8765, help="loopback port (default: 8765; use 0 for an ephemeral port)")
    args = parser.parse_args()
    if not 0 <= args.port <= 65535:
        parser.error("--port must be between 0 and 65535")

    try:
        server = ThreadingHTTPServer(("127.0.0.1", args.port), DemoHandler)
    except OSError as error:
        if error.errno != errno.EADDRINUSE:
            raise
        parser.exit(1, f"Port {args.port} is already in use.\n"
                    "Use this command to choose a free port.\n"
                    "python3 scripts/screenshot_demo.py --port 0\n")
    host, port = server.server_address[:2]
    print(f"Omux screenshot demo: http://{host}:{port}/", flush=True)
    print("Serving loopback only. Press Ctrl-C to stop.", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopped.", flush=True)
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
