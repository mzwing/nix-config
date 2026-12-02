"""Forward what tailnet machines POST to Telegram.

Run by the software/server/telegram-relay feature, reachable on the tailnet only: each request body, plain text, becomes one message, sent to the chat id the path names, or to mzwing's own chat for `/`.
"""

import json
import os
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

API = f"https://api.telegram.org/bot{os.environ['BOT_TOKEN']}/sendMessage"
DEFAULT_CHAT_ID = os.environ["CHAT_ID"]


class Relay(BaseHTTPRequestHandler):
    def do_POST(self) -> None:
        text = self.rfile.read(int(self.headers["Content-Length"])).decode()
        chat_id = self.path.strip("/") or DEFAULT_CHAT_ID
        request = urllib.request.Request(
            API,
            data=json.dumps({"chat_id": chat_id, "text": text}).encode(),
            headers={"Content-Type": "application/json"},
        )
        try:
            urllib.request.urlopen(request, timeout=30).close()
        except urllib.error.HTTPError as error:
            self.send_error(502, json.load(error)["description"])
            return
        except urllib.error.URLError as error:
            self.send_error(502, str(error))
            return
        self.send_response(204)
        self.end_headers()


host, port = os.environ["LISTEN"].rsplit(":", 1)
ThreadingHTTPServer((host, int(port)), Relay).serve_forever()
