<p align="center"><img src="docs/assets/DeskLeaf.png" width="96" alt=""></p>
<h1 align="center">DeskLeaf</h1>
<p align="center"><strong>Keep the windows and tabs for one task together. Pick up where you left off.</strong></p>
<p align="center"><a href="README.md">简体中文</a> · <a href="https://github.com/zde2071-blip/DeskLeaf/releases/tag/v0.2.0">Download the 0.2.0 preview</a> · <a href="docs/development.md">Development</a> · <a href="LICENSE">MIT</a></p>

You have 10 tabs open. Six are for statistics and four are for a trip. Save the six study tabs, your PDF and your notes as “Statistics.” Press **⌃⌥0** to return to Desktop with all 10 original tabs intact. When you're ready to study again, press **⌃⌥Space** and choose Statistics.

<p align="center"><img src="docs/assets/switcher.png" width="820" alt="Scene overview showing Desktop and saved scenes with their window layouts, apps and shortcuts"></p>

DeskLeaf is a standalone native menu bar app for **macOS 14 or later on Apple silicon and Intel Macs**. No account or cloud service required. Screenshots show the app rendered with sample data.

## Install the preview

1. Download `DeskLeaf-0.2.0-macOS.zip` and `SHA256SUMS` from the [v0.2.0 release](https://github.com/zde2071-blip/DeskLeaf/releases/tag/v0.2.0). In the folder containing both files, run `shasum -a 256 -c SHA256SUMS` and check that the archive reports `OK`.
2. Unzip the archive, move `DeskLeaf.app` to Applications and open it. **This preview has an ad hoc signature only. It lacks Apple Developer ID signing and notarization.** macOS may block the download from opening. Keep Gatekeeper enabled. You can also [build from source](#build-from-source).
3. Click the leaf → **Allow**. In System Settings → Privacy & Security → Accessibility, let DeskLeaf read, move and minimize windows. Reopen the menu. If prompted, click **Check permission**. Allow Automation for each browser you want to capture.

Accessibility lets an app control other apps' interfaces. Grant it only to software you trust. See [Apple's guidance on permissions](https://support.apple.com/en-cn/guide/mac-help/mchl07817563/mac). Before upgrading, choose **Show all windows**, quit the previous version and [back up your library](docs/deployment.md).

## Pick six tabs out of ten

1. Arrange your PDF, notes and browser. Click the leaf → **＋ → Capture desktop** and name the scene “Statistics.”
2. Select the PDF and notes windows, click **Show tabs**, then deselect the four travel tabs. Each tab has a number, so you can select two copies of the same URL independently. Filtering only changes what's visible in the list. Check the totals at the bottom before saving.
3. Click **Create and enter**. Fully selected windows move into the new scene. DeskLeaf opens the six selected URLs in order in a separate browser window. Your original 10-tab window and unselected windows stay behind.

<p align="center"><img src="docs/assets/capture.png" width="900" alt="Creating Statistics with a layout preview and six Safari tabs selected alongside a PDF and notes"></p>

If tabs change or move, click **Refresh capture** and review your selection. You can also choose **Start empty**. DeskLeaf minimizes your current windows and remembers the new ones when you switch away.

## Switch and organize

| To | Use |
| --- | --- |
| Find a scene | **⌃⌥Space** (Control + Option + Space). Search by scene, group, app, window title, tab title or domain. Use the arrow keys, Return to switch and Esc to dismiss. |
| Jump to a scene | Assign **⌃⌥1** through **⌃⌥9** when creating or editing a scene. Settings → Direct shortcuts also offers **⌘0–9**, which can override browser shortcuts. |
| Return to Desktop | **⌃⌥0** brings back your everyday windows. Other scenes stay minimized. Use **⌘0** if you chose Command. |
| Organize scenes | Open **Manage** for Recents, Favorites and groups. Use the sliders on a card to edit windows and tabs, or **⋯** to duplicate a scene or move it to a group. |
| Keep chat in view | Select the whole app in Settings → Always visible. |

<p align="center"><img src="docs/assets/menu.png" width="28%" alt="Scene list and Manage in the menu bar"> <img src="docs/assets/library.png" width="69%" alt="Scene library with groups, favorites, recents and layout previews"></p>

**Latest** updates when you switch away, including newly opened windows. Quitting an app or restarting your Mac won’t trigger a save. Deselecting a window while editing sends it back to Desktop. **Starting layout** keeps the original arrangement. On a scene card, confirm **⋯ → Restore starting layout** to replace Latest with that arrangement. To choose a new starting point, confirm **Set starting layout** on the current scene.

## Recover windows

- **To reveal everything DeskLeaf minimized**, choose **Show all windows**. DeskLeaf records the departing layout before revealing those windows. The combined desktop is kept out of your scenes.
- **If a target can't be identified**, the previous desktop stays visible. Newly opened windows may remain. Reopen the missing window or deselect it in the destination scene. If Desktop is affected, use **Manage → Edit desktop contents**.
- **If tabs are missing**, keep the original browser window open. Check Automation permissions or select only readable tabs. Internal pages, private windows, multiple profiles and redirects can affect recovery in Safari, Chrome, Edge and Brave.

DeskLeaf reuses open windows first, then tries to reopen identifiable local documents and HTTP(S) pages. It positions standard windows relative to the available area of each display. Full-screen windows, other Spaces, floating panels and apps with limited Accessibility support may be unavailable. Save your work separately. Scenes don't preserve unsaved edits, terminal processes, forms or scroll positions.

## Optional tab sleep

Ordinary switching minimizes windows and leaves apps running. **Save drafts before putting a scene to sleep.** Pages reload when you return to a discarded tab and unsent forms may be lost.

<details>
<summary>Set up and use the optional extension for Chrome, Edge or Brave</summary>

1. In Settings, turn on **Remember browser tabs**, expand **Tab sleep** and click **Enable** for Chrome, Edge or Brave. This registers a local helper and reveals the extension folder.
2. On the browser's Extensions page, enable Developer mode, choose **Load unpacked** and select `DeskLeaf Tab Sleep`. Load it in just one profile per browser. The extension requests access to tab information and native messaging with the local helper. Return to Settings and click **Check connection**.
3. Switch away, then confirm **⋯ → Put scene to sleep** on the previous scene's card. The extension verifies minimized windows and skips active, pinned and audible tabs, among others. The count includes only background tabs the browser confirmed as discarded. A scene with no eligible tabs may stay on standby.

To uninstall, click **Disable** in Settings to unregister the helper, then remove the extension in the browser.

</details>

Without the extension, a scene can sleep only after its apps have quit and only if every item can reopen from its saved record. DeskLeaf never quits apps for you.

## Local data and privacy

Layout previews use window positions. DeskLeaf saves no screen images. The library and its backups live in `~/Library/Application Support/DeskLeaf/` as **plain text** with owner-only permissions. They may contain window and tab titles, file paths, display details and full URLs with sensitive query parameters.

**Remember browser tabs** is on by default. Turning it off stops new URL capture and automatic page reopening. Saved URLs remain and window titles may still be recorded. Add sensitive apps to **Always visible** before capturing. The optional fallback to local Chromium session files is off by default. DeskLeaf has no telemetry or cloud sync. Reopening pages makes ordinary browser requests. Redact titles and URLs in bug reports and keep your library private.

## Build from source

Use the Xcode 16 command line tools or newer.

```sh
git clone --branch v0.2.0 --depth 1 https://github.com/zde2071-blip/DeskLeaf.git
cd DeskLeaf
./scripts/build.sh
open dist/DeskLeaf.app
```

[Product](docs/product.md) · [Design decisions](docs/decisions.md) · [Development and testing](docs/development.md) · [Installation and rollback](docs/deployment.md) · [Credits](NOTICE.md)
