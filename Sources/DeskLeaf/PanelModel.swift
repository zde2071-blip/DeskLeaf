import SwiftUI
import LeafCore
import LeafMac

enum Detail: Equatable {
    case scenes
    case edit(UUID?)
    case settings
    case pins
    case saved
    case remove(UUID)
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
    var showSettings: () -> Void = {}
    var terminate: () -> Void = {}
    var testMode = false

    init(_ session: SceneSession, wide: Bool) {
        self.session = session
        self.wide = wide
        granted = MacDesktop.permitted
        selection = session.catalog.pages.first { $0.id != session.catalog.active }?.id ?? session.catalog.active
    }

    var sections: [(String, [Page])] {
        let state = session.catalog
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return state.groups.compactMap { group in
            let list = state.pages.filter {
                $0.group == group
                    && (needle.isEmpty || $0.name.localizedCaseInsensitiveContains(needle)
                        || group.localizedCaseInsensitiveContains(needle)
                        || $0.latest.windows.contains { $0.name.localizedCaseInsensitiveContains(needle) })
            }
            if list.isEmpty { return nil }
            return (group, collapsed.contains(group) && needle.isEmpty ? [] : list)
        }
    }

    var results: [Page] { sections.flatMap { $0.1 } }

    func select(_ step: Int) {
        let list = results
        guard !list.isEmpty else { selection = nil; return }
        let position = list.firstIndex { $0.id == selection } ?? (step > 0 ? -1 : 0)
        selection = list[(position + step + list.count) % list.count].id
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
        case .scenes: close()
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
            do { try await operation() } catch { problem = error.localizedDescription }
        }
    }

    func activate(_ id: UUID, reset: Bool = false) {
        perform { [self] in
            try await session.activate(id, reset: reset)
            selection = id
            if session.notice == nil { close() } else { navigate(.scenes) }
        }
    }
}
