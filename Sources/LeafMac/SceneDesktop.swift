import AppKit
import ApplicationServices
import LeafCore

private let windowAXTimeout: Float = 0.35

@MainActor
struct SceneDisplay {
    let uuid: String
    let bounds: CGRect
    let visibleFrame: CGRect
    let space: WindowSpaces.ActiveSpace?

    static func current() -> [Self] {
        let spaces = WindowSpaces.activeDisplaySpaces()
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        // AX and CoreGraphics measure downwards from the primary display's top left.
        func axFrame(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        return screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                let displayUUID = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
            else { return nil }
            let uuid = CFUUIDCreateString(nil, displayUUID) as String
            let space =
                spaces[uuid] ?? spaces["Main"] ?? (NSScreen.screensHaveSeparateSpaces ? nil : spaces.values.first)
            return Self(
                uuid: uuid, bounds: axFrame(screen.frame), visibleFrame: axFrame(screen.visibleFrame), space: space)
        }
    }
}

struct DesktopWindow {
    var record: WindowRecord
    let visible: Bool
    let minimized: Bool
    let element: AXUIElement
    let app: NSRunningApplication
    let frame: CGRect
    let display: SceneDisplay

    func selectBrowserTab(index: Int, urls: [String], titles: [String]?) -> Bool {
        PermissionTrustSettling.settle(timeoutMs: 900, intervalMs: 80) {
            let strip = browserTabStrip(element)
            guard strip.complete, strip.elements.count == urls.count, strip.elements.indices.contains(index),
                titles == nil || titles == strip.titles
            else { return false }
            if strip.selected == index {
                return true
            }
            _ = AXUIElementPerformAction(strip.elements[index], kAXPressAction as CFString)
            return false
        }.settled
    }

}

func browserTabStrip(_ window: AXUIElement) -> (
    titles: [String], elements: [AXUIElement], selected: Int?, complete: Bool
) {
    defer { AXUIElementSetMessagingTimeout(window, windowAXTimeout) }
    let deadline = ProcessInfo.processInfo.systemUptime + 0.045
    var titles: [String] = []
    var tabs: [AXUIElement] = []
    var selected: Int?
    var remaining = 180
    var complete = true
    var toolbars: [AXUIElement] = []
    func canRead(_ element: AXUIElement) -> Bool {
        let time = deadline - ProcessInfo.processInfo.systemUptime
        guard time > 0 else {
            complete = false
            return false
        }
        AXUIElementSetMessagingTimeout(element, Float(time))
        return true
    }
    func visit(_ element: AXUIElement, depth: Int, inTabs: Bool, deferToolbars: Bool) {
        guard depth <= 16, remaining > 0 else {
            complete = false
            return
        }
        guard canRead(element) else { return }
        remaining -= 1
        let identity = attributes(element, [kAXRoleAttribute, kAXSubroleAttribute])
        guard let role = identity.first as? String else { return }
        if role == "AXTab" || (role == kAXRadioButtonRole && (inTabs || identity[1] as? String == "AXTabButton")) {
            guard canRead(element) else { return }
            let values = attributes(element, [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute])
            guard !values.isEmpty else { return }
            if values[2] as? Bool == true { selected = titles.count }
            tabs.append(element)
            titles.append(values[0] as? String ?? values[1] as? String ?? "")
            return
        }
        if role == kAXToolbarRole && deferToolbars && !inTabs {
            toolbars.append(element)
            return
        }
        // Never enter a web area: page content can have its own (unrelated) tabs and radio buttons.
        guard
            [
                kAXWindowRole, kAXGroupRole, kAXTabGroupRole, kAXToolbarRole, kAXScrollAreaRole, kAXSplitGroupRole,
                kAXListRole,
            ].contains(role), remaining > 0
        else { return }
        guard canRead(element) else { return }
        var children: CFArray?
        guard
            AXUIElementCopyAttributeValues(element, kAXChildrenAttribute as CFString, 0, remaining, &children)
                == .success,
            let elements = children as? [AXUIElement]
        else { return }
        for child in elements {
            visit(child, depth: depth + 1, inTabs: inTabs || role == kAXTabGroupRole, deferToolbars: deferToolbars)
        }
    }
    visit(window, depth: 0, inTabs: false, deferToolbars: true)
    if titles.isEmpty {
        for toolbar in toolbars { visit(toolbar, depth: 0, inTabs: false, deferToolbars: false) }
    }
    return (titles, tabs, selected, complete && remaining > 0)
}

private func attributes(_ element: AXUIElement, _ keys: [String]) -> [AnyObject] {
    var values: CFArray?
    guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &values) == .success,
        let result = values as? [AnyObject], result.count == keys.count
    else { return [] }
    return result
}

private func axFrame(position: AnyObject, extent: AnyObject) -> CGRect? {
    guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID() else { return nil }
    var point = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
        AXValueGetValue(extent as! AXValue, .cgSize, &size), size.width > 0, size.height > 0
    else { return nil }
    return CGRect(origin: point, size: size)
}

func currentFrame(_ element: AXUIElement) -> CGRect? {
    let values = attributes(element, [kAXPositionAttribute, kAXSizeAttribute])
    return values.isEmpty ? nil : axFrame(position: values[0], extent: values[1])
}

@MainActor
private func readWindow(
    _ element: AXUIElement, id: CGWindowID, app: NSRunningApplication, bundle: String,
    onScreen: Bool, displays: [SceneDisplay]
) -> DesktopWindow? {
    AXUIElementSetMessagingTimeout(element, windowAXTimeout)
    let values = attributes(
        element,
        [
            kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDocumentAttribute,
            kAXPositionAttribute, kAXSizeAttribute, kAXMinimizedAttribute, "AXFullScreen",
        ])
    guard !values.isEmpty, let frame = axFrame(position: values[4], extent: values[5]) else { return nil }
    func overlap(_ display: SceneDisplay) -> CGFloat {
        let rect = frame.intersection(display.bounds)
        return rect.isNull ? 0 : rect.width * rect.height
    }
    guard let display = displays.max(by: { overlap($0) < overlap($1) }) else { return nil }
    guard values[0] as? String == kAXWindowRole, values[1] as? String == kAXStandardWindowSubrole,
        values[7] as? Bool != true, let space = display.space, space.isUserSpace,
        WindowSpaces.spaceIDs(of: id).contains(space.id),
        let launched = app.launchDate
    else { return nil }
    let title = values[2] as? String ?? ""
    let raw = (values[3] as? URL)?.absoluteString ?? (values[3] as? String ?? "")
    let file =
        bundle == "md.obsidian" ? Destinations.obsidianLink(title: title) : Destinations.document(raw, app: bundle)
    let page = Destinations.browsers.contains(bundle) ? Destinations.web(raw) : nil
    let minimized = values[6] as? Bool == true
    let key = WindowID(pid: app.processIdentifier, launch: Int64(launched.timeIntervalSince1970 * 1000), number: id)
    let record = WindowRecord(
        app: bundle, name: app.localizedName ?? bundle, title: title, key: key,
        display: display.uuid, frame: SceneGeometry.relative(frame, to: display.visibleFrame),
        document: file, pages: page.map { [$0] } ?? [], incomplete: page != nil)
    return DesktopWindow(
        record: record, visible: onScreen && !app.isHidden && !minimized, minimized: minimized,
        element: element, app: app, frame: frame, display: display)
}

@MainActor
struct SceneDesktop {
    let displays: [SceneDisplay]
    var windows: [DesktopWindow]
    let unreadable: [String]

    init(
        targetBundles: Set<String> = [], includeVisible: Bool = true, onlyPID: Set<Int32>? = nil,
        excluding: Set<String> = []
    ) {
        let displays = SceneDisplay.current()
        self.displays = displays
        let rows =
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        var zOrder: [CGWindowID: Int] = [:]
        var ownerPids: [Int32] = []
        for row in rows {
            guard (row[kCGWindowLayer as String] as? Int ?? 0) == 0,
                (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                let id = row[kCGWindowNumber as String] as? CGWindowID,
                let pid = row[kCGWindowOwnerPID as String] as? Int32
            else { continue }
            zOrder[id] = zOrder.count
            ownerPids.append(pid)
        }
        let visibleOwners = Set(ownerPids)
        var inaccessible: [String] = []
        var collected: [DesktopWindow] = []
        var seen = Set<CGWindowID>()
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            guard app.activationPolicy == .regular, pid != ProcessInfo.processInfo.processIdentifier,
                let bundle = app.bundleIdentifier, !bundle.isEmpty, !excluding.contains(bundle),
                onlyPID?.contains(pid) != false
            else { continue }
            let target = targetBundles.contains(bundle) || onlyPID != nil
            guard target || (includeVisible && visibleOwners.contains(pid)) else { continue }
            let ax = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(ax, windowAXTimeout)
            let values = attributes(ax, [kAXWindowsAttribute])
            guard let elements = values.first as? [AXUIElement] else {
                if visibleOwners.contains(pid) || target { inaccessible.append(app.localizedName ?? bundle) }
                continue
            }
            for element in elements {
                guard let id = try? AccessibilityWindowIdentity.windowID(of: element), target || zOrder[id] != nil,
                    seen.insert(id).inserted,
                    let window = readWindow(
                        element, id: id, app: app, bundle: bundle, onScreen: zOrder[id] != nil, displays: displays)
                else { continue }
                collected.append(window)
            }
        }
        unreadable = inaccessible
        windows = collected.sorted {
            (zOrder[$0.record.key.number] ?? Int.max, $0.record.key.number)
                < (zOrder[$1.record.key.number] ?? Int.max, $1.record.key.number)
        }
    }
}
