# FH building migration (2026-12-04)

The labs moved from the AD building to FH. The server `ad-proforce` changed from 10.40.14.25 to **10.50.35.83** (SSH as `perforce`). By the end of the day, the first test job rendered and saved frames on both FH3060 test machines.

## Fixes

| Area | Fix | Where |
|---|---|---|
| Server IP | All configs moved to 10.50.35.83 (Cuebot, RQD, CueNimby, share paths) | PR #1 |
| Deploy files | Fixed stale file names in Docker and the publish list | PR #2 |
| Admin from UNC | `RUN-UPDATE.bat` / `RUN-INSTALL.bat` copy files to `%TEMP%`, then elevate (elevated sessions can't see the share) | PR #2 |
| RQD → Cuebot | `rqd.conf` uses `OVERRIDE_CUEBOT`; `POST-UPDATE.ps1` rewrites it on existing PCs | PR #2 |
| Service account | `.\csadmin` on every PC (no per-room accounts) | PR #2 |
| Rooms | Installer suggests the room from the hostname, `FH` added automatically, rooms FH3056–60, 3061, 3068, 3085; `/SILENT /ROOM:3060` | PR #3, #4 |
| Installer | Maya 2027 detected; Python 3.9 added to the machine PATH | PR #5 |
| Deploy page | Machine tags `FH3060-NN`; any building prefix accepted | PR #5 |
| AD cleanup | AD room code and labs.xlsx removed. In Cuebot: 112 DOWN AD hosts, 6 `local.ad###` allocations deleted; all shows use `local.general` | PR #6 (code); Cuebot changes made with an admin script |
| Allocation delete | `deleteAllocation` sends name and facility (Cuebot looks it up by those) | PR #6 |
| Submitter | Maya 2027 in the version list (default). It's a label only: frames run `Render` from the PC's PATH | PR #7 |
| Licensing | Every layer gets `ADSKFLEX_LICENSE_FILE`, `MAYA_LICENSE*`, `LOCALAPPDATA` (RQD passes only a few host variables to frames) | PR #8, #9 |

## Server-side changes (not in git)

- `/etc/systemd/system/cuebot.service`: `--log.frame-log-root.Windows` → `//10.50.35.83/RenderOutputRepo/OpenCue/Logs` (sudo).
- `~/cuesubmit-web/.env`: `FILE_SERVER_IP` and `NEXT_PUBLIC_FILE_SERVER_IP` → 10.50.35.83 (backup in `.env.bak-*`). The old value made the submitter build `\\10.40.14.25\...` job paths and broke the log viewer. `NEXT_PUBLIC_*` needs a rebuild.

## Lessons

- Jobs keep the paths they were submitted with: retrying frames won't pick up a fix. Resubmit.
- Exit 211, shown as "Signal 83", meant Maya couldn't open the scene path.
- Services see machine environment and PATH changes only after a reboot.

## Open items

- **Arnold watermark.** Maya 2027 is network-licensed from `27000@jabba.ad.uiwtx.edu`. Arnold 7.5 fails with `could not checkout a license for "arnold 20260615"`. Next step: run `kick.exe -licensecheck` on a lab PC. Likely `jabba` needs Arnold 2027 seats (IT).
- **Old scenes.** They reference `//10.40.14.25/...` and `S:/...`. A Maya `dirmap` on the lab PCs is proposed; what `S:` mapped to is still needed.
- **JWT secret.** The REST gateway secret was briefly pushed to the public repo; rotate it.
- **Rollout.** Add a third test machine, then deploy lab-wide with `RUN-INSTALL.bat`.
