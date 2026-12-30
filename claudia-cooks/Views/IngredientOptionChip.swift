//
//  IngredientOptionChip.swift
//  claudia-cooks
//
//

import SwiftUI

struct IngredientOptionChip: View {
    @Environment(IngredientCatalogStore.self) private var ingredientCatalog
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let option: String
    let category: IngredientCategory
    let selectionState: IngredientOptionSelectionState
    var isDimmedAtCap: Bool = false
    var capHelpText: String? = nil
    var isSuggested: Bool = false
    //! not a Binding, since one made of closures counts as changed on every update of the window and redrew every chip
    private let readMenu: () -> Bool
    private let writeMenu: (Bool) -> Void
    //* the menu state this chip was made with, since readMenu always gives the latest one
    private let wasMenuPresented: Bool
    let onToggle: () -> Void
    let onToggleVariant: (String) -> Void
    //* set for an ingredient the user kept, which shows an X and has no types
    var onRemove: (() -> Void)? = nil

    init(
        option: String, category: IngredientCategory, selectionState: IngredientOptionSelectionState,
        isDimmedAtCap: Bool = false, capHelpText: String? = nil, isSuggested: Bool = false,
        isMenuPresented: Binding<Bool>, onToggle: @escaping () -> Void, onToggleVariant: @escaping (String) -> Void,
        onRemove: (() -> Void)? = nil
    ) {
        self.option = option
        self.category = category
        self.selectionState = selectionState
        self.isDimmedAtCap = isDimmedAtCap
        self.capHelpText = capHelpText
        self.isSuggested = isSuggested
        readMenu = { isMenuPresented.wrappedValue }
        writeMenu = { isMenuPresented.wrappedValue = $0 }
        wasMenuPresented = isMenuPresented.wrappedValue
        self.onToggle = onToggle
        self.onToggleVariant = onToggleVariant
        self.onRemove = onRemove
    }

    static let height: CGFloat = 30

    @State private var suppressNextTap = false
    @State private var isHoldSelecting = false
    @State private var isHovered = false
    @State private var hops = 0
    @State private var dragGlobalLocation: CGPoint?
    @State private var chipGlobalFrame: CGRect = .zero

    private var isMenuPresented: Bool {
        get { readMenu() }
        nonmutating set { writeMenu(newValue) }
    }

    private var variants: [String]? {
        onRemove == nil ? ingredientCatalog.variants(for: option) : nil
    }

    private var isActive: Bool {
        selectionState.isBaseSelected || !selectionState.variants.isEmpty
    }

    private var isDisabledByCap: Bool {
        isDimmedAtCap && !isActive
    }

    private var showsSuggestion: Bool {
        isSuggested && !isActive && !isDisabledByCap
    }

    private var menuPresentation: IngredientVariantMenuPresentation? {
        guard isMenuPresented, chipGlobalFrame != .zero else {
            return nil
        }

        return IngredientVariantMenuPresentation(
            category: category,
            option: option,
            chipFrame: chipGlobalFrame,
            isHoldSelecting: isHoldSelecting,
            dragGlobalLocation: dragGlobalLocation
        )
    }

    var body: some View {
        chipButton
            // laid over the chip, so it stays bright and clickable while the chip is dimmed at a limit
            .overlay(alignment: .trailing) {
                if let onRemove {
                    ChipIconButton(
                        systemImage: "xmark",
                        label: "Remove \(option) for good",
                        tint: isActive ? .appInk : .appSecondaryText,
                        helpText: "Remove \(option) from every recipe's choices. Saved recipes keep their text.",
                        action: onRemove
                    )
                    .padding(.trailing, 5)
                }
            }
            .background {
                // only the chip with an open menu tracks its frame, so a scroll writes no state in the others
                if isMenuPresented {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear {
                                chipGlobalFrame = proxy.frame(in: .global)
                            }
                            .onChange(of: proxy.frame(in: .global)) { _, frame in
                                chipGlobalFrame = frame
                            }
                    }
                }
            }
            .onChange(of: isMenuPresented) { _, isPresented in
                if !isPresented {
                    chipGlobalFrame = .zero
                }
            }
            .ingredientVariantMenuPresentation(menuPresentation)
    }

    private var chipButton: some View {
        let shape = UnevenRoundedRectangle.leafChip

        return Button(action: handleTap) {
            chipLabel
                .padding(.leading, 8)
                .padding(.trailing, 7)
                .padding(.vertical, 5)
                .frame(
                    maxWidth: .infinity,
                    minHeight: Self.height,
                    maxHeight: .infinity,
                    alignment: .leading
                )
                .background(chipFill, in: shape)
                .overlay {
                    if showsSuggestion {
                        shape.strokeBorder(
                            category.signColor,
                            style: StrokeStyle(lineWidth: 1.25, dash: [3, 2.5])
                        )
                    }
                }
        }
        .buttonStyle(PressButtonStyle(isResponsive: !isDisabledByCap))
        .pointerStyle(isDisabledByCap ? .default : .link)
        .contentShape(shape)
        .contentShape(.focusEffect, shape)
        .opacity(isDisabledByCap ? 0.42 : 1.0)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(chipHelpText)
        .accessibilityLabel(option)
        .accessibilityValue(selectionState.variants.joined(separator: ", "))
        .accessibilityHint(chipAccessibilityHint)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .simultaneousGesture(variantHoldGesture)
        .gesture(RightClickGesture(onRightClick: presentVariantMenuFromRightClick))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isActive)
        .animation(reduceMotion ? nil : Motion.color, value: isHovered)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isDisabledByCap)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: showsSuggestion)
    }

    private var chipFill: Color {
        if isActive {
            return category.accentColor.opacity(isHovered ? 0.8 : 1)
        }
        if isHovered && !isDisabledByCap {
            return category.accentColor.opacity(0.4)
        }
        return .appChip
    }

    private var chipHelpText: String {
        if isDisabledByCap, let capHelpText {
            return capHelpText
        }

        let hints = [
            selectionState.variants.isEmpty ? nil : "\(option): \(selectionState.variants.joined(separator: ", ")).",
            suggestionHint,
            keptHint,
            variants != nil ? "Click to select. Right-click or press and hold for types." : nil,
        ]
        return hints.compactMap { $0 }.joined(separator: " ")
    }

    private var suggestionHint: String? {
        showsSuggestion ? "Suggested, it goes well with what you have picked." : nil
    }

    private var keptHint: String? {
        guard onRemove != nil, !isDisabledByCap else { return nil }
        return isActive ? "Click to take \(option) out of this recipe." : "Click to add \(option) to this recipe."
    }

    private var chipAccessibilityHint: String {
        let hints = [
            suggestionHint,
            keptHint,
            variants != nil ? "Right-click or press and hold to choose a type." : nil,
        ]
        return hints.compactMap { $0 }.joined(separator: " ")
    }

    //* the picked type takes the arrow's place, and a count stands for any after the first
    private var variantLabel: String? {
        guard let first = selectionState.variants.first else { return nil }
        let others = selectionState.variants.count - 1
        return others == 0 ? first : "\(first) +\(others)"
    }

    private var chipLabel: some View {
        HStack(alignment: .center, spacing: ChipLabelMetrics.labelSpacing) {
            IngredientIconView(ingredient: option)
                .keyframeAnimator(initialValue: IconHop(), trigger: hops) { icon, hop in
                    icon
                        .rotationEffect(.degrees(hop.tilt))
                        .offset(y: hop.lift)
                } keyframes: { _ in
                    KeyframeTrack(\.lift) {
                        CubicKeyframe(-4, duration: 0.175)
                        CubicKeyframe(0, duration: 0.15)
                        CubicKeyframe(0, duration: 0.175)
                    }
                    KeyframeTrack(\.tilt) {
                        CubicKeyframe(-14, duration: 0.175)
                        CubicKeyframe(8, duration: 0.15)
                        CubicKeyframe(0, duration: 0.175)
                    }
                }

            Text(option)
                .font(.caption)
                .fontWeight(isActive ? .semibold : .regular)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(minWidth: ChipLabelMetrics.minimumNameWidth, maxWidth: .infinity, alignment: .leading)

            if let variantLabel {
                Text(variantLabel)
                    .font(.system(size: ChipLabelMetrics.variantFontSize, weight: .medium))
                    .foregroundStyle((isActive ? Color.appInk : Color.appText).opacity(0.65))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
            } else if variants != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isActive ? Color.appInk : Color.appSecondaryText)
            }
        }
        .foregroundStyle(isActive ? Color.appInk : Color.appText)
        .padding(.trailing, onRemove == nil ? 0 : ChipIconButton.size)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var variantHoldGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.36)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                guard variants != nil, !isDisabledByCap else {
                    return
                }

                switch value {
                case .second(true, let drag):
                    isHoldSelecting = true
                    isMenuPresented = true
                    dragGlobalLocation = drag?.location
                default:
                    break
                }
            }
            .onEnded { value in
                guard variants != nil, !isDisabledByCap else {
                    return
                }

                isHoldSelecting = false

                switch value {
                case .second(true, let drag?):
                    isMenuPresented = true

                    if let variantName = variantName(atGlobalPoint: drag.location) {
                        selectVariant(variantName)
                    } else {
                        suppressAccidentalTapAfterHold()
                    }

                case .first(true):
                    isMenuPresented = true
                    suppressAccidentalTapAfterHold()

                default:
                    break
                }

                dragGlobalLocation = nil
            }
    }

    private func presentVariantMenuFromRightClick() {
        guard variants != nil else {
            return
        }

        if isDisabledByCap {
            onToggle()
            return
        }

        isHoldSelecting = false
        dragGlobalLocation = nil
        isMenuPresented = true
    }

    private func handleTap() {
        if suppressNextTap {
            suppressNextTap = false
            return
        }

        if isMenuPresented {
            isMenuPresented = false
            return
        }

        hopIfPicking()
        onToggle()
    }

    private func hopIfPicking() {
        if !isActive, !isDisabledByCap, !reduceMotion {
            hops += 1
        }
    }

    private func suppressAccidentalTapAfterHold() {
        suppressNextTap = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            suppressNextTap = false
        }
    }

    private func selectVariant(_ variant: String) {
        hopIfPicking()
        onToggleVariant(variant)
        isMenuPresented = false
        isHoldSelecting = false
        dragGlobalLocation = nil
    }

    private func variantName(atGlobalPoint point: CGPoint) -> String? {
        guard isMenuPresented,
              let variants,
              chipGlobalFrame != .zero else {
            return nil
        }

        let menuFrame = IngredientVariantMenuMetrics.estimatedFrame(
            anchoredTo: chipGlobalFrame,
            variantCount: variants.count
        )
        let localX = point.x - menuFrame.minX
        let localY = point.y - menuFrame.minY

        guard localX >= 0,
              localX <= menuFrame.width,
              localY >= IngredientVariantMenuMetrics.verticalPadding else {
            return nil
        }

        let index = Int((localY - IngredientVariantMenuMetrics.verticalPadding) / IngredientVariantMenuMetrics.rowHeight)
        guard variants.indices.contains(index) else {
            return nil
        }

        return variants[index]
    }
}

//* the small X at the end of a custom ingredient's chip
struct ChipIconButton: View {
    static let size: CGFloat = 16

    let systemImage: String
    let label: String
    var tint: Color = .appSecondaryText
    let helpText: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 8.5, weight: .bold))
                .modifier(HoverInk(ink: tint, hovered: tint == .appInk ? .appInk.opacity(0.6) : .appText))
                .frame(width: Self.size, height: Self.size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .clickablePointer()
        .help(helpText)
        .accessibilityLabel(label)
    }
}

private struct IconHop {
    var lift: CGFloat = 0
    var tilt: Double = 0
}

private enum ChipLabelMetrics {
    static let labelSpacing: CGFloat = 3
    static let variantFontSize: CGFloat = 10
    //* what is left of the name when a long type stands beside it
    static let minimumNameWidth: CGFloat = 26
}

//* the actions are left out, since they only name the chip's own ingredient
extension IngredientOptionChip: Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.option == rhs.option && lhs.category == rhs.category && lhs.selectionState == rhs.selectionState
            && lhs.isDimmedAtCap == rhs.isDimmedAtCap && lhs.capHelpText == rhs.capHelpText
            && lhs.isSuggested == rhs.isSuggested && lhs.wasMenuPresented == rhs.wasMenuPresented
            && (lhs.onRemove == nil) == (rhs.onRemove == nil)
    }
}
