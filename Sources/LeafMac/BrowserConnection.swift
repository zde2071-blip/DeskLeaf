import AppKit
import LeafCore

@MainActor
package enum BrowserConnection {
    private struct Manifest: Codable {
        var name = TabSleep.host
        var description = "DeskLeaf tab sleep"
        var path: String
        var type = "stdio"
        var allowed_origins = [TabSleep.origin]
    }

    private static var extensionFolder: URL {
        LibraryFile.defaultFolder.appendingPathComponent("DeskLeaf Tab Sleep", isDirectory: true)
    }

    private static func registration(for app: String) -> URL? {
        guard let path = TabSleep.locations[app] else { return nil }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(path, isDirectory: true)
            .appendingPathComponent("NativeMessagingHosts", isDirectory: true)
            .appendingPathComponent(TabSleep.host + ".json")
    }

    private static func registered(_ url: URL) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
            attrs[.type] as? FileAttributeType == .typeRegular, (attrs[.size] as? Int ?? 8192) < 8192,
            let data = try? Data(contentsOf: url),
            let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
        else { return false }
        return manifest.name == TabSleep.host && manifest.allowed_origins == [TabSleep.origin]
            && manifest.path.hasSuffix("/Contents/Helpers/deskleafctl") && manifest.type == "stdio"
    }

    package static func installed(_ app: String) -> Bool {
        guard !MacDesktop.background, let url = registration(for: app) else { return false }
        return registered(url)
    }

    package static func reveal() {
        guard !MacDesktop.background else { return }
        NSWorkspace.shared.activateFileViewerSelecting([extensionFolder])
    }

    package static func configure(_ app: String, enable: Bool) throws {
        guard !MacDesktop.background, let url = registration(for: app) else { throw LeafFailure("Unavailable.") }
        let manager = FileManager.default
        if manager.fileExists(atPath: url.path), !registered(url) {
            throw LeafFailure(text("已有其他配置，未覆盖。", "A different registration was found. Nothing was replaced."))
        }
        if !enable {
            if registered(url) { try manager.removeItem(at: url) }
            return
        }
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/deskleafctl")
        guard let source = Bundle.main.resourceURL?.appendingPathComponent("Browser"),
            manager.isExecutableFile(atPath: helper.path)
        else { throw LeafFailure(text("请使用打包后的一页。", "Run the packaged DeskLeaf app.")) }
        try LibraryFile.secureDirectory(extensionFolder)
        for name in ["manifest.json", "worker.js", "tab-sleep.js"] {
            let data = try Data(contentsOf: source.appendingPathComponent(name))
            try LibraryFile.privateWrite(data, to: extensionFolder.appendingPathComponent(name))
        }
        let directory = url.deletingLastPathComponent()
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try LibraryFile.privateWrite(JSONEncoder().encode(Manifest(path: helper.path)), to: url)
    }
}
