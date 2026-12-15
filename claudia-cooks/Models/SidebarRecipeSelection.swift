//
//  SidebarRecipeSelection.swift
//  claudia-cooks
//

import Foundation

//* the sidebar's selected rows, where openID is the recipe on screen and visibleIDs are the listed rows in order
struct SidebarRecipeSelection: Equatable, Sendable {
    enum Click: Equatable, Sendable {
        case plain
        case toggle
        case range
        case addRange

        init(command: Bool, shift: Bool) {
            switch (command, shift) {
            case (false, false): self = .plain
            case (true, false): self = .toggle
            case (false, true): self = .range
            case (true, true): self = .addRange
            }
        }
    }

    private(set) var selectedRecipeIDs: Set<UUID> = []
    private(set) var anchorID: UUID?

    var hasMultiple: Bool {
        selectedRecipeIDs.count > 1
    }

    func contains(_ id: UUID) -> Bool {
        selectedRecipeIDs.contains(id)
    }

    mutating func click(_ id: UUID, _ click: Click, openID: UUID?, visibleIDs: [UUID]) {
        switch click {
        case .plain:
            select(id)
        case .toggle:
            toggle(id)
        case .range:
            selectedRecipeIDs = range(to: id, openID: openID, visibleIDs: visibleIDs)
        case .addRange:
            selectedRecipeIDs.formUnion(range(to: id, openID: openID, visibleIDs: visibleIDs))
        }
    }

    mutating func select(_ id: UUID) {
        selectedRecipeIDs = [id]
        anchorID = id
    }

    //* drops rows that left the list, and falls back to the open recipe when none are left
    mutating func prune(openID: UUID?, visibleIDs: [UUID]) {
        selectedRecipeIDs.formIntersection(visibleIDs)
        if let anchorID, !visibleIDs.contains(anchorID) {
            self.anchorID = nil
        }
        if selectedRecipeIDs.isEmpty, let openID, visibleIDs.contains(openID) {
            select(openID)
        }
    }

    func deleteKeyTargets(visibleIDs: [UUID]) -> [UUID] {
        visibleIDs.filter(selectedRecipeIDs.contains)
    }

    //* a right-click inside a multi-selection acts on all of it, and anywhere else on the clicked row alone
    func contextMenuTargets(for id: UUID, visibleIDs: [UUID]) -> [UUID] {
        hasMultiple && contains(id) ? deleteKeyTargets(visibleIDs: visibleIDs) : [id]
    }

    private mutating func toggle(_ id: UUID) {
        guard contains(id) else {
            selectedRecipeIDs.insert(id)
            anchorID = id
            return
        }
        // the last selected row stays selected, so Delete always has a target on screen
        guard hasMultiple else {
            return
        }
        selectedRecipeIDs.remove(id)
        if anchorID == id {
            anchorID = nil
        }
    }

    private mutating func range(to id: UUID, openID: UUID?, visibleIDs: [UUID]) -> Set<UUID> {
        guard let end = visibleIDs.firstIndex(of: id) else {
            return [id]
        }
        guard let startID = [anchorID, openID].compactMap({ $0 }).first(where: visibleIDs.contains),
              let start = visibleIDs.firstIndex(of: startID) else {
            anchorID = id
            return [id]
        }
        anchorID = startID
        return Set(visibleIDs[min(start, end)...max(start, end)])
    }
}
