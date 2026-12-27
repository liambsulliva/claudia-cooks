//
//  DiaryExport.swift
//  claudia-cooks
//

import AppKit
import Observation

//* a recipe on its way to MyFitnessPal, as the fields of its Add Recipe Manually page
@MainActor
@Observable
final class DiaryExport {
    enum Field {
        case name, servings, ingredients
    }

    //* their Recipes tab, where Add Recipe Manually is
    static let recipesURL = URL(string: "https://www.myfitnesspal.com/recipe/box")!

    private(set) var isOpen = false
    var name = ""
    var servings = ""
    var lines: [DiaryLine] = []
    private var copied: (field: Field, text: String)?

    var canCopy: Bool { !DiaryLine.clipboardText(lines).isEmpty }

    func open(_ recipe: GeneratedRecipe) {
        name = recipe.title
        servings = "\(recipe.servingCount)"
        lines = DiaryLine.lines(for: recipe)
        copied = nil
        isOpen = true
    }

    func close() {
        isOpen = false
    }

    func edit(_ id: DiaryLine.ID, to text: String) {
        guard let index = lines.firstIndex(where: { $0.id == id }), lines[index].text != text else { return }
        lines[index].text = text
        lines[index].doubt = nil
    }

    func text(of field: Field) -> String {
        switch field {
        case .name: name.trimmingCharacters(in: .whitespacesAndNewlines)
        case .servings: servings.trimmingCharacters(in: .whitespacesAndNewlines)
        case .ingredients: DiaryLine.clipboardText(lines)
        }
    }

    func isCopied(_ field: Field) -> Bool {
        copied?.field == field && copied?.text == text(of: field)
    }

    func copy(_ field: Field) {
        let text = text(of: field)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = (field, text)
    }

    //* the dialog stays open, so the name and servings can follow the ingredients
    func copyAndOpenSite() {
        copy(.ingredients)
        NSWorkspace.shared.open(Self.recipesURL)
    }
}

extension RecipeBuilderViewModel {
    //* true for a finished recipe with nothing running or in review
    var canSendToDiary: Bool {
        canScaleRecipeServings && currentRecipe?.hasMinimumRecipeContent == true
    }
}
