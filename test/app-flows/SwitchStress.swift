import AppKit
import WebKit

// flips through long recipes as fast as a held arrow key repeats, and times what the main thread does meanwhile
extension Flows {
    // MARK: library

    private static let dishes: [(language: RecipeGenerationLanguage, title: String, summary: String, ingredients: [String], steps: [String], tip: String)] = [
        (.english, "Slow Roasted Chicken with Herbs", "A long Sunday roast with plenty of sides and a pan sauce.",
         ["2 lb chicken thighs, trimmed", "1 1/2 cups long-grain rice", "3 tbsp olive oil", "4 cloves garlic, minced", "2 cups baby spinach", "1/2 tsp smoked paprika", "8 oz halloumi, sliced", "1 lemon, zested and juiced"],
         ["Heat the oven to 425°F and roast the chicken for 35 to 40 minutes, until it reads 165°F.", "Simmer 1 1/2 cups rice in 3 cups water for 18 minutes, then rest it for 10 minutes.", "Whisk 2 tbsp olive oil with the lemon juice and 1/2 tsp salt until it thickens."],
         "Chill the leftovers within 2 hours and eat them in 3 days."),
        (.spanish, "Guiso de pollo con arroz", "Un guiso largo para toda la familia.",
         ["900 g de muslos de pollo", "300 g de arroz", "3 cucharadas de aceite de oliva", "4 dientes de ajo picados", "200 g de espinacas", "1 limón"],
         ["Calienta el horno a 220 °C y asa el pollo durante 40 minutos.", "Cuece 300 g de arroz a fuego lento durante 18 minutos y déjalo reposar 10 minutos.", "Mezcla 2 cucharadas de aceite con el zumo de limón."],
         "Guarda las sobras en la nevera hasta 3 días."),
        (.french, "Poulet rôti aux herbes", "Un rôti du dimanche avec ses légumes.",
         ["900 g de cuisses de poulet", "300 g de riz", "3 c. à soupe d'huile d'olive", "4 gousses d'ail hachées", "200 g d'épinards", "1 citron"],
         ["Préchauffez le four à 220 °C et faites rôtir le poulet pendant 40 minutes.", "Faites cuire 300 g de riz à feu doux pendant 18 minutes.", "Mélangez 2 c. à soupe d'huile avec le jus de citron."],
         "Conservez les restes 3 jours au réfrigérateur."),
        (.german, "Brathähnchen mit Kräutern", "Ein langer Sonntagsbraten mit Beilagen.",
         ["900 g Hähnchenschenkel", "300 g Reis", "3 EL Olivenöl", "4 Zehen Knoblauch, gehackt", "200 g Spinat", "1 Zitrone"],
         ["Den Ofen auf 220 °C vorheizen und das Hähnchen 40 Minuten braten.", "300 g Reis 18 Minuten bei schwacher Hitze garen und 10 Minuten ruhen lassen.", "2 EL Öl mit dem Zitronensaft verrühren."],
         "Reste halten sich im Kühlschrank 3 Tage."),
        (.japanese, "鶏もも肉のハーブ焼き", "週末にゆっくり作る焼き鳥料理。",
         ["鶏もも肉 900 g", "米 300 g", "オリーブオイル 大さじ3", "にんにく 4片", "ほうれん草 200 g", "レモン 1個"],
         ["オーブンを220℃に予熱し、鶏肉を40分焼く。", "米300 gを弱火で18分炊き、10分蒸らす。", "オリーブオイル大さじ2とレモン汁を混ぜる。"],
         "残りは冷蔵庫で3日保存できます。"),
        (.simplifiedChinese, "香草烤鸡腿饭", "适合周末慢慢做的一道菜。",
         ["鸡腿肉 900克", "大米 300克", "橄榄油 3汤匙", "大蒜 4瓣", "菠菜 200克", "柠檬 1个"],
         ["烤箱预热至220℃，将鸡肉烤40分钟。", "大米300克小火煮18分钟，再焖10分钟。", "将2汤匙橄榄油与柠檬汁搅拌均匀。"],
         "剩菜可在冰箱保存3天。"),
    ]

    //* the lines over and over with another number in each, so no line is the same as one the app has seen
    private static func lines(_ lines: [String], _ count: Int, _ index: Int) -> [String] {
        (0..<count).map { at in
            let line = lines[at % lines.count]
            guard let number = line.firstMatch(of: /\d+/), let value = Int(number.output) else { return line }
            return line.replacingCharacters(in: number.range, with: "\(value + at / lines.count + index / dishes.count)")
        }
    }

    private static func longRecipe(_ index: Int) -> GeneratedRecipe {
        let dish = dishes[index % dishes.count]
        return GeneratedRecipe(
            title: "\(dish.title) \(index + 1)", summary: dish.summary,
            macros: RecipeMacros(servings: 4 + index % 5, calories: 480 + index, proteinGrams: 38, carbsGrams: 52, fatGrams: 21, others: ["Fiber: 6 g", "Sodium: 640 mg"]),
            ingredients: lines(dish.ingredients, 36, index),
            steps: lines(dish.steps, 24, index),
            tips: lines([dish.tip], 6, index),
            extras: ["Swaps: Out | In | Note; Rice | Barley | Add 10 minutes; Spinach | Kale | Strip the stems; Lemon | Lime | Use two", "Storage: \(dish.tip)", "Make ahead: \(dish.steps[1])"],
            language: dish.language
        )
    }

    private static func fillWithLongRecipes(_ count: Int) {
        let picks: [(String, IngredientCategory)] = [("Chicken", .protein), ("Rice", .carbs), ("Olive Oil", .fats), ("Garlic", .aromatics), ("Lemon", .acids)]
        let photo = URL(fileURLWithPath: out + "/photo.png")
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 4000, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        try! bitmap.representation(using: .png, properties: [:])!.write(to: photo)
        for index in 0..<count {
            let id = UUID(), framework = RecipeFramework.allCases[index % RecipeFramework.allCases.count]
            // every fourth one was read from a photo
            if index % 4 == 0 { _ = store.addImport(of: [photo], kind: .photo, for: id, framework: framework) }
            add(id, framework, longRecipe(index), Array(picks.prefix(1 + index % picks.count)))
        }
    }

    // MARK: timing

    private final class Meter: NSObject {
        var busy: [Double] = [], gaps: [Double] = []
        private var woke = CFAbsoluteTimeGetCurrent(), lastFrame: CFTimeInterval?
        private var observer: CFRunLoopObserver?, link: CADisplayLink?

        func start(in view: NSView) {
            woke = CFAbsoluteTimeGetCurrent()
            let activities = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.beforeTimers.rawValue
            // last in line, so the commit SwiftUI and Core Animation do before the loop sleeps is counted
            observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, CFIndex.max) { [unowned self] _, activity in
                let now = CFAbsoluteTimeGetCurrent()
                // a loop with work left goes round without sleeping, and each round counts on its own
                if activity != .afterWaiting { busy.append((now - woke) * 1000) }
                woke = now
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            link = view.displayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        }
        @objc private func tick(_ link: CADisplayLink) {
            let now = CACurrentMediaTime()
            if let lastFrame { gaps.append((now - lastFrame) * 1000) }
            lastFrame = now
        }
        func stop() {
            CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
            link?.invalidate()
        }
    }

    private static let frame = 1000.0 / 60

    //* runs `step` every `interval` ms, and prints how long the main thread was held at a time
    private static func measure(_ name: String, count: Int, every interval: Double, showsPage: Bool = true, tail: Int = 400, _ step: @escaping (Int) -> Void) async {
        let meter = Meter(), start = CFAbsoluteTimeGetCurrent()
        var done = 0, own: [Double] = []
        meter.start(in: window.contentView!)
        await withCheckedContinuation { finished in
            let timer = Timer(timeInterval: interval / 1000, repeats: true) { timer in
                guard done < count else { timer.invalidate(); finished.resume(); return }
                let began = CFAbsoluteTimeGetCurrent()
                step(done); done += 1
                own.append((CFAbsoluteTimeGetCurrent() - began) * 1000)
            }
            RunLoop.main.add(timer, forMode: .common)
        }
        let took = (CFAbsoluteTimeGetCurrent() - start) * 1000
        // the page of the last recipe, from the last switch until the paper shows it
        var settled = 0.0
        while showsPage, await shownTitle() != builder.currentRecipe?.title, settled < 5000 { await wait(5); settled = (CFAbsoluteTimeGetCurrent() - start) * 1000 - took }
        await wait(tail)
        meter.stop()
        func at(_ share: Double, _ values: [Double]) -> Double { values.isEmpty ? 0 : values.sorted()[min(values.count - 1, Int(Double(values.count) * share))] }
        let turns = meter.busy.filter { $0 > 1 }, long = turns.filter { $0 > frame }
        print(String(format: "STAT %@: %d switches in %.0f ms | main thread p50 %.1f p95 %.1f p99 %.1f max %.1f ms, %d of %d turns over 16.7 ms, %.0f ms late in all | frames %d, longest gap %.1f ms, %d gaps over 20 ms | event p50 %.1f max %.1f ms | last page after %.0f ms",
                     name, count, took, at(0.5, turns), at(0.95, turns), at(0.99, turns), turns.max() ?? 0, long.count, turns.count, long.reduce(0) { $0 + $1 - frame },
                     meter.gaps.count + 1, meter.gaps.max() ?? 0, meter.gaps.filter { $0 > 20 }.count, at(0.5, own), own.max() ?? 0, settled))
        check("\(name) holds 60 fps", long.isEmpty, "\(long.count) turns over 16.7 ms, the longest \(Int(long.max() ?? 0)) ms")
        if showsPage { check("\(name) ends on the open recipe", await shownTitle() == builder.currentRecipe?.title) }
    }

    // MARK: paper

    //* the web view a click on the paper lands on, which is the sheet in front
    private static func frontPage() -> WKWebView? {
        let content = window.contentView!
        let papers = webs(in: content).filter { $0.bounds.width > 200 }
        for paper in papers {
            var view = content.hitTest(content.superview!.convert(paper.convert(CGPoint(x: paper.bounds.midX, y: paper.bounds.midY), to: nil), from: nil))
            while let current = view { if let web = current as? WKWebView { return web }; view = current.superview }
        }
        return nil
    }
    private static func shownTitle() async -> String? {
        try? await frontPage()?.evaluateJavaScript("document.querySelector('h1')?.textContent ?? ''") as? String
    }

    private static func press(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], _ characters: String) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            send(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
        }
    }

    // MARK: set

    static func switching() async {
        let count = Int(env["FLOW_RECIPES"] ?? "") ?? 48
        fillWithLongRecipes(count)
        store = RecipeLibraryStore(libraryURL: store.libraryFolderURL)
        await open()
        await wait(2500)
        window.makeFirstResponder(nil)
        let ids = store.recipes.map(\.id)
        check("the library is there", ids.count == count, "\(ids.count)")

        // a held arrow key repeats every 30 ms at the Mac's fastest setting
        await measure("first pass down", count: count - 1, every: 30) { _ in press(125, [], "\u{F701}") }
        check("the arrow goes through every recipe", session.activeRecipeID == ids.last)
        await measure("back up", count: count - 1, every: 30) { _ in press(126, [], "\u{F700}") }
        check("and back to the first", session.activeRecipeID == ids.first)
        let keys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        await measure("command numbers", count: 90, every: 60) { step in let n = (step * 4 + 1) % 9; press(keys[n], .command, "\(n + 1)") }
        await measure("jumps", count: 90, every: 60) { step in session.open(ids[(step * 17 + 5) % ids.count]) }
        await measure("every frame", count: 120, every: frame) { step in press(step < 60 ? 125 : 126, [], step < 60 ? "\u{F701}" : "\u{F700}") }

        // a wrong page would show as a title of another recipe on the sheet in front
        var wrong: [String] = [], slowest = 0.0
        for step in 0..<24 {
            let id = ids[(step * 7 + 3) % ids.count], began = CFAbsoluteTimeGetCurrent()
            session.open(id)
            await wait(step % 3 * 12)
            for _ in 0..<400 where await shownTitle() != store.recipe(for: id)?.title { await wait(3) }
            slowest = max(slowest, (CFAbsoluteTimeGetCurrent() - began) * 1000)
            await wait(60)
            let title = await shownTitle()
            if title != store.recipe(for: id)?.title || builder.currentRecipe?.title != title { wrong.append(title ?? "-") }
        }
        print(String(format: "STAT one switch: the page was there after %.0f ms at the latest", slowest))
        check("each switch shows its own recipe", wrong.isEmpty, "\(wrong)")

        // typed text goes to its own recipe, however soon the next one opens
        var lost: [String] = []
        for step in 0..<10 {
            let id = ids[(step * 5 + 2) % ids.count], mark = "typed-\(step)-mark"
            session.open(id); await wait(500)
            // without a screen the page can take longer than that
            for _ in 0..<400 where await shownTitle() != store.recipe(for: id)?.title { await wait(5) }
            guard let web = frontPage() else { lost.append("\(mark) had no page"); continue }
            web.evaluateJavaScript("""
                (() => { const p = [...document.querySelectorAll('li')].find(e => e.isContentEditable); const r = document.createRange(); r.selectNodeContents(p); r.collapse(false);
                  document.body.focus(); const s = getSelection(); s.removeAllRanges(); s.addRange(r); return document.execCommand('insertText', false, ' \(mark)'); })()
                """, completionHandler: nil)
            await wait(step % 4 * 20)
            for next in 1...6 { session.open(ids[(step * 5 + 2 + next) % ids.count]); await wait(next % 2 * 16) }
            await wait(700)
            let holders = store.recipes.filter { recipe in store.fileURL(for: recipe).flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.contains(mark) == true }.map(\.id)
            if holders != [id] { lost.append("\(mark) in \(holders.count)") }
        }
        check("the last typed edit is saved in its own recipe", lost.isEmpty, "\(lost)")
        check("no recipe was added or lost", Set(store.recipes.map(\.id)) == Set(ids), "\(store.recipes.count)")
    }

    // MARK: everything else

    private static func scrollViews(in view: NSView) -> [NSScrollView] {
        (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
    }

    //* the other things done all day, on the same long recipes
    static func everyday() async {
        fillWithLongRecipes(Int(env["FLOW_RECIPES"] ?? "") ?? 48)
        store = RecipeLibraryStore(libraryURL: store.libraryFolderURL)
        await open()
        await wait(2500)
        session.open(store.recipes[2].id); await wait(1500)

        await measure("typing on the paper", count: 40, every: 60, tail: 1500) { _ in
            frontPage()?.evaluateJavaScript("""
                (() => { const s = getSelection();
                  if (!s.rangeCount || !s.anchorNode?.parentElement?.closest('li')) { const p = [...document.querySelectorAll('li')].find(e => e.isContentEditable); const r = document.createRange(); r.selectNodeContents(p); r.collapse(false); document.body.focus(); s.removeAllRanges(); s.addRange(r); }
                  document.execCommand('insertText', false, 'a'); })()
                """, completionHandler: nil)
        }
        let typed = String(repeating: "a", count: 40)
        check("the typed text is saved", store.recipe(for: session.activeRecipeID).flatMap(store.fileURL).flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.contains(typed) == true)

        await key("f", 3, .command)
        let search = Array("chicken lemon")
        var longest = ""
        await measure("typing in the search", count: search.count * 2, every: 80) { step in
            guard let field = window.firstResponder as? NSTextView else { return }
            if step < search.count { field.insertText(String(search[step]), replacementRange: NSRange(location: NSNotFound, length: 0)) } else { field.deleteBackward(nil) }
            if field.string.count > longest.count { longest = field.string }
        }
        check("the search was typed in", longest == String(search), longest)
        window.makeFirstResponder(nil)

        let picks = IngredientCatalogStore.shared.optionGroups(for: .aromatics).flatMap(\.options).prefix(2)
        await measure("picking ingredients", count: 24, every: 120) { step in builder.toggle(picks[step % 2], in: .aromatics) }
        // the chip panel is the tallest list to the right of the sidebar
        let panel = scrollViews(in: window.contentView!)
            .filter { $0.convert($0.bounds, to: nil).minX > 200 && $0.bounds.height > 200 }
            .max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
        let start = panel?.documentVisibleRect.minY ?? 0
        var moved: CGFloat = 0
        await measure("scrolling the ingredients", count: 90, every: frame) { step in
            let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: step < 45 ? -30 : 30, wheel2: 0, wheel3: 0)!
            panel?.scrollWheel(with: NSEvent(cgEvent: cg)!)
            moved = max(moved, abs((panel?.documentVisibleRect.minY ?? 0) - start))
        }
        check("the ingredients scrolled", moved > 100, "\(moved)")
        let size = window.frame.size
        await measure("resizing the window", count: 60, every: frame) { step in
            let shift = CGFloat(step < 30 ? step : 60 - step) * 6
            window.setFrame(NSRect(origin: window.frame.origin, size: CGSize(width: size.width - shift, height: size.height)), display: true)
        }

        if let graph = node("Graph", "Button")?.center, let editor = node("Editor", "Button")?.center {
            await measure("opening and closing the graph", count: 6, every: 900) { step in
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { mouse(type, step % 2 == 0 ? graph : editor) }
            }
        } else { check("find the graph button", false) }

        // a long recipe written a line at a time
        let whole = longRecipe(6)
        model.drafts = (1...60).map { count in
            var draft = whole; draft.ingredients = Array(whole.ingredients.prefix(count)); draft.steps = Array(whole.steps.prefix(max(0, count - 36))); draft.tips = []; draft.extras = []
            draft.syncEntriesFromIngredients(); return draft
        }
        session.startRecipe(with: .bowls); await wait(800)
        builder.toggle("Chicken", in: .protein); await wait(300)
        window.makeFirstResponder(nil)
        await measure("a recipe being written", count: 80, every: 50) { step in if step == 0 { builder.submitRecipePrompt("") } }
        check("the recipe was written", builder.currentRecipe?.steps.count == 24, "\(builder.currentRecipe?.steps.count ?? -1)")
    }
}
