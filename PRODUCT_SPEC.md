# Flander — product specification

## Product promise

Flander gives people enough trustworthy evidence to reclaim Mac storage without gambling with their data. The prototype uses local checks and built-in explanations. Ask LLM offers local explanations on demand. Its answers cannot change cleanup decisions.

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

## Roadmap

### M1 — storage adviser (implemented in 0.1.0)

- Browse storage, compare folder sizes and scan from the menu bar.
- Check capacity, local snapshots and the Hub Time Machine exclusion.
- Identify recordings, installers, VMs, caches and managed models.
- Explain risk through browser indicators, the inspector, text previews and optional offline associations.

### M2 — reviewed cleanup and verified relocation (in progress)

**Available today** — Review paths before moving eligible items to Trash or deleting them permanently. Both actions recheck identity and modification time. Folder checks also compare descendant metadata and allocated size, and block incomplete or critical results. Permanent deletion has no rollback.

**Next, in priority order**

1. [x] Check open files and descendants at review and before applying the batch. Skip busy items in both modes and require acknowledgement for partial results.
   - [x] Add optional on-device explanations using llama.cpp and verified Hugging Face model downloads.
   - [x] Import Homebrew Cask path associations from local caches or an optional public download.
   - [x] Add local storage patterns, document software tags and default viewer lookup.
   - [x] Add user-started folder watches, visible stop controls and optional local summaries.
   - [ ] Validate under restricted macOS privacy settings and on external volumes. Measure how often short-lived operations escape sampling.
2. [ ] Add a SQLite journal and recoverable quarantine with an explicit expiry. Test restoring an item after relaunch and handling a conflicting destination.
3. [ ] Implement resumable relocation. Check capacity and backup coverage, compare copied bytes before removing the source and reconcile free space and snapshots afterwards. Test interruption and a failed comparison.
4. [ ] Support VM relocation only after verifying shutdown and testing UTM re-registration.

See the [File Guide plan](FILE_GUIDE_PLAN.md) for active-use checks, app attribution and document provenance. Keep caches under review until regeneration is documented.

### M3 — recurring scans (planned)

- Scheduled read-only scans.
- Notification only when a meaningful threshold is crossed.
- User-authored policies such as “recordings older than 14 days may be proposed for Hub relocation.”
- Before/after history and rollback links.
- Keep any future cloud features opt-in.

### Ask LLM follow-up (proposed)

- [ ] Run the [blind path benchmark](FILE_GUIDE_PLAN.md#blind-path-benchmark) before adding further recognition rules. Compare the current Qwen 1.5B model with larger local alternatives.
- [ ] Separate detected evidence, independent AI inference and the combined assessment. Show disagreements and keep cleanup decisions independent of model output.

## Initial classification policy

| Class | Default treatment | Examples |
|---|---|---|
| Regenerable | Low-risk proposal | Finder layout metadata |
| Cache | Review | pip, Homebrew and Blender Benchmark |
| Movable | Review and verified relocation | recordings and stopped VMs |
| Downloaded artifact | Review | DMG, PKG and large archives |
| App-managed | Protected | DiffusionBee and embedded app models |
| Unknown/unique | Protected until proven otherwise | documents, source data and unrecognised bundles |

## Success measures

- Zero unapproved destructive actions.
- Zero relocation source removals without successful byte verification.
- Accurate before/after free-space reconciliation.
- Median approved recovery above 10 GB.
- Fewer than one false low-risk classification per 1,000 candidates.
- Users can explain why an item was recommended without opening technical logs.

## Distribution considerations

The signed application will need carefully scoped file access. A sandboxed build should use user-selected security-scoped bookmarks for external volumes. Full Disk Access must not be requested unless a later capability has a documented need that cannot be met through user-selected folders.
