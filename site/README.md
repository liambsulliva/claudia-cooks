# Claudia Cooks site

The Astro site for Claudia Cooks, served from `/claudia-cooks` on GitHub Pages.

```sh
npm ci
npm run dev
npm test
npm run build
```

- Page copy is in `src/content/home.ts`. Links, requirements and download sizes are in `src/data/site.ts`.
- `src/lib/amounts.ts` rounds and scales amounts by the same rules as the app's `RecipeUnitConverter` and `RecipeServingsScaler`.
- `.github/workflows/site.yml` tests, builds and deploys the site when a push to `main` changes this folder.
