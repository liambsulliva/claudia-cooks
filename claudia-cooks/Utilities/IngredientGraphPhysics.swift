//
//  IngredientGraphPhysics.swift
//  claudia-cooks
//

import CoreGraphics

//* springs every node back to its own place in the layout
enum IngredientGraphPhysics {
    struct DragTarget {
        let nodeID: String
        let point: CGPoint
    }

    private static let springRate: CGFloat = 14
    private static let springDamping: CGFloat = 0.78

    static func step(
        positions: [String: CGPoint],
        velocities: [String: CGVector],
        homes: [String: CGPoint],
        dragTarget: DragTarget?,
        deltaTime: CGFloat
    ) -> (positions: [String: CGPoint], velocities: [String: CGVector], isSettled: Bool) {
        var nextPositions = homes
        var nextVelocities: [String: CGVector] = [:]
        var isSettled = dragTarget == nil

        for (nodeID, home) in homes {
            if let dragTarget, dragTarget.nodeID == nodeID {
                nextPositions[nodeID] = dragTarget.point
                continue
            }
            guard let position = positions[nodeID] else {
                continue
            }

            let offset = CGVector(dx: position.x - home.x, dy: position.y - home.y)
            var velocity = velocities[nodeID, default: .zero]
            guard offset.length > 0.1 || velocity.length > 1 else {
                continue
            }

            let drag = 2 * springDamping * springRate
            velocity.dx += (-springRate * springRate * offset.dx - drag * velocity.dx) * deltaTime
            velocity.dy += (-springRate * springRate * offset.dy - drag * velocity.dy) * deltaTime
            nextPositions[nodeID] = CGPoint(x: position.x + velocity.dx * deltaTime, y: position.y + velocity.dy * deltaTime)
            nextVelocities[nodeID] = velocity
            isSettled = false
        }

        return (nextPositions, nextVelocities, isSettled)
    }

    static func clamp(_ point: CGPoint, radius: CGFloat, in size: CGSize) -> CGPoint {
        let horizontalMargin = radius + 36
        let topMargin = radius + 10
        let bottomMargin = radius + 34
        return CGPoint(
            x: min(max(point.x, horizontalMargin), max(horizontalMargin, size.width - horizontalMargin)),
            y: min(max(point.y, topMargin), max(topMargin, size.height - bottomMargin))
        )
    }
}

//* a honeycomb around the middle of the canvas, with a wedge for each group and each group's first node closest in
struct IngredientGraphLayout: Equatable {
    static let empty = IngredientGraphLayout(groups: [], center: nil, size: .zero)
    // the largest circle with its name under it, and the space around both
    static let cell = CGSize(width: 108, height: 98)
    static let labelWidth: CGFloat = 100
    // the summary and the category tags float over the top of the canvas
    private static let insets = (top: CGFloat(78), side: CGFloat(12), bottom: CGFloat(14))
    private static let labelRise: CGFloat = 9

    let positions: [String: CGPoint]
    //* how much the nodes shrink so a large library still fits the canvas
    let scale: CGFloat

    //* center is the node in the middle, which its own group keeps
    init(groups: [[String]], center: String?, size: CGSize) {
        let count = groups.reduce(0) { $0 + $1.count }
        let area = CGRect(
            x: Self.insets.side, y: Self.insets.top,
            width: max(size.width - Self.insets.side * 2, 1),
            height: max(size.height - Self.insets.top - Self.insets.bottom, 1)
        )
        let cells = Self.cells(count, in: area.size)
        guard let first = cells.first else {
            positions = [:]
            scale = 1
            return
        }

        let bounds = cells.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            .insetBy(dx: -Self.cell.width / 2, dy: -Self.cell.height / 2)
        let scale = min(1, area.width / bounds.width, area.height / bounds.height)
        self.scale = scale
        func place(_ cell: CGPoint) -> CGPoint {
            CGPoint(
                x: area.midX + (cell.x - bounds.midX) * scale,
                y: area.midY + (cell.y - bounds.midY - Self.labelRise) * scale
            )
        }

        // the cells go clockwise from the top, so a run of them is a wedge
        var ring = cells.dropFirst().sorted { (Self.turn($0), hypot($0.x, $0.y)) < (Self.turn($1), hypot($1.x, $1.y)) }[...]
        var places: [String: CGPoint] = [:]
        if let center { places[center] = place(first) }
        for group in groups {
            let nodes = group.filter { $0 != center }
            let wedge = ring.prefix(nodes.count).sorted { (hypot($0.x, $0.y), Self.turn($0)) < (hypot($1.x, $1.y), Self.turn($1)) }
            ring = ring.dropFirst(nodes.count)
            for (node, cell) in zip(nodes, wedge) {
                places[node] = place(cell)
            }
        }
        positions = places
    }

    //* the cells nearest the middle in the canvas's own proportions, the middle one first
    private static func cells(_ count: Int, in size: CGSize) -> [CGPoint] {
        guard count > 0 else { return [] }
        let reach = Int(Double(count).squareRoot().rounded(.up)) * 2 + 2
        func distance(_ point: CGPoint) -> CGFloat {
            hypot(point.x / size.width, point.y / size.height)
        }
        // rounded, since mirrored cells come out a hair apart
        func rank(_ point: CGPoint) -> (Int, Double) {
            (Int((distance(point) * 100_000).rounded()), turn(point))
        }

        return Array((-reach...reach).flatMap { row in
            (-reach...reach).map { column in
                CGPoint(
                    x: (CGFloat(column) + (row.isMultiple(of: 2) ? 0 : 0.5)) * cell.width,
                    y: CGFloat(row) * cell.height
                )
            }
        }
        .sorted { rank($0) < rank($1) }
        .prefix(count))
    }

    private static func turn(_ point: CGPoint) -> Double {
        let angle = atan2(Double(point.x), Double(-point.y))
        return angle < 0 ? angle + 2 * .pi : angle
    }
}

//* zoom and pan of the graph inside the canvas area nothing floats over
struct IngredientGraphViewport: Equatable {
    static let scaleRange: ClosedRange<CGFloat> = 0.45...3.2

    //* the canvas area the sidebar and toolbar leave clear, also the size of the space nodes move in
    let visible: CGRect
    private(set) var scale: CGFloat
    private(set) var offset = CGSize.zero

    init(visible: CGRect, scale: CGFloat = 1, offset: CGSize = .zero) {
        self.visible = visible
        self.scale = min(max(scale, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
        pan(to: offset)
    }

    func graphPoint(for canvasPoint: CGPoint) -> CGPoint {
        CGPoint(
            x: (canvasPoint.x - visible.minX - offset.width) / scale,
            y: (canvasPoint.y - visible.minY - offset.height) / scale
        )
    }

    func canvasPoint(for graphPoint: CGPoint) -> CGPoint {
        CGPoint(
            x: visible.minX + offset.width + graphPoint.x * scale,
            y: visible.minY + offset.height + graphPoint.y * scale
        )
    }

    //* zoomed out, the node space stays inside the visible area, and zoomed in it keeps covering it
    mutating func pan(to offset: CGSize) {
        let slack = CGSize(width: visible.width * (1 - scale), height: visible.height * (1 - scale))
        self.offset = CGSize(
            width: min(max(offset.width, min(0, slack.width)), max(0, slack.width)),
            height: min(max(offset.height, min(0, slack.height)), max(0, slack.height))
        )
    }

    mutating func zoom(by factor: CGFloat, at canvasPoint: CGPoint) {
        let anchor = graphPoint(for: canvasPoint)
        let zoomed = scale * min(max(factor, 0.2), 5)
        scale = min(max(zoomed, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
        pan(to: CGSize(
            width: canvasPoint.x - visible.minX - anchor.x * scale,
            height: canvasPoint.y - visible.minY - anchor.y * scale
        ))
    }

    //* brings a graph point toward the middle of the visible area, zooming in gently when zoomed out
    mutating func focus(on graphPoint: CGPoint, minimumScale: CGFloat = 1) {
        if scale < minimumScale {
            scale = min(max(minimumScale, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
        }
        pan(to: CGSize(
            width: visible.width / 2 - graphPoint.x * scale,
            height: visible.height / 2 - graphPoint.y * scale
        ))
    }

    //* where a node dragged to a canvas point may sit, inside both the visible area and the node space
    func dragPoint(for canvasPoint: CGPoint, radius: CGFloat) -> CGPoint {
        let reach = radius * scale
        let inView = CGPoint(
            x: min(max(canvasPoint.x, visible.minX + reach), max(visible.minX + reach, visible.maxX - reach)),
            y: min(max(canvasPoint.y, visible.minY + reach), max(visible.minY + reach, visible.maxY - reach))
        )
        return IngredientGraphPhysics.clamp(graphPoint(for: inView), radius: radius, in: visible.size)
    }

    //* how far node positions move to stay put on the canvas after the visible area moved
    func positionShift(from previous: CGRect) -> CGVector {
        CGVector(dx: (previous.minX - visible.minX) / scale, dy: (previous.minY - visible.minY) / scale)
    }
}

private extension CGVector {
    var length: CGFloat {
        hypot(dx, dy)
    }
}
