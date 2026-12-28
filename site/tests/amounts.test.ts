import { describe, expect, it } from "vitest";
import {
  amountRows,
  formatAmount,
  formatCount,
  mixedNumber,
  scaleAmount,
  type Amount,
} from "../src/lib/amounts";

const pound: Amount = { value: 1, unit: "lb" };
const spoon: Amount = { value: 1, unit: "tbsp" };
const spoons: Amount = { value: 2, unit: "tbsp" };

const scaled = (amount: Amount, servings: number[], base: number) =>
  servings.map((n) => formatAmount(scaleAmount(amount, n / base), "us"));

describe("scaleAmount", () => {
  it("keeps pounds in fractions a cook can read", () => {
    expect(scaled(pound, [2, 4, 6, 8], 4)).toEqual([
      "1/2 lb",
      "1 lb",
      "1 1/2 lb",
      "2 lb",
    ]);
    expect(scaled({ value: 2, unit: "lb" }, [1, 5, 12], 6)).toEqual([
      "1/3 lb",
      "1 2/3 lb",
      "4 lb",
    ]);
  });

  it("moves to a spoon or cup that fits", () => {
    expect(scaled(spoon, [2, 4, 6, 8], 4)).toEqual([
      "1 1/2 tsp",
      "1 tbsp",
      "1 1/2 tbsp",
      "2 tbsp",
    ]);
    expect(scaled(spoons, [6, 8], 4)).toEqual(["3 tbsp", "1/4 cup"]);
    expect(scaled({ value: 1, unit: "cup" }, [3, 6, 9, 12], 6)).toEqual([
      "1/2 cup",
      "1 cup",
      "1 1/2 cups",
      "2 cups",
    ]);
  });
});

describe("formatAmount", () => {
  it("rounds metric amounts as the app does", () => {
    const metric = (amount: Amount) => formatAmount(amount, "metric");
    expect(metric(pound)).toBe("450 g");
    expect(metric({ value: 1.5, unit: "lb" })).toBe("675 g");
    expect(metric({ value: 2.5, unit: "lb" })).toBe("1.15 kg");
    expect(metric(spoon)).toBe("15 ml");
    expect(metric({ value: 1, unit: "tsp" })).toBe("5 ml");
    expect(metric({ value: 0.5, unit: "tsp" })).toBe("2.5 ml");
  });
});

describe("amountRows", () => {
  it("lists the other units", () => {
    expect(amountRows(pound, "us")).toEqual([
      { label: "US", value: "16 oz" },
      { label: "Metric", value: "450 g" },
    ]);
    expect(amountRows(spoon, "us")[0].value).toBe("3 tsp, 1/2 fl oz");
  });

  it("leaves out rows with nothing to add", () => {
    expect(amountRows({ value: 1, unit: "tsp" }, "us")).toEqual([
      { label: "Metric", value: "5 ml" },
    ]);
    expect(amountRows(pound, "metric")).toEqual([
      { label: "US", value: "16 oz, 1 lb" },
    ]);
  });
});

describe("counts", () => {
  it("fits the noun to the number", () => {
    expect(formatCount(0.5, "clove", "cloves")).toBe("1/2 clove");
    expect(formatCount(1, "clove", "cloves")).toBe("1 clove");
    expect(formatCount(1.5, "clove", "cloves")).toBe("1 1/2 cloves");
  });

  it("never rounds down to nothing", () => {
    expect(mixedNumber(0.01)).toBe("1/8");
  });
});
