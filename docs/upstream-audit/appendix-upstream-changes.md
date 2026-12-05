# Appendix: upstream OpenCue changes since v1.13.8 (95d93c2e)

> Research catalogue compiled on 2026-12-04 from the upstream clone (`git log`, `git show`, code reading)
> and the v1.37.0 GitHub release. The key claims (#2227, #2613, #2579, #2373, #2641, #2665, #2169,
> #2466, #2165, Python RQD deprecation, unimplemented `MonitoringInterface`) were re-verified by hand.
> The rest is research-grade: check the specific commit before acting on an item.


Source: local clone `upstream/OpenCue`, master `aaf8908f` (2026-12-04, VERSION.in 1.40). Range `95d93c2e..aaf8908f` = **319 commits**.
Method: `git log`/`git show`/`git diff` on the clone and reading the code, plus `gh release view` for the v1.37.0 release body and assets. Tag membership comes from `git tag --contains` (earliest of v1.19.0, v1.34.22, v1.37.0). "master" means unreleased.

Commit counts by first tag: v1.19.0 = 115, v1.34.22 = 165, v1.37.0 = 24, master-only = 15.

**Correction to the starting assumption:** tag `v1.13.8` points at `95d93c2e` itself, so our base *is* the v1.13.8 release. It is not "just after" it. "1.13.42" is probably a locally computed patch number. Upstream's version for that commit is 1.13.8.

Relevance key: **H** = acts on our stack now or blocks or changes an upgrade. **M** = useful or worth adopting. **L** = little or no effect on us.

---

## 0. Release cadence and versioning

| Tag | Commit | Tag date | GitHub release | Notes |
|---|---|---|---|---|
| v1.13.8 | 95d93c2e | 2025-10-08 | 2025-10-08 | **our base** |
| v1.19.0 / v1.19.1 | cc5c2648 (same commit) | 2026-04-07 | v1.19.1 2026-04-08 | Rust scheduler beta, Windows Rust RQD, Python RQD deprecated |
| v1.34.22 | 86d9ba7f | 2026-10-07 | 2026-10-07 | Maestro, OpenCueWeb at full parity, host limits, RQD restart, double-booking fixes |
| v1.37.0 | 84596463 | 2026-10-20 | 2026-10-21 (Latest) | frame_history batching, retry-limit fix, first cueweb/rest-gateway images |
| master | aaf8908f | — | — | 1.38 to 1.40 (bulk host lock, Maestro auto memory, retry unsuccessful frames, Rust cueadmin, cgroups) |

- **Scheme:** `MAJOR.MINOR` comes from `VERSION.in`. CI (`ci/check_version_bump.py`) forces a minor bump on **every proto or migration change**, and the patch number is the count of commits since the last bump (`ci/generate_version_number.py`). The minor number therefore tracks schema and API churn, not semver features. 1.13 to 1.40 is 27 schema/API bumps in 14 months, with no breaking-change signal in the number.
- **Cadence:** irregular. There was a 6-month gap (Oct 2025 to Apr 2026), then two releases two weeks apart (Oct 2026). Releases are cut from master. Since #2661 (master-only), a release republishes exactly what the green master run built.
- **Release assets (v1.37.0):** `cuebot-1.37.0-all.jar`, `opencue-cuebot-1.37.0-1.noarch.rpm`, `openrqd-*` Rust binaries (linux gnu/musl, macOS x86/arm, **`openrqd-1.37.0-x86_64-pc-windows-msvc.exe`**), `schema-*.sql`, `seed_data-*.sql`. Python packages go to PyPI (`release.yml`, twine). Docker images: `opencue/cuebot` and `opencue/rqd` (the image is now the Rust RQD), plus `opencue/cueweb` and `opencue/rest-gateway` **from v1.37.0 onwards** (#2558, #2586).
- **Process:** many 2026 PRs were written with LLM help (disclosed in the PR bodies), and Maestro had a rapid run of follow-up fixes. Treat recent features as young code.

---

## 1. Web submission and monitoring (CueWeb, renamed "OpenCueWeb")

Upstream CueWeb went from a basic Cuetopia clone in 2025 to "full CueGUI + CueCommander parity". There is a news post dated 2026-07-07, and it ships in v1.34.22. It is a Next.js 16 app on Node 24 (`cueweb/package.json`: next ^16.4.6, next-auth ^4.24.15, react 18, ldapjs, prom-client, Sentry). It now overlaps heavily with our product.

**Auth model (read from the code):**
- **User authentication:** next-auth with `NEXT_PUBLIC_AUTH_PROVIDER=okta,google,ldap`. LDAP was added in #2096. Authentication is optional; with it off, everyone has full access.
- **Authorization:** optional group gate (#2431, #2468, #2475): `CUEWEB_AUTHZ_ENABLED`, `CUEWEB_ALLOWED_GROUPS`, `CUEWEB_ADMIN_GROUPS`, `CUEWEB_GROUPS_CLAIM`. Admin groups gate the whole CueCommander section, CueSubmit, Redirect, Audit and Facility management. The gate works per section, not per action. With no gate configured, everyone is an admin.
- **Gateway calls:** the CueWeb server signs an HS256 JWT `{sub, role, iat, exp}` with a shared secret per facility (`CUEBOT_<NAME>_JWT_SECRET`, or the legacy `NEXT_JWT_SECRET`; see `app/utils/gateway_server.ts`). The gateway only checks the signature, so Cuebot sees no per-user identity. This is the same model we use.
- **Other:** optional `X-Forwarded-User` trust (`CUEWEB_TRUST_IDENTITY_HEADER`). The audit trail is a JSONL file (`CUEWEB_AUDIT_STORE`, single instance only). Frame logs are read from a mounted filesystem (`CUEWEB_LOG_ROOTS` restricts the paths) or from Loki.

| PR | Commit | Date | Tag | What it provides | Rel. |
|---|---|---|---|---|---|
| #2096 | 64a133af | 2025-12-09 | v1.19.0 | LDAP authentication provider (ldapjs) | M: our users are in AD; reference implementation |
| #2098, #2103, #2110 | c78ad972, e143627e, 74683bdb | 2025-12 | v1.19.0 | Docker build jobs and full-stack sandbox (cueweb + rest-gateway) | L |
| #2353 | 3d6d3fc5 | 2026-05-29 | v1.34.22 | "Professional UI/UX foundations": CueGUI parity, responsive/mobile | M: overlaps our UI |
| #2330, #2331, #2336, #2335, #2341, #2348, #2349 | various | 2026-05 | v1.34.22 | Frame-state filter chips, progress tooltip, age column, per-job completion notification bell and toasts, comments panel with macros | M: feature ideas |
| #2373 | db0cbaa7 | 2026-06-03 | v1.34.22 | **CueSubmit in the web UI**: Shell/Maya/Nuke/Blender panels, multi-layer, TS port of the pyoutline serializer, POST `/api/job/submit` to `LaunchSpecAndWait`; UID hash per user | **H**: same function as our core product |
| #2374, #2386 | 3d478bb2, fb245dc5 | 2026-06-03 | v1.34.22 | Job menu: pause, retry/eat dead frames, kill, auto-eat, priority, request cores, dependencies wizard | M |
| #2377, #2392, #2457 | 50a60440 … | 2026-06 | v1.34.22 | Job dependency graph (xyflow/dagre) | M |
| #2391, #2397, #2421 | 94bc1901, e504bc98, 648e4e2d | 2026-06 | v1.34.22 | Hosts monitor: lock/unlock, reboot, detail page, tag editor, full Monitor Hosts parity | **H**: overlaps our host management |
| #2405 | b71b0d30 | 2026-06-11 | v1.34.22 | min/max cores, batch confirmation, unbook | M |
| #2406, #2376, #2410, #2412, #2413, #2415, #2416, #2418, #2423, #2404 | various | 2026-06 | v1.34.22 | Shows (create, properties, subscriptions), Allocations, Limits, Subscriptions and graph, Services, **Stuck Frames**, Redirect, Monitor Cue, group tree | M |
| #2426 | e7a6f5cd | 2026-06-22 | v1.34.22 | Job/layer/frame context-menu parity, frame log viewer enhancements | M: compare with our log viewer |
| #2447 | 92f7ba76 | 2026-06-21 | v1.34.22 | Optional **Loki** backend for frame logs | M |
| #2433, #2439 | 00e99257, 6a17c7f6 | 2026-06 | v1.34.22 | Switching between several Cuebot facilities (server-side routing), facility health | L: single facility |
| #2448, #2449 | 3af9662c, 5b117ef4 | 2026-06-21 | v1.34.22 | Plugin system, view presets, split view | L |
| #2459 | 7f22324c | 2026-06-23 | v1.34.22 | Per-user usage metrics (Prometheus) and Grafana dashboard | M |
| #2461 | 66acc9c3 | 2026-06-23 | v1.34.22 | Audit trail of web actions (JSONL) | M: lab accountability |
| #2431, #2468, #2475 | 5db45ba2, 77dd6717, 6d964b73 | 2026-06/07 | v1.34.22 | Group authorization gate; admin gating of CueCommander and CueSubmit; Okta groups scope | M |
| #2479, #2484 | 383de7d9, df8201f2 | 2026-07-17 | v1.34.22 | Rename to "OpenCueWeb", full-release news post | L |
| #2507 | 1cea9a8d | 2026-08-12 | v1.34.22 | Delayed layer start UI | L |
| #2529 | 833a9b39 | 2026-09-11 | v1.34.22 | "Restart service now / when idle" host actions in the UI | M (see RQD) |
| #2332 | 6605da16 | 2026-05-15 | v1.34.22 | Next.js 15.5.18 for **CVE-2026-44578** (WebSocket SSRF) | **H**: check our Next version |
| #2346 | 80ea035c | 2026-05-19 | v1.34.22 | All high/critical npm vulnerabilities fixed | M |
| #2633 | f14888e8 | 2026-10-28 | master | Node 24.22.1 LTS (October 2026 Node security fixes) | **H**: check our Node runtime |
| #2558 | 4eba5bed | 2026-09-23 | v1.34.22 (pushed from v1.37.0) | Publishes `opencue/cueweb` and `opencue/rest-gateway` images | M |

Maturity: feature-rich and fast-moving, with many large PRs in May to July 2026. The single-file audit and facility stores, the section-level authz and "no gate means everyone is admin" mark it as a young product. There is no NIMBY auto-unlock and no deploy/update-RQD flow. "Retry unsuccessful frames" exists in CueGUI only for now (#2665).

---

## 2. REST gateway (`rest_gateway/`)

Changes since base: 8 commits, all in tags except the CI work.

| PR | Commit | Date | Tag | Change | Rel. |
|---|---|---|---|---|---|
| #2110 | 74683bdb | 2025-12-15 | v1.19.0 | ARM64 Docker build and health-check fixes | L |
| #2259, #2572 | 198631c5, 27e5f8d7 | 2026-04-17, 2026-09-29 | v1.34.22 | Go base image 1.25, then 1.27; `go.mod`/`go.sum` now pin deps (golang-jwt v5.3.1, grpc-gateway v2.34.0, grpc v1.85.0) | M: reproducible build; rebuild ours |
| #2466 | 77c9166c | 2026-06-25 | v1.34.22 | gRPC max receive size raised from 4 MB to **256 MB** (`GRPC_MAX_RECV_MSG_MB`) | **H**: fixes "received message larger than max" on big GetJobs/GetFrames |
| #2421 | 648e4e2d | 2026-06-22 | v1.34.22 | Registers **DepartmentInterface** | L |
| #2511 | 9bd87bb3 | 2026-08-27 | v1.34.22 | Swagger UI at `/swagger/` plus OpenAPI spec generation. **Unauthenticated, on by default** (`SWAGGER_ENABLED=true`); set it to false on untrusted networks | M: security default to override |
| #2655, #2663 | 81daf421, 9cf345df | 2026-11-23 | master | CI and image build only | L |

- **Auth:** unchanged. HS256 shared secret; the HMAC method is enforced (alg-substitution guard); `exp` is checked only if present. There are no scopes, roles, or per-user identity. There is no TLS to Cuebot (insecure gRPC).
- **New endpoints are automatic.** Every new proto RPC on a registered interface becomes reachable, for example `host.HostInterface/LockHosts`, `UnlockHosts`, `RestartRqdNow`, `RestartRqdWhenIdle`, `job.LayerInterface/SetStartAfter` and `SetDispatchOrder`, the `limit.LimitInterface/*` additions, and `show.ShowInterface/SetSchedulerManaged`.
- **MonitoringInterface** (`monitoring.proto`, #2086) is **not registered** in the gateway. In Cuebot (`ManageMonitoring.java`) every RPC (`GetJobHistory`, `GetFrameHistory`, `GetLayerHistory`, `GetHostHistory`, `GetFarmStatistics`, `GetLayerMemoryHistory`) returns **UNIMPLEMENTED** with "query Elasticsearch". It cannot replace our direct PostgreSQL history reads.
- **GetAllocations:** `facility.FacilityInterface/GetAllocations` is **still unimplemented** in Cuebot (`ManageFacility.java` has only create/get/rename/delete). `facility.AllocationInterface/GetAll` was implemented **before** our base and is what upstream CueWeb uses (`cueweb/app/api/allocation/getall`). Our `gateway-client.getAllocations()` already calls `AllocationInterface.GetAll`, so the comment in `src/app/api/allocations/route.ts` ("Gateway doesn't implement GetAllocations") is misleading. If the mock fallback fires, the cause is something else.
- **Breaking rename:** `department.DepartmentInterface/SetMangedCores` became `SetManagedCores` (typo fix), so the REST path changes. Low impact.

---

## 3. Failed and dead frames, retries, recovery, double booking

| PR | Commit | Date | Tag | What it provides | Rel. |
|---|---|---|---|---|---|
| #2157 | f926ca12 | 2026-01-23 | v1.19.0 | RQD race fix for ultrafast frames | L |
| #2169 | 57234a28 | 2026-02-02 | v1.19.0 | Frames killed by SIGTERM because their host became NIMBY-locked are **always retried regardless of maxRetries**; NO_RETRY_LIMIT raised | **H**: workstation NIMBY churn no longer eats retries |
| #2201 | b9669ed7 | 2026-03-10 | v1.19.0 | Fix frames stuck in DEPEND after transient failures | M |
| #2219 | eb5ed41c | 2026-03-17 | v1.19.0 | Maintenance task to recover lost dependencies (V38 task lock) | M |
| #2312 | 21fc1af9 | 2026-05-15 | v1.34.22 | Rust RQD SIGKILL masking bug | L (Rust) |
| #2441, #2506, #2508, #2471 | 3bb1d91f, d9f5ba24, 48a7b706, dc5c0d02 | 2026-06 to 2026-08 | v1.34.22 | Double-booking fixes: silent double booking, extra guards, lost procs not deferred forever, proc release deferred while the host is unreachable | **H**: correctness on flaky lab networks |
| #2473 | b768f514 | 2026-08-06 | v1.34.22 | **FrameCompleteReport retry.** Cuebot returns `RqdRetryReportException` so RQD retries; the **orphaned-frame reaper** now kills the orphan, confirms it is dead via `GetRunningFrameStatus`, then sets WAITING, or sets **DEAD** if death can't be confirmed (fail closed). V46 task lock; `maintenance.orphaned_frame_*` props. RQD-side retry is **Rust RQD only** | **H**: unreachable lab hosts now produce DEAD frames that need manual retry, so our retry UI matters more. Python RQD answers NOT_FOUND correctly, so the Cuebot side works with it |
| #2504 | 1f04fce7 | 2026-08-11 | v1.34.22 | Rust RQD completion-report delivery: per-entry deadline, FIFO, dedicated task | L (Rust) |
| #2501 | 04377ef9 | 2026-08-06 | v1.34.22 | Rust RQD: regex on frame log to override exit status (for example license failure); also fixes missing run_time on failed frames | M: Arnold license failures; Rust only |
| #2502 | 99e0140b | 2026-08-11 | v1.34.22 | **Delayed layer start** (`layer.ts_start_after`, V47); Cuebot can push a layer back automatically on a configured exit status (license backoff) instead of killing frames | M |
| #2510 | d09d0781 | 2026-08-26 | v1.34.22 | Launches with an unknown outcome (DEADLINE_EXCEEDED and similar) are confirmed before release; fail closed | **H**: fewer duplicate renders |
| #2503 | 17787d98 | 2026-09-10 | v1.34.22 | Rust RQD frame recovery across RQD restarts actually works on Linux (`KillMode=process`, exit-file harness). **Not available on Windows** ("exit-file harness is disabled", rust-rqd.md:300) | L for Windows |
| #2529 | 833a9b39 | 2026-09-11 | v1.34.22 | **Restart RQD service now / when idle** (`HostInterface.RestartRqdNow` and `RestartRqdWhenIdle`). Rust RQD exits 42 and expects a supervisor restart; it refuses without systemd `INVOCATION_ID` unless `machine.allow_unsupervised_restart`. **Python RQD now returns UNIMPLEMENTED** | M: conceptually our "update RQD" flow, but it does not work for Python RQD on Windows. With Rust RQD under NSSM it needs `allow_unsupervised_restart` plus restart-on-exit, and there is no frame recovery on Windows |
| #2567, #2568 | 873e339d, 6df517b8 | 2026-09-24 | v1.34.22 | Slow RQD hosts no longer stall booking: async launch confirmation pool and per-host breaker; Rust RQD global mutex removed | M |
| #2608 | 3dbb11fe | 2026-10-13 | v1.37.0 | `maintenance.orphaned_proc_age_seconds` (default 600, was hard-coded 300) so frames with queued completions aren't re-rendered; lock-order deadlock fix | M |
| #2613 | 5a9eb739 | 2026-10-15 | v1.37.0 | **Retry-limit fix.** Previously any job `max_retries > 1` was **silently forced to 1** (hard-coded `FRAME_RETRIES_MAX = 1`). Now `job.frame_retries_default=1`, `_min=0`, `_max=16`; requests are clamped | **H**: our jobs effectively get 1 auto-retry today whatever is submitted |
| #2641 | 3e3bc915 | 2026-11-18 | master | Kill-for-host-lock returns frames to WAITING with new exit status **305 (EXIT_STATUS_HOST_LOCKED)**, which is retry-exempt (best effort) | M |
| #2665 | aaf8908f | 2026-12-04 | master | **Retry unsuccessful frames.** CueGUI action retries DEAD plus EATEN frames (EATEN-only re-opens finished jobs if `frame.finished_jobs_readonly=false`). Cuebot retry now kills before release, re-activates layer depends and sets the job back to PENDING. New per-service and per-show "email on failing" (V53). **No new RPC**: it uses the existing Retry calls | **H**: matches our retry/eat UI; Cuebot-side fixes make "retry eaten" correct (depends re-activated). Unreleased |
| #2667 | 3f9661c6 | 2026-12-02 | master | Host report queue keeps only the newest report per host (an earlier merge was dead code and inverted); queue drops now logged | M: stability under load |

---

## 4. Dependencies and scheduling

| PR | Commit | Date | Tag | What | Rel. / experimental |
|---|---|---|---|---|---|
| #2087 | 7a15beda | 2025-11-26 | v1.19.0 | `dispatcher.turn_off_booking`, `dispatcher.exclusion_list` (show:facility.alloc) | L |
| #2104 | 515b7010 | 2025-12-16 | v1.19.0 | **Standalone distributed Rust scheduler** (beta) | **Experimental, now removed** |
| #2155, #2161, #2178, #2188, #2191, #2198, #2242, #2246, #2250, #2253, #2254, #2258, #2328, #2398, #2411, #2463 to #2465 | — | 2026-01 to 2026-06 | v1.19.0 / v1.34.22 | Rust scheduler iterations (hardware tags, E-PVM mode, starvation fixes, bulk accounting V39) | Experimental |
| #2182, #2401 | a22f0247, d5a2c25f | 2026-02, 2026-06 | v1.19.0 / v1.34.22 | Whole-show migration to the scheduler; `show.b_scheduler_managed` (V45) is the single source of truth | L |
| #2323 | e4546eb7 | 2026-06-04 | v1.34.22 | **Redis** resource accounting for the scheduler (V44 indexes, V45) | Experimental, replaced |
| #2472 | 9091d36b | 2026-07-15 | v1.34.22 | Redis replaced by an in-memory store plus PG LISTEN/NOTIFY | Experimental, removed with the scheduler |
| #2533 | 81155ae8 | 2026-09-16 | v1.34.22 | **Rust scheduler removed**; the `b_scheduler_managed` flag kept for Maestro | L: confirms we should not adopt it |
| #2489 | cb37c5a4 | 2026-09-15 | v1.34.22 | **Maestro**: whole-farm scheduler inside Cuebot. `maestro.enabled=no` (default), `facility` or `managed` (per show via `SetSchedulerManaged`). Leader election via PG advisory lock; stateless per tick | **Experimental, opt-in.** L/M: legacy dispatcher still default |
| #2554, #2557, #2563, #2574, #2576 to #2578, #2583 to #2585, #2600, #2603, #2604, #2606, #2610, #2611, #2615, #2620, #2628 | — | 2026-09 to 2026-10 | v1.34.22 / v1.37.0 | Maestro: host pinning, completion relay, subscription fairness, priority, layer sizing from RSS, tick performance (V50 index), folder limits | Experimental |
| #2640 | d8020017 | 2026-11-12 | master | Maestro owns frame memory sizing on managed shows (V52: `layer_mem.int_mem_booked`, `frame.int_mem_retry` plus index) | Experimental |
| #2134 | 453d6f4f | 2026-01-23 | v1.19.0 | **Scheduled subscription recalculation**: Quartz job calls `recalculate_subs()` every 2 h (`maintenance.subscription_recalculation_interval_ms`), V35 lock | M: fixes subscription drift (we read `subscription`); briefly rewrites `int_cores` |
| #2272 | 5354d769 | 2026-05-07 | v1.34.22 | Faster `fix_stuck_depend_counts`, V40 indexes | L |
| #2352 | 0d710d73 | 2026-05-20 | v1.34.22 | Satisfy-depend honours the depend config | L |
| #2327 | e95697fc | 2026-05-19 | v1.34.22 | Fix: no dispatch when only **one show is active** | **H** if UIW runs a single active show |
| #2354 | ae191e37 | 2026-06-23 | v1.34.22 | **Layer dispatch-order control** (`LayerInterface.SetDispatchOrder`, CueGUI "Reorder Dispatch") | M |
| #2502 | 99e0140b | 2026-08-11 | v1.34.22 | Delayed layer start (`LayerInterface.SetStartAfter`) | M |
| #2509 | 3cfadae1 | 2026-09-11 | v1.34.22 | pyoutline compact frame range; `layer.str_range` and `str_cmd` become `text` (V48) | L |

---

## 5. Cuebot and database migrations

Migrations V35 to V53 were added. **There is no V36** (numbering gap; #2609 renumbered some files). Base already had V34 (Loki job fields). All of them are additive per their comments. Cuebot applies them automatically through Flyway. They are effectively one-way: an older Cuebot is said to keep working against the migrated database for V49, V52 and V53.

| Mig | PR / commit | Date | Tag | Change | Touches our tables? |
|---|---|---|---|---|---|
| V35 | #2134 453d6f4f | 2026-01-23 | v1.19.0 | task_lock `LOCK_SUBSCRIPTION_RECALCULATION` | indirectly `subscription` |
| V37 | #2112 2a27f490 | 2026-01-09 | v1.19.0 | `int_max_pss` on layer_mem, job_mem, job_resource, layer_resource; `int_pss_used` and `int_pss_max_used` on proc and frame | no history cols |
| V38 | #2219 eb5ed41c | 2026-03-17 | v1.19.0 | task_lock `LOCK_STUCK_DEPENDENCY_RECOVERY` | — |
| V39 | #2198 86b91648 | 2026-04-07 | v1.19.0 | partial index on unfinished jobs | — |
| V40 | #2272 5354d769 | 2026-05-07 | v1.34.22 | depend and frame partial indexes | — |
| V41 | #2325 043c07ee | 2026-05-15 | v1.34.22 | `ts_eligible` on frame (nullable), **layer and job (NOT NULL default now)**; triggers stamp it | `job`: new NOT NULL col (harmless to readers; matters if we INSERT into job, which we shouldn't) |
| V42 | #2325 | 2026-05-15 | v1.34.22 | trigger stamping ts_eligible SETUP→WAITING | — |
| V43 | #2338 aa359d51 | 2026-05-20 | v1.34.22 | `layer_stat.ts_started` and `ts_stopped`; frame-status trigger updated | — |
| V44 | #2323 e4546eb7 | 2026-06-04 | v1.34.22 | scheduler indexes (GIN on layer tags, pending jobs, waiting layer_stat) | — |
| V45 | #2323 | 2026-06-04 | v1.34.22 | **`show.b_scheduler_managed BOOLEAN NOT NULL DEFAULT false`**; `recalculate_subs()` rewritten to skip managed shows | **`show`** new col; **`subscription`** recalc semantics |
| V46 | #2473 b768f514 | 2026-08-06 | v1.34.22 | task_lock `LOCK_ORPHANED_FRAME_CHECK` | — |
| V47 | #2502 99e0140b | 2026-08-11 | v1.34.22 | `layer.ts_start_after`, `str_start_after_reason` plus index | — |
| V48 | #2509 3cfadae1 | 2026-09-11 | v1.34.22 | `layer.str_range`, `str_cmd` changed to `text` (table rewrite on a large layer table) | — |
| V49 | #2520 d65b24a3 | 2026-09-09 | v1.34.22 | limit_record: type, enforcement, soft value, report TTL, exit status, delay; **UNIQUE(limit_record.str_name)** and PKs; layer_limit dedupe plus UNIQUE; new tables `limit_host` and `limit_usage`. **Deployment gate: fails if duplicate limit names exist** (precheck query in the file). MATERIALIZED CTE needs PG ≥12 (detected at runtime) | — |
| V50 | #2603 6d15380d | 2026-10-08 | v1.37.0 | partial index `i_frame_layer_dispatch_waiting` (build CONCURRENTLY first on big DBs) | — |
| V51 | #2579 166618a2 (file from 1e72818c) | 2026-10-13 | v1.37.0 | **frame_history writes moved to `frame_history_queue`**, drained by `frame_history_drain()` every `history.frame_drain_interval_ms` (**default 300000 = 5 min**), batch 5000; start+end in one batch written as a single finished row; exit-299 discard writes nothing; `str_host` truncated to 64 | **`frame_history`**: **H**, see below |
| V52 | #2640 d8020017 | 2026-11-12 | master | `layer_mem.int_mem_booked`, `frame.int_mem_retry` plus index | — |
| V53 | #2665 aaf8908f | 2026-12-04 | master | `service.b_email_on_failing`, `show_service.b_email_on_failing`, `job.ts_failing_email` | `job` new nullable col |

**Effect on our direct DB reads (job_history, frame_history, layer_history, show, subscription):**
- **No migration alters the columns of `job_history`, `layer_history` or `frame_history`.** The `frame_history` columns are unchanged; only how and when rows are written changed (V51).
- **V51 (v1.37.0+):** after an upgrade, `frame_history` **lags by up to 5 minutes** (configurable), so our archived-frames view and any history stats see recent frames late. `frame_history_apply` skips events whose job_history or layer_history row is missing.
- **Our `deleteJobs` path** (`src/lib/opencue/database.ts:79`) deletes from frame_history and layer_history directly. Under V51, queued `S`/`E` events for a job whose `job_history` row still exists can **re-insert or update frame_history rows after our DELETE**. Either delete or drain the queue rows for those pk_frames as well (`DELETE FROM frame_history_queue WHERE pk_job = ANY(...)`, which applies only to S rows that carry pk_job), or delete job_history in the same transaction.
- `show`: + `b_scheduler_managed`. `subscription`: unchanged columns, but recalculated every 2 h by Cuebot (#2134).

Other Cuebot changes of note:
| PR | Commit | Tag | Change | Rel. |
|---|---|---|---|---|
| #2076 | 1705100d | v1.19.0 | Optional DB env vars for custom deployments | L |
| #2088 | 89ddcaf5 | v1.19.0 | Username replaced only once on PostJobs | L |
| #2125 | 8ec37c7b | v1.19.0 | Hardware tags updated on host restart | M |
| #2143 | c4b0cace | v1.19.0 | UI freeze on gRPC drops (CueGUI/Cuebot) | L |
| #2153, #2156 | 9a0db7a5, 0435d352 | v1.19.0 | Email output_path configurable; spring-boot-starter-mail added | L |
| #2217 | 7e268fb3 | v1.19.0 | Race on host.int_mem_idle | L |
| #2223 | b1e1837c | v1.19.0 | VirtualProc allows cores above the predefined max | L |
| #2271, #2273 | 89d5fc11, f011377e | v1.34.22 | Graceful shutdown drains thread pools | M |
| #2274 | 59800f6f | v1.34.22 | gRPC channel closing fix | M |
| #2325, #2337, #2338 | — | v1.34.22 | `eligibleTime`, `submissionTime`, Layer `startTime`/`stopTime` in protos (new fields) | M: useful for our UI |
| #2394 | c8618f6a | v1.34.22 | stranded-cores metric | L |
| #2409 | 73a3aa7d | v1.34.22 | SetCommentEmail now completes its gRPC response (previously hung) | L |
| #2514 | b8bd6402 | v1.34.22 | **Job specs referencing undefined limits are rejected** | M: check our spec generator |
| #2523 | 42f4eea0 | v1.34.22 | "Shutdown If Completed" job action | L |
| #2527 | 3de66dd9 | v1.34.22 | Cuebot runtime image changed from EOL `openjdk:18-slim-bullseye` to `eclipse-temurin:17-jdk-noble` | M |
| #2612 | d6726f20 | v1.37.0 | Host row lock no longer held across the RQD lock/unlock RPC | M: our bulk unlocks |
| #2024 (show archive automation) | 7c50aa5c | **already in base** (2025-10-02) | — | nothing new since |

---

## 6. RQD

**The big picture: Python RQD is officially deprecated** (#2227, 2026-04-02, v1.19.0: "python/rqd is now deprecated and officially replaced by rust/rqd"; docs say "The Python RQD is deprecated"). The Docker `opencue/rqd` image is now the Rust build. Since base, Python RQD received only 6 functional commits: Windows fixes and UNIMPLEMENTED for restart. Rust RQD got 32 commits, and almost every new RQD feature is Rust-only.

| PR | Commit | Date | Tag | Impl. | Change | Rel. |
|---|---|---|---|---|---|---|
| #2121 | 624775ba | 2026-01-05 | v1.19.0 | Python | **Windows log rotation retries** (WinError 32) | **H**: we run Python RQD on Windows |
| #2122 | b81ba27d | 2026-01-05 | v1.19.0 | Python | **Skip os.chown on Windows** | **H** |
| #2124 | ce6a8ff8 | 2026-01-05 | v1.19.0 | Python | Hyperthreading core reservation fix (only half the cores used before) | **H** if threadable frames |
| #2123 | 8b396361 | 2025-12-22 | v1.19.0 | Python | refactor | L |
| #2215 | 2ba7434d | 2026-04-02 | v1.19.0 | Python | pycuerun entry point, sandbox | L |
| #2529 | 833a9b39 | 2026-09-11 | v1.34.22 | Python | RestartRqdNow/Idle now return **UNIMPLEMENTED** (previously a silent no-op) | M |
| #2639 | 0908cf74 | 2026-11-10 | **master** | Python | **Free hyperthreading cores on dual-socket Windows hosts** (WMI ids restart per socket); fixes "insufficient hyperthreading cores" refusals | **H** if any lab box is dual-socket; unreleased |
| #2165 | 5e5914b9 | 2026-04-02 | v1.19.0 | Rust | **Native Windows support for Rust RQD** (`openrqd-*.exe` in releases); only taskset/CPU affinity missing | **H**: migration path off deprecated Python RQD |
| #2057 | f6018c99 | 2025-10-21 | v1.19.0 | Rust | kill_all_frames when the host becomes nimby_locked (parity with Python) | M |
| #2064, #2067, #2093 | 21bc5498 … | 2025-10/12 | v1.19.0 | Rust | OOM prevention with kill-frame selection, OOM logging (Linux) | L |
| #2089, #2112, #2567, #2569 | — | 2025-12 to 2026-09 | v1.19.0 / v1.34.22 | Rust plus Cuebot | PSS measurement and storage, then **`collect_pss` default off** (it stalled reporting) | L (Linux only) |
| #2160 | 0da9c5ea | 2026-02-24 | v1.19.0 | Rust | process cache/timeout fix | L |
| #2207 | 5928e2dd | 2026-03-12 | v1.19.0 | — | `CUE_HT` env on hyperthreaded frames | L |
| #2211 | 42a48edb | 2026-03-13 | v1.19.0 | — | available-memory calculation fix | M |
| #2247 | a0080617 | 2026-04-07 | v1.19.0 | Rust | `machine.nimby_lock_by_default` (start NIMBY-locked) | M |
| #2257 | 381114c0 | 2026-04-17 | v1.34.22 | Rust | override cores, procs, memory and hostname (Linux/mac/Windows) | M: hostname normalisation |
| #2265 | 4d981831 | 2026-05-05 | v1.34.22 | Rust | temp storage when temp_path is a symlink | L |
| #2402 | 2b4a3043 | 2026-06-10 | v1.34.22 | Rust | better fs/caps error logging | L |
| #2497 | 8334e0b0 | 2026-08-05 | v1.34.22 | Rust | co-tenant frame stats in the log footer | L |
| #2473, #2504, #2501, #2503, #2529 | see §3 | | v1.34.22 | Rust | completion retry, log-based exit status, recovery (not Windows), service restart | see §3 |
| #2641 | 3e3bc915 | 2026-11-18 | master | Rust | admin, NIMBY and idle-action core locks tracked separately (a NIMBY unlock no longer lifts admin locks) | M |
| #2653 | c5f4b5b5 | 2026-12-03 | master | Rust | per-frame cgroups (Linux, opt-in) | L |

**Windows-specific caveats for Rust RQD (from the code and docs):**
- No CPU affinity.
- No frame recovery across restarts.
- The remote restart needs `allow_unsupervised_restart` because there is no systemd `INVOCATION_ID`.
- Upstream ships **no Windows service wrapper** (no `windows-service` crate, no NSSM docs), so NSSM stays our job.
- NIMBY uses `device_query` (feature `nimby`, on by default). Upstream doesn't document how this behaves in a Windows service in **session 0**, where input detection normally can't see the interactive desktop. This needs verification before relying on Rust RQD NIMBY on lab machines; our CueNIMBY plus auto-unlock design may still be needed.

---

## 7. CueNIMBY

CueNIMBY was added in #2026, **before our base**. That version already had `scheduler.py` (time-of-day schedule) and `monitor.py`. Changes since base:

| PR | Commit | Date | Tag | Change | Rel. |
|---|---|---|---|---|---|
| #2061 | 271e69a6 | 2025-10-29 | v1.19.0 | **Rewrite of the tray from pystray to Qt** (PySide6 6.8.2.1 / 6.5.3 / PySide2 by Python version, QtPy). New icons; states STARTING, AVAILABLE, WORKING, NIMBY_LOCKED, HOST_LOCKED, HOST_DOWN, CUEBOT_UNREACHABLE, NO_HOST, HOST_LAGGING, REPAIR; resilient reconnect; Launch CueGUI; Open Config | **H**: changes our tray deployment deps (Pillow/pystray to PySide6, roughly 100+ MB) |
| #2070 | c879f4e9 | 2025-10-29 | v1.19.0 | docs | L |
| #2232 | 0d9b7cb9 | 2026-03-25 | v1.19.0 | CueGUI command and label configurable | L |
| #2234, #2237 | 609c9398, b2639311 | 2026-03/04 | v1.19.0 | headless Linux fixes (editor, notifications, threading) | L |
| #2244 | 0b850e3e | 2026-04-06 | v1.19.0 | defaults loaded from `default_cuenimby_config.json` | L |

- **No activity or idle detection in CueNIMBY itself.** It still polls Cuebot and shows or toggles host state; user-input detection stays in RQD. The scheduler (time windows, `scheduler_enabled`) predates our base and has not changed functionally (a 4-line diff).
- **"Scheduled workstation rendering" is not in CueNIMBY.** It is **#2641 (master-only)**: `HostInterface.LockHosts` and `UnlockHosts` bulk RPCs with a `NimbyFilter` (hosts with NIMBY *enabled*), `kill_running`, and a `source` tag so maintenance locks are skipped and never lifted. It is driven by cron plus Rust `cueadmin host lock|unlock --nimby --source night-render [--kill-frames]`, with pycue `opencue.api.lockHosts`/`unlockHosts`. **It operates on admin locks, not on RQD's NIMBY_LOCKED state**, so it complements rather than replaces our idle NIMBY_LOCKED auto-unlock. Relevance **H** as a model and API for lab evening/morning scheduling. Unreleased (1.39).

---

## 8. Host management, limits, allocations

| PR | Commit | Date | Tag | Change | Rel. |
|---|---|---|---|---|---|
| #2340 | c723a234 | 2026-05-18 | v1.34.22 | "Take Ownership" for hosts owned by another user (pycue/CueGUI) | L |
| #2480 | 9551bc56 | 2026-07-09 | v1.34.22 | cueadmin lock-state filter and idle sort | L |
| #2520 | d65b24a3 | 2026-09-09 | v1.34.22 | **Host-based limits plus external license reporting**: FRAME/HOST types, ENFORCED/ADVISORY/DISABLED, soft value, `LimitInterface.ReportUsage` from an external reporter (license server), holds, bindings, exit-status failure rule plus delay. V49 | M: Arnold/Maya license gating in the lab |
| #2514 | b8bd6402 | 2026-09-09 | v1.34.22 | Undefined limits in a spec are rejected | M |
| #2529 | 833a9b39 | 2026-09-11 | v1.34.22 | Restart RQD now / when idle host RPCs | M |
| #2612 | d6726f20 | 2026-10-14 | v1.37.0 | Lock/unlock no longer holds the host row lock during the RQD RPC | M |
| #2641 | 3e3bc915 | 2026-11-18 | master | Bulk LockHosts/UnlockHosts, NimbyFilter in HostSearchCriteria, Prometheus counters | **H** |
| #2642 | 8fd39e8e | 2026-11-17 | master | **cueadmin rewritten in Rust** (subcommands); Python cueadmin deprecated | M |
| Allocations | — | — | — | No allocation API changes. `FacilityInterface.GetAllocations` is still unimplemented; use `AllocationInterface.GetAll` | — |

---

## 9. Auth and authz anywhere

- **Cuebot gRPC:** no authentication, authorization or TLS was added anywhere in the range (no TLS or auth code in `cuebot/src/main/java`). Maestro's completion relay explicitly reuses the "plaintext, unauthenticated" report plane.
- **REST gateway:** unchanged HS256 shared secret. Swagger UI is unauthenticated by default (#2511).
- **CueWeb:** next-auth (Okta/Google/LDAP), optional group gate, audit trail (§1).
- **SECURITY.md:** CRA stewardship statement (#2528, d8c0406f, v1.34.22). No new advisories in the repo.

---

## 10. Logging, metrics and monitoring

| PR | Commit | Date | Tag | Change | Rel. |
|---|---|---|---|---|---|
| #2086 | 5b8b02df | 2025-12-15 | v1.19.0 | **Event-driven monitoring stack**: Cuebot `KafkaEventPublisher` (`monitoring.kafka.enabled=false` default), Elasticsearch indexer (`monitoring.elasticsearch.enabled=false`), `monitoring.proto` (events plus a history RPC interface that returns UNIMPLEMENTED), Grafana dashboards, more Prometheus metrics. Adds kafka-clients 3.4, spring-kafka 2.9, elasticsearch-java 8.8 to Cuebot | M: opt-in; heavy (Kafka, ZooKeeper, ES, Kibana) for a lab |
| #2166, #2175, #2208 | bda23e25, b5f90c1a, bfd92f2a | 2026-01 to 2026-03 | v1.19.0 | Unified docker-compose with profiles (core, web, monitoring, all): Prometheus v3.9.1, Grafana 12.3.5, Loki 3.6.0, postgres-exporter, Kafka, ES/Kibana 9.3 | M: ready-made Prometheus and Grafana for Cuebot `/metrics` |
| #2179 | 35080d94 | 2026-02-23 | v1.19.0 | Removed the unmaintained CentOS7 prometheus exporter (the old `opencue/cuebot` metrics come from Cuebot's own endpoint) | L |
| #2394, #2579, #2584, #2600, #2608, #2641 | — | 2026 | various | New metrics: stranded cores, frame_history queue depth/age, Maestro gauges, completion queue, bulk lock counters | L/M |
| #2447, #2459 | 92f7ba76, 7f22324c | 2026-06 | v1.34.22 | CueWeb Loki log backend; per-user Prometheus usage | M |
| #2667 | 3f9661c6 | 2026-12-02 | master | Logged WARN summaries for dropped host reports and kills | M |
| Sentry | #2242, #2250 | 2026-04 | v1.19.0 | Sentry tracing in the (removed) scheduler | L |

---

## 11. DCC integrations and submission libraries

- **cuesubmit/ and plugins/ (Maya, Blender and others):** **no functional changes** since base. The only commits are license metadata (#2039) and CI (#2655). Arnold and Maya handling is unchanged upstream.
- **pyoutline:** #2073 (layer module cleanup), #2193 (outline modules via env var), #2517 then #2556 (config overridable by env vars), #2509 (compact frame range, V48), #2215 (pycuerun entry point), docs #2212. Relevance L/M: only matters if we generate specs via pyoutline. Ours is TS.
- **pycue:** #2072 removed `six` and unpinned PyYAML; #2146; #2248 (external facility); #2427 (Department wrapper); new API `lockHosts`/`unlockHosts` (master), `Layer.setStartAfter`, `setDispatchOrder`.
- **CueWeb CueSubmit** (#2373) builds Maya/Nuke/Blender/Shell command lines in TS (ported from `cuesubmit/Submission.py`). It is a direct comparison point for our submitter.
- **Arnold/RLM:** nothing upstream. #2501 (log-regex exit status) plus #2502 (layer delay) plus #2520 (license limits) together form the upstream "license failure" story.

---

## 12. Docker, deploy and packaging

| PR | Commit | Date | Tag | Change | Rel. |
|---|---|---|---|---|---|
| #2074, #2527 | fe9610bf, 3de66dd9 | 2025-11, 2026-09 | v1.19.0 / v1.34.22 | Cuebot runtime image `openjdk:18-ea-18-slim-bullseye`, then `eclipse-temurin:17-jdk-noble`. Build: gradle 7.6.4-jdk17; **source and target still Java 11** | M |
| #2149, #2145 | — | 2026-01 | v1.19.0 | Rust packaging tweaks; Rust toolchain compatibility 1.87; RQD Dockerfile uses rust:1.88 | L |
| #2165 | 5e5914b9 | 2026-04-02 | v1.19.0 | CI builds and publishes **Windows `openrqd.exe`** | **H** |
| #2227 | 487a92bb | 2026-04-02 | v1.19.0 | Docker stack and release pipeline use Rust RQD | M |
| #2558, #2586 | 4eba5bed, 997e2f4d | 2026-09/10 | v1.34.22 | cueweb and rest-gateway images; **published from v1.37.0** | M: could replace our gateway build |
| #2571 | 691c11ad | 2026-09-29 | v1.37.0 | Forced patch version for packages | L |
| #2575, #2648, #2649, #2655, #2661, #2663 | — | 2026-10/11 | v1.37.0 / master | CI overhaul: Ubuntu 24.04 runners, change-aware PR checks, release-from-green-master | L |
| #2103, #2130, #2137 | — | 2025-12 | v1.19.0 | Sandbox with cueweb and gateway, docs Docker | L |

There are no Windows installers (MSI). Windows Rust RQD is a bare exe; Python packages come from PyPI.

---

## 13. Security fixes and dependency bumps (CVE-related)

| Item | PR | Commit | Tag | Note |
|---|---|---|---|---|
| Next.js CVE-2026-44578 (WebSocket SSRF) | #2332 | 6605da16 | v1.34.22 | Next to 15.5.18, later 15.5.22 (#2494), 16.3.x (#2499, #2526), 16.4.0 (#2601), ^16.4.6 (#2646, master) |
| Next 14.2.35 | #2109 | 9737ec56 | v1.19.0 | Dec 2025 Next advisories |
| All high/critical npm vulns | #2346 | 80ea035c | v1.34.22 | |
| Node 24.22.1 LTS (October 2026 Node security release) | #2633 | f14888e8 | master | `engines: ^22.23.4 or ^24.22.1 or ^26.12.1` |
| next-auth 4.24.12 then 4.24.15 | #2068, #2492 | 016ea067, af04194f | v1.19.0 / v1.34.22 | |
| jws 3.2.3 (HMAC verification advisory) | #2094 | 6d381df9 | v1.19.0 | Relevant if we use `jsonwebtoken` (depends on jws) |
| js-yaml, glob, form-data, ws, fast-uri, brace-expansion, nanoid, postcss, sharp, browserslist, @babel/core | many dependabot PRs | — | v1.19.0 to v1.37.0 | routine |
| rustls 0.23.45 | #2587 | d12eea37 | v1.37.0 | Rust RQD |
| Go 1.25 then 1.27 plus pinned go.mod | #2259, #2572 | | v1.34.22 | gateway |
| Docs gems (faraday, uri, concurrent-ruby) | — | — | — | docs only |

We should cross-check our own `package.json` (Next, next-auth, jsonwebtoken/jws, ws, form-data) against these. Same ecosystem.

---

## 14. Breaking or upgrade-impacting changes

| Area | Change | Where | Impact on us |
|---|---|---|---|
| Proto | `DepartmentInterface.SetMangedCores` renamed `SetManagedCores` (only rename or removal found; all other proto changes additive: new RPCs, fields, enums, `monitoring.proto`, `limit.proto` growth) | #2427 7bd93cb7, v1.34.22 | L |
| Proto | rqd.proto RestartRqdNow/Idle un-deprecated; Python RQD answers UNIMPLEMENTED | #2529 | M |
| Behaviour | Job `max_retries` >1 now honoured (was forced to 1) | #2613, v1.37.0 | **H**: more auto-retries after upgrade |
| Behaviour | NIMBY-killed frames always retried | #2169, v1.19.0 | M |
| Behaviour | Unconfirmed orphan frames become **DEAD** rather than WAITING | #2473, v1.34.22 | **H** for flaky hosts |
| Behaviour | Retry of a running frame waits for kill confirmation (can be deferred) | #2506-era, #2665 | M: our retry UI feedback |
| Behaviour | frame_history lags up to 5 min | #2579, v1.37.0 | **H**: our history views and deletes |
| Behaviour | Undefined limits in a job spec are rejected | #2514 | M |
| DB | V49 needs unique limit names (fails otherwise); V48 rewrites the layer table; V50/V52 indexes should be built CONCURRENTLY on big DBs | | M |
| DB | Postgres: compose uses 15.1 (unchanged); V49 MATERIALIZED needs ≥12 (runtime-detected); V52 relies on PG11+ fast defaults; CI sim on PG16 | | L if we're on 15 |
| Python | **`requires-python >=3.9`** for pycue, rqd, cuenimby, proto, etc. (was >3.7; v1.37.0 still says >3.7) | #2655 81daf421, **master-only** | M: lab Python version |
| Java | Unchanged: Java 11 source and target, JDK 17 build and runtime | | L |
| Python RQD | **Deprecated**; features stop at the Python RQD feature set | #2227 | **H**: strategic |
| CueNIMBY | pystray to PySide6/Qt dependency change | #2061 | **H** for tray packaging |
| cueadmin | Python cueadmin deprecated in favour of Rust | #2642 (master) | L |
| Rust scheduler | Added (v1.19) and removed (v1.34) | #2104, #2533 | none: never adopt |
| Gateway | Swagger UI unauthenticated by default | #2511 | M: set `SWAGGER_ENABLED=false` |
