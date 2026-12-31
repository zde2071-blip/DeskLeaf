import AppKit
import SwiftUI
import LeafCore

@MainActor
private enum AppIconStore {
    static let images = NSCache<NSString, NSImage>()
    static func image(_ app: String) -> NSImage? {
        if let icon = images.object(forKey: app as NSString) { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        images.countLimit = 128
        images.setObject(icon, forKey: app as NSString)
        return icon
    }
}

struct AppIcon: View {
    let app: String
    var size: CGFloat
    var body: some View {
        Group {
            if let icon = AppIconStore.image(app) {
                Image(nsImage: icon).resizable().interpolation(.high)
            } else {
                Image(systemName: "app.dashed").resizable().scaledToFit().padding(size * 0.13).foregroundStyle(
                    .secondary)
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

extension Page {
    var hue: Color {
        switch symbol {
        case "macwindow", "house": return .gray
        case "pencil.and.outline", "camera", "play.rectangle": return .pink
        case "book.closed", "graduationcap", "doc.text": return .orange
        case "curlybraces", "terminal", "chevron.left.forwardslash.chevron.right": return .indigo
        case "headphones", "moon", "gamecontroller": return .purple
        case "tray", "globe", "folder", "chart.bar": return .blue
        default: return .teal
        }
    }
    var summary: String {
        let count = latest.windows.count
        if count == 0 {
            return id == Catalog.desktopID ? text("日常事务", "Everyday tasks") : text("空白场景", "Empty scene")
        }
        let lead = text("\(count) 个窗口", count == 1 ? "1 window" : "\(count) windows")
        return tabCount == 0
            ? lead : lead + text(" · \(tabCount) 个标签", tabCount == 1 ? " · 1 tab" : " · \(tabCount) tabs")
    }
    func status(_ current: UUID?) -> String {
        if id == current { return text("使用中", "Active") }
        if let sleeping {
            return sleeping.offline
                ? text("已休眠", "Asleep")
                : text("\(sleeping.releasedTabs) 个标签休眠", "\(sleeping.releasedTabs) tabs asleep")
        }
        return text("待命", "Standby")
    }
}

private struct LeafWallpaper: View {
    let color: Color
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            LinearGradient(
                colors: [color.opacity(0.95), color.opacity(0.45), color.opacity(0.72)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .background(scheme == .dark ? Color.black : Color.white)
            Path { path in
                path.move(to: CGPoint(x: 0, y: size.height * 0.76))
                path.addCurve(
                    to: CGPoint(x: size.width, y: size.height * 0.15),
                    control1: CGPoint(x: size.width * 0.28, y: size.height * 0.97),
                    control2: CGPoint(x: size.width * 0.68, y: size.height * 0.09))
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: size.height))
                path.closeSubpath()
            }.fill(
                LinearGradient(
                    colors: [.white.opacity(0.27), color.opacity(0.1), .black.opacity(0.16)],
                    startPoint: .bottomLeading, endPoint: .topTrailing))
        }
    }
}

struct LayoutPreview: View {
    var windows: [WindowRecord]
    var color: Color
    var selection: Set<WindowID>?
    var highlight: WindowID?
    var detailed = false
    var hover: ((WindowID?) -> Void)?
    var toggle: ((WindowRecord) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var displays: [String] {
        windows.reduce(into: [String]()) { if !$0.contains($1.display) { $0.append($1.display) } }
    }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: detailed ? 15 : 10, style: .continuous)
        ZStack {
            LeafWallpaper(color: color)
            if windows.isEmpty {
                Image(systemName: "macwindow.badge.plus").font(.system(size: detailed ? 44 : 30, weight: .light))
                    .foregroundStyle(.white.opacity(0.9)).accessibilityLabel(text("空白桌面", "Empty desktop"))
            } else {
                HStack(spacing: 7) {
                    ForEach(displays, id: \.self) { display in
                        GeometryReader { proxy in
                            ZStack(alignment: .topLeading) {
                                ForEach(Array(windows.indices.reversed()), id: \.self) { index in
                                    let window = windows[index]
                                    if window.display == display {
                                        pane(window, number: index + 1, in: proxy.size)
                                    }
                                }
                            }.frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                        }
                        .background(
                            displays.count > 1 ? Color.black.opacity(0.12) : .clear,
                            in: RoundedRectangle(cornerRadius: 5))
                    }
                }.padding(detailed ? 14 : 10)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(LeafPalette.stroke, lineWidth: 0.5).allowsHitTesting(false))
        .animation(reduceMotion ? nil : .snappy(duration: 0.16, extraBounce: 0), value: highlight)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: selection)
        .accessibilityElement(children: detailed ? .contain : .ignore)
    }

    private func pane(_ window: WindowRecord, number: Int, in area: CGSize) -> some View {
        let frame = window.frame
        let inset: CGFloat = detailed ? 2.5 : 1.7
        let w = min(area.width, max(18, frame[2] * area.width))
        let h = min(area.height, max(15, frame[3] * area.height))
        let x = max(0, min(area.width - w, frame[0] * area.width))
        let y = max(0, min(area.height - h, frame[1] * area.height))
        let width = max(1, w - inset * 2)
        let height = max(1, h - inset * 2)
        let focused = highlight == window.key
        let included = selection?.contains(window.key) != false
        let radius: CGFloat = detailed ? 7 : 5
        let shell = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let iconSize = min(detailed ? 44.0 : 29.0, min(width, height) * 0.56)
        let background = scheme == .light ? Color.white : Color(nsColor: .underPageBackgroundColor)
        return ZStack(alignment: .topLeading) {
            shell.fill(background.opacity(focused ? 1 : 0.93))
            if width > 44 && height > 28 {
                HStack(spacing: detailed ? 2.4 : 1.6) {
                    ForEach(0..<3) { _ in
                        Circle().fill(Color.secondary.opacity(0.4)).frame(width: detailed ? 4 : 2.4)
                    }
                }.padding(.leading, detailed ? 6 : 4).frame(
                    maxWidth: .infinity, minHeight: detailed ? 14 : 8, alignment: .leading
                )
                .background(LeafPalette.subtle)
            }
            AppIcon(app: window.app, size: iconSize).position(x: width / 2, y: height * 0.54)
            if detailed && width > 42 && height > 32 {
                Text("\(number)").font(.caption.bold().monospacedDigit())
                    .foregroundStyle(focused ? Color.white : Color.primary)
                    .frame(width: 19, height: 19)
                    .background(focused ? Color.accentColor : Color(nsColor: .controlBackgroundColor), in: Circle())
                    .padding(4).frame(width: width, height: height, alignment: .bottomTrailing)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shell)
        .overlay(
            shell.strokeBorder(focused ? Color.accentColor : LeafPalette.stroke, lineWidth: focused ? 2.5 : 0.75)
        )
        .shadow(color: .black.opacity(focused ? 0.23 : 0.14), radius: focused ? 7 : 3, y: 2)
        .opacity(focused || included ? 1 : 0.29)
        .contentShape(shell)
        .onHover { over in
            if over || highlight == window.key { hover?(over ? window.key : nil) }
        }
        .onTapGesture { toggle?(window) }
        .allowsHitTesting(detailed && toggle != nil)
        .accessibilityLabel("\(number) \(window.name) \(window.displayTitle)")
        .accessibilityValue(included ? text("已选", "Included") : text("未选", "Excluded"))
        .accessibilityAction { toggle?(window) }
        .position(x: x + w / 2, y: y + h / 2)
        .zIndex(focused ? 1 : 0)
    }
}

struct LayoutTile: View {
    let page: Page
    let current: UUID?
    let prefix: String
    var selected = false
    var managed = false
    @State private var hovering = false
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            LayoutPreview(windows: page.latest.windows, color: page.hue)
                .frame(height: managed ? 133 : 106)
                .allowsHitTesting(false)
                .overlay(alignment: .topTrailing) {
                    if current == page.id {
                        Label(text("使用中", "Active"), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.white)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.black.opacity(0.74), in: Capsule()).padding(7)
                    } else if page.sleeping != nil {
                        Label(page.status(current), systemImage: "moon.zzz.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.white)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.black.opacity(0.71), in: Capsule()).padding(7)
                    }
                }
            HStack(spacing: 7) {
                Image(systemName: page.symbol).foregroundStyle(page.hue).font(.body.weight(.semibold))
                Text(page.name).font(.headline).lineLimit(1)
                Spacer(minLength: 2)
                if let digit = page.digit { Keycap("\(prefix)\(digit)") }
            }.padding(.horizontal, 3)
            HStack(spacing: 4) {
                Text(page.summary).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                AppStrip(windows: page.latest.windows)
            }.padding(.horizontal, 3)
        }
        .padding(managed ? 0 : 8)
        .background(
            !managed && (selected || hovering) ? LeafPalette.subtle : .clear, in: RoundedRectangle(cornerRadius: 16)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16).strokeBorder(
                selected ? Color.accentColor : Color.clear, lineWidth: 2.5)
        )
        .contentShape(Rectangle()).onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(page.name), \(page.status(current)), \(page.summary)")
    }
}
