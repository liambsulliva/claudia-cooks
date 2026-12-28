import { describe, expect, it } from "vitest";
import { formatAmount, formatCount, scaleAmount } from "../src/lib/amounts";
import {
  servingCounts,
  servingsLabel,
  stepServings,
} from "../src/lib/servings";

const walk = (from: number, by: 1 | -1): number[] => {
  const next = stepServings(from, by);
  return next === undefined ? [from] : [from, ...walk(next, by)];
};

describe("stepServings", () => {
  it("moves through the app's serving counts and stops at each end", () => {
    expect(walk(1, 1)).toEqual([1, 2, 3, 4, 6, 8, 10, 12]);
    expect(walk(12, -1)).toEqual([12, 10, 8, 6, 4, 3, 2, 1]);
  });
});

describe("servingsLabel", () => {
  it("names one serving in the singular", () => {
    expect(servingsLabel(1)).toBe("1 serving");
    expect(servingsLabel(2)).toBe("2 servings");
  });
});

describe("the servings card", () => {
  it("shows a readable amount at every count", () => {
    const factors = servingCounts.map((count) => count / 6);
    expect(
      factors.map((factor) =>
        formatAmount(scaleAmount({ value: 2, unit: "lb" }, factor), "us"),
      ),
    ).toMatchInlineSnapshot(`
      [
        "1/3 lb",
        "2/3 lb",
        "1 lb",
        "1 1/3 lb",
        "2 lb",
        "2 2/3 lb",
        "3 1/3 lb",
        "4 lb",
      ]
    `);
    expect(
      factors.map((factor) =>
        formatAmount(scaleAmount({ value: 1, unit: "cup" }, factor), "us"),
      ),
    ).toMatchInlineSnapshot(`
      [
        "8 tsp",
        "1/3 cup",
        "1/2 cup",
        "2/3 cup",
        "1 cup",
        "1 1/3 cups",
        "1 2/3 cups",
        "2 cups",
      ]
    `);
    expect(factors.map((factor) => formatCount(3 * factor, "clove", "cloves")))
      .toMatchInlineSnapshot(`
      [
        "1/2 clove",
        "1 clove",
        "1 1/2 cloves",
        "2 cloves",
        "3 cloves",
        "4 cloves",
        "5 cloves",
        "6 cloves",
      ]
    `);
  });
});
