import { expect, it } from "vitest";
import { nextIndex } from "../src/lib/arrowKeys";
import { translations } from "../src/data/translations";
import { textTokens } from "../src/lib/textTokens";
import { iconSprite } from "../src/lib/iconSprite";

it("wraps around with the arrow keys", () => {
  expect(nextIndex("ArrowRight", 5, 6)).toBe(0);
  expect(nextIndex("ArrowUp", 0, 6)).toBe(5);
  expect(nextIndex("End", 0, 6)).toBe(5);
  expect(nextIndex("Enter", 0, 6)).toBeNull();
});

it("turns svg files into symbols that take the text color", () => {
  const svg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path fill="#000000" d="M0 0"/></svg>';
  expect(iconSprite({ "../icons/food-egg.svg": svg })).toContain(
    '<symbol id="food-egg" viewBox="0 0 24 24"><path fill="currentColor" d="M0 0"/></symbol>',
  );
});

it("splits text into tokens that join back into the same text", () => {
  expect(textTokens("2 dientes de ajo")).toEqual([
    "2",
    " dientes",
    " de",
    " ajo",
  ]);
  translations
    .flatMap(({ ingredients, steps }) => [...ingredients, ...steps])
    .forEach((line) => expect(textTokens(line).join("")).toBe(line));
});
