export interface Translation {
  code: string;
  language: string;
  englishName: string;
  kind: string;
  title: string;
  ingredientsLabel: string;
  ingredients: string[];
  stepsLabel: string;
  steps: string[];
}

export const ingredientIcons = [
  "food-steak",
  "food-bulb",
  "food-garlic",
  "food-herbs-bundle",
  "food-powder",
  "food-powder",
  "food-tomato",
  "food-salt-shaker",
  "food-water-drop",
];

export const translations: Translation[] = [
  {
    code: "en",
    language: "English",
    englishName: "English",
    kind: "Soups",
    title: "Pedernales River Chili",
    ingredientsLabel: "Ingredients",
    ingredients: [
      "4 lbs. chili meat",
      "1 large onion",
      "2 cloves garlic",
      "1 tsp. ground oregano",
      "1 tsp. comino seed",
      "6 tsps. chili powder, more if needed",
      "2 cans Ro-tel tomatoes",
      "Salt to taste",
      "2 cups of hot water",
    ],
    stepsLabel: "Steps",
    steps: [
      "Put chili meat, onions and garlic in large heavy boiler or skillet. Sear until light colored.",
      "Add oregano, comino, chili powder, tomatoes and hot water.",
      "Bring to a boil, lower heat and simmer about one hour.",
      "As fat cooks out skim.",
    ],
  },
  {
    code: "es",
    language: "Español",
    englishName: "Spanish",
    kind: "Soups",
    title: "Chili de Pedernales River",
    ingredientsLabel: "Ingredientes",
    ingredients: [
      "4 lbs. de carne para chili",
      "1 cebolla grande",
      "2 dientes de ajo",
      "1 cdta. de orégano molido",
      "1 cdta. de comino",
      "6 cdtas. de chile en polvo, más si es necesario",
      "2 latas de tomates Ro-tel",
      "Sal al gusto",
      "2 tazas de agua caliente",
    ],
    stepsLabel: "Pasos",
    steps: [
      "Ponga la carne, las cebollas y el ajo en una olla grande. Sellar hasta que cambie de color.",
      "Añada el orégano, el comino, el chile en polvo, los tomates y el agua caliente.",
      "Llevar a ebullición, bajar el fuego y cocinar a fuego lento durante una hora.",
      "Retirar la grasa que se suelte al cocinar.",
    ],
  },
  {
    code: "fr",
    language: "Français",
    englishName: "French",
    kind: "Soups",
    title: "Chili de Pedernales",
    ingredientsLabel: "Ingrédients",
    ingredients: [
      "4 lbs. de viande à chili",
      "1 gros oignon",
      "2 gousses d'ail",
      "1 c. à café d'origan moulu",
      "1 c. à café de graines de cumin",
      "6 c. à café de poudre de chili, plus si nécessaire",
      "2 boîtes de tomates Ro-tel",
      "Sel au goût",
      "2 tasses d'eau chaude",
    ],
    stepsLabel: "Étapes",
    steps: [
      "Mettre la viande, les oignons et l'ail dans une grande marmite. Saisir jusqu'à ce que la couleur soit claire.",
      "Ajouter l'origan, le cumin, la poudre de chili, les tomates et l'eau chaude.",
      "Porter à ébullition, réduire le feu et laisser mijoter environ une heure.",
      "Écumer la graisse qui s'en dégage.",
    ],
  },
  {
    code: "de",
    language: "Deutsch",
    englishName: "German",
    kind: "Soups",
    title: "Pedernales River Chili",
    ingredientsLabel: "Zutaten",
    ingredients: [
      "4 lbs. Chili-Fleisch",
      "1 große Zwiebel",
      "2 Zehen Knoblauch",
      "1 TL Oregano, gemahlen",
      "1 TL Kreuzkümmel",
      "6 TL Chilipulver, nach Bedarf",
      "2 Dosen Ro-tel Tomaten",
      "Salz nach Geschmack",
      "2 Tassen heißes Wasser",
    ],
    stepsLabel: "Zubereitung",
    steps: [
      "Fleisch, Zwiebeln und Knoblauch in einen großen Topf geben. Anbraten, bis es leicht Farbe annimmt.",
      "Oregano, Kreuzkümmel, Chilipulver, Tomaten und heißes Wasser hinzufügen.",
      "Aufkochen lassen, Hitze reduzieren und etwa eine Stunde köcheln lassen.",
      "Das austretende Fett abschöpfen.",
    ],
  },
];
