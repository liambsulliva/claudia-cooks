//
//  RecipeImport.swift
//  claudia-cooks
//

import Foundation
import UniformTypeIdentifiers

enum RecipeSourceKind: String, Codable, Sendable {
    case pdf
    case markdown
    case photo

    init?(fileExtension: String) {
        switch fileExtension.lowercased() {
        case "pdf": self = .pdf
        case "md", "markdown": self = .markdown
        case "jpg", "jpeg", "jfif", "png", "heic", "heif", "tif", "tiff", "webp", "gif", "bmp": self = .photo
        // a vector drawing counts as an image too, but nothing here can draw one
        case let name where UTType(filenameExtension: name).map { $0.conforms(to: .image) && !$0.conforms(to: .svg) } == true: self = .photo
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .pdf: "PDF"
        case .markdown: "Markdown"
        case .photo: "Photo"
        }
    }
}

//* the files a recipe was imported from, which the library keeps a copy of
struct RecipeSource: Codable, Hashable, Sendable {
    var kind: RecipeSourceKind
    //* paths inside the library folder, in page order
    var files: [String]
    //* false until the model has read the files, so a relaunch can pick the import up again
    var isRead = false
}

//* the text of a file before the model has seen it
struct RecipeImportText: Equatable, Sendable {
    var lines: [String]
    //* true for text read off a photo or a scan, which can have misread letters
    var isScanned = false

    var text: String { lines.joined(separator: "\n") }
    var isEmpty: Bool { !lines.contains { $0.contains(where: \.isLetter) } }

    static func + (lhs: RecipeImportText, rhs: RecipeImportText) -> RecipeImportText {
        RecipeImportText(lines: lhs.lines + rhs.lines, isScanned: lhs.isScanned || rhs.isScanned)
    }
}

enum RecipeImportError: LocalizedError, Equatable {
    case locked
    case couldNotSave
    case unreadable
    case noRecipe
    case noSteps
    case noIngredients
    case tooLong
    case modelStopped

    var errorDescription: String? {
        switch self {
        case .locked: "It's locked with a password, so unlock it in Preview and try again."
        case .couldNotSave: "Claudia couldn't save a copy of the file in your recipe library."
        case .unreadable: "The app can't find any text in it."
        case .noRecipe: "The model couldn't find ingredients and steps in it."
        case .noSteps: "It has ingredients but no steps, so import it together with a photo of the steps."
        case .noIngredients: "It has steps but no ingredients, so import it together with a photo of the ingredients."
        case .tooLong: "It's too long to read at once, so try a file with one recipe."
        case .modelStopped: "The model stopped before it finished, so try again."
        }
    }
}

struct RecipeImportProgress: Equatable {
    var fileName: String
    //* the copy the library keeps, whose first page shows until the model writes
    var preview: URL?
    var isWaiting = true
}

struct RecipeImportFailure: Identifiable, Equatable {
    let id = UUID()
    let fileName: String
    let error: RecipeImportError

    var title: String { "Couldn't import \(fileName)" }
}

protocol RecipeFileReading: Sendable {
    func text(of files: [URL]) async throws -> RecipeImportText
}

@MainActor
protocol RecipeTextProviding: AnyObject {
    //* how many tokens a request and its reply can take together
    var contextLength: Int { get }

    //* onStart runs once the model is free, since another recipe can be ahead in line
    func writeText(
        _ request: IdleModelRequest,
        onStart: () -> Void,
        onPartialText: @escaping @Sendable (String) -> Void
    ) async throws -> String
}

//* decides which photos dropped together are further pages of the one before
enum RecipePhotoPages {
    static func groups(_ photos: [RecipeImportText]) -> [[Int]] {
        photos.indices.reduce(into: [[Int]]()) { groups, index in
            if let last = groups.last, continues(photos[index], after: last.map { photos[$0] }) {
                groups[groups.count - 1].append(index)
            } else {
                groups.append([index])
            }
        }
    }

    private static func continues(_ photo: RecipeImportText, after pages: [RecipeImportText]) -> Bool {
        guard !photo.isEmpty else { return false }
        guard let title = title(of: photo) else { return true }
        // a printed page repeats the title in its header
        let words = IngredientNameKey.words(title)
        let earlier = Set(pages.flatMap { $0.lines.prefix(8) }.flatMap(IngredientNameKey.words))
        return ingredientCount(in: photo) < 2 && words.allSatisfy(earlier.contains)
    }

    private static func ingredientCount(in photo: RecipeImportText) -> Int {
        photo.lines.count { $0.count < 90 && IngredientLineParser.parse($0).amount != nil }
    }

    private static let smallWords: Set<String> = ["a", "and", "with", "the", "of", "in", "for", "on", "to", "or", "by", "from"]
    private static let credit = ModelPattern(#"^(?:by|recipe (?:by|courtesy)|adapted|serves|yield|total|prep|cook)\b|https?:|www\."#)

    //* a short line near the top in capitals, before any ingredient or step
    static func title(of photo: RecipeImportText) -> String? {
        for line in photo.lines.prefix(8) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if RecipeFieldLabel.match(text, isHeading: true) != nil || IngredientLineParser.parse(text).amount != nil { return nil }
            let words = text.split(whereSeparator: \.isWhitespace).filter { !smallWords.contains($0.lowercased()) }
            guard words.count >= 2, words.count <= 12, let last = text.last, !".,;:".contains(last), !credit.matches(text),
                  words.allSatisfy({ $0.first { $0.isLetter || $0.isNumber }?.isUppercase == true }) else { continue }
            return text
        }
        return nil
    }
}

extension RecipeSourceKind {
    static let contentTypes: [UTType] = [.pdf, .image] + ["md", "markdown"].compactMap { UTType(filenameExtension: $0) }
}
