//
//  IngredientTranslations.swift
//  claudia-cooks
//

import Foundation

//* common foods in every language recipes are written in, so one food has one node in the graph whatever language names it
enum IngredientTranslations {
    //* the food's name in a language, or nil for English and for a food the tables lack
    static func name(for english: String, in language: RecipeGenerationLanguage) -> String? {
        guard let name = tables[language]?.names[IngredientNameKey.key(english)] else { return nil }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    //* the English food inside a written name, so "ceapă tocată fin" gives Onion, or nil when the tables know none of its words
    static func english(for written: String, in language: RecipeGenerationLanguage) -> String? {
        guard let table = tables[language] else { return nil }
        guard !unspaced.contains(language) else {
            let text = written.lowercased()
            // the food comes last in these, so a tie goes to the later one
            return table.terms.compactMap { term in text.range(of: term.text, options: .backwards).map { (term, $0.upperBound) } }
                .max { ($0.0.text.count, $0.1) < ($1.0.text.count, $1.1) }?.0.english
        }

        let words = IngredientNameKey.words(written)
        var best: (rank: [Int], english: String)?
        for term in table.terms where term.words.count <= words.count {
            for start in 0...(words.count - term.words.count) {
                let part = words[start..<(start + term.words.count)]
                let isExact = part.elementsEqual(term.words)
                guard isExact || zip(part, term.words).allSatisfy(isForm) else { continue }
                // "lapte de cocos" is longer than "lapte", and an earlier food wins a tie
                let rank = [term.words.count, isExact ? 1 : 0, term.text.count, -start]
                if best.map({ $0.rank.lexicographicallyPrecedes(rank) }) ?? true { best = (rank, term.english) }
            }
        }
        return best?.english
    }

    //* the language other than English that knows the most of these names, when it knows at least two and half of them
    static func language(of names: [String]) -> RecipeGenerationLanguage? {
        guard names.count > 1 else { return nil }
        let scored = RecipeGenerationLanguage.allCases.map { language in (language, names.count { english(for: $0, in: language) != nil }) }
        guard let best = scored.map(\.1).max(), best >= 2, best * 2 >= names.count else { return nil }
        return scored.first { $0.1 == best }?.0
    }

    //* whether a word is another ending of a term, as "cartofi" is of "cartof"
    private static func isForm(_ word: String, of term: String) -> Bool {
        guard word != term else { return true }
        guard term.count >= 4 else { return false }
        let shared = zip(word, term).prefix { $0 == $1 }.count
        return shared >= term.count - (term.count >= 7 ? 2 : 1) && word.count <= term.count + (term.count > 5 ? 2 : 1)
    }

    private static let unspaced: Set<RecipeGenerationLanguage> = [.japanese, .korean, .simplifiedChinese, .traditionalChinese, .thai]

    private struct Term {
        let text: String
        let words: [String]
        let english: String
    }

    private struct Table {
        var names: [String: String] = [:]
        var terms: [Term] = []
    }

    private static let tables: [RecipeGenerationLanguage: Table] = lists.reduce(into: [:]) { tables, list in
        for row in list.rows.split(separator: "\n") {
            let cells = row.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            precondition(cells.count == list.languages.count + 1, "\(cells[0]) has \(cells.count - 1) languages")
            for (language, cell) in zip(list.languages, cells.dropFirst()) where !cell.isEmpty {
                let names = cell.split(separator: "/").map(String.init)
                tables[language, default: Table()].names[IngredientNameKey.key(cells[0])] = names[0]
                tables[language, default: Table()].terms += names.map {
                    Term(text: $0.lowercased(), words: IngredientNameKey.words($0), english: cells[0])
                }
            }
        }
    }

    // MARK: - Foods

    //* the first name is the one shown, and the ones after a slash are only recognized
    private static let lists: [(languages: [RecipeGenerationLanguage], rows: String)] = [
        ([.spanish, .french, .italian, .portuguese, .romanian], """
        Chicken|pollo/pechuga|poulet|pollo|frango|pui/piept de pui
        Beef|carne de res/res/ternera/carne picada|bœuf/boeuf|manzo/carne macinata|carne bovina/carne moída|carne de vită/vită/vită tocată
        Pork|cerdo|porc|maiale|porco|carne de porc/porc
        Turkey|pavo|dinde|tacchino|peru|curcan
        Lamb|cordero|agneau|agnello|cordeiro|miel
        Duck|pato|canard|anatra|pato|rață
        Salmon|salmón|saumon|salmone|salmão|somon
        Shrimp|camarones/gambas/camarón|crevettes|gamberi/gamberetti|camarão/camarões|creveți
        White Fish|pescado blanco/bacalao/merluza|poisson blanc/cabillaud|pesce bianco/merluzzo|peixe branco/bacalhau|pește alb/cod
        Fish|pescado|poisson|pesce|peixe|pește
        Tuna|atún|thon|tonno|atum|ton
        Anchovy|anchoas|anchois|acciughe|anchovas|anșoa/hamsii
        Eggs|huevos/huevo|œufs/oeufs/œuf|uova/uovo|ovos/ovo|ouă/ou
        Tofu|tofu|tofu|tofu|tofu|tofu
        Beans|frijoles/judías/alubias/habichuelas|haricots|fagioli|feijão/feijões|fasole
        Green Beans|judías verdes/ejotes|haricots verts|fagiolini|vagem|fasole verde
        Lentils|lentejas|lentilles|lenticchie|lentilhas|linte
        Chickpeas|garbanzos|pois chiches|ceci|grão-de-bico|năut
        Nuts|frutos secos/nueces/almendras|noix/amandes/noisettes|noci/mandorle/nocciole|nozes/amêndoas|nuci/migdale/alune
        Bacon|tocino/beicon|lard fumé/lardons|pancetta|bacon|bacon/costiță
        Ham|jamón|jambon|prosciutto|presunto|șuncă
        Sausage|salchicha/chorizo|saucisse|salsiccia/salame|linguiça/salsicha|cârnați/cârnat
        Rice|arroz|riz|riso|arroz|orez
        Pasta|pasta/espaguetis|pâtes|pasta/spaghetti|macarrão/massa/espaguete|paste/spaghete
        Noodles|fideos|nouilles|noodles|noodles|tăiței
        Bread|pan|pain|pane|pão|pâine
        Flour|harina|farine|farina|farinha de trigo/farinha|făină
        Quinoa|quinoa|quinoa|quinoa|quinoa|quinoa
        Couscous|cuscús|couscous|couscous|cuscuz|cușcuș
        Polenta|polenta|polenta|polenta|polenta|mămăligă/mălai
        Tortilla|tortillas|tortillas|tortillas|tortilhas|tortilla/lipie
        Oats|avena|flocons d'avoine|avena|aveia|ovăz/fulgi de ovăz
        Breadcrumbs|pan rallado|chapelure|pangrattato|farinha de rosca|pesmet
        Potatoes|patatas/papas|pommes de terre|patate|batatas|cartofi/cartof
        Sweet Potato|batata/camote/boniato|patate douce|patata dolce/patate dolci|batata-doce|cartof dulce/cartofi dulci
        Spinach|espinacas|épinards|spinaci|espinafre|spanac
        Kale|col rizada|chou kale|cavolo nero|couve|kale
        Arugula|rúcula|roquette|rucola|rúcula|rucola
        Cabbage|repollo/col|chou|cavolo|repolho|varză
        Lettuce|lechuga|laitue|lattuga|alface|salată verde
        Broccoli|brócoli|brocoli|broccoli|brócolis|broccoli
        Cauliflower|coliflor|chou-fleur|cavolfiore|couve-flor|conopidă
        Bell Pepper|pimiento/pimientos|poivron|peperone/peperoni|pimentão/pimentões|ardei gras/ardei/ardei kapia
        Tomatoes|tomates|tomates|pomodori/pomodorini|tomates|roșii/roșie
        Zucchini|calabacín/calabacines|courgette|zucchine|abobrinha|dovlecel/dovlecei
        Eggplant|berenjena|aubergine|melanzane/melanzana|berinjela|vinete/vânătă
        Mushrooms|champiñones/setas|champignons|funghi/porcini|cogumelos|ciuperci
        Cucumber|pepino|concombre|cetriolo/cetrioli|pepino|castravete/castraveți
        Celery|apio|céleri|sedano|aipo/salsão|țelină
        Corn|maíz|maïs|mais|milho|porumb
        Peas|guisantes/chícharos|petits pois|piselli|ervilhas|mazăre
        Avocado|aguacate|avocat|avocado|abacate|avocado
        Carrots|zanahorias|carottes|carote|cenouras|morcovi/morcov
        Beets|remolacha|betterave|barbabietola|beterraba|sfeclă
        Radish|rábano|radis|ravanelli|rabanete|ridichi
        Pumpkin|calabaza|citrouille/potiron|zucca|abóbora|dovleac
        Asparagus|espárragos|asperges|asparagi|aspargos|sparanghel
        Fennel|hinojo|fenouil|finocchio|erva-doce|fenicul
        Olives|aceitunas|olives|olive|azeitonas|măsline
        Capers|alcaparras|câpres|capperi|alcaparras|capere
        Parmesan|parmesano|parmesan|parmigiano|parmesão|parmezan
        Cheddar|cheddar|cheddar|cheddar|cheddar|cheddar
        Feta|feta|feta|feta|feta|feta
        Mozzarella|mozzarella|mozzarella|mozzarella|muçarela|mozzarella
        Ricotta|ricotta|ricotta|ricotta|ricota|ricotta
        Cream Cheese|queso crema|fromage frais|formaggio spalmabile|cream cheese|cremă de brânză
        Goat Cheese|queso de cabra|fromage de chèvre|formaggio di capra|queijo de cabra|brânză de capră
        Cheese|queso|fromage|formaggio|queijo|brânză/cașcaval/telemea
        Milk|leche|lait|latte|leite|lapte
        Heavy Cream|crema de leche/nata|crème/crème liquide|panna|creme de leite|smântână lichidă/frișcă
        Sour Cream|crema agria|crème aigre|panna acida|creme azedo|smântână
        Yogurt|yogur|yaourt|yogurt|iogurte|iaurt
        Olive Oil|aceite de oliva|huile d'olive|olio d'oliva/olio di oliva|azeite|ulei de măsline
        Sesame Oil|aceite de sésamo|huile de sésame|olio di sesamo|óleo de gergelim|ulei de susan
        Vegetable Oil|aceite vegetal|huile végétale|olio vegetale|óleo vegetal|ulei vegetal
        Coconut Oil|aceite de coco|huile de coco|olio di cocco|óleo de coco|ulei de cocos
        Oil|aceite|huile|olio|óleo|ulei
        Butter|mantequilla|beurre|burro|manteiga|unt
        Garlic|ajo|ail|aglio|alho|usturoi
        Onion|cebolla|oignon|cipolla|cebola|ceapă/cepe
        Shallot|chalota|échalote|scalogno|chalota|eșalotă
        Scallions|cebolleta/cebollín|oignon vert/oignons verts|cipollotto/cipollotti|cebolinha|ceapă verde/cepe verzi
        Leeks|puerro|poireau/poireaux|porro|alho-poró|praz
        Ginger|jengibre|gingembre|zenzero|gengibre|ghimbir
        Chiles|chile/guindilla|piment|peperoncino|pimenta malagueta|ardei iute/chili
        Cumin|comino|cumin|cumino|cominho|chimion/chimen
        Paprika|pimentón|paprika|paprika|páprica|boia/boia de ardei
        Turmeric|cúrcuma|curcuma|curcuma|cúrcuma/açafrão-da-terra|turmeric/curcuma
        Cinnamon|canela|cannelle|cannella|canela|scorțișoară
        Black Pepper|pimienta negra/pimienta|poivre noir/poivre|pepe nero/pepe|pimenta-do-reino/pimenta preta|piper negru/piper
        Nutmeg|nuez moscada|noix de muscade|noce moscata|noz-moscada|nucșoară
        Oregano|orégano|origan|origano|orégano|oregano
        Thyme|tomillo|thym|timo|tomilho|cimbru
        Rosemary|romero|romarin|rosmarino|alecrim|rozmarin
        Bay Leaf|laurel|laurier|alloro|louro|dafin/foi de dafin
        Red Pepper Flakes|hojuelas de chile|flocons de piment|peperoncino in scaglie|pimenta calabresa|fulgi de ardei iute/fulgi de chili
        Parsley|perejil|persil|prezzemolo|salsinha/salsa|pătrunjel
        Cilantro|cilantro|coriandre|coriandolo|coentro|coriandru
        Basil|albahaca|basilic|basilico|manjericão|busuioc
        Mint|menta/hierbabuena|menthe|menta|hortelã|mentă
        Dill|eneldo|aneth|aneto|endro|mărar
        Chives|cebollino|ciboulette|erba cipollina|cebolinha-francesa|arpagic
        Tarragon|estragón|estragon|dragoncello|estragão|tarhon
        Salt|sal|sel|sale|sal|sare
        Vinegar|vinagre|vinaigre|aceto|vinagre|oțet
        Apple Cider Vinegar|vinagre de manzana|vinaigre de cidre|aceto di mele|vinagre de maçã|oțet de mere
        Rice Vinegar|vinagre de arroz|vinaigre de riz|aceto di riso|vinagre de arroz|oțet de orez
        Red Wine Vinegar|vinagre de vino tinto|vinaigre de vin rouge|aceto di vino rosso|vinagre de vinho tinto|oțet de vin roșu
        White Wine Vinegar|vinagre de vino blanco|vinaigre de vin blanc|aceto di vino bianco|vinagre de vinho branco|oțet de vin alb
        Balsamic|vinagre balsámico|vinaigre balsamique|aceto balsamico|vinagre balsâmico|oțet balsamic
        Lemon|limón/zumo de limón|citron|limone/limoni|limão-siciliano|lămâie/lămâi
        Lime|lima|citron vert|lime|limão|limetă/lime
        Orange|naranja|orange|arancia/arance|laranja|portocală/portocale
        Chicken Broth|caldo de pollo|bouillon de poulet|brodo di pollo|caldo de frango|supă de pui
        Vegetable Broth|caldo de verduras|bouillon de légumes|brodo vegetale|caldo de legumes|supă de legume
        Beef Broth|caldo de res/caldo de carne|bouillon de bœuf/bouillon de boeuf|brodo di manzo|caldo de carne|supă de vită
        Coconut Milk|leche de coco|lait de coco|latte di cocco|leite de coco|lapte de cocos
        White Wine|vino blanco|vin blanc|vino bianco|vinho branco|vin alb
        Red Wine|vino tinto|vin rouge|vino rosso|vinho tinto|vin roșu
        Water|agua|eau|acqua|água|apă
        Soy Sauce|salsa de soja|sauce soja|salsa di soia|molho de soja/shoyu|sos de soia
        Mustard|mostaza|moutarde|senape|mostarda|muștar
        Tomato Paste|pasta de tomate/concentrado de tomate|concentré de tomate|concentrato di pomodoro|extrato de tomate|pastă de tomate/pastă de roșii
        Tomato Sauce|salsa de tomate|sauce tomate|passata/passata di pomodoro/salsa di pomodoro|molho de tomate|sos de roșii/sos de tomate
        Honey|miel|miel|miele|mel|miere
        Sugar|azúcar|sucre|zucchero|açúcar|zahăr
        Cornstarch|maicena/almidón de maíz|maïzena/fécule de maïs|amido di mais|amido de milho|amidon de porumb/amidon
        Baking Powder|polvo de hornear/levadura química|levure chimique|lievito per dolci|fermento em pó|praf de copt
        Yeast|levadura|levure|lievito|fermento biológico|drojdie
        Vanilla|vainilla|vanille|vaniglia|baunilha|vanilie
        Apple|manzana|pomme|mela/mele|maçã|măr/mere
        Chocolate|chocolate|chocolat|cioccolato|chocolate|ciocolată
        """),
        ([.german, .dutch, .swedish, .danish, .norwegian], """
        Chicken|Hähnchen/Huhn/Hähnchenbrust/Hähnchenschenkel/Hühnerbrust/Hähnchenbrustfilet|kip/kipfilet/kippendijen|kyckling/kycklingfilé/kycklinglår|kylling/kyllingebryst/kyllingelår|kylling/kyllingbryst/kyllingfilet/kyllinglår
        Beef|Rindfleisch/Rinderhack/Rinderhackfleisch|rundvlees/rundergehakt/gehakt|nötkött/nötfärs|oksekød/hakket oksekød|storfekjøtt/kjøttdeig/oksekjøtt
        Pork|Schweinefleisch/Schweinefilet|varkensvlees|fläskkött/fläsk/fläskfilé|svinekød|svinekjøtt
        Turkey|Pute/Putenbrust/Truthahn|kalkoen|kalkon|kalkun|kalkun
        Lamb|Lamm/Lammfleisch|lamsvlees/lam|lammkött/lamm|lammekød/lam|lammekjøtt/lam
        Duck|Ente/Entenbrust|eend/eendenborst|anka|and|and
        Salmon|Lachs/Lachsfilet|zalm/zalmfilet|lax/laxfilé|laks/laksefilet|laks/laksefilet
        Shrimp|Garnelen|garnalen|räkor|rejer|reker
        White Fish|Weißfisch/Kabeljau|witvis/kabeljauw|vit fisk/torsk|hvid fisk/torsk|hvit fisk/torsk
        Fish|Fisch|vis|fisk|fisk|fisk
        Tuna|Thunfisch|tonijn|tonfisk|tun|tunfisk
        Anchovy|Sardellen|ansjovis|sardeller|ansjoser|ansjos
        Eggs|Eier/Ei|eieren/ei|ägg|æg|egg
        Tofu|Tofu|tofu|tofu|tofu|tofu
        Beans|Bohnen/Kidneybohnen|bonen/kidneybonen|bönor|bønner|bønner
        Green Beans|grüne Bohnen|sperziebonen|haricots verts/gröna bönor|grønne bønner|grønne bønner
        Lentils|Linsen|linzen|linser|linser|linser
        Chickpeas|Kichererbsen|kikkererwten|kikärtor/kikärter|kikærter|kikerter
        Nuts|Nüsse/Walnüsse/Mandeln/Haselnüsse|noten/walnoten/amandelen|nötter/valnötter/mandlar|nødder/valnødder/mandler|nøtter/valnøtter/mandler
        Bacon|Speck|spek/spekjes|bacon|bacon|bacon
        Ham|Schinken|ham|skinka|skinke|skinke
        Sausage|Wurst/Würstchen|worst|korv|pølse/pølser|pølse/pølser
        Rice|Reis|rijst|ris|ris|ris
        Pasta|Nudeln/Pasta/Spaghetti|pasta/spaghetti|pasta/spaghetti|pasta/spaghetti|pasta/spaghetti
        Noodles|Asianudeln|noedels|nudlar|nudler|nudler
        Bread|Brot|brood|bröd|brød|brød
        Flour|Mehl/Weizenmehl|bloem/meel/tarwebloem|vetemjöl/mjöl|hvedemel/mel|hvetemel/mel
        Couscous|Couscous|couscous|couscous|couscous|couscous
        Polenta|Polenta|polenta|polenta|polenta|polenta
        Tortilla|Tortillas|tortilla's|tortillas/tortillabröd|tortillas|tortillas/tortillalefser
        Oats|Haferflocken|havermout|havregryn|havregryn|havregryn
        Breadcrumbs|Semmelbrösel/Paniermehl|paneermeel|ströbröd|rasp|griljermel/brødsmuler
        Potatoes|Kartoffeln|aardappelen/aardappel/aardappels|potatis/potatisar|kartofler|poteter/potet
        Sweet Potato|Süßkartoffel|zoete aardappel/zoete aardappelen|sötpotatis|sød kartoffel/søde kartofler|søtpotet
        Spinach|Spinat/Blattspinat|spinazie|spenat|spinat|spinat
        Kale|Grünkohl|boerenkool|grönkål|grønkål|grønnkål
        Arugula|Rucola|rucola|ruccola|rucola|ruccola
        Cabbage|Kohl/Weißkohl|kool|kål/vitkål|kål/hvidkål|kål/hodekål
        Lettuce|Kopfsalat/Salat|sla|sallad|salat|salat
        Broccoli|Brokkoli|broccoli|broccoli|broccoli|brokkoli
        Cauliflower|Blumenkohl|bloemkool|blomkål|blomkål|blomkål
        Bell Pepper|Paprika|paprika|paprika|peberfrugt|paprika
        Tomatoes|Tomaten/Kirschtomaten|tomaten/cherrytomaatjes/tomaat|tomater/körsbärstomater|tomater/cherrytomater|tomater/cherrytomater
        Zucchini|Zucchini|courgette|zucchini/squash|squash/courgette|squash
        Eggplant|Aubergine|aubergine|aubergine|aubergine|aubergine
        Mushrooms|Champignons/Pilze|champignons/paddenstoelen|champinjoner/svamp|champignon/svampe|sjampinjong/sopp
        Cucumber|Gurke/Salatgurke|komkommer|gurka|agurk|agurk
        Celery|Staudensellerie/Stangensellerie/Sellerie|bleekselderij|selleri/stjälkselleri|bladselleri/selleri|stangselleri/selleri
        Corn|Mais|maïs|majs|majs|mais
        Peas|Erbsen|erwten/doperwten|ärtor/ärter|ærter|erter
        Avocado|Avocado|avocado|avokado|avocado|avokado
        Carrots|Karotten/Möhren|wortels/wortel|morötter/morot|gulerødder/gulerod|gulrøtter/gulrot
        Beets|Rote Bete/Rote Beete|rode bieten/bieten|rödbetor/rödbeta|rødbeder/rødbede|rødbeter/rødbete
        Radish|Radieschen/Rettich|radijs/radijsjes|rädisor/rädisa|radiser|reddiker
        Pumpkin|Kürbis|pompoen|pumpa|græskar|gresskar
        Asparagus|Spargel|asperges|sparris|asparges|asparges
        Fennel|Fenchel|venkel|fänkål|fennikel|fennikel
        Olives|Oliven|olijven|oliver|oliven|oliven
        Capers|Kapern|kappertjes|kapris|kapers|kapers
        Parmesan|Parmesan|Parmezaanse kaas/parmezaan|parmesan/parmesanost|parmesan|parmesan
        Cream Cheese|Frischkäse|roomkaas|färskost|flødeost|kremost
        Goat Cheese|Ziegenkäse|geitenkaas|getost|gedeost|geitost/chèvre
        Cheese|Käse|kaas|ost|ost|ost
        Milk|Milch|melk|mjölk|mælk|melk
        Heavy Cream|Sahne/Schlagsahne|slagroom/room|vispgrädde/grädde|piskefløde/fløde|kremfløte/fløte
        Sour Cream|saure Sahne/Sauerrahm|zure room|gräddfil|creme fraiche/cremefraiche|rømme
        Yogurt|Joghurt|yoghurt|yoghurt|yoghurt|yoghurt
        Olive Oil|Olivenöl|olijfolie|olivolja|olivenolie|olivenolje
        Sesame Oil|Sesamöl|sesamolie|sesamolja|sesamolie|sesamolje
        Vegetable Oil|Pflanzenöl/Rapsöl|plantaardige olie|vegetabilisk olja/rapsolja|vegetabilsk olie/rapsolie|vegetabilsk olje/rapsolje
        Coconut Oil|Kokosöl|kokosolie|kokosolja|kokosolie|kokosolje
        Oil|Öl|olie|olja|olie|olje
        Butter|Butter|boter|smör|smør|smør
        Garlic|Knoblauch/Knoblauchzehe/Knoblauchzehen|knoflook/knoflookteen/knoflooktenen|vitlök/vitlöksklyfta/vitlöksklyftor|hvidløg/hvidløgsfed|hvitløk/hvitløksfedd
        Onion|Zwiebel/Zwiebeln|ui/uien|lök/gul lök/rödlök|løg/rødløg|løk/rødløk
        Shallot|Schalotte|sjalot/sjalotten|schalottenlök|skalotteløg|sjalottløk
        Scallions|Frühlingszwiebeln|lente-ui/bosui/lente-uitjes|salladslök|forårsløg|vårløk
        Leeks|Lauch/Porree|prei|purjolök|porre/porrer|purre/purreløk
        Ginger|Ingwer|gember|ingefära|ingefær|ingefær
        Chiles|Chilischote/Chili|chilipeper/chili|chili/chilipeppar|chili|chili
        Cumin|Kreuzkümmel|komijn|spiskummin|spidskommen|spisskummen
        Paprika|Paprikapulver|paprikapoeder|paprikapulver|paprikapulver/paprika|paprikapulver
        Turmeric|Kurkuma|kurkuma|gurkmeja|gurkemeje|gurkemeie
        Cinnamon|Zimt|kaneel|kanel|kanel|kanel
        Black Pepper|schwarzer Pfeffer/Pfeffer|zwarte peper/peper|svartpeppar/peppar|sort peber/peber|sort pepper/svart pepper/pepper
        Nutmeg|Muskatnuss/Muskat|nootmuskaat|muskotnöt/muskot|muskatnød|muskatnøtt/muskat
        Oregano|Oregano|oregano|oregano|oregano|oregano
        Thyme|Thymian|tijm|timjan|timian|timian
        Rosemary|Rosmarin|rozemarijn|rosmarin|rosmarin|rosmarin
        Bay Leaf|Lorbeerblatt/Lorbeerblätter|laurierblad/laurier|lagerblad|laurbærblad/laurbærblade|laurbærblad/laurbærblader
        Red Pepper Flakes|Chiliflocken|chilivlokken|chiliflakes/chiliflingor|chiliflager|chiliflak
        Parsley|Petersilie|peterselie|persilja|persille|persille
        Cilantro|Koriander|koriander|koriander|koriander|koriander
        Basil|Basilikum|basilicum|basilika|basilikum|basilikum
        Mint|Minze|munt|mynta|mynte|mynte
        Dill|Dill|dille|dill|dild|dill
        Chives|Schnittlauch|bieslook|gräslök|purløg|gressløk
        Tarragon|Estragon|dragon|dragon|estragon|estragon
        Salt|Salz/Meersalz|zout/zeezout|salt/havssalt|salt/havsalt|salt/havsalt
        Vinegar|Essig|azijn|vinäger/ättika|eddike|eddik
        Apple Cider Vinegar|Apfelessig|appelazijn|äppelcidervinäger|æblecidereddike/æbleeddike|eplesidereddik/epleeddik
        Rice Vinegar|Reisessig|rijstazijn|risvinäger|riseddike|riseddik
        Red Wine Vinegar|Rotweinessig|rodewijnazijn|rödvinsvinäger|rødvinseddike|rødvinseddik
        White Wine Vinegar|Weißweinessig|wittewijnazijn|vitvinsvinäger|hvidvinseddike|hvitvinseddik
        Balsamic|Balsamico/Balsamicoessig|balsamicoazijn/balsamico|balsamvinäger/balsamico|balsamicoeddike/balsamico|balsamicoeddik/balsamico
        Lemon|Zitrone/Zitronensaft|citroen/citroensap|citron/citronsaft|citron/citronsaft|sitron/sitronsaft
        Lime|Limette/Limettensaft|limoen/limoensap|lime/limejuice|lime/limesaft|lime/limesaft
        Orange|Orange/Orangensaft|sinaasappel|apelsin|appelsin|appelsin
        Chicken Broth|Hühnerbrühe|kippenbouillon|kycklingbuljong|hønsebouillon/kyllingebouillon|kyllingbuljong/kyllingkraft
        Vegetable Broth|Gemüsebrühe|groentebouillon|grönsaksbuljong|grøntsagsbouillon|grønnsaksbuljong/grønnsakskraft
        Beef Broth|Rinderbrühe|runderbouillon|köttbuljong/oxbuljong|oksebouillon|oksebuljong/oksekraft
        Coconut Milk|Kokosmilch|kokosmelk|kokosmjölk|kokosmælk|kokosmelk
        White Wine|Weißwein|witte wijn|vitt vin|hvidvin|hvitvin
        Red Wine|Rotwein|rode wijn|rött vin/rödvin|rødvin|rødvin
        Water|Wasser|water|vatten|vand|vann
        Soy Sauce|Sojasauce/Sojasoße|sojasaus|sojasås/soja|sojasauce/soja|soyasaus
        Mustard|Senf|mosterd|senap|sennep|sennep
        Tomato Paste|Tomatenmark|tomatenpuree|tomatpuré|tomatpuré/tomatkoncentrat|tomatpuré
        Tomato Sauce|Tomatensauce/passierte Tomaten|tomatensaus|tomatsås|tomatsauce|tomatsaus
        Honey|Honig|honing|honung|honning|honning
        Sugar|Zucker|suiker|socker|sukker|sukker
        Cornstarch|Speisestärke/Maisstärke|maïzena/maiszetmeel|majsstärkelse|majsstivelse|maisstivelse/maizena
        Baking Powder|Backpulver|bakpoeder|bakpulver|bagepulver|bakepulver
        Yeast|Hefe|gist|jäst|gær|gjær
        Vanilla|Vanille|vanille|vanilj|vanilje|vanilje
        Apple|Apfel/Äpfel|appel/appels|äpple/äpplen|æble/æbler|eple/epler
        Chocolate|Schokolade|chocolade|choklad|chokolade|sjokolade
        """),
        ([.polish, .czech, .russian, .ukrainian], """
        Chicken|kurczak/pierś z kurczaka|kuře/kuřecí maso/kuřecí prsa/kuřecí|курица/курицы/куриное филе/куриная грудка/куриные бедра|курка/куряче філе/куряча грудка/курятина
        Beef|wołowina/mięso mielone|hovězí maso/hovězí|говядина|яловичина
        Pork|wieprzowina|vepřové maso/vepřové|свинина|свинина
        Turkey|indyk|krůta/krůtí maso|индейка|індичка
        Lamb|jagnięcina|jehněčí maso/jehněčí|баранина|баранина
        Duck|kaczka|kachna|утка|качка
        Salmon|łosoś/łososia|losos|лосось|лосось
        Shrimp|krewetki|krevety|креветки|креветки
        White Fish|biała ryba/dorsz|bílá ryba/treska|белая рыба/треска|біла риба/тріска
        Fish|ryba|ryba/ryby|рыба|риба
        Tuna|tuńczyk|tuňák|тунец/тунца|тунець
        Anchovy|anchois|ančovičky|анчоусы|анчоуси
        Eggs|jajka/jajko/jaja|vejce/vajíčka|яйца/яйцо/яиц|яйця/яйце/яєць
        Beans|fasola|fazole|фасоль|квасоля
        Green Beans|fasolka szparagowa|fazolové lusky|стручковая фасоль|стручкова квасоля
        Lentils|soczewica|čočka|чечевица|сочевиця
        Chickpeas|ciecierzyca|cizrna|нут|нут
        Nuts|orzechy/orzechy włoskie/migdały|ořechy/vlašské ořechy/mandle|орехи/грецкие орехи/миндаль|горіхи/волоські горіхи/мигдаль
        Bacon|boczek/boczku|slanina|бекон|бекон
        Ham|szynka|šunka|ветчина|шинка
        Sausage|kiełbasa|klobása|колбаса/колбаски|ковбаса
        Rice|ryż|rýže|рис/риса|рис/рису
        Pasta|makaron|těstoviny|паста/макароны/спагетти|паста/макарони/спагеті
        Noodles|makaron azjatycki|nudle|лапша|локшина
        Bread|chleb|chléb/chleba|хлеб|хліб/хліба
        Flour|mąka pszenna/mąka|mouka/hladká mouka|мука/пшеничная мука/муки|борошно
        Tortilla|tortille|tortilly|тортильи|тортильї
        Oats|płatki owsiane|ovesné vločky|овсяные хлопья|вівсяні пластівці
        Breadcrumbs|bułka tarta|strouhanka|панировочные сухари|панірувальні сухарі
        Potatoes|ziemniaki/ziemniak|brambory/brambor|картофель/картошка|картопля
        Sweet Potato|batat/bataty|batát/batáty/sladké brambory|батат|батат
        Spinach|szpinak|špenát|шпинат|шпинат
        Kale|jarmuż|kadeřávek|кейл|кейл
        Arugula|rukola|rukola|руккола|рукола
        Cabbage|kapusta|zelí|капуста|капуста
        Lettuce|sałata|hlávkový salát/salát|салат|салат
        Broccoli|brokuł/brokuły|brokolice|брокколи|броколі
        Cauliflower|kalafior|květák|цветная капуста|цвітна капуста
        Bell Pepper|papryka|paprika/papriky|болгарский перец/сладкий перец|болгарський перець/солодкий перець
        Tomatoes|pomidory/pomidor/pomidorki|rajčata/rajče/cherry rajčata|помидоры/томаты/помидор|помідори/томати/помідор
        Zucchini|cukinia|cuketa|кабачок/цукини/кабачки|кабачок/цукіні/кабачки
        Eggplant|bakłażan|lilek|баклажан|баклажан
        Mushrooms|pieczarki/grzyby|žampiony/houby|шампиньоны/грибы|печериці/гриби
        Cucumber|ogórek/ogórki|okurka|огурец/огурцы|огірок/огірки
        Celery|seler naciowy/seler|řapíkatý celer/celer|сельдерей|селера
        Corn|kukurydza|kukuřice|кукуруза|кукурудза
        Peas|groszek|hrášek|горошек/горох|горошок/горох
        Avocado|awokado|avokádo|авокадо|авокадо
        Carrots|marchewka/marchew|mrkev/mrkve|морковь/моркови|морква/моркви
        Beets|buraki/burak|červená řepa/řepa|свекла|буряк
        Radish|rzodkiewka|ředkvičky|редис|редиска
        Pumpkin|dynia|dýně|тыква|гарбуз
        Asparagus|szparagi|chřest|спаржа|спаржа
        Fennel|koper włoski|fenykl|фенхель|фенхель
        Olives|oliwki|olivy|оливки/маслины|оливки
        Capers|kapary|kapary|каперсы|каперси
        Parmesan|parmezan|parmazán|пармезан|пармезан
        Cheddar|cheddar|čedar|чеддер|чедер
        Feta|feta|feta|фета|фета
        Mozzarella|mozzarella|mozzarella|моцарелла|моцарела
        Cream Cheese|serek śmietankowy|krémový sýr|сливочный сыр|вершковий сир
        Goat Cheese|ser kozi/kozi ser|kozí sýr|козий сыр|козячий сир
        Cheese|ser/żółty ser|sýr/sýru|сыр/сыра|сир/сиру
        Milk|mleko|mléko|молоко|молоко
        Heavy Cream|śmietanka/śmietana kremówka|smetana ke šlehání/smetana|сливки|вершки
        Sour Cream|kwaśna śmietana/śmietana|zakysaná smetana|сметана|сметана
        Yogurt|jogurt|jogurt|йогурт|йогурт
        Olive Oil|oliwa z oliwek/oliwa|olivový olej|оливковое масло|оливкова олія
        Sesame Oil|olej sezamowy|sezamový olej|кунжутное масло|кунжутна олія
        Vegetable Oil|olej roślinny/olej rzepakowy|rostlinný olej/řepkový olej|растительное масло/подсолнечное масло|рослинна олія/соняшникова олія
        Coconut Oil|olej kokosowy|kokosový olej|кокосовое масло|кокосова олія
        Oil|olej|olej|масло для жарки|олія
        Butter|masło|máslo|сливочное масло/масло|вершкове масло/масло
        Garlic|czosnek/czosnku|česnek/česneku/česneku|чеснок|часник
        Onion|cebula/cebuli|cibule|лук/репчатый лук/лука|цибуля
        Shallot|szalotka|šalotka|лук-шалот/шалот|цибуля-шалот/шалот
        Scallions|dymka/zielona cebulka|jarní cibulka|зеленый лук|зелена цибуля
        Leeks|por/pory|pórek|лук-порей/порей|цибуля-порей/порей
        Ginger|imbir|zázvor|имбирь|імбир
        Chiles|papryczka chili/chili|chilli/chilli paprička|перец чили/чили|перець чилі/чилі
        Cumin|kmin rzymski/kumin|římský kmín|кумин/зира|кмин/зіра
        Paprika|papryka w proszku/słodka papryka/wędzona papryka|mletá paprika/sladká paprika/uzená paprika|паприка|паприка
        Turmeric|kurkuma|kurkuma|куркума|куркума
        Cinnamon|cynamon|skořice|корица|кориця
        Black Pepper|czarny pieprz/pieprz|černý pepř/pepř|черный перец/молотый перец/перец|чорний перець/мелений перець/перець
        Nutmeg|gałka muszkatołowa|muškátový oříšek|мускатный орех|мускатний горіх
        Oregano|oregano|oregano|орегано|орегано
        Thyme|tymianek|tymián|тимьян|чебрець/тим'ян
        Rosemary|rozmaryn|rozmarýn|розмарин|розмарин
        Bay Leaf|liść laurowy/liście laurowe|bobkový list|лавровый лист|лавровий лист
        Red Pepper Flakes|płatki chili|chilli vločky|хлопья чили|пластівці чилі
        Parsley|natka pietruszki/pietruszka|petržel/petrželka|петрушка|петрушка
        Cilantro|kolendra|koriandr|кинза/кориандр|кінза/коріандр
        Basil|bazylia|bazalka|базилик|базилік
        Mint|mięta|máta|мята|м'ята
        Dill|koperek|kopr|укроп|кріп/кропу
        Chives|szczypiorek|pažitka|шнитт-лук|шніт-цибуля
        Tarragon|estragon|estragon|эстрагон/тархун|естрагон
        Salt|sól/soli|sůl/soli|соль/соли|сіль/солі
        Vinegar|ocet/octu|ocet/octa|уксус|оцет/оцту
        Apple Cider Vinegar|ocet jabłkowy|jablečný ocet|яблочный уксус|яблучний оцет
        Rice Vinegar|ocet ryżowy|rýžový ocet|рисовый уксус|рисовий оцет
        Red Wine Vinegar|czerwony ocet winny|červený vinný ocet|красный винный уксус|червоний винний оцет
        White Wine Vinegar|biały ocet winny|bílý vinný ocet|белый винный уксус|білий винний оцет
        Balsamic|ocet balsamiczny|balsamikový ocet|бальзамический уксус|бальзамічний оцет
        Lemon|cytryna/sok z cytryny|citron/citronová šťáva|лимон/лимонный сок|лимон/лимонний сік
        Lime|limonka|limetka/limetková šťáva|лайм|лайм
        Orange|pomarańcza|pomeranč|апельсин|апельсин
        Chicken Broth|bulion drobiowy/rosół|kuřecí vývar|куриный бульон|курячий бульйон
        Vegetable Broth|bulion warzywny|zeleninový vývar|овощной бульон|овочевий бульйон
        Beef Broth|bulion wołowy|hovězí vývar|говяжий бульон|яловичий бульйон
        Coconut Milk|mleko kokosowe/mleczko kokosowe|kokosové mléko|кокосовое молоко|кокосове молоко
        White Wine|białe wino|bílé víno|белое вино|біле вино
        Red Wine|czerwone wino|červené víno|красное вино|червоне вино
        Water|woda/wody|voda/vody|вода/воды|вода/води
        Soy Sauce|sos sojowy|sójová omáčka|соевый соус|соєвий соус
        Mustard|musztarda|hořčice|горчица|гірчиця
        Tomato Paste|koncentrat pomidorowy|rajčatový protlak|томатная паста|томатна паста
        Tomato Sauce|sos pomidorowy/passata|rajčatová omáčka/passata|томатный соус|томатний соус
        Honey|miód/miodu|med/medu|мед/меда|мед/меду
        Sugar|cukier/cukru|cukr/cukru|сахар|цукор/цукру
        Cornstarch|skrobia kukurydziana|kukuřičný škrob|кукурузный крахмал|кукурудзяний крохмаль
        Baking Powder|proszek do pieczenia|prášek do pečiva|разрыхлитель|розпушувач
        Yeast|drożdże|droždí|дрожжи|дріжджі
        Vanilla|wanilia|vanilka|ваниль|ваніль
        Apple|jabłko/jabłka|jablko/jablka|яблоко/яблоки|яблуко/яблука
        Chocolate|czekolada|čokoláda|шоколад|шоколад
        """),
        ([.finnish, .turkish, .indonesian, .vietnamese, .hindi], """
        Chicken|kana/kananrinta/broileri|tavuk/tavuk göğsü|ayam|thịt gà/gà/ức gà/đùi gà|चिकन/मुर्गा
        Beef|naudanliha/jauheliha|dana eti/sığır eti/kıyma|daging sapi/sapi|thịt bò/bò|बीफ
        Pork|sianliha/possu|domuz eti|daging babi/babi|thịt heo/thịt lợn|पोर्क
        Turkey|kalkkuna|hindi/hindi eti|kalkun|gà tây|टर्की
        Lamb|lammas/lampaanliha|kuzu eti/kuzu|daging domba/domba|thịt cừu|मटन/मेमना
        Duck|ankka|ördek|bebek|thịt vịt/vịt|बत्तख
        Salmon|lohi/lohta|somon|salmon|cá hồi|सैल्मन
        Shrimp|katkaravut/katkarapuja|karides|udang|tôm|झींगा
        White Fish|valkoinen kala/turska|beyaz balık/morina|ikan putih/ikan kod|cá trắng/cá tuyết|सफेद मछली
        Fish|kala|balık|ikan|cá|मछली
        Tuna|tonnikala|ton balığı|tuna|cá ngừ|टूना
        Anchovy|anjovis|ançüez/hamsi|ikan teri|cá cơm|एंकोवी
        Eggs|kananmuna/munat/muna/kananmunaa|yumurta|telur|trứng|अंडे/अंडा
        Tofu|tofu|tofu|tahu|đậu phụ/đậu hũ|टोफू
        Tempeh|tempe|tempeh|tempe|tempeh|टेम्पे
        Beans|pavut/papuja|fasulye|kacang merah|đậu đỏ/đậu đen|राजमा/बीन्स
        Green Beans|vihreät pavut|taze fasulye/yeşil fasulye|buncis|đậu que/đậu cô ve|हरी बीन्स
        Lentils|linssit/linssejä|mercimek|lentil|đậu lăng|दाल/मसूर
        Chickpeas|kikherneet/kikherneitä|nohut|kacang arab|đậu gà|छोले/चने/काबुली चना
        Nuts|pähkinät/saksanpähkinä/mantelit|kuruyemiş/ceviz/badem/fındık|kacang/kacang tanah/almond|hạt óc chó/đậu phộng/hạnh nhân/hạt điều|मेवे/बादाम/काजू/अखरोट/मूंगफली
        Bacon|pekoni|pastırma/domuz pastırması|bacon/daging asap|thịt xông khói|बेकन
        Ham|kinkku|jambon|ham|giăm bông|हैम
        Sausage|makkara|sosis/sucuk|sosis|xúc xích|सॉसेज
        Rice|riisi|pirinç|nasi/beras|gạo/cơm|चावल
        Pasta|pasta/spagetti|makarna|pasta|mì ống/mì Ý|पास्ता
        Noodles|nuudelit|erişte/noodle|mi/mie|mì/bún|नूडल्स
        Bread|leipä/leipää|ekmek|roti|bánh mì|ब्रेड
        Flour|vehnäjauho/jauhot/vehnäjauhoja|un|tepung terigu/tepung|bột mì|आटा/मैदा
        Quinoa|kvinoa|kinoa|quinoa|diêm mạch|क्विनोआ
        Tortilla|tortillat|tortilla/lavaş|tortilla|bánh tortilla|टॉर्टिला
        Oats|kaurahiutaleet|yulaf ezmesi/yulaf|oat|yến mạch|ओट्स
        Breadcrumbs|korppujauho|galeta unu|tepung roti|vụn bánh mì|ब्रेड क्रम्ब्स
        Potatoes|perunat/peruna/perunoita|patates|kentang|khoai tây|आलू
        Sweet Potato|bataatti|tatlı patates|ubi jalar|khoai lang|शकरकंद
        Spinach|pinaatti|ıspanak|bayam|rau chân vịt/rau bina|पालक
        Kale|lehtikaali|kara lahana|kale|cải xoăn|केल
        Arugula|rucola|roka|arugula|rau rocket|अरुगुला
        Cabbage|kaali|lahana|kol/kubis|bắp cải|पत्ता गोभी
        Lettuce|salaatti|marul|selada|xà lách|लेट्यूस/सलाद पत्ता
        Broccoli|parsakaali|brokoli|brokoli|bông cải xanh/súp lơ xanh|ब्रोकली
        Cauliflower|kukkakaali|karnabahar|kembang kol|súp lơ/bông cải trắng|फूलगोभी
        Bell Pepper|paprika|dolmalık biber/kapya biber/yeşil biber|paprika|ớt chuông|शिमला मिर्च
        Tomatoes|tomaatit/tomaatti/kirsikkatomaatti|domates|tomat|cà chua|टमाटर
        Zucchini|kesäkurpitsa|kabak|zukini|bí ngòi|तोरी/ज़ुकीनी
        Eggplant|munakoiso|patlıcan|terong|cà tím|बैंगन
        Mushrooms|herkkusienet/sienet|mantar|jamur|nấm|मशरूम
        Cucumber|kurkku|salatalık|mentimun/timun|dưa chuột/dưa leo|खीरा
        Celery|selleri|kereviz sapı/kereviz|seledri|cần tây|सेलरी
        Corn|maissi|mısır|jagung|ngô/bắp|मक्का/मकई
        Peas|herneet/herneitä|bezelye|kacang polong|đậu Hà Lan|मटर
        Avocado|avokado|avokado|alpukat|bơ quả/quả bơ|एवोकाडो
        Carrots|porkkanat/porkkana|havuç|wortel|cà rốt|गाजर
        Beets|punajuuri|pancar|bit|củ dền|चुकंदर
        Radish|retiisi|turp|lobak|củ cải|मूली
        Pumpkin|kurpitsa|bal kabağı|labu|bí đỏ|कद्दू
        Asparagus|parsa|kuşkonmaz|asparagus|măng tây|शतावरी
        Olives|oliivit/oliiveja|zeytin|zaitun|ô liu|जैतून
        Capers|kaprikset|kapari|caper|nụ bạch hoa|केपर्स
        Parmesan|parmesaani|parmesan|parmesan|phô mai parmesan|पार्मेज़ान
        Cream Cheese|tuorejuusto|krem peynir|keju krim|phô mai kem|क्रीम चीज़
        Cheese|juusto|peynir/kaşar peyniri|keju|phô mai|चीज़/पनीर
        Milk|maito|süt|susu|sữa/sữa tươi|दूध
        Heavy Cream|kuohukerma/kerma|krema|krim kental|kem tươi|क्रीम
        Sour Cream|hapankerma|ekşi krema|krim asam|kem chua|सॉर क्रीम
        Yogurt|jogurtti|yoğurt|yogurt|sữa chua|दही
        Olive Oil|oliiviöljy|zeytinyağı|minyak zaitun|dầu ô liu|जैतून का तेल
        Sesame Oil|seesamiöljy|susam yağı|minyak wijen|dầu mè|तिल का तेल
        Vegetable Oil|kasviöljy/rypsiöljy|bitkisel yağ/ayçiçek yağı|minyak sayur/minyak goreng|dầu thực vật|वनस्पति तेल
        Coconut Oil|kookosöljy|hindistan cevizi yağı|minyak kelapa|dầu dừa|नारियल तेल
        Oil|öljy|sıvı yağ|minyak|dầu ăn|तेल
        Butter|voi/voita|tereyağı|mentega|bơ|मक्खन
        Ghee|ghee|ghee|ghee|ghee|घी
        Garlic|valkosipuli/valkosipulinkynsi/valkosipulinkynttä|sarımsak|bawang putih|tỏi|लहसुन
        Onion|sipuli/punasipuli|soğan|bawang bombay/bawang|hành tây|प्याज/प्याज़
        Shallot|salottisipuli|arpacık soğan|bawang merah|hành tím|छोटा प्याज
        Scallions|kevätsipuli|taze soğan/yeşil soğan|daun bawang|hành lá|हरा प्याज
        Leeks|purjo|pırasa|daun bawang prei|tỏi tây|लीक
        Ginger|inkivääri|zencefil|jahe|gừng|अदरक
        Lemongrass|sitruunaruoho|limon otu|serai|sả|लेमनग्रास
        Chiles|chili|acı biber|cabai|ớt|हरी मिर्च
        Cumin|juustokumina|kimyon|jintan|thì là Ai Cập|जीरा
        Paprika|paprikajauhe|kırmızı toz biber/toz biber|bubuk paprika|bột ớt paprika/ớt bột paprika|पपरिका
        Turmeric|kurkuma|zerdeçal|kunyit|nghệ|हल्दी
        Cinnamon|kaneli|tarçın|kayu manis|quế|दालचीनी
        Coriander|korianterinsiemen|kişniş tohumu|ketumbar|hạt ngò|धनिया पाउडर/साबुत धनिया
        Black Pepper|mustapippuri/pippuri|karabiber|merica/lada hitam|tiêu đen/tiêu/hạt tiêu|काली मिर्च
        Nutmeg|muskottipähkinä|muskat|pala|nhục đậu khấu|जायफल
        Oregano|oregano|kekik otu|oregano|oregano|ओरिगैनो
        Thyme|timjami|kekik|timi|cỏ xạ hương|थाइम
        Rosemary|rosmariini|biberiye|rosemary|hương thảo|रोज़मेरी
        Bay Leaf|laakerinlehti/laakerinlehteä|defne yaprağı|daun salam|lá nguyệt quế|तेज पत्ता
        Red Pepper Flakes|chilihiutaleet|pul biber|cabai bubuk|ớt khô/ớt bột|चिली फ्लेक्स
        Parsley|persilja|maydanoz|peterseli|mùi tây|पार्सले
        Cilantro|korianteri|kişniş|daun ketumbar|ngò rí/rau mùi|हरा धनिया/धनिया पत्ती/धनिया
        Basil|basilika|fesleğen|kemangi|húng quế|तुलसी
        Mint|minttu|nane|daun mint|bạc hà|पुदीना
        Dill|tilli|dereotu|adas sowa|thì là|सोआ
        Chives|ruohosipuli|frenk soğanı|kucai|hẹ|चाइव्स
        Salt|suola/merisuola|tuz|garam|muối|नमक
        Vinegar|etikka|sirke|cuka|giấm|सिरका
        Apple Cider Vinegar|omenaviinietikka|elma sirkesi|cuka apel|giấm táo|सेब का सिरका
        Rice Vinegar|riisiviinietikka|pirinç sirkesi|cuka beras|giấm gạo|चावल का सिरका
        Red Wine Vinegar|punaviinietikka|kırmızı şarap sirkesi|cuka anggur merah|giấm rượu vang đỏ|रेड वाइन सिरका
        White Wine Vinegar|valkoviinietikka|beyaz şarap sirkesi|cuka anggur putih|giấm rượu vang trắng|व्हाइट वाइन सिरका
        Balsamic|balsamiviinietikka/balsamico|balzamik sirke|cuka balsamik|giấm balsamic|बाल्समिक सिरका
        Lemon|sitruuna/sitruunamehu|limon/limon suyu|lemon|chanh vàng|नींबू
        Lime|lime/limetti/limemehu|misket limonu|jeruk nipis|chanh xanh/chanh|लाइम
        Orange|appelsiini|portakal|jeruk|cam|संतरा
        Chicken Broth|kanaliemi|tavuk suyu|kaldu ayam|nước dùng gà|चिकन स्टॉक
        Vegetable Broth|kasvisliemi|sebze suyu|kaldu sayuran|nước dùng rau củ|सब्जियों का स्टॉक/वेजिटेबल स्टॉक
        Beef Broth|lihaliemi|et suyu|kaldu sapi|nước dùng bò|बीफ स्टॉक
        Coconut Milk|kookosmaito|hindistan cevizi sütü|santan|nước cốt dừa|नारियल का दूध
        White Wine|valkoviini|beyaz şarap|anggur putih|rượu vang trắng|व्हाइट वाइन
        Red Wine|punaviini|kırmızı şarap|anggur merah|rượu vang đỏ|रेड वाइन
        Water|vesi/vettä|su|air|nước|पानी
        Soy Sauce|soijakastike|soya sosu|kecap asin/kecap|nước tương/xì dầu|सोया सॉस
        Fish Sauce|kalakastike|balık sosu|kecap ikan|nước mắm|फिश सॉस
        Mustard|sinappi|hardal|mustard|mù tạt|सरसों
        Tomato Paste|tomaattipyree/tomaattisose|domates salçası/salça|pasta tomat|tương cà chua đặc/sốt cà chua đặc|टमाटर पेस्ट
        Tomato Sauce|tomaattikastike|domates sosu|saus tomat|sốt cà chua|टमाटर सॉस
        Honey|hunaja|bal|madu|mật ong|शहद
        Sugar|sokeri|şeker|gula|đường|चीनी
        Cornstarch|maissitärkkelys|mısır nişastası|maizena/tepung maizena|bột bắp/bột ngô|कॉर्नफ्लोर/कॉर्नस्टार्च
        Baking Powder|leivinjauhe|kabartma tozu|baking powder|bột nở|बेकिंग पाउडर
        Yeast|hiiva|maya|ragi|men nở|खमीर/यीस्ट
        Vanilla|vanilja|vanilya|vanili|vani|वनीला
        Apple|omena|elma|apel|táo|सेब
        Chocolate|suklaa|çikolata|cokelat|sô cô la|चॉकलेट
        """),
        ([.japanese, .korean, .simplifiedChinese, .traditionalChinese, .thai], """
        Chicken|鶏肉/鶏もも肉/鶏むね肉/鶏胸肉/鶏ひき肉/鶏|닭고기/닭가슴살/닭다리/닭|鸡肉/鸡胸肉/鸡腿/鸡|雞肉/雞胸肉/雞腿/雞|ไก่/เนื้อไก่/อกไก่
        Beef|牛肉/牛ひき肉|소고기/쇠고기/다진 소고기|牛肉|牛肉|เนื้อวัว/เนื้อสับ
        Pork|豚肉/豚バラ/豚ひき肉|돼지고기/삼겹살|猪肉/五花肉|豬肉/五花肉|หมู/เนื้อหมู
        Turkey|七面鳥|칠면조|火鸡|火雞|ไก่งวง
        Lamb|ラム肉/羊肉|양고기|羊肉|羊肉|เนื้อแกะ
        Duck|鴨肉|오리고기|鸭肉|鴨肉|เป็ด
        Salmon|サーモン/鮭|연어|三文鱼/鲑鱼|鮭魚/三文魚|แซลมอน/ปลาแซลมอน
        Shrimp|えび/エビ/海老|새우|虾仁/虾|蝦仁/蝦|กุ้ง
        White Fish|白身魚/たら|흰살 생선/대구살|白鱼/鳕鱼|白魚/鱈魚|ปลาเนื้อขาว
        Fish|魚|생선|鱼|魚|ปลา
        Tuna|ツナ/まぐろ|참치|金枪鱼|鮪魚/金槍魚|ทูน่า/ปลาทูน่า
        Anchovy|アンチョビ|앤초비/멸치|凤尾鱼|鯷魚|แอนโชวี่
        Eggs|卵/玉子|계란/달걀|鸡蛋|雞蛋|ไข่/ไข่ไก่
        Tofu|豆腐|두부|豆腐|豆腐|เต้าหู้
        Beans|いんげん豆/豆|강낭콩/콩|芸豆/豆子|腰豆/豆子|ถั่วแดง/ถั่วดำ
        Green Beans|さやいんげん|그린빈/껍질콩|四季豆|四季豆|ถั่วแขก/ถั่วฝักยาว
        Lentils|レンズ豆|렌틸콩|扁豆|扁豆|ถั่วเลนทิล
        Chickpeas|ひよこ豆|병아리콩|鹰嘴豆|鷹嘴豆|ถั่วลูกไก่
        Nuts|ナッツ/くるみ/アーモンド|견과류/호두/아몬드|坚果/核桃/杏仁|堅果/核桃/杏仁|ถั่วเปลือกแข็ง/วอลนัท/อัลมอนด์
        Bacon|ベーコン|베이컨|培根|培根|เบคอน
        Ham|ハム|햄|火腿|火腿|แฮม
        Sausage|ソーセージ|소시지|香肠|香腸|ไส้กรอก
        Rice|米/ご飯/ごはん|쌀/밥|大米/米饭|白米/米飯|ข้าว/ข้าวสวย
        Pasta|パスタ/スパゲッティ|파스타/스파게티|意大利面/意面|義大利麵/意粉|พาสต้า/สปาเกตตี
        Noodles|麺/うどん|국수/면|面条|麵條|ก๋วยเตี๋ยว/เส้นก๋วยเตี๋ยว
        Bread|パン/食パン|빵/식빵|面包|麵包|ขนมปัง
        Flour|小麦粉/薄力粉|밀가루|面粉/中筋面粉|麵粉/中筋麵粉|แป้งสาลี/แป้งอเนกประสงค์
        Quinoa|キヌア|퀴노아|藜麦|藜麥|ควินัว
        Tortilla|トルティーヤ|토르티야/또띠아|玉米饼|墨西哥薄餅|แป้งตอร์ติญ่า
        Oats|オートミール|오트밀/귀리|燕麦|燕麥|ข้าวโอ๊ต
        Breadcrumbs|パン粉|빵가루|面包糠|麵包糠|เกล็ดขนมปัง
        Potatoes|じゃがいも/ジャガイモ|감자|土豆/马铃薯|馬鈴薯/薯仔|มันฝรั่ง
        Sweet Potato|さつまいも|고구마|红薯/地瓜|地瓜/番薯|มันเทศ/มันหวาน
        Spinach|ほうれん草|시금치|菠菜|菠菜|ผักโขม
        Kale|ケール|케일|羽衣甘蓝|羽衣甘藍|เคล
        Arugula|ルッコラ|루콜라|芝麻菜|芝麻葉|ร็อกเก็ต
        Cabbage|キャベツ|양배추|卷心菜/圆白菜|高麗菜/椰菜|กะหล่ำปลี
        Lettuce|レタス|상추/양상추|生菜|生菜|ผักกาดหอม
        Broccoli|ブロッコリー|브로콜리|西兰花|花椰菜/西蘭花|บรอกโคลี
        Cauliflower|カリフラワー|콜리플라워|花菜/花椰菜|白花椰菜|กะหล่ำดอก/ดอกกะหล่ำ
        Bell Pepper|パプリカ/ピーマン|파프리카/피망|甜椒/彩椒/青椒|甜椒/彩椒/青椒|พริกหวาน
        Tomatoes|トマト/ミニトマト|토마토/방울토마토|番茄/西红柿|番茄|มะเขือเทศ
        Zucchini|ズッキーニ|애호박/주키니|西葫芦|櫛瓜|ซูกินี
        Eggplant|なす/ナス/茄子|가지|茄子|茄子|มะเขือยาว/มะเขือม่วง
        Mushrooms|マッシュルーム/しいたけ/きのこ|버섯/양송이/표고버섯|蘑菇/香菇|蘑菇/香菇|เห็ด
        Cucumber|きゅうり|오이|黄瓜|小黃瓜/黃瓜|แตงกวา
        Celery|セロリ|셀러리|芹菜|芹菜|ขึ้นฉ่าย/เซเลอรี
        Corn|とうもろこし/コーン|옥수수|玉米|玉米|ข้าวโพด
        Peas|グリーンピース|완두콩|豌豆|豌豆|ถั่วลันเตา
        Avocado|アボカド|아보카도|牛油果|酪梨/牛油果|อะโวคาโด
        Carrots|にんじん/人参|당근|胡萝卜|紅蘿蔔/胡蘿蔔|แครอท
        Beets|ビーツ|비트|甜菜根|甜菜根|บีทรูท
        Radish|大根/ラディッシュ|무|白萝卜/萝卜|白蘿蔔/蘿蔔|หัวไชเท้า
        Pumpkin|かぼちゃ|단호박/호박|南瓜|南瓜|ฟักทอง
        Asparagus|アスパラガス|아스파라거스|芦笋|蘆筍|หน่อไม้ฝรั่ง
        Olives|オリーブ|올리브|橄榄|橄欖|มะกอก
        Capers|ケッパー|케이퍼|刺山柑|酸豆|เคเปอร์
        Parmesan|パルメザンチーズ|파르메산 치즈/파마산 치즈/파르메산|帕玛森奶酪/帕尔马干酪|帕瑪森起司/帕瑪森芝士|พาร์เมซาน/พาเมซาน
        Cheddar|チェダーチーズ|체다 치즈/체다|切达奶酪|切達起司|เชดดาร์
        Feta|フェタチーズ|페타 치즈/페타|菲达奶酪|費達起司|เฟต้า
        Mozzarella|モッツァレラ|모차렐라|马苏里拉奶酪/马苏里拉|莫札瑞拉起司/莫札瑞拉|มอสซาเรลลา
        Cream Cheese|クリームチーズ|크림치즈|奶油奶酪|奶油乳酪|ครีมชีส
        Cheese|チーズ|치즈|奶酪/芝士|起司/芝士/乳酪|ชีส
        Milk|牛乳|우유|牛奶|牛奶|นม/นมสด
        Heavy Cream|生クリーム|생크림|淡奶油|鮮奶油|วิปปิ้งครีม/ครีมสด
        Sour Cream|サワークリーム|사워크림|酸奶油|酸奶油|ซาวร์ครีม/ครีมเปรี้ยว
        Yogurt|ヨーグルト|요거트/요구르트|酸奶|優格/乳酪飲|โยเกิร์ต
        Olive Oil|オリーブオイル/オリーブ油|올리브 오일/올리브유|橄榄油|橄欖油|น้ำมันมะกอก
        Sesame Oil|ごま油|참기름|香油/芝麻油|香油/麻油|น้ำมันงา
        Vegetable Oil|サラダ油/植物油|식용유|植物油/食用油|植物油/沙拉油|น้ำมันพืช
        Coconut Oil|ココナッツオイル|코코넛 오일|椰子油|椰子油|น้ำมันมะพร้าว
        Oil|油|기름|油|油|น้ำมัน
        Butter|バター|버터|黄油|奶油/牛油|เนย
        Garlic|にんにく/ニンニク|마늘|大蒜/蒜末/蒜|大蒜/蒜末/蒜|กระเทียม
        Onion|玉ねぎ/たまねぎ/赤玉ねぎ|양파/적양파|洋葱|洋蔥|หอมใหญ่/หัวหอมใหญ่
        Shallot|エシャロット|샬롯|红葱头|紅蔥頭|หอมแดง
        Scallions|ねぎ/長ねぎ/青ねぎ|대파/쪽파/파|葱花/小葱/葱|蔥花/青蔥/蔥|ต้นหอม
        Leeks|リーキ|리크|韭葱|韭蔥|ต้นกระเทียม
        Ginger|生姜/しょうが|생강|生姜/姜|生薑/薑/老薑|ขิง
        Lemongrass|レモングラス|레몬그라스|香茅|香茅|ตะไคร้
        Chiles|唐辛子/赤唐辛子|고추/청양고추|辣椒|辣椒|พริก
        Cumin|クミン|큐민|孜然|孜然|ยี่หร่า
        Paprika|パプリカパウダー|파프리카 가루|辣椒粉/红椒粉|紅椒粉|พริกปาปริก้า/ปาปริก้า
        Turmeric|ターメリック|강황|姜黄|薑黃|ขมิ้น
        Cinnamon|シナモン|시나몬/계피|肉桂|肉桂|อบเชย
        Black Pepper|黒こしょう/こしょう/黒胡椒/胡椒|후추/흑후추|黑胡椒/胡椒|黑胡椒/胡椒|พริกไทยดำ/พริกไทย
        Nutmeg|ナツメグ|넛맥|肉豆蔻|肉豆蔻|ลูกจันทน์เทศ
        Oregano|オレガノ|오레가노|牛至|奧勒岡|ออริกาโน
        Thyme|タイム|타임|百里香|百里香|ไทม์
        Rosemary|ローズマリー|로즈마리|迷迭香|迷迭香|โรสแมรี่
        Bay Leaf|ローリエ|월계수 잎|香叶|月桂葉/香葉|ใบกระวาน
        Red Pepper Flakes|唐辛子フレーク|페페론치노/레드페퍼 플레이크|辣椒碎/辣椒片|辣椒碎/辣椒片|พริกป่น
        Parsley|パセリ|파슬리|欧芹|巴西利/歐芹|พาร์สลีย์
        Cilantro|パクチー|고수|香菜|香菜/芫荽|ผักชี
        Basil|バジル|바질|罗勒|羅勒/九層塔|โหระพา
        Mint|ミント|민트|薄荷|薄荷|สะระแหน่
        Dill|ディル|딜|莳萝|蒔蘿|ผักชีลาว
        Salt|塩|소금|盐|鹽|เกลือ
        Vinegar|酢|식초|醋|醋|น้ำส้มสายชู
        Apple Cider Vinegar|りんご酢|사과식초/사과 식초|苹果醋|蘋果醋|น้ำส้มสายชูแอปเปิล/แอปเปิลไซเดอร์
        Rice Vinegar|米酢|쌀식초/쌀 식초|米醋|米醋|น้ำส้มสายชูข้าว/น้ำส้มสายชูหมักจากข้าว
        Red Wine Vinegar|赤ワインビネガー|레드 와인 식초|红酒醋|紅酒醋|น้ำส้มสายชูไวน์แดง
        White Wine Vinegar|白ワインビネガー|화이트 와인 식초|白酒醋|白酒醋|น้ำส้มสายชูไวน์ขาว
        Balsamic|バルサミコ酢|발사믹 식초|意大利黑醋/香脂醋|巴薩米克醋|น้ำส้มสายชูบัลซามิก/บัลซามิก
        Lemon|レモン/レモン汁|레몬/레몬즙|柠檬/柠檬汁|檸檬/檸檬汁|เลมอน/น้ำเลมอน
        Lime|ライム/ライム果汁|라임/라임즙|青柠|萊姆/青檸|มะนาว/น้ำมะนาว
        Orange|オレンジ|오렌지|橙子|柳橙/橙|ส้ม
        Chicken Broth|チキンブロス/鶏がらスープ/チキンスープ|치킨 스톡/닭 육수|鸡汤/鸡高汤|雞湯/雞高湯|น้ำซุปไก่/น้ำสต๊อกไก่
        Vegetable Broth|野菜ブロス/野菜だし|채소 육수/야채 육수|蔬菜高汤/蔬菜汤|蔬菜高湯/蔬菜湯|น้ำซุปผัก/น้ำสต๊อกผัก
        Beef Broth|ビーフブロス|소고기 육수|牛肉高汤|牛肉高湯|น้ำซุปเนื้อ
        Dashi|だし汁/だし|다시 육수|出汁|高湯柴魚/柴魚高湯|น้ำซุปดาชิ/ดาชิ
        Coconut Milk|ココナッツミルク|코코넛 밀크|椰奶/椰浆|椰奶/椰漿|กะทิ
        White Wine|白ワイン|화이트 와인|白葡萄酒|白葡萄酒|ไวน์ขาว
        Red Wine|赤ワイン|레드 와인|红葡萄酒/红酒|紅葡萄酒/紅酒|ไวน์แดง
        Mirin|みりん|미림/맛술|味醂|味醂|มิริน
        Sake|酒/料理酒|청주|清酒|清酒|สาเก
        Water|水|물|清水/水|清水/水|น้ำเปล่า/น้ำ
        Soy Sauce|醤油/しょうゆ|간장|酱油/生抽|醬油/生抽|ซีอิ๊วขาว/ซีอิ๊ว/ซอสถั่วเหลือง
        Fish Sauce|ナンプラー|피시소스/액젓|鱼露|魚露|น้ำปลา
        Miso|味噌/みそ|미소 된장/된장|味噌|味噌|มิโซะ
        Mustard|マスタード|머스터드/겨자|芥末酱|芥末醬|มัสตาร์ด
        Tomato Paste|トマトペースト|토마토 페이스트|番茄膏|番茄糊/番茄膏|ซอสมะเขือเทศเข้มข้น
        Tomato Sauce|トマトソース|토마토 소스/토마토소스|番茄酱汁|番茄醬汁|ซอสมะเขือเทศ
        Honey|はちみつ/蜂蜜|꿀|蜂蜜|蜂蜜|น้ำผึ้ง
        Sugar|砂糖|설탕|白糖/糖|白糖/砂糖/糖|น้ำตาล/น้ำตาลทราย
        Cornstarch|コーンスターチ/片栗粉|옥수수 전분/전분|玉米淀粉/淀粉|玉米粉/太白粉|แป้งข้าวโพด
        Baking Powder|ベーキングパウダー|베이킹파우더|泡打粉|泡打粉|ผงฟู
        Yeast|イースト|이스트|酵母|酵母|ยีสต์
        Vanilla|バニラ|바닐라|香草|香草|วานิลลา
        Apple|りんご|사과|苹果|蘋果|แอปเปิล
        Chocolate|チョコレート|초콜릿|巧克力|巧克力|ช็อกโกแลต
        """),
    ]
}
