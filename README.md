# Obsidian Sync — Self-Hosted CouchDB

A self-hosted sync server for Obsidian using CouchDB and the [Self-hosted LiveSync](https://github.com/vrtmrz/obsidian-livesync) plugin. Syncs your vault in real-time across Mac, Linux, and Android devices with no subscription cost.

---

## Prerequisites

- [Docker](https://docs.docker.com/get-docker/) and Docker Compose installed
- A domain name (for Cloudflare Tunnel) or a [Pinggy](https://pinggy.io) account
- [Obsidian](https://obsidian.md) installed on all devices

---

## Setup

### 1 — Clone the Repo

```bash
git clone https://github.com/youruser/obsidian-sync.git
cd obsidian-sync
```

### 2 — Create Your .env File

```bash
cp .env.example .env
```

Edit `.env` with your values:

```env
COUCHDB_USER=your_admin_username
COUCHDB_PASSWORD=your_secure_password
COUCHDB_DATABASE=obsidian
```

### 3 — Start CouchDB

```bash
docker compose up -d
```

Verify it's running:

```bash
curl http://localhost:5984
```

You should see a JSON response with CouchDB version info.

---

## Exposing CouchDB to the Internet

You have two options. **Never expose port 5984 directly** — always proxy through one of these methods.

### Option A — Cloudflare Tunnel (Recommended, Free, No Open Ports)

1. Install `cloudflared` on your server:

```bash
curl -L https://pkg.cloudflare.com/cloudflare-main.gpg | sudo tee /usr/share/keyrings/cloudflare-main.gpg > /dev/null
echo "deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main" | sudo tee /etc/apt/sources.list.d/cloudflared.list
sudo apt update && sudo apt install cloudflared
```

2. Log in and create a tunnel:

```bash
cloudflared tunnel login
cloudflared tunnel create obsidian-sync
```

3. Create a config file at `~/.cloudflared/config.yml`:

```yaml
tunnel: <YOUR_TUNNEL_ID>
credentials-file: /home/youruser/.cloudflared/<YOUR_TUNNEL_ID>.json

ingress:
  - hostname: couch.yourdomain.com
    service: http://localhost:5984
  - service: http_status:404
```

4. Route DNS and start the tunnel:

```bash
cloudflared tunnel route dns obsidian-sync couch.yourdomain.com
cloudflared tunnel run obsidian-sync
```

5. Run as a service so it starts on boot:

```bash
sudo cloudflared service install
sudo systemctl start cloudflared
```

Your CouchDB will now be available at `https://couch.yourdomain.com`.

---

### Option B — Pinggy (Quick, No Domain Required)

If you don't have a domain, Pinggy can expose CouchDB instantly via SSH tunneling:

```bash
ssh -p 443 -R0:localhost:5984 a.pinggy.io
```

Pinggy will output a public HTTPS URL like `https://abc123.a.pinggy.io`. Use that as your CouchDB URL in LiveSync. Note that free Pinggy tunnels expire after 60 minutes — use Cloudflare Tunnel for a permanent setup.

---

## CouchDB CORS Configuration

Open Fauxton at `https://couch.yourdomain.com/_utils`, log in, then go to **Config → CORS** and set:

| Setting | Value |
|---|---|
| Enable CORS | `true` |
| Origins | `app://obsidian.md,capacitor://localhost,http://localhost` |
| Credentials | `true` |
| Headers | `accept, authorization, content-type, origin, referer` |
| Methods | `GET, PUT, POST, HEAD, DELETE` |

Or set it directly in `local.ini` (persists across container restarts):

```ini
[cors]
origins = app://obsidian.md,capacitor://localhost,http://localhost
credentials = true
headers = accept, authorization, content-type, origin, referer
methods = GET, PUT, POST, HEAD, DELETE

[chttpd]
enable_cors = true
max_http_request_size = 4294967296

[couchdb]
max_document_size = 4294967296
```

Mount this file by adding to your `docker-compose.yml` volumes:

```yaml
- ./local.ini:/opt/couchdb/etc/local.d/local.ini
```

---

## Installing Obsidian LiveSync Plugin

On each device:

1. Open Obsidian → **Settings → Community Plugins → Browse**
2. Search **"Self-hosted LiveSync"** → Install → Enable
3. Open plugin settings → click the **wizard icon (🧙)**
4. Enter your CouchDB URL (e.g. `https://couch.yourdomain.com`), username, password, and database name

---

## Connecting Additional Devices via Setup URI

After configuring your first device:

1. In LiveSync settings → wizard icon → **"Copy current settings to a Setup URI"**
2. Set a passphrase to encrypt the URI
3. On each new device: install LiveSync → wizard icon → **"Open Setup URI"** → paste URI + passphrase
4. ***IMPORTANT*** for live syncing you have to enable it in Self-hosted LiveSync settings (sync tab 🔄) on all devices

The vault name on each device does **not** need to match — LiveSync syncs based on the CouchDB database name, not the local folder name.

---

## Data Persistence

Docker named volumes ensure data survives restarts:

| Volume | Path in Container | Contents |
|---|---|---|
| `couchdb-data` | `/opt/couchdb/data` | All vault data and documents |
| `couchdb-etc` | `/opt/couchdb/etc/local.d` | CouchDB config changes |

### Safe Commands

```bash
docker compose down                          # Stops containers, keeps volumes
docker compose restart                       # Safe full restart
docker compose pull && docker compose up -d  # Update image safely
```

### Dangerous Commands

```bash
docker compose down -v   # DELETES all volumes and data
docker volume rm ...     # Same effect
```

---

## Backup

The `backup.sh` script dumps both CouchDB named volumes to timestamped tarballs in `./backups/`:

- `couchdb-data-backup-<M-D-YY>.tar.gz` — vault data and documents
- `couchdb-etc-backup-<M-D-YY>.tar.gz` — local CouchDB config

It stops the running `couchdb` container for a consistent snapshot, then restarts it when finished (even on failure).

### Usage

```bash
chmod +x backup.sh
./backup.sh
```

Override defaults via environment variables:

| Variable | Default | Purpose |
|---|---|---|
| `BACKUP_DIR` | `./backups` | Where to write the `.tar.gz` files |
| `COMPOSE_FILE` | `docker-compose.yml` | Compose file to use |
| `DATA_VOLUME` | `couchdb-data` | Data volume name |
| `ETC_VOLUME` | `couchdb-etc` | Etc volume name |

Example — write to `/var/backups/couchdb`:

```bash
BACKUP_DIR=/var/backups/couchdb ./backup.sh
```

### Restoring

```bash
docker compose down
docker run --rm \
  -v couchdb-data:/target \
  -v "$(pwd)/backups":/backup \
  alpine tar xzf /backup/couchdb-data-backup-7-18-26.tar.gz -C /target
docker run --rm \
  -v couchdb-etc:/target \
  -v "$(pwd)/backups":/backup \
  alpine tar xzf /backup/couchdb-etc-backup-7-18-26.tar.gz -C /target
docker compose up -d
```

---

## Troubleshooting

### Files not appearing on Android after setup

This is the most common issue. The remote database may be in an inconsistent state. Fix it by doing a full rebuild:

1. On your **desktop**, go to LiveSync settings → **Maintenance tab → Overwrite remote**
2. When prompted "Send all chunks before replication?" → click **Yes**
3. Wait for the upload to fully complete, then restart Obsidian on desktop
4. On **Android**: go to **Settings → Apps → Obsidian → Storage → Clear Storage**
5. Delete the local vault folder from your phone storage
6. Reopen Obsidian, create a new empty vault
7. Reinstall LiveSync plugin → paste Setup URI → choose **"Fetch from remote"**
8. Keep Obsidian in the **foreground** until sync completes — Android will kill the connection if the app is backgrounded

---

### Changes on desktop not appearing on phone

Android aggressively kills background processes and drops the persistent CouchDB connection. To test:

- Keep Obsidian **open on screen** on your phone
- Make a change on desktop
- Watch for it to appear within ~10 seconds

For background sync to work reliably, disable battery optimization for Obsidian in Android settings:

**Settings → Apps → Obsidian → Battery → Unrestricted**

---

### "2 issues detected" — max_http_request_size and max_document_size too low

In LiveSync's **"Detect and Fix CouchDB Issues"** panel, click the **Fix** buttons next to both warnings. Or manually set in `local.ini`:

```ini
[chttpd]
max_http_request_size = 4294967296

[couchdb]
max_document_size = 4294967296
```

---

### CouchDB config not persisting after container restart

If you set config via Fauxton and it resets on restart, ensure your `couchdb-etc` volume is correctly mounted to `/opt/couchdb/etc/local.d`. Alternatively, mount a static `local.ini` file as shown in the CORS section above.

---

### Docker volume errors on startup

If you see `refers to undefined volume` errors, make sure all named volumes used in services are declared in the top-level `volumes:` block:

```yaml
volumes:
  couchdb-data:
  couchdb-etc:
```

---

## Project Structure

```
obsidian-sync/
├── docker-compose.yml
├── .env
├── .env.example
└── local.ini          # Optional: static CouchDB config
```