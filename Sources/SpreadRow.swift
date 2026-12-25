import SwiftUI

/// Uma linha única que se espalha de ponta a ponta: a sobra de espaço vai para os intervalos.
struct SpreadRow: Layout {
    var spacing: CGFloat = 4
    let minWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, sizes.count - 1))
        return CGSize(width: max(width, minWidth), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let used = sizes.map(\.width).reduce(0, +)
        let gap = max(spacing, (bounds.width - used) / CGFloat(max(1, sizes.count - 1)))
        var x = bounds.minX
        for (view, s) in zip(subviews, sizes) {
            view.place(at: CGPoint(x: x, y: bounds.midY - s.height / 2), proposal: ProposedViewSize(s))
            x += s.width + gap
        }
    }
}
