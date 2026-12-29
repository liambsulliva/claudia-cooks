//
//  IngredientIcon.swift
//  claudia-cooks
//

import Foundation

enum IngredientIcon {
    static let placeholder = "food-meal"

    //* returns the FoodIcons asset for a catalogue item, a selected variant, a typed custom item or a food as a recipe writes it
    static func name(for ingredient: String) -> String {
        if let known = found[ingredient] { return known }
        let icon = lookedUp(ingredient)
        found[ingredient] = icon
        return icon
    }

    private static var found: [String: String] = [:]

    private static func lookedUp(_ ingredient: String) -> String {
        let icon = iconsByKey[IngredientNameKey.key(ingredient)]
            ?? iconsByKey[IngredientNameKey.key(baseName(of: ingredient))]
            ?? writtenIcon(for: ingredient)
            ?? placeholder
        // "pepper" is the spice and "peppers" are the vegetable, which the singular key can't tell apart
        return icon == "food-pestle-mortar" && ingredient.lowercased().hasSuffix("peppers") ? "food-bell-pepper" : icon
    }

    //* the icon of the food in "sliced celery stalks" or "peeled and diced carrots", from the first part that names one
    private static func writtenIcon(for ingredient: String) -> String? {
        ingredient.replacing(halves, with: "half half").replacing(joints, with: ",")
            .split(separator: ",")
            .lazy
            .compactMap { iconEnding(IngredientNameKey.words(String($0))) }
            .first
    }

    //* a name ends in its food, after any cuts, so "chicken thighs" is chicken and "chicken wing sauce" is a sauce
    private static func iconEnding(_ words: [String]) -> String? {
        // "celery root" and "stew meat" are foods of their own, though they end in a cut
        for start in words.indices.dropLast() {
            if let icon = iconsByKey[words[start...].joined(separator: " ")] { return icon }
        }
        let cutCount = words.reversed().prefix(while: isCut).count
        for dropped in stride(from: cutCount, through: 0, by: -1) {
            let kept = words.dropLast(dropped)
            for start in kept.indices {
                if let icon = iconsByKey[kept[start...].joined(separator: " ")] { return icon }
            }
        }
        return nil
    }

    private static func isCut(_ word: String) -> Bool {
        cuts.contains(word) || word.count > 4 && word.hasSuffix("ed") && !word.hasSuffix("eed")
    }

    private static let halves = #/half and half/#.ignoresCase()
    private static let joints = #/[(),;:\/]|\s(?:and|or|plus|with|in|for|at|to|from|such as)\s/#.ignoresCase()
    private static let cuts = IngredientSense.cuts.union([
        "juice", "zest", "peel", "rind", "yolk", "white", "wash", "chip", "flake", "kernel", "segment", "patty", "burger", "stem", "head",
        "sheet", "bit", "stick", "block", "heart", "tip", "end", "bone", "skin", "bunch", "puree", "pulp", "piece", "ribbon", "matchstick",
    ])

    // Game Icons names besides ginger, each asset is the name with a food- prefix
    static let itemsByIcon: [String: [String]] = [
        "chicken-leg": ["Chicken"],
        "salmon": ["Salmon", "Trout", "Arctic Char"],
        "shrimp": ["Shrimp", "Prawn"],
        "steak": ["Beef", "Steak", "Veal", "Venison", "Bison", "Short Rib", "Brisket", "Sirloin", "Ribeye", "Stew Meat"],
        "pig": ["Pork", "Ribs", "Carnitas"],
        "roast-chicken": ["Turkey"],
        "sheep": ["Lamb", "Mutton", "Goat"],
        "duck": ["Duck", "Duck Fat"],
        "big-egg": ["Eggs"],
        "cube": ["Tofu", "Tempeh", "Seitan"],
        "jelly-beans": ["Beans", "Lentils", "Edamame", "Black Eyed Pea"],
        "peas": ["Chickpeas", "Pea", "Green Bean", "String Bean", "Snow Pea", "Snap Pea", "Okra", "Hummus"],
        "bowl-of-rice": ["Rice", "Rice Paper", "Risotto"],
        "noodles": ["Noodles", "Ramen", "Udon", "Soba", "Vermicelli"],
        "noodle-ball": [
            "Pasta", "Spaghetti", "Macaroni", "Penne", "Fettuccine", "Linguine", "Rigatoni", "Lasagna", "Orzo",
            "Gnocchi",
        ],
        "sliced-bread": [
            "Bread", "Bun", "Roll", "Toast", "Bagel", "English Muffin", "Breadcrumb", "Bread Crumb", "Panko", "Crouton",
            "Pita", "Naan", "Flatbread", "Brioche",
        ],
        "grain": ["Quinoa", "Couscous", "Bulgur", "Barley", "Millet", "Oat", "Oatmeal", "Granola"],
        "wheat": ["Farro", "Wheat Germ", "Semolina"],
        "corn": ["Polenta", "Corn", "Cornmeal", "Grits", "Hominy", "Masa Harina"],
        "tacos": ["Tortilla", "Taco Shell", "Tostada"],
        "potato": ["Potatoes", "Sweet Potato", "Potato Starch", "French Fries", "Tater Tot", "Hash Brown"],
        "banana": ["Banana", "Plantain"],
        "ginger": ["Ginger", "Galangal", "Turmeric Root"],
        "root-tip": ["Cassava", "Celery Root", "Horseradish", "Jicama", "Yam", "Wasabi"],
        "carrot": ["Carrots", "Parsnips", "Vegetable", "Veggie"],
        "three-leaves": [
            "Spinach", "Kale", "Arugula", "Chard", "Salad", "Greens", "Watercress", "Microgreens", "Mesclun",
            "Spring Mix", "Collard",
        ],
        "cabbage": [
            "Cabbage", "Lettuce", "Bok Choy", "Brussels Sprout", "Kimchi", "Sauerkraut", "Radicchio", "Coleslaw",
            "Romaine", "Iceberg", "Endive", "Escarole",
        ],
        "broccoli": ["Broccoli", "Cauliflower", "Broccolini", "Cauliflower Rice"],
        "bell-pepper": ["Bell Pepper", "Red Pepper", "Green Pepper", "Yellow Pepper", "Orange Pepper", "Sweet Pepper"],
        "tomato": ["Tomatoes", "Tomato Juice", "Tomato Paste", "Salsa", "Marinara", "Tomato Sauce", "Tomato Puree", "Passata"],
        "pickle": [
            "Cucumber", "Zucchini", "Pickle", "Pickle Relish", "Courgette", "Gherkin", "Cornichon", "Yellow Squash",
            "Summer Squash",
        ],
        "aubergine": ["Eggplant"],
        "mushroom": ["Mushrooms", "Mushroom Powder", "Shiitake", "Portobello", "Cremini", "Chanterelle", "Porcini", "Truffle"],
        "beet": ["Beets", "Turnips", "Rutabaga", "Kohlrabi"],
        "raddish": ["Radish", "Daikon"],
        "cheese-wedge": [
            "Parmesan", "Cheddar", "Swiss", "Pecorino", "Manchego", "Feta", "Goat Cheese", "Mozzarella", "Ricotta",
            "Cream Cheese", "Blue Cheese", "Cheese", "Paneer", "Halloumi", "Brie", "Gouda", "Gruyere", "Provolone",
            "Monterey Jack", "Pepper Jack", "Cotija", "Mascarpone", "Queso Fresco", "Burrata",
        ],
        "olive": ["Olive Oil", "Olive", "Caper"],
        "sesame": ["Sesame Oil", "Tahini", "Sesame Seed", "Seed"],
        "avocado": ["Avocado Oil", "Avocado", "Guacamole"],
        "coconuts": [
            "Coconut Oil", "Coconut Milk", "Coconut", "Coconut Cream", "Coconut Water", "Coconut Sugar", "Coconut Flake",
        ],
        "jug": ["Vegetable Oil", "Oil", "Cooking Spray"],
        "grapes": ["Grapeseed Oil", "Grape", "Raisin"],
        "butter": ["Butter", "Ghee", "Margarine", "Lard", "Shortening"],
        "bacon": ["Bacon Fat", "Bacon", "Pancetta", "Guanciale"],
        "garlic": ["Garlic"],
        "bulb": ["Onion", "Shallot"],
        "leek": ["Leeks", "Scallions", "Spring Onion", "Green Onion", "Celery", "Fennel", "Bamboo Shoot"],
        "high-grass": ["Lemongrass", "Chives", "Sprout"],
        "chili-pepper": [
            "Chiles", "Jalapeño", "Fresno", "Habanero", "Chile Pepper", "Chili Pepper", "Chili", "Chilli", "Chilies",
            "Chillies", "Serrano", "Serrano Pepper", "Poblano", "Poblano Pepper", "Chipotle", "Chipotle Pepper",
            "Jalapeño Pepper", "Habanero Pepper", "Ancho", "Pepperoncini", "Banana Pepper", "Thai Pepper",
            "Ghost Pepper", "Shishito Pepper", "Cherry Pepper", "Scotch Bonnet",
        ],
        "powder": [
            "Cumin", "Paprika", "Turmeric", "Cinnamon", "Coriander", "Nutmeg", "Powder", "Spice", "Seasoning", "Cayenne",
            "Cayenne Pepper", "Clove", "Cardamom", "Allspice", "Saffron", "Sumac", "Masala", "Star Anise", "Cumin Seed",
            "Coriander Seed", "Fennel Seed", "Za'atar", "Zaatar", "Dry Rub", "Cream of Tartar", "Nutritional Yeast",
        ],
        "salt-shaker": ["Salt", "Salt Substitute"],
        "pestle-mortar": ["Black Pepper", "Pepper", "White Pepper", "Peppercorn"],
        "herbs-bundle": [
            "Oregano", "Thyme", "Rosemary", "Dried Basil", "Herb", "Basil", "Parsley", "Cilantro", "Mint", "Dill",
            "Sage", "Tarragon", "Marjoram", "Chervil",
        ],
        "falling-leaf": ["Bay Leaf"],
        "hot-spices": ["Red Pepper Flakes", "Chili Flake", "Gochugaru", "Pepper Flake"],
        "square-bottle": [
            "Rice Vinegar", "Apple Cider Vinegar", "Balsamic", "White Wine Vinegar", "Red Wine Vinegar", "Sherry Vinegar", "Vinegar",
            "Extract",
        ],
        "lemon": ["Lemon"],
        "cut-lemon": ["Lime", "Key Lime"],
        "orange": ["Orange", "Orange Marmalade"],
        "tangerine": ["Yuzu", "Tangerine", "Mandarin", "Clementine"],
        "orange-slice": ["Grapefruit"],
        "cooking-pot": [
            "Chicken Broth", "Vegetable Broth", "Beef Broth", "Dashi", "Stock Concentrate", "Broth", "Stock", "Bouillon",
            "Soup", "Bouillon Cube", "Stock Cube", "Gravy",
        ],
        "wine-glass": ["White Wine", "Red Wine", "Sherry", "Wine", "Vermouth", "Marsala", "Champagne", "Prosecco"],
        "sake-bottle": ["Sake", "Mirin"],
        "water-drop": ["Water"],
        "ketchup": [
            "Hot Sauce", "Soy Sauce", "Worcestershire", "Ketchup", "Mustard", "Sauce", "Sriracha", "Tamari", "Hoisin",
            "Aioli", "Dressing", "Vinaigrette", "Ponzu", "Aminos",
        ],
        "peanut": ["Peanut Butter", "Peanut"],
        "double-fish": ["Fish Sauce", "Anchovy Paste", "Fish", "Tuna", "Anchovy", "Sardine", "Mackerel", "Herring"],
        "ham-shank": ["Ham", "Prosciutto", "Spam"],
        "sausage": ["Sausage", "Chorizo", "Bratwurst", "Kielbasa", "Andouille", "Hot Dog", "Frankfurter"],
        "sliced-sausage": ["Salami", "Pepperoni", "Mortadella", "Bologna"],
        "hamburger": ["Hamburger", "Burger"],
        "flatfish": ["White Fish", "Cod", "Halibut", "Tilapia", "Sole", "Flounder", "Haddock", "Sea Bass", "Snapper", "Catfish"],
        "canned-fish": ["Canned Tuna", "Canned Salmon", "Canned Sardines"],
        "fish-eggs": ["Caviar", "Roe"],
        "crab": ["Crab", "Crabmeat", "Lobster", "Crawfish", "Surimi"],
        "squid": ["Squid", "Calamari"],
        "octopus": ["Octopus"],
        "mussel": ["Mussel", "Clam"],
        "oyster": ["Oyster"],
        "scallop": ["Scallop"],
        "asparagus": ["Asparagus"],
        "artichoke": ["Artichoke"],
        "pumpkin": ["Pumpkin", "Squash", "Pumpkin Seed", "Pepita"],
        "algae": ["Seaweed", "Nori", "Kelp", "Kombu", "Wakame"],
        "milk-carton": [
            "Milk", "Cream", "Sour Cream", "Half and Half", "Half Half", "Buttermilk", "Creme Fraiche", "Yogurt", "Kefir", "Creamer",
        ],
        "ice-cream-scoop": ["Ice Cream", "Gelato", "Sorbet"],
        "ice-cube": ["Ice"],
        "almond": ["Almond", "Almond Butter", "Marzipan"],
        "acorn": [
            "Nut", "Walnut", "Pecan", "Cashew", "Hazelnut", "Pistachio", "Pine Nut", "Macadamia", "Chestnut",
            "Cashew Butter", "Nut Butter",
        ],
        "sunflower": ["Sunflower Seed", "Sunflower Seed Butter", "Sunflower Oil"],
        "flour": ["Flour", "Cornstarch", "Starch", "Baking Mix", "Cake Mix", "Pancake Mix"],
        "powder-bag": [
            "Sugar", "Baking Powder", "Baking Soda", "Yeast", "Gelatin", "Cocoa Powder", "Protein Powder", "Sweetener",
            "Stevia",
        ],
        "honey-jar": ["Honey", "Agave", "Syrup", "Molasses", "Agave Nectar"],
        "maple-leaf": ["Maple Syrup"],
        "mason-jar": [
            "Miso", "Jam", "Jelly", "Preserve", "Marmalade", "Pesto", "Relish", "Chutney", "Paste", "Harissa",
            "Gochujang", "Nutella", "Mayonnaise", "Mayo",
        ],
        "vanilla-flower": ["Vanilla", "Vanilla Bean", "Vanilla Extract"],
        "chocolate-bar": ["Chocolate", "Cocoa", "Cacao"],
        "coffee-beans": ["Coffee", "Espresso", "Coffee Bean"],
        "teapot-leaves": ["Tea", "Matcha"],
        "beer-stein": ["Beer", "Stout", "Lager"],
        "brandy-bottle": ["Brandy", "Cognac", "Rum", "Whiskey", "Bourbon", "Vodka", "Tequila", "Gin", "Liqueur"],
        "shiny-apple": ["Apple", "Applesauce", "Apple Butter", "Cider"],
        "pear": ["Pear"],
        "peach": ["Peach", "Nectarine", "Apricot"],
        "plum": ["Plum", "Prune"],
        "cherry": ["Cherry"],
        "strawberry": ["Strawberry"],
        "raspberry": ["Raspberry", "Blackberry"],
        "berries-bowl": ["Berry", "Blueberry", "Cranberry", "Currant"],
        "fruit-bowl": ["Fruit", "Mango", "Papaya", "Pomegranate", "Pomegranate Seed", "Fig", "Date", "Guava", "Passion Fruit"],
        "pineapple": ["Pineapple"],
        "watermelon": ["Watermelon", "Melon", "Cantaloupe", "Honeydew"],
        "kiwi-fruit": ["Kiwi"],
        "cookie": ["Cookie", "Cracker", "Biscuit"],
        "croissant": ["Croissant", "Puff Pastry", "Pastry", "Phyllo"],
        "pretzel": ["Pretzel"],
        "popcorn": ["Popcorn"],
        "dough-roller": ["Dough", "Pie Crust", "Pizza Crust", "Wrapper"],
    ]

    private static let iconsByKey: [String: String] = {
        var icons: [String: String] = [:]
        for (icon, items) in itemsByIcon {
            for item in items {
                icons[IngredientNameKey.key(item)] = "food-\(icon)"
            }
        }

        // a typed "Chicken Wings" or "Ground Beef" names a known variant, so it takes its base item's icon
        for (base, variants) in IngredientVariantCatalog.defaultVariantsByBase {
            guard let icon = icons[IngredientNameKey.key(base)] else { continue }
            for variant in variants {
                for name in ["\(base) \(variant)", "\(variant) \(base)"] {
                    let key = IngredientNameKey.key(name)
                    if icons[key] == nil {
                        icons[key] = icon
                    }
                }
            }
        }
        return icons
    }()

    //* strips the variant from "Chicken · Wings" and from the "Chicken (Wings)" label form
    private static func baseName(of ingredient: String) -> String {
        let base = IngredientSelectionLabel.baseOption(from: ingredient)
        guard base.hasSuffix(")"), let open = base.firstIndex(of: "(") else {
            return base
        }
        return String(base[..<open])
    }
}
