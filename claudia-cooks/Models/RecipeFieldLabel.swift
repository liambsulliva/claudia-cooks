//
//  RecipeFieldLabel.swift
//  claudia-cooks
//

import Foundation

nonisolated enum RecipeField: Sendable {
    case title
    case summary
    case ingredients
    case steps
    case tips
    case nutrition
    case extras
    case servings
    //* times, cuisine and the like, which the paper has no place for
    case detail

    var isList: Bool { self == .ingredients || self == .steps || self == .tips }
}

//* finds the part of a recipe that a line or a JSON key names, in any of the app's languages
nonisolated struct RecipeFieldLabel: Equatable, Sendable {
    var field: RecipeField
    //* what follows the label on its own line
    var value: String
    //* one note in passing, as in "Tip: rest it", which leaves the list around it open
    var isPassing = false

    private static let names: [(RecipeField, String)] = [
        (.title, """
        title name dish dishname dishtitle recipe recipename recipetitle titulo nombre receta titre nom recette titel \
        gericht rezept titolo nome ricetta receita タイトル 料理名 レシピ名 제목 요리명 요리이름 标题 菜名 名称 naam gerecht recept
        """),
        (.summary, """
        summary description overview intro introduction tagline subtitle blurb shortdescription resumen descripcion resume \
        zusammenfassung beschreibung kurzbeschreibung riassunto descrizione sintesi resumo descricao 概要 説明 紹介 요약 설명 소개 \
        简介 概述 描述 摘要 samenvatting beschrijving omschrijving
        """),
        (.ingredients, """
        ingredients ingredient ingredientlist ingredientslist whatyouneed whatyoullneed youwillneed youllneed shoppinglist \
        ingredientes zutaten zutatenliste ingredienti 材料 食材 原料 配料 재료 ingredienten
        """),
        (.steps, """
        steps step instructions instruction directions direction method procedure preparation preparationsteps stepbystep \
        howtomake howtomakeit howtocook cookingsteps cookinginstructions cookingmethod pasos instrucciones preparacion \
        elaboracion procedimiento etapes marcheasuivre schritte anleitung zubereitung passaggi istruzioni preparazione \
        procedimento passos instrucoes preparo mododepreparo mododefazer preparacao 手順 作り方 調理手順 方法 만드는법 만드는방법 \
        조리법 조리순서 순서 步骤 做法 制作步骤 烹饪步骤 stappen instructies bereiding bereidingswijze werkwijze
        """),
        (.tips, """
        tips tip notes note cheftips chefstips cheftip chefstip chefsnotes chefsnote cooksnotes cooksnote protips protip hints hint \
        tipsandnotes tipsnotes kitchentips cookingtips helpfultips recipenotes consejos consejo trucos notas astuces astuce \
        conseils conseil remarques tipps tipp hinweise hinweis consigli consiglio suggerimenti dicas dica observacoes \
        コツ ポイント ヒント メモ 팁 요령 참고 小贴士 小窍门 提示 贴士 技巧 opmerkingen
        """),
        (.nutrition, """
        nutrition nutritionfacts nutritionalfacts nutritioninfo nutritioninformation nutritionalinformation nutritionalinfo \
        nutritionperserving perserving macros macro macronutrients nutrients nutricion informacionnutricional valoresnutricionales \
        valeursnutritionnelles nutritionnel nahrwerte nahrwertangaben valorinutrizionali informacaonutricional \
        informacoesnutricionais 栄養 栄養成分 栄養価 영양 영양성분 영양정보 营养 营养成分 营养信息 voedingswaarde voedingswaarden
        """),
        (.extras, "extras extra additional additionalsections optionalsections othersections sections"),
        (.servings, """
        servings serving serves yield yields makes portions porciones raciones portionen porzioni porcoes 人数 分量 인분 份数 \
        porties personen
        """),
        (.detail, """
        preptime preparationtime cooktime cookingtime bakingtime totaltime activetime time difficulty cuisine course framework \
        tiempo temps zeit tempo tijd dificultad difficulte schwierigkeit difficolta dificuldade 調理時間 조리시간 烹饪时间 难度 난이도 難易度
        """)
    ]

    private static let fieldsByName: [String: RecipeField] = {
        var fields: [String: RecipeField] = [:]
        for (field, list) in names + RecipeLanguageWords.labels {
            for name in list.split(whereSeparator: \.isWhitespace) {
                fields[ModelText.squashed(String(name))] = fields[ModelText.squashed(String(name))] ?? field
            }
        }
        return fields
    }()

    private static let passingNames: Set<String> = Set(
        ["tip", "note", "protip", "cheftip", "chefstip", "chefsnote", "cooksnote", "hint", "consejo", "astuce", "conseil", "tipp",
         "hinweis", "consiglio", "dica"] + RecipeLanguageWords.passingLabels.map(ModelText.squashed)
    )

    private static let markers: [String: RecipeField] = [
        "t": .title, "s": .summary, "i": .ingredients, "p": .steps, "k": .tips, "n": .nutrition, "x": .extras
    ]

    static func field(named name: String) -> RecipeField? {
        fieldsByName[ModelText.squashed(name)]
    }

    //* whether a line still streaming in could turn into a label
    static func mayBecome(_ text: String) -> Bool {
        let start = ModelText.squashed(text)
        return !start.isEmpty && fieldsByName.keys.contains { $0.hasPrefix(start) }
    }

    private static let colonMarker = ModelPattern(#"^([tsipknx])\s*[:：︰]\s*(.*)$"#)
    private static let looseMarker = ModelPattern(#"^([TSIPKNX])(?:(?:\s+[-–—]|[.)])\s+(.*)|[.)])$"#, options: [])
    private static let countedNutrition = ModelPattern(#"^N\s+(\d.*)$"#, options: [])
    private static let colonLabel = ModelPattern(#"^([^:：︰]{1,48}?)\s*[:：︰]\s*(.*)$"#)
    private static let dashLabel = ModelPattern(#"^(\p{L}[\p{L} ]{1,24}?)\s+[-–—]\s+(.+)$"#)
    private static let note = ModelPattern(#"\s*[(（\[][^)）\]]*[)）\]]?\s*"#)

    //* the label a line opens with, where line has no list mark, heading mark or emphasis left on it
    static func match(_ text: String, isHeading: Bool) -> RecipeFieldLabel? {
        if let marker = markers[text.lowercased()] {
            return RecipeFieldLabel(field: marker, value: "")
        }
        if let groups = colonMarker.groups(in: text) ?? looseMarker.groups(in: text),
           let marker = groups[1].flatMap({ markers[$0.lowercased()] }) {
            return RecipeFieldLabel(field: marker, value: groups[2] ?? "")
        }

        // "N 2 servings" has lost its colon
        if let groups = countedNutrition.groups(in: text) { return RecipeFieldLabel(field: .nutrition, value: groups[1] ?? "") }

        if let groups = colonLabel.groups(in: text), let name = groups[1] {
            let value = groups[2] ?? ""
            if let field = named(name) {
                let isPassing = !value.isEmpty && passingNames.contains(ModelText.squashed(name))
                return RecipeFieldLabel(field: field, value: value, isPassing: isPassing)
            }
            return value.isEmpty ? mentioned(in: name) : nil
        }
        if isHeading, let groups = dashLabel.groups(in: text), let name = groups[1], let field = named(name) {
            return RecipeFieldLabel(field: field, value: groups[2] ?? "")
        }
        if let field = named(text), isHeading || field.isList || field == .nutrition {
            return RecipeFieldLabel(field: field, value: "")
        }
        return isHeading ? mentioned(in: text) : nil
    }

    //* the list or the nutrition that a heading on the paper opens, with "Method", "Zutaten:" and "Ingredients (serves 4)" among them
    static func section(named heading: String) -> RecipeField? {
        match(heading.trimmingCharacters(in: CharacterSet(charactersIn: "#*_ ")), isHeading: true).flatMap { label in
            label.value.isEmpty && (label.field.isList || label.field == .nutrition) ? label.field : nil
        }
    }

    private static func named(_ name: String) -> RecipeField? {
        field(named: name) ?? field(named: note.replacing(in: name, with: " "))
    }

    private static let mentions: [String: RecipeField] = [
        "ingredients": .ingredients, "instructions": .steps, "directions": .steps, "steps": .steps, "method": .steps,
        "tips": .tips, "notes": .tips, "nutrition": .nutrition, "macros": .nutrition
    ]

    //* a heading such as "Here are the ingredients" or "Step by step instructions", which holds one label among other words
    private static func mentioned(in text: String) -> RecipeFieldLabel? {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        guard words.count <= 8 else { return nil }
        let fields = words.compactMap { mentions[$0] }
        guard let field = fields.first, fields.allSatisfy({ $0 == field }) else { return nil }
        return RecipeFieldLabel(field: field, value: "")
    }
}
