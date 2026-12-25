// Windmill Meadow: everything that stands in the fields, painted once each. What moves on them is
// in windmill_meadow_live.js.
import { Pix, K, clamp, hash3, rock, rng, WOOD, DARK, STONE, CREAM, RED, BLUE, GOLD, STRAW, LEAF, IRON } from './pix.js'

export const SACK = '#e6d6b4'
export function sack(p, x, y, s = 1, tie = RED) {
  p.ball(x, y - 7 * s, 8 * s, 8 * s, SACK, { flat: .15 }); p.fill(x - 6 * s, y - 2, 12 * s, 2, SACK, 2)
  p.poly([[x - 3 * s, y - 14 * s], [x - 5 * s, y - 19 * s], [x + 5 * s, y - 19 * s], [x + 3 * s, y - 14 * s]], SACK, 4)
  p.fill(x - 3 * s, y - 15 * s, 6 * s, 2, tie, 3)
  // The mark of the mill: an ear of grain.
  p.line(x, y - 4 * s, x, y - 10 * s, '#a8783c', 2); for (const d of [-2, 2]) for (let k = 0; k < 3; k++) p.set(x + d * .8, y - (5 + k * 2) * s, K('#a8783c')[2])
}
export function cartwheel(p, x, y, r) {
  p.ball(x, y, r, r, DARK, { flat: .7 })
  for (let a = 0; a < 6.28; a += .05) { p.set(x + Math.cos(a) * (r - 1), y + Math.sin(a) * (r - 1), K(WOOD)[3]) }
  p.ball(x, y, r - 3, r - 3, '#8f7a56', { flat: .9 })
  for (let n = 0; n < 4; n++) p.line(x - Math.cos(n * .785) * (r - 3), y - Math.sin(n * .785) * (r - 3), x + Math.cos(n * .785) * (r - 3), y + Math.sin(n * .785) * (r - 3), DARK, 2, 2)
  p.ball(x, y, 2.4, 2.4, IRON)
}
// A sheaf: stalks tied in the middle, wide ears on top.
export function sheaf(p, x, y, s = 1, lean = 0) {
  const h = 27 * s
  for (let j = 0; j <= h; j++) {
    const k = j / h, q = (k < .45 ? 7.5 - k * 9 : 3.5 + (k - .45) * 13) * s
    for (let i = -q; i <= q; i++) {
      const thread = hash3(Math.round(i + x), j >> 3, 5)
      p.set(x + i + lean * k * k * 7, y - j, K(STRAW)[clamp(Math.round((i < -q * .3 ? 4.2 : i < q * .4 ? 3.3 : 2.2) + (thread - .5) * 1.8 + (k > .78 ? .7 : 0)), 1, 5)])
    }
  }
  for (let n = -3; n <= 3; n++) { const a = x + n * 2.3 * s + lean * 7, b = y - h - (3 - Math.abs(n)) * .8; p.line(a, b + 4, a + n * .8, b - 3, '#edc75c', 4, 2) }
  p.fill(x - 4 * s + lean * 1.6, y - h * .46, 8 * s, 3, RED, 3)
}
const stones = (y, x, seed) => hash3(x, y, seed)

// One cell of dry stone wall. v = end (0 middle, 1 west end, 2 east end) + 3 * variation. The body
// reaches the border of the picture where the wall goes on, so no outline shows between cells.
function drywall(p, v) {
  const end = v % 3, seed = 3 + Math.floor(v / 3) * 7, from = end === 1 ? -9 : -13, to = end === 2 ? 9 : 13
  p.fill(from, -19, to - from, 20, '#8b8176', 1)
  for (let row = 0; row < 4; row++) {
    let x = -13 + (row % 2 ? -4 : 0)
    for (let n = 0; x < 13; n++) {
      const w = n === 0 || x > 5 ? 8 : 5 + Math.floor(stones(row, n, seed) * 5), top = -4 - row * 5 - 1
      const tone = (stones(row, n, seed + 1) - .5) * 1.4, moss = row > 1 && stones(row, n, seed + 2) < .13
      for (let j = 0; j < 5; j++) for (let i = 0; i < w - 1; i++) {
        if ((j === 0 || j === 4) && (i === 0 || i === w - 2) || x + i < from || x + i >= to) continue
        p.set(x + i, top + j, K(moss ? '#7f9a55' : '#b0a698')[clamp(Math.round(3.2 + tone + (j === 0 ? 1.2 : j === 4 ? -1.3 : 0) + (i === 0 ? .5 : 0)), 1, 5)])
      }
      x += w
    }
  }
  for (let n = 0; n < 5; n++) { const x = -12 + n * 5; if (x >= from && x + 4 <= to) p.fill(x, -23 - (stones(9, n, seed) > .5 ? 1 : 0), 4, 5, '#b0a698', stones(8, n, seed) > .5 ? 4 : 3) }
  p.edge(); p.shadow(2, 1, 15, 3)
}
function hedge(p, v) {
  const seed = 5 + Math.floor(v / 3) * 11, end = v % 3, blobs = [[0, -9, 11], [-5, -17, 8], [5, -16, 8]]
  if (end !== 1) blobs.push([-12, -10, 10], [-12, -18, 7])
  if (end !== 2) blobs.push([12, -10, 10], [12, -18, 7])
  for (let i = end === 1 ? -7 : -12; i < (end === 2 ? 7 : 12); i++) p.fill(i, -4, 1, 5, '#4a6b36', 1)
  p.leaves(blobs, '#4f8f45', 40)
  const r = rng(seed)
  for (let n = 0; n < 3; n++) { const x = -8 + r() * 16, y = -6 - r() * 15, c = r() < .6 ? '#fdf3ee' : '#f2a0b8'; p.fill(x - 1, y, 3, 1, c, 5); p.fill(x, y - 1, 1, 3, c, 5); p.set(x, y, K(GOLD)[4]) }
  p.edge(); p.shadow(1, 1, 14, 3)
}

// An arm of the green scarecrow, s: -1 west, 1 east; the mitten full of straw is at (x, y) from its foot.
export const strawArm = (s, x, y) => () => {
  const p = new Pix(84, 82, 42, 75), coat = STRAWMEN[2], dx = x - s * 9, dy = y + 38, r = Math.hypot(dx, dy), [u, v] = [dx / r, dy / r], q = (a, w) => [s * 9 + u * a - v * w, -38 + v * a + u * w]
  p.poly([q(-1, -5), q(r - 4, -5.5), q(r - 4, 5.5), q(-1, 5)], coat, s < 0 ? 4 : 2)
  for (let i = -2; i <= 2; i++) p.line(...q(r - 4, i * 2), ...q(r + 1, i * 2.6), STRAW, 4, 1)
  p.ball(x, y, 5, 4.6, GOLD); p.ball(x + s * -1, y - 4, 2, 2.6, GOLD)
  return p.edge()
}
export const STRAWMEN = [BLUE, '#8f5a9e', '#5d8f4a']
export const PROPS = {
  sacks: [46, 40, 20, 33, p => { sack(p, 9, -3, .85, BLUE); sack(p, -6, 0, 1); sack(p, 13, 2, .8, GOLD); p.edge().shadow(3, 1, 19, 5) }],
  millcart: [86, 48, 30, 40, p => {
    p.line(36, -12, 52, -4, WOOD, 3, 3); p.line(36, -9, 50, -1, WOOD, 1, 2); p.plank(-20, -19, 58, 7, WOOD, 3)
    for (let x = -20; x < 38; x += 9) p.post(x, -26, 2, 9, WOOD); p.plank(-21, -27, 60, 3, WOOD, 4)
    sack(p, -10, -18, .8); sack(p, 6, -18, .85, BLUE); sack(p, 23, -18, .8)
    p.plank(-20, -19, 58, 7, WOOD, 3); p.plank(-21, -25, 60, 2, WOOD, 4); cartwheel(p, 8, -8, 9)
    p.edge().shadow(8, 1, 34, 6)
  }],
  // The cart that cannot get to the ranch: loaded high, a cloth half over it, a loaf on top.
  flourcart: [98, 66, 34, 58, p => {
    p.line(40, -13, 58, -3, WOOD, 3, 3); p.plank(-24, -21, 66, 9, WOOD, 3)
    for (const [x, y, s, c] of [[-14, -20, .9, RED], [1, -20, .95, BLUE], [16, -20, .9, RED], [30, -20, .85, GOLD], [-6, -32, .85, GOLD], [10, -33, .85, RED], [24, -31, .75, BLUE]]) sack(p, x, y, s, c)
    p.plank(-25, -24, 68, 3, WOOD, 4); p.fill(-24, -20, 66, 1, WOOD, 1)
    for (let x = -21; x < 40; x += 10) p.fill(x, -19, 2, 6, IRON, 2)
    cartwheel(p, -8, -9, 10); cartwheel(p, 27, -9, 10); p.edge().shadow(10, 1, 40, 6)
  }],
  haywagon: [112, 82, 26, 74, p => {
    for (let y = -62; y <= -16; y++) for (let x = -20; x <= 68; x++) {
      const u = (x - 24) / (44 - Math.max(0, -y - 40) * .5), w = (y + 18) / 45
      if (u * u * .9 + w * w > 1 + (hash3(x >> 1, y >> 2, 4) - .5) * .12) continue
      this_(p, x, y, STRAW, 3.8 - u * 1.2 - w * .4 + (hash3((x + (y >> 2)) >> 1, y >> 2, 8) - .5) * 2.1)
    }
    p.plank(-22, -20, 92, 8, WOOD, 3); p.plank(-23, -24, 94, 3, WOOD, 4); for (const x of [-22, 68]) p.post(x, -46, 3, 28, WOOD)
    for (let x = -14; x < 66; x += 13) p.fill(x, -18, 2, 5, IRON, 2)
    cartwheel(p, -4, -10, 11); cartwheel(p, 52, -10, 11); p.line(26, -58, 40, -78, WOOD, 4, 2); p.edge().shadow(24, 1, 50, 7)
  }],
  postlamp: [40, 58, 14, 52, p => { p.post(-2, -46, 4, 47, WOOD, .25); p.plank(-4, -45, 20, 3, WOOD, 4); p.line(0, -34, 9, -43, WOOD, 2, 2); rock(p, -3, -1, 6, 4, STONE, 2); rock(p, 4, 0, 4, 3, STONE, 4); p.edge().shadow(1, 1, 9, 3) }],
  gardenfence: [24, 28, 12, 23, (p, v) => {
    p.plank(-13, -12, 26, 2, CREAM, 3); p.plank(-13, -6, 26, 2, CREAM, 3)
    for (const x of [-10, -4, 2, 8]) { p.fill(x, -17, 4, 18, CREAM, 4); p.fill(x + 3, -16, 1, 17, CREAM, 2); p.fill(x + 1, -19, 2, 2, CREAM, 5) }
    p.edge().shadow(0, 1, 13, 2)
  }],
  beanpoles: [60, 56, 18, 50, p => {
    for (const x of [0, 24]) { p.line(x - 9, 0, x, -44, WOOD, 3, 2); p.line(x + 9, 0, x, -44, WOOD, 2, 2) }
    const r = rng(8)
    for (let n = 0; n < 34; n++) { const k = r(), side = r() < .5 ? -1 : 1, x = (r() < .5 ? 0 : 24) + side * 9 * (1 - k), y = -k * 41; p.ball(x + (r() - .5) * 5, y, 3, 2.6, LEAF, { lo: 2 }); if (n % 4 === 0) p.fill(x, y + 2, 2, 5, '#8fbf4a', 4); if (n % 5 === 0) p.fill(x - 1, y - 1, 3, 2, RED, 3) }
    p.edge().shadow(12, 1, 24, 4)
  }],
  sunflower: [36, 62, 18, 56, (p, v) => {
    for (const [x, h, r] of [[[-5, 38, 8], [7, 27, 6]], [[-6, 29, 6], [5, 42, 8]], [[0, 35, 9]]][v % 3]) {
      p.line(x, 0, x + 1, -h, LEAF, 2, 2); p.line(x, -h * .3, x - 8, -h * .42, LEAF, 4, 3); p.line(x, -h * .5, x + 8, -h * .62, LEAF, 3, 3)
      for (let n = 0; n < 12; n++) { const a = n * .5236; p.line(x + 1 + Math.cos(a) * r * .5, -h + Math.sin(a) * r * .5, x + 1 + Math.cos(a) * r, -h + Math.sin(a) * r, '#f4bd35', n > 5 && n < 11 ? 5 : 3, 2) }
      p.ball(x + 1, -h, r * .55, r * .55, '#7a4a2a', { noise: .6 })
    }
    p.edge().shadow(1, 0, 10, 3)
  }],
  drywall: [24, 34, 12, 28, drywall], hedge: [24, 36, 12, 30, hedge],
  // Steps over the wall: low enough to walk across.
  stile: [30, 32, 15, 26, p => { p.plank(-10, -5, 20, 5, WOOD, 4); p.plank(-11, -12, 22, 5, WOOD, 4); p.plank(-10, -19, 20, 5, WOOD, 3); p.post(-14, -24, 3, 25, WOOD); p.post(11, -24, 3, 25, WOOD); p.edge().shadow(0, 1, 14, 3) }],
  kitebench: [72, 42, 20, 35, p => {
    p.plank(-12, -13, 50, 6, WOOD, 4); p.post(-9, -8, 5, 9, DARK); p.post(30, -8, 5, 9, DARK); p.plank(-11, -25, 48, 5, WOOD, 3); p.post(-9, -27, 3, 15, WOOD); p.post(32, -27, 3, 15, WOOD)
    p.ball(44, -4, 4, 4, RED); p.fill(41, -5, 7, 2, CREAM, 4); p.edge().shadow(13, 1, 29, 4)
  }],
  strawman: [68, 82, 34, 75, (p, v) => {
    const coat = STRAWMEN[v % 3]
    p.post(-2, -50, 4, 51, WOOD); if (v % 3 !== 2) p.line(-25, -38, 25, -40, WOOD, 3, 3)
    p.poly([[-11, -42], [11, -42], [15, -14], [-15, -14]], coat, (x, y) => (x < -3 ? 4 : x < 7 ? 3 : 2) - (y > -17 ? 1 : 0));
    // The green one holds out its hands to whoever comes: strawArm, drawn by strawman in windmill_meadow_live.js.
    const stiff = v % 3 !== 2
    if (stiff) { p.poly([[-24, -43], [-9, -43], [-9, -33], [-23, -34]], coat, 4); p.poly([[9, -43], [24, -45], [23, -35], [9, -33]], coat, 2) }
    for (let i = 0; i < 9; i++) p.line(-14 + i * 3.4, -15, -16 + i * 3.8, -7 - (i % 3), STRAW, i % 2 ? 5 : 3, 2)
    if (stiff) for (let i = -2; i <= 2; i++) { p.line(-24, -39, -32, -39 + i * 3, STRAW, 4, 1); p.line(24, -40, 32, -41 + i * 3, STRAW, 3, 1) }
    p.fill(-9, -28, 7, 7, RED, 3); p.fill(-9, -28, 7, 1, CREAM, 4); p.fill(4, -24, 6, 6, GOLD, 3)
    p.ball(0, -51, 10, 9, SACK); p.ball(-4, -52, 1.6, 2, DARK, { lo: 0, flat: 1 }); p.ball(4, -52, 1.6, 2, DARK, { lo: 0, flat: 1 })
    for (let x = -4; x <= 4; x++) p.set(x, -46 - Math.abs(x) * .3, K(DARK)[0]); p.fill(-7, -49, 3, 2, '#f0a08c', 3); p.fill(5, -49, 3, 2, '#f0a08c', 3)
    for (let i = -4; i <= 4; i++) p.line(i * 2, -58, i * 2.8, -63 - (i & 1) * 2, STRAW, i < 0 ? 5 : 3, 1)
    p.edge().shadow(1, 1, 14, 4)
  }],
  // Where a stook is built: a mat, loose stalks and a ball of twine.
  stook: [70, 30, 35, 22, p => {
    const r = rng(12)
    for (let n = 0; n < 40; n++) { const x = (r() - .5) * 46, y = -r() * 9; p.line(x, y, x + 6 + r() * 7, y - r() * 3, STRAW, 2 + r() * 4 | 0) }
    p.ball(26, -4, 4, 4, RED); p.line(26, -1, 16, 1, RED, 3); p.edge().shadow(1, 1, 28, 4)
  }],
  // A barrel full of pinwheels to plant.
  pinrow: [36, 50, 18, 43, p => {
    for (const [x, h, c] of [[-6, 31, RED], [0, 35, BLUE], [6, 30, GOLD]]) { p.line(x * .6, -14, x, -h, CREAM, 4); for (let n = 0; n < 4; n++) { const a = n * 1.5708 + x; p.poly([[x, -h], [x + Math.cos(a) * 7, -h + Math.sin(a) * 7], [x + Math.cos(a + .8) * 5.5, -h + Math.sin(a + .8) * 5.5]], n % 2 ? CREAM : c, 4) } }
    for (let j = 0; j < 17; j++) { const w = 9 + Math.sin(j / 16 * Math.PI) * 1.6; p.post(-w, -j, Math.round(w * 2), 1, WOOD, .15) }
    p.fill(-10, -4, 20, 2, IRON, 3); p.fill(-10, -13, 20, 2, IRON, 3); p.edge().shadow(1, 1, 13, 4)
  }],
  millrope: [32, 74, 16, 67, p => { p.post(-3, -58, 5, 59, WOOD, .2); p.plank(-5, -58, 17, 4, WOOD, 4); p.ball(10, -53, 3, 3, IRON); p.fill(-3, -20, 5, 2, IRON, 3); rock(p, -1, 0, 8, 4, STONE, 6); p.edge().shadow(1, 1, 10, 3) }],
}
function this_(p, x, y, hex, l) { p.set(x, y, K(hex)[clamp(Math.round(l), 1, 5)]) }
