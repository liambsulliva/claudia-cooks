//
//  PromptBar.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the bar under the paper, which takes prompts, shows progress and steps through the changes of an edit
struct PromptBar: View {
    @Bindable var viewModel: RecipeBuilderViewModel
    //* nil inside the ingredients sheet, where the button has nothing to open
    var onShowIngredients: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool

    //* only under the paper, since the sheet's bar lies over the ingredients
    private var message: String? {
        guard onShowIngredients != nil else { return nil }
        return viewModel.errorMessage ?? viewModel.mlxSetup.modelAvailability
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message, !viewModel.isGenerating {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Color.appSecondaryText)
                    .padding(.horizontal, 14)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .bottom, spacing: 8) {
                if viewModel.isGenerating || viewModel.recipeImport != nil {
                    WritingStatus(viewModel: viewModel)
                } else if let change = viewModel.pendingRecipeEdit?.changes.first {
                    review(change)
                } else {
                    prompt
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color.appDock, in: .leaf(9, 28))
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: viewModel.isGenerating)
    }

    // MARK: - Prompt

    @ViewBuilder
    private var prompt: some View {
        let isEditing = viewModel.acceptsEditPrompts
        let placeholder = isEditing ? "Change the recipe" : "What are you cooking?"
        let limit = isEditing ? RecipeSelections.maxEditPromptLength : RecipeSelections.maxGenerationPromptLength

        if let onShowIngredients {
            Button(action: onShowIngredients) { ingredientsLabel }
                .buttonStyle(.press)
                .accessibilityLabel("Ingredients, \(viewModel.selections.totalSelectionCount) picked")
        }

        TextField(
            placeholder,
            text: Binding(
                get: { isEditing ? viewModel.editPromptDraft : viewModel.promptDraft },
                set: { text in
                    viewModel.promptError = nil
                    if isEditing {
                        viewModel.editPromptDraft = String(text.prefix(limit))
                    } else {
                        viewModel.promptDraft = String(text.prefix(limit))
                    }
                }
            ),
            prompt: Text(placeholder).foregroundStyle(Color.appSecondaryText),
            axis: .vertical
        )
        .lineLimit(1...4)
        .focused($isFocused)
        .padding(.leading, onShowIngredients == nil ? 10 : 0)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 44)

        Button(action: submit) {
            ActionLabel(systemImage: "arrow.up", fill: viewModel.framework.accentColor)
                .opacity(canSubmit ? 1 : 0.45)
        }
        .buttonStyle(.press)
        .disabled(!canSubmit)
        .accessibilityLabel(isEditing ? "Send" : "Generate")
    }

    private var ingredientsLabel: some View {
        let count = viewModel.selections.totalSelectionCount

        return SolarIcon("food-three-leaves", size: 24)
            .foregroundStyle(Color.appInk)
            .frame(width: 44, height: 44)
            .background(viewModel.framework.accentColor, in: .leaf(6, 20))
            .contentShape(.leaf(6, 20))
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text("\(count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color(nsColor: ThemeColor.hex(0xFFF8E8).nsColor))
                        .padding(.horizontal, 5)
                        .frame(minWidth: 19, minHeight: 19)
                        .background(Color.appInk, in: .leaf(3, 10))
                        .offset(x: 2, y: -3)
                }
            }
    }

    private var canSubmit: Bool {
        if viewModel.acceptsEditPrompts {
            return viewModel.canSendEditPrompt && !viewModel.editPromptDraft.allSatisfy(\.isWhitespace)
        }
        return !viewModel.promptDraft.allSatisfy(\.isWhitespace) || !viewModel.selections.ingredientMakeup.isEmpty
    }

    private func submit() {
        guard canSubmit else { return }
        isFocused = false
        if viewModel.acceptsEditPrompts {
            viewModel.submitEditPromptDraft()
        } else {
            viewModel.submitRecipePrompt(viewModel.promptDraft)
        }
    }

    // MARK: - Review

    @ViewBuilder
    private func review(_ change: RecipeEditPendingChange) -> some View {
        let count = viewModel.pendingRecipeEdit?.changes.count ?? 0

        Text(count == 1 ? "1 change left" : "\(count) changes left")
            .font(.body.weight(.semibold))
            .contentTransition(.numericText())
            .padding(.leading, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)

        Button { viewModel.denyPendingRecipeEditChange(change.id) } label: {
            reviewLabel("xmark", color: .appBad)
        }
        .buttonStyle(.press)
        .accessibilityLabel("Reject change")

        Button { viewModel.acceptPendingRecipeEditChange(change.id) } label: {
            reviewLabel("checkmark", color: .appGood)
        }
        .buttonStyle(.press)
        .accessibilityLabel("Accept change")
    }

    private func reviewLabel(_ systemImage: String, color: Color) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(color)
            .frame(width: 52, height: 44)
            .background(Color.appFaint, in: .leaf(5, 19))
            .contentShape(.leaf(5, 19))
    }
}

private struct WritingStatus: View {
    let viewModel: RecipeBuilderViewModel
    private let pause = EnginePause.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            Text(status(at: context.date))
                .font(.subheadline.weight(.medium))
                .padding(.leading, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }

        Button { viewModel.stopGeneration() } label: {
            ActionLabel(systemImage: "stop.fill", fill: Color(nsColor: ThemeColor.hex(0xB8433A).nsColor), ink: .white)
        }
        .buttonStyle(.press)
        .accessibilityLabel("Stop")
    }

    private func status(at date: Date) -> String {
        if pause.isCoolingDown { return "Paused until your phone cools down" }
        if viewModel.activeEditPrompt != nil { return "Keep the app open" }
        return "Keep the app open, about \(EngineLog.shared.minutesLeft(at: date)) min left"
    }
}
