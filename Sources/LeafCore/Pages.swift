import Foundation

package func text(_ chinese: String, _ english: String) -> String {
    let language =
        UserDefaults.standard.string(forKey: "DeskLeafLanguage") ?? Locale.preferredLanguages.first ?? "en"
    return language.lowercased().hasPrefix("zh") ? chinese : english
}

package struct LeafFailure: LocalizedError {
    package let message: String
    package init(_ message: String) { self.message = message }
    package var errorDescription: String? { message }
}

package struct WindowID: Codable, Hashable, Sendable {
    package var pid: Int32
    package var launch: Int64
    package var number: UInt32
    package init(pid: Int32, launch: Int64, number: UInt32) {
        self.pid = pid
        self.launch = launch
        self.number = number
    }
}

package struct WindowRecord: Codable, Equatable, Sendable {
    package var app: String
    package var name: String
    package var title: String
    package var key: WindowID
    package var display: String
    package var frame: [Double]
    package var document: String?
    package var pages: [String]
    package var selected: Int
    package var profile: String?
    package var incomplete: Bool
    package var tabTitles: [String]?
    package var missingTabCount: Int?
    package var separate: Bool?
    package var tabOrder: [Int]?
    package var browserSession: String?

    package func tabTitle(_ index: Int) -> String {
        guard pages.indices.contains(index) else { return "" }
        if let titles = tabTitles, titles.indices.contains(index), !titles[index].isEmpty { return titles[index] }
        return URL(string: pages[index])?.host ?? pages[index]
    }

    package var displayTitle: String {
        if !title.isEmpty { return title }
        if let document, let url = URL(string: document), url.isFileURL { return url.lastPathComponent }
        return name
    }

    package init(
        app: String, name: String, title: String, key: WindowID, display: String = "",
        frame: [Double] = [0, 0, 1, 1], document: String? = nil,
        pages: [String] = [], selected: Int = 0, profile: String? = nil, incomplete: Bool = false
    ) {
        self.app = app
        self.name = name
        self.title = title
        self.key = key
        self.display = display
        self.frame = frame
        self.document = document
        self.pages = pages
        self.selected = selected
        self.profile = profile
        self.incomplete = incomplete
    }

    package var isBrowser: Bool { Destinations.browsers.contains(app) }
    package var canOpen: Bool {
        if isBrowser { return !incomplete && !pages.isEmpty && pages.allSatisfy { Destinations.web($0) != nil } }
        return document.flatMap { Destinations.document($0, app: app) } != nil
    }
}

package enum Destinations {
    package static let chromium: Set<String> = ["com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser"]
    package static let browsers = chromium.union(["com.apple.Safari"])

    package static func web(_ string: String) -> String? {
        guard string.utf8.count <= 16384, !string.contains("\\"),
            string.rangeOfCharacter(from: .controlCharacters) == nil,
            var parts = URLComponents(string: string),
            let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil
        else { return nil }
        parts.scheme = scheme
        parts.host = host.lowercased()
        if parts.path.isEmpty { parts.path = "/" }
        return parts.url?.absoluteString
    }

    package static func document(_ string: String, app: String) -> String? {
        guard !string.isEmpty, string.utf8.count <= 16384,
            string.rangeOfCharacter(from: .controlCharacters) == nil
        else { return nil }
        if app == "md.obsidian", let parts = URLComponents(string: string), parts.scheme == "obsidian",
            parts.host == "open", parts.user == nil, parts.password == nil,
            let vault = parts.queryItems?.first(where: { $0.name == "vault" })?.value, !vault.isEmpty
        {
            return self.vault(vault)
        }
        guard !browsers.contains(app) else { return nil }
        if !string.hasPrefix("/") {
            guard let decoded = string.removingPercentEncoding,
                decoded.rangeOfCharacter(from: .controlCharacters) == nil
            else { return nil }
        }
        let url = string.hasPrefix("/") ? URL(fileURLWithPath: string) : URL(string: string)
        guard let url, url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost",
            url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
            url.path.hasPrefix("/"), url.path.rangeOfCharacter(from: .controlCharacters) == nil
        else { return nil }
        return url.standardizedFileURL.absoluteString
    }

    package static func vault(_ name: String) -> String? {
        var parts = URLComponents()
        parts.scheme = "obsidian"
        parts.host = "open"
        parts.queryItems = [.init(name: "vault", value: name)]
        return parts.string?.replacingOccurrences(of: "+", with: "%2B")
    }

    package static func obsidianLink(title: String) -> String? {
        let parts = title.components(separatedBy: " - ")
        guard let suffix = parts.last, suffix == "Obsidian" || suffix.hasPrefix("Obsidian "),
            let name = parts.dropLast().last, !name.isEmpty
        else { return nil }
        return vault(name)
    }

    package static func validProfile(_ name: String) -> Bool {
        name == "Default" || name.range(of: #"^Profile [0-9]{1,6}\z"#, options: .regularExpression) != nil
    }
}

package struct Snapshot: Codable, Equatable, Sendable {
    package var windows: [WindowRecord]
    package var date: Date
    package init(_ windows: [WindowRecord], date: Date = Date()) {
        self.windows = windows
        self.date = date
    }
}

package struct Page: Codable, Identifiable, Equatable, Sendable {
    package var id: UUID
    package var name: String
    package var symbol: String
    package var group: String
    package var digit: Int?
    package var initial: Snapshot
    package var latest: Snapshot
    package var initialCopies: [WindowID: WindowID]?
    package var favorite: Bool?
    package var lastUsed: Date?
    package var omitted: Set<WindowID>?
    package var sleeping: RestState?

    package var isFavorite: Bool { favorite == true }
    package var lastVisit: Date { lastUsed ?? latest.date }
    package var tabCount: Int { latest.windows.reduce(0) { $0 + $1.pages.count } }

    package func matches(_ query: String) -> Bool {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty || name.localizedCaseInsensitiveContains(key) || group.localizedCaseInsensitiveContains(key)
        {
            return true
        }
        return latest.windows.contains { w in
            w.name.localizedCaseInsensitiveContains(key) || w.title.localizedCaseInsensitiveContains(key)
                || w.tabTitles?.contains { $0.localizedCaseInsensitiveContains(key) } == true
                || w.pages.contains { (URL(string: $0)?.host ?? "").localizedCaseInsensitiveContains(key) }
        }
    }

    package init(
        id: UUID = UUID(), name: String, symbol: String = "leaf", group: String = "",
        digit: Int? = nil, initial: Snapshot
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.group = group
        self.digit = digit
        self.initial = initial
        self.latest = initial
    }
}

package struct Pin: Codable, Hashable, Sendable {
    package let app: String
    package let name: String
    package init(app: String, name: String) {
        self.app = app
        self.name = name
    }
}

package struct RestState: Codable, Equatable, Sendable {
    package var releasedTabs: Int
    package var offline: Bool
    package var date: Date
    package init(releasedTabs: Int = 0, offline: Bool, date: Date = Date()) {
        self.releasedTabs = releasedTabs
        self.offline = offline
        self.date = date
    }
}

package struct Catalog: Codable, Equatable, Sendable {
    package var version = 2
    package var desktop: Snapshot?
    package var recovering: Bool?
    package var commandDigits: Bool?
    package var tabBridge: Bool?
    package var desktopOmissions: Set<WindowID>?

    package var onDesktop: Bool { active == nil && recovering != true }
    package var digitsPrefix: String { commandDigits == true ? "⌘" : "⌃⌥" }
    package static let desktopID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    package var currentID: UUID? { recovering == true ? nil : active ?? Self.desktopID }
    package var desktopPage: Page {
        Page(
            id: Self.desktopID, name: text("普通桌面", "Desktop"), symbol: "macwindow", digit: 0,
            initial: desktop ?? Snapshot([]))
    }
    package func owners(except id: UUID?) -> Set<WindowID> {
        let groups =
            pages.filter { $0.id != id }.map(\.latest) + (id == Self.desktopID ? [] : [desktop].compactMap { $0 })
        return Set(groups.flatMap(\.windows).filter { $0.separate != true }.map(\.key))
    }

    package func excluded(from id: UUID?) -> Set<WindowID> {
        if id == Self.desktopID { return desktopOmissions ?? [] }
        return pages.first { $0.id == id }?.omitted ?? []
    }

    package var recent: [Page] {
        pages.sorted {
            $0.lastVisit == $1.lastVisit
                ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : $0.lastVisit > $1.lastVisit
        }
    }
    package var pages: [Page] = []
    package var active: UUID?
    package var pins: [Pin] = []
    package var parked: Set<WindowID> = []
    package var captureTabs = true
    package var sessionFallback = false
    package var shortcut = 0
    package init() {}

    package var current: Page? { pages.first { $0.id == active } }
    package var pinned: Set<String> { Set(pins.map(\.app)) }
    package var groups: [String] {
        var known = Set<String>()
        return pages.compactMap { known.insert($0.group).inserted ? $0.group : nil }
    }

    package func page(_ id: UUID) throws -> Page {
        guard let page = pages.first(where: { $0.id == id }) else {
            throw LeafFailure(text("找不到这个场景。", "Scene not found."))
        }
        return page
    }

    package mutating func edit(_ id: UUID, _ update: (inout Page) -> Void) throws {
        guard let index = pages.firstIndex(where: { $0.id == id }) else {
            throw LeafFailure(text("找不到这个场景。", "Scene not found."))
        }
        update(&pages[index])
    }

    package mutating func upgrade() {
        guard version == 1 else { return }
        var claimed = Set<WindowID>()
        let order =
            pages.indices.filter { pages[$0].id == active } + pages.indices.filter { pages[$0].id != active }
        for index in order {
            for n in pages[index].latest.windows.indices {
                let record = pages[index].latest.windows[n]
                if !claimed.insert(record.key).inserted {
                    pages[index].latest.windows[n].separate = true
                    if let pos = pages[index].initial.windows.firstIndex(where: { $0.key == record.key }) {
                        pages[index].initial.windows[pos].separate = true
                    }
                }
            }
        }
        version = 2
    }

    package func validate() throws {
        let error = LeafFailure(text("场景数据无效，原文件已保留。", "Invalid scene data. The original file was preserved."))
        guard (1...2).contains(version), !pages.contains(where: { $0.id == Self.desktopID }),
            Set(pages.map(\.id)).count == pages.count,
            active == nil || current != nil, pins.count == pinned.count, (0...2).contains(shortcut)
        else { throw error }
        var names = Set<String>()
        var hotkeys = Set<Int>()
        for page in pages {
            guard !page.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                page.name.count <= 64, page.group.count <= 48,
                (page.name + page.group).rangeOfCharacter(from: .controlCharacters) == nil
            else {
                throw LeafFailure(
                    text(
                        "场景名称需要 1–64 个字符，分组最多 48 个字符。",
                        "Use 1–64 characters for the name and up to 48 for the group."))
            }
            guard names.insert(page.name.lowercased()).inserted else {
                throw LeafFailure(text("已有同名场景，请换一个名称。", "A scene with this name already exists."))
            }
            if let digit = page.digit, !(1...9).contains(digit) || !hotkeys.insert(digit).inserted {
                throw LeafFailure(text("该快捷键已被占用。", "That shortcut is already assigned."))
            }
        }
        for snap in pages.flatMap({ [$0.initial, $0.latest] }) + [desktop].compactMap({ $0 }) {
            guard Set(snap.windows.map(\.key)).count == snap.windows.count else { throw error }
            for w in snap.windows {
                guard !w.app.isEmpty, !w.name.isEmpty, w.key.pid > 0, w.key.number > 0,
                    SceneGeometry.valid(w.frame), w.pages.count <= 128,
                    w.tabTitles.map({ $0.count == w.pages.count }) != false,
                    w.tabOrder.map({
                        $0.count == w.pages.count && Set($0).count == $0.count
                            && $0.allSatisfy { (0..<128).contains($0) }
                    }) != false,
                    w.missingTabCount.map({ (0...128).contains($0) }) != false,
                    w.pages.isEmpty || (w.isBrowser && w.pages.indices.contains(w.selected)),
                    w.pages.allSatisfy({ Destinations.web($0) != nil }),
                    w.profile.map(Destinations.validProfile) != false,
                    w.document.map({ Destinations.document($0, app: w.app) != nil }) != false
                else { throw error }
            }
        }
    }
}
