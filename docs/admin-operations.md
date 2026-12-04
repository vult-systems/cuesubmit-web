# Admin Operations

Quick-reference for CueSubmit Web + OpenCue administration.

---

## Infrastructure

| What | Value |
|------|-------|
| Production server | `YOUR_SERVER_IP` |
| SSH | `ssh YOUR_SSH_USER@YOUR_SERVER_IP` |
| CueSubmit Web | `http://YOUR_SERVER_IP:3000` |
| REST Gateway | `http://YOUR_SERVER_IP:8448` (JWT auth) |
| Cuebot gRPC | `YOUR_SERVER_IP:8443` |
| PostgreSQL | `127.0.0.1:5432` — user: `cuebot`, pass: `YOUR_DB_PASSWORD`, db: `cuebot_local` |
| SQLite (users/hosts) | `/app/data/cuesubmit.db` (Docker), `data/cuesubmit.db` (local) |
| JWT secret | `${JWT_SECRET}` |
| Session secret | `${SESSION_SECRET}` |
| Docker container | `cuesubmit-web`, network_mode: host |
| Render output volume | `/angd_server_pool/renderRepo` → `/mnt/RenderOutputRepo:ro` |
| Render source volume | `/opt/perforce/deadlineRenderSource` → `/mnt/RenderSourceRepository:ro` |
| Log path in OpenCue DB | `//YOUR_SERVER_IP/RenderOutputRepo/OpenCue/Logs/...` |
| Windows UNC access | `\\YOUR_SERVER_IP\RenderOutputRepo\OpenCue\Logs\...` |

---

## Perforce Server Disk Management

### Partition Layout

The production server has three separate storage pools. It is critical to understand which one is which:

| Filesystem | Mount | Size | Notes |
|-----------|-------|------|-------|
| `/dev/mapper/ubuntu--vg-ubuntu--lv` | `/` (root) | 98GB | OS, logs, home dirs — **can fill up** |
| `perforce_pool/p4data` | `/opt/perforce` | 5.4TB | P4 server data |
| `angd_server_pool` | `/angd_server_pool` | 28TB | Render repo, P4 depot, backups |

The root `/` partition is the danger zone. Syslog, journal, MongoDB logs, and Docker all write there by default.

### Check Disk Usage

```bash
ssh perforce@10.50.35.83
df -h                          # all partitions
du -sh /var/log/*/ | sort -rh  # what's eating /var/log
```

### Key Perforce Configurables (set May 1, 2026)

| Configurable | Value | Why |
|---|---|---|
| `filesys.TEMP.min` | `100M` | Default 250M was blocking submits when `/` was full |
| `server` (debug level) | `0` | Was set to `3` via `P4DEBUG=server=3` in p4dctl.conf, flooding syslog at ~4GB/day |

Verify current settings:

```bash
P4TMP=/angd_server_pool/perforce/tmp p4 -p 1666 -u cagarc12 configure show
```

### If Submits Fail with "TEMP filesystem has only X free"

This means `/` is full again. Quick check:

```bash
df -h /
du -sh /var/log/*/ | sort -rh  # syslogs usually the culprit
```

To clear rotated syslogs (safe — no production data):

```bash
sudo rm /var/log/syslog.1 /var/log/syslog.*.gz
sudo truncate -s 0 /var/log/syslog   # truncate, NOT rm — rsyslog has it open
```

To lower the threshold temporarily while investigating:

```bash
P4TMP=/angd_server_pool/perforce/tmp p4 -p 1666 -u cagarc12 configure set 'filesys.TEMP.min=100M'
```

> **Important:** If `/` was recently at 100% full, PostgreSQL may have crashed. Check it too (see below).

### If Hosts/Jobs Return a 500 Error (Cuebot Can't Reach Database)

Symptom: Site shows "failed to reach host" or all API calls return 500.

This means Cuebot lost its PostgreSQL connection — usually because Postgres crashed (often triggered by a full disk).

**Step 1 — Check PostgreSQL:**

```bash
pg_isready -h 127.0.0.1 -p 5432
pg_lsclusters
```

If status is `down`:

```bash
sudo pg_ctlcluster 16 main start
```

**Step 2 — Restart Cuebot** (HikariPool won't reconnect on its own):

```bash
sudo systemctl restart cuebot.service
sudo systemctl status cuebot.service
```

Cuebot takes ~15 seconds to fully initialize after restart.

### Root Cause: P4DEBUG server=3 in p4dctl.conf

`/etc/perforce/p4dctl.conf` originally contained `P4DEBUG = "server=3"`, which logs every single P4 server operation to syslog. This filled the 98GB root disk with ~57GB of logs over ~2 months.

This was fixed on May 1, 2026:

1. `sed` changed `server=3` → `server=0` in `/etc/perforce/p4dctl.conf` (persists across p4d restarts)
2. `p4 configure set 'server=0'` applied the change to the running server immediately (no restart needed)

---

## Deploy

```bash
# Standard deploy — uses Docker layer cache, fast when only code changes (~20-30s)
ssh YOUR_SSH_USER@YOUR_SERVER_IP "cd /home/perforce/cuesubmit-web && git pull && docker compose build && docker compose up -d"

# Full rebuild — only needed when Dockerfile or system dependencies change (~80s)
ssh YOUR_SSH_USER@YOUR_SERVER_IP "cd /home/perforce/cuesubmit-web && git pull && docker compose build --no-cache && docker compose up -d"
```

After deploy, seed production tracking data if this is the first time (see [Production Tracking](#production-tracking) section below):
```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP "docker exec cuesubmit-web node -e \"fetch('http://localhost:3000/api/production/acts').then(r=>r.json()).then(d=>console.log(d.acts?.length?'Production data exists':'Need to seed'))\""
```

Verify:
```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP "docker ps --filter name=cuesubmit-web --format '{{.Status}}'"
```

View logs:
```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP "docker logs cuesubmit-web --tail 30"
```

---

## OpenCue Client Deploy

This system remotely deploys updated CueNimby/RQD files to render stations and automatically restarts everything without manual intervention.

### Components

| Component | Location |
|-----------|----------|
| Deploy share | `\\10.50.35.83\RenderSourceRepository\Utility\OpenCue_Deploy` |
| `UPDATE.bat` | `opencue/uiw3d_installers/OpenCue_Deploy/UPDATE.bat` |
| `post-update.ps1` | `opencue/uiw3d_installers/OpenCue_Deploy/post-update.ps1` |
| Publish script | `scripts/publish-to-share.ps1` |
| Deploy trigger | `scripts/opencue-deploy.js` |
| Web UI deploy page | `src/app/(dashboard)/admin/deploy/page.tsx` |
| Debug log on clients | `C:\OpenCue\logs\post-update-debug.log` |
| Update log on clients | `C:\OpenCue\logs\update.log` |

### How It Works (End-to-End)

1. **Publish** — Run `scripts/publish-to-share.ps1` from the dev machine. Copies 18 files from the repo to the deploy share (including `post-update.ps1` and `UPDATE.bat`).
2. **Trigger** — Submit via the web UI deploy page or `node scripts/opencue-deploy.js`. This submits a maintenance frame to OpenCue targeting the selected host's IP tag.
3. **Client execution** — OpenCue dispatches the frame to the target host. The frame runs `UPDATE.bat` as SYSTEM, which:
   a. Copies all deploy share files to `C:\OpenCue\`
   b. Computes a time ~40 seconds in the future via PowerShell
   c. Creates a Windows scheduled task (`OpenCueRQDRestart`) via `schtasks /create /ru SYSTEM /rl HIGHEST /st HH:mm:ss`
4. **Post-update** — `post-update.ps1` runs as SYSTEM ~40 seconds later:
   a. Restarts the `OpenCueRQD` Windows service
   b. Detects the logged-in user via `Win32_ComputerSystem.UserName` + `explorer.exe GetOwner` on the explorer process
   c. Registers a per-user scheduled task (`Register-ScheduledTask -LogonType Interactive`) whose action is: `cmd.exe /c taskkill /F /IM pythonw.exe /T & timeout /t 2 & wscript.exe "C:\...\StartCueNimby.vbs"`
   d. This task runs in the user's own interactive session so `taskkill` has authority to kill pythonw across the Windows 11 session boundary

### Publishing to the Share

```powershell
# From the repo root on your dev machine:
powershell.exe -File scripts\publish-to-share.ps1
```

### Deploying to a Specific Host

```bash
# Via web UI
http://YOUR_SERVER_IP:3000/admin/deploy
# Select host, click Deploy

# Via command line (target host by IP)
$env:TARGET_HOST = "10.40.14.239"
node scripts/opencue-deploy.js
```

### Checking Deploy Status

```bash
# On production server — look for the maintenance frame
curl -s -X POST http://127.0.0.1:8448/job.JobInterface/GetJobs \
  -H "Content-Type: application/json" -H "Authorization: Bearer <JWT>" \
  -d '{"r":{"show":"maintenance"}}'
```

### Reading the Debug Log (on client)

After a deploy, check:
```
\\<HOST_IP>\C$\OpenCue\logs\post-update-debug.log
```

A successful run includes entries like:
```
[INFO] === post-update.ps1 starting ===
[INFO] Restarting OpenCueRQD service...
[OK]   OpenCueRQD restarted
[INFO] Interactive users found: AD\username
[OK]   Task triggered for AD\username
[OK]   pythonw running: YES PID=XXXX
```

### Known PowerShell 5.1 Gotchas (for Future Maintenance)

When editing `post-update.ps1`, keep these in mind:

| Gotcha | Detail |
|--------|--------|
| **UTF-8 without BOM** | PS 5.1 reads files as Windows-1252. Any character > 127 (em dash, smart quotes, etc.) causes a parse error before the first line executes. Always write via terminal with `Out-File -Encoding ASCII` or `[System.IO.File]::WriteAllText(..., [Text.Encoding]::ASCII)`. |
| **`-DeleteExpiredTaskAfter`** | `New-ScheduledTaskSettingsSet -DeleteExpiredTaskAfter` generates invalid XML (`<EndBoundary/>` with no content), causing `Register-ScheduledTask` to fail with error 47. Omit this parameter. |
| **`Win32_LogonSession` for domain accounts** | Returns `\` (empty) for all domain-authenticated sessions. 80+ queries, 28 seconds, no usable data. Use `explorer.exe GetOwner` instead. |
| **SYSTEM `Stop-Process -Force` cross-session** | On Windows 11, SYSTEM cannot forcibly kill user-session processes even with `-Force`. Use `taskkill /F /IM pythonw.exe` run inside a task that executes in the user's own session. |
| **Inline `-Command "^..."` in batch files** | PowerShell launched via `cmd.exe /c powershell.exe -Command "..."` inside a SYSTEM non-interactive context hangs indefinitely. Use `schtasks /create` (native) instead, with a brief separate PS call only for time math. |

---

## Host Management

### Unlock Idle NIMBY Hosts

When students walk away, CueNimby leaves hosts in `NIMBY_LOCKED` state. Several options to clear them:

**Automatic** — The Hosts page auto-unlocks idle NIMBY hosts every 5 minutes (only hosts that are UP + NIMBY_LOCKED + all cores idle). Open `/hosts` and leave the tab open.

**Per-room** — On the Hosts page, each room section header shows an amber *"Unlock room"* button when any host in that room is locked. Click it to bulk-unlock all locked hosts in that room.

**Manual API call** — Unlock all eligible NIMBY hosts server-side in one shot:
```bash
curl -s -X POST http://YOUR_SERVER_IP:3000/api/admin/hosts/auto-unlock \
  -H "Cookie: session=<your-admin-session-cookie>"
```

Preview which hosts would be unlocked (without acting):
```bash
curl -s http://YOUR_SERVER_IP:3000/api/admin/hosts/auto-unlock \
  -H "Cookie: session=<your-admin-session-cookie>"
```

Response:
```json
{ "unlocked": [{"id": "...", "name": "10.40.14.x"}], "count": 3, "errors": [] }
```

> **Only NIMBY_LOCKED** hosts are auto-unlocked. Admin-set `LOCKED` hosts require the per-room button or individual toggle.

### Filter and Remove Dead Hosts

Hosts that are permanently gone (decommissioned machines, WiFi dropouts that never reconnected) show as `DOWN` and accumulate over time.

1. On the Hosts page, click the **Down** filter chip to isolate dead machines.
2. Review each — confirm the machine is truly gone (ping it, check if it shows a last-seen date months ago).
3. Click the trash icon → confirm deletion.

Active hosts re-register automatically with Cuebot when RQD pings in, so it's safe to delete anything that's been down for weeks.

Typical permanently dead hosts (as of Apr 2026):

| IP | Notes |
|----|-------|
| `10.40.14.180` | DOWN since Dec 10, 2025 — decommissioned |
| `10.40.14.39` | DOWN since Dec 12, 2025 — decommissioned |
| `172.18.218.228` | Docker bridge subnet IP — registered accidentally from a container, not a real host |

### Diagnose a Single DOWN Host

If a host went DOWN recently (e.g., after a deploy):
```bash
# Ping it
ping 10.40.14.238

# Check if RQD Windows service is running (from the server — adjust path if needed)
# The host needs to be reachable and have WMI enabled
```

A host that went DOWN on the same day as an RQD deploy likely failed to restart. Walk to the machine and check Services → `OpenCueRQD`.

---

## Environment Variables

### Production (docker-compose.yml)
```
CUEWEB_MODE=online
CUEWEB_API_BASE=http://127.0.0.1:8448
REST_GATEWAY_URL=http://127.0.0.1:8448
JWT_SECRET=${JWT_SECRET}
SESSION_SECRET=${SESSION_SECRET}
DATABASE_PATH=/app/data/cuesubmit.db
RENDER_REPO_PATH=/mnt/RenderOutputRepo
RENDER_SOURCE_PATH=/mnt/RenderSourceRepository
ADMIN_INITIAL_PASSWORD=${ADMIN_INITIAL_PASSWORD}
```

### Local Dev (.env.local — gitignored)
```
CUEWEB_MODE=online
CUEWEB_API_BASE=http://YOUR_SERVER_IP:8448
REST_GATEWAY_URL=http://YOUR_SERVER_IP:8448
JWT_SECRET=${JWT_SECRET}
SESSION_SECRET=${SESSION_SECRET}
ADMIN_INITIAL_PASSWORD=${ADMIN_INITIAL_PASSWORD}
```

Local dev doesn't set `RENDER_REPO_PATH` — defaults to `\\YOUR_SERVER_IP\RenderOutputRepo` (Windows UNC).

---

## PostgreSQL

Connect:
```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP
PGPASSWORD=$OPENCUE_DB_PASSWORD psql -U cuebot -h 127.0.0.1 -d cuebot_local
```

### Key Tables

| Table | FK Dependencies (must delete first) |
|-------|-------------------------------------|
| `show` | ← `subscription`, `folder` |
| `folder` | ← `job` |
| `job` | ← `frame`, `layer`, `job_history` |
| `host` | (no FK deps) |

---

## Show & Subscription Management

When a show is created via the web UI (`POST /api/shows`), it automatically:
1. Subscribes to `local.general` allocation with burst = 2000 cores
2. Sets `defaultMaxCores` to 2000 cores
3. Exception: shows starting with `sndbx` subscribe to `local.ad405` instead

### Check Show Subscriptions

```bash
# Via gateway (inside Docker)
docker exec cuesubmit-web node -e "
  // ... (generate JWT as shown in Gateway API section)
  // Then:
  const shows = await gw('show.ShowInterface', 'GetShows', {});
  for (const show of shows.shows.shows) {
    const subs = await gw('show.ShowInterface', 'GetSubscriptions', {show: {id: show.id}});
    console.log(show.name, '→', JSON.stringify(subs));
  }
"
```

### Fix a Job's maxCores (Already Running)

If a job was submitted before the `<maxcores>` fix:

```bash
# Set maxCores to 2000 for a specific job
curl -s -X POST http://127.0.0.1:8448/job.JobInterface/SetMaxCores \
  -H "Content-Type: application/json" -H "Authorization: Bearer <JWT>" \
  -d '{"job":{"id":"<JOB_UUID>"},"val":2000}'
```

### Migrate Existing Shows (One-Time)

If shows existed before the subscription fix, hit the migration endpoint:

```bash
curl -s http://localhost:3000/api/migrate-subscriptions \
  -H "Cookie: session=<admin_session_cookie>"
```

This sets `defaultMaxCores=2000` for all shows, ensures each has a subscription to `local.general` (or `local.ad405` for sndbx), and removes stale per-room subscriptions.

### Delete a Show

```sql
-- Find the show
SELECT pk_show, str_name FROM show;

-- Find jobs under it
SELECT pk_job, str_name, str_state FROM job
WHERE pk_folder IN (SELECT pk_folder FROM folder WHERE pk_show = '<SHOW_PK>');

-- Delete in order: frames → layers → job_history → jobs → subscriptions → show
BEGIN;
DELETE FROM frame WHERE pk_job IN (SELECT pk_job FROM job WHERE pk_folder IN (SELECT pk_folder FROM folder WHERE pk_show = '<SHOW_PK>'));
DELETE FROM layer WHERE pk_job IN (SELECT pk_job FROM job WHERE pk_folder IN (SELECT pk_folder FROM folder WHERE pk_show = '<SHOW_PK>'));
DELETE FROM job_history WHERE pk_job IN (SELECT pk_job FROM job WHERE pk_folder IN (SELECT pk_folder FROM folder WHERE pk_show = '<SHOW_PK>'));
DELETE FROM job WHERE pk_folder IN (SELECT pk_folder FROM folder WHERE pk_show = '<SHOW_PK>');
DELETE FROM subscription WHERE pk_show = '<SHOW_PK>';
DELETE FROM folder WHERE pk_show = '<SHOW_PK>';
DELETE FROM show WHERE pk_show = '<SHOW_PK>';
COMMIT;
```

### Delete a Host (via DB)

```sql
DELETE FROM host WHERE pk_host = '<HOST_UUID>';
```

Or use the UI trash icon (calls `host.HostInterface/Delete` on the gateway).

---

## Gateway API (curl)

Generate JWT inside the container:
```bash
docker exec cuesubmit-web node -e "
  const crypto=require('crypto');
  const h=Buffer.from(JSON.stringify({alg:'HS256',typ:'JWT'})).toString('base64url');
  const p=Buffer.from(JSON.stringify({sub:'admin',iat:Math.floor(Date.now()/1000),exp:Math.floor(Date.now()/1000)+3600})).toString('base64url');
  const sig=crypto.createHmac('sha256','${JWT_SECRET}').update(h+'.'+p).digest('base64url');
  console.log(h+'.'+p+'.'+sig);
"
```

List shows:
```bash
curl -s -X POST http://127.0.0.1:8448/show.ShowInterface/GetShows \
  -H "Content-Type: application/json" -H "Authorization: Bearer <JWT>" -d '{}'
```

List hosts:
```bash
curl -s -X POST http://127.0.0.1:8448/host.HostInterface/GetHosts \
  -H "Content-Type: application/json" -H "Authorization: Bearer <JWT>" -d '{"r":{}}'
```

Delete host:
```bash
curl -s -X POST http://127.0.0.1:8448/host.HostInterface/Delete \
  -H "Content-Type: application/json" -H "Authorization: Bearer <JWT>" \
  -d '{"host":{"id":"<HOST_UUID>"}}'
```

---

## Log Path Conversion

OpenCue stores log paths as `//YOUR_SERVER_IP/RenderOutputRepo/OpenCue/Logs/...`

The logs API route (`src/app/api/jobs/[id]/logs/route.ts`) converts them:

| Environment | Source prefix | Replaced with |
|-------------|--------------|---------------|
| Docker | `//YOUR_SERVER_IP/RenderOutputRepo` | `/mnt/RenderOutputRepo` |
| Docker | `/angd_server_pool/renderRepo` | `/mnt/RenderOutputRepo` |
| Windows dev | `//YOUR_SERVER_IP/RenderOutputRepo` | `\\YOUR_SERVER_IP\RenderOutputRepo` |

Log files are named: `<jobname>.<NNNN>-<layername>.rqlog` (e.g. `jobname.0030-arnold.rqlog`)

To check if logs are accessible from inside Docker:
```bash
docker exec cuesubmit-web ls /mnt/RenderOutputRepo/OpenCue/Logs/
```

---

## Frame Preview

The job detail drawer includes a right-side preview panel (480px) that shows rendered frame images.

### How It Works

1. When a job is opened, `/api/jobs/[id]/layers` fetches the layer data
2. The layer command is parsed for `-rd "outputDir"` to find the render output directory
3. When a frame is selected, `/api/files/frame-preview?dir=<outputDir>&frame=<number>` is called
4. The API resolves the path (Linux mount in Docker, UNC on Windows), scans for matching frame images
5. Frame number matching: tries 3/4/5-digit padding (e.g., `001`, `0001`, `00001`) with `.N.` or `_N.` patterns
6. Also scans immediate subdirectories (Arnold often outputs to an `images/` subfolder)
7. Returns the image directly as a binary response (blob URL in the browser)

### Supported Formats

Browser-viewable: PNG, JPG, JPEG, GIF, WebP, BMP
Detected but not viewable: EXR, TIFF, HDR, DPX (shows a message instead)

### Troubleshooting

```bash
# Check if render output is accessible in Docker
docker exec cuesubmit-web ls /mnt/RenderOutputRepo/

# Check if render source is accessible
docker exec cuesubmit-web ls /mnt/RenderSourceRepository/

# Test frame preview API (get a JWT first, see Gateway API section)
curl -s "http://127.0.0.1:3000/api/files/frame-preview?dir=//YOUR_SERVER_IP/RenderOutputRepo/path/to/output&frame=1" \
  -H "Cookie: session=<session_cookie>"
```

---

## Production Tracking (Nightlight Guardians)

The `/production` page provides shot tracking with inline editing, pipeline status bars, completion visualizations (gauge + Sankey chart), and a Color Script view.

### Architecture

- **SQLite tables** — `prod_acts`, `prod_shots`, `prod_shot_statuses`, `prod_status_log` — auto-created on first API access via `initializeProductionTables()` in `src/lib/db/production.ts`. No manual migration needed.
- **Pipeline departments** — lookdev → blocking → spline → polish → lighting → rendering → comp (7 stages).
- **Thumbnails** — auto-synced from the render repo folder at `\\YOUR_SERVER_IP\RenderOutputRepo\Thesis_25-26\NLG\Editorial\Thumbnail`. Thumbnail files follow the naming pattern `act<N>_shot<N>.png/jpg`. Thumbnails are served via `repo:` prefix paths that resolve to `/mnt/RenderOutputRepo/Thesis_25-26/NLG/Editorial/Thumbnail/` inside Docker.
- **Permissions** — Any authenticated user (admin, manager, student) can change department statuses and manage acts/shots. The `manage_productions` permission is granted to all roles.

### View Modes

The production page has three view tabs:

| Tab | Description |
|-----|-------------|
| **Table** | Traditional table layout with thumbnail preview, shot code, frames, pipeline bar, and completion percentage |
| **Grid** | Card grid with thumbnails, pipeline bars, and inline editing |
| **Color Script** | Compact thumbnail-only view — acts displayed as columns, shots arranged in a configurable grid (user-controlled column count via +/− buttons). Designed for editorial review. |

### Lightbox

Clicking any thumbnail (in any view mode) opens a full-screen lightbox with:
- **Keyboard navigation** — Left/Right arrows to move between shots, Escape to close
- **Scroll to zoom** — mouse wheel zooms up to 8×, percentage shown in top-left
- **Drag to pan** — click and drag when zoomed in
- **Prev/Next buttons** — on-screen chevron buttons for mouse navigation

### Thumbnail Sync from Render Repo

Thumbnails are automatically created from files in the render repo. No manual upload is needed.

**Sync button** — appears in the production page header (and in the empty state). Calls `POST /api/production/sync-thumbnails`.

**What sync does:**
1. Scans `/mnt/RenderOutputRepo/Thesis_25-26/NLG/Editorial/Thumbnail` for image files
2. Parses filenames using regex: `act<N>[_]shot[_]?<N>.png/jpg` (handles inconsistent naming like `Act1`, `shot_21`, etc.)
3. Creates acts and shots that don't yet exist (normalizes to `act01`, `shot01` format)
4. Links thumbnails using `repo:` prefix paths
5. **Deletes** acts and shots that no longer have matching thumbnail files (cleanup)

```bash
# Trigger sync from CLI (inside Docker)
docker exec cuesubmit-web node -e "
  fetch('http://localhost:3000/api/production/sync-thumbnails', { method: 'POST' })
    .then(r => r.json()).then(d => console.log(JSON.stringify(d, null, 2)));
"

# Check what's in the thumbnail source folder
docker exec cuesubmit-web ls /mnt/RenderOutputRepo/Thesis_25-26/NLG/Editorial/Thumbnail/
```

### SQLite Tables

| Table | Purpose |
|-------|---------|
| `prod_acts` | Acts (act01, act02, act03) with sort order |
| `prod_shots` | Shots per act (code, frames, thumbnail, priority, notes) |
| `prod_shot_statuses` | Per-department status for each shot (7 depts × N shots) |
| `prod_status_log` | Audit trail of every status change (who, when, from/to) |

### Seed Data (First Deploy Only)

Tables auto-create empty. With thumbnail sync, acts and shots are auto-created from the thumbnail folder — no manual seeding is typically needed. Just click "Sync Thumbnails" in the UI.

To populate with test data manually (3 acts, 19 shots, 133 dept statuses):

**Option A — Local (before Docker build):**
```bash
node scripts/migrate-production.js
node scripts/seed-production.js
```
Then the data is in `data/cuesubmit.db` — copy it into the Docker volume.

**Option B — Inside Docker (after deploy):**
```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP "cd /home/perforce/cuesubmit-web && \
  docker cp scripts/migrate-production.js cuesubmit-web:/app/ && \
  docker cp scripts/seed-production.js cuesubmit-web:/app/ && \
  docker exec cuesubmit-web node /app/migrate-production.js && \
  docker exec cuesubmit-web node /app/seed-production.js"
```

The seed script is idempotent — it skips if acts already exist.

### API Routes

| Route | Method | Auth | Description |
|-------|--------|------|-------------|
| `/api/production/acts` | GET | any | List all acts |
| `/api/production/acts` | POST | manage | Create act |
| `/api/production/acts/[id]` | GET/PUT/DELETE | manage | Act CRUD |
| `/api/production/shots` | GET | any | List shots (with dept statuses) |
| `/api/production/shots` | POST | manage | Create shot |
| `/api/production/shots/[id]` | GET/PUT/DELETE | manage | Shot CRUD |
| `/api/production/shots/[id]/status` | PUT | any | Update dept status |
| `/api/production/bulk-status` | PUT | any | Bulk status update |
| `/api/production/sync-thumbnails` | POST | manage | Sync acts/shots/thumbnails from render repo folder |
| `/api/production/thumbnails/[...path]` | GET | any | Serve thumbnail image (supports `repo:` prefix for render repo paths) |

### Inline Editing (Production Page)

- **Click shot code** → inline text edit (prefix shows act code, only shot code is editable)
- **Click frame numbers** → inline number edit
- **Click pipeline segment** → dropdown to change department status
- All edits are optimistic (UI updates immediately, rolls back on error)

### Act/Shot Management

- **Add Act** — one-click button in the header creates the next sequential act (e.g., act04)
- **Delete Act** — trash icon on act header (confirms with shot count)
- **Add Shot** — button at the bottom of each act creates the next sequential shot
- **Delete Shot** — trash icon on each shot row/card

### Query Production Data

```bash
# Inside Docker
docker exec cuesubmit-web node -e "
  const db=require('better-sqlite3')('/app/data/cuesubmit.db');
  const acts=db.prepare('SELECT * FROM prod_acts ORDER BY sort_order').all();
  console.table(acts);
  const shots=db.prepare('SELECT COUNT(*) as cnt FROM prod_shots').get();
  console.log('Total shots:', shots.cnt);
  const statuses=db.prepare('SELECT status, COUNT(*) as cnt FROM prod_shot_statuses GROUP BY status ORDER BY cnt DESC').all();
  console.table(statuses);
"

# Locally
node -e "const db=require('better-sqlite3')('./data/cuesubmit.db'); console.table(db.prepare('SELECT * FROM prod_acts ORDER BY sort_order').all());"
```

### Reset Production Data

```bash
# Inside Docker — wipe all production tracking data
docker exec cuesubmit-web node -e "
  const db=require('better-sqlite3')('/app/data/cuesubmit.db');
  db.exec('DELETE FROM prod_status_log');
  db.exec('DELETE FROM prod_shot_statuses');
  db.exec('DELETE FROM prod_shots');
  db.exec('DELETE FROM prod_acts');
  console.log('Production data cleared');
"
# Then re-seed if needed
```

### Thumbnails

Thumbnails are auto-synced from the render repo, not manually uploaded. They are served via the `repo:` prefix path system.

```bash
# Check thumbnail source folder (render repo mount)
docker exec cuesubmit-web ls /mnt/RenderOutputRepo/Thesis_25-26/NLG/Editorial/Thumbnail/

# Check legacy thumbnails directory (from before auto-sync)
docker exec cuesubmit-web ls -la /app/data/thumbnails/ 2>/dev/null || echo "No legacy thumbnails"

# Thumbnails from the render repo are served read-only via the Docker volume mount
# They persist as long as the source files exist on the render repo share
```

---

## SQLite (Host Metadata / Users)

Sync from production to local dev:
```bash
# Stop dev server first (or DB will be locked)
npm run sync-db
```

Query locally:
```bash
node -e "const db=require('better-sqlite3')('./data/cuesubmit.db'); console.log(db.prepare('SELECT * FROM host_metadata').all());"
```

---

## Gotchas

1. **`.gitignore` has `/logs/`** — Only matches root-level `logs/` dir. If you ever create an API route with `logs` in the path, verify it's tracked: `git ls-files <path>` and `git check-ignore -v <path>`.

2. **`npm run sync-db` fails with EBUSY** — Stop the dev server first. The SQLite file is locked while Next.js is running.

3. **Active hosts re-register** — Deleting a host from OpenCue only works for decommissioned machines. If RQD is still running, the host will reappear.

4. **Gateway returns HTML on 404** — If an API route file isn't deployed, Next.js returns an HTML 404 page. The frontend can't parse it as JSON, giving `Unexpected token '<'`. Fix: make sure the route file is committed (`git ls-files`) and rebuild.

5. **FK constraint errors on show delete** — Must delete in order: frames → layers → job_history → jobs → subscriptions → folders → show. See the SQL above.

6. **Local dev points to production gateway** — `.env.local` uses `YOUR_SERVER_IP:8448`. You're hitting the real OpenCue. Be careful with destructive operations.

7. **Docker volumes are read-only** — Both render repo mounts are `:ro`. Logs and rendered images can only be read, not written/deleted from the web container.

8. **Cuebot kill requires a `reason` field** — `JobKillRequest` has `username`, `pid`, `host_kill`, and `reason` fields. If `reason` is empty, cuebot silently ignores the kill (logs "Invalid Job Kill Request" but returns 200). Always send a non-empty `reason`. Same applies to `KillFrames`. See `JobManagerSupport.shutdownJob()` in cuebot source.

9. **Frame preview requires `-rd` in render command** — The preview panel parses the layer command for `-rd "path"` to find the output directory. If a job was submitted without `-rd`, the preview will show "No output directory found in layer command." Standard Arnold submit always includes it.

10. **EXR/TIFF renders won't preview** — The frame preview only supports browser-viewable formats (PNG, JPG, GIF, WebP, BMP). EXR/TIFF frames show a message instead. Arnold default output is EXR; set `-of png` or `-of jpg` in the submit form's Output Format field for browser-previewable output.

11. **Shows MUST be created through the API, not SQL** — Cuebot caches shows in memory. Direct SQL `INSERT INTO show` creates a row the database can see but cuebot (and therefore the gateway, the web UI, and all gRPC clients) cannot. Even restarting cuebot won't reliably pick up a show that was inserted without the full gRPC initialization flow (default folder, default filters, etc.). Always use `show.ShowInterface/CreateShow` via the REST gateway (see below). DB-level settings (subscriptions, service overrides, folder priorities, semester metadata) are fine to apply via SQL *after* the show exists in cuebot.

12. **"Job is already pending" on resubmit** — OpenCue rejects duplicate job names. If a user gets `Gateway error: 500` with message `Failed to add job to launch queue: The job <name> is already pending`, it means a job with the same name is still in the queue (running, waiting, or dead but not finished). The user must kill/eat the existing job first, or change parameters that affect the job name (scene file, shot code) to produce a unique name.

13. **Scene file path must include extension** — The submit form allows manual entry of scene file paths. If the user omits the `.ma`/`.mb` extension, Maya will fail with `File not found` and RQD reports exit code **211** (Maya exit 209). The file browser dialog always includes extensions; this only happens with manual/pasted paths.

14. **Arnold resolution override needs `-ard`** — When overriding resolution with `-x`/`-y`, Arnold uses the scene file's original device aspect ratio, causing skewed renders. The submit form now automatically appends `-ard <width/height>` when Arnold is the renderer and resolution override is enabled.

15. **Exit code 211 / Signal 83** — This is RQD's wrapper exit code when Maya crashes or can't load. Check the `.rqlog` file for the actual Maya error. Common causes: missing scene file (no extension), missing textures, license server down. Logs are at `/angd_server_pool/renderRepo/OpenCue/Logs/<show>/<shot>/logs/<jobdir>/`.

---

## Create a New Show (End-to-End)

Shows must be created through the REST gateway (which proxies to cuebot gRPC). Direct database inserts will not work — see Gotcha #11.

### Step 1 — Generate a JWT

```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP 'docker exec cuesubmit-web node -e "
  const crypto=require(\"crypto\");
  const h=Buffer.from(JSON.stringify({alg:\"HS256\",typ:\"JWT\"})).toString(\"base64url\");
  const p=Buffer.from(JSON.stringify({sub:\"admin\",iat:Math.floor(Date.now()/1000),exp:Math.floor(Date.now()/1000)+3600})).toString(\"base64url\");
  const sig=crypto.createHmac(\"sha256\",\"${JWT_SECRET}\").update(h+\".\"+p).digest(\"base64url\");
  console.log(h+\".\"+p+\".\"+sig);
"'
```

### Step 2 — Create the Show via API

```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP "curl -s -X POST http://127.0.0.1:8448/show.ShowInterface/CreateShow \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer <JWT>' \
  -d '{\"name\":\"<SHOW_NAME>\"}'"
```

The response includes the new show's UUID (`id` field). Save it — you'll need it for the SQL steps.

### Step 3 — Verify cuebot sees it

```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP "curl -s -X POST http://127.0.0.1:8448/show.ShowInterface/GetActiveShows \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer <JWT>' \
  -d '{}' | python3 -c \"import sys,json; data=json.load(sys.stdin); [print(s['name']) for s in data['shows']['shows']]\""
```

### Step 4 — Apply DB-level settings

After the show exists in cuebot, apply subscriptions, service overrides, folder priorities, and semester metadata via SQL. Example (adjust values as needed):

```sql
BEGIN;

-- Set show-level core defaults
UPDATE show SET int_default_min_cores = 800, int_default_max_cores = 200000
WHERE str_name = '<SHOW_NAME>';

-- Create a subscription (links show to an allocation with core limits)
INSERT INTO subscription (pk_subscription, pk_show, pk_alloc, int_size, int_burst)
SELECT gen_random_uuid(),
       (SELECT pk_show FROM show WHERE str_name = '<SHOW_NAME>'),
       pk_alloc, 200000, 200000
FROM alloc WHERE str_name = '<ALLOC_NAME>';

-- Show-level service override (optional — controls per-frame core/memory usage)
INSERT INTO show_service (pk_show_service, pk_show, str_name,
       b_threadable, int_cores_min, int_cores_max,
       int_mem_min, int_gpu_min, int_gpu_mem_min, str_tags, int_timeout, int_timeout_llu)
SELECT gen_random_uuid(),
       (SELECT pk_show FROM show WHERE str_name = '<SHOW_NAME>'),
       'maya', true, 800, 800, 8388608, 0, 0, '', 180, 0;

-- Set folder priority (dispatch order)
UPDATE folder SET int_priority = 10
WHERE pk_show = (SELECT pk_show FROM show WHERE str_name = '<SHOW_NAME>')
  AND str_name = '<SHOW_NAME>';

-- Set semester metadata (so the web UI groups it properly)
INSERT INTO show_metadata (pk_show, str_semester)
VALUES ((SELECT pk_show FROM show WHERE str_name = '<SHOW_NAME>'), '<SEMESTER>');

COMMIT;
```

---

## Manage Allocations & Subscriptions

### List allocations and host counts

```sql
SELECT a.str_name AS alloc, COUNT(h.pk_host) AS hosts,
       SUM(h.int_cores) AS total_cores
FROM alloc a
LEFT JOIN host h ON h.pk_alloc = a.pk_alloc
GROUP BY a.str_name ORDER BY a.str_name;
```

### Move hosts to a different allocation

```sql
UPDATE host SET pk_alloc = (SELECT pk_alloc FROM alloc WHERE str_name = '<TARGET_ALLOC>')
WHERE str_name IN ('host1', 'host2', 'host3');
```

### Create an allocation

```sql
INSERT INTO alloc (pk_alloc, pk_facility, str_name, str_tag, b_billable, b_default)
VALUES (gen_random_uuid(),
        (SELECT pk_facility FROM facility WHERE str_name = 'local'),
        '<NAME>', '<TAG>', false, false);
```

### Create a subscription (link a show to an allocation)

```sql
INSERT INTO subscription (pk_subscription, pk_show, pk_alloc, int_size, int_burst)
VALUES (gen_random_uuid(),
        (SELECT pk_show FROM show WHERE str_name = '<SHOW_NAME>'),
        (SELECT pk_alloc FROM alloc WHERE str_name = '<ALLOC_NAME>'),
        200000, 200000);
```

### View subscriptions

```sql
SELECT s.str_name AS show, a.str_name AS alloc,
       sub.int_size, sub.int_burst, sub.int_cores AS running_cores
FROM subscription sub
JOIN show s ON s.pk_show = sub.pk_show
JOIN alloc a ON a.pk_alloc = sub.pk_alloc
ORDER BY s.str_name;
```

---

## Service Configuration

### View global services

```sql
SELECT str_name, b_threadable, int_cores_min, int_cores_max,
       int_mem_min / 1024 AS mem_min_mb, int_timeout, str_tags
FROM service ORDER BY str_name;
```

### Update a global service

```sql
UPDATE service SET int_cores_max = 2800, int_mem_min = 16777216, int_timeout = 180
WHERE str_name = 'maya';
```

### View per-show service overrides

```sql
SELECT s.str_name AS show, ss.str_name AS service,
       ss.int_cores_min, ss.int_cores_max,
       ss.int_mem_min / 1024 AS mem_min_mb, ss.int_timeout
FROM show_service ss
JOIN show s ON s.pk_show = ss.pk_show
ORDER BY s.str_name;
```

---

## Show Dispatch Priorities

Folder priority controls which show gets frames dispatched first. Higher = more priority.

```sql
-- View current priorities
SELECT s.str_name AS show, f.str_name AS folder, f.int_priority
FROM folder f JOIN show s ON s.pk_show = f.pk_show
WHERE f.str_name = s.str_name
ORDER BY f.int_priority DESC;

-- Set priority
UPDATE folder SET int_priority = 100
WHERE pk_show = (SELECT pk_show FROM show WHERE str_name = '<SHOW_NAME>')
  AND str_name = '<SHOW_NAME>';
```

---

## Host Tag Cleanup

Remove duplicate tags (e.g., lowercase variants that duplicate uppercase group tags):

```sql
-- Find duplicate-style tags
SELECT DISTINCT unnest(string_to_array(str_tags, ' | ')) AS tag
FROM host ORDER BY tag;

-- Remove a tag from all hosts
UPDATE host SET str_tags = trim(both ' | ' FROM
  regexp_replace(str_tags, '(^| \| )badtag( \| |$)', '\1', 'g'))
WHERE str_tags LIKE '%badtag%';
```

---

## Restart Services

### Cuebot (bare process, not Docker)

```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP

# Find PID
ps aux | grep cuebot | grep -v grep

# Restart (adjust jar path if version changes)
kill <PID>
nohup java -jar /opt/opencue/cuebot-1.13.8-all.jar \
  --datasource.cue-data-source.jdbc-url=jdbc:postgresql://127.0.0.1:5432/cuebot_local \
  --datasource.cue-data-source.username=cuebot \
  --datasource.cue-data-source.password=$OPENCUE_DB_PASSWORD \
  > /opt/opencue/logs/cuebot.log 2>&1 &
```

### REST Gateway (Docker)

```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP "docker restart opencue-rest-gateway"
```

### CueSubmit Web (Docker)

```bash
ssh YOUR_SSH_USER@YOUR_SERVER_IP "docker restart cuesubmit-web"
```

---

## Farm-Wide RQD/CueNimby Deployment

The render farm is updated remotely by submitting OpenCue jobs that run `DEPLOY-AS-ADMIN.bat` on each host. No WinRM, no manual admin login needed.

### How it works

```
opencue-deploy.js   →   LaunchSpec (OpenCue job)
                               ↓
                    Cuebot dispatches frame to host
                               ↓
                    RQD runs: DEPLOY-AS-ADMIN.bat <share>
                               ↓
                    schtasks /create → OC_Deploy task (runs as csadminXXX, elevated)
                    schtasks /run   → fires immediately
                               ↓
                    UPDATE.bat copies sources + configs
                    Schedules OpenCueRQDRestart task (+2 min)
                               ↓
                    RQD restarts with new code, CueNimby picks up new config
```

### Files on the UNC share

All files are published from this repo via `scripts/publish-to-share.ps1`:

| Path on share | Purpose |
|---|---|
| `DEPLOY-AS-ADMIN.bat` | Entry point called by RQD; creates elevated schtask |
| `UPDATE.bat` | Does the actual copy + restart scheduling |
| `source\rqd\rqnimby.py` | CueNimby integration shim for RQD |
| `source\rqd\rqconstants.py` | RQD constants |
| `source\cuenimby\*.py` | CueNimby source files |
| `source\config\cuenimby.json` | CueNimby config (`idle_threshold`, cuebot host, etc.) |
| `source\config\rqd.conf` | RQD config |
| `source\config\StartCueNimby.vbs` | Startup launcher for CueNimby |

### Admin account pattern

Each room has a local admin account used for elevated installs:

| Hostname pattern | Admin username | Password |
|---|---|---|
| `AD400-*` | `AD400-BYWXK44\csadmin400` | `Adam12-angd` |
| `AD404-*` | `AD404-XXXXXX\csadmin404` | `Adam12-angd` |
| `AD407-*` | `AD407-XXXXXX\csadmin407` | `Adam12-angd` |
| `AD415-*` | `AD415-XXXXXX\csadmin415` | `Adam12-angd` |

`DEPLOY-AS-ADMIN.bat` derives the room number from the hostname automatically:
```bat
for /f "tokens=*" %%h in ('hostname') do set "HOST=%%h"
set "ROOM=!HOST:~2,3!"    :: e.g. AD400-BYWXK44 → 400
set "ADMIN_FULL=!HOST!\csadmin!ROOM!"
```

> **Note:** `%COMPUTERNAME%` is NOT passed through by the RQD subprocess — must use `hostname` command.

### Monitoring deployments

Jobs appear in OpenCue under **show: `maintenance`**, **shot: `rqd-update`**.

- **Green frame** = host updated successfully, RQD restart scheduled
- **Red/dead frame** = something failed — check the `.rqlog` file at:
  `\\10.50.35.83\RenderOutputRepo\OpenCue\Logs\maintenance\rqd-update\logs\<job>\`
- **Pending frame** = host is LOCKED (CueNimby with user activity) — will dispatch when idle

The DEPLOY-AS-ADMIN.bat log inside the frame log (`[DEPLOY] ...` lines) shows exactly where it failed. The UPDATE.bat log is written to `C:\OpenCue\logs\update.log` on the host itself.

### Running a deployment

**Prerequisites:** publish updated files to the share first:
```powershell
.\scripts\publish-to-share.ps1
```

**Test on one host:**
```powershell
$env:JWT_SECRET = "<secret>"
$env:REST_GATEWAY_URL = "http://10.50.35.83:8448"
$env:TARGET_HOST = "10.40.14.116"   # AD400-03, comma-separate for multiple
$env:DRY_RUN = "0"
node scripts/opencue-deploy.js
```

**Test on a small group:**
```powershell
$env:TARGET_HOST = "10.40.14.106,10.40.14.108"   # AD404-05, AD404-07
node scripts/opencue-deploy.js
```

**Farm-wide rollout** (remove TARGET_HOST):
```powershell
Remove-Item Env:TARGET_HOST -ErrorAction SilentlyContinue
node scripts/opencue-deploy.js
```

The script auto-resolves each IP to its OpenCue host tag (e.g. `AD400-03`) and submits one pinned job per host. Farm-wide mode submits one multi-frame job.

### Common failure modes

| Symptom | Cause | Fix |
|---|---|---|
| `[DEPLOY] Admin: \csadmin~2,3` | `%COMPUTERNAME%` empty in RQD env | Already fixed: use `hostname` cmd |
| `No mapping between account names` | `.\username` rejected by schtasks | Already fixed: use `COMPUTERNAME\username` |
| `multiple connections with different credentials` | `net use` in RQD process conflicts with log SMB session | Already fixed: moved `net use` inside schtasks task |
| Frame dispatches to wrong room | `<tags>` in job spec incorrect | Check tag in GetHosts response |
| Frame stuck PENDING | Host LOCKED by CueNimby | Wait for idle, or the frame will dispatch when machine is free |
| `IncorrectResultSizeDataAccessException` | No `<services><service>maya</service></services>` in job XML | Required by Cuebot — already in script |
| Frames all go to one machine | Farm-wide job has no `<tags>` but only 1 frame | Ensure frame count = eligible host count |
