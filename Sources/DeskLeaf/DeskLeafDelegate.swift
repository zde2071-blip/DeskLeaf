import AppKit
import SwiftUI
import Combine
import LeafCore
import LeafMac

@MainActor
final class DeskLeafDelegate: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem?
    private let panel = ScenePanel()
    private let center = CenterWindow()
    private var session: SceneSession?
    private var receiver: CommandReceiver?
    private var hotkeys: Hotkeys?
    private var subscriptions = Set<AnyCancellable>()
    private var conflicts: [String] = []
    private var startupError: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.arguments.contains("--doctor") {
            print(
                "DeskLeaf \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev") | accessibility=\(MacDesktop.permitted) | spaces=\(MacDesktop.canReadSpaces) | background=\(MacDesktop.background)"
            )
            exit(0)
        }
        if MacDesktop.background {
            #if DEBUG
                Task { @MainActor in await PreviewRun.start() }
                return
            #else
                exit(0)
            #endif
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status = item
        item.button?.image = NSImage(systemSymbolName: "leaf", accessibilityDescription: "DeskLeaf")
        item.button?.target = self
        item.button?.action = #selector(toggleMenu)
        do {
            let file = LibraryFile()
            let session = try SceneSession(file: file, driver: MacDesktop())
            self.session = session
            receiver = try CommandReceiver(root: file.folder) { [weak self] command in
                guard let self else { throw LeafFailure("DeskLeaf is quitting.") }
                return try await self.handle(command)
            }
            hotkeys = Hotkeys { [weak self] id in
                if let id { self?.switchDirectly(id) } else { self?.toggle(wide: true) }
            }
            session.$catalog.sink { [weak self] state in
                guard let self else { return }
                self.conflicts = self.hotkeys?.refresh(state) ?? []
                self.status?.button?.toolTip =
                    "DeskLeaf · "
                    + (state.current?.name
                        ?? (state.onDesktop ? state.desktopPage.name : text("显示全部窗口", "All windows")))
            }.store(in: &subscriptions)
            session.$notice.sink { [weak self] notice in
                self?.status?.button?.image = NSImage(
                    systemSymbolName: notice == nil ? "leaf" : "exclamationmark.circle",
                    accessibilityDescription: notice ?? "DeskLeaf")
            }.store(in: &subscriptions)
        } catch {
            startupError = error.localizedDescription
            session = nil
            item.button?.image = NSImage(
                systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "DeskLeaf")
            item.button?.toolTip = startupError
        }
    }

    @objc private func toggleMenu() {
        if session == nil {
            let menu = NSMenu()
            menu.addItem(withTitle: startupError ?? "DeskLeaf", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: text("查看本机数据", "Local data"), action: #selector(revealData), keyEquivalent: "")
                .target = self
            menu.addItem(
                withTitle: text("退出一页", "Quit DeskLeaf"), action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q")
            status?.menu = menu
            status?.button?.performClick(nil)
            return
        }
        toggle(wide: false)
    }

    @objc private func revealData() { NSWorkspace.shared.open(LibraryFile.defaultFolder) }

    private func toggle(wide: Bool) {
        if panel.visible && panel.wide == wide { panel.dismiss(); return }
        guard let session else { return }
        let model = PanelModel(session, wide: wide)
        model.conflicts = conflicts
        model.manage = { [weak self] route in
            self?.panel.dismiss()
            self?.manage(route)
        }
        model.overview = { [weak self] in self?.toggle(wide: true) }
        model.canSwitch = { [weak self] in self?.center.canSwitch() ?? false }
        model.close = { [weak self, weak model] in
            if let model { self?.panel.dismiss(ifCurrent: model) }
        }
        model.terminate = { NSApp.terminate(nil) }
        panel.present(model, anchor: status?.button)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !MacDesktop.background else { return false }
        manage(.library)
        return true
    }

    private func manage(_ route: CenterRoute) {
        guard let session else { return }
        center.present(session, route: route)
    }

    private func switchDirectly(_ id: UUID) {
        guard let session, !session.busy, center.canSwitch() else { return }
        panel.dismiss()
        Task { @MainActor in
            do { try await session.activate(id) } catch { session.inform(error.localizedDescription) }
            if session.notice != nil && !panel.visible { toggle(wide: false) }
        }
    }

    private func handle(_ command: SceneCommand) async throws -> String {
        guard let session else { throw LeafFailure("DeskLeaf is unavailable.") }
        switch command.action {
        case .status: return "ready; accessibility=\(MacDesktop.permitted)"
        case .picker: toggle(wide: true); return "picker"
        case .manage: manage(.library); return "manage"
        case .activate:
            guard let id = command.scene else { throw LeafFailure("Missing scene ID.") }
            guard !session.busy, center.canSwitch(interactive: false) else {
                throw LeafFailure("Finish the current operation in DeskLeaf.")
            }
            let keep: Set<String> =
                command.fromOrca
                ? Set(
                    NSWorkspace.shared.runningApplications.compactMap { app in
                        guard let id = app.bundleIdentifier,
                            id == "com.stablyai.orca" || id == "com.stablyai.orca.dev"
                                || id.hasPrefix("com.stablyai.orca.dev.")
                        else { return nil }
                        return id
                    }) : []
            do {
                try await session.activate(id, keeping: keep)
                return session.notice ?? "ok"
            } catch {
                session.inform(error.localizedDescription)
                throw error
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if session?.busy == true { return .terminateCancel }
        if center.confirmQuitIfNeeded() {
            panel.dismiss()
            return .terminateCancel
        }
        return .terminateNow
    }
}
