import SwiftUI
import LeafCore
import LeafMac

struct PageEditor: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var session: SceneSession
    let page: Page?
    @State private var name: String
    @State private var group: String
    @State private var symbol: String
    @State private var digit: Int
    @State private var blank = false
    @FocusState private var typing: Bool

    init(model: PanelModel, session: SceneSession, page: Page?) {
        self.model = model
        self.session = session
        self.page = page
        _name = State(initialValue: page?.name ?? "")
        _symbol = State(
            initialValue: page?.symbol ?? LeafPalette.glyphs[session.catalog.pages.count % LeafPalette.glyphs.count]
        )
        _group = State(initialValue: page?.group ?? "")
        _digit = State(initialValue: page?.digit ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if page == nil {
                Picker(text("创建方式", "Start with"), selection: $blank) {
                    Text(text("当前桌面", "This desktop")).tag(false)
                    Text(text("空白场景", "Empty scene")).tag(true)
                }.pickerStyle(.segmented).labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(title: text("场景名称", "Name"))
                TextField(text("例如，数学学习", "For example, Research"), text: $name)
                    .leafField().focused($typing).onSubmit { submit() }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(title: text("图标", "Symbol"))
                let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 10)
                LazyVGrid(columns: columns, spacing: 5) {
                    ForEach(LeafPalette.glyphs, id: \.self) { icon in
                        Button {
                            symbol = icon
                        } label: {
                            Image(systemName: icon).font(.system(size: 14, weight: .medium))
                                .frame(maxWidth: .infinity).frame(height: 30)
                                .background(
                                    icon == symbol ? Color.primary.opacity(0.11) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8).strokeBorder(
                                        icon == symbol ? LeafPalette.stroke : .clear)
                                )
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(icon).help(icon)
                    }
                }
            }
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: text("分组", "Group"))
                    HStack(spacing: 0) {
                        TextField(text("选填，可直接新建", "Optional"), text: $group)
                        if session.catalog.groups.contains(where: { !$0.isEmpty }) {
                            Menu {
                                Button(text("未分组", "Ungrouped")) { group = "" }
                                ForEach(session.catalog.groups.filter { !$0.isEmpty }, id: \.self) { key in
                                    Button(key) { group = key }
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                            .accessibilityLabel(text("选择已有分组", "Select group"))
                        }
                    }.leafField()
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: text("快捷键", "Shortcut"))
                    Picker(text("快捷键", "Shortcut"), selection: $digit) {
                        Text(text("无", "None")).tag(0)
                        ForEach(1...9, id: \.self) { number in
                            Text("⌃⌥\(number)").tag(number)
                                .disabled(
                                    session.catalog.pages.contains { $0.id != page?.id && $0.digit == number })
                        }
                    }.labelsHidden().frame(height: 34)
                }.frame(width: 104)
            }
            if page == nil {
                Text(
                    blank
                        ? text(
                            "收起当前窗口，应用继续运行。离开新场景时自动记住布局。",
                            "Windows will be minimized. Apps keep running. This scene is saved when you leave.")
                        : text(
                            "保存当前可见的普通窗口、位置和可读取的网页。仅存储在本机。",
                            "Save visible standard windows, positions and available web addresses on this Mac.")
                )
                .font(.callout).foregroundStyle(.secondary).lineSpacing(2).fixedSize(
                    horizontal: false, vertical: true)
            }
            HStack(spacing: 16) {
                Spacer()
                Button(text("取消", "Cancel")) { model.back() }.buttonStyle(.plain)
                Button(page == nil ? text("创建场景", "Create scene") : text("保存", "Save")) {
                    submit()
                }.buttonStyle(TonedButton()).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(20).onAppear { typing = true }
    }

    private func submit() {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let number = digit == 0 ? nil : digit
        model.perform {
            if let page {
                try session.rename(page.id, name: name, symbol: symbol, group: group, digit: number)
            } else {
                try await session.create(name: name, symbol: symbol, group: group, digit: number, blank: blank)
            }
            model.navigate(.scenes)
            model.selection = session.catalog.active
            model.hint = text("已保存", "Saved")
        }
    }
}
