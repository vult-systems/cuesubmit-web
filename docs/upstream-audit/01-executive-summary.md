# Executive summary: OpenCue upstream reconciliation audit

Audit date: 2026-12-04. Compared: this repository (`master` `1b0a926`) and upstream OpenCue
(latest release `v1.37.0`, 2026-10-20; `master` `aaf8908f`, 2026-12-04).

## Where we stand

**We're not running a deeply modified OpenCue fork.** We run **stock OpenCue v1.13.8**
(October 2025) on the server and lab machines. On top of it sits our own product: **CueSubmit Web**,
an independent 18.7k-line Next.js application that talks to OpenCue through the upstream REST
gateway, plus read-only history queries against Cuebot's database. The only upstream code we
patched is **CueNIMBY** (7 files, activity-based locking). The rest of `opencue/` is a vendored
reference copy, and 8 of its 1,572 files are actually used. Upstream has moved on 319 commits
and 14 months, to version 1.40 on `master`.

That's a strong position. Modernisation means upgrading stock components and keeping our app
compatible, not untangling a fork.

## Answers to the nine questions

1. **How far have we diverged?** In the core, not at all. It's unmodified, just 14 months old.
   The divergence is our own web app (unique, independent), a small CueNIMBY patch, and Windows
   lab packaging. See `02`.
2. **What do we have that upstream doesn't?**
   - a student-proof Arnold submitter with Perforce sync;
   - completed and archived job views with correct frame counts (upstream has no history API);
   - rendered-frame previews, including EXR, TIFF and DPX;
   - production tracking;
   - semester-organised shows;
   - room-grouped lab host management;
   - workstation **activity locking** (CueNIMBY patch; upstream still can't do this for Windows
     service RQD);
   - remote client update and diagnose;
   - a lab installer.

   See `03` and `05`.
3. **What does upstream now provide that we're missing?**
   - correct retry limits (our version silently caps retries at 1);
   - double-booking and orphaned-frame fixes;
   - NIMBY kills that don't consume retries;
   - dependency self-healing;
   - published, pinned gateway images;
   - source-tagged bulk host locks (master);
   - Rust RQD with frame recovery and remote restart;
   - host-based licence limits;
   - LDAP login and an audit trail (in OpenCueWeb).

   See `07`.
4. **Which custom implementations are no longer necessary?**
   - offline and mock mode;
   - the mock allocation fallback;
   - the `host_metadata` store;
   - the one-shot subscription migration route;
   - our kill-on-lock (upstream `kill_running` is better);
   - the file-copy patching of client packages;
   - the vendored upstream tree and old lab tools.

   Most of our app remains necessary. Upstream OpenCueWeb overlaps it, but doesn't replace its
   workflows.
5. **What security, reliability and architecture improvements should we adopt?**
   - Most urgently, our own (`06`): shared credentials are committed to this **public** repository
     and must be rotated now, and there are authorisation gaps in some endpoints.
   - Backups: none exist today.
   - Tests and CI: none exist today.
   - A Next.js upgrade past published advisories.
   - The fix for the unlock bug that releases machines students are using.
   - From upstream: everything in v1.37.0.
6. **Can we keep our front end on a modern backend?** **Yes.** All 36 gateway calls we use exist
   unchanged in the newest upstream. No schema change touches the columns we read. Six small
   adjustments are needed (`04`, section 4). Only the history views go beyond the public API, and
   they can be isolated as a read-only adapter.
7. **How do we cut the maintenance burden?**
   - Run Cuebot, the gateway and RQD as **pinned, unmodified releases**.
   - Package CueNIMBY changes separately, and upstream the parts that fit.
   - Delete the vendored tree.
   - Stop writing to Cuebot's DB.
   - Put operations config in git.
   - Upgrades then become version bumps gated by a staging test.
8. **What would a modernised UIW render farm look like?** The target diagram is in `04`, section 3:
   - our UI behind TLS;
   - its own database for users, production and semester data;
   - a stock upstream gateway and Cuebot at a pinned release;
   - a read-only history adapter;
   - lab PCs installed from a pinned wheelhouse (later Rust `openrqd`) with a `uiw-cuenimby`
     add-on;
   - nightly backups;
   - everything reproducible from `ops/`.
9. **What next, in what order, and why?** See `10`:
   - **Phase 0 (this week):** rotate the exposed credentials, close the authorisation gaps, fix
     the unlock bug, start backups, record the server setup.
   - **Phase 1:** validation, dependency upgrades, CI and tests, remove DB writes.
   - **Phase 2 (between semesters):** compatibility changes, a staging stack, then upgrade to v1.37.0.
   - **Phase 3:** package and upstream CueNIMBY, adopt source-tagged locks when released, a Rust
     RQD pilot, remove the vendored tree.

   Exposure comes first because it hurts today regardless of version. The safety net comes
   before change.

## Recommended direction

**Strategy C, upstream backend with our custom front end, delivered with the upgrade content of
strategy B.** Reject both the "keep patching a vendored copy" path (A) and the "adopt OpenCueWeb
and port everything" path (D). Reasoning is in `08`.

## Primary risks

| Risk | Severity | Mitigation |
| --- | --- | --- |
| Credentials published in a public repository | Critical | Rotate now (B-01); consider making the repository private |
| No backups of the farm database or app data | High | B-04, before any upgrade |
| Students can affect each other's work through authorisation gaps | High | B-02, B-07 |
| Client patches lost silently on any reinstall | High | L-02, L-03 |
| Upgrade touches every lab PC and the production DB | Medium | Staging stack, pilot room, between-semester window, rehearsed rollback |
| Upstream features we want (#2641, #2665) are unreleased | Low | Wait for a tagged release; interim fix for unlock (B-05) |

## Verified, not verified

- **Verified:**
  - fork point (full-tree content diff);
  - patch set;
  - RPC and schema compatibility against upstream `aaf8908f`;
  - key upstream changes (re-checked by hand);
  - top security findings (re-checked by hand);
  - repository visibility (public).
- **Not verified:**
  - the running gateway version;
  - network exposure of ports 8448 and 5005;
  - lab service-account privileges and share ACLs;
  - Rust RQD NIMBY behaviour from a Windows service;
  - exploit preconditions of the Next.js advisories.

  No live system was contacted.
