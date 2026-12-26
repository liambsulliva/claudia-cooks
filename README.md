# Claudia Cooks

Claudia Cooks is a native macOS recipe builder that turns ingredient selections and free-form prompts into recipes you can edit on the page, all **on device**. There is no cloud API for generation. Gemma 4 26B writes each recipe on your Mac through [TurboFieldfare](https://github.com/drumih/turbo-fieldfare), the text streams onto the paper as the model writes it, and the app saves the result as a markdown file.

## What “harnessed local inference” means here

The app does not treat the language model as an open-ended chat endpoint. It wraps the model in a narrow, recipe-specific pipeline:

1. **Model lifecycle.** Gemma 4 26B-A4B is the built-in model. `TurboFieldfareModelStore` downloads about 14.3 GB once into a `.gturbo` folder, with pause and resume. A bundled TurboFieldfare helper keeps the shared core in about 2 GB of RAM and streams the routed experts for each token from the SSD, so the model runs on an 8 GB Mac. Custom Hugging Face repositories added in Settings load through MLX and a shared `MLXModelCache`.

2. **Constrained generation.** `TurboFieldfareBackend` sends the built-in model one request with a fixed system prompt (home-cook tone, selected ingredients plus pantry staples), a temperature of 0.65 and a cap of 900 tokens. `MLXClient` runs custom models through a `ChatSession` in separate passes for the title, ingredients and steps, at a temperature of 0.1 with thinking turned off.

3. **Structured output contract.** The built-in model writes short marked lines (`T:` title, `S:` summary, `I:` ingredients, `P:` steps, `K:` tips, `X:` optional sections, `N:` nutrition), which `RecipeLineFormatParser` reads while they stream. Custom models return JSON, and `GeneratedRecipe+Decoding` repairs truncated objects and strips markdown fences and thinking tags. Both paths drop Timing sections and tables from generated recipes.

4. **Availability gating.** `RecipeGenerationService` checks that the model's files are on the Mac before it runs inference. Until they are, the builder shows a message that links to the model setup sheet.

## The recipe paper

The preview is an editable page. `RecipeMarkdownRenderer` turns a recipe into markdown, `RecipeMarkdownDocument` draws it as HTML in a web view, and what you type goes back into the markdown file in the app's `RecipeLibrary` folder.

- **Typing.** You can edit the recipe in place and format the text under the title with the buttons below the paper. The title is its own plain line, so Return moves to the text below it.
- **Undo and redo.** ⌘Z and ⇧⌘Z step through typing, reviewed AI edits, servings changes and unit switches.
- **Switching recipes.** ⌘1 to ⌘9 open the first nine recipes in the sidebar, and holding ⌘ shows each one's number.
- **Chips.** Times, temperatures and amounts become borderless chips, also while you type. Clicking one opens a modal with its conversions, and a time also gets a countdown timer. Once you close the modal, a running timer moves to a tag above the paper, where you can pause or dismiss it.
- **Servings and units.** The servings picker at the paper's top left rescales the recipe, and the toggle at the top right switches it between metric and US units.
- **Ingredients and nutrition.** Each ingredient has an icon that opens its details, and a recipe with nutrition gets a ring chart of its estimated calories, protein, carbs and fat per serving. The numbers update when you accept an AI edit to the ingredients or servings, unless you typed them yourself.
- **Cost.** The tag button in the prompt dock turns on price estimates, which are off at first. The paper then shows what the recipe uses, what its whole packages cost to buy, and the cost per serving, all in US average prices. The sidebar shows the used cost of each recipe, and an ingredient's details show its unit price. Ingredients with no known price are counted under the total, and a recipe with prices for under 75% of its ingredients shows no total. Costs are never saved in the recipe file.
- **AI edits.** Once there is a recipe, the prompt field takes changes to it, and you accept or reject each one on the paper. When a change adds or drops an ingredient the picker lists, your picked ingredients change with it, and rejecting the change puts them back. Bold, italic and struck-through text stays on the lines the change leaves alone.
- **MyFitnessPal.** The MyFitnessPal icon under the sidebar turns the recipe's ingredients into weights and plain food names for its recipe importer, such as "454 g chicken breast, raw". You check the list, and Claudia Cooks copies it and opens your MyFitnessPal recipes in the browser, ready to paste. The app signs in to nothing and uploads nothing, so only what you paste leaves the Mac.

## Importing recipes

Drop a PDF, a Markdown file or a photo on the window, or use File > Import (⇧⌘I). Each file becomes one recipe, and several photos dropped together join up when one is a further page of the photo before it.

- **Reading.** `RecipeFileReader` takes the text out of the file, with Apple's Vision for photos and scanned pages. The active model copies that text into a recipe through `RecipeImporter`, and every model gets the same prompt. A Markdown file this app saved goes in without the model.
- **Checking.** `RecipeImportCheck` compares each line with the words in the file. A fix the file backs up goes in, and anything else waits on the paper as a change to accept or reject, including ingredients and steps the file leaves out. The sidebar shows how many are left, and the saved recipe leaves them out until you accept them.
- **The original.** The library keeps a copy of the file until you delete the recipe, and Show original opens it beside the recipe.
- **Framework.** The model picks one, and a click on its name at the top of the paper changes it.
- **Language.** An import keeps the file's language, and a button above the paper translates a recipe into the language chosen in Settings.

## UI architecture (high level)

| Layer | Role |
|--------|------|
| **Views** (`FrameworkDetailView`, `IngredientBentoGrid`, `MiseEnPlaceDock`, `StackedPaperPreview`) | Saved recipes in the sidebar, ingredients on the left, the paper on the right and the prompt dock along the bottom. An ingredient you type under Custom stays in the picker for later recipes until you click its X. `IngredientGraphView` shows which ingredients your recipes share. |
| **View models** (`RecipeSessionController`, `RecipeBuilderViewModel`, `MLXSetupViewModel`) | One builder per recipe, so a recipe keeps generating while you open another, plus the model download. |
| **Services** | `RecipeGenerationService` → `TurboFieldfareBackend` or `MLXClient`; `RecipeMarkdownRenderer` for the page text; `RecipeLibraryStore` for saved recipes. |
| **MLX** | Configuration, model cache, tokenizer and model preferences for custom models. |

The app entry point is `ClaudiasCookingApp` → `ContentView`: it opens your first saved recipe. With no recipes, at launch or after you delete the last one, you start by picking a cooking framework (Handhelds, Bowls, Soups, Sautés, Braises, or Bakes).

## Models and dependencies

- **Built-in model:** Gemma 4 26B-A4B through TurboFieldfare, on any Apple Silicon Mac with 8 GB of RAM
- **Custom models:** MLX-compatible Hugging Face repositories added in Settings
- **Swift packages:** `TurboFieldfareKit` (in `Packages/`), `MLXLLM` and `MLXLMCommon` (via `mlx-swift-lm`), `HuggingFace` (via `swift-huggingface`) for custom model downloads, and `Tokenizers` (via `swift-transformers`)
- **Ingredient icons:** from [Game Icons](https://game-icons.net) by Lorc, Delapouite, Sbed, Caro Asercion, Rihlsul, Skoll, SeregaCthtuf and other contributors, under [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/), resized to a 24 point canvas in `Assets.xcassets/FoodIcons`
- **Interface icons:** the Bold style of [Solar](https://github.com/480-Design/Solar-Icon-Set) by 480 Design, with the Outline magnifying glass, under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), in `Assets.xcassets/SolarIcons`
- **MyFitnessPal icon:** a trademark of MyFitnessPal, Inc., which isn't affiliated with this app, in `Assets.xcassets/BrandIcons`
- **Ingredient facts:** nutrition and cup weights from [USDA FoodData Central](https://fdc.nal.usda.gov/) SR Legacy and Foundation Foods, and refrigerated storage times from [USDA FoodKeeper](https://catalog.data.gov/dataset/fsis-foodkeeper-data), bundled offline in `claudia-cooks/Resources/IngredientFacts.json`
- **Nutrition data:** the weights and macros of more foods from the same USDA sets, in `food-data/FoodNutrition.json`
- **Price data:** [BLS average prices](https://www.bls.gov/cpi/factsheets/average-prices.htm), [USDA ERS fruit and vegetable prices](https://www.ers.usda.gov/data-products/fruit-and-vegetable-prices) and [USDA Purchase to Plate](https://www.ers.usda.gov/data-products/purchase-to-plate), with the older USDA prices raised by food-at-home inflation, in `food-data/FoodPrices.json`

## Roadmap

- **Qwen3.6-35B-A3B through TurboFieldfare.** Port Alibaba's 35B mixture-of-experts model (about 3B parameters active per token) to TurboFieldfare's SSD expert streaming, so a second built-in model runs on an 8 GB Mac. The port needs Metal kernels for the Qwen attention, router and expert layers, a `.gturbo` repack of the weights, and the Qwen tokenizer and chat template. A built-in model has to match Gemma 4 26B's recipe quality on that 8 GB Mac.

## Installing

Download the zip from the [latest release](https://github.com/liambsulliva/claudia-cooks/releases/latest), unzip it and move Claudia Cooks to Applications. Apple hasn't notarized the app, so macOS won't open it the first time. Open it once, then go to System Settings › Privacy & Security and click Open Anyway. You need an Apple Silicon Mac with macOS 26.4 or later.

## Building

Open `claudia-cooks.xcodeproj` in Xcode on macOS 26.4 or later, let it resolve the Swift packages, and run the **claudia-cooks** target. On first use, download Gemma 4 26B from the in-app setup sheet, then pick ingredients or type a prompt and press Generate (⌘↩). The same sheet offers the nutrition and price data, which Settings › General can also download, update or remove. Custom models also start a new recipe on their own when the ingredients change.

Run `scripts/run-text-suite.sh` for the text tests, or any script in `test/` on its own.

## Releasing

`scripts/release.sh` archives the app for Apple Silicon, signs it on this Mac and writes a zip with its checksum to `build/release`. Pass `--developer-id` to sign it with a Developer ID and have Apple notarize it instead, so it opens without the step under Installing. That needs a paid Apple Developer account, a Developer ID Application certificate in the keychain and a notary login saved once with `xcrun notarytool store-credentials claudia-cooks`.

### Nutrition and price data

The app downloads both files from the `food-data` release on GitHub instead of carrying them. `scripts/build-food-nutrition.mjs` and `scripts/build-food-prices.mjs` write them to `food-data/`, and `scripts/release-food-data.sh --publish` uploads them with a list of their checksums. Without `--publish` it only writes the files to `build/food-data`.

## License

Claudia Cooks is under the [Don't Be a Dick Public License](LICENSE.md). `Packages/TurboFieldfareKit` keeps its own [Apache 2.0 license](Packages/TurboFieldfareKit/LICENSE).
