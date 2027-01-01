import SwiftUI

/// Lays its children out in a row, and starts a new row when the next child does not fit.
/// Each child keeps its own size, so a narrow place moves a button down and never squeezes it.
struct WrappingRow: Layout {
    /// Where a row that is not full sits.
    enum Alignment {
        case leading
        case center
        case trailing
    }

    /// One row: which children it holds, and its size.
    struct Row: Equatable {
        var children: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8
    var alignment: Alignment = .leading

    /// Breaks children of these sizes into rows no wider than `maxWidth`.
    /// A child wider than `maxWidth` gets a row of its own.
    static func rows(of sizes: [CGSize], within maxWidth: CGFloat, spacing: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (child, size) in sizes.enumerated() {
            let widthWithChild = row.children.isEmpty ? size.width : row.width + spacing + size.width
            if !row.children.isEmpty, widthWithChild > maxWidth {
                rows.append(row)
                row = Row(children: [child], width: size.width, height: size.height)
            } else {
                row.children.append(child)
                row.width = widthWithChild
                row.height = max(row.height, size.height)
            }
        }
        if !row.children.isEmpty { rows.append(row) }
        return rows
    }

    private func rows(of subviews: Subviews, within maxWidth: CGFloat) -> (sizes: [CGSize], rows: [Row]) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return (sizes, Self.rows(of: sizes, within: maxWidth, spacing: spacing))
    }

    /// Takes the whole offered width, so that `alignment` has room to work in.
    /// With no width offered it is as wide as its one row.
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let offered = proposal.width ?? .infinity
        let rows = rows(of: subviews, within: offered).rows
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: offered.isFinite ? offered : rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (sizes, rows) = rows(of: subviews, within: bounds.width)
        var y = bounds.minY
        for row in rows {
            let spare = max(bounds.width - row.width, 0)
            var x = bounds.minX
            switch alignment {
            case .leading: break
            case .center: x += spare / 2
            case .trailing: x += spare
            }
            for child in row.children {
                let size = sizes[child]
                subviews[child].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }
}
