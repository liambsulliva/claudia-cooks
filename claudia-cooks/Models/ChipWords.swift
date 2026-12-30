//
//  ChipWords.swift
//  claudia-cooks
//

import Foundation

//* the words the chip modal and the timer tags show, ready in every language recipes are written in
struct ChipWords: Equatable, Sendable {
    let sameAs: String
    let ends: String
    let timeLeft: String
    let start: String
    let pause: String
    let resume: String
    let reset: String
    let close: String
    let dismiss: String
    let done: String
    let paused: String
    let timer: String
    let us: String
    let metric: String
    let volume: String
    let weight: String
    let count: String
    let half: String
    let double: String
    let fahrenheit: String
    let celsius: String
    let gasMark: String
    let ovenHeat: String
    let veryLow: String
    let low: String
    let moderate: String
    let hot: String
    let veryHot: String

    let locale: Locale
    //* joins the two numbers of a range, as in 60 to 120 minutes
    let to: String
    //* joins two whole ends, as in 1 hour to 1 hour 30 minutes
    let spacedTo: String
    //* goes between the parts of a time, which Japanese and Chinese write as one word
    let timeGap: String
    fileprivate let plural: Plural
    fileprivate let units: [ChipMeasure.Unit: [String]]

    fileprivate enum Plural {
        case aboveOne, fromTwo, onlyOne, eastSlavic, polish, czech
    }

    fileprivate init(_ list: String, units unitList: String, language: RecipeGenerationLanguage) {
        let words = list.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        precondition(words.count == 28, "\(language) has \(words.count) chip words")
        sameAs = words[0]
        ends = words[1]
        timeLeft = words[2]
        start = words[3]
        pause = words[4]
        resume = words[5]
        reset = words[6]
        close = words[7]
        dismiss = words[8]
        done = words[9]
        paused = words[10]
        timer = words[11]
        us = words[12]
        metric = words[13]
        volume = words[14]
        weight = words[15]
        count = words[16]
        half = words[17]
        double = words[18]
        fahrenheit = words[19]
        celsius = words[20]
        gasMark = words[21]
        ovenHeat = words[22]
        veryLow = words[23]
        low = words[24]
        moderate = words[25]
        hot = words[26]
        veryHot = words[27]

        let names = unitList.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        precondition(names.count == Self.unitOrder.count, "\(language) has \(names.count) unit names")
        units = Dictionary(uniqueKeysWithValues: zip(Self.unitOrder, names.map { $0.components(separatedBy: "/") }))

        locale = language.locale
        to = language == .english ? " to " : "–"
        spacedTo = language == .english ? " to " : " – "
        timeGap = [.japanese, .simplifiedChinese, .traditionalChinese].contains(language) ? "" : " "
        plural = switch language {
        case .french, .portuguese: .fromTwo
        case .finnish: .onlyOne
        case .russian, .ukrainian: .eastSlavic
        case .polish: .polish
        case .czech: .czech
        default: .aboveOne
        }
    }

    static let unitOrder: [ChipMeasure.Unit] = [
        .teaspoon, .tablespoon, .fluidOunce, .cup, .pint, .quart, .gallon, .ounce, .pound, .inch,
        .gram, .kilogram, .milliliter, .liter, .centimeter, .millimeter
    ]

    static let english = RecipeGenerationLanguage.english.chipWords

    // MARK: - Writing

    //* the number as the language writes it, as in 0,95 for 0.95
    func number(_ text: String) -> String {
        text.replacing(".", with: locale.decimalSeparator ?? ".")
    }

    //* an amount with its unit, where # in a unit's name marks where the number goes, as in 大さじ#
    func amount(_ number: String, _ unit: ChipMeasure.Unit, value: Double) -> String {
        let number = self.number(number)
        guard let forms = units[unit] else { return number + " " + unit.names[0] }
        let name = form(of: forms, value: value)
        return name.contains("#") ? name.replacing("#", with: number) : number + " " + name
    }

    //* the unit's name beside that many, or nil for a unit the cards don't show
    func name(of unit: ChipMeasure.Unit, value: Double) -> String? { units[unit].map { form(of: $0, value: value) } }

    func form(of forms: [String], value: Double) -> String { forms[min(form(for: value, of: forms.count), forms.count - 1)] }

    //* one, few, many and a fraction for Slavic names, one and the rest for two names
    private func form(for value: Double, of count: Int) -> Int {
        guard count > 1 else { return 0 }
        let isWhole = abs(value - value.rounded()) < 0.001
        guard count == 4 else {
            return switch plural {
            case .fromTwo: value < 1.999 ? 0 : 1
            case .onlyOne: isWhole && value.rounded() == 1 ? 0 : 1
            default: value > 1.001 ? 1 : 0
            }
        }
        guard isWhole else { return 3 }
        let whole = Int(value.rounded())
        let isFew = (2...4).contains(whole % 10) && !(12...14).contains(whole % 100)
        switch plural {
        case .eastSlavic:
            if whole % 10 == 1, whole % 100 != 11 { return 0 }
            return isFew ? 1 : 2
        case .czech:
            return whole == 1 ? 0 : (2...4).contains(whole) ? 1 : 2
        default:
            return whole == 1 ? 0 : isFew ? 1 : 2
        }
    }

    //* a count of whole time units, as in 90 minutes or 1,5 Stunden
    func time(_ value: Double, _ unit: Duration.UnitsFormatStyle.Unit) -> String {
        let seconds: Double = switch unit {
        case .weeks: 604_800
        case .days: 86_400
        case .hours: 3600
        case .minutes: 60
        default: 1
        }
        let style = Duration.UnitsFormatStyle(
            allowedUnits: [unit], width: .wide, maximumUnitCount: 1, fractionalPart: .init(lengthLimits: 0...2)
        )
        return Duration.milliseconds(Int64((value * seconds * 1000).rounded())).formatted(style.locale(locale))
    }

    // MARK: - Every language

    fileprivate static let all: [RecipeGenerationLanguage: ChipWords] = Dictionary(
        uniqueKeysWithValues: RecipeGenerationLanguage.allCases.map { ($0, ChipWords(list(for: $0), units: unitList(for: $0), language: $0)) }
    )

    //! a label shows beside a value in a card 280 points wide, so each one has to stay short
    private static func list(for language: RecipeGenerationLanguage) -> String {
        switch language {
        case .english: "Same as|Ends|Time left|Start|Pause|Resume|Reset|Close|Dismiss|Done|paused|Timer|US|Metric|Volume|Weight|Count|Half|Double|Fahrenheit|Celsius|Gas mark|Oven heat|Very low|Low|Moderate|Hot|Very hot"
        case .spanish: "Equivale a|Termina|Tiempo restante|Iniciar|Pausar|Reanudar|Restablecer|Cerrar|Quitar|Listo|en pausa|Temporizador|EE. UU.|Métrico|Volumen|Peso|Unidades|Mitad|Doble|Fahrenheit|Celsius|Marca de gas|Horno|Muy bajo|Bajo|Moderado|Alto|Muy alto"
        case .french: "Soit|Fin|Temps restant|Démarrer|Pause|Reprendre|Réinitialiser|Fermer|Retirer|Terminé|en pause|Minuteur|É.-U.|Métrique|Volume|Poids|Nombre|Moitié|Double|Fahrenheit|Celsius|Gaz (R.-U.)|Four|Très doux|Doux|Moyen|Chaud|Très chaud"
        case .german: "Entspricht|Fertig um|Restzeit|Starten|Pausieren|Fortsetzen|Zurücksetzen|Schließen|Entfernen|Fertig|pausiert|Timer|US|Metrisch|Volumen|Gewicht|Anzahl|Hälfte|Doppelt|Fahrenheit|Celsius|Gasstufe (UK)|Ofenhitze|Sehr schwach|Schwach|Mittel|Stark|Sehr stark"
        case .italian: "Pari a|Fine|Tempo rimasto|Avvia|Pausa|Riprendi|Azzera|Chiudi|Rimuovi|Finito|in pausa|Timer|USA|Metrico|Volume|Peso|Quantità|Metà|Doppio|Fahrenheit|Celsius|Gas (UK)|Forno|Molto basso|Basso|Moderato|Caldo|Molto caldo"
        case .portuguese: "Equivale a|Termina|Tempo restante|Iniciar|Pausar|Retomar|Redefinir|Fechar|Remover|Pronto|pausado|Timer|EUA|Métrico|Volume|Peso|Quantidade|Metade|Dobro|Fahrenheit|Celsius|Gás (RU)|Forno|Muito baixo|Baixo|Médio|Alto|Muito alto"
        case .japanese: "換算|終了時刻|残り時間|開始|一時停止|再開|リセット|閉じる|削除|完了|一時停止中|タイマー|米国|メートル法|容量|重さ|個数|半量|倍量|華氏|摂氏|ガスマーク|オーブン|かなり低温|低温|中温|高温|かなり高温"
        case .korean: "환산|종료 시각|남은 시간|시작|일시정지|재개|재설정|닫기|제거|완료|일시정지됨|타이머|미국식|미터법|부피|무게|개수|절반|두 배|화씨|섭씨|가스 마크|오븐 온도|매우 낮음|낮음|중간|높음|매우 높음"
        case .simplifiedChinese: "换算|结束时间|剩余时间|开始|暂停|继续|重置|关闭|移除|完成|已暂停|计时器|美制|公制|体积|重量|数量|一半|双倍|华氏|摄氏|燃气档|烤箱火力|很低|低|中|高|很高"
        case .traditionalChinese: "換算|結束時間|剩餘時間|開始|暫停|繼續|重設|關閉|移除|完成|已暫停|計時器|美制|公制|體積|重量|數量|一半|雙倍|華氏|攝氏|燃氣檔|烤箱火力|很低|低|中|高|很高"
        case .dutch: "Gelijk aan|Klaar om|Resterende tijd|Start|Pauzeer|Hervat|Opnieuw|Sluit|Verwijder|Klaar|gepauzeerd|Timer|VS|Metrisch|Volume|Gewicht|Aantal|Helft|Dubbel|Fahrenheit|Celsius|Gasstand|Oven|Zeer laag|Laag|Matig|Heet|Zeer heet"
        case .polish: "Czyli|Koniec o|Pozostało|Start|Pauza|Wznów|Wyzeruj|Zamknij|Usuń|Gotowe|wstrzymany|Minutnik|USA|Metryczne|Objętość|Waga|Liczba|Połowa|Podwójnie|Fahrenheit|Celsjusz|Gaz (UK)|Piekarnik|Bardzo słaby|Słaby|Umiarkowany|Gorący|Bardzo gorący"
        case .swedish: "Samma som|Klar kl.|Tid kvar|Starta|Pausa|Fortsätt|Nollställ|Stäng|Ta bort|Klar|pausad|Timer|USA|Metriskt|Volym|Vikt|Antal|Hälften|Dubbelt|Fahrenheit|Celsius|Gas (UK)|Ugn|Mycket låg|Låg|Medel|Hög|Mycket hög"
        case .danish: "Svarer til|Færdig kl.|Tid tilbage|Start|Pause|Genoptag|Nulstil|Luk|Fjern|Færdig|på pause|Nedtælling|USA|Metrisk|Volumen|Vægt|Antal|Halvdelen|Dobbelt|Fahrenheit|Celsius|Gas (UK)|Ovn|Meget lav|Lav|Middel|Høj|Meget høj"
        case .norwegian: "Tilsvarer|Ferdig kl.|Tid igjen|Start|Pause|Fortsett|Nullstill|Lukk|Fjern|Ferdig|på pause|Tidtaker|USA|Metrisk|Volum|Vekt|Antall|Halvparten|Dobbelt|Fahrenheit|Celsius|Gass (UK)|Ovn|Svært lav|Lav|Middels|Høy|Svært høy"
        case .finnish: "Sama kuin|Valmis klo|Aikaa jäljellä|Käynnistä|Tauko|Jatka|Nollaa|Sulje|Poista|Valmis|tauolla|Ajastin|USA|Metrinen|Tilavuus|Paino|Määrä|Puolet|Kaksinkertainen|Fahrenheit|Celsius|Kaasu (UK)|Uuni|Hyvin mieto|Mieto|Keskilämpö|Kuuma|Hyvin kuuma"
        case .czech: "Odpovídá|Konec v|Zbývá|Spustit|Pozastavit|Pokračovat|Vynulovat|Zavřít|Odstranit|Hotovo|pozastaveno|Minutka|USA|Metrické|Objem|Hmotnost|Počet|Polovina|Dvojnásobek|Fahrenheit|Celsius|Plyn (UK)|Trouba|Velmi nízká|Nízká|Střední|Vysoká|Velmi vysoká"
        case .romanian: "Echivalent|Gata la|Timp rămas|Pornește|Pauză|Reia|Resetează|Închide|Elimină|Gata|în pauză|Temporizator|SUA|Metric|Volum|Greutate|Număr|Jumătate|Dublu|Fahrenheit|Celsius|Gaz (UK)|Cuptor|Foarte mic|Mic|Mediu|Mare|Foarte mare"
        case .turkish: "Yani|Bitiş|Kalan süre|Başlat|Duraklat|Devam et|Sıfırla|Kapat|Kaldır|Bitti|duraklatıldı|Zamanlayıcı|ABD|Metrik|Hacim|Ağırlık|Adet|Yarısı|İki katı|Fahrenhayt|Santigrat|Gaz (BK)|Fırın|Çok düşük|Düşük|Orta|Yüksek|Çok yüksek"
        case .russian: "То есть|Готово в|Осталось|Старт|Пауза|Продолжить|Сбросить|Закрыть|Убрать|Готово|на паузе|Таймер|США|Метрические|Объём|Вес|Количество|Половина|Вдвое больше|Фаренгейт|Цельсий|Газ (брит.)|Нагрев духовки|Очень слабый|Слабый|Умеренный|Сильный|Очень сильный"
        case .ukrainian: "Тобто|Готово о|Залишилось|Старт|Пауза|Продовжити|Скинути|Закрити|Прибрати|Готово|на паузі|Таймер|США|Метричні|Об’єм|Вага|Кількість|Половина|Удвічі більше|Фаренгейт|Цельсій|Газ (брит.)|Нагрів духовки|Дуже слабкий|Слабкий|Помірний|Сильний|Дуже сильний"
        case .indonesian: "Sama dengan|Selesai pukul|Sisa waktu|Mulai|Jeda|Lanjutkan|Atur ulang|Tutup|Hapus|Selesai|dijeda|Timer|AS|Metrik|Volume|Berat|Jumlah|Setengah|Dua kali|Fahrenheit|Celsius|Gas (Inggris)|Panas oven|Sangat rendah|Rendah|Sedang|Tinggi|Sangat tinggi"
        case .vietnamese: "Tương đương|Xong lúc|Còn lại|Bắt đầu|Tạm dừng|Tiếp tục|Đặt lại|Đóng|Bỏ|Xong|đã tạm dừng|Hẹn giờ|Mỹ|Hệ mét|Thể tích|Khối lượng|Số lượng|Một nửa|Gấp đôi|Độ F|Độ C|Mức gas (Anh)|Lò nướng|Rất thấp|Thấp|Vừa|Cao|Rất cao"
        case .thai: "เท่ากับ|เสร็จเวลา|เวลาที่เหลือ|เริ่ม|หยุดชั่วคราว|ทำต่อ|รีเซ็ต|ปิด|นำออก|เสร็จแล้ว|หยุดอยู่|ตัวจับเวลา|สหรัฐฯ|เมตริก|ปริมาตร|น้ำหนัก|จำนวน|ครึ่งหนึ่ง|สองเท่า|ฟาเรนไฮต์|เซลเซียส|ระดับแก๊ส|ไฟเตาอบ|ต่ำมาก|ต่ำ|ปานกลาง|สูง|สูงมาก"
        case .hindi: "यानी|खत्म होगा|बचा समय|शुरू करें|रोकें|जारी रखें|रीसेट करें|बंद करें|हटाएँ|हो गया|रुका हुआ|टाइमर|अमेरिकी|मीट्रिक|आयतन|वज़न|गिनती|आधा|दोगुना|फ़ारेनहाइट|सेल्सियस|गैस मार्क|ओवन की आँच|बहुत धीमी|धीमी|मध्यम|तेज़|बहुत तेज़"
        }
    }

    //* tsp, tbsp, fl oz, cup, pint, quart, gallon, oz, lb, inch, g, kg, ml, l, cm and mm, with a slash between the forms of a name
    //! a German, Dutch, Danish or Indonesian pound or ons is another weight, so those keep lb and oz
    private static func unitList(for language: RecipeGenerationLanguage) -> String {
        switch language {
        case .english: "tsp|tbsp|fl oz|cup/cups|pint/pints|quart/quarts|gallon/gallons|oz|lb|inch/inches|g|kg|ml|l|cm|mm"
        case .spanish: "cdta|cda|fl oz|taza/tazas|pinta/pintas|cuarto/cuartos|galón/galones|oz|lb|pulg.|g|kg|ml|l|cm|mm"
        case .french: "c. à café|c. à soupe|fl oz|tasse/tasses|pinte/pintes|quart/quarts|gallon/gallons|oz|lb|pouce/pouces|g|kg|ml|l|cm|mm"
        case .german: "TL|EL|fl oz|Tasse/Tassen|Pint/Pints|Quart|Gallone/Gallonen|oz|lb|Zoll|g|kg|ml|l|cm|mm"
        case .italian: "cucchiaino/cucchiaini|cucchiaio/cucchiai|fl oz|tazza/tazze|pinta/pinte|quarto/quarti|gallone/galloni|oz|lb|pollice/pollici|g|kg|ml|l|cm|mm"
        case .portuguese: "c. de chá|c. de sopa|fl oz|xícara/xícaras|pint/pints|quarto/quartos|galão/galões|oz|lb|pol.|g|kg|ml|l|cm|mm"
        case .japanese: "小さじ#|大さじ#|fl oz|カップ#|#パイント|#クォート|#ガロン|#オンス|#ポンド|#インチ|#g|#kg|#ml|#L|#cm|#mm"
        case .korean: "#작은술|#큰술|fl oz|#컵|#파인트|#쿼트|#갤런|#온스|#파운드|#인치|#g|#kg|#ml|#L|#cm|#mm"
        case .simplifiedChinese: "#茶匙|#汤匙|#液盎司|#杯|#品脱|#夸脱|#加仑|#盎司|#磅|#英寸|#克|#千克|#毫升|#升|#厘米|#毫米"
        case .traditionalChinese: "#小匙|#大匙|#液盎司|#杯|#品脫|#夸脫|#加侖|#盎司|#磅|#英寸|#克|#公斤|#毫升|#公升|#公分|#毫米"
        case .dutch: "tl|el|fl oz|cup|pint|quart|gallon|oz|lb|inch|g|kg|ml|l|cm|mm"
        case .polish: "łyżeczka/łyżeczki/łyżeczek/łyżeczki|łyżka/łyżki/łyżek/łyżki|fl oz|szklanka/szklanki/szklanek/szklanki|pinta/pinty/pint/pinty|kwarta/kwarty/kwart/kwarty|galon/galony/galonów/galona|uncja/uncje/uncji/uncji|funt/funty/funtów/funta|cal/cale/cali/cala|g|kg|ml|l|cm|mm"
        case .swedish: "tsk|msk|fl oz|kopp/koppar|pint|quart|gallon|oz|lb|tum|g|kg|ml|l|cm|mm"
        case .danish: "tsk|spsk|fl oz|kop/kopper|pint|quart|gallon|oz|lb|tomme/tommer|g|kg|ml|l|cm|mm"
        case .norwegian: "ts|ss|fl oz|kopp/kopper|pint|quart|gallon|oz|lb|tomme/tommer|g|kg|ml|l|cm|mm"
        case .finnish: "tl|rkl|fl oz|kuppi/kuppia|pintti/pinttiä|qt|gallona/gallonaa|oz|lb|tuuma/tuumaa|g|kg|ml|l|cm|mm"
        case .czech: "lžička/lžičky/lžiček/lžičky|lžíce/lžíce/lžic/lžíce|fl oz|hrnek/hrnky/hrnků/hrnku|pinta/pinty/pint/pinty|kvart/kvarty/kvartů/kvartu|galon/galony/galonů/galonu|unce/unce/uncí/unce|libra/libry/liber/libry|palec/palce/palců/palce|g|kg|ml|l|cm|mm"
        case .romanian: "linguriță/lingurițe|lingură/linguri|fl oz|cană/căni|pintă/pinte|qt|gal|oz|lb|inch/inchi|g|kg|ml|l|cm|mm"
        case .turkish: "çay kaşığı|yemek kaşığı|fl oz|su bardağı|pint|quart|galon|ons|libre|inç|g|kg|ml|l|cm|mm"
        case .russian: "ч. л.|ст. л.|жидк. унц.|стакан/стакана/стаканов/стакана|пинта/пинты/пинт/пинты|кварта/кварты/кварт/кварты|галлон/галлона/галлонов/галлона|унция/унции/унций/унции|фунт/фунта/фунтов/фунта|дюйм/дюйма/дюймов/дюйма|г|кг|мл|л|см|мм"
        case .ukrainian: "ч. л.|ст. л.|рід. унц.|склянка/склянки/склянок/склянки|пінта/пінти/пінт/пінти|кварта/кварти/кварт/кварти|галон/галони/галонів/галона|унція/унції/унцій/унції|фунт/фунти/фунтів/фунта|дюйм/дюйми/дюймів/дюйма|г|кг|мл|л|см|мм"
        case .indonesian: "sdt|sdm|fl oz|cup|pint|quart|galon|oz|lb|inci|g|kg|ml|l|cm|mm"
        case .vietnamese: "muỗng cà phê|muỗng canh|fl oz|cup|pint|quart|gallon|oz|lb|inch|g|kg|ml|l|cm|mm"
        case .thai: "ช้อนชา|ช้อนโต๊ะ|fl oz|ถ้วย|ไพนต์|ควอร์ต|แกลลอน|ออนซ์|ปอนด์|นิ้ว|กรัม|กก.|มล.|ลิตร|ซม.|มม."
        case .hindi: "छोटा चम्मच/छोटे चम्मच|बड़ा चम्मच/बड़े चम्मच|fl oz|कप|पाइंट|क्वार्ट|गैलन|आउंस|पाउंड|इंच|ग्राम|किलो|मिली|लीटर|सेमी|मिमी"
        }
    }
}

extension RecipeGenerationLanguage {
    var chipWords: ChipWords { ChipWords.all[self]! }
}
