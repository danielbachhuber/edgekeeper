import Foundation
import Network

/// A message between the two copies of Edgekeeper. Sent as one line of JSON.
struct PeerMessage: Codable {
    enum Kind: String, Codable {
        /// Sent every few seconds: "I'm here, and this is what my side sees."
        case status
        /// "My side has been dropped for a while. Restart your discovery services."
        case restartRequest
    }

    var kind: Kind
    var name: String
    var enabled: Bool
    var linked: Bool?
}

/// Finds the other Mac's copy of Edgekeeper over Bonjour and exchanges messages with it.
///
/// Each copy listens for connections and also connects out to every other copy it finds.
/// It sends on its outgoing connections and reads from incoming ones. That keeps the code
/// simple, and each direction recovers on its own if a connection breaks.
final class PeerLink {
    static let serviceType = "_edgekeeper._tcp"

    let localName: String
    var onMessage: ((PeerMessage) -> Void)?
    var onProblem: ((String?) -> Void)?

    private let queue = DispatchQueue(label: "edgekeeper.peer")
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var outgoing: [String: NWConnection] = [:]
    private var incoming: [ObjectIdentifier: NWConnection] = [:]
    private var browseResults: Set<NWBrowser.Result> = []
    private var running = false

    init(localName: String) {
        self.localName = localName
    }

    func start() {
        queue.async { self.running = true; self.startListener(); self.startBrowser() }
    }

    func stop() {
        queue.async {
            self.running = false
            self.listener?.cancel(); self.listener = nil
            self.browser?.cancel(); self.browser = nil
            self.outgoing.values.forEach { $0.cancel() }; self.outgoing = [:]
            self.incoming.values.forEach { $0.cancel() }; self.incoming = [:]
            self.browseResults = []
        }
    }

    func send(_ message: PeerMessage) {
        guard var data = try? JSONEncoder().encode(message) else { return }
        data.append(UInt8(ascii: "\n"))
        queue.async {
            for connection in self.outgoing.values where connection.state == .ready {
                connection.send(content: data, completion: .contentProcessed { _ in })
            }
        }
    }

    // MARK: Listening

    private func startListener() {
        guard running else { return }
        do {
            let listener = try NWListener(using: .tcp)
            listener.service = NWListener.Service(name: localName, type: Self.serviceType)
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.report(nil)
                case .failed(let error):
                    self.report("Can't listen for the other Mac: \(error.localizedDescription)")
                    listener.cancel()
                    self.queue.asyncAfter(deadline: .now() + 10) { self.startListener() }
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            report("Can't listen for the other Mac: \(error.localizedDescription)")
        }
    }

    private func accept(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        incoming[key] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.incoming[key] = nil
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                if let message = try? JSONDecoder().decode(PeerMessage.self, from: Data(line)),
                   message.name != self.localName {
                    DispatchQueue.main.async { self.onMessage?(message) }
                }
            }
            // Drop a connection that sends a long line with no newline.
            if buffer.count > 64 * 1024 || isComplete || error != nil {
                connection.cancel()
                return
            }
            self.receive(on: connection, buffer: buffer)
        }
    }

    // MARK: Browsing

    private func startBrowser() {
        guard running else { return }
        let browser = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.browseResults = results
            self?.connectToPeers()
        }
        browser.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            if case .failed(let error) = state {
                self.report("Can't look for the other Mac: \(error.localizedDescription)")
                browser.cancel()
                self.queue.asyncAfter(deadline: .now() + 10) { self.startBrowser() }
            }
        }
        browser.start(queue: queue)
        self.browser = browser
    }

    private func connectToPeers() {
        guard running else { return }
        for result in browseResults {
            guard case let .service(name, _, _, _) = result.endpoint,
                  name != localName, outgoing[name] == nil else { continue }
            let connection = NWConnection(to: result.endpoint, using: .tcp)
            outgoing[name] = connection
            connection.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .failed, .cancelled:
                    self.outgoing[name] = nil
                    connection.stateUpdateHandler = nil
                    self.queue.asyncAfter(deadline: .now() + 5) { self.connectToPeers() }
                case .waiting:
                    connection.cancel()
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    private func report(_ problem: String?) {
        DispatchQueue.main.async { self.onProblem?(problem) }
    }
}
