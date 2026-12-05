# Architectural reconciliation strategies

## The premise has changed

The four strategies in the brief assume a deeply modified OpenCue fork. The divergence report
(`02`) shows that isn't the case. Cuebot, the gateway, the schema, pycue and RQD are unmodified
v1.13.8. The only upstream code we patched is CueNIMBY, 7 files. So "merging upstream" is not
the hard part. The real questions are:

1. How do we upgrade stock components safely, given our app's direct DB coupling and the
   file-overwrite client patching?
2. Where should our custom code live, so the next upgrade is a version bump?

Each strategy is evaluated with that in mind.

## Strategy A: incremental upstream integration (keep the current repo shape)

Keep the vendored `opencue/` snapshot, cherry-pick upstream fixes into it, and keep copying patched
files to clients.

| Criterion | Assessment |
| --- | --- |
| Complexity | Looks low, but it's actually awkward: the snapshot has no git history, so every cherry-pick is a manual diff. The server components don't even run from the snapshot (Cuebot is a jar, the gateway an image), so integrating into it achieves nothing for them. |
| Feature preservation | Full |
| API compatibility | Unchanged until we upgrade, which we'd still have to do |
| Migration | None now, deferred |
| Disruption | Minimal |
| Regression risk | Low short term, rising: every upstream release widens the gap |
| Maintenance burden | **High.** We'd be maintaining a copy we don't run. |
| Future upgrades | Poor |
| Testing | Ad hoc |
| Rollback | Easy |
| Production impact | None now; growing exposure to fixed upstream bugs (retry clamp, double booking) |

**Verdict: reject** as a long-term strategy. It optimises for something we don't have (a patched core).

## Strategy B: full upstream reconciliation (rebase the fork onto current upstream)

Bring the vendored tree up to upstream `master` or v1.37.0 and re-apply our patches inside it.

| Criterion | Assessment |
| --- | --- |
| Complexity | Medium: replacing the snapshot is trivial; re-applying the CueNIMBY patch onto upstream's rewritten tray (PySide6, #2061) is the real work |
| Feature preservation | Full, if the CueNIMBY port succeeds |
| API compatibility | Good (see `04`, section 4) |
| Migration | DB migrations V35 to V53, client reinstall |
| Disruption | One maintenance window |
| Regression risk | Medium |
| Maintenance burden | Still medium: we'd keep a 1,572-file copy that only 8 files of are used |
| Future upgrades | Better than A, but each one repeats the snapshot swap and patch re-apply |
| Testing | Needs a staging stack |
| Rollback | DB restore plus the old jar and wheels |
| Production impact | Gains all upstream fixes |

**Verdict:** the right *upgrade content*, the wrong *repository shape*.

## Strategy C: upstream backend with our custom front end

Run upstream Cuebot, gateway and RQD as **pinned, unmodified releases**. Keep CueSubmit Web as a
separate application talking to the public API plus an isolated read-only history adapter. Ship
our CueNIMBY changes as an add-on package (or upstream them). Keep the lab tooling as our own
client installer.

| Criterion | Assessment |
| --- | --- |
| Complexity | Medium: compatibility fixes (small), removing DB writes, CueNIMBY packaging, `ops/` folder |
| Feature preservation | **Full.** Every front-end feature maps to the public API, except history, which uses the read-only adapter (verified in `04`). |
| API compatibility | All 36 RPCs unchanged. Six small behaviour adjustments (`04`, section 4). |
| Migration | Cuebot DB migrations V35 to V53 (upstream-managed). Move `show_metadata` into our DB. Client reinstall with a pinned wheelhouse. |
| Disruption | One server maintenance window (best between semesters) plus a room-by-room client rollout |
| Regression risk | Medium for the first upgrade, low afterwards |
| Maintenance burden | **Lowest.** Our code is our product; upstream is a dependency with a version number. |
| Future upgrades | **Good:** bump versions, run the compatibility test suite, deploy |
| Testing | Needs a staging stack (Docker compose: Postgres, Cuebot, gateway, one RQD) and API contract tests |
| Rollback | Clean: pinned versions, a pre-upgrade `pg_dump`, old wheels kept in the wheelhouse |
| Production impact | Gains the upstream reliability fixes; our UX is unchanged |

**Verdict: recommended target.**

## Strategy D: fresh upstream foundation (adopt OpenCueWeb, port our features into it)

Start from upstream v1.37.0 **including OpenCueWeb** as the front end, and port our features into it
as plugins or forks.

| Criterion | Assessment |
| --- | --- |
| Complexity | **High:** re-implement the Arnold submitter, previews (including EXR), archived views, production tracking, semester shows, Perforce sync, deploy and diagnose, room-grouped hosts and per-job ownership inside another fast-moving codebase |
| Feature preservation | At risk; UX changes for students |
| API compatibility | n/a |
| Migration | Users, production data, workflows |
| Disruption | High (retraining, two systems in parallel) |
| Regression risk | High |
| Maintenance burden | Medium-High: we'd fork OpenCueWeb, which ships large PRs every few weeks |
| Future upgrades | Merge conflicts with an active UI codebase |
| Rollback | Run the old app in parallel |
| Production impact | Negative for at least one semester |

**Verdict: reject** for now. Re-evaluate yearly. If OpenCueWeb gains per-job authorisation and a
stable plugin API, some admin screens (allocations, limits, subscriptions) could be delegated to
it, running alongside our app for staff.

## Recommendation: C, delivered with B's upgrade content (a hybrid)

1. **Phase 0–1 (now):** fix security and correctness issues in our app, add backups and CI, put
   operations in git, take credentials out of scripts. No change to OpenCue versions.
2. **Phase 2 (staging, then a between-semesters window):** make our app compatible with v1.37.0
   (six items), stand up a staging stack, then upgrade the server to v1.37.0 (Cuebot jar plus
   migrations, gateway image) and clients to RQD 1.37 Python wheels from a pinned wheelhouse, with
   `uiw-cuenimby` as a separate package.
3. **Phase 3:** remove the vendored `opencue/` tree, upstream the CueNIMBY hostname fix and
   propose activity mode, adopt #2641 source-tagged locks when they're released, pilot Rust RQD on
   a few lab machines.
4. **Steady state:** track upstream releases (not `master`) about twice a year, with the
   compatibility suite as the gate.

Why this beats the alternatives: it preserves 100% of the student and staff workflow, removes
the only real fork (CueNIMBY), turns upgrades into version bumps, and puts effort into the risks
that actually exist today (security, backups, packaging) rather than a merge we don't need.
