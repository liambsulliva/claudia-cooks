//
//  IngredientContextSection.swift
//  claudia-cooks
//

import SwiftUI

/// The text about one ingredient's role in one recipe, for the ingredient modal.
/// It draws nothing when the store has no text and none queued, so the modal needs no check of its own.
struct IngredientContextSection: View {
    private let givenRecipeID: UUID?
    private let ingredient: String
    private let givenStore: IngredientContextStore?

    @Environment(\.ingredientContextRecipeID) private var openRecipeID

    init(recipeID: UUID, ingredient: String, store: IngredientContextStore? = nil) {
        self.givenRecipeID = recipeID
        self.ingredient = ingredient
        self.givenStore = store
    }

    //* for the ingredient modal, which shows the recipe that is open on the paper
    init(identity: IngredientIdentity, store: IngredientContextStore? = nil) {
        self.givenRecipeID = nil
        self.ingredient = identity.name
        self.givenStore = store
    }

    //* the app's own store, unless a preview brings one
    private var store: IngredientContextStore {
        givenStore ?? .shared
    }

    var body: some View {
        if let recipeID = givenRecipeID ?? openRecipeID {
            text(in: recipeID)
        }
    }

    private func text(in recipeID: UUID) -> some View {
        let state = store.state(of: ingredient, in: recipeID)

        return Group {
            switch state {
            case .none:
                EmptyView()
            case .waiting:
                section {
                    WritingMark()
                        .accessibilityLabel("Writing")
                }
            case .writing(let partial):
                section {
                    passage(partial, isWriting: true)
                }
            case .done(let text):
                section {
                    passage(text, isWriting: false)
                }
            }
        }
        //* an ingredient the user has open is written ahead of the rest of the recipe
        .task(id: "\(recipeID.uuidString)|\(ingredient)|\(state == .waiting)") {
            store.prioritise(ingredient, in: recipeID)
        }
    }

    private func section(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("In this recipe")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.appSecondaryText)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func passage(_ text: String, isWriting: Bool) -> some View {
        let parts = IngredientContextText.parts(text)

        VStack(alignment: .leading, spacing: 8) {
            if parts.role.isEmpty, parts.swap == nil {
                WritingMark()
                    .accessibilityLabel("Writing")
            } else if !parts.role.isEmpty {
                line(parts.role, showsMark: isWriting && parts.swap == nil)
            }

            if let swap = parts.swap {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Swap")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appSecondaryText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: Capsule())

                    line(swap, showsMark: isWriting)
                }
            }
        }
    }

    //* the mark sits at the end of the last line while the text is still arriving
    private func line(_ text: String, showsMark: Bool) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 4) {
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if showsMark {
                WritingMark()
                    .accessibilityHidden(true)
            }
        }
    }
}

extension EnvironmentValues {
    //* the recipe on the paper, set by the screen that hosts the ingredient modal
    @Entry var ingredientContextRecipeID: UUID?
}

//* three dots that take turns to brighten while the model writes, and sit still with Reduce Motion
struct WritingMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let phase = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate * 2.4

            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Color.primary.opacity(reduceMotion ? 0.45 : 0.25 + 0.45 * brightness(index, at: phase)))
                        .frame(width: 4, height: 4)
                }
            }
        }
        .frame(height: 12)
    }

    private func brightness(_ index: Int, at phase: Double) -> Double {
        max(0, sin(phase - Double(index) * 0.9))
    }
}

#Preview("Writing and done") {
    let recipeID = UUID()
    let subject = IngredientContextSubject(
        recipeID: recipeID,
        fingerprint: "preview",
        recipeText: "T: Garlic Chicken Rice Bowl",
        ingredientNames: ["chicken", "jasmine rice", "garlic cloves"],
        selection: [("chicken", "protein"), ("jasmine rice", "carbs"), ("garlic", "aromatics"), ("tofu", "protein")]
            .map { IngredientContextSubject.Pick(name: $0.0, category: $0.1) }
    )
    let texts = [
        "chicken": "The chicken is the main protein, seared first so its browned bits flavour the glaze. Swap: tofu would make the bowl vegetarian and softer.",
        "jasmine rice": "The rice is the base that soaks up the garlic glaze."
    ]
    let store = IngredientContextStore(
        archive: IngredientContextArchive(directory: FileManager.default.temporaryDirectory.appendingPathComponent("preview-context")),
        backend: IngredientContextBackend(
            isReady: { true },
            write: { request, onPartialText in
                let line = request.userPrompt.split(separator: "\n").last { $0.hasPrefix("Ingredient: ") } ?? ""
                let ingredient = String(line.dropFirst("Ingredient: ".count))
                let text = texts[ingredient] ?? "Garlic gives the glaze its sharp, savoury edge."
                for end in stride(from: 8, through: text.count, by: 8) {
                    try await Task.sleep(for: .milliseconds(220))
                    onPartialText(String(text.prefix(end)))
                }
                return text
            }
        )
    )

    VStack(alignment: .leading, spacing: 20) {
        IngredientContextSection(recipeID: recipeID, ingredient: "chicken", store: store)
        IngredientContextSection(recipeID: recipeID, ingredient: "rice", store: store)
        IngredientContextSection(recipeID: recipeID, ingredient: "garlic", store: store)
        IngredientContextSection(recipeID: recipeID, ingredient: "salmon", store: store)
    }
    .padding(24)
    .frame(width: 380)
    .task {
        store.recipeDidSettle(subject)
    }
}
