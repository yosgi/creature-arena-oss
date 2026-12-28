// What stands about at Starfall Lake: grey wood, reeds, glass and slate. The origin is the ground in
// the middle of the first cell.
import { K, WOOD, DARK, CREAM, GOLD, LEAF, IRON, TAN, clamp, hash3, rock } from './pix.js'

const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
export const SILVER = '#a79c8b', REED = '#9fae62', DRY = '#d3b873', SLATE = '#98a2a8', NIGHT = '#3d5a7c', GLASS = '#a9dcd8', BRASS = '#c9974a', PLUM = '#7c5a7e'

// One reed: a bent stalk with a leaf, some with a brown head.
function reed(p, x, h, lean, v, head) {
  for (let i = 0; i <= h; i++) { const k = i / h; p.set(x + lean * k * k, -i, K(REED)[k > .75 ? v + 1 : k < .2 ? 1 : v]) }
  const u = x + lean * .3, y = -h * .55, s = lean < 0 ? -1 : 1
  range(8, i => p.set(u + s * i, y - 5 + i * i * .13, K(REED)[i < 5 ? v + 1 : v]))
  if (head) { p.fill(Math.round(x + lean) - 1, -h - 6, 3, 7, '#8a5b38', 3); p.fill(Math.round(x + lean) - 1, -h - 6, 1, 7, '#8a5b38', 5); p.set(x + lean, -h - 8, K(REED)[4]) }
}
const star = (p, x, y, r, hex, v = 4) => { for (let j = -r; j <= r; j++) for (let i = -r; i <= r; i++) if (Math.sqrt(Math.abs(i / r)) + Math.sqrt(Math.abs(j / r)) <= 1.05) p.set(x + i, y + j, K(hex)[clamp(v - (i + j > 0 ? 1 : 0), 0, 5)]) }

// The bottles on the dead birch: the twig each hangs from, and its colour. They swing, see starfall_lake_answers.js.
export const BOTTLES = [[-34, -62, '#6fb7c9'], [-24, -84, '#7fb68a'], [30, -66, '#d99a5f'], [22, -88, '#b48ac2'], [2, -92, '#86a8dc'], [-38, -44, '#c9d17a'], [37, -47, '#e0a0a0']]
export const PROPS = {
  // A lamp of grey driftwood; the glass hangs in a brass ring, cut so that it throws a star on the planks.
  sl_lamp: [40, 68, 16, 62, (p, v) => {
    range(46, y => { const x = Math.sin(y * .11 + v) * 1.4, R = K(SILVER); range(5, i => p.set(x - 2 + i, -y, R[i < 1 ? 5 : i < 3 ? 3 : 1])) })
    p.fill(-5, -4, 10, 4, SLATE, 3); p.fill(-5, -4, 10, 1, SLATE, 5)
    p.line(0, -45, 9, -52, SILVER, 4, 3); p.line(9, -52, 14, -49, SILVER, 3, 2); p.line(14, -48, 14, -45, BRASS, 2)
    p.ball(14, -38, 6, 6.5, '#a9c4c6'); star(p, 14, -38, 5, '#e6eee6', 4)
    p.fill(10, -46, 9, 2, BRASS, 4); p.fill(11, -32, 7, 2, BRASS, 2)
    p.edge().shadow(3, 0, 9, 3)
  }],
  // The rail on the lee side: posts and two poles, tied with reed rope. v: 0 plain, 1 with a net float, 2 the last piece.
  sl_rail: [32, 34, 16, 28, (p, v) => {
    p.post(-12, -20, 4, 20, SILVER); p.plank(-13, -21, v === 2 ? 14 : 26, 3, SILVER, 4); p.plank(-13, -11, v === 2 ? 14 : 26, 2, SILVER, 3)
    p.fill(-13, -18, 6, 2, DRY, 4); p.fill(-13, -9, 6, 1, DRY, 3)
    if (v === 1) { p.line(4, -18, 4, -13, DRY, 3); p.ball(4, -10, 3.6, 4, '#5f93a8'); p.set(3, -12, [240, 250, 250]) }
    if (v === 2) p.post(-1, -20, 4, 20, SILVER)
    p.edge()
  }],
  // The tall post in the rail between the two anglers. The notches are drawn by the story.
  sl_notch: [22, 46, 11, 40, p => { p.post(-4, -34, 8, 34, SILVER, .3); p.ball(0, -34, 4, 2, SILVER, { flat: .8 }); p.fill(-5, -6, 10, 2, DRY, 3); p.edge() }],
  sl_reeds: [72, 68, 35, 61, (p, v) => {
    range(15, n => { const x = -20 + n * 2.9 + (hash3(n, v, 1) - .5) * 3, back = n % 2; reed(p, x, 24 + hash3(n, v, 2) * 20 + back * 5, (hash3(n, v, 3) - .5) * 13, back ? 2 : 3, hash3(n, v, 4) > .58) })
    p.edge(.5).shadow(0, 0, 25, 4)
  }],
  // Stakes of an old fish weir: leaning, joined by a slack rope, green at the foot.
  sl_stakes: [84, 48, 40, 41, (p, v) => {
    const at = [[-32, 23], [-17, 29], [-2, 20], [14, 30], [30, 25]]
    at.forEach(([x, h], n) => { const lean = (hash3(n, v, 21) - .5) * 5; range(h, i => p.fill(x + lean * i / h - 2, -i, 4, 1, i < 6 ? '#6f8f62' : SILVER, i === h - 1 ? 5 : 3)); range(h, i => p.set(x + lean * i / h + 1, -i, K(i < 6 ? '#6f8f62' : SILVER)[1])) })
    range(62, i => { const u = i / 62 * 4, k = u % 1; p.set(-32 + i, -17 + Math.sin(k * Math.PI) * 5, K(DRY)[4]); p.set(-32 + i, -16 + Math.sin(k * Math.PI) * 5, K(DRY)[2]) })
    p.edge(.55)
  }],
  // The island: a trunk that has drifted in and lies among stones and heather. One sits on its middle.
  sl_log: [104, 46, 40, 36, p => {
    for (let x = -34; x <= 52; x++) { const q = 7 - (x + 34) / 86 * 2.4, y = -8 - x * .02; for (let j = -q; j <= q; j++) p.set(x, y + j, K(j < -q * .5 && hash3(x + 60 >> 2, 3, 22) < .3 ? '#83a966' : SILVER)[clamp(Math.round(3.6 - j / q * 1.8 - (hash3(x + 60 >> 3, j + 9 >> 1, 22) < .2 ? 1 : 0)), 0, 5)]) }
    p.ball(-34, -8, 3.4, 7, '#cdb28c', { flat: .7 }); p.ball(-34, -8, 1.6, 3.6, '#a98a64', { flat: .8 })
    p.line(38, -13, 45, -25, SILVER, 3, 3); p.line(45, -25, 43, -31, SILVER, 3, 2); p.line(42, -19, 50, -22, SILVER, 4, 2)
    for (const [x, y, r] of [[-27, 1, 4], [21, 2, 5], [30, 1, 3]]) p.ball(x, y, r, r * .7, '#9aa0a4')
    range(16, n => { const x = 34 + hash3(n, 1, 23) * 22, y = -hash3(n, 2, 23) * 8; p.line(x, 2, x + 1, y, '#6f9a62', 3); p.ball(x + 1, y, 1.3, 1.3, '#c77fa8', { lo: 3 }) })
    p.edge().shadow(6, 1, 46, 5)
  }],
  // Low sedge for the wet ground, walked through.
  sl_sedge: [34, 26, 17, 21, (p, v) => { range(11, n => { const a = (n - 5) * 1.6, h = 9 + hash3(n, v, 6) * 7; range(h | 0, i => p.set((n - 5) * .9 + a * (i / h) ** 2 * 1.4, -i, K(REED)[i < 3 ? 1 : n % 3 ? 3 : 4])) }); p.edge(.55) }],
  // The telescope: brass, on three legs, with a crate for whoever is too small.
  sl_scope: [62, 62, 26, 56, p => {
    p.line(0, -30, -11, 0, DARK, 4, 3); p.line(1, -30, 12, 0, DARK, 2, 3); p.line(0, -30, 1, -2, DARK, 3, 3); p.ball(0, -31, 4, 4, IRON)
    range(34, i => { const x = -13 + i, y = -30 - i * .52, r = i > 24 ? 5 : i > 11 ? 4 : 2.6; range(Math.round(r * 2), j => p.set(x + j * .3, y - r + j, K(i === 24 || i === 11 || i === 33 ? GOLD : BRASS)[clamp(Math.round(5 - j / r * 2), 1, 5)])) })
    p.ball(23, -49, 3, 5, GLASS); p.fill(20, -9, 14, 9, WOOD, 3); p.fill(20, -9, 14, 2, WOOD, 5); p.fill(20, -5, 14, 1, WOOD, 1); star(p, 27, -3, 2, CREAM, 5)
    p.edge().shadow(4, 0, 22, 5)
  }],
  // A bench made of one drifted trunk.
  sl_bench: [72, 38, 22, 31, p => {
    p.post(-8, -9, 7, 9, SILVER, .3); p.post(29, -9, 7, 9, SILVER, .3)
    range(54, i => { const y = -15 + Math.sin(i * .12) * 1.5, R = K(SILVER); range(8, j => p.set(-14 + i, y + j, R[clamp((j < 2 ? 5 : j < 5 ? 3 : 1) - (hash3(i >> 2, j, 7) < .2 ? 1 : 0), 0, 5)])) })
    p.line(37, -15, 42, -22, SILVER, 4, 3); p.ball(-14, -11, 3, 4, TAN, { flat: .6 }); p.fill(5, -16, 14, 3, NIGHT, 4); p.fill(5, -13, 14, 2, NIGHT, 2); p.edge().shadow(13, 0, 28, 5)
  }],
  // Bundles of cut reed, hung up to dry.
  sl_rack: [96, 66, 25, 57, p => {
    for (const x of [-10, 50]) { p.line(x, 0, x + 4, -42, SILVER, 4, 3); p.line(x + 9, 0, x + 4, -42, SILVER, 2, 3) } p.plank(-9, -43, 68, 3, SILVER, 4)
    range(6, n => { const x = 2 + n * 9; range(9, i => p.line(x + (i - 4) * .4, -40, x + (i - 4) * (1 + hash3(n, i, 8) * .3), -14 + hash3(n, i, 9) * 7, n > 3 ? REED : DRY, 2 + i % 3)); p.fill(x - 3, -34, 7, 2, PLUM, 4) })
    p.edge(.5).shadow(23, 0, 36, 5)
  }],
  // A mat on the grass, one person wide, its last corner still open; v 1: half rolled up for the rain.
  sl_mat: [84, 50, 22, 38, (p, v) => {
    const from = v ? 26 : 0
    range(60 - from, n => { const i = n + from; range(30, j => {
      if (i > 42 && j > 15 && i - 42 + (j - 15) * 1.2 > 4) return
      const w = ((i >> 2) + (j >> 2)) % 2, rim = j < 2 || j > 27 || i < 2 || i > 57
      p.set(-16 + i + j * .15, -30 + j, K(rim ? '#a8813f' : i % 15 > 10 ? '#8fa35a' : DRY)[(w ? 4 : 3) - (i % 4 === 3 || j % 4 === 3 ? 1 : 0)])
    }) })
    // The long ends that wait for somebody's hands.
    range(7, k => p.line(29 + k * 2, -14 + k * 1.6, 36 + k * 3.4, -5 + k * 2 - (k % 2) * 3, k % 3 ? REED : DRY, 4)); range(4, k => p.line(44, -14 + k * 3, 58 + k, -12 + k * 4, k % 2 ? REED : DRY, 4))
    if (v) { range(32, j => range(11, i => p.set(4 + i + j * .15, -34 + j, K(DRY)[clamp(Math.round(5 - i * .36 - (j % 5 === 4 ? 1 : 0)), 1, 5)]))); p.ball(13, 1, 5.6, 4.4, '#a8813f', { flat: .7 }); p.ball(13, 1, 2.6, 2, DARK, { flat: 1 }) }
    p.edge(.6)
  }],
  // The bottle tree: a dead birch whose twigs carry the bottles that drifted in.
  sl_bottles: [92, 104, 46, 97, p => {
    range(70, y => { const w = 5 - y * .035; for (let i = -w; i <= w; i++) p.set(i + Math.sin(y * .07) * 2, -y, K('#d9d3c4')[hash3(Math.floor(i / 3), y >> 1, 11) < .14 ? 0 : i < -w * .3 ? 5 : i < w * .4 ? 4 : 2]) })
        BOTTLES.forEach(([x, y]) => p.line(0, y + 26, x, y, '#cfc8b8', 3, 2))
    p.edge().shadow(0, 0, 18, 5)
  }],
  // The one small roof on the platform, which two people fit under if they stand close.
  sl_roof: [82, 88, 28, 80, p => {
    for (const x of [-14, 34]) p.post(x, -50, 4, 50, SILVER); p.plank(-10, -14, 44, 4, SILVER, 4); p.fill(-10, -10, 3, 10, SILVER, 2); p.fill(31, -10, 3, 10, SILVER, 2)
    for (let y = -76; y < -46; y++) { const k = (y + 76) / 30, half = 9 + k * 27; for (let x = 12 - half; x <= 12 + half; x++) p.set(x, y, K(DRY)[clamp(Math.round(4.2 - (x - 12) / half * 1.1 - ((y + 80) % 8 === 7 ? 1.4 : 0) - hash3(x >> 1, y >> 2, 12)), 1, 5)]) }
    p.fill(5, -78, 15, 4, SILVER, 4); range(17, k => p.fill(-22 + k * 4, -46, 2, 2 + k % 3, DRY, 2)); p.edge().shadow(12, 0, 28, 5)
  }],
  // Things the lake gave back, set out on a plank for whoever has lost them.
  sl_shelf: [86, 48, 20, 42, p => {
    for (const x of [-9, 45]) rock(p, x, -5, 7, 7, SLATE, x + 20); p.plank(-16, -16, 70, 4, SILVER, 4)
    p.poly([[-12, -17], [-2, -17], [-3, -24], [-8, -25], [-9, -21], [-12, -20]], PLUM, 3); p.fill(-12, -18, 11, 1, DARK, 2)
    p.ball(8, -21, 4, 4, CREAM); p.ball(8, -21, 2.4, 2.4, NIGHT); p.post(17, -28, 5, 11, '#5f93a8', 0); p.fill(16, -28, 7, 1, '#5f93a8', 5); p.line(28, -17, 36, -30, WOOD, 4, 2); p.ball(37, -31, 3, 3.6, BRASS)
    p.fill(43, -23, 8, 6, GOLD, 3); p.fill(43, -23, 8, 1, GOLD, 5); p.set(47, -20, K(DARK)[0]); p.edge().shadow(19, 0, 36, 5)
  }],
  // A rowing boat with a seat at each end; v: the colour of its stripe.
  sl_boat: [92, 44, 24, 34, (p, v) => {
    const stripe = ['#4f7fa3', '#b8604c'][v % 2]
    range(75, i => { const u = (i - 37) / 37, top = -13 - u * u * 6, low = 1 - u ** 4 * 8; for (let y = Math.round(top); y <= low; y++) { const k = (y - top) / (low - top); p.set(-18 + i, y, K(k < .18 ? SILVER : k < .42 ? stripe : CREAM)[clamp(Math.round(k < .18 ? 5 : 4 - k * 1.8 - (u > .5 ? .8 : 0)), 0, 5)]) } if (Math.abs(u) < .9) range(5, j => p.set(-18 + i, top - 1 - j * (1 - u * u), K(WOOD)[j > 3 ? 4 : 1])) })
    p.fill(-4, -18, 12, 3, WOOD, 4); p.fill(32, -18, 12, 3, WOOD, 4); p.line(12, -16, 34, -25, SILVER, 4, 2); p.edge()
  }],
  // Warm water in a ring of slate, four cells wide; the steam and the bubbles are live.
  sl_bath: [116, 70, 16, 60, p => {
    for (let y = -42; y <= 2; y++) for (let x = -10; x <= 94; x++) {
      const u = (x - 42) / 52, v = (y + 20) / 22, d = Math.hypot(u, v) + (hash3(Math.floor(Math.atan2(v, u) * 5), 4, 3) - .5) * .07
      if (d > 1) continue
      if (d > .78) { const n = Math.floor(Math.atan2(v, u) * 5.4 + 40), e = Math.abs((Math.atan2(v, u) * 5.4 + 40) % 1 - .5); p.set(x, y, K(SLATE)[clamp(Math.round(e > .43 ? 1 : 3.4 - v * .5 - u * .6 + (hash3(n, 2, 3) - .5) * 1.4), 1, 5)]) }
      else p.set(x, y, K('#7fc3bd')[d > .72 ? 1 : d > .66 ? 2 : (Math.floor(x / 5) + y) % 9 === 0 ? 5 : 3])
    }
    p.edge(); p.fill(78, -48, 12, 10, WOOD, 3); p.fill(78, -48, 12, 2, WOOD, 5); p.fill(80, -52, 8, 4, CREAM, 4); p.edge()
  }],
  // A boat that will not swim again, planted with whatever came up by itself.
  sl_planted: [96, 60, 22, 50, p => {
    p.leaves([[2, -19, 8], [16, -23, 9], [31, -22, 9], [46, -19, 8]], LEAF, 7)
    for (const [x, y, c] of [[-2, -24, PLUM], [7, -28, CREAM], [14, -31, GOLD], [22, -28, '#d98a9a'], [30, -31, CREAM], [38, -27, PLUM], [46, -25, GOLD], [52, -20, '#d98a9a']]) { p.ball(x, y, 2.6, 2.4, c); p.set(x, y, K(GOLD)[5]) }
    range(71, i => { const u = (i - 35) / 35, top = -14 - u * u * 6, low = 1 - u ** 4 * 7; for (let y = Math.round(top); y <= low; y++) { const k = (y - top) / (low - top); if (i > 48 && i < 54 && k > .5) continue; p.set(-11 + i, y, K(SILVER)[clamp(Math.round(k < .16 ? 5 : (Math.floor(k * 4) !== Math.floor(k * 4 - .2) ? 1.6 : 3.6) - (u > .5 ? .8 : 0)), 0, 5)]) } })
    range(4, i => p.line(38 + i, -7, 37 + i * 2, 1, LEAF, 2 + i % 3)); p.edge().shadow(24, 1, 36, 5)
  }],
  // Across a closed road: posts, a rope of reed with straw tufts, a lantern and a board.
  sl_shut: [100, 48, 50, 40, p => {
    for (const x of [-40, 0, 38]) p.post(x - 2, -24, 5, 24, SILVER)
    range(78, i => { const y = -20 + Math.abs(Math.sin(i / 39 * Math.PI)) * 7; p.fill(-40 + i, Math.round(y), 1, 2, DRY, i % 4 ? 3 : 5); if (i % 13 === 6) range(3, k => p.line(-40 + i, y + 2, -42 + i + k * 2, y + 9, DRY, 2 + k)) })
    p.fill(9, -30, 24, 13, WOOD, 3); p.fill(9, -30, 24, 1, WOOD, 5); p.fill(12, -26, 17, 1, DARK, 1); p.fill(12, -22, 12, 1, DARK, 1)
    p.fill(-4, -35, 9, 2, BRASS, 4); p.fill(-3, -33, 7, 9, '#ffe6a0', 4); p.fill(-3, -33, 1, 9, BRASS, 2); p.fill(3, -33, 1, 9, BRASS, 2); p.edge().shadow(0, 0, 44, 3)
  }],
  sl_rock: [44, 34, 20, 26, (p, v) => { rock(p, 0, -5, 13, 10, SLATE, v + 2); if (v % 2) rock(p, 13, -2, 8, 6, SLATE, v + 7); range(5, k => p.fill(-8 + k * 4, -12 + (k * 7) % 5, 3, 2, LEAF, 3)); p.edge().shadow(3, 0, 16, 4) }],
  // The east bridge while it is mended. A trestle with striped boards, three of them close it from side to side;
  // v: 0 plain, 1 with the board that says why, 2 with a lantern.
  sl_trestle: [52, 52, 26, 45, (p, v) => {
    for (const s of [-1, 1]) { p.line(s * 13, -20, s * 17, 0, SILVER, s < 0 ? 4 : 2, 3); p.line(s * 13, -20, s * 9, 0, SILVER, s < 0 ? 3 : 1, 2) }
    for (const [y, h] of [[-23, 7], [-12, 5]]) range(38, i => range(h, j => p.set(-19 + i, y + j, K((i + j + 40) % 12 < 6 ? '#c9564a' : CREAM)[j === 0 ? 5 : j === h - 1 ? 1 : 4])))
    if (v === 1) { p.fill(-11, -19, 23, 14, WOOD, 3); p.fill(-11, -19, 23, 2, WOOD, 5); p.fill(-8, -14, 17, 1, DARK, 1); p.fill(-8, -11, 12, 1, DARK, 1); p.set(-9, -17, K(IRON)[5]); p.set(10, -17, K(IRON)[5]) }
    if (v === 2) { p.fill(-5, -35, 10, 2, BRASS, 4); p.fill(-4, -33, 8, 10, '#ffe6a0', 4); p.fill(-4, -33, 1, 10, BRASS, 2); p.fill(3, -33, 1, 10, BRASS, 2) }
    p.edge()
  }],
  // Two cells of the bridge, seen from above; v 0: without planks, water between the beams, one new plank laid already;
  // 1: mended, the new planks still bright.
  sl_gap: [54, 78, 27, 74, (p, v) => {
    const plank = (x, hex) => { for (let y = -72; y < 0; y++) for (let i = 0; i < 6; i++) p.set(x + i, y, i === 5 ? [58, 52, 56] : K(hex)[clamp((i === 0 ? 4 : 3) + (hash3(y >> 3, x, 31) < .2 ? -1 : 0) + (y < -70 ? 1 : 0) - (y > -3 ? 2 : 0), 0, 5)]); for (const y of [-67, -6]) p.set(x + 2, y, K(IRON)[1]) }
    if (v) return range(8, n => plank(-24 + n * 6, n % 3 ? '#cfa86e' : '#d8b680'))
    for (let y = -72; y < 0; y++) for (let x = -24; x < 24; x++) { const q = hash3((x + 40) >> 3, (y + 80) >> 1, 33); p.set(x, y, K('#317caf')[y < -62 || x < -19 ? 0 : q < .12 ? 3 : q < .5 ? 2 : 1]) }
    for (const y of [-66, -38, -9]) { p.fill(-24, y, 48, 5, '#77695b', 3); p.fill(-24, y, 48, 1, '#77695b', 5); p.fill(-24, y + 4, 48, 1, '#77695b', 0); range(5, k => p.set(-19 + k * 10, y + 2, K(IRON)[4])) }
    plank(18, '#cfa86e')
  }],
  // What it is mended with: new planks in a stack, a hammer on them, a box of nails.
  sl_tools: [40, 74, 18, 66, p => {
    range(4, n => { const y = -n * 3; p.fill(-10 + n, -46 + y, 17 - n, 47, '#cfa86e', 3); p.fill(-10 + n, -46 + y, 17 - n, 1, '#cfa86e', 5); p.fill(-4 + n, -46 + y, 1, 47, '#cfa86e', 1); p.fill(2 + n, -46 + y, 1, 47, '#cfa86e', 1) })
    p.line(-1, -24, 4, -40, WOOD, 4, 3); p.fill(-1, -45, 11, 5, IRON, 4); p.fill(-1, -45, 11, 1, IRON, 5); p.fill(10, -10, 10, 8, DARK, 3); p.fill(10, -10, 10, 1, DARK, 5); range(4, k => p.set(12 + k * 2, -11 - k % 2, K(IRON)[5])); p.edge()
  }],
  // Beside the north road: round stones from the slope, piled as neatly as eggs.
  sl_pile: [48, 40, 24, 32, p => { range(4, r => range(4 - r, n => rock(p, -13.5 + r * 4.5 + n * 9, -4 - r * 6, 5.4, 4.6, ['#9aa0a4', '#a8a49a', '#8f979b'][(n + r) % 3], n * 3 + r))); p.edge().shadow(1, 0, 20, 4) }],
  // The south road under water that has come up: mud, puddles and one deep footprint.
  sl_flood: [104, 66, 52, 60, p => {
    const wet = (x, y, a, b, n) => { for (let j = -b; j <= b; j++) for (let i = -a; i <= a; i++) { const d = Math.hypot(i / a, j / b) + (hash3((i + 60) >> 2, (j + 60) >> 1, n) - .5) * .16; if (d < 1) p.set(x + i, y + j, d > .84 ? K('#6b553c')[1] : K('#6f97a6')[d > .72 ? 1 : (j + b) % 7 === 2 && hash3((i + 60) >> 3, j + 60, n) < .5 ? 5 : 3], 235) } }
    range(90, k => { const x = -40 + hash3(k, 1, 35) * 78, y = -54 + hash3(k, 2, 35) * 50; p.fill(x, y, 3 + k % 4, 1 + k % 2, '#6b553c', 2) })
    wet(-22, -34, 15, 7, 36); wet(19, -14, 18, 8, 37); wet(-14, -8, 12, 5, 38); wet(27, -44, 10, 5, 39)
    // The sole and the heel of one boot, pressed far in.
    for (const [x, y, a, b] of [[3, -38, 5, 8], [2, -25, 4, 4]]) { for (let j = -b - 2; j <= b + 1; j++) for (let i = -a - 2; i <= a + 2; i++) { const d = Math.hypot(i / (a + 1.6), j / (b + 1.6)), q = Math.hypot(i / a, j / b); if (q < 1) p.set(x + i, y + j, K('#4a3a2a')[j > b * .4 ? 3 : 1]); else if (d < 1) p.set(x + i, y + j, K('#a98d66')[i + j < 0 ? 5 : 1]) } }
    range(3, k => p.fill(0, -43 + k * 4, 7, 1, '#4a3a2a', 4))
  }],
  // The ferry: a broad wooden boat with benches for two and a partner under a roof of reed; a pole, a lantern, a pennant.
  sl_ferry: [132, 92, 66, 78, p => {
    p.post(-32, -52, 3, 40, SILVER, 0); p.post(32, -52, 3, 40, SILVER, 0)
    range(112, i => { const u = (i - 55.5) / 55.5, top = -13 - Math.abs(u) ** 3 * 9, low = 3 - u ** 6 * 10; for (let y = Math.round(top); y <= low; y++) { const k = (y - top) / (low - top); p.set(-56 + i, y, K(k < .16 ? SILVER : k < .4 ? '#3f7f8a' : k < .5 ? CREAM : '#a9764a')[clamp(Math.round(k < .16 ? 5 : 4.2 - k * 2 - (u > .6 ? .8 : 0) - ((k * 5 | 0) !== (k * 5 - .25 | 0) ? .8 : 0)), 0, 5)]) } if (Math.abs(u) < .93) range(6, j => p.set(-56 + i, top - 1 - j * (1 - u * u * .8), K(WOOD)[j > 4 ? 4 : 1])) })
    for (const x of [-26, -2, 20]) { p.fill(x, -25, 15, 4, WOOD, 4); p.fill(x, -25, 15, 1, WOOD, 5); p.fill(x, -21, 15, 3, WOOD, 1) }
    for (const x of [-36, 36]) p.post(x - 1, -50, 3, 36, SILVER, 0)
    for (let y = -72; y < -46; y++) { const k = (y + 72) / 26, half = 27 + k * 17; for (let x = -half; x <= half; x++) p.set(x, y, K(DRY)[clamp(Math.round(4.3 - (x / half + 1) * .7 - ((y + 80) % 8 === 7 ? 1.4 : 0) - hash3((x + 60) >> 1, (y + 90) >> 2, 41)), 1, 5)]) }
    p.fill(-26, -74, 53, 3, SILVER, 4); range(30, k => p.fill(-44 + k * 3, -46, 2, 2 + k % 3, DRY, 2))
    p.line(46, -8, 58, -60, WOOD, 4, 2); p.post(-49, -44, 2, 30, WOOD, 0); p.poly([[-47, -44], [-34, -40], [-47, -35]], '#d9695a', 4)
    p.fill(-42, -36, 7, 2, BRASS, 4); p.fill(-41, -34, 5, 7, '#ffe6a0', 4); p.edge()
  }],
}
