import Foundation
import Testing
@testable import Edgekeeper

/// Lines copied from `log stream --style compact` on macOS 27. If a macOS update changes
/// Universal Control's wording, add the new lines here and update `LogPatterns`.
enum RealLines {
    static let configured = "2026-12-22 14:20:05.802 Df UniversalControl[1174:2521] [com.apple.universalcontrol:CONN] Configured Devices Changed, update connections: [] -> [77F2C8A2 (pending)]"
    static let connecting = "2026-12-22 14:20:05.892 Df UniversalControl[1174:2521] [com.apple.universalcontrol:CONN] Connecting 77F2C8A2, update connections: [77F2C8A2 (pending)] -> [77F2C8A2 (connecting)]"
    static let connected = "2026-12-22 14:20:05.918 Df UniversalControl[1174:2521] [com.apple.universalcontrol:CONN] Connected, update connections: [77F2C8A2 (connecting)] -> [77F2C8A2 (connected)]"
    static let severed = "2026-12-22 14:33:14.548 Df UniversalControl[1174:2521] [com.apple.universalcontrol:CONN] Connection severed, update connections: [77F2C8A2 (connected)] -> []"
    static let disconnected = "2026-12-22 14:37:34.095 Df UniversalControl[1174:2521] [com.apple.universalcontrol:CONN] Disconnected 77F2C8A2, update connections: [77F2C8A2 (disconnecting)] -> []"
    static let syncChanged = "2026-12-22 15:08:56.846 Df UniversalControl[1174:2521] [com.apple.universalcontrol:CONN] Sync Connected Devices changed, update connections: [] -> [77F2C8A2 (pending)]"
    static let excluded = "2026-12-22 15:39:16.907 Df UniversalControl[1174:2521] [com.apple.universalcontrol:CIRC] Excluded the following unavailable devices: [77F2C8A2]"
    /// Built from the message the other Mac logged, in the same compact format as the lines above.
    static let transitioned = "2026-12-22 16:12:30.120 Df UniversalControl[1174:2521] [com.apple.universalcontrol:CIRC] 4A8ECC04: Pointer target is another device which has transitioned to unavailable"
}

func date(_ text: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    return f.date(from: text)!
}

@Suite struct LogPatternsTests {
    @Test func connectedLineLinksTheOtherMac() {
        #expect(LogPatterns.parse(RealLines.connected)
            == .connections(linked: ["77F2C8A2"], at: date("2026-12-22 14:20:05.918")))
    }

    @Test(arguments: [RealLines.severed, RealLines.disconnected])
    func dropWordingsBothMeanNothingLinked(line: String) {
        guard case let .connections(linked, _) = LogPatterns.parse(line) else {
            Issue.record("Didn't parse: \(line)")
            return
        }
        #expect(linked.isEmpty)
    }

    @Test(arguments: [RealLines.configured, RealLines.connecting, RealLines.syncChanged])
    func pendingAndConnectingDevicesDontCountAsLinked(line: String) {
        guard case let .connections(linked, _) = LogPatterns.parse(line) else {
            Issue.record("Didn't parse: \(line)")
            return
        }
        #expect(linked.isEmpty)
    }

    @Test func onlyDevicesMarkedConnectedCount() {
        let line = "2026-12-22 14:20:05.918 Df UniversalControl[1174:2521] [com.apple.universalcontrol:CONN] Connected, update connections: [AAAAAAAA (connected)] -> [AAAAAAAA (connected), 77F2C8A2 (connecting)]"
        guard case let .connections(linked, _) = LogPatterns.parse(line) else {
            Issue.record("Didn't parse")
            return
        }
        #expect(linked == ["AAAAAAAA"])
    }

    @Test func excludedLineMarksThePeerUnavailable() {
        #expect(LogPatterns.parse(RealLines.excluded)
            == .markedUnavailable(peer: "77F2C8A2", at: date("2026-12-22 15:39:16.907")))
    }

    @Test func transitionedLineMarksThePeerUnavailable() {
        #expect(LogPatterns.parse(RealLines.transitioned)
            == .markedUnavailable(peer: "4A8ECC04", at: date("2026-12-22 16:12:30.120")))
    }

    @Test func unrelatedLinesAreIgnored() {
        #expect(LogPatterns.parse("Timestamp               Ty Process[PID:TID]") == nil)
        #expect(LogPatterns.parse("2026-12-22 14:20:05.802 Df UniversalControl[1174:2521] [com.apple.universalcontrol:CONN] Something else entirely") == nil)
    }
}
