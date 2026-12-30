//
//  StartScreen.swift
//  claudia-cooks-ios
//

#if DEBUG
import Foundation

//* launched with "-startScreen recipe", opens that screen with the first recipe, for pictures from the simulator
enum StartScreen: String {
    case list, new, recipe, ingredients, review, details, diary
    case settings, model, theme, language, units, preferences, credits
    case download, downloading, progress, timer, timers, amount, reading, original

    static var chosen: StartScreen? {
        UserDefaults.standard.string(forKey: "startScreen").flatMap(StartScreen.init)
    }

    //* saves three timers before the app reads them, since starting one asks for a permission
    static func prepare() {
        guard chosen == .timers else { return }
        let samples: [(String, String, Double, Bool)] = [
            ("2 minutes", "Cook until the spinach is wilted", 72, true), ("10 minutes", "Boil the pasta", 520, false),
            ("45 minutes", "Rest the dough", 1900, true),
        ]
        let timers = samples.map { text, line, left, isRunning in
            KitchenTimer(
                id: UUID(), alarmID: UUID(), text: text, line: line, language: .english, duration: ChipDuration(text)?.low ?? left,
                phase: isRunning ? .running(end: .now + left) : .paused(remaining: left)
            )
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(timers), forKey: "kitchenTimers")
    }

    static var opensDrawer: Bool { chosen == .ingredients || chosen == .original }

    //* the chip whose sheet is opened with the recipe
    @MainActor
    static func chip(in session: RecipeSessionController) -> InspectedChip? {
        switch chosen {
        case .timer: InspectedChip(kind: .time, text: "10 minutes", line: "Boil the pasta until al dente, about 10 minutes.")
        case .amount: InspectedChip(kind: .measure, text: "1/2 cup", line: "1/2 cup grated Parmesan")
        default: nil
        }
    }

    private var settingsPage: AppScreen? {
        switch self {
        case .model: .model
        case .theme: .theme
        case .language: .language
        case .units: .units
        case .preferences: .preferences
        case .credits: .credits
        default: nil
        }
    }

    @MainActor
    func open(in session: RecipeSessionController, library: RecipeLibraryStore) -> [AppScreen] {
        if self != .download { session.mlxSetup.leaveModelSetup() }
        if let settingsPage { return [.settings, settingsPage] }
        switch self {
        case .settings: return [.settings]
        case .new: return [.newRecipe]
        case .download, .list: return []
        case .downloading, .progress:
            ModelInstallCoordinator.shared.showSample(TurboFieldfareModelStore.modelIdentifier, fraction: 0.42)
            if self == .progress { session.mlxSetup.presentModelSetup() }
            return []
        case .reading, .original:
            // a file put there for the picture, since the simulator has no camera
            let folder = URL.documentsDirectory.appending(path: "Samples")
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            if self == .original, let imported = library.recipes.first(where: { !library.originals(of: $0).isEmpty }) {
                session.open(imported.id)
            } else {
                session.importFiles(files)
            }
            return [.recipe]
        default: break
        }

        guard let recipe = library.recipes.first else { return [] }
        session.open(recipe.id)
        if self == .review, let markdown = library.recipeMarkdown(for: recipe),
           let page = RecipeMarkdownRecipeParser.parse(markdown, framework: recipe.framework), page.ingredients.count >= 5 {
            var edit = RecipeEditPendingDiff(recipe: page)
            edit.merge([
                RecipeEditAppliedChange(section: .ingredients, index: 1, before: page.ingredients[1], after: "1 lb extra-firm tofu, crumbled"),
                RecipeEditAppliedChange(section: .ingredients, index: 4, before: page.ingredients[4], after: "1/2 cup vegetable broth"),
            ])
            session.activeBuilder.pendingRecipeEdit = edit
        }
        return [.recipe]
    }
}
#endif
