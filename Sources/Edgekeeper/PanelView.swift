import AppKit
import SwiftUI

/// The panel that opens from the menu bar icon: the on/off switch, the current status,
/// today's connection timeline, and the actions.
struct PanelView: View {
    @ObservedObject var controller: Controller
    @State private var optionHeld = NSEvent.modifierFlags.contains(.option)
    @State private var flagsMonitor: Any?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 12) {
                header
                StatusRow(controller: controller, now: context.date)
                if controller.enabled {
                    TodayChart(controller: controller, now: context.date)
                }
                actions
            }
            .padding(14)
            .frame(width: 300)
        }
        .onAppear {
            flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
                optionHeld = event.modifierFlags.contains(.option)
                return event
            }
        }
        .onDisappear {
            if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
            flagsMonitor = nil
        }
    }

    private var header: some View {
        HStack {
            Text("Edgekeeper").font(.system(size: 13, weight: .semibold))
            Spacer()
            Toggle("Keep linked", isOn: Binding(get: { controller.enabled }, set: { controller.setEnabled($0) }))
                .toggleStyle(.switch)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                controller.restartUniversalControlOrDiscovery(optionHeld: optionHeld)
            } label: {
                Label(optionHeld ? "Restart Universal Control" : "Reconnect Now",
                      systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .help(optionHeld
                  ? "Restart Universal Control on this Mac"
                  : "Restart the discovery services on both Macs. Hold Option to restart Universal Control instead.")
            .padding(.bottom, 8)

            Divider().padding(.bottom, 4)
            PanelRow(title: "Open Log") { controller.openLog() }
            PanelRow(title: "Launch at Login", checked: controller.launchAtLogin) {
                controller.setLaunchAtLogin(!controller.launchAtLogin)
            }
            Divider().padding(.vertical, 4)
            PanelRow(title: "Quit Edgekeeper", shortcut: "⌘Q") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

// MARK: Status

struct StatusRow: View {
    @ObservedObject var controller: Controller
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Circle().fill(color).frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 16, weight: .semibold))
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            if controller.enabled { OtherMacPill(controller: controller) }
        }
    }

    private var color: Color {
        guard controller.enabled else { return Palette.noData }
        switch controller.state {
        case .linked: return Palette.linked
        case .dropped, .recovering: return Palette.down
        case .unknown: return Palette.noData
        }
    }

    private var title: String {
        guard controller.enabled else { return "Off" }
        switch controller.state {
        case .linked: return "Linked"
        case let .dropped(since), let .recovering(since, _): return "Down \(Controller.duration(now.timeIntervalSince(since)))"
        case .unknown: return "Waiting"
        }
    }

    private var subtitle: String {
        guard controller.enabled else { return "This Mac can sleep as usual" }
        switch controller.state {
        case let .linked(since): return "for \(Controller.duration(now.timeIntervalSince(since)))"
        case .dropped: return "Waiting \(Int(Controller.gracePeriod))s before restarting"
        case let .recovering(_, step): return step
        case .unknown: return "For Universal Control to connect or drop"
        }
    }
}

struct OtherMacPill: View {
    @ObservedObject var controller: Controller

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "laptopcomputer")
            Text(label)
            Circle().fill(reachable ? Palette.linked : Palette.noData).frame(width: 6, height: 6)
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(Color.primary.opacity(0.05)))
        .help(help)
    }

    private var reachable: Bool { controller.peer?.isReachable == true && controller.peer?.enabled == true }

    private var label: String {
        guard let peer = controller.peer else { return "Other Mac: Edgekeeper not found" }
        if !peer.isReachable { return "\(peer.name): not heard from" }
        if !peer.enabled { return "\(peer.name): Edgekeeper off" }
        return peer.name
    }

    private var help: String {
        if let problem = controller.peerProblem { return problem }
        return reachable
            ? "Edgekeeper on the other Mac is running and reachable over the network"
            : "Start Edgekeeper on the other Mac and allow Local Network access"
    }
}

// MARK: Today's timeline

struct TodayChart: View {
    @ObservedObject var controller: Controller
    let now: Date

    var body: some View {
        let spans = controller.dropsToday(now: now)
        let total = spans.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
        let longest = spans.map { $0.end.timeIntervalSince($0.start) }.max() ?? 0
        VStack(alignment: .leading, spacing: 5) {
            Text("TODAY").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            TimelineBar(spans: spans, historyStart: controller.historyStart, now: now)
                .frame(height: 22 + TimelineBar.top + TimelineBar.bottom)
            Legend(items: [(Palette.linked, "Linked"), (Palette.down, "Down"), (Palette.noData, "No data")])
            Text(spans.isEmpty
                 ? "No drops today"
                 : "\(spans.count) \(spans.count == 1 ? "drop" : "drops") · down \(Controller.duration(total)) · longest \(Controller.duration(longest))")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

struct TimelineBar: View {
    let spans: [(start: Date, end: Date)]
    let historyStart: Date?
    let now: Date

    /// Room above the bar for the Now label, and below it for the hour labels.
    static let top: CGFloat = 14
    static let bottom: CGFloat = 16

    var body: some View {
        Canvas { ctx, canvasSize in
            ctx.translateBy(x: 0, y: Self.top)
            let size = CGSize(width: canvasSize.width, height: canvasSize.height - Self.top - Self.bottom)
            let dayStart = Calendar.current.startOfDay(for: now)
            func x(_ d: Date) -> CGFloat {
                CGFloat(min(max(d.timeIntervalSince(dayStart), 0), 86400) / 86400) * size.width
            }
            let full = CGRect(origin: .zero, size: size)
            ctx.stroke(Path(roundedRect: full.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 3),
                       with: .color(.secondary.opacity(0.4)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            let known = max(historyStart ?? now, dayStart)
            ctx.fill(Path(CGRect(x: 0, y: 0, width: x(known), height: size.height)), with: .color(Palette.noData))
            ctx.fill(Path(CGRect(x: x(known), y: 0, width: max(0, x(now) - x(known)), height: size.height)),
                     with: .color(Palette.linked))
            for span in spans {
                let w = max(0.5, x(span.end) - x(span.start))
                ctx.fill(Path(CGRect(x: x(span.start), y: 0, width: w, height: size.height)), with: .color(Palette.down))
            }
            var nowLine = Path()
            nowLine.move(to: CGPoint(x: x(now), y: -3))
            nowLine.addLine(to: CGPoint(x: x(now), y: size.height + 3))
            ctx.stroke(nowLine, with: .color(.primary), lineWidth: 1.5)
            ctx.draw(Text("Now").font(.system(size: 10, weight: .semibold)).foregroundColor(.primary),
                     at: CGPoint(x: x(now), y: -5), anchor: .bottom)
            for h in [0, 6, 12, 18, 24] {
                let px = CGFloat(h) / 24 * size.width
                ctx.draw(Text(String(format: "%02d", h)).font(.system(size: 10)).foregroundColor(.secondary),
                         at: CGPoint(x: px, y: size.height + 4),
                         anchor: h == 0 ? .topLeading : (h == 24 ? .topTrailing : .top))
            }
        }
    }
}

struct Legend: View {
    let items: [(Color, String)]

    var body: some View {
        HStack(spacing: 9) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2).fill(item.0).frame(width: 8, height: 8)
                    Text(item.1)
                }
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
    }
}

// MARK: Rows and colors

/// A menu-style row inside the panel, highlighted on hover like a menu item.
struct PanelRow: View {
    let title: String
    var checked: Bool? = nil
    var shortcut: String? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(checked == true ? 1 : 0)
                Text(title)
                Spacer()
                if let shortcut { Text(shortcut).foregroundStyle(.secondary) }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 4)
            .frame(height: 24)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.primary.opacity(0.08) : .clear))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

enum Palette {
    static let linked = Color(red: 0.20, green: 0.70, blue: 0.35)
    static let down = Color(red: 0.90, green: 0.27, blue: 0.25)
    static let noData = Color.secondary.opacity(0.3)
}
