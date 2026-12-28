export const servingCounts = [1, 2, 3, 4, 6, 8, 10, 12];

export const servingsLabel = (servings: number) =>
  servings === 1 ? "1 serving" : `${servings} servings`;

//* the next count up or down the list, or undefined past either end
export const stepServings = (
  servings: number,
  by: 1 | -1,
): number | undefined => servingCounts[servingCounts.indexOf(servings) + by];
