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
    title: "Zesty Shrimp Street Tacos",
    summary:
      "Warm, charred tortillas hold spicy seared shrimp and a crunchy, bright cabbage slaw.",
    ingredients: [
      pick("Shrimp", "protein", "food-shrimp"),
      pick("Cabbage", "produce", "food-cabbage"),
      pick("Jalapeño", "aromatics", "food-chili-pepper"),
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
    title: "Sesame Soy Salmon Bowls",
    summary:
      "A fresh salmon bowl with crisp vegetables and seasoned white rice.",
    ingredients: [
      pick("Salmon", "protein", "food-salmon"),
      pick("Rice", "carbs", "food-bowl-of-rice"),
      pick("Radish", "produce", "food-raddish"),
      pick("Sesame Oil", "fats", "food-sesame"),
      pick("Soy Sauce", "enhancers", "food-square-bottle"),
    ],
  },
  {
    id: "soups",
    label: "Soups",
    icon: "food-cooking-pot",
    color: "#f1b272",
    hill: "#e59d57",
    title: "Golden Chicken and Egg Noodle Soup",
    summary:
      "A comforting, clear-broth soup with tender chicken and bright aromatics.",
    ingredients: [
      pick("Chicken", "protein", "food-chicken-leg"),
      pick("Noodles", "carbs", "food-noodles"),
      pick("Carrots", "produce", "food-carrot"),
      pick("Garlic", "aromatics", "food-garlic"),
      pick("Thyme", "spices", "food-herbs-bundle"),
    ],
  },
  {
    id: "sautes",
    label: "Sautés",
    icon: "solar-fire",
    color: "#ee9a7b",
    hill: "#e98e6e",
    title: "Ginger Soy Tofu Stir-fry",
    summary:
      "A vibrant vegetable and tofu stir-fry with a savory soy-ginger glaze.",
    ingredients: [
      pick("Tofu", "protein", "food-cube"),
      pick("Bell Pepper", "produce", "food-bell-pepper"),
      pick("Broccoli", "produce", "food-broccoli"),
      pick("Ginger", "aromatics", "food-ginger"),
      pick("Soy Sauce", "enhancers", "food-square-bottle"),
    ],
  },
  {
    id: "braises",
    label: "Braises",
    icon: "food-steak",
    color: "#d99cb3",
    hill: "#d391a9",
    title: "Cinnamon Lamb Tagine",
    summary: "Tender lamb shoulder braised with warm spices and savory broth.",
    ingredients: [
      pick("Lamb", "protein", "food-sheep"),
      pick("Cinnamon", "spices", "food-hot-spices"),
      pick("Coriander", "spices", "food-herbs-bundle"),
      pick("Olive Oil", "fats", "food-olive"),
      pick("Beef Broth", "liquids", "food-jug"),
    ],
  },
  {
    id: "bakes",
    label: "Bakes",
    icon: "food-croissant",
    color: "#c6add6",
    hill: "#bb9ecd",
    title: "Garlic Nutmeg Potato Gratin",
    summary:
      "A rich, creamy potato bake with a hint of spice and melted cheese.",
    ingredients: [
      pick("Potatoes", "carbs", "food-potato"),
      pick("Garlic", "aromatics", "food-garlic"),
      pick("Nutmeg", "spices", "food-hot-spices"),
      pick("Parmesan", "dairy", "food-cheese-wedge"),
      pick("Olive Oil", "fats", "food-olive"),
    ],
  },
];
