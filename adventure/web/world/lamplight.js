// Which lamps throw their warm edge on people and creatures outdoors (lit_by.js). Rooms bring their
// own list (rooms.lampsNow). The lights are the same that lighting.js paints on the ground, so the
// edge and the pool of light always agree; lanterns that people carry light nobody's side.
import { lampAt, moodAt, blank } from '../daylight.js'

const colors = new Map(), mood = blank(), list = [], now = { lamps: list, dark: 0, gain: 1.35 }
const rgb = hex => {
  if (!colors.has(hex)) colors.set(hex, [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16)))
  return colors.get(hex)
}
/* light: what fx.lighting gets (minutes, sky, rain, look, fixed …); lights: the ones that are not fixed.
   Null by day and where the region lights itself. The answer is only good for this picture. */
export function lampsOutside(light, lights, view) {
  if (light.own || light.indoor || light.look?.roof) return null
  moodAt(light.minutes, mood, light)
  now.dark = Math.max(0, Math.min(1, (1 - (mood.land[0] * .3 + mood.land[1] * .5 + mood.land[2] * .2)) * 2.1))
  if (now.dark < .05) return null
  list.length = 0
  for (const group of [light.fixed, lights]) for (const L of group) {
    const r = L.r || 32
    if (L.hand || L.x < view.x - r || L.x > view.x + view.w + r || L.y < view.y - r || L.y > view.y + view.h + r) continue
    const on = (L.strength ?? 1) * (group === light.fixed || L.post ? Math.max(lampAt(L.x, L.y, light.minutes), light.sky?.k || 0) : 1)
    // The light hangs above the ground on which people stand.
    if (on > .05) list.push({ x: L.x, y: L.y + 14, r: r * 1.15, color: rgb(L.color || '#ffb947'), power: on })
  }
  return list.length ? now : null
}
