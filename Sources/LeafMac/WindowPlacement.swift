import AppKit
import ApplicationServices
import LeafCore

private func setApplicationHidden(_ app: NSRunningApplication, _ hidden: Bool) -> Bool {
    let element = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(element, 0.35)
    let key = kAXHiddenAttribute as CFString
    func matches() -> Bool {
        var value: CFTypeRef?
        let state =
            AXUIElementCopyAttributeValue(element, key, &value) == .success ? value as? Bool : nil
        return (state ?? app.isHidden) == hidden
    }
    if matches() { return true }
    guard AXUIElementSetAttributeValue(element, key, hidden ? kCFBooleanTrue : kCFBooleanFalse) == .success else {
        return false
    }
    return PermissionTrustSettling.settle(timeoutMs: 500, intervalMs: 40, probe: matches).settled
}

func setWindowMinimized(_ window: DesktopWindow, _ minimized: Bool) -> Bool {
    let key = kAXMinimizedAttribute as CFString
    guard
        AXUIElementSetAttributeValue(window.element, key, minimized ? kCFBooleanTrue : kCFBooleanFalse) == .success
    else { return false }
    return PermissionTrustSettling.settle(timeoutMs: 500, intervalMs: 40) {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(window.element, key, &value) == .success && value as? Bool == minimized
    }.settled
}

func restoreVisibility(_ window: DesktopWindow) -> Bool {
    setApplicationHidden(window.app, false) && (!window.minimized || setWindowMinimized(window, false))
}

func raiseWindow(_ window: DesktopWindow) -> Bool {
    AXUIElementPerformAction(window.element, kAXRaiseAction as CFString) == .success
}

private func frameMatches(_ actual: CGRect, _ expected: CGRect, tolerance: CGFloat = 4) -> Bool {
    abs(actual.minX - expected.minX) <= tolerance && abs(actual.minY - expected.minY) <= tolerance
        && abs(actual.width - expected.width) <= tolerance && abs(actual.height - expected.height) <= tolerance
}

func setFrame(_ window: DesktopWindow, in rect: CGRect) -> Bool {
    var point = rect.origin
    var size = rect.size
    guard let position = AXValueCreate(.cgPoint, &point), let extent = AXValueCreate(.cgSize, &size) else {
        return false
    }
    for attempt in 0..<2 {
        let current = currentFrame(window.element) ?? window.frame
        if frameMatches(current, rect, tolerance: 2) { return true }
        // Size -> position -> size avoids macOS cross-display/min-size clamping on first restore.
        _ = AXUIElementSetAttributeValue(window.element, kAXSizeAttribute as CFString, extent)
        let moved =
            AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, position) == .success
        let sized = AXUIElementSetAttributeValue(window.element, kAXSizeAttribute as CFString, extent) == .success
        if moved && sized {
            let settled = PermissionTrustSettling.settle(timeoutMs: attempt == 0 ? 320 : 450, intervalMs: 40) {
                guard let actual = currentFrame(window.element) else { return false }
                return frameMatches(actual, rect)
            }.settled
            if settled { return true }
        }
        if attempt == 0 { usleep(100_000) }
    }
    if let actual = currentFrame(window.element) {
        return abs(actual.minX - rect.minX) <= 12 && abs(actual.minY - rect.minY) <= 12
    }
    return false
}
