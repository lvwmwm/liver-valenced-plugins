import hashlib
import http.server
import json
import os
import re
import ssl
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
ZIP_RE = re.compile(r"^(liver\.[a-z-]+)@(\d+\.\d+\.\d+)\.zip$")


def load_plugins(host, scheme):
    plugins = {}
    for name in sorted(os.listdir(ROOT)):
        match = ZIP_RE.match(name)
        if not match:
            continue
        plugin_id, version = match.group(1), match.group(2)
        data = open(os.path.join(ROOT, name), "rb").read()
        entry = plugins.setdefault(
            plugin_id,
            {
                "name": plugin_id,
                "description": "Local iOS native plugin test build.",
                "author": "Livie <755950362342457384>",
                "contributors": [],
                "icon": "SparklesIcon",
                "channels": {},
                "versions": {},
            },
        )
        entry["channels"]["latest"] = version
        entry["versions"][version] = {
            "url": f"{scheme}://{host}/{name}",
            "sha256": hashlib.sha256(data).hexdigest(),
            "size": len(data),
            "dependencies": {
                "valenced.api": {"version": ">=1 <2"},
                "discord": {"version": "*"},
            },
        }
    return plugins


class RepoHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def do_GET(self):
        if self.path.split("?", 1)[0] not in ("/", "/index.json"):
            return super().do_GET()
        host = self.headers.get("Host", "192.168.100.5:8765")
        scheme = "https" if isinstance(self.connection, ssl.SSLSocket) or self.headers.get("X-Forwarded-Proto") == "https" else "http"
        doc = {
            "format": 1,
            "name": "Liquid Glass Local Test",
            "description": "Local test repo for iOS native plugins.",
            "plugins": load_plugins(host, scheme),
        }
        body = json.dumps(doc, indent=2).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    port = int(sys.argv[1])
    httpd = http.server.ThreadingHTTPServer(("0.0.0.0", port), RepoHandler)
    if len(sys.argv) > 2:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(os.path.join(ROOT, "server.crt"), os.path.join(ROOT, "server.key"))
        httpd.socket = ctx.wrap_socket(httpd.socket, server_side=True)
    httpd.serve_forever()
