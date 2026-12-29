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
    @AppStorage(RecipeGenerationLanguagePreferenceStore.userDefaultsKey) private var languageChoice = ""
    @State private var library = IngredientGraphData.empty
    @State private var splitNodeIDs: Set<String> = []
    //* the library with its split nodes broken up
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
            + "|"
            + languageChoice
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
                            onNodeClick: nodeClickHandler,
                            onNodeShake: toggleSplit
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if !graph.nodes.isEmpty { headerFade }
        }
    }

    //* nodes fade out before they reach the filters
    private var headerFade: some View {
        VStack(spacing: 0) {
            Color.appBackground
            LinearGradient(colors: [.appBackground, .appBackground.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: IngredientGraphPhysics.headerFade + 10)
        }
        .padding(.bottom, -IngredientGraphPhysics.headerFade)
        .ignoresSafeArea(edges: [.top, .horizontal])
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
                    .fill(isSelected ? category.accentColor.opacity(isHovered ? 0.8 : 1) : (isHovered ? category.accentColor.opacity(0.4) : .appChip))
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
        library = IngredientGraphBuilder.build(
            recipes: recipes, language: RecipeGenerationLanguagePreferenceStore.preferredLanguage
        )
        splitNodeIDs = splitNodeIDs.filter { id in library.nodes.contains { $0.id == id && $0.canSplit } }
        graph = library.splitting(splitNodeIDs)
        loadedRefreshKey = key
        hasLoadedGraph = true
        consumeGraphFocus()
    }

    //* breaks a node up into its kinds, or puts them back together, and returns the node that takes its place in hand
    private func toggleSplit(_ node: IngredientGraphNode) -> String? {
        let baseID = node.baseID ?? node.id
        if node.baseID != nil {
            splitNodeIDs.remove(baseID)
        } else if node.canSplit {
            splitNodeIDs.insert(baseID)
        } else {
            return nil
        }
        graph = library.splitting(splitNodeIDs)
        return graph.nodes.first { $0.id == baseID }?.id ?? graph.nodes.first { $0.baseID == baseID }?.id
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
    //* called when a held node is shaken, and returns the node to go on holding
    let onNodeShake: (IngredientGraphNode) -> String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var press: IngredientGraphPress?
    @State private var physics = IngredientGraphPhysics()
    @State private var renderIndex = IngredientGraphRenderIndex.empty
    @State private var frameDriver = IngredientGraphFrameDriver()
    @State private var visualMotion = IngredientGraphVisualMotion()
    @State private var motionTick: UInt64 = 0
    @State private var draggingNodeID: String?
    @State private var hoveredNodeID: String?
    @State private var hoverViewportPoint: CGPoint?
    @State private var lastFrameDate: Date?
    @State private var viewportScale: CGFloat = 1
    @State private var viewportOffset = CGSize.zero
    //* the view shows the whole graph until someone drags, pans, zooms or opens a node from its recipe
    @State private var fitsGraph = true
    @State private var panStartOffset: CGSize?
    @State private var pendingFocusCenter = false
    @State private var isFollowingFocusedNode = false
    @State private var followResumeDate: Date?
    @State private var isZooming = false
    @State private var zoomSettleTask: Task<Void, Never>?
    @State private var accessibilityPositions: [String: CGPoint] = [:]
    @State private var accessibilityScale: CGFloat = 1

    var body: some View {
        GeometryReader { geometry in
            let visible = CGRect(
                x: coveredEdges.leading,
                y: coveredEdges.top,
                width: max(geometry.size.width - coveredEdges.leading - coveredEdges.trailing, 1),
                height: max(geometry.size.height - coveredEdges.top - coveredEdges.bottom, 1)
            )
            let viewport = currentViewport(in: visible)
            let index = activeRenderIndex

            ZStack(alignment: .topLeading) {
                IngredientGraphZoom(scale: viewport.scale, offset: viewport.offset) { scale, offset in
                    graphContent(visible: visible, size: geometry.size, scale: scale, offset: offset)
                }

                IngredientGraphAccessibilityOverlay(
                    nodes: index.nodes,
                    baseRadii: index.baseRadii,
                    positions: accessibilityPositions,
                    physicsScale: accessibilityScale,
                    visible: visible,
                    canvasSize: geometry.size,
                    viewportScale: viewport.scale,
                    viewportOffset: viewport.offset,
                    hasClickHandler: onNodeClick != nil,
                    onNodeClick: onNodeClick.map { handler in
                        { node in
                            stopFollowingFocusedNode()
                            handler(node)
                        }
                    },
                    onNodeShake: onNodeShake
                )
                .equatable()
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
                fitGraph(in: visible, animated: false)
                syncAccessibilitySnapshot()
                syncVisualMotion(visible: visible)
                lastFrameDate = .now
                if focusedNodeID != nil {
                    pendingFocusCenter = true
                    centerOnFocusedNode(in: visible, animated: false)
                }
                syncFrameDriver(visible: visible)
            }
            .onDisappear {
                frameDriver.stop()
                stopFollowingFocusedNode()
                zoomSettleTask?.cancel()
                zoomSettleTask = nil
            }
            .onChange(of: physics.isSettled) { _, settled in
                if settled {
                    syncAccessibilitySnapshot()
                }
                syncFrameDriver(visible: visible)
            }
            .onChange(of: hoveredNodeID) { _, _ in
                syncVisualMotion(visible: visible)
            }
            .onChange(of: draggingNodeID) { _, _ in
                syncVisualMotion(visible: visible)
            }
            .onChange(of: focusedNodeID) { _, newValue in
                if newValue == nil {
                    stopFollowingFocusedNode()
                }
                syncVisualMotion(visible: visible)
            }
            .onChange(of: highlightedNodeIDs) { _, _ in
                syncVisualMotion(visible: visible)
            }
            .onChange(of: visible) { previous, visible in
                guard visible.width > 1, visible.height > 1 else {
                    return
                }
                physics.shift(by: currentViewport(in: visible).positionShift(from: previous))
                placeNodes(in: visible.size, preservingExisting: true)
                fitGraph(in: visible, animated: false)
                syncAccessibilitySnapshot()
                if pendingFocusCenter || isFollowingFocusedNode {
                    centerOnFocusedNode(in: visible, animated: false)
                }
                syncFrameDriver(visible: visible)
            }
            .onChange(of: graph.layoutKey) { _, _ in
                renderIndex = IngredientGraphRenderIndex(graph: graph)
                placeNodes(in: visible.size, preservingExisting: true)
                fitGraph(in: visible, animated: !reduceMotion)
                syncAccessibilitySnapshot()
                syncVisualMotion(visible: visible)
                hoveredNodeID = nil
                if pendingFocusCenter || isFollowingFocusedNode {
                    centerOnFocusedNode(in: visible, animated: false)
                }
                syncFrameDriver(visible: visible)
            }
            .onChange(of: focusRequestID) { _, _ in
                guard focusedNodeID != nil else {
                    return
                }
                pendingFocusCenter = true
                centerOnFocusedNode(in: visible, animated: !reduceMotion)
                syncFrameDriver(visible: visible)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var activeRenderIndex: IngredientGraphRenderIndex {
        renderIndex.layoutKey == graph.layoutKey ? renderIndex : IngredientGraphRenderIndex(graph: graph)
    }

    //* draws the graph at its zoomed size, since a scale effect would stretch the canvas and the bubbles' icons and labels as bitmaps
    private func graphContent(visible: CGRect, size: CGSize? = nil, scale: CGFloat = 1, offset: CGSize = .zero) -> some View {
        let index = activeRenderIndex
        let physicsSnapshot = physics
        let dragID = draggingNodeID
        let focusID = focusNodeID()
        let highlighted = highlightedNodeIDs
        let highlights = computeHighlights(index: index, highlighted: highlighted, focusID: focusID)
        visualMotion.ensureTargets(
            nodes: index.nodes,
            highlights: highlights,
            draggingID: dragID,
            reduceMotion: reduceMotion
        )

        return IngredientGraphCanvasSurface(
            index: index,
            physics: physicsSnapshot,
            motionTick: motionTick,
            visualMotion: visualMotion,
            highlights: highlights,
            highlighted: highlighted,
            focusID: focusID,
            dragID: dragID,
            visible: visible,
            canvasSize: size ?? visible.size,
            scale: scale,
            offset: offset,
            isAtRest: physicsSnapshot.isSettled && panStartOffset == nil && !isZooming,
            isZooming: isZooming,
            labelSize: Self.labelSize
        )
    }

    private func focusNodeID() -> String? {
        draggingNodeID ?? hoveredNodeID ?? focusedNodeID
    }

    private func computeHighlights(
        index: IngredientGraphRenderIndex,
        highlighted: Set<String>?,
        focusID: String?
    ) -> [IngredientGraphNodeHighlight] {
        let focusIndex = highlighted == nil ? focusID.flatMap { index.indexByID[$0] } : nil
        let neighborSet = focusIndex.map { index.neighbors[$0] } ?? []
        var result = Array(repeating: IngredientGraphNodeHighlight.normal, count: index.nodes.count)
        for i in index.nodes.indices {
            if let highlighted {
                result[i] = highlighted.contains(index.nodes[i].id) ? .normal : .dimmed
            } else if let focusIndex {
                if i == focusIndex {
                    result[i] = .focused
                } else {
                    result[i] = neighborSet.contains(i) ? .connected : .dimmed
                }
            }
        }
        return result
    }

    private func refreshHoveredNode(visible: CGRect) {
        guard let hoverViewportPoint else {
            return
        }

        updateHoveredNode(atViewportPoint: hoverViewportPoint, visible: visible)
    }

    private func hitNode(
        atViewportPoint viewportPoint: CGPoint,
        visible: CGRect,
        includeLabels: Bool
    ) -> IngredientGraphNode? {
        guard viewportPoint.y >= visible.minY + IngredientGraphPhysics.headerHeight else { return nil }
        let index = activeRenderIndex
        let viewport = currentViewport(in: visible)
        let graphPoint = viewport.graphPoint(for: viewportPoint)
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

            let rank = nodeHitRank(index: i, node: node, focusIndex: focusIndex, neighborSet: neighborSet)
            if rank > bestRank || (rank == bestRank && distanceSquared < bestDistanceSquared) {
                bestRank = rank
                bestDistanceSquared = distanceSquared
                bestNode = node
            }
        }

        if let bestNode {
            return bestNode
        }
        guard includeLabels else {
            return nil
        }

        let zoom = physics.scale * viewport.scale
        let labelFontSize = Self.labelSize * zoom
        let labelHeight = max(14 * zoom, labelFontSize * 1.4)
        let maxLabelWidth = IngredientGraphPhysics.labelWidth * zoom

        for i in index.nodes.indices {
            let node = index.nodes[i]
            guard let center = physics.position(of: node.id) else {
                continue
            }

            let screenCenter = viewport.canvasPoint(for: center)
            let baseRadius = index.baseRadii[i] * zoom
            let isFocused = i == focusIndex
            let boxWidth = isFocused
                ? max(maxLabelWidth, IngredientGraphLabelCache.measuredWidth(node.label, fontSize: labelFontSize))
                : maxLabelWidth
            let labelRect = CGRect(
                x: screenCenter.x - boxWidth / 2,
                y: screenCenter.y + baseRadius + 5 * zoom,
                width: boxWidth,
                height: labelHeight
            )
            guard labelRect.contains(viewportPoint) else {
                continue
            }

            let dx = viewportPoint.x - labelRect.midX
            let dy = viewportPoint.y - labelRect.midY
            let distanceSquared = dx * dx + dy * dy
            let rank = nodeHitRank(index: i, node: node, focusIndex: focusIndex, neighborSet: neighborSet)
            if rank > bestRank || (rank == bestRank && distanceSquared < bestDistanceSquared) {
                bestRank = rank
                bestDistanceSquared = distanceSquared
                bestNode = node
            }
        }

        return bestNode
    }

    private func nodeHitRank(
        index: Int,
        node: IngredientGraphNode,
        focusIndex: Int?,
        neighborSet: Set<Int>
    ) -> Int {
        if draggingNodeID == node.id {
            return 3
        }
        if index == focusIndex {
            return 2
        }
        if let highlightedNodeIDs {
            return highlightedNodeIDs.contains(node.id) ? 1 : 0
        }
        if focusIndex != nil {
            return neighborSet.contains(index) ? 1 : 0
        }
        return 1
    }

    private func updateHoveredNode(atViewportPoint viewportPoint: CGPoint, visible: CGRect) {
        if draggingNodeID != nil {
            return
        }

        let nextHoveredNodeID = hitNode(atViewportPoint: viewportPoint, visible: visible, includeLabels: false)?.id
        guard hoveredNodeID != nextHoveredNodeID else {
            return
        }

        hoveredNodeID = nextHoveredNodeID
    }

    private func canvasGesture(visible: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("ingredientGraphViewport"))
            .onChanged { value in
                stopFollowingFocusedNode()
                var activePress = press
                if activePress == nil, panStartOffset == nil {
                    if let hit = hitNode(atViewportPoint: value.startLocation, visible: visible, includeLabels: true) {
                        activePress = IngredientGraphPress(nodeID: hit.id, start: value.startLocation)
                    }
                }

                var transaction = Transaction()
                transaction.disablesAnimations = true

                if var held = activePress {
                    held.move(to: value.location)
                    if held.shakes(at: value.location, time: value.time),
                       let shaken = activeRenderIndex.indexByID[held.nodeID].map({ activeRenderIndex.nodes[$0] }),
                       let next = onNodeShake(shaken) {
                        held.nodeID = next
                    }
                    let node = activeRenderIndex.indexByID[held.nodeID].map { activeRenderIndex.nodes[$0] }
                    withTransaction(transaction) {
                        if held.isDrag {
                            fitsGraph = false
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
                            syncAccessibilitySnapshot()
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
                        fitsGraph = false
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
                stopFollowingFocusedNode()
                if var released = press {
                    released.move(to: value.location)
                    let clickedNode = activeRenderIndex.indexByID[released.nodeID].map { activeRenderIndex.nodes[$0] }
                    press = nil
                    draggingNodeID = nil
                    physics.release()
                    if reduceMotion {
                        physics.settle()
                        syncAccessibilitySnapshot()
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

    private func stopFollowingFocusedNode() {
        guard isFollowingFocusedNode || followResumeDate != nil else {
            return
        }
        isFollowingFocusedNode = false
        followResumeDate = nil
    }

    private func centerOnFocusedNode(in visible: CGRect, animated: Bool) {
        guard visible.width > 1,
              visible.height > 1,
              let focusedNodeID,
              let point = physics.position(of: focusedNodeID) else {
            return
        }

        fitsGraph = false
        var viewport = currentViewport(in: visible)
        // a library that had to shrink to fit needs more zoom for the same size
        viewport.focus(on: point, minimumScale: 1.25 / physics.scale)
        pendingFocusCenter = false
        isFollowingFocusedNode = !physics.isSettled
        followResumeDate = (!physics.isSettled && animated) ? Date().addingTimeInterval(0.28) : nil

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

    private func followFocusedNode(in visible: CGRect, at date: Date) {
        guard isFollowingFocusedNode,
              visible.width > 1,
              visible.height > 1,
              let focusedNodeID,
              let point = physics.position(of: focusedNodeID) else {
            stopFollowingFocusedNode()
            return
        }

        if let resumeDate = followResumeDate, date < resumeDate {
            return
        }

        followResumeDate = nil
        var viewport = currentViewport(in: visible)
        viewport.focus(on: point, minimumScale: 1.25 / physics.scale)
        viewportScale = viewport.scale
        viewportOffset = viewport.offset
        if physics.isSettled {
            isFollowingFocusedNode = false
        }
    }

    private func zoomViewport(by factor: CGFloat, at anchor: CGPoint, visible: CGRect) {
        stopFollowingFocusedNode()
        let current = currentViewport(in: visible)
        var zoomed = current
        zoomed.zoom(by: factor, at: anchor)

        guard zoomed != current else {
            return
        }

        var transaction = Transaction()
        transaction.disablesAnimations = true

        withTransaction(transaction) {
            fitsGraph = false
            isZooming = true
            viewportOffset = zoomed.offset
            viewportScale = zoomed.scale
        }
        zoomSettleTask?.cancel()
        zoomSettleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else {
                return
            }
            isZooming = false
        }
        refreshHoveredNode(visible: visible)
    }

    private func placeNodes(in canvasSize: CGSize, preservingExisting: Bool) {
        physics = IngredientGraphPhysics(graph: graph, size: canvasSize, keeping: preservingExisting ? physics : nil)
        if reduceMotion {
            physics.settle()
        }
    }

    //* fits the view to where the nodes will come to rest, so it holds still while they move
    private func fitGraph(in visible: CGRect, animated: Bool) {
        guard fitsGraph else { return }
        var viewport = currentViewport(in: visible)
        viewport.fit(physics.settled.bounds)
        var transaction = Transaction(animation: animated ? .easeInOut(duration: 0.28) : nil)
        transaction.disablesAnimations = !animated
        withTransaction(transaction) {
            viewportScale = viewport.scale
            viewportOffset = viewport.offset
        }
    }

    private func syncAccessibilitySnapshot() {
        accessibilityPositions = physics.positions
        accessibilityScale = physics.scale
    }

    private func syncVisualMotion(visible: CGRect) {
        let index = activeRenderIndex
        let highlights = computeHighlights(index: index, highlighted: highlightedNodeIDs, focusID: focusNodeID())
        visualMotion.updateTargets(
            nodes: index.nodes,
            highlights: highlights,
            draggingID: draggingNodeID,
            reduceMotion: reduceMotion
        )
        syncFrameDriver(visible: visible)
    }

    private func stepFrame(at date: Date, visible: CGRect) {
        let elapsed = date.timeIntervalSince(lastFrameDate ?? date)
        lastFrameDate = date
        let dt = CGFloat(min(max(elapsed, 1 / 120), 1 / 30))

        var transaction = Transaction()
        transaction.disablesAnimations = true

        withTransaction(transaction) {
            let physicsActive = !physics.isSettled
            if physicsActive {
                physics.step(deltaTime: dt)
            }
            if isFollowingFocusedNode {
                followFocusedNode(in: visible, at: date)
            }
            if visualMotion.isAnimating {
                visualMotion.step(deltaTime: dt)
                if !physicsActive {
                    motionTick &+= 1
                }
            }
        }
        if !physics.isSettled {
            refreshHoveredNode(visible: visible)
        }
        if physics.isSettled && !visualMotion.isAnimating && !isFollowingFocusedNode {
            frameDriver.stop()
        }
    }

    private func syncFrameDriver(visible: CGRect) {
        if physics.isSettled && !visualMotion.isAnimating && !isFollowingFocusedNode {
            frameDriver.stop()
        } else {
            if !frameDriver.isRunning {
                lastFrameDate = .now
            }
            frameDriver.start {
                stepFrame(at: .now, visible: visible)
            }
        }
    }
}

//* drives 60 Hz physics and highlight transitions on the main run loop outside SwiftUI's render pass
@MainActor
private final class IngredientGraphFrameDriver {
    private var timer: Timer?
    private var onTick: (() -> Void)?

    var isRunning: Bool {
        timer != nil
    }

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

//* tracks each node's 0.2 s highlight fade and press spring so the canvas keeps smooth motion without per-node views
@MainActor
private final class IngredientGraphVisualMotion {
    struct VisualState {
        var fillOpacity: Double
        var iconOpacity: Double
        var layerOpacity: Double
        var labelOpacity: Double
        var shadowOpacity: Double
        var shadowRadius: CGFloat
        var saturation: Float
        var brightness: Float
        var pop: CGFloat
    }

    private struct HighlightValues {
        let fill: Double
        let icon: Double
        let layer: Double
        let label: Double
        let shadow: Double
        let saturation: Float
        let brightness: Float
        let scale: CGFloat

        static func target(for highlight: IngredientGraphNodeHighlight) -> HighlightValues {
            switch highlight {
            case .normal:
                HighlightValues(fill: 1, icon: 1, layer: 1, label: 1, shadow: 0.18, saturation: 1, brightness: 0, scale: 1)
            case .focused:
                HighlightValues(fill: 1, icon: 1, layer: 1, label: 1, shadow: 0.18, saturation: 1, brightness: 0.06, scale: InteractionScale.hoveredNode)
            case .connected:
                HighlightValues(fill: 0.8, icon: 1, layer: 1, label: 1, shadow: 0.14, saturation: 1, brightness: 0, scale: 1)
            case .dimmed:
                HighlightValues(fill: 0.4, icon: 0.35, layer: 0.55, label: 0.3, shadow: 0.06, saturation: 0.25, brightness: 0, scale: 0.94)
            }
        }

        static func lerp(_ a: HighlightValues, _ b: HighlightValues, t: Double) -> HighlightValues {
            let f = Float(t)
            let g = CGFloat(t)
            return HighlightValues(
                fill: a.fill + (b.fill - a.fill) * t,
                icon: a.icon + (b.icon - a.icon) * t,
                layer: a.layer + (b.layer - a.layer) * t,
                label: a.label + (b.label - a.label) * t,
                shadow: a.shadow + (b.shadow - a.shadow) * t,
                saturation: a.saturation + (b.saturation - a.saturation) * f,
                brightness: a.brightness + (b.brightness - a.brightness) * f,
                scale: a.scale + (b.scale - a.scale) * g
            )
        }
    }

    private struct NodeMotion {
        var targetHighlight: IngredientGraphNodeHighlight
        var from: HighlightValues
        var to: HighlightValues
        var current: HighlightValues
        var elapsed: CGFloat
        var targetDragging: Bool
        var dragProgress: CGFloat
        var dragVelocity: CGFloat

        var isAnimating: Bool {
            elapsed < 0.2
                || abs(dragProgress - (targetDragging ? 1 : 0)) > 0.001
                || abs(dragVelocity) > 0.01
        }
    }

    private static let highlightDuration: CGFloat = 0.2
    private static let springOmega: CGFloat = 2 * .pi / 0.28
    private static let springDamping: CGFloat = 2 * 0.72 * (2 * .pi / 0.28)
    private static let springStiffness: CGFloat = (2 * .pi / 0.28) * (2 * .pi / 0.28)

    private var nodes: [String: NodeMotion] = [:]
    private(set) var isAnimating = false

    func ensureTargets(
        nodes list: [IngredientGraphNode],
        highlights: [IngredientGraphNodeHighlight],
        draggingID: String?,
        reduceMotion: Bool
    ) {
        if nodes.isEmpty {
            updateTargets(nodes: list, highlights: highlights, draggingID: draggingID, reduceMotion: true)
            return
        }
        updateTargets(nodes: list, highlights: highlights, draggingID: draggingID, reduceMotion: reduceMotion)
    }

    func updateTargets(
        nodes list: [IngredientGraphNode],
        highlights: [IngredientGraphNodeHighlight],
        draggingID: String?,
        reduceMotion: Bool
    ) {
        var next: [String: NodeMotion] = [:]
        next.reserveCapacity(list.count)
        var animating = false

        for i in list.indices {
            let id = list[i].id
            let targetHighlight = highlights[i]
            let targetDragging = draggingID == id
            let targetValues = HighlightValues.target(for: targetHighlight)

            if var existing = nodes[id] {
                if existing.targetHighlight != targetHighlight {
                    existing.targetHighlight = targetHighlight
                    if reduceMotion {
                        existing.from = targetValues
                        existing.to = targetValues
                        existing.current = targetValues
                        existing.elapsed = Self.highlightDuration
                    } else {
                        existing.from = existing.current
                        existing.to = targetValues
                        existing.elapsed = 0
                    }
                }
                if existing.targetDragging != targetDragging {
                    existing.targetDragging = targetDragging
                    if reduceMotion {
                        existing.dragProgress = targetDragging ? 1 : 0
                        existing.dragVelocity = 0
                    }
                }
                if existing.isAnimating {
                    animating = true
                }
                next[id] = existing
            } else {
                next[id] = NodeMotion(
                    targetHighlight: targetHighlight,
                    from: targetValues,
                    to: targetValues,
                    current: targetValues,
                    elapsed: Self.highlightDuration,
                    targetDragging: targetDragging,
                    dragProgress: targetDragging ? 1 : 0,
                    dragVelocity: 0
                )
            }
        }

        nodes = next
        isAnimating = animating
    }

    func step(deltaTime dt: CGFloat) {
        var animating = false
        let subDt = dt / 2

        for id in nodes.keys {
            guard var m = nodes[id] else { continue }
            if m.elapsed < Self.highlightDuration {
                m.elapsed = min(Self.highlightDuration, m.elapsed + dt)
                let u = Double(m.elapsed / Self.highlightDuration)
                let ease = u * u * (3 - 2 * u)
                m.current = HighlightValues.lerp(m.from, m.to, t: ease)
            }
            let targetDrag: CGFloat = m.targetDragging ? 1 : 0
            if abs(m.dragProgress - targetDrag) > 0.001 || abs(m.dragVelocity) > 0.01 {
                for _ in 0..<2 {
                    let acc = -Self.springStiffness * (m.dragProgress - targetDrag) - Self.springDamping * m.dragVelocity
                    m.dragVelocity += acc * subDt
                    m.dragProgress += m.dragVelocity * subDt
                }
                if abs(m.dragProgress - targetDrag) <= 0.001 && abs(m.dragVelocity) <= 0.01 {
                    m.dragProgress = targetDrag
                    m.dragVelocity = 0
                }
            }
            if m.isAnimating {
                animating = true
            }
            nodes[id] = m
        }

        isAnimating = animating
    }

    func state(
        for id: String,
        fallbackHighlight: IngredientGraphNodeHighlight,
        fallbackDragging: Bool
    ) -> VisualState {
        let base: HighlightValues
        let drag: CGFloat
        if let m = nodes[id] {
            base = m.current
            drag = m.dragProgress
        } else {
            base = HighlightValues.target(for: fallbackHighlight)
            drag = fallbackDragging ? 1 : 0
        }
        let clampedDrag = max(0, min(1.2, drag))
        let shadowOpacity = base.shadow + (0.35 - base.shadow) * Double(min(1, clampedDrag))
        let shadowRadius = 4 + 6 * clampedDrag
        let pop = base.scale + (InteractionScale.pressed - base.scale) * drag
        return VisualState(
            fillOpacity: base.fill,
            iconOpacity: base.icon,
            layerOpacity: base.layer,
            labelOpacity: base.label,
            shadowOpacity: shadowOpacity,
            shadowRadius: shadowRadius,
            saturation: base.saturation,
            brightness: base.brightness,
            pop: pop
        )
    }
}

//* exposes settled node frames to VoiceOver and UI tests without rebuilding per-node accessibility elements on drag frames
private struct IngredientGraphAccessibilityOverlay: View, Equatable {
    let nodes: [IngredientGraphNode]
    let baseRadii: [CGFloat]
    let positions: [String: CGPoint]
    let physicsScale: CGFloat
    let visible: CGRect
    let canvasSize: CGSize
    let viewportScale: CGFloat
    let viewportOffset: CGSize
    let hasClickHandler: Bool
    let onNodeClick: ((IngredientGraphNode) -> Void)?
    let onNodeShake: (IngredientGraphNode) -> String?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.nodes == rhs.nodes
            && lhs.baseRadii == rhs.baseRadii
            && lhs.positions == rhs.positions
            && lhs.physicsScale == rhs.physicsScale
            && lhs.visible == rhs.visible
            && lhs.canvasSize == rhs.canvasSize
            && lhs.viewportScale == rhs.viewportScale
            && lhs.viewportOffset == rhs.viewportOffset
            && lhs.hasClickHandler == rhs.hasClickHandler
    }

    var body: some View {
        let origin = CGPoint(x: visible.minX + viewportOffset.width, y: visible.minY + viewportOffset.height)
        let zoom = physicsScale * viewportScale

        ZStack(alignment: .topLeading) {
            ForEach(Array(nodes.enumerated()), id: \.element.id) { offset, node in
                let center = positions[node.id] ?? CGPoint(x: visible.width / 2, y: visible.height / 2)
                let r = baseRadii[offset] * zoom
                Color.clear
                    .frame(width: r * 2, height: r * 2)
                    .position(x: origin.x + center.x * viewportScale, y: origin.y + center.y * viewportScale)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(node.label)
                    .accessibilityValue(node.occurrenceCount == 1 ? "In 1 recipe" : "In \(node.occurrenceCount) recipes")
                    .accessibilityAddTraits(hasClickHandler ? .isButton : [])
                    .accessibilityAction {
                        onNodeClick?(node)
                    }
                    .accessibilityActions {
                        if node.baseID != nil {
                            Button("Join Kinds") { _ = onNodeShake(node) }
                        } else if node.canSplit {
                            Button("Split into Kinds") { _ = onNodeShake(node) }
                        }
                    }
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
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
        let lineWidth: CGFloat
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
            indexedEdges.append(Edge(
                source: source,
                target: target,
                recipeBucket: min(max(edge.recipeCount, 1), 6),
                lineWidth: graph.lineWidth(for: edge)
            ))
        }
        edges = indexedEdges
        neighbors = adj
    }
}

//* reads color scheme and display scale inside a mounted view body so both live windows and ImageRenderer get exact colors
private struct IngredientGraphCanvasSurface: View {
    let index: IngredientGraphRenderIndex
    let physics: IngredientGraphPhysics
    let motionTick: UInt64
    let visualMotion: IngredientGraphVisualMotion
    let highlights: [IngredientGraphNodeHighlight]
    let highlighted: Set<String>?
    let focusID: String?
    let dragID: String?
    let visible: CGRect
    let canvasSize: CGSize
    let scale: CGFloat
    let offset: CGSize
    let isAtRest: Bool
    let isZooming: Bool
    let labelSize: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let _ = motionTick
        let origin = CGPoint(x: visible.minX + offset.width, y: visible.minY + offset.height)
        let zoom = physics.scale * scale
        let pixelScale = max(1, displayScale)
        let palette = IngredientGraphCanvasPalette(
            theme: ThemeStore.shared.selection.active,
            colorScheme: colorScheme
        )

        Canvas { context, _ in
            let fallbackCenter = CGPoint(x: visible.width / 2, y: visible.height / 2)
            let centers = index.nodes.map { physics.position(of: $0.id) ?? fallbackCenter }
            let graphRadii = index.baseRadii.map { $0 * physics.scale }

            var edgeContext = context
            edgeContext.translateBy(x: origin.x, y: origin.y)
            edgeContext.scaleBy(x: scale, y: scale)
            drawEdges(
                in: &edgeContext,
                centers: centers,
                radii: graphRadii,
                palette: palette
            )

            drawNodes(
                in: &context,
                centers: centers,
                origin: origin,
                zoom: zoom,
                pixelScale: pixelScale,
                palette: palette
            )
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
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

    private func drawEdges(
        in context: inout GraphicsContext,
        centers: [CGPoint],
        radii: [CGFloat],
        palette: IngredientGraphCanvasPalette
    ) {
        let focusIndex = highlighted == nil ? focusID.flatMap { index.indexByID[$0] } : nil
        let focusColor = focusIndex.flatMap { index.nodes[$0].category }.map { palette.sign(for: $0) } ?? palette.text

        // pre-resolve sRGB shadings once per bucket so individual edge strokes compound at crossings without AppKit lookups
        var normalShadings: [GraphicsContext.Shading] = []
        var dimmedShadings: [GraphicsContext.Shading] = []
        var focusedShadings: [GraphicsContext.Shading] = []
        normalShadings.reserveCapacity(6)
        dimmedShadings.reserveCapacity(6)
        focusedShadings.reserveCapacity(6)
        for bucket in 1...6 {
            let baseOpacity = min(0.05 + Double(bucket) * 0.06, 0.4)
            normalShadings.append(.color(palette.color(palette.text, opacity: baseOpacity)))
            dimmedShadings.append(.color(palette.color(palette.text, opacity: baseOpacity * 0.12)))
            focusedShadings.append(.color(palette.color(focusColor, opacity: min(0.35 + baseOpacity, 0.9))))
        }

        for edge in index.edges {
            guard let endpoints = edgeEndpoints(
                from: centers[edge.source],
                sourceRadius: radii[edge.source],
                to: centers[edge.target],
                targetRadius: radii[edge.target]
            ) else {
                continue
            }

            let shading: GraphicsContext.Shading
            let slot = edge.recipeBucket - 1
            if let highlighted {
                let isEmphasized = highlighted.contains(index.nodes[edge.source].id)
                    && highlighted.contains(index.nodes[edge.target].id)
                shading = isEmphasized ? normalShadings[slot] : dimmedShadings[slot]
            } else if let focusIndex {
                let isIncident = edge.source == focusIndex || edge.target == focusIndex
                shading = isIncident ? focusedShadings[slot] : dimmedShadings[slot]
            } else {
                shading = normalShadings[slot]
            }

            var path = Path()
            path.move(to: endpoints.start)
            path.addLine(to: endpoints.end)
            context.stroke(path, with: shading, lineWidth: edge.lineWidth)
        }
    }

    private func drawNodes(
        in context: inout GraphicsContext,
        centers: [CGPoint],
        origin: CGPoint,
        zoom: CGFloat,
        pixelScale: CGFloat,
        palette: IngredientGraphCanvasPalette
    ) {
        var dimmedOrder: [Int] = []
        var normalOrder: [Int] = []
        var focusedOrder: [Int] = []
        var draggingOrder: [Int] = []

        for i in index.nodes.indices {
            let node = index.nodes[i]
            let state = highlights[i]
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

        let labelFontSize = labelSize * zoom
        let maxLabelWidth = IngredientGraphPhysics.labelWidth * zoom
        let labelNSNormal = palette.labelNSColor(isFocused: false)
        let labelNSFocused = palette.labelNSColor(isFocused: true)

        let drawOrder = dimmedOrder + normalOrder + focusedOrder + draggingOrder
        for i in drawOrder {
            let node = index.nodes[i]
            let state = highlights[i]
            let isFocused = state == .focused
            let motion = visualMotion.state(for: node.id, fallbackHighlight: state, fallbackDragging: dragID == node.id)

            let center = CGPoint(x: origin.x + centers[i].x * scale, y: origin.y + centers[i].y * scale)
            let baseRadius = index.baseRadii[i] * zoom
            let pop = motion.pop
            let drawnRadius = baseRadius * pop
            let layerOpacity = motion.layerOpacity
            let fillOpacity = motion.fillOpacity
            let iconOpacity = motion.iconOpacity
            let shadowOpacity = motion.shadowOpacity
            let shadowRadius = motion.shadowRadius * zoom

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
            let nodeBase = palette.nodeBase(
                for: node.category,
                saturation: motion.saturation,
                brightness: motion.brightness
            )
            let peakAlpha = shadowOpacity * layerOpacity
            let gradient = Gradient(stops: [
                .init(color: palette.color(nodeBase, opacity: peakAlpha), location: 0),
                .init(color: palette.color(nodeBase, opacity: peakAlpha * 0.62), location: 0.35),
                .init(color: palette.color(nodeBase, opacity: peakAlpha * 0.24), location: 0.68),
                .init(color: palette.color(nodeBase, opacity: peakAlpha * 0.05), location: 0.88),
                .init(color: palette.color(nodeBase, opacity: 0), location: 1)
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
                with: .color(palette.occlusionColor(
                    saturation: motion.saturation,
                    brightness: motion.brightness,
                    opacity: layerOpacity
                ))
            )
            context.fill(
                circlePath,
                with: .color(palette.color(nodeBase, opacity: fillOpacity * layerOpacity))
            )

            let iconSize = drawnRadius * 1.1
            let iconRect = CGRect(
                x: center.x - iconSize / 2,
                y: center.y - iconSize / 2,
                width: iconSize,
                height: iconSize
            )
            let iconStyle: IngredientGraphIconCache.Style = motion.saturation < 0.6 ? .dimmed : (motion.brightness > 0.03 ? .focused : .normal)
            if let cachedIcon = IngredientGraphIconCache.image(
                for: node.name,
                style: iconStyle,
                drawnPoints: iconSize,
                displayScale: pixelScale
            ) {
                context.opacity = iconOpacity * layerOpacity
                context.draw(cachedIcon, in: iconRect)
                context.opacity = 1
            }

            let labelStyle = motion.brightness > 0.03 ? 1 : 0
            let labelNSColor = labelStyle == 1 ? labelNSFocused : labelNSNormal
            if let cachedLabel = IngredientGraphLabelCache.image(
                for: node.label,
                isFocused: isFocused,
                maxWidth: maxLabelWidth,
                fontSize: labelFontSize,
                baseLabelSize: labelSize,
                color: labelNSColor,
                appearanceKey: palette.appearanceKey,
                style: labelStyle,
                displayScale: pixelScale,
                isZooming: isZooming
            ) {
                let rawX = center.x - cachedLabel.drawSize.width / 2
                let rawY = center.y + baseRadius + 5 * zoom - 1
                let labelX = isAtRest ? (rawX * pixelScale).rounded() / pixelScale : rawX
                let labelY = isAtRest ? (rawY * pixelScale).rounded() / pixelScale : rawY
                let labelRect = CGRect(
                    x: labelX,
                    y: labelY,
                    width: cachedLabel.drawSize.width,
                    height: cachedLabel.drawSize.height
                )
                context.opacity = motion.labelOpacity * layerOpacity
                context.draw(cachedLabel.image, in: labelRect)
                context.opacity = 1
            }
        }
    }
}

//* computes exact sRGB colors from the active theme and color scheme so canvas frames skip AppKit appearance lookups
private struct IngredientGraphCanvasPalette {
    let appearanceKey: Int
    let isDark: Bool
    let background: ThemeColor
    let text: ThemeColor
    let fallbackAccent: ThemeColor

    init(theme: AppTheme, colorScheme: ColorScheme) {
        let dark = colorScheme == .dark
        isDark = dark
        appearanceKey = dark ? 1 : 0
        background = dark ? theme.dark.background : theme.light.background
        text = dark ? .cream : .ink
        fallbackAccent = dark ? .hex(0xA7B48C) : .hex(0xB9C49C)
    }

    func sign(for category: IngredientCategory) -> ThemeColor {
        isDark ? category.accent : category.deep
    }

    func nodeBase(for category: IngredientCategory?, saturation: Float, brightness: Float) -> ThemeColor {
        Self.transform(category?.accent ?? fallbackAccent, saturation: saturation, brightness: brightness)
    }

    func occlusionColor(saturation: Float, brightness: Float, opacity: Double) -> Color {
        color(Self.transform(background, saturation: saturation, brightness: brightness), opacity: opacity)
    }

    func labelNSColor(isFocused: Bool) -> NSColor {
        let adjusted = Self.transform(text, saturation: 1, brightness: isFocused ? 0.06 : 0)
        return NSColor(srgbRed: adjusted.red, green: adjusted.green, blue: adjusted.blue, alpha: adjusted.alpha)
    }

    func color(_ tone: ThemeColor, opacity: Double) -> Color {
        Color(.sRGB, red: tone.red, green: tone.green, blue: tone.blue, opacity: tone.alpha * opacity)
    }

    private static func transform(_ tone: ThemeColor, saturation: Float, brightness: Float) -> ThemeColor {
        guard abs(saturation - 1) > 0.001 || abs(brightness) > 0.001 else {
            return tone
        }
        var r = tone.red
        var g = tone.green
        var b = tone.blue
        if abs(saturation - 1) > 0.001 {
            let sat = Double(saturation)
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            r = luma + (r - luma) * sat
            g = luma + (g - luma) * sat
            b = luma + (b - luma) * sat
        }
        if abs(brightness) > 0.001 {
            let delta = Double(brightness)
            r = min(1, max(0, r + delta))
            g = min(1, max(0, g + delta))
            b = min(1, max(0, b + delta))
        }
        return ThemeColor(red: r, green: g, blue: b, alpha: tone.alpha)
    }
}

//* rasterizes each food icon per pixel-size bucket so zooming stays crisp without vector re-renders while dragging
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
        let pixels: Int
    }

    private static var cache: [Key: Image] = [:]

    static func image(for ingredient: String, style: Style, drawnPoints: CGFloat, displayScale: CGFloat) -> Image? {
        let assetName = IngredientIcon.name(for: ingredient)
        let pixels = pixelBucket(for: drawnPoints, displayScale: displayScale)
        let key = Key(assetName: assetName, style: style, pixels: pixels)
        if let cached = cache[key] {
            return cached
        }
        if cache.count > 512 {
            cache.removeAll(keepingCapacity: true)
        }
        guard let source = NSImage(named: NSImage.Name(assetName)) else {
            return nil
        }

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
        let image = Image(decorative: cgImage, scale: max(1, displayScale))
        cache[key] = image
        return image
    }

    private static func pixelBucket(for points: CGFloat, displayScale: CGFloat) -> Int {
        let needed = Int(ceil(points * max(1, displayScale)))
        if needed <= 64 { return 64 }
        if needed <= 128 { return 128 }
        if needed <= 256 { return 256 }
        return 512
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

//* caches label bitmaps at exact screen pixels at rest and scales smoothly from size buckets while zooming
@MainActor
private enum IngredientGraphLabelCache {
    struct Entry {
        let image: Image
        let size: CGSize
    }

    struct ResolvedLabel {
        let image: Image
        let drawSize: CGSize
    }

    private struct TruncateKey: Hashable {
        let text: String
        let fontCentiPt: Int
        let widthPt: Int
    }

    private struct BitmapKey: Hashable {
        let text: String
        let fontCentiPt: Int
        let scaleHalf: Int
        let appearanceKey: Int
        let style: Int
    }

    private static var truncatedCache: [TruncateKey: String] = [:]
    private static var bitmapCache: [BitmapKey: Entry] = [:]
    private static var widthCache: [TruncateKey: CGFloat] = [:]

    static func measuredWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        let clampedFont = max(1, fontSize)
        let centi = Int((clampedFont * 100).rounded())
        let key = TruncateKey(text: text, fontCentiPt: centi, widthPt: 0)
        if let cached = widthCache[key] {
            return cached
        }
        if widthCache.count > 1024 {
            widthCache.removeAll(keepingCapacity: true)
        }
        let font = NSFont.systemFont(ofSize: CGFloat(centi) / 100, weight: .semibold)
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        widthCache[key] = width
        return width
    }

    static func image(
        for text: String,
        isFocused: Bool,
        maxWidth: CGFloat,
        fontSize: CGFloat,
        baseLabelSize: CGFloat,
        color: NSColor,
        appearanceKey: Int,
        style: Int,
        displayScale: CGFloat,
        isZooming: Bool
    ) -> ResolvedLabel? {
        let clampedFont = max(1, fontSize)
        let scale = max(1, displayScale)
        let displayText: String
        if isFocused {
            displayText = text
        } else if isZooming {
            displayText = truncated(text, maxWidth: IngredientGraphPhysics.labelWidth, fontSize: baseLabelSize)
        } else {
            displayText = truncated(text, maxWidth: maxWidth, fontSize: clampedFont)
        }

        let rasterFont: CGFloat = isZooming ? zoomBucket(for: clampedFont) : clampedFont
        let entry = bitmap(
            for: displayText,
            fontSize: rasterFont,
            color: color,
            appearanceKey: appearanceKey,
            style: style,
            displayScale: scale
        )
        guard let entry else {
            return nil
        }

        if isZooming {
            let ratio = clampedFont / rasterFont
            return ResolvedLabel(
                image: entry.image,
                drawSize: CGSize(width: entry.size.width * ratio, height: entry.size.height * ratio)
            )
        }
        return ResolvedLabel(image: entry.image, drawSize: entry.size)
    }

    private static func zoomBucket(for fontSize: CGFloat) -> CGFloat {
        for bucket in [CGFloat(8), 12, 18, 28, 44] where fontSize <= bucket {
            return bucket
        }
        return 44
    }

    private static func bitmap(
        for displayText: String,
        fontSize: CGFloat,
        color: NSColor,
        appearanceKey: Int,
        style: Int,
        displayScale: CGFloat
    ) -> Entry? {
        let fontCentiPt = Int((fontSize * 100).rounded())
        let scaleHalf = Int((displayScale * 2).rounded())
        let key = BitmapKey(
            text: displayText,
            fontCentiPt: fontCentiPt,
            scaleHalf: scaleHalf,
            appearanceKey: appearanceKey,
            style: style
        )
        if let cached = bitmapCache[key] {
            return cached
        }
        if bitmapCache.count > 1024 {
            bitmapCache.removeAll(keepingCapacity: true)
        }

        let exactFont = CGFloat(fontCentiPt) / 100
        let font = NSFont.systemFont(ofSize: exactFont, weight: .semibold)
        let attributed = NSAttributedString(string: displayText, attributes: [
            .font: font,
            .foregroundColor: color
        ])
        let measured = attributed.size()
        let widthPt = ceil(measured.width * displayScale) / displayScale + 2
        let heightPt = ceil(measured.height * displayScale) / displayScale + 2
        let widthPx = max(2, Int((widthPt * displayScale).rounded()))
        let heightPx = max(2, Int((heightPt * displayScale).rounded()))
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

        context.scaleBy(x: displayScale, y: displayScale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        attributed.draw(at: NSPoint(x: 1, y: 1))
        NSGraphicsContext.restoreGraphicsState()

        guard let cgImage = context.makeImage() else {
            return nil
        }
        let entry = Entry(
            image: Image(decorative: cgImage, scale: displayScale),
            size: CGSize(width: CGFloat(widthPx) / displayScale, height: CGFloat(heightPx) / displayScale)
        )
        bitmapCache[key] = entry
        return entry
    }

    private static func truncated(_ text: String, maxWidth: CGFloat, fontSize: CGFloat) -> String {
        let centi = Int((max(1, fontSize) * 100).rounded())
        let key = TruncateKey(text: text, fontCentiPt: centi, widthPt: Int(maxWidth.rounded()))
        if let cached = truncatedCache[key] {
            return cached
        }
        if truncatedCache.count > 1024 {
            truncatedCache.removeAll(keepingCapacity: true)
        }

        let font = NSFont.systemFont(ofSize: CGFloat(centi) / 100, weight: .semibold)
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
