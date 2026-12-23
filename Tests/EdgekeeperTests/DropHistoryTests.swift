import Foundation
import Testing
@testable import Edgekeeper

@Suite struct DropHistoryTests {
    let peer: Set<String> = ["77F2C8A2"]

    func at(_ time: String) -> Date { date("2026-12-22 \(time).000") }

    @Test func dropThatEndedHasStartAndEnd() {
        let replay = DropHistory.replay([
            .connections(linked: peer, at: at("10:00:00")),
            .connections(linked: [], at: at("10:05:00")),
            .connections(linked: peer, at: at("10:05:20")),
        ])
        #expect(replay.drops == [DropSpan(start: at("10:05:00"), end: at("10:05:20"))])
        #expect(replay.linked == peer)
        #expect(replay.lastChange == at("10:05:20"))
        #expect(replay.firstEvent == at("10:00:00"))
    }

    @Test func dropStillInProgressHasNoEnd() {
        let replay = DropHistory.replay([
            .connections(linked: peer, at: at("10:00:00")),
            .connections(linked: [], at: at("10:05:00")),
        ])
        #expect(replay.drops == [DropSpan(start: at("10:05:00"), end: nil)])
        #expect(replay.linked.isEmpty)
    }

    @Test func backToBackDropsAreSeparate() {
        let replay = DropHistory.replay([
            .connections(linked: peer, at: at("16:00:00")),
            .connections(linked: [], at: at("16:12:48")),
            .connections(linked: peer, at: at("16:12:55")),
            .connections(linked: [], at: at("16:18:15")),
            .connections(linked: peer, at: at("16:18:36")),
        ])
        #expect(replay.drops == [
            DropSpan(start: at("16:12:48"), end: at("16:12:55")),
            DropSpan(start: at("16:18:15"), end: at("16:18:36")),
        ])
    }

    @Test func logThatStartsUnlinkedIsNotADrop() {
        // Before the first link there's nothing to drop.
        let replay = DropHistory.replay([
            .connections(linked: [], at: at("09:00:00")),
            .connections(linked: peer, at: at("09:00:05")),
        ])
        #expect(replay.drops.isEmpty)
        #expect(replay.lastChange == at("09:00:05"))
    }

    @Test func repeatedDropLinesDontStartASecondDrop() {
        let replay = DropHistory.replay([
            .connections(linked: peer, at: at("10:00:00")),
            .connections(linked: [], at: at("10:05:00")),
            .connections(linked: [], at: at("10:05:02")),
            .connections(linked: peer, at: at("10:06:00")),
        ])
        #expect(replay.drops.count == 1)
    }

    @Test func unavailableEventsDontChangeHistory() {
        let replay = DropHistory.replay([
            .connections(linked: peer, at: at("10:00:00")),
            .markedUnavailable(peer: "77F2C8A2", at: at("10:04:50")),
        ])
        #expect(replay.drops.isEmpty)
        #expect(replay.lastChange == at("10:00:00"))
    }

    @Test func todayClipsADropThatStartedBeforeMidnight() {
        let drops = [DropSpan(start: date("2026-12-21 23:58:00.000"), end: date("2026-12-22 00:03:00.000"))]
        let today = DropHistory.today(drops, now: at("12:00:00"))
        #expect(today.count == 1)
        #expect(today.first?.start == date("2026-12-22 00:00:00.000"))
        #expect(today.first?.end == date("2026-12-22 00:03:00.000"))
    }

    @Test func todayLeavesOutYesterdaysDrops() {
        let drops = [DropSpan(start: date("2026-12-21 20:00:00.000"), end: date("2026-12-21 20:01:00.000"))]
        #expect(DropHistory.today(drops, now: at("12:00:00")).isEmpty)
    }

    @Test func todayEndsAnOpenDropAtNow() {
        let drops = [DropSpan(start: at("11:59:30"), end: nil)]
        #expect(DropHistory.today(drops, now: at("12:00:00")).first?.end == at("12:00:00"))
    }
}
