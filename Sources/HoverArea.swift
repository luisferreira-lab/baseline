import AppKit
import SwiftUI

/// Avisa quando o mouse entra e sai, mesmo com outro app em foco (o onHover do SwiftUI não garante isso).
/// Informa também o retângulo ocupado na tela.
struct HoverArea: NSViewRepresentable {
    var cursor: NSCursor?
    /// Quando existe, a área também recebe o mouse: deslocamento horizontal desde o clique, ou nil ao soltar.
    var drag: ((CGFloat?) -> Void)?
    var doubleClick: (() -> Void)?
    let change: (Bool, NSRect) -> Void

    func makeNSView(context: Context) -> HoverView { HoverView() }

    func updateNSView(_ v: HoverView, context: Context) {
        v.change = change
        v.cursor = cursor
        v.drag = drag
        v.doubleClick = doubleClick
    }
}

final class HoverView: NSView {
    var change: ((Bool, NSRect) -> Void)?
    var cursor: NSCursor?
    var drag: ((CGFloat?) -> Void)?
    var doubleClick: (() -> Void)?
    private var pushed = false
    private var startX: CGFloat = 0

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    /// Sem `drag`, só observa: os cliques seguem para o conteúdo.
    override func hitTest(_ point: NSPoint) -> NSView? { drag == nil ? nil : super.hitTest(point) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { doubleClick?() }
        startX = event.locationInWindow.x
    }

    override func mouseDragged(with event: NSEvent) { drag?(event.locationInWindow.x - startX) }

    override func mouseUp(with event: NSEvent) { drag?(nil) }

    override func mouseEntered(with event: NSEvent) {
        if let cursor, !pushed { cursor.push(); pushed = true }
        change?(true, window?.convertToScreen(convert(bounds, to: nil)) ?? .zero)
    }

    override func mouseExited(with event: NSEvent) {
        release()
        change?(false, .zero)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { release() }
        super.viewWillMove(toWindow: newWindow)
    }

    private func release() {
        if pushed { NSCursor.pop(); pushed = false }
    }
}
