import SwiftUI
import LeafCore

enum LeafPalette {
    static let surface = Color(nsColor: .windowBackgroundColor)
    static let subtle = Color.primary.opacity(0.055)
    static let stroke = Color.primary.opacity(0.10)
    static let accent = Color(nsColor: .systemGreen)
    static let glyphs = [
        "leaf", "book.closed", "graduationcap", "chevron.left.forwardslash.chevron.right",
        "terminal", "curlybraces", "globe", "folder", "doc.text", "chart.bar",
        "pencil.and.outline", "camera", "play.rectangle", "headphones", "gamecontroller",
        "cup.and.saucer", "tray", "house", "briefcase", "moon",
    ]
}

struct Wordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 17, weight: .medium)).foregroundStyle(LeafPalette.accent)
            Text("DeskLeaf").font(.system(size: 16, weight: .semibold, design: .rounded))
        }
    }
}

struct LeafIcon: View {
    let symbol: String
    var size: CGFloat = 34
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.46, weight: .medium))
            .frame(width: size, height: size)
            .background(LeafPalette.subtle, in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
    }
}

struct Keycap: View {
    var chord: String
    init(_ chord: String) { self.chord = chord }
    var body: some View {
        Text(chord).font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary).padding(.horizontal, 5).frame(minHeight: 19)
            .background(LeafPalette.subtle, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(LeafPalette.stroke, lineWidth: 0.5))
    }
}

struct SmallAction: View {
    var icon: String
    var name: String
    var action: () -> Void
    @State private var over = false

    init(_ icon: String, _ name: String, action: @escaping () -> Void) {
        self.icon = icon
        self.name = name
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium))
                .frame(width: 28, height: 28).contentShape(Rectangle())
                .background(over ? LeafPalette.subtle : .clear, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).onHover { over = $0 }.accessibilityLabel(name).help(name)
    }
}

struct TonedButton: ButtonStyle {
    var destructive = false
    @Environment(\.colorScheme) var scheme
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium))
            .foregroundStyle(destructive || scheme == .light ? .white : .black)
            .padding(.horizontal, 14).frame(minHeight: 32)
            .background(destructive ? Color.red : Color.primary, in: RoundedRectangle(cornerRadius: 9))
            .opacity(enabled ? (configuration.isPressed ? 0.74 : 1) : 0.4)
    }
}

struct AppStrip: View {
    let windows: [WindowRecord]

    var body: some View {
        let ids = windows.reduce(into: [String]()) { list, w in
            if !list.contains(w.app) { list.append(w.app) }
        }
        HStack(spacing: -3) {
            ForEach(Array(ids.prefix(4)), id: \.self) { id in
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable().frame(width: 21, height: 21)
                } else {
                    Image(systemName: "app").frame(width: 21, height: 21).foregroundStyle(.secondary)
                }
            }
            if ids.count > 4 {
                Text("+\(ids.count - 4)").font(.caption).foregroundStyle(.secondary).padding(.leading, 6)
            }
        }
        .help(windows.map(\.name).joined(separator: ", "))
    }
}

struct SectionTitle: View {
    var title: String
    var body: some View {
        Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func leafField() -> some View {
        self.textFieldStyle(.plain).padding(.horizontal, 10).frame(height: 34)
            .background(LeafPalette.subtle, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(LeafPalette.stroke, lineWidth: 0.6))
    }
}
