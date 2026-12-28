// What the whole field picture shares: the field's table from info.json, the drawing tools, sprite
// names (set once by initWorld) and the particles.
import { createFx } from '../fx.js'

// Particles, light, rain, dust and the bob while walking. Quality follows the device and drops to
// low when frames are slow.
export const fx=createFx({seed:1})
// index is the field's table from info.json, art the drawing tools given to initWorld, tile the size of a tile
// in pixels, ids the sprite of each creature by name, battleSizes how large the battle draws each form.
export let index, art, tile, battleSizes = {}
export const ids = {}
export function setCatalog(data, tools) {
  art = tools
  index = data.field
  tile = index.tile
  for (const key of Object.keys(index.forms)) ids[key] = 'wild_' + key
  data.partners.forEach((p,i) => ids[p.id] = i)
  ids.marill = 'marill'
  battleSizes = data.battleSizes || {}
}
// Looks of outdoor regions come from the server (index.looks).
export const look = z => index?.looks?.[z] || {}
export const landOf = z => look(z).land || '#9cc76e'
export const clamp = (x, a, b) => Math.max(a, Math.min(b, x))
