// The painted picture of every building on a map, for whoever stands behind it (reveal.js). The huts of
// Shipwreck Bay change with its story, so bay.js hands over their picture itself.
import * as detail from '../map_detail.js'
import { art } from './catalog.js'
import * as townArt from '../town_art.js'
import { schoolPicture } from '../school.js'

// [picture, left, top, width, height] around the ground point of a building or tree, or null while
// it is not painted yet. R: its region; n: the number in the key of its sprite (world/props.js).
export function coverOf(R, kind, n) {
  if (kind === 'school') return schoolPicture()
  if (detail.house(kind)) { const p = detail.houseSprite(kind); return p && [p.canvas, -p.ax, -p.ay, p.w, p.h] }
  if (townArt.TOWN_KINDS.has(kind)) return townArt.townPicture(art, kind)
  const p = R.props.get(kind + '-' + R.z + '-' + n)
  return p ? [p, -72, -128, 144, 140] : null
}
