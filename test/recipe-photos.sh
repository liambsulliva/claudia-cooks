#!/bin/sh
# reads drawn recipe pages with Apple's Vision, and takes photos that a drag brings without a file
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sed -n '/^nonisolated struct ModelPattern/,/^}/p' Models/ModelText.swift | { echo "import Foundation"; cat; } > "$out/pattern.swift"
sed -n '/^extension RecipeSourceKind {/,/^}/p' Views/RecipeDropZone.swift | { echo "import UniformTypeIdentifiers"; cat; } > "$out/types.swift"
# only the file types and errors are needed from the import
sed -n '1,/^\/\/\* the files a recipe was imported from/p' Models/RecipeImport.swift > "$out/kind.swift"
sed -n '/^enum RecipeImportError/,/^}/p' Models/RecipeImport.swift >> "$out/kind.swift"
cat > "$out/main.swift" <<'SWIFT'
import AppKit
import ImageIO
import UniformTypeIdentifiers

let recipe = """
Lemon Chicken Stew
Ingredients
2 pounds chicken thighs
1 1/2 cups white rice
3 cups chicken stock
2 tablespoons lemon juice
Method
Brown the chicken in a heavy pot over medium heat.
Add the rice and stock, cover and simmer for 25 minutes.
Stir in the lemon juice and serve while hot.
"""
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("photos-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func page(width: Int = 1200, height: Int = 1400, ink: NSColor = .black, paper: NSColor? = .white, top: Int = 80) -> CGImage {
    let canvas = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    if let paper {
        canvas.setFillColor(paper.cgColor)
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
    let style = NSMutableParagraphStyle()
    style.lineSpacing = CGFloat(width) / 60
    let area = CGRect(x: width / 15, y: 0, width: width * 13 / 15, height: height - top)
    (recipe as NSString).draw(in: area, withAttributes: [
        .font: NSFont(name: "Georgia", size: CGFloat(width) / 36)!, .foregroundColor: ink, .paragraphStyle: style
    ])
    return canvas.makeImage()!
}
func write(_ image: CGImage, _ name: String, _ type: UTType, orientation: Int = 1) -> URL {
    let file = folder.appendingPathComponent(name)
    let destination = CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
    precondition(CGImageDestinationFinalize(destination), name)
    return file
}
func check(_ lines: [String], _ name: String) {
    let text = lines.joined(separator: " ")
    for line in recipe.components(separatedBy: "\n") { precondition(text.contains(line), "\(name) lost \"\(line)\" in \(lines)") }
}

func readsPhotos() {
    for (name, type) in [("a.heic", UTType.heic), ("a.png", .png), ("a.jpg", .jpeg), ("a.tiff", .tiff)] {
        check(try! RecipePhotoReader.lines(in: write(page(), name, type)), name)
    }
    check(try! RecipePhotoReader.lines(in: write(page(paper: nil), "clear.png", .png)), "black ink on nothing")
    check(try! RecipePhotoReader.lines(in: write(page(ink: .white, paper: nil), "white.png", .png)), "white ink on nothing")
    check(try! RecipePhotoReader.lines(in: write(page(height: 12000, top: 5000), "tall.png", .png)), "a long screenshot")
    check(try! RecipePhotoReader.lines(in: write(page(height: 5200, top: 1500), "cut.png", .png)), "a page across two parts")

    let broken = folder.appendingPathComponent("broken.heic")
    try! Data("not a photo".utf8).write(to: broken)
    do {
        _ = try RecipePhotoReader.lines(in: broken)
        preconditionFailure("a broken file reads as a photo")
    } catch { precondition(error as? RecipeImportError == .unreadable) }

    for (read, mended) in [
        ("11/2 cups rice", "1 1/2 cups rice"), ("31/2 to 41/2 lb", "3 1/2 to 4 1/2 lb"), ("1 1/2 cups", "1 1/2 cups"),
        ("11/16 inch", "11/16 inch"), ("12/25/26", "12/25/26"), ("1/2 cup", "1/2 cup")
    ] { precondition(RecipePhotoReader.mendedFractions(in: read) == mended, read) }
}

final class FakePromise: NSFilePromiseReceiver {
    var types: [String] = []
    var files: [(name: String, data: Data)] = []
    override var fileTypes: [String] { types }
    override func receivePromisedFiles(
        atDestination folder: URL, options: [AnyHashable: Any] = [:], operationQueue: OperationQueue, reader: @escaping (URL, Error?) -> Void
    ) {
        for file in files {
            let url = folder.appendingPathComponent(file.name)
            try! file.data.write(to: url)
            operationQueue.addOperation { reader(url, nil) }
        }
    }
}
//! the test Mac has no pasteboard server, so this answers in its place
final class FakePasteboard: NSPasteboard {
    static var promises: [FakePromise] = []
    static var pictures: [NSPasteboard.PasteboardType: Data] = [:]
    static func holding(_ promises: [FakePromise], _ pictures: [NSPasteboard.PasteboardType: Data]) -> NSPasteboard {
        (Self.promises, Self.pictures) = (promises, pictures)
        return class_createInstance(FakePasteboard.self, 0) as! NSPasteboard
    }
    override func readObjects(forClasses classes: [AnyClass], options: [NSPasteboard.ReadingOptionKey: Any]? = nil) -> [Any]? { Self.promises }
    override func availableType(from types: [NSPasteboard.PasteboardType]) -> NSPasteboard.PasteboardType? { types.first { Self.pictures[$0] != nil } }
    override func data(forType type: NSPasteboard.PasteboardType) -> Data? { Self.pictures[type] }
}
func promise(_ types: [String], _ files: [(String, Data)]) -> FakePromise {
    let promise = class_createInstance(FakePromise.self, 0) as! FakePromise
    promise.types = types
    promise.files = files.map { (name: $0.0, data: $0.1) }
    return promise
}
func dropped(_ pasteboard: NSPasteboard) async -> [String]? {
    guard RecipePromisedFiles.isOffered(on: pasteboard) else { return nil }
    var names: [String]?
    precondition(RecipePromisedFiles.receive(from: pasteboard) { files in
        precondition(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        names = files.map(\.lastPathComponent)
    })
    for _ in 0..<400 where names == nil { try? await Task.sleep(for: .milliseconds(10)) }
    return names ?? []
}

func takesDrags() async {
    let heic = try! Data(contentsOf: write(page(), "drag.heic", .heic)), png = try! Data(contentsOf: write(page(), "drag.png", .png))
    let photos = await dropped(FakePasteboard.holding([promise(["public.heic"], [("IMG_1.HEIC", heic)]), promise(["public.png"], [("IMG_2.png", png)])], [:]))
    precondition(photos == ["IMG_1.HEIC", "IMG_2.png"], "\(photos as Any)")
    let unnamed = await dropped(FakePasteboard.holding([promise(["org.webmproject.webp"], [("photo", png)])], [:]))
    precondition(unnamed == ["photo.png"], "\(unnamed as Any)")
    let short = await dropped(FakePasteboard.holding([promise(["public.heic", "public.jpeg"], [("IMG_3.heic", heic)])], [:]))
    precondition(short == ["IMG_3.heic"], "a drop waits for a file that never comes: \(short as Any)")
    let raw = await dropped(FakePasteboard.holding([], [.png: png]))
    precondition(raw == ["Photo.png"], "\(raw as Any)")
    let film = await dropped(FakePasteboard.holding([promise(["com.apple.quicktime-movie"], [("a.mov", png)])], [:]))
    precondition(film == nil, "a film lights up the drop zone")
}

readsPhotos()
await takesDrags()
try? FileManager.default.removeItem(at: folder)
print("Photo types, see-through and long pictures, joined fractions and drags without a file pass")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Services/RecipeImport/RecipePhotoReader.swift Services/RecipeImport/RecipePromisedFiles.swift \
    "$out/pattern.swift" "$out/types.swift" "$out/kind.swift" "$out/main.swift" -o "$out/test"
"$out/test"
