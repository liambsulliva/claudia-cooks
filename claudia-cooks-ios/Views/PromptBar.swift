//
//  PromptBar.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the Mac's dock under the paper, with the picked ingredients, the prompt, the macros switch, the model and the waiting edits
struct PromptBar: View {
    @Bindable var viewModel: RecipeBuilderViewModel
    //* true while any recipe is being written, not only the open one
    var isModelInUse = false
    //* what the button on the left opens, or nil where the ingredients are already in view
    var drawer: Drawer?
    //* an error lies over the ingredients in their sheet, so it only shows under the paper
    var showsMessage = true
    var tagRows = 2

    struct Drawer {
        //* the file an imported recipe came from, in place of the ingredients
        let isOriginal: Bool
        let open: () -> Void
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(IngredientInspector.self) private var inspector: IngredientInspector?
    @AppStorage(MacroCalculationsPreferenceStore.userDefaultsKey) private var countsMacros = true
    private let models = MLXModelSettingsViewModel.shared
    @State private var presses = PressDebounce()
    @State private var rejectionCount = 0
    //* moves on while a recipe is written, so its minutes left are counted again
    @State private var statusDate = Date.now
    @FocusState private var isFocused: Bool

    private static let shape = UnevenRoundedRectangle.leaf(9, 28)
    //* words that take the place of others fade in alone, since two texts over each other can't be read
    private static let swapIn = AnyTransition.asymmetric(insertion: .opacity, removal: .identity)

    //* a missing model has its own page, which sending a prompt opens
    private var message: String? {
        guard showsMessage, viewModel.errorMessage != viewModel.mlxSetup.modelAvailability else { return nil }
        return viewModel.errorMessage
    }

    var body: some View {
        let ingredients = viewModel.selections.activeIngredients(for: viewModel.framework.applicableCategories)
        let queue = viewModel.editQueue.items

        VStack(alignment: .leading, spacing: 8) {
            if viewModel.showsNoChangesNotice {
                Text("No changes")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.appSecondaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 28)
                    .background(Color.appDock, in: .leafMenu)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
            }
            if let message, !viewModel.isGenerating {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Color.appSecondaryText)
                    .padding(.horizontal, 14)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 0) {
                if !queue.isEmpty {
                    PromptQueue(prompts: queue, onEdit: { id in
                        viewModel.editQueuedEditPrompt(id)
                        isFocused = true
                    }, onRemove: viewModel.removeQueuedEditPrompt)
                    .padding(.horizontal, 16)
                    .transition(.opacity)
                }
                dock(ingredients)
            }
        }
        .motion(value: message)
        .motion(value: viewModel.recipeImport == nil)
        .motion(value: viewModel.changesUnderReview)
        .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.16), value: ingredients)
        .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.16), value: queue.map(\.id))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: primaryAction)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: viewModel.isGenerating)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: viewModel.showsNoChangesNotice)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: showsReset)
        .sensoryFeedback(.error, trigger: rejectionCount)
        .task { await models.refreshAvailability() }
        .task(id: viewModel.isGenerating) {
            while viewModel.isGenerating, (try? await Task.sleep(for: .seconds(5))) != nil { statusDate = .now }
        }
        .onReceive(NotificationCenter.default.publisher(for: .activeModelSelectionDidChange)) { notification in
            if let name = notification.object as? String { models.selectedModelName = name }
        }
        .onChange(of: Focus(recipe: ObjectIdentifier(viewModel), isFocused: isFocused)) { _, new in
            viewModel.promptFieldDidChange(isActive: new.isFocused)
        }
        .onDisappear { viewModel.promptFieldDidChange(isActive: false) }
        .onChange(of: Rejection(recipe: ObjectIdentifier(viewModel), tag: viewModel.rejectedTag)) { old, new in
            // opening another recipe is no rejection
            if old.recipe == new.recipe { rejectionCount += 1 }
        }
    }

    private struct Focus: Equatable {
        let recipe: ObjectIdentifier
        let isFocused: Bool
    }

    private struct Rejection: Equatable {
        let recipe: ObjectIdentifier
        let tag: UUID?
    }

    // MARK: - Dock

    private func dock(_ ingredients: [ActiveIngredientItem]) -> some View {
        let isStill = reduceMotion

        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                if !ingredients.isEmpty {
                    HStack(alignment: .top, spacing: 4) {
                        tags(ingredients)
                        if showsReset { resetButton }
                    }
                    .transition(.offset(y: 6).combined(with: .opacity))
                }
                HStack(alignment: .top, spacing: 4) {
                    if let progress = viewModel.recipeImport {
                        importTag(progress).transition(Self.swapIn)
                    } else {
                        field.transition(Self.swapIn)
                    }
                    if ingredients.isEmpty, showsReset { resetButton }
                }
                if viewModel.changesUnderReview > 1 { changeRow.transition(Self.swapIn) }
            }
            // text that comes in while the dock still grows stays above the buttons
            .clipShape(Rectangle().inset(by: -6))
            controls
                // a button that fades out while the keyboard closes moves along with its row
                .geometryGroup()
        }
        .padding(6)
        .background { Self.shape.fill(Color.appDock).onTapGesture { isFocused = true } }
        .overlay {
            Self.shape
                .strokeBorder(Color.appText.opacity(viewModel.editQueue.isEmpty ? 0 : 0.17), lineWidth: 1)
                .overlay {
                    Self.shape.strokeBorder(Color.appBad, lineWidth: 1.5)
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
        .keyframeAnimator(initialValue: CGFloat(0), trigger: rejectionCount) { content, shift in
            content.offset(x: isStill ? 0 : shift)
        } keyframes: { _ in
            CubicKeyframe(-7, duration: 0.06)
            CubicKeyframe(6, duration: 0.09)
            CubicKeyframe(-4, duration: 0.08)
            CubicKeyframe(2, duration: 0.07)
            CubicKeyframe(0, duration: 0.06)
        }
        // text that comes in while the dock slides moves along with it
        .geometryGroup()
    }

    //* two rows at most, and one while typing, which leaves more of the paper above the keyboard
    private func tags(_ ingredients: [ActiveIngredientItem]) -> some View {
        TagScroller(rows: isFocused || textSize.isAccessibilitySize ? 1 : tagRows) {
            ForEach(ingredients) { item in
                IngredientTag(
                    item: item,
                    onInspect: { inspector?.inspect(item.rawValue, category: item.category) },
                    onRemove: { viewModel.removeActiveIngredient(item) }
                )
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .padding(.top, 2)
    }

    private func importTag(_ progress: RecipeImportProgress) -> some View {
        HStack(spacing: 8) {
            ProgressView()
            SolarIcon("solar-document-text", size: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(progress.fileName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let status = writingStatus { statusText(status) }
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(["Reading \(progress.fileName)", writingStatus].compactMap(\.self).joined(separator: ". "))
    }

    // MARK: - Prompt

    private var field: some View {
        let isEditing = viewModel.acceptsEditPrompts
        let placeholder = isEditing ? "Describe a change to the recipe…" : "What would you like to cook?"
        let shortPrompt = isEditing ? "Edit" : "Prompt"
        let limit = isEditing ? viewModel.editPromptDraftLimit : RecipeSelections.maxGenerationPromptLength
        let status = writingStatus
        let isEmpty = isEditing ? viewModel.editPromptDraft.isEmpty : viewModel.promptDraft.isEmpty

        return ZStack(alignment: .topLeading) {
            // a field cuts its own placeholder after one line
            if isEmpty, let status { statusText(status).allowsHitTesting(false).transition(Self.swapIn) }
            TextField(
                placeholder,
                text: Binding(
                    get: { isEditing ? viewModel.editPromptDraft : viewModel.promptDraft },
                    set: { text in
                        viewModel.promptError = nil
                        let text = String(text.prefix(limit))
                        if isEditing { viewModel.editPromptDraft = text } else { viewModel.promptDraft = text }
                    }
                ),
                prompt: Text(status != nil ? "" : textSize >= .xxLarge ? shortPrompt : placeholder).foregroundStyle(Color.appSecondaryText),
                axis: .vertical
            )
            .lineLimit(1...(textSize.isAccessibilitySize ? 2 : 4))
            .accessibilityLabel(status.map { "\(placeholder) \($0)" } ?? placeholder)
            .focused($isFocused)
            //! the field keeps showing the letters its binding cuts off, so they are cut in its text view too
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidChangeNotification)) { notification in
                guard isFocused, let view = notification.object as? UITextView, view.isFirstResponder,
                      view.markedTextRange == nil, view.text.count > limit else { return }
                view.text = String(view.text.prefix(limit))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    private var showsReset: Bool {
        viewModel.promptError == nil && viewModel.hasStaleSelections && !viewModel.isEditSessionActive && !viewModel.isGenerating
    }

    private var resetButton: some View {
        Button(action: viewModel.resetSelectionsToGeneratedRecipe) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.appSecondaryText)
                .frame(width: 44, height: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityLabel("Reset selections")
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    // MARK: - Writing

    //* how long the recipe still takes, in grey where the placeholder is
    private var writingStatus: String? {
        guard viewModel.isGenerating else { return nil }
        if EnginePause.shared.isCoolingDown { return "Paused until your \(UIDevice.current.model) cools down" }
        if viewModel.activeEditPrompt != nil { return "Pauses if you leave" }
        return "About \(EngineLog.shared.minutesLeft(at: max(statusDate, .now))) min left, pauses if you leave"
    }

    private func statusText(_ status: String) -> some View {
        Text(status)
            .contentTransition(.opacity)
            .motion(value: status)
            .foregroundStyle(Color.appSecondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
    }

    // MARK: - Controls

    private var controls: some View {
        HStack(spacing: 6) {
            if let drawer {
                Button(action: drawer.open) {
                    ZStack {
                        SolarIcon(drawer.isOriginal ? "solar-document-text" : "food-three-leaves", size: 24)
                            .id(drawer.isOriginal)
                            .transition(.opacity)
                    }
                    .motion(value: drawer.isOriginal)
                    .foregroundStyle(Color.appText)
                    .controlShape(Color.appFaint)
                }
                .buttonStyle(.press)
                .accessibilityLabel(
                    drawer.isOriginal ? "Original" : "Ingredients, \(viewModel.selections.totalSelectionCount) picked"
                )
            }
            macrosButton

            Spacer(minLength: 0)
            // a phone has no room for it next to the review's buttons
            if viewModel.isGenerating || !viewModel.hasPendingRecipeEdit || (widthClass == .regular && !textSize.isAccessibilitySize) { modelMenu.transition(Self.swapIn) }

            if viewModel.hasPendingRecipeEdit, !viewModel.isGenerating { rejectAllButton.transition(Self.swapIn) }
            // the old button fades under the new one in the same place
            ZStack(alignment: .trailing) { primaryButton }
        }
    }

    private var macrosButton: some View {
        let isLocked = isModelInUse || viewModel.isGenerating

        return Button { countsMacros.toggle() } label: {
            SolarIcon("solar-fire", size: 24)
                .foregroundStyle(countsMacros ? Color.appInk : .appSecondaryText)
                .controlShape(countsMacros ? viewModel.framework.accentColor : .appFaint)
        }
        .buttonStyle(.press)
        .disabled(isLocked)
        .dimmed(isLocked)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: countsMacros)
        .sensoryFeedback(.selection, trigger: countsMacros)
        .accessibilityLabel("Macro calculations")
        .accessibilityValue(countsMacros ? "On" : "Off")
        .accessibilityHint(isLocked ? "Can change once the recipe is written." : "")
        .accessibilityAddTraits(.isToggle)
    }

    private var modelMenu: some View {
        let isLocked = isModelInUse || viewModel.isGenerating || models.isBusy || models.modelItems.isEmpty

        return Menu {
            Picker("Model", selection: Binding(get: { models.selectedModelName }, set: { models.selectModel(named: $0) })) {
                // a model still to be downloaded is picked from its page in the settings
                ForEach(models.modelItems.filter { $0.isDownloaded || $0.modelName == models.selectedModelName }) { item in
                    Text(item.displayName).tag(item.modelName)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(MLXModelCatalog.option(for: models.selectedModelName).shortName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .truncationMode(.middle)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(Color.appSecondaryText)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .disabled(isLocked)
        .dimmed(isLocked)
        .accessibilityLabel("Model")
        .accessibilityValue(MLXModelCatalog.option(for: models.selectedModelName).displayName)
    }

    private enum PrimaryAction { case send, stop, acceptAll }

    private var hasEditText: Bool {
        viewModel.acceptsEditPrompts && !viewModel.editPromptDraft.allSatisfy(\.isWhitespace)
    }

    //! the Mac shows a spinner until the first word, since ⌘. still stops it, and a phone has only this button
    private var primaryAction: PrimaryAction {
        if hasEditText { return .send }
        if viewModel.isGenerating || viewModel.recipeImport != nil { return .stop }
        return viewModel.hasPendingRecipeEdit ? .acceptAll : .send
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch primaryAction {
        case .send:
            Button(action: submit) {
                ActionLabel(systemImage: "arrow.up", fill: viewModel.framework.accentColor)
                    .dimmed(!canSubmit)
            }
            .buttonStyle(.press)
            .disabled(!canSubmit)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityLabel(sendTitle)
        case .stop:
            Button { press { viewModel.stopGeneration() } } label: {
                ActionLabel(systemImage: "stop.fill", fill: Color(nsColor: ThemeColor.hex(0xB8433A).nsColor), ink: .white)
            }
            .buttonStyle(.press)
            .keyboardShortcut(".", modifiers: .command)
            .accessibilityLabel("Stop")
        case .acceptAll:
            Button { press(viewModel.acceptAllPendingRecipeEditChanges) } label: {
                reviewLabel(viewModel.changesUnderReview > 1 ? "Accept all" : "Accept", fill: viewModel.framework.accentColor, ink: .appInk)
            }
            .buttonStyle(.press)
            .disabled(!viewModel.canReviewPendingRecipeEdit)
            .keyboardShortcut(.return, modifiers: .command)
            .transition(Self.swapIn)
        }
    }

    private var sendTitle: String {
        if viewModel.acceptsEditPrompts { return viewModel.isGenerating ? "Queue edit" : "Apply edit" }
        return viewModel.hasStaleSelections ? "Regenerate" : "Generate"
    }

    private var canSubmit: Bool {
        if viewModel.acceptsEditPrompts { return hasEditText && viewModel.canSendEditPrompt }
        return !viewModel.promptDraft.allSatisfy(\.isWhitespace) || !viewModel.selections.ingredientMakeup.isEmpty
    }

    private func submit() {
        guard canSubmit else { return }
        press {
            isFocused = false
            guard viewModel.mlxSetup.modelAvailability == nil else {
                viewModel.mlxSetup.presentModelSetup()
                return
            }
            if viewModel.acceptsEditPrompts {
                viewModel.submitEditPromptDraft()
            } else {
                viewModel.submitRecipePrompt(viewModel.promptDraft)
            }
        }
    }

    //* the button changes its job in place, so a double tap would send a prompt and stop it
    private func press(_ action: () -> Void) {
        guard presses.allows() else { return }
        action()
    }

    // MARK: - Review

    //* the change shown on the paper, one at a time
    @ViewBuilder
    private var changeRow: some View {
        if let change = viewModel.pendingRecipeEdit?.changes.first {
            HStack(spacing: 6) {
                Text("\(viewModel.changesUnderReview) changes left")
                    .font(.subheadline.weight(.semibold))
                    .contentTransition(.numericText(value: Double(viewModel.changesUnderReview)))
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .padding(.leading, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                changeButton("xmark", label: "Reject change", color: .appBad) { viewModel.denyPendingRecipeEditChange(change.id) }
                changeButton("checkmark", label: "Accept change", color: .appGood) { viewModel.acceptPendingRecipeEditChange(change.id) }
            }
            .disabled(!viewModel.canReviewPendingRecipeEdit)
        }
    }

    private func changeButton(_ systemImage: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 52, height: 44)
                .background(Color.appFaint, in: .leaf(5, 19))
                .contentShape(.leaf(5, 19))
        }
        .buttonStyle(.press)
        .accessibilityLabel(label)
    }

    private var rejectAllButton: some View {
        Button { press(viewModel.rejectAllPendingRecipeEditChanges) } label: {
            reviewLabel(viewModel.changesUnderReview > 1 ? "Reject all" : "Reject", fill: .appFaint, ink: .appText)
        }
        .buttonStyle(.press)
        .disabled(!viewModel.canReviewPendingRecipeEdit)
    }

    private func reviewLabel(_ title: String, fill: Color, ink: Color) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(fill, in: .leaf(6, 20))
            .contentShape(.leaf(6, 20))
            .dimmed(!viewModel.canReviewPendingRecipeEdit)
    }
}

private extension RecipeBuilderViewModel {
    var changesUnderReview: Int { pendingRecipeEdit?.changes.count ?? 0 }
}

private extension View {
    //* the square leaf of a button in the dock's bottom row
    func controlShape(_ fill: Color) -> some View {
        frame(width: 44, height: 44)
            .background(fill, in: .leaf(6, 20))
            .contentShape(.leaf(6, 20))
    }
}

// MARK: - Tags

private struct IngredientTag: View {
    let item: ActiveIngredientItem
    let onInspect: () -> Void
    let onRemove: () -> Void
    @ScaledMetric(relativeTo: .footnote) private var iconSize = 16
    @ScaledMetric(relativeTo: .footnote) private var removeSize = 10

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onInspect) {
                HStack(spacing: 5) {
                    IngredientIconView(ingredient: item.rawValue, size: iconSize)
                    Text(item.label)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                }
                .padding(.leading, 10)
                .frame(minHeight: 36)
                .contentShape(.rect)
            }
            .accessibilityHint("Opens its details.")
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: removeSize, weight: .bold))
                    .frame(width: removeSize + 22)
                    .frame(minHeight: 36, maxHeight: .infinity)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Remove \(item.label)")
        }
        .buttonStyle(.press)
        .fixedSize()
        .foregroundStyle(Color.appInk)
        .background(item.category.accentColor, in: .capsule)
    }
}

//* the tags in one or two even rows, which scroll sideways when they are wider than the dock
private struct TagScroller<Content: View>: View {
    let rows: Int
    @ViewBuilder let content: Content
    //* about a phone's, until it is measured
    @State private var width: CGFloat = 340

    var body: some View {
        ScrollView(.horizontal) {
            TagLayout(oneRowWidth: rows == 1 ? .infinity : width) { content }
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .clipShape(.rect(cornerRadius: 18))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

private struct TagLayout: Layout {
    let oneRowWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let plan = plan(sizes)
        let height = sizes.map(\.height).max() ?? 0
        return CGSize(width: plan.width, height: CGFloat(plan.rows.count) * (height + IngredientTagRows.spacing) - IngredientTagRows.spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let plan = plan(sizes)
        let height = sizes.map(\.height).max() ?? 0
        for (row, indices) in plan.rows.enumerated() {
            var x = bounds.minX
            for index in indices {
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + CGFloat(row) * (height + IngredientTagRows.spacing)), proposal: .unspecified)
                x += plan.widths[index] + IngredientTagRows.spacing
            }
        }
    }

    private func plan(_ sizes: [CGSize]) -> IngredientTagRows {
        IngredientTagRows(widths: sizes.map(\.width), limit: nil, oneRowWidth: oneRowWidth)
    }
}

// MARK: - Queue

//* the edits that wait for the one being written, stacked on the dock
private struct PromptQueue: View {
    let prompts: [RecipeEditPromptQueue.Item]
    let onEdit: (UUID) -> Void
    let onRemove: (UUID) -> Void

    private static let shape = UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 16, style: .continuous)

    var body: some View {
        ViewThatFits(in: .vertical) {
            rows
            ScrollView { rows }
        }
        // half a row more than three, which shows that it scrolls
        .frame(maxHeight: 154)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.appDock, in: Self.shape)
        .overlay { Self.shape.strokeBorder(Color.appText.opacity(0.17), lineWidth: 1).allowsHitTesting(false) }
        .clipShape(Self.shape)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(prompts.enumerated()), id: \.element.id) { index, prompt in
                HStack(spacing: 0) {
                    Text(prompt.text.replacingOccurrences(of: "\n", with: " "))
                        .font(.subheadline)
                        .foregroundStyle(Color.appSecondaryText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    button("pencil", label: "Edit queued prompt \(index + 1)") { onEdit(prompt.id) }
                    button("xmark", label: "Remove queued prompt \(index + 1)") { onRemove(prompt.id) }
                }
                .padding(.leading, 14)
                .transition(.opacity)
            }
        }
    }

    private func button(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.appSecondaryText)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityLabel(label)
    }
}
