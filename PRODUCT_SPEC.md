# Flander — product specification

## Product promise

Flander gives people enough trustworthy evidence to reclaim Mac storage without gambling with their data. It combines transparent system checks with AI-assisted prioritisation and explanation; deterministic safety rules always override AI suggestions.

## Target user

The initial user owns a Mac with one or more large external volumes and accumulates developer environments, virtual machines, AI models, screen recordings, installers and application caches. They are comfortable approving a plan but should not need to understand APFS, sparse disk images or application storage internals.

## Core jobs

1. Explain why the Mac is low on space.
2. Find meaningful space recoveries rather than cosmetic tiny-file cleanup.
3. Decide whether an item is disposable, reproducible, movable, app-managed or irreplaceable.
4. Recommend a destination using capacity and backup coverage.
5. Execute approved work as a verifiable transaction.
6. Learn recurring policies without silently expanding their scope.

## Trust model

Every candidate includes:

- observed path and allocated size;
- classification and risk;
- evidence supporting the classification;
- recommended action and expected recovery;
- backup implications;
- whether the action is reversible.

AI may rank candidates, translate evidence into plain English and identify unusual patterns. AI may not directly delete files, invent backup status, override protected locations or widen a previously approved rule.

## MVP milestones

### M1 — read-only adviser (implemented in this prototype)

- Native macOS window and menu-bar presence.
- Capacity and Time Machine exclusion checks.
- Local snapshot detection.
- Known-category detection for recordings, installers, VMs, caches and app-managed AI models.
- Evidence cards and selection-based cleanup plan.

### M2 — verified executor

- SQLite transaction journal.
- Explicit approval screen immediately before execution.
- Copy, byte-compare, then remove source.
- Recoverable quarantine with expiry instead of immediate deletion.
- VM running-state checks and UTM re-registration.
- Post-action capacity and snapshot reconciliation.
- Interruption recovery and resumable copies.

### M3 — recurring scans

- Scheduled read-only scans.
- Notification only when a meaningful threshold is crossed.
- User-authored policies such as “recordings older than 14 days may be proposed for Hub relocation.”
- Before/after history and rollback links.
- Local model option for private explanations; cloud AI remains opt-in.

## Initial classification policy

| Class | Default treatment | Examples |
|---|---|---|
| Regenerable | Low-risk proposal | package and benchmark caches |
| Movable | Review and verified relocation | recordings and stopped VMs |
| Downloaded artifact | Review | DMG, PKG and large archives |
| App-managed | Protected | DiffusionBee and embedded app models |
| Unknown/unique | Protected until proven otherwise | documents, source data and unrecognised bundles |

## Success measures

- Zero unapproved destructive actions.
- Zero source removals without successful byte verification.
- Accurate before/after free-space reconciliation.
- Median approved recovery above 10 GB.
- Fewer than one false low-risk classification per 1,000 candidates.
- Users can explain why an item was recommended without opening technical logs.

## Distribution considerations

The signed application will need carefully scoped file access. A sandboxed build should use user-selected security-scoped bookmarks for external volumes. Full Disk Access must not be requested unless a later capability has a documented need that cannot be met through user-selected folders.
