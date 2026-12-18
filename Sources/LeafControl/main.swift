import Foundation
import Darwin
import LeafCore

let usage = """
    Usage: deskleafctl list | current | status | picker | switch <name-or-uuid> [--from-orca]
    Run DeskLeaf.app before using status, picker or switch.
    """

func output<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try encoder.encode(value), as: UTF8.self))
}

struct Summary: Codable {
    let id: UUID
    let name: String
    let group: String
    let current: Bool
}

func run(_ arguments: [String]) throws {
    guard let action = arguments.first, !["-h", "--help", "help"].contains(action) else {
        print(usage)
        return
    }
    let root: URL
    if let folder = ProcessInfo.processInfo.environment["DESKLEAF_TEST_HOME"], folder.hasPrefix("/") {
        root = URL(fileURLWithPath: folder, isDirectory: true)
    } else {
        root = LibraryFile.defaultFolder
    }
    let library = LibraryFile(folder: root)
    let state = try library.load()
    if ["list", "current"].contains(action), arguments.count == 1 {
        let items = state.pages.map {
            Summary(id: $0.id, name: $0.name, group: $0.group, current: $0.id == state.active)
        }
        try output(action == "list" ? items : items.filter(\.current))
        return
    }

    let command: SceneCommand
    switch action {
    case "switch" where arguments.count == 2 || (arguments.count == 3 && arguments[2] == "--from-orca"):
        let key = arguments[1]
        guard
            let page = state.pages.first(where: { $0.id == UUID(uuidString: key) })
                ?? state.pages.first(where: { $0.name == key })
        else { throw LeafFailure("Scene not found.") }
        command = SceneCommand(action: .activate, scene: page.id, fromOrca: arguments.count == 3)
    case "picker" where arguments.count == 1: command = SceneCommand(action: .picker)
    case "status" where arguments.count == 1: command = SceneCommand(action: .status)
    default: throw LeafFailure(usage)
    }
    let lock = Darwin.open(root.appendingPathComponent(".running").path, O_RDWR | O_NOFOLLOW)
    guard lock >= 0 else { throw LeafFailure("Open DeskLeaf.app first.") }
    defer { close(lock) }
    guard flock(lock, LOCK_EX | LOCK_NB) != 0, errno == EWOULDBLOCK else {
        throw LeafFailure("Open DeskLeaf.app first.")
    }
    let reply = try CommandFolder(root: root).send(command)
    try output(reply)
    if !reply.ok { exit(1) }
}

do {
    try run(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
