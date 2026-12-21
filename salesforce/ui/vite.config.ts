// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { resolve } from 'node:path'
import vue from '@vitejs/plugin-vue'
import { wippyComponentPlugin } from '@wippy-fe/vite-plugin'
import { defineConfig } from 'vite'
import { hostExternals, wcRuntimeChunk } from '../../wc-build'

const entries = { setup: resolve(__dirname, 'src/setup.ts') }

export default defineConfig({
  plugins: [vue(), wippyComponentPlugin({ required: true, lazyEntries: ['setup'] })],
  define: {
    'process.env.NODE_ENV': JSON.stringify('production'),
    'process.env': '{}',
  },
  esbuild: { supported: { 'template-literal': false } },
  build: {
    target: 'esnext',
    emptyOutDir: true,
    lib: { entry: entries, name: 'KicksideSalesforce', formats: ['es'] },
    rollupOptions: {
      preserveEntrySignatures: 'strict',
      input: entries,
      external: hostExternals,
      output: {
        manualChunks: wcRuntimeChunk,
        entryFileNames: '[name].js',
        chunkFileNames: '[name]-[hash].js',
        assetFileNames: '[name]-[hash][extname]',
      },
    },
    sourcemap: true,
  },
})
