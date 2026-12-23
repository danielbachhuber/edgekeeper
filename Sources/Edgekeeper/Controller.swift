import AppKit
import Foundation
import ServiceManagement

/// What this Mac's Universal Control is doing, as far as its log shows.
enum LinkState: Equatable {
    case unknown
    case linked(since: Date)
    case dropped(since: Date)
    case recovering(since: Date, step: String)
}

struct LogEntry: Identifiable {
    let id = UUID()
    let at: Date
    let text: String
}

/// One stretch of time when Universal Control had no linked device.
struct DropSpan: Equatable {
    let start: Date
    var end: Date?
}

struct PeerStatus {
    var name: String
    var lastHeard: Date
    var enabled: Bool
    var linked: Bool?

    var isReachable: Bool { Date().timeIntervalSince(lastHeard) < 20 }
}

@MainActor
final class Controller: ObservableObject {
    static let shared = Controller()

    @Published private(set) var enabled: Bool
    @Published private(set) var state: LinkState = .unknown
    /// Drops since the start of yesterday, oldest first. The last one is open while the link is down.
    @Published private(set) var drops: [DropSpan] = []
    /// Earliest time the history covers. Universal Control's log only keeps a few hours.
    @Published private(set) var historyStart: Date?
    @Published private(set) var recent: [LogEntry] = []
    @Published private(set) var peer: PeerStatus?
    @Published private(set) var peerProblem: String?
    @Published private(set) var launchAtLogin: Bool
    /// When Edgekeeper last turned on. The other Mac's copy can take a few seconds to find.
    private(set) var turnedOnAt = Date()

    /// Seconds to wait after a drop before acting. Some drops recover by themselves
    /// within a second or two.
    static let gracePeriod: TimeInterval = 15
    /// Waits between recovery attempts while the link stays down.
    static let retryDelays: [TimeInterval] = [45, 120, 300]
    /// Honor the other Mac's restart requests at most this often.
    static let peerRestartCooldown: TimeInterval = 120

    let localName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName

    private let watcher = UCLogWatcher()
    private let keepAwake = KeepAwake()
    private lazy var peerLink = PeerLink(localName: localName)
    private var linkedPeers: Set<String> = []
    private var recoveryTask: Task<Void, Never>?
    private var heartbeat: Timer?
    private var lastPeerRestart: Date?
    private let logFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Edgekeeper.log")

    init() {
        enabled = UserDefaults.standard.object(forKey: "enabled") as? Bool ?? true
        launchAtLogin = SMAppService.mainApp.status == .enabled
        watcher.onEvent = { [weak self] event in self?.handle(event) }
        peerLink.onMessage = { [weak self] message in self?.handle(message) }
        peerLink.onProblem = { [weak self] problem in self?.peerProblem = problem }
        if enabled { turnOn() }
    }

    // MARK: Menu actions

    func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        UserDefaults.standard.set(on, forKey: "enabled")
        on ? turnOn() : turnOff()
        sendStatus()
    }

    func restartNow() {
        record("Restarted rapportd and sharingd (by hand)")
        ServiceRestarter.restartDiscovery()
    }

    func restartUniversalControlNow() {
        record("Restarted Universal Control (by hand)")
        ServiceRestarter.restartUniversalControl()
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            record("Couldn't change Launch at Login: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openLog() {
        NSWorkspace.shared.open(logFile)
    }

    // MARK: On and off

    private func turnOn() {
        turnedOnAt = Date()
        keepAwake.hold()
        watcher.start()
        peerLink.start()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sendStatus(); self?.objectWillChange.send() }
        }
        record("Turned on")
        let dayStart = Calendar.current.startOfDay(for: Date())
        watcher.recentEvents(since: dayStart) { [weak self] events in self?.seed(from: events) }
    }

    private func turnOff() {
        recoveryTask?.cancel(); recoveryTask = nil
        heartbeat?.invalidate(); heartbeat = nil
        watcher.stop()
        // Send one last status so the other Mac shows this one as off, then disconnect.
        sendStatus()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, !self.enabled else { return }
            self.peerLink.stop()
        }
        keepAwake.release()
        peer = nil
        state = .unknown
        record("Turned off")
    }

    /// Builds today's drop history from Universal Control's log and sets the starting
    /// state, without starting recovery for drops that already ended.
    private func seed(from events: [UCEvent]) {
        var peers: Set<String> = []
        var lastChange: Date?
        var seeded: [DropSpan] = []
        var firstEvent: Date?
        for event in events {
            guard case let .connections(linked, at) = event else { continue }
            firstEvent = firstEvent ?? at
            if !peers.isEmpty, linked.isEmpty { seeded.append(DropSpan(start: at, end: nil)) }
            if peers.isEmpty, !linked.isEmpty, seeded.last?.end == nil, !seeded.isEmpty { seeded[seeded.count - 1].end = at }
            if linked != peers { lastChange = at }
            peers = linked
        }
        // Keep anything the live stream added while the log was being read.
        let live = drops.filter { $0.start > (lastChange ?? .distantPast) }
        drops = seeded + live
        historyStart = firstEvent ?? Date()
        guard state == .unknown else { return }
        linkedPeers = peers
        guard let lastChange else { return }
        if peers.isEmpty {
            state = .dropped(since: lastChange)
            scheduleRecovery(after: max(0, Self.gracePeriod - Date().timeIntervalSince(lastChange)))
        } else {
            state = .linked(since: lastChange)
        }
    }

    // MARK: Universal Control events

    private func handle(_ event: UCEvent) {
        guard enabled else { return }
        switch event {
        case let .connections(linked, at):
            linkedPeers = linked
            if !linked.isEmpty, state == .unknown || isDown {
                switch state {
                case let .dropped(since), let .recovering(since, _):
                    record("Linked again after \(Self.duration(at.timeIntervalSince(since)))")
                default:
                    record("Linked")
                }
                state = .linked(since: at)
                if let last = drops.indices.last, drops[last].end == nil { drops[last].end = at }
                recoveryTask?.cancel(); recoveryTask = nil
            } else if linked.isEmpty, case .linked = state {
                drops.append(DropSpan(start: at, end: nil))
                trimHistory()
                record("Dropped")
                state = .dropped(since: at)
                scheduleRecovery(after: Self.gracePeriod)
            }
        case .markedUnavailable:
            // On the Mac that ends the link, this comes just before the disconnect.
            // Note it, so the log shows which side made the call.
            record("This Mac decided the other device is unavailable")
        }
        sendStatus()
    }

    private var isDown: Bool {
        switch state {
        case .dropped, .recovering: return true
        default: return false
        }
    }

    private func scheduleRecovery(after delay: TimeInterval) {
        recoveryTask?.cancel()
        recoveryTask = Task { [weak self] in
            guard await Self.sleep(delay) else { return }
            var attempt = 0
            while let self, self.isDown, !Task.isCancelled {
                let since: Date
                switch self.state {
                case let .dropped(s), let .recovering(s, _): since = s
                default: return
                }
                if attempt % 2 == 0 {
                    // First, and every other try: the discovery services on both Macs.
                    self.state = .recovering(since: since, step: "Restarting discovery services on both Macs")
                    self.record("Still down. Restarting rapportd and sharingd here and asking the other Mac to do the same")
                    ServiceRestarter.restartDiscovery()
                    self.peerLink.send(PeerMessage(kind: .restartRequest, name: self.localName, enabled: true))
                } else {
                    self.state = .recovering(since: since, step: "Restarting Universal Control")
                    self.record("Still down. Restarting Universal Control")
                    ServiceRestarter.restartUniversalControl()
                }
                let delay = Self.retryDelays[min(attempt, Self.retryDelays.count - 1)]
                attempt += 1
                guard await Self.sleep(delay) else { return }
            }
        }
    }

    // MARK: Other Mac

    private func handle(_ message: PeerMessage) {
        guard enabled else { return }
        let firstContact = peer == nil || peer?.isReachable == false
        peer = PeerStatus(name: message.name, lastHeard: Date(), enabled: message.enabled, linked: message.linked)
        if firstContact { record("Found Edgekeeper on \(message.name)") }

        if message.kind == .restartRequest {
            if let last = lastPeerRestart, Date().timeIntervalSince(last) < Self.peerRestartCooldown { return }
            lastPeerRestart = Date()
            record("\(message.name) asked for a restart. Restarting rapportd and sharingd")
            ServiceRestarter.restartDiscovery()
        }
    }

    private func sendStatus() {
        let linked: Bool? = {
            switch state {
            case .linked: return true
            case .dropped, .recovering: return false
            case .unknown: return nil
            }
        }()
        peerLink.send(PeerMessage(kind: .status, name: localName, enabled: enabled, linked: linked))
    }

    // MARK: Helpers

    private func trimHistory() {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: Date()))!
        drops.removeAll { ($0.end ?? .distantFuture) < yesterday }
    }

    /// Today's drops, clipped to midnight, for the chart and its caption.
    func dropsToday(now: Date = Date()) -> [(start: Date, end: Date)] {
        let dayStart = Calendar.current.startOfDay(for: now)
        return drops.compactMap { d in
            let end = d.end ?? now
            guard end > dayStart else { return nil }
            return (max(d.start, dayStart), end)
        }
    }

    func restartUniversalControlOrDiscovery(optionHeld: Bool) {
        if optionHeld { restartUniversalControlNow() } else {
            record("Restarted rapportd and sharingd (by hand) and asked the other Mac to do the same")
            ServiceRestarter.restartDiscovery()
            peerLink.send(PeerMessage(kind: .restartRequest, name: localName, enabled: true))
        }
    }

    private func record(_ text: String) {
        let entry = LogEntry(at: Date(), text: text)
        recent.insert(entry, at: 0)
        if recent.count > 8 { recent.removeLast(recent.count - 8) }
        appendToLogFile(entry)
    }

    private func appendToLogFile(_ entry: LogEntry) {
        let line = "\(Self.logTimestamp.string(from: entry.at))  \(entry.text)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: logFile) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: logFile)
        }
    }

    /// Sleeps, returning false if the task was cancelled.
    private static func sleep(_ seconds: TimeInterval) async -> Bool {
        do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)); return true }
        catch { return false }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s)s" }
        if s < 600 { return "\(s / 60)m \(s % 60)s" }
        if s < 3600 { return "\(s / 60) min" }
        let m = (s % 3600) / 60
        return m == 0 ? "\(s / 3600) h" : "\(s / 3600) h \(m) min"
    }

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        return f
    }()

    private static let logTimestamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()
}
