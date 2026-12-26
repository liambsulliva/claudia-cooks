//
//  RecipePageWords.swift
//  claudia-cooks
//

import Foundation

//* the words the app itself puts on a recipe's page, ready in every language recipes are written in
struct RecipePageWords: Equatable, Sendable {
    let ingredients: String
    let steps: String
    let tips: String
    let nutrition: String
    let servings: String
    let calories: String
    let protein: String
    let carbs: String
    let fat: String
    let perServing: String
    let noIngredients: String
    let noSteps: String
    let estimated: String
    let estimatedCost: String
    let used: String
    let toBuy: String
    let notPriced: String

    fileprivate init(_ list: String) {
        let words = list.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        ingredients = words[0]
        steps = words[1]
        tips = words[2]
        nutrition = words[3]
        servings = words[4]
        calories = words[5]
        protein = words[6]
        carbs = words[7]
        fat = words[8]
        perServing = words[9]
        noIngredients = words[10]
        noSteps = words[11]
        estimated = words[12]
        estimatedCost = words[13]
        used = words[14]
        toBuy = words[15]
        notPriced = words[16]
    }

    //* such as "$1.62 per serving", which keeps the capital a German noun has
    func amountPerServing(_ amount: String) -> String {
        "\(amount) \(perServing.prefix(1).lowercased())\(perServing.dropFirst())"
    }

    fileprivate static let all: [RecipeGenerationLanguage: RecipePageWords] = Dictionary(
        uniqueKeysWithValues: RecipeGenerationLanguage.allCases.map { ($0, RecipePageWords(list(for: $0))) }
    )

    //! a page's headings are read back to tell its language, so no two languages may share both of the first two words
    private static func list(for language: RecipeGenerationLanguage) -> String {
        switch language {
        case .english: "Ingredients|Steps|Tips|Nutrition|Servings|Calories|Protein|Carbs|Fat|Per serving|No ingredients generated yet.|No steps generated yet.|Estimated|Estimated cost|Used|To buy|Not priced"
        case .spanish: "Ingredientes|Pasos|Consejos|Información nutricional|Porciones|Calorías|Proteínas|Carbohidratos|Grasas|Por porción|Aún no hay ingredientes.|Aún no hay pasos.|Estimado|Costo estimado|Usado|Por comprar|Sin precio"
        case .french: "Ingrédients|Étapes|Conseils|Valeurs nutritionnelles|Portions|Calories|Protéines|Glucides|Lipides|Par portion|Pas encore d'ingrédients.|Pas encore d'étapes.|Estimation|Coût estimé|Utilisé|À acheter|Sans prix"
        case .german: "Zutaten|Zubereitung|Tipps|Nährwerte|Portionen|Kalorien|Eiweiß|Kohlenhydrate|Fett|Pro Portion|Noch keine Zutaten.|Noch keine Schritte.|Geschätzt|Geschätzte Kosten|Verbraucht|Einkauf|Ohne Preis"
        case .italian: "Ingredienti|Preparazione|Consigli|Valori nutrizionali|Porzioni|Calorie|Proteine|Carboidrati|Grassi|Per porzione|Ancora nessun ingrediente.|Ancora nessun passaggio.|Stima|Costo stimato|Usato|Da comprare|Senza prezzo"
        case .portuguese: "Ingredientes|Modo de preparo|Dicas|Informação nutricional|Porções|Calorias|Proteínas|Carboidratos|Gorduras|Por porção|Ainda não há ingredientes.|Ainda não há passos.|Estimativa|Custo estimado|Usado|A comprar|Sem preço"
        case .japanese: "材料|作り方|コツ|栄養成分|人数|カロリー|たんぱく質|炭水化物|脂質|1人分|材料はまだありません。|手順はまだありません。|推定値|推定費用|使用分|購入額|価格なし"
        case .korean: "재료|만드는 법|팁|영양 정보|인분|칼로리|단백질|탄수화물|지방|1인분 기준|아직 재료가 없습니다.|아직 조리 순서가 없습니다.|추정치|예상 비용|사용분|구매 비용|가격 없음"
        case .simplifiedChinese: "食材|步骤|小贴士|营养成分|份数|热量|蛋白质|碳水|脂肪|每份|还没有食材。|还没有步骤。|估算值|估算费用|用量费用|购买费用|无价格"
        case .dutch: "Ingrediënten|Bereiding|Tips|Voedingswaarde|Porties|Calorieën|Eiwit|Koolhydraten|Vet|Per portie|Nog geen ingrediënten.|Nog geen stappen.|Geschat|Geschatte kosten|Gebruikt|Te kopen|Zonder prijs"
        case .traditionalChinese: "食材|步驟|小貼士|營養成分|份量|熱量|蛋白質|碳水|脂肪|每份|還沒有食材。|還沒有步驟。|估算值|估算費用|用量費用|購買費用|無價格"
        case .polish: "Składniki|Przygotowanie|Wskazówki|Wartości odżywcze|Porcje|Kalorie|Białko|Węglowodany|Tłuszcz|Na porcję|Nie ma jeszcze składników.|Nie ma jeszcze kroków.|Szacunkowo|Szacunkowy koszt|Zużyte|Do kupienia|Bez ceny"
        case .swedish: "Ingredienser|Gör så här|Råd|Näringsvärde|Portioner|Kalorier|Protein|Kolhydrater|Fett|Per portion|Inga ingredienser än.|Inga steg än.|Uppskattat|Uppskattad kostnad|Använt|Att köpa|Utan pris"
        case .danish: "Ingredienser|Fremgangsmåde|Tips|Næringsindhold|Portioner|Kalorier|Protein|Kulhydrater|Fedt|Pr. portion|Ingen ingredienser endnu.|Ingen trin endnu.|Anslået|Anslået pris|Brugt|At købe|Uden pris"
        case .norwegian: "Ingredienser|Fremgangsmåte|Tips|Næringsinnhold|Porsjoner|Kalorier|Protein|Karbohydrater|Fett|Per porsjon|Ingen ingredienser ennå.|Ingen trinn ennå.|Anslått|Anslått kostnad|Brukt|Å kjøpe|Uten pris"
        case .finnish: "Ainekset|Ohjeet|Vinkit|Ravintoarvot|Annokset|Kalorit|Proteiini|Hiilihydraatit|Rasva|Annosta kohti|Ei vielä aineksia.|Ei vielä vaiheita.|Arvio|Arvioitu hinta|Käytetty|Ostettava|Ilman hintaa"
        case .czech: "Ingredience|Postup|Tipy|Nutriční hodnoty|Porce|Kalorie|Bílkoviny|Sacharidy|Tuky|Na porci|Zatím žádné ingredience.|Zatím žádné kroky.|Odhad|Odhadovaná cena|Spotřebováno|K nákupu|Bez ceny"
        case .romanian: "Ingrediente|Mod de preparare|Sfaturi|Valori nutriționale|Porții|Calorii|Proteine|Carbohidrați|Grăsimi|Per porție|Încă nu sunt ingrediente.|Încă nu sunt pași.|Estimare|Cost estimat|Folosit|De cumpărat|Fără preț"
        case .turkish: "Malzemeler|Yapılışı|Püf noktaları|Besin değerleri|Porsiyon|Kalori|Protein|Karbonhidrat|Yağ|Porsiyon başına|Henüz malzeme yok.|Henüz adım yok.|Tahmini|Tahmini maliyet|Kullanılan|Alınacak|Fiyatsız"
        case .russian: "Ингредиенты|Приготовление|Советы|Пищевая ценность|Порции|Калории|Белки|Углеводы|Жиры|На порцию|Ингредиентов пока нет.|Шагов пока нет.|Приблизительно|Примерная стоимость|Использовано|К покупке|Без цены"
        case .ukrainian: "Інгредієнти|Приготування|Поради|Харчова цінність|Порції|Калорії|Білки|Вуглеводи|Жири|На порцію|Інгредієнтів поки немає.|Кроків поки немає.|Приблизно|Приблизна вартість|Використано|До купівлі|Без ціни"
        case .indonesian: "Bahan|Langkah|Kiat|Informasi gizi|Porsi|Kalori|Protein|Karbohidrat|Lemak|Per porsi|Belum ada bahan.|Belum ada langkah.|Perkiraan|Perkiraan biaya|Terpakai|Perlu dibeli|Tanpa harga"
        case .vietnamese: "Nguyên liệu|Cách làm|Mẹo|Giá trị dinh dưỡng|Khẩu phần|Calo|Chất đạm|Tinh bột|Chất béo|Mỗi khẩu phần|Chưa có nguyên liệu.|Chưa có bước nào.|Ước tính|Chi phí ước tính|Đã dùng|Cần mua|Chưa có giá"
        case .thai: "ส่วนผสม|วิธีทำ|เคล็ดลับ|ข้อมูลโภชนาการ|ที่เสิร์ฟ|แคลอรี|โปรตีน|คาร์โบไฮเดรต|ไขมัน|ต่อหนึ่งที่|ยังไม่มีส่วนผสม|ยังไม่มีขั้นตอน|ค่าประมาณ|ค่าใช้จ่ายโดยประมาณ|ที่ใช้|ที่ต้องซื้อ|ไม่มีราคา"
        case .hindi: "सामग्री|विधि|सुझाव|पोषण|सर्विंग|कैलोरी|प्रोटीन|कार्ब्स|वसा|प्रति सर्विंग|अभी कोई सामग्री नहीं है।|अभी कोई चरण नहीं है।|अनुमानित|अनुमानित लागत|इस्तेमाल|खरीदना है|बिना कीमत"
        }
    }

    // MARK: - Reading a page

    private var headings: [(word: String, weight: Int)] {
        [(ingredients, 8), (steps, 4), (tips, 2), (nutrition, 1)]
    }

    private static let weights: [String: [(language: RecipeGenerationLanguage, weight: Int)]] = {
        var weights: [String: [(language: RecipeGenerationLanguage, weight: Int)]] = [:]
        for language in RecipeGenerationLanguage.allCases {
            for (word, weight) in language.pageWords.headings {
                weights[ModelText.squashed(word), default: []].append((language, weight))
            }
        }
        return weights
    }()

    //* the language whose headings a page has the most of, where the first two headings count most, or English when none are known
    static func language(ofHeadings headings: [String]) -> RecipeGenerationLanguage {
        var scores: [RecipeGenerationLanguage: Int] = [:]
        for heading in Set(headings.map(ModelText.squashed)) {
            for (language, weight) in weights[heading] ?? [] { scores[language, default: 0] += weight }
        }
        let best = scores.values.max() ?? 0
        return best == 0 ? .english : RecipeGenerationLanguage.allCases.first { scores[$0] == best } ?? .english
    }

    private static let emptyLines = Set(RecipeGenerationLanguage.allCases.flatMap {
        [$0.pageWords.noIngredients.lowercased(), $0.pageWords.noSteps.lowercased()]
    } + ["no tips generated yet.", "no nutrition generated yet.", "no selections yet."])

    //* whether a line is the app's own note about an empty list
    static func isEmptyListNote(_ line: String) -> Bool {
        emptyLines.contains(line.lowercased())
    }
}

extension RecipeGenerationLanguage {
    var pageWords: RecipePageWords { RecipePageWords.all[self]! }
}
