import SwiftUI

@main
struct EdgekeeperApp: App {
    @StateObject private var controller = Controller.shared

    init() {
        // `--show-panel-window` also shows the panel in an ordinary window, so it can be
        // screenshotted or checked without clicking the menu bar icon.
        // `--export-icons <directory>` writes every menu bar icon state to a PNG and quits.
        if let i = CommandLine.arguments.firstIndex(of: "--export-icons"), i + 1 < CommandLine.arguments.count {
            let directory = CommandLine.arguments[i + 1]
            DispatchQueue.main.async { StatusIcon.export(to: directory); exit(0) }
        }
        if CommandLine.arguments.contains("--show-panel-window") {
            DispatchQueue.main.async { PreviewWindow.show() }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(controller: controller)
        } label: {
            let kind = StatusIcon.kind(for: controller)
            let image = StatusIcon.image(kind)
            Image(nsImage: image)
                .renderingMode(image.isTemplate ? .template : .original)
                .accessibilityLabel(StatusIcon.accessibilityLabel(kind))
        }
        .menuBarExtraStyle(.window)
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
