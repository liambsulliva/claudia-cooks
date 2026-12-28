//
//  ClassicIngredientPairings.swift
//  claudia-cooks
//

import Foundation

enum ClassicIngredientPairings {
    static func pairs(_ firstKey: String, _ secondKey: String) -> Bool {
        partnerKeys[firstKey]?.contains(secondKey) ?? false
    }

    // well-known combinations between default catalogue items, each pair listed once and read both ways
    static let table: [(item: String, partners: [String])] = [
        ("Chicken", ["Lemon", "Garlic", "Thyme", "Rice", "Chicken Broth", "Paprika", "Mushrooms", "White Wine"]),
        ("Salmon", ["Lemon", "Soy Sauce", "Miso", "Rice", "Cucumber", "Butter", "Mirin", "Cream Cheese"]),
        ("Shrimp", ["Garlic", "Butter", "Lemon", "Lime", "Chiles", "Coconut Milk", "Noodles", "Fish Sauce"]),
        ("Beef", ["Red Wine", "Onion", "Mushrooms", "Potatoes", "Black Pepper", "Beef Broth", "Worcestershire", "Thyme"]),
        ("Pork", ["Apple Cider Vinegar", "Cabbage", "Mustard", "Ginger", "Soy Sauce", "Garlic", "Lard"]),
        ("Turkey", ["Thyme", "Butter", "Sweet Potato", "Bread"]),
        ("Lamb", ["Rosemary", "Garlic", "Cumin", "Couscous", "Eggplant", "Feta", "Red Wine"]),
        ("Duck", ["Orange", "Potatoes", "Red Wine"]),
        ("White Fish", ["Lemon", "Butter", "Olive Oil", "White Wine", "Tomatoes", "Tortilla"]),
        ("Eggs", ["Butter", "Spinach", "Cheddar", "Bread", "Scallions", "Hot Sauce", "Tortilla", "Bacon Fat"]),
        ("Tofu", ["Soy Sauce", "Ginger", "Sesame Oil", "Scallions", "Rice", "Miso", "Broccoli", "Nutritional Yeast"]),
        ("Tempeh", ["Soy Sauce", "Peanut Butter", "Ginger", "Rice"]),
        ("Beans", ["Rice", "Cumin", "Tortilla", "Onion", "Jalapeño", "Lime", "Bacon Fat", "Lard", "Bay Leaf"]),
        ("Lentils", ["Cumin", "Turmeric", "Onion", "Ghee", "Carrots", "Spinach", "Coconut Milk", "Vegetable Broth"]),
        ("Chickpeas", ["Tahini", "Lemon", "Cumin", "Olive Oil", "Spinach", "Couscous", "Paprika"]),
        ("Seitan", ["Soy Sauce", "Mushrooms", "Garlic", "Vegetable Broth"]),
        ("Nuts", ["Beets", "Goat Cheese", "Blue Cheese", "Spinach"]),

        ("Rice", ["Soy Sauce", "Scallions", "Coconut Milk", "Rice Vinegar", "Ghee", "Chicken Broth"]),
        ("Noodles", ["Soy Sauce", "Sesame Oil", "Scallions", "Ginger", "Dashi", "Peanut Butter", "Chicken Broth"]),
        ("Pasta", ["Parmesan", "Tomatoes", "Garlic", "Olive Oil", "Pecorino", "Dried Basil", "Red Pepper Flakes", "Ricotta", "Anchovy Paste"]),
        ("Bread", ["Butter", "Garlic", "Olive Oil", "Cheddar", "Swiss", "Cream Cheese", "Manchego"]),
        ("Quinoa", ["Kale", "Lemon", "Feta", "Avocado Oil", "Cucumber"]),
        ("Farro", ["Mushrooms", "Arugula", "Goat Cheese", "Sherry Vinegar"]),
        ("Couscous", ["Lemon", "Cinnamon", "Zucchini"]),
        ("Polenta", ["Parmesan", "Butter", "Mushrooms"]),
        ("Tortilla", ["Lime", "Jalapeño", "Cheddar", "Hot Sauce", "Lard"]),
        ("Potatoes", ["Butter", "Rosemary", "Garlic", "Leeks", "Cheddar", "Bacon Fat", "Paprika"]),
        ("Sweet Potato", ["Cinnamon", "Coconut Oil", "Lime", "Nutmeg"]),
        ("Plantain", ["Beans", "Lime", "Coconut Oil", "Habanero"]),
        ("Parsnips", ["Thyme", "Butter", "Carrots"]),

        ("Spinach", ["Garlic", "Nutmeg", "Ricotta", "Feta"]),
        ("Kale", ["Garlic", "Lemon", "Parmesan", "Nutritional Yeast"]),
        ("Arugula", ["Lemon", "Parmesan", "Olive Oil", "Balsamic", "Goat Cheese", "Grapefruit"]),
        ("Cabbage", ["Apple Cider Vinegar", "Carrots", "Rice Vinegar", "Sesame Oil", "Bacon Fat"]),
        ("Lettuce", ["Blue Cheese", "Lemon", "White Wine Vinegar", "Mustard", "Anchovy Paste", "Parmesan"]),
        ("Chard", ["Garlic", "Lemon", "Olive Oil", "Beans", "Red Pepper Flakes"]),
        ("Broccoli", ["Garlic", "Cheddar", "Lemon", "Soy Sauce", "Red Pepper Flakes"]),
        ("Bell Pepper", ["Onion", "Paprika", "Oregano"]),
        ("Tomatoes", ["Mozzarella", "Olive Oil", "Garlic", "Balsamic", "Dried Basil", "Oregano", "Feta"]),
        ("Zucchini", ["Garlic", "Parmesan", "Lemon"]),
        ("Eggplant", ["Miso", "Tahini", "Garlic", "Olive Oil", "Tomato Paste"]),
        ("Mushrooms", ["Butter", "Thyme", "Shallot", "Sherry", "Soy Sauce", "Swiss"]),
        ("Cucumber", ["Rice Vinegar", "Feta", "Sesame Oil"]),
        ("Celery", ["Onion", "Carrots", "Butter", "Chicken Broth", "Blue Cheese"]),
        ("Corn", ["Butter", "Lime", "Jalapeño", "Tortilla", "Cheddar"]),
        ("Peas", ["Butter", "Parmesan", "Carrots", "Rice"]),
        ("Avocado", ["Lime", "Tomatoes", "Tortilla", "Eggs", "Shrimp"]),
        ("Green Beans", ["Garlic", "Butter", "Shallot", "Lemon", "Nuts"]),
        ("Carrots", ["Ginger", "Butter", "Cumin", "Orange", "Vegetable Broth"]),
        ("Beets", ["Goat Cheese", "Balsamic", "Orange"]),
        ("Celery Root", ["Mustard", "Butter", "Lemon"]),
        ("Turnips", ["Butter", "Thyme", "Miso"]),
        ("Radish", ["Butter", "Rice Vinegar", "Lime"]),

        ("Cheddar", ["Mustard"]),
        ("Swiss", ["White Wine", "Nutmeg"]),
        ("Pecorino", ["Black Pepper"]),
        ("Manchego", ["Sherry", "Olive Oil"]),
        ("Mozzarella", ["Olive Oil", "Dried Basil", "Balsamic"]),
        ("Ricotta", ["Lemon", "Nutmeg"]),
        ("Cream Cheese", ["Scallions", "Jalapeño"]),
        ("Blue Cheese", ["Beef", "Hot Sauce"]),
        ("Milk", ["Butter", "Eggs", "Potatoes", "Cheddar"]),
        ("Heavy Cream", ["Mushrooms", "Pasta", "Parmesan", "Garlic", "Leeks", "Potatoes"]),
        ("Sour Cream", ["Potatoes", "Tortilla", "Mushrooms", "Beef", "Beans", "Paprika", "Lime", "Dill"]),

        ("Avocado Oil", ["Lime", "Grapefruit"]),
        ("Coconut Oil", ["Ginger"]),
        ("Vegetable Oil", ["Ginger", "Scallions"]),
        ("Grapeseed Oil", ["White Wine Vinegar", "Mustard"]),
        ("Ghee", ["Cumin", "Turmeric"]),

        ("Shallot", ["White Wine", "Butter", "Sherry Vinegar", "White Wine Vinegar"]),
        ("Leeks", ["Butter", "Chicken Broth", "White Wine"]),
        ("Ginger", ["Garlic", "Scallions", "Turmeric"]),
        ("Lemongrass", ["Coconut Milk", "Fish Sauce", "Lime", "Chiles"]),
        ("Chiles", ["Lime", "Garlic", "Fish Sauce"]),
        ("Jalapeño", ["Lime"]),
        ("Habanero", ["Lime", "Orange"]),

        ("Cumin", ["Coriander"]),
        ("Turmeric", ["Black Pepper", "Coconut Milk"]),
        ("Cinnamon", ["Nutmeg", "Orange"]),
        ("Coriander", ["Lime"]),
        ("Oregano", ["Lemon", "Feta", "Olive Oil"]),
        ("Rosemary", ["Garlic", "Olive Oil"]),
        ("Bay Leaf", ["Beef Broth", "Red Wine", "Chicken Broth"]),
        ("Red Pepper Flakes", ["Garlic", "Olive Oil"]),
        ("Parsley", ["Lemon", "Garlic", "Butter", "Potatoes", "White Fish"]),
        ("Cilantro", ["Lime", "Jalapeño", "Chiles", "Cumin", "Avocado", "Beans"]),
        ("Basil", ["Tomatoes", "Mozzarella", "Pasta", "Garlic"]),
        ("Mint", ["Lamb", "Peas", "Cucumber", "Feta"]),
        ("Dill", ["Salmon", "Cucumber", "Lemon", "Potatoes"]),

        ("Rice Vinegar", ["Soy Sauce", "Sesame Oil"]),
        ("Apple Cider Vinegar", ["Mustard"]),
        ("Balsamic", ["Olive Oil"]),
        ("White Wine Vinegar", ["Mustard", "Olive Oil"]),
        ("Red Wine Vinegar", ["Olive Oil", "Oregano", "Mustard", "Shallot", "Cucumber", "Tomatoes", "Feta"]),
        ("Sherry Vinegar", ["Olive Oil"]),

        ("Vegetable Broth", ["Onion"]),
        ("Beef Broth", ["Onion", "Red Wine"]),
        ("Dashi", ["Miso", "Soy Sauce", "Mirin", "Tofu"]),
        ("White Wine", ["Garlic", "Butter"]),
        ("Red Wine", ["Tomato Paste"]),
        ("Mirin", ["Soy Sauce", "Sake"]),
        ("Sake", ["Soy Sauce", "Miso"]),
        ("Stock Concentrate", ["Water"]),
        ("Tomato Juice", ["Worcestershire", "Hot Sauce"]),

        ("Hot Sauce", ["Butter", "Chicken"]),
        ("Tahini", ["Lemon", "Garlic"]),
        ("Peanut Butter", ["Soy Sauce", "Lime", "Coconut Milk"]),
        ("Tomato Paste", ["Onion", "Garlic", "Beef"]),
        ("Fish Sauce", ["Lime", "Garlic"]),
        ("Honey", ["Mustard", "Soy Sauce", "Garlic", "Lemon", "Carrots", "Salmon", "Chicken", "Goat Cheese"]),
        ("Anchovy Paste", ["Garlic", "Lemon", "Olive Oil"]),
    ]

    private static let partnerKeys: [String: Set<String>] = {
        var keys: [String: Set<String>] = [:]
        for (item, partners) in table {
            let itemKey = IngredientNameKey.key(item)
            for partner in partners {
                let partnerKey = IngredientNameKey.key(partner)
                keys[itemKey, default: []].insert(partnerKey)
                keys[partnerKey, default: []].insert(itemKey)
            }
        }
        return keys
    }()
}
