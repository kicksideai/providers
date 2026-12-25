// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { resolve } from 'node:path'
import vue from '@vitejs/plugin-vue'
import { wippyComponentPlugin } from '@wippy-fe/vite-plugin'
import { defineConfig } from 'vite'
import { proxyExternals, wcRuntimeChunk } from '../../wc-build'

export default defineConfig(({ mode }) => ({
  plugins: [vue(), wippyComponentPlugin({ required: true, lazyEntries: ['connect'] })],
  define: mode === 'production' || mode === 'development' ? { 'process.env.NODE_ENV': JSON.stringify(mode) } : {},
  build: {
    target: 'esnext',
    emptyOutDir: true,
    lib: {
      entry: { connect: resolve(__dirname, 'src/connect.ts') },
      formats: ['es'],
    },
    rollupOptions: {
      preserveEntrySignatures: 'strict',
      external: proxyExternals,
      output: {
        entryFileNames: '[name].js',
        chunkFileNames: '[name]-[hash].js',
        assetFileNames: '[name]-[hash][extname]',
        manualChunks: wcRuntimeChunk,
      },
    },
    sourcemap: false,
  },
}))
