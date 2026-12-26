"""Small self-hosted timing relay. Bind locally behind an HTTPS reverse proxy."""
import argparse
import hmac
import json
import math
import time
import uuid
from http.server import BaseHTTPRequestHandler, HTTPServer

rooms = {}


class Relay(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def setup(self):
        super().setup()
        self.connection.settimeout(4)

    def send(self, code, payload=None):
        data = json.dumps(payload or {}).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def handle_room(self):
        if self.path != "/party":
            return self.send(404)
        try:
            code = uuid.UUID(self.headers["X-Room"])
            now = time.monotonic()
            for stale in [k for k, v in rooms.items() if now - v[0] > 15]:
                del rooms[stale]
            if self.command == "POST":
                host = uuid.UUID(self.headers["X-Host"]).bytes
                if code in rooms and not hmac.compare_digest(host, rooms[code][1]):
                    return self.send(403)
                if len(rooms) >= 500 and code not in rooms:
                    return self.send(503)
                size = int(self.headers["Content-Length"])
                if not 0 < size <= 512:
                    return self.send(400)
                state = json.loads(self.rfile.read(size))
                if not isinstance(state, dict) or type(state.get("playing")) is not bool:
                    return self.send(400)
                clean = {"playing": state["playing"]}
                for field in ("duration", "seconds", "rate"):
                    val = state[field]
                    if type(val) not in (int, float) or not math.isfinite(val) or not 0 <= val <= 1e7:
                        return self.send(400)
                    clean[field] = val
                rooms[code] = (now, host, clean)
                return self.send(200)
            if code not in rooms:
                return self.send(404)
            stamp, _, state = rooms[code]
            return self.send(200, dict(state, age=now - stamp))
        except (ValueError, KeyError, TypeError, OverflowError, AttributeError):
            return self.send(400)

    do_GET = do_POST = handle_room


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8765)
    options = parser.parse_args()
    HTTPServer(("127.0.0.1", options.port), Relay).serve_forever()
