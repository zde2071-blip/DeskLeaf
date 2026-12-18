import CoreGraphics
import Darwin
import Foundation

/// Which windows belong to a Space. Minimized, hidden and other-Space windows do; a closed window an app keeps around does not.
public enum WindowSpaces {
    /// Nil when SkyLight's lookup is missing, so closed windows can't be told apart from other-Space ones.
    public static func windowsInAnySpace(_ windowIDs: [CGWindowID]) -> Set<CGWindowID>? {
        guard let symbols else { return nil }
        let connection = symbols.mainConnection()
        return Set(
            windowIDs.filter { windowID in
                let spaces =
                    symbols.copySpacesForWindows(connection, allSpacesMask, [NSNumber(value: windowID)] as CFArray)?
                    .takeRetainedValue() as? [NSNumber]
                return spaces?.isEmpty == false
            })
    }

    private static let allSpacesMask: Int32 = 0x7

    package struct ActiveSpace {
        package let id: UInt64
        package let isUserSpace: Bool
    }

    package static func activeDisplaySpaces() -> [String: ActiveSpace] {
        guard let symbols, let copy = symbols.copyManagedDisplaySpaces,
            let displays = copy(symbols.mainConnection())?.takeRetainedValue() as? [[String: Any]]
        else { return [:] }
        var result: [String: ActiveSpace] = [:]
        for display in displays {
            guard let identifier = display["Display Identifier"] as? String,
                let current = display["Current Space"] as? [String: Any],
                let id = current["ManagedSpaceID"] as? UInt64, let type = current["type"] as? Int
            else { continue }
            result[identifier] = ActiveSpace(id: id, isUserSpace: type == 0)
        }
        return result
    }

    package static func spaceIDs(of window: CGWindowID) -> [UInt64] {
        guard let symbols else { return [] }
        let ids =
            symbols.copySpacesForWindows(
                symbols.mainConnection(), allSpacesMask, [NSNumber(value: window)] as CFArray)?
            .takeRetainedValue() as? [NSNumber]
        return ids?.map(\.uint64Value) ?? []
    }

    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias CopySpacesForWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias CopyManagedDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private struct Symbols {
        let mainConnection: MainConnectionID
        let copySpacesForWindows: CopySpacesForWindows
        let copyManagedDisplaySpaces: CopyManagedDisplaySpaces?
    }

    private static let symbols: Symbols? = {
        let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        guard let main = dlsym(skyLight, "SLSMainConnectionID"),
            let copy = dlsym(skyLight, "SLSCopySpacesForWindows")
        else { return nil }
        // SAFETY: SkyLight exports CGSConnectionID SLSMainConnectionID(void) and
        // CFArrayRef SLSCopySpacesForWindows(CGSConnectionID, CGSSpaceMask, CFArrayRef), returning a +1 array (as yabai uses them).
        return Symbols(
            mainConnection: unsafeBitCast(main, to: MainConnectionID.self),
            copySpacesForWindows: unsafeBitCast(copy, to: CopySpacesForWindows.self),
            copyManagedDisplaySpaces: dlsym(skyLight, "SLSCopyManagedDisplaySpaces").map {
                unsafeBitCast($0, to: CopyManagedDisplaySpaces.self)
            }
        )
    }()
}
