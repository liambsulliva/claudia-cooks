//
//  IngredientGraphView.swift
//  claudia-cooks
//

import SwiftUI
import AppKit

struct IngredientGraphView: View {
    let recipes: [SavedRecipe]
    var contentRefreshKey: String = ""
    var recipeHover = RecipeHover()
    //* called for one click on a node, and never for a press that turned into a drag
    var onNodeClick: ((IngredientGraphNode) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(IngredientInspector.self) private var inspector: IngredientInspector?
    @Environment(IngredientCatalogStore.self) private var ingredientCatalog: IngredientCatalogStore?
    @State private var graph = IngredientGraphData.empty
    @State private var hasLoadedGraph = false
    @State private var loadedRefreshKey = ""
    @State private var pinnedCategory: IngredientCategory?
    @State private var hoveredCategory: IngredientCategory?
    @State private var focusedNodeID: String?
    @State private var focusRequestID = 0

    private var graphRefreshKey: String {
        recipes
            .map { recipe in
                let entryNames = recipe.ingredientEntries.map(\.name).joined(separator: ",")
                return "\(recipe.id.uuidString):\(recipe.updatedAt.timeIntervalSince1970):\(entryNames)"
            }
            .joined(separator: "|")
            + "|"
            + contentRefreshKey
    }

    var body: some View {
        //* measures what the sidebar and toolbar cover, since the canvas runs under both
        GeometryReader { safeArea in
            ZStack(alignment: .topLeading) {
                ZStack {
                    Color.appBackground

                    if !graph.nodes.isEmpty {
                        InteractiveIngredientGraphCanvas(
                            graph: graph,
                            highlightedNodeIDs: graph.highlightedNodeIDs(
                                hoveredRecipeID: recipeHover.recipeID,
                                hoveredCategory: hoveredCategory,
                                pinnedCategory: pinnedCategory
                            ),
                            coveredEdges: safeArea.safeAreaInsets,
                            focusedNodeID: $focusedNodeID,
                            focusRequestID: focusRequestID,
                            onNodeClick: nodeClickHandler
                        )
                    }
                }
                .ignoresSafeArea()
                .backgroundExtensionEffect()

                if graph.nodes.isEmpty {
                    emptyState
                }

                graphHUD
                    .zIndex(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if !hasLoadedGraph {
                reloadGraph(for: graphRefreshKey)
            }
        }
        .task(id: graphRefreshKey) {
            let key = graphRefreshKey
            if hasLoadedGraph {
                guard key != loadedRefreshKey else {
                    return
                }
                do {
                    try await Task.sleep(for: .milliseconds(350))
                } catch {
                    return
                }
            }

            reloadGraph(for: key)
        }
        .onChange(of: inspector?.graphFocus, initial: true) { _, _ in
            consumeGraphFocus()
        }
        .onChange(of: graph.layoutKey) { _, _ in
            let visible = graph.visibleCategories
            pinnedCategory = pinnedCategory.flatMap { visible.contains($0) ? $0 : nil }
            hoveredCategory = hoveredCategory.flatMap { visible.contains($0) ? $0 : nil }
            if let focusedNodeID, !graph.nodes.contains(where: { $0.id == focusedNodeID }) {
                self.focusedNodeID = nil
            }
        }
    }

    private var graphHUD: some View {
        VStack(alignment: .leading, spacing: 10) {
            graphSummaryRow
                .allowsHitTesting(false)

            if !graph.nodes.isEmpty {
                legend
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var graphSummaryRow: some View {
        HStack(spacing: 8) {
            Text(graph.summary)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.appSecondaryText)
                .lineLimit(1)

        }
    }

    private var legend: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(graph.visibleCategories) { category in
                    categoryLegendBadge(category)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func categoryLegendBadge(_ category: IngredientCategory) -> some View {
        let isSelected = pinnedCategory == category
        let isHovered = hoveredCategory == category

        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                focusedNodeID = nil
                pinnedCategory = isSelected ? nil : category
            }
        } label: {
            Label {
                Text(category.title)
            } icon: {
                Circle()
                    .fill(isSelected ? Color.appInk : category.accentColor)
                    .frame(width: 8, height: 8)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(isSelected ? Color.appInk : (isHovered ? Color.appText : Color.appSecondaryText))
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background {
                UnevenRoundedRectangle.leafChip
                    .fill(isSelected ? category.accentColor : (isHovered ? category.accentColor.opacity(0.4) : .appChip))
            }
            .contentShape(.leafChip)
        }
        .buttonStyle(.press)
        .clickablePointer()
        .contentShape(.leafChip)
        .contentShape(.focusEffect, .leafChip)
        .onHover { hovering in
            if hovering {
                hoveredCategory = category
            } else if hoveredCategory == category {
                hoveredCategory = nil
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "circle.hexagongrid")
                .font(.largeTitle)
                .foregroundStyle(Color.appSecondaryText)

            Text("Generate recipes with ingredients to build the graph.")
                .font(.subheadline.weight(.semibold))

            Text("Nodes grow as ingredients appear in more saved recipes. Edges thicken when the same ingredient pair repeats across recipes.")
                .font(.caption)
                .foregroundStyle(Color.appSecondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 48)
    }

    private var nodeClickHandler: ((IngredientGraphNode) -> Void)? {
        if let onNodeClick {
            return onNodeClick
        }
        guard let inspector else {
            return nil
        }
        return { node in
            inspector.inspect(node.name)
        }
    }

    @MainActor
    private func reloadGraph(for key: String) {
        graph = IngredientGraphBuilder.build(recipes: recipes)
        loadedRefreshKey = key
        hasLoadedGraph = true
        consumeGraphFocus()
    }

    private func consumeGraphFocus() {
        guard hasLoadedGraph, let focusName = inspector?.graphFocus else {
            return
        }
        inspector?.graphFocus = nil

        let catalogue = ingredientCatalog.map { store in
            IngredientCategory.allCases.flatMap { store.optionGroups(for: $0).flatMap(\.options) }
        } ?? IngredientCategory.allCases.flatMap(IngredientCatalog.options)

        if let node = graph.node(matching: focusName, catalogue: catalogue) {
            pinnedCategory = nil
            focusedNodeID = node.id
            focusRequestID += 1
        } else {
            focusedNodeID = nil
        }
    }
}

// MARK: - Interactive canvas

private struct InteractiveIngredientGraphCanvas: View {
    private static let labelSize = NSFont.preferredFont(forTextStyle: .caption2).pointSize

    let graph: IngredientGraphData
    let highlightedNodeIDs: Set<String>?
    let coveredEdges: EdgeInsets
    @Binding var focusedNodeID: String?
    let focusRequestID: Int
    let onNodeClick: ((IngredientGraphNode) -> Void)?

    @Environment(\.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var press: IngredientGraphPress?
    @State private var physics = IngredientGraphPhysics()
    @State private var renderIndex = IngredientGraphRenderIndex.empty
    @State private var frameDriver = IngredientGraphFrameDriver()
    @State private var draggingNodeID: String?
    @State private var hoveredNodeID: String?
    @State private var hoverViewportPoint: CGPoint?
    @State private var lastFrameDate: Date?
    @State private var viewportScale: CGFloat = 1
    @State private var viewportOffset = CGSize.zero
    @State private var panStartOffset: CGSize?
    @State private var pendingFocusCenter = false

    var body: some View {
        GeometryReader { geometry in
            let visible = CGRect(
                x: coveredEdges.leading,
                y: coveredEdges.top,
                width: max(geometry.size.width - coveredEdges.leading - coveredEdges.trailing, 1),
                height: max(geometry.size.height - coveredEdges.top - coveredEdges.bottom, 1)
            )
            let viewport = currentViewport(in: visible)

            ZStack(alignment: .topLeading) {
                IngredientGraphZoom(scale: viewport.scale, offset: viewport.offset) { scale, offset in
                    graphContent(visible: visible, size: geometry.size, scale: scale, offset: offset)
                }
            }
            .contentShape(Rectangle())
            .gesture(canvasGesture(visible: visible))
            .coordinateSpace(name: "ingredientGraphViewport")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay {
                IngredientGraphViewportEventCatcher(visible: visible) { factor, anchor in
                    zoomViewport(by: factor, at: anchor, visible: visible)
                }
            }
            .onContinuousHover(coordinateSpace: .named("ingredientGraphViewport")) { phase in
                switch phase {
                case .active(let location):
                    hoverViewportPoint = location
                    updateHoveredNode(atViewportPoint: location, visible: visible)
                case .ended:
                    guard draggingNodeID == nil else {
                        return
                    }
                    hoverViewportPoint = nil
                    hoveredNodeID = nil
                }
            }
            .onAppear {
                renderIndex = IngredientGraphRenderIndex(graph: graph)
                placeNodes(in: visible.size, preservingExisting: false)
                lastFrameDate = .now
                syncFrameDriver(visible: visible)
                if focusedNodeID != nil {
                    pendingFocusCenter = true
                    centerOnFocusedNode(in: visible, animated: false)
                }
            }
            .onDisappear {
                frameDriver.stop()
            }
            .onChange(of: physics.isSettled) { _, _ in
                syncFrameDriver(visible: visible)
            }
            .onChange(of: visible) { previous, visible in
                guard visible.width > 1, visible.height > 1 else {
                    return
                }
                physics.shift(by: currentViewport(in: visible).positionShift(from: previous))
                placeNodes(in: visible.size, preservingExisting: true)
                syncFrameDriver(visible: visible)
                if pendingFocusCenter {
                    centerOnFocusedNode(in: visible, animated: false)
                }
            }
            .onChange(of: graph.layoutKey) { _, _ in
                renderIndex = IngredientGraphRenderIndex(graph: graph)
                placeNodes(in: visible.size, preservingExisting: true)
                syncFrameDriver(visible: visible)
                hoveredNodeID = nil
                if pendingFocusCenter {
                    centerOnFocusedNode(in: visible, animated: false)
                }
            }
            .onChange(of: focusRequestID) { _, _ in
                guard focusedNodeID != nil else {
                    return
                }
                pendingFocusCenter = true
                centerOnFocusedNode(in: visible, animated: !reduceMotion)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var activeRenderIndex: IngredientGraphRenderIndex {
        renderIndex.layoutKey == graph.layoutKey ? renderIndex : IngredientGraphRenderIndex(graph: graph)
    }

    //* draws edges and bubbles in one canvas with resolved colors so dragging stays off the per-view shadow path
    private func graphContent(visible: CGRect, size: CGSize? = nil, scale: CGFloat = 1, offset: CGSize = .zero) -> some View {
        let index = activeRenderIndex
        let physicsSnapshot = physics
        let dragID = draggingNodeID
        let focusID = focusNodeID()
        let highlighted = highlightedNodeIDs
        let origin = CGPoint(x: visible.minX + offset.width, y: visible.minY + offset.height)
        let zoom = physicsSnapshot.scale * scale
        let palette = IngredientGraphCanvasPalette.cached(
            in: environment,
            themeID: ThemeStore.shared.selection.active.id
        )

        return Canvas { context, _ in
            let fallbackCenter = CGPoint(x: visible.width / 2, y: visible.height / 2)
            let centers = index.nodes.map { physicsSnapshot.position(of: $0.id) ?? fallbackCenter }
            let graphRadii = index.baseRadii.map { $0 * physicsSnapshot.scale }

            var edgeContext = context
            edgeContext.translateBy(x: origin.x, y: origin.y)
            edgeContext.scaleBy(x: scale, y: scale)
            drawEdges(
                in: &edgeContext,
                index: index,
                centers: centers,
                radii: graphRadii,
                highlighted: highlighted,
                focusID: focusID,
                palette: palette
            )

            drawNodes(
                in: &context,
                index: index,
                centers: centers,
                origin: origin,
                scale: scale,
                zoom: zoom,
                highlighted: highlighted,
                focusID: focusID,
                dragID: dragID,
                palette: palette
            )
        }
        .frame(width: (size ?? visible.size).width, height: (size ?? visible.size).height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityChildren {
            ForEach(index.nodes) { node in
                Color.clear
                    .accessibilityLabel(node.name)
                    .accessibilityValue(node.occurrenceCount == 1 ? "In 1 recipe" : "In \(node.occurrenceCount) recipes")
                    .accessibilityAddTraits(onNodeClick == nil ? [] : .isButton)
                    .accessibilityAction {
                        onNodeClick?(node)
                    }
            }
        }
    }

    private func focusNodeID() -> String? {
        draggingNodeID ?? hoveredNodeID ?? focusedNodeID
    }

    private func edgeEndpoints(
        from sourceCenter: CGPoint,
        sourceRadius: CGFloat,
        to targetCenter: CGPoint,
        targetRadius: CGFloat
    ) -> (start: CGPoint, end: CGPoint)? {
        let deltaX = targetCenter.x - sourceCenter.x
        let deltaY = targetCenter.y - sourceCenter.y
        let distance = hypot(deltaX, deltaY)

        guard distance > 0.001 else {
            return nil
        }

        let unitX = deltaX / distance
        let unitY = deltaY / distance

        return (
            start: CGPoint(
                x: sourceCenter.x + unitX * sourceRadius,
                y: sourceCenter.y + unitY * sourceRadius
            ),
            end: CGPoint(
                x: targetCenter.x - unitX * targetRadius,
                y: targetCenter.y - unitY * targetRadius
            )
        )
    }

    private struct EdgeBatchKey: Hashable {
        let recipeBucket: Int
        let isFocused: Bool
        let isDimmed: Bool
    }

    private func drawEdges(
        in context: inout GraphicsContext,
        index: IngredientGraphRenderIndex,
        centers: [CGPoint],
        radii: [CGFloat],
        highlighted: Set<String>?,
        focusID: String?,
        palette: IngredientGraphCanvasPalette
    ) {
        let focusIndex = highlighted == nil ? focusID.flatMap { index.indexByID[$0] } : nil
        let focusColor = focusIndex.flatMap { index.nodes[$0].category }.map { palette.sign(for: $0) } ?? palette.text
        var batches: [EdgeBatchKey: Path] = [:]

        for edge in index.edges {
            guard let endpoints = edgeEndpoints(
                from: centers[edge.source],
                sourceRadius: radii[edge.source],
                to: centers[edge.target],
                targetRadius: radii[edge.target]
            ) else {
                continue
            }

            let isFocused: Bool
            let isDimmed: Bool
            if let highlighted {
                isFocused = false
                isDimmed = !(highlighted.contains(index.nodes[edge.source].id)
                    && highlighted.contains(index.nodes[edge.target].id))
            } else if let focusIndex {
                let incident = edge.source == focusIndex || edge.target == focusIndex
                isFocused = incident
                isDimmed = !incident
            } else {
                isFocused = false
                isDimmed = false
            }

            let key = EdgeBatchKey(recipeBucket: edge.recipeBucket, isFocused: isFocused, isDimmed: isDimmed)
            var path = batches[key] ?? Path()
            path.move(to: endpoints.start)
            path.addLine(to: endpoints.end)
            batches[key] = path
        }

        // draw dimmed edges first, normal next, and focused edges on top
        let orderedKeys = batches.keys.sorted { lhs, rhs in
            let lRank = lhs.isFocused ? 2 : (lhs.isDimmed ? 0 : 1)
            let rRank = rhs.isFocused ? 2 : (rhs.isDimmed ? 0 : 1)
            if lRank != rRank { return lRank < rRank }
            return lhs.recipeBucket < rhs.recipeBucket
        }

        for key in orderedKeys {
            guard let path = batches[key] else { continue }
            var opacity = min(0.05 + CGFloat(key.recipeBucket) * 0.06, 0.4)
            let baseColor: Color.Resolved
            if key.isFocused {
                baseColor = focusColor
                opacity = min(0.35 + opacity, 0.9)
            } else {
                baseColor = palette.text
                if key.isDimmed { opacity *= 0.12 }
            }
            let lineWidth = min(1.2 + CGFloat(key.recipeBucket - 1) * 1.4, 8)
            context.stroke(
                path,
                with: .color(palette.color(baseColor, opacity: Double(opacity))),
                lineWidth: lineWidth
            )
        }
    }

    private func drawNodes(
        in context: inout GraphicsContext,
        index: IngredientGraphRenderIndex,
        centers: [CGPoint],
        origin: CGPoint,
        scale: CGFloat,
        zoom: CGFloat,
        highlighted: Set<String>?,
        focusID: String?,
        dragID: String?,
        palette: IngredientGraphCanvasPalette
    ) {
        let focusIndex = highlighted == nil ? focusID.flatMap { index.indexByID[$0] } : nil
        let neighborSet = focusIndex.map { index.neighbors[$0] } ?? []

        var dimmedOrder: [Int] = []
        var normalOrder: [Int] = []
        var focusedOrder: [Int] = []
        var draggingOrder: [Int] = []
        var highlights = Array(repeating: IngredientGraphNodeHighlight.normal, count: index.nodes.count)

        for i in index.nodes.indices {
            let node = index.nodes[i]
            let state: IngredientGraphNodeHighlight
            if let highlighted {
                state = highlighted.contains(node.id) ? .normal : .dimmed
            } else if let focusIndex {
                if i == focusIndex {
                    state = .focused
                } else {
                    state = neighborSet.contains(i) ? .connected : .dimmed
                }
            } else {
                state = .normal
            }
            highlights[i] = state

            if dragID == node.id {
                draggingOrder.append(i)
            } else if state == .focused {
                focusedOrder.append(i)
            } else if state == .dimmed {
                dimmedOrder.append(i)
            } else {
                normalOrder.append(i)
            }
        }

        let labelFontSize = Self.labelSize * zoom
        let maxLabelWidth = IngredientGraphPhysics.labelWidth * zoom
        let labelNSNormal = palette.labelNSColor(isDimmed: false, isFocused: false)
        let labelNSFocused = palette.labelNSColor(isDimmed: false, isFocused: true)
        let labelNSDimmed = palette.labelNSColor(isDimmed: true, isFocused: false)

        let drawOrder = dimmedOrder + normalOrder + focusedOrder + draggingOrder
        for i in drawOrder {
            let node = index.nodes[i]
            let state = highlights[i]
            let isDimmed = state == .dimmed
            let isFocused = state == .focused
            let isConnected = state == .connected
            let isDragging = dragID == node.id

            let center = CGPoint(x: origin.x + centers[i].x * scale, y: origin.y + centers[i].y * scale)
            let baseRadius = index.baseRadii[i] * zoom
            let pop: CGFloat = isDragging ? 1.06 : (isDimmed ? 0.94 : 1)
            let drawnRadius = baseRadius * pop
            let layerOpacity: Double = isDimmed ? 0.55 : 1
            let fillOpacity: Double = isDimmed ? 0.4 : (isConnected ? 0.8 : 1)
            let iconOpacity: Double = isDimmed ? 0.35 : 1
            let shadowOpacity: Double = isDimmed ? 0.06 : (isDragging ? 0.35 : (isConnected ? 0.14 : 0.18))
            let shadowRadius = (isDragging ? 10 : 4) * zoom

            // radial gradient mimics the bubble's drop shadow without an offscreen Core Animation blur per node
            let shadowCenter = CGPoint(x: center.x, y: center.y + 2 * zoom)
            let shadowOuter = drawnRadius + shadowRadius * 1.65
            let shadowInner = max(0, drawnRadius - shadowRadius * 0.55)
            let shadowRect = CGRect(
                x: shadowCenter.x - shadowOuter,
                y: shadowCenter.y - shadowOuter,
                width: shadowOuter * 2,
                height: shadowOuter * 2
            )
            let shadowBase = palette.nodeBase(for: node.category, isDimmed: isDimmed, isFocused: isFocused)
            let peakAlpha = shadowOpacity * layerOpacity
            let gradient = Gradient(stops: [
                .init(color: palette.color(shadowBase, opacity: peakAlpha), location: 0),
                .init(color: palette.color(shadowBase, opacity: peakAlpha * 0.62), location: 0.35),
                .init(color: palette.color(shadowBase, opacity: peakAlpha * 0.24), location: 0.68),
                .init(color: palette.color(shadowBase, opacity: peakAlpha * 0.05), location: 0.88),
                .init(color: palette.color(shadowBase, opacity: 0), location: 1)
            ])
            context.fill(
                Path(ellipseIn: shadowRect),
                with: .radialGradient(gradient, center: shadowCenter, startRadius: shadowInner, endRadius: shadowOuter)
            )

            let circleRect = CGRect(
                x: center.x - drawnRadius,
                y: center.y - drawnRadius,
                width: drawnRadius * 2,
                height: drawnRadius * 2
            )
            let circlePath = Path(ellipseIn: circleRect)
            context.fill(
                circlePath,
                with: .color(palette.occlusionColor(isDimmed: isDimmed, isFocused: isFocused, opacity: layerOpacity))
            )
            context.fill(
                circlePath,
                with: .color(palette.color(shadowBase, opacity: fillOpacity * layerOpacity))
            )

            let iconSize = drawnRadius * 1.1
            let iconRect = CGRect(
                x: center.x - iconSize / 2,
                y: center.y - iconSize / 2,
                width: iconSize,
                height: iconSize
            )
            let iconStyle: IngredientGraphIconCache.Style = isDimmed ? .dimmed : (isFocused ? .focused : .normal)
            if let cachedIcon = IngredientGraphIconCache.image(for: node.name, style: iconStyle) {
                context.opacity = iconOpacity * layerOpacity
                context.draw(cachedIcon, in: iconRect)
                context.opacity = 1
            }

            let labelStyle: Int = isDimmed ? 2 : (isFocused ? 1 : 0)
            let labelNSColor = isDimmed ? labelNSDimmed : (isFocused ? labelNSFocused : labelNSNormal)
            if let cachedLabel = IngredientGraphLabelCache.image(
                for: node.name,
                isFocused: isFocused,
                maxWidth: maxLabelWidth,
                fontSize: labelFontSize,
                color: labelNSColor,
                appearanceKey: palette.appearanceKey,
                style: labelStyle
            ) {
                let labelRect = CGRect(
                    x: center.x - cachedLabel.size.width / 2,
                    y: center.y + baseRadius + 5 * zoom - 1,
                    width: cachedLabel.size.width,
                    height: cachedLabel.size.height
                )
                context.draw(cachedLabel.image, in: labelRect)
            }
        }
    }

    private func refreshHoveredNode(visible: CGRect) {
        guard let hoverViewportPoint else {
            return
        }

        updateHoveredNode(atViewportPoint: hoverViewportPoint, visible: visible)
    }

    private func hitNode(atViewportPoint viewportPoint: CGPoint, visible: CGRect) -> IngredientGraphNode? {
        let index = activeRenderIndex
        let graphPoint = currentViewport(in: visible).graphPoint(for: viewportPoint)
        let focusID = focusNodeID()
        let focusIndex = highlightedNodeIDs == nil ? focusID.flatMap { index.indexByID[$0] } : nil
        let neighborSet = focusIndex.map { index.neighbors[$0] } ?? []

        var bestNode: IngredientGraphNode?
        var bestRank = -1
        var bestDistanceSquared = CGFloat.infinity

        for i in index.nodes.indices {
            let node = index.nodes[i]
            guard let center = physics.position(of: node.id) else {
                continue
            }

            let r = index.baseRadii[i] * physics.scale
            let dx = graphPoint.x - center.x
            let dy = graphPoint.y - center.y
            let distanceSquared = dx * dx + dy * dy
            guard distanceSquared <= r * r else {
                continue
            }

            let rank: Int
            if draggingNodeID == node.id {
                rank = 3
            } else if i == focusIndex {
                rank = 2
            } else if let highlightedNodeIDs {
                rank = highlightedNodeIDs.contains(node.id) ? 1 : 0
            } else if focusIndex != nil {
                rank = neighborSet.contains(i) ? 1 : 0
            } else {
                rank = 1
            }

            if rank > bestRank || (rank == bestRank && distanceSquared < bestDistanceSquared) {
                bestRank = rank
                bestDistanceSquared = distanceSquared
                bestNode = node
            }
        }

        return bestNode
    }

    private func updateHoveredNode(atViewportPoint viewportPoint: CGPoint, visible: CGRect) {
        if draggingNodeID != nil {
            return
        }

        let nextHoveredNodeID = hitNode(atViewportPoint: viewportPoint, visible: visible)?.id
        guard hoveredNodeID != nextHoveredNodeID else {
            return
        }

        hoveredNodeID = nextHoveredNodeID
    }

    private func canvasGesture(visible: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("ingredientGraphViewport"))
            .onChanged { value in
                var activePress = press
                if activePress == nil, panStartOffset == nil {
                    if let hit = hitNode(atViewportPoint: value.startLocation, visible: visible) {
                        activePress = IngredientGraphPress(nodeID: hit.id, start: value.startLocation)
                    }
                }

                var transaction = Transaction()
                transaction.disablesAnimations = true

                if var held = activePress {
                    held.move(to: value.location)
                    let node = activeRenderIndex.indexByID[held.nodeID].map { activeRenderIndex.nodes[$0] }
                    withTransaction(transaction) {
                        if held.isDrag {
                            focusedNodeID = nil
                        }
                        press = held
                        //* a press holds the node where it is, and the node goes to the pointer once the press is a drag
                        let pinned = held.isDrag && node != nil
                            ? currentViewport(in: visible).dragPoint(
                                for: value.location,
                                radius: radius(for: node!)
                            )
                            : physics.position(of: held.nodeID) ?? .zero
                        draggingNodeID = held.nodeID
                        hoveredNodeID = held.nodeID
                        hoverViewportPoint = value.location
                        physics.hold(held.nodeID, at: pinned)
                        if reduceMotion {
                            physics.settle()
                        }
                    }
                    return
                }

                let distance = hypot(value.translation.width, value.translation.height)
                guard panStartOffset != nil || distance >= 1 else {
                    return
                }

                withTransaction(transaction) {
                    if panStartOffset == nil {
                        focusedNodeID = nil
                    }
                    var viewport = currentViewport(in: visible)
                    let startOffset = panStartOffset ?? viewport.offset
                    panStartOffset = startOffset
                    viewport.pan(to: CGSize(
                        width: startOffset.width + value.translation.width,
                        height: startOffset.height + value.translation.height
                    ))
                    viewportOffset = viewport.offset
                }
            }
            .onEnded { value in
                if var released = press {
                    released.move(to: value.location)
                    let clickedNode = activeRenderIndex.indexByID[released.nodeID].map { activeRenderIndex.nodes[$0] }
                    press = nil
                    draggingNodeID = nil
                    physics.release()
                    if reduceMotion {
                        physics.settle()
                    }
                    refreshHoveredNode(visible: visible)

                    if released.isClick, let clickedNode {
                        focusedNodeID = nil
                        onNodeClick?(clickedNode)
                    }
                    return
                }

                if panStartOffset != nil {
                    panStartOffset = nil
                    hoverViewportPoint = value.location
                    refreshHoveredNode(visible: visible)
                } else {
                    focusedNodeID = nil
                }
            }
    }

    private func radius(for node: IngredientGraphNode) -> CGFloat {
        graph.radius(for: node) * physics.scale
    }

    private func currentViewport(in visible: CGRect) -> IngredientGraphViewport {
        IngredientGraphViewport(visible: visible, scale: viewportScale, offset: viewportOffset)
    }

    private func centerOnFocusedNode(in visible: CGRect, animated: Bool) {
        guard visible.width > 1,
              visible.height > 1,
              let focusedNodeID,
              let point = physics.position(of: focusedNodeID) else {
            return
        }

        var viewport = currentViewport(in: visible)
        // a library that had to shrink to fit needs more zoom for the same size
        viewport.focus(on: point, minimumScale: 1.25 / physics.scale)
        pendingFocusCenter = false

        if animated {
            withAnimation(.easeInOut(duration: 0.28)) {
                viewportScale = viewport.scale
                viewportOffset = viewport.offset
            }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                viewportScale = viewport.scale
                viewportOffset = viewport.offset
            }
        }
    }

    private func zoomViewport(by factor: CGFloat, at anchor: CGPoint, visible: CGRect) {
        let current = currentViewport(in: visible)
        var zoomed = current
        zoomed.zoom(by: factor, at: anchor)

        guard zoomed != current else {
            return
        }

        var transaction = Transaction()
        transaction.disablesAnimations = true

        withTransaction(transaction) {
            viewportOffset = zoomed.offset
            viewportScale = zoomed.scale
        }
        refreshHoveredNode(visible: visible)
    }

    private func placeNodes(in canvasSize: CGSize, preservingExisting: Bool) {
        physics = IngredientGraphPhysics(graph: graph, size: canvasSize, keeping: preservingExisting ? physics : nil)
        if reduceMotion {
            physics.settle()
        }
    }

    private func stepPhysics(at date: Date) {
        let elapsed = date.timeIntervalSince(lastFrameDate ?? date)
        lastFrameDate = date

        var transaction = Transaction()
        transaction.disablesAnimations = true

        withTransaction(transaction) {
            physics.step(deltaTime: CGFloat(min(max(elapsed, 1 / 120), 1 / 30)))
        }
    }

    private func syncFrameDriver(visible: CGRect) {
        if physics.isSettled {
            frameDriver.stop()
        } else {
            lastFrameDate = .now
            frameDriver.start {
                stepPhysics(at: .now)
                refreshHoveredNode(visible: visible)
            }
        }
    }
}

//* drives 60 Hz physics ticks on the main run loop outside SwiftUI's render pass so each frame draws once
@MainActor
private final class IngredientGraphFrameDriver {
    private var timer: Timer?
    private var onTick: (() -> Void)?

    func start(onTick: @escaping () -> Void) {
        self.onTick = onTick
        guard timer == nil else {
            return
        }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onTick?()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        onTick = nil
    }
}

private struct IngredientGraphViewportEventCatcher: NSViewRepresentable {
    let visible: CGRect
    let onZoom: (CGFloat, CGPoint) -> Void

    func makeNSView(context: Context) -> EventCaptureView {
        let view = EventCaptureView()
        view.coordinator = context.coordinator
        context.coordinator.visible = visible
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: EventCaptureView, context: Context) {
        context.coordinator.onZoom = onZoom
        context.coordinator.visible = visible
        context.coordinator.attach(to: nsView)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onZoom: onZoom)
    }

    static func dismantleNSView(_ nsView: EventCaptureView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class EventCaptureView: NSView {
        weak var coordinator: Coordinator?

        override var isFlipped: Bool {
            true
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }

    final class Coordinator {
        var onZoom: (CGFloat, CGPoint) -> Void
        var visible = CGRect.zero

        private weak var view: NSView?
        private var eventMonitor: Any?

        init(onZoom: @escaping (CGFloat, CGPoint) -> Void) {
            self.onZoom = onZoom
        }

        func attach(to view: NSView) {
            self.view = view

            guard eventMonitor == nil else {
                return
            }

            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        func detach() {
            if let eventMonitor {
                NSEvent.removeMonitor(eventMonitor)
                self.eventMonitor = nil
            }
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard
                let view,
                event.window === view.window,
                let location = location(for: event, in: view)
            else {
                return event
            }

            switch event.type {
            case .scrollWheel:
                let rawDelta = event.scrollingDeltaY
                guard abs(rawDelta) > 0.01 else {
                    return event
                }

                let normalizedDelta = event.hasPreciseScrollingDeltas ? rawDelta : rawDelta * 12
                let rawFactor = CGFloat(pow(1.0018, Double(normalizedDelta)))
                let factor = min(max(rawFactor, 0.85), 1.15)
                onZoom(factor, location)
                return nil

            case .magnify:
                let factor = min(max(1 + event.magnification, 0.8), 1.25)
                onZoom(factor, location)
                return nil

            default:
                return event
            }
        }

        private func location(for event: NSEvent, in view: NSView) -> CGPoint? {
            let location = view.convert(event.locationInWindow, from: nil)

            //! the view also lies under the sidebar and toolbar, where the event belongs to them
            guard visible.contains(location) else {
                return nil
            }

            return CGPoint(x: location.x, y: location.y)
        }
    }
}

private enum IngredientGraphNodeHighlight: Equatable {
    case normal
    case focused
    case connected
    case dimmed
}

//* hands the zoom to its content as plain numbers, so an animated zoom redraws every frame
private struct IngredientGraphZoom<Content: View>: View, Animatable {
    var scale: CGFloat
    var offset: CGSize
    let content: (CGFloat, CGSize) -> Content

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(scale, AnimatablePair(offset.width, offset.height)) }
        set {
            scale = newValue.first
            offset = CGSize(width: newValue.second.first, height: newValue.second.second)
        }
    }

    var body: some View {
        content(scale, offset)
    }
}

private struct IngredientGraphRenderIndex {
    struct Edge {
        let source: Int
        let target: Int
        let recipeBucket: Int
    }

    static let empty = IngredientGraphRenderIndex(graph: .empty)

    let layoutKey: String
    let nodes: [IngredientGraphNode]
    let indexByID: [String: Int]
    let baseRadii: [CGFloat]
    let edges: [Edge]
    let neighbors: [Set<Int>]

    init(graph: IngredientGraphData) {
        layoutKey = graph.layoutKey
        nodes = graph.nodes
        var map: [String: Int] = [:]
        map.reserveCapacity(graph.nodes.count)
        var radii: [CGFloat] = []
        radii.reserveCapacity(graph.nodes.count)
        for (offset, node) in graph.nodes.enumerated() {
            map[node.id] = offset
            radii.append(graph.radius(for: node))
        }
        indexByID = map
        baseRadii = radii

        var adj = Array(repeating: Set<Int>(), count: graph.nodes.count)
        var indexedEdges: [Edge] = []
        indexedEdges.reserveCapacity(graph.edges.count)
        for edge in graph.edges {
            guard let source = map[edge.sourceID], let target = map[edge.targetID] else {
                continue
            }
            adj[source].insert(target)
            adj[target].insert(source)
            indexedEdges.append(Edge(source: source, target: target, recipeBucket: min(max(edge.recipeCount, 1), 6)))
        }
        edges = indexedEdges
        neighbors = adj
    }
}

//* resolves dynamic theme and category colors once per theme and appearance so canvas frames skip AppKit lookups
@MainActor
private struct IngredientGraphCanvasPalette {
    private struct CacheKey: Hashable {
        let themeID: String
        let colorScheme: ColorScheme
    }

    private static var cache: [CacheKey: IngredientGraphCanvasPalette] = [:]

    let appearanceKey: Int
    let background: Color.Resolved
    let text: Color.Resolved
    let fallbackAccent: Color.Resolved
    let accents: [IngredientCategory: Color.Resolved]
    let signs: [IngredientCategory: Color.Resolved]

    static func cached(in environment: EnvironmentValues, themeID: String) -> IngredientGraphCanvasPalette {
        let key = CacheKey(themeID: themeID, colorScheme: environment.colorScheme)
        if let existing = cache[key] {
            return existing
        }
        let built = IngredientGraphCanvasPalette(environment: environment)
        cache[key] = built
        return built
    }

    private init(environment: EnvironmentValues) {
        appearanceKey = environment.colorScheme == .dark ? 1 : 0
        background = Color.appBackground.resolve(in: environment)
        text = Color.appText.resolve(in: environment)
        fallbackAccent = Color.appOn.resolve(in: environment)
        var accentMap: [IngredientCategory: Color.Resolved] = [:]
        var signMap: [IngredientCategory: Color.Resolved] = [:]
        for category in IngredientCategory.allCases {
            accentMap[category] = category.accentColor.resolve(in: environment)
            signMap[category] = category.signColor.resolve(in: environment)
        }
        accents = accentMap
        signs = signMap
    }

    func sign(for category: IngredientCategory) -> Color.Resolved {
        signs[category] ?? text
    }

    func nodeBase(for category: IngredientCategory?, isDimmed: Bool, isFocused: Bool) -> Color.Resolved {
        let base = category.flatMap { accents[$0] } ?? fallbackAccent
        return Self.transform(base, isDimmed: isDimmed, isFocused: isFocused)
    }

    func occlusionColor(isDimmed: Bool, isFocused: Bool, opacity: Double) -> Color {
        color(Self.transform(background, isDimmed: isDimmed, isFocused: isFocused), opacity: opacity)
    }

    func labelNSColor(isDimmed: Bool, isFocused: Bool) -> NSColor {
        let adjusted = Self.transform(text, isDimmed: isDimmed, isFocused: isFocused)
        let alpha = CGFloat(adjusted.opacity) * (isDimmed ? 0.3 * 0.55 : 1)
        return NSColor(
            srgbRed: CGFloat(Self.linearToSRGB(adjusted.red)),
            green: CGFloat(Self.linearToSRGB(adjusted.green)),
            blue: CGFloat(Self.linearToSRGB(adjusted.blue)),
            alpha: alpha
        )
    }

    func color(_ resolved: Color.Resolved, opacity: Double) -> Color {
        var copy = resolved
        copy.opacity *= Float(opacity)
        return Color(copy)
    }

    private static func transform(_ resolved: Color.Resolved, isDimmed: Bool, isFocused: Bool) -> Color.Resolved {
        guard isDimmed || isFocused else {
            return resolved
        }
        var r = linearToSRGB(resolved.red)
        var g = linearToSRGB(resolved.green)
        var b = linearToSRGB(resolved.blue)
        if isDimmed {
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            r = luma + (r - luma) * 0.25
            g = luma + (g - luma) * 0.25
            b = luma + (b - luma) * 0.25
        }
        if isFocused {
            r = min(1, r + 0.06)
            g = min(1, g + 0.06)
            b = min(1, b + 0.06)
        }
        var out = resolved
        out.red = srgbToLinear(r)
        out.green = srgbToLinear(g)
        out.blue = srgbToLinear(b)
        return out
    }

    private static func linearToSRGB(_ c: Float) -> Float {
        let clamped = max(0, min(1, c))
        return clamped <= 0.0031308 ? clamped * 12.92 : 1.055 * pow(clamped, 1 / 2.4) - 0.055
    }

    private static func srgbToLinear(_ c: Float) -> Float {
        let clamped = max(0, min(1, c))
        return clamped <= 0.04045 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
    }
}

//* rasterizes each food icon once into a tinted bitmap so the canvas avoids vector re-renders while dragging
@MainActor
private enum IngredientGraphIconCache {
    enum Style: Int {
        case normal = 0
        case focused = 1
        case dimmed = 2
    }

    private struct Key: Hashable {
        let assetName: String
        let style: Style
    }

    private static var cache: [Key: Image] = [:]

    static func image(for ingredient: String, style: Style) -> Image? {
        let assetName = IngredientIcon.name(for: ingredient)
        let key = Key(assetName: assetName, style: style)
        if let cached = cache[key] {
            return cached
        }
        guard let source = NSImage(named: NSImage.Name(assetName)) else {
            return nil
        }

        let pixels = 128
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil,
            width: pixels,
            height: pixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let sourceSize = source.size
        let targetRect: CGRect
        if sourceSize.width > 0, sourceSize.height > 0 {
            let ratio = min(CGFloat(pixels) / sourceSize.width, CGFloat(pixels) / sourceSize.height)
            let width = sourceSize.width * ratio
            let height = sourceSize.height * ratio
            targetRect = CGRect(
                x: (CGFloat(pixels) - width) / 2,
                y: (CGFloat(pixels) - height) / 2,
                width: width,
                height: height
            )
        } else {
            targetRect = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        source.draw(in: targetRect, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        context.setBlendMode(.sourceIn)
        context.setFillColor(tintColor(for: style))
        context.fill(CGRect(x: 0, y: 0, width: pixels, height: pixels))

        guard let cgImage = context.makeImage() else {
            return nil
        }
        let image = Image(decorative: cgImage, scale: 2)
        cache[key] = image
        return image
    }

    private static func tintColor(for style: Style) -> CGColor {
        var r = ThemeColor.ink.red
        var g = ThemeColor.ink.green
        var b = ThemeColor.ink.blue
        switch style {
        case .normal:
            break
        case .focused:
            r = min(1, r + 0.06)
            g = min(1, g + 0.06)
            b = min(1, b + 0.06)
        case .dimmed:
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            r = luma + (r - luma) * 0.25
            g = luma + (g - luma) * 0.25
            b = luma + (b - luma) * 0.25
        }
        return CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }
}

//* caches middle-truncated label bitmaps at 2x scale so drag frames avoid CoreText layout
@MainActor
private enum IngredientGraphLabelCache {
    struct Entry {
        let image: Image
        let size: CGSize
    }

    private struct TruncateKey: Hashable {
        let text: String
        let fontHalfPt: Int
        let widthPt: Int
    }

    private struct BitmapKey: Hashable {
        let text: String
        let fontHalfPt: Int
        let appearanceKey: Int
        let style: Int
    }

    private static var truncatedCache: [TruncateKey: String] = [:]
    private static var bitmapCache: [BitmapKey: Entry] = [:]

    static func image(
        for text: String,
        isFocused: Bool,
        maxWidth: CGFloat,
        fontSize: CGFloat,
        color: NSColor,
        appearanceKey: Int,
        style: Int
    ) -> Entry? {
        let clampedFont = max(1, fontSize)
        let fontHalfPt = Int((clampedFont * 2).rounded())
        let displayText = isFocused
            ? text
            : truncated(text, maxWidth: maxWidth, fontHalfPt: fontHalfPt)
        let key = BitmapKey(text: displayText, fontHalfPt: fontHalfPt, appearanceKey: appearanceKey, style: style)
        if let cached = bitmapCache[key] {
            return cached
        }
        if bitmapCache.count > 1024 {
            bitmapCache.removeAll(keepingCapacity: true)
        }

        let font = NSFont.systemFont(ofSize: CGFloat(fontHalfPt) / 2, weight: .semibold)
        let attributed = NSAttributedString(string: displayText, attributes: [
            .font: font,
            .foregroundColor: color
        ])
        let measured = attributed.size()
        let widthPt = ceil(measured.width) + 2
        let heightPt = ceil(measured.height) + 2
        let widthPx = max(2, Int(widthPt * 2))
        let heightPx = max(2, Int(heightPt * 2))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil,
            width: widthPx,
            height: heightPx,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.scaleBy(x: 2, y: 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        attributed.draw(at: NSPoint(x: 1, y: 1))
        NSGraphicsContext.restoreGraphicsState()

        guard let cgImage = context.makeImage() else {
            return nil
        }
        let entry = Entry(
            image: Image(decorative: cgImage, scale: 2),
            size: CGSize(width: CGFloat(widthPx) / 2, height: CGFloat(heightPx) / 2)
        )
        bitmapCache[key] = entry
        return entry
    }

    private static func truncated(_ text: String, maxWidth: CGFloat, fontHalfPt: Int) -> String {
        let key = TruncateKey(text: text, fontHalfPt: fontHalfPt, widthPt: Int(maxWidth.rounded()))
        if let cached = truncatedCache[key] {
            return cached
        }
        if truncatedCache.count > 1024 {
            truncatedCache.removeAll(keepingCapacity: true)
        }

        let font = NSFont.systemFont(ofSize: CGFloat(fontHalfPt) / 2, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        if (text as NSString).size(withAttributes: attrs).width <= maxWidth {
            truncatedCache[key] = text
            return text
        }

        let chars = Array(text)
        guard chars.count > 2 else {
            truncatedCache[key] = text
            return text
        }

        var low = 1
        var high = chars.count - 1
        var best = "…"
        while low <= high {
            let keep = (low + high) / 2
            let left = (keep + 1) / 2
            let right = keep - left
            let candidate = String(chars.prefix(left)) + "…" + String(chars.suffix(right))
            if (candidate as NSString).size(withAttributes: attrs).width <= maxWidth {
                best = candidate
                low = keep + 1
            } else {
                high = keep - 1
            }
        }
        truncatedCache[key] = best
        return best
    }
}

#Preview {
    let chickenBowlID = UUID()
    let salmonBowlID = UUID()

    IngredientGraphView(
        recipes: [
            SavedRecipe(
                id: chickenBowlID,
                title: "Chicken Rice Bowl",
                framework: .bowls,
                createdAt: .now,
                updatedAt: .now,
                fileName: "one.md",
                isBlank: false,
                selections: StoredRecipeSelections(),
                ingredientEntries: [
                    GeneratedIngredient(quantity: "2", name: "boneless chicken breasts", variant: "breast"),
                    GeneratedIngredient(quantity: "1 cup", name: "jasmine rice"),
                    GeneratedIngredient(name: "broccoli florets"),
                    GeneratedIngredient(name: "carrots"),
                    GeneratedIngredient(quantity: "3 tbsp", name: "teriyaki sauce"),
                    GeneratedIngredient(quantity: "2", name: "garlic cloves"),
                    GeneratedIngredient(quantity: "1 tbsp", name: "olive oil")
                ]
            ),
            SavedRecipe(
                id: salmonBowlID,
                title: "Salmon Bowl",
                framework: .bowls,
                createdAt: .now,
                updatedAt: .now,
                fileName: "two.md",
                isBlank: false,
                selections: StoredRecipeSelections(),
                ingredientEntries: [
                    GeneratedIngredient(name: "salmon fillets"),
                    GeneratedIngredient(quantity: "1 cup", name: "cooked rice"),
                    GeneratedIngredient(name: "broccoli"),
                    GeneratedIngredient(name: "garlic cloves"),
                    GeneratedIngredient(name: "lemon")
                ]
            )
        ]
    )
    .frame(width: 560, height: 520)
    .padding()
}
