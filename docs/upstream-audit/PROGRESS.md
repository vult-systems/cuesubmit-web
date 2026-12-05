# Upstream reconciliation audit: progress

Branch: `docs/upstream-audit` (docs only; no application code changes).
Started: 2026-12-04.

## Key facts established

- This repository is **not a fork of OpenCue core**. It is a separate Next.js 16 application
  (`src/`) that talks to an OpenCue installation through the upstream REST gateway (gRPC proxy)
  and through direct PostgreSQL reads, plus a vendored OpenCue snapshot (`opencue/`, 1,645 files,
  added in `0a1bbe3` on 2025-12-19) that carries UIW deployment tooling (`opencue/uiw3d_*`) and
  a modified CueNIMBY.
- Post-vendoring changes to upstream code in `opencue/`: CueNIMBY (7 files, +367/-159) and one
  comment in `rqd/rqconstants.py`. Cuebot, the REST gateway, proto and pycue are unmodified.
- Lab clients run wheels built from upstream commit `95d93c2e` (2025-10-08, version
  `1.13.42`), which sits after tag `v1.13.8`.
- Upstream `master` at audit time: `aaf8908f` (2026-12-04), VERSION 1.40. Latest tag
  `v1.37.0` (2026-10-20). 319 upstream commits after `95d93c2e`.
- Upstream clone for analysis lives in the session scratchpad, outside the repository.

## Status

- [x] Repository discovery
- [x] Exact fork point of vendored snapshot: upstream `95d93c2e` (content diff); `02-repository-divergence.md` written
- [x] Upstream change catalogue (since 95d93c2e): `appendix-upstream-changes.md`
- [x] Security and technical debt audit (detailed findings kept LOCAL in `private/`, because the repo is public)
- [x] Deployment tooling, CueNIMBY and API contract compatibility (details in `private/`)
- [x] Deliverables written (01 to 10, appendix, README)
- [x] Final review: consistency pass and a sensitive-content scan of the public docs

## Working notes (for resumption)

- Research agent notes are written to the session scratchpad (`notes-upstream.md`,
  `notes-security.md`, `notes-deploy-compat.md`). If the session is lost, re-run those three
  research passes: upstream changes since `95d93c2e`; security of `src/`; deployment and API compat.
- Planned deliverables: `README.md` (index), `01-executive-summary.md`, `02-repository-divergence.md`,
  `03-feature-matrix.md`, `04-architecture.md`, `05-custom-functionality.md`,
  `06-tech-debt-security.md`, `07-upstream-opportunities.md`, `08-strategies.md`,
  `09-proposed-changelog.md`, `10-roadmap-backlog.md`.
- Facts found: the web image bundles a deploy payload that `UPDATE.bat` xcopies over installed
  wheel files in `C:\Program Files\Python39\Lib\site-packages` (`UPDATE.bat:87,100`). Auto-unlock
  is button-triggered only (no timer, docs are stale), and it releases CueNIMBY activity locks
  (plain LOCKED) on idle hosts: a real bug.

## Open items for the owner

- Decide whether to make `vult-systems/cuesubmit-web` private, and rotate the exposed credentials
  (backlog B-01). The details are in the local-only `private/` folder.
- Confirm the unverified items listed in `01-executive-summary.md`.
- Approve which backlog items to file as GitHub issues (file security items privately).
