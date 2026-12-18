import AppKit
import SwiftUI
import LeafCore
import LeafMac

#if DEBUG
    @MainActor
    private final class SampleDesktop: DesktopDriver {
        var visible: [WindowRecord] = []
        var parked: [WindowRecord] = []

        func inventory(_ settings: Catalog, lookingFor: Set<String>) async throws -> Inventory {
            Inventory(visible: visible, other: parked)
        }

        func open(_ record: WindowRecord, settings: Catalog) async throws -> WindowRecord {
            visible.append(record)
            return record
        }

        func place(_ target: WindowRecord, on key: WindowID) -> Bool {
            guard (visible + parked).contains(where: { $0.key == key }) else { return false }
            parked.removeAll { $0.key == key }
            visible.removeAll { $0.key == key }
            visible.insert(target, at: 0)
            return true
        }

        func minimize(_ key: WindowID) -> Bool {
            guard let index = visible.firstIndex(where: { $0.key == key }) else { return false }
            parked.append(visible.remove(at: index))
            return true
        }

        func recover(_ keys: Set<WindowID>) -> Set<WindowID> {
            visible += parked.filter { keys.contains($0.key) }
            parked.removeAll { keys.contains($0.key) }
            return []
        }
    }

    @MainActor
    enum PreviewRun {
        static func start() async {
            do {
                let args = CommandLine.arguments
                guard MacDesktop.background else { exit(2) }
                let manager = FileManager.default
                let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer { try? manager.removeItem(at: folder) }
                let desktop = SampleDesktop()
                let session = try SceneSession(file: LibraryFile(folder: folder), driver: desktop)
                let serve = args.contains("--serve-fixtures")
                guard serve || args.contains("--render") else { exit(0) }
                let output = URL(fileURLWithPath: args.last ?? "")
                if !serve {
                    try manager.createDirectory(at: output, withIntermediateDirectories: true)
                    try render(session, output, "empty", wide: false, granted: false)
                }
                let apps = [
                    ("com.apple.Safari", "Safari"), ("com.apple.Preview", "Preview"), ("com.apple.Notes", "Notes"),
                    ("com.apple.Terminal", "Terminal"), ("com.apple.finder", "Finder"), ("com.apple.mail", "Mail"),
                    ("com.apple.Music", "Music"), ("com.apple.iCal", "Calendar"),
                ]
                let work = text("工作", "Work")
                let study = text("个人", "Personal")
                let scenes: [(String, String, String, [Int])] = [
                    (text("产品开发", "Development"), "curlybraces", work, [3, 0, 4]),
                    (text("设计评审", "Design review"), "pencil.and.outline", work, [1, 2, 0]),
                    (text("邮件与日程", "Inbox & planning"), "tray", work, [5, 7]),
                    (text("数学学习", "Study"), "book.closed", study, [2, 0, 1]),
                    (text("放松一下", "Wind down"), "headphones", study, [6, 0]),
                ]
                var library = Catalog()
                for (order, scene) in scenes.enumerated() {
                    let windows = scene.3.map { i -> WindowRecord in
                        let key = WindowID(pid: Int32(i + 1), launch: 2600, number: UInt32(50 * order + i + 1))
                        let pages = i == 0 ? (0..<(order + 2)).map { "https://example.org/\(order)/\($0)" } : []
                        return WindowRecord(app: apps[i].0, name: apps[i].1, title: scene.0, key: key, pages: pages)
                    }
                    library.pages.append(
                        Page(
                            name: scene.0, symbol: scene.1, group: scene.2, digit: order + 1,
                            initial: Snapshot(windows)))
                    if order == 0 { desktop.visible = windows } else { desktop.parked += windows }
                }
                library.active = library.pages.first?.id
                library.parked = Set(desktop.parked.map(\.key))
                try session.update { $0 = library }
                if serve {
                    try await serveCommands(folder: folder, session: session, desktop: desktop)
                } else {
                    try render(session, output, "switcher", wide: true)
                    try render(session, output, "menu", wide: false)
                    try render(session, output, "settings", wide: false, detail: .settings)
                    try render(session, output, "new", wide: false, detail: .edit(nil))
                    try render(session, output, "edit", wide: false, detail: .edit(library.active))
                    try render(session, output, "switcher-dark", wide: true, dark: true)
                    print("Rendered isolated DeskLeaf panels in \(output.lastPathComponent)")
                }
                try? manager.removeItem(at: folder)
                exit(0)
            } catch {
                FileHandle.standardError.write(Data((String(describing: error) + "\n").utf8))
                exit(1)
            }
        }

        private static func serveCommands(folder: URL, session: SceneSession, desktop: SampleDesktop) async throws {
            var count = 0
            let receiver = try CommandReceiver(root: folder) { command in
                guard command.action == .activate, let id = command.scene else {
                    throw LeafFailure("Expected a scene.")
                }
                try await session.activate(id)
                let page = try session.catalog.page(id)
                guard desktop.visible.map(\.key) == page.latest.windows.map(\.key) else {
                    throw LeafFailure("Wrong window order.")
                }
                count += 1
                return "ok"
            }
            print(folder.path)
            fflush(stdout)
            for _ in 0..<600 {
                if count == 3 { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            withExtendedLifetime(receiver) {}
            guard count == 3 else { throw LeafFailure("Fixture requests timed out.") }
            try await Task.sleep(for: .milliseconds(300))
        }

        private static func render(
            _ session: SceneSession, _ output: URL, _ name: String, wide: Bool,
            granted: Bool = true, detail: Detail = .scenes, dark: Bool = false
        ) throws {
            let model = PanelModel(session, wide: wide)
            model.granted = granted
            model.route = detail
            let root = LeafPanel(model: model, session: session).fixedSize()
                .environment(\.colorScheme, dark ? .dark : .light)
            let host = NSHostingView(rootView: root)
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = host.appearance
            window.contentView = host
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            let bounds = host.bounds
            guard !window.isVisible, bounds.width > 300, bounds.height > 125, bounds.height < 740,
                let bitmap = host.bitmapImageRepForCachingDisplay(in: bounds)
            else {
                throw LeafFailure("Invalid offscreen render for \(name).")
            }
            host.cacheDisplay(in: bounds, to: bitmap)
            guard let data = bitmap.representation(using: .png, properties: [:]) else {
                throw LeafFailure("PNG failed.")
            }
            try data.write(to: output.appendingPathComponent(name + ".png"))
            window.close()
        }
    }
#endif
