//
//  RecipeMarkdownHeadings.swift
//  claudia-cooks
//

import Foundation

//* sets the recipe page's title, sections and calories in the bundled Fraunces
enum RecipeMarkdownHeadings {
    static let stylesheet: String = {
        let file = Bundle.main.url(forResource: "Fraunces", withExtension: "ttf").flatMap { try? Data(contentsOf: $0) }
        let face = file.map {
            """
            @font-face {
                font-family: Fraunces;
                src: url(data:font/ttf;base64,\($0.base64EncodedString())) format("truetype");
                font-weight: 100 900;
                font-display: block;
            }
            """
        } ?? ""
        return face + """

            html:not(.has-system-headings) :is(h1.recipe-title, h2, h3, .macro-energy b) {
                font-family: Fraunces, ui-serif, serif;
                font-variation-settings: "SOFT" 50, "WONK" 1;
                letter-spacing: -.02em;
            }
            """
    }()

    //* one heading in a script Fraunces lacks puts them all in the system font
    static let script = #"""
        (function() {
            var content = document.getElementById('claudia-content');
            var other = /[\p{Script=Cyrillic}\p{Script=Greek}\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}\p{Script=Thai}\p{Script=Devanagari}\p{Script=Arabic}\p{Script=Hebrew}]/u;
            function choose() {
                var text = Array.from(content.querySelectorAll('h1, h2, h3')).map(function(heading) { return heading.textContent; }).join(' ');
                document.documentElement.classList.toggle('has-system-headings', other.test(text));
            }
            choose();
            new MutationObserver(choose).observe(content, { childList: true, characterData: true, subtree: true });
        })();
        """#
}
