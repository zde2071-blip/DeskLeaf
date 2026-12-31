import Foundation
import Testing
@testable import LeafCore

@MainActor
private final class Desktop: DesktopDriver {
    var visible: [WindowRecord] = []
    var other: [WindowRecord] = []
    var failure: WindowID?
    var gone = Set<WindowID>()
    var released = 0
    var delayPages = false
    var cannotScan = false

    func retired(_ keys: Set<WindowID>) -> Set<WindowID> { keys.intersection(gone) }
    func rest(_ candidates: [WindowRecord]) async throws -> Int { candidates.isEmpty ? 0 : released }

    var suspended = false
    var resume: CheckedContinuation<Void, Never>?

    func inventory(_ settings: Catalog, lookingFor: Set<String>) async throws -> Inventory {
        if suspended { await withCheckedContinuation { resume = $0 } }
        if cannotScan { throw LeafFailure("Unavailable inventory") }
        return Inventory(visible: visible, other: other)
    }

    func open(_ record: WindowRecord, settings: Catalog) async throws -> WindowRecord {
        var opened = record
        repeat { opened.key.number += 100 } while (visible + other).contains { $0.key == opened.key }
        if delayPages {
            opened.pages = []
            opened.incomplete = true
            opened.tabTitles = nil
            opened.selected = 0
            visible.append(opened)
            throw UnverifiedOpen([opened.key], message: "Browser still loading.")
        }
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
        try await session.showAll()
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

private func webWindow() -> WindowRecord {
    var window = WindowRecord(
        app: "com.google.Chrome", name: "Chrome", title: "Lecture 8",
        key: .init(pid: 555, launch: 500, number: 10),
        pages: (1...10).map { "https://example.org/\($0 == 8 ? 2 : $0)" }, selected: 7)
    window.tabTitles = (1...10).map { "Lecture \($0)" }
    return window
}

@Test @MainActor func selectedTabsKeepDuplicatePositionsAndNeverModifyTheOriginalTen() async throws {
    try await example { session, desktop, root in
        let origin = try #require(session.catalog.active)
        let original = webWindow()
        desktop.visible = [original, item(1), item(2)]
        var pick = try await session.preview()
        for index in [0, 3, 5, 9] { pick.select(original, tab: index, false) }
        pick.select(item(2), false)
        try await session.create(
            name: "Statistics", symbol: "book", group: "", digit: 3, blank: false, selection: pick)
        let stats = try #require(session.catalog.active)
        let course = try #require(desktop.visible.first)
        #expect(
            course.pages == [
                "https://example.org/2", "https://example.org/3", "https://example.org/5",
                "https://example.org/7", "https://example.org/2", "https://example.org/9",
            ])
        #expect(course.tabTitles == ["Lecture 2", "Lecture 3", "Lecture 5", "Lecture 7", "Lecture 8", "Lecture 9"])
        #expect(course.selected == 4)
        #expect(course.key != original.key)
        #expect(desktop.other == [original, item(2)])
        #expect(try session.catalog.page(origin).latest.windows == [original, item(2)])
        desktop.visible.insert(item(3), at: 0)
        _ = desktop.recover([original.key, item(2).key])
        try await session.activate(origin)
        #expect(desktop.visible == [original, item(2)])
        let resumed = try SceneSession(file: LibraryFile(folder: root), driver: desktop)
        try await resumed.activate(stats)
        #expect(desktop.visible == [item(3), course, item(1)])
        try await resumed.activate(stats, reset: true)
        #expect(desktop.visible == [course, item(1)])
        #expect(desktop.other.contains(original))
    }
}

@Test @MainActor func changedCaptureFailsBeforeAnyWindowIsTaken() async throws {
    try await example { session, desktop, _ in
        let original = webWindow()
        desktop.visible = [original, item(1)]
        var pick = try await session.preview()
        pick.select(original, tab: 0, false)
        desktop.visible[0].pages.swapAt(0, 1)
        let before = session.catalog
        await #expect(throws: LeafFailure.self) {
            try await session.create(
                name: "New", symbol: "book", group: "", digit: nil, blank: false, selection: pick)
        }
        #expect(session.catalog == before)
        #expect(desktop.other.isEmpty)
        #expect(desktop.visible.count == 2)
    }
}

@Test @MainActor func ordinaryDesktopAndEmergencyRecoveryNeverAbsorbAnotherScenesWindows() async throws {
    try await example { session, desktop, _ in
        let first = try #require(session.catalog.active)
        try await session.activate(Catalog.desktopID)
        #expect(desktop.visible.isEmpty)
        desktop.visible = [item(11)]
        try await session.activate(first)
        try await session.create(name: "Dev", symbol: "terminal", group: "", digit: 4, blank: true)
        let dev = try #require(session.catalog.active)
        desktop.visible = [item(22)]
        try await session.activate(Catalog.desktopID)
        #expect(desktop.visible == [item(11)])
        let before = session.catalog
        desktop.visible.append(item(12))
        try await session.showAll()
        #expect(session.catalog.currentID == nil)
        #expect(Set(desktop.visible.map(\.key.number)) == [1, 11, 12, 22])
        try await session.showAll()
        try await session.activate(first)
        #expect(session.catalog.desktop?.windows == [item(11), item(12)])
        #expect(try session.catalog.page(dev).latest == before.page(dev).latest)
        #expect(desktop.visible == [item(1)])
        for _ in 0..<12 {
            try await session.activate(dev)
            #expect(desktop.visible == [item(22)])
            try await session.activate(Catalog.desktopID)
            #expect(desktop.visible == [item(11), item(12)])
            try await session.activate(first)
            #expect(desktop.visible == [item(1)])
            #expect(desktop.other.count == 3)
        }
    }
}

@Test @MainActor func failedDepartureScanStillRecoversWithoutSavingMixedWindows() async throws {
    try await example { session, desktop, _ in
        let study = try #require(session.catalog.active)
        try await session.activate(Catalog.desktopID)
        desktop.cannotScan = true
        try await session.showAll()
        #expect(session.notice != nil)
        #expect(desktop.visible == [item(1)])
        #expect(session.catalog.currentID == nil)
        desktop.cannotScan = false
        try await session.activate(study)
        #expect(session.catalog.desktop?.windows == [])
    }
}

@Test @MainActor func retryAndResetReuseTheIndependentCopyWithoutChangingItsStartingLayout() async throws {
    try await example { session, desktop, root in
        desktop.visible = [webWindow()]
        try await session.saveInitial()
        let study = try #require(session.catalog.active)
        let copy = try session.duplicate(study)
        let starting = try session.catalog.page(copy).initial
        await #expect(throws: LeafFailure.self) { try await session.sleep(copy) }
        var opened = webWindow().key
        opened.number = 110
        desktop.failure = opened
        await #expect(throws: LeafFailure.self) { try await session.activate(copy) }
        desktop.failure = nil
        try await session.activate(Catalog.desktopID)
        #expect(try session.catalog.page(study).latest.windows == [webWindow()])
        try await session.activate(copy)
        let resumed = try SceneSession(file: LibraryFile(folder: root), driver: desktop)
        for _ in 0..<2 {
            try await resumed.activate(copy, reset: true)
            #expect(resumed.catalog.current?.initial == starting)
            #expect(desktop.visible.map(\.key) == [opened])
            #expect(desktop.other == [webWindow()])
        }
    }
}

@Test @MainActor func movingAndTrimmingContentDoesNotMutateTheInitialSnapshot() async throws {
    try await example { session, desktop, _ in
        let first = try #require(session.catalog.current)
        desktop.visible.append(item(3))
        var edit = try await session.preview()
        edit.select(item(1), false)
        try await session.revise(first.id, info: SceneInfo(first), selection: edit, live: true)
        #expect(session.catalog.current?.initial == first.initial)
        #expect(desktop.visible == [item(3)])
        try await session.activate(Catalog.desktopID)
        #expect(desktop.visible == [item(1)])
        let copy = try session.duplicate(first.id)
        try await session.activate(copy)
        #expect(desktop.visible.map(\.key.number) == [103])
        try await session.activate(first.id)
        #expect(desktop.visible == [item(3)])
        #expect(try session.catalog.page(copy).digit == nil)
        #expect(try session.catalog.page(copy).latest.windows.first?.key == item(103).key)
    }
}

@Test @MainActor func offlineScenesWakeAndLiveWindowsAreNeverMarkedAsSleepingWithoutEvidence() async throws {
    try await example { session, desktop, _ in
        let study = try #require(session.catalog.active)
        try await session.activate(Catalog.desktopID)
        await #expect(throws: LeafFailure.self) { try await session.sleep(study) }
        #expect(try session.catalog.page(study).sleeping == nil)
        desktop.gone = [item(1).key]
        desktop.other = []
        try await session.sleep(study)
        #expect(try session.catalog.page(study).sleeping?.offline == true)
        try await session.activate(study)
        #expect(desktop.visible.map(\.key.number) == [101])
        #expect(session.catalog.current?.sleeping == nil)
        desktop.visible = [webWindow()]
        try await session.activate(Catalog.desktopID)
        try session.update { $0.tabBridge = true }
        await #expect(throws: LeafFailure.self) { try await session.sleep(study) }
        desktop.released = 3
        try await session.sleep(study)
        #expect(try session.catalog.page(study).sleeping?.releasedTabs == 3)
        #expect(try session.catalog.page(study).sleeping?.offline == false)
    }
}

@Test @MainActor func incompleteNewWindowPreventsDuplicateRetriesAndCanLaterBeConfirmed() async throws {
    try await example { session, desktop, _ in
        let study = try #require(session.catalog.active)
        desktop.visible = [webWindow()]
        try await session.activate(Catalog.desktopID)
        desktop.other = []
        desktop.visible = [item(8)]
        desktop.delayPages = true
        await #expect(throws: UnverifiedOpen.self) { try await session.activate(study) }
        for _ in 0..<3 {
            await #expect(throws: LeafFailure.self) { try await session.activate(study) }
            #expect(desktop.visible.count == 2)
            #expect(session.catalog.onDesktop)
        }
        var confirmed = webWindow()
        confirmed.key.number = 110
        desktop.visible[1] = confirmed
        try await session.activate(study)
        #expect(desktop.visible == [confirmed])
        #expect(session.catalog.desktop?.windows == [item(8)])
    }
}

@Test @MainActor func aCopyNeverClaimsAnUnreopenableOriginalWindow() async throws {
    try await example { session, desktop, _ in
        let first = try #require(session.catalog.active)
        var note = item(91, app: "com.apple.Notes")
        note.document = nil
        desktop.visible = [note]
        try await session.saveInitial()
        let clone = try session.duplicate(first)
        try await session.activate(Catalog.desktopID)
        #expect(try session.catalog.page(first).latest.windows == [note])
        await #expect(throws: LeafFailure.self) { try await session.activate(clone) }
        #expect(session.catalog.onDesktop)
        try await session.activate(first)
        #expect(desktop.visible == [note])
        let copy = try session.catalog.page(clone)
        var choice = CaptureSelection(copy.latest)
        choice.selectAll(false)
        try await session.revise(clone, info: SceneInfo(copy), selection: choice)
        try await session.activate(clone)
        #expect(desktop.visible.isEmpty)
        try await session.activate(first)
        #expect(desktop.visible == [note])
    }
}

@Test func migrationKeepsTheActiveOwnerWhenOldScenesHadIdenticalWindows() throws {
    var old = Catalog()
    old.version = 1
    let snap = Snapshot([item(1), webWindow()])
    let first = Page(name: "A", initial: snap)
    let second = Page(name: "B", initial: snap)
    old.pages = [first, second]
    old.active = second.id
    old.upgrade()
    try old.validate()
    #expect(old.owners(except: second.id).isEmpty)
    #expect(try old.page(second.id).latest == snap)
    #expect(try old.page(first.id).latest.windows.allSatisfy { $0.separate == true })
    #expect(try old.page(first.id).initial.windows.allSatisfy { $0.separate == true })
}
