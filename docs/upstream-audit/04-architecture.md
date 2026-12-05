# Architecture report

Internal addresses, account names and credentials are left out on purpose: this repository is
public. The diagrams use role names.

## 1. Current architecture (as deployed, December 2026)

```mermaid
flowchart LR
  subgraph Browser["Student / staff browser"]
    UI["CueSubmit Web UI<br/>(React 19, polling 10-15 s)"]
  end

  subgraph Server["Render server (single Ubuntu host, also the Perforce server)"]
    direction TB
    WEB["cuesubmit-web container<br/>Next.js 16 BFF :3000<br/>iron-session, SQLite"]
    GW["REST gateway container :8448<br/>(gRPC-JSON, HS256 JWT)<br/>started by hand, tag unknown"]
    CB["Cuebot 1.13.8 jar :8443<br/>(systemd)"]
    PG[("PostgreSQL 16<br/>cuebot_local<br/>+ custom show_metadata table")]
    SQL[("SQLite volume<br/>users, production, host_metadata")]
    P4L["p4 sync listener<br/>Flask :5005 (systemd)<br/>source not in git"]
    P4D["Perforce server"]
    SMB[["Samba shares<br/>render output, render source,<br/>deploy share"]]
  end

  subgraph Lab["Windows 11 lab workstations (FH rooms)"]
    RQD["RQD 1.13.8 (Python 3.9)<br/>NSSM service, shared local admin account"]
    NIMBY["CueNIMBY (patched)<br/>user-session tray app<br/>activity lock and kill"]
    DCC["Maya + Arnold"]
  end

  UI -->|HTTPS? no: HTTP| WEB
  WEB -->|JWT, gRPC-JSON| GW --> CB
  CB <--> PG
  WEB -->|direct SQL: history, show rename/delete, semester| PG
  WEB --> SQL
  WEB -->|token| P4L --> P4D
  WEB -->|read-only mounts: logs, frames| SMB
  WEB -->|read-write: publish deploy payload| SMB
  CB <-->|gRPC 8444/8443| RQD
  NIMBY -->|pycue lock/unlock/unbook| CB
  RQD --> DCC
  DCC -->|frames, .rqlog| SMB
  RQD -. "maintenance frame runs REMOTE-UPDATE.bat<br/>→ UPDATE.bat xcopies .py into site-packages" .-> SMB
```

### Service boundaries and responsibilities

| Component | Responsibility | Ownership |
| --- | --- | --- |
| CueSubmit Web (BFF and UI) | Authentication, roles, submission, monitoring, previews, logs, host admin, show admin, production tracking, client deployment | **Ours** |
| REST gateway | HTTP/JSON to gRPC proxy, JWT check | Upstream, unmodified |
| Cuebot | Scheduling, dispatch, state, archival | Upstream v1.13.8, unmodified |
| PostgreSQL | Cuebot schema, plus our hand-made `show_metadata` table | Upstream schema, plus one custom table |
| RQD | Runs frames | Upstream v1.13.8 (one comment changed) |
| CueNIMBY | Workstation locking | Upstream, plus our 6-file patch, deployed by overwriting files |
| Lab installer and updater | Windows installation, service, room tags, updates, diagnostics | **Ours** (batch and PowerShell) |
| p4 sync listener | Runs `p4 sync` on demand | **Ours**, not in git |

### Data flows

1. **Submit.** The browser posts to `/api/submit`. The server builds the job name (`GetJobs` for
   versioning), then XML (cjsl-1.13), then calls `LaunchSpec` through the gateway.
2. **Monitor active jobs.** The browser polls `/api/jobs` every 10 s, which calls `GetJobs` (and
   `GetShows`).
3. **Monitor completed jobs.** `/api/jobs?includeFinished` adds direct SQL over `job_history` and
   `frame_history` (it aggregates all of `frame_history` on each poll).
4. **Logs and previews.** The server reads `.rqlog` files and frame images from read-only mounts
   and converts EXR, TIFF and DPX with ffmpeg. For archived jobs it reads the output directory
   from the `.rqlog` header.
5. **Host admin.** `GetHosts` plus Lock, Unlock, Reboot, tags and allocation calls through the
   gateway.
6. **Client update.** The admin publishes the payload to the deploy share. The web app submits one
   maintenance frame per host (show `maintenance`, pinned by machine tag). On the host, RQD runs
   `REMOTE-UPDATE.bat`, which creates an elevated scheduled task. That runs `UPDATE.bat`, which
   copies files into `site-packages` and schedules `POST-UPDATE.ps1`, which restarts RQD and
   relaunches CueNIMBY in each user's session.
7. **Perforce.** `/api/p4-sync` calls the Flask listener, which runs `p4 sync` into the render
   source tree.

### Integration points that couple us to Cuebot internals

| Coupling | Where | Risk on upgrade |
| --- | --- | --- |
| Direct reads of `job_history`, `frame_history` and `show` | `src/lib/opencue/database.ts` | Low: no column changes in V35–V53. Behaviour: V51 batching lag, exit code 305. |
| Direct **writes**: `renameShow`, `forceDeleteShow`, `show_metadata` | `database.ts` | **Medium**: bypasses Cuebot caches. `forceDeleteShow` must also clear `frame_history_queue` (V51). `show_metadata` disappears on a schema rebuild. |
| Centicore unit conventions per RPC | `gateway-client.ts`, `docs/context.md` gotcha 16 | Low: unchanged. |
| Spec DTD 1.13 and `maxretries` semantics | `spec-builder.ts` | **Medium**: the retry clamp changes from 1 to 16 in v1.37 (#2613). |
| CueNIMBY lock semantics (plain `LOCKED`) | `cuenimby/monitor.py`, `auto-unlock/route.ts` | Medium: today's bug. #2641 introduces lock sources. |
| File-overwrite patching of the installed RQD and CueNIMBY | `UPDATE.bat:87,100` | **High**: any wheel upgrade silently drops our patches unless they're re-applied. |

All 36 gateway RPCs we call still exist at upstream HEAD with the same request fields. Every proto
change in the window is additive; the only rename, `SetMangedCores`, is one we don't use.
Detail is in `private/deploy-compat-detailed.md` (kept local).

### Unknowns (couldn't be verified from the repository)

- The REST gateway image and tag, and how it was built. B-01 records it.
- Whether port 8448 (gateway) and port 5005 (p4 listener) are reachable from the campus LAN.
- The privileges of the RQD service account on lab PCs, and the ACLs on the deploy share and the
  Perforce depot path behind it.
- Whether Rust RQD's NIMBY can see user input when it runs as a Windows service (it probably can't,
  for the same Session 0 reason).

## 2. Upstream architecture (v1.37.0 / master)

```mermaid
flowchart LR
  subgraph Clients
    CW["OpenCueWeb<br/>(Next.js 16, next-auth: Okta/Google/LDAP)"]
    GUI["CueGUI / CueSubmit / cueadmin (Python, Rust cueadmin on master)"]
  end
  GW["REST gateway<br/>(published image from v1.37.0;<br/>Swagger UI on by default)"]
  CB["Cuebot<br/>(Java 11 target / JDK 17;<br/>optional Maestro)"]
  PG[("PostgreSQL<br/>migrations V35–V53")]
  RQDR["Rust RQD (openrqd)<br/>Linux, macOS, Windows<br/>frame recovery, restart, FrameComplete retry"]
  RQDP["Python RQD<br/>(deprecated)"]
  MON["Optional: Kafka → indexer → Elasticsearch,<br/>Prometheus / Grafana, Loki for logs"]
  CW -->|shared JWT| GW --> CB
  GUI -->|gRPC| CB
  CB <--> PG
  CB <--> RQDR
  CB <--> RQDP
  CB -.-> MON
  CW -.-> MON
```

What changed since v1.13.8, at the architecture level:

- **The web tier became first-class.** OpenCueWeb has submission, CueCommander parity, auth
  providers and Docker images. It uses the same "BFF holds one shared JWT secret" model we use, so
  Cuebot still has **no per-user identity or TLS**. Authorisation lives entirely in the web tier,
  which confirms our design pattern.
- **RQD moved to Rust.** New reliability features (frame recovery, restart with recovery,
  FrameCompleteReport retry, exit-status rules) are Rust-only. Python RQD is deprecated.
- **Scheduler experiments came and went.** The Rust scheduler was removed. Maestro is opt-in.
- **History became batched** (V51) and optionally streamed to Elasticsearch. History is still
  **not** exposed over gRPC.

## 3. Proposed target architecture

Principle: **upstream backend, unmodified and pinned by release; our product as a separate
application and client add-on; institution configuration kept out of code.**

```mermaid
flowchart LR
  subgraph Browser
    UI["CueSubmit Web UI"]
  end
  subgraph Server["Render server"]
    RP["TLS reverse proxy<br/>(Caddy/nginx)"]
    WEB["CueSubmit Web (our app)<br/>Next.js LTS, server-side validation,<br/>ownership checks, audit log"]
    APPDB[("App DB (SQLite → optional Postgres schema 'cuesubmit')<br/>users, production, semester metadata,<br/>audit log")]
    GW["REST gateway<br/>upstream image, pinned tag<br/>localhost only, Swagger off"]
    CB["Cuebot (upstream release, pinned)"]
    PG[("Cuebot PostgreSQL<br/>upstream schema only<br/>nightly pg_dump")]
    RO["Read-only history adapter<br/>(our module: SQL views over<br/>job_history / frame_history)"]
    P4S["p4 sync service (in git, localhost,<br/>authenticated, secrets from env)"]
  end
  subgraph Lab["Windows lab workstations"]
    RQD["RQD (Python 1.37 → Rust pilot)<br/>pinned upstream package"]
    NIMBY["uiw-cuenimby add-on<br/>(activity mode via LockHosts source=cuenimby;<br/>or upstreamed)"]
    INST["lab-client installer<br/>(pinned wheelhouse / openrqd.exe,<br/>no embedded secrets)"]
  end
  UI --> RP --> WEB
  WEB --> APPDB
  WEB -->|JWT, short expiry| GW --> CB <--> PG
  WEB --> RO -->|SELECT only| PG
  WEB --> P4S
  CB <--> RQD
  NIMBY --> CB
  INST -.-> RQD
  INST -.-> NIMBY
```

Key properties of the target:

1. **Zero patches to upstream server components.** Cuebot, the gateway and the schema run as
   published releases at pinned versions. Upgrades become version bumps plus a compatibility test.
2. **Our web app is a standalone product.** It depends only on (a) the public gateway API, (b) a
   documented, *read-only* set of history queries isolated in one module, and (c) its own
   database. Every write to Cuebot's DB goes away: show rename moves to `ShowInterface` or a
   documented admin script, and semester metadata moves to our DB.
3. **Our CueNIMBY changes become an add-on package or an upstream contribution**, not files
   copied into site-packages. The hostname fix goes upstream. Activity mode is proposed upstream
   and, until it's accepted, ships as a separately versioned `uiw-cuenimby` wheel.
4. **The lab client is reproducible.** One pinned wheelhouse (or the `openrqd` Windows binary
   later), no credentials in scripts, and a versioned payload with checksums.
5. **Operations live in git.** `ops/` holds compose for the gateway and the web app, systemd units
   for Cuebot and the p4 listener, an environment template and a backup script. Secrets stay
   outside git.

The vendored `opencue/` tree goes away and is replaced by a small `lab-client/` folder (installer,
updater, configs, CueNIMBY add-on). Upstream is consumed as released artifacts.

## 4. Can we keep our front end on a modern backend?

**Yes, with high confidence.**

- RPC level: all 36 RPCs we use still exist with the same request fields at HEAD (verified against
  `proto/src` at `aaf8908f`).
- Schema level: no migration from V35 to V53 drops or renames a column we read.
- DTD: cjsl-1.13 still ships unchanged, and our element order is valid through 1.15.
- Changes we must make before or with an upgrade (all small):
  1. clear `frame_history_queue` in `forceDeleteShow`, or better, drop direct deletes;
  2. choose `maxretries` deliberately (the clamp moves from 1 to 16);
  3. map exit code 305 (host-lock kill) to a "killed, requeued" state in archived views, not DEAD;
  4. tolerate the history lag after V51 for just-finished jobs;
  5. handle HTTP 404, instead of 500, for missing jobs;
  6. run the gateway with `SWAGGER_ENABLED=false`.

Features that genuinely depend on going beyond the public API, so they need the read-only
history adapter: completed-job lists, archived frames and frame counts, archived job previews
(through RQD log headers), and per-show job statistics. Everything else runs against an unmodified
upstream installation through the gateway.
