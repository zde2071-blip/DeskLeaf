import SwiftUI
import LeafCore
import LeafMac

struct LeafPanel: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var session: SceneSession
    @FocusState private var searching: Bool

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 16).frame(height: 54)
            Divider()
            if let issue = model.problem ?? session.notice
                ?? model.conflicts.first.map({
                    text("\($0) 被占用，换个快捷键试试。", "\($0) is unavailable. Try another shortcut.")
                })
            {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.circle")
                    Text(issue).font(.callout).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).lineLimit(4)
                    SmallAction("xmark", text("关闭消息", "Dismiss")) {
                        model.problem = nil
                        model.conflicts = []
                        session.dismissNotice()
                    }
                }.padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 7)
                    .background(LeafPalette.subtle)
            }
            Group {
                switch model.route {
                case .scenes:
                    if model.wide && !model.firstUse {
                        SceneOverview(model: model, session: session)
                    } else {
                        sceneList
                    }
                case .settings: Preferences(model: model, session: session)
                case .pins: PinnedApps(model: model, session: session)
                case .confirm(let prompt): confirmation(prompt)
                }
            }
            .disabled(session.busy)
            if session.busy {
                Divider()
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(text("正在核对窗口…", "Checking windows…")).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                }.padding(.horizontal, 18).frame(height: 44)
            } else if model.route == .scenes {
                Divider()
                footer.padding(.horizontal, 16).frame(height: 46)
            }
        }
        .frame(width: model.panelWidth)
        .background(LeafPalette.surface)
        .tint(.primary)
        .onExitCommand { model.back() }
    }

    @ViewBuilder var header: some View {
        HStack(spacing: 6) {
            if model.route == .scenes {
                Wordmark()
                Spacer()
                if !model.wide {
                    Button {
                        model.overview()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.grid.2x2")
                            Keycap(Hotkeys.labels[session.catalog.shortcut])
                        }
                    }.buttonStyle(.plain).help(text("场景总览", "Scene overview"))
                }
                if model.wide {
                    SmallAction("sidebar.left", text("管理场景", "Manage scenes")) { model.manage(.library) }
                }
                SmallAction("plus", text("新建场景", "New scene")) { model.manage(.edit(nil)) }
                    .keyboardShortcut("n", modifiers: .command)
                SmallAction("gearshape", text("设置", "Settings")) { model.manage(.settings) }
                    .keyboardShortcut(",", modifiers: .command)
            } else {
                SmallAction("chevron.left", text("返回", "Back")) { model.back() }
                Text(routeTitle).font(.headline)
                Spacer()
            }
        }.disabled(session.busy)
    }

    var routeTitle: String {
        switch model.route {
        case .scenes: return "DeskLeaf"
        case .settings: return text("设置", "Settings")
        case .pins: return text("始终显示", "Always visible")
        case .confirm(let prompt): return prompt.action
        }
    }

    @ViewBuilder private var sceneList: some View {
        if !model.granted {
            HStack(alignment: .center, spacing: 10) {
                LeafIcon(symbol: "accessibility")
                VStack(alignment: .leading, spacing: 3) {
                    Text(text("需要辅助功能权限", "Accessibility required")).fontWeight(.medium)
                    Text(text("用于读取和移动窗口。", "Needed to read and move windows.")).font(.caption).foregroundStyle(
                        .secondary)
                }
                Spacer(minLength: 4)
                Button(text("去授权", "Allow")) { MacDesktop.openPermissions() }.buttonStyle(TonedButton())
                SmallAction("arrow.clockwise", text("检查权限", "Check permission")) {
                    model.granted = MacDesktop.permitted
                }
            }.padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
        }
        if model.firstUse {
            VStack(spacing: 12) {
                Image(systemName: "macwindow.on.rectangle").font(.largeTitle).foregroundStyle(.secondary)
                Text(text("把眼前的桌面存成一页", "Save your first scene")).font(.title3.weight(.semibold))
                Text(text("先摆好窗口，切回来时就能接着做。", "Arrange your windows, then pick up where you left off."))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button(text("新建场景", "New scene")) { model.manage(.edit(nil)) }
                    .buttonStyle(TonedButton()).keyboardShortcut(.defaultAction).padding(.top, 5)
            }.frame(maxWidth: .infinity).padding(28)
        } else {
            if session.catalog.pages.count > 6 {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(text("搜索场景、分组或应用", "Find a scene, group or app"), text: $model.query)
                        .focusable().focused($searching)
                        .onSubmit { switchSelected() }
                        .onKeyPress(.upArrow) {
                            model.select(-1); return .handled
                        }
                        .onKeyPress(.downArrow) {
                            model.select(1); return .handled
                        }
                        .onChange(of: model.query) { _, _ in model.selection = model.results.first?.id }
                        .onAppear { searching = true }
                    if !model.query.isEmpty {
                        SmallAction("xmark.circle.fill", text("清除搜索", "Clear search")) { model.query = "" }
                    }
                }.leafField().padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 4)
            }
            let sections = model.sections
            if model.results.isEmpty {
                Text(text("没有匹配的场景", "No matching scenes")).foregroundStyle(.secondary).frame(height: 120)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            if session.catalog.desktopPage.matches(model.query) {
                                SceneRow(
                                    page: session.catalog.desktopPage, session: session, model: model, group: []
                                )
                                .id(Catalog.desktopID)
                                if !sections.isEmpty { Divider().padding(.horizontal, 8).padding(.vertical, 4) }
                            }
                            ForEach(sections, id: \.0) { group, pages in
                                if !group.isEmpty || session.catalog.groups.count > 1 {
                                    let title = group.isEmpty ? text("未分组", "Ungrouped") : group
                                    Button {
                                        if !model.collapsed.insert(group).inserted { model.collapsed.remove(group) }
                                        if !model.results.contains(where: { $0.id == model.selection }) {
                                            model.selection = model.results.first?.id
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: pages.isEmpty ? "chevron.right" : "chevron.down")
                                                .font(.system(size: 9, weight: .semibold)).frame(width: 10)
                                            Text(title).lineLimit(1)
                                            Spacer()
                                        }
                                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                                        .padding(.horizontal, 11).frame(height: 28).contentShape(Rectangle())
                                    }.buttonStyle(.plain).disabled(!model.query.isEmpty)
                                }
                                ForEach(pages) { page in
                                    SceneRow(page: page, session: session, model: model, group: pages)
                                        .id(page.id)
                                }
                            }
                        }.padding(10)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: listHeight)
                    .onChange(of: model.selection, initial: true) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
        }
    }

    private var listHeight: CGFloat {
        let groups = session.catalog.groups
        let groupCount = groups.count == 1 && groups.first == "" ? 0 : groups.count
        let count = session.catalog.pages.count
        let height = 86 + count * 51 + groupCount * 30
        return min(CGFloat(height), max(120, min(394, model.availableHeight - 275)))
    }

    private func switchSelected() {
        if let id = model.selection, model.results.contains(where: { $0.id == id }) { model.activate(id) }
    }

    @ViewBuilder private var footer: some View {
        HStack(spacing: 7) {
            if model.wide {
                if !model.firstUse {
                    Keycap(model.query.isEmpty ? "← ↑ ↓ →" : "↑ ↓")
                    Text(text("选择", "Navigate"))
                }
                Keycap("↵")
                Text(model.firstUse ? text("新建场景", "New scene") : text("切换", "Switch"))
                Spacer()
                Keycap("esc")
                Text(model.query.isEmpty ? text("关闭", "Close") : text("清除搜索", "Clear search"))
            } else {
                Button {
                    model.manage(.library)
                } label: {
                    Label(text("管理场景", "Manage"), systemImage: "sidebar.left")
                }.buttonStyle(.plain)
                Spacer()
                if !session.catalog.parked.isEmpty {
                    Button {
                        guard model.canSwitch() else { model.close(); return }
                        model.perform {
                            try await session.showAll()
                            model.hint = text("已退出场景", "Left scene")
                        }
                    } label: {
                        Label(text("显示全部窗口", "Show all windows"), systemImage: "rectangle.on.rectangle")
                    }.buttonStyle(.plain).help(
                        text("显示由一页收起的窗口并退出当前场景", "Restore windows minimized by DeskLeaf and leave this scene"))
                } else {
                    Text(model.hint ?? text("仅保存在这台 Mac", "Stored on this Mac")).lineLimit(1)
                }
                Spacer()
                SmallAction("power", text("退出一页", "Quit DeskLeaf")) { model.terminate() }
            }
        }.font(.system(size: 12)).foregroundStyle(.secondary)
    }

    private func confirmation(_ prompt: CenterPrompt) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(prompt.title).font(.headline).fixedSize(horizontal: false, vertical: true)
            Text(prompt.explanation).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                Spacer()
                Button(text("取消", "Cancel")) { model.back() }.buttonStyle(.plain)
                Button(prompt.action) { model.confirm(prompt) }.buttonStyle(
                    TonedButton(destructive: prompt.destructive))
            }
        }.padding(20)
    }
}

struct SceneRow: View {
    let page: Page
    @ObservedObject var session: SceneSession
    @ObservedObject var model: PanelModel
    let group: [Page]
    @State private var over = false
    private var current: Bool { page.id == session.catalog.currentID }
    private var selected: Bool { model.selection == page.id }

    var body: some View {
        HStack(spacing: 7) {
            Button {
                model.activate(page.id)
            } label: {
                HStack(spacing: 10) {
                    LeafIcon(symbol: page.symbol, size: model.wide ? 36 : 32)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(page.name).font(.system(size: model.wide ? 14 : 13, weight: .medium)).lineLimit(1)
                            if current {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(LeafPalette.accent)
                                    .font(.system(size: 12)).accessibilityLabel(text("当前场景", "Current scene"))
                            }
                        }
                        if model.wide {
                            Text(summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    AppStrip(windows: page.latest.windows).allowsHitTesting(false)
                    if let digit = page.digit { Keycap("\(session.catalog.digitsPrefix)\(digit)") }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            if page.id == Catalog.desktopID {
                Color.clear.frame(width: 24, height: 1).accessibilityHidden(true)
            } else {
                Menu {
                    Button(text("编辑场景", "Edit scene")) { model.manage(.edit(page.id)) }
                    Button(text("上移", "Move up")) { model.run { try session.move(page.id, by: -1) } }
                        .disabled(group.first?.id == page.id)
                    Button(text("下移", "Move down")) { model.run { try session.move(page.id, by: 1) } }
                        .disabled(group.last?.id == page.id)
                    Divider()
                    Button(text("恢复初始状态…", "Restore starting layout…")) { model.navigate(.confirm(.restore(page))) }
                    if current {
                        Button(text("设为初始状态…", "Set starting layout…")) { model.navigate(.confirm(.update(page))) }
                    }
                    Divider()
                    Button(text("删除场景…", "Delete scene…"), role: .destructive) {
                        model.navigate(.confirm(.delete(page)))
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.medium)).foregroundStyle(.secondary)
                        .frame(width: 24, height: 28).contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(text("更多操作", "More actions"))
            }
        }.padding(.leading, 10).padding(.trailing, 8).frame(height: model.wide ? 56 : 49)
            .background(selected || over ? LeafPalette.subtle : .clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10).strokeBorder(
                    selected ? Color.accentColor : .clear, lineWidth: 1.5)
            )
            .onHover { over = $0 }
    }

    private var summary: String {
        if current { return text("正在使用", "Current scene") }
        let windows = page.latest.windows.count
        let tabs = page.latest.windows.reduce(0) { $0 + $1.pages.count }
        if windows == 0 { return text("空白场景", "Empty scene") }
        let count = text("\(windows) 个窗口", windows == 1 ? "1 window" : "\(windows) windows")
        return tabs > 0 ? count + text(" · \(tabs) 个标签", tabs == 1 ? " · 1 tab" : " · \(tabs) tabs") : count
    }
}
