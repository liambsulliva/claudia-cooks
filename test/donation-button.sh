#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# the icons only load from a compiled catalog, so build one inside a small app
app=$out/Test.app/Contents
mkdir -p "$app/MacOS" "$app/Resources" "$out/Icons.xcassets"
cp -R Assets.xcassets/SolarIcons Assets.xcassets/BrandIcons Assets.xcassets/Contents.json "$out/Icons.xcassets"
xcrun actool "$out/Icons.xcassets" --compile "$app/Resources" --platform macosx --minimum-deployment-target 26.0 >/dev/null
plutil -create xml1 "$app/Info.plist"
plutil -insert CFBundleIdentifier -string claudia-cooks.donation-test "$app/Info.plist"
plutil -insert CFBundleExecutable -string test "$app/Info.plist"

cat > "$out/main.swift" <<'SWIFT'
import AppKit
import SwiftUI

actor InferenceActivityTracker {
    static let shared = InferenceActivityTracker()
    var isBusy: Bool { false }
}

enum RecipeGenerationService {
    static func summarizePreferenceCache(_ text: String) async throws -> String { text }
}

var opened: [URL] = []
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
precondition(NSImage(named: "solar-cup-hot") != nil, "the cup icon is missing")
let day = Date.now.addingTimeInterval(-86400)
let recipes = [("Chicken Noodle Soup", RecipeFramework.soups), ("Lentil Grain Bowl", .bowls), ("Braised Short Ribs", .braises)].map {
    SavedRecipe(id: UUID(), title: $0.0, framework: $0.1, createdAt: day, updatedAt: day, fileName: "sample.md", isBlank: false, selections: StoredRecipeSelections())
}
let size = CGSize(width: 248, height: 420)
let hosting = NSHostingView(rootView: FileSystemSection(
    recipes: recipes, selectedRecipeID: recipes[0].id, generatingRecipeIDs: [],
    accentColor: RecipeFramework.soups.accentColor, activeModelDisplayName: "sample", isModelReady: true,
    recipeMarkdown: { _ in nil }, isBlank: { _ in false }, fileURL: { _ in nil },
    libraryFolderURL: FileManager.default.temporaryDirectory, onSelectRecipe: { _ in }, onMoveRecipe: { _, _ in },
    isBusy: { _ in false }, onRenameRecipe: { _, _ in }, onPasteRecipe: { _, _ in }, onDeleteRecipes: { _ in },
    onAddMore: {}, onOpenModelSetup: {}
)
.frame(width: size.width, height: size.height)
.background(Color.appBackground)
.environment(\.openURL, OpenURLAction { opened.append($0); return .handled }))
let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -3000, y: 0), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
window.contentView = hosting
window.orderFrontRegardless()
//! SwiftUI fills in its accessibility tree only for an assistive app
app.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))

func elements(_ node: NSObject) -> [NSObject] {
    let selector = NSSelectorFromString("accessibilityChildren")
    let children = node.responds(to: selector) ? node.perform(selector)?.takeUnretainedValue() as? [NSObject] : nil
    return [node] + (children ?? []).flatMap(elements)
}
func text(_ node: NSObject, _ name: String) -> String? {
    let selector = NSSelectorFromString(name)
    return node.responds(to: selector) ? node.perform(selector)?.takeUnretainedValue() as? String : nil
}
func donateButton() -> NSObject? {
    elements(hosting).first {
        text($0, "accessibilityRole") == NSAccessibility.Role.button.rawValue
            && [text($0, "accessibilityLabel"), text($0, "accessibilityTitle")].contains("Buy Me a Coffee")
    }
}
func snapshot(_ name: String) async {
    guard let folder = ProcessInfo.processInfo.environment["DONATION_SNAPSHOTS"] else { return }
    try? await Task.sleep(for: .milliseconds(400))
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    image.size = size
    hosting.cacheDisplay(in: hosting.bounds, to: image)
    try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
}

for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
    hosting.appearance = NSAppearance(named: appearance)
    try? await Task.sleep(for: .milliseconds(300))
    await snapshot(name)
}

for _ in 0..<200 where donateButton() == nil { try? await Task.sleep(for: .milliseconds(10)) }
guard let button = donateButton() else { fatalError("the sidebar has no donation button") }
typealias Press = @convention(c) (NSObject, Selector) -> Bool
let selector = NSSelectorFromString("accessibilityPerformPress")
_ = unsafeBitCast(button.method(for: selector), to: Press.self)(button, selector)
for _ in 0..<200 where opened.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
precondition(opened == [URL(string: "https://buymeacoffee.com/liambsulliva")!], "opened \(opened)")
print("donation button passes")
SWIFT

sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Utilities/HorizontalArrowKeyMonitor.swift Utilities/CommandKeyHold.swift Utilities/ClickAwayFocus.swift Utilities/AppPalette.swift Utilities/LeafShape.swift Utilities/HeadingFont.swift Views/IngredientCategory+Style.swift Utilities/ThemeStore.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift Services/RecipeLibraryStore.swift \
    Utilities/SwitchPacer.swift Views/FileSystemSection.swift Views/DonationButton.swift Views/SolarIcon.swift Views/BlankPageView.swift Views/GhostButtonStyle.swift \
    Views/ClickablePointer.swift Views/RecipeFramework+Style.swift "$out/main.swift" -o "$app/MacOS/test"
"$app/MacOS/test"
