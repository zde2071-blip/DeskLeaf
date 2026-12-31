import SwiftUI
import LeafCore
import LeafMac

struct WorkspaceCenter: View {
    @ObservedObject var model: CenterModel
    @ObservedObject var session: SceneSession
    var body: some View {
        VStack(spacing: 0) {
            if let message = model.issue ?? session.notice {
                HStack(spacing: 10) {
                    Image(systemName: model.issue == nil ? "info.circle" : "exclamationmark.triangle")
                        .foregroundStyle(model.issue == nil ? Color.accentColor : .orange)
                    Text(message).lineLimit(4).frame(maxWidth: .infinity, alignment: .leading).textSelection(
                        .enabled)
                    SmallAction("xmark", text("关闭消息", "Dismiss")) {
                        model.issue = nil; session.dismissNotice()
                    }
                }.padding(.horizontal, 18).padding(.vertical, 7).background(LeafPalette.subtle)
                Divider()
            }
            Group {
                switch model.route {
                case .library:
                    SceneLibrary(model: model, session: session)
                case .edit(let id):
                    PageEditor(model: model, session: session, id: id).id(id)
                case .settings:
                    CenterSettings(model: model, panel: model.settings, session: session)
                }
            }
        }
        .frame(minWidth: 880, minHeight: 570)
        .background(LeafPalette.surface)
        .alert(
            model.prompt?.title ?? "",
            isPresented: Binding(get: { model.prompt != nil }, set: { if !$0 { model.prompt = nil } }),
            presenting: model.prompt
        ) { prompt in
            Button(text("取消", "Cancel"), role: .cancel) {}
            Button(prompt.action, role: prompt.destructive ? .destructive : nil) { model.confirm(prompt) }
        } message: { prompt in
            Text(prompt.explanation)
        }
    }
}

private struct CenterSettings: View {
    @ObservedObject var model: CenterModel
    @ObservedObject var panel: PanelModel
    @ObservedObject var session: SceneSession
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    back()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .keyboardShortcut(.cancelAction).accessibilityLabel(text("返回", "Back"))
                Text(panel.route == .pins ? text("始终显示", "Always visible") : text("设置", "Settings"))
                    .font(.title2.weight(.semibold))
                Spacer()
                Wordmark()
            }.padding(.horizontal, 24).frame(height: 65)
            Divider()
            ScrollView {
                VStack(spacing: 12) {
                    if let issue = panel.problem { Text(issue).foregroundStyle(.red) }
                    if panel.route == .pins {
                        PinnedApps(model: panel, session: session)
                    } else {
                        Preferences(model: panel, session: session)
                    }
                }
                .frame(maxWidth: 568)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(LeafPalette.stroke))
                .padding(24).frame(maxWidth: .infinity)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            panel.granted = MacDesktop.permitted
        }
    }
    func back() {
        if panel.route == .pins { panel.navigate(.settings) } else { model.navigate(.library) }
    }
}

private struct SceneLibrary: View {
    @ObservedObject var model: CenterModel
    @ObservedObject var session: SceneSession
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var state: Catalog { session.catalog }
    private var visible: [Page] { model.pages(model.scope).filter { $0.matches(model.search) } }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 205).background(.thinMaterial)
            Divider()
            VStack(spacing: 0) {
                toolbar
                Divider()
                if state.pages.isEmpty { welcome } else if visible.isEmpty { emptySearch } else { grid }
                Divider()
                HStack(spacing: 8) {
                    if session.busy {
                        ProgressView().controlSize(.small)
                        Text(text("正在核对目标窗口…", "Checking windows…"))
                    } else {
                        Image(systemName: "lock")
                        Text(text("仅保存在这台 Mac", "Saved on this Mac"))
                    }
                    Spacer()
                    if !state.parked.isEmpty {
                        Button(text("显示全部窗口", "Show all windows")) { model.perform { try await session.showAll() } }
                            .buttonStyle(.plain)
                            .help(
                                text(
                                    "先记录离开时的布局，再展开一页收起的窗口。",
                                    "Save the departing layout, then reveal windows minimized by DeskLeaf."))
                    }
                }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 24).frame(height: 38)
            }
        }
        .disabled(session.busy)
        .onExitCommand {
            if !model.search.isEmpty { model.search = "" } else { model.dismiss() }
        }
        .onChange(of: state.groups) { _, groups in
            if case .group(let name) = model.scope, !groups.contains(name) { model.scope = .all }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 14) {
            Text(model.scope.label).font(.title2.weight(.semibold)).lineLimit(1)
            if !visible.isEmpty {
                Text("\(visible.count)").font(.body.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(text("场景、应用、网页或文件", "Scenes, apps, sites or files"), text: $model.search)
                    .textFieldStyle(.plain).focused($searching)
                if !model.search.isEmpty {
                    Button {
                        model.search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain).accessibilityLabel(text("清除搜索", "Clear search"))
                } else {
                    Keycap("⌘F")
                }
            }
            .leafField().frame(minWidth: 180, idealWidth: 244, maxWidth: 268)
            .background(Button("") { searching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true))
            Button {
                model.navigate(.edit(nil))
            } label: {
                Label(text("新建场景", "New scene"), systemImage: "plus")
            }.buttonStyle(TonedButton()).keyboardShortcut("n")
        }.padding(.horizontal, 24).frame(height: 71)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Wordmark().padding(.horizontal, 10).frame(height: 65)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    scopeRow(.all)
                    scopeRow(.recent)
                    scopeRow(.favorites)
                    let groups = state.groups
                    if groups.contains(where: { !$0.isEmpty }) {
                        Text(text("分组", "Groups")).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                            .padding(.leading, 11).padding(.top, 24).padding(.bottom, 6)
                        ForEach(groups, id: \.self) { value in scopeRow(.group(value)) }
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
            Divider()
            Button {
                model.activate(Catalog.desktopID)
            } label: {
                HStack {
                    Image(systemName: "macwindow")
                    Text(state.desktopPage.name)
                    Spacer(minLength: 0)
                    if state.onDesktop {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(LeafPalette.accent)
                    } else {
                        Keycap("\(state.digitsPrefix)0")
                    }
                }.padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
            }.buttonStyle(.plain).help(text("回到临时事务，不展开其他场景", "Return to your everyday windows"))
                .contextMenu {
                    if !state.onDesktop && state.desktop != nil {
                        Button(text("查看普通桌面内容…", "Edit desktop contents…")) {
                            model.navigate(.edit(Catalog.desktopID))
                        }
                    }
                }
            if !state.onDesktop && state.desktop != nil {
                Button(text("查看普通桌面内容", "Edit desktop contents")) { model.navigate(.edit(Catalog.desktopID)) }
                    .font(.caption).buttonStyle(.link).padding(.leading, 10)
            }
            Button {
                model.navigate(.settings)
            } label: {
                HStack {
                    Image(systemName: "gearshape")
                    Text(text("设置", "Settings"))
                    Spacer()
                    Keycap("⌘,")
                }.padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
            }.buttonStyle(.plain).keyboardShortcut(",")
        }.padding(.horizontal, 13).padding(.bottom, 16)
    }

    private func scopeRow(_ scope: LibraryScope) -> some View {
        let isCurrent = model.scope == scope
        return Button {
            model.scope = scope
            model.search = ""
        } label: {
            HStack(spacing: 9) {
                Image(systemName: scope.icon).frame(width: 17).foregroundStyle(
                    isCurrent ? Color.accentColor : .secondary)
                Text(scope.label).fontWeight(isCurrent ? .semibold : .regular).lineLimit(1)
                Spacer(minLength: 0)
                Text("\(model.pages(scope).count)").foregroundStyle(.secondary).font(.callout.monospacedDigit())
            }.padding(.horizontal, 11).frame(height: 35)
                .background(
                    isCurrent ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8)
                )
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            .dropDestination(for: String.self) { items, _ in
                guard let key = items.first, let id = UUID(uuidString: key), let page = try? state.page(id) else {
                    return false
                }
                switch scope {
                case .group(let value): model.run { try session.update { try $0.edit(id) { $0.group = value } } }
                case .favorites: if !page.isFavorite { model.run { try session.favorite(id) } }
                default: return false
                }
                return true
            }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 370), spacing: 17)], spacing: 17) {
                ForEach(visible) { page in
                    ManagedTile(page: page, model: model, session: session)
                        .draggable(page.id.uuidString)
                        .dropDestination(for: String.self) { items, _ in
                            guard let key = items.first, let id = UUID(uuidString: key), id != page.id,
                                model.scope != .recent
                            else { return false }
                            model.run { try session.move(id, before: page.id) }
                            return true
                        }
                }
            }.padding(22)
        }
        .id(model.scope)
        .scrollBounceBehavior(.basedOnSize)
        .animation(reduceMotion ? nil : .snappy(duration: 0.21, extraBounce: 0), value: state.pages.map(\.id))
    }

    private var welcome: some View {
        VStack(spacing: 16) {
            Image(systemName: "macwindow.on.rectangle").font(.system(size: 44, weight: .light)).foregroundStyle(
                Color.teal)
            Text(text("把眼前的桌面存成一页", "Save your first scene")).font(.title.weight(.semibold))
            Text(
                text(
                    "摆好窗口，勾选需要的文件和网页。下次回来，接着上次做。",
                    "Arrange your windows. Choose the files and pages you need. Return to the work you left.")
            )
            .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 404)
            Button(text("捕捉当前桌面", "Capture desktop")) { model.navigate(.edit(nil)) }.buttonStyle(TonedButton())
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var emptySearch: some View {
        if !model.search.isEmpty {
            ContentUnavailableView.search(text: model.search)
        } else {
            ContentUnavailableView(
                text("还没有收藏", "No favorites yet"), systemImage: "star",
                description: Text(text("在场景卡片上点星标，常用的场景就会出现在这里。", "Select a star on a scene to keep it here.")))
        }
    }
}

private struct ManagedTile: View {
    let page: Page
    @ObservedObject var model: CenterModel
    @ObservedObject var session: SceneSession
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var current: Bool { session.catalog.currentID == page.id }
    var body: some View {
        VStack(spacing: 0) {
            Button {
                model.activate(page.id)
            } label: {
                LayoutTile(
                    page: page, current: session.catalog.currentID, prefix: session.catalog.digitsPrefix,
                    managed: true)
            }.buttonStyle(.plain)
                .help(text("切换到「\(page.name)」", "Switch to \(page.name)"))
            Divider().padding(.top, 11).padding(.bottom, 4)
            HStack(spacing: 3) {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    Text(lastUse(at: context.date)).lineLimit(1).font(.caption)
                        .foregroundStyle(.secondary).help(page.lastVisit.formatted())
                }
                Spacer(minLength: 2)
                SmallAction(
                    page.isFavorite ? "star.fill" : "star",
                    page.isFavorite ? text("取消收藏", "Unfavorite") : text("收藏", "Favorite")
                ) {
                    model.run { try session.favorite(page.id) }
                }.foregroundStyle(page.isFavorite ? Color.orange : .secondary)
                SmallAction("slider.horizontal.3", text("查看与编辑内容", "View and edit contents")) {
                    model.navigate(.edit(page.id))
                }
                Menu {
                    actions
                } label: {
                    Image(systemName: "ellipsis").frame(width: 26, height: 28).contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(text("更多操作", "More actions"))
            }
        }
        .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 7)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 17))
        .overlay(
            RoundedRectangle(cornerRadius: 17).strokeBorder(
                hovered ? Color.accentColor.opacity(0.6) : LeafPalette.stroke)
        )
        .shadow(color: .black.opacity(hovered ? 0.09 : 0.035), radius: hovered ? 6 : 2, y: 2)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
        .contextMenu { actions }
    }

    private func lastUse(at date: Date) -> String {
        if current { return text("当前场景", "Current scene") }
        let minutes = max(0, Int(date.timeIntervalSince(page.lastVisit) / 60))
        let elapsed: String
        switch minutes {
        case 0: elapsed = text("刚刚", "just now")
        case 1..<60: elapsed = text("\(minutes) 分钟前", "\(minutes)m ago")
        case 60..<1440: elapsed = text("\(minutes / 60) 小时前", "\(minutes / 60)h ago")
        default: elapsed = text("\(minutes / 1440) 天前", "\(minutes / 1440)d ago")
        }
        return page.sleeping == nil ? text("待命 · \(elapsed)", "Standby · \(elapsed)") : elapsed
    }

    @ViewBuilder private var actions: some View {
        Button(text("查看与编辑…", "View and edit…")) { model.navigate(.edit(page.id)) }
        Button(text("复制为新场景", "Duplicate scene")) {
            model.run {
                let id = try session.duplicate(page.id)
                model.search = ""
                model.scope = .all
                model.navigate(.edit(id))
            }
        }
        Menu(text("移到分组", "Move to group")) {
            ForEach(session.catalog.groups.filter { !$0.isEmpty } + [""], id: \.self) { name in
                Button(LibraryScope.group(name).label) {
                    model.run { try session.update { try $0.edit(page.id) { $0.group = name } } }
                }.disabled(name == page.group)
            }
        }
        Divider()
        Button(text("恢复初始状态…", "Restore starting layout…")) { model.prompt = .restore(page) }
        if current {
            Button(text("设为初始状态…", "Set starting layout…")) { model.prompt = .update(page) }
        } else if page.sleeping == nil && !page.latest.windows.isEmpty {
            Button(text("让场景休眠…", "Put scene to sleep…")) { model.prompt = .sleep(page) }
        }
        Divider()
        Button(text("删除场景…", "Delete scene…"), role: .destructive) { model.prompt = .delete(page) }
    }
}
