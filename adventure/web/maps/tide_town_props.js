// What stands about in Tide Town: harbour gear, gardens, washing. The origin is the ground in the
// middle of the first cell. Colours of the two players' things come in as the variant.
import { K, WOOD, DARK, GREY, STONE, CREAM, RED, BLUE, GOLD, STRAW, LEAF, IRON, BLEACH, TAN, clamp, hash3, rock } from './pix.js'
import { barrel, boards, bush, crate, float, awning, home, longRoof } from './tide_town_houses.js'

const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
const TEAL = '#3f8f92', ROSE = '#e58fa8', LILAC = '#b79cf0', NET = '#c9b48a', STEM = '#4f8a45'
const mesh = (p, x0, x1, top, low, hex = NET) => { for (let x = x0; x <= x1; x++) for (let y = Math.round(top(x)); y <= low(x); y++) if ((x + y + 400) % 6 === 0 || (x - y + 400) % 6 === 0 || y > low(x) - 1.3) p.set(x, y, K(hex)[(x + y) % 3 ? 3 : 4]) }
const rope = (p, x, y, r, hex = TAN) => { p.ball(x, y, r, r * .5, hex); range(3, k => p.line(x - r + k, y - r * .3 + k * 1.6, x + r - k, y - r * .3 + k * 1.6, hex, 1)); p.ball(x, y - 1, r * .35, r * .2, DARK, { flat: 1 }) }
const blossom = (p, x, y, hex, big = 0) => { p.fill(x - 1, y, 3, 1, hex, 3); p.fill(x, y - 1, 1, 3, hex, 4); if (big) { p.fill(x - 1, y - 1, 3, 3, hex, 4); p.fill(x - 2, y, 5, 1, hex, 3); p.fill(x, y - 2, 1, 5, hex, 3) } p.set(x, y, K(GOLD)[5]) }
const fish = (p, x, y, w, hex) => { p.ball(x, y, w, w * .45, hex); p.poly([[x + w - 1, y], [x + w + 3, y - 2.5], [x + w + 3, y + 2.5]], hex, 2); p.set(x - w + 2, y - 1, [30, 30, 40]) }

// The hull of a boat lying to the right of (x, y), its water line at y. Rows of planks, a rail and
// the inside. `coat(k)` is the colour of the k-th board of the hull, from bow to stern.
export function hull(p, x, y, w, h, coat, { rail = CREAM, inside = WOOD } = {}) {
  for (let i = 0; i <= w; i++) {
    const u = i / w, bow = Math.max(0, .24 - u) / .24, stern = Math.max(0, u - .9) / .1, top = -h - bow * bow * h * .75 - stern * 3, low = -bow * bow * h * .5
    for (let j = Math.round(top); j <= low; j++) {
      const k = (j - top) / (low - top), v = 4.3 - k * 2 - (u > .85 ? .8 : 0) + (bow > .4 ? .4 : 0) - (Math.floor(k * 4) !== Math.floor(k * 4 - .2) ? .9 : 0) - (hash3(i >> 3, Math.floor(k * 4), 5) < .2 ? .5 : 0)
      p.set(x + i, y + j, K(k < .16 ? rail : coat(Math.min(7, Math.floor(u * 8)), k))[clamp(Math.round(k < .16 ? 5 - k * 8 : v), 0, 5)])
    }
    if (u > .1 && u < .96) range(4, j => p.set(x + i, y + top - 1 - j + (j > 2 ? 1 : 0), K(inside)[j === 3 ? 5 : j > 1 ? 1 : 2]))
  }
}
const PAINT = ['#e8b33c', '#4f9fd0', '#c9b79a']   // first player, second player, bare wood
const boats = [
  p => { // the big fishing boat with a wheelhouse, mast and nets
    hull(p, -50, 0, 104, 17, (k, q) => q > .72 ? '#b9483c' : '#3f7fa8')
    p.fill(8, -46, 28, 27, CREAM, 4); p.fill(8, -46, 28, 3, CREAM, 2); p.fill(31, -46, 5, 27, CREAM, 2); p.fill(5, -50, 34, 5, RED, 4); p.fill(5, -46, 34, 1, RED, 1)
    for (const x of [11, 21]) { p.fill(x, -41, 8, 9, DARK, 2); p.fill(x + 1, -40, 6, 7, '#8fc7d8', 3); p.fill(x + 1, -40, 3, 2, '#8fc7d8', 5) }
    p.post(-10, -84, 3, 66, WOOD, .1); p.line(-9, -80, -44, -26, DARK, 3); p.line(-9, -80, 46, -24, DARK, 3); p.line(-9, -56, 22, -68, WOOD, 3, 2)
    p.poly([[-7, -84], [8, -80], [-7, -76]], RED, 4); mesh(p, -34, -12, x => -36 + Math.abs(x + 23) * .5, () => -20); range(3, k => float(p, -31 + k * 9, -23, 2.6, [GOLD, RED, TEAL][k])); rope(p, 45, -21, 5)
    p.fill(-46, -22, 9, 2, CREAM, 5)
  },
  p => { // a small green dinghy with oars
    hull(p, -28, 0, 56, 11, (k, q) => q > .7 ? CREAM : '#4f9a78'); p.line(-14, -13, 20, -19, WOOD, 4, 2); p.ball(22, -19, 4, 2, WOOD); p.fill(-4, -14, 14, 2, WOOD, 4); crate(p, 9, -11, 10, 7)
  },
  p => { // a sailing boat with a patched red sail
    hull(p, -32, 0, 64, 12, (k, q) => q > .7 ? '#8c4a3c' : '#f0e4cc'); p.post(-3, -76, 3, 64, WOOD, .1)
    for (let y = -74; y < -16; y++) { const u = (y + 74) / 58, w = 6 + u * 27, b = Math.sin(u * 3.1) * 4; for (let i = 0; i < w + b; i++) p.set(1 + i, y, K('#d0604a')[clamp(Math.round(4 - i / (w + b) * 1.8 - (y % 14 === 0 ? 1.2 : 0)), 0, 5)]) }
    for (let y = -64; y < -16; y++) { const w = (y + 64) / 48 * 22; for (let i = 0; i < w; i++) p.set(-5 - i, y, K(CREAM)[i > w - 2 ? 2 : 4]) }
    p.fill(12, -42, 9, 9, GOLD, 4); p.fill(12, -42, 9, 1, GOLD, 2)
  },
]
// The boat the players paint: eight boards, one digit each (0 first player, 1 second, 2 bare).
const painted = (p, v, x = -29, y = 0) => { hull(p, x, y, 58, 13, k => PAINT[Math.floor(v / 3 ** k) % 3], { rail: BLEACH }); p.fill(x + 24, y - 16, 14, 2, WOOD, 4) }

const CROP = [
  (p, x) => { p.ball(x, -5, 6, 5, '#8fbf5f', { noise: .9 }); p.ball(x, -7, 3, 2.6, '#c5dd93', { noise: .6 }) },
  (p, x, n) => { range(5, k => p.line(x, -2, x - 5 + k * 2.5, -9 - (k % 2) * 3, STEM, k % 2 ? 4 : 3)); p.fill(x - 1, -3, 3, 3, '#e58a2e', 4) },
  (p, x, n) => { p.post(x, -23, 1, 23, WOOD, 0); p.leaves([[x, -8, 5], [x, -15, 4.4]], LEAF, n + 2); for (const [a, b] of [[-3, -7], [3, -11], [-1, -16]]) p.ball(x + a, b, 1.9, 1.9, RED) },
]
export const PROPS = {
  tide_home: home,
  tt_lamp: [38, 66, 18, 60, (p, v) => {
    const I = '#4f6470'
    if (v === 0) {   // a street lamp whose bracket is a leaping fish
      p.post(-2, -44, 4, 44, I, .05); p.fill(-4, -4, 8, 4, I, 3); p.fill(-4, -4, 8, 1, I, 5); p.fill(-3, -24, 6, 2, GOLD, 3)
      p.line(0, -46, 10, -46, I, 4, 2); fish(p, 1, -48, 4, I); p.fill(6, -44, 9, 2, I, 2)
    } else if (v === 1) {   // on the quay: a ship's lantern on a tarred post, with a coil and a net float
      p.post(-3, -50, 6, 50, DARK); p.fill(-4, -52, 8, 3, DARK, 4); p.line(0, -47, 11, -47, DARK, 3, 3); p.line(1, -38, 8, -46, DARK, 2, 2)
      for (const y of [-20, -18, -16]) p.fill(-4, y, 8, 1, TAN, y === -18 ? 3 : 4); float(p, -8, -24, 4, RED); p.fill(5, -45, 11, 2, IRON, 2)
    } else {   // in the gardens: a turned wooden post with a rose climbing it
      p.post(-2, -42, 4, 42, CREAM, .05); p.fill(-4, -5, 8, 5, STONE, 4); p.ball(0, -44, 3, 3, CREAM); p.line(0, -45, 10, -45, CREAM, 4, 2); p.line(1, -38, 6, -44, CREAM, 2)
      range(11, k => { const x = Math.sin(k * 1.1) * 4; p.ball(x, -3 - k * 3, 2.4, 2, LEAF, { noise: .7 }); if (k % 3 === 1) blossom(p, Math.round(x + 1), -4 - k * 3, ROSE, 1) }); p.fill(6, -44, 9, 2, CREAM, 2)
    }
    p.fill(7, -42, 7, 9, '#ffe9a8', 4); p.fill(7, -42, 1, 9, I, 3); p.fill(13, -42, 1, 9, I, 1); p.fill(6, -33, 9, 2, I, 3)
    p.edge().shadow(3, 0, 8, 3)
  }],
  tt_stack: [60, 52, 14, 44, (p, v) => {
    if (v === 0) { crate(p, -10, 0, 19, 14); crate(p, 11, 0, 18, 13, BLEACH); crate(p, -3, -14, 18, 12); p.ball(3, -27, 5, 2.4, '#8fb8c8'); p.ball(9, -27, 4, 2.2, '#c98a7a') }
    if (v === 1) { barrel(p, 0, 0); barrel(p, 17, 1, TAN); rope(p, 32, -2, 7) }
    if (v === 2) { crate(p, -9, 0, 20, 12, BLEACH); range(5, k => fish(p, -4 + (k % 3) * 5, -13 - (k > 2 ? 3 : 0), 4, ['#8fb8c8', '#7aa5bd', '#d59a86'][k % 3])); p.poly([[14, 0], [32, 0], [29, -17], [17, -17]], '#d9c49a', x => x < 20 ? 4 : 3); p.fill(18, -20, 10, 4, '#d9c49a', 4); p.fill(18, -17, 10, 1, WOOD, 2) }
    if (v === 3) { rope(p, 0, -3, 9); float(p, 16, -6, 6, RED); float(p, 26, -5, 5, GOLD); p.line(8, -1, 34, -1, TAN, 2) }
    p.edge().shadow(9, 0, 24, 5)
  }],
  tt_nets: [92, 66, 18, 58, (p, v) => {
    if (!v) { // a rack of drying nets
      for (const x of [-8, 28, 62]) p.post(x, -46, 3, 46, WOOD); p.plank(-12, -47, 80, 3, WOOD, 4)
      mesh(p, -10, 28, () => -44, x => -10 - 12 * Math.sin((x + 10) / 38 * 3.1)); mesh(p, 31, 64, () => -44, x => -20 + 13 * Math.sin((x - 31) / 33 * 3.1), '#7fa39a')
      range(6, k => float(p, -6 + k * 14, -14 - (k % 2) * 5, 3.4, [RED, GOLD, TEAL][k % 3])); p.edge(.5).shadow(26, 0, 42, 5)
    } else { // nets being mended: a low trestle, a heap of net with corks, a stool and a basket of twine
      for (const x of [-8, 34]) { p.line(x, 0, x + 6, -26, DARK, 3, 3); p.line(x + 12, 0, x + 6, -26, DARK, 2, 3) } p.plank(-9, -29, 58, 4, WOOD, 4)
      mesh(p, -4, 42, () => -27, x => -9 + 7 * Math.sin((x + 4) / 46 * 6), '#d9a77a'); p.poly([[8, -27], [21, -27], [25, -9], [6, -11]], TEAL, (x, y) => (x + y) % 5 === 0 || (x - y + 90) % 5 === 0 ? 5 : 1)
      range(5, k => p.ball(-2 + k * 11, -8 + (k % 2) * 3, 2.6, 2, TAN)); p.ball(58, -4, 8, 5, STRAW, { noise: .5 }); p.ball(55, -8, 3.4, 3, RED); p.ball(61, -8, 3.4, 3, CREAM); p.line(61, -10, 49, -19, CREAM, 4)
      p.edge(.5).shadow(26, 0, 42, 5)
    }
  }],
  tt_line: [70, 54, 10, 48, p => { for (const x of [0, 48]) { p.post(x - 1, -40, 3, 40, WOOD); p.line(x - 5, -39, x + 5, -39, WOOD, 3, 2) } p.poly([[17, 0], [31, 0], [34, -9], [14, -9]], STRAW, x => x < 22 ? 4 : 3); p.ball(24, -10, 8, 3, CREAM); p.edge().shadow(24, 0, 28, 4) }],
  tt_crane: [96, 118, 56, 110, p => { // the old wooden harbour crane; its hook is drawn live
    p.fill(-10, -8, 44, 8, STONE, 3); p.fill(-10, -8, 44, 2, STONE, 5); p.post(8, -86, 7, 80, WOOD, .2); p.line(-2, -8, 10, -40, DARK, 3, 3); p.line(26, -8, 13, -40, DARK, 2, 3)
    p.line(12, -52, -44, -98, WOOD, 4, 4); p.line(12, -48, -44, -94, WOOD, 2, 2); p.line(11, -84, -43, -98, IRON, 3); p.ball(-45, -97, 4, 4, IRON); p.ball(12, -88, 5, 4, GOLD); p.line(16, -80, 30, -14, IRON, 2)
    p.ball(30, -20, 9, 9, WOOD); p.ball(30, -20, 5, 5, DARK); p.ball(30, -20, 2, 2, GOLD); p.line(30, -20, 37, -28, IRON, 4, 2)
    p.edge().shadow(12, 0, 28, 5)
  }],
  tt_market: [90, 78, 16, 70, p => { // the fish stand: ice, today's catch and a slate
    for (const x of [-10, 56]) p.post(x, -54, 3, 54, WOOD); p.plank(-12, -19, 74, 19, '#5f97a8', 3); range(12, k => p.fill(-12 + k * 6, -18, 1, 18, '#5f97a8', 1))
    p.fill(-12, -28, 74, 9, '#dcecf0', 4); for (let i = 0; i < 74; i++) if (hash3(i, 2, 4) < .5) p.fill(-12 + i, -28 + hash3(i, 3, 1) * 7, 2, 1, '#dcecf0', 5)
    range(4, k => fish(p, -4 + k * 13, -25 + (k % 2) * 3, 6, ['#7aa5bd', '#d98a78', '#8fb8a0', '#7aa5bd'][k])); p.ball(51, -25, 5, 4, '#d8553f'); p.line(46, -29, 48, -26, '#d8553f', 4); p.line(56, -29, 54, -26, '#d8553f', 4)
    p.fill(17, -16, 17, 12, DARK, 3); p.fill(18, -15, 15, 10, '#35504c', 2); fish(p, 24, -11, 4, CREAM); p.fill(20, -7, 10, 1, CREAM, 3)
    awning(p, -14, -62, 78, 14, '#4f8fa8', CREAM, 7); p.edge().shadow(25, 0, 42, 6)
  }],
  tt_scale: [44, 72, 20, 66, p => { // the big market scale; the needle is drawn live
    p.fill(-16, -6, 32, 6, IRON, 2); p.fill(-16, -6, 32, 2, IRON, 4); p.post(-3, -40, 6, 34, IRON, .05); p.ball(0, -49, 13, 13, GOLD, { flat: .3 }); p.ball(0, -49, 10.5, 10.5, CREAM, { flat: .8, lo: 4 })
    range(9, k => { const a = -2.4 + k * .6; p.set(Math.sin(a) * 9, -49 - Math.cos(a) * 9, K(DARK)[1]) }); p.ball(0, -63, 3, 3, GOLD); p.edge().shadow(2, 0, 18, 4)
  }],
  tt_grill: [66, 72, 18, 64, p => { // the skewer stand: a long tray for the charcoal stays empty
    for (const x of [-12, 34]) p.post(x, -50, 3, 50, WOOD); p.plank(-10, -17, 45, 17, '#a9583e', 3); range(8, k => p.fill(-10 + k * 6, -16, 1, 16, '#a9583e', 1)); p.fill(-7, -28, 39, 11, IRON, 2); p.fill(-7, -28, 39, 2, IRON, 4); p.fill(-4, -25, 33, 5, '#35303a', 2); range(8, k => p.line(-3 + k * 4.4, -26, -3 + k * 4.4, -20, IRON, 3))
    p.fill(4, -12, 16, 9, CREAM, 4); p.line(6, -8, 18, -8, WOOD, 3); range(3, k => p.ball(9 + k * 3.4, -8, 1.8, 1.8, [RED, GOLD, '#c98a43'][k]))
    awning(p, -16, -60, 57, 12, RED, GOLD, 6); p.edge().shadow(13, 0, 32, 5)
  }],
  tt_bollard: [26, 24, 12, 18, p => { p.fill(-6, -4, 12, 4, IRON, 2); p.post(-4, -11, 8, 8, IRON, .05); p.ball(0, -12, 6, 3, IRON); range(3, k => p.line(-5, -7 + k * 2, 5, -6 + k * 2, TAN, 4 - k)); p.line(4, -3, 11, 4, TAN, 3, 2); p.edge().shadow(2, 0, 8, 3) }],
  tt_pots: [48, 44, 16, 38, p => { const pot = (x, y) => { p.ball(x, y - 6, 10, 9, '#8a6a48', { flat: 1, lo: 1 }); for (let j = 0; j < 14; j++) for (let i = -9; i <= 9; i++) if (Math.hypot(i / 10, (13 - j - 6) / 9) < 1 && ((i + j) % 4 === 0 || (i - j + 40) % 4 === 0)) p.set(x + i, y - 13 + j, K(NET)[4]); p.fill(x - 10, y - 2, 21, 2, WOOD, 3) }; pot(0, 0); pot(19, 0); pot(10, -13); float(p, -7, -3, 3, RED); p.edge().shadow(9, 0, 22, 4) }],
  tt_winch: [44, 50, 18, 42, p => { for (const x of [-11, 9]) { p.line(x, 0, x + 1, -20, DARK, 3, 3) } p.ball(0, -17, 9, 7, TAN); range(4, k => p.line(-6 + k * 3, -23, -7 + k * 3, -11, TAN, 1)); p.fill(8, -18, 5, 3, IRON, 3); p.edge().shadow(1, 0, 15, 4) }],
  tt_slip: [86, 58, 42, 48, (p, v) => { // the boat being repaired, on its trestles; v: which boards are painted
    for (const x of [-24, 10]) { p.line(x, 0, x + 6, -16, DARK, 3, 3); p.line(x + 14, 0, x + 8, -16, DARK, 2, 3); p.fill(x - 1, -17, 17, 3, WOOD, 4) }
    painted(p, v, -30, -17); p.post(30, -8, 8, 8, IRON); p.fill(31, -10, 6, 2, PAINT[0], 4); p.post(-39, -7, 7, 7, IRON); p.fill(-38, -9, 5, 2, PAINT[1], 4); p.line(33, -10, 37, -17, WOOD, 4, 2)
    p.edge().shadow(0, 0, 36, 5)
  }],
  tt_painted: [72, 40, 36, 32, (p, v) => { painted(p, v); p.edge() }],
  tt_boat: [124, 104, 60, 94, (p, v) => { boats[v % 3](p); p.edge() }],
  tt_upturned: [72, 46, 14, 38, (p, v) => {
    if (v) { // an old boat that became a flower bed
      hull(p, -10, 0, 58, 11, (k, q) => q > .7 ? '#8c5a4a' : '#d9b45e', { rail: BLEACH, inside: '#8a6242' }); p.fill(8, -5, 7, 2, DARK, 1); p.fill(9, -4, 3, 3, DARK, 0)
      p.leaves([[4, -16, 7], [17, -17, 8], [31, -16, 7], [41, -15, 5]], LEAF, 5); range(9, k => blossom(p, -1 + k * 5, -18 - (k % 3) * 4, [ROSE, CREAM, LILAC, GOLD][k % 4], 1)); range(3, k => p.line(-6 + k * 3, -9, -9 + k, -1, LEAF, 3))
    } else { for (let x = -10; x <= 48; x++) { const u = (x - 19) / 30, top = -20 * Math.sqrt(Math.max(0, 1 - u * u * .92)); for (let y = Math.round(top); y <= 0; y++) { const k = (y - top) / (1 - top), row = Math.floor(k * 4); p.set(x, y, K(row === 3 ? CREAM : '#6f9fb0')[clamp(Math.round(4.4 - k * 2 - u * .8 - (k * 4 % 1 < .2 ? 1 : 0)), 0, 5)]) } } p.line(-8, -7, 46, -7, DARK, 2); p.plank(2, -12, 9, 4, BLEACH, 4) }
    p.edge().shadow(20, 0, 34, 5)
  }],
  tt_anchor: [64, 62, 20, 54, p => { // the old anchor in the square, on a stone with a wreath of flowers
    p.fill(-12, -10, 48, 10, STONE, 3); p.fill(-12, -10, 48, 2, STONE, 5); p.fill(-9, -14, 42, 5, STONE, 4); p.fill(-9, -10, 42, 1, STONE, 1)
    const A = '#4f6470'; p.ball(12, -46, 5, 5, A); p.ball(12, -46, 2.4, 2.4, '#9cc76e', { flat: 1 }); range(5, j => range(5, i => Math.hypot(i - 2, j - 2) < 2.4 && p.cut(10 + i, -48 + j))); p.post(10, -42, 5, 28, A, .1); p.fill(1, -39, 23, 4, WOOD, 4); p.fill(1, -36, 23, 1, WOOD, 1)
    for (let a = .25; a < 2.9; a += .04) p.ball(12 + Math.cos(a) * 17, -28 + Math.sin(a) * 13, 2.4, 2.4, A); p.poly([[-9, -27], [0, -22], [-8, -15]], A, 4); p.poly([[33, -27], [24, -22], [32, -15]], A, 2)
    range(9, k => blossom(p, -8 + k * 5, -12 - (k % 2) * 2, [RED, CREAM, GOLD][k % 3], k % 2)); p.edge().shadow(13, 0, 30, 6)
  }],
  tt_bunting: [20, 78, 9, 72, p => { p.post(-1, -66, 3, 66, WOOD, .1); p.ball(0, -67, 3, 3, GOLD); p.fill(-4, -3, 9, 3, STONE, 4); p.edge().shadow(2, 0, 6, 2) }],
  tt_saw: [96, 40, 16, 34, p => { p.poly([[14, 0], [34, 0], [27, -14], [21, -14]], WOOD, x => x < 22 ? 4 : 2); p.fill(12, -2, 24, 2, STONE, 3); p.edge().shadow(24, 0, 36, 5) }],
  tt_board: [64, 74, 18, 66, p => { // stick your face through: a captain and a mermaid, the holes stay open
    p.fill(-14, -62, 52, 58, WOOD, 2); for (let y = -60; y < -6; y++) for (let x = -12; x < 36; x++) p.set(x, y, K(y < -30 + Math.sin(x * .4) ? '#a8dcec' : '#4f9fc0')[y > -30 && (x + y * 2 + 200) % 13 < 2 ? 5 : 3]); p.ball(29, -54, 4, 4, GOLD)
    p.poly([[-7, -34], [11, -34], [13, -7], [-9, -7]], '#35507a', x => x < 0 ? 4 : 3); range(3, k => p.fill(1, -29 + k * 6, 2, 2, GOLD, 5)); p.fill(-7, -56, 18, 5, CREAM, 5); p.fill(-6, -51, 16, 2, '#35507a', 2); p.fill(1, -54, 2, 2, GOLD, 4)
    p.poly([[17, -34], [31, -34], [30, -20], [34, -8], [22, -8], [19, -20]], '#4fae98', (x, y) => (x + y) % 4 === 0 ? 5 : 3); p.fill(19, -31, 4, 4, ROSE, 4); p.fill(26, -31, 4, 4, ROSE, 4); p.ball(24, -44, 11, 11, '#d8743c', { flat: .5 }); p.fill(13, -42, 4, 16, '#d8743c', 3); p.fill(31, -42, 4, 16, '#d8743c', 2)
    for (const x of [2, 24]) for (let j = -9; j <= 9; j++) for (let i = -8; i <= 8; i++) if ((i / 8) ** 2 + (j / 9) ** 2 < 1) p.cut(x + i, -42 + j)
    p.fill(-14, -6, 52, 3, WOOD, 1); for (const x of [-11, 31]) p.fill(x, -4, 5, 4, WOOD, 3); p.edge(.5).shadow(12, 0, 28, 4)
  }],
  tt_table: [80, 78, 26, 68, (p, v) => {
    if (!v) { // a round table under a parasol, two stools in front
      p.post(11, -58, 3, 44, WOOD, .05); for (let x = -20; x <= 44; x++) { const u = (x - 12) / 32, top = -66 + 15 * u * u, low = -50 + Math.abs(Math.sin((x + 20) / 64 * Math.PI * 5)) * 3; for (let y = Math.round(top); y < low; y++) p.set(x, y, K(Math.floor((x + 20) / 13) % 2 ? CREAM : RED)[clamp(Math.round(4.6 - u * 1.2 - (y - top) * .07), 1, 5)]) }
      for (const x of [-14, 38]) { p.post(x - 2, -7, 4, 9, WOOD); p.ball(x, -7, 7, 3, WOOD, { flat: .7 }) }
      p.ball(12, -18, 19, 6, CREAM, { flat: .6 }); p.fill(-6, -17, 37, 3, CREAM, 2); p.post(10, -14, 5, 14, WOOD); p.fill(4, -2, 17, 2, WOOD, 2); p.ball(3, -22, 4, 2.4, '#dda253'); p.fill(18, -25, 5, 5, '#8fb8c8', 4); p.set(23, -23, K('#8fb8c8')[2]); blossom(p, 12, -25, ROSE, 1)
      return p.edge().shadow(12, 0, 24, 5)
    }
    // a long table with a checked cloth, two benches and a vine over it
    for (const x of [-22, 45]) p.post(x, -48, 3, 48, WOOD); p.plank(-24, -50, 75, 3, WOOD, 4); p.leaves([[-16, -50, 7], [-3, -52, 6], [11, -51, 7], [27, -52, 6], [42, -50, 7]], '#6aa84c', 9); range(6, k => { const x = -14 + k * 11; range(5, q => p.ball(x + (q % 2) * 3 - 1, -43 + q * 2, 1.7, 1.7, '#7a5aa0')) })
    p.plank(-17, -26, 58, 4, WOOD, 3); for (let y = -23; y < -11; y++) for (let x = -14; x < 39; x++) p.set(x, y, K((x + 200 >> 2) + (y + 200 >> 2) & 1 ? CREAM : '#6fa07c')[y < -21 ? 5 : y > -14 ? 2 : 4]); for (const x of [-12, 34]) p.post(x, -11, 3, 11, WOOD)
    p.ball(-4, -25, 5, 2.4, '#dda253'); p.ball(7, -26, 4, 3, RED); p.fill(17, -31, 5, 8, '#8fc7d8', 4); p.ball(29, -25, 5, 2, CREAM); p.plank(-16, -7, 57, 3, WOOD, 4); for (const x of [-12, 34]) p.fill(x, -4, 3, 5, DARK, 3)
    p.edge().shadow(12, 1, 34, 5)
  }],
  tt_chess: [36, 34, 17, 28, p => { p.ball(0, -14, 13, 5, WOOD, { flat: .6 }); p.post(-2, -11, 5, 11, WOOD); p.fill(-6, -1, 12, 2, WOOD, 2); for (let j = 0; j < 4; j++) for (let i = 0; i < 6; i++) p.fill(-6 + i * 2, -17 + j * 1.5, 2, 2, (i + j) % 2 ? CREAM : DARK, 4); for (const [x, c] of [[-5, RED], [0, CREAM], [4, RED], [2, CREAM]]) p.fill(x, -19, 2, 3, c, 4); p.edge().shadow(1, 0, 12, 3) }],
  tt_weather: [40, 58, 18, 52, p => { // Acheng's little white hut for the thermometer
    for (const x of [-9, 7]) p.post(x, -20, 3, 20, CREAM, 0); p.fill(-12, -40, 24, 20, CREAM, 4); range(5, k => p.fill(-10, -37 + k * 3.4, 20, 1, CREAM, 1)); p.poly([[-15, -40], [15, -40], [10, -46], [-10, -46]], '#5f7387', 3); p.fill(-3, -36, 6, 12, '#8fc7d8', 3); p.fill(0, -33, 1, 8, RED, 3); p.fill(12, -14, 6, 14, '#8fc7d8', 4); p.fill(12, -7, 6, 7, BLUE, 3); p.edge().shadow(3, 0, 15, 4)
  }],
  tt_bell: [44, 78, 20, 70, p => { for (const x of [-14, 11]) { p.post(x, -56, 4, 56, WOOD) } p.plank(-18, -60, 40, 5, WOOD, 4); p.poly([[-20, -60], [22, -60], [14, -68], [-12, -68]], TEAL, x => x < -4 ? 4 : 3); p.line(-12, -20, -4, -36, DARK, 2, 2); p.fill(-14, -10, 29, 3, WOOD, 3); p.edge().shadow(1, 0, 18, 4) }],
  tt_bed: [84, 38, 16, 32, (p, v) => { // a vegetable bed, three cells long
    p.fill(-12, -7, 72, 9, '#8a6242', 2); for (let i = 0; i < 72; i++) if (hash3(i, 1, v) < .5) p.fill(-12 + i, -6 + hash3(i, 2, v) * 6, 2, 1, '#8a6242', hash3(i, 3, v) < .5 ? 1 : 4); p.plank(-13, 0, 74, 4, WOOD, 3); range(6, k => CROP[v % 3](p, -5 + k * 11.5 | 0, k)); p.edge().shadow(24, 2, 40, 4)
  }],
  tt_flowers: [40, 46, 19, 40, (p, v) => { // tall garden flowers by a wall
    p.leaves([[-7, -5, 7], [6, -5, 7], [0, -8, 7]], LEAF, v + 4); const C = [[ROSE, CREAM], [LILAC, '#7f9fe0'], [GOLD, '#e8743c'], [RED, ROSE]][v % 4]
    range(7, k => { const x = -13 + k * 4.4, h = 14 + hash3(k, v, 3) * 20; p.line(x, -4, x, -h, STEM, 3); if (v % 4 < 2) range(4, q => blossom(p, Math.round(x) + (q % 2 ? 1 : -1), Math.round(-h + q * 4), C[(k + q) % 2], q > 0 && q % 2)); else blossom(p, Math.round(x), Math.round(-h), C[k % 2], 1) }); p.edge(.5).shadow(1, 0, 15, 4)
  }],
  tt_tub: [36, 36, 17, 30, (p, v) => { p.post(-9, -10, 19, 10, WOOD); p.fill(-10, -11, 21, 2, IRON, 3); p.fill(-9, -4, 19, 1, IRON, 2); bush(p, 0, -11, 8, v + 1, LEAF, [RED, GOLD, ROSE, LILAC][v % 4]); p.edge().shadow(2, 0, 12, 3) }],
  tt_fence: [34, 26, 15, 20, (p, v) => { for (const y of [-12, -6]) p.plank(-12, y, 24, 2, CREAM, 4); for (const x of [-11, -3, 5]) { p.fill(x, -16, 4, 16, CREAM, 4); p.fill(x + 3, -15, 1, 15, CREAM, 2); p.fill(x + 1, -17, 2, 1, CREAM, 5) } range(3, k => blossom(p, -8 + k * 8, -2 - (k + v) % 2 * 4, [ROSE, GOLD, LILAC][(k + v) % 3], 1)); p.edge().shadow(1, 0, 13, 2) }],
  tt_apple: [76, 80, 37, 72, (p, v) => { p.post(-4, -26, 8, 26, '#8a6242', .3); p.line(-1, -20, -13, -34, '#8a6242', 2, 3); p.line(2, -22, 14, -36, '#8a6242', 2, 3); p.leaves([[0, -48, 19], [-15, -38, 13], [16, -39, 13], [1, -33, 14]], '#6aa84c', v + 11); range(8, k => p.ball(-24 + hash3(k, v, 6) * 48, -34 - hash3(k, v, 9) * 24 + (k % 2) * 6, 3, 3, v % 2 ? '#e8b33c' : RED)); p.edge().shadow(2, 0, 24, 6) }],
  tt_ribbon: [26, 22, 12, 60, p => { p.fill(-7, -52, 14, 3, '#e4574a', 4); p.poly([[-1, -51], [-9, -56], [-9, -46]], '#e4574a', 3); p.poly([[1, -51], [9, -56], [9, -46]], '#e4574a', 5); p.line(-1, -49, -5, -41, '#e4574a', 3, 2); p.line(1, -49, 5, -42, '#e4574a', 4, 2); p.edge(.5) }],
  tt_grass: [48, 40, 23, 32, (p, v) => { // beach grass on a little dune: arching blades with straw-coloured ears
    for (let x = -18; x <= 18; x++) { const h = 6 * Math.sqrt(1 - (x / 18.5) ** 2); for (let y = Math.round(-h); y <= 1; y++) p.set(x, y, K('#e6cf98')[y < -h + 1 ? 5 : x > 9 ? 2 : 3]) }
    range(26, k => { const x = -13 + k * 1.05, h = 11 + hash3(k, v, 2) * 14, lean = (hash3(k, v, 5) - .38) * 17; let a = x, b = -3; range(8, q => { const u = (q + 1) / 8, m = x + lean * u * u, n = -3 - h * (u - u * u * .22); p.line(a, b, m, n, k % 4 === 0 ? '#d9cf8a' : k % 3 ? '#9dae68' : '#7f9a58', q > 4 ? 4 : 3); a = m; b = n }); if (k % 5 === 1) p.line(a, b, a + Math.sign(lean) * 2, b - 5, '#d9bd7a', 4, 2) })
    if (v === 1) range(4, k => { p.ball(-10 + k * 7, -4 - (k % 2) * 3, 2.6, 2.4, '#8fa6d0'); p.fill(-11 + k * 7, -7 - (k % 2) * 3, 1, 2, '#c9d6ee', 5) })
    if (v === 2) { p.ball(9, -1, 3.4, 2.4, '#f3dcc8'); p.line(9, -3, 9, 0, '#c98a7a', 3) }
    p.edge(.5).shadow(0, 1, 18, 3)
  }],
  tt_tuft: [44, 38, 22, 32, (p, v) => { // tall meadow grass, dense enough to hide somebody small
    p.leaves([[-9, -4, 6], [1, -5, 7], [10, -4, 6]], '#5f9a44', v + 3)
    range(30, k => { const x = -15 + k * 1.03, h = 13 + hash3(k, v, 2) * 13, lean = (hash3(k, v, 5) - .5) * 13; let a = x, b = 0; range(8, q => { const u = (q + 1) / 8, m = x + lean * u * u, n = -h * (u - u * u * .2); p.line(a, b, m, n, k % 3 ? '#5f9a44' : '#7fb552', q > 4 ? 5 : q > 2 ? 4 : 2); a = m; b = n }) })
    range(3, k => blossom(p, -9 + k * 9, -9 - (k + v) % 3 * 4, [CREAM, LILAC, GOLD][(k + v) % 3], 0)); p.edge(.5).shadow(0, 1, 17, 3)
  }],
  tt_shells: [84, 34, 14, 24, p => { // shells in order of size; the ring for the largest one is empty
    range(5, k => { const x = -7 + k * 11 + k, r = 2.2 + k * .9, C = [CREAM, ROSE, '#e8b98a', LILAC, '#f0d6a8'][k]; p.ball(x, -3, r + 1.2, r, C, { flat: .3 }); range(3, q => p.line(x, -1, x + (q - 1) * r * .8, -3 - r * .8, C, 1)) })
    for (let a = 0; a < 6.28; a += .16) p.fill(Math.round(58 + Math.cos(a) * 9), Math.round(-3 + Math.sin(a) * 5), 1, 1, '#a5854f', 2)
    p.edge(.35)
  }],
  tt_tail: [56, 40, 28, 30, p => { // a mound of sand; the tail that sticks out of it is drawn live
    for (let x = -18; x <= 18; x++) { const h = 13 * Math.sqrt(1 - (x / 18.5) ** 2); for (let y = Math.round(-h); y <= 1; y++) p.set(x, y, K('#e6cf98')[y < -h + 2 ? 5 : x > 8 ? 2 : (x * 7 + y * 5 + 200) % 11 === 0 ? 4 : 3]) }
    p.fill(17, -16, 2, 16, WOOD, 3); p.fill(11, -23, 14, 9, CREAM, 4); range(2, k => p.fill(13, -20 + k * 3, 10 - k * 3, 1, DARK, 3))
    p.edge(.5).shadow(0, 1, 20, 4)
  }],
  tt_caught: [60, 72, 30, 62, p => { // a small tree that keeps what is thrown at it: a kite, a shoe, a broom
    p.post(-2, -26, 5, 26, WOOD, .15); p.line(0, -20, -9, -31, WOOD, 3, 3); p.line(1, -22, 10, -32, WOOD, 3, 2)
    p.leaves([[-10, -35, 8], [9, -36, 8], [0, -45, 9], [-8, -42, 7], [8, -44, 7], [0, -34, 8]], '#5f9a44', 7)
    p.line(3, -52, 23, -36, WOOD, 4, 2); p.poly([[21, -40], [27, -35], [24, -27], [16, -33]], STRAW, x => x > 22 ? 3 : 4); p.line(18, -36, 24, -31, RED, 3)
    p.poly([[-14, -57], [-6, -49], [-14, -49]], RED, 4); p.poly([[-14, -57], [-14, -49], [-22, -49]], GOLD, 4); p.poly([[-22, -49], [-14, -49], [-14, -40]], RED, 3); p.poly([[-14, -49], [-6, -49], [-14, -40]], GOLD, 3)
    p.line(13, -34, 13, -26, CREAM, 5); p.fill(10, -26, 6, 6, BLUE, 4); p.fill(10, -21, 11, 4, BLUE, 3); p.fill(10, -17, 11, 2, CREAM, 5); p.fill(11, -25, 4, 1, CREAM, 5)
    // The chair they stood on, with the other shoe.
    for (const x of [-23, -13]) p.fill(x, -9, 2, 9, WOOD, 2); p.fill(-24, -11, 14, 3, WOOD, 4); p.fill(-24, -22, 2, 12, WOOD, 3); p.fill(-24, -21, 3, 2, WOOD, 5); p.fill(-20, -17, 5, 5, BLUE, 4); p.fill(-20, -13, 8, 2, BLUE, 3); p.fill(-20, -11, 8, 1, CREAM, 4)
    p.edge().shadow(1, 0, 15, 4).shadow(-17, 0, 9, 2)
  }],
  tt_shut: [92, 92, 46, 70, (p, v) => { // a closed road: three trestles across it, a board with a picture, tools; 4: a note; 3: one trestle for the grass beside it
    if (v === 2) { // the forest path: a tree lies across, half sawn through
      p.shadow(0, -8, 40, 5)
      for (let i = -38; i < 39; i++) for (let j = -8; j < 8; j++) if (Math.abs(i + 3) > 1 || j > 2) p.set(i, -14 + j + Math.round(i * .08), K(WOOD)[j < -5 ? 5 : j < -1 ? 4 : j < 3 ? 3 : j < 6 ? 2 : 1])
      p.ball(39, -11, 4, 8, TAN); p.ball(39, -11, 2, 4, BLEACH)
      for (const [x, y] of [[-37, -24], [-28, -30], [-42, -14], [-20, -25]]) p.ball(x, y, 9, 7, LEAF, { noise: .3 })
      p.line(-3, -13, 8, -34, IRON, 4, 2); p.line(8, -34, 13, -36, WOOD, 4, 3); p.ball(4, 0, 8, 3, TAN, { noise: .2 })
    }
    for (const [x, y] of v === 3 ? [[0, 0]] : v === 2 ? [[-21, 16], [21, 16]] : v === 4 ? [[-21, 6], [21, 6]] : [[-14, -22], [-4, 2], [6, 20]]) { for (const s of [-15, 13]) { p.line(x + s, y, x + s + 2, y - 17, WOOD, 3, 3); p.line(x + s + 5, y, x + s + 3, y - 17, DARK, 3, 3) } for (let i = -19; i < 22; i++) for (let j = 0; j < 6; j++) p.set(x + i, y - 18 + j, K(Math.floor((i + 40 + j) / 7) % 2 ? CREAM : RED)[j === 0 ? 5 : j === 5 ? 1 : 3]) }
    if (v === 3) return p.edge().shadow(1, 0, 20, 3)
    const s = v === 2 ? 1 : v === 4 ? 16 : v ? -11 : 11; p.post(s - 1, -44, 3, v === 2 ? 58 : 40, DARK); p.fill(s - 4, -42, 8, 9, IRON, 2); p.fill(s - 3, -41, 6, 7, '#ffe9a8', 5); p.fill(s - 5, -44, 10, 2, IRON, 4)
    if (v === 2) { /* everything of it lies behind the trestles */ }
    else if (v === 4) { /* a note on a board, nothing to repair */ }
    else if (v) { p.ball(-24, 9, 14, 7, '#e3c98f', { noise: .2 }); p.line(-26, 6, -30, -14, WOOD, 4, 2); p.fill(-34, -20, 8, 7, IRON, 4); p.post(-13, 3, 9, 9, BLUE, 0); p.fill(-14, 3, 11, 1, BLUE, 5); p.ball(-9, 3, 4, 2, '#e3c98f') }
    else { range(4, k => p.plank(16 - k * 2, 14 - k * 4, 26, 4, k % 2 ? TAN : BLEACH, 4 - k % 2)); p.line(26, 0, 37, -6, IRON, 4, 2); p.line(22, 2, 27, -1, WOOD, 4, 3) }
    const x = v ? -30 : 16; p.post(x + 9, -36, 3, 26, WOOD); p.plank(x, -46, 22, 15, TAN, 4); p.fill(x, -46, 22, 1, TAN, 5); p.fill(x, -32, 22, 1, TAN, 1)
    if (v === 4) { p.fill(x + 5, -44, 12, 10, CREAM, 4); range(3, k => p.fill(x + 7, -42 + k * 3, k === 2 ? 5 : 8, 1, DARK, 3)); p.fill(x + 10, -45, 2, 2, RED, 4) }
    else if (v) p.poly([[x + 4, -34], [x + 11, -43], [x + 18, -34]], '#d9a54c', 2); else { p.line(x + 3, -36, x + 7, -39, BLUE, 2, 2); p.line(x + 7, -39, x + 11, -36, BLUE, 2, 2); p.line(x + 11, -36, x + 15, -39, BLUE, 2, 2); p.line(x + 15, -39, x + 19, -36, BLUE, 2, 2) }
    p.edge()
  }],
  tt_kites: [70, 60, 16, 52, p => { // the rack from which kites are borrowed, with reels in a box
    for (const x of [-8, 40]) p.post(x, -34, 3, 34, WOOD); p.plank(-12, -36, 58, 3, WOOD, 4); p.plank(-10, -18, 54, 3, WOOD, 3)
    const kite = (x, y, a, b) => { p.poly([[x, y - 11], [x, y], [x - 8, y]], a, 4); p.poly([[x, y - 11], [x + 8, y], [x, y]], b, 4); p.poly([[x - 8, y], [x, y], [x, y + 12]], b, 3); p.poly([[x, y], [x + 8, y], [x, y + 12]], a, 2); range(3, k => p.fill(x - 2 + k % 2 * 2, y + 13 + k * 3, 3, 2, k % 2 ? a : b, 4)) }
    kite(2, -33, PAINT[0], CREAM); kite(20, -35, PAINT[1], CREAM); kite(36, -32, RED, GOLD); crate(p, 5, 0, 26, 11); range(3, k => { p.ball(11 + k * 7, -12, 3, 2.4, [RED, CREAM, TEAL][k]); p.fill(10 + k * 7, -16, 2, 3, WOOD, 4) })
    p.edge().shadow(17, 0, 30, 4)
  }],
  tt_well: [70, 66, 17, 58, p => { // the old well of the square: a little shingled roof, bucket and crank
    for (let y = -17; y <= 0; y++) { const q = 21 - (y > -3 ? 0 : 1); for (let x = -q; x <= q; x++) { const u = x / q, row = Math.floor((y + 40) / 6), f = (y + 40) % 6, e = (x + 60 + row % 2 * 5) % 10; p.set(12 + x, y - Math.round((1 - u * u) * -3), K('#b5aa9a')[f === 5 || e === 0 ? 1 : clamp(Math.round(4 - (u + .3) * 1.6), 1, 5)]) } }
    p.ball(12, -17, 22, 7, '#c9bfae', { flat: .7 }); p.ball(12, -17, 16, 4.6, '#2c4a56', { flat: 1, lo: 1 }); p.fill(2, -17, 9, 1, '#8fd0dc', 4); p.fill(12, -15, 7, 1, '#8fd0dc', 3)
    for (const x of [-9, 30]) p.post(x, -44, 4, 28, WOOD); p.plank(-6, -37, 38, 3, DARK, 4); p.line(35, -36, 41, -36, IRON, 4, 2); p.line(41, -36, 41, -29, IRON, 3, 2); range(4, k => p.line(8 + k * 2, -39, 9 + k * 2, -34, TAN, 4)); p.line(12, -34, 12, -27, TAN, 4); p.post(7, -28, 10, 8, WOOD); p.fill(6, -28, 12, 2, IRON, 4)
    p.poly([[-15, -41], [40, -41], [32, -54], [-7, -54]], RED, (x, y) => (y + 60) % 5 === 0 ? 1 : (x + (y >> 2) * 3 + 60) % 8 === 0 ? 2 : x < 6 ? 4 : 3); p.fill(-8, -55, 41, 2, RED, 5); blossom(p, -7, -4, GOLD, 1); p.leaves([[-10, -3, 4], [35, -3, 4]], LEAF, 3)
    p.edge().shadow(13, 2, 28, 6)
  }],
  tt_cart: [72, 60, 18, 52, p => { // a flower seller's hand cart
    for (const x of [-6, 34]) p.post(x, -44, 2, 30, WOOD); awning(p, -13, -50, 54, 10, '#7fae8a', CREAM, 6); p.plank(-10, -16, 48, 9, '#6f9a86', 3); p.fill(-10, -16, 48, 1, CREAM, 4)
    range(5, k => { const x = -5 + k * 9.5 | 0, c = [ROSE, GOLD, LILAC, RED, CREAM][k]; p.post(x - 3, -21, 7, 6, IRON, 0); p.leaves([[x, -23, 4.5]], LEAF, k + 2); range(4, q => blossom(p, x - 3 + q * 2, -26 - (q % 2) * 4, c, q % 2)) })
    for (const x of [0, 27]) { p.ball(x, -5, 7, 7, DARK, { flat: .4 }); p.ball(x, -5, 4.6, 4.6, '#9cc76e', { flat: 1 }); range(4, k => p.line(x - Math.cos(k * .785) * 5, -5 - Math.sin(k * .785) * 5, x + Math.cos(k * .785) * 5, -5 + Math.sin(k * .785) * 5, WOOD, 4)); p.ball(x, -5, 1.6, 1.6, GOLD) } p.line(38, -12, 50, -17, WOOD, 4, 2)
    p.edge().shadow(14, 1, 30, 5)
  }],
  tt_shelter: [70, 70, 18, 62, p => { // where one waits for the ferry: bench, timetable, a clock like a lifebuoy
    boards(p, -12, -38, 48, 34, '#e6e4d6', { seed: 5, step: 6 }); for (const x of [-14, 34]) p.post(x, -44, 4, 44, '#4f7f98', .05); p.fill(-10, -32, 17, 17, DARK, 3); p.fill(-9, -31, 15, 15, CREAM, 5); range(5, k => { p.fill(-7, -29 + k * 2.6, 4, 1, BLUE, 3); p.fill(-1, -29 + k * 2.6, 5, 1, DARK, 3) })
    p.ball(22, -27, 8, 8, RED, { flat: .5 }); range(4, k => p.line(22 + Math.cos(k * 1.57 + .8) * 5, -27 + Math.sin(k * 1.57 + .8) * 5, 22 + Math.cos(k * 1.57 + .8) * 8, -27 + Math.sin(k * 1.57 + .8) * 8, CREAM, 5, 2)); p.ball(22, -27, 5, 5, CREAM, { flat: 1, lo: 5 }); p.line(22, -27, 22, -30, DARK, 1); p.line(22, -27, 24, -26, DARK, 1)
    p.plank(-9, -11, 42, 4, WOOD, 4); for (const x of [-6, 26]) p.fill(x, -7, 3, 7, WOOD, 2); longRoof(p, -14, 38, -58, -20, 44, -41, '#4f8fa8', { tile: 'slate', seed: 6, curl: 2 })
    p.edge().shadow(12, 0, 27, 4)
  }],
  tt_rail: [150, 34, 14, 24, (p, v) => { // a rope railing on posts along the edge of a deck; v: cells long
    const w = v * 24 - 4, n = Math.max(1, Math.round(w / 36)); range(n + 1, k => { const x = -10 + Math.round(k * w / n); p.post(x - 2, -15, 5, 17, WOOD); p.fill(x - 3, -17, 7, 3, CREAM, 4); p.fill(x - 3, -15, 7, 1, CREAM, 1) })
    range(n, k => { const a = -10 + k * w / n, b = -10 + (k + 1) * w / n; for (let x = Math.round(a); x <= b; x++) { const s = Math.sin((x - a) / (b - a) * Math.PI) * 4; p.fill(x, -12 + s, 1, 2, TAN, (x + 90) % 4 < 2 ? 5 : 3) } })
    if (v > 2) { for (let a = 0; a < 6.28; a += .12) p.ball(-10 + w / n / 2 + Math.cos(a) * 4.4, -5 + Math.sin(a) * 4.4, 1.6, 1.6, Math.floor(a / .785) % 2 ? CREAM : RED) }
    p.edge()
  }],
  tt_mast: [44, 92, 20, 84, p => { // the ferry's mast: a red and a green lamp, a ladder, two lifebuoys
    p.post(-2, -78, 5, 78, CREAM, .05); p.fill(-2, -30, 5, 6, RED, 3); p.fill(-2, -18, 5, 6, RED, 3); p.ball(0, -79, 3, 3, GOLD); p.line(-14, -62, 15, -62, CREAM, 4, 2); p.line(-13, -62, 0, -74, DARK, 3); p.line(14, -62, 1, -74, DARK, 3)
    for (const [x, c] of [[-13, RED], [13, '#4faf6f']]) { p.fill(x - 2, -60, 5, 7, c, 4); p.fill(x - 3, -61, 7, 1, IRON, 2); p.fill(x - 3, -53, 7, 1, IRON, 2) } p.fill(-6, -5, 13, 5, STONE, 3); p.fill(-6, -5, 13, 1, STONE, 5)
    for (let a = 0; a < 6.28; a += .1) p.ball(0 + Math.cos(a) * 5, -38 + Math.sin(a) * 5, 1.7, 1.7, Math.floor(a / .785) % 2 ? CREAM : RED)
    p.edge().shadow(2, 0, 9, 3)
  }],
  tt_ferry: [124, 96, 58, 84, p => { // the ferry: a small steam launch with a roof on posts, benches and a striped funnel
    hull(p, -52, 0, 106, 17, (k, q) => q > .76 ? RED : q > .62 ? CREAM : '#2f6f86'); p.fill(-30, -20, 70, 4, WOOD, 4); range(5, k => p.fill(-24 + k * 12, -26, 8, 7, WOOD, k % 2 ? 3 : 4))
    for (const x of [-28, -8, 14, 38]) p.post(x, -44, 2, 26, CREAM, 0); p.fill(20, -42, 20, 23, CREAM, 4); p.fill(23, -39, 7, 8, '#8fc7d8', 3); p.fill(32, -39, 6, 8, '#8fc7d8', 3); p.fill(-33, -49, 78, 5, '#4f9fb0', 4); p.fill(-33, -45, 78, 2, '#4f9fb0', 1); for (let x = -33; x < 45; x++) if ((x + 33) % 8 < 4) p.fill(x, -44, 1, 4, CREAM, 5); else p.fill(x, -44, 1, 4, RED, 3)
    p.post(4, -72, 11, 24, CREAM, 0); p.fill(4, -66, 11, 6, RED, 3); p.fill(3, -73, 13, 3, DARK, 2); p.post(-40, -46, 2, 28, WOOD, 0); p.poly([[-39, -46], [-24, -42], [-39, -37]], GOLD, 4)
    range(3, k => { p.ball(-14 + k * 21, -9, 4, 4, CREAM, { flat: .6 }); p.ball(-14 + k * 21, -9, 2, 2, '#2f6f86', { flat: 1, lo: 1 }) }); p.edge()
  }],
  tt_rock: [44, 34, 20, 26, (p, v) => { rock(p, 0, -6, 13 + v % 2 * 3, 10, '#9a8f84', v + 3); rock(p, 10, -2, 7, 6, '#9a8f84', v + 7); range(5, k => p.fill(-9 + k * 4, -2 - (k % 2), 3, 2, '#7f9a58', 3)); p.edge().shadow(2, 1, 17, 5) }],
}
// What labels leave free while it is used (index.js); small things are kept free as a whole.
export const FREE = {
  tide_home: [-50, -98, 50, 0],   // whoever looks out of a window
  tt_kites: [-52, -112, 72, 0],   // the kites over the rack
  tt_slip: [-36, -44, 40, 0], tt_shelter: [-16, -40, 46, 0],
}
