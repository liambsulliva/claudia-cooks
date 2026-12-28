import { expect, it } from "vitest";
import { formatAmount, scaleAmount, type Amount } from "../src/lib/amounts";
import { servingCounts } from "../src/lib/servings";

const amounts: Amount[] = [
  { value: 1, unit: "lb" },
  { value: 1, unit: "tbsp" },
  { value: 1, unit: "tsp" },
  { value: 2, unit: "tbsp" },
];

// what RecipeServingsScaler and RecipeUnitConverter print in the 1.1.0 app, from 4 servings
const appAmounts: [number, string[], string[]][] = [
  [
    1,
    ["1/4 lb", "3/4 tsp", "1/4 tsp", "1 1/2 tsp"],
    ["115 g", "3.75 ml", "1.25 ml", "7.5 ml"],
  ],
  [
    2,
    ["1/2 lb", "1 1/2 tsp", "1/2 tsp", "1 tbsp"],
    ["225 g", "7.5 ml", "2.5 ml", "15 ml"],
  ],
  [
    3,
    ["3/4 lb", "2 1/4 tsp", "3/4 tsp", "1 1/2 tbsp"],
    ["350 g", "10 ml", "3.75 ml", "20 ml"],
  ],
  [
    4,
    ["1 lb", "1 tbsp", "1 tsp", "2 tbsp"],
    ["450 g", "15 ml", "5 ml", "30 ml"],
  ],
  [
    6,
    ["1 1/2 lb", "1 1/2 tbsp", "1 1/2 tsp", "3 tbsp"],
    ["675 g", "20 ml", "7.5 ml", "45 ml"],
  ],
  [
    8,
    ["2 lb", "2 tbsp", "2 tsp", "1/4 cup"],
    ["900 g", "30 ml", "10 ml", "60 ml"],
  ],
  [
    10,
    ["2 1/2 lb", "2 1/2 tbsp", "2 1/2 tsp", "5 tbsp"],
    ["1.15 kg", "35 ml", "12.5 ml", "75 ml"],
  ],
  [
    12,
    ["3 lb", "3 tbsp", "1 tbsp", "6 tbsp"],
    ["1.35 kg", "45 ml", "15 ml", "90 ml"],
  ],
];

it("covers every size in the servings menu", () => {
  expect(appAmounts.map(([servings]) => servings)).toEqual(servingCounts);
});

it.each(appAmounts)("matches the app at %i", (servings, us, metric) => {
  const scaled = amounts.map((amount) => scaleAmount(amount, servings / 4));
  expect(scaled.map((amount) => formatAmount(amount, "us"))).toEqual(us);
  expect(scaled.map((amount) => formatAmount(amount, "metric"))).toEqual(
    metric,
  );
});
