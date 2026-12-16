#!/usr/bin/env node
//* builds claudia-cooks/Resources/FoodNutrition.json, the foods the macro calculator weighs, from a local USDA FoodData Central download

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const OUTPUT_PATH = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  "../claudia-cooks/Resources/FoodNutrition.json",
);
const TABLESPOONS = 16;
const TEASPOONS = 48;
const FLUID_OUNCES = 8;

//* names, FDC ID, then grams for one piece and, where USDA lists several cups or none, which cup or its grams
//* "each" weighs an item with no portion word, and weights are USDA portions or the usual retail size
const FOODS = [
  // meat and fish
  ["chicken breast|chicken|chicken cutlet|chicken tenderloin|chicken tender", 171077, { each: 200, breast: 200, tender: 50, cutlet: 115 }, 140],
  ["chicken thigh|thigh|dark meat chicken", 173627, { each: 130 }, 140],
  ["skin on chicken thigh|bone in chicken thigh", 172385, { each: 130 }],
  ["chicken drumstick|chicken leg|drumstick", 172373, { each: 100 }],
  ["chicken wing|wing", 172385, { each: 35 }],
  ["ground chicken|chicken mince|minced chicken", 171116],
  ["ground turkey|turkey mince|minced turkey", 171505],
  ["deli turkey|turkey slice|smoked turkey", 174572, { each: 28, slice: 28 }],
  ["ground beef|beef mince|minced beef|hamburger meat|hamburger|beef patty", 174036, { each: 113, patty: 113 }],
  ["lean ground beef|lean beef mince|lean minced beef", 174030, { each: 113, patty: 113 }],
  ["flank steak|skirt steak|beef flank|flat iron steak|hanger steak", 169433, { each: 500 }],
  ["steak|beef steak|beef sirloin|sirloin|sirloin steak|strip steak|ribeye", 168728, { each: 225 }],
  ["ground pork|pork mince|minced pork", 167902],
  ["pork chop", 168238, { each: 180 }],
  ["pork tenderloin", 168312, { each: 500 }],
  ["pork shoulder|pork butt", 167843],
  ["pork belly", 167812],
  ["pork rib|spare rib|baby back rib|back rib", 168299],
  ["short rib|beef rib", 170827],
  ["lamb shoulder|lamb stew meat|lamb chunk", 174380],
  ["lamb leg|leg of lamb|lamb shank", 174374],
  ["bacon|streaky bacon|pancetta", 168277, { each: 28, slice: 28, strip: 28, rasher: 28 }, 140],
  ["sausage|italian sausage|bratwurst|pork sausage", 171631, { each: 100, link: 100 }],
  ["chorizo", 173859, { each: 60, link: 60 }, 140],
  ["ham", 173864, { each: 28, slice: 28 }, 140],
  ["spam|luncheon meat|canned ham", 172951, { each: 340, can: 340, tin: 340, slice: 57 }],
  ["salami", 172938, { each: 10, slice: 10 }],
  ["pepperoni", 174575, { each: 2, slice: 2 }],
  ["prosciutto|serrano ham|parma ham", 173864, { each: 15, slice: 15 }],
  ["duck breast", 171510, { each: 170 }],
  ["salmon|salmon fillet", 175167, { each: 170, fillet: 170 }],
  ["cod|white fish|cod fillet|haddock|pollock|sea bass|snapper|fish fillet", 171955, { each: 170, fillet: 170 }],
  ["halibut", 174200, { each: 170, fillet: 170 }],
  ["tilapia", 175176, { each: 116, fillet: 116 }],
  ["trout", 173717, { each: 159, fillet: 79 }],
  ["tuna|tuna steak|ahi tuna", 175159, { each: 170, steak: 170 }],
  ["canned tuna", 173709, { each: 165, can: 165 }],
  ["canned sardine|sardine", 175139, { each: 12, can: 92, tin: 92 }],
  ["anchovy|anchovy fillet", 174183, { each: 4, fillet: 4, can: 45, tin: 45 }],
  ["shrimp|prawn", 175179, { each: 12 }, 150],
  ["scallop", 174220, { each: 15 }, 150],
  ["mussel", 174216, { each: 4 }],
  ["crab|crab meat|crabmeat", 174204, {}, 135],
  ["squid|calamari", 174223],

  // eggs and dairy
  ["egg", 171287, { each: "1 large" }, "cup"],
  ["egg white", 172183, { each: "1 large" }],
  ["egg yolk", 172184, { each: "1 large" }],
  ["milk|whole milk", 171265],
  ["low fat milk|skim milk|reduced fat milk|2 milk", 171267],
  ["heavy cream|cream|whipping cream|heavy whipping cream|double cream|single cream", 170859, {}, "fluid"],
  ["sour cream|creme fraiche", 171257],
  ["half and half", 171255],
  ["greek yogurt|greek yoghurt", 171304, {}, 245],
  ["yogurt|yoghurt|plain yogurt", 171284],
  ["butter", 173410, { each: 14.2, stick: "1 stick", knob: 15, pat: 5 }],
  ["margarine", 171018, { stick: 113 }],
  ["parmesan|parmesan cheese|parmigiano|parmigiano reggiano|grana padano", 171247],
  ["pecorino|pecorino romano|romano cheese", 171249, {}, 100],
  ["cheese|cheddar|cheddar cheese|gouda|colby", 173414, { each: 28, slice: 28 }, "shredded"],
  ["monterey jack|pepper jack|mexican cheese|jack cheese|monterey jack cheese|pepper jack cheese", 170844, { each: 28, slice: 28 }, "shredded"],
  ["american cheese", 171254, { each: 21, slice: 21 }],
  ["gruyere|gruyere cheese|comte", 171242, { each: 28, slice: 28 }, "shredded"],
  ["provolone|provolone cheese", 170850, { each: 28, slice: 28 }, "diced"],
  ["brie|camembert|brie cheese", 172177, { each: 28, slice: 28, wheel: 250 }, "sliced"],
  ["mozzarella|mozzarella cheese", 170845, { each: 28, slice: 28, ball: 125 }, "shredded"],
  ["feta|feta cheese|cotija|cotija cheese|queso fresco|halloumi", 173420, { block: 200 }, "crumbled"],
  ["goat cheese|chevre", 173435, { log: 113 }, 150],
  ["cottage cheese", 172179],
  ["manchego|manchego cheese", 170844, { slice: 28 }, "shredded"],

  // beans, nuts and seeds
  ["tofu|firm tofu|silken tofu", 172475, { each: 400, block: 400, package: 400 }],
  ["tempeh", 174272, { each: 227, block: 227, package: 227 }],
  ["bean|black bean|cooked bean|cooked black bean", 173735],
  ["canned bean|canned black bean", 175188, { each: 425, can: 425, tin: 400 }],
  ["white bean|cannellini bean|navy bean|great northern bean|canned white bean|canned cannellini bean|cooked white bean", 175204, { each: 425, can: 425, tin: 400 }],
  ["dried bean|dry bean|dried black bean|dried white bean|dry black bean", 173734],
  ["chickpea|garbanzo bean|cooked chickpea|cooked garbanzo bean", 173757],
  ["canned chickpea|canned garbanzo bean", 175206, { each: 425, can: 425, tin: 400 }],
  ["dried chickpea|dry chickpea", 173756],
  ["lentil|red lentil|green lentil|dried lentil", 172420],
  ["cooked lentil|canned lentil", 172421, { each: 425, can: 425, tin: 400 }],
  ["edamame", 168411],
  ["seitan", 168147, {}, 120, 0.33],
  ["almond", 170567, { each: 1.2 }, "whole"],
  ["sliced almond|almond slice|flaked almond", 170567, {}, "sliced"],
  ["almond flour|ground almond|almond meal", 170567, {}, "ground"],
  ["walnut", 170187, { each: 4 }, "pieces"],
  ["pecan", 170182, { each: 3 }, "chopped"],
  ["cashew", 170162, { each: 1.6 }, 130],
  ["peanut", 173806, { each: 1 }],
  ["pine nut", 170591],
  ["pistachio|hazelnut|mixed nut|nut", 170567, {}, 125],
  ["sesame seed", 170150],
  ["sunflower seed", 170562, {}, 140],
  ["pumpkin seed|pepita", 170556],
  ["chia seed|flax seed|flaxseed|hemp seed", 170554, {}, 160],
  ["peanut butter", 172470, {}],
  ["almond butter|cashew butter|nut butter|sunflower seed butter", 170155],
  ["tahini", 170189],
  ["hummus", 174289],

  // grains and bread
  ["rice|white rice|jasmine rice|basmati rice|long grain rice|arborio rice|sushi rice|short grain rice", 169756],
  ["cooked rice|cooked white rice|cooked jasmine rice|cooked basmati rice|cooked sushi rice", 169757],
  ["brown rice", 169703],
  ["cooked brown rice", 169704],
  ["pasta|spaghetti|penne|linguine|fettuccine|macaroni|fusilli|rigatoni|orzo|lasagna noodle|lasagne sheet|lasagna sheet|farfalle|angel hair|shell|noodle", 169736, { sheet: 20, each: 20 }, "penne"],
  ["cooked pasta|cooked spaghetti|cooked penne|cooked macaroni|cooked orzo|cooked noodle", 169737, {}, "penne"],
  ["whole wheat pasta|whole grain pasta", 169738, {}, "penne"],
  ["egg noodle", 169731],
  ["cooked egg noodle", 169732],
  ["rice noodle|vermicelli|rice vermicelli|rice stick|glass noodle", 169742, {}, 90],
  ["cooked rice noodle", 168914],
  ["ramen noodle|udon noodle|soba noodle|lo mein noodle|ramen|udon|soba", 169736, { package: 85 }, "spaghetti"],
  ["quinoa", 168874],
  ["cooked quinoa", 168917],
  ["couscous", 169699],
  ["cooked couscous", 169700, {}, "cooked"],
  ["bulgur|bulgur wheat", 170688],
  ["barley|pearl barley|farro|freekeh", 170284],
  ["polenta|cornmeal|grit", 168867],
  ["oat|rolled oat|oatmeal", 173904],
  ["bread|sandwich bread|white bread|toast|brioche", 174924, { each: 29, slice: "1 slice", loaf: 450 }, "cubes"],
  ["sourdough|sourdough bread|french bread|baguette|ciabatta|crusty bread|italian bread|rustic bread", 172675, { each: 50, slice: 50, loaf: 450, baguette: 250 }, 45],
  ["whole wheat bread|wheat bread|whole grain bread", 172688, { each: 32, slice: "1 slice" }],
  ["hamburger bun|burger bun|bun|hot dog bun|sandwich roll|roll|slider bun|brioche bun", 172796, { each: 50 }],
  ["hoagie roll|sub roll|hoagie|bolillo", 172796, { each: 85 }],
  ["pita|pita bread|flatbread", 174915, { each: 60 }],
  ["naan|naan bread", 171845, { each: 90 }],
  ["bagel", 174899, { each: 105 }],
  ["english muffin", 174994, { each: 57 }],
  ["croissant", 174987, { each: 57 }],
  ["tortilla|flour tortilla|wrap|flour wrap", 167535, { each: "1 tortilla" }],
  ["large flour tortilla|burrito tortilla|large tortilla", 167535, { each: 70 }],
  ["corn tortilla|taco shell|tostada", 175036, { each: "1 tortilla" }],
  ["breadcrumb|bread crumb|panko|panko breadcrumb|panko bread crumb", 174928, {}, 80],
  ["cracker", 172746, { each: 3 }, "crushed"],
  ["flour|all purpose flour|plain flour|bread flour|wheat flour|self rising flour", 168894],
  ["cornstarch|corn starch|potato starch|tapioca starch|cornflour|arrowroot", 169698],

  // vegetables and fruit
  ["potato|russet potato|yukon gold potato", 170026, { each: 213 }, 150],
  ["baby potato|new potato|fingerling potato|small potato", 170026, { each: 50 }, 150],
  ["sweet potato|yam", 168482, { each: 200 }, "cubes"],
  ["plantain", 169130, { each: "1 plantain" }, "sliced"],
  ["parsnip", 170417, { each: 130 }],
  ["spinach|baby spinach", 168462, { bunch: "1 bunch", bag: 170, package: 284, handful: 30 }],
  ["frozen spinach", 168462, { package: 284, bag: 284 }, 156],
  ["kale", 168421, { bunch: 200, leaf: 30, handful: 25 }, 40],
  ["arugula|rocket|mixed green|salad green|spring mix|mesclun|watercress", 169387, { handful: 15, bag: 140, package: 140 }, "cup"],
  ["cabbage|green cabbage|red cabbage|coleslaw mix|slaw mix", 169975, { each: 908, head: 908, bag: 400, wedge: 150, leaf: 23 }, "shredded"],
  ["napa cabbage|bok choy|pak choi|baby bok choy", 170390, { each: 150, head: 840 }, "shredded"],
  ["lettuce|romaine|romaine lettuce|iceberg lettuce|butter lettuce|bibb lettuce", 169247, { each: 400, head: 400, leaf: 10, heart: 200 }, "shredded"],
  ["chard|swiss chard|collard green|mustard green", 169991, { bunch: 300, leaf: 48 }],
  ["broccoli|broccoli floret|broccolini", 170379, { each: 300, head: 300, crown: 200, bunch: "1 bunch", floret: 15 }, "chopped"],
  ["cauliflower|cauliflower floret|cauliflower rice|riced cauliflower", 169986, { each: 588, head: 588, floret: 13 }, "chopped"],
  ["bell pepper|sweet pepper|red pepper|green pepper|yellow pepper|orange pepper|roasted red pepper|capsicum", 170108, { each: 119 }, "chopped"],
  ["tomato|roma tomato|plum tomato", 170457, { each: 123, slice: 20 }, "chopped"],
  ["cherry tomato|grape tomato", 170457, { each: 17, pint: 300 }, 149],
  ["canned tomato|diced tomato|canned diced tomato|whole peeled tomato|fire roasted tomato", 170051, { each: 400, can: 400, tin: 400 }],
  ["crushed tomato|tomato puree|passata|canned crushed tomato|strained tomato", 170501, { each: 400, can: 400, tin: 400, jar: 680 }],
  ["tomato sauce|marinara|marinara sauce|pasta sauce|pizza sauce", 170056, { can: 425, jar: 680 }],
  ["tomato paste|tomato puree concentrate", 170459, { can: 170, tube: 130 }, 262],
  ["sun dried tomato", 168567, { each: 2 }],
  ["zucchini|courgette|summer squash|yellow squash", 169291, { each: 196 }, "chopped"],
  ["butternut squash|squash|pumpkin|acorn squash", 169295, { each: 900 }, "cubes"],
  ["eggplant|aubergine", 169228, { each: 458 }, "cubes"],
  ["mushroom|cremini mushroom|button mushroom|baby bella|baby bella mushroom", 169251, { each: 18, package: 227 }, "pieces"],
  ["shiitake|shiitake mushroom|oyster mushroom", 169242, { each: 19 }, 70],
  ["portobello|portobello mushroom|portabella mushroom", 169255, { each: 84, cap: 84 }],
  ["cucumber|english cucumber|persian cucumber", 168409, { each: 250, slice: 7 }, "slices"],
  ["carrot|baby carrot", 170393, { each: 61 }, "chopped"],
  ["shredded carrot|grated carrot|carrot ribbon|julienned carrot", 170393, { each: 61 }, "grated"],
  ["beet|beetroot", 169145, { each: 82 }],
  ["turnip|rutabaga|swede", 170465, { each: 122 }, "cubes"],
  ["celery root|celeriac", 170400, { each: 450 }],
  ["radish", 169276, { each: 9, bunch: 115 }, "slices"],
  ["daikon|daikon radish", 169276, { each: 340 }, "slices"],
  ["celery", 169988, { each: 40, stalk: 40, rib: 40 }, "chopped"],
  ["corn|sweetcorn|corn kernel|frozen corn", 169998, { each: 102, ear: 102, cob: 102 }],
  ["canned corn", 169214, { can: 298, tin: 285, each: 298 }],
  ["pea|green pea|frozen pea|sweet pea", 170016, { package: 284 }],
  ["snap pea|snow pea|sugar snap pea|mangetout", 170010, { each: 3.4 }, "whole"],
  ["green bean|string bean|french bean|haricot vert", 169961, { each: 5.5 }, "pieces"],
  ["asparagus|asparagus spear", 168389, { each: 16, spear: 16, bunch: 350 }],
  ["brussel sprout|brussels sprout|brussel", 170383, { each: 19 }],
  ["fennel|fennel bulb", 169385, { each: 234, bulb: 234 }],
  ["artichoke|artichoke heart", 169205, { each: 120, heart: 20, can: 240, jar: 240 }, 168],
  ["bean sprout|sprout|bamboo shoot|water chestnut", 170010, { can: 140 }, 100],
  ["avocado", 171705, { each: 150 }, "cubes"],
  ["olive|black olive|kalamata olive|green olive", 169094, { each: 4.4 }, 134],
  ["pickle|dill pickle|gherkin|cornichon|pickle slice", 168558, { each: 65, slice: 7, spear: 35 }, "chopped"],
  ["caper", 172238],
  ["kimchi|sauerkraut|pickled onion|pickled vegetable", 170390, {}, 150],
  ["apple", 171688, { each: 182 }, "slices"],
  ["pear", 169118, { each: 178 }, "slices"],
  ["peach|nectarine|apricot", 169928, { each: 150 }, "slices"],
  ["banana", 173944, { each: 118 }, "sliced"],
  ["mango", 169910, { each: 336 }, "pieces"],
  ["pineapple", 169124, { each: 905, ring: 84, slice: 84 }, "chunks"],
  ["blueberry|berry|raspberry|blackberry", 171711],
  ["strawberry", 167762, { each: 12 }, "sliced"],
  ["pomegranate seed|pomegranate aril", 169134],
  ["raisin|sultana|currant", 168165, { each: 0.5 }, 145],
  ["dried cranberry", 171723],
  ["date|medjool date", 168191, { each: 24 }, 147],

  // aromatics, herbs and citrus
  ["garlic|garlic clove", 169230, { each: 3, clove: 3, head: 40, bulb: 40 }, "cup"],
  ["onion|yellow onion|red onion|white onion|sweet onion", 170000, { each: 110, slice: 14 }, "chopped"],
  ["shallot", 170499, { each: 30 }],
  ["scallion|green onion|spring onion|chive", 170005, { each: 15, stalk: 15, bunch: 100 }, "chopped"],
  ["leek", 169246, { each: "1 leek" }],
  ["ginger|ginger root|galangal", 169231, { each: 15, knob: 15, piece: 15, thumb: 15, slice: 2.2, inch: 10 }, 96],
  ["lemongrass|lemon grass|lemongrass stalk", 168573, { each: 25, stalk: 25 }],
  ["jalapeno|jalapeno pepper|serrano|serrano pepper|thai chile|thai chili|bird eye chili|fresno|habanero|poblano", 168576, { each: 14 }, "sliced"],
  ["chile|chili|chilli|chile pepper|chili pepper|red chili|red chile|green chili|chipotle|chipotle pepper", 170106, { each: 15 }, 150],
  ["cilantro|coriander leaf|fresh coriander", 169997, { bunch: 60, sprig: 2.2, handful: 10, each: 2.2 }],
  ["parsley|flat leaf parsley", 170416, { bunch: 60, sprig: 1, handful: 10, each: 1 }],
  ["basil|basil leaf|thai basil", 172232, { bunch: 60, leaf: 0.5, sprig: 2, handful: 10, each: 0.5 }],
  ["mint|mint leaf", 173474, { bunch: 60, leaf: 0.05, sprig: 1, handful: 10, each: 0.05 }, 25],
  ["dill|tarragon", 172233, { bunch: 40, sprig: 0.2, handful: 10, each: 0.2 }],
  ["thyme|rosemary|sage|thyme sprig|rosemary sprig|sage leaf|fresh herb|herb", 170416, { sprig: 1, bunch: 25, leaf: 0.5, each: 1 }, 40],
  ["dried thyme|dried rosemary|dried oregano|oregano|dried basil|dried parsley|dried dill|italian seasoning|dried herb|herb de provence", 170938],
  ["bay leaf|bay", 170917, { each: 0.2, leaf: 0.2 }],
  ["lemon", 167746, { each: 58, wedge: 7, slice: 7 }, "sections"],
  ["lime", 168155, { each: 67, wedge: 8, slice: 8 }, 200],
  ["orange", 169098, { each: 140, slice: 18 }],
  ["lemon juice", 167747, { each: 48, squeeze: 5, lemon: 48 }, "1 cup"],
  ["lime juice", 168156, { each: 44, squeeze: 5, lime: 44 }, "1 cup"],
  ["orange juice|pineapple juice|apple juice|apple cider", 169098, { each: 86, orange: 86 }, "1 cup"],

  // spices
  ["cumin|ground cumin|cumin seed", 170923],
  ["paprika|smoked paprika", 171329],
  ["chili powder|chile powder|taco seasoning|cajun seasoning|seasoning|spice mix", 171319, { package: 28, packet: 28 }],
  ["curry powder|garam masala|five spice|five spice powder|ras el hanout|spice", 170924],
  ["garlic powder", 171325],
  ["onion powder", 171327],
  ["cinnamon|ground cinnamon|cinnamon stick", 171320, { each: 2.6, stick: 2.6 }],
  ["turmeric|ground turmeric", 172231],
  ["coriander|ground coriander|coriander seed", 170922],
  ["nutmeg|ground ginger|clove|allspice|cardamom|star anise", 171326, { each: 1 }],
  ["red pepper flake|chili flake|chile flake|cayenne|cayenne pepper|gochugaru|crushed red pepper", 170932],
  ["black pepper|white pepper|peppercorn|szechuan peppercorn|sichuan peppercorn", 170931, { each: 0.05 }],

  // oils, acids and sauces
  ["oil|vegetable oil|canola oil|neutral oil|peanut oil|sunflower oil|grapeseed oil|avocado oil|coconut oil|chili oil", 172336],
  ["olive oil|extra virgin olive oil", 171413],
  ["sesame oil|toasted sesame oil", 171016],
  ["duck fat|bacon fat|bacon grease|beef tallow|schmaltz", 171401],
  ["vinegar|white vinegar|rice vinegar|rice wine vinegar|white wine vinegar|red wine vinegar|sherry vinegar|malt vinegar|champagne vinegar|black vinegar", 172237],
  ["balsamic|balsamic vinegar|balsamic glaze", 172241],
  ["soy sauce|tamari|coconut aminos|shoyu|light soy sauce|dark soy sauce", 174277],
  ["mayonnaise|mayo|aioli|japanese mayonnaise|kewpie", 171009],
  ["ketchup|catsup|tomato ketchup", 168556],
  ["mustard|dijon mustard|dijon|yellow mustard|whole grain mustard|english mustard", 172234],
  ["salsa|pico de gallo|salsa verde|enchilada sauce", 174524, { jar: 450, can: 283 }],
  ["barbecue sauce|bbq sauce", 174523, {}, "1 cup"],
  ["teriyaki sauce", 171167],
  ["oyster sauce", 174529],
  ["hoisin|hoisin sauce", 172886],
  ["sriracha|gochujang|chili paste|chili garlic sauce|sambal oelek|harissa|sweet chili sauce|curry paste|red curry paste|green curry paste", 171186],
  ["hot sauce|buffalo sauce|tabasco", 174527],
  ["fish sauce", 174531],
  ["worcestershire|worcestershire sauce", 171610],
  ["miso|miso paste|white miso|red miso", 172442],
  ["pesto|basil pesto", 171579, { jar: 190 }],
  ["mirin|sweet rice wine", 169070],
  ["wine|white wine|dry white wine|marsala", 174837],
  ["red wine|dry red wine|port", 173190],
  ["sherry|dry sherry|shaoxing wine|chinese cooking wine|rice wine|cooking wine|sake", 167723],
  ["beer|lager|stout|ale", 168746, { each: 356, can: 356, bottle: 356 }],
  ["broth|stock|chicken broth|chicken stock|bone broth|dashi|vegetable broth|vegetable stock|beef broth|beef stock", 174536, { can: 411, carton: 946 }],
  ["bouillon|bouillon cube|bouillon powder|stock cube|stock concentrate|stock powder", 171538, { each: 4, cube: 4 }],
  ["coconut milk|full fat coconut milk|canned coconut milk", 170173, { each: 400, can: 400, tin: 400 }],
  ["coconut cream", 170173, { each: 400, can: 400, tin: 400 }],
  ["shredded coconut|coconut flake|desiccated coconut", 168586],
  ["nori|seaweed|nori sheet", 168457, { each: 3, sheet: 3 }, 80],

  // baking
  ["sugar|white sugar|granulated sugar|caster sugar|superfine sugar", 169655, { each: 4 }],
  ["brown sugar|palm sugar|coconut sugar|dark brown sugar|light brown sugar", 168833, {}, "packed"],
  ["powdered sugar|icing sugar|confectioners sugar", 169655, {}, 120],
  ["honey|agave|agave nectar|agave syrup|hot honey", 169640],
  ["maple syrup|syrup|molasses|golden syrup", 169661, {}, "1 cup"],
  ["cocoa|cocoa powder", 169593],
  ["chocolate|dark chocolate|chocolate chip|semisweet chocolate", 167976, { bar: 100 }, "chips"],
  ["vanilla|vanilla extract", 173471],
  ["baking powder", 172803],
  ["baking soda|bicarbonate of soda", 175040],
  ["yeast|active dry yeast|instant yeast|dry yeast", 175043, { packet: 7.2, package: 7.2, sachet: 7.2, each: 7.2 }],
];

const loadFoods = (dataDir) => {
  const read = (marker, list) => {
    const file = fs.readdirSync(dataDir).find((name) => name.includes(marker) && name.endsWith(".json"));
    if (!file) throw new Error(`No ${marker} JSON in ${dataDir}`);
    return JSON.parse(fs.readFileSync(path.join(dataDir, file), "utf8"))[list];
  };
  return new Map(read("sr_legacy_food", "SRLegacyFoods").map((food) => [food.fdcId, food]));
};

const round = (value) => Math.round(value * 10) / 10;

const nutrition = (food, share) => {
  const amount = (number) =>
    food.foodNutrients.find(
      ({ nutrient }) => nutrient?.number === number && (number !== "208" || nutrient.unitName === "kcal"),
    )?.amount;
  const [kcal, protein, carbs, fat] = ["208", "203", "205", "204"].map(amount);
  if ([kcal, protein, carbs, fat].includes(undefined)) throw new Error(`No full nutrition on ${food.description}`);
  return { kcal: Math.round(kcal * share), protein: round(protein * share), carbs: round(carbs * share), fat: round(fat * share) };
};

//* grams of the portion whose label, such as "1 large" or "1 cup chopped", holds the text
const portion = (food, text) => {
  const labels = (food.foodPortions ?? []).map((entry) => ({
    label: `${entry.amount} ${entry.modifier || entry.measureUnit?.name || ""}`.toLowerCase(),
    grams: entry.gramWeight / entry.amount,
  }));
  return labels.find(({ label }) => label.includes(text))?.grams;
};

const gramsPerCup = (food, cup) => {
  if (typeof cup === "number") return cup;
  const cups = (food.foodPortions ?? []).filter((entry) => /\bcup\b/i.test(`${entry.modifier} ${entry.measureUnit?.name}`));
  if (cup) {
    const grams = portion({ foodPortions: cups }, cup);
    if (!grams) throw new Error(`No "${cup}" cup on ${food.description}`);
    return round(grams);
  }
  const whole = cups.find((entry) => entry.amount === 1) ?? cups[0];
  if (whole) return round(whole.gramWeight / whole.amount);
  const spoons = [["tbsp", TABLESPOONS], ["tablespoon", TABLESPOONS], ["tsp", TEASPOONS], ["1 fl oz", FLUID_OUNCES]];
  const spoon = spoons.map(([unit, count]) => (portion(food, unit) ?? 0) * count).find((grams) => grams > 0);
  return spoon ? round(spoon) : null;
};

const dataDir = process.argv[2];
if (!dataDir) {
  console.error("Usage: node scripts/build-food-nutrition.mjs <folder with the SR Legacy JSON>");
  process.exit(2);
}

const usda = loadFoods(dataDir);
const seen = new Set();
const foods = FOODS.map(([names, id, pieces = {}, cup, share = 1]) => {
  const food = usda.get(id);
  if (!food) throw new Error(`FDC ID ${id} for "${names}" isn't in SR Legacy`);
  const list = names.split("|");
  for (const name of list) {
    if (seen.has(name)) throw new Error(`"${name}" is listed twice`);
    seen.add(name);
  }
  const weights = Object.entries(pieces).map(([word, size]) => {
    const grams = typeof size === "number" ? size : portion(food, size);
    if (!grams) throw new Error(`No "${size}" portion on ${food.description}`);
    return [word, round(grams) || grams];
  });
  return {
    names: list,
    per100g: nutrition(food, share),
    gramsPerCup: gramsPerCup(food, cup),
    gramsPerPiece: Object.fromEntries(weights),
    source: `USDA FoodData Central SR Legacy, FDC ID ${id}`,
  };
});

const lines = foods.map((food) => `    ${JSON.stringify(food)}`).join(",\n");
fs.writeFileSync(OUTPUT_PATH, `{\n  "version": 1,\n  "foods": [\n${lines}\n  ]\n}\n`, "utf8");
console.log(`Wrote ${foods.length} foods, ${foods.filter((food) => food.gramsPerCup === null).length} without a cup weight`);
console.log(foods.filter((food) => food.gramsPerCup === null).map((food) => food.names[0]).join(", "));
