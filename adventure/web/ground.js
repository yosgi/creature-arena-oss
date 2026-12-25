// The ground of a region in pixels: the terrain (terrain.js) and what a map file paints over it itself
// (its part `pixels`). Runs in terrain_worker.js, and in the page when there is no worker.
import { renderChunk } from './terrain.js'
import { all } from './maps/index.js'

const PIXELS = all('pixels')

// Like renderChunk; look.decals names the paintings and carries their drawings.
export function groundChunk(model, look, x, y, w, h) {
  const chunk = renderChunk(model, x, y, w, h)
  for (const [name, , , , , drawing] of look.decals || []) PIXELS[name]?.(chunk, x, y, drawing, model)
  return chunk
}
