#!/bin/bash
set -euo pipefail
cd "$HOME/homelab"
sudo -v
sudo docker compose config -q
sudo docker compose run --rm --no-deps caddy caddy validate --config /etc/caddy/Caddyfile
sudo docker compose up -d --force-recreate homepage-remote caddy
while read -r port target; do
  sudo tailscale serve --bg --yes --https="$port" "$target"
done < tailscale/routes.conf
tailscale serve status
