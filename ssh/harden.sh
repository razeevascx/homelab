#!/usr/bin/env bash
# Run on the Mac. Always test with a new SSH transport, never a shared session.
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in
    ""|--check) ;;
    *) echo "Usage: bash ssh/harden.sh [--check]" >&2; exit 2 ;;
esac
host=razeev.ascx@192.168.0.127
opts=(-o ControlPath=none -o PreferredAuthentications=publickey
      -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=8)
connect() { ssh "${opts[@]}" "$host" "$@"; }
[[ $(connect 'echo "${SSH_CONNECTION%% *}"') == 192.168.0.11 ]] || {
    echo "The Mac must be at 192.168.0.11." >&2
    exit 1
}
tail_login() {
    ssh -o ControlPath=none -o BatchMode=yes -o StrictHostKeyChecking=yes \
        -o ConnectTimeout=8 razeev.ascx@fedora-1 'test "$(id -un)" = razeev.ascx && test "$(hostname -s)" = fedora'
}
tail_login
stage=$(connect 'umask 077; mktemp -d /tmp/homelab-ssh.XXXXXXXXXX')
[[ $stage =~ ^/tmp/homelab-ssh\.[a-zA-Z0-9]{10}$ ]] || exit 1
watcher=
cleanup() {
    if [[ -n $watcher ]]; then
        kill "$watcher" 2>/dev/null || true
        wait "$watcher" 2>/dev/null || true
    fi
    connect "cd '$stage' && rm -f apply.sh 00-homelab.conf ready confirmed key key.pub && rmdir '$stage'" || true
}
trap cleanup EXIT
scp "${opts[@]}" apply.sh 00-homelab.conf "$host:$stage/"
connect "cd '$stage' && bash apply.sh --check"
if [[ ${1:-} == --check ]]; then exit 0; fi

# This connection can observe the reload but cannot confirm it. Only a
# separate public-key connection opened after the reload can do that.
verify() {
    connect "cd '$stage' && while test ! -f ready; do test -f apply.sh || exit 1; sleep 1; done" </dev/null || return 1
    tail_login </dev/null || return 1
    connect "cd '$stage' && test -f ready && touch confirmed" </dev/null
}
verify &
watcher=$!
ssh "${opts[@]}" -tt "$host" "cd '$stage' && sudo /bin/bash ./apply.sh --apply"
