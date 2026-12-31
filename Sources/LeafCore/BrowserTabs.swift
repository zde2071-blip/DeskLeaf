import Foundation

package struct BrowserTabs: Equatable {
    package var urls: [String]
    package var titles: [String]
    package var selected: Int
    package var bounds: [Double]
    package var profile: String?
    package var identifier: String?

    package init(
        urls: [String], titles: [String], selected: Int, bounds: [Double] = [],
        profile: String? = nil, identifier: String? = nil
    ) {
        self.urls = urls
        self.titles = titles
        self.selected = selected
        self.bounds = bounds
        self.profile = profile
        self.identifier = identifier
    }

    package func apply(to record: inout WindowRecord) {
        let valid = urls.indices.compactMap { i in Destinations.web(urls[i]).map { (i, $0) } }
        let positions = valid.map(\.0)
        record.pages = valid.map(\.1)
        record.tabTitles = positions.map { titles.indices.contains($0) ? String(titles[$0].prefix(512)) : "" }
        record.selected = positions.firstIndex(of: selected) ?? 0
        record.incomplete = valid.count != urls.count || valid.isEmpty
        record.missingTabCount = record.incomplete ? urls.count - valid.count : nil
        record.tabOrder = record.incomplete ? positions : nil
        record.profile = profile
        record.browserSession = identifier
    }

    package static func assignments(_ scores: [[Int?]]) -> [Int: Int] {
        var matches: [Int: Int] = [:]
        for (index, row) in scores.enumerated() {
            guard let best = row.compactMap({ $0 }).max(), let winner = row.firstIndex(of: best),
                row.lastIndex(of: best) == winner
            else { continue }
            let competitor = scores.indices.contains { other in
                other != index && scores[other].indices.contains(winner) && (scores[other][winner] ?? -1) >= best
            }
            if !competitor { matches[index] = winner }
        }
        return matches
    }

    package var active: String? { urls.indices.contains(selected) ? Destinations.web(urls[selected]) : nil }

    private static func clean(_ title: String) -> String {
        title.replacingOccurrences(
            of: #"(?i)(?: - (?:睡眠|sleeping))? - (?:内存使用率|memory usage)\s*[-:：]\s*[\d.,]+\s*[kmgt]?b$"#,
            with: "", options: .regularExpression
        )
        .replacingOccurrences(of: #"(?i) - (?:睡眠|sleeping)$"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    package func score(record: WindowRecord, bounds: [Double], tabTitles: [String], selected: Int?) -> Int? {
        guard !urls.isEmpty, urls.count <= 128, urls.indices.contains(self.selected) else { return nil }
        let sameID = record.app == "com.apple.Safari" && identifier == String(record.key.number)
        let sameBounds =
            self.bounds.count == 4 && bounds.count == 4 && zip(self.bounds, bounds).allSatisfy { abs($0 - $1) <= 3 }
        let ordered = !tabTitles.isEmpty && tabTitles.map(Self.clean) == titles.map(Self.clean)
        let sameActive = record.pages.first != nil && active == record.pages.first
        let sameTitle =
            titles.indices.contains(self.selected) && !titles[self.selected].isEmpty
            && (record.title == titles[self.selected] || record.title.hasPrefix(titles[self.selected] + " - "))
        if profile != nil {
            // Session files can lag real tab closures. Require the live strip and its selection.
            guard ordered, selected == self.selected, record.pages.isEmpty || sameActive else { return nil }
        }
        guard sameID || ordered || (sameBounds && (sameActive || sameTitle)) else { return nil }
        if !tabTitles.isEmpty && !ordered && !sameID && !sameActive { return nil }
        if !record.pages.isEmpty && !sameActive { return nil }
        return (sameID ? 64 : 0) + (ordered ? 32 : 0) + (sameBounds ? 16 : 0) + (sameActive ? 8 : 0)
            + (sameTitle ? 4 : 0) + (selected == self.selected ? 2 : 0)
    }
}

package enum ChromiumSession {
    private struct Tab {
        var window: Int?
        var position = 0
        var selected = 0
        var entries: [Int: (String, String)] = [:]

        mutating func prune(_ start: Int, _ count: Int) {
            guard start >= 0, count > 0 else { return }
            var kept: [Int: (String, String)] = [:]
            for (index, page) in entries {
                if index < start {
                    kept[index] = page
                } else if index >= start + count {
                    kept[index - count] = page
                }
            }
            if selected >= start { selected = max(start - 1, selected - count) }
            entries = kept
        }
    }

    package static func parse(_ data: Data, profile: String) -> [BrowserTabs] {
        guard data.count >= 8, data.count <= 32 * 1024 * 1024, data.prefix(4) == Data("SNSS".utf8),
            Destinations.validProfile(profile)
        else { return [] }
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            func int(_ offset: Int) -> Int {
                Int(Int32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: Int32.self)))
            }
            guard [1, 3].contains(int(4)) else { return [] }
            var tabs: [Int: Tab] = [:]
            var chosen: [Int: Int] = [:]
            var bounds: [Int: [Double]] = [:]
            var closed = Set<Int>()
            var cursor = 8
            var commands = 0
            while cursor + 3 <= data.count {
                commands += 1
                guard commands <= 150_000, tabs.count <= 8192 else { return [] }
                let size = Int(UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: cursor, as: UInt16.self)))
                let command = bytes[cursor + 2]
                let start = cursor + 3
                let length = size - 1
                guard size > 0, start + length <= data.count else { break }
                cursor = start + length
                guard length >= 4 else { continue }
                let id = int(start)
                if command == 16 { tabs.removeValue(forKey: id) }
                if command == 17 { closed.insert(id) }
                guard length >= 8 else { continue }
                let value = int(start + 4)
                switch command {
                case 0: tabs[value, default: Tab()].window = id
                case 2: tabs[id, default: Tab()].position = value
                case 5: tabs[id]?.prune(value, Int(Int32.max))
                case 6:
                    guard length >= 20, id == length - 4 else { continue }
                    let index = int(start + 8)
                    let urlLength = int(start + 12)
                    guard (0...16384).contains(urlLength) else { continue }
                    let titleOffset = 16 + ((urlLength + 3) / 4) * 4
                    guard titleOffset + 4 <= length else { continue }
                    let count = int(start + titleOffset)
                    guard (0...4096).contains(count), titleOffset + 4 + 2 * count <= length else { continue }
                    let from = start + titleOffset + 4
                    let title = String(bytes: bytes[from..<(from + 2 * count)], encoding: .utf16LittleEndian) ?? ""
                    let url = String(decoding: bytes[(start + 16)..<(start + 16 + urlLength)], as: UTF8.self)
                    tabs[value, default: Tab()].entries[index] = (url, title)
                case 7: tabs[id, default: Tab()].selected = value
                case 8: chosen[id] = value
                case 11: tabs[id]?.prune(0, value)
                case 14 where length >= 24:
                    let y = int(start + 8)
                    bounds[id] = [value, y, value + int(start + 12), y + int(start + 16)].map(Double.init)
                case 24 where length >= 12: tabs[id]?.prune(value, int(start + 8))
                default: break
                }
            }
            var windows: [Int: [(Int, String, String)]] = [:]
            for tab in tabs.values {
                guard let id = tab.window, !closed.contains(id), let (url, title) = tab.entries[tab.selected] else {
                    continue
                }
                windows[id, default: []].append((tab.position, url, title))
            }
            return windows.compactMap { id, entries -> BrowserTabs? in
                let sorted = entries.sorted { $0.0 < $1.0 }
                guard let selected = sorted.firstIndex(where: { $0.0 == (chosen[id] ?? 0) }),
                    Set(sorted.map { $0.0 }).count == sorted.count
                else { return nil }
                return BrowserTabs(
                    urls: sorted.map { $0.1 }, titles: sorted.map { $0.2 },
                    selected: selected, bounds: bounds[id] ?? [], profile: profile)
            }
        }
    }
}
