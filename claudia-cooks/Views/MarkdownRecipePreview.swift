//
//  MarkdownRecipePreview.swift
//  claudia-cooks
//

import AppKit
import SwiftUI
import WebKit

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
    //* nil on a sheet that never plays the intro, such as one behind the active sheet
    var sceneIntroRevision: Int? = nil
    var onConsumeSceneIntro: (() -> Bool)? = nil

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
            sceneIntroRevision: sceneIntroRevision,
            onConsumeSceneIntro: onConsumeSceneIntro
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.separator.opacity(0.55), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

struct MarkdownRecipePreview: NSViewRepresentable {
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
    //* nil on a sheet that never plays the intro, such as one behind the active sheet
    var sceneIntroRevision: Int? = nil
    var onConsumeSceneIntro: (() -> Bool)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onMarkdownChange: onMarkdownChange,
            onAcceptPendingChange: onAcceptPendingChange,
            onDenyPendingChange: onDenyPendingChange
        )
    }

    func makeNSView(context: Context) -> RecipePreviewWebView {
        let webView = RecipePreviewWebView(messageHandler: context.coordinator)
        webView.recipeEditUndoManager = recipeEditUndoManager
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        load(into: webView, coordinator: context.coordinator, playsIntro: consumeIntro())
        return webView
    }

    func updateNSView(_ webView: RecipePreviewWebView, context: Context) {
        context.coordinator.onMarkdownChange = onMarkdownChange
        context.coordinator.onAcceptPendingChange = onAcceptPendingChange
        context.coordinator.onDenyPendingChange = onDenyPendingChange
        webView.recipeEditUndoManager = recipeEditUndoManager

        let shouldReload: Bool

        let undoRevisionChanged = context.coordinator.lastRecipeEditReviewUndoRevision != recipeEditReviewUndoRevision
        let playsIntro = consumeIntro()
        let sceneChanged = playsIntro || context.coordinator.lastScene != scene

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
            load(into: webView, coordinator: context.coordinator, playsIntro: playsIntro)
        } else {
            webView.prepareInlineScrolling()
            webView.syncTypographyToViewport()
        }
    }

    static func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: RecipePreviewWebView,
        context: Context
    ) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    private var shownDiff: RecipeEditPendingDiff? {
        pendingDiff?.hasChanges == true ? pendingDiff : nil
    }

    //* consumes the pending intro only once streaming is done, and plays it only on an active settled sheet
    private func consumeIntro() -> Bool {
        guard scene != .hidden, let onConsumeSceneIntro, onConsumeSceneIntro() else {
            return false
        }
        return scene == .settled && shownDiff == nil
    }

    private func load(into webView: RecipePreviewWebView, coordinator: Coordinator, playsIntro: Bool) {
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

        let effectiveInteractive = shownDiff == nil && isInteractive
        let effectiveScene = playsIntro ? .intro : scene
        let bodyHTML: String
        let fullHTML: () -> String
        if let shownDiff {
            bodyHTML = RecipeMarkdownDiffRenderer.body(
                pendingDiff: shownDiff,
                framework: framework,
                isReviewEnabled: isReviewEnabled,
                showsScene: scene != .off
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
                scene: effectiveScene
            )
            fullHTML = {
                RecipeMarkdownDocument.html(
                    markdown: markdown,
                    framework: framework,
                    isInteractive: isInteractive,
                    scroll: scroll,
                    scene: effectiveScene
                )
            }
        }

        let needsEditScript = shownDiff == nil
        let canPatchInPlace = coordinator.loadedFramework == framework
            && (!effectiveInteractive || coordinator.loadedIncludesEditScript)
        if canPatchInPlace,
           let patchScript = RecipeMarkdownDocument.updateBodyJavaScript(
               bodyHTML: bodyHTML,
               isInteractive: effectiveInteractive,
               scroll: scroll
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

        coordinator.loadedFramework = framework
        coordinator.loadedIncludesEditScript = needsEditScript
        coordinator.isDocumentLoaded = false
        coordinator.pendingDOMPatch = nil
        webView.loadHTMLString(fullHTML(), baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var lastMarkdown: String?
        var lastFramework: RecipeFramework?
        var loadedFramework: RecipeFramework?
        var loadedIncludesEditScript = false
        var isDocumentLoaded = false
        var pendingDOMPatch: (script: String, fallbackHTML: () -> String, fallbackIncludesEditScript: Bool)?
        var lastIsInteractive = true
        var lastIsReviewEnabled = true
        var lastPendingDiff: RecipeEditPendingDiff?
        var scrollOffset: Double = 0
        var lastRecipeEditReviewUndoRevision: Int?
        var lastScene: RecipeSceneMode?
        weak var webView: RecipePreviewWebView?
        var onMarkdownChange: ((String) -> Void)?
        var onAcceptPendingChange: ((UUID) -> Void)?
        var onDenyPendingChange: ((UUID) -> Void)?

        init(
            onMarkdownChange: ((String) -> Void)?,
            onAcceptPendingChange: ((UUID) -> Void)?,
            onDenyPendingChange: ((UUID) -> Void)?
        ) {
            self.onMarkdownChange = onMarkdownChange
            self.onAcceptPendingChange = onAcceptPendingChange
            self.onDenyPendingChange = onDenyPendingChange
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
                guard !applied else { return }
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
            preview.syncTypographyToViewport()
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
            }
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            switch message.name {
            case "markdownChange":
                guard let payload = message.body as? String else {
                    return
                }

                lastMarkdown = payload
                onMarkdownChange?(payload)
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

/// WKWebView that scrolls recipe pages inside the paper frame with viewport-aware type.
final class RecipePreviewWebView: WKWebView {
    private static let typographyReferenceWidth: CGFloat = 320
    private static let minimumRootFontPoints: CGFloat = 9
    private static let maximumRootFontPoints: CGFloat = 11
    private static let baseRootFontPoints: CGFloat = 10

    weak var recipeEditUndoManager: UndoManager?

    override var undoManager: UndoManager? {
        recipeEditUndoManager ?? super.undoManager
    }

    init(messageHandler: WKScriptMessageHandler) {
        let configuration = WKWebViewConfiguration()
        configuration.suppressesIncrementalRendering = false
        configuration.userContentController.add(messageHandler, name: "markdownChange")
        configuration.userContentController.add(messageHandler, name: "scrollChange")
        configuration.userContentController.add(messageHandler, name: "acceptChange")
        configuration.userContentController.add(messageHandler, name: "denyChange")
        super.init(frame: .zero, configuration: configuration)
        configure()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleRecipeEditUndoKeyEquivalent(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    @discardableResult
    private func performRecipeEditUndo() -> Bool {
        guard let recipeEditUndoManager, recipeEditUndoManager.canUndo else {
            return false
        }
        recipeEditUndoManager.undo()
        return true
    }

    @discardableResult
    private func performRecipeEditRedo() -> Bool {
        guard let recipeEditUndoManager, recipeEditUndoManager.canRedo else {
            return false
        }
        recipeEditUndoManager.redo()
        return true
    }

    private func handleRecipeEditUndoKeyEquivalent(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command),
              event.charactersIgnoringModifiers?.lowercased() == "z" else {
            return false
        }

        if event.modifierFlags.contains(.shift) {
            return performRecipeEditRedo()
        }
        return performRecipeEditUndo()
    }

    override func layout() {
        super.layout()
        prepareInlineScrolling()
        syncTypographyToViewport()
    }

    func prepareInlineScrolling() {
        configureContentScrollViewIfNeeded()
    }

    func syncTypographyToViewport() {
        guard bounds.width > 1 else { return }

        let widthScale = bounds.width / Self.typographyReferenceWidth
        let clampedScale = min(max(widthScale, Self.minimumRootFontPoints / Self.baseRootFontPoints), Self.maximumRootFontPoints / Self.baseRootFontPoints)
        let rootFontPoints = Self.baseRootFontPoints * clampedScale
        let script = "document.documentElement.style.fontSize = '\(rootFontPoints)pt';"

        evaluateJavaScript(script, completionHandler: nil)
    }

    private func configure() {
        setValue(false, forKey: "drawsBackground")
        configureContentScrollViewIfNeeded()
    }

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
}
