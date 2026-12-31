import SwiftUI
import LeafCore
import LeafMac

struct PageEditor: View {
    @ObservedObject var model: CenterModel
    @ObservedObject var session: SceneSession
    let id: UUID?
    @State private var info: SceneInfo
    @State private var original: SceneInfo
    @State private var selection: CaptureSelection?
    @State private var baseline: CaptureSelection?
    @State private var live: Bool
    @State private var blank = false
    @State private var initial = false
    @State private var expanded = Set<WindowID>()
    @State private var highlighted: WindowID?
    @State private var scanError: String?
    @State private var refreshNotice: String?
    @State private var filter = ""
    @State private var reading = false
    @State private var choosingSymbol = false
    @FocusState private var editingName: Bool
    private let seeded: Bool

    @MainActor
    init(model: CenterModel, session: SceneSession, id: UUID?, seed: CaptureSelection? = nil) {
        self.model = model
        self.session = session
        self.id = id
        let page =
            id == Catalog.desktopID ? session.catalog.desktopPage : session.catalog.pages.first { $0.id == id }
        let values =
            page.map(SceneInfo.init)
            ?? SceneInfo(
                name: seed == nil ? "" : text("统计学复习", "Statistics"), symbol: seed == nil ? "leaf" : "book.closed",
                group: model.group, digit: Self.freeDigit(session.catalog))
        let source = seed ?? page.map { CaptureSelection($0.latest) }
        _info = State(initialValue: values)
        _original = State(initialValue: values)
        _selection = State(initialValue: source)
        _baseline = State(initialValue: source)
        _live = State(initialValue: seed != nil || id == nil)
        _expanded = State(
            initialValue: Set(
                (source?.windows ?? []).filter { $0.isBrowser && (seed != nil || $0.pages.count <= 5) }.prefix(1)
                    .map(\.key)))
        seeded = seed != nil
    }

    private static func freeDigit(_ state: Catalog) -> Int? {
        let taken = Set(state.pages.compactMap(\.digit))
        return (1...9).first { !taken.contains($0) }
    }
    private var desktop: Bool { id == Catalog.desktopID }
    private var page: Page? { desktop ? session.catalog.desktopPage : session.catalog.pages.first { $0.id == id } }
    private var creating: Bool { id == nil }
    private var active: Bool { id != nil && session.catalog.active == id }
    private var current: CaptureSelection? {
        if blank { return nil }
        if initial { return page.map { CaptureSelection($0.initial) } }
        return selection
    }
    private var viewOnly: Bool { initial || (active && !live) }
    private var contentChanged: Bool { !blank && selection != baseline }
    private var changed: Bool { original != info || contentChanged || blank }
    private var valid: Bool {
        guard !info.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !session.busy, !reading else {
            return false
        }
        if !blank && scanError != nil && (creating || contentChanged) { return false }
        if creating { return blank || selection?.isEmpty == false }
        if desktop { return contentChanged && !session.catalog.onDesktop }
        return page != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { size in
                HStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if desktop {
                                Text(text("普通桌面", "Desktop")).font(.title2.weight(.semibold))
                                Text(
                                    text(
                                        "取消勾选无法恢复的窗口。移除后不再尝试重开，原文件仍会保留。",
                                        "Deselect unavailable windows to stop reopening them. Your files remain unchanged."
                                    )
                                )
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            } else {
                                sceneInfo
                            }
                            Divider()
                            preview
                        }.padding(24)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: max(335, min(434, size.size.width * 0.39)))
                    Divider()
                    contents.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .controlBackgroundColor))
                }
            }
            .disabled(session.busy)
            Divider()
            footer
        }
        .onChange(of: changed) { _, dirty in model.dirty = dirty }
        .task {
            if !seeded {
                if creating { editingName = true }
                if creating || active { await refresh() }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                cancel()
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel(text("返回", "Back")).disabled(session.busy)
            Text(creating ? text("新建场景", "New scene") : text("查看与编辑", "Edit scene"))
                .font(.title2.weight(.semibold))
            Spacer()
            if creating {
                Picker(text("起点", "Source"), selection: $blank) {
                    Text(text("捕捉当前桌面", "Capture desktop")).tag(false)
                    Text(text("空白起步", "Start empty")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 266)
            } else if !desktop {
                Picker(text("场景内容", "Scene contents"), selection: $initial) {
                    Text(live ? text("当前窗口", "Live windows") : text("最近状态", "Latest")).tag(false)
                    Text(text("初始状态", "Starting layout")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 248)
            }
        }.padding(.horizontal, 24).frame(height: 63)
            .onChange(of: initial) { _, _ in
                highlighted = nil; filter = ""; expanded = []
            }
            .disabled(session.busy)
    }

    private var sceneInfo: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: text("场景名称", "Scene name"))
            HStack(spacing: 10) {
                Button {
                    choosingSymbol = true
                } label: {
                    LeafIcon(symbol: info.symbol, size: 34).foregroundStyle(previewHue)
                }.buttonStyle(.plain)
                    .accessibilityLabel(text("选择图标", "Choose icon"))
                    .help(text("选择图标", "Choose icon"))
                    .popover(isPresented: $choosingSymbol) {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 5), count: 5), spacing: 5)
                        {
                            ForEach(LeafPalette.glyphs, id: \.self) { symbol in
                                Button {
                                    info.symbol = symbol
                                    choosingSymbol = false
                                } label: {
                                    LeafIcon(symbol: symbol, size: 34)
                                        .foregroundStyle(info.symbol == symbol ? Color.accentColor : Color.primary)
                                }.buttonStyle(.plain).accessibilityLabel(symbol)
                            }
                        }.padding(14)
                    }
                TextField(text("例如，统计学复习", "e.g. Statistics"), text: $info.name)
                    .focused($editingName).leafField().font(.body.weight(.semibold))
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: text("分组", "Group"))
                    HStack(spacing: 2) {
                        TextField(text("可选", "Optional"), text: $info.group).textFieldStyle(.plain)
                        if session.catalog.groups.contains(where: { !$0.isEmpty }) {
                            Menu {
                                Button(text("未分组", "Ungrouped")) { info.group = "" }
                                ForEach(session.catalog.groups.filter { !$0.isEmpty }, id: \.self) { name in
                                    Button(name) { info.group = name }
                                }
                            } label: {
                                Image(systemName: "chevron.down").font(.caption)
                            }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                            .accessibilityLabel(text("已有分组", "Choose group"))
                        }
                    }.leafField()
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: text("快捷键", "Shortcut"))
                    Picker(text("快捷键", "Shortcut"), selection: $info.digit) {
                        Text(text("无", "None")).tag(Int?.none)
                        ForEach(1...9, id: \.self) { digit in
                            Text("\(session.catalog.digitsPrefix)\(digit)").tag(Optional(digit))
                                .disabled(session.catalog.pages.contains { $0.id != id && $0.digit == digit })
                        }
                    }.labelsHidden().frame(height: 34)
                }.frame(width: 102)
            }
        }
    }

    private var previewHue: Color {
        Page(name: info.name, symbol: info.symbol, initial: Snapshot([])).hue
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(title: text("布局预览", "Layout preview"))
                if let current { AppStrip(windows: current.records) }
            }
            LayoutPreview(
                windows: current?.windows ?? [], color: previewHue,
                selection: current?.included, highlight: highlighted, detailed: true,
                hover: { highlighted = $0 },
                toggle: viewOnly
                    ? nil
                    : { window in
                        let next = selection?.included.contains(window.key) != true; selection?.select(window, next)
                    }
            )
            .aspectRatio(1.68, contentMode: .fit)
            if let hovered = current?.windows.first(where: { $0.key == highlighted }) {
                HStack {
                    AppIcon(app: hovered.app, size: 22)
                    Text(hovered.displayTitle).font(.callout).lineLimit(2)
                }
            } else {
                Label(
                    text("按窗口位置绘制，不保存屏幕截图。", "Drawn from positions. No screen pixels are saved."),
                    systemImage: "lock"
                )
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var contents: some View {
        if blank {
            ContentUnavailableView(
                text("从空白桌面开始", "Start with an empty desktop"), systemImage: "macwindow.badge.plus",
                description: Text(
                    text(
                        "当前窗口会暂时收起。接下来打开的窗口，在切走时自动记住。",
                        "Current windows will be minimized. New windows are saved when you switch away.")))
        } else if reading {
            ProgressView(text("正在读取窗口…", "Reading windows…"))
        } else {
            VStack(alignment: .leading, spacing: 0) {
                windowHeader
                if let scanError, !initial {
                    HStack(spacing: 10) {
                        Text(scanError).font(.callout).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if !MacDesktop.permitted { Button(text("去授权", "Allow")) { MacDesktop.openPermissions() } }
                    }.padding(.horizontal, 22).padding(.bottom, 12)
                } else if let refreshNotice, !initial {
                    Label(refreshNotice, systemImage: "info.circle")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 22).padding(.bottom, 12)
                }
                Divider()
                if let current, !current.windows.isEmpty {
                    windowList(current)
                } else {
                    ContentUnavailableView(
                        text("没有可用窗口", "No windows yet"), systemImage: "macwindow",
                        description: Text(
                            (creating || active) && !initial
                                ? text("先打开需要的普通窗口，再点刷新。", "Open a regular window, then refresh.")
                                : text("这个状态没有保存窗口。", "This layout has no saved windows.")))
                }
            }
        }
    }

    private var windowHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(text("窗口与网页", "Windows and tabs")).font(.title3.weight(.semibold))
                Spacer()
                if current?.windows.contains(where: { !$0.pages.isEmpty }) == true && filter.isEmpty {
                    Button(expanded.isEmpty ? text("展开网页", "Show tabs") : text("收起网页", "Hide tabs")) {
                        if expanded.isEmpty {
                            expanded = Set((current?.windows ?? []).filter(\.isBrowser).map(\.key))
                        } else {
                            expanded = []
                        }
                    }.buttonStyle(.link)
                }
                if !viewOnly && filter.isEmpty && current?.windows.isEmpty == false {
                    Button(current?.allSelected == true ? text("全不选", "Deselect all") : text("全选", "Select all")) {
                        let next = current?.allSelected != true
                        selection?.selectAll(next)
                    }.buttonStyle(.link)
                }
                if (creating || active) && !initial {
                    SmallAction("arrow.clockwise", text("刷新捕捉", "Refresh capture")) { Task { await refresh() } }
                        .keyboardShortcut("r")
                }
            }
            if initial {
                Text(text("创建时的起点。日常切换不会改动它。", "Your saved starting layout stays intact when switching."))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(text("筛选应用、文件或标签", "Filter apps, files or tabs"), text: $filter)
                    if !filter.isEmpty {
                        SmallAction("xmark.circle.fill", text("清除", "Clear")) { filter = "" }
                    }
                }.leafField()
            }
        }.padding(.horizontal, 22).padding(.vertical, 16)
    }

    private func windowList(_ choice: CaptureSelection) -> some View {
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let indices = choice.windows.indices.filter { index in
            let window = choice.windows[index]
            return query.isEmpty
                || [window.name, window.title, window.document ?? ""].contains {
                    $0.localizedCaseInsensitiveContains(query)
                }
                || window.pages.indices.contains {
                    window.tabTitle($0).localizedCaseInsensitiveContains(query)
                        || window.pages[$0].localizedCaseInsensitiveContains(query)
                }
        }
        return ScrollView {
            LazyVStack(spacing: 0) {
                if indices.isEmpty { ContentUnavailableView.search(text: query) }
                ForEach(indices, id: \.self) { i in
                    let window = choice.windows[i]
                    let key = window.key
                    WindowChoiceRow(
                        window: window, index: i, choice: choice, viewOnly: viewOnly, query: query,
                        expanded: expanded.contains(key), highlighted: highlighted == key,
                        onHover: { over in if over || highlighted == key { highlighted = over ? key : nil } },
                        expand: { if !expanded.insert(key).inserted { expanded.remove(key) } },
                        toggle: { flag in selection?.select(window, flag) },
                        choose: { tab, flag in selection?.select(window, tab: tab, flag) })
                    if i != indices.last { Divider().padding(.horizontal, 14) }
                }
            }.padding(.vertical, 6).padding(.horizontal, 10)
        }.scrollBounceBehavior(.basedOnSize)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                if let current {
                    Text(
                        text(
                            "已选 \(current.included.count) / \(current.windows.count) 个窗口 · \(current.tabCount) 个标签",
                            "\(current.included.count) of \(current.windows.count) windows · \(current.tabCount) tabs"
                        )
                    )
                    .font(.body.weight(.medium))
                }
                Text(footnote).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if reading || session.busy { ProgressView().controlSize(.small) }
            Button(text("取消", "Cancel")) { cancel() }
                .keyboardShortcut(.cancelAction).disabled(session.busy)
            Button(creating ? text("创建并进入", "Create and enter") : text("保存", "Save")) { save() }
                .buttonStyle(TonedButton()).keyboardShortcut(.defaultAction).disabled(!valid)
        }.padding(.horizontal, 24).frame(minHeight: 76)
    }

    private var footnote: String {
        if blank { return text("切回原桌面就能找回现在的窗口。", "Return to your previous desktop to find these windows.") }
        if initial {
            return text(
                "此处仅供查看。保存时只应用对场景和最近状态的修改。", "Read only. Saving only applies edits to the scene and latest layout.")
        }
        if current?.splitCount ?? 0 > 0 {
            return text(
                "部分选中的网页会在独立窗口打开，原窗口保留全部标签。",
                "Selected tabs open in a separate window. All original tabs stay intact.")
        }
        if creating {
            return text(
                "完整勾选的窗口转入新场景，没选的留在原桌面。",
                "Selected windows move into the new scene. Others stay on the previous desktop.")
        }
        if desktop { return text("只修改普通桌面，下次切回时生效。", "Changes apply next time you return to Desktop.") }
        if contentChanged {
            return text(
                "取消勾选的窗口会回到普通桌面，初始状态保持不变。", "Removed windows return to Desktop. The starting layout is preserved.")
        }
        return text("普通切换只更新最近状态。", "Switching only updates the latest layout.")
    }
    private func cancel() { model.navigate(.library) }

    private func restoreChoices(_ previous: CaptureSelection, into next: inout CaptureSelection) {
        var needsReview = false
        for window in next.windows {
            guard let original = previous.windows.first(where: { $0.key == window.key }),
                original.missingTabCount == window.missingTabCount,
                (try? CaptureSelection(Snapshot([original])).verify(against: [window])) != nil
            else {
                next.select(window, false)
                needsReview = true
                continue
            }
            if previous.isSplit(original) {
                next.select(window, false)
                for index in previous.chosen(original) { next.select(window, tab: index, true) }
            } else {
                next.select(window, previous.included.contains(window.key))
            }
        }
        if needsReview {
            filter = ""
            refreshNotice = text(
                "新增或内容有变化的窗口暂未勾选，请重新确认。",
                "New or changed windows are unchecked. Review them before saving.")
        }
    }

    private func refresh() async {
        guard !reading, !session.busy else { return }
        reading = true
        defer { reading = false }
        scanError = nil
        refreshNotice = nil
        do {
            let preview = try await session.preview()
            if let id, preview.origin != id {
                throw LeafFailure(text("场景已经切换，请重新进入编辑。", "The active scene changed. Reopen the editor."))
            }
            let keep = selection
            var next = preview
            if live, let keep {
                restoreChoices(keep, into: &next)
            }
            selection = next
            baseline = preview
            if keep == nil {
                if preview.windows.count <= 3,
                    let browser = preview.windows.first(where: { $0.isBrowser && $0.pages.count <= 5 })
                {
                    expanded = [browser.key]
                } else {
                    expanded = []
                }
            } else {
                expanded.formIntersection(preview.windows.map(\.key))
            }
            highlighted = nil
            live = true
        } catch {
            let retry = text("已保留原选择，请刷新后再保存。", "Your choices are kept. Refresh before saving.")
            scanError =
                selection != nil && (creating || contentChanged)
                ? "\(error.localizedDescription) \(retry)" : error.localizedDescription
        }
    }
    private func save() {
        guard valid else { return }
        let values = SceneInfo(name: info.name, symbol: info.symbol, group: info.group, digit: info.digit)
        model.perform {
            if let id {
                try await session.revise(id, info: values, selection: contentChanged ? selection : nil, live: live)
            } else {
                try await session.create(
                    name: values.name, symbol: values.symbol, group: values.group, digit: values.digit,
                    blank: blank, selection: blank ? nil : selection)
            }
            model.search = ""
            if !model.group.isEmpty && model.group != values.group { model.scope = .all }
            model.navigate(.library, force: true)
            if creating && session.notice == nil { model.close() }
        }
    }
}
