import Foundation

package struct CaptureSelection: Equatable, Sendable {
    package let source: Snapshot
    package let origin: UUID?
    package let attempt = UUID()
    package private(set) var included: Set<WindowID>
    private var tabs: [WindowID: Set<Int>] = [:]

    package init(_ snapshot: Snapshot, excluding: Set<WindowID> = [], origin: UUID? = nil) {
        self.origin = origin
        source = snapshot
        included = Set(snapshot.windows.map(\.key)).subtracting(excluding)
    }

    package var windows: [WindowRecord] { source.windows }
    package var allSelected: Bool { included.count == windows.count && tabs.isEmpty }
    package var isEmpty: Bool { included.isEmpty }
    package var tabCount: Int { windows.reduce(0) { $0 + chosen($1).count } }

    package mutating func selectAll(_ flag: Bool) {
        included = flag ? Set(windows.map(\.key)) : []
        tabs.removeAll()
    }

    package func chosen(_ window: WindowRecord) -> Set<Int> {
        guard included.contains(window.key) else { return [] }
        return tabs[window.key] ?? Set(window.pages.indices)
    }

    package mutating func select(_ window: WindowRecord, _ flag: Bool) {
        tabs[window.key] = nil
        if flag { included.insert(window.key) } else { included.remove(window.key) }
    }

    package mutating func select(_ window: WindowRecord, tab index: Int, _ flag: Bool) {
        guard window.pages.indices.contains(index) else { return }
        var current = chosen(window)
        if flag { current.insert(index) } else { current.remove(index) }
        select(window, !current.isEmpty)
        if !current.isEmpty && (current.count < window.pages.count || window.incomplete) {
            tabs[window.key] = current
        }
    }

    package var omitted: Set<WindowID> {
        Set(windows.map(\.key)).subtracting(included).union(tabs.keys)
    }

    package var records: [WindowRecord] {
        windows.compactMap { original in
            guard included.contains(original.key) else { return nil }
            guard let chosen = tabs[original.key] else { return original }
            let order = chosen.sorted()
            var subset = original
            subset.pages = order.map { original.pages[$0] }
            subset.tabTitles = order.map { original.tabTitle($0) }
            subset.selected = order.firstIndex(of: original.selected) ?? 0
            subset.title = subset.tabTitle(subset.selected)
            subset.incomplete = false
            subset.tabOrder = nil
            subset.missingTabCount = nil
            subset.separate = true
            subset.browserSession = nil
            return subset
        }
    }

    package func isSplit(_ window: WindowRecord) -> Bool { tabs[window.key] != nil }

    package var splitCount: Int { tabs.count }

    package func verify(against live: [WindowRecord]) throws {
        // Check the full tab sequence, including unselected tabs, before interpreting an index.
        for w in windows where included.contains(w.key) {
            guard let observed = live.first(where: { $0.key == w.key }), observed.app == w.app,
                observed.document == w.document, observed.pages == w.pages, observed.incomplete == w.incomplete,
                observed.profile == w.profile, w.tabOrder == observed.tabOrder,
                !w.pages.isEmpty || w.document != nil || w.title == observed.title
            else {
                throw LeafFailure(
                    text("\(w.name) 的内容已变化，请刷新后再选择。", "\(w.name) changed. Refresh the capture before saving."))
            }
        }
    }
}

package struct SceneInfo: Equatable, Sendable {
    package var name: String
    package var symbol: String
    package var group: String
    package var digit: Int?
    package init(name: String, symbol: String, group: String, digit: Int?) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.symbol = symbol
        self.group = group.trimmingCharacters(in: .whitespacesAndNewlines)
        self.digit = digit
    }
    package init(_ page: Page) {
        self.init(name: page.name, symbol: page.symbol, group: page.group, digit: page.digit)
    }
    package func apply(to page: inout Page) {
        page.name = name
        page.symbol = symbol
        page.group = group
        page.digit = digit
    }
}
