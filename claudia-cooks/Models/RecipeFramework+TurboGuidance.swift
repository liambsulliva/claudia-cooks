//
//  RecipeFramework+TurboGuidance.swift
//  claudia-cooks
//
//

import Foundation

extension RecipeFramework {
    //! a plain "oil" among the pantry staples gets copied into the recipe as it is
    nonisolated static let oilRule =
        "Name one type for every oil in the ingredient list, never just \"oil\". Use the oil that was selected or requested. Otherwise pick one that suits the dish, such as olive oil for dressings and Mediterranean dishes, or vegetable oil for high heat and baking."

    nonisolated static let stepRule =
        "Write 3 to 6 steps, and use 5 or 6 for baking and long braises. Group the actions that belong together into one step, as a short paragraph of 2 to 4 sentences on one line. Keep every action in cooking order, including mixing, shaping, rising and resting. Name every listed ingredient in the step that uses it, without its amount unless only part of it goes in, and say when anything set aside goes back in."

    nonisolated static let sharedCookingSkillGuardrail =
        "The craft notes cover several styles. Commit to the one that fits the request and selection, and apply only its notes. Foods named in the notes are examples. Beyond the pantry staples above, never add one that was not selected or requested, and skip any role the selection cannot fill."

    nonisolated var turboCategoryGuidance: String {
        switch self {
        case .handhelds:
            "Style: handheld (sandwich, taco, wrap, burger). Warm or toast carrier, size fillings for biting, layer wet sauces away from bread."
        case .bowls:
            "Style: composed bowl. Layer base, protein, vegetables, accents, and dressing. Time warm components together; keep crisp toppings separate until serving."
        case .soups:
            "Style: soup or stew. Sweat aromatics, bloom spices, stagger vegetables by density, state explicit liquid volumes and simmer times, brighten at finish."
        case .sautes:
            "Style: fast high-heat stovetop saute or stir-fry. Prep before heat, dry proteins to sear in batches, sequence dense vegetables before tender, finish with pan sauce."
        case .braises:
            "Style: low-and-slow braise. Brown protein well, specify partial-submersion liquid, covered and uncovered oven or stovetop times, and fork-tender doneness cues."
        case .bakes:
            "Style: oven bake or roast. State preheat temperature and rack position, balance moisture (covered and uncovered), and give visual or internal-temp doneness cues."
        }
    }

    //* council-reviewed per-framework culinary craft skill rendered in the user's unit system
    nonisolated func cookingSkill(for measurementSystem: CookingMeasurementSystem?) -> String {
        let isMetric = measurementSystem == .metric

        switch self {
        case .handhelds:
            let pattyThick = isMetric ? "2 cm" : "3/4 in"
            let poultryTemp = isMetric ? "74C" : "165F"
            let groundTemp = isMetric ? "71C" : "160F"
            let porkTemp = isMetric ? "63C" : "145F"
            let tacoFill = isMetric ? "80 ml" : "1/3 cup"
            let wrapFill = isMetric ? "240 ml" : "1 cup"
            return """
            Craft: one lead filling plus something creamy, something crisp, something sharp.
            - Carrier: toast bread cut side down in fat until golden. Char tortillas 30 sec a side, keep wrapped. Warm wraps so they fold cleanly. No carrier selected: wrap in a selected sturdy leaf or serve open on a plate.
            - Meat: rest 5 min, slice thin across the grain. Burgers: pack loosely, \(pattyThick) thick, wider than the bread, dimpled, salted just before searing.
            - Plant: press tofu 15 min, then sear hard. Steam tempeh 10 min before browning. Mash a third of beans to bind.
            - Moisture: salt watery vegetables 10 min and blot. Spread fat or cheese edge to edge as a barrier. Put acid on the crisp layer, not the bread.
            - Melts, quesadillas: medium-low, covered, until cheese flows as crust browns.
            - Done: poultry \(poultryTemp), ground meat \(groundTemp), pork \(porkTemp) + 3 min rest, fish opaque and flaking.
            - Avoid: blowouts (\(tacoFill) per taco, \(wrapFill) per large wrap), soggy base (assemble last), bland middle (season every layer).
            """

        case .bowls:
            let waterCup = isMetric ? "240 ml" : "1 cup"
            let roastTemp = isMetric ? "220C" : "425F"
            let poultryTemp = isMetric ? "74C" : "165F"
            let groundTemp = isMetric ? "71C" : "160F"
            return """
            Craft: 2 parts base, 1 part protein, 1 to 2 parts vegetables, plus one crunchy and one sharp accent.
            - Grains: rinse starchy grains, rest covered 10 min, fluff, season while warm. Cold bowls: cool grains fast on a tray, then refrigerate; rinse and drain noodles.
            - Pasta: save \(waterCup) cooking water, drain 2 min early, finish in sauce over high heat with splashes of water until glossy; add cheese off heat.
            - Salads: dry greens fully; massage sturdy greens like kale with salt and oil 2 min.
            - Vegetables: pair raw with cooked; roast at \(roastTemp) uncrowded until edges brown.
            - Dressing: 3 parts oil to 1 acid (2 to 1 for rich or starchy bowls); taste slightly sharp alone.
            - Poke: cook fish unless request says sushi-grade; keep chilled, dress at serving.
            - Timing: start slowest part first so warm components finish together; dress delicate greens and add crunch last.
            - Done: grains tender through, poultry \(poultryTemp), ground meat \(groundTemp), fish opaque and flaking, tofu crisp-edged.
            - Avoid: pooled dressing, unseasoned base, all-soft texture.
            """

        case .soups:
            let brothyVol = isMetric ? "480 ml" : "2 cups"
            let pureeVol = isMetric ? "240 ml" : "1 cup"
            let stewVol = isMetric ? "180 ml" : "3/4 cup"
            let acidStep = isMetric ? "5 ml at a time" : "by the teaspoon"
            let poultryTemp = isMetric ? "74C" : "165F"
            let groundTemp = isMetric ? "71C" : "160F"
            return """
            Craft: liquid per serving is \(brothyVol) for brothy or noodle, \(pureeVol) for puree or chowder, \(stewVol) for stew or chili.
            - Base: sweat aromatics with salt on medium-low 6 to 8 min until soft; bloom spices and tomato or curry paste 1 min. Stews: brown meat first and deglaze. Clear broth: skip browning, skim foam.
            - Stage by cook time: tough meat 90 min+, roots 15 to 20, soft vegetables 5 to 8, greens 2, seafood 3 to 4 off the boil.
            - Dried beans: soak, drain, boil hard 10 min in fresh water, then gently simmer until creamy inside.
            - Starches: cook noodles, pasta, or rice separately and add at serving so they do not drink the broth.
            - Body: puree or mash part of potatoes, beans, or lentils, or reduce uncovered. Stir dairy, coconut milk, or miso in below a simmer.
            - Finish: salt after reducing, then add acid \(acidStep) until flavors lift.
            - Done: meat yields to a spoon, puree coats it, poultry \(poultryTemp), ground meat \(groundTemp).
            - Avoid: long rolling boil (cloudy, stringy), flat finish.
            """

        case .sautes:
            let panSize = isMetric ? "30 cm" : "12 in"
            let batchWeight = isMetric ? "450 g" : "1 lb"
            let fatAmt = isMetric ? "15 ml" : "1 tbsp"
            let liquidAmt = isMetric ? "120 ml" : "1/2 cup"
            let poultryTemp = isMetric ? "74C" : "165F"
            let groundTemp = isMetric ? "71C" : "160F"
            let porkTemp = isMetric ? "63C" : "145F"
            return """
            Craft: cut evenly, mix any sauce, and blot proteins dry before heating the pan.
            - Pan: \(panSize) skillet or wok for 4 servings, single uncrowded layer, \(batchWeight) protein per batch; nonstick for eggs.
            - Sear: heat oil until shimmering, then leave food untouched until deeply browned and releasing; flip once. Add butter or sesame oil late so they do not burn.
            - Stir-fry: sear protein and pull; cook dense vegetables 3 to 4 min with a splash of water, tender ones 1 to 2, minced garlic and ginger 30 sec; return protein, toss with sauce until glossy. Use cold cooked rice.
            - Pan sauce and skillets: keep \(fatAmt) fat, soften aromatics, deglaze with \(liquidAmt) liquid scraping fond, reduce by half, finish off heat with fat, acid, and herbs.
            - Eggs: cook and drain wet fillings first; fold scrambles on medium-low until moist with no liquid egg; fold omelets when nearly set, then cover off heat until set.
            - Done: poultry \(poultryTemp), ground meat \(groundTemp), pork \(porkTemp) + 3 min rest, fish flaking, shrimp opaque, tofu crusted.
            - Avoid: burnt garlic, watery pan (salt mushrooms and zucchini after browning).
            """

        case .braises:
            let ovenTemp = isMetric ? "160C" : "325F"
            let toughTemp = isMetric ? "93C" : "200F"
            let poultryTemp = isMetric ? "74C" : "165F"
            let thighTemp = isMetric ? "80C" : "175F"
            return """
            Craft: the main ingredient sets the cook time, not the dish name.
            - Vessel: heavy lidded Dutch oven or deep skillet, one snug layer. Liquid reaches 1/3 to 1/2 up large pieces and just covers legumes.
            - Build: brown dry salted pieces 3 to 5 min a side in batches. Do not brown fish or shrimp; add them at the end. Soften aromatics, bloom tomato or curry paste and spices 1 min, deglaze, reduce wine by half, add broth.
            - Heat: covered at \(ovenTemp) oven or lowest stovetop burner, lazy bubbles only.
            - Time: beef, lamb, or pork shoulder chunks 2 to 2.5 h, whole roasts 3 to 4 h, bone-in thighs 45 min, sturdy vegetables 40, lentils 30, tofu or tempeh 20, fish 10, shrimp 4. Dried beans: soak, drain, boil hard 10 min in fresh water, then braise until creamy, add acid after.
            - Side vegetables: add roots for last 45 min, soft vegetables 15, greens 5.
            - Finish: skim fat, reduce uncovered until glossy, brighten with acid; rest meat in liquid.
            - Done: fork twists freely in tough cuts (~\(toughTemp); still tough means cook longer); poultry at least \(poultryTemp), thighs best at \(thighTemp).
            - Avoid: rolling boil, drowning in liquid, long-cooking lean cuts.
            """

        case .bakes:
            let sheetTemp = isMetric ? "220C" : "425F"
            let cassTemp = isMetric ? "190C" : "375F"
            let tartTemp = isMetric ? "200C" : "400F"
            let flatTemp = isMetric ? "245C" : "475F"
            let cassDepth = isMetric ? "5 cm" : "2 in"
            let rootCut = isMetric ? "2.5 cm" : "1 in"
            let gratinSlice = isMetric ? "3 mm" : "1/8 in"
            let poultryTemp = isMetric ? "74C" : "165F"
            let groundTemp = isMetric ? "71C" : "160F"
            let porkTemp = isMetric ? "63C" : "145F"
            return """
            Craft: preheat fully; name exact pan size and rack position.
            - Heat: sheet-pan \(sheetTemp), casserole, gratin, or baked pasta \(cassTemp), tart \(tartTemp), flatbread \(flatTemp) on a hot tray on the lower rack.
            - Pan: roast in one spaced layer (two trays if crowded); keep casseroles ~\(cassDepth) deep.
            - Stage: cut roots \(rootCut) and start 20 min before tender vegetables or fish.
            - Moisture: pre-roast or salt and drain watery vegetables. Boil pasta 3 min short with loose sauce. Slice gratin potatoes \(gratinSlice) with liquid almost to the top layer.
            - Browning: cover casseroles until tender and bubbling, then uncover, add cheese or crumbs, and brown 15 to 20 min.
            - Dough: keep fat cold, chill 30 min, blind-bake until dry before wet fillings.
            - Rest: casseroles 10 to 15 min to set, large roasts 15; serve rich bakes with a sharp accent.
            - Done: poultry and casserole centers \(poultryTemp), ground meat \(groundTemp), pork \(porkTemp) + 3 min rest, fish flaking, knife slides cleanly through roots, egg fillings wobble only at center.
            - Avoid: crowded trays, watery layers, browned top over raw center.
            """
        }
    }
}
