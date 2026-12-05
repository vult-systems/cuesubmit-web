# Repository divergence report

Status: verified. Every number below comes from `git` against this repository and a fresh clone
of `AcademySoftwareFoundation/OpenCue` taken on 2026-12-04.

## 1. This is not an OpenCue fork

The audit brief describes this as "an older, heavily customized fork of OpenCue". The history
doesn't support that, and the correction shapes everything else in this audit.

| Part of the repository | What it is | Tracked files | Lines |
| --- | --- | --- | --- |
| `src/` | **Our own Next.js 16 / React 19 application** (CueSubmit Web). Not derived from upstream code. | 99 | 18,658 |
| `scripts/` | Our admin and data scripts (deploy, DB sync, snapshots, migrations) | 8 | 1,131 |
| `opencue/` (excluding `uiw3d_*`) | A **vendored snapshot** of upstream OpenCue, used as a reference and for packaging the client wheels | ~1,570 | n/a |
| `opencue/uiw3d_*` | UIW deployment tooling for Windows lab machines (installers, configs, wheels, Python installer, NSSM) | 73 | n/a |
| `docs/` | Operations and project documentation | 5 (+ this audit) | ~1,800 |

The web application never imports from `opencue/` (`docs/context.md`: "OpenCue reference codebase
(NOT part of build)"; ESLint and Sonar exclude it). There's one exception, and it matters: the
web image bundles a **deploy payload**. `.dockerignore:7-27` re-includes, and `Dockerfile:40-57` copies,
the lab batch and PowerShell scripts, the client configs, our patched CueNIMBY sources (`activity.py`,
`config.py`, `monitor.py`, `notifier.py`, `tray.py`, `__main__.py`) and `rqd/rqnimby.py` and
`rqd/rqconstants.py` into `./deploy-payload/`. The Admin, Deploy page publishes that payload to
the lab share, and `UPDATE.bat` copies the files **over the installed `1.13.42+95d93c2e` wheel
files** on each workstation. So our CueNIMBY patches reach production by overwriting files inside
an installed upstream package, not by building a package. That's fragile, and it ties the web app's
release to client patching (see `05-custom-functionality.md` and `06-tech-debt-security.md`).

At run time the web app talks to OpenCue over the network only:

1. the upstream **REST gateway** (`rest_gateway/`, a gRPC to HTTP/JSON proxy authenticated with
   a JWT), from `src/lib/opencue/gateway-client.ts`;
2. **direct read-only SQL against Cuebot's PostgreSQL** (`job_history`, `frame_history`,
   `layer_history`, `show`, `subscription`), from `src/lib/opencue/database.ts`;
3. the shared file system (render output, RQD logs), through read-only Docker mounts;
4. a Perforce sync helper service on the same server (port 5005), outside this repository.

Cuebot, PostgreSQL schema, RQD (apart from one comment), the REST gateway, pycue and the protobuf
API are **all unmodified upstream code**. The "fork" is really three things:

- a custom front end and back end for front end (BFF), which is independent of upstream;
- a small patch set on **CueNIMBY** (the workstation tray app);
- UIW-specific **deployment packaging** for Windows lab machines.

That is a much better position than a deeply patched Cuebot. Modernisation is mostly an upgrade
of stock components and a compatibility check of our client, not a merge.

## 2. Fork point

| Item | Value | Evidence |
| --- | --- | --- |
| Vendored snapshot imported | `0a1bbe3`, 2025-12-19, "Add OpenCue reference codebase and cleanup debug logs" | `git log -- opencue` |
| Upstream commit the snapshot matches | **`95d93c2e`** (2025-10-08, "[CICD] Remove published whls from release (#2034)") | Full-tree `diff -r --strip-trailing-cr` against upstream `95d93c2e` shows no source differences except the trivial local edits below. The nearest neighbours `55a90b3e` (2025-10-14) and later already differ in `cuegui/` and `pyproject.toml` files. |
| Version | `VERSION.in` = 1.13; built wheels carry `1.13.42+95d93c2e` | `opencue/uiw3d_installers/OpenCue_Deploy/utils/wheels/*.whl` |
| Upstream tag | **`v1.13.8` points exactly at `95d93c2e`**: our base *is* the v1.13.8 release. "1.13.42" in the wheel names is a locally computed patch number. | `git tag --points-at` on the upstream clone |
| Upstream today | `master` = `aaf8908f` (2026-12-04), VERSION 1.40; latest tag `v1.37.0` (2026-10-20) | upstream clone |
| Upstream commits since the fork point | **319** | `git rev-list --count 95d93c2e..aaf8908f` |
| Time behind | about 14 months | |

The snapshot was downloaded without its git history, which explains why a blob-hash match failed
(line-ending normalisation changed the hashes) and a content match was needed.

Trivial local differences inside the snapshot at import time:

- `opencue/docker-compose.yml` uses the published `opencue/cuebot` image (**no version tag**,
  so it means `latest` whenever it is pulled) instead of building from source. This sample compose isn't used in production, where Cuebot runs as a systemd-managed jar;
- `opencue/.gitignore` ignores `sandbox/db-data/`;
- `cueweb/package-lock.json` and two CueGUI `.qrc` files differ only in generated content;
- `.github/`, `images/`, `tsc/` and `rust/.../protos` (a symlink) weren't copied.

Server, vendored source and lab clients all start from one upstream release, v1.13.8. Cuebot runs
`cuebot-1.13.8-all.jar` under systemd (`docs/admin-operations.md`, `docs/fh-migration-2026-12.md`).
The REST gateway is a container started by hand, and its image and tag aren't recorded in git, so
its version can't be confirmed from the repository (backlog item B-01).

## 3. Changes made to upstream code after vendoring

`git diff --stat 0a1bbe3 HEAD -- opencue ':!opencue/uiw3d_*'`:

| File | Change |
| --- | --- |
| `cuenimby/cuenimby/activity.py` | **New**, 150 lines: keyboard and mouse idle detection, so the host locks on user activity |
| `cuenimby/cuenimby/tray.py` | +/- 296: tray UI simplification, notifications, lock claims on start-up |
| `cuenimby/cuenimby/monitor.py` | +30: kill running frames on lock (`proc.unbook(kill=True)`) |
| `cuenimby/cuenimby/config.py`, `notifier.py`, `__main__.py` | config keys for activity detection, quieter notifications |
| `rqd/rqd/rqconstants.py` | Comment only (`MINIMUM_IDLE` explanation). No behaviour change. |

Total: 7 files, +367 / -159. This is the whole patch set against upstream code.

## 4. Custom code by subsystem

| Subsystem | Location | Lines | Notes |
| --- | --- | --- | --- |
| Dashboard pages | `src/app/(dashboard)/` | 6,929 | jobs, submit, hosts, shows, production tracking, admin (users, deploy) |
| API routes (BFF) | `src/app/api/` | 4,538 | 42 route files |
| Components | `src/components/` | 3,924 | job detail drawer, log viewer, file browsers, shadcn/ui |
| Libraries | `src/lib/` | 2,526 | gateway client, spec builder, PostgreSQL access, SQLite, auth |
| Scripts | `scripts/` | 1,131 | deploy job submitter, share publisher, DB sync, snapshots |
| Lab tooling | `opencue/uiw3d_installers/` | batch / PowerShell | INSTALL, UPDATE, REMOTE-UPDATE, DIAGNOSE, POST-UPDATE |

Largest files: `production/page.tsx` (1,448), `hosts/page.tsx` (1,015), `admin/deploy/page.tsx`
(904), `job-detail-drawer.tsx` (839), `submit/page.tsx` (809).

## 5. History profile

- 238 commits since 2025-12-13 ("Initial commit from Create Next App"). Activity by month:
  2025-12: 86, 2026-02: 64, 2026-03: 13, 2026-04: 51, 2026-12: 25.
- All commits come from one maintainer's identities. Most were written with AI help, as
  `docs/context.md` notes.
- No CI (`.github/` doesn't exist), no tests (`npm test` prints "No tests configured"), no tags,
  version stuck at `0.1.0`.
- Remote branches: all merged into `master` except `fix/install-building-room`. Its single commit
  (`b455971`) is superseded by `61cb127` on `master`, so the branch can be deleted.
- Nothing was copied from upstream CueWeb. The two web UIs were developed independently (see
  `03-feature-matrix.md`).

## 6. Divergence in one sentence

Our core is 14 months and 319 commits behind upstream, but it is **unmodified**. The real
divergence is a self-contained 18.7k-line web application plus a 7-file CueNIMBY patch and Windows
packaging, which is a good basis for "upstream backend, custom front end" (strategy C).
