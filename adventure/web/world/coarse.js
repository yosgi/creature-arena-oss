// The ground of a map as one pixel per tile, in the middle colours of its terrain: the small map in
// the corner, and what is seen where the real ground is not painted yet.
import { art, landOf } from './catalog.js'
import { L as LAYER } from '../terrain.js'

// Colour of a tile. Buildings are roof red; things placed by map_detail.py (palms, benches, crystals)
// a darker green, to tell them apart.
function colour({ map, model }, x, y, swatch) {
  if (!model?.pal) return swatch()
  switch (map.rows[y]?.[x]) {
    case '~': return swatch('shallow')
    case '+': return swatch('wood')
    case '=': return swatch(model.pal.path)
    case 'T': return swatch('forest')
    case 'R': return swatch('cliff')
    case '#': return map.buildings.some(([i, j]) => Math.abs(i - x) < 4 && y <= j && y > j - 3) ? '#884837' : swatch('forest')
    case 'V': return '#2f4a63'
    default: return model.member[LAYER.SHORE][y * model.W + x] ? swatch('shore') : swatch('ground')
  }
}
// Whether this place lies on the sand beside the water or two steps from it, also in a region that is
// green everywhere else.
export const sandAt = ({ model }, x, y) => !!model?.pal && [0, -1, 1, -2, 2].some(d =>
  [[x + d, y], [x, y + d]].some(([i, j]) => i >= 0 && i < model.W && !!model.member[LAYER.SHORE]?.[j * model.W + i]))
export function coarse(R) {
  if (R.coarse) return R.coarse
  // A dozen colours for some 3000 tiles; working one out takes longer than drawing it.
  const { rows } = R.map, known = new Map(), swatch = name => { if (!R.model?.pal) return landOf(R.z); if (!known.has(name)) known.set(name, R.model.pal.swatch(name)); return known.get(name) }
  return R.coarse = art.bake(rows[0].length, rows.length, () => rows.forEach((row, y) => { for (let x = 0; x < row.length; x++) art.rect(x, y, 1, 1, colour(R, x, y, swatch)) }))
}
