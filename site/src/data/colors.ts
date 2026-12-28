export const foodColors = {
  protein: "#e9a095",
  carbs: "#ecca78",
  produce: "#afc587",
  dairy: "#a9c9d2",
  fats: "#f1b272",
  aromatics: "#c6add6",
  spices: "#d9966f",
  acids: "#ccd766",
  enhancers: "#d99cb3",
  liquids: "#92c5b6",
};

export type FoodGroup = keyof typeof foodColors;
