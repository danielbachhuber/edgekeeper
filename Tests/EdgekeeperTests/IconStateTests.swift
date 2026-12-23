import Foundation
import Testing
@testable import Edgekeeper

@Suite struct IconStateTests {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    var longAgo: Date { now.addingTimeInterval(-3600) }

    func peer(heardSecondsAgo: Double, enabled: Bool = true) -> PeerStatus {
        PeerStatus(name: "Other Mac", lastHeard: now.addingTimeInterval(-heardSecondsAgo), enabled: enabled, linked: true)
    }

    func kind(enabled: Bool = true, _ state: LinkState, peer: PeerStatus?, turnedOnAt: Date? = nil) -> StatusIcon.Kind {
        StatusIcon.kind(enabled: enabled, state: state, peer: peer, turnedOnAt: turnedOnAt ?? longAgo, now: now)
    }

    @Test func offWinsOverEverything() {
        #expect(kind(enabled: false, .dropped(since: now), peer: nil) == .off)
    }

    @Test func eachLinkStateHasItsIcon() {
        #expect(kind(.unknown, peer: nil) == .waiting)
        #expect(kind(.dropped(since: now), peer: nil) == .dropped)
        #expect(kind(.recovering(since: now, step: "Restarting"), peer: nil) == .recovering)
    }

    @Test func linkedWithTheOtherMacReachable() {
        #expect(kind(.linked(since: longAgo), peer: peer(heardSecondsAgo: 3)) == .linked)
    }

    @Test func otherMacSilentFor20SecondsIsMissing() {
        #expect(kind(.linked(since: longAgo), peer: peer(heardSecondsAgo: 19)) == .linked)
        #expect(kind(.linked(since: longAgo), peer: peer(heardSecondsAgo: 20)) == .otherMacMissing)
    }

    @Test func otherMacTurnedOffIsMissing() {
        #expect(kind(.linked(since: longAgo), peer: peer(heardSecondsAgo: 1, enabled: false)) == .otherMacMissing)
    }

    @Test func firstTwentySecondsAfterTurningOnStillShowLinked() {
        #expect(kind(.linked(since: now), peer: nil, turnedOnAt: now.addingTimeInterval(-12)) == .linked)
        #expect(kind(.linked(since: now), peer: nil, turnedOnAt: now.addingTimeInterval(-21)) == .otherMacMissing)
    }
}
