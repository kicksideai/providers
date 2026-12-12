# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
"""Run with unshare -Urn python3 check.py /absolute/path/to/wippy."""

from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
import os
import shutil
import socket
import ssl
import subprocess
import sys
import tempfile

FIXTURE = Path(__file__).resolve().parent
# These addresses are assigned to loopback in a namespace without external interfaces.
SITES = ("8.8.4.4", "8.8.8.8", "10.77.0.2", "127.0.0.1")
AUTH = "Basic Zml4dHVyZTpkdW1teQ=="
TARGETS = {
    "private": "https://10.77.0.2:18443",
    "loopback": "https://127.0.0.1:18443",
    "downgrade": "http://8.8.4.4:18080",
    "unrelated": "https://8.8.8.8:18443",
    "same": "https://8.8.4.4:18443",
}
hits = Counter()


class Receiver(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.removeprefix("/")
        hits[path, self.headers.get("Authorization")] += 1
        self.send_response(302 if path in TARGETS else 204)
        if path in TARGETS:
            self.send_header("Location", f"{TARGETS[path]}/destination/{path}")
        self.end_headers()

    def log_message(self, *args):
        pass


def run(binary, work):
    source = work / "src"
    source.mkdir()
    shutil.copyfile(FIXTURE / "index.yaml.fixture", source / "_index.yaml")
    shutil.copyfile(FIXTURE / "probe.lua", source / "probe.lua")
    shutil.copyfile(FIXTURE.parents[1] / "src/security/_index.yaml", source / "policies.yaml")
    (work / "wippy.yaml").write_text("organization: kickside\nmodule: wordpress-redirect-regression\n")
    (work / "wippy.lock").write_text("version: v1\nmodules: []\n")
    (work / ".wippy.yaml").write_text(
        'version: "1.0"\nsecurity: {strict_mode: false}\ndirectories: {modules: .wippy, src: ./src}\n'
    )
    cert, key = work / "fixture.crt", work / "fixture.key"
    san = ",".join(f"IP:{site}" for site in SITES)
    subprocess.run(
        ["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
         "-subj", "/CN=WordPress fixture", "-addext", "subjectAltName=" + san,
         "-keyout", key, "-out", cert], check=True, capture_output=True,
    )
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain(cert, key)
    with ThreadingHTTPServer(("0.0.0.0", 18443), Receiver) as https, \
         ThreadingHTTPServer(("0.0.0.0", 18080), Receiver) as http:
        https.socket = tls.wrap_socket(https.socket, server_side=True)
        for receiver in (https, http):
            Thread(target=receiver.serve_forever, daemon=True).start()
        result = subprocess.run(
            [binary, "test", "-c"], cwd=work, check=True, text=True, capture_output=True, timeout=40,
            env={**os.environ, "SSL_CERT_FILE": str(cert), "NO_PROXY": "*", "TMPDIR": str(work)},
        )
        assert all(hits[name, AUTH] == 1 for name in TARGETS), (hits, result.stdout)
        for name in ("private", "loopback", "downgrade"):
            assert f"RESULT {name} denied" in result.stdout, result.stdout
            assert not any(path == f"destination/{name}" for path, _ in hits), hits
        for name, authorization in (("unrelated", None), ("same", AUTH)):
            assert f"RESULT {name} 204" in result.stdout, result.stdout
            assert {auth: count for (path, auth), count in hits.items()
                    if path == f"destination/{name}"} == {authorization: 1}, hits
        print("Private and loopback: denied, zero destination requests")
        print("HTTP downgrade: denied, zero destination requests")
        print("Unrelated HTTPS: one destination request, no Authorization")


if __name__ == "__main__":
    if [name for _, name in socket.if_nameindex()] != ["lo"]:
        sys.exit("Run in a new network namespace with only the loopback interface")
    subprocess.run(["ip", "link", "set", "lo", "up"], check=True)
    for site in SITES[:-1]:
        subprocess.run(["ip", "addr", "add", f"{site}/32", "dev", "lo"], check=True)
    with tempfile.TemporaryDirectory(prefix="wordpress-redirect-", dir=Path.cwd()) as directory:
        run(Path(sys.argv[1]).resolve(strict=True), Path(directory))
