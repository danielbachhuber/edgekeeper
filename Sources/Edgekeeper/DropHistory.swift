import Foundation

/// Turns Universal Control's connection changes into drop spans. Kept apart from
/// `Controller` so the tests can check it without starting the app.
enum DropHistory {
    struct Replay: Equatable {
        /// Drops in the order they happened. The last one has no end if the link is still down.
        var drops: [DropSpan] = []
        /// The devices linked after the last event.
        var linked: Set<String> = []
        /// When the set of linked devices last changed.
        var lastChange: Date?
        /// The time of the first connection event, which is as far back as the history reaches.
        var firstEvent: Date?
    }

    /// Replays connection events in order. A drop starts when the last linked device goes away
    /// and ends when any device links again.
    static func replay(_ events: [UCEvent]) -> Replay {
        var result = Replay()
        for event in events {
            guard case let .connections(linked, at) = event else { continue }
            result.firstEvent = result.firstEvent ?? at
            if !result.linked.isEmpty, linked.isEmpty {
                result.drops.append(DropSpan(start: at, end: nil))
            }
            if result.linked.isEmpty, !linked.isEmpty,
               let last = result.drops.indices.last, result.drops[last].end == nil {
                result.drops[last].end = at
            }
            if linked != result.linked { result.lastChange = at }
            result.linked = linked
        }
        return result
    }

    /// The drops that overlap today, clipped to midnight. A drop still in progress ends at `now`.
    static func today(_ drops: [DropSpan], now: Date, calendar: Calendar = .current) -> [(start: Date, end: Date)] {
        let dayStart = calendar.startOfDay(for: now)
        return drops.compactMap { drop in
            let end = drop.end ?? now
            guard end > dayStart else { return nil }
            return (max(drop.start, dayStart), end)
        }
    }
}
