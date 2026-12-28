interface Command {
  text: string;
  output: string[];
}

export const markdownRecipe = {
  title: "Lemon Cilantro Shrimp Rice",
  servings: "4",
};

export const terminal: Command[] = [
  {
    text: "ls | tail -4",
    output: [
      "Lemon Cilantro Shrimp Rice.md",
      "Pedernales River Chili.md",
      "Spicy Pumpkin Feta Chowder.md",
      "Zesty Beef Radish Tacos.md",
    ],
  },
  {
    text: `grep -m 5 "^- " "${markdownRecipe.title}.md"`,
    output: [
      "- 1 lb shrimp",
      "- 2 cups cooked rice",
      "- 2 carrots",
      "- 1 lemon",
      "- 2 tbsp cilantro",
    ],
  },
];
