#!/bin/bash
set -euo pipefail
cd "$HOME/homelab"
sudo -v
sudo ./lab config -q
sudo ./lab run --rm --no-deps caddy caddy validate --config /etc/caddy/Caddyfile
sudo ./lab up -d --force-recreate homepage-remote caddy
while read -r port target; do
  sudo tailscale serve --bg --yes --https="$port" "$target"
done < tailscale/routes.conf
tailscale serve status
