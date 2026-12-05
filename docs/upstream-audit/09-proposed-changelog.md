# Proposed modernization changelog

> **Every entry below is a PROPOSAL. None of it has been implemented.** This is the changelog we
> could publish if the roadmap in `10-roadmap-backlog.md` were delivered. Each entry cites its
> backlog ID. Behaviour that already exists today is listed separately at the end, as a baseline.

## [Proposed] CueSubmit Web 1.0.0 / UIW render farm on OpenCue 1.37

### Added

- Nightly backups of the Cuebot database and the CueSubmit Web database, with retention and a
  tested restore procedure (B-04).
- `ops/` folder with sanitised service definitions: REST gateway compose with a pinned upstream
  image, Cuebot systemd unit, p4 sync service and its source, environment templates (B-06).
- Continuous integration: lint, typecheck, production build, unit tests, `npm audit` gate (B-08).
- Unit tests for the job-spec builder, permissions, path resolution and archived-frame state
  derivation (B-09).
- API contract tests against a staging OpenCue stack, in Docker compose (C-07).
- Audit log of user actions: submit, kill, retry, eat, lock, unlock, deploy (W-05).
- "Retry unsuccessful frames" action (dead plus eaten frames) in the job drawer (W-09, upstream #2665).
- Optional AD/LDAP sign-in, keeping CueSubmit roles (W-10).
- `uiw-cuenimby`, a separately versioned add-on package for activity-based workstation locking (L-02).

### Improved

- Lab hosts get every upstream reliability fix since v1.13.8: no double-booking, safe orphan
  handling, dependency recovery, subscription recalculation (C-08, upstream #2441/#2506/#2508/#2510,
  #2219, #2134).
- Frames interrupted by a student sitting down no longer use up retries (C-08, upstream #2169).
- Job and host pages pause polling in background tabs, avoid overlapping requests and time out
  slow gateway calls (W-03).
- Completed-jobs view queries faster: the history aggregate is filtered before it's joined (W-04).
- Frame previews have bounded conversion time, a concurrency limit and cache cleanup (B-11).
- One shared host data service replaces five separate host lookups (W-06).

### Changed

- OpenCue server and lab clients upgraded from v1.13.8 to **v1.37.0** (C-08).
- Job `maxretries` is set deliberately and enforced by Cuebot (upstream #2613). The default for
  student jobs is set to 2 (C-04).
- Semester metadata moved from a hand-made table in Cuebot's database into CueSubmit Web's own
  database (W-07).
- Show rename and delete go through OpenCue APIs or a documented maintenance script instead of
  direct SQL. End-of-semester rollover uses `ShowInterface.Archive` (W-07).
- Lab client updates install pinned packages from a wheelhouse instead of copying files into
  site-packages (L-03).
- The REST gateway runs from the published upstream image at a pinned tag, bound to localhost
  (B-06, C-08).
- The vendored upstream source tree is removed. The upstream version is pinned and documented (L-06).

### Fixed

- "Unlock idle hosts" no longer releases workstations that CueNIMBY locked for a present student
  (B-05). Later, it moves to source-tagged locks (L-05, upstream #2641).
- Archived frames killed by a host lock (exit code 305) show as requeued, not DEAD (C-03).
- Show deletion clears Cuebot's batched history queue (C-02).
- Database pool errors no longer crash the web process (W-08).
- The operations docs match actual behaviour (auto-unlock, publish lists) (B-12).
- The CueNIMBY hostname mismatch is fixed upstream (L-04).

### Security

- Rotated every shared credential that had been committed to the repository, and removed them
  from scripts (B-01).
- Server-side ownership enforcement for job actions (B-02).
- Authentication and role checks on the Perforce sync endpoint; the helper service bound to
  localhost (B-03).
- Server-side validation and escaping of all job-submission input (B-07).
- Normalised, allow-listed file-system access for browse, preview and frame preview (B-07).
- Next.js and React upgraded past published advisories; Node LTS base image pinned by digest (B-10).
- Session re-validation, login rate limiting, a fail-closed session secret (W-01).
- TLS for the web UI, with Secure cookies (W-02).
- Least-privilege roles: students get status updates only in production tracking; client
  deployment is admin-only (W-01).
- Gateway: rotated JWT secret, short-lived tokens, Swagger UI disabled (B-01, C-06).
- An explicit policy for what students may run on lab machines, with command templates and
  tag allow-lists (W-11).

### Infrastructure

- Staging OpenCue stack for upgrade rehearsal (C-07).
- Pinned lab-client wheelhouse with checksums. Binaries moved out of git into release assets (L-03, L-07).
- Rust RQD pilot in one lab room (L-08).

### Deprecated

- Python RQD on lab machines (upstream deprecated it in v1.19.0). It gets replaced room by room
  if the Rust RQD pilot succeeds (L-08).
- Direct SQL access beyond the read-only history adapter (W-07).

### Removed

- Offline and mock mode, and the mock fallback for allocations (W-12).
- `host_metadata` table and routes; one-shot `/api/migrate-subscriptions` route (W-12).
- Unused `xlsx` dependency (B-10).
- Obsolete lab tools and configs: `uiw3d_tools/`, old `config/`, duplicate NSSM binaries, unused
  `rqnimby.py` payload (L-06).

### Migration and compatibility

- Cuebot database migrations V35 to V53 run during the upgrade window. Take a full `pg_dump` first.
  V49 fails if duplicate limit names exist (check beforehand). Build the V50/V52 indexes concurrently
  if the database is large (C-08).
- All 36 gateway RPCs used by CueSubmit Web are unchanged. Behaviour changes are handled by
  C-01 to C-06.
- Lab machines need a one-time reinstall with the pinned wheelhouse. Room-by-room rollout, with the
  previous wheels kept for rollback (L-03).
- `show_metadata` gets copied into the app database before the upgrade, and the Cuebot table is
  dropped afterwards (W-07).

---

## Baseline: what already exists today (not proposed)

These are verified in the current code. Listed so they aren't mistaken for proposals: web Arnold
submission with auto-versioning; Perforce sync button; active and completed job views with real
frame counts from history; frame drawer with retry, eat, kill, pause; integrated `.rqlog` viewer;
frame previews including EXR, TIFF and DPX through ffmpeg; archived-job previews from log headers;
room-grouped hosts with tag-derived IDs; per-room unlock; show management with semesters and
automatic dispatch limits; production tracking; local users with three roles; the client
deploy, diagnose and update flow; the lab installer; CueNIMBY activity locking.
