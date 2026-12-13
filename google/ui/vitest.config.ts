// SPDX-License-Identifier: MPL-2.0
import vue from "@vitejs/plugin-vue";
import { defineConfig } from "vitest/config";

export default defineConfig({
  plugins: [vue()],
  test: {
    environment: "happy-dom",
    server: { deps: { inline: [/@wippy-fe\/webcomponent-/] } },
  },
});
