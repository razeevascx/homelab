#!/usr/bin/env bash
# Validate on the existing Fedora 44 machine. Never run the install scripts.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY' | ssh -o BatchMode=yes -o StrictHostKeyChecking=yes razeev.ascx@192.168.0.127 'python3 -c "
import sys, warnings
from pykickstart.parser import KickstartParser
from pykickstart.version import makeVersion
warnings.simplefilter(\"error\")
raw=sys.stdin.read()
for disk in (\"sda\", \"sdb\"):
    parts=raw.split(\"<<STORAGE\\n\")[1].split(\"\\nSTORAGE\")[0].replace(\"\$disk\", disk)
    data=raw.replace(\"%include /tmp/homelab-storage.ks\", parts)
    handler=makeVersion(\"F45\")
    KickstartParser(handler,followIncludes=False).readKickstartFromString(data)
    assert handler.ignoredisk.onlyuse == [disk]
    assert handler.clearpart.drives == [disk]
    assert handler.bootloader.bootDrive == disk
    assert len(handler.partition.partitions) == 3
    assert all(p.disk == disk for p in handler.partition.partitions)
print(\"Fedora 45 syntax and both SSD enumeration cases passed.\")
"'
import re, subprocess
from pathlib import Path
data=Path("state/kickstart/fedora-server.ks").read_text()
for script in re.findall(r"^%(?:pre|post) .*?\n(.*?)^%end", data, re.S|re.M):
    subprocess.run(["bash", "-n"], input=script, text=True, check=True)
assert not any(x in data for x in ("@HASH@", "@KEYS@", "@POLICY@"))
print(re.sub(r"--password=\S+", "--password=REDACTED", data))
PY
