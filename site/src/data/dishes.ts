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
    title: "Zesty Beef Radish Tacos",
    summary:
      "Juicy seared beef meets crunchy radish and bright citrus in soft charred tortillas.",
    photoAlt:
      "Tacos topped with cilantro, with lime and radish slices beside them",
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
    title: "Crunchy Corn and Tofu Bowls",
    summary:
      "A bright, textured bowl featuring crispy tofu and sweet corn over a crunchy cabbage base.",
    photoAlt:
      "A bowl of seared tofu, edamame, corn, cucumber, lettuce, red cabbage, tomatoes and boiled eggs",
    ingredients: [
      pick("Tofu", "protein", "food-cube"),
      pick("Edamame", "protein", "food-jelly-beans"),
      pick("Cabbage", "produce", "food-cabbage"),
      pick("Corn", "carbs", "food-corn"),
    ],
  },
  {
    id: "soups",
    label: "Soups",
    icon: "food-cooking-pot",
    color: "#f1b272",
    hill: "#e59d57",
    title: "Spicy Pumpkin Feta Chowder",
    summary:
      "A creamy, savory pumpkin soup with a spicy kick and salty cheese finish.",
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
    title: "Lemon Cilantro Shrimp Rice",
    summary:
      "A bright, savory shrimp dish served over seasoned rice with fresh herbs.",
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
    title: "Braised Beef with Tomato and Scallion",
    summary: "Tender beef chunks braised in a rich tomato and garlic broth.",
    photoAlt:
      "A brown pot of braised beef topped with tomato slices and scallions",
    ingredients: [
      pick("Beef", "protein", "food-steak"),
      pick("Tomatoes", "produce", "food-tomato"),
      pick("Scallions", "aromatics", "food-leek"),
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
    title: "Berry Butter Tart",
    summary:
      "A crisp, buttery pastry shell filled with fresh berries and baked until golden.",
    photoAlt: "Two small lattice pies filled with berries, on a white table",
    ingredients: [
      pick("Blackberries", "produce", "food-raspberry"),
      pick("Strawberries", "produce", "food-strawberry"),
      pick("Flour", "carbs", "food-flour"),
      pick("Butter", "fats", "food-butter"),
    ],
  },
];
