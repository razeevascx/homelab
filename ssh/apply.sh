#!/bin/bash
# Fedora-side helper. Use harden.sh from the SSH client.
set -euo pipefail
cd "$(dirname "$0")"
target=/etc/ssh/sshd_config.d/00-homelab.conf
policy=00-homelab.conf

validate() {
    local source settings expected net
    for source in 192.168.0.11 100.64.0.2 fd7a:115c:a1e0::2 203.0.113.1; do
        settings=$(/usr/sbin/sshd -T "$@" -C "user=razeev.ascx,host=$source,addr=$source" | LC_ALL=C tr "[:upper:]" "[:lower:]" | sed -E "s/([0-9]+)\.0+( |$)/\\1\\2/g")
        for expected in "permitrootlogin no" "passwordauthentication no" \
            "kbdinteractiveauthentication no" "pubkeyauthentication yes" \
            "authenticationmethods publickey" "maxauthtries 3" \
            "logingracetime 20" "persourcemaxstartups 3"; do
            grep -Fqx "$expected" <<<"$settings" || { echo "Missing $expected"; exit 1; }
        done
        [[ $(grep -c '^allowusers ' <<<"$settings") == 3 ]]
        for net in 192.168.0.0/24 100.64.0.0/10 fd7a:115c:a1e0::/48; do
            grep -Fqx "allowusers razeev.ascx@$net" <<<"$settings"
        done
        grep -Eq '^persourcepenalties .*authfail:20 .*grace-exceeded:20 .*max:600 min:50( |$)' <<<"$settings"
    done
}

case "${1:-}" in
    --check)
        ssh-keygen -q -t ed25519 -N '' -f key
        validate -f "$PWD/$policy" -h "$PWD/key"
        echo "Fresh key login and standalone policy validation passed."
        exit 0 ;;
    --apply) [[ $EUID == 0 && ${SUDO_USER:-} == razeev.ascx ]] || exit 1 ;;
    *) echo "Run bash ssh/harden.sh on your Mac." >&2; exit 2 ;;
esac

exec 9>/run/lock/homelab-sshd.lock
flock -n 9
if [[ -e $target || -L $target ]]; then
    if ! cmp -s "$policy" "$target"; then
        echo "Existing policy differs. Leaving it unchanged." >&2
        exit 1
    fi
    /usr/sbin/sshd -t
    validate
    echo "Policy already installed and validated. No changes needed."
    exit 0
fi

rollback() {
    rm -f "$target"
    systemctl reload sshd
    echo "Restored previous SSH settings." >&2
}
trap rollback EXIT
trap 'exit 1' INT TERM HUP
install -m 600 -o root -g root "$policy" "$target"
restorecon "$target"
/usr/sbin/sshd -t
validate
systemctl reload sshd
echo "Testing a fresh key login. Automatic rollback in 120 seconds."
runuser -u "$SUDO_USER" -- touch ready
for ((i=0; i<120; i++)); do
    if [[ -f confirmed ]]; then
        trap - EXIT HUP INT TERM
        echo "SSH policy active. Fresh key login verified."
        exit 0
    fi
    sleep 1
done
exit 1
