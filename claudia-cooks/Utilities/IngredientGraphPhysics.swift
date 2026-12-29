import CoreGraphics
import Foundation

struct IngredientGraphPhysics {
    static let labelWidth: CGFloat = 100
    // soft enough for a neighbor to start moving without a jolt
    private static let contactSpring: CGFloat = 200
    private static let easing: CGFloat = 45
    private static let damping: CGFloat = 14

    private struct Random: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9e3779b97f4a7c15
            var value = state
            value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
            value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
            return value ^ (value >> 31)
        }

        mutating func unit() -> CGFloat {
            CGFloat(next() >> 11) / 9_007_199_254_740_992
        }
    }

    private struct Node {
        let charge: CGFloat
        let reach: CGFloat
        let walls: CGRect
        var degree: CGFloat = 0
    }

    private struct Edge {
        let source: Int
        let target: Int
        let length: CGFloat
        let weight: CGFloat
    }

    let scale: CGFloat
    private(set) var isSettled: Bool
    private let ids: [String]
    private let indices: [String: Int]
    private let nodes: [Node]
    private let edges: [Edge]
    private let center: CGPoint
    private var random: Random
    private var points: [CGPoint]
    private var velocities: [CGVector]
    private var heldIndex: Int?
    //* the node held last, whose links pull the same after it is let go
    private var pullingIndex: Int?
    private var elapsed: CGFloat = 0
    private var duration: CGFloat
    private var spreading: Bool

    init(
        graph: IngredientGraphData = .empty, size: CGSize = .zero,
        keeping previous: IngredientGraphPhysics? = nil,
        seed: UInt64 = .random(in: .min ... .max)
    ) {
        let sorted = graph.nodes.sorted { $0.id < $1.id }
        let ids = sorted.map(\.id)
        let indices = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
        let width = max(1, size.width - 24)
        let height = max(1, size.height - 92)
        let scale = min(1, width / 120, height / 112, sqrt(width * height / (18_500 * CGFloat(max(1, ids.count)))))
        let center = CGPoint(x: size.width / 2, y: 78 + height / 2 - 10 * scale)
        var rng = previous?.random ?? Random(state: seed)
        var points: [CGPoint] = []
        var velocities: [CGVector] = []
        var nodes: [Node] = []
        let spread = sqrt(CGFloat(ids.count)) * 42 * scale
        for item in sorted {
            let prior = previous?.indices[item.id]
            let charge = prior.flatMap { previous?.nodes[$0].charge } ?? (0.7 + rng.unit() * 0.65)
            let radius = graph.radius(for: item)
            let reach = max(52, (hypot(50, radius + 20) + radius + 6) / 2) * scale
            let inset = (charge - 0.7) * 28 * scale
            let walls = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
                .insetBy(dx: min(width / 2, 51 * scale + inset), dy: min(height / 2, 48 * scale + inset))
            nodes.append(Node(charge: charge, reach: reach, walls: walls))
            if let prior, let previous {
                points.append(previous.points[prior])
                velocities.append(previous.velocities[prior])
            } else if let previous, let origin = previous.origin(of: item) {
                // the kinds of a food burst out of its node, and go back into the middle of them
                let angle = rng.unit() * 2 * .pi
                let direction = CGVector(dx: cos(angle), dy: sin(angle))
                points.append(Self.inside(origin + direction * (8 * scale), walls))
                velocities.append(direction * (item.baseID == nil ? 0 : 420 * scale))
            } else {
                let angle = rng.unit() * 2 * .pi
                let distance = sqrt(rng.unit()) * spread
                let direction = CGVector(dx: cos(angle), dy: sin(angle))
                points.append(center + direction * distance)
                velocities.append(direction * (charge * 140 * scale))
            }
        }
        edges = graph.edges.compactMap { edge in
            guard let a = indices[edge.sourceID], let b = indices[edge.targetID] else { return nil }
            let doublings = log2(CGFloat(max(1, edge.recipeCount)))
            let weight = 1 + doublings
            let spacing = max(0, 54 - 18 * doublings) * scale
            nodes[a].degree += weight
            nodes[b].degree += weight
            return Edge(source: a, target: b, length: nodes[a].reach + nodes[b].reach + spacing, weight: weight)
        }
        self.scale = scale
        self.center = center
        self.ids = ids
        self.indices = indices
        self.nodes = nodes
        self.points = points
        self.velocities = velocities
        random = rng
        heldIndex = previous?.heldIndex.flatMap { previous?.ids[$0] }.flatMap { indices[$0] }
        pullingIndex = previous?.pullingIndex.flatMap { previous?.ids[$0] }.flatMap { indices[$0] }
        spreading = previous?.nodes.isEmpty ?? true
        duration = spreading ? 3.6 : 1.15
        isSettled = nodes.isEmpty
        if spreading {
            //* let linked nodes pass each other before collisions start
            for _ in 0..<32 {
                let forces = accelerations(heat: 0, lengthFactor: 0.4, hasContact: false)
                for i in nodes.indices {
                    self.points[i] = self.points[i] + (forces[i] * 0.009).limited(to: 35 * scale)
                }
            }
            separate(passes: 24)
        }
    }

    var positions: [String: CGPoint] {
        Dictionary(uniqueKeysWithValues: zip(ids, points))
    }

    func position(of nodeID: String) -> CGPoint? {
        indices[nodeID].map { points[$0] }
    }

    //* where a node that split off or came back together starts, from the nodes it was before
    private func origin(of node: IngredientGraphNode) -> CGPoint? {
        if let baseID = node.baseID { return position(of: baseID) }
        let parts = indices.filter { $0.key.hasPrefix("\(node.id)/") }.map { points[$0.value] }
        guard !parts.isEmpty else { return nil }
        let sum = parts.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: sum.x / CGFloat(parts.count), y: sum.y / CGFloat(parts.count))
    }

    mutating func shift(by offset: CGVector) {
        points = points.map { $0 + offset }
    }

    mutating func hold(_ nodeID: String, at point: CGPoint) {
        guard let index = indices[nodeID] else { return }
        let moved = heldIndex != index || hypot(point.x - points[index].x, point.y - points[index].y) > 0.01
        heldIndex = index
        pullingIndex = index
        points[index] = point
        velocities[index] = .zero
        if moved { wake() }
    }

    mutating func release() {
        heldIndex = nil
        wake()
    }

    private mutating func wake() {
        spreading = false
        isSettled = false
        elapsed = 0
        duration = 1.35
    }

    mutating func settle() {
        if heldIndex != nil {
            separate(passes: 24)
            isSettled = true
        }
        while !isSettled { step(deltaTime: 1 / 30) }
    }

    mutating func step(deltaTime: CGFloat) {
        guard !isSettled, deltaTime > 0 else { return }
        let total = min(deltaTime, 1 / 30)
        let count = max(1, (total * 120).rounded(.up))
        for _ in 0..<Int(count) where !isSettled { advance(by: total / count) }
    }

    private mutating func advance(by dt: CGFloat) {
        elapsed += dt
        let heat = max(0, 1 - elapsed / duration)
        let cooling = min(1, heat * 2)
        let forces = accelerations(heat: heat)
        let damping = exp(-(spreading ? 8 : Self.damping) * dt)
        for i in nodes.indices where i != heldIndex {
            let velocity = (velocities[i] + forces[i] * (dt * cooling)) * damping
            velocities[i] = velocity.limited(to: 1100 * scale * cooling)
            points[i] = Self.inside(points[i] + velocities[i] * dt, nodes[i].walls)
        }
        // only the first layout lets nodes pass through each other, so letting go of one keeps the spacing it had in hand
        let easing = spreading ? 60 * (1 - cooling) : Self.easing + (60 - Self.easing) * (1 - cooling)
        var overlap: CGFloat = 0
        if easing > 0 {
            let before = points
            overlap = separate(passes: 4, strength: 1 - exp(-easing * dt), ramp: spreading ? 0 : cooling)
            for i in nodes.indices where i != heldIndex {
                let correction = points[i] - before[i]
                let squared = correction.dot(correction)
                if squared > 0 {
                    let inward = velocities[i].dot(correction) / squared
                    if inward < 0 { velocities[i] -= correction * inward }
                }
            }
        }
        isSettled = heat == 0 && (overlap < 0.05 * scale || elapsed > duration + 1.2)
    }

    private mutating func accelerations(heat: CGFloat, lengthFactor: CGFloat = 1, hasContact: Bool = true) -> [CGVector] {
        var force = nodes.indices.map { i in
            let walls = nodes[i].walls
            let margin = min(65 * scale, min(walls.width, walls.height) / 4)
            let interior = walls.insetBy(dx: margin, dy: margin)
            let inward = Self.inside(points[i], interior) - points[i]
            return (center - points[i]) * 6 + inward * 85
        }
        let strength = 29_000 * scale * scale
        for i in nodes.indices {
            if spreading {
                let noise = CGVector(dx: random.unit() - 0.5, dy: random.unit() - 0.5)
                force[i] += noise * (2300 * heat * heat * scale)
            }
            for j in (i + 1)..<nodes.count {
                let delta = points[j] - points[i]
                let squared = delta.dot(delta)
                var push = delta * (strength * nodes[i].charge * nodes[j].charge / max(squared, 1))
                let gap = nodes[i].reach + nodes[j].reach
                if hasContact, squared < gap * gap {
                    let distance = max(sqrt(squared), 1)
                    let depth = gap - distance
                    push += delta * (Self.contactSpring * depth * (1 + 2 * depth / gap) / distance)
                }
                force[i] -= push
                force[j] += push
            }
        }
        let pull = pullingIndex.map { 38 / max(1, sqrt(nodes[$0].degree / 6)) } ?? 38
        for edge in edges {
            let a = edge.source, b = edge.target
            let delta = points[b] - points[a]
            let stretch = delta * ((1 - edge.length * lengthFactor / max(1, delta.length)) * edge.weight)
            force[a] += stretch * (b == pullingIndex ? pull : 32 / sqrt(nodes[a].degree))
            force[b] -= stretch * (a == pullingIndex ? pull : 32 / sqrt(nodes[b].degree))
        }
        return force
    }

    //* moves overlapping nodes apart by a share of their overlap, and returns the deepest one it found in the last pass
    @discardableResult
    private mutating func separate(passes: Int, strength: CGFloat = 1, ramp: CGFloat = 0) -> CGFloat {
        var deepest: CGFloat = 0
        let reach = (nodes.map(\.reach).max() ?? 0) * 2
        for i in nodes.indices where i != heldIndex { points[i] = Self.inside(points[i], nodes[i].walls) }
        for _ in 0..<passes {
            deepest = 0
            let order = nodes.indices.sorted { points[$0].x < points[$1].x }
            for (offset, i) in order.enumerated() {
                for j in order[(offset + 1)...] {
                    let delta = points[j] - points[i]
                    if delta.dx > reach { break }
                    let gap = nodes[i].reach + nodes[j].reach
                    let squared = delta.dot(delta)
                    guard squared < gap * gap else { continue }
                    let distance = sqrt(squared)
                    guard gap - distance > 0.01 else { continue }
                    let direction = distance > 0 ? delta * (1 / distance) : CGVector(dx: 1, dy: 0)
                    let blend = ramp > 0 ? min(1, (gap - distance) / (0.18 * gap) + (1 - ramp)) : 1
                    let push = direction * ((gap - distance) * strength * blend)
                    let fraction: CGFloat = i == heldIndex ? 0 : j == heldIndex ? 1 : 0.5
                    if i != heldIndex { points[i] = Self.inside(points[i] + push * -fraction, nodes[i].walls) }
                    if j != heldIndex { points[j] = Self.inside(points[j] + push * (1 - fraction), nodes[j].walls) }
                    deepest = max(deepest, gap - distance)
                }
            }
            if deepest == 0 { break }
        }
        return deepest
    }

    private static func inside(_ point: CGPoint, _ walls: CGRect) -> CGPoint {
        CGPoint(x: min(max(point.x, walls.minX), walls.maxX), y: min(max(point.y, walls.minY), walls.maxY))
    }

    static func clamp(_ point: CGPoint, radius: CGFloat, in size: CGSize) -> CGPoint {
        inside(point, CGRect(x: radius + 36, y: radius + 10,
                             width: max(size.width - (radius + 36) * 2, 0), height: max(size.height - radius * 2 - 44, 0)))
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
