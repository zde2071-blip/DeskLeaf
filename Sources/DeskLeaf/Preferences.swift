import SwiftUI
import LeafCore
import LeafMac

struct Preferences: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var session: SceneSession

    private func binding<Value>(_ key: WritableKeyPath<Catalog, Value>) -> Binding<Value> {
        Binding(
            get: { session.catalog[keyPath: key] },
            set: { value in
                model.run { try session.update { $0[keyPath: key] = value } }
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(text("切换场景", "Scene switcher"), systemImage: "keyboard")
                Spacer()
                Picker(text("快捷键", "Shortcut"), selection: binding(\.shortcut)) {
                    ForEach(Hotkeys.labels.indices, id: \.self) { index in Text(Hotkeys.labels[index]).tag(index) }
                }.labelsHidden().frame(width: 124)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(text("数字直达", "Direct shortcuts"), systemImage: "number")
                    Spacer()
                    Picker(
                        text("修饰键", "Modifiers"),
                        selection: Binding(
                            get: { session.catalog.commandDigits == true },
                            set: { value in model.run { try session.update { $0.commandDigits = value } } }
                        )
                    ) {
                        Text("⌃⌥ 0–9").tag(false)
                        Text("⌘ 0–9").tag(true)
                    }.labelsHidden().frame(width: 124)
                }
                Text(
                    text(
                        "0 回普通桌面。使用 ⌘ 数字会占用浏览器的同名快捷键。",
                        "0 returns to Desktop. Command and a number can override browser shortcuts.")
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button {
                model.navigate(.pins)
            } label: {
                HStack {
                    Label(text("始终显示", "Always visible"), systemImage: "pin")
                    Spacer()
                    Text(text("\(session.catalog.pins.count) 个应用", "\(session.catalog.pins.count) apps"))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Divider()
            Toggle(isOn: binding(\.captureTabs)) {
                Label(text("记住浏览器标签", "Remember browser tabs"), systemImage: "rectangle.on.rectangle").frame(
                    maxWidth: .infinity, alignment: .leading)
            }.toggleStyle(.switch).tint(LeafPalette.accent)
            Text(
                text(
                    "通过系统自动化读取 Safari、Chrome、Edge 和 Brave 的网页地址。关闭后只记窗口，之前保存的状态不变。",
                    "Use Automation to read web addresses in Safari, Chrome, Edge and Brave. Turning this off affects new captures only."
                )
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if session.catalog.captureTabs {
                Toggle(isOn: binding(\.sessionFallback)) {
                    Label(text("尝试从本机会话补全标签", "Read local session files as fallback"), systemImage: "doc.text")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.toggleStyle(.switch).tint(LeafPalette.accent)
                Text(
                    text(
                        "只在缺少标签时读取 Chromium 浏览器的本地会话文件，并核对窗口内的标签。默认关闭。",
                        "When tab data is missing, compare local Chromium session files with the live tab strip. Off by default."
                    )
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if session.catalog.captureTabs { TabSleepPreferences(panel: model, session: session) }
            Divider()
            HStack {
                Label(text("辅助功能", "Accessibility"), systemImage: "accessibility")
                Spacer()
                if model.granted {
                    Text(text("已允许", "Allowed")).foregroundStyle(.secondary)
                } else {
                    Button(text("去授权", "Allow")) { MacDesktop.openPermissions() }
                }
            }
            HStack {
                Button(text("查看本机数据", "Local data")) {
                    if !MacDesktop.background { NSWorkspace.shared.open(LibraryFile.defaultFolder) }
                }.buttonStyle(.plain)
                Spacer()
                let version =
                    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
                Text("DeskLeaf \(version)").foregroundStyle(.secondary)
            }.font(.callout)
        }.padding(20)
    }
}

struct PinnedApps: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var session: SceneSession
    @State private var apps: [Pin] = []
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                text(
                    "这些应用保持原样，不随场景移动。如果应用已被收起，请先在程序坞恢复它。",
                    "Pinned apps stay in place. Restore a minimized app from the Dock first.")
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField(text("搜索已打开的应用", "Search running apps"), text: $query).leafField()
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(
                        apps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }, id: \.app
                    ) { pin in
                        Toggle(
                            isOn: Binding(
                                get: { session.catalog.pinned.contains(pin.app) },
                                set: { isOn in
                                    model.run {
                                        try session.update { state in
                                            state.pins.removeAll { $0.app == pin.app }
                                            if isOn { state.pins.append(pin) }
                                        }
                                    }
                                })
                        ) {
                            HStack(spacing: 8) {
                                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: pin.app) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(
                                        width: 22, height: 22)
                                }
                                Text(pin.name).lineLimit(1)
                                Spacer()
                            }
                        }.toggleStyle(.switch).tint(LeafPalette.accent).frame(height: 31)
                    }
                }.padding(.horizontal, 3)
            }.frame(height: 272)
        }.padding(18).onAppear {
            let existing = session.catalog.pinned
            apps = session.catalog.pins + MacDesktop.runningApps().filter { !existing.contains($0.app) }
        }
    }
}
