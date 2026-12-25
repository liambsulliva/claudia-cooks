//
//  RecipeFileReader.swift
//  claudia-cooks
//

import AppKit
import PDFKit
import Vision

nonisolated struct RecipeFileReader: RecipeFileReading {
    //* a page with less text than this is a scan
    private static let minimumPageText = 40
    //* the model can't take more text than this many pages have
    private static let maximumScannedPages = 12

    func text(of files: [URL]) async throws -> RecipeImportText {
        // Vision takes seconds the first time, so it stays off the main thread
        let reading = Task.detached(priority: .userInitiated) {
            var lines: [String] = []
            var isScanned = false
            for file in files {
                try Task.checkCancellation()
                let (text, scanned) = try Self.read(file)
                lines += text
                isScanned = isScanned || scanned
            }
            return (lines, isScanned)
        }
        let (lines, isScanned) = try await withTaskCancellationHandler { try await reading.value } onCancel: { reading.cancel() }
        return await RecipeImportText(lines: lines, isScanned: isScanned)
    }

    private static func read(_ file: URL) throws -> (lines: [String], isScanned: Bool) {
        switch file.pathExtension.lowercased() {
        case "pdf": try readPDF(file)
        case "md", "markdown": (try readMarkdown(file), false)
        default: (try recognize(VNImageRequestHandler(url: file)), true)
        }
    }

    private static func readMarkdown(_ file: URL) throws -> [String] {
        var encoding = String.Encoding.utf8
        guard let text = try? String(contentsOf: file, usedEncoding: &encoding) else { throw RecipeImportError.unreadable }
        return RecipeClipping.lines(of: text)
    }

    private static func readPDF(_ file: URL) throws -> (lines: [String], isScanned: Bool) {
        guard let document = PDFDocument(url: file) else { throw RecipeImportError.unreadable }
        guard !document.isLocked else { throw RecipeImportError.locked }
        var lines: [String] = []
        var scans = 0
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            let text = page.string ?? ""
            if text.count(where: \.isLetter) >= minimumPageText {
                lines += text.components(separatedBy: .newlines)
            } else if page.bounds(for: .mediaBox).width > 0 {
                scans += 1
                guard scans <= maximumScannedPages else { throw RecipeImportError.tooLong }
                lines += try recognize(page)
            }
        }
        lines = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (lines, scans > 0)
    }

    private static func recognize(_ page: PDFPage) throws -> [String] {
        let bounds = page.bounds(for: .mediaBox)
        let scale = min(2200 / max(bounds.width, bounds.height), 4)
        let picture = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
        guard let image = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        return try recognize(VNImageRequestHandler(cgImage: image))
    }

    private static func recognize(_ handler: VNImageRequestHandler) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        do {
            try handler.perform([request])
        } catch {
            throw RecipeImportError.unreadable
        }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }
}
