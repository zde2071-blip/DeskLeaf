import AppKit

@main
@MainActor
enum DeskLeafApp {
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = DeskLeafDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
