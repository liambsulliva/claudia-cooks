export type AmountUnit = "lb" | "oz" | "tsp" | "tbsp" | "fl oz" | "cup";
export type UnitSystem = "us" | "metric";

export interface Amount {
  value: number;
  unit: AmountUnit;
}

export interface AmountRow {
  label: string;
  value: string;
}

// grams for weights, milliliters for volumes
const BASE: Record<AmountUnit, number> = {
  lb: 453.592,
  oz: 28.3495,
  tsp: 4.92892,
  tbsp: 14.7868,
  "fl oz": 29.5735,
  cup: 236.588,
};

const FRACTIONS: [number, string][] = [
  [1 / 8, "1/8"],
  [1 / 4, "1/4"],
  [1 / 3, "1/3"],
  [1 / 2, "1/2"],
  [2 / 3, "2/3"],
  [3 / 4, "3/4"],
];
const QUARTERS = [1 / 4, 1 / 2, 3 / 4];
const CUP_PARTS = [1 / 4, 1 / 3, 1 / 2, 2 / 3, 3 / 4];

const isWeight = (unit: AmountUnit) => unit === "lb" || unit === "oz";

const isMultiple = (value: number, step: number) =>
  Math.abs(value / step - Math.round(value / step)) * step < 0.004;

const nearest = (value: number, choices: number[]) =>
  choices.reduce((best, choice) =>
    Math.abs(choice - value) < Math.abs(best - value) ? choice : best,
  );

//* the nearest whole number and fraction, never less than 1/8
export const mixedNumber = (value: number, parts = CUP_PARTS) => {
  const whole = Math.floor(value + 0.0001);
  const choices = [1, 0, ...parts, ...(whole === 0 ? [1 / 8] : [])];
  const part = nearest(value - whole, choices);
  const total = whole + (part === 1 ? 1 : 0);
  const name = FRACTIONS.find(([size]) => size === part)?.[1];
  if (!name) return total === 0 ? "1/8" : String(total);
  return total === 0 ? name : `${total} ${name}`;
};

const usParts = ({ value, unit }: Amount) => {
  if (unit === "tsp") return QUARTERS;
  if (unit === "tbsp" || unit === "fl oz")
    return value < 1 ? QUARTERS : [1 / 2];
  if (unit === "oz") return value < 4 ? QUARTERS : [1 / 2];
  return CUP_PARTS;
};

const usText = (amount: Amount) => {
  const isPlural = amount.unit === "cup" && amount.value > 1.001;
  return `${mixedNumber(amount.value, usParts(amount))} ${amount.unit}${isPlural ? "s" : ""}`;
};

//* the spoon or cup whose printed fractions fit the amount
const fitVolume = (amount: Amount): Amount => {
  const teaspoons = (amount.value * BASE[amount.unit]) / BASE.tsp;
  const cups = teaspoons / 48;
  const fitsCups = isMultiple(cups, 1 / 4) || isMultiple(cups, 1 / 3);
  if (cups > 0.249 && (fitsCups || (cups >= 1 && amount.unit === "cup")))
    return { value: cups, unit: "cup" };
  if (teaspoons > 2.99 && (isMultiple(teaspoons / 3, 1 / 2) || teaspoons > 12))
    return { value: teaspoons / 3, unit: "tbsp" };
  return { value: teaspoons, unit: "tsp" };
};

export const scaleAmount = (amount: Amount, factor: number): Amount => {
  const scaled = { ...amount, value: amount.value * factor };
  if (!isWeight(amount.unit)) return fitVolume(scaled);
  const fitsPounds = CUP_PARTS.some((part) =>
    isMultiple(scaled.value - part, 1),
  );
  return amount.unit === "lb" && scaled.value < 1 && !fitsPounds
    ? { value: scaled.value * 16, unit: "oz" }
    : scaled;
};

const WEIGHT_STEPS = [
  [10, 1],
  [250, 5],
  [1000, 25],
];
const VOLUME_STEPS = [
  [5, 0.25],
  [15, 2.5],
  [100, 5],
  [250, 10],
  [1000, 25],
];

//* rounds to the steps a kitchen scale or a jug shows, as the app does
const metricText = ({ value, unit }: Amount) => {
  const base = value * BASE[unit];
  const steps = isWeight(unit) ? WEIGHT_STEPS : VOLUME_STEPS;
  const step = steps.find(([under]) => base < under)?.[1] ?? 50;
  const rounded = Math.max(Math.round(base / step) * step, step);
  const [small, large] = isWeight(unit) ? ["g", "kg"] : ["ml", "l"];
  return rounded >= 1000 ? `${rounded / 1000} ${large}` : `${rounded} ${small}`;
};

export const formatAmount = (amount: Amount, system: UnitSystem) =>
  system === "metric" ? metricText(amount) : usText(amount);

export const formatCount = (value: number, one: string, many: string) =>
  `${mixedNumber(value)} ${value > 1.001 ? many : one}`;

// the sizes a cook would still use each unit for
const US_RANGES: [AmountUnit, number, number][] = [
  ["oz", 0.25, 64],
  ["lb", 0.25, 100],
  ["tsp", 0.125, 12],
  ["tbsp", 0.5, 16],
  ["fl oz", 0.5, 64],
  ["cup", 0.25, 16],
];

//* the same amount in the other units, leaving out the text already shown
export const amountRows = (amount: Amount, system: UnitSystem): AmountRow[] => {
  const us = US_RANGES.map(([unit, low, high]) => ({
    amount: {
      value: (amount.value * BASE[amount.unit]) / BASE[unit],
      unit,
    },
    low,
    high,
  }))
    .filter(
      ({ amount: other, low, high }) =>
        isWeight(other.unit) === isWeight(amount.unit) &&
        other.value > low - 0.001 &&
        other.value < high + 0.001 &&
        usParts(other)
          .concat(0)
          .some((part) => isMultiple(other.value - part, 1)),
    )
    .map(({ amount: other }) => usText(other));
  const shown = formatAmount(amount, system);
  return [
    { label: "US", value: us.filter((text) => text !== shown).join(", ") },
    {
      label: "Metric",
      value: system === "metric" ? "" : metricText(amount),
    },
  ].filter(({ value }) => value);
};
