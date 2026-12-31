import vue from '@vitejs/plugin-vue'
import { fileURLToPath } from 'node:url'
import { defineConfig } from 'vitest/config'

const controlPlane = fileURLToPath(new URL('./nibble-cp', import.meta.url))

export default defineConfig({
  plugins: [vue()],
  resolve: { alias: { '@': controlPlane, '@nibble-cp': controlPlane } },
  test: { include: ['**/*.test.ts', '../themes/*/__tests__/**/*.test.ts'] },
})
