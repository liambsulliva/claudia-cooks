//
//  UnfinishedPrompt.swift
//  claudia-cooks
//

import Foundation

//* a prompt the model was still answering, with what it takes to send it again after the app was closed
nonisolated struct UnfinishedPrompt: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case write, edit, translate
        //* edits that were given back, which wait in their field and are never sent on their own
        case draft
    }

    let recipeID: UUID
    let kind: Kind
    //* empty for a new recipe, whose prompt is saved with its ingredients
    let text: String
    let queuedEdits: [String]
    //* the saved page it was sent on, nil when that was blank
    let page: String?

    //* true for the same prompt, whatever has joined the line behind it since
    func isSameRequest(as other: UnfinishedPrompt) -> Bool {
        recipeID == other.recipeID && kind == other.kind && text == other.text
    }
}
