import Foundation
import Testing
@testable import LeafCore

@MainActor
private final class Desktop: DesktopDriver {
    var visible: [WindowRecord] = []
    var other: [WindowRecord] = []
    var failure: WindowID?
    var suspended = false
    var resume: CheckedContinuation<Void, Never>?

    func inventory(_ settings: Catalog, lookingFor: Set<String>) async throws -> Inventory {
        if suspended { await withCheckedContinuation { resume = $0 } }
        return Inventory(visible: visible, other: other)
    }

    func open(_ record: WindowRecord, settings: Catalog) async throws -> WindowRecord {
        var opened = record
        opened.key.number += 100
        visible.append(opened)
        return opened
    }

    func place(_ target: WindowRecord, on key: WindowID) -> Bool {
        guard failure != key, (visible + other).contains(where: { $0.key == key }) else { return false }
        visible.removeAll { $0.key == key }
        other.removeAll { $0.key == key }
        visible.insert(target, at: 0)
        return true
    }

    func minimize(_ key: WindowID) -> Bool {
        guard let i = visible.firstIndex(where: { $0.key == key }) else { return false }
        other.append(visible.remove(at: i))
        return true
    }

    func recover(_ keys: Set<WindowID>) -> Set<WindowID> {
        visible += other.filter { keys.contains($0.key) }
        other.removeAll { keys.contains($0.key) }
        return []
    }
}

private func item(_ number: UInt32, app: String = "com.apple.Preview") -> WindowRecord {
    WindowRecord(
        app: app, name: "Document", title: "File \(number)",
        key: WindowID(pid: 123, launch: 500, number: number), document: "file:///tmp/example-\(number).pdf")
}

@MainActor
private func example(_ test: (SceneSession, Desktop, URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let desktop = Desktop()
    let session = try SceneSession(file: LibraryFile(folder: directory), driver: desktop)
    desktop.visible = [item(1)]
    try await session.create(name: "Study", symbol: "leaf", group: "", digit: 2, blank: false)
    try await test(session, desktop, directory)
}

@Test @MainActor func switchingReplacesLatestOnlyAtDepartureAndNeverOverwritesTheStartingLayout() async throws {
    try await example { session, desktop, root in
        let study = try #require(session.catalog.active)
        let pin = item(5, app: "test.music")
        try session.update { $0.pins = [Pin(app: pin.app, name: pin.name)] }
        desktop.visible = [item(2), item(3), pin]
        #expect(session.catalog.current?.latest.windows == [item(1)])
        try await session.create(name: "Work", symbol: "terminal", group: "One", digit: nil, blank: true)
        let work = try #require(session.catalog.active)
        #expect(desktop.visible == [pin])
        desktop.visible.insert(item(4), at: 0)
        try await session.activate(study)
        #expect(desktop.visible == [item(2), item(3), pin])
        let saved = try LibraryFile(folder: root).load()
        #expect(try saved.page(work).latest.windows == [item(4)])
        #expect(saved.current?.initial.windows == [item(1)])
        #expect(saved.current?.latest.windows == [item(2), item(3)])
        try await session.activate(study, reset: true)
        #expect(desktop.visible.map(\.key.number) == [101, 5])
        try await session.activate(study, reset: true)
        #expect(desktop.visible.map(\.key.number) == [101, 5])
        #expect(session.catalog.current?.initial.windows == [item(1)])
        try session.showAll()
        #expect(session.catalog.parked.isEmpty)
        #expect(Set(desktop.visible.map(\.key.number)) == [101, 2, 3, 4, 5])
    }
}

@Test @MainActor func failedPlacementKeepsThePreviousSceneVisibleAndActive() async throws {
    try await example { session, desktop, _ in
        let id = try #require(session.catalog.active)
        try await session.create(name: "Work", symbol: "leaf", group: "", digit: nil, blank: true)
        desktop.visible = [item(2)]
        desktop.failure = item(1).key
        await #expect(throws: LeafFailure.self) { try await session.activate(id) }
        #expect(desktop.visible == [item(2)])
        #expect(session.catalog.current?.name == "Work")
        #expect(session.catalog.parked == [item(1).key])
    }
}

@Test @MainActor func aSecondSwitchCannotRaceTheSavedSnapshot() async throws {
    try await example { session, desktop, _ in
        let id = try #require(session.catalog.active)
        try await session.create(name: "Work", symbol: "leaf", group: "", digit: nil, blank: true)
        desktop.suspended = true
        let first = Task { try await session.activate(id) }
        while desktop.resume == nil { await Task.yield() }
        await #expect(throws: LeafFailure.self) { try await session.activate(id) }
        #expect(throws: LeafFailure.self) { try session.delete(id) }
        desktop.resume?.resume()
        try await first.value
        #expect(session.catalog.active == id)
    }
}

@Test @MainActor func invalidAndConcurrentUpdatesCannotOverwriteTheOnDiskLibrary() async throws {
    try await example { session, _, root in
        let before = session.catalog
        await #expect(throws: LeafFailure.self) {
            try await session.create(name: "STUDY", symbol: "book", group: "", digit: nil, blank: true)
        }
        #expect(session.catalog == before)
        let second = LibraryFile(folder: root)
        var external = try second.load()
        external.shortcut = 2
        try second.save(external)
        #expect(throws: LeafFailure.self) { try session.update { $0.shortcut = 1 } }
        #expect(try LibraryFile(folder: root).load().shortcut == 2)
        let permissions =
            try FileManager.default.attributesOfItem(atPath: second.url.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)
        try Data("broken".utf8).write(to: second.url)
        #expect(throws: (any Error).self) { _ = try LibraryFile(folder: root).load() }
        #expect(try Data(contentsOf: second.url) == Data("broken".utf8))
    }
}

@Test @MainActor func retryNeverSavesPartiallyRestoredWindowsInTheSourceScene() async throws {
    try await example { session, desktop, _ in
        let study = try #require(session.catalog.active)
        desktop.visible.append(item(2))
        try await session.create(name: "Design", symbol: "leaf", group: "", digit: nil, blank: true)
        let design = try #require(session.catalog.active)
        desktop.visible = [item(3)]
        desktop.failure = item(1).key
        await #expect(throws: LeafFailure.self) { try await session.activate(study) }
        #expect(desktop.visible == [item(2), item(3)])
        desktop.failure = nil
        try await session.activate(study)
        #expect(try session.catalog.page(design).latest.windows == [item(3)])
        #expect(desktop.visible == [item(1), item(2)])
    }
}

@Test @MainActor func manuallyReopenedDocumentIsReusedBeforeSavingTheDeparture() async throws {
    try await example { session, desktop, _ in
        let study = try #require(session.catalog.active)
        try await session.create(name: "Design", symbol: "leaf", group: "", digit: nil, blank: true)
        desktop.other.removeAll()
        var manual = item(1)
        manual.key = WindowID(pid: 999, launch: 2000, number: 33)
        desktop.visible = [manual, item(2)]
        try await session.activate(study)
        #expect(desktop.visible == [manual])
        #expect(desktop.other == [item(2)])
        #expect(session.catalog.current?.initial.windows == [item(1)])
    }
}
