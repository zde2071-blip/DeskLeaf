import AppKit
import SwiftUI
import LeafCore
import LeafMac

enum CenterRoute: Equatable {
    case library
    case edit(UUID?)
    case settings
}

enum LibraryScope: Hashable {
    case all, recent, favorites, group(String)
    var label: String {
        switch self {
        case .all: return text("全部场景", "All scenes")
        case .recent: return text("最近使用", "Recents")
        case .favorites: return text("我的收藏", "Favorites")
        case .group(let value): return value.isEmpty ? text("未分组", "Ungrouped") : value
        }
    }
    var icon: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .recent: return "clock"
        case .favorites: return "star"
        case .group(let name): return name.isEmpty ? "tray" : "folder"
        }
    }
}

enum CenterPrompt: Equatable {
    case delete(Page), update(Page), restore(Page), sleep(Page), discard(CenterRoute), close, quit
    var title: String {
        switch self {
        case .delete(let page): return text("删除「\(page.name)」？", "Delete “\(page.name)”?")
        case .update(let page):
            return text("更新「\(page.name)」的起点？", "Update the starting layout for “\(page.name)”?")
        case .restore(let page):
            return text("恢复「\(page.name)」的初始状态？", "Restore the starting layout for “\(page.name)”?")
        case .sleep(let page): return text("让「\(page.name)」休眠？", "Put “\(page.name)” to sleep?")
        case .discard, .close: return text("放弃还没保存的修改？", "Discard unsaved edits?")
        case .quit: return text("放弃还没保存的修改并退出一页？", "Discard unsaved edits and quit DeskLeaf?")
        }
    }
    var explanation: String {
        switch self {
        case .delete:
            return text(
                "将移除这个场景的初始和最近状态，文件、网页及窗口都会保留。", "Removes both saved layouts. Files, tabs and windows stay intact.")
        case .update:
            return text(
                "用当前可见的窗口和网页替换原来的初始布局。", "The current windows and pages will replace the saved starting layout.")
        case .restore:
            return text(
                "最近状态将被起点替换。其他窗口只会收起，可以用「显示全部窗口」找回。",
                "The starting layout will replace the latest one. Use Show all windows to find any extra windows.")
        case .sleep:
            return text(
                "只释放扩展核对过的后台标签。再次打开时页面需要重新加载，未提交的表单可能丢失。请先保存草稿。",
                "Verified background tabs may reload and lose unsent forms. Save drafts first. No windows will be closed."
            )
        case .discard, .close, .quit: return text("已保存的场景保持原样。", "Saved scenes will remain unchanged.")
        }
    }
    var action: String {
        switch self {
        case .delete: return text("删除", "Delete")
        case .update: return text("更新起点", "Update")
        case .restore: return text("恢复初始状态", "Restore")
        case .sleep: return text("休眠", "Sleep")
        case .discard, .close: return text("放弃修改", "Discard")
        case .quit: return text("放弃并退出", "Discard and quit")
        }
    }
    var destructive: Bool {
        switch self {
        case .delete, .discard, .close, .quit: return true
        default: return false
        }
    }
}

@MainActor
final class CenterModel: ObservableObject {
    @Published var route: CenterRoute
    @Published var scope = LibraryScope.all
    @Published var search = ""
    @Published var prompt: CenterPrompt?
    @Published var issue: String?
    @Published var dirty = false
    var close: () -> Void = {}
    let settings: PanelModel
    let session: SceneSession
    init(_ session: SceneSession, route: CenterRoute = .library) {
        self.session = session
        self.route = route
        settings = PanelModel(session, wide: false)
        settings.route = .settings
    }
    var group: String {
        if case let .group(name) = scope { return name }
        return ""
    }
    func pages(_ scope: LibraryScope) -> [Page] {
        let state = session.catalog
        switch scope {
        case .all: return state.pages
        case .recent: return state.recent
        case .favorites: return state.pages.filter(\.isFavorite)
        case .group(let name): return state.pages.filter { $0.group == name }
        }
    }
    func navigate(_ destination: CenterRoute, force: Bool = false) {
        guard force || !session.busy else { return }
        if dirty && !force { prompt = .discard(destination); return }
        issue = nil
        dirty = false
        route = destination
        if route == .settings { settings.navigate(.settings); settings.granted = MacDesktop.permitted }
    }
    func dismiss() {
        if session.busy { return }
        if dirty { prompt = .close } else { close() }
    }
    func run(_ operation: () throws -> Void) {
        issue = nil
        do { try operation() } catch { issue = error.localizedDescription }
    }
    func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !session.busy else { return }
        issue = nil
        Task { @MainActor in
            do { try await operation() } catch { issue = error.localizedDescription }
        }
    }
    func activate(_ id: UUID, reset: Bool = false) {
        perform { [self] in
            try await session.activate(id, reset: reset)
            if session.notice == nil { close() } else { navigate(.library, force: true) }
        }
    }
    func confirm(_ prompt: CenterPrompt) {
        self.prompt = nil
        switch prompt {
        case .delete(let page):
            run {
                try session.delete(page.id)
                if pages(scope).isEmpty { scope = .all }
                navigate(.library, force: true)
            }
        case .update(let page):
            perform { [self] in
                guard session.catalog.active == page.id else {
                    throw LeafFailure(text("请重新选择当前场景。", "Select the active scene again."))
                }
                try await session.saveInitial()
                if session.notice == nil { session.inform(text("初始状态已更新。", "Starting layout updated.")) }
            }
        case .restore(let page): activate(page.id, reset: true)
        case .sleep(let page): perform { [session] in try await session.sleep(page.id) }
        case .discard(let route): navigate(route, force: true)
        case .close: dirty = false; close()
        case .quit: dirty = false; NSApp.terminate(nil)
        }
    }
}

private final class CenterPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            let actions: [String: Selector] = [
                "a": #selector(NSText.selectAll(_:)), "c": #selector(NSText.copy(_:)),
                "v": #selector(NSText.paste(_:)), "x": #selector(NSText.cut(_:)),
            ]
            if let key = event.charactersIgnoringModifiers, let action = actions[key],
                let responder = firstResponder as? NSText, responder.tryToPerform(action, with: nil)
            {
                return true
            }
            if event.charactersIgnoringModifiers == "w" { performClose(nil); return true }
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class CenterWindow: NSObject, NSWindowDelegate {
    private var window: CenterPanel?
    private var model: CenterModel?
    private func reveal() {
        guard let window, !MacDesktop.background else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func confirmQuitIfNeeded() -> Bool {
        guard let model, model.dirty else { return false }
        reveal()
        if model.prompt == nil { model.prompt = .quit }
        return true
    }

    func canSwitch(interactive: Bool = true) -> Bool {
        if let model, model.dirty || model.prompt != nil {
            if model.dirty {
                model.issue = text("请先保存或取消正在编辑的内容。", "Save or cancel your edits first.")
            }
            if interactive { reveal() }
            return false
        }
        window?.close()
        return true
    }

    func present(_ session: SceneSession, route: CenterRoute) {
        guard !MacDesktop.background else { return }
        if window != nil, let model {
            reveal()
            if model.route != route { model.navigate(route) }
            return
        }
        let center = CenterModel(session, route: route)
        let area = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1100, height: 760)
        let w = min(1120, area.width - 32)
        let h = min(724, area.height - 56)
        let pane = CenterPanel(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .nonactivatingPanel],
            backing: .buffered, defer: false)
        pane.title = text("一页 · 场景管理", "DeskLeaf · Scenes")
        pane.titlebarSeparatorStyle = .none
        pane.isFloatingPanel = false
        pane.isReleasedWhenClosed = false
        pane.hidesOnDeactivate = false
        pane.becomesKeyOnlyIfNeeded = false
        pane.collectionBehavior = [.moveToActiveSpace]
        pane.delegate = self
        pane.contentView = NSHostingView(rootView: WorkspaceCenter(model: center, session: session))
        pane.contentMinSize = NSSize(width: 880, height: 570)
        pane.center()
        pane.setFrameAutosaveName("DeskLeaf.SceneCenter")
        center.close = { [weak pane] in pane?.close() }
        self.window = pane
        model = center
        pane.makeKeyAndOrderFront(nil)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let model else { return true }
        if model.session.busy { return false }
        if model.dirty { model.prompt = .close; return false }
        return true
    }
    func windowWillClose(_ notification: Notification) {
        window = nil
        model = nil
    }
}
