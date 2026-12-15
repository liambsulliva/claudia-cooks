//
//  RecipeMarkdownScene.swift
//  claudia-cooks
//

import AppKit

enum RecipeSceneMode: String, Equatable, Sendable {
    case off
    //* keeps the scene's room on the page while a recipe streams in
    case hidden
    case settled
}

//* the animated scene under a recipe's summary, as inline HTML, CSS and script with no outside asset
enum RecipeMarkdownScene {
    //* layersMarkdown is the Layers line's body as the markdown holds it, which typing on the paper writes back
    static func html(
        parts: [RecipeScenePart],
        framework: RecipeFramework,
        mode: RecipeSceneMode,
        layersMarkdown: String?,
        listIndexes: [Int]? = nil,
        ingredients: [GeneratedIngredient] = []
    ) -> String {
        let line = layersMarkdown.map { " data-layers=\"\(MarkdownToHTML.escapeHTML($0))\"" } ?? ""
        if mode == .hidden {
            return "<div class=\"scene\" data-mode=\"hidden\"\(line) contenteditable=\"false\"></div>"
        }
        if mode == .off || parts.isEmpty {
            return layersMarkdown == nil ? "" : "<div class=\"scene\"\(line) hidden></div>"
        }

        let pieces = parts.map { part -> String in
            let name = MarkdownToHTML.escapeHTML(part.name)
            var attributes = " data-name=\"\(name)\""
            if let index = part.ingredientIndex {
                let listIndex = listIndexes.map { $0.indices.contains(index) ? $0[index] : -1 } ?? index
                if listIndex >= 0 {
                    attributes += " data-line=\"\(listIndex)\""
                }
            }
            if let category = part.category {
                attributes += " data-category=\"\(category.rawValue)\""
            }
            var asset = IngredientIcon.name(for: part.name)
            if asset == IngredientIcon.placeholder, let index = part.ingredientIndex, ingredients.indices.contains(index) {
                asset = IngredientIcon.name(for: ingredients[index].name)
            }
            return "<button\(attributes) type=\"button\" aria-label=\"\(name)\">\(ingredientIcon(asset))</button>"
        }
        return "<div class=\"scene\" data-scene=\"\(framework.rawValue)\" data-mode=\"settled\""
            + "\(line) contenteditable=\"false\" role=\"group\" aria-label=\"Ingredients\">"
            + "<svg class=\"scene-art\" viewBox=\"0 0 420 140\" preserveAspectRatio=\"none\" aria-hidden=\"true\">"
            + vessel(framework) + "</svg>" + pieces.joined()
            + "<span class=\"scene-label\" aria-hidden=\"true\"></span></div>"
    }

    private static func vessel(_ framework: RecipeFramework) -> String {
        switch framework {
        case .handhelds:
            return #"<path d="M24 54A186 28 0 0 1 396 54Z M24 100A186 25 0 0 0 396 100Z"/>"#
        case .bowls:
            return #"<path d="M20 56A190 62 0 0 0 400 56 M14 56H406 M193 122H227"/>"#
        case .soups:
            return pot(top: 30, radius: 12, level: 72)
        case .sautes:
            return #"<path d="M14 100L21 116Q23 122 29 122H335Q341 122 343 116L350 100"/>"#
                + #"<path stroke-width="5" d="M356 103L406 97"/>"#
        case .braises:
            return pot(top: 64, radius: 14, level: 65)
                + #"<g class="lid"><path d="M20 61Q210 43 400 61Z"/><rect x="201" y="46" width="18" height="6" rx="3"/></g>"#
        case .bakes:
            return #"<rect x="12" y="8" width="396" height="124" rx="15"/>"#
                + #"<rect x="19" y="15" width="382" height="110" rx="9" fill="none" stroke-opacity=".26" stroke-width="1"/>"#
        }
    }

    private static func pot(top: Int, radius: Int, level: Int) -> String {
        let sides = "V\(122 - radius)Q25 122 \(25 + radius) 122H\(395 - radius)Q395 122 395 \(122 - radius)"
        return #"<path class="broth" d="M25 \#(level)\#(sides)V\#(level)Z"/>"#
            + #"<path d="M25 \#(top)\#(sides)V\#(top) M20 \#(top)H400 M16 \#(top + 14)h9 M395 \#(top + 14)h9"/>"#
    }

    private static var icons: [String: String] = [:]

    private static func ingredientIcon(_ asset: String) -> String {
        if let cached = icons[asset] { return cached }
        guard let image = NSImage(named: asset), image.size.width > 0, image.size.height > 0 else { return "" }
        let scale = 96 / max(image.size.width, image.size.height)
        let width = max(1, Int((image.size.width * scale).rounded()))
        let height = max(1, Int((image.size.height * scale).rounded()))
        guard let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                  bytesPerRow: 0, bitsPerPixel: 0
              ),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return "" }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return "" }
        let html = #"<img alt="" draggable="false" src="data:image/png;base64,\#(png.base64EncodedString())">"#
        icons[asset] = html
        return html
    }

    static let stylesheet = #"""
        .scene {
            --ink: #1d1d1f;
            position: relative;
            height: 140px;
            margin: 8px 0 12px;
            cursor: default;
            -webkit-user-select: none;
            user-select: none;
        }
        .scene[data-mode="hidden"] { visibility: hidden; }
        .scene svg {
            display: block;
            width: 100%;
            height: 100%;
            pointer-events: none;
            fill: rgba(29, 29, 31, .045);
            stroke: var(--ink);
            stroke-width: 1.5;
            stroke-linecap: round;
            stroke-linejoin: round;
        }
        .scene-art, .scene button, .scene-label { position: absolute; }
        .scene-art :is(path, rect) { vector-effect: non-scaling-stroke; }
        .scene .lid { fill: white; }
        .scene .broth {
            fill: color-mix(in srgb, var(--accent) 18%, transparent);
            stroke: color-mix(in srgb, var(--accent) 85%, transparent);
        }
        .scene button {
            appearance: none;
            border: 0;
            padding: 0;
            margin: 0;
            background: transparent;
            cursor: pointer;
        }
        .scene button:empty { background: var(--ink); border-radius: 50%; }
        .scene button:focus-visible { outline: 2px solid var(--ink); outline-offset: 1px; }
        .scene button img {
            position: absolute;
            width: var(--size);
            height: var(--size);
            inset: 0;
            margin: auto;
            pointer-events: none;
            object-fit: contain;
        }
        .scene button img, .scene .lid { transition: translate .22s cubic-bezier(.3,.7,.2,1); }
        .scene-label {
            pointer-events: none;
            top: 2px;
            width: max-content;
            max-width: calc(100% - 4px);
            overflow: hidden;
            padding: 0 4px;
            border-radius: 4px;
            box-shadow: 0 0 0 .5px rgba(29, 29, 31, .14);
            background: white;
            color: var(--ink);
            font: 500 12px/18px -apple-system, sans-serif;
            text-overflow: ellipsis;
            white-space: nowrap;
            opacity: 0;
            transition: opacity .14s ease;
        }
        .scene-label.is-on { opacity: 1; }
        .scene ~ ul li, .scene ~ ol li {
            border-radius: 3px;
            transition: background-color .18s ease, box-shadow .18s ease;
        }
        li.scene-lit {
            background-color: #f1efe7;
            box-shadow: 0 0 0 2px #f1efe7;
        }
        @media (prefers-reduced-motion: reduce) {
            .scene button img, .scene .lid { translate: none !important; }
            .scene button img, .scene .lid, .scene-label, .scene ~ ul li, .scene ~ ol li { transition: none; }
        }
        """#

    static let script = #"""
        (function() {
            const scene = document.querySelector('.scene[data-scene]');
            if (!scene) return;

            const pieces = Array.from(scene.querySelectorAll('button'));
            const label = scene.querySelector('.scene-label');
            const lid = scene.querySelector('.lid');
            const kind = scene.dataset.scene;
            const n = pieces.length;
            let list = scene.nextElementSibling;
            while (list && !list.matches('ul, ol')) list = list.nextElementSibling;
            let lit, hovered, focused, W;

            function place(piece, x, y, w, h) {
                Object.assign(piece.style, {
                    left: x + 'px', top: y + 'px', width: w + 'px', height: h + 'px'
                });
            }

            function spread() {
                //* left and right edges in the drawing, then the centre and height of the ingredient rows
                const [left, right, cy, height] = {
                    handhelds: [25, 395, 77, 42],
                    bowls: [55, 365, 78, 40],
                    soups: [39, 381, 96, 46],
                    sautes: [28, 336, 99, 44],
                    braises: [39, 381, 93, 52],
                    bakes: [27, 393, 70, 92]
                }[kind];
                const width = W * (right - left) / 420;
                const idealRows = Math.round(Math.sqrt(n * height / width));
                const rows = kind === 'handhelds' ? 1 : Math.min(n, 3, Math.max(Math.ceil(n / 7), idealRows));
                let index = 0;
                for (let row = 0; row < rows; row++) {
                    const count = Math.ceil((n - index) / (rows - row));
                    const inset = kind === 'bowls' && row > 0 ? .08 : 0;
                    const cell = width * (1 - 2 * inset) / count;
                    const h = height / rows;
                    for (let col = 0; col < count; col++) {
                        const x = W * left / 420 + width * inset + cell * col;
                        const y = cy - height / 2 + row * h;
                        const size = Math.max(1, Math.floor(Math.min(cell, h, 44)));
                        const piece = pieces[index++];
                        place(piece, Math.round(x + (cell - size) / 2), Math.round(y + (h - size) / 2), size, size);
                        piece.style.setProperty('--size', Math.max(1, size - 2 * Math.round(size * .14)) + 'px');
                    }
                }
            }

            function highlight() {
                const active = hovered || focused;
                if (lit) lit.classList.remove('scene-lit');
                lit = active && list && list.children[active.dataset.line];
                if (lit) lit.classList.add('scene-lit');
                label.classList.toggle('is-on', !!active);
                label.textContent = active ? active.dataset.name : '';
                if (!active) label.style.left = '';
                const index = pieces.indexOf(active);
                if (active) {
                    const centre = active.offsetLeft + active.offsetWidth / 2;
                    const width = Math.ceil(label.getBoundingClientRect().width);
                    label.style.left = Math.max(2, Math.min(W - width - 2, centre - width / 2)) + 'px';
                }
                const move = active && !window.matchMedia('(prefers-reduced-motion: reduce)').matches;
                if (lid) lid.style.translate = move ? '0 -3px' : '';
                pieces.forEach((piece, i) => {
                    const neighbor = move && Math.abs(i - index) === 1;
                    if (piece.firstElementChild) piece.firstElementChild.style.translate = neighbor ? '0 -4px' : '';
                });
            }

            pieces.forEach(piece => {
                piece.addEventListener('mouseenter', () => { hovered = piece; highlight(); });
                piece.addEventListener('mouseleave', () => { hovered = null; highlight(); });
                piece.addEventListener('focus', () => { focused = piece; highlight(); });
                piece.addEventListener('blur', () => { focused = null; highlight(); });
                piece.addEventListener('mousedown', event => event.preventDefault());
                piece.addEventListener('click', () => {
                    const payload = { name: piece.dataset.name };
                    if (piece.dataset.category) payload.category = piece.dataset.category;
                    window.webkit?.messageHandlers?.inspectIngredient?.postMessage(payload);
                });
            });

            function layout() {
                const width = Math.floor(scene.getBoundingClientRect().width);
                if (width === W || width <= 0) return;
                W = width;
                spread();
                if (hovered || focused) highlight();
            }
            layout();
            new ResizeObserver(layout).observe(scene);
        })();
        """#
}
