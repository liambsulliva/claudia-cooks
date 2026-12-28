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

export const bringIn = {
  title: "Bring in a recipe you have",
  text: "Drop in a PDF, a Markdown file or a photo. The original stays beside the recipe, and any line Claudia isn't sure about waits for you to accept it.",
  languages: "Then translate it into any of 25 languages.",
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
