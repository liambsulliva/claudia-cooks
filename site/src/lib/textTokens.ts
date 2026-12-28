//* splits text into word-sized pieces, or pairs of characters where a script has no spaces
export const textTokens = (text: string) =>
  text.match(
    /\s*[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー]{1,2}|\s*[^\s\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー]+|\s+$/gu,
  ) ?? [];
