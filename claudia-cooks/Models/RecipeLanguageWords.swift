//
//  RecipeLanguageWords.swift
//  claudia-cooks
//

import Foundation

//* the words recipes use in the languages past the first ten, and the gaps in those ten
nonisolated enum RecipeLanguageWords {
    // MARK: - Labels

    static let labels: [(RecipeField, String)] = [
        (.title, """
        標題 食譜名稱 tytuł nazwa przepis titel navn opskrift tittel oppskrift otsikko nimi resepti název cím title titlu denumire rețetă \
        τίτλος όνομα συνταγή başlık yemekadı tarif название заголовок рецепт назва judul namaresep namamasakan tiêuđề tênmón côngthức \
        ชื่อ ชื่อเมนู ชื่ออาหาร สูตร शीर्षक नाम रेसिपी
        """),
        (.summary, """
        簡介 說明 描述 podsumowanie opis sammanfattning beskrivning resumé beskrivelse sammendrag yhteenveto kuvaus tiivistelmä shrnutí \
        popis összefoglaló összefoglalás leírás rezumat descriere περίληψη περιγραφή özet açıklama описание краткоеописание опис \
        короткийопис ringkasan deskripsi tómtắt môtả สรุป คำอธิบาย รายละเอียด सारांश विवरण
        """),
        (.ingredients, """
        składniki ingredienser ainekset ainesosat ingredience suroviny přísady hozzávalók ingrediente υλικά συστατικά malzemeler \
        ингредиенты продукты інгредієнти продукти bahan bahanbahan nguyênliệu ส่วนผสม วัตถุดิบ सामग्री
        """),
        (.steps, """
        步驟 作法 製作步驟 料理步驟 kroki przygotowanie sposóbprzygotowania instrukcje wykonanie steg instruktioner görsåhär tillagning \
        trin fremgangsmåde tilberedning fremgangsmåte slikgjørdu instruksjoner vaiheet ohjeet valmistus valmistusohjeet postup kroky \
        příprava lépések elkészítés pași moddepreparare instrucțiuni preparare βήματα εκτέλεση οδηγίες παρασκευή adımlar yapılışı \
        hazırlanışı talimatlar шаги приготовление инструкция способприготовления кроки приготування інструкція спосібприготування \
        langkah langkahlangkah caramembuat petunjuk cácbước bướclàm hướngdẫn cáchlàm ขั้นตอน วิธีทำ विधि चरण बनानेकीविधि निर्देश
        """),
        (.tips, """
        小貼士 訣竅 貼士 小秘訣 wskazówki wskazówka porady porada råd vinkit vinkki tipy tippek sfaturi sfat ponturi συμβουλές συμβουλή \
        ipuçları ipucu püfnoktaları советы совет поради порада kiat saran mẹo mẹonhỏ ghichú เคล็ดลับ หมายเหตุ सुझाव टिप्स
        """),
        (.nutrition, """
        營養 營養成分 營養資訊 营养价值 wartościodżywcze wartośćodżywcza näringsvärde näringsinnehåll næringsindhold næringsværdi \
        næringsinnhold ravintoarvot ravintosisältö nutričníhodnoty výživovéhodnoty tápérték tápértékek valorinutriționale \
        informațiinutriționale διατροφικήαξία διατροφικέςπληροφορίες besindeğerleri besindeğeri пищеваяценность питательнаяценность \
        кбжу харчовацінність поживнацінність nilaigizi informasigizi dinhdưỡng giátrịdinhdưỡng โภชนาการ คุณค่าทางโภชนาการ \
        ข้อมูลโภชนาการ पोषण पोषणजानकारी पोषणमूल्य
        """),
        (.servings, """
        份量 porcje porcja portioner porsjoner annosta annokset porce adag adagok porții μερίδες porsiyon kişilik порции порций порції \
        порцій porsi khẩuphần ที่เสิร์ฟ จำนวนที่เสิร์ฟ सर्विंग
        """),
        (.detail, """
        時間 所要時間 烹飪時間 難度 czas czasprzygotowania trudność tid svårighetsgrad sværhedsgrad vanskelighetsgrad aika vaikeusaste čas \
        obtížnost idő nehézség timp dificultate χρόνος δυσκολία süre zorluk время сложность час складність waktu tingkatkesulitan \
        thờigian độkhó เวลา ความยาก समय कठिनाई
        """)
    ]

    static let passingLabels = [
        "wskazówka", "porada", "vinkki", "sfat", "συμβουλή", "ipucu", "совет", "порада", "råd"
    ]

    //* cells that say a row has no variant
    static let placeholders = [
        "brak", "ingen", "inget", "inga", "žádný", "žádná", "nincs", "niciunul", "κανένα", "yok", "нет", "немає", "tidakada", "khôngcó",
        "ไม่มี", "नहीं", "無"
    ]

    // MARK: - Amounts

    //? ミリ is left out, since 200ミリ is a volume and 5ミリ a length, and so is tatlı kaşığı, which holds two teaspoons
    static let units: [RecipeUnit: [String]] = [
        .gram: [
            "公克", "gramy", "gramów", "gramů", "grammaa", "γρ", "γραμμάρια", "γραμμάριο", "г", "гр", "грамм", "грамма", "граммов", "грам",
            "грама", "грамів", "กรัม", "ग्राम"
        ],
        .kilogram: [
            "kilogramy", "kilogramów", "kiloa", "κιλό", "κιλά", "κιλού", "кг", "килограмм", "килограмма", "кілограм", "кілограма", "กก",
            "กิโลกรัม", "किलो", "किलोग्राम", "किग्रा"
        ],
        .milliliter: [
            "mililitrów", "mililitrů", "millilitraa", "мл", "миллилитров", "миллилитра", "мілілітрів", "มล", "มิลลิลิตร", "मिली", "मि.ली",
            "मिलीलीटर"
        ],
        .centiliter: ["сл"],
        .deciliter: ["дл", "デシリットル"],
        .liter: [
            "公升", "litr", "litry", "litra", "litrów", "litru", "litrů", "litraa", "λίτρο", "λίτρα", "л", "литр", "литра", "литров", "літр",
            "літра", "літрів", "lít", "ลิตร", "लीटर"
        ],
        .centimeter: ["公分", "厘米", "センチ", "センチメートル", "센티미터", "см", "εκ", "εκατοστά", "ซม", "เซนติเมตร", "सेमी"],
        .millimeter: ["毫米", "公釐", "밀리미터", "мм", "มม", "मिमी"],
        .ounce: [
            "onzas", "onza", "onces", "oncia", "unze", "unzen", "onças", "onça", "オンス", "온스", "盎司", "uncja", "uncje", "uncji", "unssi",
            "unssia", "uncia", "uncii", "ουγγιά", "ουγγιές", "унция", "унции", "унций", "унція", "унції", "унцій", "ออนซ์", "औंस"
        ],
        .metricPound: ["pfund", "pfunde", "pond", "ponden", "pund", "livres", "livre"],
        .pound: [
            "libras", "libra", "libbre", "libbra", "ポンド", "파운드", "磅", "funt", "funty", "funtów",
            "pauna", "paunaa", "libry", "liber", "λίβρα", "λίβρες", "фунт", "фунта", "фунтов", "фунти", "фунтів", "ปอนด์", "पाउंड"
        ],
        .teaspoon: [
            "c. à thé", "小匙", "łyżeczka", "łyżeczki", "łyżeczek", "tsk", "tesked", "teskedar", "teskefuld", "teskefulde", "teskeer", "ts",
            "teskje", "teskjeer", "teelusikka", "teelusikallinen", "teelusikallista", "lžička", "lžičky", "lžiček", "teáskanál", "tk", "kk",
            "kávéskanál", "linguriță", "lingurițe", "κ.γ", "κ.τ.γ", "κ. γ", "κουταλάκι", "κουταλάκια", "κουταλάκι του γλυκού",
            "κουταλάκια του γλυκού", "çay kaşığı", "ч. л", "ч.л", "ч. ложка", "ч. ложки", "чайная ложка", "чайной ложки",
            "чайные ложки", "чайных ложки", "чайных ложек", "чайна ложка", "чайної ложки", "чайні ложки", "чайних ложки", "чайних ложок",
            "sdt", "sendok teh", "thìa cà phê", "muỗng cà phê", "muỗng nhỏ", "ช้อนชา", "छोटा चम्मच", "छोटी चम्मच", "छोटे चम्मच", "चम्मच",
            "टीस्पून"
        ],
        .tablespoon: [
            "大匙", "湯匙", "łyżka", "łyżki", "łyżek", "msk", "matsked", "matskedar", "spsk", "spiseskefuld", "spiseskefulde", "spiseske",
            "spiseskeer", "ss", "spiseskje", "spiseskjeer", "rkl", "ruokalusikka", "ruokalusikallinen", "ruokalusikallista", "lžíce",
            "lžíci", "lžic", "evőkanál", "ek", "lingură", "linguri", "κ.σ", "κ. σ", "κουταλιά", "κουταλιές", "κουταλιά της σούπας",
            "κουταλιές της σούπας", "yemek kaşığı", "ст. л", "ст.л", "ст. ложка", "ст. ложки", "столовая ложка", "столовой ложки",
            "столовые ложки", "столовых ложки", "столовых ложек", "столова ложка", "столової ложки", "столові ложки", "столових ложки",
            "столових ложок", "sdm", "sendok makan", "muỗng canh", "thìa canh", "muỗng súp", "ช้อนโต๊ะ", "बड़ा चम्मच", "बड़ी चम्मच",
            "बड़े चम्मच", "टेबलस्पून"
        ],
        .cup: [
            "szklanka", "szklanki", "szklanek", "kopp", "koppar", "kopper", "kop", "kuppi", "kuppia", "hrnek", "hrnku", "hrnky", "hrnků",
            "šálek", "šálku", "šálky", "csésze", "bögre", "cană", "căni", "ceașcă", "cești", "φλιτζάνι", "φλιτζάνια", "φλ", "su bardağı",
            "bardak", "стакан", "стакана", "стаканов", "чашка", "чашки", "чашек", "склянка", "склянки", "склянок", "cangkir", "gelas",
            "cốc", "ถ้วย", "ถ้วยตวง", "कप"
        ]
    ]

    static let containers: Set<String> = [
        "dåse", "dåser", "burk", "burkar", "boks", "bokser", "puszka", "puszki", "puszek", "tölkki", "tölkkiä", "purkki", "purkkia",
        "plechovka", "plechovky", "plechovek", "konzerva", "konzervy", "konzerv", "doboz", "conservă", "conserve", "cutie", "cutii",
        "κονσέρβα", "κονσέρβες", "konserve", "kutu", "банка", "банки", "банок", "бляшанка", "бляшанки", "kaleng", "lon", "hộp", "กระป๋อง",
        "कैन", "डिब्बा"
    ]

    static let portions: Set<String> = [
        "顆", "條", "塊", "撮", "把", "块", "条", "颗", "ząbek", "ząbki", "ząbków", "szczypta", "szczypty", "pęczek", "pęczki", "plaster",
        "plastry", "plastrów", "sztuka", "sztuki", "sztuk", "szt", "klyfta", "klyftor", "krm", "nypa", "nypor", "knippe", "knippa", "skiva", "skivor",
        "fed", "knivspids", "bundt", "skive", "skiver", "fedd", "klype", "stykk", "stk", "kynsi", "kynttä", "ripaus", "nippu",
        "viipale", "viipaletta", "kpl", "stroužek", "stroužky", "stroužků", "špetka", "špetky", "svazek", "plátek", "plátky", "plátků", "ks",
        "gerezd", "csipet", "csokor", "szelet", "db", "darab", "cățel", "căței", "legătură", "felie", "felii", "buc", "bucată", "bucăți",
        "σκελίδα", "σκελίδες", "πρέζα", "ματσάκι", "φέτα", "φέτες", "diş", "avuç", "tutam", "demet", "dilim", "adet", "зубчик", "зубчика", "зубчиков",
        "зубчики", "зубчиків", "щепотка", "щепотки", "щіпка", "щіпки", "пучок", "пучка", "ломтик", "ломтика", "ломтиков", "скибочка",
        "скибочки", "шт", "siung", "sejumput", "ikat", "lembar", "butir", "buah", "batang", "potong", "tép", "nhúm", "lát", "củ", "quả", "trái",
        "miếng", "กลีบ", "หยิบมือ", "ชิ้น", "ฟอง", "ต้น", "कली", "कलियाँ", "चुटकी", "टुकड़ा", "टुकड़े", "गुच्छा"
    ]

    //* words after a portion that make it part of a food's name, as in 1 bundt cake and 2 buah naga, which is dragon fruit
    static let foodsAfterPortion: [String: Set<String>] = [
        "bundt": ["cake", "cakes", "pan", "tin"], "fed": ["beef", "chicken", "steak"], "buah": ["naga"], "củ": ["cải"], "trái": ["cây"], "quả": ["mọng"]
    ]

    //* words such as "about" before an amount, and the "to" or "or" of a range
    static let about = [
        "około", "ok.", "cirka", "ungefär", "omtrent", "noin", "asi", "cca", "přibližně", "körülbelül", "kb.", "aproximativ", "περίπου", "yaklaşık",
        "около", "примерно", "близько", "приблизно", "sekitar", "khoảng", "ประมาณ", "लगभग", "大约", "大約", "约", "ongeveer", "ungefähr",
        "aproximadamente", "aprox.", "aprox"
    ]
    static let to = [
        "do", "till", "til", "až", "până la", "έως", "ως", "до", "sampai", "hingga", "đến", "ถึง", "से",
        "eller", "lub", "tai", "nebo", "vagy", "sau", "ή", "veya", "или", "або", "atau", "hoặc", "หรือ", "या"
    ]

    // MARK: - Nutrition

    static let protein = "białk[oa]|protein(?:er|y|e|iny)?|proteiini[a]?|bílkovin[ya]?|fehérje|proteine|πρωτεΐν(?:η|ες)|белк[иао]в?|білк[иа]в?|білків|chất đạm|đạm|โปรตีน|प्रोटीन"
    static let carbs = "węglowodan(?:y|ów)|kolhydrat(?:er)?|kulhydrat(?:er)?|karbohydrat(?:er)?|hiilihydraat(?:it|tia)|sacharid[yů]|szénhidrát|carbohidrați|υδατάνθρακες|karbonhidrat|углевод(?:ы|ов)|вуглевод(?:и|ів)|karbohidrat|chất bột đường|carbohydrat|คาร์โบไฮเดรต|कार्बोहाइड्रेट|कार्ब्स"
    static let fat = "tłuszcz(?:e|u|ów)?|fedt|rasva[a]?|tuk[yů]?|zsír|grăsim[ie]i?|λιπαρά|yağ|жир(?:ы|ов|и|ів)?|lemak|chất béo|ไขมัน|वसा"
    static let calories = "ккал|kkal|калори[ийя]|калорій|θερμίδες|calorii|kalorii|kalorier|kaloria|kalori|kalória|แคลอรี่?|กิโลแคลอรี่?|कैलोरी|大卡|卡路里|熱量"
    static let servings = "porcj[ei]|porcja|portioner|porsjoner|annosta|porc[eí]|adag|porți[ei]|μερίδες|porsiyon|kişilik|порци[ияй]|порці[їй]|porsi|phần|khẩu phần|ที่|सर्विंग"
}
