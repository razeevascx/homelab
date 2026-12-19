<div align="center">

# FEDORA HOMELAB

*One Fedora laptop serves a private dashboard and filters DNS for devices on the home network.*

![Compose services](https://img.shields.io/badge/services-9-8ad7eb?style=for-the-badge&labelColor=1E202B&logoColor=D9E0EE)
![Network](https://img.shields.io/badge/network-LAN-86dbd7?style=for-the-badge&labelColor=1E202B&logoColor=D9E0EE)

**Built with**

![Fedora](https://img.shields.io/badge/Fedora-1E202B?style=for-the-badge&logo=fedora&logoColor=51A2DA)
![Podman Compose](https://img.shields.io/badge/Podman%20Compose-1E202B?style=for-the-badge&logo=podman&logoColor=6172FF)
![Python](https://img.shields.io/badge/Python-1E202B?style=for-the-badge&logo=python&logoColor=3776AB)

</div>

## Overview

Open [razeev.lab](https://razeev.lab/) on the home network to reach AdGuard Home and Fedora Cockpit from one dashboard. This repository holds the configuration deployed from a Mac to `~/homelab` on the Fedora laptop. The laptop is already configured, so use [Updates](#updates) for routine changes.

## Features

- **Local DNS** — AdGuard Home resolves `razeev.lab` to `192.168.0.127` and filters requests from devices that use it for DNS.
- **Automatic HTTPS** — Caddy redirects the dashboard hostname to HTTPS and renews its certificate through a private certificate authority (CA).
- **Persistent state** — Podman volumes retain AdGuard settings and Caddy keys across container replacements.

## Tech stack

| Component | LAN address | Role |
| --- | --- | --- |
| Homepage | [razeev.lab](https://razeev.lab/) | Dashboard with service links and an AdGuard availability check |
| Caddy | TCP 80, 443 and 8443 | Routes requests to the dashboard and AdGuard admin panel |
| AdGuard Home | [Admin panel](https://192.168.0.127:8443/) · UDP and TCP 53 for DNS | Filtering, DNS rewrites and query history |
| Stash | [Video downloader](https://razeev.lab/downloads/) | Queues video and audio downloads through yt-dlp |
| Gallery | [Image downloader](https://razeev.lab/gallery/) | Save and preview images from public links |
| Samba | `smb://192.168.0.127/Downloads` | Read-only Stash downloads for LAN devices |
| Cockpit | [Fedora console](https://192.168.0.127:9090/) | Existing host service managed separately from Compose |

The dashboard has no login. Keep these ports on the LAN. The [direct IP fallback](http://192.168.0.127/) uses plain HTTP and works without local DNS.

Shell commands handle file transfers and Compose. The two Python helpers use the standard library for JSON, HTTP requests and secure password generation. The DNS helper also verifies Caddy’s certificate. Neither script runs continuously.

## Existing Fedora host

Before deploying these changes over a running Docker installation, stage the new files in a separate directory. From the Mac repository root run this once.

```sh
tar -cf - cutover.sh lab README.md compose.yaml compose/*.yaml gallery/Containerfile samba/Containerfile setup-adguard.py map-homepage.py tailscale/serve.sh |
  ssh razeev.ascx@192.168.0.127 'mkdir -m 700 ~/podman-cutover && tar -xf - -C ~/podman-cutover'
ssh -t razeev.ascx@192.168.0.127 'bash ~/podman-cutover/cutover.sh'
```

Schedule DNS downtime and finish active downloads first. Check free space for both volume archives and imported copies. The script targets this laptop’s rootful engine, existing directory layout and package names. It leaves bind-mounted files in place. Keep an independent backup of those files. The private `~/podman-cutover/backup` directory contains the original configuration and sensitive volume archives.

Check the dashboard, Samba, Stash, Gallery and any enabled SonarQube services before accepting package removal. Review the DNF transaction. The old engine storage remains for recovery. Retire it only after checking for unrelated data and verifying backups. If startup checks fail, the script attempts to restore the previous configuration and restart the original containers. Inspect both runtimes before retrying. Existing Podman volumes block a second import.

## Getting started

Reserve `192.168.0.127` for the laptop in DHCP. The configuration uses this address explicitly. Fedora needs rootful Podman and podman-compose 1.6 or later, sudo access for the SSH user and Python 3. Run the following commands from the repository root on the Mac with SSH key access to the laptop.

### Storage

The SSD holds Fedora, Podman images, named volumes and application configuration. The Toshiba HDD mounts by UUID at `/srv/files`. Its `downloads` and `gallery` directories are bind mounts. The `personal` directory stays private. Mount the HDD before deploying. Podman commands require sudo.

### Deploy the configuration

1. **Check the host and create the deployment directory**

   ```sh
   ssh razeev.ascx@192.168.0.127 'podman-compose version && python3 --version && mkdir -p ~/homelab'
   ```

2. **Copy the configuration and helpers**

   ```sh
   tar -cf - lab samba gallery compose.yaml compose/*.yaml compose/.env.example Caddyfile setup-adguard.py map-homepage.py homepage/*.yaml tailscale/homepage/*.yaml tailscale/Caddyfile tailscale/compose.yaml tailscale/routes.conf tailscale/serve.sh README.md |
     ssh razeev.ascx@192.168.0.127 'tar -xf - -C ~/homelab'
   ```

3. **Connect to Fedora**

   ```sh
   ssh razeev.ascx@192.168.0.127
   ```

4. **Enter the deployment directory**

   ```sh
   cd ~/homelab
   ```

5. **Validate and start the stack**

   ```sh
   mkdir -p state
   install -d -m 700 state/stash
   if [ ! -s state/metube.env ]; then
     read -rs -p "New Stash password: " password
     echo
     (umask 077 && test -n "$password" && hash=$(printf '%s' "$password" | sudo podman run --rm -i "$(awk '/^    image:/ {print $2}' compose/caddy.yaml)" caddy hash-password) && printf "METUBE_HASH=%s\n" "$hash" > state/metube.env)
     unset password
   fi
   test -e ~/.homelab-smb-password || (umask 077 && set -C && openssl rand -hex 12 > ~/.homelab-smb-password)
   sudo systemctl enable podman-restart.service
   sudo ./lab config -q && sudo ./lab up -d --build
   sudo ./lab ps
   ```

### First installation only

Skip both steps on the existing laptop. On a fresh installation, wait for AdGuard’s setup service to start before running these commands on Fedora.

1. **Create the AdGuard admin account**

   ```sh
   python3 setup-adguard.py
   ```

   The script creates `~/.homelab-adguard-password` with mode `0600` and refuses to overwrite it.

2. **Register the dashboard hostname**

   ```sh
   python3 map-homepage.py
   ```

   The script uses the initial admin password and leaves a matching rewrite intact. After a password change, manage the entry under **Filters → DNS rewrites** in AdGuard Home.

## Usage

### Remote access through Tailscale

Connect to Tailscale and open [Homepage](https://fedora-1.tail9588ee.ts.net/). Its remote dashboard links to [AdGuard Home](https://fedora-1.tail9588ee.ts.net:8443/), [Cockpit](https://fedora-1.tail9588ee.ts.net:9443/) and [Stash](https://fedora-1.tail9588ee.ts.net/downloads/). Gallery and Samba stay on the LAN. Only the AdGuard web interface is proxied.

To restore these routes on the signed-in Fedora host, run `bash ~/homelab/tailscale/serve.sh`. This recreates Caddy and the remote dashboard. Check `tailscale serve status` afterward. Caddy requires the same Stash credentials on both networks.

### Connect to Downloads

Connect from the home LAN with username `media`. The share is read-only. Copy files to your device and manage deletions in Stash. Only the video downloads directory is shared. Samba listens on TCP 445 and accepts clients on `192.168.0.0/24`.

| Device | Connection |
| --- | --- |
| Windows | In File Explorer, choose **Map network drive** and enter `\\192.168.0.127\Downloads`. Select **Connect using different credentials**. |
| Mac | In Finder, press **⌘K** and enter `smb://192.168.0.127/Downloads`. |
| iPhone or iPad | In Files, choose **Browse → … → Connect to Server**, enter `smb://192.168.0.127`, choose **Registered User**, then open **Downloads**. |
| Android | In an SMB-capable file manager, add an SMB connection to `192.168.0.127` and select **Downloads**. |

Copy the separate Samba password to the Mac clipboard without printing it. The password stays outside the repository on Fedora.

```sh
ssh razeev.ascx@192.168.0.127 'tr -d "\n" < ~/.homelab-smb-password' | pbcopy
```

### Save images

Open [Gallery](https://razeev.lab/gallery/), paste a public image URL or an album link supported by gallery-dl, and select **Save images**. Click a preview to open the full image or **Download** to save it to your device. The service accepts one job at a time and skips duplicate files by content hash.

The shared collection is visible to anyone with LAN access to the dashboard. Files persist on the HDD under `/srv/files/gallery`. Manage disk usage from Fedora. The container runs as UID and GID 1000 and needs write access to that folder. To update the app after editing its source, run `sudo ./lab up -d --build gallery`.

### Download a video

Open [Stash](https://razeev.lab/downloads/), paste a public media URL, choose Video or Audio and select **Download**. Use the completed file link to save a copy on your device. Sign in as `metube` with the password chosen during setup. Anyone with that login can view the shared queue and delete files. Keep this service private.

Stash uses four workers and reserves 1 GiB of free space. The Library scans existing media under `/srv/files/downloads`. Private database files live in `state/stash`. Samba excludes hidden paths including the staging directory `.stash`. Keep the existing `state/metube.env` for Caddy authentication.

A local Stash build can override the pinned release. Load the image into rootful Podman, write its full local tag to `state/stash-image`, then run `sudo ./lab up -d --no-deps --force-recreate stash` after the queue drains. Remove the override file and repeat the command to return to the pinned release. Keep this file outside the Stash container’s writable state directory.

The native build automatically streams eligible direct MP4s through Go. Other video downloads use yt-dlp. For segmented streams it requests four fragments for one active job, two for two active jobs, and one otherwise. Rate-limited jobs use one. Each job keeps the setting it starts with.

### Switch from MeTube

Before copying the updated configuration to an existing host, let the MeTube queue finish. Stop MeTube using the old configuration and retain its state volume for rollback. Queue history, cookies and subscriptions do not migrate. Create `state/stash` as UID 1000 with permissions 0700. Pull the pinned GHCR image with `sudo ./lab pull stash`, validate Caddy, then start Stash and recreate Caddy and both dashboards. To revert, stop Stash, restore the previous configuration and start MeTube and the proxies again. Never run both writers on the same directory.

### Connect a device

Set one device’s DNS server to `192.168.0.127` to test filtering before changing router settings. Devices relying solely on this resolver need the laptop online.

The configured Mac uses `/etc/resolver/razeev.lab` with the line `nameserver 192.168.0.127`. This routes only that domain and its subdomains through AdGuard. Other browsing still uses the Mac’s default DNS servers.

### Sign in to AdGuard Home

Use `admin` at the [admin panel](https://192.168.0.127:8443/). On the Mac, copy the initial password directly to the clipboard.

```sh
ssh razeev.ascx@192.168.0.127 'tr -d "\n" < ~/.homelab-adguard-password' | pbcopy
```

After rotating the password, save it in your password manager and remove the stale password file from Fedora.

### Verify DNS and HTTPS

Run these checks on the Mac. The first query should return `192.168.0.127`. The second checks TCP resolution. The third checks the Mac’s own resolver.

```sh
dig +short @192.168.0.127 razeev.lab
dig +tcp +short @192.168.0.127 example.org
dscacheutil -q host -a name razeev.lab
```

Export Caddy’s public CA certificate over SSH and verify both endpoints without changing system trust.

```sh
scp razeev.ascx@192.168.0.127:homelab/homelab-root.crt .
curl --cacert homelab-root.crt -IL http://razeev.lab/
curl --cacert homelab-root.crt -IL https://192.168.0.127:8443/
```

The dashboard should return a **308** redirect followed by **200**. If DNS works but the browser reports an unknown authority, check certificate trust on that device.

The Mac’s login keychain trusts Caddy for SSL on `razeev.lab` only. Native macOS HTTPS requests passed verification. Chrome and curl still rejected the certificate in testing without explicit CA selection. The hostname rule does not cover AdGuard’s IP address.

## Updates

Repeat [Deploy the configuration](#deploy-the-configuration) after editing local files. From `~/homelab` on Fedora, restart the services that read mounted configuration files and check their status.

```sh
sudo ./lab up -d --force-recreate caddy homepage
sudo ./lab ps
```

The root [compose.yaml](compose.yaml) includes [Caddy](compose/caddy.yaml), [Homepage](compose/homepage.yaml), [AdGuard Home](compose/adguard.yaml), [Stash](compose/stash.yaml) and [Gallery](compose/gallery.yaml) plus [Samba](compose/samba.yaml) by default. The optional SonarQube profile adds two more services. Keep each image digest and its volume definitions in the corresponding service file. Run Compose from the repository root.

To apply a change to just one service, use its name, for example `sudo ./lab up -d homepage`.

Back up the AdGuard configuration and work volumes and Caddy’s data and configuration volumes separately from Git. Protect backups containing private CA keys. **Avoid `sudo ./lab down -v`** because it deletes the named volumes.

## Optional SonarQube profile

[SonarQube Community](compose/sonarqube.yaml) and [PostgreSQL 17](compose/postgres.yaml) share a dedicated network. Plain `sudo ./lab up -d` starts the seven core services. It does not stop an already running profile.

The Fedora laptop already has a private `compose/.env`. On a new checkout, copy [the template](compose/.env.example) to `compose/.env`, restrict it to your account and supply the existing database credentials. Keep only the three PostgreSQL settings in that file. The external volumes `server_pg`, `server_data` and `server_extensions` must exist on the host.

**Keep the old `~/server` project stopped.** Both projects reference the same database files. Never run both PostgreSQL containers at once.

From `~/homelab`, start all nine services. SonarQube publishes port 9000 on all host interfaces.

```sh
sudo ./lab --profile sonarqube up -d
```

Stop only the optional services with

```sh
sudo ./lab --profile sonarqube stop sonarqube db
```

## SSH access

Run [ssh/harden.sh](ssh/harden.sh) from the Mac at the repository root. It targets `razeev.ascx@192.168.0.127` and requires an already trusted host key, working SSH key authentication and Fedora sudo access. Keep a separate session or local console available during setup.

```sh
bash ssh/harden.sh --check
bash ssh/harden.sh
```

Use `ssh fedora-1` over Tailscale. Its access rules come from the tailnet. For recovery, use `ssh razeev.ascx@192.168.0.127` from the Mac at `192.168.0.11`. Reserve that Mac address in DHCP. Both paths must work to run the script.

The first command checks both login paths and parses the standalone [policy](ssh/00-homelab.conf). The second validates the combined configuration and applies SSH firewall rules to the Wi-Fi zone. If fresh logins fail to confirm within 120 seconds, the helper restores the previous drop-in and removes the rules it added. It only replaces the known older homelab policy.

The policy disables root, password and keyboard-interactive SSH logins. Direct OpenSSH permits only `razeev.ascx` from `192.168.0.11` with a valid public key. It limits authentication to three attempts per connection, allows 20 seconds for login and caps concurrent unauthenticated connections at three per source. OpenSSH accumulates temporary per-source penalties for failed authentication and expired handshakes. These limits do not disconnect idle authenticated shells.

## Fedora Server 45 Kickstart

[The installer template](kickstart/fedora-server.ks.in) targets the ZED Air CX3 in legacy BIOS mode. From the Mac, render the private installer and validate it against the laptop’s Fedora 45 Kickstart parser.

```sh
bash kickstart/render.sh
bash kickstart/check.sh
```

Rendering reads the current authorized Ed25519 keys over SSH and imports the [SSH policy](ssh/00-homelab.conf). The generated `state/kickstart/fedora-server.ks` and the new account’s local sudo password in `state/kickstart/sudo-password` stay outside Git. Store the password securely before installation. Repeated renders reuse it. These commands do not boot the installer.

**Installation erases the entire matching SSD.** The installer requires the explicit `homelab_wipe_ssd=YES` boot argument, a wired DHCP address on the home subnet, and a match for the SSD’s WWN, model and size. It restricts partitioning to that drive. The new layout uses GPT, a BIOS boot partition, a 2 GiB boot partition and an ext4 root filesystem.

Before booting, verify off-host backups, reserve the Ethernet address, and have console recovery available. The installed system starts in text mode with SSH and a zero-second GRUB timeout. Podman, Tailscale, service data and other homelab tools require a separate restore. The parser checks syntax and disk selection logic. A full installer boot has not been tested.
