//
//  MarkdownRecipePreview.swift
//  claudia-cooks
//

import SwiftUI
import WebKit
#if os(iOS)
import UIKit

typealias PaperViewRepresentable = UIViewRepresentable
#else
import AppKit

typealias PaperViewRepresentable = NSViewRepresentable
#endif

enum RecipeTextFormat: String, CaseIterable {
    case bold
    case italic
    case strikethrough
    case heading
    case bulletList
    case numberedList
}

//* what the formatting buttons show for the caret or selection on the paper
struct RecipeFormatState: Equatable {
    var active: Set<RecipeTextFormat> = []
    var canFormat = false
    //* false in a heading, which stays plain so the app can still find its section
    var canStyle = false

    init() {}

    init?(message: Any?) {
        guard let values = message as? [String: Any] else { return nil }
        active = Set((values["active"] as? [String] ?? []).compactMap(RecipeTextFormat.init))
        canFormat = values["canFormat"] as? Bool ?? false
        canStyle = values["canStyle"] as? Bool ?? false
    }

    func allows(_ format: RecipeTextFormat) -> Bool {
        switch format {
        case .bold, .italic, .strikethrough: canStyle
        case .heading, .bulletList, .numberedList: canFormat
        }
    }
}

//* connects the formatting buttons to the web view of the active sheet
@Observable
final class RecipeTextFormatter {
    private(set) var state = RecipeFormatState()
    @ObservationIgnored private weak var webView: RecipePreviewWebView?

    func attach(to webView: RecipePreviewWebView) {
        guard self.webView !== webView else { return }
        self.webView = webView
        // this runs during a view update, which can't change what the buttons read
        DispatchQueue.main.async { [weak self] in
            self?.run("window.claudiaReportFormat ? window.claudiaReportFormat() : null", in: webView)
        }
    }

    //* reads the state again once the web view shows another recipe
    func pageDidTurn(in webView: RecipePreviewWebView) {
        guard self.webView === webView else { return }
        run("window.claudiaReportFormat ? window.claudiaReportFormat() : null", in: webView)
    }

    func apply(_ format: RecipeTextFormat) {
        guard let webView else { return }
        #if os(iOS)
        let isAway = false
        #else
        // a click outside the page takes the keyboard from it
        let isAway = webView.window.map { ($0.firstResponder as? NSView)?.isDescendant(of: webView) != true } ?? false
        if isAway { webView.window?.makeFirstResponder(webView) }
        #endif
        run("window.claudiaFormat ? window.claudiaFormat('\(format.rawValue)', \(isAway)) : null", in: webView)
    }

    func receive(_ message: Any, from webView: RecipePreviewWebView?) {
        guard webView === self.webView, let state = RecipeFormatState(message: message) else { return }
        self.state = state
    }

    private func run(_ script: String, in webView: RecipePreviewWebView) {
        webView.evaluateJavaScript(script) { [weak self, weak webView] result, _ in
            guard let self, webView === self.webView else { return }
            state = RecipeFormatState(message: result) ?? RecipeFormatState()
        }
    }
}

struct FramedMarkdownPreview: View {
    let markdown: String
    let framework: RecipeFramework
    var recipeID: UUID? = nil
    var pendingDiff: RecipeEditPendingDiff? = nil
    var isInteractive: Bool = true
    var isReviewEnabled: Bool = true
    var onMarkdownChange: ((String) -> Void)? = nil
    var onAcceptPendingChange: ((UUID) -> Void)? = nil
    var onDenyPendingChange: ((UUID) -> Void)? = nil
    var recipeEditUndoManager: UndoManager? = nil
    var recipeEditReviewUndoRevision: Int = 0
    var scene: RecipeSceneMode = .off
    var introRevision: Int = 0
    var consumeIntro: (() -> Bool)? = nil
    var onInspectIngredient: ((String, IngredientCategory?) -> Void)? = nil
    var onInspectChip: ((InspectedChip) -> Void)? = nil
    var formatter: RecipeTextFormatter? = nil
    var onPickFramework: ((RecipeFramework) -> Void)? = nil

    var body: some View {
        MarkdownRecipePreview(
            markdown: markdown,
            framework: framework,
            recipeID: recipeID,
            pendingDiff: pendingDiff,
            isInteractive: isInteractive,
            isReviewEnabled: isReviewEnabled,
            onMarkdownChange: onMarkdownChange,
            onAcceptPendingChange: onAcceptPendingChange,
            onDenyPendingChange: onDenyPendingChange,
            recipeEditUndoManager: recipeEditUndoManager,
            recipeEditReviewUndoRevision: recipeEditReviewUndoRevision,
            scene: scene,
            introRevision: introRevision,
            consumeIntro: consumeIntro,
            onInspectIngredient: onInspectIngredient,
            onInspectChip: onInspectChip,
            formatter: formatter,
            onPickFramework: onPickFramework
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

struct MarkdownRecipePreview: View {
    let markdown: String
    let framework: RecipeFramework
    //* keeps the recipe's place on the page for the next time it opens
    var recipeID: UUID? = nil
    var pendingDiff: RecipeEditPendingDiff? = nil
    var isInteractive: Bool = true
    var isReviewEnabled: Bool = true
    var onMarkdownChange: ((String) -> Void)? = nil
    var onAcceptPendingChange: ((UUID) -> Void)? = nil
    var onDenyPendingChange: ((UUID) -> Void)? = nil
    var recipeEditUndoManager: UndoManager? = nil
    var recipeEditReviewUndoRevision: Int = 0
    var scene: RecipeSceneMode = .off
    var introRevision: Int = 0
    var consumeIntro: (() -> Bool)? = nil
    var onInspectIngredient: ((String, IngredientCategory?) -> Void)? = nil
    var onInspectChip: ((InspectedChip) -> Void)? = nil
    var formatter: RecipeTextFormatter? = nil
    var onPickFramework: ((RecipeFramework) -> Void)? = nil
    //* the change the iPhone's review bar decides next
    var focusedChangeID: UUID? = nil

    //* the chip a click on the paper names, in the language of the page it sits on
    static func inspectedChip(_ payload: [String: String], markdown: String) -> InspectedChip? {
        guard let kind = payload["kind"].flatMap(InspectedChip.Kind.init(rawValue:)), let text = payload["text"], !text.isEmpty else { return nil }
        var chip = InspectedChip(kind: kind, text: text, line: payload["line"] ?? text)
        if kind == .temp, !ChipTemperature.namesScale(text) {
            chip.scale = RecipeMarkdownChipRules.scale(in: payload["page"] ?? "")
        }
        chip.language = RecipeMarkdownMacroChart.language(of: markdown.components(separatedBy: "\n"))
        return chip
    }

    @Environment(\.recipePages) private var pages

    var body: some View {
        PaperSheetHost(preview: self, pages: pages)
    }

    //* hands the page this sheet's text and actions, as long as it already shows this sheet's recipe
    fileprivate func update(_ webView: RecipePreviewWebView, coordinator: Coordinator) {
        connect(webView, to: coordinator)

        let shouldReload: Bool

        let undoRevisionChanged = coordinator.lastRecipeEditReviewUndoRevision != recipeEditReviewUndoRevision
        let sceneChanged = coordinator.lastScene != scene || coordinator.lastIntroRevision != introRevision

        if let shownDiff {
            shouldReload = undoRevisionChanged || sceneChanged
                || coordinator.lastPendingDiff != shownDiff
                || coordinator.lastFramework != framework
                || coordinator.lastIsReviewEnabled != isReviewEnabled
        } else {
            shouldReload = undoRevisionChanged || sceneChanged
                || coordinator.lastMarkdown != markdown
                || coordinator.lastFramework != framework
                || coordinator.lastIsInteractive != isInteractive
                || coordinator.lastPendingDiff != nil
        }

        if shouldReload {
            load(into: webView, coordinator: coordinator)
        } else {
            webView.prepareInlineScrolling()
            webView.syncTypographyToViewport()
        }
    }

    fileprivate func connect(_ webView: RecipePreviewWebView, to coordinator: Coordinator) {
        coordinator.onMarkdownChange = onMarkdownChange
        coordinator.onAcceptPendingChange = onAcceptPendingChange
        coordinator.onDenyPendingChange = onDenyPendingChange
        coordinator.onInspectIngredient = onInspectIngredient
        coordinator.onInspectChip = onInspectChip
        coordinator.formatter = formatter
        coordinator.onPickFramework = onPickFramework
        formatter?.attach(to: webView)
        webView.recipeEditUndoManager = recipeEditUndoManager
    }

    fileprivate func remember(in webView: RecipePreviewWebView, coordinator: Coordinator) {
        coordinator.lastMarkdown = markdown
        coordinator.lastFramework = framework
        coordinator.lastIsInteractive = isInteractive
        coordinator.lastIsReviewEnabled = isReviewEnabled
        coordinator.lastPendingDiff = shownDiff
        coordinator.lastRecipeEditReviewUndoRevision = recipeEditReviewUndoRevision
        coordinator.lastScene = scene
        coordinator.lastIntroRevision = introRevision
        coordinator.consumeIntro = consumeIntro
        coordinator.focusedChangeID = focusedChangeID
        coordinator.reload = { [weak webView, weak coordinator] in
            if let webView, let coordinator { load(into: webView, coordinator: coordinator) }
        }
    }

    //* the script that swaps in another recipe, and gives back what was typed on the one before
    //* nil means the budget ran out, before the chart's intro was used up
    fileprivate func turnScript(scrollOffset: Double?, budget: Double) -> String? {
        let scroll: RecipePageScroll = shownDiff != nil ? .firstChange : scrollOffset.map { .offset($0) } ?? .top
        guard let bodyHTML = shownDiff.map(diffBody)
            ?? RecipeMarkdownDocument.bodyHTML(markdown: markdown, framework: framework, scene: scene, budget: budget) else { return nil }
        return RecipeMarkdownDocument.turnPageJavaScript(
            bodyHTML: bodyHTML,
            framework: framework,
            isInteractive: shownDiff == nil && isInteractive,
            scroll: scroll,
            drawChart: shownDiff == nil && drawsChart(in: bodyHTML)
        )
    }

    private func diffBody(_ diff: RecipeEditPendingDiff) -> String {
        RecipeMarkdownDiffRenderer.body(
            pendingDiff: diff,
            framework: framework,
            isReviewEnabled: isReviewEnabled,
            showsScene: scene != .off,
            markdown: markdown
        )
    }

    private func drawsChart(in bodyHTML: String) -> Bool {
        introRevision > 0 && bodyHTML.contains("class=\"macro-slice\"") && consumeIntro?() == true
    }

    private var shownDiff: RecipeEditPendingDiff? {
        pendingDiff?.hasChanges == true ? pendingDiff : nil
    }

    fileprivate func load(into webView: RecipePreviewWebView, coordinator: Coordinator) {
        let isStreamingSameRecipe = shownDiff == nil
            && !isInteractive
            && !coordinator.lastIsInteractive
            && coordinator.lastPendingDiff == nil
            && coordinator.lastFramework == framework

        let scroll: RecipePageScroll
        if shownDiff != nil, coordinator.lastPendingDiff == nil {
            scroll = .firstChange
        } else if shownDiff != nil || coordinator.lastPendingDiff != nil || coordinator.lastMarkdown == markdown
                    || coordinator.lastRecipeEditReviewUndoRevision != recipeEditReviewUndoRevision
                    || isStreamingSameRecipe {
            scroll = .offset(coordinator.scrollOffset)
        } else {
            scroll = .top
            coordinator.scrollOffset = 0
        }

        remember(in: webView, coordinator: coordinator)
        let drawChart: Bool

        let effectiveInteractive = shownDiff == nil && isInteractive
        let bodyHTML: String
        let fullHTML: () -> String
        if let shownDiff {
            drawChart = false
            bodyHTML = diffBody(shownDiff)
            fullHTML = {
                RecipeMarkdownDocument.diffHTML(
                    body: bodyHTML,
                    framework: framework,
                    scroll: scroll
                )
            }
        } else {
            bodyHTML = RecipeMarkdownDocument.bodyHTML(
                markdown: markdown,
                framework: framework,
                scene: scene
            )
            drawChart = drawsChart(in: bodyHTML)
            fullHTML = {
                RecipeMarkdownDocument.html(
                    body: bodyHTML,
                    framework: framework,
                    isInteractive: isInteractive,
                    scroll: scroll,
                    drawChart: drawChart
                )
            }
        }

        let needsEditScript = shownDiff == nil
        let canPatchInPlace = coordinator.hasPage
            && (!effectiveInteractive || coordinator.loadedIncludesEditScript)
        //! the page reports where it is scrolled to a moment late, so putting that back would pull it out from under a finger
        let patchScroll: RecipePageScroll = if case .offset = scroll, coordinator.isDocumentLoaded { .stay } else { scroll }
        if canPatchInPlace,
           let patchScript = RecipeMarkdownDocument.updateBodyJavaScript(
               bodyHTML: bodyHTML,
               isInteractive: effectiveInteractive,
               scroll: patchScroll,
               drawChart: drawChart,
               framework: framework
           ) {
            if coordinator.isDocumentLoaded {
                coordinator.applyDOMPatch(
                    script: patchScript,
                    fallbackHTML: fullHTML,
                    fallbackIncludesEditScript: needsEditScript,
                    in: webView
                )
            } else {
                //! queue the latest DOM snapshot until the initial load finishes so streaming never aborts navigation
                coordinator.pendingDOMPatch = (
                    script: patchScript,
                    fallbackHTML: fullHTML,
                    fallbackIncludesEditScript: needsEditScript
                )
            }
            return
        }

        coordinator.hasPage = true
        coordinator.loadedIncludesEditScript = needsEditScript
        coordinator.isDocumentLoaded = false
        coordinator.pendingDOMPatch = nil
        coordinator.patches += 1
        webView.loadHTMLString(fullHTML(), baseURL: nil)
    }

    //* one web view with the recipe it shows, which goes from sheet to sheet
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var lastMarkdown: String?
        var lastFramework: RecipeFramework?
        //* false until a page is in the web view, and after iOS ended the page's process
        var hasPage = false
        var loadedIncludesEditScript = false
        var isDocumentLoaded = false
        var pendingDOMPatch: (script: String, fallbackHTML: () -> String, fallbackIncludesEditScript: Bool)?
        var lastIsInteractive = true
        var lastIsReviewEnabled = true
        var lastPendingDiff: RecipeEditPendingDiff?
        var scrollOffset: Double = 0
        var lastRecipeEditReviewUndoRevision: Int?
        var consumeIntro: (() -> Bool)?
        var reload: (() -> Void)?
        var focusedChangeID: UUID?
        var lastIntroRevision = 0
        var lastScene: RecipeSceneMode?
        weak var webView: RecipePreviewWebView?
        //* the sheet whose text the page holds, which gets everything the page reports until another recipe has replaced it
        fileprivate weak var writer: PaperSheetHost.Coordinator?
        //* the sheet the web view is in, which can still be waiting for its text
        fileprivate weak var holder: PaperSheetHost.Coordinator?
        //* the recipe whose text the page holds, which can outlast its sheet
        fileprivate var textID: UUID?
        fileprivate var isTurning = false
        fileprivate var turns = 0
        //* counts every new text for the page
        fileprivate var patches = 0
        //* nil on every sheet but the active one
        weak var formatter: RecipeTextFormatter?
        var onMarkdownChange: ((String) -> Void)?
        var onAcceptPendingChange: ((UUID) -> Void)?
        var onDenyPendingChange: ((UUID) -> Void)?
        var onInspectIngredient: ((String, IngredientCategory?) -> Void)?
        var onInspectChip: ((InspectedChip) -> Void)?
        var onPickFramework: ((RecipeFramework) -> Void)?

        init(
            onMarkdownChange: ((String) -> Void)?,
            onAcceptPendingChange: ((UUID) -> Void)?,
            onDenyPendingChange: ((UUID) -> Void)?,
            onInspectIngredient: ((String, IngredientCategory?) -> Void)?
        ) {
            self.onMarkdownChange = onMarkdownChange
            self.onAcceptPendingChange = onAcceptPendingChange
            self.onDenyPendingChange = onDenyPendingChange
            self.onInspectIngredient = onInspectIngredient
        }

        func applyDOMPatch(
            script: String,
            fallbackHTML: @escaping () -> String,
            fallbackIncludesEditScript: Bool,
            in webView: RecipePreviewWebView
        ) {
            patches += 1
            let patch = patches
            webView.evaluateJavaScript(script) { [weak self, weak webView] result, error in
                // a patch that failed after a newer text came in has nothing left to put back
                guard let self, let webView, patches == patch else { return }
                let applied = (result as? Bool) == true && error == nil
                guard !applied else {
                    self.focusChange(in: webView)
                    return
                }
                self.loadedIncludesEditScript = fallbackIncludesEditScript
                self.isDocumentLoaded = false
                self.pendingDOMPatch = nil
                webView.loadHTMLString(fallbackHTML(), baseURL: nil)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let preview = webView as? RecipePreviewWebView else { return }
            isDocumentLoaded = true
            preview.prepareInlineScrolling()
            preview.syncTypographyToViewport(isNewDocument: true)
            if let pending = pendingDOMPatch {
                pendingDOMPatch = nil
                applyDOMPatch(
                    script: pending.script,
                    fallbackHTML: pending.fallbackHTML,
                    fallbackIncludesEditScript: pending.fallbackIncludesEditScript,
                    in: preview
                )
            } else {
                // the type size above reflows the page, so the scroll target is applied again
                webView.evaluateJavaScript("window.claudiaApplyScroll && window.claudiaApplyScroll();", completionHandler: nil)
                focusChange(in: preview)
            }
            if let holder, !holder.isOnPage { holder.turnPage() }
            revealWhenDrawn()
        }

        // MARK: - Going from recipe to recipe

        //* asks for text typed in the last moments, since the page may show another recipe before it would send it
        fileprivate func saveTyping() {
            webView?.evaluateJavaScript("window.claudiaFlushPendingEdit ? window.claudiaFlushPendingEdit() : null") { [self] result, _ in
                if let markdown = result as? String { receiveTypedMarkdown(markdown) }
            }
        }

        //* puts the holder's recipe on the page
        //! the page's reports go to the recipe before it until the script answers, so nothing typed there lands in this one
        //* gives false when the page takes longer to make than a part of a frame, to be asked again in the next one
        fileprivate func turn(to preview: MarkdownRecipePreview, for sheet: PaperSheetHost.Coordinator) -> Bool {
            guard let webView, let script = preview.turnScript(
                scrollOffset: sheet.pages.scrollOffsets[preview.recipeID], budget: SwitchPacer.frame / 4
            ) else { return false }
            isTurning = true
            patches += 1
            webView.evaluateJavaScript(script) { [self] result, _ in
                isTurning = false
                let answer = result as? [String: Any]
                if let markdown = answer?["typed"] as? String { receiveTypedMarkdown(markdown) }
                if let offset = answer?["offset"] as? NSNumber { sheet.pages.scrollOffsets[textID] = offset.doubleValue }

                writer = sheet
                textID = preview.recipeID
                scrollOffset = sheet.pages.scrollOffsets[textID] ?? 0
                preview.connect(webView, to: self)
                if answer?["isTurned"] as? Bool == true {
                    preview.remember(in: webView, coordinator: self)
                    focusChange(in: webView)
                    preview.formatter?.pageDidTurn(in: webView)
                } else {
                    hasPage = false
                    preview.load(into: webView, coordinator: self)
                }
                // the sheet can have new text by now, or the web view another sheet
                holder?.turnPage()
                revealWhenDrawn()
            }
            return true
        }

        //* takes the cover off once the web view has drawn the holder's recipe
        fileprivate func revealWhenDrawn() {
            guard let webView, let holder, holder.isOnPage, isDocumentLoaded, !isTurning else { return }
            turns += 1
            let turn = turns
            let reveal = { [weak self, weak holder] in
                guard let self, let holder, turns == turn, self.holder === holder, holder.isOnPage else { return }
                holder.host?.isCovered = false
            }
            webView.callAsyncJavaScript(
                "await new Promise(function(done) { requestAnimationFrame(function() { setTimeout(done, 0); }); });",
                arguments: [:], in: nil, in: .page
            ) { _ in reveal() }
            // a page in a hidden window draws no frames
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: reveal)
        }

        private func focusChange(in webView: RecipePreviewWebView) {
            guard let focusedChangeID else { return }
            webView.evaluateJavaScript("window.claudiaFocusChange('\(focusedChangeID.uuidString)');", completionHandler: nil)
        }

        //! iOS ends the page's process when memory runs low, which leaves the paper blank
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            hasPage = false
            pendingDOMPatch = nil
            isTurning = false
            patches += 1
            writer = nil
            textID = nil
            //! the sheet has the text as it is now, and `reload` only has what the page was loaded with
            if let holder { holder.turnPage() } else { reload?() }
        }

        //* text typed on the paper, which the page already shows
        func receiveTypedMarkdown(_ markdown: String) {
            _ = consumeIntro?()
            lastMarkdown = markdown
            onMarkdownChange?(markdown)
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            switch message.name {
            case "inspectChip":
                guard let payload = message.body as? [String: String],
                      let chip = MarkdownRecipePreview.inspectedChip(payload, markdown: lastMarkdown ?? "") else { return }
                onInspectChip?(chip)
            case "inspectIngredient":
                guard let payload = message.body as? [String: String],
                      let name = payload["name"], !name.isEmpty else { return }
                onInspectIngredient?(name, payload["category"].flatMap(IngredientCategory.init(rawValue:)))
            case "pickFramework":
                if let point = message.body as? [String: Double] {
                    showFrameworkMenu(at: CGPoint(x: point["x"] ?? 0, y: point["y"] ?? 0))
                }
            case "formatState":
                formatter?.receive(message.body, from: webView)
            case "markdownChange":
                guard let payload = message.body as? String else {
                    return
                }

                receiveTypedMarkdown(payload)
            case "scrollChange":
                if let offset = message.body as? NSNumber {
                    scrollOffset = offset.doubleValue
                }
            case "acceptChange":
                guard let changeIDString = messageBodyString(from: message.body),
                      let changeID = UUID(uuidString: changeIDString) else {
                    return
                }

                dispatchPendingChange(changeID, handler: onAcceptPendingChange)
            case "denyChange":
                guard let changeIDString = messageBodyString(from: message.body),
                      let changeID = UUID(uuidString: changeIDString) else {
                    return
                }

                dispatchPendingChange(changeID, handler: onDenyPendingChange)
            default:
                return
            }
        }

        #if os(iOS)
        private func showFrameworkMenu(at point: CGPoint) {
            guard onPickFramework != nil, let webView else { return }
            frameworkMenu.removeFromSuperview()
            frameworkMenu.frame = CGRect(x: point.x, y: point.y - 24, width: 1, height: 20)
            frameworkMenu.showsMenuAsPrimaryAction = true
            frameworkMenu.menu = UIMenu(children: RecipeFramework.allCases.map { framework in
                UIAction(
                    title: framework.title,
                    image: UIImage(named: framework.icon)?.withRenderingMode(.alwaysTemplate),
                    state: framework == lastFramework ? .on : .off
                ) { [weak self] _ in self?.onPickFramework?(framework) }
            })
            webView.addSubview(frameworkMenu)
            frameworkMenu.performPrimaryAction()
        }

        private let frameworkMenu = UIButton()
        #else
        private func showFrameworkMenu(at point: CGPoint) {
            guard onPickFramework != nil, let webView else { return }
            let menu = NSMenu()
            for framework in RecipeFramework.allCases {
                let item = NSMenuItem(title: framework.title, action: #selector(pickFramework), keyEquivalent: "")
                item.target = self
                item.representedObject = framework.rawValue
                item.image = NSImage(named: framework.icon)?.copy() as? NSImage
                item.image?.size = NSSize(width: 16, height: 16)
                item.state = framework == lastFramework ? .on : .off
                menu.addItem(item)
            }
            menu.popUp(positioning: nil, at: point, in: webView)
        }

        @objc private func pickFramework(_ item: NSMenuItem) {
            guard let framework = (item.representedObject as? String).flatMap(RecipeFramework.init(rawValue:)) else { return }
            onPickFramework?(framework)
        }
        #endif

        private func messageBodyString(from body: Any) -> String? {
            if let string = body as? String {
                return string
            }

            if let number = body as? NSNumber {
                return number.stringValue
            }

            return nil
        }

        private func dispatchPendingChange(_ changeID: UUID, handler: ((UUID) -> Void)?) {
            guard let handler else {
                return
            }

            if Thread.isMainThread {
                handler(changeID)
            } else {
                DispatchQueue.main.async {
                    handler(changeID)
                }
            }
        }
    }
}

//* the web views the paper shows recipes in, kept because WebKit takes longer than several frames to make one
final class RecipePages {
    private typealias Page = (coordinator: MarkdownRecipePreview.Coordinator, webView: RecipePreviewWebView)

    #if os(iOS)
    static let limit = 1
    #else
    //* a sheet on its way out keeps its text while the next one comes in
    static let limit = 2
    #endif

    let pacer = SwitchPacer()
    //* where each recipe was scrolled to when another one took its place, since launch
    fileprivate var scrollOffsets: [UUID?: Double] = [:] {
        didSet { scrollOffsets[nil] = nil }
    }
    private let limit: Int
    //* the one used last is at the end
    private var pages: [Page] = []

    init(limit: Int = RecipePages.limit) { self.limit = limit }

    //* gives the web view that still has this recipe's text, then one no sheet is using, then the one used longest ago
    fileprivate func take(for sheet: PaperSheetHost.Coordinator, recipeID: UUID?) -> (coordinator: MarkdownRecipePreview.Coordinator, webView: RecipePreviewWebView) {
        let index = pages.firstIndex { recipeID != nil && $0.coordinator.textID == recipeID }
            ?? pages.firstIndex { $0.coordinator.holder == nil }
            ?? (pages.count < limit ? nil : 0)
        let page = index.map { pages.remove(at: $0) } ?? Self.makePage()
        page.coordinator.holder?.leavePage()
        pages.append(page)
        page.coordinator.holder = sheet
        return page
    }

    //* makes the web views that are missing, for a moment when nothing else is going on
    func fill(for framework: RecipeFramework) {
        while pages.count < limit {
            let page = Self.makePage()
            page.coordinator.hasPage = true
            page.coordinator.loadedIncludesEditScript = true
            page.webView.loadHTMLString(RecipeMarkdownDocument.html(markdown: "", framework: framework), baseURL: nil)
            pages.insert(page, at: 0)
        }
    }

    private static func makePage() -> Page {
        let coordinator = MarkdownRecipePreview.Coordinator(
            onMarkdownChange: nil, onAcceptPendingChange: nil, onDenyPendingChange: nil, onInspectIngredient: nil
        )
        let webView = RecipePreviewWebView(messageHandler: coordinator)
        webView.navigationDelegate = coordinator
        webView.onTypedMarkdown = { [weak coordinator] in coordinator?.receiveTypedMarkdown($0) }
        coordinator.webView = webView
        return (coordinator, webView)
    }
}

private struct RecipePagesKey: EnvironmentKey {
    static let defaultValue: RecipePages? = nil
}

extension EnvironmentValues {
    //* nil gives each paper a web view of its own
    var recipePages: RecipePages? {
        get { self[RecipePagesKey.self] }
        set { self[RecipePagesKey.self] = newValue }
    }
}

//* the place on a sheet where the web view goes
private struct PaperSheetHost: PaperViewRepresentable {
    let preview: MarkdownRecipePreview
    let pages: RecipePages?

    func makeCoordinator() -> Coordinator { Coordinator(pages: pages ?? RecipePages(limit: 1)) }

    #if os(iOS)
    func makeUIView(context: Context) -> PaperHostView { makeHost(context.coordinator) }
    func updateUIView(_ host: PaperHostView, context: Context) { context.coordinator.show(preview) }
    static func dismantleUIView(_ host: PaperHostView, coordinator: Coordinator) { coordinator.leavePage() }
    #else
    func makeNSView(context: Context) -> PaperHostView { makeHost(context.coordinator) }
    func updateNSView(_ host: PaperHostView, context: Context) { context.coordinator.show(preview) }
    static func dismantleNSView(_ host: PaperHostView, coordinator: Coordinator) { coordinator.leavePage() }

    static func sizeThatFits(_ proposal: ProposedViewSize, nsView: PaperHostView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }
    #endif

    private func makeHost(_ coordinator: Coordinator) -> PaperHostView {
        let host = PaperHostView()
        coordinator.host = host
        return host
    }

    //* one sheet of paper, which another sheet can take the web view from
    final class Coordinator {
        weak var host: PaperHostView?
        let pages: RecipePages
        private var page: MarkdownRecipePreview.Coordinator?
        private var preview: MarkdownRecipePreview?

        init(pages: RecipePages) { self.pages = pages }

        //! a sheet can go on to another recipe, so having written the page isn't enough: the text on it has to be this recipe's
        var isOnPage: Bool {
            guard let page, let preview else { return false }
            return page.writer === self && page.textID == preview.recipeID
        }

        func show(_ preview: MarkdownRecipePreview) {
            self.preview = preview
            if page == nil {
                let taken = pages.take(for: self, recipeID: preview.recipeID)
                page = taken.coordinator
                host?.isCovered = true
                host?.webView = taken.webView
            }
            turnPage()
        }

        //* puts this sheet's recipe on its page, now or once the page is done with the one before
        func turnPage() {
            guard let page, let preview, let webView = page.webView, !page.isTurning else { return }
            if page.writer !== self, page.isDocumentLoaded, preview.recipeID != nil, page.textID == preview.recipeID {
                page.writer = self
                page.revealWhenDrawn()
            }
            if isOnPage {
                preview.update(webView, coordinator: page)
            } else if !page.hasPage {
                page.writer = self
                page.textID = preview.recipeID
                preview.connect(webView, to: page)
                preview.load(into: webView, coordinator: page)
            } else if page.isDocumentLoaded {
                pages.pacer.next("page") { [weak self] in self?.turnPageNow() }
            }
        }

        private func turnPageNow() {
            guard let page, let preview, !isOnPage, page.isDocumentLoaded, !page.isTurning else { return }
            if !page.turn(to: preview, for: self) { turnPage() }
        }

        func leavePage() {
            guard let page else { return }
            self.page = nil
            page.holder = nil
            if page.writer === self { page.saveTyping() }
            host?.webView = nil
            host?.isCovered = true
        }
    }
}

#if os(iOS)
typealias PaperBaseView = UIView
#else
typealias PaperBaseView = NSView
#endif

private final class PaperHostView: PaperBaseView {
    private let cover = PaperBaseView()

    var webView: RecipePreviewWebView? {
        didSet {
            guard oldValue !== webView else { return }
            if oldValue?.superview === self { oldValue?.removeFromSuperview() }
            guard let webView else { return }
            webView.frame = bounds
            #if os(iOS)
            insertSubview(webView, belowSubview: cover)
            #else
            addSubview(webView, positioned: .below, relativeTo: cover)
            #endif
        }
    }

    //* true hides the web view, which can still hold another recipe
    var isCovered = true {
        didSet { cover.isHidden = !isCovered }
    }

    init() {
        super.init(frame: .zero)
        #if os(iOS)
        cover.backgroundColor = .white
        #else
        cover.wantsLayer = true
        cover.layer?.backgroundColor = .white
        #endif
        addSubview(cover)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    #if os(iOS)
    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
    }
    #else
    override func layout() {
        super.layout()
        fit()
    }
    #endif

    private func fit() {
        cover.frame = bounds
        webView?.frame = bounds
    }
}

//* the manager the paper's web view sees: undo and redo go to the recipe's steps, and the web view's own typing steps never run
private final class PaperUndoManager: UndoManager {
    weak var view: RecipePreviewWebView?

    override init() {
        super.init()
        // the web view registers every typed letter here, and one is all this keeps
        levelsOfUndo = 1
    }

    override var canUndo: Bool { view?.recipeEditUndoManager?.canUndo ?? false }
    override var canRedo: Bool { view?.recipeEditUndoManager?.canRedo ?? false }
    override var undoMenuItemTitle: String { view?.recipeEditUndoManager?.undoMenuItemTitle ?? super.undoMenuItemTitle }
    override var redoMenuItemTitle: String { view?.recipeEditUndoManager?.redoMenuItemTitle ?? super.redoMenuItemTitle }

    override func undo() {
        view?.stepRecipeEdit(isRedo: false)
    }

    override func redo() {
        view?.stepRecipeEdit(isRedo: true)
    }
}

//* answers the page's question of which typed text is a time, a temperature or an amount
private final class ChipDetector: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
    ) {
        let payload = message.body as? [String: Any]
        let texts = payload?["texts"] as? [String] ?? []
        let page = payload?["page"] as? String
        replyHandler(
            texts.map { text in
                RecipeMarkdownRichChips.chips(in: text, page: page).map { ["kind": $0.kind, "start": $0.start, "end": $0.end] }
            },
            nil
        )
    }
}

/// WKWebView that scrolls recipe pages inside the paper frame with viewport-aware type.
final class RecipePreviewWebView: WKWebView {
    private static let typographyReferenceWidth: CGFloat = 320
    private static let minimumRootFontPoints: CGFloat = 9
    private static let maximumRootFontPoints: CGFloat = 11
    private static let baseRootFontPoints: CGFloat = 10
    private var appliedRootFontPoints: CGFloat?

    weak var recipeEditUndoManager: UndoManager?
    //* takes text the page had typed but not yet posted when an undo arrived
    var onTypedMarkdown: ((String) -> Void)?
    private let chipDetector = ChipDetector()
    private let paperUndoManager = PaperUndoManager()

    override var undoManager: UndoManager? {
        recipeEditUndoManager == nil ? super.undoManager : paperUndoManager
    }

    //* every page copies this one, since a new configuration starts its own set of WebKit processes
    private static let sharedConfiguration = WKWebViewConfiguration()

    init(messageHandler: WKScriptMessageHandler) {
        let configuration = Self.sharedConfiguration.copy() as! WKWebViewConfiguration
        configuration.userContentController = WKUserContentController()
        configuration.suppressesIncrementalRendering = false
        configuration.userContentController.add(messageHandler, name: "inspectIngredient")
        configuration.userContentController.add(messageHandler, name: "inspectChip")
        configuration.userContentController.addScriptMessageHandler(chipDetector, contentWorld: .page, name: "detectChips")
        configuration.userContentController.add(messageHandler, name: "pickFramework")
        configuration.userContentController.add(messageHandler, name: "formatState")
        configuration.userContentController.add(messageHandler, name: "markdownChange")
        configuration.userContentController.add(messageHandler, name: "scrollChange")
        configuration.userContentController.add(messageHandler, name: "acceptChange")
        configuration.userContentController.add(messageHandler, name: "denyChange")
        super.init(frame: .zero, configuration: configuration)
        paperUndoManager.view = self
        configure()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    #if os(iOS)
    override func layoutSubviews() {
        super.layoutSubviews()
        syncTypographyToViewport()
    }

    //* WebKit's bar over the keyboard steps through form fields, and a recipe has none
    override var inputAccessoryView: UIView? { nil }

    //* the page scrolls in a view WebKit makes, which has to let a drag put the keyboard away now that the bar's checkmark is gone
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        var view = hit
        while let current = view, current !== self {
            (current as? UIScrollView)?.keyboardDismissMode = .interactive
            view = current.superview
        }
        return hit
    }
    #else
    override var acceptsFirstResponder: Bool { true }

    //* a dropped file is imported by the window, and never pasted into the page
    override func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {
        let files: Set<String> = ["public.file-url", "NSFilenamesPboardType", "NSFilesPromisePboardType"]
        super.registerForDraggedTypes(newTypes.filter { !files.contains($0.rawValue) })
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleRecipeEditUndoKeyEquivalent(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    #endif

    //* undoes or redoes one step on the recipe, after taking in any text the page hasn't posted yet
    func stepRecipeEdit(isRedo: Bool) {
        let flush = "(window.claudiaFlushPendingEdit ? window.claudiaFlushPendingEdit() : null)"
        // an emptied title takes the undo for itself
        let script = isRedo ? flush : "window.claudiaRestoreTitle && window.claudiaRestoreTitle() ? true : \(flush)"
        evaluateJavaScript(script) { [weak self] result, _ in
            guard let self, let manager = recipeEditUndoManager, result as? Bool != true else { return }
            if let markdown = result as? String {
                onTypedMarkdown?(markdown)
            }
            if isRedo, manager.canRedo {
                manager.redo()
            } else if !isRedo, manager.canUndo {
                manager.undo()
            }
        }
    }

    #if os(macOS)
    private func handleRecipeEditUndoKeyEquivalent(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard event.type == .keyDown, recipeEditUndoManager != nil,
              flags == .command || flags == [.command, .shift],
              event.charactersIgnoringModifiers?.lowercased() == "z" else {
            return false
        }
        // a text field outside the paper keeps its own undo
        if let field = window?.firstResponder as? NSText, !field.isDescendant(of: self) {
            return false
        }

        stepRecipeEdit(isRedo: flags.contains(.shift))
        return true
    }

    override func layout() {
        super.layout()
        prepareInlineScrolling()
        syncTypographyToViewport()
    }
    #endif

    func prepareInlineScrolling() {
        configureContentScrollViewIfNeeded()
    }

    func syncTypographyToViewport(isNewDocument: Bool = false) {
        if isNewDocument { appliedRootFontPoints = nil }
        guard bounds.width > 1 else { return }

        let widthScale = bounds.width / Self.typographyReferenceWidth
        let clampedScale = min(max(widthScale, Self.minimumRootFontPoints / Self.baseRootFontPoints), Self.maximumRootFontPoints / Self.baseRootFontPoints)
        let base = Self.baseRootFontPoints * clampedScale
        #if os(iOS)
        let rootFontPoints = UIFontMetrics(forTextStyle: .body).scaledValue(for: base, compatibleWith: traitCollection)
        #else
        let rootFontPoints = base
        #endif
        guard appliedRootFontPoints != rootFontPoints else { return }
        appliedRootFontPoints = rootFontPoints
        let script = "document.documentElement.style.fontSize = '\(rootFontPoints)pt';"

        evaluateJavaScript(script, completionHandler: nil)
    }

    private func configure() {
        #if os(iOS)
        isOpaque = false
        backgroundColor = .clear
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: RecipePreviewWebView, _: UITraitCollection) in
            view.syncTypographyToViewport()
        }
        #else
        setValue(false, forKey: "drawsBackground")
        #endif
        configureContentScrollViewIfNeeded()
    }

    #if os(iOS)
    private func configureContentScrollViewIfNeeded() {
        // the page scrolls its own body, so the outer view stays still
        scrollView.isScrollEnabled = false
        scrollView.contentInsetAdjustmentBehavior = .never
    }
    #else
    private func configureContentScrollViewIfNeeded() {
        guard let scrollView = contentScrollView else { return }

        // Recipe content scrolls inside the page (`body { overflow-y: auto }`), not via this outer scroll view.
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.usesPredominantAxisScrolling = true
        scrollView.verticalScrollElasticity = .none
        scrollView.horizontalScrollElasticity = .none
        scrollView.allowsMagnification = false
    }

    private var contentScrollView: NSScrollView? {
        if let enclosingScrollView {
            return enclosingScrollView
        }

        return findScrollView(in: self)
    }

    private func findScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView {
            return scrollView
        }

        for subview in view.subviews {
            if let scrollView = findScrollView(in: subview) {
                return scrollView
            }
        }

        return nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configureContentScrollViewIfNeeded()
    }
    #endif
}
