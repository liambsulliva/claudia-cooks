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

struct MarkdownRecipePreview: PaperViewRepresentable {
    let markdown: String
    let framework: RecipeFramework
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

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onMarkdownChange: onMarkdownChange,
            onAcceptPendingChange: onAcceptPendingChange,
            onDenyPendingChange: onDenyPendingChange,
            onInspectIngredient: onInspectIngredient
        )
    }

    #if os(iOS)
    func makeUIView(context: Context) -> RecipePreviewWebView { makeWebView(context: context) }

    static func dismantleUIView(_ webView: RecipePreviewWebView, coordinator: Coordinator) { PaperPages.shared.giveBack(webView, from: coordinator) }

    func updateUIView(_ webView: RecipePreviewWebView, context: Context) { update(webView, context: context) }
    #else
    func makeNSView(context: Context) -> RecipePreviewWebView { makeWebView(context: context) }

    static func dismantleNSView(_ webView: RecipePreviewWebView, coordinator: Coordinator) { PaperPages.shared.giveBack(webView, from: coordinator) }

    func updateNSView(_ webView: RecipePreviewWebView, context: Context) { update(webView, context: context) }

    static func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: RecipePreviewWebView,
        context: Context
    ) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }
    #endif

    private func makeWebView(context: Context) -> RecipePreviewWebView {
        let (webView, isLoaded) = PaperPages.shared.take()
        webView.messageHandler = context.coordinator
        context.coordinator.hasPage = true
        context.coordinator.loadedIncludesEditScript = true
        context.coordinator.isDocumentLoaded = isLoaded
        webView.recipeEditUndoManager = recipeEditUndoManager
        webView.navigationDelegate = context.coordinator
        webView.onTypedMarkdown = { [weak coordinator = context.coordinator] in coordinator?.receiveTypedMarkdown($0) }
        context.coordinator.webView = webView
        context.coordinator.onInspectChip = onInspectChip
        context.coordinator.formatter = formatter
        context.coordinator.onPickFramework = onPickFramework
        formatter?.attach(to: webView)
        load(into: webView, coordinator: context.coordinator)
        return webView
    }

    private func update(_ webView: RecipePreviewWebView, context: Context) {
        context.coordinator.onMarkdownChange = onMarkdownChange
        context.coordinator.onAcceptPendingChange = onAcceptPendingChange
        context.coordinator.onDenyPendingChange = onDenyPendingChange
        context.coordinator.onInspectIngredient = onInspectIngredient
        context.coordinator.onInspectChip = onInspectChip
        context.coordinator.formatter = formatter
        context.coordinator.onPickFramework = onPickFramework
        formatter?.attach(to: webView)
        webView.recipeEditUndoManager = recipeEditUndoManager

        let shouldReload: Bool

        let undoRevisionChanged = context.coordinator.lastRecipeEditReviewUndoRevision != recipeEditReviewUndoRevision
        let sceneChanged = context.coordinator.lastScene != scene || context.coordinator.lastIntroRevision != introRevision

        if let shownDiff {
            shouldReload = undoRevisionChanged || sceneChanged
                || context.coordinator.lastPendingDiff != shownDiff
                || context.coordinator.lastFramework != framework
                || context.coordinator.lastIsReviewEnabled != isReviewEnabled
        } else {
            shouldReload = undoRevisionChanged || sceneChanged
                || context.coordinator.lastMarkdown != markdown
                || context.coordinator.lastFramework != framework
                || context.coordinator.lastIsInteractive != isInteractive
                || context.coordinator.lastPendingDiff != nil
        }

        if shouldReload {
            load(into: webView, coordinator: context.coordinator)
        } else {
            webView.prepareInlineScrolling()
            webView.syncTypographyToViewport()
        }
    }

    private var shownDiff: RecipeEditPendingDiff? {
        pendingDiff?.hasChanges == true ? pendingDiff : nil
    }

    private func load(into webView: RecipePreviewWebView, coordinator: Coordinator) {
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
        let drawChart: Bool

        let effectiveInteractive = shownDiff == nil && isInteractive
        let bodyHTML: String
        let fullHTML: () -> String
        if let shownDiff {
            drawChart = false
            bodyHTML = RecipeMarkdownDiffRenderer.body(
                pendingDiff: shownDiff,
                framework: framework,
                isReviewEnabled: isReviewEnabled,
                showsScene: scene != .off,
                markdown: markdown
            )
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
            drawChart = introRevision > 0 && bodyHTML.contains("class=\"macro-slice\"") && consumeIntro?() == true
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
        if canPatchInPlace,
           let patchScript = RecipeMarkdownDocument.updateBodyJavaScript(
               bodyHTML: bodyHTML,
               isInteractive: effectiveInteractive,
               scroll: scroll,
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
        webView.loadHTMLString(fullHTML(), baseURL: nil)
    }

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
            webView.evaluateJavaScript(script) { [weak self, weak webView] result, error in
                guard let self, let webView else { return }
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
            preview.syncTypographyToViewport(newDocument: true)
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
        }

        private func focusChange(in webView: RecipePreviewWebView) {
            guard let focusedChangeID else { return }
            webView.evaluateJavaScript("window.claudiaFocusChange('\(focusedChangeID.uuidString)');", completionHandler: nil)
        }

        //! iOS ends the page's process when memory runs low, which leaves the paper blank
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            hasPage = false
            pendingDOMPatch = nil
            reload?()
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

//* passes what the page says to the paper that shows it
private final class PaperMessages: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

//* keeps an empty page loaded, since WebKit takes a moment to start and to run the page's scripts
final class PaperPages: NSObject, WKNavigationDelegate {
    static let shared = PaperPages()

    private var spare: RecipePreviewWebView?
    private var isLoaded = false

    func prepare() {
        guard spare == nil else { return }
        let page = RecipePreviewWebView()
        page.frame.size = CGSize(width: 400, height: 700)
        keep(page)
    }

    //* an empty page, which can still be loading
    func take() -> (page: RecipePreviewWebView, isLoaded: Bool) {
        prepare()
        guard let page = spare else { return (RecipePreviewWebView(), false) }
        spare = nil
        #if os(iOS)
        // on an iPhone the page always comes back before the next recipe opens
        let needsAnother = UIDevice.current.userInterfaceIdiom == .pad
        #else
        let needsAnother = true
        #endif
        if needsAnother {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.prepare() }
        }
        return (page, isLoaded)
    }

    //* saves the last typed text, then loads an empty page in place of the recipe
    func giveBack(_ page: RecipePreviewWebView, from coordinator: MarkdownRecipePreview.Coordinator) {
        page.evaluateJavaScript("window.claudiaFlushPendingEdit ? window.claudiaFlushPendingEdit() : null") { result, _ in
            if let markdown = result as? String { coordinator.receiveTypedMarkdown(markdown) }
            guard self.spare == nil else { return }
            page.forget()
            self.keep(page)
        }
    }

    private func keep(_ page: RecipePreviewWebView) {
        spare = page
        isLoaded = false
        page.navigationDelegate = self
        page.loadHTMLString(
            RecipeMarkdownDocument.html(body: "", framework: .bowls, isInteractive: false, scroll: .top, drawChart: false), baseURL: nil
        )
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === spare else { return }
        isLoaded = true
        spare?.prepareInlineScrolling()
        spare?.syncTypographyToViewport(newDocument: true)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === spare { spare = nil }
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
    //* the paper that shows this page now, since a page goes on to other recipes
    weak var messageHandler: WKScriptMessageHandler? {
        get { messages.target }
        set { messages.target = newValue }
    }
    private let messages = PaperMessages()
    //* takes text the page had typed but not yet posted when an undo arrived
    var onTypedMarkdown: ((String) -> Void)?
    private let chipDetector = ChipDetector()
    private let paperUndoManager = PaperUndoManager()

    override var undoManager: UndoManager? {
        recipeEditUndoManager == nil ? super.undoManager : paperUndoManager
    }

    //* every page copies this one, since a new configuration starts its own set of WebKit processes
    private static let sharedConfiguration = WKWebViewConfiguration()

    init(messageHandler: WKScriptMessageHandler? = nil) {
        let configuration = Self.sharedConfiguration.copy() as! WKWebViewConfiguration
        configuration.userContentController = WKUserContentController()
        configuration.suppressesIncrementalRendering = false
        configuration.userContentController.add(messages, name: "inspectIngredient")
        configuration.userContentController.add(messages, name: "inspectChip")
        configuration.userContentController.addScriptMessageHandler(chipDetector, contentWorld: .page, name: "detectChips")
        configuration.userContentController.add(messages, name: "pickFramework")
        configuration.userContentController.add(messages, name: "formatState")
        configuration.userContentController.add(messages, name: "markdownChange")
        configuration.userContentController.add(messages, name: "scrollChange")
        configuration.userContentController.add(messages, name: "acceptChange")
        configuration.userContentController.add(messages, name: "denyChange")
        super.init(frame: .zero, configuration: configuration)
        messages.target = messageHandler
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

    //* drops everything that belongs to the recipe the page showed
    func forget() {
        messageHandler = nil
        onTypedMarkdown = nil
        recipeEditUndoManager = nil
        paperUndoManager.removeAllActions()
    }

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

    func syncTypographyToViewport(newDocument: Bool = false) {
        if newDocument { appliedRootFontPoints = nil }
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
