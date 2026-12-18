#!/bin/bash
# Fedora-side helper. Use harden.sh from the SSH client.
set -euo pipefail
cd "$(dirname "$0")"
target=/etc/ssh/sshd_config.d/00-homelab.conf
policy=00-homelab.conf

validate() {
    local source settings expected
    for source in 192.168.0.11 192.168.0.12 100.64.0.2 fd7a:115c:a1e0::2 203.0.113.1; do
        settings=$(/usr/sbin/sshd -T "$@" -C "user=razeev.ascx,host=$source,addr=$source" | LC_ALL=C tr "[:upper:]" "[:lower:]" | sed -E "s/([0-9]+)\.0+( |$)/\\1\\2/g")
        for expected in "permitrootlogin no" "passwordauthentication no" \
            "kbdinteractiveauthentication no" "pubkeyauthentication yes" \
            "authenticationmethods publickey" "maxauthtries 3" \
            "logingracetime 20" "persourcemaxstartups 3"; do
            grep -Fqx "$expected" <<<"$settings" || { echo "Missing $expected"; exit 1; }
        done
        [[ $(grep -c '^allowusers ' <<<"$settings") == 1 ]]
        grep -Fqx "allowusers razeev.ascx@192.168.0.11/32" <<<"$settings"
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
# Only replace the known earlier LAN-wide policy. Preserve unrelated changes.
previous=aeabf75803b952e1bbde55c6b26e27fbb9614fd5361ad4f2846cc355b311aff5
[[ ! -L $target ]]
if [[ -e $target ]] && ! cmp -s "$policy" "$target"; then
    [[ $(sha256sum "$target" | cut -d' ' -f1) == "$previous" ]] || {
        echo "Unrecognized SSH policy. Leaving it unchanged." >&2
        exit 1
    }
fi
zone=$(firewall-cmd --get-zone-of-interface=wlp1s0)
[[ -n $zone && $zone != trusted && $zone != 'no zone' ]]
fw=(firewall-cmd --zone="$zone")
rules=(
    'rule family="ipv4" priority="-30000" source address="192.168.0.11/32" port port="22" protocol="tcp" accept'
    'rule priority="-29999" port port="22" protocol="tcp" drop'
)
backup=$(mktemp -d /run/homelab-sshd.XXXXXXXX)
if [[ -e $target ]]; then cp -a "$target" "$backup/original"; fi
added=()
persisted=()
rollback() {
    set +e
    for ((i=${#persisted[@]}-1; i>=0; i--)); do
        "${fw[@]}" --permanent --remove-rich-rule="${persisted[i]}"
    done
    for ((i=${#added[@]}-1; i>=0; i--)); do
        "${fw[@]}" --remove-rich-rule="${added[i]}"
    done
    if [[ -f $backup/original ]]; then
        cp -a "$backup/original" "$target"
    else
        rm -f "$target"
    fi
    systemctl reload sshd
    echo "Rolled back SSH changes." >&2
}
trap rollback EXIT
trap 'exit 1' INT TERM HUP
install -m 600 -o root -g root "$policy" "$target"
restorecon "$target"
/usr/sbin/sshd -t
validate
systemctl reload sshd
for rule in "${rules[@]}"; do
    if ! "${fw[@]}" --query-rich-rule="$rule"; then
        "${fw[@]}" --add-rich-rule="$rule"
        added+=("$rule")
    fi
done
echo "Testing LAN and Tailscale SSH. Automatic rollback in 120 seconds."
runuser -u "$SUDO_USER" -- touch ready
for ((i=0; i<120; i++)); do
    if [[ -f confirmed ]]; then
        for rule in "${rules[@]}"; do
            if ! "${fw[@]}" --permanent --query-rich-rule="$rule"; then
                "${fw[@]}" --permanent --add-rich-rule="$rule"
                persisted+=("$rule")
            fi
            "${fw[@]}" --permanent --query-rich-rule="$rule"
        done
        trap - EXIT HUP INT TERM
        rm -f "$backup/original"
        rmdir "$backup"
        echo "Both logins verified. SSH rules active and persistent in $zone."
        exit 0
    fi
    sleep 1
done
exit 1
