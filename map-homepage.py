"""Register the dashboard in AdGuard Home from the Fedora Compose directory."""
import base64
import json
from pathlib import Path
import ssl
import subprocess
from urllib.request import Request, urlopen

ca = subprocess.check_output([
    "sudo", "docker", "compose", "exec", "-T", "caddy", "cat",
    "/data/caddy/pki/authorities/local/root.crt"
], stdin=subprocess.DEVNULL, text=True)
context = ssl.create_default_context(cadata=ca)
password = (Path.home() / ".homelab-adguard-password").read_text().strip()
auth = base64.b64encode(f"admin:{password}".encode()).decode()


def rewrite(action, entry=None):
    data = json.dumps(entry).encode() if entry else None
    request = Request(f"https://192.168.0.127:8443/control/rewrite/{action}", data,
                      {"Authorization": f"Basic {auth}", "Content-Type": "application/json"})
    with urlopen(request, context=context, timeout=10) as response:
        return response.read()


record = {"domain": "razeev.lab", "answer": "192.168.0.127"}
for existing in json.loads(rewrite("list")):
    if existing["domain"] == record["domain"]:
        if existing["answer"] != record["answer"] or not existing.get("enabled", True):
            raise SystemExit("Conflicting or disabled rewrite for razeev.lab")
        break
else:
    rewrite("add", record)
