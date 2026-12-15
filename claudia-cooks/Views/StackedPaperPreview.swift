//
//  StackedPaperPreview.swift
//  claudia-cooks
//

import SwiftUI

struct PaperSheet: Identifiable, Equatable {
    let id: UUID
    let markdown: String?
    let isBlank: Bool
    let framework: RecipeFramework
}

struct StackedPaperPreview: View {
    let sheets: [PaperSheet]
    let selectedSheetID: UUID
    let isGenerating: Bool
    var hasStaleSelections: Bool = false
    var promptError: RecipePromptError? = nil
    var pendingDiff: RecipeEditPendingDiff? = nil
    var onMarkdownChange: ((UUID, String) -> Void)?
    var onAcceptPendingChange: ((UUID) -> Void)?
    var onDenyPendingChange: ((UUID) -> Void)?
    var isReviewEnabled: Bool = true
    var recipeEditUndoManager: UndoManager?
    var recipeEditReviewUndoRevision: Int = 0
    var onResetStaleSelections: (() -> Void)?
    var measurementSystem: CookingMeasurementSystem? = nil
    var canSwitchUnits: Bool = true
    var onSwitchUnits: ((CookingMeasurementSystem) -> Void)?
    //* true while a new recipe streams onto the active sheet, which keeps its scene out of sight
    var isStreamingRecipe: Bool = false
    var sceneIntroRevision: Int = 0
    var onConsumeSceneIntro: (() -> Bool)? = nil
    //* how far the dock reaches into this view, from its leading edge, which the formatting buttons stay right of
    var formattingBarLeadingClearance: CGFloat = 0

    @Environment(IngredientInspector.self) private var ingredientInspector: IngredientInspector?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(RecipeAnimationsPreferenceStore.userDefaultsKey) private var showsRecipeAnimations = true
    @State private var hasRaisedStack = false
    @State private var formatter = RecipeTextFormatter()

    // TODO: draw scenes on the paper again
    private static let drawsScenes = false
    private let maxStackDepth = 7

    private var showsResetSelections: Bool {
        hasStaleSelections && !isGenerating
    }

    private var showsActions: Bool {
        showsResetSelections || measurementSystem != nil
    }

    private var showsFormattingBar: Bool {
        promptError == nil && pendingDiff == nil && !isGenerating
            && sheets.first { $0.id == selectedSheetID }?.markdown?.isEmpty == false
    }

    private var orderedSheets: [PaperSheet] {
        let selected = sheets.filter { $0.id == selectedSheetID }
        let background = sheets.filter { $0.id != selectedSheetID }
        return Array(background.suffix(maxStackDepth)) + selected
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = FrameworkBuildScreenLayout.paper(
                size: geometry.size,
                depth: max(orderedSheets.count - 1, 0),
                hasActions: showsActions
            )

            ZStack(alignment: .bottomTrailing) {
                ForEach(Array(orderedSheets.enumerated()), id: \.element.id) { index, sheet in
                    let depthFromTop = orderedSheets.count - index - 1
                    let isActive = sheet.id == selectedSheetID
                    let isDimmedBackground = !isActive && (isGenerating || pendingDiff?.hasChanges == true)

                    paperView(for: sheet, isActive: isActive)
                        .frame(width: layout.width, height: layout.height)
                        .scaleEffect(FrameworkBuildScreenLayout.sheetScale(depth: depthFromTop), anchor: .bottomTrailing)
                        .rotationEffect(.degrees(FrameworkBuildScreenLayout.sheetAngle(depth: depthFromTop, step: layout.step)))
                        .offset(
                            x: -CGFloat(depthFromTop) * layout.step,
                            y: CGFloat(depthFromTop) * layout.step * 0.4
                        )
                        .opacity(isDimmedBackground ? 0.72 : 1.0)
                        .saturation(isDimmedBackground ? 0.85 : 1.0)
                        .zIndex(Double(index))
                        .shadow(
                            color: .black.opacity(isActive ? 0.20 : 0.10),
                            radius: isActive ? 34 : 14,
                            x: 0,
                            y: isActive ? 16 : 8
                        )
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96)),
                                    removal: .opacity.combined(with: .scale(scale: 0.96))
                                )
                        )
                }

                if showsActions {
                    HStack(spacing: 8) {
                        if showsResetSelections {
                            resetSelectionsButton
                                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        }
                        Spacer(minLength: 0)
                        if let measurementSystem {
                            MeasurementUnitToggle(system: measurementSystem) { system in
                                onSwitchUnits?(system)
                            }
                            .disabled(!canSwitchUnits)
                        }
                    }
                    .frame(width: layout.width, height: layout.height, alignment: .top)
                    .offset(y: -40)
                    .zIndex(Double(orderedSheets.count) + 2)
                }

                if showsFormattingBar {
                    let bar = FrameworkBuildScreenLayout.formattingBar(
                        previewSize: geometry.size,
                        depth: max(orderedSheets.count - 1, 0),
                        hasActions: showsActions,
                        leadingClearance: formattingBarLeadingClearance
                    )
                    RecipeFormattingBar(formatter: formatter, columns: bar.columns)
                        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
                        .offset(x: bar.x, y: layout.height + bar.y)
                        .zIndex(Double(orderedSheets.count) + 2)
                        .transition(.opacity)
                }
            }
            .padding(.leading, layout.overhang)
            .padding(.top, layout.actions)
            .padding(.bottom, layout.drop)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, hasRaisedStack || reduceMotion ? 0 : -110)
            .animation(nil, value: layout.width)
            .animation(nil, value: layout.height)
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08), value: stackAnimationKey)
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08), value: hasRaisedStack)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: hasStaleSelections)
            .onAppear {
                if reduceMotion {
                    hasRaisedStack = true
                } else {
                    hasRaisedStack = false
                    withAnimation(.spring(duration: 0.24, bounce: 0.08).delay(0.04)) {
                        hasRaisedStack = true
                    }
                }
            }
        }
    }

    private func scene(isActive: Bool) -> RecipeSceneMode {
        guard Self.drawsScenes, showsRecipeAnimations else { return .off }
        return isActive && isStreamingRecipe ? .hidden : .settled
    }

    @ViewBuilder
    private func paperView(for sheet: PaperSheet, isActive: Bool) -> some View {
        Group {
            if isActive, let promptError {
                FramedPromptErrorPage(error: promptError)
            } else if let markdown = sheet.markdown {
                FramedMarkdownPreview(
                    markdown: markdown,
                    framework: sheet.framework,
                    pendingDiff: isActive ? pendingDiff : nil,
                    isInteractive: isActive && !isGenerating && pendingDiff == nil,
                    isReviewEnabled: isReviewEnabled,
                    // a sheet just left behind still reports its last typed text
                    onMarkdownChange: isActive && (isGenerating || pendingDiff != nil) ? nil : { updatedMarkdown in
                        onMarkdownChange?(sheet.id, updatedMarkdown)
                    },
                    onAcceptPendingChange: isActive ? { changeID in
                        onAcceptPendingChange?(changeID)
                    } : nil,
                    onDenyPendingChange: isActive ? { changeID in
                        onDenyPendingChange?(changeID)
                    } : nil,
                    recipeEditUndoManager: isActive ? recipeEditUndoManager : nil,
                    recipeEditReviewUndoRevision: recipeEditReviewUndoRevision,
                    scene: scene(isActive: isActive),
                    onInspectIngredient: ingredientInspector?.inspect,
                    formatter: isActive ? formatter : nil
                )
            } else if isActive, let pendingDiff, pendingDiff.hasChanges {
                FramedMarkdownPreview(
                    markdown: "",
                    framework: sheet.framework,
                    pendingDiff: pendingDiff,
                    isInteractive: false,
                    isReviewEnabled: isReviewEnabled,
                    onAcceptPendingChange: { changeID in
                        onAcceptPendingChange?(changeID)
                    },
                    onDenyPendingChange: { changeID in
                        onDenyPendingChange?(changeID)
                    },
                    recipeEditUndoManager: recipeEditUndoManager,
                    recipeEditReviewUndoRevision: recipeEditReviewUndoRevision,
                    scene: scene(isActive: true),
                    onInspectIngredient: ingredientInspector?.inspect
                )
            } else {
                FramedBlankPagePreview(framework: sheet.framework)
            }
        }
        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    Color.black.opacity(isActive ? 0.14 : 0.08),
                    lineWidth: 0.5
                )
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topTrailing) {
            if isActive {
                Circle()
                    .fill(sheet.framework.accentColor)
                    .frame(width: 8, height: 8)
                    .padding(18)
                    .transition(.scale.combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .allowsHitTesting(isActive)
    }

    private var resetSelectionsButton: some View {
        Button {
            onResetStaleSelections?()
        } label: {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.appSecondaryText)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(GhostButtonStyle())
        .help("Reset selections")
        .accessibilityLabel("Reset selections")
    }

    private var stackAnimationKey: String {
        orderedSheets.map(\.id.uuidString).joined(separator: "-") + "-\(selectedSheetID.uuidString)-\(isGenerating)"
    }
}

private struct RecipeFormattingBar: View {
    let formatter: RecipeTextFormatter
    let columns: Int

    var body: some View {
        let formats = RecipeTextFormat.allCases
        let size = FrameworkBuildScreenLayout.formattingButtonSize
        let spacing = FrameworkBuildScreenLayout.formattingButtonSpacing

        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(stride(from: 0, to: formats.count, by: columns)), id: \.self) { start in
                HStack(spacing: spacing) {
                    ForEach(formats[start..<min(start + columns, formats.count)], id: \.self) { format in
                        button(for: format, size: size)
                    }
                }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Text formatting")
    }

    private func button(for format: RecipeTextFormat, size: CGFloat) -> some View {
        let isActive = formatter.state.active.contains(format)
        let isAllowed = formatter.state.allows(format)

        return Button {
            formatter.apply(format)
        } label: {
            format.icon
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isActive ? Color.primary : Color.appSecondaryText)
                .opacity(isAllowed ? 1 : 0.45)
                .frame(width: size, height: size)
        }
        .buttonStyle(GhostButtonStyle(isActive: isActive, activeTint: .primary))
        .disabled(!isAllowed)
        .help(format.title)
        .accessibilityLabel(format.title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

private extension RecipeTextFormat {
    var title: String {
        switch self {
        case .bold: "Bold"
        case .italic: "Italic"
        case .strikethrough: "Strikethrough"
        case .heading: "Heading"
        case .bulletList: "Bulleted list"
        case .numberedList: "Numbered list"
        }
    }

    @ViewBuilder var icon: some View {
        switch self {
        case .bold: Image(systemName: "bold")
        case .italic: Image(systemName: "italic")
        case .strikethrough: Image(systemName: "strikethrough")
        case .heading: Text("H2")
        case .bulletList: Image(systemName: "list.bullet")
        case .numberedList: Image(systemName: "list.number")
        }
    }
}

#Preview {
    let selectedID = UUID()

    StackedPaperPreview(
        sheets: [
            PaperSheet(id: UUID(), markdown: nil, isBlank: true, framework: .bowls),
            PaperSheet(id: UUID(), markdown: nil, isBlank: true, framework: .soups),
            PaperSheet(id: selectedID, markdown: nil, isBlank: true, framework: .handhelds)
        ],
        selectedSheetID: selectedID,
        isGenerating: true
    )
    .frame(width: 520, height: 680)
}
