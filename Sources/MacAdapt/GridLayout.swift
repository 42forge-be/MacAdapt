import CoreGraphics

/// Arrow-key directions inside the switcher.
enum SwitcherMove {
    case left, right, up, down
}

/// Where each window card goes in the preview grid.
///
/// Every card is as tall as the others but as wide as its window's shape
/// dictates, so a wide browser and a narrow chat window stay recognisable.
/// Cards flow into rows; the rows are then evened out so the last one isn't
/// left with a single straggler.
struct GridLayout: Equatable {
    static let cardPadding: CGFloat = 8
    static let labelGap: CGFloat = 6
    static let labelHeight: CGFloat = 20
    static let gap: CGFloat = 2
    static let outer: CGFloat = 14
    /// Breathing room between the last row and the footer line.
    static let bottomGap: CGFloat = 8
    static let footerHeight: CGFloat = 46
    static let minimumWidth: CGFloat = 560

    /// Candidate picture heights, largest first. The first that lets every
    /// window fit on screen without scrolling wins.
    private static let heights: [CGFloat] = [176, 150, 128, 108, 92, 78]

    let thumbHeight: CGFloat
    /// Item indexes, row by row.
    let rows: [[Int]]
    /// Picture width per item index.
    let thumbWidths: [CGFloat]
    let panelSize: CGSize
    /// Height of the visible grid area; smaller than the content when it scrolls.
    let gridHeight: CGFloat

    var cellHeight: CGFloat {
        Self.cardPadding * 2 + thumbHeight + Self.labelGap + Self.labelHeight
    }

    func cellWidth(_ index: Int) -> CGFloat {
        thumbWidths[index] + Self.cardPadding * 2
    }

    static func make(aspects: [CGFloat], area: CGSize) -> GridLayout {
        let maxRowWidth = area.width * 0.9 - outer * 2
        let maxGridHeight = area.height * 0.86 - footerHeight - outer - bottomGap

        var chosen: (height: CGFloat, widths: [CGFloat], rows: [[Int]], gridHeight: CGFloat)?
        for height in heights {
            // Clamp extreme shapes so a sliver of a window still gets a usable card.
            let widths = aspects.map { min(max($0 * height, height * 0.85), height * 1.9) }
            let cells = widths.map { $0 + cardPadding * 2 }
            let rows = pack(cells, limit: maxRowWidth)
            let cell = cardPadding * 2 + height + labelGap + labelHeight
            let gridHeight = CGFloat(rows.count) * cell + CGFloat(max(rows.count - 1, 0)) * gap
            chosen = (height, widths, rows, gridHeight)
            if gridHeight <= maxGridHeight { break }
        }
        guard let chosen else {
            return GridLayout(thumbHeight: heights[0], rows: [], thumbWidths: [], panelSize: CGSize(width: minimumWidth, height: 200), gridHeight: 0)
        }

        // Even the rows out: the narrowest width that still needs no extra row.
        let cells = chosen.widths.map { $0 + cardPadding * 2 }
        var low = cells.max() ?? 0, high = maxRowWidth
        var balanced = chosen.rows
        for _ in 0..<14 where high - low > 1 {
            let middle = (low + high) / 2
            let attempt = pack(cells, limit: middle)
            if attempt.count <= chosen.rows.count {
                balanced = attempt
                high = middle
            } else {
                low = middle
            }
        }

        let widest = balanced.map { rowWidth($0, cells: cells) }.max() ?? 0
        let visibleGrid = min(chosen.gridHeight, maxGridHeight)
        return GridLayout(
            thumbHeight: chosen.height,
            rows: balanced,
            thumbWidths: chosen.widths,
            panelSize: CGSize(width: max(widest + outer * 2, minimumWidth), height: outer + visibleGrid + bottomGap + footerHeight),
            gridHeight: visibleGrid
        )
    }

    /// The card to land on when moving from `current` in a direction.
    func target(from current: Int, move: SwitcherMove, count: Int) -> Int? {
        guard count > 0 else { return nil }
        switch move {
        case .left: return (current - 1 + count) % count
        case .right: return (current + 1) % count
        case .up, .down:
            guard rows.count > 1, let row = rows.firstIndex(where: { $0.contains(current) }) else { return current }
            let next = (row + (move == .down ? 1 : -1) + rows.count) % rows.count
            let x = centerX(of: current)
            // The card most directly above or below.
            return rows[next].min { abs(centerX(of: $0) - x) < abs(centerX(of: $1) - x) }
        }
    }

    /// Horizontal centre of a card, measured from the middle of its (centred) row.
    private func centerX(of index: Int) -> CGFloat {
        guard let row = rows.first(where: { $0.contains(index) }) else { return 0 }
        let cells = thumbWidths.map { $0 + Self.cardPadding * 2 }
        var x = -Self.rowWidth(row, cells: cells) / 2
        for item in row {
            if item == index { return x + cells[item] / 2 }
            x += cells[item] + Self.gap
        }
        return 0
    }

    private static func rowWidth(_ row: [Int], cells: [CGFloat]) -> CGFloat {
        row.reduce(0) { $0 + cells[$1] } + CGFloat(max(row.count - 1, 0)) * gap
    }

    /// Fills rows left to right, starting a new one when the next card won't fit.
    private static func pack(_ cells: [CGFloat], limit: CGFloat) -> [[Int]] {
        var rows: [[Int]] = []
        var row: [Int] = []
        var width: CGFloat = 0
        for (index, cell) in cells.enumerated() {
            let needed = row.isEmpty ? cell : width + gap + cell
            if !row.isEmpty, needed > limit {
                rows.append(row)
                row = [index]
                width = cell
            } else {
                row.append(index)
                width = needed
            }
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }
}
