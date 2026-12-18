#!/bin/sh
set -eu
test -s /run/secrets/smb-password
cat /run/secrets/smb-password /run/secrets/smb-password | smbpasswd -s -a media
exec smbd --foreground --no-process-group --debug-stdout
