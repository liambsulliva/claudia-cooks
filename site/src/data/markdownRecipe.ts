interface Command {
  text: string;
  output: string[];
}

export const markdownRecipe = {
  title: "Zesty Shrimp Street Tacos",
  servings: "4",
};

export const terminal: Command[] = [
  {
    text: "ls",
    output: [
      "Cinnamon Lamb Tagine.md",
      "Ginger Soy Tofu Stir-fry.md",
      "Sesame Soy Salmon Bowls.md",
      "Zesty Shrimp Street Tacos.md",
    ],
  },
  {
    text: `grep -m 5 "^- " "${markdownRecipe.title}.md"`,
    output: [
      "- 1 lb shrimp, peeled",
      "- 1 lb cabbage, shredded",
      "- 2 jalapeños, minced",
      "- 1 lime, juiced",
      "- 4 tortillas, flour or corn",
    ],
  },
];
