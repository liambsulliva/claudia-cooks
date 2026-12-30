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
    var promptError: RecipePromptError? = nil
    var pendingDiff: RecipeEditPendingDiff? = nil
    var onMarkdownChange: ((UUID, String) -> Void)?
    var onAcceptPendingChange: ((UUID) -> Void)?
    var onDenyPendingChange: ((UUID) -> Void)?
    var isReviewEnabled: Bool = true
    var recipeEditUndoManager: UndoManager?
    var recipeEditReviewUndoRevision: Int = 0
    var measurementSystem: CookingMeasurementSystem? = nil
    //* a recipe in both systems shows the toggle with neither side on
    var hasMixedUnits: Bool = false
    var canSwitchUnits: Bool = true
    var onSwitchUnits: ((CookingMeasurementSystem) -> Void)?
    //* nil hides the picker, for a blank page
    var servings: Int? = nil
    var originalServings: Int? = nil
    var canScaleServings: Bool = true
    var onScaleServings: ((Int) -> Void)?
    //* true while a new recipe streams onto the active sheet, which keeps its scene out of sight
    var isStreamingRecipe: Bool = false
    var sceneIntroRevision: Int = 0
    var onConsumeSceneIntro: (() -> Bool)? = nil
    //* how far the dock reaches into this view, from its leading edge, which the formatting buttons stay right of
    var formattingBarLeadingClearance: CGFloat = 0
    //* the file being imported onto the active sheet, which shows until the model writes
    var importedFile: URL? = nil
    var importFailure: RecipeImportFailure? = nil
    var onDismissImportFailure: (() -> Void)? = nil
    //* the language to offer a translation to, for a recipe in another one
    var translationLanguage: RecipeGenerationLanguage? = nil
    var onTranslate: ((RecipeGenerationLanguage) -> Void)? = nil
    //* nil hides the button, for a recipe with no original file
    var isShowingOriginal: Bool? = nil
    var onToggleOriginal: (() -> Void)? = nil
    var onPickFramework: ((RecipeFramework) -> Void)? = nil

    @Environment(IngredientInspector.self) private var ingredientInspector: IngredientInspector?
    @Environment(ChipInspector.self) private var chipInspector: ChipInspector?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(RecipeAnimationsPreferenceStore.userDefaultsKey) private var showsRecipeAnimations = true
    @State private var hasRaisedStack = false
    @State private var formatter = RecipeTextFormatter()

    // TODO: draw scenes on the paper again
    private static let drawsScenes = false

    private var showsActions: Bool {
        servings != nil || measurementSystem != nil
    }

    private var showsFormattingBar: Bool {
        promptError == nil && importFailure == nil && pendingDiff == nil && !isGenerating
            && sheets.first { $0.id == selectedSheetID }?.markdown?.isEmpty == false
    }

    //* brings its own animation, since the paper changes size without one when these buttons come and go
    private var fade: AnyTransition {
        reduceMotion ? .identity : .opacity.animation(Motion.swap)
    }

    //* what lies on a sheet, apart from its text, which the page animates by itself
    private func pageKind(of sheet: PaperSheet, isActive: Bool) -> [Bool] {
        [
            isActive && importFailure != nil, isActive && promptError != nil, isActive && importedFile != nil,
            sheet.markdown?.isEmpty != false,
        ]
    }

    private var orderedSheets: [PaperSheet] {
        let selected = sheets.filter { $0.id == selectedSheetID }
        let background = sheets.filter { $0.id != selectedSheetID }
        return Array(background.suffix(FrameworkBuildScreenLayout.maxStackDepth)) + selected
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
                        if let servings {
                            ServingsPicker(
                                servings: servings,
                                original: originalServings,
                                tint: orderedSheets.last?.framework.accentColor ?? .accentColor
                            ) { servings in
                                onScaleServings?(servings)
                            }
                            .disabled(!canScaleServings)
                        }
                        Spacer(minLength: 0)
                        if let translationLanguage {
                            RecipeTranslateButton(language: translationLanguage) { onTranslate?(translationLanguage) }
                                .layoutPriority(-1)
                        }
                        if let measurementSystem {
                            MeasurementUnitToggle(system: hasMixedUnits ? nil : measurementSystem) { system in
                                onSwitchUnits?(system)
                            }
                            .disabled(!canSwitchUnits)
                        }
                    }
                    .frame(width: layout.width, height: layout.height, alignment: .top)
                    .offset(y: -40)
                    .zIndex(Double(orderedSheets.count) + 2)
                    .transition(fade)
                }

                let fullBar = formattingBar(in: geometry.size, trailingWidth: RecipeOriginalButton.fullWidth + 8)
                let isOriginalCompact = fullBar.columns < RecipeTextFormat.allCases.count
                if let isShowingOriginal {
                    RecipeOriginalButton(isShowing: isShowingOriginal, isCompact: isOriginalCompact) { onToggleOriginal?() }
                        .frame(width: layout.width, height: layout.height, alignment: .topTrailing)
                        .offset(y: layout.height + fullBar.y)
                        .zIndex(Double(orderedSheets.count) + 2)
                        .transition(fade)
                }

                if showsFormattingBar {
                    let bar = isShowingOriginal == nil
                        ? formattingBar(in: geometry.size, trailingWidth: 0)
                        : isOriginalCompact
                            ? formattingBar(in: geometry.size, trailingWidth: FrameworkBuildScreenLayout.formattingButtonSize + 8)
                            : fullBar
                    RecipeFormattingBar(formatter: formatter, columns: bar.columns)
                        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
                        .offset(x: bar.x, y: layout.height + bar.y)
                        .zIndex(Double(orderedSheets.count) + 2)
                        .transition(fade)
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

    private func formattingBar(in size: CGSize, trailingWidth: CGFloat) -> (x: CGFloat, y: CGFloat, columns: Int) {
        FrameworkBuildScreenLayout.formattingBar(
            previewSize: size,
            depth: max(orderedSheets.count - 1, 0),
            hasActions: showsActions,
            leadingClearance: formattingBarLeadingClearance,
            trailingWidth: trailingWidth
        )
    }

    private func scene(isActive: Bool) -> RecipeSceneMode {
        guard Self.drawsScenes, showsRecipeAnimations else { return .off }
        return isActive && isStreamingRecipe ? .hidden : .settled
    }

    @ViewBuilder
    private func paperView(for sheet: PaperSheet, isActive: Bool) -> some View {
        Group {
            if isActive, let importFailure {
                FramedPromptErrorPage(
                    title: importFailure.title,
                    message: importFailure.error.localizedDescription,
                    onDismiss: onDismissImportFailure
                )
            } else if isActive, let promptError {
                FramedPromptErrorPage(title: promptError.title, message: promptError.localizedDescription)
            } else if isActive, let importedFile, sheet.markdown?.isEmpty != false {
                OriginalPage(file: importedFile)
                    .opacity(0.45)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .clipped()
                    .accessibilityHidden(true)
            } else if !isActive {
                // nothing of a covered sheet can be read, and a page for each made switching slow
                Color.paperBehind
            } else if let markdown = sheet.markdown {
                FramedMarkdownPreview(
                    markdown: markdown,
                    framework: sheet.framework,
                    recipeID: sheet.id,
                    pendingDiff: pendingDiff,
                    isInteractive: !isGenerating && pendingDiff == nil,
                    isReviewEnabled: isReviewEnabled,
                    onMarkdownChange: isGenerating || pendingDiff != nil ? nil : { updatedMarkdown in
                        onMarkdownChange?(sheet.id, updatedMarkdown)
                    },
                    onAcceptPendingChange: { changeID in
                        onAcceptPendingChange?(changeID)
                    },
                    onDenyPendingChange: { changeID in
                        onDenyPendingChange?(changeID)
                    },
                    recipeEditUndoManager: recipeEditUndoManager,
                    recipeEditReviewUndoRevision: recipeEditReviewUndoRevision,
                    scene: scene(isActive: true),
                    introRevision: sceneIntroRevision,
                    consumeIntro: onConsumeSceneIntro,
                    onInspectIngredient: ingredientInspector?.inspect,
                    onInspectChip: chipInspector?.inspect,
                    formatter: formatter,
                    onPickFramework: isGenerating ? nil : onPickFramework
                )
            } else if let pendingDiff, pendingDiff.hasChanges {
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
                    onInspectIngredient: ingredientInspector?.inspect,
                    onPickFramework: isGenerating ? nil : onPickFramework
                )
            } else {
                FramedBlankPagePreview(framework: sheet.framework)
            }
        }
        .motion(value: pageKind(of: sheet, isActive: isActive))
        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    Color.black.opacity(isActive ? 0.14 : 0.08),
                    lineWidth: 0.5
                )
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .allowsHitTesting(isActive)
    }

    private var stackAnimationKey: String {
        orderedSheets.map(\.id.uuidString).joined(separator: "-") + "-\(selectedSheetID.uuidString)-\(isGenerating)"
    }
}

private struct RecipeTranslateButton: View {
    let language: RecipeGenerationLanguage
    let action: () -> Void

    var body: some View {
        let title = "Translate to \(language.promptLanguageName)"

        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    Image(systemName: "translate")
                    Text(title)
                }
                .fixedSize()
                Image(systemName: "translate")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.appSecondaryText)
            .padding(.horizontal, 8)
            .frame(height: 28)
        }
        .buttonStyle(GhostButtonStyle())
        .help(title)
        .accessibilityLabel(title)
    }
}

private struct RecipeOriginalButton: View {
    static let fullWidth: CGFloat = 112

    let isShowing: Bool
    let isCompact: Bool
    let action: () -> Void

    var body: some View {
        let title = isShowing ? "Hide original" : "Show original"
        let size = FrameworkBuildScreenLayout.formattingButtonSize

        Button(action: action) {
            HStack(spacing: 5) {
                SolarIcon("solar-document-text", size: 13)
                if !isCompact { Text(title) }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(isShowing ? Color.appInk : Color.appSecondaryText)
            .frame(width: isCompact ? size : Self.fullWidth, height: size)
        }
        .buttonStyle(GhostButtonStyle(isActive: isShowing))
        .help(title)
        .accessibilityLabel(title)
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
                .foregroundStyle(isActive ? Color.appInk : Color.appSecondaryText)
                .dimmed(!isAllowed)
                .frame(width: size, height: size)
        }
        .buttonStyle(GhostButtonStyle(isActive: isActive))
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

private extension Color {
    static let paperBehind = Color(nsColor: ThemeColor.ink.mixed(0.06, over: .hex(0xFFFFFF)).nsColor)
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
