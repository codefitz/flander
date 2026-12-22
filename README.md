# Flander

Flander is a native macOS disk space utility for finding large files and understanding what you might lose by removing them. Start with the storage overview, browse individual folders, then review the exact paths before moving anything to the Trash.

**Status** · 0.1.0 prototype · macOS 14 or later · SwiftUI · [MIT licence](LICENSE)

## Build and run

Install Xcode or the macOS Command Line Tools with Swift 6.1 or later. Flander has no third-party package dependencies.

```sh
git clone https://github.com/codefitz/flander.git
cd flander
swift run Flander
```

To build a Finder-launchable app and a ZIP for local testing, run the following from the repository root.

```sh
./Scripts/package.sh
open Flander.app
```

The script creates `Flander.app` and `Flander-0.1.0.zip`. The app is ad hoc signed for development and has not been notarised.

## Find out where the space went

1. **Scan now** checks disk capacity, local Time Machine snapshots and selected locations for large recordings, installers, caches, virtual machines and local AI models.
2. **Browse Home** or **Choose Folder…** opens the file browser. Sort by size, name, type or modification date. Filter by owner, size or extension, and enable **Show Hidden** for dotfiles.
3. **Hover over a name** to see what a recognised item does and what removing it could change. Use **Reveal** to inspect it in Finder.
4. **Review the selection** and check every path. Prefer **Move to Trash**. **Delete Permanently** bypasses the Trash and cannot be undone.

The menu bar shows available space and offers another way to start a scan. The current dashboard labels the internal disk “Mac Studio” and looks for an external drive at `/Volumes/Hub`. Its Time Machine exclusion check applies to that drive. Use **Choose Folder…** for other volumes.

## File Guide

Click a browser row to inspect it without marking it for cleanup. Command-click or Shift-click to compare items. The inspector shows only matching file type and owner for multiple items. The sidebar button hides or reopens the inspector. Use checkboxes to choose cleanup items. Changing the checkboxes also updates the inspector.

The inspector pairs the browser colour with its meaning. Grey indicates an unidentified item. A single local text file can show a read-only preview of the first 4 KiB (UTF-8 or UTF-16 with a byte order mark). An ellipsis marks a shortened preview. Flander skips known critical files, common credential paths and dataless placeholders. Other text files may still contain private information.

For example, the guide explains that `~/.psql_history` stores commands entered in PostgreSQL’s psql client. Removing it loses saved command history and leaves the databases intact.

Built-in explanations work offline. The first browser visit offers an optional download of 772 additional hidden file and folder associations. Use the book button to download them later, read the licence or remove the mappings.

- The download requests a [pinned XDG Ninja archive](https://github.com/b3nj5m1n/xdg-ninja/tree/ebf481aee21326cacb87bcb628b19be53b00db82) from GitHub. No local filenames or file contents are sent.
- Flander checks the archive’s SHA-256 digest, extracts only JSON definitions and the MIT licence, and stores the mappings and licence locally. No upstream scripts are bundled or run.
- Built-in guidance takes precedence. A matching name suggests an association. It cannot prove which application created the file or whether it is disposable.

## Cleanup limits

- Scanning is read-only. Browser removal is restricted to eligible paths under the home folder and on external volumes. Standard home folders and recognised VM and managed model locations have additional protections.
- **Selecting a folder includes hidden and filtered contents.** Flander checks the selected item’s identity and modification time before removal. Folders are checked again for protected or unreadable descendants and changes in the highest indicator. Flander skips folders if their allocated size or descendant metadata fingerprint has changed since measurement. This check does not compare file contents or prevent changes during removal.
- pip, Homebrew and Blender Benchmark caches require review. Their locations cannot establish that every file can be replaced.
- Folder sizes count readable contents, skip symbolic links and are cached during browsing. Use **Refresh** after external changes. Unreadable files can make totals incomplete.
- Close the relevant apps and verify backups before cleanup. Flander does not yet check open file handles or verify that individual files can be restored.

## Development checks

The checks are standalone Swift programs. Run from the repository root on macOS.

```sh
mkdir -p .build
for check in BrowserCheck TrashCheck FileGuideCheck; do
  swiftc -swift-version 6 Sources/Flander/{AppModel,FileGuide,Models,StorageScanner}.swift \
    "Tests/$check.swift" -o ".build/$check" || break
  ".build/$check" || break
done
```

Use zsh or Bash for the commands above. BrowserCheck creates temporary files in the working directory. TrashCheck permanently removes some disposable fixtures and moves others to the Mac’s Trash. FileGuideCheck contacts GitHub by default. For an offline check, run `.build/FileGuideCheck /path/to/pinned.zip` instead of invoking it without arguments.

## Project documents

- [Product roadmap](PRODUCT_SPEC.md#roadmap) tracks implemented features and upcoming cleanup milestones.
- [File identification and cleanup plan](FILE_GUIDE_PLAN.md) covers proposed changes, including app attribution, active file checks and better removal guidance.
