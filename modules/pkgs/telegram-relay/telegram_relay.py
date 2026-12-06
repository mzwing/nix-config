"""Forward HTTP POST bodies to Telegram."""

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
        payload: dict[str, object] = {
            "chat_id": chat_id,
            "text": text,
            "link_preview_options": {"is_disabled": True},
        }
        if self.headers.get_content_type() == "text/html":
            payload["parse_mode"] = "HTML"
        request = urllib.request.Request(
            API,
            data=json.dumps(payload).encode(),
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
