#!/bin/bash
# Run as the Fedora login user from the staged directory.
set -euo pipefail
umask 077
stage=$(cd "$(dirname "$0")" && pwd)
cd "$HOME/homelab"
[[ $stage != "$PWD" && ! -e lab ]]
if [[ -d $stage/backup && -f $stage/backup/failed-lab && ! -e $stage/backup/stopped ]]; then
  mv -T "$stage/backup" "$stage/backup.preflight.$(date +%s)"
fi
[[ ! -e $stage/backup ]]
mountpoint -q /srv/files
sudo -v

sudo docker ps -a --format '{{.Names}} {{.Status}}'
sudo docker volume ls
running=$(sudo docker ps -q)
[[ -n $running ]]
for id in $running; do
  project=$(sudo docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$id")
  [[ $project == homelab ]] || { echo "Separate workload $id needs migration first"; exit 1; }
done
volumes=(homelab_{adguard_conf,adguard_work,caddy_data,caddy_config})
profiles=()
if sudo docker ps --filter label=com.docker.compose.service=db -q | grep -q .; then
  profiles=(--profile sonarqube)
fi
for v in server_pg server_data server_extensions homelab_metube_state; do
  if sudo docker volume inspect "$v" >/dev/null 2>&1; then volumes+=("$v"); fi
done
bytes=0
for v in "${volumes[@]}"; do
  src=$(sudo docker volume inspect -f '{{.Mountpoint}}' "$v")
  size=$(sudo du -sb "$src" | cut -f1)
  bytes=$((bytes + size))
  if sudo podman volume exists "$v"; then echo "Existing Podman volume $v"; exit 1; fi
done
# This laptop stores images, imports and backup archives on the same filesystem.
free=$(df -B1 --output=avail / | tail -1)
required=$((2 * bytes + 5 * 1024 * 1024 * 1024))
if (( free < required )); then
  echo "Need roughly $((required / 1073741824 + 1)) GiB free on /. Check sudo vgs and df -h / before retrying."
  sudo vgs
  exit 1
fi
sudo dnf install podman podman-compose bind-utils
files=(compose.yaml compose/{adguard,caddy,gallery,homepage,postgres,samba,sonarqube,stash}.yaml
       setup-adguard.py map-homepage.py tailscale/serve.sh README.md)
backup=$stage/backup
mkdir "$backup"
tar -cf "$backup/original.tar" "${files[@]}" gallery/Dockerfile samba/Dockerfile
printf '%s\n' "$running" > "$backup/running"
rollback() {
  trap - ERR
  set +e
  if [[ -f $backup/stopped ]]; then
    sudo ./lab "${profiles[@]}" down || { echo "Check Podman before restarting Docker"; exit 1; }
  fi
  tar -xf "$backup/original.tar"
  mv lab "$backup/failed-lab"
  if [[ -f $backup/stopped ]]; then sudo docker start $running; fi
  echo "Check Docker status and backup at $backup" >&2
  exit 1
}
trap rollback ERR
for f in "${files[@]}" lab gallery/Containerfile samba/Containerfile; do cp -p "$stage/$f" "$f"; done
mv gallery/Dockerfile "$backup/gallery.Dockerfile"
mv samba/Dockerfile "$backup/samba.Dockerfile"
sudo ./lab "${profiles[@]}" config -q
sudo ./lab "${profiles[@]}" pull
sudo ./lab build gallery samba
sudo -v
touch "$backup/stopped"
sudo docker stop -t 90 $running
for v in "${volumes[@]}"; do
  src=$(sudo docker volume inspect -f '{{.Mountpoint}}' "$v")
  sudo tar --numeric-owner -C "$src" -cf - . > "$backup/$v.tar"
  sudo podman volume create "$v"
  sudo podman volume import "$v" - < "$backup/$v.tar"
done
sudo ./lab "${profiles[@]}" up -d
sleep 10
for service in $(sudo ./lab "${profiles[@]}" config --services); do
  test "$(sudo podman inspect -f '{{.State.Running}}' "homelab_${service}_1")" = true
done
curl --retry 5 --retry-connrefused --max-time 10 -fsS --cacert homelab-root.crt \
  --resolve razeev.lab:443:192.168.0.127 https://razeev.lab/ >/dev/null
dig +short @192.168.0.127 razeev.lab A | grep -Fx 192.168.0.127
trap - ERR
sudo systemctl disable --now docker.socket docker.service
sudo systemctl enable podman-restart.service
sudo ./lab ps
echo "Verify downloads, Samba and optional services. Review inactive volumes before retiring Docker."
read -rp "Type REMOVE to uninstall Docker packages, or press Enter to defer: " answer
if [[ $answer == REMOVE ]]; then
  sudo dnf remove --no-autoremove docker-cli docker-compose docker-compose-switch docker-buildx \
    moby-engine moby-engine-nano moby-engine-rootless-extras moby-filesystem
fi
