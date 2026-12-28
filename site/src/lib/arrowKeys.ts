const STEPS: Record<string, number> = {
  ArrowRight: 1,
  ArrowDown: 1,
  ArrowLeft: -1,
  ArrowUp: -1,
};

type KeyPress = Pick<KeyboardEvent, "key"> &
  Partial<Pick<KeyboardEvent, "altKey" | "ctrlKey" | "metaKey">>;

//* the index an arrow, Home or End key moves to, or null for any other key or a browser shortcut
export const nextIndex = (
  { key, altKey, ctrlKey, metaKey }: KeyPress,
  index: number,
  length: number,
) => {
  if (altKey || ctrlKey || metaKey) return null;
  if (key === "Home") return 0;
  if (key === "End") return length - 1;
  const step = STEPS[key];
  return step ? (index + step + length) % length : null;
};
