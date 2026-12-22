import Foundation

/// Everything Edgekeeper knows about Universal Control's log wording lives here.
/// Apple doesn't document these messages and can change them in any macOS release,
/// so when detection stops working, this is the file to update.
enum LogPatterns {
    /// Predicate passed to `log stream` and `log show`.
    static let predicate = """
        process == "UniversalControl" AND (\
        (category == "CONN" AND eventMessage CONTAINS "update connections") OR \
        eventMessage CONTAINS "transitioned to unavailable" OR \
        eventMessage CONTAINS "Excluded the following unavailable devices")
        """

    /// Every connection change, such as
    /// `Connected, update connections: [77F2C8A2 (connecting)] -> [77F2C8A2 (connected)]` or
    /// `Connection severed, update connections: [77F2C8A2 (connected)] -> []`.
    /// The list after `->` is the new state. Devices marked `(connected)` are linked.
    static let updateConnections = try! NSRegularExpression(
        pattern: #"update connections: \[.*?\] -> \[(.*)\]"#)

    static let connectedDevice = try! NSRegularExpression(
        pattern: #"([0-9A-F]{8}) \(connected\)"#)

    /// `4A8ECC04: Pointer target is another device which has transitioned to unavailable`
    static let transitionedUnavailable = try! NSRegularExpression(
        pattern: #"\] ([0-9A-F]{8}): Pointer target is another device which has transitioned to unavailable"#)

    /// `Excluded the following unavailable devices: [4A8ECC04]`
    static let excludedUnavailable = try! NSRegularExpression(
        pattern: #"Excluded the following unavailable devices: \[([0-9A-F]{8})"#)

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static func parse(_ line: String) -> UCEvent? {
        let at = timestamp(line) ?? Date()
        if let after = firstCapture(updateConnections, in: line) {
            let range = NSRange(after.startIndex..., in: after)
            let ids = connectedDevice.matches(in: after, range: range).compactMap { match in
                Range(match.range(at: 1), in: after).map { String(after[$0]) }
            }
            return .connections(linked: Set(ids), at: at)
        }
        if let id = firstCapture(transitionedUnavailable, in: line) { return .markedUnavailable(peer: id, at: at) }
        if let id = firstCapture(excludedUnavailable, in: line) { return .markedUnavailable(peer: id, at: at) }
        return nil
    }

    private static func timestamp(_ line: String) -> Date? {
        guard line.count >= 23 else { return nil }
        return timestampFormatter.date(from: String(line.prefix(23)))
    }

    private static func firstCapture(_ regex: NSRegularExpression, in line: String) -> String? {
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let captured = Range(match.range(at: 1), in: line) else { return nil }
        return String(line[captured])
    }
}

enum UCEvent: Equatable {
    /// The devices this Mac's Universal Control is linked to right now. Empty means dropped.
    case connections(linked: Set<String>, at: Date)
    /// This Mac decided another device is unavailable. On the Mac that ends the link,
    /// this shows up before the disconnect.
    case markedUnavailable(peer: String, at: Date)
}
