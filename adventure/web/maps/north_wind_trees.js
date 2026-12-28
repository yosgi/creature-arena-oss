// The wood on North Wind Mountain: firs bent under the snow, young ones that only look out of it, a few bare larches.
// One cell has one picture, but it stands a little beside its cell, so that no row shows. Pure code, no page.
import { Pix, K, clamp, hash3 } from './pix.js'
import { grove } from './grove.js'

const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const BARK = '#6d5a55', FIR = ['#3d6a70', '#477a78', '#35606c', '#4f8480'], WHITE = K('#dfeaf2', { dark: .07, light: .035 }), BLUE = K('#a9c0d6', { dark: .06, light: .05 })

// Boughs in tiers, each with a cushion of snow: white on the left, blue on the right, the green only below its edge.
function fir(p, { h, w, hex, s, lean = 0, foot = 6, load = .62 }) {
  const R = K(hex), at = y => lean * (-y / h) ** 1.5, tiers = Math.max(3, Math.round((h - foot) / 13)), high = (h - foot) / tiers
  for (let y = 0; y > -foot - 9; y--) for (let x = -2; x <= 2; x++) p.set(at(y) + x, y, K(BARK)[x < -1 ? 4 : x < 1 ? 3 : 1])
  for (let t = 0; t < tiers; t++) {
    const low = -foot - t * high, k = 1 - t / tiers, top = low - high * 1.7
    const half = [0, 1].map(d => (w * k ** .85 + 2) * (.8 + h2(t, s * 7 + d, 2) * .4))
    for (let y = Math.floor(top); y <= low + 5; y++) {
      const f = clamp((y - top) / (low - top), 0, 1.15)
      for (let x = -Math.ceil(half[0]); x <= half[1]; x++) {
        const u = Math.abs(x) / half[x < 0 ? 0 : 1]
        if (u > f ** .8 || y < -h || y > low + 4 * u - (1 - u) * 1.5 + ((x + t * 3 + 64) % 5 < 2 ? 1.5 : -1)) continue
        const side = x / half[1], cover = load + .2 * Math.sin(x * .7 + t * 2 + s) - (h2(x >> 1, t, s + 3) < .2 ? .25 : 0) + (x < 0 ? .06 : -.06)
        if (f < cover + .28 && f > .1 || f <= .1) p.set(at(y) + x, y, side > .28 ? BLUE[clamp(Math.round(4 - side * 1.6 - (f > cover + .1 ? 1 : 0)), 1, 5)] : WHITE[clamp(Math.round(4.2 - side - (f > cover + .12 ? 1.4 : 0)), 1, 5)])
        else p.set(at(y) + x, y, R[clamp(Math.round(2.4 - side * 1.2 - (f > .95 ? .8 : 0) + (h2(x, y >> 1, s) - .5) * 1.4), 0, 5)])
      }
    }
  }
  for (let y = -h - 4; y < -h + 4; y++) for (let x = -1; x <= 1; x++) if (y > -h - 1 || !x) p.set(at(-h) + x, y, WHITE[x > 0 ? 2 : 5])
}
// A larch in winter: only its branches, each with a line of snow.
function larch(p, { h, s, lean = 0 }) {
  const at = y => lean * (-y / h) ** 1.4
  for (let y = 0; y > -h; y--) { const q = 2.7 + y / h * 2.2; for (let x = -q; x <= q; x++) p.set(at(y) + x, y, K(BARK)[clamp(Math.round(3 - x), 1, 4)]) }
  for (let k = 0; k < 12; k++) {
    const y = -h * (.24 + k * .06), d = k % 2 ? 1 : -1, l = (15 - k * .95) * (.8 + h2(k, s, 3) * .5), x = at(y)
    p.line(x, y, x + d * l, y - 4 - k * .3, BARK, d < 0 ? 3 : 2, 2); p.line(x + d * 2, y - 2, x + d * l * .92, y - 5.5 - k * .3, '#dfeaf2', d < 0 ? 5 : 3)
    p.line(x + d * l * .55, y - 3, x + d * l * .8, y + 2, BARK, 2)
  }
}
function mound(p, x, y, rx, ry) {
  for (let j = -Math.ceil(ry); j <= 1; j++) for (let i = -Math.ceil(rx); i <= rx; i++) { const u = i / rx, v = j / ry; if (u * u + v * v > 1) continue; p.set(x + i, y + j, u > .35 ? BLUE[clamp(Math.round(4.6 - u * 1.6), 2, 5)] : WHITE[clamp(Math.round(3.6 - u - v * .8), 2, 5)]) }
}
const young = (p, { s }) => [[-12, -3, 24, 9], [6, 1, 31, 11], [17, -4, 17, 7]].forEach(([x, y, h, w], n) => {
  const q = new Pix(50, 50, 25, 45)
  fir(q, { h, w, hex: FIR[n % 4], s: s + n, foot: 2, load: .7 })
  for (let j = 0; j < 50; j++) for (let i = 0; i < 50; i++) { const o = (j * 50 + i) * 4; if (q.data[o + 3]) p.set(x + i - 25, y + j - 45, [q.data[o], q.data[o + 1], q.data[o + 2]]) }
  mound(p, x, y + 1, w * .8, 4)
})
function stump(p, { s }) {
  for (let y = -10; y <= 1; y++) for (let x = -7; x <= 7; x++) p.set(x, y, K(BARK)[clamp(Math.round(3 - x / 5 - (h2(x >> 1, 2, s) < .25 ? 1 : 0)), 0, 5)])
  mound(p, 0, -8, 9, 7); mound(p, -9, 1, 8, 4)
}
function trunk(p, { flip, s }) {
  const d = flip ? -1 : 1
  for (let x = -24; x <= 26; x++) { const q = 5.4 - (x + 24) / 50 * 2.6; for (let j = -q; j <= q; j++) p.set(x * d, -5 + j, K(BARK)[clamp(Math.round(3 - j / q * 1.4 - (h2(x >> 3, j + 9 >> 1, s) < .22 ? 1 : 0)), 0, 5)]) }
  for (let k = 0; k < 6; k++) { const a = -1.6 + k * .55; p.line(-23 * d, -6, (-23 - Math.cos(a) * 8) * d, -6 + Math.sin(a) * 9, BARK, 2, 2) }
  mound(p, -6 * d, -8, 15, 5); mound(p, 14 * d, -6, 10, 4); mound(p, -20 * d, 1, 9, 3)
}

// [low 0 | middle 1 | tall 2 | gap 3 | rare 4, how far beside its cell, what, how]
const V = [
  [2, [-5, -2], fir, { h: 90, w: 25, hex: FIR[0], s: 1 }],
  [2, [4, 3], fir, { h: 76, w: 24, hex: FIR[1], s: 2, lean: 3 }],
  [2, [1, -5], fir, { h: 104, w: 27, hex: FIR[2], s: 3 }],
  [2, [6, -1], fir, { h: 84, w: 20, hex: FIR[1], s: 4, lean: -4, load: .52 }],
  [2, [-3, 4], fir, { h: 70, w: 26, hex: FIR[0], s: 5, load: .72 }],
  [4, [0, 1], larch, { h: 78, s: 6, lean: 4 }],
  [4, [-3, -2], larch, { h: 66, s: 7, lean: -5 }],
  [1, [-5, 1], fir, { h: 54, w: 20, hex: FIR[3], s: 8 }],
  [1, [5, -3], fir, { h: 47, w: 17, hex: FIR[1], s: 9, load: .7 }],
  [1, [2, 3], fir, { h: 60, w: 19, hex: FIR[0], s: 10, lean: -2 }],
  [0, [2, -1], young, { s: 11 }],
  [0, [-3, 1], fir, { h: 34, w: 14, hex: FIR[3], s: 12, foot: 3, load: .74 }],
  [0, [3, 0], fir, { h: 28, w: 13, hex: FIR[0], s: 13, foot: 2, load: .8 }],
  [3, [0, 0], trunk, { s: 14 }],
  [3, [-4, 1], stump, { s: 15 }],
  [3, [3, -1], young, { s: 20 }],
]
const SHADE = [15, 16, 19, 18, 12], of = (size, but) => V.flatMap(([q, , draw], n) => q === size && draw !== but ? [n] : [])
export const count = V.length
export function paint(n) {
  const [size, [dx, dy], draw, how] = V[n], p = new Pix(144, 140, 72 + dx, 128 + dy)
  draw(p, how); p.edge(.5).shadow(2, 0, SHADE[size], 5)
  p.ax = 72; p.ay = 128  // the picture hangs on its cell, the tree stands beside it
  return p
}
export const pick = grove({ low: of(0), middle: of(1), tall: of(2), gap: of(3), rare: of(4), soft: of(3, trunk), logs: of(3).filter(n => !of(3, trunk).includes(n)), thin: .3, close: true })
export default { count, paint, pick }
