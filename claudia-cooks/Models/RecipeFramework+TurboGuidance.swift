//
//  RecipeFramework+TurboGuidance.swift
//  claudia-cooks
//

import Foundation

extension RecipeFramework {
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
}
