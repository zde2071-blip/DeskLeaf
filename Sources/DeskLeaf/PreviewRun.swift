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
            var created = record
            repeat { created.key.number += 500 } while (visible + parked).contains { $0.key == created.key }
            visible.append(created)
            return created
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
                let layouts: [[[Double]]] = [
                    [[0, 0, 0.59, 1], [0.59, 0, 0.41, 0.56], [0.59, 0.56, 0.41, 0.44]],
                    [[0.11, 0.10, 0.59, 0.77], [0.60, 0.4, 0.4, 0.6], [0.35, 0, 0.65, 0.7]],
                    [[0, 0, 0.51, 1], [0.51, 0, 0.49, 1]],
                    [[0, 0.58, 0.40, 0.42], [0, 0, 0.40, 0.58], [0.40, 0, 0.60, 1]],
                    [[0.12, 0.4, 0.58, 0.6], [0.36, 0.04, 0.60, 0.83]],
                ]
                var library = Catalog()
                for (order, scene) in scenes.enumerated() {
                    let windows = scene.3.map { i -> WindowRecord in
                        let key = WindowID(pid: Int32(i + 1), launch: 2600, number: UInt32(50 * order + i + 1))
                        let pages = i == 0 ? (0..<(order + 2)).map { "https://example.org/\(order)/\($0)" } : []
                        let index = scene.3.firstIndex(of: i) ?? 0
                        var record = WindowRecord(
                            app: apps[i].0, name: apps[i].1, title: scene.0, key: key,
                            frame: layouts[order][index], pages: pages)
                        if i == 0 {
                            record.tabTitles = pages.indices.map { text("项目资料 \($0 + 1)", "Reference \($0 + 1)") }
                        }
                        return record
                    }
                    library.pages.append(
                        Page(
                            name: scene.0, symbol: scene.1, group: scene.2, digit: order + 1,
                            initial: Snapshot(windows)))
                    library.pages[order].favorite = [0, 3].contains(order)
                    library.pages[order].lastUsed = Date().addingTimeInterval(
                        -Double([45, 600, 2700, 9000, 172800][order]))
                    if order == 0 { desktop.visible = windows } else { desktop.parked += windows }
                }
                let everyday = WindowRecord(
                    app: "com.apple.finder", name: "Finder", title: "Downloads",
                    key: .init(pid: 10, launch: 123, number: 480), frame: [0.18, 0.12, 0.64, 0.78])
                desktop.parked += [everyday]
                library.desktop = Snapshot([everyday])
                if !serve { library.pages[4].sleeping = RestState(releasedTabs: 4, offline: false) }
                library.active = library.pages.first?.id
                library.parked = Set(desktop.parked.map(\.key))
                try session.update { $0 = library }
                if serve {
                    try await serveCommands(folder: folder, session: session, desktop: desktop)
                } else {
                    try render(session, output, "switcher", wide: true)
                    try render(session, output, "menu", wide: false)
                    try render(session, output, "settings", wide: false, detail: .settings)
                    try render(session, output, "switcher-dark", wide: true, dark: true)
                    try renderCenter(session, output)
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
                let page = try id == Catalog.desktopID ? session.catalog.desktopPage : session.catalog.page(id)
                guard desktop.visible.map(\.key) == page.latest.windows.map(\.key) else {
                    throw LeafFailure("Wrong window order.")
                }
                count += 1
                return "ok"
            }
            print(folder.path)
            fflush(stdout)
            for _ in 0..<600 {
                if count == 5 { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            withExtendedLifetime(receiver) {}
            guard count == 5 else { throw LeafFailure("Fixture requests timed out.") }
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
            try writeView(root, to: output, name: name, dark: dark)
        }

        private static func renderCenter(_ session: SceneSession, _ output: URL) throws {
            let center = CenterModel(session)
            let state = session.catalog
            let library = WorkspaceCenter(model: center, session: session)
            try writeView(library.frame(width: 1120, height: 716), to: output, name: "library", dark: false)
            try writeView(library.frame(width: 1120, height: 716), to: output, name: "library-dark", dark: true)
            try writeView(library.frame(width: 880, height: 570), to: output, name: "compact", dark: false)
            center.route = .settings
            center.settings.granted = true
            try writeView(library.frame(width: 1040, height: 705), to: output, name: "preferences", dark: false)
            center.route = .edit(state.pages[3].id)
            try writeView(library.frame(width: 1090, height: 702), to: output, name: "edit", dark: false)
            let titles = [
                text("统计学课程主页", "Statistics course"), text("第一周 · 描述统计", "Week 1 · Summary statistics"),
                text("大阪旅行计划", "Osaka travel plans"), text("房间与价格", "Rooms and rates"),
                text("习题三 · 抽样分布", "Problem set 3 · Sampling"), text("概率密度函数", "Probability density"),
                text("机票查询", "Flight search"), text("正态分布表", "Normal tables"),
                text("车票预订", "Train reservations"), text("作业提交", "Submit assignment"),
            ]
            let hosts = [
                "study", "course", "travel", "hotels", "exercise", "math", "flights", "math", "train", "study",
            ]
            var browser = WindowRecord(
                app: "com.apple.Safari", name: "Safari", title: titles[4],
                key: .init(pid: 11, launch: 12, number: 13),
                frame: [0.49, 0, 0.51, 0.59],
                pages: hosts.indices.map { "https://\(hosts[$0]).example.org/page/\($0)" }, selected: 4)
            browser.tabTitles = titles
            let pdf = WindowRecord(
                app: "com.apple.Preview", name: text("预览", "Preview"), title: "Statistics.pdf",
                key: .init(pid: 12, launch: 20, number: 21), frame: [0, 0, 0.49, 1],
                document: "file:///Courses/Statistics/Statistics.pdf")
            let notes = WindowRecord(
                app: "com.apple.Notes", name: text("备忘录", "Notes"), title: text("第三章笔记", "Chapter 3 notes"),
                key: .init(pid: 13, launch: 25, number: 23), frame: [0.49, 0.59, 0.51, 0.41])
            var choice = CaptureSelection(Snapshot([browser, pdf, notes]), origin: state.currentID)
            for index in [2, 3, 6, 8] { choice.select(browser, tab: index, false) }
            let capture = PageEditor(model: center, session: session, id: nil, seed: choice)
                .background(LeafPalette.surface)
            try writeView(capture.frame(width: 1120, height: 810), to: output, name: "new", dark: false)
            try writeView(capture.frame(width: 1120, height: 810), to: output, name: "new-dark", dark: true)
            try writeView(capture.frame(width: 880, height: 570), to: output, name: "new-compact", dark: false)
        }

        private static func writeView<V: View>(_ root: V, to output: URL, name: String, dark: Bool) throws {
            let host = NSHostingView(rootView: root.environment(\.colorScheme, dark ? .dark : .light))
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
            guard !window.isVisible, bounds.width > 300, bounds.height > 125, bounds.height < 850,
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
