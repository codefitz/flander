# Flander file identification and cleanup plan

Implementation details for the [product roadmap](PRODUCT_SPEC.md#roadmap). The browser and scanner share File Guide lookups. The order below prioritises evidence that changes a cleanup decision.

## Browser indicators (implemented)

Hover over a dot for its meaning or open File Guide for the legend. Priority rises from green to red.

- Green covers reproducible Finder metadata (`.DS_Store`). Finder can recreate the file, though custom layouts may reset. A temporary extension or cache folder alone is insufficient.
- Yellow covers recognised home settings and history, plus common configuration extensions.
- Blue flags potentially personal documents and media by extension.
- Red flags known credential and access files, app bundle contents and files under `/System`.

Folder measurement caches the highest priority among identified descendants, including hidden files. Empty and unidentified trees have no dot. Refresh to rescan. These are name and path rules, so unreadable or unfamiliar files may be missed. Known critical paths and protected descendants block cleanup. Incomplete folder checks also block cleanup.

## What the user should see

Hover shows purpose, what could be lost, and the recommended action. An expandable “Why?” section in the browser and cleanup review shows each source, its limitations and the last check. Keep the existing Owner field for the filesystem account. Give separate labels to the software that created, downloaded, stores, currently uses or opens the file. Omit empty fields and explain missing checks when they matter.

For example, a PDF might say “Created with Word · Downloaded by Safari · Opens in Preview”. The recommendation stays Review because deleting it may lose the only copy. For ~/.psql_history, explain that psql saves command history there and removal loses saved history without deleting databases. A same-named file elsewhere gets no such promise.

## Phase 1 — connect purpose to risk

### 1. Known names and paths

Implemented the structured lookup, expanded built-in rules, hover text, single-item inspector, shared type and owner for multiple items, and cleanup review guidance. The three cache locations now require Review. Folder measurements include hidden and package contents, skip symlinks and stop at mount boundaries. Removal rechecks the highest indicator and blocks incomplete or protected folders. Both removal modes compare the measured size and a process-local fingerprint of descendant paths, identities, modes, sizes and change times. This cannot guarantee unchanged bytes or prevent changes after inspection.

Remaining work includes evidence for any future low-risk cache classification, richer source details and fresh checks when opening review.

- Show the source and expected item kind from the shared lookup. Keep decisions independent of tooltip prose.
- Match exact home-relative paths and file/folder kinds first. Keep the optional XDG Ninja import for associations. Treat suffix guesses as tentative. Ignore ambiguous matches and never translate upstream relocation advice into deletion advice.
- Expand reviewed rules first for credentials, shell profiles, local databases, mail, photos, backups, developer caches and package stores. Distinguish a tool’s disposable subfolder from a mixed parent such as ~/.gradle. Document how to regenerate each low-risk entry and what requires a network connection.
- Test offline and with the catalogue installed. Cover renamed copies, wrong kinds, external volumes, hidden descendants and same names in unrelated directories.

### 2. Application containers and installed apps

Implemented single-item inspection for exact bundle IDs under the current user's Library, including Preferences plist names. Group Containers show the shared identifier. App associations never change cleanup eligibility. The shared guide also matches nested files under reviewed home paths. The inspector checks common installation locations for selected apps and flags possible leftovers. Missing command-line tools alone cannot establish that shared libraries are unused. Homebrew Cask now supplements the inspector with exact and ancestor path associations. Local detection and optional downloads are documented in the [File Guide](README.md#homebrew-cask). Remaining work includes broader coverage and validating additional cache formats.

- Build a local bundle ID to display name lookup once per scan, using native workspace lookups and installed app metadata. Resolve lazily and cache misses for that scan. Include user applications and account for apps on external drives.
- Match complete path components under Library/Containers, Group Containers, Caches, Preferences and Application Support. Use exact IDs where possible and reviewed aliases for vendor folders. Label shared containers as shared. Show which parent supplied an association.
- Identify the role of the subfolder independently. A browser’s cache and its profile need different advice. Mark “App not found” as a possible leftover only. Consider command-line tools, helpers, shared suites and disconnected volumes before suggesting review.
- Test two apps sharing a container, an uninstalled app with retained documents, similar ID prefixes and a cache inside a protected location.

## Phase 2 — check current use before removal

### 3. Open file handles

Implemented a background `/usr/sbin/lsof` snapshot at review, on Recheck and before batch execution. The check matches identity and exact paths, including ancestors of open paths. It times out after eight seconds. Busy items are skipped, partial results require acknowledgement and unavailable results block execution. No observed handles never lowers risk.

OpenFilesCheck covers a live file and its parent, sibling boundaries, close and retry, timeout, simulated failure and both removal modes. Remaining checks include real permission restrictions, external volumes and long batches where another process may open a file after the snapshot.

### Windows environments (implemented)

Report the manager, compatibility layer and Windows application separately. The prefix name supplies a hint. File markers distinguish Microsoft Office setup components from individual application executables. See [supported layouts](README.md#windows-environments). Future work includes additional Windows software and custom prefix locations.

### Optional folder watch (implemented)

FSEvents reports path changes while Flander runs. The watch samples open handles for changed paths, independently of cleanup checks. Reports distinguish observations from authorship. Only explicit saves persist summaries. See [usage and retention](README.md#watch-a-folder). Test high-volume bursts, disconnections and macOS privacy restrictions next.

## Phase 3 — explain document origins

### 4. Spotlight metadata

The inspector reads kMDItemCreator.

- Add content type through MDItem. Use the creator as document provenance. Keep authors, last editor and downloader distinct. Avoid displaying personal author names.
- Handle unindexed volumes, hidden files, stale metadata and missing attributes as unknown. Never trigger indexing. Reuse results for unchanged items within the scan.
- Check an indexed document with a known creator, an exported PDF, an unindexed file and an item renamed during lookup. Creator alone leaves the item at Review.

### 5. Extended attributes and download provenance

The inspector reports the quarantine agent name and bundle identifier when present.

- Distinguish event types using local download-origin metadata. Prefer the agent’s bundle identifier and display name. Show “Downloaded by” only for clear download events and “Received via” for attachments.
- Display at most a source hostname. Discard credentials, query strings and full URLs. Never visit the source or change quarantine attributes. A known source does not guarantee another copy is available.
- Test browser downloads, mail attachments, copied files with stripped attributes and malformed values. A downloaded installer may be worth reviewing. Downloaded personal documents retain Review.

## Phase 4 — fill remaining gaps on demand

### 6. Embedded document metadata

Implemented on-demand PDFKit creator and producer fields and ImageIO software tags with a 32 MiB limit. Identify export tools separately from original authorship. Defer Office archive inspection until measured gaps justify it.
- Read only necessary metadata off the main thread. Skip cloud placeholders, inaccessible, encrypted or oversized files. Bound work and avoid rendering, executing content, fetching remote resources or saving private metadata.
- Test exported and edited images, a PDF with differing creator and producer, malformed input and an offline placeholder. Show conflicting observations separately. Never infer recoverability from metadata.

### 7. Launch Services

Implemented NSWorkspace.urlForApplication(toOpen:) on demand without launching anything. Show “Opens with” only in details. Use it to help the user inspect unfamiliar documents before deciding.
- Test a PDF whose default viewer differs from its creator, a changed default app and an extensionless file with no handler. This signal never changes risk or counts as creator coverage.

## Ask LLM (implemented)

The inspector and File Guide let users choose a verified local model. Only explicit requests run inference. Review output separately from observed evidence. Compare both model sizes on unknown paths, misleading names and nested application environments. Track invented details, especially claims about installation status and unseen files. See [setup and privacy](README.md#ask-llm).

### Blind path benchmark

**Proposed, not implemented.** Start here before adding more recognition rules. The question is how often the model can identify an unfamiliar path independently and what it adds once Flander supplies evidence.

**Why this matters.** With Flander’s current prompt, Qwen2.5 1.5B returned “Unknown” for both `~/Code/BitBucket` and `~/BitBucket`. After receiving the Git identification and a count of one `.git` marker in one child folder, it described a Git workspace. Asked directly, it explained Bitbucket correctly. A developer-oriented prompt elicited the false claim that Bitbucket became GitLab. These are individual observations, not accuracy measurements.

**Proposed inspector sections**

| Section | Input and behaviour | Bitbucket example |
| --- | --- | --- |
| Detected evidence | Show filesystem observations and label rule or catalogue matches separately. | One immediate subfolder contains a Git marker. |
| Independent AI inference | Give the model only a home-relative path and item type. Save its answer before revealing evidence. | The name suggests local clones associated with Atlassian Bitbucket. |
| Combined assessment | Compare the two results. Explain agreement, conflicts and remaining uncertainty. | The Git marker supports a local workspace. Hosting, pushed changes and backup status remain unverified. |

**Next steps**

1. [ ] Freeze a test set and expected answers before tuning prompts. Include the reported paths `~/.nuget`, `~/SynologyDrive`, `~/Code/GitHub`, `~/Code/BitBucket`, pipx and PlayOnMac. Reserve unseen examples, misleading names and random folders for a separate evaluation. Include a renamed checkout and an empty folder named BitBucket.
2. [ ] Run each case in fresh sessions with the current prompt and a neutral alternative. Compare Qwen2.5 1.5B with at least one 4B–8B local model. Record model revision, quantisation, prompt and generation settings. Keep answers, test labels, marker counts, app lists and prior observations out of the path-only input.
3. [ ] Score the rules alone, independent inference and combined assessment separately. Track correct purpose and tool identification, useful abstentions, missed recognitions, fabricated claims and latency. Record memory use and download size. Review disagreements manually.
4. [ ] Use held-out results to decide whether to change the prompt, offer a larger model or keep the current default. Preserve local processing and explicit user initiation. No model answer may lower risk or authorise removal.

## Decision rules shared by browser and dashboard

Apply these in order through the existing CandidateRisk, selectable and cleanup review flow. Do not add a numeric confidence score.

| Evidence | Proposed behaviour |
| --- | --- |
| Existing lock, protected descendant, failed identity check or newly identified critical credential store | Block direct removal and explain why. Offer Reveal or app-managed cleanup. |
| Active use or changed evidence since approval | Skip the affected item and recheck before another decision. |
| Unknown purpose, conflicting evidence, incomplete inspection, mixed folder, unique work, settings, history, sync or uncertain recovery | Review. State the possible loss and favour Trash where available. |
| Exact, reviewed regenerable location with expected contents and no overriding concerns | Low risk. Explain rebuild cost and any offline impact. Require explicit selection and confirmation. |

- Keep the three known cache locations under Review. Replace blanket claims about contents with verified conditions. A folder name alone cannot establish what is inside.
- For selected folders, account for hidden and filtered children, packages, inaccessible subtrees and nested protected data. Do not follow symlinks or cross mounts silently. Reuse size enumeration when practical. A parent modification date cannot validate all descendants.
- Show whether deletion could propagate through sync. Treat backup coverage as unknown unless verified for the item. A local snapshot or a volume included in Time Machine is insufficient. Distinguish allocated bytes from likely space recovered, especially for hard links and snapshots.
- Default to Trash. If unavailable, report that explicitly and never silently switch to permanent deletion. Keep permanent deletion separately confirmed. Never auto-select based on attribution.
- In AppModel.review and removeSelection, recompute material risks and ensure changed decisions return to review. Keep protection enforcement in the removal path even if UI state is stale.

## Verification and coverage

1. Establish a baseline with synthetic fixtures and an optional local read-only scan. Count items and allocated bytes separately by purpose known, app associated, removal effect known, low risk, review, protected and incomplete. Report overlaps separately. Avoid double-counting parent folders and their children.
2. Measure each source’s additional matches, conflicts and cost. Keep path-only browsing responsive. Cancel stale work on navigation and avoid network requests except the existing opt-in catalogue download. Keep aggregate counts local.
3. Prioritise remaining unknowns by potential space and severity of mistaken removal. Add a reviewed rule and a counterexample for each new low-risk classification. A correct “unknown” is preferable to an unsupported recommendation.
4. Extend Tests/FileGuideCheck.swift and Tests/BrowserCheck.swift. Run destructive tests only on disposable fixtures. Verify the browser, dashboard, review dialog and final action agree. Release gate: no protected, busy or unknown fixture classified low risk, no bypass through a parent, and no automatic permanent deletion.
