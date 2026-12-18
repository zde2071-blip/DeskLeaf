import AppKit
import LeafCore

@MainActor
enum BrowserCapture {
    struct TabEvidence {
        var scriptID: String?
        var titles: [String]?
    }

    private static func rows(for app: String) -> [BrowserTabs] {
        guard Destinations.browsers.contains(app),
            !NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty
        else { return [] }
        let safari = app == "com.apple.Safari"
        let selected = safari ? "index of current tab of w" : "active tab index of w"
        let activeTab = safari ? "current tab" : "active tab"
        let title = safari ? "name" : "title"
        let privateCheck = safari ? "" : #"if (mode of w as text) is "incognito" then error "private""#
        let source = """
            set results to {}
            with timeout of 2 seconds
                if application id "\(app)" is not running then return results
                tell application id "\(app)"
                    repeat with w in windows
                        try
                            \(privateCheck)
                            set names to \(title) of every tab of w
                            set addresses to URL of every tab of w
                            set chosen to 1
                            try
                                set chosen to \(selected)
                            on error
                                set activeURL to URL of \(activeTab) of w
                                repeat with idx from 1 to count of addresses
                                    if (item idx of addresses) is activeURL then set chosen to idx
                                end repeat
                            end try
                            set end of results to {(id of w) as text, bounds of w, chosen, names, addresses}
                        end try
                    end repeat
                end tell
            end timeout
            return results
            """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: source)?.executeAndReturnError(&error), error == nil,
            result.numberOfItems > 0, result.numberOfItems < 512
        else { return [] }
        return (1...result.numberOfItems).compactMap { i in
            guard let row = result.atIndex(i), let bounds = row.atIndex(2), bounds.numberOfItems == 4,
                let chosen = row.atIndex(3)?.int32Value, let names = row.atIndex(4),
                let addresses = row.atIndex(5), names.numberOfItems == addresses.numberOfItems,
                (1...128).contains(addresses.numberOfItems)
            else { return nil }
            let range = 1...addresses.numberOfItems
            return BrowserTabs(
                urls: range.map { addresses.atIndex($0)?.stringValue ?? "" },
                titles: range.map { names.atIndex($0)?.stringValue ?? "" },
                selected: Int(chosen) - 1, bounds: (1...4).map { Double(bounds.atIndex($0)?.int32Value ?? 0) },
                identifier: row.atIndex(1)?.stringValue)
        }
    }

    private static func sessionRows(_ app: String) -> [BrowserTabs] {
        let paths = [
            "com.microsoft.edgemac": "Microsoft Edge", "com.google.Chrome": "Google/Chrome",
            "com.brave.Browser": "BraveSoftware/Brave-Browser",
        ]
        let fileManager = FileManager.default
        guard let relative = paths[app] else { return [] }
        let root = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(relative)
        let folders =
            (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        var result: [BrowserTabs] = []
        for folder in folders.filter({ Destinations.validProfile($0.lastPathComponent) }).prefix(12) {
            let directory = folder.appendingPathComponent("Sessions")
            guard directory.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/"),
                let urls = try? fileManager.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: [.fileSizeKey]),
                let url = urls.filter({
                    $0.lastPathComponent.range(of: #"^Session_[0-9]+$"#, options: .regularExpression) != nil
                })
                .max(by: {
                    $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
                }),
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
                ),
                values.isRegularFile == true, values.isSymbolicLink != true, let length = values.fileSize,
                (8...(32 * 1024 * 1024)).contains(length),
                let data = try? Data(contentsOf: url, options: .mappedIfSafe)
            else { continue }
            result += ChromiumSession.parse(data, profile: folder.lastPathComponent)
        }
        return result
    }

    static func enrich(_ windows: inout [DesktopWindow], settings: Catalog) -> [WindowID: TabEvidence] {
        var evidence: [WindowID: TabEvidence] = [:]
        let indices = windows.indices.filter {
            windows[$0].record.isBrowser && !settings.pinned.contains(windows[$0].record.app)
        }
        for (app, group) in Dictionary(grouping: indices, by: { windows[$0].record.app }) {
            if !settings.captureTabs {
                for i in group {
                    windows[i].record.pages = []
                    windows[i].record.incomplete = true
                }
                continue
            }
            var candidates = rows(for: app)
            var fallback: [BrowserTabs]?
            for i in group {
                let window = windows[i]
                let frame = window.frame
                let bounds = [frame.minX, frame.minY, frame.maxX, frame.maxY].map { Double($0) }
                let strip = Destinations.chromium.contains(app) ? browserTabStrip(window.element) : nil
                let titles = strip?.complete == true ? strip?.titles ?? [] : []
                func match(_ options: inout [BrowserTabs]) -> BrowserTabs? {
                    let ranking = options.indices.compactMap { index -> (Int, Int)? in
                        guard
                            let score = options[index].score(
                                record: window.record, bounds: bounds,
                                tabTitles: titles, selected: strip?.selected)
                        else { return nil }
                        return (index, score)
                    }.sorted { $0.1 > $1.1 }
                    guard let first = ranking.first, !ranking.dropFirst().contains(where: { $0.1 == first.1 })
                    else { return nil }
                    return options.remove(at: first.0)
                }
                var matched = match(&candidates)
                if matched == nil, settings.sessionFallback, !titles.isEmpty {
                    if fallback == nil { fallback = sessionRows(app) }
                    matched = match(&fallback!)
                }
                guard let row = matched else {
                    windows[i].record.pages = []
                    windows[i].record.incomplete = true
                    continue
                }
                let pages = row.urls.compactMap(Destinations.web)
                windows[i].record.pages = pages
                windows[i].record.selected = max(0, min(row.selected, pages.count - 1))
                windows[i].record.incomplete = pages.count != row.urls.count || pages.isEmpty
                windows[i].record.profile = row.profile
                evidence[window.record.key] = TabEvidence(
                    scriptID: row.identifier, titles: titles.count == row.urls.count ? titles : nil)
            }
        }
        return evidence
    }

    static func selectSafariTab(_ index: Int, id: String) -> Bool {
        guard let window = Int64(id), window > 0, (0..<128).contains(index) else { return false }
        let source = """
            with timeout of 2 seconds
                tell application id "com.apple.Safari"
                    set current tab of window id \(window) to tab \(index + 1) of window id \(window)
                end tell
            end timeout
            """
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil
    }
}
