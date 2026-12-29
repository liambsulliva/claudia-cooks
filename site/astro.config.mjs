import { defineConfig } from "astro/config";
import svelte from "@astrojs/svelte";
import tailwindcss from "@tailwindcss/vite";

export default defineConfig({
  site: "https://claudia.liambsullivan.com",
  integrations: [svelte()],
  vite: { plugins: [tailwindcss()] },
});
