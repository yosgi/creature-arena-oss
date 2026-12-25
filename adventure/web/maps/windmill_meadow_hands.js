// Windmill Meadow: what people do with their hands at the things of the map (`work` in the map's PLAY).
// E, x, y (feet), s (seconds since the press), side, row: see working() in map_detail.js. What is held or
// thrown is drawn with the thing itself in windmill_meadow_live.js, from the places given here.
import { crank, push, show } from '../gestures.js'
import { clamp } from './pix.js'
import { T } from './windmill_meadow_art.js'

const way = face => face < 4 ? -1 : 1, smooth = k => k * k * (3 - 2 * k)
const world = (g, x, y) => g.hands.map(h => h && [h[0] + x, h[1] + y])
// Whoever used a thing last: where the feet are, which way they look and for how long; null once they left.
export function worker(row) {
  const by = row?.by?.reduce((p, q) => q[1] < p[1] ? q : p)
  return by ? { x: row.x * T + 12 + by[2], y: (row.y + 1) * T + 12 + by[3], face: by[4], side: by[5] } : null
}
// ---- Times, in seconds after the press ----
export const TOSS = .55, TIED = 1.05, PULLED = 2.35
// How far the wheel of the sluice has turned, and how far the rope is pulled down.
export const wheel = ago => smooth(clamp(ago / 1.6, 0, 1)) * 9
export const pulling = ago => ago < PULLED ? smooth(clamp(ago / .5, 0, 1)) * 10 + (ago > .6 ? Math.sin(ago * 5) * 1.2 : 0) : 10 * clamp(1 - (ago - PULLED) * 6, 0, 1)
// The hand with something for the scarecrow: up in front of the chest, a swing back, and off it goes.
export const tossing = s => s < .3 ? [10, -8 - s * 8] : s < TOSS ? [10 - Math.sin((s - .3) / .25 * Math.PI) * 3 + (s - .3) * 10, -10 - (s - .3) * 18] : [12.5, -14.5]
// Down into the barrel, and up with a pinwheel.
export const picking = s => [11, s < .25 ? -12 - s * 8 : -14 - clamp((s - .25) / .3, 0, 1) * 5]

// Hand in hand with the green scarecrow: where its mitten is, in pixels from its foot. It comes down to whoever stands
// there and goes up and down with their hand. at: what the hands below were asked last, by side.
const at = {}, SHAKEN = 2.4, down = s => Math.round(clamp(Math.min(s / .3, (SHAKEN - .15 - s) / .3), 0, 1) * 4) / 4
const beat = s => s > .3 && s < SHAKEN - .45 ? Math.round(Math.sin((s - .3) * 12) * 3) : 0
export const shaken = (way, t) => {
  const q = at[way], s = q && t - q.t < .2 ? q.s : 0, k = down(s)
  return [way * Math.round(30 - 5 * k), Math.round(-39 + 27 * k) + beat(s)]
}

const both = ([dx, dy], d) => ({ hands: [[d * dx, dy], [d * (dx - 1), dy + 3]] })
export const hands = {
  // At both the second one stands behind the first, with the hands on their back.
  mead_sluice: (E, x, y, s, side) => ({ hands: world(side ? push(6, .2 + .2 * Math.sin(wheel(s))) : crank(6, 11, -15, wheel(s), 3), x, y) }),
  mead_rope: (E, x, y, s, side) => {
    const p = pulling(s), hold = s < PULLED, lean = hold ? -p * .3 : 0
    if (side) return { lean: [lean * 1.3, 0], hands: world(push(6, 0), x + lean * 1.3, y) }
    return { lean: [lean, 0], hands: hold ? [[x + 10, y - 21 + p], [x + 10, y - Math.min(24, 26 - p)]] : [[x + 10, y - 15], [x + 9, y - 10]] }
  },
  mead_crow: (E, x, y, s, side, row) => { const d = way(worker(row)?.face ?? 6), done = s > TOSS + .3; return done ? { hands: [[x + d * 8, y - 8], null] } : { hands: world(both(tossing(s), d), x, y) } },
  mead_pins: (E, x, y, s, side, row) => { const d = side ? -1 : 1, [dx, dy] = picking(s); return { hands: s < TOSS + .25 ? [[x + d * dx, y + dy], s < TOSS ? [x + d * 9, y - 9] : null] : [[x + d * 8, y - 8], null] } },
  mead_green: (E, x, y, s, side) => {
    const d = side ? -1 : 1, k = down(s)
    at[-d] = { s, t: E.t }
    return { hands: [k < .5 ? null : [x + d * 12, y - 13 + beat(s)], null] }
  },
  // Arms round the straw, the twine twice about it, and over to the others.
  mead_sheaf: (E, x, y, s, side) => {
    const d = side ? -1 : 1, up = s > TIED ? 3 : 0, a = s < TIED ? Math.sin(s * 13) * 2 : 0
    return { hands: [[x + d * 11, y - 10 - up + a], [x + d * 10, y - 6 - up - a]] }
  },
}
// In the hands of somebody on a seat, see seated() in map_detail.js: the string of the kite, on the outer side.
export const held = { mead_kite: (p, t) => show(p.x > 216 ? 1 : -1, t).hands }
