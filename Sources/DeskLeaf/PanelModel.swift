import SwiftUI
import LeafCore
import LeafMac

enum Detail: Equatable {
    case scenes
    case settings
    case pins
    case confirm(CenterPrompt)
}

@MainActor
final class PanelModel: ObservableObject {
    @Published var route = Detail.scenes
    @Published var query = ""
    @Published var selection: UUID?
    @Published var problem: String?
    @Published var granted = false
    @Published var conflicts: [String] = []
    @Published var hint: String?
    @Published var collapsed = Set<String>()
    let wide: Bool
    let session: SceneSession
    var close: () -> Void = {}
    var canSwitch: () -> Bool = { true }
    var overview: () -> Void = {}
    var manage: (CenterRoute) -> Void = { _ in }
    var panelWidth: CGFloat { wide && route == .scenes ? min(820, availableWidth) : 396 }
    var columns: Int { panelWidth >= 715 ? 3 : 2 }
    var firstUse: Bool { session.catalog.pages.isEmpty && session.catalog.desktop == nil }
    var availableHeight: CGFloat = 720
    var availableWidth: CGFloat = 1100
    var terminate: () -> Void = {}
    var testMode = false

    init(_ session: SceneSession, wide: Bool) {
        self.session = session
        self.wide = wide
        granted = MacDesktop.permitted
        selection = session.catalog.recent.first { $0.id != session.catalog.active }?.id ?? Catalog.desktopID
    }

    var sections: [(String, [Page])] {
        let state = session.catalog
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return state.groups.compactMap { group in
            let list = state.pages.filter {
                $0.group == group
                    && $0.matches(needle)
            }
            if list.isEmpty { return nil }
            return (group, collapsed.contains(group) && needle.isEmpty ? [] : list)
        }
    }

    var results: [Page] {
        guard !firstUse else { return [] }
        let desktop = session.catalog.desktopPage
        return (desktop.matches(query) ? [desktop] : []) + sections.flatMap { $0.1 }
    }

    func select(_ step: Int) {
        let list = results
        guard !list.isEmpty else { selection = nil; return }
        let position = list.firstIndex { $0.id == selection } ?? (step > 0 ? -1 : 0)
        selection = list[(position + step + list.count) % list.count].id
    }

    func selectVertically(_ direction: Int) {
        let list = results
        guard wide, query.isEmpty, list.count > columns, let index = list.firstIndex(where: { $0.id == selection })
        else { select(direction); return }
        let rows = (list.count + columns - 1) / columns
        let row = (index / columns + direction + rows) % rows
        selection = list[min(row * columns + index % columns, list.count - 1)].id
    }

    func navigate(_ destination: Detail) {
        route = destination
        hint = nil
        problem = nil
        query = ""
        if !results.contains(where: { $0.id == selection }) {
            selection = results.first?.id
        }
    }

    func back() {
        switch route {
        case .scenes:
            if query.isEmpty { close() } else { query = "" }
        case .pins: navigate(.settings)
        default: navigate(.scenes)
        }
    }

    func run(_ operation: () throws -> Void) {
        problem = nil
        do { try operation() } catch { problem = error.localizedDescription }
    }

    func perform(_ operation: @escaping () async throws -> Void) {
        guard !session.busy else { return }
        problem = nil
        hint = nil
        Task { @MainActor in
            do { try await operation() } catch {
                problem = error.localizedDescription
                session.inform(error.localizedDescription)
            }
        }
    }

    func activate(_ id: UUID, reset: Bool = false) {
        guard !session.busy, canSwitch() else { close(); return }
        perform { [self] in
            try await session.activate(id, reset: reset)
            selection = id
            if session.notice == nil { close() } else { navigate(.scenes) }
        }
    }

    func confirm(_ prompt: CenterPrompt) {
        switch prompt {
        case .restore(let page):
            activate(page.id, reset: true)
        case .update(let page):
            guard canSwitch() else { close(); return }
            perform { [self] in
                guard session.catalog.active == page.id else {
                    throw LeafFailure(text("请重新选择当前场景。", "Select the active scene again."))
                }
                try await session.saveInitial()
                navigate(.scenes)
                hint = text("初始状态已更新", "Starting layout updated")
            }
        case .delete(let page):
            guard canSwitch() else { close(); return }
            run {
                try session.delete(page.id)
                navigate(.scenes)
            }
        default: break
        }
    }
}
