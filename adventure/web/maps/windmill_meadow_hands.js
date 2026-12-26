// Windmill Meadow: what people do with their hands at the things of the map (`work` in the map's PLAY).
// E, x, y (feet), s (seconds since the press), side, row: see working() in map_detail.js. What is held or
// thrown is drawn with the thing itself in windmill_meadow_live.js, from the places given here.
import { show } from '../gestures.js'
import { clamp } from './pix.js'
import { T } from './windmill_meadow_art.js'

const smooth = k => k * k * (3 - 2 * k)
// Whoever used a thing last: where the feet are, which way they look and for how long; null once they left.
export function worker(row) {
  const by = row?.by?.reduce((p, q) => q[1] < p[1] ? q : p)
  return by ? { x: row.x * T + 12 + by[2], y: (row.y + 1) * T + 12 + by[3], face: by[4], side: by[5] } : null
}
// ---- Times, in seconds after the press ----
export const TOSS = .3, TIED = 1.05, PULLED = 2.35
// How far the wheel of the sluice has turned, and how far the rope is pulled down.
export const wheel = ago => smooth(clamp(ago / 1.6, 0, 1)) * 9
export const pulling = ago => ago < PULLED ? smooth(clamp(ago / .5, 0, 1)) * 10 + (ago > .6 ? Math.sin(ago * 5) * 1.2 : 0) : 10 * clamp(1 - (ago - PULLED) * 6, 0, 1)
// Nothing is drawn into the hands: a small hop at the thing, and the thing answers.
const hop = (E, x, y, s) => ({ lean: [0, -Math.round(Math.sin(clamp(s / .36, 0, 1) * Math.PI) * 5)], hands: [null, null] })
export const hands = {
  mead_sluice: hop, mead_rope: hop, mead_crow: hop, mead_champion: hop, mead_pins: hop,
  // Arms round the straw, the twine twice about it, and over to the others.
  mead_sheaf: (E, x, y, s, side) => {
    const d = side ? -1 : 1, up = s > TIED ? 3 : 0, a = s < TIED ? Math.sin(s * 13) * 2 : 0
    return { hands: [[x + d * 11, y - 10 - up + a], [x + d * 10, y - 6 - up - a]] }
  },
}
// In the hands of somebody on a seat, see seated() in map_detail.js: the string of the kite, on the outer side.
export const held = { mead_kite: (p, t) => show(p.x > 216 ? 1 : -1, t).hands }
