"""Run on the Podman host after the first compose up."""
import json
import os
from pathlib import Path
import secrets
import subprocess
from urllib.request import Request, urlopen

network = json.loads(subprocess.check_output(["sudo", "podman", "inspect", "homelab_adguard_1"]))[0]["NetworkSettings"]["Networks"]
base = "http://" + network["homelab_default"]["IPAddress"] + ":3000/control/install/"
urlopen(base + "get_addresses", timeout=5).close()
os.umask(0o077)
path = Path.home() / ".homelab-adguard-password"
with path.open("x") as file:
    password = secrets.token_urlsafe(24)
    file.write(password + "\n")
config = {
    "web": {"ip": "0.0.0.0", "port": 80},
    "dns": {"ip": "0.0.0.0", "port": 53},
    "username": "admin",
    "password": password,
}
request = Request(base + "configure", json.dumps(config).encode(), {"Content-Type": "application/json"})
print(urlopen(request, timeout=20).status)
