const STEPS: Record<string, number> = {
  ArrowRight: 1,
  ArrowDown: 1,
  ArrowLeft: -1,
  ArrowUp: -1,
};

//* the index an arrow, Home or End key moves to, or null for any other key
export const nextIndex = (key: string, index: number, length: number) => {
  if (key === "Home") return 0;
  if (key === "End") return length - 1;
  const step = STEPS[key];
  return step ? (index + step + length) % length : null;
};
