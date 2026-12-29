import SwiftUI

struct FrameworkBuildScreenLayout {
    static let sidebarMinWidth: CGFloat = 215
    static let sidebarIdealWidth: CGFloat = 248
    static let sidebarToggleTrailing: CGFloat = 8
    static let sidebarMaxWidth: CGFloat = 300
    static let minimumEditorWidth: CGFloat = 704
    static let sidebarAutoCollapseWidth = minimumEditorWidth + sidebarMaxWidth + 1
    static let sidebarAutoExpandWidth = sidebarAutoCollapseWidth + 40
    static let builderPanelContentPadding: CGFloat = 16
    static let dockBottomMargin: CGFloat = 14
    //* how far the paper's bottom edge tucks under the dock
    static let paperDockOverlap: CGFloat = 24
    //* US Letter, width over height
    static let paperAspectRatio: CGFloat = 8.5 / 11.0
    static let formattingButtonSize: CGFloat = 26
    static let formattingButtonSpacing: CGFloat = 2
    static let queueRowHeight: CGFloat = 28
    static let queuePadding: CGFloat = 4
    static let minimumPreviewHeight: CGFloat = 260
    //* how many sheets show behind the open one
    static let maxStackDepth = 7

    let builder: CGRect
    let preview: CGRect

    //* below 500, half-width cards fit only one ingredient chip per row
    var singleColumn: Bool { builder.width < 500 }

    //* the builder scrolls under the floating dock, so its last card needs this much room to clear it
    static func builderBottomClearance(dockHeight: CGFloat) -> CGFloat {
        dockHeight + dockBottomMargin + 12
    }

    //* the most the dock and its queued prompts may take, so the paper above keeps its minimum height
    static func dockHeightLimit(editorHeight: CGFloat) -> CGFloat {
        max(editorHeight - 8 - dockBottomMargin - 12 - minimumPreviewHeight, 0)
    }

    //* the height of the queued prompts above the dock, which scroll once the dock reaches its limit
    static func queueHeight(rows: Int, dockHeight: CGFloat, limit: CGFloat) -> CGFloat {
        guard rows > 0 else { return 0 }
        let oneRow = queueRowHeight + 2 * queuePadding
        return min(CGFloat(rows) * queueRowHeight + 2 * queuePadding, max(limit - dockHeight, oneRow))
    }

    init(size: CGSize, dockHeight: CGFloat) {
        let inner = CGSize(
            width: max(size.width - 24, 0),
            height: max(size.height - 8 - Self.dockBottomMargin, 0)
        )
        let width = min(inner.width, 1660)
        let height = max(inner.height - dockHeight - 12, 0)
        let gap = min(24, width * 0.02, inner.height * 0.025)
        let available = width - gap
        let ideal = (inner.height - 142) * Self.paperAspectRatio + 40
        let paper = min(max(ideal, 300), available * 0.54, available - 340)
        let x = (size.width - width) / 2
        builder = CGRect(x: x, y: 8, width: available - paper, height: max(size.height - 8, 0))
        preview = CGRect(x: x + width - paper, y: 20 + Self.paperDockOverlap, width: paper, height: height)
    }

    static func paper(size: CGSize, depth: Int, hasActions: Bool) -> (
        width: CGFloat, height: CGFloat, step: CGFloat, overhang: CGFloat, drop: CGFloat, actions: CGFloat
    ) {
        let actions: CGFloat = hasActions ? 42 : 0
        let step = min(12, max(0, size.width - 310) / 7, max(0, size.height - 220) / 30)
        let overhang = CGFloat(depth) * step
        let availableWidth = max(1, size.width - overhang - 12)
        let tilt = sin(abs(sheetAngle(depth: depth, step: step)) * .pi / 180)
        let drop = overhang * 0.4 + availableWidth * 0.5 * tilt
        let availableHeight = max(1, size.height - actions - drop - 12)
        let width = min(availableWidth, availableHeight * paperAspectRatio)
        return (width, width / paperAspectRatio, step, overhang, drop, actions)
    }

    //* the room from the editor's top edge down to the servings and units row over the paper
    static func clearHeightAbovePaper(editorSize: CGSize, dockHeight: CGFloat, sheets: Int) -> CGFloat {
        let preview = FrameworkBuildScreenLayout(size: editorSize, dockHeight: dockHeight).preview
        let sheet = paper(size: preview.size, depth: min(max(sheets - 1, 0), maxStackDepth), hasActions: true)
        return preview.minY + max(0, (preview.height - sheet.actions - sheet.drop - sheet.height) / 2)
    }

    //* where the formatting buttons go, with x from the sheet's leading edge and y from its bottom edge
    //* leadingClearance is how far the dock reaches into the preview, from the preview's leading edge
    //* trailingWidth is what the button for the original file takes at the other end
    static func formattingBar(
        previewSize: CGSize, depth: Int, hasActions: Bool, leadingClearance: CGFloat, trailingWidth: CGFloat = 0
    ) -> (x: CGFloat, y: CGFloat, columns: Int) {
        func length(_ count: Int) -> CGFloat {
            CGFloat(count) * formattingButtonSize + CGFloat(count - 1) * formattingButtonSpacing
        }

        let sheet = paper(size: previewSize, depth: depth, hasActions: hasActions)
        let y = sheet.drop + 6
        let sheetX = (previewSize.width - sheet.overhang - sheet.width) / 2 + sheet.overhang
        let sheetBottom = (previewSize.height - sheet.actions - sheet.drop - sheet.height) / 2 + sheet.actions + sheet.height
        let isAboveDock = sheetBottom + y + formattingButtonSize <= previewSize.height - paperDockOverlap
        let lead = isAboveDock ? 0 : max(0, leadingClearance - sheetX)
        // the one row of six folds into shorter ones where the dock leaves less room
        let width = sheet.width - trailingWidth
        let columns = [6, 3].first { width - lead >= length($0) } ?? 2
        return (min(lead, max(0, width - length(columns))), y, columns)
    }

    static func sheetScale(depth: Int) -> CGFloat {
        1 - CGFloat(depth) * 0.012
    }

    static func sheetAngle(depth: Int, step: CGFloat) -> CGFloat {
        -CGFloat(depth) * step * 0.05
    }
}

//* a layout nothing around it aligns to by a guide of its content
//! the default places every view inside once more for each alignment a parent asks about
protocol UnalignedLayout: Layout {}

extension UnalignedLayout {
    func explicitAlignment(
        of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) -> CGFloat? { nil }

    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) -> CGFloat? { nil }
}

/// Places the paper preview and dock, in that order.
struct EditorPanelsLayout: UnalignedLayout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let dockProposal = ProposedViewSize(width: max(bounds.width - 48, 0), height: nil)
        let preview = FrameworkBuildScreenLayout(
            size: bounds.size,
            dockHeight: subviews[1].sizeThatFits(dockProposal).height
        ).preview

        subviews[0].place(
            at: CGPoint(x: bounds.minX + preview.minX, y: bounds.minY + preview.minY),
            proposal: ProposedViewSize(preview.size)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.midX, y: bounds.maxY - FrameworkBuildScreenLayout.dockBottomMargin),
            anchor: .bottom,
            proposal: dockProposal
        )
    }
}
