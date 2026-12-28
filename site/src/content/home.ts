import { site } from "../data/site";

export const hero = {
  title: "Cook with what you have",
  text: "Pick your ingredients or bring in a recipe you already have. Gemma 4 writes it up on your Mac, and you edit it on the page.",
};

export const dishes = {
  title: "Start with a dish",
  text: "Choose a kind of dish and tick what's in the kitchen.",
};

export const cooking = {
  title: "Change it while you cook",
  timerStep:
    "Cover with foil and bake for 40 minutes until potatoes are tender when pierced with a knife.",
};

export const translate = {
  title: "Cook in your own language",
  text: "Set any of 25 languages in Settings, and Claudia Cooks can translate a whole recipe into it, including one you bring in as a PDF, a Markdown file or a photo.",
  languages: "Your language in Settings",
};

export const ios = {
  title: "Cook from your iPhone",
  text: "Gemma 4 runs on the phone itself, so once it's downloaded, recipes need no internet.",
  screens: {
    new: "The New recipe screen, with six kinds of dish and a button to import a photo or file",
    ingredients:
      "The ingredient picker open over a recipe, with turkey selected",
    recipe:
      "A pasta recipe on the phone, with its ingredients, nutrition and steps",
  },
};

export const keep = {
  title: "Keep every recipe",
  graph: "See which ingredients your recipes share",
  graphAlt:
    "A graph that links chicken, garlic and bell pepper to the ingredients they are cooked with",
  markdown: "Saved as Markdown files",
  diary: "Copy ingredients into MyFitnessPal",
  diaryText:
    "On MyFitnessPal, click Add Recipe Manually, then paste the ingredients.",
  themes: "Six themes, each in light and dark",
};

export const install = {
  title: "Install Claudia Cooks",
  steps: [
    {
      title: "Download the zip",
      text: "Unzip it and move Claudia Cooks to Applications.",
    },
    {
      title: "Open it once",
      text: "macOS stops it, because Apple hasn't notarized the app.",
    },
    {
      title: "Allow it",
      text: "In System Settings, go to Privacy & Security and click Open Anyway.",
    },
    {
      title: "Get Gemma 4 26B",
      text: `It's a ${site.downloadSize} download and needs ${site.freeSpace} free. After that, recipes need no internet.`,
    },
  ],
};
