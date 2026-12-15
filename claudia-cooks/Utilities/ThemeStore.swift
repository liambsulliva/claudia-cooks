//
//  ThemeStore.swift
//  claudia-cooks
//

import Foundation
import Observation

@Observable
final class ThemeStore {
    static let shared = ThemeStore()
    static let userDefaultsKey = "appTheme"

    private(set) var selection: ThemeSelection

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var colorsByThemeID: [String: ThemeColors] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selection = ThemeSelection(storedID: defaults.string(forKey: Self.userDefaultsKey))
    }

    var colors: ThemeColors {
        let theme = selection.active
        if let colors = colorsByThemeID[theme.id] {
            return colors
        }

        let colors = ThemeColors(theme: theme)
        colorsByThemeID[theme.id] = colors
        return colors
    }

    func preview(_ id: String) {
        update { $0.preview(id) }
    }

    func movePreview(by offset: Int) {
        update { $0.movePreview(by: offset) }
    }

    func cancelPreview() {
        update { $0.cancelPreview() }
    }

    func keep(_ id: String) {
        update { $0.keep(id) }
        defaults.set(selection.keptID, forKey: Self.userDefaultsKey)
    }

    //* writes only a real change, since every write redraws each open window
    private func update(_ change: (inout ThemeSelection) -> Void) {
        var changed = selection
        change(&changed)
        if changed != selection {
            selection = changed
        }
    }
}
