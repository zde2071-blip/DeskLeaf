import Foundation
import Combine

package struct Inventory {
    package var visible: [WindowRecord]
    package var other: [WindowRecord]
    package var all: [WindowRecord] { visible + other }
    package init(visible: [WindowRecord], other: [WindowRecord] = []) {
        self.visible = visible
        self.other = other
    }
}

@MainActor
package protocol DesktopDriver: AnyObject {
    func inventory(_ settings: Catalog, lookingFor: Set<String>) async throws -> Inventory
    func open(_ record: WindowRecord, settings: Catalog) async throws -> WindowRecord
    func place(_ target: WindowRecord, on key: WindowID) -> Bool
    func minimize(_ key: WindowID) -> Bool
    func recover(_ keys: Set<WindowID>) -> Set<WindowID>
}

@MainActor
package final class SceneSession: ObservableObject {
    @Published package private(set) var catalog: Catalog
    @Published package private(set) var busy = false
    @Published package private(set) var notice: String?
    private let file: LibraryFile
    private let driver: DesktopDriver
    private var uncommitted = Set<WindowID>()

    package init(file: LibraryFile, driver: DesktopDriver) throws {
        self.file = file
        self.driver = driver
        catalog = try file.load()
    }

    package func dismissNotice() { notice = nil }
    package func inform(_ message: String) { notice = message }

    private func commit(_ candidate: Catalog) throws {
        try file.save(candidate)
        catalog = candidate
    }

    private func ready() throws {
        guard !busy else {
            throw LeafFailure(text("上一次切换还在进行，请稍后再试。", "A switch is in progress. Try again shortly."))
        }
    }

    package func update(_ body: (inout Catalog) throws -> Void) throws {
        try ready()
        var copy = catalog
        try body(&copy)
        try commit(copy)
    }

    package func rename(_ id: UUID, name: String, symbol: String, group: String, digit: Int?) throws {
        try update {
            try $0.edit(id) {
                $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                $0.symbol = symbol
                $0.group = group.trimmingCharacters(in: .whitespacesAndNewlines)
                $0.digit = digit
            }
        }
    }

    package func move(_ id: UUID, by offset: Int) throws {
        try update { state in
            guard let index = state.pages.firstIndex(where: { $0.id == id }) else { return }
            let group = state.pages[index].group
            let indices = state.pages.indices.filter { state.pages[$0].group == group }
            guard let position = indices.firstIndex(of: index), indices.indices.contains(position + offset) else {
                return
            }
            state.pages.swapAt(index, indices[position + offset])
        }
    }

    package func delete(_ id: UUID) throws {
        try update {
            $0.pages.removeAll { $0.id == id }
            if $0.active == id { $0.active = nil }
        }
    }

    private func capture(_ inventory: Inventory, excluding pins: Set<String>) -> Snapshot {
        Snapshot(inventory.visible.filter { !pins.contains($0.app) })
    }

    private func remember(_ snap: Snapshot, in state: inout Catalog) throws {
        if let id = state.active { try state.edit(id) { $0.latest = snap } }
    }

    package func create(name: String, symbol: String, group: String, digit: Int?, blank: Bool) async throws {
        try ready()
        busy = true
        defer { busy = false }
        var state = catalog
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var page = Page(
            name: label, symbol: symbol, group: group.trimmingCharacters(in: .whitespacesAndNewlines),
            digit: digit, initial: Snapshot([]))
        state.pages.append(page)
        try state.validate()
        let inventory = try await driver.inventory(catalog, lookingFor: [])
        let outgoing = capture(inventory, excluding: catalog.pinned)
        try remember(Snapshot(outgoing.windows.filter { !uncommitted.contains($0.key) }), in: &state)
        if !blank {
            page.initial = outgoing
            page.latest = outgoing
            try state.edit(page.id) { $0 = page }
        }
        state.active = page.id
        try finish(state, leaving: blank ? outgoing.windows : [], showing: page.latest.windows)
    }

    package func saveInitial() async throws {
        try ready()
        guard let id = catalog.active else { throw LeafFailure(text("请先选择场景。", "Choose a scene first.")) }
        busy = true
        defer { busy = false }
        let inventory = try await driver.inventory(catalog, lookingFor: [])
        let snap = capture(inventory, excluding: catalog.pinned)
        var state = catalog
        try state.edit(id) {
            $0.initial = snap; $0.latest = snap
        }
        try commit(state)
        uncommitted.removeAll()
        notice = tabWarning(snap.windows)
    }

    package func activate(_ id: UUID, reset: Bool = false, keeping: Set<String> = []) async throws {
        try ready()
        let page = try catalog.page(id)
        if catalog.active == id && !reset { return }
        busy = true
        defer { busy = false }
        var state = catalog
        let pins = state.pinned.union(keeping)
        let target = (reset ? page.initial : page.latest).windows.filter { !pins.contains($0.app) }
        var scanSettings = state
        scanSettings.pins += keeping.subtracting(state.pinned).map { Pin(app: $0, name: $0) }
        let inventory = try await driver.inventory(scanSettings, lookingFor: Set(target.map(\.app)))
        let outgoing = capture(inventory, excluding: pins)
        if state.active != id {
            try remember(Snapshot(outgoing.windows.filter { !uncommitted.contains($0.key) }), in: &state)
        }
        let originallyVisible = Set(inventory.visible.map(\.key))

        // Reserve previous ownership only. A newly reopened document may already be on the desktop.
        let reserved = Set(catalog.pages.filter { $0.id != id }.flatMap { $0.latest.windows.map(\.key) })
        let decisions = WindowMatching.resolve(target, in: inventory.all, reserved: reserved)
        let uncertain = target.indices.filter { decisions[$0] == .uncertain }.map { target[$0].name }
        guard uncertain.isEmpty else { throw cannotRestore(uncertain) }

        var resolved = target
        var claimed = Set<WindowID>()
        for i in target.indices {
            switch decisions[i] {
            case let .use(key):
                resolved[i].key = key
            case .open:
                let opened = try await driver.open(target[i], settings: state)
                guard opened.app == target[i].app, !reserved.contains(opened.key) else {
                    throw cannotRestore([target[i].name])
                }
                resolved[i].key = opened.key
                uncommitted.insert(opened.key)
            case .uncertain: throw cannotRestore([target[i].name])
            }
            guard claimed.insert(resolved[i].key).inserted else { throw cannotRestore([target[i].name]) }
        }
        // Save in front-to-back order and raise in reverse, so the original front window wins.
        for record in resolved.reversed() {
            // If placement later fails, retrying must not absorb partially restored windows into the old scene.
            if !originallyVisible.contains(record.key) { uncommitted.insert(record.key) }
            guard driver.place(record, on: record.key) else { throw cannotRestore([record.name]) }
        }
        try state.edit(id) { $0.latest = Snapshot(resolved) }
        state.active = id
        try finish(state, leaving: outgoing.windows, showing: resolved)
    }

    private func cannotRestore(_ names: [String]) -> LeafFailure {
        let name = Set(names).sorted().joined(separator: ", ")
        return LeafFailure(
            text(
                "无法确认「\(name)」的窗口。请重新打开原窗口再试。原场景未收起。",
                "Could not identify \(name). Reopen the original window and try again. Your previous scene stays visible."
            ))
    }

    private func tabWarning(_ windows: [WindowRecord]) -> String? {
        let apps = Set(windows.filter { $0.isBrowser && ($0.incomplete || $0.pages.isEmpty) }.map(\.name))
        guard !apps.isEmpty else { return nil }
        let name = apps.sorted().joined(separator: ", ")
        return text("\(name) 的部分标签无法读取，请保留原窗口。", "Some \(name) tabs were unavailable. Keep those windows open.")
    }

    private func finish(_ next: Catalog, leaving: [WindowRecord], showing: [WindowRecord]) throws {
        var state = next
        let shown = Set(showing.map(\.key))
        let hide = leaving.filter { !shown.contains($0.key) }.map(\.key)
        state.parked.subtract(shown)
        state.parked.formUnion(hide)
        // Persist recovery identities before minimizing anything, including for intentionally blank pages.
        try commit(state)
        uncommitted.removeAll()
        let failed = hide.filter { !driver.minimize($0) }
        if !failed.isEmpty {
            state.parked.subtract(failed)
            try commit(state)
            notice = text("有 \(failed.count) 个窗口无法收起，已保留在桌面。", "\(failed.count) windows stayed visible.")
        } else {
            notice = tabWarning(showing + leaving)
        }
    }

    package func showAll() throws {
        try ready()
        let unresolved = driver.recover(catalog.parked)
        try update {
            $0.parked = unresolved
            $0.active = nil
        }
        uncommitted.removeAll()
        notice = unresolved.isEmpty ? nil : text("部分窗口暂时无法恢复，请再试一次。", "Some windows were unavailable. Try again.")
    }
}
