import AppKit
import ApplicationServices
import LeafCore

@MainActor
package final class MacDesktop: DesktopDriver {
    private var cache: [WindowID: DesktopWindow] = [:]
    private var displays: [SceneDisplay] = []
    private var evidence: [WindowID: BrowserCapture.TabEvidence] = [:]
    package static var permitted: Bool { AXIsProcessTrusted() }
    package static var canReadSpaces: Bool { !WindowSpaces.activeDisplaySpaces().isEmpty }
    package static var background: Bool {
        ProcessInfo.processInfo.environment["ORCA_BACKGROUND_LAUNCH"] == "1"
    }

    package init() {}

    package static func openPermissions() {
        guard !background else { return }
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(prompt),
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        {
            NSWorkspace.shared.open(url)
        }
    }

    package static func runningApps() -> [Pin] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications.compactMap { app -> Pin? in
            guard app.activationPolicy == .regular, let bundle = app.bundleIdentifier,
                app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                seen.insert(bundle).inserted
            else { return nil }
            return Pin(app: bundle, name: app.localizedName ?? bundle)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func requireDesktop() throws {
        guard !Self.background else { throw LeafFailure("Headless runs never control the desktop.") }
        guard !SessionLockProbe.isLocked() else {
            throw LeafFailure(text("请先解锁 Mac。", "Unlock your Mac first."))
        }
        guard Self.permitted else {
            throw LeafFailure(text("请在系统设置中允许一页使用辅助功能。", "Allow DeskLeaf in System Settings → Accessibility."))
        }
    }

    package func inventory(_ settings: Catalog, lookingFor: Set<String>) async throws -> Inventory {
        try requireDesktop()
        var scan = SceneDesktop(targetBundles: lookingFor, excluding: settings.pinned)
        guard scan.displays.contains(where: { $0.space?.isUserSpace == true }) else {
            throw LeafFailure(text("请退出系统全屏，再切换场景。", "Leave full screen before switching scenes."))
        }
        guard scan.unreadable.isEmpty else {
            let apps = scan.unreadable.joined(separator: ", ")
            throw LeafFailure(text("暂时无法读取 \(apps)，保留当前场景。", "\(apps) did not respond. Your scene is unchanged."))
        }
        evidence = BrowserCapture.enrich(&scan.windows, settings: settings)
        displays = scan.displays
        cache = Dictionary(uniqueKeysWithValues: scan.windows.map { ($0.record.key, $0) })
        return Inventory(
            visible: scan.windows.filter(\.visible).map(\.record),
            other: scan.windows.filter { !$0.visible }.map(\.record))
    }

    private func launch(_ record: WindowRecord) async throws {
        guard record.canOpen,
            let application = NSWorkspace.shared.urlForApplication(withBundleIdentifier: record.app)
        else {
            throw LeafFailure(
                text("无法打开 \(record.name)，已保留原场景。", "Could not launch \(record.name). Your scene stays visible."))
        }
        if Destinations.chromium.contains(record.app) {
            guard let executable = Bundle(url: application)?.executableURL else {
                throw LeafFailure(text("找不到浏览器。", "Browser not found."))
            }
            let process = Process()
            process.executableURL = executable
            var arguments = ["--new-window"]
            if let profile = record.profile, Destinations.validProfile(profile) {
                arguments.append("--profile-directory=" + profile)
            }
            process.arguments = arguments + record.pages
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
        } else if record.app == "com.apple.Safari" {
            try openSafariWindow(record.pages, selected: record.selected)
        } else if let raw = record.document, let safe = Destinations.document(raw, app: record.app),
            let url = URL(string: safe)
        {
            if url.isFileURL {
                let disallowed: Set<String> = [
                    "app", "command", "workflow", "scpt", "scptd", "sh", "tool", "shortcut", "action", "pkg",
                    "mpkg", "webloc", "inetloc", "terminal", "wflow",
                ]
                guard FileManager.default.fileExists(atPath: url.path),
                    !disallowed.contains(url.resolvingSymlinksInPath().pathExtension.lowercased()),
                    !FileManager.default.isExecutableFile(atPath: url.path)
                        || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                else {
                    throw LeafFailure(
                        text(
                            "「\(url.lastPathComponent)」已移动或无法安全打开。请找回文件或编辑场景。原桌面仍可用。",
                            "“\(url.lastPathComponent)” moved or can’t reopen safely. Locate the file or edit the scene. Your desktop stays visible."
                        ))
                }
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            configuration.promptsUserIfNeeded = false
            _ = try await NSWorkspace.shared.open(
                [url], withApplicationAt: application, configuration: configuration)
        }
    }

    package func open(_ record: WindowRecord, settings: Catalog) async throws -> WindowRecord {
        try requireDesktop()
        if record.isBrowser && !settings.captureTabs {
            throw LeafFailure(
                text(
                    "记住浏览器标签已关闭，无法核对补开的网页。已保留原场景。",
                    "Enable browser tab capture to verify reopened pages. Your scene stays visible."))
        }
        let before = Set(cache.keys)
        try await launch(record)
        let deadline = ContinuousClock.now + .seconds(8)
        var attempted = Set<WindowID>()
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(140))
            try requireDesktop()
            var scan = SceneDesktop(targetBundles: [record.app], includeVisible: false)
            scan.windows.removeAll { before.contains($0.record.key) }
            if scan.windows.isEmpty { continue }
            let info = BrowserCapture.enrich(&scan.windows, settings: settings)
            let exact = WindowMatching.resolve([record], in: scan.windows.map(\.record))
            let found: DesktopWindow?
            if case let .use(key) = exact[0] {
                found = scan.windows.first { $0.record.key == key }
            } else if scan.windows.count == 1, let only = scan.windows.first,
                !record.isBrowser, only.record.document == nil, record.title == only.record.title,
                !record.title.isEmpty
            {
                found = only
            } else {
                found = nil
            }
            if let window = found {
                cache[window.record.key] = window
                evidence[window.record.key] = info[window.record.key]
                return window.record
            }
            if !attempted.isDisjoint(with: scan.windows.map(\.record.key)) {
                try await Task.sleep(for: .milliseconds(180))
            }
            attempted.formUnion(scan.windows.map(\.record.key))
        }
        throw UnverifiedOpen(
            attempted,
            message:
                text(
                    "未能确认 \(record.name) 新打开的窗口，请检查后重试。原场景已保留。",
                    "Could not verify the new \(record.name) window. Check it and try again. The previous scene remains visible."
                ))
    }

    private func valid(_ window: DesktopWindow) -> Bool {
        guard !Self.background, !window.app.isTerminated, !SessionLockProbe.isLocked(),
            let id = try? AccessibilityWindowIdentity.windowID(of: window.element),
            id == window.record.key.number, let space = window.display.space
        else { return false }
        return WindowSpaces.spaceIDs(of: id).contains(space.id)
    }

    package func place(_ target: WindowRecord, on key: WindowID) -> Bool {
        guard let window = cache[key], valid(window),
            let display = displays.first(where: { $0.uuid == target.display && $0.space?.isUserSpace == true })
                ?? displays.first(where: { $0.space?.isUserSpace == true }), restoreVisibility(window)
        else { return false }
        let destination = SceneGeometry.destination(
            frame: target.frame, placement: nil,
            current: window.frame, display: display.visibleFrame)
        guard setFrame(window, in: destination), raiseWindow(window) else { return false }
        if !target.incomplete, target.pages.count > 1, target.pages == window.record.pages,
            target.selected != window.record.selected
        {
            if target.app == "com.apple.Safari", let scriptID = evidence[key]?.scriptID {
                guard BrowserCapture.selectSafariTab(target.selected, id: scriptID) else { return false }
            } else if Destinations.chromium.contains(target.app) {
                let selected =
                    evidence[key]?.scriptID.map {
                        BrowserCapture.selectChromiumTab(target.selected, id: $0, app: target.app)
                    } ?? false
                guard
                    selected
                        || window.selectBrowserTab(
                            index: target.selected, urls: target.pages, titles: evidence[key]?.titles)
                else { return false }
            }
        }
        return PermissionTrustSettling.settle(timeoutMs: 600, intervalMs: 40) {
            let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, key.number) as? [[String: Any]]
            return rows?.first?[kCGWindowIsOnscreen as String] as? Bool == true
        }.settled
    }

    package func minimize(_ key: WindowID) -> Bool {
        guard let window = cache[key], valid(window), window.visible else { return false }
        return setWindowMinimized(window, true)
    }

    package func rest(_ candidates: [WindowRecord]) async throws -> Int {
        try requireDesktop()
        let linked = candidates.filter { BrowserConnection.installed($0.app) }
        guard !linked.isEmpty else { return 0 }
        let ids = Set(linked.map(\.key))
        let apps = Set(linked.map(\.app))
        var scan = SceneDesktop(targetBundles: apps, includeVisible: false)
        guard scan.unreadable.isEmpty else { return 0 }
        _ = BrowserCapture.enrich(&scan.windows, settings: Catalog())
        let verified = scan.windows.compactMap { window -> WindowRecord? in
            let current = window.record
            guard ids.contains(current.key), window.minimized, !window.visible, valid(window),
                let saved = candidates.first(where: { $0.key == current.key }),
                current.app == saved.app, let sessionID = saved.browserSession, current.browserSession == sessionID,
                current.pages == saved.pages, current.selected == saved.selected, current.canOpen
            else { return nil }
            return current
        }
        guard !verified.isEmpty else { return 0 }
        return try await TabSleep.send(verified)
    }

    package func retired(_ keys: Set<WindowID>) -> Set<WindowID> {
        guard !Self.background else { return [] }
        let owners = Dictionary(grouping: NSWorkspace.shared.runningApplications, by: { $0.processIdentifier })
        return keys.filter { key in
            guard let owner = owners[key.pid]?.first else { return true }
            guard let launch = owner.launchDate else { return false }
            return owner.isTerminated || Int64(launch.timeIntervalSince1970 * 1000) != key.launch
        }
    }

    package func recover(_ keys: Set<WindowID>) -> Set<WindowID> {
        guard !keys.isEmpty else { return [] }
        guard (try? requireDesktop()) != nil else { return keys }
        let scan = SceneDesktop(onlyPID: Set(keys.map(\.pid)))
        let current = Dictionary(uniqueKeysWithValues: scan.windows.map { ($0.record.key, $0) })
        return keys.filter { key in
            guard let window = current[key] else {
                guard let app = NSRunningApplication(processIdentifier: key.pid), let launch = app.launchDate,
                    Int64(launch.timeIntervalSince1970 * 1000) == key.launch
                else { return false }
                return !WindowSpaces.spaceIDs(of: key.number).isEmpty
            }
            return window.minimized && (!valid(window) || !setWindowMinimized(window, false))
        }
    }
}
