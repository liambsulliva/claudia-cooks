//
//  DiaryExport.swift
//  claudia-cooks
//

import AppKit
import Observation

//* the recipe on its way to MyFitnessPal, first as a list to check and then as pieces to paste
@MainActor
@Observable
final class DiaryExport {
    enum Piece: CaseIterable {
        case ingredients, name, servings
    }

    //* their Recipes tab, where Add Recipe Manually is
    static let recipesURL = URL(string: "https://www.myfitnesspal.com/recipe/box")!

    private(set) var isOpen = false
    var name = ""
    var servings = ""
    var lines: [DiaryLine] = []
    //* the piece copied last, which is the one on the clipboard
    private(set) var copied: Piece?
    @ObservationIgnored private var panel: DiaryPastePanel?

    var canCopy: Bool { !text(of: .ingredients).isEmpty }
    var lineCount: Int { text(of: .ingredients).split(separator: "\n").count }

    func open(_ recipe: GeneratedRecipe) {
        name = recipe.title
        servings = "\(recipe.servingCount)"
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

    func text(of piece: Piece) -> String {
        switch piece {
        case .ingredients: DiaryLine.clipboardText(lines)
        case .name: name.trimmingCharacters(in: .whitespacesAndNewlines)
        case .servings: servings.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    func copy(_ piece: Piece) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text(of: piece), forType: .string)
        copied = piece
    }

    func copyAndOpenSite() {
        copy(.ingredients)
        close()
        panel?.close()
        let panel = DiaryPastePanel(export: self)
        self.panel = panel
        panel.orderFrontRegardless()
        NSWorkspace.shared.open(Self.recipesURL)
    }

    func closePanel() {
        panel?.close()
        panel = nil
    }
}

extension RecipeBuilderViewModel {
    //* true for a finished recipe with nothing running or in review
    var canSendToDiary: Bool {
        canScaleRecipeServings && currentRecipe?.hasMinimumRecipeContent == true
    }
}
