//
//  RecipeMarkdownScene.swift
//  claudia-cooks
//

import Foundation

enum RecipeSceneMode: String, Equatable, Sendable {
    case off
    //* keeps the scene's room on the page while a recipe streams in
    case hidden
    case settled
    case intro
}

//* the animated scene under a recipe's summary, as inline HTML, CSS and script with no outside asset
enum RecipeMarkdownScene {
    //* the one switch for the intro, where false opens every scene settled and makes a click do nothing
    static let playsIntro = true

    //* layersMarkdown is the Layers line's body as the markdown holds it, which typing on the paper writes back
    static func html(
        parts: [RecipeScenePart],
        framework: RecipeFramework,
        mode: RecipeSceneMode,
        layersMarkdown: String?,
        listIndexes: [Int]? = nil
    ) -> String {
        let line = layersMarkdown.map { " data-layers=\"\(MarkdownToHTML.escapeHTML($0))\"" } ?? ""
        if mode == .hidden {
            return "<div class=\"scene\" data-mode=\"hidden\"\(line) contenteditable=\"false\"></div>"
        }
        if mode == .off || parts.isEmpty {
            return layersMarkdown == nil ? "" : "<div class=\"scene\"\(line) hidden></div>"
        }

        let pieces = parts.map { part -> String in
            var attributes = " data-name=\"\(MarkdownToHTML.escapeHTML(part.name))\""
            if let index = part.ingredientIndex {
                let listIndex = listIndexes.map { $0.indices.contains(index) ? $0[index] : -1 } ?? index
                if listIndex >= 0 {
                    attributes += " data-line=\"\(listIndex)\""
                }
            }
            if let category = part.category {
                attributes += " data-category=\"\(category.rawValue)\" style=\"--piece: \(category.htmlAccentHex)\""
            }
            return "<i\(attributes)></i>"
        }
        let names = MarkdownToHTML.escapeHTML(parts.map(\.name).joined(separator: ", "))
        let plays = playsIntro && mode == .intro
        let replay = playsIntro ? " data-replay=\"true\"" : ""

        return "<div class=\"scene\" data-scene=\"\(framework.rawValue)\" data-mode=\"\(plays ? "intro" : "settled")\""
            + "\(replay)\(line) contenteditable=\"false\" role=\"img\" aria-label=\"\(names)\">\(pieces.joined())</div>"
    }

    static let stylesheet = #"""
        .scene {
            position: relative;
            height: 140px;
            margin: 8px 0 12px;
            cursor: default;
            -webkit-user-select: none;
            user-select: none;
        }
        .scene[hidden] { display: none; }
        .scene[data-mode="hidden"] { visibility: hidden; }
        .scene i, .scene-board, .scene-art, .scene-liquid, .scene-label {
            position: absolute;
            left: 0;
            top: 0;
        }
        .scene i {
            display: block;
            background: var(--piece, #b9b9be);
        }
        .scene-board {
            height: 4px;
            border-radius: 2px;
            background: rgba(29, 29, 31, .16);
        }
        .scene.is-live i, .scene.is-live .scene-board, .scene.is-live .scene-top {
            transition: transform .26s cubic-bezier(.3, .7, .2, 1);
        }
        .scene-art, .scene-liquid, .scene-label { pointer-events: none; }
        .scene-art svg { display: block; overflow: visible; }
        .scene-line { fill: none; stroke: #1d1d1f; stroke-width: 1.5; stroke-linecap: round; stroke-linejoin: round; }
        .scene-handle { fill: none; stroke: #1d1d1f; stroke-width: 5; stroke-linecap: round; }
        .scene-soft { fill: none; stroke: rgba(29, 29, 31, .26); stroke-width: 1; }
        .scene-fill { fill: rgba(29, 29, 31, .045); stroke: none; }
        .scene-lid { fill: #ffffff; stroke: #1d1d1f; stroke-width: 1.5; stroke-linejoin: round; }
        .scene-liquid { overflow: hidden; }
        .scene-liquid b {
            position: absolute;
            left: 0;
            right: 0;
            bottom: 0;
            background: color-mix(in srgb, var(--accent) 18%, transparent);
            border-top: 1.5px solid color-mix(in srgb, var(--accent) 85%, transparent);
        }
        .scene-label {
            overflow: hidden;
            padding: 0 4px;
            border-radius: 4px;
            background: #ffffff;
            box-shadow: 0 0 0 0.5px rgba(29, 29, 31, .14);
            color: #1d1d1f;
            font-size: 11px;
            font-weight: 600;
            line-height: 16px;
            text-overflow: ellipsis;
            white-space: nowrap;
            opacity: 0;
            transition: opacity .16s ease;
        }
        .scene-label.is-on { opacity: 1; }
        .scene ~ ul li, .scene ~ ol li {
            border-radius: 3px;
            transition: background-color .18s ease, box-shadow .18s ease;
        }
        li.scene-lit {
            background-color: color-mix(in srgb, var(--lit) 20%, transparent);
            box-shadow: 0 0 0 3px color-mix(in srgb, var(--lit) 20%, transparent);
        }
        @media (prefers-reduced-motion: reduce) {
            .scene.is-live i, .scene.is-live .scene-board, .scene.is-live .scene-top, .scene-label, .scene ~ ul li, .scene ~ ol li { transition: none; }
        }
        """#

    static let script = #"""
        (function() {
            var scene = document.querySelector('.scene[data-scene]');
            if (!scene || !scene.querySelector('i')) {
                return;
            }

            var H = 140;
            var W = 0;
            var kind = scene.dataset.scene;
            function reduced() {
                return !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
            }
            var squares = { protein: 1, dairy: 1, enhancers: 1 };
            var pills = { carbs: 1, fats: 1, liquids: 1 };
            var pieces = Array.prototype.map.call(scene.querySelectorAll('i'), function(el) {
                var category = el.dataset.category;
                return { el: el, shape: squares[category] ? 'square' : pills[category] ? 'pill' : 'round', x: 0, y: 0, w: 0, h: 0 };
            });
            var n = pieces.length;
            var running = [];
            var playing = false;
            var playTimer;
            var art = {};

            function make(tag, className, first) {
                var el = document.createElement(tag);
                el.className = className;
                el.setAttribute('aria-hidden', 'true');
                scene.insertBefore(el, first ? scene.firstChild : null);
                return el;
            }

            var back = make('div', 'scene-art', true);
            var board = kind === 'handhelds' ? make('div', 'scene-board') : null;
            var liquid = kind === 'soups' || kind === 'braises' ? make('div', 'scene-liquid') : null;
            var front = make('div', 'scene-art');
            var lid = kind === 'braises' ? make('div', 'scene-art') : null;
            var label = make('span', 'scene-label');
            if (liquid) {
                liquid.appendChild(document.createElement('b'));
            }

            function clamp(value, low, high) {
                return Math.min(Math.max(value, low), high);
            }

            function at(x, y) {
                return 'translate(' + x.toFixed(2) + 'px, ' + y.toFixed(2) + 'px)';
            }

            function svg(inner) {
                return '<svg width="' + W + '" height="' + H + '" viewBox="0 0 ' + W + ' ' + H + '">' + inner + '</svg>';
            }

            function path(className, d) {
                return '<path class="' + className + '" d="' + d + '"/>';
            }

            function size(piece, d, round) {
                var shape = round ? 'round' : piece.shape;
                piece.w = shape === 'pill' ? d * 1.14 : shape === 'square' ? d * 0.9 : d;
                piece.h = shape === 'pill' ? d * 0.72 : shape === 'square' ? d * 0.9 : d;
                piece.radius = shape === 'square' ? piece.w * 0.24 : piece.h / 2;
            }

            // fills rows from the bottom up, each centred on the vessel, with the room a row has given by roomAt
            function heap(centre, bottom, d, gap, round, roomAt) {
                var placed = 0;
                for (var row = 0; placed < n; row++) {
                    var y = bottom - d / 2 - row * (d + gap) * 0.9;
                    var room = roomAt(y, row);
                    var count = clamp(Math.floor((room + gap) / (d + gap)), 1, n - placed);
                    for (var j = 0; j < count; j++) {
                        var piece = pieces[placed + j];
                        size(piece, d, round);
                        piece.x = centre + (j - (count - 1) / 2) * (d + gap) - piece.w / 2;
                        piece.y = y - piece.h / 2;
                    }
                    placed += count;
                }
            }

            // a vessel seen from the side, open at the top, with rounded bottom corners
            function vessel(x0, x1, top, bottom, r) {
                return 'M' + x0 + ' ' + top + 'V' + (bottom - r) + 'Q' + x0 + ' ' + bottom + ' ' + (x0 + r) + ' ' + bottom
                    + 'H' + (x1 - r) + 'Q' + x1 + ' ' + bottom + ' ' + x1 + ' ' + (bottom - r) + 'V' + top;
            }

            function pot(width, top, r, level) {
                var x0 = Math.round(W / 2 - width / 2);
                var x1 = x0 + width;
                var bottom = 122;
                var body = vessel(x0, x1, top, bottom, r);
                art.back = path('scene-fill', body + 'Z');
                art.front = path('scene-line', body)
                    + path('scene-line', 'M' + (x0 - 5) + ' ' + top + 'H' + (x1 + 5))
                    + path('scene-line', 'M' + x0 + ' ' + (top + 14) + 'h-9M' + x1 + ' ' + (top + 14) + 'h9');
                art.liquid = { x: x0 + 1, y: top + 1, w: width - 2, h: bottom - top - 2, r: r - 1, level: bottom - level - 1 };
                return { x0: x0, x1: x1, bottom: bottom };
            }

            var scenes = {
                handhelds: function() {
                    var width = clamp(W * 0.36, 72, 116);
                    var gap = n > 12 ? 1 : 2;
                    var h = clamp((104 - gap * (n - 1)) / n, 3.5, 14);
                    var bottom = 120;
                    var insets = [0.1, 0.03, 0.15, 0.06, 0.12];
                    pieces.forEach(function(piece, index) {
                        var outer = index === 0 || index === n - 1;
                        piece.w = width * (outer ? 1 : 1 - insets[index % insets.length]);
                        piece.h = h;
                        piece.radius = Math.min(4, h / 2);
                        piece.x = W / 2 - piece.w / 2;
                        piece.y = bottom - (index + 1) * h - index * gap;
                    });
                    art.board = { x: W / 2 - width * 0.64, y: bottom + 3, w: width * 1.28 };
                },
                bowls: function() {
                    var r = Math.min(62, W * 0.3);
                    var bottom = 118;
                    var cy = bottom - r;
                    var d = clamp(Math.sqrt(4300 * r / 62 / n), 11, 24);
                    var inner = r - d / 2 - 3;
                    heap(W / 2, bottom - 3, d, 2, true, function(y) {
                        var below = y - cy;
                        if (below <= 0) {
                            return Math.max(0, 2 * inner + 2.2 * below);
                        }
                        return 2 * Math.sqrt(Math.max(0, inner * inner - below * below));
                    });
                    var x0 = W / 2 - r;
                    var x1 = W / 2 + r;
                    var bowl = 'M' + x0 + ' ' + cy + 'A' + r + ' ' + r + ' 0 0 0 ' + x1 + ' ' + cy;
                    art.back = path('scene-fill', bowl + 'Z');
                    art.front = path('scene-line', bowl)
                        + path('scene-line', 'M' + (x0 - 6) + ' ' + cy + 'H' + (x1 + 6))
                        + path('scene-line', 'M' + (W / 2 - 17) + ' ' + (bottom + 4) + 'h34');
                },
                soups: function() {
                    var width = Math.round(Math.min(118, W * 0.44));
                    var shape = pot(width, 30, 12, 72);
                    var d = clamp(Math.sqrt(0.62 * (width - 12) * 62 / n), 9, 20);
                    heap(W / 2, shape.bottom - 5, d, 4, false, function(y, row) {
                        return width - 14 - (row % 2) * (d + 4);
                    });
                },
                sautes: function() {
                    var width = Math.round(Math.min(150, W * 0.5));
                    var x0 = Math.round(W / 2 - width / 2 - 16);
                    var x1 = x0 + width;
                    var top = 100;
                    var bottom = 122;
                    var d = clamp(Math.sqrt(0.5 * (width - 30) * 46 / n), 9, 18);
                    heap((x0 + x1) / 2, bottom - 4, d, 3, false, function(y, row) {
                        return width - 30 - row * (d + 3);
                    });
                    var pan = 'M' + x0 + ' ' + top + 'L' + (x0 + 7) + ' ' + (bottom - 6) + 'Q' + (x0 + 9) + ' ' + bottom + ' ' + (x0 + 15) + ' ' + bottom
                        + 'H' + (x1 - 15) + 'Q' + (x1 - 9) + ' ' + bottom + ' ' + (x1 - 7) + ' ' + (bottom - 6) + 'L' + x1 + ' ' + top;
                    art.back = path('scene-fill', pan + 'Z');
                    art.front = path('scene-line', pan)
                        + path('scene-handle', 'M' + (x1 + 6) + ' ' + (top + 3) + 'L' + (x1 + 50) + ' ' + (top - 3));
                    art.pivot = (x1 + 50) + 'px ' + (top - 3) + 'px';
                },
                braises: function() {
                    var width = Math.round(Math.min(176, W * 0.62));
                    var top = 64;
                    var shape = pot(width, top, 14, 44);
                    var d = clamp(Math.sqrt(0.62 * (width - 14) * 38 / n), 9, 17);
                    heap(W / 2, shape.bottom - 5, d, 4, false, function(y, row) {
                        return width - 16 - (row % 2) * (d + 4);
                    });
                    var x0 = shape.x0 - 5;
                    var x1 = shape.x1 + 5;
                    art.rim = top;
                    art.lid = path('scene-lid', 'M' + x0 + ' ' + (top - 3) + 'Q' + (W / 2) + ' ' + (top - 21) + ' ' + x1 + ' ' + (top - 3) + 'Z')
                        + '<rect class="scene-lid" x="' + (W / 2 - 9) + '" y="' + (top - 18) + '" width="18" height="6" rx="3"/>';
                },
                bakes: function() {
                    var width = Math.round(Math.min(W - 24, 236));
                    var height = 124;
                    var x0 = Math.round(W / 2 - width / 2);
                    var top = (H - height) / 2;
                    var gap = 8;
                    var columns = clamp(Math.ceil(Math.sqrt(n * (width - 32) / (height - 32))), 1, n);
                    var rows = Math.ceil(n / columns);
                    var cell = Math.min((width - 32 - gap * (columns - 1)) / columns, (height - 30 - gap * (rows - 1)) / (rows + 1), 24);
                    var gridTop = H / 2 - (rows * cell + (rows - 1) * gap) / 2;
                    pieces.forEach(function(piece, index) {
                        var row = Math.floor(index / columns);
                        var inRow = row === rows - 1 ? n - row * columns : columns;
                        piece.w = piece.h = cell;
                        piece.radius = cell * 0.22;
                        piece.x = W / 2 + (index % columns - (inRow - 1) / 2) * (cell + gap) - cell / 2;
                        piece.y = gridTop + row * (cell + gap);
                    });
                    art.back = '<rect class="scene-fill" x="' + x0 + '" y="' + top + '" width="' + width + '" height="' + height + '" rx="15"/>';
                    art.front = '<rect class="scene-line" x="' + x0 + '" y="' + top + '" width="' + width + '" height="' + height + '" rx="15"/>'
                        + '<rect class="scene-soft" x="' + (x0 + 7) + '" y="' + (top + 7) + '" width="' + (width - 14) + '" height="' + (height - 14) + '" rx="9"/>';
                }
            };

            function settle() {
                pieces.forEach(function(piece) {
                    piece.el.style.transform = at(piece.x, piece.y);
                });
                if (board) {
                    board.style.transform = at(art.board.x, art.board.y);
                }
                if (lid) {
                    lid.style.transform = '';
                }
            }

            function layout() {
                W = scene.clientWidth;
                art = {};
                (scenes[kind] || scenes.bowls)();
                pieces.forEach(function(piece) {
                    piece.el.style.width = piece.w.toFixed(2) + 'px';
                    piece.el.style.height = piece.h.toFixed(2) + 'px';
                    piece.el.style.borderRadius = piece.radius.toFixed(2) + 'px';
                });
                back.innerHTML = art.back ? svg(art.back) : '';
                front.innerHTML = art.front ? svg(art.front) : '';
                back.style.transformOrigin = front.style.transformOrigin = art.pivot || '';
                if (board) {
                    board.style.width = art.board.w + 'px';
                }
                if (lid) {
                    lid.innerHTML = svg(art.lid);
                    lid.classList.add('scene-top');
                }
                if (liquid) {
                    liquid.style.cssText = 'transform:' + at(art.liquid.x, art.liquid.y) + ';width:' + art.liquid.w + 'px;height:' + art.liquid.h
                        + 'px;border-radius:0 0 ' + art.liquid.r + 'px ' + art.liquid.r + 'px';
                    liquid.firstChild.style.height = art.liquid.level + 'px';
                }
                settle();
            }

            var items = (function() {
                var list = scene.nextElementSibling;
                while (list && list.tagName !== 'UL' && list.tagName !== 'OL') {
                    list = list.nextElementSibling;
                }
                return list ? list.children : [];
            })();
            var lit;

            function light(piece) {
                if (lit) {
                    lit.classList.remove('scene-lit');
                }
                lit = piece && piece.el.dataset.line !== undefined ? items[piece.el.dataset.line] : null;
                if (lit) {
                    lit.style.setProperty('--lit', piece.el.style.getPropertyValue('--piece') || '#b9b9be');
                    lit.classList.add('scene-lit');
                }
            }

            // lifts the pieces the label would cover, and every row beyond them, by one amount, so nothing ever collides
            function part(hovered, box) {
                var middle = hovered.y + hovered.h / 2;
                var way = kind === 'bakes' && middle > H / 2 + 1 ? 1 : -1;
                var shift = 0;
                pieces.forEach(function(piece) {
                    var centre = piece.y + piece.h / 2;
                    var beside = piece !== hovered && (centre - middle) * way > -1
                        && piece.x < box.x + box.w + 3 && piece.x + piece.w > box.x - 3;
                    var need = way < 0 ? piece.y + piece.h + 3 - box.y : box.y + box.h + 3 - piece.y;
                    if (beside && need > 0 && need < piece.h + box.h + 6) {
                        shift = Math.max(shift, need);
                    }
                });

                var reach = H;
                pieces.forEach(function(piece) {
                    var centre = piece.y + piece.h / 2;
                    var beyond = (centre - middle) * way > 1;
                    var covered = piece !== hovered && (centre - middle) * way > -1
                        && piece.x < box.x + box.w + 3 && piece.x + piece.w > box.x - 3;
                    var moves = shift > 0 && (beyond || covered);
                    piece.el.style.transform = at(piece.x, piece.y + (moves ? way * shift : 0));
                    if (moves) {
                        reach = Math.min(reach, piece.y - shift);
                    }
                });
                if (lid) {
                    lid.style.transform = at(0, Math.min(0, reach - art.rim - 3));
                }
            }

            function hover(piece) {
                if (playing) {
                    return;
                }
                var index = pieces.indexOf(piece);
                var gap = kind === 'handhelds' ? 10 : 7;
                var right = W - (piece.x + piece.w + gap) - 2;
                var left = piece.x - gap - 2;
                label.textContent = piece.el.dataset.name;
                label.style.maxWidth = '';
                var onRight = label.offsetWidth <= right || right >= left - 2;
                label.style.maxWidth = Math.max(onRight ? right : left, 24) + 'px';
                var box = { w: label.offsetWidth, h: 16 };
                box.x = onRight ? piece.x + piece.w + gap : piece.x - gap - box.w;
                box.y = piece.y + piece.h / 2 - box.h / 2;
                label.style.transform = at(box.x, box.y);
                label.classList.add('is-on');
                light(piece);

                if (reduced()) {
                    return;
                }
                if (kind !== 'handhelds') {
                    part(piece, box);
                    return;
                }
                var lift = Math.max(4, (box.h - piece.h) / 2 + 3);
                pieces.forEach(function(other, position) {
                    var shift = position === index ? 0 : position > index ? -lift : lift;
                    other.el.style.transform = at(other.x, other.y + shift);
                });
                board.style.transform = at(art.board.x, art.board.y + (index > 0 ? lift : 0));
            }

            function unhover() {
                label.classList.remove('is-on');
                light(null);
                settle();
            }

            function run(el, frames, options) {
                options.fill = 'backwards';
                running.push(el.animate(frames, options));
            }

            function stop() {
                running.forEach(function(animation) {
                    animation.cancel();
                });
                running = [];
                playing = false;
                window.clearTimeout(playTimer);
            }

            function intro() {
                if (reduced() || !scene.dataset.replay || !scene.animate) {
                    return;
                }
                stop();
                unhover();
                playing = true;

                var step = Math.min(90, 720 / n);
                var fall = 440;
                var landed = (n - 1) * step + fall;
                var end = landed;
                pieces.forEach(function(piece, index) {
                    var rest = at(piece.x, piece.y);
                    if (kind === 'bakes') {
                        run(piece.el, [{ transform: at(W + 16, piece.y) }, { transform: rest }], {
                            duration: fall, delay: index * step, easing: 'cubic-bezier(.2, .8, .2, 1)'
                        });
                        return;
                    }
                    run(piece.el, [
                        { transform: at(piece.x, piece.y - 120), opacity: 0, easing: 'cubic-bezier(.5, 0, .9, .6)' },
                        { transform: at(piece.x, piece.y - 60), opacity: 1, offset: 0.4, easing: 'cubic-bezier(.4, 0, 1, 1)' },
                        { transform: rest, offset: 0.72, easing: 'ease-out' },
                        { transform: at(piece.x, piece.y - 3), offset: 0.86, easing: 'ease-in' },
                        { transform: rest }
                    ], { duration: fall, delay: index * step });
                });

                if (board) {
                    run(board, [{ opacity: 0 }, { opacity: 1 }], { duration: 200 });
                }
                if (liquid) {
                    var rise = art.liquid.level * (kind === 'soups' ? 0.62 : 0.3);
                    run(liquid.firstChild, [{ transform: 'translateY(' + rise + 'px)' }, { transform: 'none' }], {
                        duration: landed, easing: 'ease-in-out'
                    });
                }
                if (lid) {
                    run(lid, [
                        { transform: 'translateY(-34px)', opacity: 0 },
                        { opacity: 1, offset: 0.3 },
                        { transform: 'none', opacity: 1 }
                    ], { duration: 420, delay: landed + 60, easing: 'cubic-bezier(.3, .7, .2, 1)' });
                    end = landed + 480;
                }
                if (kind === 'sautes') {
                    var toss = 640;
                    pieces.forEach(function(piece, index) {
                        var rest = at(piece.x, piece.y);
                        var peak = at(piece.x - 12 - index % 3 * 7, piece.y - 40 - index % 4 * 8);
                        run(piece.el, [
                            { transform: rest + ' rotate(0deg)', easing: 'cubic-bezier(.2, .7, .5, 1)' },
                            { transform: peak + ' rotate(-170deg)', easing: 'cubic-bezier(.5, 0, .8, .4)' },
                            { transform: rest + ' rotate(-360deg)' }
                        ], { duration: toss, delay: landed + 140 });
                    });
                    [back, front].forEach(function(layer) {
                        run(layer, [
                            { transform: 'rotate(0deg)' },
                            { transform: 'rotate(-5deg)', offset: 0.28 },
                            { transform: 'rotate(0deg)' }
                        ], { duration: toss, delay: landed + 100, easing: 'ease-in-out' });
                    });
                    end = landed + 140 + toss;
                }

                playTimer = window.setTimeout(function() {
                    playing = false;
                }, end);
            }

            pieces.forEach(function(piece) {
                piece.el.addEventListener('mouseenter', function() {
                    hover(piece);
                });
                piece.el.addEventListener('mouseleave', unhover);
            });
            scene.addEventListener('mousedown', function(event) {
                event.preventDefault();
            });
            scene.addEventListener('click', intro);
            if (window.ResizeObserver) {
                new ResizeObserver(function() {
                    if (scene.clientWidth !== W) {
                        stop();
                        label.classList.remove('is-on');
                        light(null);
                        layout();
                    }
                }).observe(scene);
            }

            layout();
            // the pieces take their places before any move is animated, so a page load never slides them in
            void scene.offsetWidth;
            scene.classList.add('is-live');
            if (scene.dataset.mode === 'intro') {
                intro();
            }
        })();
        """#
}
