import type { FoodGroup } from "./colors";

interface Ingredient {
  name: string;
  group: FoodGroup;
  icon: string;
}

export interface Dish {
  id: string;
  label: string;
  icon: string;
  color: string;
  hill: string;
  title: string;
  summary: string;
  photoAlt: string;
  ingredients: Ingredient[];
}

const pick = (name: string, group: FoodGroup, icon: string): Ingredient => ({
  name,
  group,
  icon,
});

export const dishList: Dish[] = [
  {
    id: "handhelds",
    label: "Handhelds",
    icon: "food-sliced-bread",
    color: "#ecca78",
    hill: "#e0b658",
    title: "Cilantro Lime Beef Tacos",
    summary:
      "Warm tortillas filled with seared beef, onion and plenty of cilantro.",
    photoAlt:
      "Beef tacos topped with cilantro, with lime and radish slices beside them",
    ingredients: [
      pick("Beef", "protein", "food-steak"),
      pick("Cilantro", "spices", "food-herbs-bundle"),
      pick("Radish", "produce", "food-raddish"),
      pick("Lime", "acids", "food-cut-lemon"),
      pick("Tortilla", "carbs", "food-tacos"),
    ],
  },
  {
    id: "bowls",
    label: "Bowls",
    icon: "food-bowl-of-rice",
    color: "#afc587",
    hill: "#9ab56e",
    title: "Salmon and Edamame Bowls",
    summary:
      "Seared salmon over crisp vegetables, sweet corn and a boiled egg.",
    photoAlt:
      "A bowl of seared salmon, edamame, corn, cucumber, red cabbage, tomatoes and boiled eggs",
    ingredients: [
      pick("Salmon", "protein", "food-salmon"),
      pick("Edamame", "protein", "food-jelly-beans"),
      pick("Cabbage", "produce", "food-cabbage"),
      pick("Corn", "carbs", "food-corn"),
      pick("Eggs", "protein", "food-big-egg"),
    ],
  },
  {
    id: "soups",
    label: "Soups",
    icon: "food-cooking-pot",
    color: "#f1b272",
    hill: "#e59d57",
    title: "Creamy Pumpkin Soup with Feta",
    summary:
      "A smooth pumpkin soup topped with feta, pumpkin seeds and a little heat.",
    photoAlt:
      "A bowl of orange pumpkin soup topped with feta and pumpkin seeds",
    ingredients: [
      pick("Pumpkin", "produce", "food-pumpkin"),
      pick("Feta", "dairy", "food-cheese-wedge"),
      pick("Garlic", "aromatics", "food-garlic"),
      pick("Red Pepper Flakes", "spices", "food-hot-spices"),
      pick("Vegetable Broth", "liquids", "food-cooking-pot"),
    ],
  },
  {
    id: "sautes",
    label: "Sautés",
    icon: "solar-fire",
    color: "#ee9a7b",
    hill: "#e98e6e",
    title: "Lemon Shrimp Fried Rice",
    summary:
      "Shrimp and rice fried in one pan, with carrots, cilantro and lemon.",
    photoAlt:
      "A pan of fried rice with shrimp, carrots, cilantro and lemon wedges",
    ingredients: [
      pick("Shrimp", "protein", "food-shrimp"),
      pick("Rice", "carbs", "food-bowl-of-rice"),
      pick("Carrots", "produce", "food-carrot"),
      pick("Cilantro", "spices", "food-herbs-bundle"),
      pick("Lemon", "acids", "food-lemon"),
    ],
  },
  {
    id: "braises",
    label: "Braises",
    icon: "food-steak",
    color: "#d99cb3",
    hill: "#d391a9",
    title: "Paprika Braised Beef",
    summary: "Beef cooked slowly in tomato and paprika until it's tender.",
    photoAlt: "A clay pot of beef in a red tomato and paprika sauce",
    ingredients: [
      pick("Beef", "protein", "food-steak"),
      pick("Tomatoes", "produce", "food-tomato"),
      pick("Paprika", "spices", "food-powder"),
      pick("Garlic", "aromatics", "food-garlic"),
      pick("Beef Broth", "liquids", "food-cooking-pot"),
    ],
  },
  {
    id: "bakes",
    label: "Bakes",
    icon: "food-croissant",
    color: "#c6add6",
    hill: "#bb9ecd",
    title: "Mixed Berry Lattice Pies",
    summary:
      "Two small pies with blackberries and strawberries under a butter crust.",
    photoAlt: "Two small lattice pies filled with berries, on a white table",
    ingredients: [
      pick("Blackberries", "produce", "food-raspberry"),
      pick("Strawberries", "produce", "food-strawberry"),
      pick("Lemon", "acids", "food-lemon"),
      pick("Flour", "carbs", "food-flour"),
      pick("Butter", "fats", "food-butter"),
    ],
  },
];
