import SwiftUI
import LeafCore

struct WindowChoiceRow: View {
    let window: WindowRecord
    let index: Int
    let choice: CaptureSelection
    let viewOnly: Bool
    let query: String
    let expanded: Bool
    let highlighted: Bool
    let onHover: (Bool) -> Void
    let expand: () -> Void
    let toggle: (Bool) -> Void
    let choose: (Int, Bool) -> Void

    private var checked: Bool { choice.included.contains(window.key) }
    private var part: Bool { choice.isSplit(window) }
    private var selected: Set<Int> { choice.chosen(window) }
    private var opened: Bool { expanded || !query.isEmpty }
    private var detail: String {
        if let value = window.document, let url = URL(string: value), url.isFileURL { return url.path }
        return window.displayTitle
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if !viewOnly {
                    SelectionCheckbox(
                        name: "\(window.name) \(detail)", selected: checked, partial: part, update: toggle)
                }
                HStack(spacing: 10) {
                    AppIcon(app: window.app, size: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(window.name).font(.body.weight(.semibold)).lineLimit(1)
                            if !window.pages.isEmpty {
                                Text(
                                    text(
                                        "\(selected.count)/\(window.pages.count) 个标签",
                                        "\(selected.count)/\(window.pages.count) tabs")
                                )
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            .help(detail)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(index + 1)").font(.caption.bold().monospacedDigit())
                        .frame(width: 20, height: 20).background(LeafPalette.subtle, in: Circle())
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if !window.pages.isEmpty { expand() } else if !viewOnly { toggle(!checked) }
                }
                if !window.pages.isEmpty {
                    SmallAction(
                        opened ? "chevron.up" : "chevron.down", text("展开或收起网页", "Expand or collapse tabs"),
                        action: expand)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 12)
            if !window.canOpen && !viewOnly {
                Label(warning, systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(3)
                    .padding(.leading, 39).padding(.trailing, 10).padding(.bottom, 8)
            }
            if opened && !window.pages.isEmpty {
                let rows = window.pages.indices.filter { i in
                    query.isEmpty || window.name.localizedCaseInsensitiveContains(query)
                        || window.tabTitle(i).localizedCaseInsensitiveContains(query)
                        || window.pages[i].localizedCaseInsensitiveContains(query)
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows, id: \.self) { i in
                        tab(i)
                    }
                }.padding(.leading, 32).padding(.trailing, 12).padding(.bottom, 9)
            }
        }
        .background(highlighted ? Color.accentColor.opacity(0.075) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .onHover(perform: onHover)
    }
    private var warning: String {
        if window.separate == true {
            return text(
                "这扇窗口无法单独复制。请取消勾选，进入后再手动打开。",
                "This window can’t be duplicated. Deselect it and open a new one after switching.")
        }
        if !window.isBrowser {
            return text("需要保留原窗口，关闭后可能无法自动重开。", "Keep this window open. It may not reopen automatically.")
        }
        if let n = window.missingTabCount, n > 0 {
            return text(
                "另有 \(n) 个标签无法重开。整窗保留，或只勾选可读取的网页。",
                "\(n) tabs cannot reopen. Keep the original window or select readable tabs.")
        }
        return text(
            "未读取到完整标签，只能复用原窗口。可检查自动化权限。", "Tabs unavailable. Keep the window open or check Automation access.")
    }
    private func tab(_ i: Int) -> some View {
        let address = window.pages[i]
        let name = window.tabTitle(i)
        let order = (window.tabOrder?[i] ?? i) + 1
        return HStack(spacing: 9) {
            if !viewOnly {
                SelectionCheckbox(name: "\(order) \(name)", selected: selected.contains(i)) { choose(i, $0) }
            }
            HStack(spacing: 9) {
                Text("\(order)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 16)
                Text(name).lineLimit(1).truncationMode(.middle).foregroundStyle(
                    selected.contains(i) ? .primary : .secondary)
                if window.selected == i && window.incomplete == false {
                    Image(systemName: "circle.inset.filled").font(.caption2).foregroundStyle(Color.accentColor)
                        .help(text("当前标签", "Active tab"))
                }
                Spacer(minLength: 2)
                Text(URL(string: address)?.host ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .frame(maxWidth: 158, alignment: .trailing)
            }.frame(height: 32)
                .contentShape(Rectangle())
                .onTapGesture { if !viewOnly { choose(i, !selected.contains(i)) } }
        }.padding(.horizontal, 8).frame(height: 32)
            .contentShape(Rectangle())
            .background(i.isMultiple(of: 2) ? LeafPalette.subtle : .clear, in: RoundedRectangle(cornerRadius: 6))
            .help("\(name)\n\(address)")
    }
}

private struct SelectionCheckbox: NSViewRepresentable {
    var name: String
    var selected: Bool
    var partial = false
    var update: (Bool) -> Void
    @Environment(\.isEnabled) private var enabled
    init(name: String, selected: Bool, partial: Bool = false, update: @escaping (Bool) -> Void) {
        self.name = name
        self.selected = selected
        self.partial = partial
        self.update = update
    }
    final class Coordinator: NSObject {
        var toggle: () -> Void = {}
        @objc func press(_ sender: NSButton) { toggle() }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            checkboxWithTitle: "", target: context.coordinator, action: #selector(Coordinator.press(_:)))
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }
    func updateNSView(_ button: NSButton, context: Context) {
        button.isEnabled = enabled
        button.allowsMixedState = partial
        button.state = partial ? .mixed : (selected ? .on : .off)
        button.setAccessibilityLabel(name)
        button.toolTip = partial ? text("选中整个窗口", "Select the entire window") : name
        context.coordinator.toggle = { update(partial || !selected) }
    }
}
