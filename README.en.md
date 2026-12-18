<p align="center"><img src="docs/assets/DeskLeaf.png" width="104" alt=""></p>
<h1 align="center">DeskLeaf</h1>
<p align="center">Switch scenes on your Mac and pick up where you left off.</p>
<p align="center"><a href="README.md">简体中文</a> · <a href="https://github.com/zde2071-blip/DeskLeaf/releases">Download preview</a> · <a href="Integrations/Orca">Orca integration</a></p>

<p align="center"><img src="docs/assets/switcher.png" alt="Find a scene by name, group or app" width="554"></p>

Keep a PDF and a browser window together for study. Start a second scene for development with its own browser window. Press **Control + Option + Space** to move between them. DeskLeaf remembers the visible windows when you leave each scene, including their order, display and position.

Native Swift menu bar app for macOS 14 or newer. Apple silicon and Intel. No account, cloud backend, subscription or Orca installation required. [MIT licensed](LICENSE).

## Install

Download the `-macOS.zip` archive from [Releases](https://github.com/zde2071-blip/DeskLeaf/releases), extract `DeskLeaf.app` and move it to Applications. Look for the leaf in the menu bar.

This preview uses an ad hoc signature. It has no Apple Developer ID signature or notarization, so macOS may block a downloaded copy. To build locally with Xcode 16 or newer or its Command Line Tools, run the following commands.

```sh
git clone https://github.com/zde2071-blip/DeskLeaf.git
cd DeskLeaf
./scripts/build.sh
open dist/DeskLeaf.app
```

## Try two scenes

1. Click the leaf and grant Accessibility in System Settings → Privacy & Security. Reopen the menu. If you want browser tabs restored, allow Automation for your browser when prompted.
2. Arrange your PDF and browser, choose **＋ → This desktop**, and name it “Study”.
3. Create an **Empty scene** called “Development”. DeskLeaf minimizes the previous windows. Open an editor and a different browser window.
4. Press **⌃⌥Space**, type “Study” and press Return. Development is saved when you leave. Use ↑ and ↓ to browse, Escape to dismiss, or assign shortcuts **⌃⌥1** through **⌃⌥9** in Edit scene.

<p align="center"><img src="docs/assets/menu.png" width="396" alt="The menu bar scene list and Show all windows control"></p>

### A scene has two layouts

**Latest** is replaced on departure. DeskLeaf does not continuously record activity. **Starting layout** is kept until you explicitly update it from the current scene’s ••• menu. You can restore it at any time.

Use Settings → Always visible to exclude apps from switching. Grouping is optional. **Show all windows** attempts to bring back windows minimized by DeskLeaf and leaves scene mode.

### What can be restored

DeskLeaf works with standard windows on the current visible macOS desktops. It reuses existing windows first, then tries to reopen identifiable local files and HTTP(S) pages. When identification fails, it warns you and keeps the previous scene visible. Newly opened windows may remain visible. Layouts use the available area of each display.

Full-screen Spaces, cross-Space moves, private windows, browser profiles, redirects, internal pages and apps with limited Accessibility support can affect recovery. Safari, Chrome, Edge and Brave tab capture depends on permissions and browser behavior. Unsaved edits, terminal processes, scroll positions and form data are outside the snapshot.

### Privacy

Scene data stays in `~/Library/Application Support/DeskLeaf/`, including the previous library revision. Window titles, file paths, display information and URLs with query parameters may be stored in plain text with owner-only permissions. Turn off browser tab capture or exclude sensitive apps before saving a scene. Disabling capture keeps existing records. Local Chromium session fallback is off by default.

DeskLeaf has no telemetry or sync service. Reopening pages makes ordinary browser requests. The optional [Orca bridge](Integrations/Orca) uses scene names, group names, IDs and the current selection. Never post your scene library or live URLs in a public issue.

## Develop

With Swift 6, Python 3 and Node.js 20.6 or newer installed, run `scripts/check.sh` for isolated switching tests, CLI and Orca bridge integration, and offscreen panel renders. Run `scripts/build.sh` and `scripts/verify-release.sh` to check the universal archives. See [credits](NOTICE.md) for upstream code.
