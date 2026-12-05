# Upstream integration opportunities

Each opportunity below gives its source, what it provides, our current equivalent, the files
affected, whether it can be adopted on its own, its dependencies, benefit, complexity, risk and
the recommended approach. Release membership was checked with `git tag --contains`. "master" means
unreleased as of 2026-12-04.

Most items arrive **by upgrading the stock server and client components** from v1.13.8 to v1.37.0.
None of them needs us to merge code, because we haven't modified Cuebot, the gateway or RQD.

## A. Adopted automatically by upgrading Cuebot and RQD to v1.37.0

| # | Upstream change | Release | Provides | Our equivalent | Affected on our side | Benefit | Risk | Approach |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| U1 | Job retry limit fix, #2613 (`5a9eb739`) | v1.37.0 | `maxretries` honoured (0 to 16; configurable default and maximum) | None. Silently clamped to 1. | `spec-builder.ts:44` sends 3 | Failed frames get the retries we asked for | Medium: more runs per failing frame (4 instead of 2) | Decide the student value (recommended: 2) and set `job.frame_retries_max` |
| U2 | NIMBY retry logic, #2169 (`57234a28`) | v1.19.0 | Frames killed by NIMBY don't consume retries | None | none | Fewer frames left DEAD when students sit down | Low | Automatic |
| U3 | Double-booking and orphaned-frame fixes: #2441, #2506, #2508, #2510 | v1.34.22 | No rebooking until the old run is confirmed dead; unconfirmed orphans go DEAD | None | Our retry UI becomes more important | Prevents duplicate renders and corrupt output on flaky lab hosts | Low | Automatic. Make sure the "retry dead frames" button is easy to find. |
| U4 | Lost-dependency recovery #2219, stuck-depend query #2272 | v1.19.0 / v1.34.22 | Self-healing dependencies | None (manual) | none | Fewer stuck jobs | Low | Automatic |
| U5 | Subscription recalculation #2134 | v1.19.0 | Periodic correction of subscription counts | Manual fixes, plus `/api/migrate-subscriptions` | Delete that route | Fixes drift in core accounting | Low | Automatic |
| U6 | Batched `frame_history` writes, #2579, V51 (`166618a2`) | v1.37.0 | Lower DB load at frame completion | n/a | `database.ts` (`getJobHistory`, `getArchivedFrames`, `forceDeleteShow`) | Performance | **Medium**: history lags up to one drain interval; `forceDeleteShow` must clear `frame_history_queue` | Phase 2 compatibility change (C-02, C-03) |
| U7 | Python RQD Windows fixes: log rotation retries #2121, skip `os.chown` #2122, hyperthreading core reservation #2124 | v1.19.0 | Fewer Windows RQD failures | Partly worked around | none | Reliability | Low | Automatic with RQD 1.37 wheels |
| U8 | Show archive automation #2024 (`7c50aa5c`) | **Already in our deployed v1.13.8** (unused) | `ShowInterface.Archive`: archive and alias old shows | Manual semester cleanup, `forceDeleteShow` (direct SQL) | Shows page, `database.ts` | Cleaner end-of-semester rollover; can replace direct DB deletes **today**, no upgrade needed | Low | Evaluate in Phase 1 (backlog W-07) |
| U9 | Additive API fields (`eligible_time`, `start_time`/`stop_time` on Layer, `submission_time` on Frame, PSS memory) | v1.19.0+ | Richer timing data | Derived by hand | `gateway-client.ts` types | Better job timelines in the drawer | Low | Optional UI enhancement |

## B. Gateway and platform

| # | Upstream change | Release | Provides | Affected on our side | Benefit | Risk | Approach |
| --- | --- | --- | --- | --- | --- | --- | --- |
| U10 | Published `opencue/rest-gateway` and `opencue/cueweb` images, #2558, #2586 | v1.37.0 | Reproducible, pinned gateway | `ops/` compose (new) | Replaces the hand-started container of unknown version | Low | Run `opencue/rest-gateway:1.37.0` from compose, bound to 127.0.0.1 |
| U11 | Gateway gRPC receive limit raised to 256 MB, #2466 | v1.34.22 | Large `GetJobs` and `GetFrames` responses no longer fail | none | Prevents failures as job history grows | Low | Automatic with U10 |
| U12 | Swagger UI in the gateway, #2511 | v1.34.22 | API explorer, **unauthenticated, on by default** | none | Developer convenience | **Security**: must disable | `SWAGGER_ENABLED=false` |
| U13 | Missing jobs return gRPC NOT_FOUND (HTTP 404) instead of 500 | v1.34.22 | Correct status codes | `gateway-client.ts` error handling | Clearer errors | Low | Map 404 to "job no longer exists" |

## C. Features to adopt deliberately

| # | Upstream change | Release | Provides | Our equivalent and difference | Files affected | Independent? | Benefit | Complexity | Risk | Approach |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| U14 | Bulk host lock and unlock with lock **source**, NIMBY filter and `kill_running`, #2641 (`3e3bc915`) | **master** (1.39+) | Source-tagged locks, retry-exempt kills, `cueadmin host lock/unlock --nimby --source --kill-frames` | Our auto-unlock and per-room unlock (buggy: can't tell CueNIMBY locks from admin locks); CueNIMBY `lock()` plus `unbook(kill=True)` | `api/admin/hosts/auto-unlock`, `hosts/page.tsx`, CueNIMBY `monitor.py` | Needs Cuebot 1.39+, so a later upgrade than v1.37.0 | **Fixes our lock semantics for good**; enables a scheduled night farm mode | M | Medium (unreleased today) | Phase 3, after it ships in a release. Interim fix in Phase 0 (B-05). |
| U15 | Restart RQD now or when idle, with frame recovery, #2529 (`833a9b39`) | v1.34.22 | Remote RQD restart without losing frames | Our scheduled-task restart (`POST-UPDATE.ps1`) | `admin/deploy/*`, lab scripts | **Rust RQD only**; needs a supervisor (NSSM restarts it) and `allow_unsupervised_restart` | Removes part of the update dance | M | Medium | Evaluate in the Rust RQD pilot (Phase 3) |
| U16 | Rust RQD (`openrqd`) Windows build, #2165, plus Rust-only reliability (#2473 FrameCompleteReport retry, #2503 frame recovery, #2501 exit-status rules) | v1.19.0+ (binary in v1.37.0 assets) | Supported RQD; no Python install on lab PCs | Python 3.9 RQD (deprecated upstream) | `INSTALL.bat`, `UPDATE.bat`, NSSM service, `rqd.conf` becomes the Rust config | Yes (per host, mixed fleet possible) | Long-term support, reliability, simpler installs | L | **Medium-High**: Windows gaps (no CPU affinity, no frame recovery on Windows yet); NIMBY from a service unverified (CueNIMBY stays responsible) | Pilot on 2 to 3 machines in one room (Phase 3), then roll out by room |
| U17 | Host-based limits with external licence reporting, #2520 | v1.34.22 | Licence-aware dispatch | None (Arnold licence errors show up as failed frames) | Spec tags or limits in `spec-builder.ts` | Yes | Avoids licence-exhaustion failures | M | Low | Evaluate if Arnold seats become a constraint |
| U18 | Retry unsuccessful frames (dead plus eaten), #2665 | **master** | One action to retry everything that didn't succeed | Separate retry and eat buttons | `job-detail-drawer.tsx` | Uses the existing Retry RPCs; the Cuebot side re-activates dependencies | Convenience | S | Low | Add after it's released; a UI-only version is possible now |
| U19 | Per-service "email on failing" (V53, with #2665) | master | Failure notifications | None | none | Students learn about failures sooner | S | Low | Later |
| U20 | Layer delayed start #2502, dispatch order #2354 | v1.34.22 | Scheduling controls | None | Submit form (optional) | Yes | Niche | S | Low | Skip unless requested |

## D. Ideas from upstream OpenCueWeb (borrow designs, not code paths)

| # | Upstream | Our gap | Recommendation |
| --- | --- | --- | --- |
| U21 | LDAP authentication through next-auth, #2096 | Local accounts only | Add AD/LDAP login while keeping our role and ownership model. Discuss with campus IT. |
| U22 | Audit trail, #2461 | None | Add an `audit_log` table in our DB (who, what, which job or host, when). |
| U23 | Restricted log roots (`CUEWEB_LOG_ROOTS`) | Prefix checks without normalisation | Same pattern in our shared path resolver. |
| U24 | Typed spec serializer (TypeScript port of pyoutline), #2373 | String-built XML | Refactor `spec-builder.ts` to build from typed data. |
| U25 | Frame-state filter chips, completion notifications, stuck-frames view | Partly missing | Pick what students and instructors actually ask for. |

## E. Explicitly not recommended (for now)

| Upstream | Why not |
| --- | --- |
| Replacing our front end with OpenCueWeb | It doesn't have our Arnold-student workflow, previews, archived job views, production tracking, Perforce sync, lab deploy or NIMBY handling. Its authorisation is per section, not per job, and with no gate everyone is admin. We'd swap a working product for re-implementation work. Re-evaluate yearly. |
| Maestro (opt-in scheduler mode) | Young and changing fast. Our farm is small and homogeneous. |
| Rust scheduler | Removed upstream (#2533). |
| Kafka / Elasticsearch monitoring stack (#2086) | Too heavy for one server. Our direct history queries cover the need. |
| Multi-facility routing | Single facility. |
| Tracking upstream `master` | Use tagged releases only; versions change with every schema bump. |

## Upgrade ordering

1. **v1.13.8 → v1.37.0** (latest release): U1 to U13 in one coordinated server upgrade (Cuebot jar,
   DB migrations V35 to V53, gateway image) plus RQD 1.37 Python wheels on clients. Our compatibility
   changes (C-01 to C-06 in `10`) must ship first or at the same time.
2. **The next release after #2641 and #2665 are tagged (1.39 or later):** U14, U18, U19.
3. **Rust RQD pilot:** U15, U16.
