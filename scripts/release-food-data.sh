#!/bin/sh
# lists the nutrition and price files that the app downloads, and publishes them as the food-data release on GitHub
# usage: scripts/release-food-data.sh            writes the files and their list to build/food-data and publishes nothing
#        scripts/release-food-data.sh --publish  uploads them too, which needs a signed-in gh
# run it after either build script in this folder has changed its file in food-data
set -eu
cd "$(dirname "$0")/.."
out=build/food-data
mkdir -p "$out"
cp food-data/FoodNutrition.json food-data/FoodPrices.json "$out/"
node -e '
const { createHash } = require("node:crypto"), { readFileSync, writeFileSync } = require("node:fs");
const files = [["nutrition", "FoodNutrition.json"], ["prices", "FoodPrices.json"]].map(([set, name]) => {
  const data = readFileSync(`${process.argv[1]}/${name}`);
  const { version, foods } = JSON.parse(data);
  if (version !== 1 || !foods.length) throw new Error(`${name} is not a version 1 food file`);
  return { set, name, sha256: createHash("sha256").update(data).digest("hex") };
});
writeFileSync(`${process.argv[1]}/food-data.json`, JSON.stringify({ version: 1, files }, null, 2) + "\n");
' "$out"
cat "$out/food-data.json"

[ "${1:-}" = --publish ] || exit 0
# the list goes up last, so it never names a file that isn't there yet
gh release view food-data >/dev/null 2>&1 || gh release create food-data --latest=false --title "Food data" \
    --notes "Nutrition and price files that Claudia Cooks downloads."
gh release upload food-data "$out/FoodNutrition.json" "$out/FoodPrices.json" --clobber
gh release upload food-data "$out/food-data.json" --clobber
