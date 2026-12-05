# Custom functionality inventory

Each custom capability gets one disposition:

- **Retain**: keep as is or with minor fixes.
- **Harden**: keep, but fix security or reliability problems first.
- **Replace**: swap for an upstream or native capability.
- **Extract**: move out of this repository or out of upstream's internals into its own module or
  package.
- **Consolidate**: merge duplicates.
- **Deprecate / Remove**: retire.

"Effort" is a rough size: S = under a day, M = a few days, L = a week or more.

## Web application (`src/`)

| # | Capability | Location | Disposition | Why | Effort |
| --- | --- | --- | --- | --- | --- |
| W1 | Arnold job submission form, auto-versioned names | `submit/page.tsx`, `api/submit/route.ts`, `spec-builder.ts` | **Harden** | Core value. Needs server-side schema validation, numeric coercion, escaping of every field, and a decision on free-form commands (`06`). Build the XML from typed data, like upstream's serializer. Versioning is check-then-act and races. | M |
| W2 | Perforce sync button | `api/p4-sync/route.ts`, plus the listener outside git | **Harden + Extract** | Valuable, but unauthenticated, with a token in source. Move the listener into `ops/p4-sync/`, bind it to localhost, read secrets from the environment, require a manager role. | S |
| W3 | Active job monitor | `jobs/page.tsx`, `api/jobs` | **Retain** | Pause polling when the tab is hidden, prevent overlapping requests, add a gateway timeout. | S |
| W4 | Completed and archived jobs with real counts | `database.ts:getJobHistory`, `getArchivedFrames` | **Retain + Extract** | No upstream API exists. Isolate it as a read-only history adapter (one module, documented SQL, its own DB role with `SELECT` on four tables). Optimise the `frame_history` aggregate (filter by job IDs first). Handle the V51 lag and exit code 305. | M |
| W5 | Job detail drawer: frames, actions, logs | `job-detail-drawer.tsx`, `api/jobs/[id]/*` | **Harden** | Enforce job ownership for actions (the helper `canPerformJobAction` exists but is never called). Validate `layer` and `frame` parameters in the logs route. | S |
| W6 | Frame previews (PNG, JPG, EXR, TIFF, HDR, DPX through ffmpeg), archived output directory from log headers | `api/files/frame-preview`, `api/files/preview`, `api/jobs/[id]/output-dir` | **Harden + Consolidate** | A real differentiator. Merge the three copies of the path-mapping code into one `resolveAllowedPath()` with `path.resolve` and `realpath`. Add an ffmpeg timeout, a concurrency limit and cache pruning. | M |
| W7 | Scene and output file browsers | `api/files/browse`, `file-browser-dialog.tsx`, `inline-file-browser.tsx` | **Harden + Consolidate** | Same shared path helper as W6. | S |
| W8 | Host management grouped by room, display IDs from tags | `hosts/page.tsx`, `api/hosts`, `api/host-lookup`, `api/tags` | **Retain + Consolidate** | Five routes each call `GetHosts`. Add one short-TTL cached host service. | S |
| W9 | Unlock idle hosts, per-room unlock | `api/admin/hosts/auto-unlock` | **Fix, then Replace** | It currently releases CueNIMBY activity locks (plain `LOCKED`). Fix now: unlock only locks that CueNIMBY didn't set, or only on explicit force. After the Cuebot upgrade, use `UnlockHosts(source=...)` (#2641). Update the docs, which describe a 5-minute timer that doesn't exist. | S, then M |
| W10 | Client deploy and diagnose page | `admin/deploy/*`, `scripts/opencue-deploy.js` | **Retain + Harden** | The workflow is valuable. Restrict it to admins. Consolidate the duplicated XML builder with W1. Keep the payload outside the Perforce-synced tree. | M |
| W11 | Show management with semester grouping, auto-subscription and dispatch limits | `shows/page.tsx`, `api/shows/*`, `database.ts` | **Retain + Replace (writes)** | Move `show_metadata` (semester) into our own database. Replace `renameShow` and `forceDeleteShow` SQL with gateway calls, or with a documented maintenance script run while Cuebot is stopped. | M |
| W12 | Production tracking (acts, shots, statuses, colour-script view, thumbnail sync) | `production/*`, `db/production.ts` | **Retain + Harden** | Unique to us. Limit students to status updates. Whitelist PUT fields. Make the academic-year thumbnail path configurable instead of hard-coded. | S |
| W13 | Users, roles, sessions | `lib/auth/*`, `db/index.ts`, `api/auth/*` | **Harden**, later **Replace (authentication only)** | Re-validate the session against the DB, add login rate limiting, require HTTPS. Later, consider LDAP/AD login (OpenCueWeb #2096 is a reference) while keeping our role model. | M |
| W14 | Offline and mock mode | `config.ts`, `mock-data.ts`, `offline-shows.ts`, the allocations mock fallback | **Remove** | Fails open and hides outages. Not needed in production. | S |
| W15 | `host_metadata` table and `/api/host-metadata` | `db/index.ts:136-184`, routes | **Remove** | Display IDs come from tags now. No UI calls these routes. | S |
| W16 | `/api/migrate-subscriptions` | route | **Remove** | One-shot migration, already done. Destructive if re-run. | S |
| W17 | Resizable tables, theme, UIW branding | `components/ui/*` | **Retain** | | |

## Lab client and deployment (`opencue/uiw3d_*`, `scripts/`)

| # | Capability | Location | Disposition | Why | Effort |
| --- | --- | --- | --- | --- | --- |
| L1 | CueNIMBY activity lock and idle unlock | `opencue/cuenimby/cuenimby/activity.py`, `tray.py` | **Extract**, then **upstream** | Upstream has no equivalent. Package it as `uiw-cuenimby` (its own wheel, version and tests), or contribute it as an opt-in mode using `LockHosts(source="cuenimby", kill_running=True)` once Cuebot is at 1.39 or later. Upstream's tray rewrite (PySide6, #2061) conflicts with our `tray.py`, so port only `activity.py` and the config keys. | M |
| L2 | CueNIMBY IP-as-hostname fix | `monitor.py` | **Upstream** | A small, clear bug fix that upstream still has. | S |
| L3 | Kill frames on lock | `monitor.py` (`unbook(kill=True)`) | **Replace** | Upstream `kill_running` (#2641) doesn't spend retries, and #2169 exempts NIMBY kills. | S, after upgrade |
| L4 | Patching by overwriting `.py` files in site-packages | `UPDATE.bat:87,100`, Dockerfile deploy payload | **Replace** | Fragile and unversioned, and lost silently on any reinstall. Replace with `pip install --no-index --find-links <wheelhouse> uiw-cuenimby==X opencue-rqd==Y`. | M |
| L5 | Remote update through a maintenance frame, a scheduled task and a service restart | `REMOTE-UPDATE.bat`, `UPDATE.bat`, `POST-UPDATE.ps1` | **Retain + Harden** | Works, and was hard-won (see `docs/project-status.md`). Remove embedded credentials. Fix the midnight-crossing schedule and the `taskkill` of every `pythonw` process. Add checksums. Later evaluate upstream `RestartRqdWhenIdle` (Rust RQD only). | M |
| L6 | Lab installer (room tags, service, environment, firewall, licences) | `INSTALL.bat`, `RUN-INSTALL.bat` | **Retain + Harden** | Remove embedded credentials. Pin every dependency in a wheelhouse, including `opencue-proto`, which today comes unpinned from PyPI. Fail loudly instead of silently falling back to LocalSystem. Review the WinRM and `LocalAccountTokenFilterPolicy` changes with campus IT. | M |
| L7 | `DIAGNOSE.bat` | | **Retain** | Remove embedded credentials. | S |
| L8 | `rqd.conf`, `opencue.yaml`, `cuenimby.json` templates | `OpenCue_Deploy/utils/config/` | **Retain** (as institution config) | Move to `lab-client/config/` with placeholders. | S |
| L9 | Old configs and tools | `uiw3d_installers/config/`, `uiw3d_tools/` (and `Archive/`), `maya/opencue_submit.py`, `uiw3d_installers/nssm.exe` (duplicate), NSSM sources and win32 build, empty `uiw3d_machinelist/` | **Remove** | Superseded or unreferenced; several hold placeholder IPs. | S |
| L10 | Bundled binaries (Python installer 29 MB, wheels, NSSM) in git | `utils/` | **Replace** | Move them to GitHub Releases or the deploy share, with checksums recorded in git. | S |
| L11 | `rqnimby.py` in the deploy payload | Dockerfile:50 | **Remove** | RQD's NIMBY is disabled in the lab (no `OVERRIDE_NIMBY`), and the file is unchanged from the wheel. | S |
| L12 | Vendored upstream tree (1,572 files, 35 MB) | `opencue/` | **Remove** (after L1/L4) | Only 8 files are used. Consume upstream as pinned releases. Keep a `docs/upstream-version.md` noting the pinned version. | S |
| L13 | Admin scripts: DB sync, snapshots, migrations | `scripts/` | **Consolidate** | Keep `sync-db` (turn it into a real backup) and the snapshot tools. Archive the one-shot `migrate-*` and `seed-*` scripts. Read the JWT secret from the environment in every script. | S |
| L14 | Untracked working files holding secrets and farm data | repo root `tmp_*`, `scripts/check_hosts.js`, `render_farm_snapshot.xlsx` | **Remove locally** | Not committed, but one careless `git add .` would publish them, and the Docker build context includes them. | S |

## Server operations (outside git today)

| # | Item | Disposition |
| --- | --- | --- |
| O1 | `cuebot.service`, gateway `docker run` arguments, `p4Sync.service` and its listener, server `.env` layout, Samba share definitions | **Add to `ops/`**, sanitised, with secrets supplied by the environment |
| O2 | `show_metadata` table, hand-made in Cuebot's DB | **Move** to our app DB (W11) |
| O3 | Backups | **Add**: nightly `pg_dump` of `cuebot_local`, a SQLite backup of the app volume, retention, a restore drill |

## Keep, change or drop, at a glance

- **Product (keep):** W1, W2, W3, W4, W6, W8, W10, W11, W12, L1, L5, L6, L7.
- **Change how it's done:** W9 (bug, then #2641), L3 (upstream `kill_running`), L4 (packaging),
  L10 (binaries out of git), L12 (vendored tree out).
- **Drop:** W14, W15, W16, L9, L11, plus the untracked secrets files (L14).
