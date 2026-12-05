# Feature comparison matrix

Compares **CueSubmit Web plus our lab tooling** (this repository, `master` at `1b0a926`) with
**current upstream OpenCue**: the latest release `v1.37.0` (2026-10-20) and `master` `aaf8908f`
(2026-12-04, unreleased).

**Evidence key.** V = verified by reading code (ours or upstream). R = taken from upstream release
notes and PR descriptions, with key items re-checked. H = hypothesis.

**Classification key.** Equal = equivalent in both. Ours = unique to ours. Upstream = unique to
upstream. Different = present in both, implemented differently. Ours+ / Upstream+ = present in both,
one side clearly better. Partial = partially implemented. Obsolete = obsolete or redundant.
Unverified = unable to verify.

The fair comparison for our web app is upstream **OpenCueWeb** (`cueweb/`), a Next.js 16 app that
reached "CueGUI + CueCommander parity" in v1.34.22 (2026-10-07). At our fork point (v1.13.8)
CueWeb was a basic read-mostly job viewer. That is why we built our own. That reason no longer
fully holds, which section 1 makes clear.

## 1. Web front end and job submission

| Capability | Ours | Upstream (OpenCueWeb) | Class | Evidence | Recommendation |
| --- | --- | --- | --- | --- | --- |
| Web job submission | Arnold/Maya-only form, auto-versioned job names, scene and output file browsers, override resolution with automatic `-ard`, frame step, frame 0, tags, `<maxcores>2000` (`submit/page.tsx`, `api/submit/route.ts`, `spec-builder.ts`) | CueSubmit web UI (#2373, v1.34.22): Shell, Maya, Nuke and Blender panels, multi-layer, TypeScript port of the pyoutline serializer, `LaunchSpecAndWait` | Different | V (ours), R+V (`cueweb/app/.../submit`) | **Keep ours.** Its opinionated, student-proof Arnold flow is the value. Borrow upstream's serializer approach (generate the spec from typed data, no string concatenation) when fixing the XML-injection finding. |
| Server-side validation of submissions | **None.** Zod runs only in the browser. | Server-side spec generation from typed panels | Upstream+ | V | Add a zod schema in `api/submit` (backlog SEC-03). |
| Perforce sync from the submitter | One-click sync button, proxied to a Flask listener on the server (`api/p4-sync`) | None | Ours | V | **Keep, but harden** (authentication, token from env, listener on 127.0.0.1, listener source in git). |
| Job list and monitoring | Active and Completed tabs, show grouping, pagination, row colouring, 10 s polling | Cuetopia parity: filters, age column, progress tooltips, notifications, comments, dependency graph | Upstream+ (breadth), Ours+ (simplicity for students) | V / R | Keep ours. Take ideas from upstream: frame-state filter chips, per-job completion notifications. |
| Completed and archived jobs, with real frame counts | Direct SQL over `job_history` and `frame_history`, deriving real states from exit codes because Cuebot archives every frame as `RUNNING` (`database.ts:309-441`) | Not available. `MonitoringInterface.GetJobHistory` exists in the proto but Cuebot returns `UNIMPLEMENTED` and points to Elasticsearch (`ManageMonitoring.java:35-100`); the gateway doesn't register it. | **Ours** | V | **Keep.** It's the only way short of the Kafka and Elasticsearch stack. Adjust for the V51 batched-history lag and exit code 305 (see `07`). |
| Job detail: frames, layers, retry, eat, kill, pause | Drawer with frame table and actions | Full job, layer and frame context menus, plus "retry unsuccessful frames" (#2665, master) and stuck-frames view | Upstream+ (breadth) | V / R | Keep ours. Fix the authorization gap noted in the private security report (High). |
| Integrated render logs | Reads `.rqlog` from the read-only mount, maps UNC paths to Linux, auto-scrolling viewer | File-system log viewer (`CUEWEB_LOG_ROOTS` restricted roots) or **Loki** (#2447) | Different | V / R | Keep ours. Copy upstream's explicit allowed-roots pattern. |
| Rendered-frame thumbnails and previews | Scans the output directory for each frame (several padding formats), **ffmpeg converts EXR, TIFF, HDR and DPX to sRGB JPEG**, recovers the output directory of archived jobs from RQD log headers | None | **Ours** | V | **Keep.** It's a real differentiator. Harden it: path normalisation, ffmpeg timeout and concurrency limit, cache pruning. |
| Production tracking (acts, shots, statuses, colour-script view, thumbnail sync) | `production/*`, SQLite (`db/production.ts`) | None | **Ours** | V | Keep, as a separate module of our app. Tighten student permissions (destructive sync and delete). |
| Show management with semester grouping | Create, rename, delete, semester metadata. Auto-subscribes new shows to `local.general` with the dispatch limits set. | Show create, properties and subscriptions (#2406) | Different | V / R | Keep the semester workflow. Move semester data out of Cuebot's DB into our SQLite (it lives in a hand-made `show_metadata` table today). Use `ShowInterface` for everything with an API. |
| Users and roles | Local accounts (bcrypt, iron-session), admin, manager and student roles | Okta, Google or LDAP through next-auth, optional group gate (#2096, #2431). Without a gate, everyone is admin. | Different | V / R | Keep local roles for now. **LDAP or AD login is the most valuable upstream idea to borrow** for a university. Our per-job ownership model (once fixed) is finer-grained than upstream's per-section gate. |
| Audit trail of user actions | None (console logs only) | JSONL audit trail (#2461) | Upstream | R | Add a small audit log (who killed, retried or deployed what). |
| Theme, resizable tables, UIW branding | Yes | Upstream has its own design system | Different | V | Keep ours. |
| Offline or mock mode | `CUEWEB_MODE=offline`, `mock-data.ts`. It fails open: when the variable is unset, the app silently runs on mock data. | None | Obsolete | V | Remove, or make it opt-in for development only. |

## 2. Host and lab management

| Capability | Ours | Upstream | Class | Evidence | Recommendation |
| --- | --- | --- | --- | --- | --- |
| Host list grouped by room, display IDs from tags (`FH3060-05`) | Yes (`hosts/page.tsx`) | Hosts monitor parity: lock, unlock, reboot, tag editor, detail page (#2391/#2397/#2421) | Ours+ for lab layout, Upstream+ for breadth | V / R | Keep ours. |
| Per-room unlock and "unlock idle hosts" | Button-triggered `POST /api/admin/hosts/auto-unlock`. **Bug:** it releases CueNIMBY activity locks, which are plain `LOCKED`, on idle hosts while students are still at the machines (`auto-unlock/route.ts:84-89` with `cuenimby/monitor.py:240`). The documented 5-minute timer doesn't exist. | `HostInterface.LockHosts` and `UnlockHosts` with a required lock **source**, a NIMBY filter and `kill_running` (#2641, **master only**, Cuebot 1.39 or later) | Partial (ours, buggy), Upstream+ (primitive) | V | Short term: stop the auto path from unlocking plain `LOCKED` hosts. Long term: source-tagged locks through #2641. |
| Workstation activity locking (user at keyboard: lock the host and kill its frames; idle 15 min: unlock) | CueNIMBY patch: pynput in the **user session**, because a Session 0 RQD service can't see input (`cuenimby/activity.py`) | Not in CueNIMBY. Python RQD's `rqnimby` can't see input from a Windows service. Rust RQD's NIMBY on Windows services is undocumented. #2641 adds *scheduled bulk* locks, not activity detection. | **Ours** | V | **Keep. Propose upstream** as an opt-in CueNIMBY mode built on `LockHosts(source="cuenimby", kill_running)`. |
| Kill frames on lock | `proc.unbook(kill=True)`, which can spend retries and leave frames DEAD | `kill_running` returns frames to WAITING with exit 305 **without spending a retry** (#2641). NIMBY kills don't count against retries (#2169, v1.19.0). | Upstream+ | V | Adopt after the upgrade. |
| CueNIMBY reports the right host (IP as hostname, matching RQD) | Fixed in our patch (`monitor.py`) | Bug still present at HEAD (`socket.gethostname()`) | Ours+ | V | Upstream the fix (small PR). |
| Remote client update (RQD and CueNIMBY) | Admin, Deploy page submits a maintenance frame per host. `REMOTE-UPDATE.bat` creates a scheduled task, `UPDATE.bat` **copies `.py` files into site-packages**, `POST-UPDATE.ps1` restarts the service and relaunches the tray app. | "Restart RQD now / when idle" with frame recovery (#2529, v1.34.22), **Rust RQD only** and needs a supervisor. No package-update flow. | Ours (unique, fragile) | V | Keep the *workflow*. Replace the file-overwrite mechanism with versioned packages, `pip install` from a pinned wheelhouse (`05`, `10`). |
| Remote diagnostics | `DIAGNOSE.bat`, runnable as a frame | None | Ours | V | Keep. |
| Lab installer (room tag, service, environment, firewall, licences) | `INSTALL.bat` / `RUN-INSTALL.bat`: Python 3.9, wheels, NSSM service, room tags | Rust RQD Windows binary per release (`openrqd-*-windows-msvc.exe`). No installer or service wrapper. | Ours | V | Keep, but parameterise (no embedded credentials) and make it reproducible. |
| Allocations | `facility.AllocationInterface/GetAll` works. The route still falls back to **mock data on any error**. | Allocations UI | Different | V | Remove the mock fallback. The "gateway doesn't implement GetAllocations" comment is misleading (`allocations/route.ts`). |
| Host-based limits (licences) | None | #2520 (v1.34.22) | Upstream | R | Consider for Arnold licence seats. |
| Scheduled night and day farm mode | Manual | #2641 plus a cron job (master) | Upstream | R | Adopt after the upgrade if wanted. |

## 3. Core scheduling and reliability (Cuebot, RQD)

These are all upstream code. "Ours" means our deployed v1.13.8.

| Capability | Ours (v1.13.8) | Upstream (v1.37.0 / master) | Class | Evidence | Recommendation |
| --- | --- | --- | --- | --- | --- |
| Frame retries honour `maxretries` | **Bug:** silently clamped to 1 (`FRAME_RETRIES_MAX=1`), so our `maxretries=3` gives 2 runs | Configurable 0 to 16 (#2613, v1.37.0) | Upstream+ | V | Upgrade. Decide the student retry count deliberately (our form sends 3, which would mean 4 runs). |
| NIMBY kills don't consume retries | No | #2169 (v1.19.0) | Upstream+ | V | Upgrade. |
| Double-booking and orphaned-frame fixes | No | #2441, #2506, #2508, #2510, #2473 (v1.34.22) | Upstream+ | R | Upgrade. Very relevant for flaky lab hosts. |
| FrameCompleteReport retry, frame recovery after an RQD restart | No | Rust RQD only (#2473, #2503, #2504) | Upstream | R | Evaluate Rust RQD on Windows (pilot). |
| Retry dead *and* eaten frames | Retry and eat buttons | #2665 (master, 2026-12-04, unreleased) | Upstream | V | Wait for a release. |
| Dependency recovery and stuck-depend fixes | No | #2219, #2272 | Upstream+ | R | Upgrade. |
| Subscription recalculation | No | #2134 (every 2 h) | Upstream+ | R | Upgrade. |
| Batched `frame_history` writes | n/a | #2579, migration V51 (v1.37.0): history lags up to one drain interval | Different | V | Our archived views must tolerate the lag, and `forceDeleteShow` must clear `frame_history_queue`. |
| Python RQD on Windows | Python 3.9 RQD under NSSM | **Python RQD deprecated** (`docs/_docs/getting-started/deploying-rqd.md:100`). Windows fixes landed in v1.19.0 (#2121, #2122, #2124). Rust RQD has Windows support (#2165). | Upstream+ | V | Phase 1: Python RQD 1.37. Phase 3: Rust RQD pilot. |
| Rust scheduler, Maestro | n/a | Rust scheduler added, then removed (#2533). Maestro is opt-in and young. | Experimental | R | **Don't adopt.** |
| Kafka / Elasticsearch monitoring stack | n/a | #2086, opt-in | Upstream | R | Too heavy for one server. Prometheus metrics only, if anything. |

## 4. Platform, security and operations

| Capability | Ours | Upstream | Class | Evidence | Recommendation |
| --- | --- | --- | --- | --- | --- |
| REST gateway | Hand-started container, image and tag not recorded | Published `opencue/rest-gateway` image from v1.37.0, pinned Go dependencies, 256 MB gRPC limit (#2466). Swagger UI is **unauthenticated by default** (#2511). | Upstream+ | V | Run the published image at a pinned tag from compose with `SWAGGER_ENABLED=false`, bound to localhost. |
| Gateway authentication model | One shared HS256 secret for the whole app, 24 h tokens | Unchanged (OpenCueWeb uses the same model) | Equal | V | Rotate the secret, shorten token expiry, firewall port 8448. |
| Containerised Cuebot | Bare-metal jar under systemd | Published `opencue/cuebot` image, RPM, jar | Different | V | Optional. A pinned jar plus a recorded unit file is fine. |
| Infrastructure as code (units, gateway, env, Samba) | **Not in git** | Sample compose and sandbox | Upstream+ | V | Add an `ops/` folder with sanitised units and compose (`10`). |
| Backups and disaster recovery | **None documented** (no `pg_dump`; the only SQLite backup is a copy on a laptop) | Docs only | Gap | V | Nightly `pg_dump` plus SQLite backup (Phase 0). |
| Tests and CI | **None** | Extensive CI, unit and integration tests | Upstream+ | V | Add a minimal CI: lint, typecheck, build, unit tests for spec-builder, permissions and path mapping. |
| Dependency hygiene | `next@16.0.10` (published critical advisories), Node 20 (EOL), unused `xlsx` | CueWeb on Next ^16.4.6 and Node 24 | Upstream+ | V | Upgrade (Phase 0). |
| Credential handling | Shared lab admin and share credentials and a service token **committed to tracked files of a public repository** | Upstream: environment variables | Gap (Critical) | V | Rotate now and move to secrets (Phase 0, `06`). |

## 5. Summary

- **Unique to us and worth keeping:** the student-focused Arnold submitter, Perforce sync, archived
  job and frame views with real counts, frame previews (including EXR), production tracking,
  semester shows, room-grouped hosts, CueNIMBY activity locking, the remote update and diagnose
  flow, and the lab installer.
- **Upstream now provides, and we lack:** correct retry limits, double-booking and orphan fixes,
  retry-exempt NIMBY and lock kills, source-tagged bulk host locks, RQD restart with frame
  recovery (Rust), host limits, published gateway images, LDAP login, an audit trail, CI-grade
  hygiene.
- **No longer necessary in ours:** offline and mock mode, the mock allocation fallback, the
  `host_metadata` table and routes, `/api/migrate-subscriptions`, the vendored 1,572-file upstream
  tree (only 8 files are used), `uiw3d_tools`, the duplicate NSSM and config directories.
- **Superior in ours:** activity-based workstation locking, the CueNIMBY hostname fix, previews,
  archived-job views, lab-oriented host grouping, finer per-job ownership (once fixed).
