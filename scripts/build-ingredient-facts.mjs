#!/usr/bin/env node
//* builds claudia-cooks/Resources/IngredientFacts.json from local USDA bulk files

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const CATALOG_PATH = path.join(REPO_ROOT, "claudia-cooks/Models/IngredientCatalog.swift");
const OUTPUT_PATH = path.join(REPO_ROOT, "claudia-cooks/Resources/IngredientFacts.json");

const singular = (word) => {
  if (word === "leaves") return "leaf";
  if (word.endsWith("ies") && word.length > 4) return `${word.slice(0, -3)}y`;
  if (["oes", "ches", "shes", "sses", "xes"].some((suffix) => word.endsWith(suffix))) {
    return word.slice(0, -2);
  }
  if (word.endsWith("s") && !word.endsWith("ss") && !word.endsWith("us") && word.length > 3) {
    return word.slice(0, -1);
  }
  return word;
};

//* mirrors IngredientNameKey.key(_:) in claudia-cooks/Models/IngredientNameKey.swift
const ingredientKey = (name) =>
  name
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .split(/[^a-z0-9]+/)
    .filter(Boolean)
    .map(singular)
    .join(" ");

const parseCatalogNames = () => {
  const swift = fs.readFileSync(CATALOG_PATH, "utf8");
  const names = [];
  for (const match of swift.matchAll(/options:\s*\[([^\]]+)\]/g)) {
    for (const item of match[1].matchAll(/"([^"]+)"/g)) {
      names.push(item[1]);
    }
  }
  return names;
};

const parseCSV = (text) => {
  const rows = [];
  let row = [];
  let cell = "";
  let inQuotes = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (inQuotes) {
      if (ch === '"' && text[i + 1] === '"') {
        cell += '"';
        i++;
      } else if (ch === '"') {
        inQuotes = false;
      } else {
        cell += ch;
      }
    } else if (ch === '"') {
      inQuotes = true;
    } else if (ch === ",") {
      row.push(cell);
      cell = "";
    } else if (ch === "\n" || ch === "\r") {
      if (ch === "\r" && text[i + 1] === "\n") i++;
      row.push(cell);
      cell = "";
      if (row.some((value) => value !== "")) rows.push(row);
      row = [];
    } else {
      cell += ch;
    }
  }
  if (cell !== "" || row.length) {
    row.push(cell);
    rows.push(row);
  }
  const headers = rows[0];
  return rows.slice(1).map((cells) => {
    const record = {};
    headers.forEach((header, idx) => {
      record[header] = (cells[idx] ?? "").trim();
    });
    return record;
  });
};

const toDays = (maxVal, metric) => {
  const num = Number(maxVal);
  if (!Number.isFinite(num) || num <= 0) return null;
  const unit = (metric || "").toLowerCase();
  if (unit.startsWith("day")) return Math.round(num);
  if (unit.startsWith("week")) return Math.round(num * 7);
  if (unit.startsWith("month")) return Math.round(num * 30);
  if (unit.startsWith("year")) return Math.round(num * 365);
  return null;
};

const extractFoodKeeperDays = (row, preferOpened = true) => {
  if (!row) return null;
  const order = preferOpened
    ? [
        [row.Refrigerate_After_Opening_Max, row.Refrigerate_After_Opening_Metric],
        [row.DOP_Refrigerate_Max, row.DOP_Refrigerate_Metric],
        [row.Refrigerate_Max, row.Refrigerate_Metric],
      ]
    : [
        [row.DOP_Refrigerate_Max, row.DOP_Refrigerate_Metric],
        [row.Refrigerate_Max, row.Refrigerate_Metric],
        [row.Refrigerate_After_Opening_Max, row.Refrigerate_After_Opening_Metric],
      ];
  for (const [maxVal, metric] of order) {
    const days = toDays(maxVal, metric);
    if (days !== null) return days;
  }
  return null;
};

const round1 = (value) => Math.round(value * 10) / 10;

const extractFdcNutrition = (food) => {
  const byNumber = new Map();
  for (const item of food.foodNutrients || []) {
    const num = item.nutrient?.number;
    const unit = item.nutrient?.unitName;
    if (num && item.amount != null) {
      if (!byNumber.has(num) || (num === "208" && unit === "kcal")) {
        byNumber.set(num, item.amount);
      }
    }
  }
  const kcal = byNumber.get("208") ?? byNumber.get("957") ?? byNumber.get("958") ?? null;
  const protein = byNumber.get("203") ?? null;
  const carbs = byNumber.get("205") ?? null;
  const fat = byNumber.get("204") ?? null;
  if (kcal === null || protein === null || carbs === null || fat === null) {
    throw new Error(`Incomplete macros on FDC ID ${food.fdcId}: ${food.description}`);
  }
  return {
    kcal: Math.round(kcal),
    protein: round1(Math.max(0, protein)),
    carbs: round1(Math.max(0, carbs)),
    fat: round1(Math.max(0, fat)),
  };
};

const extractGramsPerCup = (food, cupMod) => {
  if (cupMod === null) return null;
  const portions = food.foodPortions || [];
  const matches = portions.filter((p) => {
    if (cupMod) {
      const label = `${p.modifier || ""} ${p.portionDescription || ""}`.toLowerCase();
      return label.includes(cupMod.toLowerCase());
    }
    const unit = (p.measureUnit?.name || "").toLowerCase();
    const mod = (p.modifier || "").toLowerCase();
    return unit === "cup" || /\bcup\b/.test(mod);
  });
  const portion = matches.find((p) => p.amount === 1) ?? matches[0] ?? null;
  if (!portion || !portion.gramWeight || !portion.amount) {
    throw new Error(`Cup portion "${cupMod || "cup"}" not found on FDC ID ${food.fdcId}`);
  }
  return round1(portion.gramWeight / portion.amount);
};

//* curated mappings from USDA FDC SR Legacy / Foundation Foods and USDA FoodKeeper
const CURATED = {
  // Protein - Meat
  Chicken: {
    fdcId: 171077,
    cupMod: null,
    fk: { name: "Chicken", subtitle: "whole" },
    unsure: "generic meat category mapped to boneless skinless raw chicken breast",
    flavour: "Mild, clean poultry flavour that absorbs marinades, spices, and pan sauces.",
    storage: "Keep cold on the bottom shelf in its wrapper and use within two days.",
    prep: "Pat dry with paper towels, trim loose fat, and salt just before cooking.",
  },
  Salmon: {
    fdcId: 175167,
    cupMod: null,
    fk: { name: "Fatty fish", subtitle: "bluefish, catfish, mackerel, mullet, salmon, tuna, etc." },
    unsure: "mapped to raw farmed Atlantic salmon; wild salmon is leaner",
    flavour: "Rich, buttery fish with sweet flesh that pairs well with citrus and herbs.",
    storage: "Keep in the coldest part of the fridge and cook within two days.",
    prep: "Check for pin bones, blot the skin dry, and season right before searing.",
  },
  Shrimp: {
    fdcId: 175179,
    cupMod: null,
    fk: { name: "Shrimp, crayfish", subtitle: "" },
    flavour: "Sweet, briny shellfish with a firm snap when cooked just until opaque.",
    storage: "Refrigerate over a bowl of ice or on the coldest shelf for up to three days.",
    prep: "Peel, devein along the back, rinse briefly, and pat thoroughly dry.",
  },
  Beef: {
    fdcId: 171206,
    cupMod: null,
    fk: { name: "Beef", subtitle: "round or rump roast" },
    unsure: "generic meat category mapped to raw beef chuck for stew; ground beef and steaks differ in fat",
    flavour: "Deep, savoury red meat that develops browned crust flavour under high heat.",
    storage: "Store wrapped on the bottom fridge shelf and cook steaks or roasts within five days.",
    prep: "Blot the surface dry, season generously with salt, and slice across the grain after resting.",
  },
  Pork: {
    fdcId: 167818,
    cupMod: null,
    fk: { name: "Pork", subtitle: "loin roast, boneless" },
    unsure: "generic meat category mapped to raw pork loin; pork shoulder is fattier",
    flavour: "Mild, slightly sweet meat that takes well to smoke, acid, and warm spices.",
    storage: "Keep cold on a rimmed plate on the lowest fridge shelf for up to five days.",
    prep: "Pat dry, trim thick silverskin, and rest briefly after cooking so juices stay in.",
  },
  Turkey: {
    fdcId: 171480,
    cupMod: null,
    fk: { name: "Turkey", subtitle: "whole" },
    unsure: "generic meat category mapped to raw whole turkey meat only",
    flavour: "Lean, lightly savoury poultry with a slightly earthier taste than chicken.",
    storage: "Refrigerate on the lowest shelf and cook fresh cuts within two days.",
    prep: "Dry the surface well and avoid overcooking lean breast meat past 165°F.",
  },
  Lamb: {
    fdcId: 174370,
    cupMod: null,
    fk: { name: "Lamb", subtitle: "leg; boneless, rolled" },
    unsure: "generic meat category mapped to raw ground lamb; lean leg cuts are lower in fat",
    flavour: "Rich, grassy red meat that pairs cleanly with garlic, rosemary, cumin, and lemon.",
    storage: "Keep tightly wrapped on the bottom fridge shelf and cook within five days.",
    prep: "Trim excess waxy fat, pat dry, and salt ahead of browning.",
  },
  Duck: {
    fdcId: 172408,
    cupMod: null,
    fk: { name: "Duckling", subtitle: "domestic or wild, whole" },
    unsure: "mapped to raw domesticated duck with skin; skinless breast is much leaner",
    flavour: "Rich, dark poultry with deep flavour and crisp rendered fat beneath the skin.",
    storage: "Store chilled on the lowest shelf and cook within two days of purchase.",
    prep: "Score the skin in a crosshatch without cutting the meat and start in a cold pan.",
  },
  "White Fish": {
    fdcId: 171955,
    cupMod: null,
    fk: { name: "Lean fish", subtitle: "cod, flounder, haddock, halibut, sole, etc." },
    unsure: "generic category mapped to raw Atlantic cod; tilapia and halibut differ slightly",
    flavour: "Mild, clean fish that flakes easily and takes on butter, citrus, and herbs.",
    storage: "Keep in the coldest part of the fridge and cook within two days.",
    prep: "Pat very dry, season just before cooking, and stop when the flesh turns opaque and flakes.",
  },
  Eggs: {
    fdcId: 171287,
    cupMod: "cup",
    fk: { name: "Eggs", subtitle: "in shell" },
    flavour: "Mild, rich protein with creamy yolks that bind batters and thicken sauces.",
    storage: "Keep in their original carton on an interior fridge shelf for up to five weeks.",
    prep: "Crack into a separate bowl first and whisk only as much as the dish requires.",
  },

  // Protein - Vegan
  Tofu: {
    fdcId: 172475,
    cupMod: "cup",
    fk: { name: "Tofu", subtitle: "" },
    unsure: "mapped to raw firm tofu prepared with calcium sulfate",
    flavour: "Neutral, slightly nutty soy curd that picks up sauces and crisp pan crusts.",
    storage: "Keep sealed in the fridge until opened, then submerge in fresh cold water changed daily.",
    prep: "Drain and press firm tofu under a weight for 15 minutes before cubing or searing.",
  },
  Tempeh: {
    fdcId: 174272,
    cupMod: "cup",
    fk: { name: "Tempeh", subtitle: "" },
    flavour: "Firm, nutty fermented soybeans with a mild earthy bite.",
    storage: "Refrigerate in its sealed package and use within four days once opened.",
    prep: "Steam for 10 minutes to soften bitterness before slicing, marinating, and browning.",
  },
  Beans: {
    fdcId: 173734,
    cupMod: "cup",
    fk: null,
    unsure: "generic legume category mapped to raw dry black beans; FoodKeeper lists dry beans as pantry-stored",
    flavour: "Earthy, creamy legumes that add body to soups, stews, and grain bowls.",
    storage: "Keep dried beans in an airtight jar in a cool dark cupboard for up to a year.",
    prep: "Sort and rinse dried beans, soak overnight, and boil 10 minutes before simmering tender.",
  },
  Lentils: {
    fdcId: 172420,
    cupMod: "cup",
    fk: null,
    flavour: "Mild, earthy pulses that cook fast without soaking and thicken soups naturally.",
    storage: "Store dry lentils in a sealed container in a cool, dry pantry.",
    prep: "Pick through for stray stones, rinse under cold water, and simmer gently until tender.",
  },
  Chickpeas: {
    fdcId: 173756,
    cupMod: "cup",
    fk: null,
    flavour: "Nutty, firm legumes with a smooth interior that holds shape in braises and roasts.",
    storage: "Store dry chickpeas in a sealed pantry jar and refrigerate cooked ones for up to four days.",
    prep: "Soak dried chickpeas overnight or rinse and dry canned chickpeas before roasting.",
  },
  Seitan: {
    fdcId: null,
    cupMod: null,
    fk: null,
    unsure: "no prepared seitan entry in USDA SR Legacy or Foundation Foods, only dry vital wheat gluten",
    flavour: "Chewy, savoury wheat protein that browns well and absorbs bold glazes.",
    storage: "Keep refrigerated in its broth or airtight container and use within a week.",
    prep: "Blot dry before searing or slice thin so sauces cling to the edges.",
  },
  Nuts: {
    fdcId: 170585,
    cupMod: "cup",
    fk: { name: "Roasted nuts (peanuts, cashews, almonds)", subtitle: "" },
    unsure: "generic category mapped to unsalted dry-roasted mixed nuts with peanuts",
    flavour: "Rich, toasty crunch that adds body to salads, sauces, and grain bowls.",
    storage: "Keep sealed away from heat and light, and chill or freeze them so the oils stay fresh.",
    prep: "Toast in a dry pan over medium heat until fragrant, then chop once cool.",
  },

  // Carbs - Grains
  Rice: {
    fdcId: 169756,
    cupMod: "cup",
    fk: null,
    unsure: "generic grain category mapped to raw unenriched long-grain white rice",
    flavour: "Clean, lightly sweet grain that anchors bowls, curries, and stir-fries.",
    storage: "Keep dry white rice sealed in a dry cupboard away from moisture and heat.",
    prep: "Rinse in cold water until mostly clear, simmer covered, and rest 10 minutes before fluffing.",
  },
  Noodles: {
    fdcId: 169731,
    cupMod: "cup",
    fk: null,
    unsure: "generic category mapped to dry enriched egg noodles; rice and wheat noodles differ",
    flavour: "Neutral, tender strands that carry broths, peanut sauces, and sesame dressings.",
    storage: "Keep dry noodles sealed in the pantry and fresh noodles chilled until ready to boil.",
    prep: "Boil in plenty of water until just chewy, then rinse cold noodles to stop sticking.",
  },
  Pasta: {
    fdcId: 169736,
    cupMod: "cup penne",
    fk: null,
    unsure: "cup weight uses USDA dry penne portion; shapes vary from 64 g to 122 g per cup",
    flavour: "Mild, nutty wheat base that grips emulsified sauces and melted cheese.",
    storage: "Store dry pasta airtight in a cool cupboard away from steam.",
    prep: "Boil in well-salted water until al dente and save a cup of pasta water for the sauce.",
  },
  Bread: {
    fdcId: 174924,
    cupMod: null,
    fk: { name: "Commercial bread products", subtitle: "including pan breads, flat breads, rolls, and buns" },
    unsure: "generic category mapped to commercially prepared white bread; USDA cup weights are crumbs or cubes only",
    flavour: "Toasty, lightly sweet wheat crumb with crisp golden crust when griddled.",
    storage: "Keep wrapped at room temperature for a few days or freeze extra slices.",
    prep: "Slice evenly and toast cut side down in butter or oil so fillings do not soak through.",
  },
  Quinoa: {
    fdcId: 168874,
    cupMod: "cup",
    fk: null,
    flavour: "Light, nutty seeds with a gentle pop that works warm or chilled.",
    storage: "Store dry quinoa in a sealed container in a cool, dark pantry.",
    prep: "Rinse thoroughly in a fine sieve to remove bitter saponins before simmering.",
  },
  Farro: {
    fdcId: 2710828,
    cupMod: null,
    fk: null,
    flavour: "Nutty, chewy ancient wheat berry that keeps its bite in salads and soups.",
    storage: "Keep dry farro sealed in a cool pantry away from light.",
    prep: "Rinse well and simmer in salted water like pasta, then drain when tender with slight chew.",
  },
  Couscous: {
    fdcId: 169699,
    cupMod: "cup",
    fk: null,
    flavour: "Delicate, mild semolina granules that soak up broth, olive oil, and citrus.",
    storage: "Store dry couscous in an airtight jar in a cool cupboard.",
    prep: "Pour hot salted water or broth over dry couscous, cover 5 minutes, and fluff with a fork.",
  },
  Polenta: {
    fdcId: 168867,
    cupMod: "cup",
    fk: { name: "Polenta", subtitle: "shelf-stable" },
    unsure: "mapped to degermed enriched yellow cornmeal; FoodKeeper fridge days apply to opened shelf-stable polenta",
    flavour: "Sweet, earthy ground corn that cooks soft and creamy or slices firm when chilled.",
    storage: "Store dry cornmeal sealed in a cool cupboard or the fridge to keep oils fresh.",
    prep: "Whisk slowly into simmering salted liquid and stir often until smooth and thick.",
  },
  Tortilla: {
    fdcId: 167535,
    cupMod: null,
    fk: { name: "Tortillas", subtitle: "flour" },
    unsure: "mapped to shelf-stable flour tortillas; corn tortillas are lower in calories and fat",
    flavour: "Soft, lightly toasty flatbread that wraps fillings or crisps into quesadillas.",
    storage: "Keep sealed tightly in the bag after opening so edges do not dry out.",
    prep: "Warm briefly in a dry skillet or over a low flame until pliable before filling.",
  },

  // Carbs - Roots
  Potatoes: {
    fdcId: 170026,
    cupMod: "cup, diced",
    fk: { name: "Potatoes", subtitle: "" },
    flavour: "Earthy, mild starch that roasts crisp outside and turns fluffy or creamy inside.",
    storage: "Store whole potatoes in a cool, dark, ventilated spot rather than next to onions.",
    prep: "Scrub skins clean, cut into even pieces, and start in cold salted water when boiling.",
  },
  "Sweet Potato": {
    fdcId: 168482,
    cupMod: "cup, cubes",
    fk: null,
    flavour: "Sweet, earthy tuber that caramelizes quickly in high oven heat.",
    storage: "Keep whole sweet potatoes in a cool, dark pantry rather than the fridge.",
    prep: "Scrub or peel, cut into uniform chunks, and toss with oil before roasting uncrowded.",
  },
  Plantain: {
    fdcId: 169130,
    cupMod: "cup, sliced",
    fk: { name: "Plantains", subtitle: "" },
    unsure: "mapped to raw yellow ripe plantains; green plantains are starchier and less sweet",
    flavour: "Starchy and savoury when green, turning sweet and caramel-like as the peel blackens.",
    storage: "Ripen at room temperature on the counter, then refrigerate ripe fruit up to five days.",
    prep: "Trim both ends, slit the thick skin lengthwise, peel off in strips, and slice diagonally.",
  },
  Parsnips: {
    fdcId: 170417,
    cupMod: "cup slices",
    fk: { name: "Carrots, parsnips", subtitle: "" },
    flavour: "Sweet, earthy root with a gentle spiced warmth that deepens when roasted.",
    storage: "Keep loose in a perforated bag in the crisper drawer for two to three weeks.",
    prep: "Peel thinly, trim both ends, and cut out the woody center core on very large roots.",
  },

  // Produce - Leafy
  Spinach: {
    fdcId: 168462,
    cupMod: "cup",
    fk: { name: "Lettuce", subtitle: "leaf, spinach" },
    flavour: "Mild, slightly sweet green leaf that wilts down fast into soups and pastas.",
    storage: "Store dry in a container lined with a paper towel in the crisper drawer.",
    prep: "Swish thoroughly in cold water to drop grit, spin dry, and strip tough stems.",
  },
  Kale: {
    fdcId: 168421,
    cupMod: "cup",
    fk: { name: "Kale", subtitle: "" },
    flavour: "Hearty, earthy cabbage-family green that softens when braised or massaged.",
    storage: "Wrap unwashed leaves loosely in a damp towel inside a bag in the crisper.",
    prep: "Strip leaves off the thick center ribs, chop evenly, and massage raw kale with salt and oil.",
  },
  Arugula: {
    fdcId: 169387,
    cupMod: "cup",
    fk: { name: "Arugula", subtitle: "" },
    flavour: "Peppery, bright salad green that cuts through rich cheese and roasted meats.",
    storage: "Keep dry in a breathable container lined with a paper towel in the fridge.",
    prep: "Rinse gently, spin completely dry, and dress right before serving so it stays crisp.",
  },
  Cabbage: {
    fdcId: 169975,
    cupMod: "cup, chopped",
    fk: { name: "Cabbage", subtitle: "" },
    flavour: "Crisp, lightly peppery leaves raw that turn sweet and tender when sautéed or braised.",
    storage: "Keep whole heads unwrapped or loosely bagged in the crisper for up to two weeks.",
    prep: "Discard bruised outer leaves, quarter through the root, slice out the core, and shred thin.",
  },
  Lettuce: {
    fdcId: 169247,
    cupMod: "cup shredded",
    fk: { name: "Lettuce", subtitle: "iceberg, romaine" },
    unsure: "generic category mapped to raw romaine lettuce; leaf lettuces keep shorter than romaine",
    flavour: "Crisp, watery, mildly sweet leaves that bring fresh crunch to sandwiches and salads.",
    storage: "Store washed and spun dry in a paper-towel-lined bag in the crisper drawer.",
    prep: "Trim the stem end, rinse leaves in cold water, and dry completely so dressing clings.",
  },
  Chard: {
    fdcId: 169991,
    cupMod: "cup",
    fk: { name: "Swiss chard", subtitle: "" },
    flavour: "Tender, mildly earthy greens paired with crisp, slightly sweet stalks.",
    storage: "Store unwashed in a loose bag in the crisper drawer for up to two weeks.",
    prep: "Separate stems from leaves, chop stems to cook first, and add chopped leaves at the end.",
  },

  // Produce - Fruiting
  Broccoli: {
    fdcId: 170379,
    cupMod: "cup chopped",
    fk: { name: "Broccoli and broccoli raab (rapini)", subtitle: "" },
    flavour: "Fresh, green cruciferous vegetable that turns nutty and sweet when charred.",
    storage: "Keep unwashed in a loose perforated bag in the crisper for up to five days.",
    prep: "Cut into even florets and peel the tough outer layer of the stalk so it cooks evenly too.",
  },
  "Bell Pepper": {
    fdcId: 170108,
    cupMod: "cup, chopped",
    fk: { name: "Peppers", subtitle: "" },
    unsure: "mapped to raw red sweet bell pepper; green bell peppers have slightly fewer calories and carbs",
    flavour: "Crisp, sweet, juicy flesh that softens and chars well in high heat.",
    storage: "Store whole and dry in the crisper drawer for up to two weeks.",
    prep: "Slice around the stem, discard seeds and pale ribs, and cut into even strips or dice.",
  },
  Tomatoes: {
    fdcId: 170457,
    cupMod: "cup, chopped or sliced",
    fk: null,
    flavour: "Juicy, sweet-tart fruit packed with savoury glutamates that concentrate when cooked.",
    storage: "Keep ripe whole tomatoes stem-side down at room temperature, and chill only after cutting.",
    prep: "Core out the stem scar and salt sliced raw tomatoes briefly to draw out excess water.",
  },
  Zucchini: {
    fdcId: 169291,
    cupMod: "cup, chopped",
    fk: { name: "Squash", subtitle: "summer and zucchini" },
    flavour: "Mild, delicate summer squash that browns cleanly when cut thick and kept dry.",
    storage: "Store unwashed and dry in a paper or perforated bag in the crisper.",
    prep: "Trim both ends, slice thick, and wait to salt until browned so the pan does not steam.",
  },
  Eggplant: {
    fdcId: 169228,
    cupMod: "cup",
    fk: { name: "Eggplant", subtitle: "" },
    flavour: "Mild, slightly bitter sponge that turns silky and rich when roasted or braised.",
    storage: "Keep in the crisper drawer and cook within four to seven days before seeds darken.",
    prep: "Trim the cap, cut evenly, and salt slices briefly before blotting dry to limit oil uptake.",
  },
  Mushrooms: {
    fdcId: 169251,
    cupMod: "cup, pieces or slices",
    fk: { name: "Mushrooms", subtitle: "" },
    unsure: "generic category mapped to raw white button mushrooms",
    flavour: "Earthy, deeply savoury fungi that brown intensely once their moisture cooks off.",
    storage: "Keep in a paper bag in the fridge so condensation does not make them slimy.",
    prep: "Brush off dirt or rinse quickly and dry, then sear in an uncrowded pan before salting.",
  },
  Cucumber: {
    fdcId: 168409,
    cupMod: "cup slices",
    fk: { name: "Cucumbers", subtitle: "" },
    flavour: "Cool, crisp, watery crunch with a clean melon-like finish.",
    storage: "Store dry in the crisper drawer and use within four to six days.",
    prep: "Wash, peel waxed skins if thick, scoop watery seeds for salads, and slice thin.",
  },
  Celery: {
    fdcId: 169988,
    cupMod: "cup chopped",
    fk: { name: "Celery", subtitle: "" },
    flavour: "Crisp, watery stalks with a clean, savoury, lightly salty taste.",
    storage: "Wrap in foil or a damp towel in the crisper for up to two weeks.",
    prep: "Trim the base, rinse grit from between the stalks, and slice across the strings.",
  },
  Corn: {
    fdcId: 169998,
    cupMod: "cup",
    fk: { name: "Corn on the cob", subtitle: "" },
    unsure: "FoodKeeper fridge days apply to fresh corn on the cob",
    flavour: "Sweet, juicy kernels that turn nutty and smoky when charred.",
    storage: "Keep ears chilled in their husks and cook within two days, or use frozen kernels.",
    prep: "Shuck, stand the ear in a wide bowl, and slice the kernels off downwards.",
  },
  Peas: {
    fdcId: 170419,
    cupMod: "cup",
    fk: { name: "Beans and peas", subtitle: "green, fava, lima, soybean, wax, snow, sugar snap" },
    flavour: "Sweet, tender, and grassy, with a gentle pop that brightens rich dishes.",
    storage: "Chill fresh peas in their pods for up to five days, or keep frozen peas sealed.",
    prep: "Shell fresh peas and add them for the last few minutes so they stay bright.",
  },
  Avocado: {
    fdcId: 171705,
    cupMod: "cup, cubes",
    fk: { name: "Avocados", subtitle: "" },
    flavour: "Buttery, mild, faintly nutty flesh that cools spicy food.",
    storage: "Ripen on the counter, then refrigerate ripe fruit for up to four days.",
    prep: "Halve around the stone, scoop out the flesh, and toss with citrus to slow browning.",
  },
  "Green Beans": {
    fdcId: 169961,
    cupMod: "cup 1/2\" pieces",
    fk: { name: "Beans and peas", subtitle: "green, fava, lima, soybean, wax, snow, sugar snap" },
    flavour: "Fresh, grassy snap that turns sweeter and nutty when blistered.",
    storage: "Store dry and unwashed in a bag in the crisper for up to five days.",
    prep: "Trim the stem ends, then blanch briefly or cook hot and fast so they keep their bite.",
  },

  // Produce - Roots
  Carrots: {
    fdcId: 170393,
    cupMod: "cup chopped",
    fk: { name: "Carrots, parsnips", subtitle: "" },
    flavour: "Crisp, sweet root that builds aromatic soup bases and caramelizes in the oven.",
    storage: "Twist off leafy tops and store roots in a sealed bag in the crisper for up to three weeks.",
    prep: "Scrub or peel thinly, trim ends, and cut to uniform size so pieces cook at the same pace.",
  },
  Beets: {
    fdcId: 169145,
    cupMod: "cup",
    fk: { name: "Beets", subtitle: "" },
    flavour: "Sweet, earthy root with deep colour that balances sharp goat cheese and vinegar.",
    storage: "Trim greens leaving an inch of stem and keep roots in a bag in the crisper.",
    prep: "Scrub well, roast wrapped in foil until tender, then rub off the skins while warm.",
  },
  "Celery Root": {
    fdcId: 170400,
    cupMod: "cup",
    fk: { name: "Celery root", subtitle: "" },
    flavour: "Nutty, savoury root with gentle celery aroma that purees smooth and creamy.",
    storage: "Keep wrapped in the crisper drawer for about a week.",
    prep: "Slice off the knobby peel with a chef knife and hold cut pieces in lemon water to prevent browning.",
  },
  Turnips: {
    fdcId: 170465,
    cupMod: "cup, cubes",
    fk: { name: "Turnips", subtitle: "" },
    flavour: "Crisp and lightly peppery raw, turning mild and slightly sweet when braised or roasted.",
    storage: "Remove greens and store roots in a perforated bag in the crisper for two weeks.",
    prep: "Scrub small turnips or peel large ones thick, then cut into even wedges or cubes.",
  },
  Radish: {
    fdcId: 169276,
    cupMod: "cup slices",
    fk: { name: "Radishes", subtitle: "" },
    flavour: "Sharp, peppery crunch raw that mellows into mild sweetness when roasted in butter.",
    storage: "Remove tops and store roots in a sealed bag with a damp towel in the crisper.",
    prep: "Trim root tails and stems, wash well, and slice paper-thin for tacos and bowls.",
  },

  // Dairy - Hard
  Parmesan: {
    fdcId: 170848,
    cupMod: null,
    fk: { name: "Cheese", subtitle: "hard such as cheddar, swiss, block parmesan" },
    flavour: "Salty, nutty aged cheese packed with savoury bite that finishes pasta and soups.",
    storage: "Wrap the wedge in parchment and loose foil in the fridge, and save the rind for soup.",
    prep: "Grate finely right before using and stir into sauces off the heat so it melts smoothly.",
  },
  Cheddar: {
    fdcId: 173414,
    cupMod: "cup, shredded",
    fk: { name: "Cheese", subtitle: "hard such as cheddar, swiss, block parmesan" },
    flavour: "Tangy, rich cow-milk cheese that grows sharper and crumblier as it ages.",
    storage: "Wrap tightly in wax paper or parchment inside a zip bag in the fridge.",
    prep: "Shred from a cold block rather than buying pre-shredded so sauces melt without grit.",
  },
  Swiss: {
    fdcId: 171251,
    cupMod: "cup, shredded",
    fk: { name: "Cheese", subtitle: "hard such as cheddar, swiss, block parmesan" },
    flavour: "Mild, nutty, slightly sweet cheese that melts smoothly into melts and gratins.",
    storage: "Wrap tightly in parchment and a resealable bag in the fridge.",
    prep: "Slice thin for sandwiches or grate cold for even melting over casseroles.",
  },
  Pecorino: {
    fdcId: 171249,
    cupMod: null,
    fk: { name: "Cheese", subtitle: "hard such as cheddar, swiss, block parmesan" },
    unsure: "mapped to USDA Cheese, romano and FoodKeeper generic hard cheese",
    flavour: "Sharp, salty sheep-milk cheese with a bold peppery finish.",
    storage: "Wrap tightly in parchment and loose plastic in the fridge so it does not dry out.",
    prep: "Grate very finely on a microplane and toss with starchy pasta water off the heat.",
  },
  Manchego: {
    fdcId: null,
    cupMod: null,
    fk: { name: "Cheese", subtitle: "hard such as cheddar, swiss, block parmesan" },
    unsure: "no Manchego entry in USDA SR Legacy or Foundation Foods; FoodKeeper uses generic hard cheese",
    flavour: "Firm, buttery sheep-milk cheese with gentle nuttiness and clean tang.",
    storage: "Wrap in cheese paper or parchment inside a loose bag in the fridge.",
    prep: "Bring to cool room temperature for slicing or shave thin over warm salads.",
  },

  // Dairy - Soft
  Feta: {
    fdcId: 173420,
    cupMod: "cup, crumbled",
    fk: { name: "Cheese", subtitle: "soft such as brie, bel paese, goat" },
    unsure: "FoodKeeper has no dedicated feta row; mapped to soft cheese",
    flavour: "Briny, tangy, crumbly cheese that stays distinct instead of melting flat.",
    storage: "Keep block feta submerged in its brine in a sealed container in the fridge.",
    prep: "Pat dry with a paper towel and crumble by hand right before topping bowls or bakes.",
  },
  "Goat Cheese": {
    fdcId: 173435,
    cupMod: null,
    fk: { name: "Cheese", subtitle: "soft such as brie, bel paese, goat" },
    flavour: "Bright, tangy, creamy cheese with a clean grassy finish.",
    storage: "Wrap tightly in plastic or seal in an airtight tub in the fridge for up to two weeks.",
    prep: "Crumble while cold with a fork or soften briefly on the counter for spreading.",
  },
  Mozzarella: {
    fdcId: 170845,
    cupMod: "cup, shredded",
    fk: { name: "Cheese", subtitle: "shredded; cheddar, mozzarella, etc." },
    unsure: "mapped to whole-milk mozzarella; fresh high-moisture mozzarella keeps shorter than shredded",
    flavour: "Mild, milky cheese with stretchy melt and delicate sweetness.",
    storage: "Store low-moisture blocks wrapped tight and fresh balls in their liquid in the fridge.",
    prep: "Tear or slice fresh mozzarella and blot on paper towels before baking so it does not pool.",
  },
  Ricotta: {
    fdcId: 170851,
    cupMod: "cup",
    fk: { name: "Ricotta", subtitle: "" },
    flavour: "Light, sweet, milky whey cheese with a soft grainy texture.",
    storage: "Keep tightly lidded in the fridge and use within a week of opening.",
    prep: "Drain in a fine sieve over a bowl for 20 minutes if using in baked pasta or tarts.",
  },
  "Cream Cheese": {
    fdcId: 173418,
    cupMod: "cup",
    fk: { name: "Cream cheese", subtitle: "" },
    flavour: "Rich, smooth, mildly tangy spread that thickens pureed soups and sauces easily.",
    storage: "Wrap tightly in its foil and a sealed container in the fridge for up to two weeks.",
    prep: "Cut into small cubes and let soften on the counter before whisking into warm dishes.",
  },
  "Blue Cheese": {
    fdcId: 172175,
    cupMod: "cup, crumbled",
    fk: { name: "Cheese", subtitle: "soft such as brie, bel paese, goat" },
    unsure: "FoodKeeper has no dedicated blue cheese row; mapped to soft cheese",
    flavour: "Sharp, salty, pungent cheese with creamy veins that stand up to beef and bitter greens.",
    storage: "Wrap snugly in foil or parchment inside a sealed container so its aroma stays contained.",
    prep: "Crumble cold straight from the fridge so the pieces hold their shape.",
  },

  // Dairy - Milk & Cream
  Milk: {
    fdcId: 171265,
    cupMod: "cup",
    fk: { name: "Milk", subtitle: "lactose-free" },
    unsure: "mapped to whole milk; FoodKeeper gives plain milk no day count, so fridge days come from opened lactose-free milk",
    flavour: "Mild, lightly sweet, and creamy enough to soften sauces, soups, and batters.",
    storage: "Keep on an interior fridge shelf rather than the door and use within a week of opening.",
    prep: "Warm gently and stir in gradually, since a hard boil can make it split.",
  },
  "Heavy Cream": {
    fdcId: 170859,
    cupMod: "cup, fluid",
    fk: { name: "Cream", subtitle: "heavy" },
    flavour: "Rich, silky, faintly sweet cream that rounds out sharp and salty sauces.",
    storage: "Keep cold in its carton at the back of the fridge and use within ten days.",
    prep: "Pour in over low heat near the end and simmer gently until it coats a spoon.",
  },
  "Sour Cream": {
    fdcId: 171257,
    cupMod: "cup",
    fk: null,
    unsure: "FoodKeeper only says to go by the package date, so there is no fridge day count",
    flavour: "Cool, thick, tangy cream that balances spicy, smoky, and starchy dishes.",
    storage: "Keep cold in its tub, scoop with a clean spoon, and use by the package date.",
    prep: "Stir in off the heat, since boiling makes it curdle, or spoon on cold to finish.",
  },

  // Fats - Oils
  "Olive Oil": {
    fdcId: 171413,
    cupMod: "cup",
    fk: { name: "Oils", subtitle: "olive or vegetable" },
    flavour: "Fruity, grassy oil with a light peppery note suited to dressings and medium-high heat.",
    storage: "Keep tightly capped in a dark bottle away from the stove and direct light.",
    prep: "Warm gently until shimmering before adding aromatics, and drizzle extra-virgin oil raw to finish.",
  },
  "Sesame Oil": {
    fdcId: 171016,
    cupMod: "cup",
    fk: null,
    flavour: "Intensely nutty and roasty when toasted, and mild and neutral when untoasted.",
    storage: "Keep tightly sealed in a cool cupboard or the fridge to preserve its aroma.",
    prep: "Use toasted sesame oil by the teaspoon off heat as a finish so it does not scorch.",
  },
  "Avocado Oil": {
    fdcId: 173573,
    cupMod: "cup",
    fk: null,
    flavour: "Neutral, lightly buttery oil with a high smoke point for searing and roasting.",
    storage: "Store capped in a cool, dark cupboard away from stove heat.",
    prep: "Heat until just shimmering before laying dry proteins into a hot skillet.",
  },
  "Coconut Oil": {
    fdcId: 171412,
    cupMod: "cup",
    fk: null,
    flavour: "Sweet and tropical when unrefined, neutral when refined, and solid at cool room temperature.",
    storage: "Keep sealed in a cupboard away from direct heat.",
    prep: "Scoop solid oil straight into a warm pan or melt briefly before tossing with vegetables.",
  },
  "Vegetable Oil": {
    fdcId: 171411,
    cupMod: "cup",
    fk: { name: "Oils", subtitle: "olive or vegetable" },
    unsure: "mapped to soybean salad or cooking oil, the standard US vegetable oil base",
    flavour: "Clean, neutral cooking oil that stays out of the way of aromatics and spices.",
    storage: "Keep tightly capped in a dark cupboard and use within a few months of opening.",
    prep: "Use for high-heat stir-frying, searing, and neutral dressings.",
  },
  "Grapeseed Oil": {
    fdcId: 171028,
    cupMod: "cup",
    fk: null,
    flavour: "Very light, clean neutral oil that handles high heat without adding flavour.",
    storage: "Keep tightly sealed in a dark cupboard or the fridge to prevent rancidity.",
    prep: "Coat pans lightly for high-heat sears or whisk into sharp vinaigrettes.",
  },

  // Fats - Liquid/Solid Fats
  Butter: {
    fdcId: 173410,
    cupMod: "cup",
    fk: { name: "Butter", subtitle: "" },
    flavour: "Sweet, creamy dairy fat that browns into nutty richness and gives sauces gloss.",
    storage: "Keep wrapped in the fridge for one to two months or freeze extra sticks.",
    prep: "Add late to hot skillets so milk solids do not burn, or whisk in cold cubes off heat.",
  },
  Ghee: {
    fdcId: 173412,
    cupMod: "cup",
    fk: { name: "Ghee", subtitle: "" },
    flavour: "Toasty, nutty clarified butter with milk solids removed for high-heat cooking.",
    storage: "Keep tightly sealed in a cool cupboard or the fridge using a clean, dry spoon.",
    prep: "Use in place of oil for searing spices and proteins without scorching.",
  },
  "Bacon Fat": {
    fdcId: 172345,
    cupMod: null,
    fk: { name: "Bacon grease", subtitle: "" },
    flavour: "Smoky, salty rendered pork fat that seasons greens, beans, and skillet potatoes.",
    storage: "Strain through fine mesh into a clean jar and refrigerate for up to six months.",
    prep: "Scoop cold fat into a pan over medium heat and melt before adding onions or vegetables.",
  },
  Lard: {
    fdcId: 171401,
    cupMod: "cup",
    fk: null,
    flavour: "Clean, savoury rendered pork fat that makes flaky pastry and crisp tortillas.",
    storage: "Keep sealed in a cool dark cupboard or refrigerate for longer storage.",
    prep: "Keep cold for doughs or heat until shimmering for frying and refried beans.",
  },
  Shortening: {
    fdcId: 173584,
    cupMod: "cup",
    fk: null,
    flavour: "Neutral solid vegetable fat with a high melting point for tender crusts and frying.",
    storage: "Keep tightly lidded at room temperature away from heat.",
    prep: "Chill before cutting into pastry dough or scoop directly into a hot pan.",
  },

  // Aromatics - Alliums
  Garlic: {
    fdcId: 169230,
    cupMod: "cup",
    fk: { name: "Garlic", subtitle: "" },
    flavour: "Sharp and pungent raw, turning sweet, nutty, and mellow when cooked gently.",
    storage: "Store whole heads in a dry, airy spot at room temperature away from sunlight.",
    prep: "Smash cloves with the flat of a knife to peel, and add minced garlic late so it does not burn.",
  },
  Onion: {
    fdcId: 170000,
    cupMod: "cup, chopped",
    fk: { name: "Onions", subtitle: "yellow, white, red, etc." },
    flavour: "Crisp and sharp raw, turning deeply sweet and savoury when sweated or browned.",
    storage: "Keep whole onions dry in an airy dark spot, and refrigerate cut halves wrapped tight.",
    prep: "Trim stem end, halve through the root, peel, and slice or dice evenly.",
  },
  Shallot: {
    fdcId: 170499,
    cupMod: null,
    fk: null,
    flavour: "Delicate, sweet allium with mild garlic notes suited to vinaigrettes and pan sauces.",
    storage: "Store whole bulbs in a cool, dry, ventilated basket away from potatoes.",
    prep: "Peel off papery skin, slice thinly or mince fine, and soften gently over medium-low heat.",
  },
  Scallions: {
    fdcId: 170005,
    cupMod: "cup",
    fk: { name: "Onions", subtitle: "spring or green" },
    flavour: "Mild onion bite in the white bulbs with fresh, grassy crunch in the green tops.",
    storage: "Wrap loosely in a damp paper towel inside a bag in the crisper for up to a week.",
    prep: "Trim roots, cook the white parts early as aromatics, and scatter sliced greens to finish.",
  },
  Leeks: {
    fdcId: 169246,
    cupMod: "cup",
    fk: { name: "Leeks", subtitle: "" },
    flavour: "Sweet, mild onion flavour that melts softly into soups, braises, and gratins.",
    storage: "Keep unwashed in a loose bag in the crisper drawer for one to two weeks.",
    prep: "Trim roots and tough dark tops, split lengthwise, slice, and swish well in water to drop grit.",
  },

  // Aromatics - Aromatic Roots
  Ginger: {
    fdcId: 169231,
    cupMod: "cup slices",
    fk: { name: "Ginger root", subtitle: "" },
    flavour: "Bright, spicy, citrusy warmth that lifts stir-fries, broths, and braises.",
    storage: "Keep unpeeled root in a sealed bag in the crisper for up to three weeks or freeze whole.",
    prep: "Scrape off the thin skin with a spoon edge, then grate fine or slice into coins.",
  },
  Lemongrass: {
    fdcId: 168573,
    cupMod: "cup",
    fk: { name: "Lemongrass", subtitle: "" },
    flavour: "Clean, floral lemon aroma without sourness, suited to broths and marinades.",
    storage: "Wrap stalks tightly in plastic in the crisper for about a week or freeze whole.",
    prep: "Trim woody ends, peel outer tough layers, and bruise stalks or mince only the pale tender core.",
  },

  // Aromatics - Heat
  Chiles: {
    fdcId: 170106,
    cupMod: "cup, chopped or diced",
    fk: { name: "Hot peppers", subtitle: "" },
    unsure: "generic heat category mapped to raw red hot chili peppers",
    flavour: "Fruity to sharp heat that wakes up soups, stir-fries, and sauces.",
    storage: "Keep dry in a paper bag in the crisper drawer for up to a week.",
    prep: "Slice thinly with seeds for full heat or scrape out pale ribs and seeds for milder warmth.",
  },
  "Jalapeño": {
    fdcId: 168576,
    cupMod: "cup, sliced",
    fk: { name: "Hot peppers", subtitle: "" },
    flavour: "Crisp, grassy green pepper with bright, approachable medium heat.",
    storage: "Keep dry in a breathable bag in the crisper drawer for up to a week.",
    prep: "Halve lengthwise, scoop out ribs and seeds if you want less heat, and slice or mince.",
  },
  Habanero: {
    fdcId: null,
    cupMod: null,
    fk: { name: "Hot peppers", subtitle: "" },
    unsure: "no habanero-specific entry in USDA SR Legacy or Foundation Foods",
    flavour: "Fruity, floral citrus aroma backed by intense, lingering heat.",
    storage: "Keep dry in a paper bag in the crisper for up to a week.",
    prep: "Wear gloves when seeding and mince finely, starting with a small pinch.",
  },

  // Spices - Spices
  Cumin: {
    fdcId: 170923,
    cupMod: null,
    fk: null,
    flavour: "Warm, earthy, slightly smoky spice that anchors chili, tacos, and curries.",
    storage: "Keep tightly sealed in an opaque jar away from stove steam and light.",
    prep: "Toast whole seeds in a dry pan or bloom ground cumin in hot oil for 30 seconds.",
  },
  Paprika: {
    fdcId: 171329,
    cupMod: null,
    fk: null,
    flavour: "Sweet, peppery red spice that adds colour and gentle smoke or heat by variety.",
    storage: "Keep sealed in a cool, dark cupboard so colour and aroma do not fade.",
    prep: "Bloom briefly in warm fat over low heat so it releases flavour without turning bitter.",
  },
  Turmeric: {
    fdcId: 172231,
    cupMod: null,
    fk: null,
    flavour: "Earthy, warm, mildly bitter ground root that turns broths and rice golden.",
    storage: "Store tightly closed in a dark cupboard away from moisture.",
    prep: "Stir into warm oil with aromatics for 30 seconds before adding liquid.",
  },
  Cinnamon: {
    fdcId: 171320,
    cupMod: null,
    fk: null,
    flavour: "Sweet, woody, warming bark that adds depth to braises as well as bakes.",
    storage: "Keep sticks or ground spice tightly capped in a cool, dark cupboard.",
    prep: "Simmer whole sticks in braises and pull them out before serving, or measure ground sparingly.",
  },
  Coriander: {
    fdcId: 170922,
    cupMod: null,
    fk: null,
    flavour: "Warm, floral, citrusy spice that brightens rich curries, rubs, and roasts.",
    storage: "Keep whole seeds sealed in a dark cupboard and grind small batches as needed.",
    prep: "Toast whole seeds lightly until fragrant before crushing or blooming in oil.",
  },
  "Black Pepper": {
    fdcId: 170931,
    cupMod: null,
    fk: null,
    flavour: "Sharp, woody, pungent heat that wakes up nearly every savoury dish.",
    storage: "Store whole peppercorns in a sealed jar away from heat and grind fresh.",
    prep: "Crack coarse for searing and cacio e pepe, or grind fine for soups and dressings.",
  },
  Nutmeg: {
    fdcId: 171326,
    cupMod: null,
    fk: null,
    flavour: "Sweet, warm, aromatic seed that rounds out cream sauces, gratins, and greens.",
    storage: "Keep whole nutmegs in a sealed jar where they stay fragrant for years.",
    prep: "Grate just a light dusting fresh on a fine grater so it does not overpower the dish.",
  },

  // Spices - Dried Herbs
  Oregano: {
    fdcId: 171328,
    cupMod: null,
    fk: null,
    flavour: "Earthy, slightly bitter herb with strong savoury aroma that holds up to long heat.",
    storage: "Keep dried leaves sealed in a cool dark cupboard and replace when aroma fades.",
    prep: "Rub dried leaves between your palms over the pot to wake up their oils.",
  },
  Thyme: {
    fdcId: 170938,
    cupMod: null,
    fk: null,
    flavour: "Woody, earthy, lightly lemony herb suited to roasts, soups, and braises.",
    storage: "Store dried thyme airtight in a cool, dark cupboard away from stove heat.",
    prep: "Add early to soups and braises so the dried leaves rehydrate and infuse the liquid.",
  },
  Rosemary: {
    fdcId: 171333,
    cupMod: null,
    fk: null,
    flavour: "Piney, resinous herb with bold aroma that pairs well with lamb, pork, and potatoes.",
    storage: "Keep dried needles tightly capped in a dark cupboard.",
    prep: "Chop dried needles finely before adding so tough bits do not catch in the mouth.",
  },
  "Bay Leaf": {
    fdcId: 170917,
    cupMod: null,
    fk: null,
    flavour: "Subtle herbal, lightly eucalyptus aroma that rounds out long-simmered stocks and stews.",
    storage: "Store whole dried leaves in a sealed jar in a dark cupboard or the freezer.",
    prep: "Drop one or two whole leaves into simmering liquid and fish them out before serving.",
  },
  "Red Pepper Flakes": {
    fdcId: 170932,
    cupMod: null,
    fk: null,
    unsure: "mapped to USDA Spices, pepper, red or cayenne; same dried Capsicum annuum in ground form",
    flavour: "Direct, clean chili heat with mild fruity bitterness from crushed seeds and skins.",
    storage: "Keep tightly closed in a dark cupboard away from steam.",
    prep: "Bloom a pinch in warm oil with garlic or scatter at the table to finish.",
  },
  "Dried Basil": {
    fdcId: 171317,
    cupMod: null,
    fk: null,
    flavour: "Sweet, faintly anise-like dried herb milder and earthier than fresh basil.",
    storage: "Keep tightly sealed away from light and stove heat.",
    prep: "Crumble into tomato sauces and soups early so the leaves soften during simmering.",
  },

  // Spices - Fresh Herbs
  Parsley: {
    fdcId: 170416,
    cupMod: "cup chopped",
    fk: { name: "Parsley", subtitle: "fresh" },
    flavour: "Clean, peppery, grassy herb that lifts rich and buttery dishes.",
    storage: "Wrap in a damp towel inside a bag in the fridge and use within a few days.",
    prep: "Rinse, dry well, and chop the leaves with the tender stems just before serving.",
  },
  Cilantro: {
    fdcId: 169997,
    cupMod: "cup",
    fk: { name: "Cilantro", subtitle: "" },
    flavour: "Bright, citrusy herb that some people find soapy.",
    storage: "Stand the stems in a jar of water in the fridge, loosely covered with a bag.",
    prep: "Rinse well, chop leaves and tender stems together, and add off the heat.",
  },
  Basil: {
    fdcId: 172232,
    cupMod: "cup leaves, whole",
    fk: { name: "Basil", subtitle: "fresh" },
    flavour: "Sweet, peppery herb with a light anise scent that suits tomatoes and soft cheese.",
    storage: "Keep stems in water at room temperature, because cold fridges blacken the leaves.",
    prep: "Tear or slice at the last minute and stir in once the heat is off.",
  },
  Mint: {
    fdcId: 173474,
    cupMod: null,
    fk: { name: "Mint", subtitle: "" },
    unsure: "mapped to fresh peppermint; spearmint is slightly lower in calories",
    flavour: "Cool, sweet, refreshing herb that suits lamb, peas, and yogurt.",
    storage: "Roll in a damp towel and keep in a bag in the fridge.",
    prep: "Strip the leaves from the stems and slice gently so they do not bruise.",
  },
  Dill: {
    fdcId: 172233,
    cupMod: "cup sprigs",
    fk: { name: "Herbs", subtitle: "" },
    unsure: "FoodKeeper fridge days come from its generic fresh herbs row",
    flavour: "Feathery, fresh herb with a gentle anise and citrus taste.",
    storage: "Wrap loosely in a damp towel in the crisper and use within ten days.",
    prep: "Snip the soft fronds off the thick stems and add them at the end.",
  },

  // Acids - Vinegar
  "Rice Vinegar": {
    fdcId: null,
    cupMod: null,
    fk: null,
    unsure: "no rice vinegar entry in USDA SR Legacy or Foundation Foods",
    flavour: "Gentle, clean, mildly sweet acidity that brightens stir-fries, slaws, and rice.",
    storage: "Keep capped in a cool cupboard where it stays stable for years.",
    prep: "Check whether the bottle is unseasoned before adding extra salt or sugar.",
  },
  "Apple Cider Vinegar": {
    fdcId: 173469,
    cupMod: "cup",
    fk: null,
    flavour: "Crisp, fruity tang with light apple notes suited to slaws, braises, and vinaigrettes.",
    storage: "Store tightly capped in a cool pantry out of direct sunlight.",
    prep: "Splash in near the end of cooking a teaspoon at a time to lift heavy flavours.",
  },
  Balsamic: {
    fdcId: 172241,
    cupMod: "cup",
    fk: { name: "Balsamic vinegar", subtitle: "" },
    flavour: "Sweet, tangy, dark grape vinegar with syrupy depth when reduced.",
    storage: "Keep tightly capped in a cool dark cupboard, or refrigerate after opening.",
    prep: "Whisk into dressings, deglaze pans, or drizzle lightly over roasted vegetables.",
  },
  "White Wine Vinegar": {
    fdcId: null,
    cupMod: null,
    fk: null,
    unsure: "no white wine vinegar entry in USDA SR Legacy or Foundation Foods, only red wine, cider, balsamic, and distilled",
    flavour: "Crisp, bright, clean acidity without dark colour, ideal for pan sauces and salads.",
    storage: "Keep capped in a cool dark pantry.",
    prep: "Whisk with olive oil and mustard for a quick dressing or deglaze a skillet.",
  },
  "Red Wine Vinegar": {
    fdcId: 172240,
    cupMod: "cup",
    fk: null,
    unsure: "FoodKeeper lists vinegar for the pantry only, so there is no fridge day count",
    flavour: "Sharp, fruity, robust acidity that holds up to olive oil, onions, and red meat.",
    storage: "Keep tightly capped in a cool dark cupboard.",
    prep: "Whisk into vinaigrettes, splash into stews at the end, or soak sliced onions in it.",
  },
  "Sherry Vinegar": {
    fdcId: null,
    cupMod: null,
    fk: null,
    unsure: "no sherry vinegar entry in USDA SR Legacy or Foundation Foods",
    flavour: "Nutty, oak-aged acidity with warm complexity and less sweetness than balsamic.",
    storage: "Store capped in a cool, dark cupboard away from heat.",
    prep: "Add a splash off heat to soups, braised greens, or roasted meats to brighten them.",
  },

  // Acids - Citrus
  Lemon: {
    fdcId: 167746,
    cupMod: "cup, sections",
    fk: { name: "Citrus fruit", subtitle: "lemon, lime, orange, grapefruit, tangerines, clementines" },
    unsure: "nutrition mapped to raw peeled lemon fruit; lemon juice alone is 22 kcal and 244 g per cup",
    flavour: "Sharp, bright citrus acidity paired with fragrant oils in the yellow peel.",
    storage: "Keep whole lemons in a sealed bag in the crisper for up to three weeks.",
    prep: "Wash and zest the yellow peel before halving and squeezing out the juice.",
  },
  Lime: {
    fdcId: 168155,
    cupMod: null,
    fk: { name: "Citrus fruit", subtitle: "lemon, lime, orange, grapefruit, tangerines, clementines" },
    unsure: "nutrition mapped to raw lime fruit; lime juice alone is 25 kcal and 242 g per cup",
    flavour: "Tart, floral, slightly bitter citrus brightness suited to tacos, curries, and bowls.",
    storage: "Keep whole limes in a sealed bag in the crisper drawer for up to three weeks.",
    prep: "Roll firmly on the counter before slicing, and squeeze over dishes right before serving.",
  },
  Orange: {
    fdcId: 746771,
    cupMod: "sections",
    fk: { name: "Citrus fruit", subtitle: "lemon, lime, orange, grapefruit, tangerines, clementines" },
    flavour: "Sweet, fragrant citrus with gentler acidity than lemon and aromatic zest.",
    storage: "Store whole oranges in the crisper drawer for up to three weeks.",
    prep: "Zest only the bright orange outer peel and avoid the bitter white pith underneath.",
  },
  Grapefruit: {
    fdcId: 174676,
    cupMod: "cup sections",
    fk: { name: "Citrus fruit", subtitle: "lemon, lime, orange, grapefruit, tangerines, clementines" },
    flavour: "Juicy, tart, lightly bitter citrus that balances rich avocado, seafood, and fennel.",
    storage: "Keep whole grapefruits in the crisper drawer for up to three weeks.",
    prep: "Slice off top and bottom, trim away peel and pith, and cut clean segments between membranes.",
  },

  // Liquids - Broths
  "Chicken Broth": {
    fdcId: 174536,
    cupMod: "cup",
    fk: { name: "Chicken broth/stock/consommé", subtitle: "commercially produced" },
    flavour: "Light, savoury poultry liquid that builds soups, pan sauces, and braised grains.",
    storage: "Store unopened cartons in the pantry and refrigerate opened broth for up to four days.",
    prep: "Taste before seasoning the dish because commercial broths vary widely in salt.",
  },
  "Vegetable Broth": {
    fdcId: 171583,
    cupMod: "cup",
    fk: { name: "Vegetable stock/broth", subtitle: "commercially produced" },
    flavour: "Mild, lightly sweet herb and root broth suited to vegetarian soups and grains.",
    storage: "Keep unopened cartons in the pantry and use opened broth from the fridge within four days.",
    prep: "Warm before adding to risottos or soups and adjust salt after the broth reduces.",
  },
  "Beef Broth": {
    fdcId: 171538,
    cupMod: "cup",
    fk: { name: "Beef broth/stock/consommé", subtitle: "commercially produced" },
    flavour: "Dark, roasted, savoury base for beef stews, French onion soup, and rich braises.",
    storage: "Store unopened in the pantry and refrigerate leftover broth for up to four days.",
    prep: "Use low-sodium broth when reducing sauces or long braises so salt does not concentrate.",
  },
  Dashi: {
    fdcId: null,
    cupMod: null,
    fk: null,
    unsure: "no dashi entry in USDA SR Legacy, Foundation Foods, or FoodKeeper",
    flavour: "Clear, delicate Japanese stock rich in kelp and smoky bonito umami.",
    storage: "Keep dry kombu and bonito flakes sealed in the pantry and chill brewed dashi up to three days.",
    prep: "Steep kelp below a boil and remove before simmering so the stock never turns bitter.",
  },
  "Coconut Milk": {
    fdcId: 170173,
    cupMod: "cup",
    fk: { name: "Coconut milk", subtitle: "canned" },
    flavour: "Rich, creamy, mildly sweet liquid that softens chili heat in curries and soups.",
    storage: "Keep unopened cans in the pantry and transfer leftovers to a sealed jar in the fridge.",
    prep: "Shake or whisk the can before pouring and stir in below a hard boil so it stays smooth.",
  },

  // Liquids - Wines
  "White Wine": {
    fdcId: 174837,
    cupMod: null,
    fk: { name: "White wine", subtitle: "" },
    flavour: "Crisp, fruity acidity that lifts fond off the pan and brightens seafood and poultry.",
    storage: "Recork opened bottles tightly and refrigerate for up to three days for cooking.",
    prep: "Use a dry wine you would drink and simmer until raw alcohol smell cooks off.",
  },
  "Red Wine": {
    fdcId: 173190,
    cupMod: null,
    fk: { name: "Red wine", subtitle: "" },
    flavour: "Dry, tannic fruit depth that builds glossy dark sauces for beef, lamb, and mushrooms.",
    storage: "Recork opened bottles and keep chilled for up to three days before using in braises.",
    prep: "Deglaze browned bits and reduce by half before adding broth so the sauce tastes rounded.",
  },
  Sherry: {
    fdcId: 175112,
    cupMod: null,
    fk: null,
    unsure: "mapped to USDA Alcoholic beverage, wine, dessert, dry, which covers dry sherry",
    flavour: "Nutty, savoury fortified wine that adds rich warmth to mushroom soups and braises.",
    storage: "Keep dry sherry tightly capped in the fridge after opening so it stays crisp.",
    prep: "Add a splash to deglaze mushrooms or stir a spoonful into soup just before serving.",
  },
  Mirin: {
    fdcId: null,
    cupMod: null,
    fk: null,
    unsure: "no mirin entry in USDA SR Legacy, Foundation Foods, or FoodKeeper",
    flavour: "Sweet, syrupy Japanese rice wine that adds gloss and rounded sweetness to glazes.",
    storage: "Keep tightly capped in a cool dark cupboard or refrigerate after opening.",
    prep: "Pair with soy sauce and simmer briefly to burn off alcohol and form a shiny glaze.",
  },
  Sake: {
    fdcId: 167723,
    cupMod: null,
    fk: null,
    flavour: "Clean, lightly sweet fermented rice wine that softens fishiness and boosts umami.",
    storage: "Store capped in the fridge after opening and use within a few weeks for cooking.",
    prep: "Splash into hot pans to deglaze or simmer briefly in marinades and braising liquids.",
  },

  // Liquids - Water
  Water: {
    fdcId: 173647,
    cupMod: "serving 8 fl oz",
    fk: null,
    flavour: "Neutral liquid for boiling, steaming, diluting sauces, and controlling pan temperature.",
    storage: "Draw fresh cold tap or filtered water right before cooking.",
    prep: "Start root vegetables in cold water and pasta or greens in a full rolling boil.",
  },
  "Stock Concentrate": {
    fdcId: null,
    cupMod: null,
    fk: null,
    unsure: "no paste or liquid stock concentrate entry in USDA SR Legacy, Foundation Foods, or FoodKeeper",
    flavour: "Salty, deeply savoury reduced stock paste that boosts broths and pan sauces fast.",
    storage: "Keep jars tightly lidded in the fridge after opening.",
    prep: "Dissolve in hot water according to the label and hold back extra salt until tasting.",
  },
  "Tomato Juice": {
    fdcId: 170458,
    cupMod: "cup",
    fk: {
      name: "Canned goods",
      subtitle: "high acid (such as juices, fruit, pickles, sauerkraut, tomato soup, and foods in vinegar-based sauce)",
    },
    unsure: "FoodKeeper fridge days come from opened high-acid canned goods category",
    flavour: "Bright, savoury, lightly tart liquid that thins stews and braises with tomato depth.",
    storage: "Store unopened cans in the pantry and chill opened juice in a covered pitcher up to a week.",
    prep: "Shake well before pouring and check sodium before salting the pot.",
  },

  // Enhancers - Condiments
  "Soy Sauce": {
    fdcId: 174277,
    cupMod: "cup",
    fk: { name: "Soy sauce or teriyaki sauce", subtitle: "" },
    flavour: "Salty, roasted fermented soy condiment rich in savoury umami.",
    storage: "Keep tightly capped in the fridge after opening to preserve its aroma.",
    prep: "Add to marinades, stir-fries, or braises and cut back added table salt accordingly.",
  },
  Mustard: {
    fdcId: 172234,
    cupMod: "cup",
    fk: { name: "Mustard", subtitle: "" },
    unsure: "nutrition mapped to prepared yellow mustard; Dijon has slightly more fat and calories",
    flavour: "Tangy, pungent seed paste that sharpens sandwiches, pan sauces, and vinaigrettes.",
    storage: "Keep tightly capped in the fridge where it holds flavour for up to a year.",
    prep: "Whisk a teaspoon into dressings to help oil and vinegar emulsify smoothly.",
  },
  "Hot Sauce": {
    fdcId: 174527,
    cupMod: null,
    fk: null,
    flavour: "Sharp vinegar tang and direct chili heat for finishing eggs, tacos, and bowls.",
    storage: "Keep tightly capped in a cool cupboard or the fridge to maintain bright colour.",
    prep: "Shake well before using and dash over finished plates or swirl into butter sauces.",
  },
  Tahini: {
    fdcId: 170189,
    cupMod: null,
    fk: { name: "Tahini", subtitle: "" },
    flavour: "Rich, creamy roasted sesame paste with warm nuttiness and slight pleasant bitterness.",
    storage: "Keep tightly lidded in the fridge after opening so the oil stays fresh.",
    prep: "Stir separated oil back in well and whisk with lemon juice and warm water until smooth.",
  },
  "Peanut Butter": {
    fdcId: 172470,
    cupMod: "cup",
    fk: { name: "Peanut butter", subtitle: "natural" },
    flavour: "Rich, roasted nutty paste that makes thick, savoury noodle sauces and dressings.",
    storage: "Keep natural peanut butter refrigerated after opening so oil stays blended and fresh.",
    prep: "Loosen with warm water, soy sauce, and lime juice a splash at a time until pourable.",
  },
  "Tomato Paste": {
    fdcId: 170459,
    cupMod: "cup",
    fk: { name: "Tomato paste", subtitle: "" },
    flavour: "Dense, sweet-tart concentrated tomato that brings deep savoury body to stews and braises.",
    storage: "Chill leftover paste in a small sealed container for up to five days or freeze by the tablespoon.",
    prep: "Cook in hot oil for a minute until brick-red and fragrant before adding liquid.",
  },
  Honey: {
    fdcId: 169640,
    cupMod: "cup",
    fk: null,
    unsure: "FoodKeeper lists honey for the pantry only, so there is no fridge day count",
    flavour: "Floral, thick sweetness that softens acid and heat and browns quickly in a hot pan.",
    storage: "Keep sealed at room temperature, and warm the jar gently in water if it crystallises.",
    prep: "Whisk into dressings and marinades, or brush on near the end of roasting so it doesn't burn.",
  },

  // Enhancers - Umami Boosters
  "Fish Sauce": {
    fdcId: 174531,
    cupMod: null,
    fk: null,
    flavour: "Pungent, intensely salty fermented fish condiment that melts into clean savoury depth.",
    storage: "Keep tightly capped in a cool dark cupboard or the fridge after opening.",
    prep: "Measure by the teaspoon into broths, dressings, or stir-fries rather than pouring straight.",
  },
  Miso: {
    fdcId: 172442,
    cupMod: "cup",
    fk: { name: "Miso", subtitle: "" },
    flavour: "Salty, funky, deeply savoury fermented soybean paste ranging from sweet white to bold red.",
    storage: "Press parchment against the surface, seal tightly, and refrigerate for up to a year.",
    prep: "Dissolve in a ladle of warm liquid first and stir into soups off a rolling boil.",
  },
  Worcestershire: {
    fdcId: 171610,
    cupMod: "cup",
    fk: null,
    flavour: "Tangy, salty, faintly sweet fermented condiment with tamarind, vinegar, and anchovy depth.",
    storage: "Keep tightly capped in a cool cupboard or the fridge.",
    prep: "Shake the bottle well and add by the teaspoon to stews, burgers, and pan sauces.",
  },
  "Anchovy Paste": {
    fdcId: null,
    cupMod: null,
    fk: null,
    unsure: "no anchovy paste entry in USDA SR Legacy, Foundation Foods, or FoodKeeper; only canned anchovy fillets exist",
    flavour: "Intensely salty, savoury cured fish paste that dissolves cleanly without tasting fishy.",
    storage: "Keep the cap tight and refrigerate the tube after opening.",
    prep: "Squeeze a short ribbon into warm oil with garlic so it melts into sauces and dressings.",
  },
  "Nutritional Yeast": {
    fdcId: null,
    cupMod: null,
    fk: null,
    unsure: "no deactivated nutritional yeast entry in USDA SR Legacy, Foundation Foods, or FoodKeeper",
    flavour: "Nutty, savoury, mildly cheesy yellow flakes that season vegetables, pasta, and soups.",
    storage: "Keep tightly sealed in a cool, dark cupboard away from light and moisture.",
    prep: "Sprinkle directly over finished bowls or stir into sauces right before serving.",
  },
};

const loadFdcIndex = (dataDir) => {
  const files = fs.readdirSync(dataDir);
  const srFile = files.find((name) => /^FoodData_Central_sr_legacy_food_json.*\.json$/i.test(name));
  const fnFile = files.find((name) => /^FoodData_Central_foundation_food_json.*\.json$/i.test(name));
  if (!srFile) {
    throw new Error(`Missing FoodData_Central_sr_legacy_food_json_*.json in ${dataDir}`);
  }
  const index = new Map();
  const sr = JSON.parse(fs.readFileSync(path.join(dataDir, srFile), "utf8")).SRLegacyFoods || [];
  for (const food of sr) {
    index.set(food.fdcId, { dataset: "USDA FoodData Central SR Legacy", food });
  }
  if (fnFile) {
    const fn = JSON.parse(fs.readFileSync(path.join(dataDir, fnFile), "utf8")).FoundationFoods || [];
    for (const food of fn) {
      index.set(food.fdcId, { dataset: "USDA FoodData Central Foundation Foods", food });
    }
  }
  return index;
};

const loadFoodKeeperIndex = (dataDir) => {
  const files = fs.readdirSync(dataDir);
  const csvFile = files.find(
    (name) => /foodkeeper.*\.csv$/i.test(name) && !/categor/i.test(name),
  );
  if (!csvFile) {
    throw new Error(`Missing FoodKeeper products CSV file in ${dataDir}`);
  }
  const rows = parseCSV(fs.readFileSync(path.join(dataDir, csvFile), "utf8"));
  const index = new Map();
  for (const row of rows) {
    if (!row.Name) continue;
    const key = `${row.Name.toLowerCase()}||${(row.Name_subtitle || "").toLowerCase()}`;
    if (!index.has(key)) index.set(key, row);
  }
  return index;
};

const buildTable = (dataDir) => {
  const catalogNames = parseCatalogNames();
  const fdcIndex = loadFdcIndex(dataDir);
  const fkIndex = loadFoodKeeperIndex(dataDir);

  const missingCurated = catalogNames.filter((name) => !CURATED[name]);
  const extraCurated = Object.keys(CURATED).filter((name) => !catalogNames.includes(name));
  if (missingCurated.length || extraCurated.length) {
    throw new Error(`Catalog mismatch. Missing: ${missingCurated.join(", ")} Extra: ${extraCurated.join(", ")}`);
  }

  const ingredients = {};
  const nullCounts = { per100g: 0, gramsPerCup: 0, fridgeDays: 0 };
  const unsureMatches = [];

  for (const name of catalogNames) {
    const spec = CURATED[name];
    const key = ingredientKey(name);
    if (ingredients[key]) {
      throw new Error(`Duplicate key "${key}" for "${name}"`);
    }

    let per100g = null;
    let gramsPerCup = null;
    const sources = {};

    if (spec.fdcId !== null) {
      const hit = fdcIndex.get(spec.fdcId);
      if (!hit) {
        throw new Error(`FDC ID ${spec.fdcId} for "${name}" not found in local USDA files`);
      }
      per100g = extractFdcNutrition(hit.food);
      gramsPerCup = extractGramsPerCup(hit.food, spec.cupMod);
      sources.nutrition = `${hit.dataset}, FDC ID ${spec.fdcId}`;
    } else {
      nullCounts.per100g++;
    }
    if (gramsPerCup === null) nullCounts.gramsPerCup++;

    let fridgeDays = null;
    if (spec.fk !== null) {
      const fkKey = `${spec.fk.name.toLowerCase()}||${spec.fk.subtitle.toLowerCase()}`;
      const row = fkIndex.get(fkKey);
      if (!row) {
        throw new Error(`FoodKeeper entry "${spec.fk.name}" (${spec.fk.subtitle}) for "${name}" not found`);
      }
      fridgeDays = extractFoodKeeperDays(row, true);
      if (fridgeDays === null) {
        throw new Error(`FoodKeeper entry "${spec.fk.name}" has no fridge duration`);
      }
      const label = row.Name_subtitle ? `${row.Name} (${row.Name_subtitle})` : row.Name;
      sources.fridgeDays = `USDA FoodKeeper, ${label}`;
    } else {
      nullCounts.fridgeDays++;
    }

    if (spec.unsure) {
      unsureMatches.push({ name, key, note: spec.unsure });
    }

    ingredients[key] = {
      name,
      flavour: spec.flavour,
      storage: spec.storage,
      prep: spec.prep,
      per100g,
      gramsPerCup,
      fridgeDays,
      sources,
    };
  }

  const output = { version: 1, ingredients };
  fs.mkdirSync(path.dirname(OUTPUT_PATH), { recursive: true });
  fs.writeFileSync(OUTPUT_PATH, `${JSON.stringify(output, null, 2)}\n`, "utf8");

  console.log(`Wrote ${catalogNames.length} ingredients to ${path.relative(REPO_ROOT, OUTPUT_PATH)}`);
  console.log(`Null counts: per100g=${nullCounts.per100g}, gramsPerCup=${nullCounts.gramsPerCup}, fridgeDays=${nullCounts.fridgeDays}`);
  console.log(`Unsure matches (${unsureMatches.length}):`);
  for (const item of unsureMatches) {
    console.log(`  - ${item.name} [${item.key}]: ${item.note}`);
  }
};

const checkTable = () => {
  const catalogNames = parseCatalogNames();
  const data = JSON.parse(fs.readFileSync(OUTPUT_PATH, "utf8"));
  if (data.version !== 1) throw new Error(`Expected version 1, got ${data.version}`);
  const expectedKeys = new Map(catalogNames.map((name) => [ingredientKey(name), name]));
  const actualKeys = Object.keys(data.ingredients || {});
  const missing = [...expectedKeys.keys()].filter((key) => !(key in data.ingredients));
  const extra = actualKeys.filter((key) => !expectedKeys.has(key));
  if (missing.length || extra.length) {
    throw new Error(`Key mismatch. Missing: ${missing.join(", ")} Extra: ${extra.join(", ")}`);
  }

  const nullCounts = { per100g: 0, gramsPerCup: 0, fridgeDays: 0 };
  for (const [key, entry] of Object.entries(data.ingredients)) {
    if (entry.name !== expectedKeys.get(key)) {
      throw new Error(`Name mismatch on ${key}: expected ${expectedKeys.get(key)}, got ${entry.name}`);
    }
    for (const field of ["flavour", "storage", "prep"]) {
      if (typeof entry[field] !== "string" || entry[field].trim().length < 10) {
        throw new Error(`Invalid ${field} on ${key}`);
      }
    }
    if (entry.per100g === null) {
      nullCounts.per100g++;
      if ("nutrition" in (entry.sources || {})) {
        throw new Error(`Unexpected nutrition source when per100g is null on ${key}`);
      }
    } else {
      for (const macro of ["kcal", "protein", "carbs", "fat"]) {
        if (typeof entry.per100g[macro] !== "number" || entry.per100g[macro] < 0) {
          throw new Error(`Invalid per100g.${macro} on ${key}`);
        }
      }
      if (!entry.sources?.nutrition) {
        throw new Error(`Missing nutrition source on ${key}`);
      }
    }
    if (entry.gramsPerCup === null) {
      nullCounts.gramsPerCup++;
    } else if (typeof entry.gramsPerCup !== "number" || entry.gramsPerCup <= 0) {
      throw new Error(`Invalid gramsPerCup on ${key}`);
    }
    if (entry.fridgeDays === null) {
      nullCounts.fridgeDays++;
      if ("fridgeDays" in (entry.sources || {})) {
        throw new Error(`Unexpected fridgeDays source when fridgeDays is null on ${key}`);
      }
    } else {
      if (typeof entry.fridgeDays !== "number" || entry.fridgeDays <= 0) {
        throw new Error(`Invalid fridgeDays on ${key}`);
      }
      if (!entry.sources?.fridgeDays) {
        throw new Error(`Missing fridgeDays source on ${key}`);
      }
    }
  }
  console.log(`CHECK OK: ${actualKeys.length} ingredients verified against IngredientCatalog.swift`);
  console.log(`Null counts: per100g=${nullCounts.per100g}, gramsPerCup=${nullCounts.gramsPerCup}, fridgeDays=${nullCounts.fridgeDays}`);
};

const args = process.argv.slice(2);
if (args.includes("--check")) {
  checkTable();
} else {
  const dirFlag = args.indexOf("--data-dir");
  const dataDir = dirFlag !== -1 ? args[dirFlag + 1] : process.env.USDA_DATA_DIR;
  if (!dataDir) {
    console.error("Usage: node scripts/build-ingredient-facts.mjs --data-dir <path> | --check");
    process.exit(2);
  }
  buildTable(dataDir);
  checkTable();
}
