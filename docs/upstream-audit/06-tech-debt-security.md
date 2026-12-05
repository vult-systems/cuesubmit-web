# Technical debt and security report

> **Disclosure note.** `vult-systems/cuesubmit-web` is a **public** GitHub repository. This public
> report describes security findings by category, severity and remediation only. The full write-up
> (file and line evidence, exploit scenarios, credential locations) is held **locally** in
> `docs/upstream-audit/private/`. That folder is excluded through `.git/info/exclude` and was never
> committed. Move it to a private channel (a private repository, or GitHub private vulnerability
> reporting) once fixes are scheduled. If you prefer, make this repository private first.

Method: every API route and library file was read by an audit pass. The highest findings were
then re-checked by hand. `npm audit` was run against the registry. No requests were sent to the
running system, and nothing was changed.

Severity: **Critical** = exploitable now with serious impact, act within days. **High** = significant
impact, fix in the next change. **Medium** = fix in the next phase. **Low / Info** = hygiene.

## 1. Security findings (public summary)

| ID | Severity | Category | Summary | Remediation | Verified |
| --- | --- | --- | --- | --- | --- |
| SEC-01 | **Critical** | Credential exposure | Shared credentials (the lab workstation admin account, file-share access, a service token) are committed in tracked deployment scripts and one API route. The repository is public, so treat them as compromised. | **Rotate every affected credential now.** Remove them from the scripts (prompt for them, or read from a protected file or the environment). Consider history rewriting only *after* rotation; rotation is what actually protects you. Move the repository to private if that suits the institution. | Yes, by hand |
| SEC-02 | **High** | Authorisation | Role checks exist, but some endpoints that act on user-owned resources don't check ownership. | Enforce ownership server-side on every job action. Add regression tests. | Yes, by hand |
| SEC-03 | **High** | Missing authentication | One internal integration endpoint can be called without a session, and the helper service behind it listens beyond localhost. | Require a session and a manager role. Bind the helper to localhost. Compare tokens in constant time. Keep secrets in the environment. | Yes, by hand |
| SEC-04 | **High** (policy) | Workload trust | Job submission passes free-form commands, tags and environment through to lab workstations, where they run under the RQD service account. This is inherent to render farms, but here it's open to every student account. | Decide the policy explicitly. Recommended: commands built server-side from templates, an allow-list for tags and services, and a low-privilege RQD service account. | Code yes; account privileges unverified |
| SEC-05 | Medium | Input validation | Some job-spec fields are interpolated without validation or escaping. | Server-side schema validation (zod), numeric coercion and clamping, escaping of every field. | Yes, by hand |
| SEC-06 | Medium | File-system access | The file browse and preview endpoints check paths by prefix without normalising them first. | One shared resolver: `path.resolve` plus `realpath` plus a base-directory check. Generic error messages. | Yes, by hand |
| SEC-07 | Medium | Sessions and login | Sessions trust the role in the cookie for 7 days. No login rate limiting. Usernames can be enumerated by timing. Weak password rules. An insecure fallback secret applies if configuration is missing. | Re-validate the user on each request (or use a session version). Add a rate limiter. Compare against a dummy hash for unknown users. Fail closed without a secret. | Yes |
| SEC-08 | Medium | Transport | The app is served over plain HTTP on the campus network, and cookies aren't Secure by default. | TLS reverse proxy, then `USE_HTTPS=true`, HSTS. | Configuration yes |
| SEC-09 | Medium | Dependencies | `next@16.0.10` is affected by later published advisories, some critical (image optimiser). The Node 20 base image is end-of-life. Not affected by React2Shell (CVE-2025-55182) or the December 2025 follow-ups. | Upgrade `next` to 16.5 or later, `react` and `react-dom` to 19.2.3 or later, and the base image to a current Node LTS pinned by digest. Remove the unused `xlsx` package (CVE-2023-30533, CVE-2024-22363). | Versions yes; exploit preconditions not checked |
| SEC-10 | Medium | Least privilege | Students can run destructive production-tracking operations, and managers can run one-shot migration and fleet deployment actions. | Re-scope permissions: students get status updates only; deploy is admin-only; delete the migration route. | Yes |
| SEC-11 | Low | Supply chain for lab updates | Deployment payloads live in a tree that the Perforce sync also writes, and nothing verifies their integrity. | Move payloads out of the synced tree. Verify checksums before running. | Partially (Perforce ACLs unknown) |
| SEC-12 | Low | Gateway | One shared JWT secret gives full farm control, tokens last 24 h, and the port may be reachable from the LAN. Upstream's newer gateway enables an unauthenticated Swagger UI by default. | Rotate the secret (already pending), use short-lived tokens, bind to localhost or firewall it, `SWAGGER_ENABLED=false` on upgrade. | Partially |
| SEC-13 | Low | Information leaks | Raw error messages and Java stack details are returned to clients. Full job specs are logged. | Generic errors with a correlation ID. Remove debug logging. | Yes |
| SEC-14 | Low | Media processing | ffmpeg runs on student-supplied files with no timeout or concurrency limit, and its cache is unbounded. | `execFile` timeout, a semaphore, cache pruning, a pinned ffmpeg version. | Yes |
| SEC-15 | Info | Headers | No CSP or security headers, no middleware guard. Every route except one checks authentication itself (CSRF risk is low: JSON bodies and `SameSite=Lax`). | Add security headers and an `/api` guard as defence in depth. | Yes |

Positive findings: every SQL query (PostgreSQL and SQLite) is parameterised. ffmpeg runs through
`execFile` with no shell. No SSRF paths. The container runs as a non-root user. No secrets in
Docker build arguments. Not affected by React2Shell.

Upstream security work worth noting: upstream hasn't added authentication or TLS between the web
tier and Cuebot (`appendix-upstream-changes.md`, section 2). The web-tier controls above are
therefore *our* responsibility whichever backend version we run.

## 2. Reliability and technical debt

| ID | Severity | Area | Finding | Evidence | Remediation |
| --- | --- | --- | --- | --- | --- |
| DEBT-01 | High | Operations | **No backups or disaster recovery.** No `pg_dump` of Cuebot's DB. The app's SQLite exists only in a Docker volume plus an occasional copy on a laptop. Server unit files, gateway arguments and the p4 listener aren't in git. | `docs/admin-operations.md`, `scripts/sync-db.js` | Nightly dumps with retention, an `ops/` folder in git, a restore drill. |
| DEBT-02 | High | Correctness | Auto-unlock releases CueNIMBY activity locks on idle hosts, which takes machines students are using. The docs describe the opposite behaviour and a timer that doesn't exist. | `api/admin/hosts/auto-unlock/route.ts:84-89`, `cuenimby/monitor.py:240`, `docs/admin-operations.md` | Exclude plain `LOCKED` from the non-force path now. Use source-tagged locks after the upgrade. |
| DEBT-03 | High | Packaging | CueNIMBY and RQD patches reach clients by overwriting files inside installed packages. Any reinstall or upgrade silently drops them. The wheels have no build script. Installs pull unpinned dependencies from PyPI. | `UPDATE.bat:87,100`, `INSTALL.bat` | A pinned wheelhouse, a separate `uiw-cuenimby` package (`05`, L1/L4). |
| DEBT-04 | High | Quality | **No tests and no CI.** `npm test` is a no-op, and `.github/` doesn't exist. | `package.json` | Minimal CI: lint, typecheck, build, unit tests (spec-builder, permissions, path resolver, archived-state derivation). |
| DEBT-05 | Medium | Coupling | The app **writes** to Cuebot's database (show rename, force delete, custom `show_metadata` table), bypassing Cuebot caches, with no migration tracking. | `src/lib/opencue/database.ts` | Gateway calls, or our own DB (`05`, W11). |
| DEBT-06 | Medium | Load | Jobs (10 s) and Hosts (15 s) polling don't pause in hidden tabs and don't prevent overlapping requests. Gateway calls have no timeout. The completed-jobs query aggregates all of `frame_history` on every poll. `GetHosts` is called separately by five routes. | `jobs/page.tsx:214`, `hosts/page.tsx:211`, `gateway-client.ts`, `database.ts:345-351` | Visibility-aware polling, an `AbortSignal.timeout`, a cached host service, a pre-filtered aggregate. |
| DEBT-07 | Medium | Resources | Two PostgreSQL pools, neither with an `error` handler, so a DB restart can crash the process. A client leaks on one error path. The preview cache is unbounded. A table-initialisation race runs on start-up. | `database.ts:5`, `output-dir/route.ts:7`, `db/index.ts:20` | One pool with `pool.on('error')`, `finally` releases, awaited initialisation. |
| DEBT-08 | Medium | Duplication | Path mapping is copied three times. Host extraction is copied five times. Job XML is built in two places. JWT minting is copied into three scripts. | `files/*`, `api/hosts*`, `admin/deploy/route.ts`, `scripts/*` | Shared modules (`lib/paths`, `lib/hosts`, `lib/spec`). |
| DEBT-09 | Medium | Validation | No server-side schema validation anywhere. Zod is used only in the browser. | `src/app/api/**` | A zod schema per route. |
| DEBT-10 | Medium | Silent failures | Fallbacks to mock data, swallowed errors (allocations, shows, metadata, publish), and a fail-open `CUEWEB_MODE` default. | `config.ts`, `allocations/route.ts:47-51` | Remove mock fallbacks. Fail closed. |
| DEBT-11 | Low | Hardcoding | IP addresses, the license-server host, a service-account profile path and an academic-year path (`Thesis_25-26`) are in tracked code. | `admin/deploy/route.ts`, `submit/route.ts`, `production/*`, `scripts/*` | Move them to the environment or configuration. |
| DEBT-12 | Low | Dead code | Offline mode, `host_metadata`, unused permission helpers, `verifyJWTToken`, one-shot scripts and routes, the vendored upstream tree, `uiw3d_tools`, duplicate NSSM and config directories. | `05` | Remove (`05`, Drop list). |
| DEBT-13 | Low | Docs drift | Several operations docs are stale (auto-unlock timer, publish file lists, `show_metadata` column name). | `docs/admin-operations.md`, `docs/project-status.md` | Fix the docs alongside each change. |
| DEBT-14 | Low | Upgrade hazard | On a v1.37 or later Cuebot: retry clamp 1 to 16, V51 batched history lag, exit code 305, HTTP 404 instead of 500 for missing jobs. | `04-architecture.md` section 4 | Handle these in the compatibility work (Phase 2). |
| DEBT-15 | Low | Lab scripts | The scheduled restart breaks when it crosses midnight. `taskkill /IM pythonw.exe` kills every Python GUI app on the machine. Installing silently falls back to LocalSystem. | private deployment notes | Fix in L5/L6. |

## 3. Prioritised remediation

1. **This week:** SEC-01 (rotate credentials), SEC-03, SEC-02, DEBT-02, DEBT-01 (start backups).
2. **Next change set:** SEC-05, SEC-06, SEC-09 (dependency upgrade), SEC-07, SEC-10, DEBT-04
   (CI skeleton).
3. **Next phase:** SEC-04 policy, SEC-08 TLS, DEBT-03 packaging, DEBT-05, DEBT-06 to DEBT-10.

These map to the backlog in `10-roadmap-backlog.md`.
