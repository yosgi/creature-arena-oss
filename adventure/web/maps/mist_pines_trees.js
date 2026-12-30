// The trees of the Mist Pines: planted pines with straight, bare, red-brown trunks and a flat crown high up, so
// that one sees between them. In the planted rows every tree stands exactly on its cell and its crown is narrow:
// the lanes stay open, and whoever stands behind a trunk is hidden. Pure code: also used by tests in node.
import { grove } from './grove.js'
import { Pix, K, clamp, hash3, bayer } from './pix.js'

const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const TOP = '#c27a48', FOOT = '#7f5c48', GREENS = ['#6f9a48', '#5f8f4a', '#86a84c', '#5b8a55'], NEEDLE = { shift: 6, sat: .02, dark: .08 }

// Bark in plates: grey-brown at the foot, orange in the light further up.
function trunk(p, h, w, s) {
  for (let y = 0; y < h; y++) {
    const k = y / h, half = (w * (1 - k * .42) + (y < 4 ? (4 - y) * .8 : 0)) / 2, warm = clamp((k - .16) * 3.2, 0, 1)
    for (let x = -Math.ceil(half); x <= half; x++) {
      if (Math.abs(x) > half) continue
      const R = K(h2(x >> 1, y >> 3, s) < warm ? TOP : FOOT), u = x / half
      const plate = (y + (x > 0 ? 3 : 0) + Math.floor(h2(x >> 2, y >> 3, s) * 3)) % 7 === 0 ? 1 : 0
      p.set(x, -y, R[clamp(Math.round(3.4 - u * 1.5 - plate - (h2(x, y >> 1, s + 3) < .14 ? 1 : 0)), 0, 5)])
    }
  }
}
// A flat cushion of needles: light on its upper side, dark and ragged below.
function cushion(p, cx, cy, rx, ry, hex, s) {
  const R = K(hex, NEEDLE)
  for (let y = -Math.ceil(ry); y <= ry * .8; y++) for (let x = -Math.ceil(rx) - 2; x <= rx + 2; x++) {
    const rag = 1 + (h2((cx + x) >> 1, s, 2) - .5) * .3, u = x / rx, v = y / (ry * (y > 0 ? .8 * rag : rag)), d = u * u + v * v
    if (d > 1 || d > .78 && h2(cx + x, (cy + y) >> 1, s + 1) < .4) continue
    // Needles stand in tufts of three pixels.
    const tuft = h2((cx + x + (y >> 1)) >> 1, (cy + y) >> 1, s + 5) - .5
    p.set(cx + x, cy + y, R[clamp(Math.round(2.75 - v * 1.7 - u * .75 + tuft * 1.5 + (bayer(cx + x & 1023, cy + y & 1023) - .5) * .5), 0, 5)])
  }
}
// h: height, bare: share of the trunk without branches, w: half width of the crown, which is widest near its top
// like an umbrella; a few loose cushions hang below it on orange branches.
export function pine(p, { h, bare, w, hex, s, thick = 6, stubs = 3 }) {
  trunk(p, h * .92, thick, s)
  for (let k = 0; k < stubs; k++) { const y = -h * bare * (.45 + k * .17), d = (k + s) % 2 ? 1 : -1; p.line(d * 2, y, d * (5 + h2(k, s, 4) * 5), y - 2, FOOT, 2) }
  const low = -h * bare, high = h * (1 - bare), side = s % 2 ? 1 : -1
  const at = [[side * .74, .1, .42, .13], [-side * .66, .27, .5, .15], [side * .5, .42, .56, .17], [-side * .52, .56, .58, .19], [side * .42, .7, .6, .2], [-side * .3, .8, .62, .19], [side * .08, .9, .56, .15]]
  for (const [x, k, a, b] of at) { const y = low - high * k; p.line(0, y + high * .13, x * w * .8, y + 2, TOP, 2, 2) }
  at.forEach(([x, k, a, b], n) => cushion(p, x * w + (h2(n, 1, s) - .5) * 4, low - high * k + (h2(n, 2, s) - .5) * 3, a * w, b * high, hex, s + n * 5))
}
// A young pine, still green down to the ground, its tips lighter than the rest.
function young(p, { h, w, hex, s }) {
  p.post(-1, -5, 3, 5, FOOT)
  const tiers = Math.round(h / 8)
  for (let t = 0; t < tiers; t++) { const k = 1 - t / tiers, y = -5 - t * (h - 8) / tiers; cushion(p, (h2(t, 1, s) - .5) * 2, y - 2, w * k + 2.5, 5.4, hex, s + t) }
  p.line(0, -h, 0, -h + 5, '#bccf78', 4)
}
// Bilberries: low, round, with a few blue dots.
function berries(p, { w, h, s }) {
  p.leaves([[-w * .5, -h * .4, h * .5], [w * .45, -h * .36, h * .46], [0, -h * .55, h * .52]], '#7d9a4e', s)
  for (let k = 0; k < 7; k++) p.ball(-w * .7 + h2(k, s, 2) * w * 1.4, -h * (.2 + h2(k, s, 3) * .55), 1.3, 1.3, '#4a5a9c', { lo: 3 })
}
// A clean stump with a pale top, a cone lying on it.
function stump(p, { s }) {
  p.post(-8, -9, 16, 9, FOOT, .2); p.ball(0, -10, 8.4, 4, '#dcb27e', { flat: .85, lo: 3 }); p.ball(0, -10, 4.4, 2, '#c08f5c', { flat: .9 }); p.ball(0, -10, 1.6, 1, FOOT, { flat: .8 })
  if (s % 2) { p.ball(3, -13, 2.4, 3, '#8a5a3a', { noise: .8 }); p.ball(3, -15, 1.4, 1.4, '#a87248') }
}

// [low 0 | middle 1 | tall 2 | gap 3 | rare 4 | planted 5, how far beside its cell, paint].
const V = [
  [2, [-4, -2], { pine: { h: 118, bare: .52, w: 21, hex: GREENS[0], s: 1 } }],
  [2, [5, 1], { pine: { h: 108, bare: .5, w: 23, hex: GREENS[1], s: 2, thick: 7 } }],
  [2, [2, -4], { pine: { h: 124, bare: .56, w: 19, hex: GREENS[3], s: 3 } }],
  [2, [-5, 3], { pine: { h: 101, bare: .48, w: 22, hex: GREENS[2], s: 4 } }],
  [2, [4, 0], { pine: { h: 114, bare: .54, w: 24, hex: GREENS[1], s: 5, thick: 7 } }],
  [2, [-1, -1], { pine: { h: 97, bare: .5, w: 20, hex: GREENS[0], s: 6 } }],
  // Old ones with a broad, dark crown, slim ones that stretch for the light, and pale ones on poor ground.
  [2, [3, -3], { pine: { h: 121, bare: .46, w: 32, hex: '#4c7a4a', s: 23, thick: 9 } }],
  [2, [-6, 1], { pine: { h: 111, bare: .5, w: 29, hex: '#56834a', s: 24, thick: 8 } }],
  [2, [1, 3], { pine: { h: 86, bare: .46, w: 14, hex: '#a3b45c', s: 25, thick: 4, stubs: 2 } }],
  [2, [-2, -4], { pine: { h: 102, bare: .64, w: 13, hex: '#7f9f50', s: 26, thick: 4, stubs: 4 } }],
  [2, [5, 2], { pine: { h: 82, bare: .4, w: 25, hex: '#96aa4e', s: 27, thick: 7 } }],
  [1, [2, 0], { pine: { h: 49, bare: .3, w: 11, hex: '#a0b35a', s: 28, thick: 4, stubs: 1 } }],
  [1, [-5, 1], { pine: { h: 62, bare: .34, w: 20, hex: '#527f4c', s: 29, thick: 6, stubs: 1 } }],
  [1, [-3, 2], { pine: { h: 66, bare: .38, w: 16, hex: GREENS[2], s: 7, thick: 5, stubs: 1 } }],
  [1, [4, -1], { pine: { h: 58, bare: .32, w: 15, hex: GREENS[3], s: 8, thick: 5, stubs: 1 } }],
  [1, [0, 1], { pine: { h: 72, bare: .42, w: 15, hex: GREENS[0], s: 9, thick: 5, stubs: 2 } }],
  [0, [-3, 1], { young: { h: 31, w: 12, hex: '#8fb056', s: 10 } }],
  [0, [4, -1], { young: { h: 25, w: 11, hex: '#84a955', s: 11 } }],
  [0, [0, 2], { berries: { w: 16, h: 17, s: 12 } }],
  [0, [2, 0], { young: { h: 36, w: 13, hex: '#7aa24e', s: 13 } }],
  [3, [-2, 0], { young: { h: 38, w: 14, hex: '#7da550', s: 14 } }],
  [3, [3, 1], { berries: { w: 17, h: 19, s: 15 } }],
  [3, [0, -2], { stump: { s: 16 } }],
  [3, [-3, 1], { stump: { s: 17 } }],
  [4, [0, 0], { pine: { h: 126, bare: .62, w: 17, hex: GREENS[2], s: 18 } }],
  [4, [3, 0], { pine: { h: 90, bare: .44, w: 26, hex: '#93ae50', s: 19, thick: 8 } }],
  [5, [0, 0], { pine: { h: 110, bare: .58, w: 17, hex: GREENS[0], s: 20, stubs: 2 } }],
  [5, [0, 0], { pine: { h: 114, bare: .59, w: 17, hex: GREENS[3], s: 21, stubs: 2 } }],
  [5, [0, 0], { pine: { h: 106, bare: .58, w: 18, hex: GREENS[2], s: 22, stubs: 2 } }],
]
const PAINT = { pine, young, berries, stump }, SHADE = [13, 13, 15, 14, 15, 13]
export const count = V.length
export function paint(n) {
  const [size, [dx, dy], what] = V[n], p = new Pix(144, 140, 72 + dx, 128 + dy), [name, o] = Object.entries(what)[0]
  PAINT[name](p, o); p.edge(.42).shadow(2, 0, SHADE[size], 4)
  p.ax = 72; p.ay = 128  // the picture hangs on its cell, the tree stands beside it
  return p
}
// Which tree stands where: grove.js, except in the planted rows, where trees stand free on all sides.
const kinds = Object.fromEntries(['low', 'middle', 'tall', 'gap', 'rare', 'planted'].map((name, q) => [name, V.flatMap(([size], n) => size === q ? [n] : [])]))
const wood = grove({ ...kinds, thin: .3, close: true })
const PLANTED = [4, 5, 16, 21]
const alone = (rows, i, j) => i >= PLANTED[0] && j >= PLANTED[1] && i <= PLANTED[2] && j <= PLANTED[3] && [[1, 0], [-1, 0], [0, 1], [0, -1]].filter(([a, b]) => rows[j + b]?.[i + a] !== 'T').length > 2
// The brook has to be seen as one: what stands right below the water stays low. And at the rim of the open ground
// the wood is thin here and there, with young trees and stumps instead of the next trunk.
const maps = new WeakMap()
export function pick(rows, i, j) {
  if (!maps.has(rows)) maps.set(rows, new Map())
  const kept = maps.get(rows), key = j * 64 + i
  if (!kept.has(key)) kept.set(key, choose(rows, i, j))
  return kept.get(key)
}
function choose(rows, i, j) {
  const n = h2(i, j, 9), from = list => list[Math.floor(n * list.length)], is = (x, y, what) => what.includes(rows[y]?.[x] || 'T')
  if (alone(rows, i, j)) return from(kinds.planted)
  // Nothing tall stands right before a thing, or one would not see it.
  const thing = d => [-1, 0, 1].some(a => is(i + a, j - d, '#'))
  const sign = i > 31 && i < 38 && j > 39 && j < 44 // the way to the south
  if (sign || thing(1) || thing(2)) return from(kinds.low)
  const water = d => [-1, 0, 1].some(a => is(i + a, j - d, '~+'))
  if (water(1) || water(2)) return from(kinds.low)
  if (water(3) || water(4)) return from(kinds.middle)
  const rim = [[1, 0], [-1, 0], [0, 1], [1, 1], [-1, 1]].some(([a, b]) => is(i + a, j + b, '.,='))
  if (rim && h2(i, j, 10) < .22) return from(kinds.gap)
  return wood(rows, i, j)
}
export default { count, paint, pick }
