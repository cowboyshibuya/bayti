import { defineConfig } from "astro/config";

export default defineConfig({
  site: "https://bayti.cowboyshibuya.workers.dev",
  i18n: { locales: ["en", "fr"], defaultLocale: "en" },
  build: { inlineStylesheets: "always" },
  devToolbar: { enabled: false },
});
