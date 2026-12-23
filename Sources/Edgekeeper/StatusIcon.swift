import AppKit

/// The menu bar icon: one monitor that tears along a jagged edge when the link drops.
enum StatusIcon {
    enum Kind: CaseIterable {
        /// One monitor, with marks at the top and bottom edges where the two Macs meet.
        case linked
        /// Torn into two halves along a jagged red edge.
        case dropped
        /// One red crack across the monitor while Edgekeeper restarts services.
        case recovering
        /// The whole monitor in dashes.
        case off
        /// Linked, but the other Mac's Edgekeeper can't be reached: the right half in dashes.
        case otherMacMissing
        /// Universal Control hasn't connected or dropped yet: a plain monitor.
        case waiting
    }

    @MainActor
    static func kind(for controller: Controller) -> Kind {
        kind(enabled: controller.enabled, state: controller.state, peer: controller.peer,
             turnedOnAt: controller.turnedOnAt, now: Date())
    }

    static func kind(enabled: Bool, state: LinkState, peer: PeerStatus?, turnedOnAt: Date, now: Date) -> Kind {
        guard enabled else { return .off }
        switch state {
        case .unknown: return .waiting
        case .dropped: return .dropped
        case .recovering: return .recovering
        case .linked:
            let reachable = peer?.isReachable(at: now) == true && peer?.enabled == true
            // Give the two copies 20 seconds after turning on to find each other.
            let stillLooking = peer == nil && now.timeIntervalSince(turnedOnAt) < 20
            return reachable || stillLooking ? .linked : .otherMacMissing
        }
    }

    static let size = NSSize(width: 22, height: 18)

    /// Monochrome states are template images, so macOS colors them to match the menu bar.
    /// The two down states use red, so they draw their other lines in the label color.
    static func image(_ kind: Kind) -> NSImage {
        let usesRed = kind == .dropped || kind == .recovering
        let image = NSImage(size: size, flipped: false) { rect in
            draw(kind, in: rect, foreground: usesRed ? .textColor : .black)
            return true
        }
        image.isTemplate = !usesRed
        image.accessibilityDescription = accessibilityLabel(kind)
        return image
    }

    static func accessibilityLabel(_ kind: Kind) -> String {
        switch kind {
        case .linked: return "Edgekeeper: linked"
        case .dropped: return "Edgekeeper: link dropped"
        case .recovering: return "Edgekeeper: recovering the link"
        case .off: return "Edgekeeper: off"
        case .otherMacMissing: return "Edgekeeper: linked, other Mac's Edgekeeper not found"
        case .waiting: return "Edgekeeper: waiting for Universal Control"
        }
    }

    // MARK: Drawing

    private static let screenWidth: CGFloat = 18
    private static let screenHeight: CGFloat = 11
    private static let dashes: [CGFloat] = [2.6, 1.8]

    private static func draw(_ kind: Kind, in rect: NSRect, foreground fg: NSColor) {
        let midX = rect.midX, midY = rect.midY
        let top = midY + 1 + screenHeight / 2, bottom = midY + 1 - screenHeight / 2
        let left = midX - screenWidth / 2, right = midX + screenWidth / 2
        let red = NSColor.systemRed

        func stroke(_ path: NSBezierPath, _ color: NSColor, _ width: CGFloat = 1.5, dashed: Bool = false) {
            path.lineWidth = width
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            if dashed { path.setLineDash(dashes, count: dashes.count, phase: 0) }
            color.setStroke()
            path.stroke()
        }

        func whole() -> NSBezierPath {
            NSBezierPath(roundedRect: NSRect(x: left, y: bottom, width: screenWidth, height: screenHeight), xRadius: 2, yRadius: 2)
        }

        func stand() {
            let p = NSBezierPath()
            p.move(to: NSPoint(x: midX, y: bottom)); p.line(to: NSPoint(x: midX, y: midY - 6.75))
            p.move(to: NSPoint(x: midX - 3.5, y: midY - 6.75)); p.line(to: NSPoint(x: midX + 3.5, y: midY - 6.75))
            stroke(p, fg)
        }

        /// Zigzag down the seam at `x`, top to bottom, with three teeth.
        func zigzag(_ x: CGFloat) -> [NSPoint] {
            (0...4).map { k in NSPoint(x: x + (k % 2 == 0 ? -1.9 : 1.9), y: top - (top - bottom) * CGFloat(k) / 4) }
        }

        /// The two halves of the screen, split along zigzags `gap` apart.
        func halves(gap: CGFloat) -> (left: NSBezierPath, right: NSBezierPath, leftSeam: NSBezierPath, rightSeam: NSBezierPath) {
            let lz = zigzag(midX - gap / 2), rz = zigzag(midX + gap / 2)
            let l = NSBezierPath(); l.move(to: NSPoint(x: left, y: bottom)); l.line(to: NSPoint(x: left, y: top))
            lz.forEach { l.line(to: $0) }; l.close()
            let r = NSBezierPath(); r.move(to: NSPoint(x: right, y: top)); r.line(to: NSPoint(x: right, y: bottom))
            rz.reversed().forEach { r.line(to: $0) }; r.close()
            let ls = NSBezierPath(); ls.move(to: lz[0]); lz.dropFirst().forEach { ls.line(to: $0) }
            let rs = NSBezierPath(); rs.move(to: rz[0]); rz.dropFirst().forEach { rs.line(to: $0) }
            return (l, r, ls, rs)
        }

        switch kind {
        case .linked:
            stroke(whole(), fg); stand()
            let marks = NSBezierPath()
            marks.move(to: NSPoint(x: midX, y: top)); marks.line(to: NSPoint(x: midX, y: top - 2.7))
            marks.move(to: NSPoint(x: midX, y: bottom)); marks.line(to: NSPoint(x: midX, y: bottom + 2.7))
            stroke(marks, fg, 1.6)
        case .waiting:
            stroke(whole(), fg); stand()
        case .off:
            stroke(whole(), fg, dashed: true); stand()
        case .otherMacMissing:
            let h = halves(gap: 0)
            stroke(h.left, fg); stroke(h.right, fg, dashed: true); stand()
        case .dropped:
            let h = halves(gap: 6)
            stroke(h.left, fg); stroke(h.right, fg)
            stroke(h.leftSeam, red, 1.8); stroke(h.rightSeam, red, 1.8)
            stand()
        case .recovering:
            let h = halves(gap: 0)
            stroke(h.left, fg); stroke(h.right, fg)
            // Cut the crack out of the outline with a clear stroke, then draw it in red.
            NSGraphicsContext.current?.compositingOperation = .clear
            stroke(h.leftSeam, .black, 3.4)
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            stroke(h.leftSeam, red, 1.6)
            stand()
        }
    }

    /// Writes every state on a dark and a light menu bar to `directory/icons.png`,
    /// for checking the drawings. Run with `--export-icons <directory>`.
    @MainActor
    static func export(to directory: String) {
        let kinds = Kind.allCases
        let cell = NSSize(width: 44, height: 24), scale: CGFloat = 4
        let total = NSSize(width: cell.width * CGFloat(kinds.count), height: cell.height * 2)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(total.width * scale), pixelsHigh: Int(total.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = total
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, dark) in [(1, true), (0, false)] {
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
            appearance.performAsCurrentDrawingAppearance {
                (dark ? NSColor.black : NSColor(white: 0.93, alpha: 1)).setFill()
                NSRect(x: 0, y: CGFloat(row) * cell.height, width: total.width, height: cell.height).fill()
                for (i, kind) in kinds.enumerated() {
                    let img = image(kind)
                    let origin = NSPoint(x: CGFloat(i) * cell.width + (cell.width - size.width) / 2,
                                         y: CGFloat(row) * cell.height + (cell.height - size.height) / 2)
                    let target = NSRect(origin: origin, size: size)
                    if img.isTemplate {
                        // Tint the template the way the menu bar would.
                        let tinted = NSImage(size: size, flipped: false) { r in
                            img.draw(in: r)
                            (dark ? NSColor.white : NSColor.black).set()
                            r.fill(using: .sourceAtop)
                            return true
                        }
                        tinted.draw(in: target)
                    } else {
                        img.draw(in: target)
                    }
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let url = URL(fileURLWithPath: directory).appendingPathComponent("icons.png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

