//* splits text into words, each with the space before it
export const textTokens = (text: string) => text.match(/\s*\S+|\s+$/g) ?? [];
