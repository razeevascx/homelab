<div align="center">

# FEDORA HOMELAB

*One Fedora laptop serves a private dashboard and filters DNS for devices on the home network.*

![Compose services](https://img.shields.io/badge/services-3-8ad7eb?style=for-the-badge&labelColor=1E202B&logoColor=D9E0EE)
![Network](https://img.shields.io/badge/network-LAN-86dbd7?style=for-the-badge&labelColor=1E202B&logoColor=D9E0EE)

**Built with**

![Fedora](https://img.shields.io/badge/Fedora-1E202B?style=for-the-badge&logo=fedora&logoColor=51A2DA)
![Docker Compose](https://img.shields.io/badge/Docker%20Compose-1E202B?style=for-the-badge&logo=docker&logoColor=6172FF)
![Python](https://img.shields.io/badge/Python-1E202B?style=for-the-badge&logo=python&logoColor=3776AB)

</div>

## Overview

Open [razeev.lab](https://razeev.lab/) on the home network to reach AdGuard Home and Fedora Cockpit from one dashboard. This repository holds the configuration deployed from a Mac to `~/homelab` on the Fedora laptop. The laptop is already configured, so use [Updates](#updates) for routine changes.

## Features

- **Local DNS** — AdGuard Home resolves `razeev.lab` to `192.168.0.147` and filters requests from devices that use it for DNS.
- **Automatic HTTPS** — Caddy redirects the dashboard hostname to HTTPS and renews its certificate through a private certificate authority (CA).
- **Persistent state** — Docker volumes retain AdGuard settings and Caddy keys across container replacements.

## Tech stack

| Component | LAN address | Role |
| --- | --- | --- |
| Homepage | [razeev.lab](https://razeev.lab/) | Dashboard with service links and an AdGuard availability check |
| Caddy | TCP 80, 443 and 8443 | Routes requests to the dashboard and AdGuard admin panel |
| AdGuard Home | [Admin panel](https://192.168.0.147:8443/) · UDP and TCP 53 for DNS | Filtering, DNS rewrites and query history |
| Cockpit | [Fedora console](https://192.168.0.147:9090/) | Existing host service managed separately from Compose |

The dashboard has no login. Keep these ports on the LAN. The [direct IP fallback](http://192.168.0.147/) uses plain HTTP and works without local DNS.

Shell commands handle file transfers and Compose. The two Python helpers use the standard library for JSON, HTTP requests and secure password generation. The DNS helper also verifies Caddy’s certificate. Neither script runs continuously.

## Getting started

Reserve `192.168.0.147` for the laptop in DHCP. The configuration uses this address explicitly. Fedora needs Docker Compose, Docker access for the SSH user and Python 3. Run the following commands from the repository root on the Mac with SSH key access to the laptop.

### Deploy the configuration

1. **Check the host and create the deployment directory**

   ```sh
   ssh razeevascx@192.168.0.147 'docker compose version && python3 --version && mkdir -p ~/homelab'
   ```

2. **Copy the configuration and helpers**

   ```sh
   tar -cf - compose.yaml Caddyfile setup-adguard.py map-homepage.py homepage/*.yaml README.md |
     ssh razeevascx@192.168.0.147 'tar -xf - -C ~/homelab'
   ```

3. **Connect to Fedora**

   ```sh
   ssh razeevascx@192.168.0.147
   ```

4. **Enter the deployment directory**

   ```sh
   cd ~/homelab
   ```

5. **Validate and start the stack**

   ```sh
   docker compose config -q && docker compose up -d
   docker compose ps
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

### Connect a device

Set one device’s DNS server to `192.168.0.147` to test filtering before changing router settings. Devices relying solely on this resolver need the laptop online.

The configured Mac uses `/etc/resolver/razeev.lab` with the line `nameserver 192.168.0.147`. This routes only that domain and its subdomains through AdGuard. Other browsing still uses the Mac’s default DNS servers.

### Sign in to AdGuard Home

Use `admin` at the [admin panel](https://192.168.0.147:8443/). On the Mac, copy the initial password directly to the clipboard.

```sh
ssh razeevascx@192.168.0.147 'tr -d "\n" < ~/.homelab-adguard-password' | pbcopy
```

After rotating the password, save it in your password manager and remove the stale password file from Fedora.

### Verify DNS and HTTPS

Run these checks on the Mac. The first query should return `192.168.0.147`. The second checks TCP resolution. The third checks the Mac’s own resolver.

```sh
dig +short @192.168.0.147 razeev.lab
dig +tcp +short @192.168.0.147 example.org
dscacheutil -q host -a name razeev.lab
```

Export Caddy’s public CA certificate over SSH and verify both endpoints without changing system trust.

```sh
ssh razeevascx@192.168.0.147 'cd ~/homelab && docker compose exec -T caddy cat /data/caddy/pki/authorities/local/root.crt' > homelab-root.crt
curl --cacert homelab-root.crt -IL http://razeev.lab/
curl --cacert homelab-root.crt -IL https://192.168.0.147:8443/
```

The dashboard should return a **308** redirect followed by **200**. If DNS works but the browser reports an unknown authority, check certificate trust on that device.

The Mac’s login keychain trusts Caddy for SSL on `razeev.lab` only. Native macOS HTTPS requests passed verification. Chrome and curl still rejected the certificate in testing without explicit CA selection. The hostname rule does not cover AdGuard’s IP address.

## Updates

Repeat [Deploy the configuration](#deploy-the-configuration) after editing local files. From `~/homelab` on Fedora, restart the services that read mounted configuration files and check their status.

```sh
docker compose restart caddy homepage
docker compose ps
```

Images are pinned by digest in [compose.yaml](compose.yaml). Update those digests deliberately when upgrading.

Back up the AdGuard configuration and work volumes and Caddy’s data and configuration volumes separately from Git. Protect backups containing private CA keys. **Avoid `docker compose down -v`** because it deletes the named volumes.
