// Static tools and Vue share the exact same map implementation. Bundle the
// static tools' script locally (including MapLibre's worker), not from a CDN.
import { build } from 'vite'
import { fileURLToPath } from 'node:url'

await build({
  configFile: false,
  publicDir: false,
  build: {
    outDir: fileURLToPath(new URL('../public/map-assets', import.meta.url)),
    emptyOutDir: true,
    lib: {
      entry: fileURLToPath(new URL('../src/maps/core.ts', import.meta.url)),
      name: 'RunningMaps',
      formats: ['iife'],
      fileName: () => 'maps.js',
      cssFileName: 'maps',
    },
  },
})
