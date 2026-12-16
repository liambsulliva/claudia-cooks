//
//  IngredientGraphPhysics.swift
//  claudia-cooks
//

import CoreGraphics

//* moves the nodes with springs along the edges, contacts and air drag, and an anchor brings each one back to its place in the layout
struct IngredientGraphPhysics {
    private struct Node {
        let home: CGPoint
        let radius: CGFloat
        let walls: CGRect
        // the weight of all its edges, so a busy node takes the average pull and stays stable
        var edgeWeight: CGFloat = 0
    }

    private struct Edge {
        let source: Int
        let target: Int
        let restLength: CGFloat
        let weight: CGFloat
    }

    private static let anchorSpring: CGFloat = 90
    private static let edgeSpring: CGFloat = 60
    private static let heldEdgeSpring: CGFloat = 55
    // past this many links a held node pulls each one less, so it can't drag a large library into a heap
    private static let heldEdgeLimit: CGFloat = 20
    private static let airDrag: CGFloat = 8
    private static let speedLimit: CGFloat = 1_400
    private static let wallRestitution: CGFloat = 0.08
    private static let collisionPadding: CGFloat = 12
    private static let collisionPasses = 16
    private static let contactSlip: CGFloat = 0.3
    private static let gatherAmount: CGFloat = 0.16
    private static let restDistance: CGFloat = 0.1
    private static let restSpeed: CGFloat = 1
    // seconds until only the anchors act, so nodes caught on each other still get home
    private static let untanglingDelay: CGFloat = 2.5

    //* how much the layout shrank the nodes
    let scale: CGFloat
    private(set) var isSettled = false

    private let ids: [String]
    private let indices: [String: Int]
    private let nodes: [Node]
    private let edges: [Edge]
    private var points: [CGPoint]
    private var velocities: [CGVector]
    private var heldIndex: Int?
    private var looseTime: CGFloat = 0
    private var stillTime: CGFloat = 0

    //* puts every node in its place, or leaves the ones "previous" already has where they are
    init(graph: IngredientGraphData = .empty, size: CGSize = .zero, keeping previous: IngredientGraphPhysics? = nil) {
        let layout = graph.layout(in: size)
        let radii = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, graph.radius(for: $0) * layout.scale) })
        // a fixed order makes every run add up the same way
        let ids = radii.keys.sorted()
        let indices = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
        var nodes = ids.map { id in
            let home = layout.positions[id] ?? .zero
            let radius = radii[id] ?? 0
            let room = Self.room(radius: radius, in: size)
            return Node(home: home, radius: radius, walls: room.union(CGRect(origin: home, size: .zero)))
        }
        edges = graph.edges.compactMap { edge in
            guard let source = indices[edge.sourceID], let target = indices[edge.targetID] else { return nil }
            let weight = min(1 + CGFloat(edge.recipeCount - 1) * 0.25, 2)
            nodes[source].edgeWeight += weight
            nodes[target].edgeWeight += weight
            return Edge(
                source: source, target: target,
                restLength: (nodes[target].home - nodes[source].home).length, weight: weight
            )
        }

        scale = layout.scale
        self.ids = ids
        self.indices = indices
        self.nodes = nodes
        points = zip(ids, nodes).map { previous?.position(of: $0) ?? $1.home }
        velocities = ids.map { id in previous?.indices[id].flatMap { previous?.velocities[$0] } ?? .zero }
        heldIndex = previous?.heldIndex.flatMap { previous?.ids[$0] }.flatMap { indices[$0] }
    }

    var positions: [String: CGPoint] {
        Dictionary(uniqueKeysWithValues: zip(ids, points))
    }

    func position(of nodeID: String) -> CGPoint? {
        indices[nodeID].map { points[$0] }
    }

    func home(of nodeID: String) -> CGPoint? {
        indices[nodeID].map { nodes[$0].home }
    }

    //* pulls the nodes a little toward the middle, so the graph springs open
    mutating func gather() {
        guard let first = nodes.first else { return }
        let bounds = nodes.reduce(CGRect(origin: first.home, size: .zero)) { $0.union(CGRect(origin: $1.home, size: .zero)) }
        points = nodes.map { node in
            CGPoint(
                x: node.home.x + (bounds.midX - node.home.x) * Self.gatherAmount,
                y: node.home.y + (bounds.midY - node.home.y) * Self.gatherAmount
            )
        }
        wake()
    }

    mutating func shift(by offset: CGVector) {
        points = points.map { $0 + offset }
        wake()
    }

    //* pins a node to a point until it is released
    mutating func hold(_ nodeID: String, at point: CGPoint) {
        guard let index = indices[nodeID] else { return }
        heldIndex = index
        points[index] = point
        velocities[index] = .zero
        wake()
    }

    mutating func release() {
        heldIndex = nil
        wake()
    }

    //* puts every node but the held one in its place at once
    mutating func settle() {
        for index in nodes.indices where index != heldIndex {
            points[index] = nodes[index].home
        }
        velocities = velocities.map { _ in .zero }
        isSettled = true
    }

    mutating func step(deltaTime: CGFloat) {
        guard !isSettled else { return }
        looseTime = heldIndex == nil ? looseTime + deltaTime : 0
        let isUntangling = looseTime > Self.untanglingDelay
        let previousPoints = points

        let accelerations = accelerations(includingEdges: !isUntangling)
        let damping = exp(-Self.airDrag * deltaTime)
        for index in nodes.indices where index != heldIndex {
            let velocity = (velocities[index] + accelerations[index] * deltaTime) * damping
            velocities[index] = velocity.limited(to: Self.speedLimit)
            points[index] = points[index] + velocities[index] * deltaTime
            keepInsideWalls(index)
        }
        if !isUntangling {
            separateNodes()
        }

        let isStill = nodes.indices.allSatisfy { (points[$0] - previousPoints[$0]).length < Self.restDistance / 4 }
        stillTime = isStill ? stillTime + deltaTime : 0
        if heldIndex != nil {
            isSettled = stillTime > 0.25
        } else if nodes.indices.allSatisfy({ index in
            (points[index] - nodes[index].home).length < Self.restDistance && velocities[index].length < Self.restSpeed
        }) {
            settle()
        }
    }

    private mutating func wake() {
        isSettled = false
        looseTime = 0
        stillTime = 0
    }

    private func accelerations(includingEdges: Bool) -> [CGVector] {
        var result = nodes.indices.map { (nodes[$0].home - points[$0]) * Self.anchorSpring }
        guard includingEdges else { return result }

        let heldWeight = heldIndex.map { nodes[$0].edgeWeight } ?? 0
        let heldSpring = Self.heldEdgeSpring * min(1, (Self.heldEdgeLimit / max(heldWeight, 1)).squareRoot())
        for edge in edges {
            let delta = points[edge.target] - points[edge.source]
            let distance = delta.length
            guard distance > 0.001 else { continue }

            let pull = delta * ((distance - edge.restLength) / distance * edge.weight)
            // a held node doesn't give way, so its neighbours feel the whole pull
            result[edge.source] += pull * (edge.target == heldIndex ? heldSpring : Self.edgeSpring / nodes[edge.source].edgeWeight)
            result[edge.target] -= pull * (edge.source == heldIndex ? heldSpring : Self.edgeSpring / nodes[edge.target].edgeWeight)
        }
        return result
    }

    private mutating func keepInsideWalls(_ index: Int) {
        let walls = nodes[index].walls
        let point = points[index]
        let inside = CGPoint(
            x: min(max(point.x, walls.minX), walls.maxX),
            y: min(max(point.y, walls.minY), walls.maxY)
        )
        points[index] = inside
        if inside.x != point.x { velocities[index].dx *= -Self.wallRestitution }
        if inside.y != point.y { velocities[index].dy *= -Self.wallRestitution }
    }

    //* pushes apart nodes that touch, the smaller one further
    private mutating func separateNodes() {
        let pairs = nearbyPairs()
        // a node far from home weighs more, so it gets past the ones already in place
        let mobilities = nodes.indices.map { index in
            index == heldIndex ? 0 : 1 / (nodes[index].radius * (nodes[index].radius + (points[index] - nodes[index].home).length))
        }
        for _ in 0..<Self.collisionPasses {
            var hasContact = false
            for (left, right) in pairs {
                let reach = nodes[left].radius + nodes[right].radius + Self.collisionPadding * scale
                var delta = points[right] - points[left]
                if delta.length < 0.001 {
                    delta = CGVector(dx: cos(CGFloat(left + right)), dy: sin(CGFloat(left + right))) * 0.001
                }
                let distance = delta.length
                guard reach - distance > 0.01 else { continue }

                hasContact = true
                let normal = delta * (1 / distance)
                let leftShare = mobilities[left] / (mobilities[left] + mobilities[right])
                let rightShare = 1 - leftShare
                let approach = min((velocities[right] - velocities[left]).dot(normal), 0)

                // a slight turn lets two nodes that meet head-on slide around each other
                let push = (normal + CGVector(dx: -normal.dy, dy: normal.dx) * Self.contactSlip) * (reach - distance)
                points[left] = points[left] + push * -leftShare
                points[right] = points[right] + push * rightShare
                velocities[left] += normal * (approach * leftShare)
                velocities[right] -= normal * (approach * rightShare)
                if left != heldIndex { keepInsideWalls(left) }
                if right != heldIndex { keepInsideWalls(right) }
            }
            guard hasContact else { return }
        }
    }

    //* returns the pairs close enough to touch, from a sweep across the canvas
    private func nearbyPairs() -> [(Int, Int)] {
        let order = nodes.indices.sorted { (points[$0].x, $0) < (points[$1].x, $1) }
        let reach = (nodes.map(\.radius).max() ?? 0) * 2 + Self.collisionPadding * scale * 3
        var pairs: [(Int, Int)] = []
        for (offset, left) in order.enumerated() {
            for right in order[(offset + 1)...] {
                guard points[right].x - points[left].x < reach else { break }
                if abs(points[right].y - points[left].y) < reach { pairs.append((left, right)) }
            }
        }
        return pairs
    }

    static func clamp(_ point: CGPoint, radius: CGFloat, in size: CGSize) -> CGPoint {
        let room = room(radius: radius, in: size)
        return CGPoint(x: min(max(point.x, room.minX), room.maxX), y: min(max(point.y, room.minY), room.maxY))
    }

    //* where the middle of a node may go, with space for its name at the sides and below
    private static func room(radius: CGFloat, in size: CGSize) -> CGRect {
        CGRect(
            x: radius + 36,
            y: radius + 10,
            width: max(size.width - (radius + 36) * 2, 0),
            height: max(size.height - radius * 2 - 44, 0)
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

private extension CGPoint {
    static func - (lhs: CGPoint, rhs: CGPoint) -> CGVector {
        CGVector(dx: lhs.x - rhs.x, dy: lhs.y - rhs.y)
    }

    static func + (lhs: CGPoint, rhs: CGVector) -> CGPoint {
        CGPoint(x: lhs.x + rhs.dx, y: lhs.y + rhs.dy)
    }
}

private extension CGVector {
    var length: CGFloat {
        hypot(dx, dy)
    }

    func dot(_ other: CGVector) -> CGFloat {
        dx * other.dx + dy * other.dy
    }

    func limited(to limit: CGFloat) -> CGVector {
        length > limit ? self * (limit / length) : self
    }

    static func + (lhs: CGVector, rhs: CGVector) -> CGVector {
        CGVector(dx: lhs.dx + rhs.dx, dy: lhs.dy + rhs.dy)
    }

    static func - (lhs: CGVector, rhs: CGVector) -> CGVector {
        CGVector(dx: lhs.dx - rhs.dx, dy: lhs.dy - rhs.dy)
    }

    static func * (lhs: CGVector, rhs: CGFloat) -> CGVector {
        CGVector(dx: lhs.dx * rhs, dy: lhs.dy * rhs)
    }

    static func += (lhs: inout CGVector, rhs: CGVector) {
        lhs = lhs + rhs
    }

    static func -= (lhs: inout CGVector, rhs: CGVector) {
        lhs = lhs - rhs
    }
}
