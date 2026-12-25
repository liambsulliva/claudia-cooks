//
//  DiaryExport.swift
//  claudia-cooks
//

import AppKit
import Observation

//* a recipe's ingredients on their way to MyFitnessPal, as a list to check and copy
@MainActor
@Observable
final class DiaryExport {
    //* their Recipes tab, where Add Recipe Manually is
    static let recipesURL = URL(string: "https://www.myfitnesspal.com/recipe/box")!

    private(set) var isOpen = false
    var lines: [DiaryLine] = []

    var canCopy: Bool { !DiaryLine.clipboardText(lines).isEmpty }

    func open(_ recipe: GeneratedRecipe) {
        lines = DiaryLine.lines(for: recipe)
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

    func copyAndOpenSite() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(DiaryLine.clipboardText(lines), forType: .string)
        close()
        NSWorkspace.shared.open(Self.recipesURL)
    }
}

extension RecipeBuilderViewModel {
    //* true for a finished recipe with nothing running or in review
    var canSendToDiary: Bool {
        canScaleRecipeServings && currentRecipe?.hasMinimumRecipeContent == true
    }
}
