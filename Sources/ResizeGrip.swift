import AppKit
import SwiftUI

extension BarItem {
    /// Pontos a mais além da largura normal, definidos arrastando o canto.
    var extra: CGFloat { max(0, CGFloat(Double(options["extra"] ?? "") ?? 0)) }
}

/// Alça no canto direito do widget. Arrastar alarga ou estreita; dois cliques voltam ao tamanho normal.
struct ResizeGrip: View {
    let item: BarItem
    let most: CGFloat
    let store: BarStore
    let metrics: BarMetrics
    @State private var hovering = false
    @State private var drag: (start: CGFloat, limit: CGFloat)?

    var body: some View {
        Capsule().fill(.white.opacity(hovering || drag != nil ? 0.9 : 0.25))
            .frame(width: 2.5, height: hovering || drag != nil ? 20 : 12)
            .frame(width: 9, height: BarMetrics.tile)
            .overlay(HoverArea(cursor: .resizeLeftRight, drag: pull,
                               doubleClick: { store.set(item.id, option: "extra", to: "0") }) { inside, _ in hovering = inside })
            .help(tr("Arraste para mostrar mais. Dois cliques: tamanho normal.", "Drag to show more. Double-click: normal size."))
            .accessibilityLabel(tr("Largura do widget", "Widget width"))
    }

    private func pull(_ moved: CGFloat?) {
        guard let moved else {
            drag = nil
            metrics.resizing = false
            return
        }
        let d = drag ?? (item.extra, Self.limit(from: item.extra, most: most, room: metrics.room))
        drag = d
        metrics.resizing = true
        let value = String(Int(min(max(0, d.start + moved / metrics.scale), d.limit) / 2) * 2)
        if item.options["extra"] != value { store.set(item.id, option: "extra", to: value) }
    }

    /// Cresce até o máximo do widget ou até acabar o espaço da barra.
    static func limit(from start: CGFloat, most: CGFloat, room: CGFloat) -> CGFloat {
        max(start, min(most, start + max(0, room)))
    }
}
