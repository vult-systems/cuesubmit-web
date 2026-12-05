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
- [ ] Exact fork point of vendored snapshot
- [ ] Upstream change catalogue (since 95d93c2e)
- [ ] Security and technical debt audit of `src/`, `scripts/`
- [ ] Deployment tooling, CueNIMBY and API contract compatibility
- [ ] Deliverables written
- [ ] Final review
