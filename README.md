<p align="center">
  <img src="docs/flander.png" width="128" height="128" alt="Flander, a grinning orange flounder with one buck tooth">
</p>
<h1 align="center">Flander</h1>
<p align="center"><strong>Fish out the big files. Know what to keep.</strong></p>

Flander is a native macOS app that helps you find out what’s filling up your Mac. Track down forgotten screen recordings, old installers and oversized caches. When you spot an unfamiliar file, the built-in File Guide can explain what it does and what you might lose if you delete it.

Scans are read-only. You choose what goes in the Trash and review every path first.

**Status** · 0.1.0 prototype · macOS 14 or later · SwiftUI · [MIT licence](LICENSE)

## A sample scan

These screenshots use fictional files, accounts and drives. The dashboard shows a nearly full startup disk. Among the recommendations is a 12.4 GB recording called `Reef Dive.mov`.

![Flander dashboard showing disk capacity and recommendations for a virtual machine, a recording and an installer](docs/dashboard.png)

Open **Movies** and choose **Treemap** to see how much space each video takes up. Click the recording’s row to read the File Guide without selecting it for cleanup.

![Treemap of the Movies folder with Reef Dive.mov highlighted and the File Guide open beside it](docs/browser.png)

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
3. Switch to **Pie chart** or **Treemap** to see the measured size of visible items. Drag the divider below the chart to resize it. Group slices by item, file type or owner, and select a slice or its legend entry to drill into a group or folder. The chart reflects the current browser filters; unmeasured and zero-size items remain available in the list below.
4. **Hover over a name** to see what a recognised item does and what removing it could change. Use **Reveal** to inspect it in Finder.
5. **Review the selection** and check every path. Prefer **Move to Trash**. **Delete Permanently** bypasses the Trash and cannot be undone.

The menu bar shows available space and offers another way to start a scan. The dashboard shows the Mac model and startup disk name and looks for an external drive at `/Volumes/Hub`. Its Time Machine exclusion check applies to that drive. Use **Choose Folder…** for other volumes.

## File Guide

Click a browser row to inspect it without marking it for cleanup. Command-click or Shift-click to compare items. The inspector shows only matching file type and owner for multiple items. The sidebar button hides or reopens the inspector. Use checkboxes to choose cleanup items. Changing the checkboxes also updates the inspector.

Right-click a browser item to copy its containing folder path or its full path including the name, reveal it in Finder, or review that item for moving to Trash. Protected items and folders still being measured cannot be moved to Trash.

The inspector pairs the browser colour with its meaning. Grey indicates an unidentified item. A single local text file can show a read-only preview of the first 4 KiB (UTF-8 or UTF-16 with a byte order mark). An ellipsis marks a shortened preview. Flander skips known critical files, common credential paths and dataless placeholders. Other text files may still contain private information.

For example, the guide explains that `~/.psql_history` stores commands entered in PostgreSQL’s psql client. Removing it loses saved command history and leaves the databases intact.

Built-in explanations work offline. Use the book button to manage two independent sources.

### Homebrew Cask

At launch, Flander looks for a compatible local catalogue under `~/Library/Caches/Homebrew/api` (or `$HOMEBREW_CACHE/api` when set). It recognises cask JSON, Homebrew JSON envelopes and compact internal packages caches with path metadata. A newer local copy is imported automatically. Cache files are treated as untrusted hints. Flander does not run Homebrew or authenticate local cache signatures.

If no catalogue is available, the browser offers **Download Homebrew catalogue** or **Not now**. This reads the [public Cask API](https://formulae.brew.sh/api/cask.json) over HTTPS. No Homebrew installation, file uploads or per-app requests are required. File Guide shows the source, date, application count and path count. **Update now** refreshes manually. Optional automatic downloads run at launch when the catalogue is at least 30 days old.

The importer keeps unambiguous literal paths for hidden home items and Library subfolders from Cask `zap` metadata. It skips scripts, wildcard patterns and shared entries. A match uses the closest mapped ancestor. It never changes cleanup eligibility or runs uninstall actions. The compact index lives at `~/Library/Application Support/Flander/homebrew-v1.json`. **Remove** deletes this index and disables updates and local imports. **Check local cache** enables detection again. Homebrew's own files are untouched.

### XDG Ninja

The browser also offers an optional download of 772 hidden file and folder associations. Use the book button to download them later, read the licence or remove the mappings.

- The download requests a [pinned XDG Ninja archive](https://github.com/b3nj5m1n/xdg-ninja/tree/ebf481aee21326cacb87bcb628b19be53b00db82) from GitHub. No local filenames or file contents are sent.
- Flander checks the archive’s SHA-256 digest, extracts only JSON definitions and the MIT licence, and stores the mappings and licence locally. No upstream scripts are bundled or run.
- Built-in guidance takes precedence. A matching name suggests an association. It cannot prove which application created the file or whether it is disposable.

### Ask LLM

Select one item in the browser and click **Ask LLM** in the inspector. Choose **Download from Hugging Face** on first use, then **Identify this item**. With the selected model installed, **Ask LLM** runs it immediately. The book button also opens **Manage local AI models** for switching, downloading and removing models.

This optional feature requires the `llama-completion` executable from [llama.cpp](https://github.com/ggml-org/llama.cpp) in `/opt/homebrew/bin`, `/usr/local/bin` or `/opt/local/bin`. Homebrew users can run `brew install llama.cpp`. Flander runs a short-lived CPU process in offline mode with a 90-second timeout. No server or API key is required.

| Model | Download | Intended use |
| --- | ---: | --- |
| [Qwen2.5 1.5B Instruct](https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF) | 1.12 GB | Default for unfamiliar items |
| [Qwen2.5 0.5B Instruct](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF) | 491 MB | Smaller, less reliable alternative |

Both models use Q4_K_M GGUF files from pinned revisions under Apache 2.0. Flander verifies the file size and SHA-256 checksum before installing and before each use. Downloads are stored under `~/Library/Application Support/Flander/Models`. The browser protects this folder from cleanup.

The evidence panel shows the input provided locally, including the item path, matching rules, environment markers and application metadata where available. Home paths are abbreviated. Filenames and metadata can still be sensitive. Flander passes the prompt via standard input and excludes file contents, previews and watch history. Only the optional model download contacts Hugging Face. Flander does not save answers. A model can invent filenames, software, versions or relationships. Compare its explanation with the evidence. It cannot run commands, change risk ratings or approve cleanup.

### App clues

Select one item to see available evidence. Spotlight may report the app used to create document content. The quarantine agent may explain how a file arrived. Under your Library, an exact bundle identifier may connect a path to an installed app. Group containers may belong to multiple apps. These clues cannot establish who created a particular directory or whether it is disposable. Missing metadata is common.

Select **Inspect document details** to look up the default viewer without launching it. For local files up to 32 MiB, Flander checks PDF creator and producer fields or software tags in JPEG, TIFF, HEIC and PNG images. It skips encrypted PDFs and dataless placeholders. An export tool or default viewer may differ from the original creator. Built-in app storage patterns match complete components under your home folder.

The File Guide uses parent directories to associate nested scripts and configuration with tools such as LM Studio, Hugging Face, PyTorch, Nod (`~/.nod-desktop`), Ghostty, Hermes, Atuin and X2Go. The default editor is shown separately. A path match cannot establish authorship.

For X2Go, Nod, Ghostty, Atuin, LM Studio and Hermes, the inspector checks common app and command locations. **Possible leftover** means no matching installation was found there. A custom install may still use the files. For example, `~/.x2goclient/sessions` may contain remote connection profiles worth saving. This label never authorises removal or lowers risk.

### Folder evidence

When inspecting a folder, Flander checks for a Git working tree or a collection of Git projects. It looks for a `.git` file or directory directly and, if absent, checks immediate subfolders among the first 200 entries. The collection check passes only aggregate counts to the local model. It skips symlinks and does not read repository contents or remote configuration. Local work, including unpushed commits, may be unique.

The inspector checks a fixed set of marker names for NuGet, Python, JavaScript, Rust, Go, Swift and other development tools. For example, it distinguishes `~/.nuget/packages` from the per-user settings in `~/.nuget/NuGet/NuGet.Config`. NuGet.Config is excluded from text previews. The marker check reads no configuration contents.

For `~/SynologyDrive` and its descendants, review warns that deletion may propagate. The inspector checks for a `.SynologyWorkingDirectory` marker and the installed Synology Drive Client. These clues cannot establish current sync status, direction or backups. Ask LLM now distinguishes path-only questions from requests with observed evidence. Trust the reported marker names over model guesses.

### Python environments and command-line tools

File Guide recognises pipx under `~/.local/pipx`, `~/.local/share/pipx` and `~/Library/Application Support/pipx`, plus uv under `~/.local/share/uv`. Select a manager folder to see up to 12 environments with both a Python configuration and manager receipt among the first 200 entries. Nested paths can identify the environment and a separate package inside `site-packages`. Receipt contents are excluded from previews. These checks cannot establish that a tool is unused or still works.

For unfamiliar folders under `~/.local`, `~/.local/share`, `~/.local/state`, `~/.config` and `~/.cache`, the inspector also checks for a matching executable name in common command directories. A name match is tentative. No commands are executed.

### Windows environments

For PlayOnMac prefixes, CrossOver bottles and the default `~/.wine` folder, the inspector separates the environment manager, Wine and any recognised Windows application. For example, `Library/PlayOnMac/wineprefix/Office2016/drive_c` is the virtual Windows C: drive. The prefix name suggests a version. Flander checks for registry files, Office Click-to-Run and common Word, Excel and PowerPoint executable paths without opening registry contents or running Windows software. These clues cannot confirm a working installation or identify who created each document. Review local data before removing any part of a prefix.

### Watch a folder

Right-click a folder or use **Watch This Folder** below the browser to watch the current directory. Choose **5 minutes**, **30 minutes** or **Until I stop**. One folder and its descendants can be watched at a time. Close the report with **Done** to keep watching. Reopen it with the eye button. Stop from the report or menu bar. Quitting Flander ends the watch. There is no login service.

macOS filesystem events can be delayed, combined or missed. Flander samples visible open handles after changes and shows processes observed with that exact path open. Readers may appear and brief writes may finish before sampling. Times indicate observation. These clues never change cleanup eligibility.

The latest 200 events stay in memory until a new watch or quit. After stopping, use **Save summary** to keep the folder path, save date and observed process names in local preferences. The inspector shows the last saved summary for that path, even if its contents have changed. Saving replaces the previous entry for that folder. Up to 50 folders are retained. **Clear history** removes saved summaries.

## Cleanup limits

- Scanning is read-only. Browser removal is restricted to eligible paths under the home folder and on external volumes. Standard home folders and recognised VM and managed model locations have additional protections.
- **Selecting a folder includes hidden and filtered contents.** Flander checks the selected item’s identity and modification time before removal. Folders are checked again for protected or unreadable descendants and changes in the highest indicator. Flander skips folders if their allocated size or descendant metadata fingerprint has changed since measurement. This check does not compare file contents or prevent changes during removal.
- pip, Homebrew and Blender Benchmark caches require review. Their locations cannot establish that every file can be replaced.
- Folder sizes count readable contents, skip symbolic links and are cached during browsing. Use **Refresh** after external changes. Unreadable files can make totals incomplete.
- Review checks visible open handles using local `lsof` and repeats the check before applying the batch. Both actions skip busy files and folders with open descendants. Close the listed apps and click **Recheck**. Partial results require acknowledgement. If the check fails or times out, retry before proceeding.
- A process may be invisible or open a file after the check. Closed files may still be essential. Verify backups before cleanup. Flander cannot verify that individual files can be restored.

## Development checks

The checks are standalone Swift programs. Run from the repository root on macOS.

```sh
mkdir -p .build
for check in LocalModelCheck CatalogueCheck DiscoveryCheck OpenFilesCheck BrowserCheck TrashCheck FileGuideCheck; do
  swiftc -swift-version 6 Sources/Flander/{AppClues,AppModel,FileGuide,FolderWatch,HomebrewCatalogue,LocalModel,Models,OpenFiles,StorageScanner}.swift \
    "Tests/$check.swift" -o ".build/$check" || break
  ".build/$check" || break
done
```

Use zsh or Bash for the commands above. LocalModelCheck verifies offline safeguards by default. Pass a local compact GGUF path to test inference or `--compact` or `--standard` to download and test a temporary model. CatalogueCheck uses offline fixtures by default. Pass `--download` to test the live Cask API or a local catalogue path for offline import. DiscoveryCheck creates disposable documents and watches a test folder using macOS filesystem events. Run it with `--metadata-only` if filesystem events are unavailable. OpenFilesCheck checks live handles and synthetic partial results. BrowserCheck creates temporary files in the working directory. TrashCheck permanently removes some disposable fixtures and moves others to the Mac’s Trash. FileGuideCheck contacts GitHub by default. For an offline check, run `.build/FileGuideCheck /path/to/pinned.zip` instead of invoking it without arguments.

## Project documents

- [Product roadmap](PRODUCT_SPEC.md#roadmap) tracks implemented features and upcoming cleanup milestones.
- [File identification and cleanup plan](FILE_GUIDE_PLAN.md) covers proposed changes, including app attribution, active file checks and better removal guidance.
