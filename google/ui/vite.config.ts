import { resolve } from "node:path";
import vue from "@vitejs/plugin-vue";
import { wippyComponentPlugin } from "@wippy-fe/vite-plugin";
import { defineConfig } from "vite";
import { proxyExternals, wcRuntimeChunk } from "../../wc-build";

export default defineConfig(({ mode }) => ({
  plugins: [
    vue({
      template: {
        compilerOptions: { isCustomElement: (tag) => tag.startsWith("wc-") },
      },
    }),
    wippyComponentPlugin(),
  ],
  define: {
    "process.env": JSON.stringify({ NODE_ENV: mode }),
  },
  build: {
    target: "esnext",
    emptyOutDir: true,
    lib: {
      entry: {
        google_picker: resolve(__dirname, "src/google_picker.ts"),
        drive_folder_picker: resolve(__dirname, "src/drive_folder_picker.ts"),
      },
      name: "KicksideGoogle",
      formats: ["es"],
    },
    rollupOptions: {
      preserveEntrySignatures: "strict",
      input: {
        google_picker: resolve(__dirname, "src/google_picker.ts"),
        drive_folder_picker: resolve(__dirname, "src/drive_folder_picker.ts"),
      },
      external: proxyExternals,
      output: {
        manualChunks: wcRuntimeChunk,
        entryFileNames: "[name].js",
        chunkFileNames: "[name]-[hash].js",
        assetFileNames: "[name]-[hash][extname]",
      },
    },
    sourcemap: true,
  },
}));
