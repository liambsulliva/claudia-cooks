#!/usr/bin/env node
//* builds food-data/FoodPrices.json, what the foods in FoodNutrition.json cost in the US, from BLS and USDA prices

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const FOODS_PATH = path.join(ROOT, "food-data/FoodNutrition.json");
const OUTPUT_PATH = path.join(ROOT, "food-data/FoodPrices.json");
const POUND = 453.592;
const OUNCE = 28.3495;
const MEAT_YIELD = 0.72; // cooked weight left from raw meat
const DOZEN_EGGS = 600;
const FOOD_AT_HOME = "CUUR0000SAF11";

const lb = (count) => count * POUND;
const oz = (count) => count * OUNCE;

//* the food's first name, its source and ID, then the package people buy with its grams, where "cup" sizes a package by volume
//* times: price per source gram to price per gram bought, buys: grams bought for each gram used, edible: share left once trimmed, which counted and cup amounts leave out
//* names: a kind that costs something else than the food it is listed under in FoodNutrition.json
const PRICES = [
  // meat and fish
  ["chicken breast", "bls:FF1101", "1.5 lb pack", lb(1.5)],
  ["chicken thigh", "ptp:24152231", "1.5 lb pack", lb(1.5), { times: MEAT_YIELD }],
  ["skin on chicken thigh", "bls:706212", "2 lb pack", lb(2)],
  ["chicken drumstick", "bls:706212", "2 lb pack", lb(2)],
  ["chicken wing", "ptp:24160110", "2 lb pack", lb(2), { times: MEAT_YIELD * 0.6 }], // the source price leaves out the bone
  ["ground turkey", "ptp:24207000", "1 lb pack", lb(1), { times: MEAT_YIELD }],
  ["deli turkey", "ptp:25230780", "9 oz pack", oz(9)],
  ["ground beef", "bls:703112", "1 lb pack", lb(1)],
  ["lean ground beef", "bls:703113", "1 lb pack", lb(1)],
  ["short rib", "bls:FC4101", "3 lb pack", lb(3)], // all beef but ground, roasts and steaks
  ["ground chicken", "ptp:24207000", "1 lb pack", lb(1), { times: MEAT_YIELD }], // ground turkey is the nearest
  ["flank steak", "bls:FC3101", "1 lb steak", lb(1)],
  ["steak", "bls:703613", "8 oz steak", oz(8)],
  ["ground pork", "ptp:22002000", "1 lb pack", lb(1), { times: MEAT_YIELD }],
  ["pork chop", "bls:704212", "1 lb pack", lb(1)],
  ["pork tenderloin", "ptp:22210350", "1 lb pack", lb(1), { times: MEAT_YIELD }],
  ["pork shoulder", "ptp:22411010", "3 lb roast", lb(3), { times: MEAT_YIELD }],
  ["pork rib", "bls:FD4101", "3 lb rack", lb(3)],
  ["lamb shoulder", "ptp:23107010", "1 lb pack", lb(1), { times: MEAT_YIELD }],
  ["lamb leg", "ptp:23107010", "3 lb roast", lb(3), { times: MEAT_YIELD }],
  ["bacon", "bls:704111", "12 oz pack", oz(12)],
  ["sausage", "ptp:25221350", "19 oz pack", oz(19)],
  ["chorizo", "ptp:25220710", "12 oz pack", oz(12)],
  ["ham", "bls:704312", "8 oz pack", oz(8)],
  ["spam", "ptp:25230530", "12 oz can", oz(12)],
  ["salami", "ptp:25221500", "8 oz pack", oz(8)],
  ["pepperoni", "ptp:25221250", "6 oz pack", oz(6)],
  ["prosciutto", "ptp:22311450", "3 oz pack", oz(3)],
  ["duck breast", "ptp:24300110", "1 lb pack", lb(1), { times: MEAT_YIELD }],
  ["salmon", "ptp:26137100", "12 oz pack", oz(12)],
  ["tilapia", "ptp:26158050", "1 lb pack", lb(1), { times: 0.8 }],
  ["cod", "ptp:26109160", "1 lb pack", lb(1), { times: 0.8 }],
  ["tuna", "ptp:26153100", "12 oz pack", oz(12)],
  ["canned tuna", "ptp:26155110", "5 oz can", oz(5)],
  ["canned sardine", "ptp:26139180", "3.75 oz can", oz(3.75)],
  ["anchovy", "ptp:26101180", "2 oz can", oz(2)],
  ["shrimp", "ptp:26319130", "12 oz bag", oz(12), { times: 0.75 }],
  ["scallop", "ptp:26317110", "12 oz bag", oz(12), { times: 0.75 }],
  // eggs and dairy
  ["egg", "bls:708111", "1 dozen", DOZEN_EGGS],
  ["egg white", "bls:708111", "1 dozen", DOZEN_EGGS, { buys: 50 / 33 }],
  ["egg yolk", "bls:708111", "1 dozen", DOZEN_EGGS, { buys: 50 / 17 }],
  ["milk", "bls:709112", "half gallon", "8 cups"],
  ["low fat milk", "bls:FJ1101", "half gallon", "8 cups"],
  ["heavy cream", "ptp:12130100", "1 pint carton", "2 cups"],
  ["sour cream", "ptp:12310100", "16 oz tub", oz(16)],
  ["half and half", "ptp:12120100", "1 pint carton", "2 cups"],
  ["greek yogurt", "ptp:11411400", "32 oz tub", oz(32)],
  ["yogurt", "bls:FJ4101", "32 oz tub", oz(32)],
  ["butter", "bls:FS1101", "1 lb box", lb(1)],
  ["margarine", "ptp:81102010", "1 lb box", lb(1)],
  ["parmesan", "ptp:14108020", "8 oz piece", oz(8)],
  ["pecorino", "ptp:14108020", "8 oz piece", oz(8)],
  ["cheese", "bls:710212", "8 oz pack", oz(8)],
  ["cheese", "ptp:14105010", "8 oz pack", oz(8), { names: "gouda" }],
  ["monterey jack", "ptp:14106200", "8 oz pack", oz(8)],
  ["american cheese", "bls:710211", "12 oz pack", oz(12)],
  ["provolone", "ptp:14108400", "8 oz pack", oz(8)],
  ["mozzarella", "ptp:14107010", "8 oz pack", oz(8)],
  ["feta", "ptp:14104400", "6 oz tub", oz(6)],
  ["goat cheese", "ptp:14104700", "4 oz log", oz(4)],
  ["cottage cheese", "ptp:14200100", "16 oz tub", oz(16)],
  // beans, soy, nuts and seeds
  ["tofu", "ptp:41420010", "14 oz pack", oz(14)],
  ["bean", "ers:Black beans,Canned", "15 oz can", oz(15), { buys: 1 / 0.65 }],
  ["canned bean", "ers:Black beans,Canned", "15 oz can", oz(15)],
  ["white bean", "ers:Great northern beans,Canned", "15 oz can", oz(15)],
  ["dried bean", "bls:714233", "1 lb bag", lb(1)],
  ["dried chickpea", "bls:714233", "1 lb bag", lb(1)],
  ["chickpea", "ptp:41302080", "15 oz can", oz(9.75)],
  ["canned chickpea", "ptp:41302080", "15 oz can", oz(15), { times: 0.65 }],
  ["lentil", "ers:Lentils,Dried", "1 lb bag", lb(1)],
  ["cooked lentil", "ers:Lentils,Dried", "1 lb bag", lb(1), { buys: 1 / 2.4692 }],
  ["edamame", "ptp:41420020", "12 oz bag", oz(12)],
  ["almond", "ptp:42100100", "8 oz bag", oz(8)],
  ["sliced almond", "ptp:42100100", "6 oz bag", oz(6)],
  ["walnut", "ptp:42116000", "8 oz bag", oz(8)],
  ["pecan", "ptp:42112100", "8 oz bag", oz(8)],
  ["cashew", "ptp:42104050", "8 oz bag", oz(8)],
  ["peanut", "ptp:42111000", "16 oz jar", oz(16)],
  ["pine nut", "ptp:42113000", "2 oz bag", oz(2)],
  ["pistachio", "ptp:42114130", "8 oz bag", oz(8)],
  ["pistachio", "ptp:42110000", "8 oz can", oz(8), { names: "mixed nut|nut" }],
  ["sesame seed", "ptp:43103000", "2.5 oz jar", oz(2.5)],
  ["sunflower seed", "ptp:43102400", "7 oz bag", oz(7)],
  ["pumpkin seed", "ptp:43101150", "7 oz bag", oz(7)],
  ["chia seed", "ptp:43108010", "12 oz bag", oz(12), { names: "chia seed" }],
  ["chia seed", "ptp:43104000", "16 oz bag", oz(16), { names: "flax seed|flaxseed" }],
  ["peanut butter", "ptp:42202000", "16 oz jar", oz(16)],
  ["almond butter", "ptp:42200500", "12 oz jar", oz(12), { names: "almond butter|nut butter" }],
  ["almond butter", "ptp:42201000", "12 oz jar", oz(12), { names: "cashew butter" }],
  ["tahini", "ptp:43103300", "16 oz jar", oz(16)],
  ["hummus", "ptp:41205070", "10 oz tub", oz(10)],
  // grains and bread
  ["rice", "bls:701312", "2 lb bag", lb(2)],
  ["cooked rice", "bls:701312", "2 lb bag", lb(2), { buys: 0.36 }],
  ["brown rice", "ptp:56205011", "1 lb bag", lb(1), { times: 2.6 }],
  ["cooked brown rice", "ptp:56205011", "1 lb bag", lb(1), { times: 2.6, buys: 1 / 2.6 }],
  ["pasta", "bls:701322", "1 lb box", lb(1)],
  ["cooked pasta", "bls:701322", "1 lb box", lb(1), { buys: 0.45 }],
  ["whole wheat pasta", "ptp:56132990", "1 lb box", lb(1), { times: 2.2 }],
  ["rice noodle", "ptp:56117090", "8 oz pack", oz(8), { times: 2.4 }],
  ["cooked rice noodle", "ptp:56117090", "8 oz pack", oz(8), { times: 2.4, buys: 1 / 2.4 }],
  ["quinoa", "ptp:56204005", "12 oz box", oz(12), { times: 2.8 }],
  ["cooked quinoa", "ptp:56204005", "12 oz box", oz(12), { times: 2.8, buys: 1 / 2.8 }],
  ["couscous", "ptp:56207160", "10 oz box", oz(10), { times: 2.5 }],
  ["cooked couscous", "ptp:56207160", "10 oz box", oz(10), { times: 2.5, buys: 1 / 2.5 }],
  ["bulgur", "ptp:56207110", "24 oz bag", oz(24), { times: 2.8 }],
  ["barley", "ptp:56200400", "1 lb bag", lb(1), { times: 2.9, names: "barley|pearl barley" }],
  ["oat", "ptp:57602100", "18 oz canister", oz(18)],
  ["bread", "bls:702111", "20 oz loaf", oz(20)],
  ["sourdough", "ptp:51107010", "16 oz loaf", oz(16)],
  ["whole wheat bread", "ptp:51300110", "20 oz loaf", oz(20)],
  ["hamburger bun", "ptp:51154100", "pack of 8", 400],
  ["hoagie roll", "ptp:51157000", "pack of 6", 510],
  ["pita", "ptp:51301600", "pack of 6", 360],
  ["naan", "ptp:51108100", "pack of 2", 180],
  ["bagel", "ptp:51301700", "pack of 6", 630],
  ["croissant", "ptp:51166000", "pack of 4", 228],
  ["tortilla", "ptp:52215200", "pack of 10", 490],
  ["large flour tortilla", "ptp:52215200", "pack of 8", 560],
  ["corn tortilla", "ptp:52215100", "pack of 30", 720, { names: "corn tortilla" }],
  ["breadcrumb", "ptp:51185000", "15 oz can", oz(15)],
  ["cracker", "ptp:54325000", "16 oz box", oz(16)],
  ["flour", "bls:701111", "5 lb bag", lb(5)],
  // vegetables
  ["potato", "bls:712112", "5 lb bag", lb(5)],
  ["baby potato", "bls:712112", "1.5 lb bag", lb(1.5)],
  ["sweet potato", "ers:Sweet potatoes,Fresh", "1 sweet potato", 200],
  ["plantain", "ptp:71905000", "1 plantain", 270],
  ["parsnip", "ptp:75222020", "1 lb bag", lb(1)],
  ["spinach", "ers:Spinach, eaten raw,Fresh", "10 oz bag", oz(10)],
  ["frozen spinach", "ers:Spinach,Frozen", "10 oz box", oz(10)],
  ["kale", "ers:Kale,Fresh", "1 bunch", 280, { edible: 0.72 }],
  ["arugula", "ptp:75113080", "5 oz box", oz(5)],
  ["cabbage", "ers:Cabbage, green,Fresh", "2.5 lb head", 1166, { edible: 0.7788 }],
  ["lettuce", "bls:FL2101", "1 head", 426, { edible: 0.94 }],
  ["lettuce", "bls:712211", "1 head", 540, { names: "iceberg lettuce", edible: 0.95 }],
  ["chard", "ptp:72104220", "1 bunch", 300],
  ["chard", "ers:Collard greens,Fresh", "1 bunch", 340, { names: "collard green|mustard green" }],
  ["broccoli", "ers:Broccoli heads,Fresh", "1 lb bunch", lb(1), { edible: 0.78 }],
  ["cauliflower", "ers:Cauliflower heads,Fresh", "1 head", 660, { edible: 0.8926 }],
  ["bell pepper", "ers:Green peppers,Fresh", "1 pepper", 146, { edible: 0.82 }],
  ["bell pepper", "ers:Red peppers,Fresh", "1 pepper", 146, { names: "red pepper|yellow pepper|orange pepper", edible: 0.82 }],
  ["tomato", "bls:712311", "1 tomato", 136, { edible: 0.91 }],
  ["cherry tomato", "ers:Tomatoes, grape and cherry,Fresh", "1 pint box", 298],
  ["canned tomato", "ers:Tomatoes,Canned", "14.5 oz can", oz(14.5)],
  ["crushed tomato", "ers:Tomatoes,Canned", "28 oz can", oz(28)],
  ["tomato sauce", "ptp:74404010", "24 oz jar", oz(24)],
  ["sun dried tomato", "ptp:74206000", "8 oz jar", oz(8)],
  ["zucchini", "ers:Zucchini,Fresh", "1 zucchini", 207, { edible: 0.95 }],
  ["butternut squash", "ers:Butternut squash,Fresh", "1 squash", 1000, { edible: 0.9 }],
  ["eggplant", "ptp:75111200", "1 eggplant", 458],
  ["mushroom", "ers:Mushrooms, sliced,Fresh", "8 oz box", oz(8)],
  ["portobello", "ers:Mushrooms, whole,Fresh", "6 oz box", oz(6)],
  ["cucumber", "ers:Cucumbers with peel,Fresh", "1 cucumber", 258, { edible: 0.97 }],
  ["carrot", "ers:Carrots, raw whole,Fresh", "1 lb bag", lb(1), { edible: 0.89 }],
  ["shredded carrot", "ers:Carrots, raw whole,Fresh", "1 lb bag", lb(1), { edible: 0.89 }],
  ["beet", "ptp:75208011", "1 lb bunch", lb(1)],
  ["turnip", "ptp:75129000", "1 turnip", 122],
  ["radish", "ers:Radish,Fresh", "1 lb bag", lb(1), { edible: 0.9 }],
  ["daikon", "ptp:75227110", "1 daikon", 340],
  ["celery", "ers:Celery, trimmed bunches,Fresh", "1 bunch", lb(1), { edible: 0.73 }],
  ["corn", "ers:Corn,Fresh", "1 ear", 189, { edible: 0.54 }],
  ["canned corn", "bls:714221", "15 oz can", oz(15)],
  ["pea", "ers:Green peas,Frozen", "12 oz bag", oz(12)],
  ["snap pea", "ptp:75127750", "8 oz bag", oz(8)],
  ["green bean", "ers:Green beans,Fresh", "12 oz bag", oz(12), { edible: 0.88 }],
  ["asparagus", "ers:Asparagus,Fresh", "1 lb bunch", lb(1), { edible: 0.55 }],
  ["brussel sprout", "ers:Brussels sprouts,Fresh", "1 lb bag", lb(1), { edible: 0.9 }],
  ["fennel", "ptp:75109010", "1 bulb", 234],
  ["artichoke", "ers:Artichoke,Canned", "14 oz can", oz(14)],
  ["bean sprout", "ptp:75101000", "8 oz bag", oz(8)],
  ["avocado", "ers:Avocados,Fresh", "1 avocado", 203, { edible: 0.7408 }],
  ["olive", "ers:Olives,Canned", "6 oz can", oz(6)],
  ["pickle", "ptp:75503010", "24 oz jar", oz(24)],
  ["kimchi", "ptp:75502520", "14 oz jar", oz(14)],
  ["garlic", "ptp:75111500", "1 head", 40],
  ["onion", "ers:Onions,Fresh", "1 onion", 123, { edible: 0.9 }],
  ["scallion", "ptp:75117010", "1 bunch", 100],
  ["jalapeno", "ptp:75121000", "1 pepper", 14],
  // fruit and fresh herbs
  ["apple", "ers:Apples,Fresh", "1 apple", 203, { edible: 0.9 }],
  ["pear", "ers:Pears,Fresh", "1 pear", 198, { edible: 0.9 }],
  ["peach", "ers:Peaches,Fresh", "1 peach", 157, { edible: 0.96 }],
  ["banana", "bls:711211", "1 banana", 185, { edible: 0.64 }],
  ["mango", "ers:Mangoes,Fresh", "1 mango", 474, { edible: 0.71 }],
  ["pineapple", "ers:Pineapple,Fresh", "1 pineapple", 1775, { edible: 0.51 }],
  ["blueberry", "ers:Blueberries,Fresh", "1 pint box", 340, { names: "blueberry" }],
  ["strawberry", "bls:711415", "1 lb box", lb(1), { edible: 0.94 }],
  ["raisin", "ers:Grapes (raisins),Dried", "12 oz box", oz(12)],
  ["dried cranberry", "ers:Cranberries,Dried", "5 oz bag", oz(5)],
  ["date", "ers:Dates,Dried", "8 oz box", oz(8)],
  ["lemon", "bls:711412", "1 lemon", 108, { edible: 0.54 }],
  ["lemon juice", "bls:711412", "1 lemon", 108, { buys: 108 / 48 }],
  ["lime", "ptp:61116010", "1 lime", 67],
  ["lime juice", "ptp:61116010", "1 lime", 67, { buys: 67 / 44 }],
  ["orange", "bls:711311", "1 orange", 206, { edible: 0.68 }],
  ["orange juice", "ers:Oranges, ready to drink,Juice", "52 fl oz carton", "6.5 cups", { names: "orange juice" }],
  ["cilantro", "ptp:75119000", "1 bunch", 60],
  ["parsley", "ptp:75119000", "1 bunch", 60],
  ["basil", "ptp:75109400", "0.75 oz box", oz(0.75)],
  // oils, sauces and baking
  ["oil", "ptp:82101000", "48 fl oz bottle", "6 cups", { names: "oil|vegetable oil|canola oil|neutral oil" }],
  ["oil", "ptp:82101500", "14 fl oz jar", "1.75 cups", { names: "coconut oil" }],
  ["olive oil", "ptp:82104000", "17 fl oz bottle", "2.125 cups"],
  ["sesame oil", "ptp:82107000", "5 fl oz bottle", "0.625 cups"],
  ["vinegar", "ptp:64401000", "16 fl oz bottle", "2 cups"],
  ["soy sauce", "ptp:41420300", "10 fl oz bottle", "1.25 cups", { names: "soy sauce|tamari|shoyu|light soy sauce|dark soy sauce" }],
  ["mayonnaise", "ptp:83107000", "15 fl oz jar", "1.875 cups"],
  ["ketchup", "ptp:74401010", "20 oz bottle", oz(20)],
  ["mustard", "ptp:75506010", "8 oz bottle", oz(8)],
  ["salsa", "ptp:74402100", "16 oz jar", oz(16)],
  ["barbecue sauce", "ptp:74406010", "18 oz bottle", oz(18)],
  ["teriyaki sauce", "ptp:41420400", "10 fl oz bottle", "1.25 cups"],
  ["oyster sauce", "ptp:28520100", "9 oz bottle", oz(9)],
  ["hoisin", "ptp:41420250", "8 oz bottle", oz(8)],
  ["sriracha", "ptp:74403000", "17 oz bottle", oz(17), { names: "sriracha|chili garlic sauce|sweet chili sauce" }],
  ["hot sauce", "ptp:75511010", "5 fl oz bottle", "0.625 cups"],
  ["fish sauce", "ptp:27150210", "7 fl oz bottle", "0.875 cups"],
  ["worcestershire", "ptp:41420450", "10 fl oz bottle", "1.25 cups"],
  ["pesto", "ptp:81302070", "7 oz jar", oz(7)],
  ["wine", "bls:720311", "750 ml bottle", "3.17 cups"],
  ["red wine", "bls:720311", "750 ml bottle", "3.17 cups"],
  ["beer", "bls:720111", "12 fl oz bottle", "1.5 cups"],
  ["broth", "ptp:75657000", "32 fl oz carton", "4 cups"],
  ["shredded coconut", "ptp:42106020", "7 oz bag", oz(7)],
  ["sugar", "bls:715211", "4 lb bag", lb(4)],
  ["brown sugar", "ptp:91102010", "2 lb bag", lb(2), { names: "brown sugar|dark brown sugar|light brown sugar" }],
  ["powdered sugar", "ptp:91101020", "2 lb bag", lb(2)],
  ["honey", "ptp:91302010", "12 oz bottle", oz(12), { names: "honey" }],
];

//* foods FoodNutrition.json leaves to the ingredient picker's own facts, by all their names, where cup and pieces are grams
//* one with no source is there so it never takes the price of a plainer food
const MORE_PRICES = [
  ["beef|beef stew meat|stew beef|stewing beef|stew meat", "bls:703432", "1 lb pack", lb(1)],
  ["beef chuck|chuck|chuck roast|beef chuck roast|beef roast|pot roast", "bls:703213", "2 lb roast", lb(2)],
  ["beef brisket|brisket", "bls:FC2101", "3 lb roast", lb(3)], // all beef roasts
  ["pork", "bls:FD4101", "1 lb pack", lb(1)],
  ["pork loin|pork loin roast|pork roast", "ptp:22401010", "2 lb roast", lb(2), { times: MEAT_YIELD }],
  ["turkey|turkey breast", "ptp:24201120", "2 lb pack", lb(2), { times: MEAT_YIELD }],
  ["turkey thigh|turkey leg|turkey drumstick|dark meat turkey", "ptp:24201220", "2 lb pack", lb(2), { times: MEAT_YIELD }],
  ["whole turkey"],
  ["lamb|lamb chop|stewing lamb", "ptp:23000100", "1 lb pack", lb(1), { times: MEAT_YIELD }],
  ["ground lamb|minced lamb|lamb mince", "ptp:23132000", "1 lb pack", lb(1), { times: MEAT_YIELD }],
  ["duck|duck leg", "ptp:24300110", "1 lb pack", lb(1), { times: MEAT_YIELD }],
  ["whole duck"],
  ["smoked salmon|lox", "ptp:26137190", "4 oz pack", oz(4), { pieces: { slice: 20 } }],
  ["canned salmon", "ptp:26137180", "14.75 oz can", oz(14.75), { pieces: { can: 418, tin: 418, each: 418 } }],
  ["cream cheese", "ptp:14301010", "8 oz block", oz(8), { cup: 232, pieces: { package: 227, block: 227 } }],
  ["ricotta|ricotta cheese", "ptp:14201500", "15 oz tub", oz(15), { cup: 246 }],
  ["swiss|swiss cheese|emmental|emmental cheese", "ptp:14109010", "8 oz pack", oz(8), { cup: 108, pieces: { each: 28, slice: 28 } }],
  ["blue cheese|gorgonzola|roquefort|stilton", "ptp:14101010", "5 oz tub", oz(5), { cup: 135 }],
  ["ghee", "ptp:81204000", "9 oz jar", oz(9), { cup: 205 }],
  ["apple cider vinegar|cider vinegar", "ptp:64401000", "16 fl oz bottle", "2 cups", { cup: 239 }],
  ["grapefruit", "ptp:61101010", "1 grapefruit", 128, { cup: 230, pieces: { each: 128 } }],
  ["tomato juice", "ptp:74301100", "46 fl oz bottle", "5.75 cups", { cup: 243 }],
  ["almond milk", "ptp:11350020", "64 fl oz carton", "8 cups", { cup: 240 }],
  ["wild rice"],
];

//* names the matcher needs whole, since "bell" and "red" alone each tell a pepper from the spice
const ALSO = { "red pepper": ["red bell pepper", "yellow bell pepper", "orange bell pepper"], "bell pepper": ["green bell pepper"] };

//* what one unit of a BLS series weighs, where a volume depends on the food's cup
const BLS_UNITS = { 708111: DOZEN_EGGS, 709112: "16 cups", FJ1101: "16 cups", FJ4101: oz(8), 711415: oz(12), 720311: "4.227 cups", 720111: "2 cups" };
const POURED = new Set([
  "milk", "low fat milk", "almond milk", "apple cider vinegar", "tomato juice", "heavy cream", "half and half", "orange juice", "oil", "olive oil", "sesame oil", "vinegar", "soy sauce",
  "teriyaki sauce", "hot sauce", "fish sauce", "worcestershire", "wine", "red wine", "beer", "broth", "mayonnaise",
]);
const COUNTED = { egg: ["dozen", DOZEN_EGGS], "egg white": ["dozen", DOZEN_EGGS], "egg yolk": ["dozen", DOZEN_EGGS] };

const [dataDir] = process.argv.slice(2);
if (!dataDir) {
  console.error("Usage: node scripts/build-food-prices.mjs <folder with fruit.csv, veg.csv and pp_national_average_prices_csv.csv from USDA ERS>");
  process.exit(2);
}

const cells = (line) => [...line.matchAll(/(?:"((?:[^"]|"")*)"|([^,]*))(?:,|$)/g)].map((match) => match[1] ?? match[2]);
const readTable = (name) => fs.readFileSync(path.join(dataDir, name), "utf8").replace(/^\uFEFF/, "").split(/\r?\n/).slice(1).filter(Boolean).map(cells);

const produce = new Map([...readTable("fruit.csv"), ...readTable("veg.csv")].map(([food, form, price, unit]) => [`${food},${form}`, { price: Number(price), unit }]));
const plate = new Map(
  readTable("pp_national_average_prices_csv.csv")
    .filter(([years]) => years === "2017/2018")
    .map((row) => [row[1], Number(row[7])]),
);

const loadSeries = async (ids, startyear, endyear) => {
  const response = await fetch("https://api.bls.gov/publicAPI/v1/timeseries/data/", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ seriesid: ids, startyear, endyear }),
  });
  const body = await response.json();
  if (body.status !== "REQUEST_SUCCEEDED") throw new Error(`BLS: ${body.message}`);
  return body.Results.series;
};

const thisYear = new Date().getFullYear();
const averagePrices = [...new Set([...PRICES, ...MORE_PRICES].map(([, source]) => source).filter((source) => source?.startsWith("bls:")).map((source) => source.slice(4)))];
const batches = averagePrices.reduce((all, id, index) => {
  if (index % 25 === 0) all.push([]);
  all.at(-1).push(`APU0000${id}`);
  return all;
}, []);
const [indexSeries, ...priceSeries] = await Promise.all([
  loadSeries([FOOD_AT_HOME], String(2017), String(thisYear)),
  ...batches.map((ids) => loadSeries(ids, String(thisYear - 1), String(thisYear))),
]);

const isMonth = ({ period, value }) => period !== "M13" && Number(value) > 0;
const index = indexSeries[0].data.filter(isMonth);
const indexIn = (years) => {
  const values = index.filter(({ year }) => years.includes(Number(year))).map(({ value }) => Number(value));
  return values.reduce((sum, value) => sum + value, 0) / values.length;
};
const indexAt = ({ year, period }) => Number(index.find((month) => month.year === year && month.period === period)?.value ?? index[0].value);
const today = Number(index[0].value);
const bls = new Map(priceSeries.flat().map(({ seriesID, data }) => [seriesID.slice(7), data.find(isMonth)]));

const monthName = ({ year, period }) => new Date(Date.UTC(Number(year), Number(period.slice(1)) - 1)).toLocaleString("en-US", { month: "long", year: "numeric", timeZone: "UTC" });
const grams = (size, food) => {
  if (typeof size === "number") return size;
  if (!food.gramsPerCup) throw new Error(`No cup weight for ${food.names[0]}`);
  return Number.parseFloat(size) * food.gramsPerCup;
};

//* dollars for a gram today, with where the price comes from
const pricePerGram = (source, food) => {
  const [kind, id] = [source.slice(0, 3), source.slice(4)];
  if (kind === "bls") {
    const latest = bls.get(id);
    if (!latest) throw new Error(`BLS has no recent price for ${id}`);
    return {
      price: (Number(latest.value) * today) / indexAt(latest) / grams(BLS_UNITS[id] ?? POUND, food),
      source: `BLS average price APU0000${id}, ${monthName(latest)}`,
    };
  }
  if (kind === "ers") {
    const row = produce.get(id);
    if (!row) throw new Error(`USDA ERS has no "${id}"`);
    const unit = row.unit.startsWith("per pint") ? grams("2 cups", food) : POUND;
    return { price: ((row.price / unit) * today) / indexIn([2023]), source: `USDA ERS fruit and vegetable prices, ${id.replace(/,(?=[^,]*$)/, ", ")}, 2023` };
  }
  const price = plate.get(id);
  if (!price) throw new Error(`USDA Purchase to Plate has no ${id}`);
  return { price: ((price / 100) * today) / indexIn([2017, 2018]), source: `USDA Purchase to Plate, food ${id}, 2017-18` };
};

const round = (value, places) => Number(value.toFixed(places));
const foods = JSON.parse(fs.readFileSync(FOODS_PATH, "utf8")).foods;
const byName = new Map(foods.map((food) => [food.names[0], food]));
const claimed = new Set();

const entryFor = (food, source, label, size, options) => {
  const found = pricePerGram(source, food);
  const perGram = found.price * (options.times ?? 1);
  const [unit, unitGrams] = COUNTED[food.names[0]] ?? (POURED.has(food.names[0]) ? ["fl oz", grams("0.125 cups", food)] : ["lb", POUND]);
  return { perGram, unit, unitGrams, label, size: grams(size, food), options, source: found.source };
};

const priced = PRICES.map(([name, source, label, size, options = {}]) => {
  const food = byName.get(name);
  if (!food) throw new Error(`"${name}" isn't the first name of a food`);
  const names = options.names?.split("|") ?? null;
  names?.forEach((kind) => {
    if (!food.names.includes(kind)) throw new Error(`"${kind}" isn't listed under ${name}`);
    claimed.add(kind);
  });
  return { food, names, entry: entryFor(food, source, label, size, options) };
});

const output = [];
const known = new Set();
const addTo = (food) => (names, entry) => {
  if (!names.length) return;
  const all = [...names, ...(ALSO[names[0]] ?? [])];
  all.forEach((name) => {
    if (known.has(name)) throw new Error(`"${name}" is listed twice`);
    known.add(name);
  });
  output.push({
    names: all,
    gramsPerCup: food.gramsPerCup,
    gramsPerPiece: food.gramsPerPiece,
    ...(entry && {
      price: {
        dollars: round(entry.perGram * entry.unitGrams, 4),
        unit: entry.unit,
        gramsPerUnit: round(entry.unitGrams, 3),
        package: entry.label,
        gramsPerPackage: round(entry.size, 1),
        ...(entry.options.buys && { gramsBoughtPerGram: round(entry.options.buys, 4) }),
        ...(entry.options.edible && { edibleShare: entry.options.edible }),
        source: entry.source,
      },
    }),
  });
};

foods.forEach((food) => {
  const own = priced.filter((item) => item.food === food);
  const add = addTo(food);
  own.filter(({ names }) => names).forEach(({ names, entry }) => add(names, entry));
  const rest = own.find(({ names }) => !names);
  // the kinds without a price stay listed, so avocado oil never reads as plain oil
  add(food.names.filter((name) => !claimed.has(name)), rest?.entry);
});
MORE_PRICES.forEach(([names, source, label, size, options = {}]) => {
  const food = { names: names.split("|"), gramsPerCup: options.cup ?? null, gramsPerPiece: options.pieces ?? {} };
  addTo(food)(food.names, source && entryFor(food, source, label, size, options));
});

const lines = output.map((food) => `    ${JSON.stringify(food)}`).join(",\n");
const month = monthName(index[0]);
fs.writeFileSync(OUTPUT_PATH, `{\n  "version": 1,\n  "month": ${JSON.stringify(month)},\n  "foods": [\n${lines}\n  ]\n}\n`, "utf8");

const missing = output.filter(({ price }) => !price);
console.log(`Wrote ${output.length} foods for ${month}, ${missing.length} without a price`);
console.log(missing.map(({ names }) => names[0]).join(", "));
if (process.env.SHOW) {
  output.filter(({ price }) => price).forEach(({ names, price }) => {
    const packagePrice = (price.dollars / price.gramsPerUnit) * price.gramsPerPackage;
    console.log(`${names[0].padEnd(24)} $${price.dollars.toFixed(2)}/${price.unit}  ${price.package} $${packagePrice.toFixed(2)}`);
  });
}
