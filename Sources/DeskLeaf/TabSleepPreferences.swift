import SwiftUI
import LeafCore
import LeafMac

struct TabSleepPreferences: View {
    @ObservedObject var panel: PanelModel
    @ObservedObject var session: SceneSession
    @State private var disclosure = false
    @State private var check = 0
    private var browsers: [(String, String)] {
        [("com.google.Chrome", "Chrome"), ("com.microsoft.edgemac", "Edge"), ("com.brave.Browser", "Brave")].filter
        {
            BrowserConnection.installed($0.0)
                || NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.0) != nil
        }
    }

    var body: some View {
        DisclosureGroup(isExpanded: $disclosure) {
            VStack(alignment: .leading, spacing: 12) {
                Text(
                    text(
                        "启用后，一页会为所选浏览器登记本机助手。扩展只在你确认休眠时核对并释放可用的后台标签。",
                        "This registers a local helper for the selected browser. The extension verifies and releases eligible background tabs only when you confirm sleep."
                    )
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if browsers.isEmpty { Text(text("没有找到支持的浏览器。", "No supported browser found.")) }
                ForEach(browsers, id: \.0) { app, name in
                    let registered = BrowserConnection.installed(app)
                    let connected = registered && !TabSleep.connections(app).isEmpty
                    HStack {
                        AppIcon(app: app, size: 24)
                        Text(name)
                        Spacer()
                        if registered {
                            Text(connected ? text("已连接", "Connected") : text("待加载扩展", "Waiting for extension"))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Button(registered ? text("停用", "Disable") : text("启用", "Enable")) {
                            panel.run {
                                try BrowserConnection.configure(app, enable: !registered)
                                try session.update {
                                    $0.tabBridge = TabSleep.locations.keys.contains {
                                        BrowserConnection.installed($0)
                                    }
                                }
                                check += 1
                                if !registered { BrowserConnection.reveal() }
                            }
                        }
                    }
                }
                if session.catalog.tabBridge == true {
                    Text(
                        text(
                            "在浏览器的「扩展程序」中开启开发者模式，选择「加载已解压的扩展程序」，选中 DeskLeaf Tab Sleep 文件夹。每个浏览器只在一个配置中加载。",
                            "In the browser’s Extensions page, enable Developer mode and choose Load unpacked. Select the DeskLeaf Tab Sleep folder in just one profile per browser."
                        )
                    )
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(text("显示扩展文件夹", "Reveal extension folder")) { BrowserConnection.reveal() }
                        Button(text("检查连接", "Check connection")) { check += 1 }
                    }
                }
            }.id(check).padding(.top, 12)
        } label: {
            HStack {
                Label(text("标签休眠", "Tab sleep"), systemImage: "moon.zzz")
                Spacer()
                Text(text("可选扩展", "Optional extension")).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
