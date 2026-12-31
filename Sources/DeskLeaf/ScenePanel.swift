import AppKit
import SwiftUI
import LeafCore
import LeafMac

private final class SwitchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct ContentHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

@MainActor
final class ScenePanel: NSObject, NSWindowDelegate {
    private var panel: SwitchPanel?
    private var monitor: Any?
    private var origin = CGPoint.zero
    private var display = CGRect.zero
    private var current: PanelModel?

    var visible: Bool { panel?.isVisible == true }
    var wide: Bool { current?.wide == true }

    func dismiss(ifCurrent model: PanelModel? = nil) {
        if let model, current !== model { return }
        panel?.delegate = nil
        panel?.orderOut(nil)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel = nil
        current = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        if let sender = notification.object as? NSPanel, sender === panel { dismiss() }
    }

    func present(_ model: PanelModel, anchor: NSStatusBarButton?) {
        guard !MacDesktop.background else { return }
        dismiss()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let screen else { return }
        display = screen.visibleFrame
        if let anchor, let bar = anchor.window, !model.wide {
            display = bar.screen?.visibleFrame ?? display
            let frame = bar.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            origin = CGPoint(x: frame.midX, y: min(frame.minY, display.maxY) - 6)
        } else {
            origin = CGPoint(x: display.midX, y: display.midY)
        }
        model.availableWidth = display.width - 24
        model.availableHeight = display.height - 20
        let popup = SwitchPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        popup.level = .popUpMenu
        popup.isFloatingPanel = true
        popup.hidesOnDeactivate = false
        popup.isReleasedWhenClosed = false
        popup.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        popup.hasShadow = true
        popup.isOpaque = false
        popup.backgroundColor = .clear
        popup.delegate = self
        let view = LeafPanel(model: model, session: model.session)
            .fixedSize()
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LeafPalette.stroke))
            .background(
                GeometryReader { proxy in Color.clear.preference(key: ContentHeight.self, value: proxy.size.height)
                }
            )
            .onPreferenceChange(ContentHeight.self) { [weak self, weak model] height in
                DispatchQueue.main.async {
                    if let model, self?.current === model { self?.resize(to: height) }
                }
            }
        let host = NSHostingView(rootView: view)
        current = model
        panel = popup
        popup.contentView = host
        resize(to: host.fittingSize.height)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak model] event in
            guard let model, let self, self.current === model, self.panel?.isKeyWindow == true,
                event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
            else { return event }
            if let editor = self.panel?.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
            if event.keyCode == 53 { model.back(); return nil }
            guard model.route == .scenes, !model.session.busy, !model.firstUse else { return event }
            switch event.keyCode {
            case 123 where model.wide && model.query.isEmpty: model.select(-1)
            case 124 where model.wide && model.query.isEmpty: model.select(1)
            case 125: model.selectVertically(1)
            case 126: model.selectVertically(-1)
            case 36, 76:
                guard !event.isARepeat, let id = model.selection,
                    model.results.contains(where: { $0.id == id })
                else { return event }
                model.activate(id)
            default: return event
            }
            return nil
        }
        popup.makeKeyAndOrderFront(nil)
    }

    private func resize(to height: CGFloat) {
        guard let current, let panel, height.isFinite, height > 0 else { return }
        let width = current.panelWidth
        let x = min(display.maxX - width - 6, max(display.minX + 6, origin.x - width / 2))
        let y = min(display.maxY - height - 4, max(display.minY + 4, origin.y - height * (current.wide ? 0.5 : 1)))
        let frame = CGRect(x: x.rounded(), y: y.rounded(), width: width, height: ceil(height))
        if frame != panel.frame { panel.setFrame(frame, display: true) }
    }
}
