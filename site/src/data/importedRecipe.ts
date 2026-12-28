export interface Translation {
  code: string;
  language: string;
  kind: string;
  title: string;
  ingredientsLabel: string;
  ingredients: string[];
  saltAsPrinted: string;
  stepsLabel: string;
  steps: string[];
}

export const cardAlt =
  "A printed recipe card for Pedernales River Chili, with a drawing of the LBJ Ranch above ten ingredients and the instructions";

export const ingredientIcons = [
  "food-steak",
  "food-bulb",
  "food-garlic",
  "food-herbs-bundle",
  "food-hot-spices",
  "food-hot-spices",
  "food-tomato",
  "food-salt-shaker",
  "food-water-drop",
];

// the card says "salt to taste", so this line waits for an answer
export const saltLine = 7;

// TODO: replace these with the 1.1.0 app's import and translations of the card
export const translations: Translation[] = [
  {
    code: "en",
    language: "English",
    kind: "Soups",
    title: "Pedernales River Chili",
    ingredientsLabel: "Ingredients",
    ingredients: [
      "4 lb chili meat",
      "1 large onion",
      "2 cloves garlic",
      "1 tsp ground oregano",
      "1 tsp cumin seed",
      "6 tsp chili powder, more if needed",
      "2 cans Ro-tel tomatoes",
      "2 tsp salt",
      "2 cups hot water",
    ],
    saltAsPrinted: "Salt to taste",
    stepsLabel: "Steps",
    steps: [
      "Sear the meat, onion and garlic in a large, heavy skillet until light colored.",
      "Add the oregano, cumin, chili powder, tomatoes and hot water.",
      "Bring to a boil, then simmer for about 1 hour, skimming off the fat.",
    ],
  },
  {
    code: "es",
    language: "Español",
    kind: "Sopas",
    title: "Chili del río Pedernales",
    ingredientsLabel: "Ingredientes",
    ingredients: [
      "1,8 kg de carne para chili",
      "1 cebolla grande",
      "2 dientes de ajo",
      "1 cucharadita de orégano molido",
      "1 cucharadita de semillas de comino",
      "6 cucharaditas de chile en polvo",
      "2 latas de tomates Ro-tel",
      "2 cucharaditas de sal",
      "475 ml de agua caliente",
    ],
    saltAsPrinted: "Sal al gusto",
    stepsLabel: "Pasos",
    steps: [
      "Dora la carne, la cebolla y el ajo en una sartén grande y pesada.",
      "Añade el orégano, el comino, el chile, los tomates y el agua.",
      "Lleva a ebullición y cuece a fuego lento 1 hora, retirando la grasa.",
    ],
  },
  {
    code: "fr",
    language: "Français",
    kind: "Soupes",
    title: "Chili de la Pedernales",
    ingredientsLabel: "Ingrédients",
    ingredients: [
      "1,8 kg de viande à chili",
      "1 gros oignon",
      "2 gousses d'ail",
      "1 c. à café d'origan moulu",
      "1 c. à café de graines de cumin",
      "6 c. à café de piment en poudre",
      "2 boîtes de tomates Ro-tel",
      "2 c. à café de sel",
      "475 ml d'eau chaude",
    ],
    saltAsPrinted: "Sel, selon le goût",
    stepsLabel: "Étapes",
    steps: [
      "Saisissez la viande, l'oignon et l'ail dans une grande poêle épaisse.",
      "Ajoutez l'origan, le cumin, le piment, les tomates et l'eau.",
      "Portez à ébullition, puis laissez mijoter 1 heure en dégraissant.",
    ],
  },
  {
    code: "ja",
    language: "日本語",
    kind: "スープ",
    title: "ペダネールズ川のチリ",
    ingredientsLabel: "材料",
    ingredients: [
      "チリ用の肉 1.8kg",
      "玉ねぎ（大）1個",
      "にんにく 2片",
      "オレガノ（粉末）小さじ1",
      "クミンシード 小さじ1",
      "チリパウダー 小さじ6",
      "Ro-telトマト 2缶",
      "塩 小さじ2",
      "お湯 475ml",
    ],
    saltAsPrinted: "塩 適量",
    stepsLabel: "作り方",
    steps: [
      "大きく厚手のフライパンで肉、玉ねぎ、にんにくを焼く。",
      "オレガノ、クミン、チリパウダー、トマト、お湯を加える。",
      "沸騰したら弱火にし、脂を取りながら約1時間煮込む。",
    ],
  },
];
