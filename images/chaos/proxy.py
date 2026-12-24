"""Прокси с поломками: запускает настоящий движок на порту 8001 и слушает 8000.

Использование: proxy.py <команда движка...>
  CHAOS_DELAY_SECONDS: задержка перед каждым запросом пользователя
  CHAOS_ERROR_RATE:    доля запросов, на которые ответить 500 (от 0 до 1)
"""
import http.client
import os
import random
import signal
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DELAY = float(os.environ.get("CHAOS_DELAY_SECONDS", "0"))
ERROR_RATE = float(os.environ.get("CHAOS_ERROR_RATE", "0"))
ENGINE_PORT = 8001


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def handle_any(self):
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else None

        # Пробы kubelet (/health) и стартовая проба (с localhost) поломку не видят.
        is_user = self.path.startswith("/v1/") and self.client_address[0] != "127.0.0.1"
        if is_user:
            time.sleep(DELAY)
            if random.random() < ERROR_RATE:
                self.send_error(500, "chaos")
                return

        conn = http.client.HTTPConnection("127.0.0.1", ENGINE_PORT, timeout=300)
        try:
            headers = {k: v for k, v in self.headers.items() if k.lower() != "host"}
            conn.request(self.command, self.path, body, headers)
            resp = conn.getresponse()
        except OSError:
            self.send_error(503, "engine is starting")
            return
        # Ответ без content-length: конец тела обозначает закрытие соединения (HTTP/1.0).
        self.send_response(resp.status)
        for k, v in resp.getheaders():
            if k.lower() not in ("transfer-encoding", "connection", "content-length", "date", "server"):
                self.send_header(k, v)
        self.end_headers()
        while chunk := resp.read1(65536):
            self.wfile.write(chunk)
            self.wfile.flush()
        conn.close()

    do_GET = do_POST = handle_any


engine = subprocess.Popen(sys.argv[1:] + ["--port", str(ENGINE_PORT)])
signal.signal(signal.SIGTERM, lambda *_: engine.terminate())
server = ThreadingHTTPServer(("0.0.0.0", 8000), Handler)
server.daemon_threads = True
threading.Thread(target=server.serve_forever, daemon=True).start()
sys.exit(engine.wait())
