//
//  RecipeEditPromptQueue.swift
//  claudia-cooks
//

import Foundation

struct RecipeEditPromptQueue: Equatable, Sendable {
    static let capacity = 5

    struct Item: Identifiable, Equatable, Sendable {
        var id = UUID()
        var text: String
    }

    private(set) var items: [Item] = []

    var isEmpty: Bool {
        items.isEmpty
    }

    var isFull: Bool {
        items.count >= Self.capacity
    }

    @discardableResult
    mutating func append(_ text: String) -> Bool {
        guard !isFull else {
            return false
        }
        items.append(Item(text: text))
        return true
    }

    mutating func popFirst() -> String? {
        items.isEmpty ? nil : items.removeFirst().text
    }

    mutating func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    mutating func removeAll() {
        items.removeAll()
    }

    //* hands back the row's text, and leaves the replacement in its place when there is one
    mutating func take(_ id: UUID, replacingWith replacement: String) -> String? {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            return nil
        }

        let text = items[index].text
        if replacement.isEmpty {
            items.remove(at: index)
        } else {
            items[index].text = replacement
        }
        return text
    }
}
