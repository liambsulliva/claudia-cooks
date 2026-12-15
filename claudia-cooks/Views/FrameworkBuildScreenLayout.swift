import SwiftUI

struct FrameworkBuildScreenLayout {
    static let sidebarMinWidth: CGFloat = 215
    static let sidebarIdealWidth: CGFloat = 248
    static let sidebarMaxWidth: CGFloat = 300
    static let sidebarAutoCollapseWidth: CGFloat = 1000
    static let sidebarAutoExpandWidth: CGFloat = 1040
    static let builderPanelContentPadding: CGFloat = 16

    static let minimumSplitWidth: CGFloat = 680
    static let drawerScreenShare: CGFloat = 0.55
    static let maximumDrawerWindowWidth: CGFloat = 1440
    static let dockBottomMargin: CGFloat = 14
    static let maximumDrawerPaperWidth: CGFloat = 760

    let usesDrawer: Bool
    let compactDock: Bool
    let builder: CGRect
    let preview: CGRect
    let covered: CGFloat

    //* below 500, half-width cards fit only one ingredient chip per row
    var singleColumn: Bool { builder.width < 500 }

    init(size: CGSize, dockHeight: CGFloat, windowWidth: CGFloat, screenWidth: CGFloat) {
        let inner = CGSize(
            width: max(size.width - 24, 0),
            height: max(size.height - 8 - Self.dockBottomMargin, 0)
        )
        usesDrawer = inner.width < Self.minimumSplitWidth
            || inner.height > min(inner.width, 1660) * 1.3
            || windowWidth <= min(screenWidth * Self.drawerScreenShare, Self.maximumDrawerWindowWidth)
        compactDock = usesDrawer && inner.height < 670

        if usesDrawer {
            let visiblePaper = floor(inner.height * 0.42)
            let top = 8 + visiblePaper
            covered = 40
            builder = CGRect(x: 0, y: top, width: size.width, height: max(size.height - top, 0))
            preview = CGRect(x: 12, y: 8, width: inner.width, height: visiblePaper + covered)
        } else {
            let width = min(inner.width, 1660)
            let height = max(inner.height - dockHeight - 12, 0)
            let gap = min(24, width * 0.02, inner.height * 0.025)
            let available = width - gap
            let ideal = (inner.height - 142) * 0.77 + 40
            let paper = min(max(ideal, available * 0.43, 300), available * 0.54, available - 340)
            let x = (size.width - width) / 2
            covered = 0
            builder = CGRect(x: x, y: 8, width: available - paper, height: height)
            preview = CGRect(x: x + width - paper, y: 8, width: paper, height: height)
        }
    }

    static func paper(size: CGSize, depth: Int, hasActions: Bool, covered: CGFloat = 0) -> (
        width: CGFloat, height: CGFloat, step: CGFloat, overhang: CGFloat, drop: CGFloat, actions: CGFloat
    ) {
        let actions: CGFloat = hasActions ? 42 : 0
        if covered > 0 {
            let step = min(12, max(0, size.width - 310) / 7)
            let overhang = CGFloat(depth) * step
            let width = min(maximumDrawerPaperWidth, max(1, size.width - overhang - 12))
            return (width, max(1, size.height - actions - 12), step, overhang, 0, actions)
        }

        let step = min(12, max(0, size.width - 310) / 7, max(0, size.height - 220) / 30)
        let overhang = CGFloat(depth) * step
        let availableWidth = max(1, size.width - overhang - 12)
        let tilt = sin(abs(sheetAngle(depth: depth, step: step)) * .pi / 180)
        let drop = overhang * 0.4 + availableWidth * 0.5 * tilt
        let availableHeight = max(1, size.height - actions - drop - 12)
        let width = min(availableWidth, max(360, availableHeight * 0.88, availableWidth * 0.85))
        return (width, min(availableHeight, width * 1.7), step, overhang, drop, actions)
    }

    static func sheetScale(depth: Int) -> CGFloat {
        1 - CGFloat(depth) * 0.012
    }

    static func sheetAngle(depth: Int, step: CGFloat) -> CGFloat {
        -CGFloat(depth) * step * 0.05
    }
}

/// Places the builder, paper preview and dock, in that order.
struct EditorPanelsLayout: Layout {
    let windowWidth: CGFloat
    let screenWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let dockProposal = ProposedViewSize(width: max(bounds.width - 48, 0), height: nil)
        let layout = FrameworkBuildScreenLayout(
            size: bounds.size,
            dockHeight: subviews[2].sizeThatFits(dockProposal).height,
            windowWidth: windowWidth,
            screenWidth: screenWidth
        )

        for (view, frame) in zip(subviews, [layout.builder, layout.preview]) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
        subviews[2].place(
            at: CGPoint(x: bounds.midX, y: bounds.maxY - FrameworkBuildScreenLayout.dockBottomMargin),
            anchor: .bottom,
            proposal: dockProposal
        )
    }
}
