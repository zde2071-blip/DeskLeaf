import Foundation

package enum Resolution: Equatable {
    case use(WindowID)
    case open
    case uncertain
}

package enum WindowMatching {
    private static func equivalent(_ saved: WindowRecord, _ current: WindowRecord, exact: Bool) -> Bool {
        guard saved.app == current.app else { return false }
        if saved.isBrowser {
            if exact, let id = saved.browserSession, let currentID = current.browserSession, id != currentID {
                return false
            }
            if let profile = saved.profile, let observed = current.profile, profile != observed { return false }
            if saved.pages.isEmpty || saved.incomplete || current.incomplete || current.pages.isEmpty {
                guard exact else { return false }
                if saved.pages.isEmpty || current.pages.isEmpty { return saved.title == current.title }
                return saved.pages == current.pages
            }
            // An overlapping tab, even the active one, cannot identify a project's window.
            return saved.pages == current.pages
                && (exact || saved.profile == nil || saved.profile == current.profile)
        }
        if let url = saved.document {
            return current.document == url || (exact && current.document == nil && saved.title == current.title)
        }
        return exact && current.document == nil
    }

    package static func resolve(
        _ targets: [WindowRecord], in live: [WindowRecord],
        reserved: Set<WindowID> = []
    ) -> [Resolution] {
        var result = [Resolution?](repeating: nil, count: targets.count)
        var used = Set<WindowID>()
        for i in targets.indices {
            let record = targets[i]
            if record.separate == true {
                result[i] = record.canOpen ? .open : .uncertain
                continue
            }
            guard !reserved.contains(record.key), let current = live.first(where: { $0.key == record.key }),
                equivalent(record, current, exact: true), !used.contains(current.key)
            else { continue }
            used.insert(current.key)
            result[i] = .use(current.key)
        }
        for i in targets.indices where result[i] == nil {
            let record = targets[i]
            let matches = live.filter {
                $0.key != record.key && !used.contains($0.key) && !reserved.contains($0.key)
                    && equivalent(record, $0, exact: false)
            }
            if matches.count == 1, let match = matches.first {
                used.insert(match.key)
                result[i] = .use(match.key)
            } else if matches.isEmpty && record.canOpen {
                let opaque =
                    record.isBrowser
                    && live.contains {
                        $0.app == record.app && $0.key == record.key && ($0.incomplete || $0.pages.isEmpty)
                    }
                result[i] = opaque ? .uncertain : .open
            } else {
                result[i] = .uncertain
            }
        }
        return result.map { $0 ?? .uncertain }
    }
}
