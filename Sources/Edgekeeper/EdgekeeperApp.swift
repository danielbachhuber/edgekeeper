import SwiftUI

@main
struct EdgekeeperApp: App {
    @StateObject private var controller = Controller()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(controller: controller)
        } label: {
            Image(systemName: Self.symbol(for: controller))
        }
        .menuBarExtraStyle(.menu)
    }

    static func symbol(for controller: Controller) -> String {
        guard controller.enabled else { return "link.circle" }
        switch controller.state {
        case .unknown: return "link.circle"
        case .linked: return "link.circle.fill"
        case .dropped: return "exclamationmark.triangle"
        case .recovering: return "arrow.triangle.2.circlepath"
        }
    }
}

struct MenuContent: View {
    @ObservedObject var controller: Controller

    var body: some View {
        Toggle("Keep Universal Control Linked", isOn: Binding(
            get: { controller.enabled },
            set: { controller.setEnabled($0) }))

        Divider()

        Text(statusLine)
        if controller.enabled {
            Text(peerLine)
            if let problem = controller.peerProblem { Text(problem) }
            Text("Drops today: \(controller.dropsToday)")
        }

        if !controller.recent.isEmpty {
            Divider()
            Text("Recent")
            ForEach(controller.recent) { entry in
                Text("\(Controller.clock.string(from: entry.at))  \(entry.text)")
            }
        }

        Divider()

        Button("Restart Discovery Services Now") { controller.restartNow() }
        Button("Restart Universal Control Now") { controller.restartUniversalControlNow() }
        Button("Open Edgekeeper Log") { controller.openLog() }
        Toggle("Launch at Login", isOn: Binding(
            get: { controller.launchAtLogin },
            set: { controller.setLaunchAtLogin($0) }))

        Divider()

        Button("Quit Edgekeeper") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var statusLine: String {
        guard controller.enabled else { return "Off. This Mac can sleep as usual." }
        switch controller.state {
        case .unknown:
            return "Waiting for Universal Control to connect or drop"
        case let .linked(since):
            return "Linked since \(Controller.clock.string(from: since))"
        case let .dropped(since):
            return "Dropped at \(Controller.clock.string(from: since)). Waiting before acting"
        case let .recovering(since, step):
            return "Down for \(Controller.duration(Date().timeIntervalSince(since))). \(step)"
        }
    }

    private var peerLine: String {
        guard let peer = controller.peer else { return "Other Mac: Edgekeeper not found yet" }
        guard peer.isReachable else {
            return "Other Mac: \(peer.name) not heard from since \(Controller.clock.string(from: peer.lastHeard))"
        }
        guard peer.enabled else { return "Other Mac: \(peer.name), Edgekeeper is off" }
        switch peer.linked {
        case true: return "Other Mac: \(peer.name), linked"
        case false: return "Other Mac: \(peer.name), dropped (network between Macs is fine)"
        default: return "Other Mac: \(peer.name), connected"
        }
    }
}
