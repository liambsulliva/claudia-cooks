//
//  PromptBar.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the bar under the paper, which takes prompts, shows progress and steps through the changes of an edit
struct PromptBar: View {
    @Bindable var viewModel: RecipeBuilderViewModel
    //* what the button on the left opens, or nil where the ingredients are already in view
    var drawer: Drawer?
    //* an error lies over the ingredients in their sheet, so it only shows under the paper
    var showsMessage = true

    struct Drawer {
        //* the file an imported recipe came from, in place of the ingredients
        let isOriginal: Bool
        let open: () -> Void
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var isFocused: Bool

    //* a missing model has its own page, which sending a prompt opens
    private var message: String? {
        guard showsMessage, viewModel.errorMessage != viewModel.mlxSetup.modelAvailability else { return nil }
        return viewModel.errorMessage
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

            HStack(alignment: textSize.isAccessibilitySize || viewModel.hasPendingRecipeEdit || viewModel.isGenerating ? .center : .bottom, spacing: 8) {
                if viewModel.recipeImport != nil {
                    ReadingStatus(viewModel: viewModel)
                } else if viewModel.isGenerating {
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
        let shortPrompt = isEditing ? "Edit" : "Prompt"
        let limit = isEditing ? RecipeSelections.maxEditPromptLength : RecipeSelections.maxGenerationPromptLength

        if let drawer {
            Button(action: drawer.open) {
                if drawer.isOriginal { originalLabel } else { ingredientsLabel }
            }
            .buttonStyle(.press)
            .accessibilityLabel(
                drawer.isOriginal ? "Original" : "Ingredients, \(viewModel.selections.totalSelectionCount) picked"
            )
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
            prompt: Text(textSize >= .xxLarge ? shortPrompt : placeholder).foregroundStyle(Color.appSecondaryText),
            axis: .vertical
        )
        .lineLimit(1...(textSize.isAccessibilitySize ? 2 : 4))
        .accessibilityLabel(placeholder)
        .focused($isFocused)
        .padding(.leading, drawer == nil ? 10 : 0)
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

    private var originalLabel: some View {
        SolarIcon("solar-document-text", size: 24)
            .foregroundStyle(Color.appInk)
            .frame(width: 44, height: 44)
            .background(viewModel.framework.accentColor, in: .leaf(6, 20))
            .contentShape(.leaf(6, 20))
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
                        .dynamicTypeSize(...DynamicTypeSize.large)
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

    // MARK: - Review

    @ViewBuilder
    private func review(_ change: RecipeEditPendingChange) -> some View {
        let count = viewModel.pendingRecipeEdit?.changes.count ?? 0

        let label = count == 1 ? "1 change left" : "\(count) changes left"
        Text(textSize.isAccessibilitySize ? "\(count) left" : label)
            .accessibilityLabel(label)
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

private struct ReadingStatus: View {
    let viewModel: RecipeBuilderViewModel

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text("Reading the recipe")
                .font(.body.weight(.semibold))
        }
        .padding(.leading, 12)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)

        StopButton(viewModel: viewModel)
    }
}

private struct StopButton: View {
    let viewModel: RecipeBuilderViewModel

    var body: some View {
        Button { viewModel.stopGeneration() } label: {
            ActionLabel(systemImage: "stop.fill", fill: Color(nsColor: ThemeColor.hex(0xB8433A).nsColor), ink: .white)
        }
        .buttonStyle(.press)
        .accessibilityLabel("Stop")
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

        StopButton(viewModel: viewModel)
    }

    private func status(at date: Date) -> String {
        if pause.isCoolingDown { return "Paused until your \(UIDevice.current.model) cools down" }
        if viewModel.activeEditPrompt != nil { return "Keep the app open" }
        return "Keep the app open, about \(EngineLog.shared.minutesLeft(at: date)) min left"
    }
}
