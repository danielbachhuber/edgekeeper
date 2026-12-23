import Foundation

/// Follows Universal Control's log with `/usr/bin/log stream` and reports link events.
///
/// Uses the full path on purpose: zsh has a built-in `log` command that hides
/// macOS's, so a shell-based approach silently gets nothing back.
final class UCLogWatcher {
    var onEvent: ((UCEvent) -> Void)?

    private var process: Process?
    private var buffer = Data()
    private let queue = DispatchQueue(label: "edgekeeper.logwatcher")
    private var wanted = false

    func start() {
        wanted = true
        launch()
    }

    func stop() {
        wanted = false
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
    }

    /// Reads history since `start`, so the panel shows today's drops and the current
    /// state right away, instead of waiting for the next connect or drop.
    func recentEvents(since start: Date, completion: @escaping ([UCEvent]) -> Void) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let startText = f.string(from: start)
        queue.async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
            p.arguments = ["show", "--start", startText, "--style", "compact",
                           "--predicate", LogPatterns.predicate]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { completion([]); return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let text = String(decoding: data, as: UTF8.self)
            let events = text.split(separator: "\n").compactMap { LogPatterns.parse(String($0)) }
            DispatchQueue.main.async { completion(events) }
        }
    }

    private func launch() {
        guard wanted, process == nil else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = ["stream", "--style", "compact", "--predicate", LogPatterns.predicate]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.queue.async { self?.consume(data) }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.process = nil
                // `log stream` can exit on its own, for example after a log daemon restart.
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.launch() }
            }
        }
        do {
            try p.run()
            process = p
        } catch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.launch() }
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let lineData = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            let line = String(decoding: lineData, as: UTF8.self)
            if let event = LogPatterns.parse(line) {
                DispatchQueue.main.async { [weak self] in self?.onEvent?(event) }
            }
        }
    }
}
