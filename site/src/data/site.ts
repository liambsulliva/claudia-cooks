const repo = "https://github.com/liambsulliva/claudia-cooks";
//! each release needs a DMG with this name, or the download button stops working
const version = "1.2.0";

export const site = {
  name: "Claudia Cooks",
  description:
    "A Mac app that writes recipes from the ingredients you pick, with Gemma 4 running on your Mac.",
  requirements: "Apple Silicon, macOS 26.4 or later, 8 GB of memory",
  iosRequirements: "iPhone 15 Pro or later, iOS 26 or later",
  downloadSize: "14.6 GB",
  freeSpace: "16 GB",
};

// TODO: set this to the iPhone app's page once it has one
export const iosDownload: string | null = null;

export const links = {
  repo,
  download: `${repo}/releases/download/v${version}/Claudia-Cooks-${version}.dmg`,
  coffee: "https://buymeacoffee.com/liambsulliva",
  gameIcons: "https://game-icons.net",
  ccBy3: "https://creativecommons.org/licenses/by/3.0/",
  ccBy4: "https://creativecommons.org/licenses/by/4.0/",
  solarIcons: "https://github.com/480-Design/Solar-Icon-Set",
};

const unsplash = "https://unsplash.com/photos";

export const photoCredits = [
  { dish: "tacos", name: "Tai's Captures", href: `${unsplash}/JiRSy0GfqPA` },
  { dish: "tofu bowl", name: "Anh Nguyen", href: `${unsplash}/kcA-c3f_3FE` },
  { dish: "soup", name: "Cala", href: `${unsplash}/w6ftFbPCs9I` },
  { dish: "fried rice", name: "Annie Spratt", href: `${unsplash}/oT7_v-I0hHg` },
  {
    dish: "braised beef",
    name: "Zulfahmi Al Ridhawi",
    href: `${unsplash}/E7UyDYG2a_U`,
  },
  { dish: "pies", name: "Brooke Lark", href: `${unsplash}/of0pMsWApZE` },
];
