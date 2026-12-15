# Claudia Cooks

Claudia Cooks is a native macOS recipe builder that turns ingredient selections and free-form prompts into printable recipe PDFs **on device**. There is no cloud API for generation: recipes are produced by **harnessed local inference** with Gemma 4 26B through [TurboFieldfare](https://github.com/drumih/turbo-fieldfare), then laid out into PDF pages that update in the preview pane as the model streams its response.

## What “harnessed local inference” means here

The app does not treat the language model as an open-ended chat endpoint. It wraps the model in a narrow, recipe-specific pipeline:

1. **Model lifecycle** — Gemma 4 26B-A4B is the built-in model. `TurboFieldfareModelStore` downloads about 14.3 GB once into a `.gturbo` folder, with pause and resume. A bundled TurboFieldfare helper keeps the shared core in about 2 GB of RAM and streams the routed experts for each token from the SSD, so the model runs on an 8 GB Mac. Custom Hugging Face repositories added in Settings load through MLX and a shared `MLXModelCache`.

2. **Constrained generation** — `MLXClient` opens a `ChatSession` with a fixed system prompt (home-cook tone, pantry-staple rules, JSON-only output) and conservative sampling (`temperature` 0.1, capped token budget). Thinking/reasoning modes are disabled so tokens go straight into structured recipe content.

3. **Structured output contract** — The model must return a single JSON object with `title`, `summary`, `ingredients`, `steps`, and `tips`. `GeneratedRecipe+Decoding` tolerates incomplete streams: it repairs truncated JSON, strips markdown fences and thinking tags, and extracts fields from partial text so the UI can render before generation finishes.

4. **Availability gating** — `RecipeGenerationService` checks that weights are present locally (`HubClient` snapshot, `localFilesOnly`) before running inference. Until then, the PDF preview shows the user’s selections and setup guidance instead of calling the model.

Inference runs entirely on the Mac; selections and prompts never leave the machine for generation.

## Real-time PDF generation

PDF is both the **export format** and the **live canvas**. The preview is not a separate SwiftUI mock-up of the final document—it is a `PDFDocument` built with `PDFPageWriter` (AppKit + PDFKit) and displayed through `PDFRecipePreview` / `InteractivePDFView`.

## UI architecture (high level)

| Layer | Role |
|--------|------|
| **Views** (`FrameworkDetailView`, `IngredientBentoGrid`, `StackedPaperPreview`) | Split builder: pick framework and ingredients on the left, PDF “paper” on the right. |
| **View models** (`RecipeBuilderViewModel`, `MLXSetupViewModel`) | Debounced generation, streaming PDF updates, model download UX. |
| **Services** | `RecipeGenerationService` → `MLXClient`; `RecipePDFRenderer` + `PDFPageWriter`; `RecipeLibraryStore` for saved recipes. |
| **MLX** | Configuration, model cache, tokenizer and model preferences for custom models. |

The app entry point is `ClaudiasCookingApp` → `ContentView`: framework picker, then a navigation stack into the builder for the chosen cooking framework (Handhelds, Bowls, Soups, Sautés, Braises, or Bakes).

## Models and dependencies

- **Built-in model:** Gemma 4 26B-A4B through TurboFieldfare, on any Apple Silicon Mac with 8 GB of RAM
- **Custom models:** MLX-compatible Hugging Face repositories added in Settings
- **Swift packages:** `TurboFieldfareKit` (in `Packages/`), `MLXLLM`, `MLXLMCommon` (via `mlx-swift-lm`), Hugging Face Hub for downloads
- **Ingredient icons:** from [Game Icons](https://game-icons.net) by Lorc, Delapouite, Sbed, Caro Asercion, Rihlsul, Skoll, SeregaCthtuf and other contributors, under [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/), resized to a 24 point canvas in `Assets.xcassets/FoodIcons`
- **Interface icons:** the Bold style of [Solar](https://github.com/480-Design/Solar-Icon-Set) by 480 Design, with the Outline magnifying glass, under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), in `Assets.xcassets/SolarIcons`, and its fire glyph on the placeholder app icon
- **Ingredient facts:** nutrition and cup weights from [USDA FoodData Central](https://fdc.nal.usda.gov/) SR Legacy and Foundation Foods, and refrigerated storage times from [USDA FoodKeeper](https://www.fsis.usda.gov/food-safety/safe-food-handling-and-preparation/food-safety-basics/foodkeeper-app), bundled offline in `claudia-cooks/Resources/IngredientFacts.json`

## Roadmap

- **Qwen3.6-35B-A3B through TurboFieldfare.** Port Alibaba's 35B mixture-of-experts model (about 3B parameters active per token) to TurboFieldfare's SSD expert streaming, so a second built-in model runs on an 8 GB Mac. The port needs Metal kernels for the Qwen attention, router and expert layers, a `.gturbo` repack of the weights, and the Qwen tokenizer and chat template. A built-in model has to match Gemma 4 26B's recipe quality on that 8 GB Mac.

## Building

Open `claudia-cooks.xcodeproj` in Xcode, resolve Swift package dependencies (`mlx-swift-lm`), and run the **claudia-cooks** target on macOS. On first use, download Gemma 4 26B from the in-app setup sheet; after weights are local, edits to ingredients or prompts trigger debounced generation and live PDF updates.
