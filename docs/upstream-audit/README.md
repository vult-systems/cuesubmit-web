# OpenCue upstream reconciliation audit (December 2026)

A read-only audit of CueSubmit Web and the UIW render farm against current upstream OpenCue.
No application code, dependency or service was changed.

Start with the **[Executive summary](01-executive-summary.md)**.

| # | Document | Contents |
| --- | --- | --- |
| 01 | [Executive summary](01-executive-summary.md) | Position, answers to the nine questions, recommendation, risks |
| 02 | [Repository divergence](02-repository-divergence.md) | Fork point (v1.13.8 / `95d93c2e`), patch set, code inventory, history |
| 03 | [Feature matrix](03-feature-matrix.md) | Ours compared with upstream (OpenCueWeb, Cuebot, RQD), classified, with evidence |
| 04 | [Architecture](04-architecture.md) | Current, upstream and target architecture diagrams; front-end compatibility |
| 05 | [Custom functionality inventory](05-custom-functionality.md) | Retain, harden, replace, extract or remove, per capability |
| 06 | [Technical debt and security](06-tech-debt-security.md) | Prioritised findings (public summary; details held privately) |
| 07 | [Upstream opportunities](07-upstream-opportunities.md) | What to adopt from upstream, with commits, releases, risk and approach |
| 08 | [Strategies](08-strategies.md) | Strategies A to D evaluated; recommended hybrid |
| 09 | [Proposed changelog](09-proposed-changelog.md) | What modernisation would deliver (proposals only) |
| 10 | [Roadmap and backlog](10-roadmap-backlog.md) | Phases, acceptance criteria, rollback, draft issues |
| — | [Appendix: upstream changes](appendix-upstream-changes.md) | Catalogue of 319 upstream commits since v1.13.8 |
| — | [Progress log](PROGRESS.md) | Audit progress and resumption notes |

**Sensitive material.** This repository is public. Detailed security evidence and deployment
notes (credential locations, internal addresses) are kept in `private/`. That folder is local to
the auditing workstation, excluded through `.git/info/exclude`, and never committed.

**Method.**
- Fresh clone of `AcademySoftwareFoundation/OpenCue`.
- Full-tree content diff to pin down the fork point.
- Three independent research passes (upstream changes; security and debt; deployment and API
  compatibility), each written against code with file and line evidence.
- Manual re-verification of the highest-impact claims.
- `npm audit` against the registry.

No live servers were contacted, and no jobs were run.
