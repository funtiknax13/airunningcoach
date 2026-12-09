// Public HTML is copied by Vite rather than processed as an entry point. Give
// its map bundles content hashes too, so nginx/browser caches cannot pin old JS.
import { createHash } from 'node:crypto'
import { readFile, rename, writeFile } from 'node:fs/promises'

const dist = new URL('../../frontend-v2-dist/', import.meta.url)
const replacements = []
for (const ext of ['js', 'css']) {
  const file = new URL(`map-assets/maps.${ext}`, dist)
  const content = await readFile(file)
  const hash = createHash('sha256').update(content).digest('hex').slice(0, 12)
  const name = `maps-${hash}.${ext}`
  await rename(file, new URL(`map-assets/${name}`, dist))
  replacements.push([`/map-assets/maps.${ext}`, `/map-assets/${name}`])
}
for (const tool of ['analiz-gpx-fit', 'generator-marshrutov']) {
  const file = new URL(`tools/${tool}/index.html`, dist)
  let html = await readFile(file, 'utf8')
  for (const [from, to] of replacements) html = html.replaceAll(from, to)
  await writeFile(file, html)
}
