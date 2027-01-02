//
//  MiseEnPlaceDock.swift
//  claudia-cooks
//
//

import SwiftUI

struct MiseEnPlaceDock: View {
    let framework: RecipeFramework
    @Bindable var viewModel: RecipeBuilderViewModel
    //* true while any recipe is generating, not only the open one
    var isModelInUse = false
    var heightLimit: CGFloat = .infinity

    @Environment(IngredientInspector.self) private var inspector: IngredientInspector?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(MacroCalculationsPreferenceStore.userDefaultsKey) private var macroCalculationsEnabled = true
    private let models = MLXModelSettingsViewModel.shared
    @State private var rejectionCount = 0
    @State private var presses = PressDebounce()
    @State private var baseHeight: CGFloat = 108
    @State private var isModelMenuHovered = false
    @State private var isRejectHovered = false
    @State private var isModelMenuOpen = false
    @FocusState private var isPromptFocused: Bool

    //* words that take the place of others fade in alone, since two texts over each other can't be read
    private static let swapIn = AnyTransition.asymmetric(insertion: .opacity, removal: .identity)

    var body: some View {
        let shouldReduceMotion = reduceMotion
        let dockShape = UnevenRoundedRectangle.leaf(8, 24)

        let ingredients = viewModel.selections.activeIngredients(for: framework.applicableCategories)
        let isModelMenuDisabled = isModelInUse || viewModel.isGenerating || models.isBusy || models.modelItems.isEmpty
        let showsModelMenuHover = (isModelMenuHovered || isModelMenuOpen) && !isModelMenuDisabled
        let modelMenuShape = UnevenRoundedRectangle.leafChip
        let queuedPrompts = viewModel.editQueue.items
        let queueHeight = FrameworkBuildScreenLayout.queueHeight(
            rows: queuedPrompts.count,
            dockHeight: baseHeight,
            limit: heightLimit
        )

        PromptDockLayout(hasTags: !ingredients.isEmpty) {
            if !ingredients.isEmpty {
                ingredientTags(ingredients)
                    .padding(.trailing, showsResetSelections ? 34 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .topTrailing) {
                        if showsResetSelections {
                            resetSelectionsButton
                                // centers the taller button on the first row of tags
                                .offset(y: -3)
                        }
                    }
                    .transition(.offset(y: 6).combined(with: .opacity))
            }

            HStack(alignment: .top, spacing: 6) {
                if let progress = viewModel.recipeImport {
                    importTag(progress)
                        .transition(Self.swapIn)
                } else {
                    TextField(
                        promptPlaceholder,
                        text: promptBinding,
                        prompt: Text(promptPlaceholder).foregroundStyle(Color.appSecondaryText),
                        axis: .vertical
                    )
                        .textFieldStyle(.plain)
                        .font(.body)
                        .lineLimit(1...4)
                        .frame(maxWidth: .infinity, minHeight: 26, alignment: .topLeading)
                        .padding(.horizontal, 7)
                        .padding(.top, ingredients.isEmpty ? 6 : 0)
                        .contentShape(Rectangle())
                        .focused($isPromptFocused)
                        .simultaneousGesture(TapGesture().onEnded { isPromptFocused = true })
                        .pointerStyle(.horizontalText)
                        .onKeyPress(.return, phases: .down) { _ in
                            submitPrompt()
                            return .handled
                        }
                        .transition(Self.swapIn)
                }

                if ingredients.isEmpty, showsResetSelections {
                    resetSelectionsButton
                }
            }
            .motion(value: viewModel.recipeImport == nil)

            HStack(spacing: 12) {
                macroCalculationsButton

                Spacer(minLength: 0)
                PopupMenuButton(
                    items: models.modelItems.map { PopupMenuItem(value: $0.modelName, title: $0.displayName) },
                    selection: Binding(
                        get: { models.selectedModelName },
                        set: { models.selectModel(named: $0) }
                    ),
                    isPresented: $isModelMenuOpen,
                    tint: framework.accentColor,
                    edge: .top
                ) {
                    Text(MLXModelCatalog.option(for: models.selectedModelName).displayName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(showsModelMenuHover ? Color.appText : Color.appSecondaryText)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .contentShape(modelMenuShape)
                }
                .buttonStyle(.press)
                .clickablePointer()
                .fixedSize(horizontal: false, vertical: true)
                .background(showsModelMenuHover ? Color.appFaint : .clear, in: modelMenuShape)
                .onHover { isModelMenuHovered = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: showsModelMenuHover)
                .frame(maxWidth: 240, alignment: .trailing)
                .disabled(isModelMenuDisabled)
                .accessibilityLabel("Model")
                .accessibilityValue(models.selectedModelName)
                .help(models.selectedModelName)

                HStack(spacing: 6) {
                    // the old button fades under the new one in the same place
                    ZStack { primaryButton }
                    if viewModel.hasPendingRecipeEdit {
                        rejectAllButton
                    }
                }
            }
            .motion(value: primaryAction)
            .motion(value: viewModel.hasPendingRecipeEdit)
        }
        .padding(10)
        .background {
            dockShape.fill(Color.appDock)
                .onTapGesture { isPromptFocused = true }
        }
        .background {
            // ⌘. works in every state, also while the button shows the spinner
            if viewModel.isGenerating || viewModel.recipeImport != nil {
                Button("Stop") { viewModel.stopGeneration() }
                    .keyboardShortcut(".", modifiers: .command)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .keepsTextFocus()
        .task { await models.refreshAvailability() }
        .onReceive(NotificationCenter.default.publisher(for: .activeModelSelectionDidChange)) { notification in
            if let name = notification.object as? String {
                models.selectedModelName = name
            }
        }
        .overlay {
            dockShape
                // only a dock with prompts stacked on it needs an edge
                .strokeBorder(Color.appText.opacity(queuedPrompts.isEmpty ? 0 : 0.17), lineWidth: 1)
                .overlay {
                    dockShape.strokeBorder(Color.appBad, lineWidth: 1)
                        .keyframeAnimator(initialValue: 0.0, trigger: rejectionCount) { border, opacity in
                            border.opacity(opacity)
                        } keyframes: { _ in
                            LinearKeyframe(1.0, duration: 0.04)
                            LinearKeyframe(1.0, duration: 0.6)
                            LinearKeyframe(0.0, duration: 0.16)
                        }
                }
                .allowsHitTesting(false)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { baseHeight = $0 }
        .padding(.top, queueHeight)
        .overlay(alignment: .top) {
            if !queuedPrompts.isEmpty {
                PromptQueueStack(
                    prompts: queuedPrompts,
                    fill: .appDock,
                    onEdit: { id in
                        viewModel.editQueuedEditPrompt(id)
                        isPromptFocused = true
                    },
                    onRemove: viewModel.removeQueuedEditPrompt
                )
                .frame(height: queueHeight)
                .padding(.horizontal, 16)
                .transition(.opacity)
            }
        }
        .keepsTextFocus()
        .overlay(alignment: .top) {
            if viewModel.showsNoChangesNotice {
                Text("No changes")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Color.appSecondaryText)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Color.appDock, in: .leafMenu)
                    .offset(y: -36)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.16), value: ingredients)
        .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.16), value: queuedPrompts.map(\.id))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: showsResetSelections)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: viewModel.showsNoChangesNotice)
        .keyframeAnimator(initialValue: CGFloat(0), trigger: rejectionCount) { content, shift in
            content.offset(x: shouldReduceMotion ? 0 : shift)
        } keyframes: { _ in
            // side to side, a little less each time
            CubicKeyframe(-7, duration: 0.06)
            CubicKeyframe(6, duration: 0.09)
            CubicKeyframe(-4, duration: 0.08)
            CubicKeyframe(2, duration: 0.07)
            CubicKeyframe(0, duration: 0.06)
        }
        .shadow(color: .black.opacity(0.22), radius: 20, x: 0, y: 8)
        .onChange(of: current(viewModel.rejectedTag)) { old, new in
            if old.builder == new.builder {
                rejectionCount += 1
            }
        }
        .onChange(of: current(isPromptFocused)) { _, new in viewModel.promptFieldDidChange(isActive: new.value) }
        .onDisappear { viewModel.promptFieldDidChange(isActive: false) }
        .onChange(of: current(viewModel.promptDraft)) { old, new in
            guard old.builder == new.builder else {
                return
            }
            viewModel.promptError = nil
            if new.value.count > RecipeSelections.maxGenerationPromptLength {
                viewModel.promptDraft = String(new.value.prefix(RecipeSelections.maxGenerationPromptLength))
            }
        }
        .onChange(of: current(viewModel.editPromptDraft)) { old, new in
            guard old.builder == new.builder else {
                return
            }
            viewModel.promptError = nil
            if new.value.count > viewModel.editPromptDraftLimit {
                viewModel.editPromptDraft = String(new.value.prefix(viewModel.editPromptDraftLimit))
            }
        }
    }

    //* a value with the recipe it belongs to, so opening another recipe doesn't count as a change
    private struct Current<Value: Equatable>: Equatable {
        let builder: ObjectIdentifier
        let value: Value
    }

    private func current<Value: Equatable>(_ value: Value) -> Current<Value> {
        Current(builder: ObjectIdentifier(viewModel), value: value)
    }

    private enum PrimaryAction {
        case send
        case wait
        case stop
        case acceptAll
    }

    private var primaryAction: PrimaryAction {
        if hasEditText {
            return .send
        }
        if viewModel.recipeImport != nil {
            return .stop
        }
        if viewModel.isGenerating {
            return viewModel.isWaitingForText ? .wait : .stop
        }
        return viewModel.hasPendingRecipeEdit ? .acceptAll : .send
    }

    private var hasEditText: Bool {
        viewModel.acceptsEditPrompts
            && !viewModel.editPromptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch primaryAction {
        case .wait:
            ProgressView()
                .controlSize(.small)
                .tint(.appSecondaryText)
                .frame(width: 32, height: 32)
                .background(Color.appFaint, in: .circle)
                .accessibilityLabel("Waiting for the model")
                .help("Waiting for the model (⌘. to stop)")
        case .stop:
            Button(action: { press { viewModel.stopGeneration() } }) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(.white)
                    .frame(width: 8, height: 8)
                    .frame(width: 32, height: 32)
                    .background(Color(red: 0.824, green: 0.29, blue: 0.294), in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.pressFilled)
            .clickablePointer()
            .accessibilityLabel("Stop")
            .help("Stop (⌘.)")
        case .acceptAll:
            Button(action: { press(viewModel.acceptAllPendingRecipeEditChanges) }) {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.appInk)
                    .frame(width: 32, height: 32)
                    .background(framework.accentColor, in: .circle)
                    .dimmed(!viewModel.canReviewPendingRecipeEdit)
            }
            .buttonStyle(.pressFilled)
            .clickablePointer()
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!viewModel.canReviewPendingRecipeEdit)
            .accessibilityLabel("Accept All Changes")
            .help("Accept All Changes (⌘↩)")
        case .send:
            Button(action: submitPrompt) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.appInk)
                    .frame(width: 32, height: 32)
                    .background(framework.accentColor, in: .circle)
                    .dimmed(!canSubmitPrompt)
            }
            .buttonStyle(.pressFilled)
            .clickablePointer()
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!canSubmitPrompt)
            .accessibilityLabel(promptButtonTitle)
            .help("\(promptButtonTitle) (⌘↩)")
        }
    }

    private var macroCalculationsButton: some View {
        let isLocked = isModelInUse || viewModel.isGenerating
        let state = macroCalculationsEnabled ? "On" : "Off"

        return SidebarIconButton(
            iconName: "solar-fire",
            iconTint: macroCalculationsEnabled ? .appInk : .appSecondaryText,
            isActive: macroCalculationsEnabled,
            activeTint: framework.accentColor,
            helpText: isLocked
                ? "Macros: \(state) (can change once the recipe is written)"
                : (macroCalculationsEnabled ? "Macros: On (click to turn off)" : "Macros: Off (click to turn on)"),
            accessibilityLabel: "Macro Calculations",
            action: {
                macroCalculationsEnabled.toggle()
            }
        )
        .disabled(isLocked)
        .opacity(isLocked ? 0.45 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isLocked)
    }

    private var rejectAllButton: some View {
        Button(action: viewModel.rejectAllPendingRecipeEditChanges) {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color.appText)
                .frame(width: 32, height: 32)
                .background(isRejectHovered ? Color.appText.opacity(0.2) : .appFaint, in: .leafAction)
                .motion(Motion.color, value: isRejectHovered)
                .contentShape(.leafAction)
                .dimmed(!viewModel.canReviewPendingRecipeEdit)
        }
        .buttonStyle(.press)
        .clickablePointer()
        .onHover { isRejectHovered = $0 }
        .onDisappear { isRejectHovered = false }
        .keyboardShortcut(.delete, modifiers: .command)
        .disabled(!viewModel.canReviewPendingRecipeEdit)
        .accessibilityLabel("Reject All Changes")
        .help("Reject All Changes (⌘⌫)")
    }

    private var showsResetSelections: Bool {
        viewModel.promptError == nil && viewModel.hasStaleSelections
            && !viewModel.isEditSessionActive && !viewModel.isGenerating
    }

    private var resetSelectionsButton: some View {
        Button(action: viewModel.resetSelectionsToGeneratedRecipe) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.appSecondaryText)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(GhostButtonStyle())
        .help("Reset selections")
        .accessibilityLabel("Reset selections")
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    //* the file being read takes the prompt's place until it is a recipe
    private func importTag(_ progress: RecipeImportProgress) -> some View {
        HStack(spacing: 6) {
            SolarIcon("solar-document-text", size: 13)
            Text(progress.fileName)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 11)
        .frame(height: 26)
        .background(Color.appFaint, in: .capsule)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(progress.fileName)
    }

    private func ingredientTags(_ ingredients: [ActiveIngredientItem]) -> some View {
        IngredientTagLayout {
            ForEach(ingredients) { item in
                ActiveIngredientPill(
                    item: item,
                    onInspect: { inspector?.inspect(item.rawValue, category: item.category) },
                    onRemove: { viewModel.removeActiveIngredient(item) }
                )
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
    }

    private var isEditingGeneratedRecipe: Bool {
        viewModel.acceptsEditPrompts
    }

    private var promptButtonTitle: String {
        if isEditingGeneratedRecipe {
            return viewModel.isGenerating ? "Queue Edit" : "Apply Edit"
        }
        return viewModel.hasStaleSelections ? "Regenerate" : "Generate"
    }

    private var promptPlaceholder: String {
        if isEditingGeneratedRecipe {
            return "Describe a change to the recipe…"
        }

        return "What would you like to cook?"
    }

    private var promptBinding: Binding<String> {
        if isEditingGeneratedRecipe {
            return $viewModel.editPromptDraft
        }

        return $viewModel.promptDraft
    }

    private var canSubmitPrompt: Bool {
        if isEditingGeneratedRecipe {
            return hasEditText && viewModel.canSendEditPrompt
        }

        return !viewModel.promptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !viewModel.selections.ingredientMakeup.isEmpty
    }

    private func submitPrompt() {
        guard canSubmitPrompt else {
            return
        }

        press {
            if isEditingGeneratedRecipe {
                viewModel.submitEditPromptDraft()
            } else {
                viewModel.submitRecipePrompt(viewModel.promptDraft)
            }
        }
    }

    //* the button changes its job in place, so a double-click would send a request and stop it
    private func press(_ action: () -> Void) {
        guard presses.allows() else {
            return
        }
        action()
    }
}

extension MiseEnPlaceDock: Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.framework == rhs.framework
            && lhs.viewModel === rhs.viewModel
            && lhs.isModelInUse == rhs.isModelInUse
            && lhs.heightLimit == rhs.heightLimit
    }
}

private struct PromptDockLayout: UnalignedLayout {
    let hasTags: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let tagWidth = hasTags ? subviews.first?.sizeThatFits(.unspecified).width ?? 0 : 0
        let width = min(proposal.width ?? .infinity, max(IngredientTagRows.baseWidth, tagWidth))
        let height = arrange(subviews, width: width)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(subviews, width: bounds.width, origin: bounds.origin)
    }

    private func arrange(_ subviews: Subviews, width: CGFloat, origin: CGPoint? = nil) -> CGFloat {
        let proposal = ProposedViewSize(width: width, height: nil)
        var y: CGFloat = 0
        for view in subviews {
            if y > 0 { y += 12 }
            if let origin {
                view.place(at: CGPoint(x: origin.x, y: origin.y + y), anchor: .topLeading, proposal: proposal)
            }
            y += view.sizeThatFits(proposal).height
        }
        return y
    }
}

private struct IngredientTagLayout: UnalignedLayout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(subviews, width: bounds.width, origin: bounds.origin)
    }

    private func arrange(_ subviews: Subviews, width: CGFloat?, origin: CGPoint? = nil) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let plan = IngredientTagRows(widths: sizes.map(\.width), limit: width)
        let height = sizes.map(\.height).max() ?? 0
        let spacing = IngredientTagRows.spacing
        if let origin {
            for (row, indices) in plan.rows.enumerated() {
                var x = origin.x
                for index in indices {
                    let point = CGPoint(x: x, y: origin.y + CGFloat(row) * (height + spacing))
                    subviews[index].place(
                        at: point, anchor: .topLeading,
                        proposal: ProposedViewSize(width: plan.widths[index], height: height)
                    )
                    x += plan.widths[index] + spacing
                }
            }
        }
        return CGSize(width: plan.width, height: plan.rows.count == 2 ? height * 2 + spacing : height)
    }
}

private struct ActiveIngredientPill: View {
    let item: ActiveIngredientItem
    let onInspect: () -> Void
    let onRemove: () -> Void
    @State private var isPressed = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onInspect) {
                HStack(spacing: 4) {
                    IngredientIconView(ingredient: item.rawValue)

                    Text(item.label)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressReportingStyle(isPressed: $isPressed))
            .clickablePointer()
            .accessibilityHint("Opens its details.")

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.press)
            .clickablePointer()
            .accessibilityLabel("Remove \(item.label)")
        }
        .help(item.label)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(Color.appInk)
        .background(item.category.accentColor, in: .capsule)
        .modifier(HoverBrightness())
        .modifier(PressScale(isPressed: isPressed))
    }
}
