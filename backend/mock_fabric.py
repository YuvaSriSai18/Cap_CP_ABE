#!/usr/bin/env python3
"""Minimal mock Fabric gateway to satisfy backend startup checks.

Endpoints:
- GET /system -> returns 200 JSON (system params present)
- POST /system -> accepts JSON and returns 200

Run inside WSL: `python3 backend/mock_fabric.py`
"""
from http.server import BaseHTTPRequestHandler, HTTPServer
import json


class Handler(BaseHTTPRequestHandler):
    def _send(self, code=200, body=None):
        self.send_response(code)
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        if body is None:
            body = {"status": "ok"}
        self.wfile.write(json.dumps(body).encode('utf-8'))

    def do_GET(self):
        if self.path == "/system":
            self._send(200, {"g": "mock", "e_gg_alpha": "mock"})
        else:
            self._send(200, {"path": self.path})

    def do_POST(self):
        if self.path == "/system":
            length = int(self.headers.get('Content-Length', 0))
            _ = self.rfile.read(length) if length else b""
            self._send(200, {"stored": True})
        else:
            self._send(200, {"received": True})


def main():
    server = HTTPServer(('127.0.0.1', 9090), Handler)
    print('Mock Fabric gateway listening on http://127.0.0.1:9090')
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        server.server_close()


if __name__ == '__main__':
    main()
