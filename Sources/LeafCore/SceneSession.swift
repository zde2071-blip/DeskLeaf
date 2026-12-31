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

package struct UnverifiedOpen: LocalizedError {
    package let candidates: Set<WindowID>
    package let message: String
    package init(_ candidates: Set<WindowID>, message: String) {
        self.candidates = candidates
        self.message = message
    }
    package var errorDescription: String? { message }
}

@MainActor
package protocol DesktopDriver: AnyObject {
    func inventory(_ settings: Catalog, lookingFor: Set<String>) async throws -> Inventory
    func open(_ record: WindowRecord, settings: Catalog) async throws -> WindowRecord
    func place(_ target: WindowRecord, on key: WindowID) -> Bool
    func minimize(_ key: WindowID) -> Bool
    func recover(_ keys: Set<WindowID>) -> Set<WindowID>
    func retired(_ keys: Set<WindowID>) -> Set<WindowID>
    func rest(_ candidates: [WindowRecord]) async throws -> Int
}

extension DesktopDriver {
    package func retired(_ keys: Set<WindowID>) -> Set<WindowID> { [] }
    package func rest(_ candidates: [WindowRecord]) async throws -> Int { 0 }
}

@MainActor
package final class SceneSession: ObservableObject {
    @Published package private(set) var catalog: Catalog
    @Published package private(set) var busy = false
    @Published package private(set) var notice: String?
    private let file: LibraryFile
    private let driver: DesktopDriver
    private var uncommitted = Set<WindowID>()
    private var warnedBrowsers = Set<String>()
    private var pending: [UUID: [WindowID: WindowRecord]] = [:]
    private var uncertainOpens: [UUID: [WindowID: Set<WindowID>]] = [:]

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
            throw LeafFailure(text("上一次操作还在进行，请稍后再试。", "An operation is in progress. Try again shortly."))
        }
    }

    package func update(_ body: (inout Catalog) throws -> Void) throws {
        try ready()
        var copy = catalog
        try body(&copy)
        try commit(copy)
    }

    package func rename(_ id: UUID, name: String, symbol: String, group: String, digit: Int?) throws {
        let info = SceneInfo(name: name, symbol: symbol, group: group, digit: digit)
        try update { try $0.edit(id) { info.apply(to: &$0) } }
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

    package func move(_ id: UUID, before other: UUID) throws {
        guard id != other else { return }
        try update { state in
            var page = try state.page(id)
            page.group = try state.page(other).group
            state.pages.removeAll { $0.id == id }
            if let index = state.pages.firstIndex(where: { $0.id == other }) { state.pages.insert(page, at: index) }
        }
    }

    package func favorite(_ id: UUID) throws {
        try update { try $0.edit(id) { $0.favorite = !$0.isFavorite } }
    }

    @discardableResult
    package func duplicate(_ id: UUID) throws -> UUID {
        let page = try catalog.page(id)
        var name = String(page.name.prefix(48)) + text(" 副本", " copy")
        let base = name
        var suffix = 2
        while catalog.pages.contains(where: { $0.name.lowercased() == name.lowercased() }) {
            name = "\(base) \(suffix)"
            suffix += 1
        }
        let snapshot = Snapshot(
            page.latest.windows.map { record in
                var copy = record
                copy.separate = true
                copy.browserSession = nil
                return copy
            })
        let copy = Page(name: name, symbol: page.symbol, group: page.group, initial: snapshot)
        try update { $0.pages.append(copy) }
        return copy.id
    }

    package func delete(_ id: UUID) throws {
        try update { state in
            let page = try state.page(id)
            state.pages.removeAll { $0.id == id }
            if state.active == id {
                state.active = nil
                state.recovering = true
            } else {
                Self.releaseToDesktop(page.latest.windows, in: &state)
            }
        }
        pending[id] = nil
        uncertainOpens[id] = nil
    }

    private static func releaseToDesktop(_ windows: [WindowRecord], in state: inout Catalog) {
        let owned = state.owners(except: nil)
        let available = windows.filter {
            $0.separate != true && state.parked.contains($0.key) && !owned.contains($0.key)
        }
        if !available.isEmpty {
            state.desktop = Snapshot((state.desktop?.windows ?? []) + available)
        }
    }

    private func capture(_ inventory: Inventory, excluding pins: Set<String>) -> Snapshot {
        Snapshot(inventory.visible.filter { !pins.contains($0.app) })
    }

    private func exclusions() -> Set<WindowID> {
        catalog.excluded(from: catalog.currentID)
            .union(catalog.owners(except: catalog.currentID))
            .union(uncommitted)
    }

    package func preview() async throws -> CaptureSelection {
        try ready()
        busy = true
        defer { busy = false }
        let inventory = try await driver.inventory(catalog, lookingFor: [])
        return CaptureSelection(
            capture(inventory, excluding: catalog.pinned), excluding: exclusions(), origin: catalog.currentID)
    }

    private func remember(_ outgoing: Snapshot, removing claimed: Set<WindowID> = [], in state: inout Catalog)
        throws
    {
        guard catalog.recovering != true else { return }
        let excluded = exclusions().union(claimed)
        let snapshot = Snapshot(outgoing.windows.filter { !excluded.contains($0.key) }, date: outgoing.date)
        if let id = catalog.active {
            try state.edit(id) { $0.latest = snapshot }
        } else {
            state.desktop = snapshot
        }
    }

    private func verify(_ choice: CaptureSelection, live: Snapshot) throws {
        guard choice.origin == catalog.currentID else { throw changed() }
        try choice.verify(against: live.windows)
        let foreign = catalog.owners(except: catalog.currentID)
        if let conflict = choice.records.first(where: { foreign.contains($0.key) && $0.separate != true }) {
            throw LeafFailure(
                text(
                    "「\(conflict.displayTitle)」已属于另一个场景，请先取消勾选。",
                    "“\(conflict.displayTitle)” belongs to another scene. Deselect it to continue."))
        }
    }

    private func changed() -> LeafFailure {
        LeafFailure(text("桌面或场景已切换，请刷新后重试。", "The desktop or scene changed. Refresh and try again."))
    }

    package func create(
        name: String, symbol: String, group: String, digit: Int?, blank: Bool, selection: CaptureSelection? = nil
    ) async throws {
        try ready()
        busy = true
        defer { busy = false }
        var state = catalog
        let info = SceneInfo(name: name, symbol: symbol, group: group, digit: digit)
        var page = Page(name: info.name, initial: Snapshot([]))
        info.apply(to: &page)
        state.pages.append(page)
        try state.validate()
        let splitApps = Set((selection?.records ?? []).filter { $0.separate == true }.map(\.app))
        let inventory = try await driver.inventory(catalog, lookingFor: splitApps)
        let outgoing = capture(inventory, excluding: catalog.pinned)
        let selected = selection ?? CaptureSelection(outgoing, excluding: exclusions(), origin: catalog.currentID)
        if !blank { try verify(selected, live: outgoing) }
        let target = blank ? [] : selected.records
        let moving = Set(target.filter { $0.separate != true }.map(\.key))
        let resolved = try await prepare(
            target, for: selected.attempt, inventory: inventory,
            reserved: catalog.owners(except: nil).subtracting(moving), placeAll: false)
        try remember(outgoing, removing: moving, in: &state)
        page.initial = Snapshot(resolved)
        page.latest = page.initial
        page.lastUsed = Date()
        page.omitted = blank ? [] : selected.omitted
        try state.edit(page.id) { $0 = page }
        state.active = page.id
        state.recovering = nil
        try finish(state, leaving: outgoing.windows, showing: resolved, attempt: selected.attempt)
    }

    package func revise(_ id: UUID, info: SceneInfo, selection: CaptureSelection? = nil, live: Bool = false)
        async throws
    {
        try ready()
        var state = catalog
        if id == Catalog.desktopID {
            guard !catalog.onDesktop, let selection, selection.source == state.desktop else { throw changed() }
            state.desktop = Snapshot(selection.records)
            state.desktopOmissions = selection.omitted
            try commit(state)
            return
        }
        let prior = try catalog.page(id)
        try state.edit(id) { info.apply(to: &$0) }
        try state.validate()
        guard let selection else { try commit(state); return }
        busy = true
        defer { busy = false }
        var target = selection.records
        var omitted = (prior.omitted ?? []).union(selection.omitted)
        omitted.subtract(target.filter { $0.separate != true }.map(\.key))
        if live {
            guard catalog.active == id else { throw changed() }
            let splitApps = Set(target.filter { $0.separate == true }.map(\.app))
            let inventory = try await driver.inventory(catalog, lookingFor: splitApps)
            let outgoing = capture(inventory, excluding: catalog.pinned)
            try verify(selection, live: outgoing)
            target = try await prepare(
                target, for: id, inventory: inventory, reserved: catalog.owners(except: id), placeAll: false)
            try state.edit(id) {
                $0.latest = Snapshot(target)
                $0.omitted = omitted
            }
            let removed = outgoing.windows.filter {
                omitted.contains($0.key) && !state.owners(except: id).contains($0.key)
            }
            if !removed.isEmpty { state.desktop = Snapshot((state.desktop?.windows ?? []) + removed) }
            try finish(
                state, leaving: outgoing.windows.filter { selection.omitted.contains($0.key) }, showing: target)
        } else {
            guard catalog.active != id, selection.source == prior.latest else { throw changed() }
            try state.edit(id) {
                $0.latest = Snapshot(target)
                $0.omitted = omitted
                $0.sleeping = nil
            }
            Self.releaseToDesktop(prior.latest.windows.filter { omitted.contains($0.key) }, in: &state)
            try commit(state)
        }
    }

    package func saveInitial() async throws {
        try ready()
        guard let id = catalog.active else { throw LeafFailure(text("请先选择场景。", "Choose a scene first.")) }
        busy = true
        defer { busy = false }
        let inventory = try await driver.inventory(catalog, lookingFor: [])
        let excluded = exclusions()
        let snap = Snapshot(
            capture(inventory, excluding: catalog.pinned).windows.filter { !excluded.contains($0.key) })
        var state = catalog
        try state.edit(id) {
            $0.initial = snap
            $0.initialCopies = nil
            $0.latest = snap
        }
        try commit(state)
        retainPendingWindows()
        notice = tabWarning(snap.windows)
    }

    package func activate(_ id: UUID, reset: Bool = false, keeping: Set<String> = []) async throws {
        try ready()
        let desktop = id == Catalog.desktopID
        let page = try desktop ? catalog.desktopPage : catalog.page(id)
        if catalog.currentID == id && !reset { return }
        busy = true
        defer { busy = false }
        var state = catalog
        let pins = state.pinned.union(keeping)
        let target = (reset ? page.initial : page.latest).windows.filter { !pins.contains($0.app) }
        var scanSettings = state
        scanSettings.pins += keeping.subtracting(state.pinned).map { Pin(app: $0, name: $0) }
        let inventory = try await driver.inventory(scanSettings, lookingFor: Set(target.map(\.app)))
        let outgoing = capture(inventory, excluding: pins)
        var reserved = catalog.owners(except: id)
        if reset { reserved.formUnion(catalog.excluded(from: id).subtracting(target.map(\.key))) }
        let resolved = try await prepare(
            target, for: id, inventory: inventory, reserved: reserved, placeAll: true,
            initialCopies: reset ? page.initialCopies : nil)
        if catalog.currentID != id {
            try remember(outgoing, removing: Set(resolved.map(\.key)), in: &state)
        }
        if desktop {
            state.desktop = Snapshot(resolved)
            state.desktopOmissions?.subtract(resolved.map(\.key))
            state.active = nil
        } else {
            try state.edit(id) { page in
                page.latest = Snapshot(resolved)
                page.lastUsed = Date()
                page.sleeping = nil
                page.omitted?.subtract(resolved.map(\.key))
                let priorCopies = page.initialCopies ?? [:]
                for (saved, actual) in zip(target, resolved) {
                    if saved.separate == true, page.initial.windows.contains(saved) {
                        if page.initialCopies == nil { page.initialCopies = [:] }
                        page.initialCopies?[saved.key] = actual.key
                    } else if let original = priorCopies.first(where: { $0.value == saved.key })?.key {
                        page.initialCopies?[original] = actual.key
                    }
                }
            }
            state.active = id
        }
        state.recovering = nil
        try finish(state, leaving: outgoing.windows, showing: resolved)
    }

    private func prepare(
        _ target: [WindowRecord], for id: UUID, inventory: Inventory, reserved: Set<WindowID>, placeAll: Bool,
        initialCopies: [WindowID: WindowID]? = nil
    ) async throws -> [WindowRecord] {
        let visible = Set(inventory.visible.map(\.key))
        var planned = target
        for i in target.indices {
            if target[i].separate == true, let key = initialCopies?[target[i].key],
                !reserved.contains(key), let current = inventory.all.first(where: { $0.key == key })
            {
                var copy = target[i]
                copy.key = key
                copy.separate = nil
                if WindowMatching.resolve([copy], in: [current]).first == .use(key) {
                    planned[i] = copy
                }
            }
            if let unknown = uncertainOpens[id]?[target[i].key] {
                let remaining = inventory.all.filter { unknown.contains($0.key) && !reserved.contains($0.key) }
                if !remaining.isEmpty {
                    var original = target[i]
                    original.separate = nil
                    let result = WindowMatching.resolve([original], in: remaining, reserved: reserved)
                    guard case .use(let key) = result.first else {
                        throw LeafFailure(
                            text(
                                "「\(original.displayTitle)」上次补开的窗口仍无法确认。请先检查它，再重试或编辑场景。",
                                "Check the previous attempt to open “\(original.displayTitle)” before retrying or editing the scene."
                            ))
                    }
                    planned[i].key = key
                    planned[i].separate = nil
                }
            }
            if let retry = pending[id]?[target[i].key], retry.pages == target[i].pages,
                retry.document == target[i].document, retry.app == target[i].app,
                retry.profile == target[i].profile, !reserved.contains(retry.key),
                let current = inventory.all.first(where: { $0.key == retry.key })
            {
                guard WindowMatching.resolve([retry], in: [current]).first == .use(retry.key) else {
                    throw cannotRestore([target[i].displayTitle])
                }
                planned[i].key = retry.key
                planned[i].separate = nil
                planned[i].browserSession = retry.browserSession
            }
        }
        let decisions = WindowMatching.resolve(planned, in: inventory.all, reserved: reserved)
        let uncertain = target.indices.filter { decisions[$0] == .uncertain }.map { target[$0].displayTitle }
        guard uncertain.isEmpty else { throw cannotRestore(uncertain) }
        var resolved = target
        var claimed = Set<WindowID>()
        for i in target.indices {
            resolved[i].separate = nil
            switch decisions[i] {
            case let .use(key):
                resolved[i].key = key
                resolved[i].browserSession = inventory.all.first { $0.key == key }?.browserSession
            case .open:
                let opened: WindowRecord
                do {
                    opened = try await driver.open(resolved[i], settings: catalog)
                } catch let failure as UnverifiedOpen {
                    let candidates = failure.candidates.subtracting(visible).subtracting(reserved)
                    uncommitted.formUnion(candidates)
                    uncertainOpens[id, default: [:]][target[i].key] = candidates
                    throw failure
                }
                guard opened.app == target[i].app, !reserved.contains(opened.key), !visible.contains(opened.key),
                    !target[i].isBrowser || (opened.pages == target[i].pages && !opened.incomplete)
                else { throw cannotRestore([target[i].displayTitle]) }
                resolved[i].key = opened.key
                resolved[i].browserSession = opened.browserSession
                uncommitted.insert(opened.key)
                pending[id, default: [:]][target[i].key] = resolved[i]
            case .uncertain: throw cannotRestore([target[i].displayTitle])
            }
            guard claimed.insert(resolved[i].key).inserted else { throw cannotRestore([target[i].displayTitle]) }
        }
        let positionAll = placeAll || target.contains { $0.separate == true }
        for record in resolved.reversed() where positionAll || !visible.contains(record.key) {
            if !visible.contains(record.key) { uncommitted.insert(record.key) }
            guard driver.place(record, on: record.key) else { throw cannotRestore([record.displayTitle]) }
        }
        return resolved
    }

    private func cannotRestore(_ names: [String]) -> LeafFailure {
        let name = Set(names).sorted().prefix(3).joined(separator: ", ")
        return LeafFailure(
            text(
                "无法确认「\(name)」。请重新打开原窗口，或编辑场景移除该项。原桌面仍可用。",
                "Could not identify “\(name)”. Reopen the window or remove it in the editor. Your desktop stays visible."
            ))
    }

    private func tabWarning(_ windows: [WindowRecord]) -> String? {
        guard catalog.captureTabs else { return nil }
        let apps = Set(windows.filter { $0.isBrowser && ($0.incomplete || $0.pages.isEmpty) }.map(\.name))
        warnedBrowsers.formIntersection(apps)
        let fresh = apps.subtracting(warnedBrowsers)
        guard !fresh.isEmpty else { return nil }
        warnedBrowsers = apps
        let name = fresh.sorted().joined(separator: ", ")
        return text("\(name) 的部分标签无法读取，请保留原窗口。", "Some \(name) tabs were unavailable. Keep those windows open.")
    }

    private func retainPendingWindows() {
        uncommitted = Set(pending.values.flatMap { $0.values.map(\.key) })
        for attempts in uncertainOpens.values {
            for keys in attempts.values { uncommitted.formUnion(keys) }
        }
        uncommitted.subtract(catalog.owners(except: nil))
    }

    private func finish(
        _ next: Catalog, leaving: [WindowRecord], showing: [WindowRecord], attempt: UUID? = nil
    ) throws {
        var state = next
        let shown = Set(showing.map(\.key))
        let hide = leaving.filter { !shown.contains($0.key) }.map(\.key)
        state.parked.subtract(shown)
        state.parked.subtract(driver.retired(state.parked))
        state.parked.formUnion(hide)
        try commit(state)
        if let completed = attempt ?? state.currentID {
            pending[completed] = nil
            uncertainOpens[completed] = nil
        }
        retainPendingWindows()
        let failed = hide.filter { !driver.minimize($0) }
        if !failed.isEmpty {
            state.parked.subtract(failed)
            try commit(state)
            notice = text("有 \(failed.count) 个窗口无法收起，已保留在桌面。", "\(failed.count) windows stayed visible.")
        } else {
            notice = tabWarning(showing + leaving)
        }
    }

    package func showAll() async throws {
        try ready()
        busy = true
        defer { busy = false }
        var state = catalog
        var warnings: [String] = []
        if state.recovering != true {
            do {
                let inventory = try await driver.inventory(catalog, lookingFor: [])
                try remember(capture(inventory, excluding: catalog.pinned), in: &state)
            } catch {
                warnings.append(
                    text("未能记录离开时的窗口。", "Could not save the departing layout.") + " " + error.localizedDescription)
            }
        }
        state.active = nil
        state.recovering = true
        for i in state.pages.indices { state.pages[i].sleeping = nil }
        // Mark recovery before expanding so a relaunch cannot save a mixed desktop as one scene.
        do {
            try commit(state)
        } catch {
            catalog.active = nil
            catalog.recovering = true
            _ = driver.recover(catalog.parked)
            throw LeafFailure(
                text("已尝试展开窗口，未能保存离开状态。", "Tried to show all windows but could not save the layout.")
                    + " " + error.localizedDescription)
        }
        let unresolved = driver.recover(catalog.parked)
        if unresolved != state.parked {
            state.parked = unresolved
            try commit(state)
        }
        retainPendingWindows()
        if !unresolved.isEmpty {
            warnings.append(text("部分窗口暂时无法恢复，请再试一次。", "Some windows were unavailable. Try again."))
        }
        notice = warnings.isEmpty ? nil : warnings.joined(separator: "\n")
    }

    package func sleep(_ id: UUID) async throws {
        try ready()
        let page = try catalog.page(id)
        let windows = page.latest.windows
        guard catalog.active != id, !windows.isEmpty else {
            throw LeafFailure(
                text("请先切到其他场景，再让有内容的场景休眠。", "Switch away from a nonempty scene before putting it to sleep."))
        }
        busy = true
        defer { busy = false }
        let owned = catalog.owners(except: id)
        let retired = driver.retired(Set(windows.map(\.key)))
        let offline = windows.allSatisfy { $0.separate != true && $0.canOpen && retired.contains($0.key) }
        var released = 0
        if !offline && catalog.tabBridge == true && catalog.captureTabs {
            let candidates = windows.filter { w in
                Destinations.chromium.contains(w.app) && w.canOpen && w.pages.count > 1
                    && !catalog.pinned.contains(w.app) && !owned.contains(w.key) && catalog.parked.contains(w.key)
                    && !retired.contains(w.key) && w.separate != true
            }
            if !candidates.isEmpty { released = try await driver.rest(candidates) }
        }
        guard offline || released > 0 else {
            throw LeafFailure(
                text(
                    "场景仍在待命。仅已退出且可重开的内容，或通过浏览器扩展核实的后台标签，才能休眠。",
                    "Still on standby. Sleep needs reopenable windows from apps that quit, or verified background tabs with the browser extension."
                ))
        }
        var state = catalog
        try state.edit(id) { $0.sleeping = RestState(releasedTabs: released, offline: offline) }
        try commit(state)
        notice =
            offline
            ? text("已确认可以按记录重开。", "Ready to reopen from saved addresses.")
            : text(
                "已休眠 \(released) 个后台标签。其他窗口保持原样。",
                "\(released) background tabs are sleeping. Other windows are untouched.")
    }
}
