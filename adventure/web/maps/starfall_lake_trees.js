// The wood around Starfall Lake: blue firs of every age, pale larches and birches that let the light in, and where
// the wood is thin bilberries, heather, stumps and silver trunks that the wind has laid down. One cell has one
// picture, as everywhere, but it stands a little beside its cell, so that no row shows. Pure code, no page.
import { Pix, K, clamp, hash3, CREAM } from './pix.js'
import { grove } from './grove.js'

const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const BARK = '#7a5f4e', SILVER = '#a9a59b', FIR = ['#2f6b62', '#3a7a68', '#2b5c66', '#4b8a6b'], LARCH = ['#8fae5a', '#a5b768'], BIRCH = '#93b862', MOSS = '#83a966'

// A fir: boughs in tiers that hang a little, each side of its own length; light from the left. air: holes in the crown.
function fir(p, { h, w, hex, s, lean = 0, foot = 5, air = 0 }) {
  const R = K(hex), at = y => lean * (-y / h) ** 1.5, tiers = Math.max(3, Math.round((h - foot) / 9.5)), high = (h - foot) / tiers
  for (let y = 0; y > -h * .8; y--) for (let x = -2; x <= 2; x++) if (y > -foot - 9 || air && Math.abs(x) < 2) p.set(at(y) + x, y, K(BARK)[x < -1 ? 4 : x < 1 ? 3 : 1])
  for (let t = 0; t < tiers; t++) {
    const low = -foot - t * high, k = 1 - t / tiers, top = low - high * 1.8
    const half = [0, 1].map(d => (w * k ** .9 + 1.5) * (.78 + h2(t, s * 7 + d, 2) * .44))
    for (let y = Math.floor(top); y <= low + 4; y++) {
      const f = clamp((y - top) / (low - top), 0, 1.1)
      for (let x = -Math.ceil(half[0]); x <= half[1]; x++) {
        const u = Math.abs(x) / half[x < 0 ? 0 : 1]
        // Every bough ends in a tip of its own.
        if (u > f ** .85 || y < -h || y > low + 3 * u + ((x + t * 3 + 64) % 5 < 2 ? 1.6 : -1) - (1 - u) * 1.2) continue
        if (air && u > .3 && h2(x + (y >> 1) >> 2, y >> 1, s + 9) < air * u) continue
        p.set(at(y) + x, y, R[clamp(Math.round(2.6 - x / half[1] * 1.25 - (f > .85 ? 1.4 : 0) + (f < .45 ? .7 : 0) + (h2(x, y >> 1, s) - .5) * 1.3), 0, 5)])
      }
    }
  }
  for (let y = -h - 3; y < -h + 3; y++) p.set(at(-h), y, R[3])
}
// A birch: a white trunk with dark marks, its crown in loose bunches with sky between them.
function birch(p, { h, s, lean = 0, twin }) {
  const at = y => lean * (-y / h) ** 1.4
  for (const [off, high, slant] of twin ? [[-3, h, -7], [4, h * .84, 8]] : [[0, h, 0]]) {
    for (let y = 0; y > -high * .86; y--) { const q = 2.6 - -y / high * 1.5; for (let x = -q; x <= q; x++) p.set(off + at(y) + slant * -y / high + x, y, h2(y >> 1, x > 0 ? 1 : 2, s + off) < .2 ? K(BARK)[1] : K(CREAM)[clamp(Math.round(4 - x), 1, 5)]) }
    // Bunches that hang into each other; the lowest leave gaps where the bark shows.
    const bunch = []
    for (let k = 0; k < 8; k++) { const y = -high * (.42 + k * .075), d = k === 7 ? 0 : k % 2 ? 1 : -1, l = (h2(k, s, 3) * 4 + 8) * (1.2 - k * .1), x = off + at(y) + slant * -y / high; if (d) p.line(x, y + 3, x + d * l * .8, y - 3, BARK, 2); bunch.push([x + d * l, y - 4, 10.5 - k * .55]) }
    p.leaves(bunch, BIRCH, s)
  }
}
const bush = (p, { w, h, hex, s, dots, n = 10 }) => {
  p.leaves([[-w * .55, -h * .38, h * .44], [w * .5, -h * .36, h * .42], [0, -h * .58, h * .5], [-w * .1, -h * .25, h * .36]], hex, s)
  if (dots) for (let k = 0; k < n; k++) p.ball(-w * .75 + h2(k, s, 2) * w * 1.5, -h * (.15 + h2(k, s, 3) * .7), 1.3, 1.3, dots, { lo: 3 })
}
// Laid down by the wind long ago: bleached, with its roots still in the air.
function trunk(p, { flip, s }) {
  const d = flip ? -1 : 1
  for (let k = 0; k < 7; k++) { const a = -1.7 + k * .5; p.line(-25 * d, -8, (-25 - Math.cos(a) * 9) * d, -8 + Math.sin(a) * 11, BARK, 2 + k % 2, 2) }
  for (let x = -25; x <= 27; x++) { const q = 5.6 - (x + 25) / 52 * 3, y = -7 + x * .05; for (let j = -q; j <= q; j++) p.set(x * d, y + j, (j < -q * .4 && h2(x >> 2, 3, s) < .4 ? K(MOSS) : K(SILVER))[clamp(Math.round(3.4 - j / q * 1.7 - (h2(x >> 3, j + 9 >> 1, s) < .22 ? 1 : 0)), 0, 5)]) }
  for (const [x, l] of [[-6, 11], [6, 8], [15, 6]]) p.line(x * d, -10, (x + 4) * d, -10 - l, SILVER, 3, 2)
}
function stump(p, { s }) {
  for (let y = -11; y <= 1; y++) { const q = 7 + (y > -3 ? (y + 3) * .9 : 0); for (let x = -q; x <= q; x++) p.set(x, y, K(BARK)[clamp(Math.round(3 - x / q * 1.4 - (h2(x >> 1, 2, s) < .25 ? 1 : 0)), 0, 5)]) }
  p.ball(0, -11, 7, 3, '#cdb28c', { flat: .75 }); p.ball(0, -11, 3.6, 1.5, '#a98a64', { flat: .8 }); p.ball(-6, -1, 5, 3, MOSS); bush(p, { w: 7, h: 9, hex: '#5f8f5e', s })
}
function seedlings(p, { s }) {
  for (const [x, y, h] of [[-13, -2, 21], [3, 1, 27], [15, -3, 17]]) {
    const q = new Pix(40, 40, 20, 36)
    fir(q, { h, w: h * .34, hex: FIR[3], s: s + h, foot: 2 })
    for (let j = 0; j < 40; j++) for (let i = 0; i < 40; i++) { const o = (j * 40 + i) * 4; if (q.data[o + 3]) p.set(x + i - 20, y + j - 36, [q.data[o], q.data[o + 1], q.data[o + 2]]) }
  }
}

// [low 0 | middle 1 | tall 2 | thin wood 3 | light trees 4, how far beside its cell, what, how].
const V = [
  [2, [-5, -2], fir, { h: 96, w: 21, hex: FIR[0], s: 1 }],
  [2, [4, 3], fir, { h: 80, w: 20, hex: FIR[1], s: 2, lean: 2 }],
  [2, [1, -5], fir, { h: 110, w: 23, hex: FIR[2], s: 3 }],
  [2, [6, -1], fir, { h: 88, w: 16, hex: FIR[1], s: 4, lean: -3 }],
  [2, [-3, 4], fir, { h: 72, w: 22, hex: FIR[0], s: 5 }],
  [2, [3, 1], fir, { h: 102, w: 18, hex: FIR[2], s: 6, foot: 13 }],
  [4, [-4, 0], fir, { h: 92, w: 19, hex: LARCH[0], s: 7, air: .3, foot: 12 }],
  [4, [5, -3], fir, { h: 78, w: 17, hex: LARCH[1], s: 8, air: .34, lean: 3, foot: 9 }],
  [4, [0, 2], birch, { h: 84, s: 9, lean: 5 }],
  [4, [-3, -1], birch, { h: 74, s: 10, twin: true }],
  [1, [-5, 1], fir, { h: 56, w: 17, hex: FIR[3], s: 11 }],
  [1, [5, -3], fir, { h: 48, w: 14, hex: FIR[1], s: 12 }],
  [1, [2, 3], fir, { h: 62, w: 16, hex: FIR[0], s: 13, lean: -2 }],
  [1, [-2, -2], fir, { h: 52, w: 14, hex: LARCH[0], s: 14, air: .28 }],
  [0, [-3, 1], bush, { w: 16, h: 18, hex: '#4f8a62', s: 15, dots: '#5a6fb8' }],
  [0, [4, -2], seedlings, { s: 16 }],
  [0, [0, 2], bush, { w: 18, h: 14, hex: '#6f9a62', s: 17, dots: '#c77fa8', n: 18 }],
  [0, [-4, -1], fir, { h: 33, w: 12, hex: FIR[3], s: 18, foot: 3 }],
  [0, [3, 2], bush, { w: 14, h: 22, hex: '#3f7c66', s: 19 }],
  [3, [0, 0], trunk, { s: 20 }],
  [3, [2, -2], trunk, { s: 21, flip: true }],
  [3, [-4, 1], stump, { s: 22 }],
  [3, [3, 0], bush, { w: 17, h: 12, hex: '#6f9a62', s: 23, dots: '#c77fa8', n: 22 }],
  [3, [-2, 2], bush, { w: 15, h: 13, hex: '#4f8a62', s: 24, dots: '#5a6fb8', n: 14 }],
  [3, [5, -1], seedlings, { s: 25 }],
]
const SHADE = [16, 13, 17, 19, 14], of = (size, but) => V.flatMap(([q, , draw], n) => q === size && draw !== but ? [n] : [])
export const count = V.length
export function paint(n) {
  const [size, [dx, dy], draw, how] = V[n], p = new Pix(144, 140, 72 + dx, 128 + dy)
  draw(p, how); p.edge(.4).shadow(2, 0, SHADE[size], 5)
  p.ax = 72; p.ay = 128  // the picture hangs on its cell, the tree stands beside it
  return p
}

// Light trees stand scattered; the wood is thinner than elsewhere, so that the lake is never far.
export const pick = grove({
  low: of(0), middle: of(1), tall: of(2), gap: of(3), rare: of(4), soft: of(3, trunk), logs: of(3).filter(n => !of(3, trunk).includes(n)), thin: .42, close: true,
})
export default { count, paint, pick }
