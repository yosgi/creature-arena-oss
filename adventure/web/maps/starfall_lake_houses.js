// The buildings of Starfall Lake: Auntie Sedge's round hut of reed, the house the two brothers have divided, and
// the star hut on the hill. The origin is the ground in the middle of the doorstep row.
import { K, WOOD, DARK, CREAM, GOLD, LEAF, clamp, hash3, bayer } from './pix.js'
import { SILVER, DRY, SLATE, NIGHT, GLASS, BRASS, PLUM } from './starfall_lake_props.js'

const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
const lit = (R, v) => R[clamp(Math.round(v), 0, 5)]

// Thatch in long courses; edge(k) gives the left and right end at the height k (0 ridge, 1 eaves).
function thatch(p, y0, y1, edge, hex, seed) {
  for (let y = y0; y <= y1; y++) {
    const k = (y - y0) / (y1 - y0), [a, b] = edge(k), R = K(hex)
    for (let x = Math.round(a); x <= b; x++) {
      const u = (x - a) / (b - a), course = (y - y0 + Math.sin(x * .09 + seed) * 2.5) % 13
      p.set(x, y, lit(R, 4.4 - u * 2.1 - (course < 1.4 ? 1.7 : course > 10 ? -.5 : 0) + (hash3(x, y >> 3, seed) - .5) * 1.5 + (bayer(x + 512, y + 512) - .5) * .4))
    }
  }
  const [a, b] = edge(1)
  for (let x = Math.round(a); x <= b; x++) p.fill(x, y1 + 1, 1, 1 + hash3(x, 2, seed) * 4 | 0, hex, 2)
}
// Upright boards, bleached, each a little different.
function wall(p, x, y, w, h, hex, seed, step = 6) {
  range(w, i => range(h, j => { const n = Math.floor(i / step), e = i % step; p.set(x + i, y + j, lit(K(hex), e === step - 1 ? 1 : 3.4 + (hash3(n, 1, seed) - .5) * 1.2 + (e === 0 ? .8 : 0) - i / w * .8 - (j < 6 ? 1.2 : 0) - (hash3(n, (j + n * 5) >> 4, seed + 1) < .12 ? .8 : 0))) }))
}
function window(p, x, y, w, h, frame, glass = GLASS) {
  p.fill(x - 2, y - 2, w + 4, h + 4, frame, 4); p.fill(x - 2, y + h + 1, w + 4, 2, frame, 2)
  range(w, i => range(h, j => p.set(x + i, y + j, K(glass)[(i + j) % 9 < 2 ? 5 : j < h / 2 ? 3 : 2]))); p.fill(x + (w >> 1), y, 1, h, frame, 3)
}
function entrance(p, x, w, h, hex, frame) {
  p.fill(x - w / 2 - 3, -h - 3, w + 6, h + 3, frame, 3); p.fill(x - w / 2 - 3, -h - 3, w + 6, 2, frame, 5)
  range(w, i => range(h, j => p.set(x - w / 2 + i, -h + j, K(hex)[i % 5 === 4 ? 1 : i < 2 ? 4 : 3]))); p.ball(x + w / 2 - 4, -h / 2, 1.4, 1.4, GOLD); p.fill(x - w / 2 - 4, -1, w + 8, 3, SLATE, 4)
}

const reedHut = p => {
  // A round wall of plaited reed between grey posts, and a hat of thatch that comes far down.
  range(101, i => { const u = (i - 50) / 50; range(38, j => { const weave = ((i >> 2) + (j >> 2)) % 2; p.set(i - 50, -38 + j + Math.round((1 - Math.sqrt(1 - u * u * .92)) * -7), lit(K('#c2a66b'), 3.6 - Math.abs(u + .3) * 1.5 + (weave ? .6 : -.4) - (j < 9 ? 1.3 : 0))) }) })
  for (const x of [-44, -26, 26, 43]) p.post(x - 2, -40, 4, 38 - Math.abs(x) * .1, SILVER, .2)
  thatch(p, -104, -36, k => { const h = 7 + 56 * k ** .8; return [-h, h] }, DRY, 3)
  p.ball(0, -105, 8, 5, SILVER, { noise: .5 }); p.line(0, -108, 0, -117, SILVER, 4, 2)
  // Over the door the thatch is cut into an arch; a woven curtain hangs in it.
  range(29, i => { const u = (i - 14) / 14, top = -46 - Math.sqrt(1 - u * u) * 7; for (let y = Math.round(top); y < 0; y++) p.set(i - 14, y, K(y < top + 3 ? SILVER : NIGHT)[y < top + 3 ? 4 : 1]) })
  range(17, i => range(31, j => p.set(-11 + i, -41 + j, K(j % 8 > 5 ? CREAM : PLUM)[(i >> 1) + (j >> 1) & 1 ? 4 : 3]))); range(9, i => p.fill(-11 + i * 2, -10, 1, 3 + i % 2, CREAM, 3))
  window(p, 27, -31, 11, 10, SILVER)
  range(3, n => { p.fill(-42 + n * 6, -34, 4, 13, n === 1 ? '#9fae62' : DRY, 3); p.fill(-42 + n * 6, -31, 4, 1, PLUM, 4) })
  p.fill(-15, -1, 30, 3, SLATE, 4)
}
const halves = p => {
  // One house, two brothers: the left half blue and neat, the right half red and mended; the line runs through the chimney too.
  const BLUE = '#5f8fb0', RED = '#b96a56'
  wall(p, -62, -46, 62, 46, BLUE, 5); wall(p, 0, -46, 62, 46, RED, 9, 7)
  thatch(p, -98, -44, k => [-46 - 24 * k, 46 + 24 * k], '#8b8478', 6)
  for (let y = -98; y <= -42; y++) for (let x = 1; x <= 46 + 24 * (y + 98) / 54; x++) if (hash3(x >> 3, y >> 3, 31) < .2) p.set(x, y, K(DRY)[hash3(x, y, 4) < .3 ? 2 : 3])
  p.fill(-9, -116, 9, 24, SLATE, 3); p.fill(0, -116, 9, 24, '#a9715c', 3); range(4, n => { p.fill(-9, -112 + n * 6, 9, 1, SLATE, 1); p.fill(0, -110 + n * 6, 9, 1, '#a9715c', 1) }); p.fill(-11, -119, 11, 4, SLATE, 5); p.fill(0, -119, 11, 4, '#a9715c', 5)
  p.fill(-1, -98, 3, 98, CREAM, 4); p.fill(1, -98, 1, 98, CREAM, 2)
  entrance(p, -48, 16, 31, '#3f6b8c', CREAM); entrance(p, 48, 16, 31, '#8c4436', WOOD)
  window(p, -28, -33, 14, 12, CREAM); window(p, 14, -31, 14, 12, WOOD); p.line(12, -33, 30, -17, SILVER, 4, 2)
  // The same fish hangs over both doors, looking away from the other.
  for (const s of [-1, 1]) { p.ball(s * 48, -39, 7, 3, BRASS); p.poly([[s * 41, -39], [s * 36, -42], [s * 36, -36]], BRASS, 3); p.set(s * 52, -40, K(DARK)[0]) }
  p.fill(-32, -18, 22, 4, WOOD, 3); range(4, n => { p.ball(-29 + n * 5, -20, 2.4, 2.2, LEAF); p.set(-29 + n * 5, -22, K('#f3e6a4')[5]) })
}
const starHut = p => {
  // Eight-sided, dark blue, with a slit in the roof that is opened at night, and small brass stars nailed up by hand.
  wall(p, -30, -34, 60, 34, '#54708f', 13, 8); p.fill(-32, -36, 64, 3, SILVER, 4)
  for (let y = -72; y <= -36; y++) { const h = 35 * Math.sqrt(Math.max(0, 1 - ((y + 36) / 37) ** 2)); for (let x = Math.round(-h); x <= h; x++) { const rib = Math.abs(x / Math.max(1, h)); p.set(x, y, lit(K(NIGHT), 3.9 - (x / 35 + .35) * 1.6 - (Math.abs(rib - .5) < .035 ? 1.4 : 0) + (y + 72 < 5 ? .6 : 0))) } }
  for (let y = -70; y <= -42; y++) p.fill(3, y, 9, 1, '#22324c', y % 7 === 0 ? 3 : 1); p.fill(1, -70, 2, 30, SILVER, 5); p.fill(12, -68, 2, 28, SILVER, 2)
  for (const [x, y] of [[-20, -47], [-10, -60], [22, -45], [-25, -40], [-6, -44]]) { p.fill(x - 1, y, 3, 1, GOLD, 5); p.fill(x, y - 1, 1, 3, GOLD, 5) }
  entrance(p, 0, 16, 26, SILVER, NIGHT); window(p, -24, -25, 9, 9, SILVER); p.ball(0, -73, 3, 3, BRASS)
  p.poly([[19, 0], [21, -24], [25, -24], [27, 0]], WOOD, 3); range(4, n => p.fill(19, -5 - n * 6, 9, 1, WOOD, 5))
}
const place = paint => (p, v) => { paint(p, v); p.edge() }
export const HOUSES = {
  sl_halves: [156, 136, 78, 124, p => { place(halves)(p); p.shadow(4, 1, 68, 8) }],
  sl_star: [84, 92, 42, 80, p => { place(starHut)(p); p.shadow(3, 1, 34, 6) }],
}
export { HOUSES as PROPS }
// The hut one can go into (rooms/starfall_lake.py).
export const HUT = [140, 134, 70, 122, p => { place(reedHut)(p); p.shadow(4, 1, 56, 8) }]
