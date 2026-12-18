#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
mkdir -p state/kickstart
out=state/kickstart
keys=$(ssh -o BatchMode=yes -o StrictHostKeyChecking=yes razeev.ascx@192.168.0.127 \
    'cat ~/.ssh/authorized_keys' | awk 'NF && $1 !~ /^#/ {if ($1!="ssh-ed25519" || $2 !~ /^[A-Za-z0-9+\/=]+$/) exit 1; print $1, $2}')
test -n "$keys"
grep -Fxq "$(awk '{print $1,$2}' "$HOME/.ssh/id_ed25519.pub")" <<< "$keys" || {
    echo "Current Mac public key missing from authorized_keys." >&2
    exit 1
}
if [[ ! -e $out/sudo-password ]]; then
    (set -C; openssl rand -hex 20 > "$out/sudo-password")
fi
test -s "$out/sudo-password"
chmod 600 "$out/sudo-password"
openssl passwd -6 -stdin < "$out/sudo-password" | python3 -c '
from pathlib import Path
import sys
template = Path("kickstart/fedora-server.ks.in").read_text()
hashed = sys.stdin.read().strip()
if not hashed.startswith("$6$"):
    sys.exit("No usable password hash")
keys = sys.argv[1]
policy = Path("ssh/00-homelab.conf").read_text().strip()
ks = template.replace("@HASH@", hashed).replace("@KEYS@", keys).replace("@POLICY@", policy)
Path("state/kickstart/fedora-server.ks").write_text(ks)
' "$keys"
echo "Created state/kickstart/fedora-server.ks. Keep the entire state directory private."
