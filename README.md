**English** | [한국어](README.ko.md)

# ACENT Project

Native SwiftUI macOS app for GitHub Projects v2, Issues, PRs, and Repositories — 100% backed by GitHub (no lock-in, no separate server).

- Apple-notarized
- Sparkle in-app updates
- MIT licensed
- English and Korean UI, switchable in Settings
- macOS 14+ on Apple Silicon

![Board with organization switcher and issue numbers](docs/en/board.png)

![Command Palette searching by issue number](docs/en/command-palette.png)

## Installation

**Requirements:** macOS 14 or later, Apple Silicon (M1 or newer). Intel Macs are not supported.

1. Download `ACENT-Project-<version>-macOS.zip` from the [latest release](https://github.com/acent-labs/acent-project/releases/latest).
2. Open the ZIP and move **ACENT Project.app** to **Applications**.
3. Open the app. If macOS asks to confirm an app downloaded from the internet, click **Open**. The build is Apple-notarized, so this prompt appears once.
4. Click **Sign in with GitHub**. Click **Enter Code on GitHub** to copy the code and open [GitHub Device Flow](https://github.com/login/device). Confirm the app name is **ACENT Project** and the owner is `acent-labs`, then approve.
5. After approval, the app loads repositories and projects you can access. Nothing else needs to be installed. If an organization restricts OAuth apps, request access on the approval screen and wait for an admin to approve it.

To connect with the GitHub CLI (`gh auth login`) or a personal access token instead, open **Other Sign-in Options** on the login screen.

### Updates

The app checks for a new version every 6 hours while it is running. Use **Check for Updates…** in the app menu to check immediately. When a new version is available, **Update \<version\>** appears at the bottom of the sidebar. Click it to install. The app verifies the signature, replaces itself, and reopens. It does not download or install updates without that click.

## iOS (TestFlight)

ACENT Project for iOS 17 or later is distributed through TestFlight. The public invite link will be added here once the first TestFlight build is approved. Setup and upload steps are in [iOS TestFlight](docs/ios-testflight.md).

## Features

Screenshots use public `acent-labs/acent-project` issue titles and demo account data.

### Project Home

The first screen compares progress across open GitHub Projects. Pin projects you check often, filter to pinned projects, and search by name. Click a project name to open the board. Click a completion rate or count to open the matching cards.

![Project Home](docs/en/home.png)

### Board

Projects v2 opens as a board, table, Gantt chart, or insights view. Each board card shows a `#number` badge and the short repository name at the top. Drag a card to another Status column to update GitHub immediately, when you have write access.

The organization switcher sits on the left of the window header, next to the title. Choose **All Organizations**, your login, or one organization. The same control stays in place when the sidebar is collapsed.

### Command Palette

Press **⌘K** to search loaded issues and pull requests by number (`134`, `#134`, `acent-project#134`), title, or repository. Use ↑↓ to move, Enter or click to open, and Esc to close.

### Status and Follow-up

Status & Follow-up collects review requests, failing default-branch CI, overdue project items, items due in 7 days, pull requests you opened, and issues assigned to you.

![Status and Follow-up](docs/en/status.png)

### Repositories

Browse personal and organization repositories, filter and sort them, copy a clone URL, and inspect pull requests, issues, GitHub Actions runs, and linked projects.

### Language and typography

Open Settings with **⌘,** or the gear button. Choose **System Default**, **English**, or **한국어**, then pick a font and body size (14, 16, 18, or 20 pt). The default font is **Apple SD Gothic Neo (Default)**, the macOS Korean system font. You can switch to bundled Pretendard or another Korean-capable font installed on this Mac.

![Settings with language, font, and text size](docs/en/settings.png)

### Issues, pull requests, and projects

- Create, edit, comment on, close, and reopen issues. Markdown renders headings, lists, tables, code, quotes, and checklists.
- Link sub-issues and dependencies when the token and repository permissions allow it.
- Review pull request conversation and changed files, approve, and merge with the method the repository allows.
- Re-run failed GitHub Actions jobs after confirming the repository, branch, run, and commit.

Issue, comment, and project field data stays on GitHub. Local data is limited to this Mac: sidebar order, saved views, pins, typography, language, and daily insight snapshots.

## Shortcuts

| Shortcut | Action |
|---|---|
| **⌘K** | Command Palette |
| **⌘R** | Refresh |
| **⌘1** | Status & Follow-up |
| **⌘2** | Repositories |
| **⌘,** | Settings |

The app also refreshes every 10 minutes while signed in.

## Sign-in

GitHub Device Flow is the default. The OAuth app is **ACENT Project**, owned by `acent-labs`. Sign-in requests `repo`, `read:org`, and `project`. Tokens stay in the macOS Keychain.

`gh` CLI and classic tokens need `read:project` to read Projects and `project` to change them. If the default `gh` login is missing that scope, Settings shows `gh auth refresh -s read:project`.

If GitHub is unreachable at launch, the app keeps the saved session and retries. It returns to the login screen only when GitHub rejects the token.

## Building from Source

```sh
./scripts/make-app.sh            # creates build/ACENT Project.app
./scripts/make-app.sh --install  # installs to /Applications only if the app is not already there
```

Open the package in Xcode with `open Package.swift`. For day-to-day development, use `swift run ACENTProject`. The package and executable are `ACENTProject`; shared models, GitHub client, Device Flow auth, localization, and business logic live in `ACENTProjectCore` and compile for macOS 14+ and iOS 17+. Tests live in `ACENTProjectTests`.

Release builds are signed, notarized, and published by GitHub Actions. See [the update notes](docs/updates.md) for the release sequence. Development builds run without the Sparkle updater.

The bundle ID `app.git-desk.mac`, Keychain items, and `~/Library/Application Support/GitDesk` still use the former Git Desk names so existing installs keep their login, settings, and update history.

## FAQ

### Why use this instead of Linear or the GitHub web UI?

Linear is a paid product with a separate data store. If you stop paying or leave, the working history stays in that silo. GitHub already has Issues, pull requests, and Projects, but GitHub Desktop is limited and the website is slow when you move across repositories and boards. ACENT Project is a native Mac app for using GitHub’s own features at Linear-like speed.

### Is there any backend server or separate database? How does authentication work?

No. The app talks to the GitHub API directly. There is no sync server and no separate database. Credentials stay in the macOS Keychain. You can sign in with GitHub OAuth or with the `gh` CLI.

### What happens if I uninstall the app?

Issues, comments, pull requests, and project status and fields stay on GitHub. Uninstalling only removes local view settings and caches from this Mac.

### Why Apple Silicon and macOS 14+ only? Any plans for Intel, Windows, or Linux?

The app is native SwiftUI. The first supported target is Apple Silicon on macOS 14 or later, matching the current team environment. Requests for Intel, Windows, or Linux are welcome on [GitHub Issues](https://github.com/acent-labs/acent-project/issues).

### Is it free and open source?

Yes. The source is MIT licensed. Developer ID–signed and Apple-notarized `.zip` builds are published for free on [GitHub Releases](https://github.com/acent-labs/acent-project/releases).

## License

[MIT](LICENSE). The default UI font is Apple SD Gothic Neo. Bundled Pretendard remains available as an optional font and is licensed under the [SIL Open Font License 1.1](Sources/ACENTProject/Resources/Fonts/Pretendard-OFL.txt).

The ACENT and ACENT Project names and logos are trademarks of ACENT Co., Ltd. The MIT license does not grant trademark rights. If you ship a modified build, use a different name and icon.
