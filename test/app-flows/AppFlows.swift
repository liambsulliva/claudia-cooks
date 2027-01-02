import AppKit
import SwiftUI
import WebKit

// the ssh session has no pasteboard server
final class FlowBoard {
    private(set) var changeCount = 0
    private(set) var text: String?
    @discardableResult func clearContents() -> Int { text = nil; changeCount += 1; return changeCount }
    @discardableResult func setString(_ text: String, forType: NSPasteboard.PasteboardType) -> Bool { self.text = text; return true }
    func string(forType: NSPasteboard.PasteboardType) -> String? { text }
}
extension NSPasteboard { static let flows = FlowBoard() }

// writes what each flow asks for, a line at a time, and holds a request while `isHeld`
final class ScriptedModel: RecipeInferenceBackend {
    static let shared = ScriptedModel()
    var isReady = true
    var isHeld = false
    var generated = 0
    var edited: [String] = []
    var changes: [RecipeEditToolCall] = []
    let backendKind = ModelBackendKind.turboFieldfare
    var isPromptActive = false
    func prewarmEditPrompt(for recipe: GeneratedRecipe, framework: RecipeFramework, selections: RecipeSelections) {}
    func prewarmGenerationPrefix(for framework: RecipeFramework) {}
    func prewarmGenerationPrefix(for framework: RecipeFramework, selections: RecipeSelections) {}
    func restoreWarmPrefix() {}
    func invalidateContinuation() {}
    func fastReadingDidChange() {}
    func summarizePreferenceCache(_ text: String) async throws -> String { text }
    func availability() async -> MLXAvailability { isReady ? .ready : .modelNotDownloaded(missingModel: TurboFieldfareModelStore.modelIdentifier) }
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections, onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        generated += 1
        for draft in drafts { onPartialResponse?(draft); try await Task.sleep(for: .milliseconds(50)) }
        if let last = drafts.last { return last }
        var recipe = GeneratedRecipe(title: "Scripted Supper", summary: "A quick dinner.", macros: RecipeMacros(servings: 2, calories: 500, proteinGrams: 30, carbsGrams: 40, fatGrams: 20), ingredients: ["1 lb chicken thighs", "1 cup rice"], steps: ["Simmer the rice for 15 minutes."], tips: [])
        recipe.syncEntriesFromIngredients()
        var partial = recipe; partial.steps = []
        try await Task.sleep(for: .milliseconds(150))
        onPartialResponse?(partial)
        try await hold()
        return recipe
    }
    func editRecipe(_ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String) async throws -> RecipeEditPatchResult {
        edited.append(editPrompt)
        try await Task.sleep(for: .milliseconds(150))
        try await hold()
        return RecipeEditToolCallApplier.apply(changes, to: recipe)
    }
    func writeIdleText(_ request: IdleModelRequest, onPartialText: (@Sendable (String) -> Void)?) async throws -> String {
        guard let reply else { throw CancellationError() }
        try await Task.sleep(for: .milliseconds(100)); onPartialText?(reply); return reply
    }
    var reply: String?
    //* the recipe so far, sent one after the other while it writes
    var drafts: [GeneratedRecipe] = []
    private func hold() async throws { while isHeld { try await Task.sleep(for: .milliseconds(30)) } }
}

final class FlowApp: NSApplication {
    static var window: NSWindow?
    static var event: NSEvent?
    override var keyWindow: NSWindow? { Self.window }
    override var isActive: Bool { true }
    override var mainWindow: NSWindow? { Self.window }
    override var currentEvent: NSEvent? { Self.event ?? super.currentEvent }
}
final class FlowWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { FlowApp.window === self }
    override var isMainWindow: Bool { FlowApp.window === self }
    var delivered = false
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func sendEvent(_ event: NSEvent) { delivered = true; super.sendEvent(event) }
}

// without a desktop session SwiftUI only hands clicks to a gesture that sits on a button
extension View {
    func flowGesture(_ gesture: some Gesture) -> some View {
        overlay { Button {} label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).simultaneousGesture(gesture).accessibilityHidden(true) }
    }
}

extension CGRect { var center: CGPoint { CGPoint(x: midX, y: midY) } }

struct Node {
    let object: NSObject
    let window: NSWindow
    private func read(_ name: String) -> Any? {
        let s = NSSelectorFromString(name)
        return object.responds(to: s) ? object.perform(s)?.takeUnretainedValue() : nil
    }
    var label: String { read("accessibilityLabel") as? String ?? "" }
    var title: String { read("accessibilityTitle") as? String ?? "" }
    var name: String { let t = label.isEmpty ? title : label; return t.isEmpty && role == "StaticText" ? value : t }
    var value: String { read("accessibilityValue").map { "\($0)" } ?? "" }
    var hint: String { read("accessibilityHelp") as? String ?? "" }
    var role: String { (read("accessibilityRole") as? String ?? "").replacingOccurrences(of: "AX", with: "") }
    func bool(_ name: String) -> Bool {
        typealias F = @convention(c) (NSObject, Selector) -> Bool
        let s = NSSelectorFromString(name)
        return object.responds(to: s) && unsafeBitCast(object.method(for: s), to: F.self)(object, s)
    }
    var isEnabled: Bool { bool("isAccessibilityEnabled") }
    var isSelected: Bool { bool("isAccessibilitySelected") }
    var frame: CGRect {
        typealias F = @convention(c) (NSObject, Selector) -> CGRect
        let s = NSSelectorFromString("accessibilityFrame")
        guard object.responds(to: s) else { return .zero }
        return window.convertFromScreen(unsafeBitCast(object.method(for: s), to: F.self)(object, s))
    }
    var children: [Node] {
        (read("accessibilityChildren") as? [Any] ?? []).compactMap { ($0 as? NSObject).map { Node(object: $0, window: window) } }
    }
    var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
}

@MainActor enum Flows {
    static let env = ProcessInfo.processInfo.environment
    static let out = env["FLOW_OUT"]!
    static let model = ScriptedModel.shared
    static var session: RecipeSessionController!
    static var store: RecipeLibraryStore!
    static var window: FlowWindow!
    static var urls: [URL] = []
    @discardableResult static func opened(_ url: URL) -> Bool { urls.append(url); return true }
    static var builder: RecipeBuilderViewModel { session.activeBuilder }

    static func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
    @discardableResult static func check(_ what: String, _ isTrue: Bool, _ detail: @autoclosure () -> String = "") -> Bool {
        print(isTrue ? "PASS" : "FAIL", what, isTrue ? "" : detail()); return isTrue
    }
    @discardableResult static func until(_ what: String, _ detail: @autoclosure () -> String = "", _ condition: () -> Bool) async -> Bool {
        for _ in 0..<120 where !condition() { await wait(25) }
        return check(what, condition(), detail())
    }

    // MARK: finding

    static func all(in window: NSWindow? = nil) -> [Node] {
        var seen = Set<ObjectIdentifier>(), found: [Node] = []
        func walk(_ node: Node, _ depth: Int) {
            guard depth < 70, seen.insert(ObjectIdentifier(node.object)).inserted, !(node.object is WKWebView) else { return }
            found.append(node)
            node.children.forEach { walk($0, depth + 1) }
        }
        let window = window ?? self.window!
        walk(Node(object: window, window: window), 0)
        for item in window.toolbar?.items ?? [] { if let view = item.view { walk(Node(object: view, window: window), 1) } }
        return found
    }
    static func node(_ name: String, _ role: String? = nil, nth: Int = 0, in window: NSWindow? = nil) -> Node? {
        let hits = all(in: window).filter { $0.name == name && (role == nil || $0.role == role) && $0.frame.width > 0 }
        return hits.indices.contains(nth) ? hits[nth] : nil
    }
    static func has(_ name: String) -> Bool { node(name) != nil }

    // MARK: input

    static func send(_ event: NSEvent, to window: NSWindow? = nil) {
        let window = window ?? self.window!
        FlowApp.event = event
        (window as? FlowWindow)?.delivered = false
        NSApp.sendEvent(event)
        if (window as? FlowWindow)?.delivered == false {
            if event.type == .keyDown, window.performKeyEquivalent(with: event) {} else { window.sendEvent(event) }
        }
        FlowApp.event = nil
    }
    static func mouse(_ type: NSEvent.EventType, _ p: CGPoint, _ flags: NSEvent.ModifierFlags = [], count: Int = 1, in window: NSWindow? = nil) {
        let window = window ?? self.window!
        send(NSEvent.mouseEvent(with: type, location: p, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)!, to: window)
    }
    static func click(_ p: CGPoint, _ flags: NSEvent.ModifierFlags = [], count: Int = 1, in window: NSWindow? = nil) async {
        mouse(.leftMouseDown, p, flags, count: count, in: window); await wait(30)
        mouse(.leftMouseUp, p, flags, count: count, in: window); await wait(250)
    }
    static func scroll(_ p: CGPoint, _ delta: Int32) async {
        let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0)!
        // the event has no window here, so its place on the screen stands for its place in the window
        cg.location = CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y)
        let event = NSEvent(cgEvent: cg)!
        NSApp.sendEvent(event); await wait(30)
    }
    static func rightClick(_ p: CGPoint) async {
        for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
            let plain = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            let cg = plain.cgEvent!; cg.setIntegerValueField(.mouseEventButtonNumber, value: 1)
            let event = NSEvent(cgEvent: cg)!
            send(event); await wait(40)
        }
        await wait(300)
    }
    static func drag(_ a: CGPoint, _ b: CGPoint, hold: Int = 30) async {
        mouse(.leftMouseDown, a); await wait(hold)
        for i in 1...8 { let t = CGFloat(i) / 8; mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)); await wait(16) }
        await wait(60); mouse(.leftMouseUp, b); await wait(300)
    }
    @discardableResult static func tap(_ name: String, _ role: String? = "Button", nth: Int = 0, in window: NSWindow? = nil) async -> Bool {
        guard let node = node(name, role, nth: nth, in: window) else { check("find \(name)", false); return false }
        await click(node.center, in: window); return true
    }
    static func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            send(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: FlowApp.window!.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!, to: FlowApp.window)
        }
        await wait(300)
    }
    static func escape() async { await key("\u{1B}", 53) }
    static func enter(_ flags: NSEvent.ModifierFlags = []) async { await key("\r", 36, flags) }
    static func type(_ text: String) async {
        guard let view = window.firstResponder as? NSTextView else { check("a text field has the focus to type \(text)", false, "\(String(describing: window.firstResponder))"); return }
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)); await wait(120)
    }

    // MARK: page

    static func webs(in view: NSView) -> [WKWebView] { (view as? WKWebView).map { [$0] } ?? view.subviews.flatMap(webs) }
    static func page() async -> WKWebView? {
        for web in webs(in: window.contentView!) where web.bounds.width > 200 {
            if (try? await web.evaluateJavaScript("document.body.innerText.includes(\(quoted(builder.currentRecipe?.title ?? "")))")) as? Bool == true { return web }
        }
        return nil
    }
    static func quoted(_ text: String) -> String { String(data: try! JSONEncoder().encode(text), encoding: .utf8)! }
    static func js(_ code: String) async -> Any? {
        guard let web = await page() else { return nil }
        return try? await web.evaluateJavaScript(code)
    }
    // the window point at the middle of an element on the page
    static func point(_ element: String) async -> CGPoint? {
        guard let web = await page(),
              let r = try? await web.evaluateJavaScript("(() => { const e = \(element); if (!e) return null; e.scrollIntoView({block:'center'}); const r = e.getBoundingClientRect(); return [r.x + r.width/2, r.y + r.height/2]; })()") as? [Double] else { return nil }
        await wait(100)
        let y = web.isFlipped ? r[1] : web.bounds.height - r[1]
        return web.convert(CGPoint(x: r[0], y: y), to: nil)
    }

    // MARK: setup

    static func add(_ id: UUID = UUID(), _ framework: RecipeFramework, _ recipe: GeneratedRecipe, _ picks: [(String, IngredientCategory)]) {
        var recipe = recipe; recipe.syncEntriesFromIngredients()
        var s = RecipeSelections(); for (n, c) in picks { s.toggle(n, in: c) }
        store.upsert(sessionID: id, title: recipe.title, framework: framework, recipeMarkdown: RecipeMarkdownRenderer.render(recipe: recipe, framework: framework), selections: s, ingredientEntries: recipe.ingredientEntries)
    }
    static let main = UUID()
    static var graphMoves = false
    static func fill() {
        add(UUID(), .bakes, GeneratedRecipe(title: "Lemon Olive Oil Cake", summary: "A soft cake.", macros: RecipeMacros(servings: 8, calories: 320, proteinGrams: 5, carbsGrams: 40, fatGrams: 16), ingredients: ["2 cups flour", "1 cup olive oil", "2 lemons"], steps: ["Bake at 350°F for 40 minutes."], tips: []), [("Olive Oil", .fats), ("Lemon", .acids)])
        add(UUID(), .sautes, GeneratedRecipe(title: "鶏の照り焼き", summary: "甘辛い照り焼き。", macros: RecipeMacros(servings: 2, calories: 420, proteinGrams: 34, carbsGrams: 18, fatGrams: 20), ingredients: ["鶏もも肉 300 g", "しょうゆ 大さじ2"], steps: ["10分焼く。"], tips: [], language: .japanese), [("Chicken", .protein)])
        add(UUID(), .handhelds, GeneratedRecipe(title: "Crispy Tofu Tacos", summary: "Quick tacos.", ingredients: ["1 block tofu", "8 tortillas"], steps: ["Fry the tofu for 8 minutes."], tips: []), [("Tofu", .protein), ("Tortilla", .carbs)])
        add(main, .bowls, GeneratedRecipe(title: "Lemon Herb Chicken Rice Bowl", summary: "Bright chicken over garlicky rice with crisp greens.", macros: RecipeMacros(servings: 2, calories: 560, proteinGrams: 42, carbsGrams: 55, fatGrams: 18), ingredients: ["1 lb chicken thighs", "1 cup rice", "2 cups spinach", "2 tbsp olive oil", "3 cloves garlic", "1 lemon"], steps: ["Simmer 1 cup rice for 15 minutes.", "Sear the chicken at 400°F for 6 minutes per side."], tips: ["Rest the chicken for 5 minutes before slicing."]), [("Chicken", .protein), ("Rice", .carbs), ("Olive Oil", .fats), ("Garlic", .aromatics)])
    }

    static func open(size: CGSize = CGSize(width: 1460, height: 844), reduce: Bool = false) async {
        let root = ContentView(libraryStore: store).environment(store).environment(IngredientCatalogStore.shared)
            .environment(\.openURL, OpenURLAction { opened($0); return .handled })
            .environment(\._accessibilityReduceMotion, reduce)
        let host = NSHostingController(rootView: root)
        host.sceneBridgingOptions = .all
        window = FlowWindow(contentRect: NSRect(x: 40, y: 40, width: 1280, height: 820), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = host
        FlowApp.window = window
        window.setFrame(NSRect(origin: CGPoint(x: 40, y: 40), size: size), display: true)
        window.orderFrontRegardless()
        await wait(1200)
        window.setFrame(NSRect(origin: CGPoint(x: 40, y: 40), size: size), display: true)
        NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        await wait(1500)
    }
    static func run() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        let app = FlowApp.shared
        app.setActivationPolicy(.accessory)
        ClickAwayFocus.install()
        UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        store = RecipeLibraryStore(libraryURL: URL(fileURLWithPath: out + "/lib-\(UUID().uuidString)"), watchDirectory: false)
        switch env["FLOW_SET"] ?? "" {
        case "first": await first()
        case "pick": await pick()
        case "chips": await chips()
        case "graph": await graph(reduce: false)
        case "graph-still": await graph(reduce: true)
        case "write": await write()
        case "page": await pageFlows()
        case "switch": await switching()
        case "everyday": await everyday()
        case "window", "reduce": await windowFlows()
        default: print("FAIL no such set")
        }
        exit(0)
    }

    // MARK: sets

    static func first() async {
        model.isReady = false
        await open()
        await until("first launch opens the model setup") { has("Download") && has("Cancel") }
        check("setup hides or disables the cards under it", all().filter { $0.name.hasPrefix("Bowls") && $0.role == "Button" }.allSatisfy { !$0.isEnabled })
        await escape()
        await until("escape closes the setup") { !session.mlxSetup.showModelSetupSheet }
        await wait(500)
        check("it stays closed", !session.mlxSetup.showModelSetupSheet)
        check("the starter screen lists every framework", RecipeFramework.allCases.allSatisfy { f in all().contains { $0.role == "Button" && $0.name.contains(f.title) } })
        if let card = all().first(where: { $0.role == "Button" && $0.name.contains("Bowls") }) { await click(card.center) }
        await until("a card starts the first recipe") { store.recipes.count == 1 && builder.framework == .bowls }
        await wait(500)
        await tap("Chicken"); check("a chip picks without the model", isPicked("Chicken"))
        await enter(.command)
        await until("generating without the model reopens the setup or says why") { session.mlxSetup.showModelSetupSheet || builder.promptError != nil || builder.errorMessage != nil }
        if session.mlxSetup.showModelSetupSheet { await tap("Cancel"); check("cancel closes the setup", !session.mlxSetup.showModelSetupSheet) }
        await tap("Model Setup"); check("the sidebar's button opens the setup", session.mlxSetup.showModelSetupSheet)
        await tap("Cancel"); check("and cancel closes it", !session.mlxSetup.showModelSetupSheet)
        // every framework from the picker
        for f in RecipeFramework.allCases {
            await key("n", 45, .command)
            guard let card = all().first(where: { $0.role == "Button" && $0.name.contains(f.title) && $0.frame.height > 60 }) else { check("⌘N shows \(f.title)", false); await escape(); continue }
            await click(card.center); await wait(300)
            check("⌘N starts \(f.title)", builder.framework == f && !has("Recipe Frameworks"), "\(builder.framework)")
        }
        await key("n", 45, .command); check("⌘N opens the picker", has("Recipe Frameworks"))
        await escape(); await wait(200); check("escape closes the picker", !has("Recipe Frameworks"))
        await key("n", 45, .command); await tap("Close"); await wait(200); check("the X closes the picker", !has("Recipe Frameworks"))
    }

    static func isPicked(_ name: String) -> Bool { builder.selections.activeIngredients(for: IngredientCategory.allCases).contains { $0.rawValue.hasPrefix(name) } }
    static func chip(_ name: String) -> Node? {
        // the dock's tag has the same name and sits under the chips
        all().filter { $0.role == "Button" && $0.name == name && $0.frame.height >= 28 }.first
    }
    static func pick() async {
        fill(); await open()
        await key("n", 45, .command)
        if let card = all().first(where: { $0.role == "Button" && $0.name.contains("Bowls") && $0.frame.height > 60 }) { await click(card.center) }
        await wait(600)
        guard let chicken = chip("Chicken") else { check("find the Chicken chip", false); return }
        await click(chicken.center); check("a click picks a chip", isPicked("Chicken")); check("VoiceOver hears it as selected", chip("Chicken")?.isSelected == true)
        await click(chip("Chicken")!.center); check("a second click drops it", !isPicked("Chicken"))
        await rightClick(chip("Chicken")!.center)
        let variants = IngredientCatalogStore.shared.variants(for: "Chicken") ?? []
        check("a right-click opens the variants", variants.first.map(has) == true, "\(variants)")
        if let first = variants.first, has(first) {
            await tap(first); await wait(200)
            check("a click picks the variant and closes the menu", chip("Chicken")?.value == first && !has(variants[1]), chip("Chicken")?.value ?? "-")
        }
        // press, hold, slide to the second row, let go
        let c = chip("Chicken")!.frame, m = IngredientVariantMenuMetrics.self
        mouse(.leftMouseDown, CGPoint(x: c.midX, y: c.midY)); await wait(500)
        mouse(.leftMouseDragged, CGPoint(x: c.midX + 3, y: c.midY)); await wait(150)
        check("press and hold opens the variants", has(variants[1]))
        let target = CGPoint(x: c.maxX + m.gap + 60, y: c.maxY - m.verticalPadding - m.rowHeight * 1.5)
        for i in 1...6 { mouse(.leftMouseDragged, CGPoint(x: c.midX + (target.x - c.midX) * CGFloat(i) / 6, y: c.midY + (target.y - c.midY) * CGFloat(i) / 6)); await wait(20) }
        mouse(.leftMouseUp, target); await wait(400)
        check("letting go on a row picks it", chip("Chicken")?.value.contains(variants[1]) == true && !has(variants.last!), chip("Chicken")?.value ?? "-")
        // the dock
        if let remove = all().first(where: { $0.name.hasPrefix("Remove ") && $0.name.contains("Chicken") }) { await click(remove.center) }
        await wait(300)
        // custom
        await tap("Custom"); await type("Ghost Pepper"); await enter(); await wait(300)
        check("a custom ingredient is added and kept", IngredientCategory.allCases.contains { IngredientCatalogStore.shared.keptItems(for: $0).contains("Ghost Pepper") } && chip("Ghost Pepper")?.isSelected == true)
        await click(chip("Ghost Pepper")?.center ?? .zero); check("a kept chip toggles off", chip("Ghost Pepper")?.isSelected == false)
        await tap("Custom"); await type("Nope"); await escape(); await wait(200)
        check("escape leaves the custom field empty", !has("Nope") && has("Custom"))
        await tap("Remove Ghost Pepper for good"); await wait(300); check("the X forgets a kept ingredient", !has("Ghost Pepper"))
        // the caps
        let cat = IngredientCategory.protein
        for option in IngredientCatalogStore.shared.optionGroups(for: cat).flatMap(\.options).prefix(8) { if let node = chip(option) { await click(node.center) } }
        check("a full category takes no more", builder.selections.selectionCount(for: cat) == cat.maxSelectionCount, "\(builder.selections.selectionCount(for: cat))")
        check("its counter says so", has("\(cat.maxSelectionCount) of \(cat.maxSelectionCount) selected"))
        if let tag = all().first(where: { $0.hint == "Opens its details." }) {
            await click(tag.center); await wait(400); check("a dock tag opens the ingredient dialog", has("Show in graph"))
            if has("Type") {
                await tap("Type"); await wait(300); await key("\u{F701}", 125); await enter(); await wait(300)
            }
            await escape(); await wait(300); check("escape closes the dialog", !has("Show in graph"))
            await click(tag.center); await wait(400); await tap("Show in graph"); await wait(500)
            check("show in graph opens the graph", !has("Generate"))
            await tap("Editor", "Button"); await wait(400)
        }
        // a pick after the recipe is written can go back
        await enter(.command); await until("generates") { builder.recipeMarkdown.contains("Scripted") && !builder.isGenerating }; await wait(400)
        let kept = builder.selections.activeIngredients(for: IngredientCategory.allCases).map(\.label)
        if let rice = chip("Rice") { await click(rice.center) }; check("a new pick offers Regenerate and a reset", has("Regenerate") && has("Reset selections"))
        await tap("Reset selections"); await wait(300); check("reset goes back to the recipe's picks", builder.selections.activeIngredients(for: IngredientCategory.allCases).map(\.label) == kept)
    }

    // the graph draws on one canvas, so its nodes are found by the frames it gives to VoiceOver
    static func graph(reduce: Bool) async {
        fill(); await open(reduce: reduce)
        await tap("Graph", "Button")
        func nodes() -> [Node] { all().filter { $0.role == "Button" && $0.value.hasPrefix("In ") && $0.value.contains("recipe") } }
        func frame(_ name: String) -> CGRect { nodes().first { $0.name == name }?.frame ?? .zero }
        func settle() async {
            // nodes report where they are once they stop
            var last: [CGRect] = []; await wait(150)
            for _ in 0..<80 where graphMoves { await wait(100) }
            for _ in 0..<40 { let now = nodes().map(\.frame); if now == last, !now.isEmpty { return }; last = now; await wait(250) }
            check("the graph settles", false)
        }
        func overlaps() -> [String] {
            let all = nodes()
            return all.indices.flatMap { i in all.indices.filter { j in
                let a = all[i].frame, b = all[j].frame
                return j > i && hypot(a.midX - b.midX, a.midY - b.midY) < (a.width + b.width) / 2 - 1
            }.map { "\(all[i].name) on \(all[$0].name)" } }
        }
        func empty() -> CGPoint {
            let taken = nodes().map { $0.frame.insetBy(dx: -70, dy: -40) }
            for x in stride(from: 330.0, to: 1400, by: 30) { for y in stride(from: 120.0, to: 620, by: 30) where !taken.contains(where: { $0.contains(CGPoint(x: x, y: y)) }) { return CGPoint(x: x, y: y) } }
            return CGPoint(x: 1440, y: 20)
        }
        func isOpen(_ name: String) -> Bool { has("Close") && all().contains { $0.role == "Group" && $0.name.localizedCaseInsensitiveContains(name) } }
        func seen(_ name: String, _ was: CGRect) -> String { "\(was) now \(frame(name)), close \(has("Close")), groups \(all().filter { $0.role == "Group" }.map(\.name).filter { !$0.isEmpty }.prefix(6)), near \(nodes().filter { hypot($0.center.x - was.midX, $0.center.y - was.midY) < 90 }.map { "\($0.name) \($0.frame)" })" }
        func shut() async { if has("Close") { await escape(); await wait(300) }; await settle() }

        await until("nodes can be found by their frames") { nodes().count > 8 }; await settle()
        let names = nodes().map(\.name)
        check("each ingredient is there once", Set(names).count == names.count && names.contains { $0.localizedCaseInsensitiveContains("tofu") }, "\(names)")
        let canvas = CGRect(x: 248, y: 0, width: window.frame.width - 248, height: window.frame.height)
        check("every node is on the page", nodes().allSatisfy { canvas.contains($0.center) }, "\(nodes().filter { !canvas.contains($0.center) }.map { "\($0.name) \($0.frame)" })")
        check("no node covers another", overlaps().isEmpty, "\(overlaps())")
        for name in names.prefix(3) {
            let f = frame(name); await click(f.center); await wait(300); check("a click opens \(name)", isOpen(name), seen(name, f)); await shut()
        }
        for name in names.suffix(3) {
            let f = frame(name); await click(CGPoint(x: f.midX, y: f.minY - 11)); await wait(300); check("a click on its label opens \(name)", isOpen(name)); await shut()
        }
        if let node = nodes().first { _ = node.object.perform(NSSelectorFromString("accessibilityPerformPress")); await wait(500); check("VoiceOver opens a node", isOpen(node.name)); await shut() }
        await click(empty()); await wait(300); check("a click on the background opens nothing", !has("Close")); await settle()

        // drags
        let pulled = names[0], from = frame(pulled).center, to = CGPoint(x: from.x + (from.x > 850 ? -160 : 160), y: from.y + (from.y > 400 ? -90 : 90))
        mouse(.leftMouseDown, from); await wait(60)
        for i in 1...12 { mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * CGFloat(i) / 12, y: from.y + (to.y - from.y) * CGFloat(i) / 12)); await wait(30) }
        await wait(700); if reduce { check("a held node stays at the pointer", hypot(frame(pulled).midX - to.x, frame(pulled).midY - to.y) < 6, "\(frame(pulled).center) for \(to)") }
        mouse(.leftMouseUp, to); await wait(400); check("a drag opens nothing", !has("Close")); await shut(); await settle()
        check("a drag moves the node", hypot(frame(pulled).midX - from.x, frame(pulled).midY - from.y) > 20, "\(from) \(frame(pulled).center)")
        check("and leaves no node covering another", overlaps().isEmpty, "\(overlaps())")
        await click(frame(pulled).center); await wait(300); check("the moved node still opens", isOpen(pulled)); await shut(); await settle()
        func pan(_ dx: CGFloat, _ dy: CGFloat) async -> [CGSize] {
            let before = Dictionary(uniqueKeysWithValues: nodes().map { ($0.name, $0.frame) }), start = empty()
            await drag(start, CGPoint(x: start.x + dx, y: start.y + dy)); await settle()
            return nodes().compactMap { n in before[n.name].map { CGSize(width: n.frame.midX - $0.midX, height: n.frame.midY - $0.midY) } }
        }
        let whole = await pan(60, 40)
        check("the background moves the graph at any zoom", whole.allSatisfy { abs($0.width - 60) < 2 && abs($0.height - 40) < 2 }, "\(whole.prefix(3))")
        _ = await pan(-60, -40)

        // zoom around a node, which stays under the pointer
        let anchor = names[1], at = frame(anchor).center, size = frame(anchor).width
        for _ in 0..<6 { await scroll(at, 60) }; await settle()
        check("scrolling zooms in", frame(anchor).width > size * 1.2, "\(size) \(frame(anchor).width)")
        check("around the pointer", hypot(frame(anchor).midX - at.x, frame(anchor).midY - at.y) < 4, "\(at) \(frame(anchor).center)")
        await click(at); await wait(300); check("a zoomed node opens", isOpen(anchor)); await shut()
        let zoomed = frame(anchor); await click(CGPoint(x: zoomed.midX, y: zoomed.minY - 14)); await wait(300); check("and so does its label", isOpen(anchor)); await shut()
        let dx: CGFloat = at.x > canvas.midX ? 60 : -60, dy: CGFloat = at.y > canvas.midY ? 40 : -40, shifts = await pan(dx, dy)
        check("dragging the background moves every node with it", shifts.allSatisfy { abs($0.width - dx) < 2 && abs($0.height - dy) < 2 }, "\(dx) \(dy) \(shifts.prefix(3))")
        for _ in 0..<12 { await scroll(at, -60) }; await settle(); check("and back out", frame(anchor).width < zoomed.width, "\(frame(anchor).width)")

        // categories
        await tap("Protein"); await wait(400); check("a category stays picked", node("Protein", "Button")?.isSelected == true)
        await tap("Produce"); await wait(400); check("one at a time", node("Protein", "Button")?.isSelected == false && node("Produce", "Button")?.isSelected == true)
        if let tofu = names.first(where: { $0.localizedCaseInsensitiveContains("tofu") }) { await click(frame(tofu).center); await wait(300); check("a dimmed node still opens", isOpen(tofu)); await shut() }
        await tap("Produce"); await wait(400); check("a second click lets it go", node("Produce", "Button")?.isSelected == false)

        // the sidebar and new recipes
        await tap("Hide Sidebar"); await wait(900); await settle()
        await click(frame(names[2]).center); await wait(300); check("nodes open with the sidebar hidden", isOpen(names[2]), "\(frame(names[2]))"); await shut()
        await tap("Show Sidebar"); await wait(900)
        add(UUID(), .bowls, GeneratedRecipe(title: "Halloumi Bowl", summary: "", ingredients: ["8 oz halloumi", "1 cup rice"], steps: ["Fry the halloumi."], tips: []), [])
        await until("a new recipe's ingredient joins the graph") { nodes().contains { $0.name == "Cheese" } }; await settle()
        check("with no node covering another", overlaps().isEmpty, "\(overlaps())")

        // shaking a food splits it into its kinds, and shaking one of them puts it back
        func shake(_ name: String) async {
            let from = frame(name).center, side: CGFloat = from.x > canvas.midX ? -1 : 1
            mouse(.leftMouseDown, from); await wait(40)
            for turn in 0..<7 { for i in 1...4 {
                let t = CGFloat(i) / 4
                mouse(.leftMouseDragged, CGPoint(x: from.x + side * 60 * (turn.isMultiple(of: 2) ? t : 1 - t), y: from.y)); await wait(12)
            } }
            await wait(200); mouse(.leftMouseUp, CGPoint(x: from.x + side * 60, y: from.y)); await wait(300); check("shaking \(name) opens nothing", !has("Close")); await settle()
        }
        add(UUID(), .bowls, GeneratedRecipe(title: "Garlic Powder Fries", summary: "", ingredients: ["1 tsp garlic powder", "2 potatoes"], steps: ["Bake the potatoes."], tips: []), [])
        await until("a potato joins the graph") { nodes().contains { $0.name.localizedCaseInsensitiveContains("potato") } }; await settle()
        let joined = nodes().map(\.name)
        check("garlic powder is under Garlic", joined.contains("Garlic") && !joined.contains("garlic powder"), "\(joined)")
        await shake("Garlic"); check("a shake splits Garlic", Set(nodes().map(\.name)) == Set(joined + ["garlic powder"]), "\(nodes().map(\.name))")
        check("its kinds cover no node", overlaps().isEmpty, "\(overlaps())")
        await shake("garlic powder"); check("shaking a kind puts them back", Set(nodes().map(\.name)) == Set(joined), "\(nodes().map(\.name))")

        // from an ingredient to its node
        session.open(main); await wait(300); await tap("Editor", "Button"); await wait(600)
        if let tag = all().first(where: { $0.name == "Rice" && $0.frame.height < 28 }) {
            await click(tag.center); await wait(400); await tap("Show in graph"); await wait(900); await settle()
            if let rice = nodes().first(where: { $0.name.localizedCaseInsensitiveContains("rice") }) {
                let middle = CGPoint(x: canvas.midX, y: (window.frame.height - 52) / 2)
                // the graph stops at its edges, so a node near one stays off the middle
                check("Show in graph brings the node to the middle", abs(rice.frame.midX - middle.x) < 95 && abs(rice.frame.midY - middle.y) < 165, "\(rice.frame.center) for \(middle)")
                await click(rice.center); await wait(300); check("where a click opens it", isOpen(rice.name), seen(rice.name, rice.frame))
            } else { check("find the rice node", false, "\(nodes().map(\.name))") }
        } else { check("find the Rice tag", false) }
    }

    // chips skip redraws, so each click has to land on the recipe that is open, and show what it holds
    static func chips() async {
        let first = UUID(), second = UUID()
        fill()
        add(second, .bowls, GeneratedRecipe(title: "Second Bowl", summary: "", ingredients: ["1 cup rice"], steps: ["Boil the rice."], tips: []), [])
        add(first, .bowls, GeneratedRecipe(title: "First Bowl", summary: "", ingredients: ["1 cup rice"], steps: ["Boil the rice."], tips: []), [])
        await open(reduce: true)
        func go(_ id: UUID) async { session.open(id); await wait(900) }
        func press(_ name: String) async { if let node = chip(name) { await click(node.center) } else { check("find the \(name) chip", false) } }
        func picks(_ id: UUID) -> [String] { RecipeSelections(stored: store.recipe(for: id)!.selections).activeIngredients(for: IngredientCategory.allCases).map(\.rawValue).sorted() }
        func shown() -> [String] { all().filter { $0.role == "Button" && $0.frame.height >= 28 && $0.frame.minX > 250 && $0.isSelected && $0.name != "Editor" && !$0.name.hasSuffix("units") && $0.name != "Macro Calculations" }.map(\.name).sorted() }
        func overlaps() -> [String] {
            let chips = all().filter { $0.role == "Button" && ($0.hint.contains("choose a type") || $0.name == "Custom" || $0.isSelected && $0.frame.height == 40) && $0.frame.height >= 28 }
            return chips.indices.flatMap { i in chips.indices.filter { $0 > i && chips[i].frame.insetBy(dx: 1, dy: 1).intersects(chips[$0].frame.insetBy(dx: 1, dy: 1)) }.map { "\(chips[i].name) on \(chips[$0].name)" } }
        }
        await go(first); await press("Chicken"); await wait(400)
        check("a pick lands on the open recipe", isPicked("Chicken") && shown() == ["Chicken"], "\(shown())")
        await go(second); check("another recipe shows its own picks", shown().isEmpty, "\(shown())")
        await press("Chicken"); await wait(300)
        check("both can pick the same chip", picks(first) == ["Chicken"] && picks(second) == ["Chicken"], "\(picks(first)) \(picks(second))")
        // the same picks on both, so no chip changes when the recipe does
        await go(first); await press("Chicken"); await wait(300)
        check("unpicking leaves the other recipe alone", picks(first).isEmpty && picks(second) == ["Chicken"], "\(picks(first)) \(picks(second))")
        await go(second); check("which still shows its pick", shown() == ["Chicken"], "\(shown())")
        await go(first); await rightClick(chip("Chicken")!.center); await tap("Thigh"); await wait(300)
        await go(second); await rightClick(chip("Chicken")!.center); await tap("Wings"); await wait(300)
        check("a type lands on the open recipe", picks(first) == ["Chicken · Thigh"] && picks(second) == ["Chicken · Wings"], "\(picks(first)) \(picks(second))")
        check("and shows on its chip", chip("Chicken")?.value == "Wings", chip("Chicken")?.value ?? "-")
        await go(first); check("each recipe's chip names its own type", chip("Chicken")?.value == "Thigh", chip("Chicken")?.value ?? "-")
        // an open menu goes when the recipe does, and opens again
        await rightClick(chip("Chicken")!.center); check("the types open", has("Wings")); await go(second)
        check("switching recipes closes the types", !has("Whole")); await rightClick(chip("Chicken")!.center); check("and they open again", has("Whole"))
        await tap("Wings"); await wait(300); check("a second click on a type drops it", chip("Chicken")?.value != "Wings", chip("Chicken")?.value ?? "-")
        // limits
        await go(first); await press("Salmon"); await press("Beef")
        check("a full category leaves the third out", !isPicked("Beef") && isPicked("Salmon"), "\(shown())")
        await rightClick(chip("Beef")!.center); check("its types stay shut", !has("Ribeye") && IngredientCatalogStore.shared.variants(for: "Beef").map { !has($0[0]) } == true)
        await press("Salmon"); await press("Beef"); check("room for one lets it in", isPicked("Beef") && !isPicked("Salmon"), "\(shown())")
        await go(second); await press("Salmon"); await press("Tofu"); check("the limit is each recipe's own", isPicked("Tofu") || picks(second).count == 2, "\(picks(second))")
        // quick clicks
        await go(second)
        let quick = ["Rice", "Noodles", "Spinach", "Kale"]; let was = quick.map(isPicked)
        for name in quick { if let node = chip(name) { mouse(.leftMouseDown, node.center); await wait(15); mouse(.leftMouseUp, node.center); await wait(15) } }
        await wait(500); check("quick clicks on four chips all count", zip(quick, was).allSatisfy { isPicked($0) != $1 }, "\(quick.map(isPicked))")
        for _ in 0..<5 { if let node = chip("Rice") { mouse(.leftMouseDown, node.center); await wait(15); mouse(.leftMouseUp, node.center); await wait(15) } }
        await wait(500); check("five quick clicks on one chip end where they should", isPicked("Rice") == was[0] && chip("Rice")?.isSelected == was[0])
        // custom and kept
        await go(first); await press("Beef")
        await tap("Custom"); await type("Ghost Pepper"); await enter(); await wait(300)
        check("a custom ingredient is picked where it was typed", isPicked("Ghost Pepper"), "\(picks(first))")
        await go(second); check("and only kept elsewhere", chip("Ghost Pepper")?.isSelected == false && !isPicked("Ghost Pepper"))
        await go(first); await press("Ghost Pepper"); await wait(200); check("a kept chip unpicks", !isPicked("Ghost Pepper") && chip("Ghost Pepper")?.isSelected == false)
        await press("Ghost Pepper"); await wait(200); check("and picks again", isPicked("Ghost Pepper"))
        await go(second); await tap("Remove Ghost Pepper for good"); await wait(300); check("its X takes the chip away", chip("Ghost Pepper") == nil)
        // a framework with the same chips
        let bake = store.recipes.first { $0.framework == .bakes }!.id, before = picks(second)
        await go(bake); let had = isPicked("Rice"); await press("Rice"); await wait(300)
        check("another framework's chips act on it alone", isPicked("Rice") != had && picks(second) == before, "\(picks(second))")
        // suggestions wait for the clicks to end
        await go(main); await wait(900); check("suggestions show", all().contains { $0.hint.hasPrefix("Suggested") })
        // sizes, with types on some chips
        await go(first); check("no chip covers another", overlaps().isEmpty, "\(overlaps())")
        for width in [1000, 860] {
            window.setFrame(NSRect(x: 40, y: 40, width: width, height: 760), display: true); await wait(900)
            check("nor at \(width)", overlaps().isEmpty, "\(overlaps())")
        }
    }

    static func write() async {
        fill(); await open()
        await key("n", 45, .command)
        if let card = all().first(where: { $0.role == "Button" && $0.name.contains("Bowls") && $0.frame.height > 60 }) { await click(card.center) }
        await wait(600)
        await enter(.command); check("⌘↩ does nothing with nothing picked", model.generated == 0)
        await click(chip("Chicken")!.center)
        model.isHeld = true
        await enter(.command); await until("⌘↩ generates") { model.generated == 1 && builder.isGenerating }
        await until("the first text shows a stop button") { node("Stop", "Button")?.frame.width == 32 }
        await tap("Stop"); await until("the stop button stops") { !builder.isGenerating }
        await wait(900); check("the picks stay", isPicked("Chicken")); check("the page is blank again", builder.recipeMarkdown.contains("Scripted") == false)
        await enter(.command); await until("generates again", "\(model.generated) \(builder.isGenerating)") { model.generated == 2 }; await wait(300)
        await key(".", 47, .command); await until("⌘. stops") { !builder.isGenerating }; await wait(900)
        await enter(.command); await until("generates a third time", "\(model.generated) \(builder.isGenerating)") { model.generated == 3 }
        let writing = session.activeRecipeID
        // another recipe while this one writes
        await key("2", 19, .command); await wait(400); check("⌘2 opens the second recipe", session.activeRecipeID == store.recipes[1].id && session.generatingRecipeIDs.contains(writing))
        await key("1", 18, .command); await wait(400); check("⌘1 goes back to the one still writing", session.activeRecipeID == writing && builder.isGenerating)
        // queue two edits
        if let field = all().first(where: { ["TextField", "TextArea"].contains($0.role) && $0.frame.minY < 200 && $0.frame.minX > 300 }) { await click(field.center) } else { check("find the prompt field", false) }
        await type("Make it spicy"); await enter(); await wait(200)
        await type("Add a lime"); await enter(); await wait(300)
        check("Return queues edits while it writes", builder.editQueue.items.count == 2, "\(builder.editQueue.items.count)")
        await tap("Remove queued prompt 2"); await wait(400); check("a queued edit can go", builder.editQueue.items.count == 1)
        await tap("Edit queued prompt 1"); await wait(200); check("or come back to the field", builder.editQueue.items.isEmpty && builder.editPromptDraft == "Make it spicy", "\(builder.editQueue.items.count) \(builder.editPromptDraft)")
        await enter(); check("and queue again", builder.editQueue.items.count == 1)
        model.changes = [
            RecipeEditToolCall(name: "replace_step", arguments: RecipeEditToolArguments(index: 1, to: "Simmer the rice with chili for 15 minutes.")),
            RecipeEditToolCall(name: "add_step", arguments: RecipeEditToolArguments(index: 2, text: "Serve hot.")),
        ]
        model.isHeld = false
        await until("the recipe lands, then the queued edit runs") { builder.hasPendingRecipeEdit && model.edited == ["Make it spicy"] && !builder.isGenerating }
        await wait(500)
        check("accept and reject show", has("Accept All Changes") && has("Reject All Changes"))
        if let p = await point("document.querySelector('[data-review=accept]')") { await click(p); await wait(300) } else { check("find a change's accept button", false) }
        check("a click on the page accepts one change", builder.recipeMarkdown.contains("chili") != builder.recipeMarkdown.contains("Serve hot"))
        window.makeFirstResponder(nil)
        await key("\u{8}", 51, .command); await wait(300); check("⌘⌫ rejects the rest", !builder.hasPendingRecipeEdit, "\(node("Reject All Changes")?.isEnabled as Any)"); check("and deletes no recipe", store.recipe(for: writing) != nil)
        if let field = all().first(where: { ["TextField", "TextArea"].contains($0.role) && $0.frame.minY < 200 && $0.frame.minX > 300 }) { await click(field.center) }
        model.changes = [RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: "Chili Supper"))]
        await type("Rename it"); await tap("Apply Edit"); await until("the button sends an edit") { builder.hasPendingRecipeEdit }
        await wait(200); await enter(.command); await wait(300); check("⌘↩ accepts everything", !builder.hasPendingRecipeEdit && builder.recipeMarkdown.contains("Chili Supper"))
        await wait(300); check("the sidebar follows", store.recipe(for: writing)?.title == "Chili Supper", store.recipe(for: writing)?.title ?? "-")
        model.changes = []; await type("Do nothing"); await enter()
        await until("an edit with no changes says so") { builder.showsNoChangesNotice }
    }

    static func pageFlows() async {
        fill(); await open()
        if session.activeRecipeID != main { session.open(main); await wait(800) }
        // typing and the formatting bar
        if let p = await point("[...document.querySelectorAll('p,li')].find(e => e.textContent.includes('Bright chicken'))") {
            await click(p); await wait(200)
            _ = await js("(() => { const e = [...document.querySelectorAll('p')].find(e => e.textContent.includes('Bright chicken')); const r = document.createRange(); r.selectNodeContents(e); const s = getSelection(); s.removeAllRanges(); s.addRange(r); })()"); await wait(300)
            check("selected text turns the formatting bar on", node("Bold")?.isEnabled == true)
            await tap("Bold"); await wait(900); check("Bold marks the text", builder.recipeMarkdown.contains("**Bright"), String(builder.recipeMarkdown.prefix(120))); check("the button shows as on", node("Bold")?.isSelected == true)
            await tap("Bold"); await wait(900); check("and off again", !builder.recipeMarkdown.contains("**Bright"))
        } else { check("find the summary", false) }
        // servings and units
        let was = builder.recipeServings
        await tap("Servings"); await wait(300)
        await key("\u{F701}", 125); await enter(); await wait(700)
        check("the servings menu scales by keyboard", builder.recipeServings != was, "\(String(describing: builder.recipeServings))")
        if let units = node("Metric units") { await click(units.center); await wait(700); check("metric units convert the page", builder.recipeMarkdown.contains(" g ") || builder.recipeMarkdown.contains(" ml "), String(builder.recipeMarkdown.prefix(400))) } else { check("find Metric units", false) }
        await tap("US customary units"); await wait(600); check("and US converts back", builder.recipeMarkdown.contains("cup"))
        // chips on the page
        if let p = await point("document.querySelector('.rich-chip--time')") {
            await click(p); await wait(700)
            if check("a time chip opens its dialog", has("Start")) {
                await tap("Start"); await wait(500); await tap("Close"); await wait(700)
                check("closing leaves the timer hanging", all().contains { $0.name.hasPrefix("Timer") })
                await tap("Pause"); check("the ring pauses it", has("Resume")); await tap("Resume"); check("and resumes it", has("Pause"))
                if let tag = all().first(where: { $0.name.hasPrefix("Timer") }) { await click(tag.center); await wait(600); check("a click opens the dialog again", has("Reset")); await escape(); await wait(500) }
                check("escape closes the chip dialog", !has("Reset"))
                await tap("Dismiss"); await wait(400); check("the X takes the timer away", !all().contains { $0.name.hasPrefix("Timer") })
            }
        } else { check("find a time chip", false) }
        if let p = await point("document.querySelector('.ingredient-bullet-icon')") { await click(p); await wait(500); check("an ingredient's icon opens its dialog", has("Show in graph")); await tap("Close"); await wait(300); check("the X closes it", !has("Show in graph")) } else { check("find an ingredient icon", false) }
        // framework label
        // MyFitnessPal
        await tap("Send to MyFitnessPal"); await wait(400);         check("MyFitnessPal opens", has("Copy and Open MyFitnessPal"))
        await tap("Copy recipe name"); check("the name copies", NSPasteboard.flows.string(forType: .string) == "Lemon Herb Chicken Rice Bowl"); check("and says so", has("Copied recipe name"))
        await enter(); await wait(300)
        check("Return copies the lines and opens the site", NSPasteboard.flows.string(forType: .string)?.contains("rice") == true && urls.count == 1)
        if has("Copy and Open MyFitnessPal") { await escape(); await wait(300) }; check("escape closes it", !has("Copy and Open MyFitnessPal"))
        // translation
        session.open(store.recipes.first { $0.framework == .sautes }!.id); await wait(900)
        model.changes = [RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: "Teriyaki Chicken"))]
        if let b = all().first(where: { $0.name == "Translate to English" && $0.role == "Button" }) { await click(b.center); await until("the button translates the page") { builder.recipeMarkdown.contains("Teriyaki Chicken") && !builder.isGenerating } } else { check("find Translate to English", false) }
        // import and the original
        let file = URL(fileURLWithPath: out + "/soup.md")
        try? "# Tomato Soup\n\n## Ingredients\n\n- 2 cans tomatoes\n- 1 onion\n\n## Steps\n\n1. Simmer for 20 minutes.\n".write(to: file, atomically: true, encoding: .utf8)
        model.reply = "F: soups\nT: Tomato Soup\nI:\n1. 2 cans tomatoes\n2. 1 onion\nP:\n1. Simmer for 20 minutes.\nM: none"
        session.importFiles([file]); await until("a Markdown file imports") { builder.recipeMarkdown.contains("Tomato Soup") && builder.recipeImport == nil }
        await wait(700); await tap("Show original"); await wait(400); check("show original shows the file", has("Hide original") && (has("Original file") || all().contains { $0.value.contains("2 cans tomatoes") }))
        await tap("Hide original"); await wait(300); check("and hides it", has("Show original"))
        let bad = URL(fileURLWithPath: out + "/bad.md"); try? "".write(to: bad, atomically: true, encoding: .utf8)
        session.importFiles([bad]); await until("an empty file says why it failed") { !session.importFailures.isEmpty }; await wait(300)
    }

    static func windowFlows() async {
        fill(); await open(reduce: env["FLOW_SET"] == "reduce")
        if let splitter = all().first(where: { $0.role == "Splitter" }) { check("the sidebar opens wide enough to read", splitter.frame.minX >= FrameworkBuildScreenLayout.sidebarMinWidth, "\(splitter.frame.minX)") }
        // sidebar
        await key("f", 3, .command); await type("tofu"); await wait(300)
        func rows() -> Int { all().filter { n in store.recipes.contains { n.name == "\($0.title), \($0.framework.title)" } }.count }
        check("⌘F searches", rows() == 1, "\(rows())"); await tap("Clear search"); await wait(200); check("the X clears it", rows() == 4, "\(rows())")
        await type("zzz"); await wait(200); check("no match says so", all().contains { $0.name == "No matching recipes" || $0.value == "No matching recipes" }); await escape(); check("escape clears it", rows() == 4)
        await tap("Hide Sidebar"); await wait(700); check("the sidebar hides", has("Show Sidebar") && !has("Hide Sidebar"))
        await key("2", 19, .command); check("⌘2 works with it hidden", session.activeRecipeID == store.recipes[1].id)
        await tap("Show Sidebar"); await wait(700); check("and comes back", has("Hide Sidebar"))
        // the switch
        await tap("Graph", "Button"); await wait(900); check("the switch opens the graph", !has("Apply Edit") && !has("Generate"))
        await tap("Editor", "Button"); await wait(700); check("and the editor", has("Apply Edit") || has("Generate"))
        if let g = node("Graph", "Button"), let e = node("Editor", "Button") { await drag(e.center, g.center); await wait(500); check("the switch drags", !has("Apply Edit")); await drag(g.center, e.center); await wait(500) }
        await tap("Buy Me a Coffee"); check("the coffee button opens its page", urls.contains { $0.host() == "buymeacoffee.com" })
        // narrow, where only a window with no animations settles without a screen
        for width in env["FLOW_SET"] == "reduce" ? [1100, 900, 760] : [] {
            window.setFrame(NSRect(x: 40, y: 40, width: width, height: 640), display: true); await wait(1500)
            let w = window.frame.width
            func cut() -> [Node] { all().filter { $0.role == "Button" && $0.frame.width > 0 && ($0.frame.maxX > w + 1 || $0.frame.minX < -1) } }
            let outside = cut()
            check("no button is cut off at \(width)", outside.isEmpty, "\(outside.map(\.name))")
        }
        // settings
        let s = FlowWindow(contentRect: NSRect(x: -3000, y: 60, width: 780, height: 620), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        s.isReleasedWhenClosed = false; s.contentView = NSHostingView(rootView: ThemeSettingsView().frame(width: 780, height: 620)); s.orderFrontRegardless(); FlowApp.window = s; s.makeKey(); await wait(900)
        let themes = ThemeStore.shared, kept = themes.selection.keptID
        await key("\u{F701}", 125); check("the down arrow tries a theme", themes.selection.previewedID != nil && themes.selection.keptID == kept)
        await escape(); check("escape goes back", themes.selection.previewedID == nil && themes.selection.keptID == kept)
        await key("\u{F701}", 125); await enter(); check("Return keeps it", themes.selection.keptID != kept)
        if let row = node(ThemeCatalog.all.first { $0.id == kept }!.name, "Button", in: s) { await click(row.center, in: s); check("a click keeps the first theme again", themes.selection.keptID == kept) } else { check("find a theme row", false) }
    }
}
