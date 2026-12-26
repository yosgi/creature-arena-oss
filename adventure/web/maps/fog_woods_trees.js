// The trees of the Misty Woods. One cell, one picture, as everywhere, but no two neighbours alike:
// old spruces, slim ones, crooked pines, dead trunks, alders, and low things where the wood is thin.
// Every picture stands a little beside its cell, so that the rows of the map do not show. Which cell
// gets which is worked out once per map. Pure code: also used by tests in node.
import { Pix, K, clamp, hash3 } from './pix.js'

const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const BARK = '#6d5c50', GREYBARK = '#8b8a80', MOSS = '#7da263', FERN = '#6da267'
const NEEDLE = ['#3a6a5c', '#2f5a58', '#48755c', '#3b6168', '#5a7f5e']

// A spruce: ragged tiers of different depth, each side for itself. slim: how narrow, bare: how much of the
// lower trunk is free, thin: holes in the crown.
function spruce(p, { h, w, hex, s, lean = 0, bare = 0, thin = 0 }) {
  const R = K(hex), foot = -Math.round(5 + bare * h), at = y => lean * (-y / h) ** 1.6
  for (let y = 0; y > foot - 8; y--) for (let i = -2; i <= 2; i++) p.set(at(y) + i, y, K(BARK)[i < -1 ? 4 : i < 1 ? 3 : 1])
  if (bare) for (let k = 0; k < 5; k++) { const y = -4 - k * bare * h / 5, d = k % 2 ? 1 : -1, l = 4 + h2(k, s, 4) * 7; p.line(at(y), y, at(y) + d * l, y + 2, BARK, 2) }
  const tiers = Math.round((h + foot) / 11), high = (h + foot) / tiers
  for (let t = 0; t < tiers; t++) {
    const down = foot - t * high, k = 1 - t / tiers, top = down - high * 1.7
    const half = [0, 1].map(d => (w * k ** .85 + 2) * (.8 + h2(t, s * 7 + d, 2) * .4)), sag = [0, 1].map(d => h2(t, s * 5 + d, 3) * 3)
    for (let y = Math.floor(top); y <= down + 4; y++) {
      const f = clamp((y - top) / (down - top), 0, 1.1)
      for (let x = -Math.ceil(half[0]); x <= half[1]; x++) {
        const d = x < 0 ? 0 : 1, u = Math.abs(x) / half[d]
        if (u > f ** .8 || y > down + sag[d] * u + (h2(x >> 1, t, s) - .5) * 4.4 - (1 - u) * 1.5 || y < -h) continue
        if (thin && h2(x >> 1, y >> 1, s + 9) < thin * u) continue
        const l = 2.7 - x / half[d] * (d ? 1.2 : -1.2) * (d ? 1 : 1) * (d ? 1 : -1) * .9 - (f > .82 ? 1.3 : 0) + (f < .5 ? .5 : 0) + (h2(x, y >> 1, s) - .5) * 1.5
        p.set(at(y) + x, y, R[clamp(Math.round(l), 0, 5)])
      }
    }
  }
  for (let y = -h - 4; y < -h + 3; y++) p.set(at(-h), y, R[3])
}
// Dead: a grey trunk with cracked arms, or only its lower half.
function dead(p, { h, s, lean = 0, cracked }) {
  const at = y => lean * (-y / h) ** 1.4
  for (let y = 0; y > -h; y--) { const q = 3.4 * (1 - -y / h * .7) + (y > -3 ? 1.5 : 0); if (cracked && y < -h + 5 && h2(y, s, 1) < .4) continue; for (let i = -q; i <= q; i++) p.set(at(y) + i, y, K(GREYBARK)[clamp(Math.round(3.3 - i / q * 1.5 - (h2(Math.round(i) + 9, y >> 2, s) < .25 ? 1 : 0)), 0, 5)]) }
  for (let k = 0; k < (cracked ? 2 : 6); k++) { const y = -h * (.35 + k * .1), d = k % 2 ? 1 : -1, l = (20 - k * 2) * (.6 + h2(k, s, 2) * .5), x = at(y); p.line(x, y, x + d * l, y - l * .55, GREYBARK, d < 0 ? 3 : 2, k < 3 ? 2 : 1); p.line(x + d * l * .6, y - l * .33, x + d * l * .7, y - l * .33 - 7, GREYBARK, 2) }
  for (let k = 0; k < 4; k++) p.ball(at(-k * 5) - 2, -k * 5 - 2, 3, 2, MOSS)
  if (!cracked) for (let k = 0; k < 5; k++) { const y = -h * (.42 + k * .09), x = at(y) + (k % 2 ? 9 : -9); p.line(x, y - 4, x + 1, y + 3 + h2(k, s, 6) * 5, MOSS, 3) }
}
// A broad grey-green alder with a forked trunk.
function alder(p, { h, s, hex }) {
  p.post(-3, -h * .55, 6, h * .55, GREYBARK, .25); p.line(0, -h * .4, -13, -h * .7, GREYBARK, 3, 3); p.line(1, -h * .4, 14, -h * .68, GREYBARK, 2, 3)
  const r = h * .19
  p.leaves([[-16, -h * .66, r], [15, -h * .64, r * 1.05], [-5, -h * .84, r * 1.1], [9, -h * .86, r * .9], [0, -h * .62, r], [-22, -h * .5, r * .6], [23, -h * .5, r * .65]], hex, s)
}
const bush = (p, { w, h, hex, s, berry }) => {
  p.leaves([[-w * .5, -h * .42, h * .5], [w * .45, -h * .38, h * .46], [0, -h * .62, h * .55], [-w * .15, -h * .3, h * .4]], hex, s)
  if (berry) for (let k = 0; k < 9; k++) p.ball(-w * .7 + h2(k, s, 2) * w * 1.4, -h * (.25 + h2(k, s, 3) * .6), 1.2, 1.2, berry, { lo: 3 })
}
const ferns = (p, at) => { for (const [x, y, l] of at) for (let k = -3; k <= 3; k++) for (let i = 0; i < l; i++) { const q = i > l - 3 ? 0 : 1; for (let a = -q; a <= q; a++) p.set(x + k * i * .42 + a, y - i * (1.2 - Math.abs(k) * .17) + k * k * i * i * .012, K(FERN)[a ? 2 : k < 0 ? 5 : 4]) } }
function log(p, { s, flip }) {
  const d = flip ? -1 : 1
  for (let x = -24; x <= 24; x++) { const q = 6 - (x * d + 24) / 48 * 1.6, y = -6 + x * d * .08; for (let j = -q; j <= q; j++) p.set(x, y + j, (j < -q * .3 && h2(x >> 2, j + 20 >> 1, s) < .62 ? K(MOSS) : K(BARK))[clamp(Math.round(3 - j / q * 1.6 - (h2(x >> 3, j + 9, s) < .2 ? 1 : 0)), 0, 5)]) }
  p.ball(-24 * d, -8, 3.4, 6, '#b99c7a', { flat: .7 }); p.ball(-24 * d, -8, 1.4, 2.6, BARK, { flat: .7 })
  p.line(6, -10, 12, -19, BARK, 3, 2); for (const x of [-9, -5, 14]) p.ball(x * d, -13, 2.6, 1.6, '#d9c39c', { half: true })
}

// [low 0 | middle 1 | tall 2 | gap 3 | rare tall 4, how far beside its cell, paint].
const V = [
  [2, [-4, -3], { spruce: { h: 104, w: 21, hex: NEEDLE[0], s: 1 } }],
  [2, [5, 2], { spruce: { h: 92, w: 24, hex: NEEDLE[1], s: 2, lean: 3 } }],
  [2, [2, -5], { spruce: { h: 113, w: 17, hex: NEEDLE[3], s: 3, thin: .2 } }],
  [2, [-6, 3], { spruce: { h: 84, w: 19, hex: NEEDLE[2], s: 4 } }],
  [2, [3, 0], { spruce: { h: 98, w: 26, hex: NEEDLE[0], s: 5, lean: -4, bare: .1 } }],
  [2, [-2, 4], { spruce: { h: 76, w: 22, hex: NEEDLE[1], s: 6, thin: .15 } }],
  [4, [4, -2], { spruce: { h: 118, w: 20, hex: NEEDLE[2], s: 7, bare: .34, lean: 7, thin: .3 } }],
  [4, [-3, 1], { dead: { h: 92, s: 8, lean: 6 } }],
  [4, [0, -3], { alder: { h: 92, s: 9, hex: '#4d7a62' } }],
  [4, [-5, 0], { alder: { h: 80, s: 10, hex: '#5f7d58' } }],
  [1, [-4, 2], { spruce: { h: 60, w: 17, hex: NEEDLE[2], s: 11 } }],
  [1, [5, -2], { spruce: { h: 52, w: 14, hex: NEEDLE[4], s: 12, lean: 2 } }],
  [1, [1, 3], { spruce: { h: 66, w: 15, hex: NEEDLE[3], s: 13, thin: .15 } }],
  [1, [-2, -3], { dead: { h: 44, s: 14, lean: -4, cracked: true } }],
  [1, [3, 1], { bush: { w: 16, h: 30, hex: '#467559', s: 15 } }],
  [0, [-3, 2], { bush: { w: 17, h: 21, hex: '#4f7f5c', s: 16 } }],
  [0, [4, -1], { bush: { w: 15, h: 24, hex: '#41705e', s: 17, berry: '#c9546a' } }],
  [0, [0, 3], { spruce: { h: 32, w: 11, hex: NEEDLE[4], s: 18 } }],
  [0, [-5, 0], { bush: { w: 18, h: 18, hex: '#5d8459', s: 19, berry: '#e9e4f2' } }],
  [0, [2, 1], { ferns: [[-9, 0, 15], [8, -2, 17], [0, 1, 12]] }],
  [3, [-3, 0], { log: { s: 20 } }],
  [3, [4, -2], { log: { s: 21, flip: true } }],
  [3, [0, 0], { ferns: [[-11, -3, 13], [2, 1, 16], [13, -4, 11]] }],
  [3, [-2, 2], { bush: { w: 13, h: 15, hex: '#557f55', s: 23 } }],
  [3, [3, 0], { dead: { h: 24, s: 24, cracked: true } }],
]
const PAINT = { spruce, dead, alder, bush, ferns, log }, SHADE = [15, 13, 17, 20, 17]
export const count = V.length
export function paint(n) {
  const [size, [dx, dy], what] = V[n], p = new Pix(144, 140, 72 + dx, 128 + dy), [name, o] = Object.entries(what)[0]
  PAINT[name](p, o); p.edge(.42).shadow(2, 0, SHADE[size], 5)
  p.ax = 72; p.ay = 128  // the picture hangs on its cell, the tree stands beside it
  return p
}

// Slow waves over the map: where the wood is thin, and where it is old.
const wave = (x, y, s) => (Math.sin(x * .41 + s) + Math.sin(y * .53 + s * 2.1) + Math.sin((x + y) * .29 + s * 3.7) + Math.sin((x - y) * .37 + s * 1.3)) / 8 + .5
const maps = new WeakMap()
const of = size => V.flatMap(([q], n) => q === size ? [n] : [])
const LOW = of(0), MIDDLE = of(1), TALL = of(2), GAP = of(3), RARE = of(4)
const LOGS = V.flatMap(([, , what], n) => what.log ? [n] : []), SOFT = GAP.filter(n => !LOGS.includes(n) && !V[n][2].dead)
/* The number of the picture for the tree in cell (i, j). Trees right below open ground stay low, so that they hide
   nobody who walks there. */
export function pick(rows, i, j) {
  let all = maps.get(rows)
  if (!all) {
    const W = rows[0].length, H = rows.length, open = (x, y) => y >= 0 && y < H && x >= 0 && x < W && !'T#R~'.includes(rows[y][x])
    all = new Uint8Array(W * H)
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      if (rows[y][x] !== 'T') continue
      const above = open(x, y - 1) || open(x - 1, y - 1) || open(x + 1, y - 1) ? 1 : open(x, y - 2) ? 2 : open(x, y - 3) ? 3 : 9, n = h2(x, y, 5), m = h2(x, y, 6)
      const rim = [[1, 0], [-1, 0], [0, 1], [2, 0], [-2, 0], [0, 2]].some(([a, b]) => open(x + a, y + b))
      const set = above === 1 ? (n < .78 ? LOW : MIDDLE) : above === 2 ? (n < .3 ? LOW : MIDDLE)
        : above === 9 && !rim && wave(x, y, 1) < .36 ? (n < .72 ? GAP : n < .9 ? LOW : MIDDLE)
        : above === 3 || wave(x, y, 4) < .4 ? (n < .5 ? MIDDLE : n < .85 ? TALL : LOW)
        : n < (rim ? .16 : .13) ? RARE : n < .3 ? MIDDLE : rim && n > .9 ? LOW : TALL
      let k = set[Math.floor(m * set.length)]
      // Never the same as the one on the left or behind.
      if (x && all[y * W + x - 1] === k || y && all[(y - 1) * W + x] === k) k = set[(set.indexOf(k) + 1) % set.length]
      // One fallen trunk at a time; several in a heap look like a ladder.
      const near = (a, b) => x + a >= 0 && x + a < W && y + b >= 0 && LOGS.includes(all[(y + b) * W + x + a])
      if (LOGS.includes(k) && [-3, -2, -1, 0, 1, 2, 3].some(a => near(a, -1) || near(a, -2) || near(a, -3) || a < 0 && near(a, 0))) {
        const free = SOFT.filter(q => q !== all[y * W + x - 1] && !(y && q === all[(y - 1) * W + x]))
        k = free[Math.floor(m * 97) % free.length]
      }
      all[y * W + x] = k
    }
    maps.set(rows, all)
  }
  return all[j * rows[0].length + i]
}
export default { count, paint, pick, logs: LOGS }
