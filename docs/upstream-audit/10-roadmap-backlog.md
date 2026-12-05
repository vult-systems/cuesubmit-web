# Implementation roadmap and backlog

The phases follow the recommended hybrid strategy (`08`): **C, upstream backend with our custom
front end, delivered with B's upgrade content**. Each phase lists its dependencies, scope, risks,
acceptance criteria and rollback. The backlog at the end is written as ready-to-file GitHub
issues. **None has been created.** Create them only after approval, and file security items
privately (see `06`).

## Phase 0: immediate risk reduction (this week; no OpenCue version change)

- **Depends on:** nothing.
- **Scope:** B-01 to B-06, B-12.
- **Risks:** rotating the lab admin password needs every lab PC updated (the RQD service logs on
  with it). Coordinate with the scheduled update flow or campus IT tooling, or services fail to
  start.
- **Acceptance:**
  - No credential is present in tracked files, and every exposed credential has been rotated.
  - The p4 sync endpoint rejects unauthenticated calls, and the listener isn't reachable from
    another host.
  - A student can't act on another student's job (regression test).
  - Unlock no longer releases CueNIMBY locks.
  - A `pg_dump` and a SQLite backup exist and one restore has been tested.
  - Gateway image and tag recorded in `ops/`.
- **Rollback:** each item is an independent small PR. Credential rotation can't be rolled back,
  so stage it: create the new credential, update the clients, then disable the old one.

## Phase 1: harden and test our application (2–4 weeks)

- **Depends on:** Phase 0.
- **Scope:** B-07 to B-11, W-01 to W-08, W-12.
- **Risks:** the dependency upgrade (Next 16.0 to 16.5+, React 19.2.3+) can change build output.
  Mitigate with CI plus a manual pass over every page. Polling changes can hide data staleness
  (show "last updated").
- **Acceptance:**
  - CI green on every PR (lint, typecheck, build, unit tests, audit with no criticals).
  - Server-side zod schemas on every mutating route.
  - The path resolver blocks `..` and symlink escapes (tests).
  - `npm audit --omit=dev` shows no critical or high findings.
  - No direct writes to Cuebot's DB remain except the documented maintenance script.
- **Rollback:** the previous Docker image is tagged and kept, so `docker compose up` with the
  previous tag restores it.

## Phase 2: backend modernization to v1.37.0 (staging, then a between-semesters window)

- **Depends on:** Phase 1 (CI, backups), and C-01 to C-07 merged.
- **Scope:** C-01 to C-08, L-01 to L-03.
- **Risks:**
  - DB migrations V35 to V53 on the production database (V48 rewrites the layer table, V49 has a
    uniqueness precondition).
  - The client reinstall touches every lab PC.
  - More retries mean more farm load from failing jobs.
  - Unknown gateway version today.
- **Acceptance:**
  - The staging stack passes the API contract suite and a scripted submit, run, retry and kill
    scenario with a trivial command (not a real render).
  - Production upgrade completes inside the window.
  - Pilot room clients register and render overnight.
  - The archived views show correct counts after the V51 drain.
  - No regressions in the manual checklist (submit, monitor, logs, previews, hosts, unlock, deploy,
    shows, production).
- **Rollback:** stop Cuebot, restore the pre-upgrade `pg_dump`, start the v1.13.8 jar and the
  previous gateway container, and roll clients back from the kept v1.13.8 wheelhouse with the
  same update flow. Rehearse this in staging.

## Phase 3: consolidation and upstream alignment (following semester)

- **Depends on:** Phase 2 stable for 2 or more weeks.
- **Scope:** L-04 to L-08, W-09 to W-11.
- **Risks:**
  - #2641 and #2665 are unreleased as of 2026-12-04, so they wait for a tagged release (1.39+).
  - Rust RQD on Windows has gaps, and its NIMBY behaviour from a service is unverified.
- **Acceptance:**
  - The vendored `opencue/` tree is gone, with the upstream version pinned in one file.
  - `uiw-cuenimby` is installed as a package.
  - The hostname-fix PR is open upstream.
  - The Rust RQD pilot room completes a week of overnight renders with failure rates no worse
    than Python RQD rooms.
- **Rollback:** pilot machines can be reinstalled with the Python RQD wheelhouse.

## Steady state: upstream maintenance strategy

- Track **tagged releases only**. Review upstream releases each semester break, and upgrade at
  most twice a year unless a security fix lands.
- The upgrade gate is the staging stack, the API contract suite and a pilot room.
- Keep zero patches to Cuebot, the gateway and RQD. CueNIMBY changes go upstream or into
  `uiw-cuenimby`.
- Record the pinned versions in `ops/VERSIONS.md` (Cuebot, gateway, RQD or openrqd, CueNIMBY,
  Python, Node).
- Re-evaluate OpenCueWeb yearly (per-job authorisation, plugin API) for admin-only screens.

## Prioritised backlog (draft issues; not created)

Priority: P0 = now, P1 = next, P2 = planned, P3 = later.

| ID | P | Title | Phase | Size | Depends on | Acceptance |
| --- | --- | --- | --- | --- | --- | --- |
| B-01 | P0 | Rotate the credentials committed to the repo and remove them from scripts; rotate the gateway JWT secret; record the gateway image and tag | 0 | M | none | No secrets in tracked files (secret scanner in CI); old credentials disabled |
| B-02 | P0 | Enforce job ownership on job actions (SEC-02) | 0 | S | none | Regression test: a student can't act on another student's job |
| B-03 | P0 | Authenticate the p4 sync endpoint, bind the listener to localhost, move the listener into `ops/` (SEC-03) | 0 | S | B-01 | Unauthenticated call returns 401; port closed to other hosts |
| B-04 | P0 | Nightly `pg_dump` plus SQLite backup with retention; documented restore drill | 0 | S | none | Restore tested on a scratch DB |
| B-05 | P0 | Stop unlock-idle from releasing CueNIMBY activity locks; fix the docs | 0 | S | none | Locked-by-CueNIMBY host stays locked after "Unlock idle" |
| B-06 | P0 | `ops/` folder: gateway compose (pinned image, localhost, Swagger off), sanitised Cuebot and p4 units, environment template | 0 | M | B-01 | A fresh server can be rebuilt from `ops/` plus secrets |
| B-07 | P1 | Server-side validation: zod for submit and every mutating route; escape every spec field; shared path resolver (SEC-05, SEC-06) | 1 | M | B-08 | Tests for injection and traversal cases |
| B-08 | P1 | CI workflow: lint, typecheck, build, tests, audit, secret scan; SHA-pinned actions; one required gate job | 1 | S | none | Required check on `master` |
| B-09 | P1 | Unit tests: spec-builder, permissions, archived-state derivation, path mapping | 1 | M | B-08 | Coverage of these modules |
| B-10 | P1 | Upgrade Next (≥16.5) and React (≥19.2.3); Node LTS base image pinned by digest; drop `xlsx` | 1 | S | B-08 | `npm audit --omit=dev` shows no critical or high |
| B-11 | P1 | ffmpeg timeout, concurrency limit and cache pruning | 1 | S | none | Load test with 20 parallel previews stays bounded |
| B-12 | P1 | Reconcile operations docs with behaviour (auto-unlock, publish lists, `show_metadata`) | 0 | S | none | Docs reviewed |
| W-01 | P1 | Sessions: re-validate the user on each request, login rate limit, fail-closed secret, least-privilege roles (SEC-07, SEC-10) | 1 | M | B-08 | Tests |
| W-02 | P1 | TLS reverse proxy plus `USE_HTTPS=true` | 1 | S | B-06 | HTTPS only |
| W-03 | P1 | Visibility-aware polling, no overlapping requests, gateway call timeouts | 1 | S | none | Background tab makes no requests |
| W-04 | P2 | Optimise the completed-jobs history query | 1 | S | none | EXPLAIN shows a filtered aggregate |
| W-05 | P2 | Audit log table and UI for admins | 1 | M | none | Actions recorded |
| W-06 | P2 | Shared cached host service | 1 | S | none | One `GetHosts` call per TTL |
| W-07 | P1 | Remove writes to Cuebot's DB: semester metadata into the app DB; rename and delete through API or a maintenance script; evaluate `ShowInterface.Archive` for rollover | 1 | M | B-04 | No `INSERT`, `UPDATE` or `DELETE` against Cuebot tables in `src/` |
| W-08 | P2 | Single PG pool with an error handler; fix the leak and the initialisation race | 1 | S | none | DB restart doesn't crash the app |
| W-09 | P3 | "Retry unsuccessful frames" action | 3 | S | C-08 | Works on dead plus eaten frames |
| W-10 | P3 | AD/LDAP sign-in (with campus IT) | 3 | M | W-01 | Students log in with university accounts |
| W-11 | P2 | Submission policy: command templates and tag/service allow-lists for students (SEC-04) | 3 | M | B-07 | Students can't submit free-form commands |
| W-12 | P2 | Remove offline and mock mode, `host_metadata`, `/api/migrate-subscriptions`, dead helpers | 1 | S | B-08 | Build passes; routes gone |
| C-01 | P1 | Compatibility: treat HTTP 404 as "job gone" for missing jobs | 2 | S | none | Contract test |
| C-02 | P1 | Compatibility: `forceDeleteShow` clears `frame_history_queue` (or stop deleting directly, per W-07) | 2 | S | W-07 | Staging test on v1.37 |
| C-03 | P1 | Compatibility: map exit code 305 and NIMBY kills to "requeued" in archived views | 2 | S | none | Unit test |
| C-04 | P1 | Compatibility: choose `maxretries` deliberately; set Cuebot `job.frame_retries_*` | 2 | S | none | Documented decision |
| C-05 | P1 | Compatibility: tolerate the V51 history lag (show "finalising" for just-finished jobs) | 2 | S | none | UI check |
| C-06 | P1 | Gateway: `SWAGGER_ENABLED=false`, short-lived JWTs | 2 | S | B-06 | Swagger path returns 404 |
| C-07 | P1 | Staging stack (Postgres, Cuebot, gateway, one RQD) plus API contract tests for all 36 RPCs | 2 | M | B-08 | Suite green against v1.13.8 and v1.37.0 |
| C-08 | P1 | Upgrade Cuebot (jar plus migrations V35–V53) and gateway to v1.37.0; clients to RQD 1.37 wheels | 2 | L | C-01 to C-07, L-03, B-04 | Phase 2 acceptance |
| L-01 | P1 | Check whether the CueNIMBY patch works against the 1.37 pycue (API unchanged for lock, unlock, unbook) | 2 | S | C-07 | Staging test |
| L-02 | P1 | Package our CueNIMBY changes as `uiw-cuenimby` (own wheel, version, tests) | 2 | M | none | `pip install` replaces the file copy |
| L-03 | P1 | Pinned lab wheelhouse (including `opencue-proto`); update flow switches from xcopy to `pip install --no-index`; keep the previous wheelhouse for rollback; checksums | 2 | M | L-02 | Reinstall reproducible offline |
| L-04 | P2 | Upstream PR: CueNIMBY IP-as-hostname option | 3 | S | none | PR opened upstream |
| L-05 | P2 | Adopt source-tagged `LockHosts`/`UnlockHosts` (#2641) for CueNIMBY and the unlock buttons; propose activity mode upstream | 3 | M | a release containing #2641 | No cross-source unlocks |
| L-06 | P2 | Remove the vendored `opencue/` tree, `uiw3d_tools/`, old configs, duplicate NSSM; create `lab-client/` | 3 | S | L-02, L-03 | Repo size drops by about 35 MB of source |
| L-07 | P2 | Move binaries (Python installer, NSSM, wheels) to release assets or the share, with checksums in git | 3 | S | L-03 | No binaries over 1 MB in git |
| L-08 | P3 | Rust RQD (`openrqd`) Windows pilot in one room, under NSSM | 3 | L | C-08 | A week of overnight renders at parity |

## Why this order

1. **Exposure first.** Published credentials and authorisation gaps can hurt today, whatever the
   OpenCue version, and cost hours to fix.
2. **A safety net before change.** Backups, CI and tests make the upgrade reversible and
   verifiable.
3. **Compatibility before the upgrade.** The six small app changes let the app run on both v1.13.8
   and v1.37.0, which decouples the app deploy from the server upgrade.
4. **Upgrade between semesters,** because it carries the largest operational risk.
5. **Consolidate last.** Removing the vendored tree and the packaging changes only pays off once
   the new mechanism is proven.
