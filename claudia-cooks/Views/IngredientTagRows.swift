import Foundation

struct IngredientTagRows {
    static let spacing: CGFloat = 6
    static let baseWidth: CGFloat = 440

    let rows: [Range<Int>]
    let widths: [CGFloat]
    let width: CGFloat

    //* without a limit no tag is cut short, and two rows start where one passes oneRowWidth
    init(widths measured: [CGFloat], limit: CGFloat?, oneRowWidth: CGFloat = baseWidth) {
        // whole points keep float rounding from squeezing a row that fits exactly
        let ideal = measured.map { $0.rounded(.up) }

        func span(_ row: Range<Int>) -> CGFloat {
            ideal[row].reduce(0, +) + CGFloat(max(0, row.count - 1)) * Self.spacing
        }

        // the widest a tag in this row can be, infinite when every tag fits
        func cap(_ row: Range<Int>) -> CGFloat {
            guard let limit, span(row) > limit else { return .infinity }
            var remaining = max(0, limit - CGFloat(row.count - 1) * Self.spacing)
            var count = row.count
            for tag in ideal[row].sorted() {
                let share = remaining / CGFloat(count)
                if tag > share { return share }
                remaining -= tag
                count -= 1
            }
            return .infinity
        }

        if ideal.count < 2 || span(ideal.indices) <= limit ?? oneRowWidth {
            rows = [ideal.indices]
        } else {
            let splits = (1..<ideal.count).map { [0..<$0, $0..<ideal.count] }
            let ranked = splits.map { split in
                (split, cap: split.map(cap).min() ?? 0, width: split.map(span).max() ?? 0)
            }
            rows = ranked.max { ($0.cap, -$0.width) < ($1.cap, -$1.width) }?.0 ?? [ideal.indices]
        }

        var fitted = ideal
        for row in rows {
            let cap = cap(row)
            for index in row { fitted[index] = min(ideal[index], cap) }
        }
        widths = fitted
        width = min(rows.map(span).max() ?? 0, limit ?? .infinity)
    }
}
