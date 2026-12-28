export interface Translation {
  code: string;
  language: string;
  kind: string;
  title: string;
  ingredientsLabel: string;
  ingredients: string[];
  stepsLabel: string;
  step: string;
}

export const originalRecipe = {
  title: "Potato Gratin",
  ingredients: [
    "2 lb Yukon Gold potatoes, sliced thin",
    "3 cloves garlic, minced",
    "nutmeg",
    "1 cup shredded Swiss",
    "1/2 cup grated Parmesan",
    "2 tbsp olive oil",
  ],
  steps: [
    "Toss the potatoes with the garlic, nutmeg and oil.",
    "Cover and bake at 375 for 40 minutes.",
    "Uncover, add the cheese, and bake until it bubbles.",
  ],
};

export const ingredientIcons = [
  "food-potato",
  "food-garlic",
  "food-hot-spices",
  "food-cheese-wedge",
  "food-cheese-wedge",
  "food-olive",
];

// the nutmeg line has no amount in the original, so it waits for an answer
export const unsureLine = 2;

// TODO: replace these with translations from the 1.1.0 app
export const translations: Translation[] = [
  {
    code: "en",
    language: "English",
    kind: "Bakes",
    title: "Potato Gratin",
    ingredientsLabel: "Ingredients",
    ingredients: [
      "2 lb Yukon Gold potatoes, sliced thin",
      "3 cloves garlic, minced",
      "1/2 tsp nutmeg",
      "1 cup Swiss cheese, shredded",
      "1/2 cup Parmesan, grated",
      "2 tbsp olive oil",
    ],
    stepsLabel: "Steps",
    step: "Cover and bake at 375°F for 40 minutes.",
  },
  {
    code: "es",
    language: "Español",
    kind: "Horneados",
    title: "Gratinado de patatas",
    ingredientsLabel: "Ingredientes",
    ingredients: [
      "900 g de patatas Yukon Gold en rodajas finas",
      "3 dientes de ajo picados",
      "1/2 cucharadita de nuez moscada",
      "120 g de queso suizo rallado",
      "50 g de parmesano rallado",
      "2 cucharadas de aceite de oliva",
    ],
    stepsLabel: "Pasos",
    step: "Cubre y hornea a 190 °C durante 40 minutos.",
  },
  {
    code: "fr",
    language: "Français",
    kind: "Plats au four",
    title: "Gratin de pommes de terre",
    ingredientsLabel: "Ingrédients",
    ingredients: [
      "900 g de pommes de terre Yukon Gold en fines tranches",
      "3 gousses d'ail hachées",
      "1/2 c. à café de muscade",
      "120 g de fromage suisse râpé",
      "50 g de parmesan râpé",
      "2 c. à soupe d'huile d'olive",
    ],
    stepsLabel: "Étapes",
    step: "Couvrez et enfournez à 190 °C pendant 40 minutes.",
  },
  {
    code: "ja",
    language: "日本語",
    kind: "オーブン料理",
    title: "じゃがいものグラタン",
    ingredientsLabel: "材料",
    ingredients: [
      "じゃがいも 900g（薄切り）",
      "にんにく 3片（みじん切り）",
      "ナツメグ 小さじ1/2",
      "スイスチーズ 120g（細切り）",
      "パルメザン 50g（すりおろし）",
      "オリーブオイル 大さじ2",
    ],
    stepsLabel: "作り方",
    step: "ふたをして190℃で40分焼く。",
  },
];
