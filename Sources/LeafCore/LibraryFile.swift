import Darwin
import Foundation

package final class LibraryFile {
    package static var defaultFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DeskLeaf", isDirectory: true)
    }
    package let folder: URL
    package var url: URL { folder.appendingPathComponent("library.json") }
    private var revision: Data?
    private var loaded = false

    package init(folder: URL = defaultFolder) {
        self.folder = folder
    }

    package static func secureDirectory(_ folder: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let attributes = try manager.attributesOfItem(atPath: folder.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
            (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid()
        else { throw LeafFailure(text("本机目录不可用。", "Storage directory unavailable.")) }
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    }

    private func bytes() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
            let size = attributes[.size] as? NSNumber, size.intValue <= 32 * 1024 * 1024
        else {
            throw LeafFailure(text("无法读取场景库，原文件已保留。", "Cannot read this library. The original file is untouched."))
        }
        return try Data(contentsOf: url)
    }

    package func load() throws -> Catalog {
        try Self.secureDirectory(folder)
        let raw = try bytes()
        var state = try raw.map { try JSONDecoder().decode(Catalog.self, from: $0) } ?? Catalog()
        try state.validate()
        state.upgrade()
        revision = raw
        loaded = true
        return state
    }

    package func save(_ state: Catalog) throws {
        try state.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(state)
        guard data.count <= 32 * 1024 * 1024 else {
            throw LeafFailure(text("场景库超过 32 MB，请先删除不用的场景。", "Library exceeds 32 MB. Remove unused scenes first."))
        }
        let lock = Darwin.open(
            folder.appendingPathComponent(".write-lock").path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw LeafFailure(text("场景库不可写入。", "Cannot write to the library.")) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0, loaded, try bytes() == revision else {
            throw LeafFailure(text("场景库已更改，请重新打开一页。", "The library changed. Reopen DeskLeaf."))
        }
        guard data != revision else { return }
        if let previous = revision {
            let legacy = folder.appendingPathComponent("library.v1.json")
            if !FileManager.default.fileExists(atPath: legacy.path),
                try JSONDecoder().decode(Catalog.self, from: previous).version == 1
            {
                try Self.privateWrite(previous, to: legacy)
            }
            try Self.privateWrite(previous, to: folder.appendingPathComponent("library.previous.json"))
        }
        try Self.privateWrite(data, to: url)
        revision = data
    }

    package static func privateWrite(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
