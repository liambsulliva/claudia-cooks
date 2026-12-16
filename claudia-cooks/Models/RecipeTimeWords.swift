//
//  RecipeTimeWords.swift
//  claudia-cooks
//

import Foundation

//* reads times such as 10 minutos and eine halbe Stunde, for the paper's chips and the chip modal alike
nonisolated enum RecipeTimeWords {
    enum Unit: Int, CaseIterable, Sendable {
        case second, minute, hour, day, week, month

        var seconds: Double {
            switch self {
            case .second: 1
            case .minute: 60
            case .hour: 3600
            case .day: 86_400
            case .week: 604_800
            case .month: 2_592_000
            }
        }
    }

    // MARK: - Words

    static let units: [Unit: [String]] = [
        .second: [
            "s", "sec", "sek", "seg", "second", "seconds", "segundo", "segundos", "seconde", "secondes", "seconden", "sekunde", "sekunden", "secondo",
            "secondi", "sekunda", "sekundy", "sekund", "sekundę", "sekundu", "sekunder", "sekunti", "sekuntia", "sekunnin", "sekunniksi",
            "vteřina", "vteřiny", "vteřin", "vteřinu", "secundă", "secunda", "secunde", "saniye", "sn", "секунда", "секунды", "секунд", "секунду", "секунди",
            "сек", "detik", "giây", "秒", "秒間", "秒钟", "秒鐘", "초", "초간", "วินาที", "सेकंड", "सेकेंड", "सेकण्ड", "सेकेण्ड"
        ],
        .minute: [
            "min", "mins", "minute", "minutes", "minuto", "minutos", "minuten", "minuti", "minuut", "minuutje", "minuutjes", "minuta", "minuty",
            "minut", "minutę", "minutu", "minuter", "minutter", "minutt", "minuutti", "minuuttia", "minuutin", "minuutiksi", "minuutissa", "dakika",
            "dakikalık", "dakikada", "dk", "минута", "минуты", "минут", "минуту", "мин", "хвилина", "хвилини", "хвилин", "хвилину", "хв", "menit", "mnt",
            "phút", "分", "分間", "分钟", "分鐘", "분", "분간", "นาที", "मिनट", "मिनटों", "मिनिट"
        ],
        .hour: [
            "h", "hr", "hrs", "hour", "hours", "hora", "horas", "heure", "heures", "stunde", "stunden", "std", "ora", "ore", "uur", "uren", "uurtje",
            "godzina", "godziny", "godzin", "godzinę", "godz", "timme", "timmar", "tim", "time", "timer", "tunti", "tuntia", "tunnin", "tunniksi",
            "tunnissa", "hodina", "hodiny", "hodin", "hodinu", "hod", "oră", "saat", "saatlik", "saatte", "час", "часа", "часов", "ч", "година",
            "години", "годин", "годину", "год", "jam", "giờ", "tiếng", "時間", "小时", "小時", "钟头", "鐘頭", "시간", "ชั่วโมง", "ชม", "घंटा", "घंटे",
            "घंटों", "घण्टा", "घण्टे"
        ],
        .day: [
            "day", "days", "día", "días", "dia", "dias", "jour", "jours", "tag", "tage", "tagen", "giorno", "giorni", "dag", "dagen", "dagar",
            "dage", "dager", "døgn", "dygn", "dzień", "dni", "dnia", "päivä", "päivää", "päivän", "den", "dny", "dní", "zi", "zile", "gün", "день", "дня",
            "дней", "дні", "днів", "сутки", "суток", "hari", "ngày", "日", "日間", "天", "일", "일간", "วัน", "दिन", "दिनों"
        ],
        .week: [
            "week", "weeks", "weken", "semana", "semanas", "semaine", "semaines", "woche", "wochen", "settimana", "settimane", "tydzień",
            "tygodnie", "tygodni", "vecka", "veckor", "uge", "uger", "uke", "uker", "viikko", "viikkoa", "viikon", "týden", "týdny", "týdnů",
            "săptămână", "săptămâni", "hafta", "неделя", "недели", "недель", "неделю", "тиждень", "тижні", "тижнів", "minggu", "tuần", "週間", "週",
            "周", "星期", "주", "주일", "주간", "สัปดาห์", "อาทิตย์", "हफ्ता", "हफ्ते", "हफ़्ता", "हफ़्ते", "सप्ताह"
        ],
        .month: [
            "month", "months", "mes", "meses", "mois", "monat", "monate", "monaten", "mese", "mesi", "mês", "maand", "maanden", "miesiąc",
            "miesiące", "miesięcy", "månad", "månader", "måned", "måneder", "kuukausi", "kuukautta", "kuukauden", "měsíc", "měsíce", "měsíců", "lună",
            "luni", "ay", "месяц", "месяца", "месяцев", "місяць", "місяці", "місяців", "bulan", "tháng", "か月", "ヶ月", "ケ月", "カ月", "ヵ月", "个月",
            "個月", "개월", "달", "เดือน", "महीना", "महीने"
        ]
    ]

    //* words that hold a number and its unit in one
    static let compounds: [(word: String, value: Double, unit: Unit)] = [
        ("viertelstunde", 0.25, .hour), ("dreiviertelstunde", 0.75, .hour), ("kwartier", 0.25, .hour), ("kwadrans", 0.25, .hour),
        ("kwadranse", 0.25, .hour), ("halvtimme", 0.5, .hour), ("kvart", 0.25, .hour), ("kvarter", 0.25, .hour), ("vartti", 0.25, .hour),
        ("varttia", 0.25, .hour), ("půlhodina", 0.5, .hour), ("půlhodinu", 0.5, .hour), ("půlhodiny", 0.5, .hour), ("čtvrthodina", 0.25, .hour),
        ("čtvrthodinu", 0.25, .hour), ("čtvrthodiny", 0.25, .hour), ("полчаса", 0.5, .hour), ("півгодини", 0.5, .hour), ("sejam", 1, .hour),
        ("semenit", 1, .minute), ("sehari", 1, .day), ("seminggu", 1, .week), ("sebulan", 1, .month), ("하루", 1, .day), ("이틀", 2, .day),
        ("일주일", 1, .week)
    ]

    static let numbers: [Double: [String]] = [
        1: ["jedna", "jedną", "jeden", "jednu", "yksi", "yhden", "bir", "один", "одна", "одну", "satu", "một", "หนึ่ง", "एक", "一", "한"],
        2: [
            "dos", "deux", "zwei", "due", "dois", "duas", "twee", "dwie", "dwa", "två", "kaksi", "kahden", "dvě", "dva", "două", "doi", "iki", "два",
            "две", "дві", "dua", "hai", "สอง", "दो", "两", "兩", "二", "두"
        ],
        3: ["tres", "trois", "drei", "tre", "três", "drie", "trzy", "kolme", "kolmen", "tři", "trei", "üç", "три", "tiga", "ba", "สาม", "तीन", "三", "세"],
        4: [
            "cuatro", "quatre", "vier", "quattro", "quatro", "cztery", "fyra", "fire", "neljä", "čtyři", "patru", "dört", "четыре", "чотири",
            "empat", "bốn", "สี่", "चार", "四", "네"
        ],
        5: [
            "cinco", "cinq", "fünf", "cinque", "vijf", "pięć", "fem", "viisi", "pět", "cinci", "beş", "пять", "п'ять", "lima", "năm", "ห้า", "पांच",
            "पाँच", "五", "다섯"
        ],
        6: ["seis", "six", "sechs", "sei", "zes", "sześć", "sex", "seks", "kuusi", "šest", "șase", "altı", "шесть", "шість", "enam", "sáu", "หก", "六", "여섯"],
        7: ["siete", "sept", "sieben", "sette", "sete", "zeven", "siedem", "sju", "syv", "sedm", "șapte", "yedi", "семь", "сім", "tujuh", "bảy", "เจ็ด", "七"],
        8: ["ocho", "huit", "acht", "otto", "oito", "osiem", "åtta", "otte", "åtte", "osm", "opt", "sekiz", "восемь", "вісім", "delapan", "tám", "แปด", "八"],
        9: ["nueve", "neuf", "neun", "nove", "negen", "dziewięć", "nio", "ni", "devět", "nouă", "dokuz", "девять", "sembilan", "chín", "เก้า", "九"],
        10: [
            "diez", "dix", "zehn", "dieci", "dez", "tien", "dziesięć", "tio", "ti", "kymmenen", "deset", "zece", "on", "десять", "sepuluh", "mười",
            "สิบ", "दस", "十", "십", "열"
        ],
        12: ["doce", "douze", "zwölf", "dodici", "doze", "twaalf", "tolv", "двенадцать", "十二"],
        15: [
            "quince", "quinze", "fünfzehn", "quindici", "vijftien", "piętnaście", "femton", "femten", "viisitoista", "patnáct", "cincisprezece",
            "on beş", "пятнадцать", "п'ятнадцять", "lima belas", "mười lăm", "สิบห้า", "पंद्रह", "十五", "십오"
        ],
        20: [
            "veinte", "vingt", "zwanzig", "venti", "vinte", "twintig", "dwadzieścia", "tjugo", "tyve", "tjue", "kaksikymmentä", "dvacet", "douăzeci",
            "yirmi", "двадцать", "двадцять", "dua puluh", "hai mươi", "ยี่สิบ", "बीस", "二十", "이십"
        ],
        30: [
            "treinta", "trente", "dreißig", "dreissig", "trenta", "trinta", "dertig", "trzydzieści", "trettio", "tretti", "tredive",
            "kolmekymmentä", "třicet", "treizeci", "otuz", "тридцать", "тридцять", "tiga puluh", "ba mươi", "สามสิบ", "तीस", "三十", "삼십"
        ],
        45: ["cuarenta y cinco", "quarante-cinq", "fünfundvierzig", "quarantacinque", "quarenta e cinco", "四十五", "사십오"],
        1.5: [
            "anderthalb", "eineinhalb", "anderhalf", "anderhalve", "półtorej", "półtora", "halvannen", "halvanden", "puolitoista", "полтора", "полутора",
            "півтори", "півтора", "डेढ़"
        ],
        2.5: ["zweieinhalb", "ढाई"],
        3.5: ["dreieinhalb"]
    ]

    //* shares that stand alone, as in media hora, or add to what is before them, as in 1 hora y media
    static let shares: [Double: [String]] = [
        0.5: [
            "media", "medio", "demi", "demie", "halbe", "halben", "halb", "mezza", "mezzo", "mezz'", "meia", "meio", "half", "halve", "pół", "halv",
            "halvt", "puoli", "puolen", "půl", "jumătate", "yarım", "buçuk", "с половиной", "з половиною", "половина", "пів", "setengah", "nửa", "rưỡi",
            "ครึ่ง", "आधा", "आधे", "半", "반"
        ],
        0.25: ["cuarto", "quart", "viertel", "quarto", "ćwierć", "čtvrt", "sfert", "çeyrek", "четверть", "чверть", "seperempat"],
        0.75: [
            "tres cuartos", "trois quarts", "drei viertel", "dreiviertel", "tre quarti", "três quartos", "trei sferturi", "tři čtvrtě"
        ]
    ]

    static let ranges = RecipeLanguageWords.to + ["à", "bis", "oder", "ou", "tot", "of", "or", "到", "至", "から", "~", "〜", "～"]
    //* one in front of a unit, and nothing in eine halbe Stunde or where Dutch "en" and French "et" mean and
    private static let articles = [
        "ein", "eine", "einen", "einer", "un", "una", "uno", "un'", "une", "um", "uma", "een", "en", "ett", "et"
    ]
    private static let fillers = [
        "y", "e", "und", "och", "og", "i", "ja", "și", "ve", "и", "і", "й", "dan", "và", "และ", "और", "と", "and", "de", "d'", "di", "个", "個"
    ]

    //* the words a time can open with when it has no digits, as in media hora and полчаса
    static let openingWords: [String] = {
        var words: [String] = numbers.values.flatMap { $0 }
        words += shares.values.flatMap { $0 }
        words += compounds.map(\.word)
        return words + articles + ["o", "to"]
    }()

    //* words that English shares, which alone don't make a time local
    private static let english: Set<String> = [
        "s", "sec", "second", "seconds", "min", "mins", "minute", "minutes", "h", "hr", "hrs", "hour", "hours", "day", "days", "week", "weeks",
        "month", "months", "half", "six", "on", "fire", "to", "or", "of", "and", "a", "o", "i", "-"
    ]
    private static let abbreviations: Set<String> = ["std", "min", "sec", "sek", "seg", "tim", "godz", "hod", "ч", "мин", "хв", "год", "dk", "sn", "h", "hr", "ชม", "ca"]

    // MARK: - Reading

    private enum Token {
        case number(Double), share(Double), unit(Unit), compound(Double, Unit)
        case to, article, filler
        //* a to or an and, such as Spanish "a" and Czech "a"
        case either
        //* a number at the start or after a to, and a to anywhere else, such as Danish "to" and Romanian "o"
        case numberOrTo(Double)
    }

    private static let byFirst: [Character: [(word: String, token: Token)]] = {
        var all: [(word: String, token: Token)] = units.flatMap { unit, words in words.map { ($0, .unit(unit)) } }
        all += compounds.map { ($0.word, .compound($0.value, $0.unit)) }
        all += numbers.flatMap { value, words in words.map { ($0, .number(value)) } }
        all += shares.flatMap { value, words in words.map { ($0, .share(value)) } }
        all += ranges.map { ($0, .to) } + articles.map { ($0, .article) } + fillers.map { ($0, .filler) }
        all += [("a", .either), ("o", .numberOrTo(1)), ("to", .numberOrTo(2))]
        return Dictionary(grouping: all, by: { $0.word.first! }).mapValues { $0.sorted { $0.word.count > $1.word.count } }
    }()

    private static let digits = #/(\d+)\s+(\d{1,2})[\/⁄](\d{1,2})|(\d{1,2})[\/⁄](\d{1,2})|(\d*)\s?([½¼¾⅓⅔])|(\d+(?:[.,]\d{1,2})?)(?!\d)/#
    private static let vulgar: [Character: Double] = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3]

    //* 分 after a spelled number means enough or a share, as in 十分, and before these it is a fraction or how well meat is done
    private static let notMinutes = #/^\s*(?:の\s*[\d一-九]|의\s*\d|割|할|熟|目|之)/#

    //* Thai and the scripts of China, Japan and Korea put no space after a word
    private static func isUnspaced(_ character: Character) -> Bool {
        let value = character.unicodeScalars.first?.value ?? 0
        return value > 0x2E80 || (0x0E00...0x0E7F).contains(value)
    }

    //* ASCII digits for the Thai, Hindi and full-width ones, and one straight apostrophe, with every character kept in its place
    static func folded(_ text: String) -> String {
        guard !text.utf8.allSatisfy({ $0 < 0x80 }) else { return text }
        return String(text.map { character in
            if character == "’" || character == "ʼ" { return "'" }
            guard !character.isASCII, character.unicodeScalars.count == 1,
                  character.unicodeScalars.first?.properties.generalCategory == .decimalNumber, let value = character.wholeNumberValue
            else { return character }
            return Character(String(value))
        })
    }

    //* the time a text opens with in plain English, as in 1.5 hours for une heure et demie, and how many characters it takes
    static func leading(_ raw: some StringProtocol) -> (english: String, count: Int, isLocal: Bool)? {
        let text = folded(String(raw)).lowercased()
        var tokens: [Token] = []
        var best: (english: String, count: Int, isLocal: Bool)?
        var at = text.startIndex
        var isLocal = false
        var lastWord = ""
        var isBroken = false

        while at < text.endIndex {
            let character = text[at]
            if character.isWhitespace || character == "," || character == "." {
                // a full stop ends the sentence unless it ends a short form
                if character == ".", !abbreviations.contains(lastWord) { break }
                if !character.isWhitespace { isBroken = true }
                at = text.index(after: at)
                continue
            }
            if "-‐‑–—".contains(character) {
                at = text.index(after: at)
                let isBeforeWord = text[at...].first { !$0.isWhitespace }?.isLetter ?? true
                switch tokens.last {
                case .unit: tokens.append(.to)
                case .number where !isBeforeWord: tokens.append(.to)
                default: break
                }
                continue
            }
            if let match = text[at...].prefixMatch(of: digits), let value = value(match.output) {
                at = match.range.upperBound
                // the 30 in 1 heure 30 is minutes, but not in 1 heure, 30 or 1 heure 30 g
                let isLoose = isBroken || value < 10 || startsAmount(text[at...])
                let isAfterUnit = if case .unit = tokens.last { true } else { false }
                tokens.append(.number(value))
                if match.0.contains(",") { isLocal = true }
                isBroken = false
                lastWord = ""
                if isAfterUnit, isLoose { continue }
            } else if let found = word(at: at, in: text) {
                let start = at
                at = text.index(at, offsetBy: found.word.count)
                if found.word == "分" || found.word == "분" {
                    let isSpelled = found.word == "分" && !(text[..<start].last { !$0.isWhitespace }?.isASCII ?? false)
                    if isSpelled || text[start...].dropFirst().prefixMatch(of: notMinutes) != nil { break }
                }
                tokens.append(found.token)
                lastWord = found.word
                isBroken = false
                if !english.contains(found.word) { isLocal = true }
            } else {
                break
            }
            if let english = english(tokens) { best = (english, text.distance(from: text.startIndex, to: at), isLocal) }
        }
        return best
    }

    private static func startsAmount(_ rest: Substring) -> Bool {
        if let next = rest.first, "%°/-–".contains(next) { return true }
        return RecipeUnit.leading(rest) != nil
    }

    //* the whole text as a time in plain English, or nil when anything is left over
    static func inEnglish(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n.,"))
        guard let found = leading(text), found.count == text.count else { return nil }
        return found.english
    }

    private static func value(
        _ match: (Substring, Substring?, Substring?, Substring?, Substring?, Substring?, Substring?, Substring?, Substring?)
    ) -> Double? {
        func number(_ text: Substring?) -> Double? { text.flatMap { Double($0.replacing(",", with: ".")) } }
        if let whole = number(match.1), let top = number(match.2), let bottom = number(match.3), bottom > 0 { return whole + top / bottom }
        if let top = number(match.4), let bottom = number(match.5), bottom > 0 { return top / bottom }
        if let part = match.7?.first.flatMap({ vulgar[$0] }) { return (number(match.6) ?? 0) + part }
        return number(match.8)
    }

    private static func word(at start: String.Index, in text: String) -> (word: String, token: Token)? {
        let rest = text[start...]
        return rest.first.flatMap { byFirst[$0] }?.first { word, _ in
            guard rest.hasPrefix(word), let last = word.last else { return false }
            guard last.isLetter, !isUnspaced(last) else { return true }
            return rest.dropFirst(word.count).first.map { !$0.isLetter } ?? true
        }
    }

    private typealias Part = (value: Double, unit: Unit?)

    private static func english(_ tokens: [Token]) -> String? {
        var lower: [Part]?
        var parts: [Part] = []
        func isOne(after index: Int) -> Bool {
            guard index + 1 < tokens.count else { return false }
            switch tokens[index + 1] {
            case .unit: return true
            case .to, .article, .filler, .either, .numberOrTo: return index == 0
            case .number, .share, .compound: return false
            }
        }
        func add(_ value: Double) -> Bool {
            if let last = parts.last, last.unit == nil { return false }
            parts.append((value, nil))
            return true
        }
        func startUpper() -> Bool {
            guard lower == nil, !parts.isEmpty else { return false }
            lower = parts
            parts = []
            return true
        }

        for (index, token) in tokens.enumerated() {
            switch token {
            case .number(let value):
                guard add(value) else { return nil }
            case .share(let value):
                if let last = parts.last {
                    guard last.value.rounded() == last.value else { return nil }
                    parts[parts.count - 1].value += value
                } else {
                    parts.append((value, nil))
                }
            case .unit(let unit):
                // "hora y media" leaves the one out
                if index == 0, case .share = tokens.last, tokens.count > 2 { parts.append((1, nil)) }
                guard let last = parts.last, last.unit == nil else { return nil }
                parts[parts.count - 1].unit = unit
            case .compound(let value, let unit):
                if let last = parts.last, last.unit == nil {
                    parts[parts.count - 1] = (last.value * value, unit)
                } else if let last = parts.last, last.unit == unit {
                    parts[parts.count - 1].value += value
                } else {
                    parts.append((value, unit))
                }
            case .article:
                if isOne(after: index), !add(1) { return nil }
            case .filler:
                continue
            case .to:
                guard startUpper() else { return nil }
            case .either:
                // Czech "hodinu a 30 minut" adds, and Spanish "1 a 2 horas" is a range
                if case .share? = index + 1 < tokens.count ? tokens[index + 1] : nil { continue }
                if parts.last?.unit == .hour, index + 2 < tokens.count, case .number(let value) = tokens[index + 1], value < 60,
                   case .unit(.minute) = tokens[index + 2] { continue }
                guard startUpper() else { return nil }
            case .numberOrTo(let value):
                if parts.isEmpty {
                    if case .share? = index + 1 < tokens.count ? tokens[index + 1] : nil { continue }
                    parts.append((value, nil))
                } else if !startUpper() {
                    return nil
                }
            }
        }

        switch tokens.last {
        case .filler, .article, .either, .to: return nil
        default: break
        }
        if case .filler = tokens.first { return nil }
        guard let upper = withUnits(parts), let unit = upper.first?.unit else { return nil }
        let written = upper.map { "\($0.value) \($0.unit!)s" }.joined(separator: " ")
        guard let lower else { return written }
        guard let start = lower.count == 1 && lower[0].unit == nil ? [(lower[0].value, unit)] : withUnits(lower) else { return nil }
        func seconds(_ parts: [Part]) -> Double { parts.reduce(0) { $0 + $1.value * $1.unit!.seconds } }
        guard seconds(start) < seconds(upper) else { return nil }
        return "\(seconds(start) / unit.seconds) to \(written)"
    }

    //* each part with its unit, where the 30 in 1 heure 30 is minutes, and nil when the units don't get smaller
    private static func withUnits(_ parts: [Part]) -> [Part]? {
        var parts = parts
        if parts.count > 1, parts.last?.unit == nil, let before = parts[parts.count - 2].unit, before == .hour || before == .minute {
            guard parts[parts.count - 1].value < 60 else { return nil }
            parts[parts.count - 1].unit = before == .hour ? .minute : .second
        }
        let units = parts.compactMap { $0.unit?.seconds }
        guard units.count == parts.count, !units.isEmpty, zip(units, units.dropFirst()).allSatisfy({ $0 > $1 }) else { return nil }
        return parts
    }
}

//* the words for degrees and for an oven's heat past the English ones
enum RecipeHeatWords {
    static let degrees = [
        "grados", "grado", "degrés", "degré", "grad", "gradi", "graus", "grau", "graden", "graad", "度", "도", "stopni", "stopnie", "grader",
        "asteeseen", "asteessa", "astetta", "stupňů", "stupně", "grade", "derece", "derecede", "градусов", "градуса", "градусах", "градусів", "градуси",
        "derajat", "độ", "องศา", "डिग्री"
    ]
    //* scales that Chinese, Japanese and Korean write before the number
    static let leadingScales = ["摄氏", "攝氏", "섭씨", "セ氏", "华氏", "華氏", "화씨", "カ氏"]
    static let celsius = [
        "celsius", "celcius", "celsjusza", "celsia", "цельсия", "цельсию", "цельсію", "цельсієм", "°с", "° с", "摄氏", "攝氏", "섭씨", "セ氏", "เซลเซียส", "सेल्सियस"
    ]
    static let fahrenheit = ["fahrenheit", "фаренгейта", "фаренгейту", "°ф", "华氏", "華氏", "화씨", "カ氏", "ฟาเรนไฮต์", "फ़ारेनहाइट", "फारेनहाइट"]

    private static let ovens = [
        "horno", "hornea", "four", "ofen", "backe", "forno", "inforna", "oven", "オーブン", "오븐", "烤箱", "烤", "piekarnik", "piecz", "ugn", "ovn", "uuni",
        "troub", "peč", "cuptor", "coace", "fırın", "духов", "запек", "запік", "panggang", "lò nướng", "nướng", "เตาอบ", "อบ", "ओवन"
    ]
    private static let others = [
        "aceite", "freidora", "huile", "friteuse", "öl", "fritteuse", "kerntemperatur", "olio", "friggitrice", "cuore", "óleo", "azeite", "olie",
        "kernteptemperatuur", "kerntemperatuur", "油", "기름", "olej", "olja", "olje", "öljy", "ulei", "yağ", "масл", "олі", "minyak", "dầu", "น้ำมัน", "तेल"
    ]

    //* 180°C for 180 Grad, 섭씨 180도 and 180 градусов, or nil when no word here names the degrees
    static func inEnglish(_ raw: String, pageScale: String? = nil) -> String? {
        let text = RecipeTimeWords.folded(raw).lowercased()
        let names = { (words: [String]) in words.contains { text.contains($0) } }
        let isFahrenheit = names(fahrenheit) || text.contains(#/(?:^|[^\p{L}])f$/#)
        let isCelsius = names(celsius)
        guard isFahrenheit || isCelsius || text.split(whereSeparator: { !$0.isLetter }).contains(where: { degrees.contains(String($0)) }) else {
            return nil
        }
        let numbers = text.matches(of: #/\d+/#).compactMap { Int($0.output) }
        guard let low = numbers.min() else { return nil }
        let scale = isFahrenheit ? "F" : isCelsius ? "C" : low > BareTemperature.highestCelsius ? "F" : pageScale ?? "C"
        let sign = text.first.map { "-−".contains($0) } == true ? "-" : ""
        return sign + numbers.map(String.init).joined(separator: "-") + "°" + scale
    }

    //* whether a line heats an oven, or nil when none of these words is in it
    static func isOven(_ line: String) -> Bool? {
        let text = line.lowercased()
        if ovens.contains(where: text.contains) { return true }
        return others.contains(where: text.contains) ? false : nil
    }
}
