//
//  RecipePromisedFiles.swift
//  claudia-cooks
//

import AppKit
import ImageIO
import UniformTypeIdentifiers

//* takes a drag that brings a picture without a file of its own, as Photos, Mail and browsers do
enum RecipePromisedFiles {
    private static let pictures: [UTType] = [.heic, .heif, .webP, .png, .jpeg, .tiff]
    private static let pictureTypes = pictures.map { NSPasteboard.PasteboardType($0.identifier) }
    static let types = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) } + pictureTypes

    static func isOffered(on pasteboard: NSPasteboard) -> Bool {
        !promises(on: pasteboard).isEmpty || pasteboard.availableType(from: pictureTypes) != nil
    }

    private static func promises(on pasteboard: NSPasteboard) -> [NSFilePromiseReceiver] {
        let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        return promises.filter { $0.fileTypes.contains(where: isRecipeType) }
    }

    private static func isRecipeType(_ name: String) -> Bool {
        // older apps give an extension in place of a type
        if RecipeSourceKind(fileExtension: name) != nil { return true }
        guard let type = UTType(name) else { return false }
        return RecipeSourceKind.contentTypes.contains { type.conforms(to: $0) } && !type.conforms(to: .svg)
    }

    //* writes the files to a folder of their own, which goes once the library has its copies
    static func receive(from pasteboard: NSPasteboard, then use: @escaping ([URL]) -> Void) -> Bool {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("drop-\(UUID().uuidString)")
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return false }
        let picture = picture(on: pasteboard)
        let finish = { (files: [URL]) in
            var files = files.compactMap(named)
            if files.isEmpty, let picture {
                let file = folder.appendingPathComponent("Photo.\(picture.fileExtension)")
                if (try? picture.data.write(to: file)) != nil { files = [file] }
            }
            if !files.isEmpty { use(files) }
            try? FileManager.default.removeItem(at: folder)
        }

        let promises = promises(on: pasteboard)
        guard !promises.isEmpty else {
            guard picture != nil else { return false }
            finish([])
            return true
        }
        let expected = promises.reduce(0) { $0 + max($1.fileTypes.count, 1) }
        var files: [URL] = []
        var replies = [Int](repeating: 0, count: promises.count)
        var isFinished = false
        func end() {
            guard !isFinished else { return }
            isFinished = true
            finish(files)
        }
        for (index, promise) in promises.enumerated() {
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { file, error in
                if error == nil { files.append(file) }
                replies[index] += 1
                if replies.reduce(0, +) >= expected {
                    end()
                } else if !replies.contains(0) {
                    // an app can list more types than it has files, so a short wait ends the drop
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: end)
                }
            }
        }
        return true
    }

    private static func picture(on pasteboard: NSPasteboard) -> (data: Data, fileExtension: String)? {
        for (type, name) in zip(pictures, pictureTypes) {
            if let data = pasteboard.data(forType: name), let fileExtension = type.preferredFilenameExtension { return (data, fileExtension) }
        }
        return nil
    }

    //* a browser can name a picture after its address, with no extension or a wrong one
    private static func named(_ file: URL) -> URL? {
        if RecipeSourceKind(fileExtension: file.pathExtension) != nil { return file }
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let type = CGImageSourceGetType(source) as String?,
              let fileExtension = UTType(type)?.preferredFilenameExtension else { return nil }
        let renamed = file.appendingPathExtension(fileExtension)
        return (try? FileManager.default.moveItem(at: file, to: renamed)) == nil ? nil : renamed
    }
}
