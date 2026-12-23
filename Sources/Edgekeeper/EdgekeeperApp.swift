import SwiftUI

@main
struct EdgekeeperApp: App {
    @StateObject private var controller = Controller.shared

    init() {
        // `--show-panel-window` also shows the panel in an ordinary window, so it can be
        // screenshotted or checked without clicking the menu bar icon.
        if CommandLine.arguments.contains("--show-panel-window") {
            DispatchQueue.main.async { PreviewWindow.show() }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(controller: controller)
        } label: {
            Image(systemName: Self.symbol(for: controller))
        }
        .menuBarExtraStyle(.window)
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

@MainActor
enum PreviewWindow {
    private static var window: NSWindow?

    static func show() {
        let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 300, height: 400),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Edgekeeper"
        w.contentView = NSHostingView(rootView: PanelView(controller: Controller.shared))
        w.setContentSize(w.contentView!.fittingSize)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }
}
