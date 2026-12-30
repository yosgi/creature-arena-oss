// Things that stand in Red Rock Valley. Where they stand is in server/world/maps/red_rock_valley.py.
// Origin: the ground in the middle of the first cell.
import { K, WOOD, DARK, CREAM, IRON, RED, STRAW, clamp, hash3 } from './pix.js'

export const LAYER = ['#8c3f38', '#d98a56', '#ecb983', '#c8674a', '#7a5a78', '#e9c25a', '#5f8f86']   // the seven colours of the quarry
const ROCK = '#b4583f', PALE = '#c9a588', RUST = '#8f5340', INK = '#2b2126', CLOTH = '#e8cfa0', DEEP = '#6d4038'
const pick = (l, n) => l[((n % l.length) + l.length) % l.length]
// A boulder in the layers of the valley, broken flat on top.
function boulder(p, cx, foot, r, h, seed = 1) {
  for (let x = -r; x <= r; x++) {
    const k = x / r, wob = (hash3(Math.floor((x + 90) / 5), seed, 3) - .5) * h * .2, top = Math.round(foot - h * (1 - Math.abs(k) ** 3.2) + wob)
    for (let y = top; y <= foot + 2 * (1 - k * k); y++) {
      const u = foot - y + Math.round(Math.sin(x * .16 + seed) * 2), band = Math.floor((u + seed * 4) / 6), hex = pick(['#a5463a', '#c8674a', ROCK, '#d98a56'], band)
      const v = y < top + 3 ? 5 : k < -.35 ? 4 : k < .25 ? 3 : k < .7 ? 2 : 1
      p.set(cx + x, y, K(hex)[clamp(v - ((u + seed * 4) % 6 === 0 ? 1 : 0) - (hash3((x + 90) >> 2, (y + 200) >> 1, seed) < .1 ? 1 : 0) - (foot - y < 3 ? 1 : 0), 0, 5)])
    }
  }
}
function wheel(p, cx, cy, r, hex = WOOD, spokes = 6) {
  for (let a = 0; a < 90; a++) { const q = a * Math.PI / 45, c = Math.cos(q), s = Math.sin(q); for (let j = 0; j < 3; j++) p.set(cx + c * (r - j), cy + s * (r - j), K(hex)[j === 0 ? 1 : s < -.2 ? 4 : c < 0 ? 3 : 2]) }
  for (let a = 0; a < spokes; a++) { const q = a * Math.PI / spokes; p.line(cx - Math.cos(q) * (r - 3), cy - Math.sin(q) * (r - 3), cx + Math.cos(q) * (r - 3), cy + Math.sin(q) * (r - 3), hex, 3) }
  p.ball(cx, cy, 2.4, 2.4, IRON)
}
export const JAR = [-22, 0, 22]   // where the bottles stand on the shelf of the quarry
export const PROPS = {
  // ---- Stones and what grows between them ----
  rv_rock: [70, 56, 35, 46, (p, v) => {
    if (v % 4 === 0) { boulder(p, 0, 0, 17, 26, 2); boulder(p, 15, 3, 9, 12, 5) }
    else if (v % 4 === 1) { boulder(p, -5, 0, 13, 17, 3); boulder(p, 11, 1, 12, 25, 7); boulder(p, -17, 4, 6, 7, 9) }
    else if (v % 4 === 2) { boulder(p, 0, 0, 12, 34, 4) }
    else { boulder(p, 0, 1, 20, 14, 6); boulder(p, -6, -10, 12, 12, 8) }
    p.edge().shadow(3, 2, 24, 6)
  }],
  rv_cactus: [44, 56, 22, 48, (p, v) => {
    const col = (x, y, r, h) => { for (let j = 0; j <= h; j++) { const q = j > h - r ? r * Math.sqrt(1 - ((j - h + r) / r) ** 2) : r; for (let i = -q; i <= q; i++) p.set(x + i, y - j, K('#6f9160')[clamp(((i + 40) % 3 | 0) === 0 ? 1 : i < -q * .3 ? 4 : i < q * .4 ? 3 : 2, 1, 5)]) } }
    if (v % 3 === 0) { col(0, 0, 5, 34); col(-11, -11, 3.4, 13); p.fill(-9, -14, 6, 4, '#6f9160', 2); col(11, -16, 3.4, 11); p.fill(4, -19, 6, 4, '#6f9160', 2); p.ball(0, -36, 3, 2.5, '#f0527c') }
    else if (v % 3 === 1) { p.ball(-3, -8, 10, 9, '#6f9160'); for (let k = -3; k < 4; k++) p.line(-3 + k * 1.2, -16, -3 + k * 3, -1, '#6f9160', 1); p.ball(11, -4, 6, 5, '#7f9a55'); p.ball(-3, -17, 4, 2.6, '#ffa04f'); p.ball(11, -9, 2.4, 1.8, '#f0527c') }
    else { p.ball(-5, -8, 7, 8, '#7f9a55'); p.ball(4, -16, 6, 7, '#6f9160'); p.ball(9, -5, 5, 6, '#7f9a55'); for (const [x, y] of [[-8, -10], [-3, -6], [4, -18], [6, -13], [10, -6]]) p.set(x, y, K(CREAM)[5]); p.ball(3, -23, 2.4, 2, RED); p.ball(9, -11, 2, 2, RED) }
    p.edge().shadow(2, 1, 13, 4)
  }],
  rv_snag: [66, 74, 33, 64, (p, v) => {
    const s = v % 2 ? -1 : 1, l = (a, b, c, d, w, k = 3) => p.line(a * s, b, c * s, d, '#9a7860', k, w)
    l(0, 0, -3, -26, 6); l(-3, -24, -15, -44, 4, 4); l(-13, -41, -24, -47, 2, 4); l(-14, -43, -12, -57, 2, 4); l(-2, -24, 12, -40, 4); l(11, -38, 24, -42, 2); l(11, -38, 13, -54, 2, 4); l(0, -12, 13, -19, 2, 2)
    l(-3, 1, -9, 3, 2, 2); l(2, 1, 9, 3, 2, 2); p.edge().shadow(4, 1, 15, 4)
  }],
  rv_thorn: [40, 30, 20, 24, (p, v) => { for (let k = 0; k < 16; k++) { const a = -2.9 + k * .175 + hash3(k, v, 2) * .1, r = 9 + hash3(k, v, 3) * 9; p.line(0, 0, Math.cos(a) * r, Math.sin(a) * r * .9, k % 3 ? '#b58a4a' : '#8f7a45', 2 + k % 3) } for (let k = 0; k < 5; k++) p.ball(-9 + k * 4.5, -9 - hash3(k, v, 4) * 6, 1.6, 1.6, '#c94a3f'); p.edge(.5).shadow(1, 1, 13, 4) }],
  // ---- South: the springs and the dry river ----
  // A basket on a line over the hot water; the basket itself hangs in `live`.
  rv_basket: [60, 62, 14, 54, p => { p.post(-3, -40, 5, 41, WOOD); p.line(-2, -38, 30, -44, WOOD, 4, 3); p.line(0, -22, 12, -40, WOOD, 2, 2); p.ball(-1, -41, 3, 2.4, IRON); p.plank(-9, -8, 9, 3, PALE, 4); p.ball(-6, -10, 3, 3.6, CREAM); p.edge().shadow(2, 1, 11, 4) }],
  // A post in the pool with a line for each year's water; the lowest are under it, the top ones still dry.
  rv_gauge: [28, 60, 14, 46, p => {
    p.post(-3, -36, 7, 40, WOOD); p.fill(-3, -36, 7, 2, WOOD, 5)
    for (let k = 0; k < 8; k++) p.fill(k % 2 ? 0 : -2, -31 + k * 4, k % 2 ? 3 : 5, 1, k < 3 ? CREAM : DARK, k < 3 ? 4 : 1)
    p.fill(-3, -2, 7, 5, '#456672', 2); p.edge(); p.fill(-9, 3, 19, 1, '#8fa9a6', 3); p.fill(-6, 5, 12, 1, '#6f8f94', 3)
  }],
  // The frame of the wheel; the wheel turns in `live`.
  rv_mill: [100, 84, 50, 74, p => {
    p.line(-27, 1, -4, -36, WOOD, 3, 4); p.line(27, 1, 4, -36, WOOD, 2, 4); p.plank(-32, -8, 66, 4, WOOD, 3); p.fill(-6, -40, 12, 8, DARK, 3)
    p.plank(24, -20, 22, 5, PALE, 4); p.plank(24, -16, 22, 3, PALE, 2); p.post(42, -16, 4, 17, DARK); p.edge().shadow(4, 2, 34, 6)
  }],
  rv_shell: [22, 14, 11, 9, (p, v) => { p.ball(0, -1, 6, 4, v % 2 ? '#c9b6c4' : '#e6d8c6'); for (let k = -2; k < 3; k++) p.line(0, 2, k * 3, -4, '#9a8a94', 2); p.edge(.5) }],
  // What fell off a cart that went south, long ago. Standing up it is variant 1.
  // On the ground is only a shadow; the thing itself moves (red_rock_valley_live.js).
  rv_toy: [40, 16, 20, 8, p => { for (const [x, y] of [[-13, 2], [12, 3], [15, 1]]) p.fill(x, y, 3, 2, ROCK, 3); p.shadow(1, 1, 14, 4) }],
  rv_scarepost: [40, 16, 20, 8, p => { p.ball(0, 0, 7, 3, ROCK); p.shadow(3, 1, 12, 4) }],
  rv_pony: [48, 18, 24, 10, p => { p.ball(17, 0, 6, 4, STRAW); for (const x of [12, 15, 19, 22]) p.fill(x, 3, 2, 1, STRAW, 4); p.shadow(0, 1, 13, 4) }],   // his hay; he is drawn alive
  rv_horse: [40, 40, 20, 32, (p, v) => {
    if (v) { p.line(-12, 1, 12, 1, DARK, 3, 3); p.line(-14, -2, -11, 1, DARK, 4, 2); p.line(14, -2, 11, 1, DARK, 2, 2); for (const x of [-7, 6]) p.post(x, -8, 3, 9, WOOD); p.ball(0, -11, 9, 5, '#c98a4e'); p.poly([[-8, -13], [-12, -23], [-6, -25], [-3, -13]], '#c98a4e', 4); p.ball(-12, -21, 5, 3, '#c98a4e'); p.set(-11, -22, K(INK)[0]); p.line(-6, -25, -2, -15, RED, 3, 3); p.line(9, -12, 14, -5, RED, 3, 2); p.plank(-4, -16, 8, 3, '#4f7f8f', 4) }
    else { p.ball(1, -5, 10, 5, '#b98050'); p.line(-12, 1, -10, -11, DARK, 3, 3); p.post(-6, -14, 3, 8, WOOD); p.post(4, -13, 3, 8, WOOD); p.poly([[8, -7], [15, -3], [13, 2], [6, -1]], '#b98050', 3); p.line(8, -1, 14, 2, RED, 2, 2); p.ball(-3, 1, 11, 2, '#d8a070', { flat: 1 }) }
    p.edge().shadow(1, 1, 14, 4)
  }],
  // ---- The hot slabs and the vent ----
  rv_vent: [48, 34, 24, 26, p => { for (let k = 0; k < 9; k++) { const a = k * .7; p.ball(Math.cos(a) * 12, -4 + Math.sin(a) * 5, 5, 4, k % 2 ? '#7a4a44' : '#94584a') } p.ball(0, -4, 7, 3.6, '#2a1418', { flat: 1, lo: 0 }); p.ball(0, -3, 5, 2, '#ff9a3c', { flat: 1, lo: 2 }); p.edge(.5).shadow(1, 0, 19, 6) }],
  rv_yams: [38, 24, 19, 18, p => { p.ball(0, -3, 12, 4, '#a8794c'); for (const [x, y] of [[-6, -6], [1, -8], [7, -5], [-1, -5]]) p.ball(x, y, 5, 2.8, '#a04a5c'); p.edge().shadow(0, 1, 13, 3) }],
  // ---- Quarry ----
  rv_shelf: [84, 46, 42, 38, p => {
    for (const x of [-32, 28]) p.post(x, -13, 5, 14, DARK); p.plank(-37, -17, 75, 5, PALE, 4); p.plank(-37, -13, 75, 3, PALE, 2)
    for (let k = 0; k < 7; k++) { p.ball(-31 + k * 10.3, -20, 5, 3.4, LAYER[k]); p.fill(-34 + k * 10.3, -19, 7, 3, DARK, 2) }
    p.edge().shadow(3, 1, 36, 5)
  }],
  // Five slabs, the longest to the left; each its own colour.
  rv_lith: [150, 54, 27, 44, p => { for (let k = 0; k < 5; k++) { const x = k * 24, h = 33 - k * 4; p.fill(x - 8, -3, 17, 5, DEEP, 2); p.plank(x - 7, -h, 15, h, LAYER[[0, 3, 1, 2, 5][k]], 3); p.fill(x - 7, -h, 3, h, LAYER[[0, 3, 1, 2, 5][k]], 4); p.fill(x - 3, -h + 7, 6, 2, LAYER[[0, 3, 1, 2, 5][k]], 1) } p.edge().shadow(49, 1, 62, 5) }],
  // Half a millstone, still in the rock it was cut from; the other half is at the mason's.
  rv_half: [66, 48, 33, 40, p => { boulder(p, 0, 1, 25, 22, 4); for (let y = -13; y <= 0; y++) for (let x = -13; x <= 13; x++) if (x * x + (y * 1.05) ** 2 < 169) p.set(x, y - 6, K('#cdb8a8')[x * x + y * y < 12 ? 0 : (Math.atan2(y, x) * 5 | 0) % 2 ? 2 : y < -9 ? 5 : 3]); for (let x = -14; x < 14; x++) p.set(x, -6, K('#8f7a70')[2]); p.edge().shadow(3, 2, 27, 5) }],
  rv_scaffold: [96, 104, 20, 96, p => {
    for (const x of [-10, 24, 58]) { p.post(x, -80, 4, 81, WOOD); }
    p.plank(-15, -36, 82, 4, WOOD, 4); p.plank(-15, -66, 82, 4, WOOD, 4); p.line(-8, -34, 26, -4, WOOD, 2, 2); p.line(26, -64, 60, -38, WOOD, 2, 2)
    for (const x of [10, 19]) p.line(x, 0, x, -64, DARK, 4, 2); for (let y = -5; y > -64; y -= 7) p.plank(10, y, 10, 2, WOOD, 4)
    p.fill(34, -49, 16, 13, '#c8674a', 3); p.fill(34, -49, 16, 3, '#c8674a', 5); p.fill(38, -76, 12, 10, '#d98a56', 3); p.fill(38, -76, 12, 3, '#d98a56', 5); p.line(-8, -66, -8, -46, '#c3a875', 4); p.ball(-8, -43, 4, 4, IRON); p.edge().shadow(26, 1, 42, 5)
  }],
  rv_blocks: [62, 46, 20, 38, p => { const b = (x, y, hex) => { p.fill(x, y - 13, 19, 13, hex, 3); p.fill(x, y - 13, 19, 4, hex, 5); p.fill(x + 15, y - 9, 4, 9, hex, 2); p.fill(x, y - 1, 19, 1, hex, 1) }; b(-12, 1, '#c8674a'); b(10, 2, '#d98a56'); b(-1, -11, '#ecb983'); p.edge().shadow(9, 2, 26, 5) }],
  // ---- The railway ----
  rv_ties: [96, 40, 20, 32, p => { for (let r = 0; r < 3; r++) for (let k = 0; k < 5 - r; k++) { const x = -14 + k * 13 + r * 6, y = -r * 8; p.fill(x, y - 7, 12, 8, '#a9805a', 3); p.fill(x, y - 7, 12, 2, '#a9805a', 5); p.ball(x + 6, y - 3, 3, 2, '#d8b088'); p.fill(x + 11, y - 6, 1, 7, DARK, 1) } p.line(-15, -9, 52, -9, '#c3a875', 2); p.edge().shadow(20, 2, 38, 5) }],
  rv_rail: [54, 24, 27, 14, (p, v) => { for (const x of v % 3 === 2 ? [-14, 8] : [-20, -6, 8]) { for (let j = -9; j < 7; j++) for (let i = 0; i < 6; i++) p.set(x + i + (v % 2 ? j * .15 : 0), j, K('#8a6a55')[i < 1 ? 4 : i > 4 ? 1 : hash3(i, j >> 1, x + 40) < .2 ? 2 : 3]) } if (v % 3 !== 2) { p.fill(-26, -6, v % 3 ? 30 : 52, 2, RUST, 4); p.fill(-26, -4, v % 3 ? 30 : 52, 1, INK, 1); p.fill(-26, 3, v % 3 ? 48 : 52, 2, RUST, 4); p.fill(-26, 5, v % 3 ? 48 : 52, 1, INK, 1) } }],
  rv_iron: [30, 32, 15, 25, p => { wheel(p, 0, -11, 11, IRON, 3); p.edge().shadow(1, 1, 11, 3) }],
  // The wagon lies on its side and is open to the south; whoever sits in it is covered up to the knees by rv_wagonlip.
  rv_wagon: [140, 88, 34, 76, p => {
    p.fill(-26, -54, 122, 52, '#4a2f33', 2); for (let y = -50; y < -4; y += 9) p.fill(-22, y, 114, 1, INK, 1)
    p.poly([[-30, -56], [-20, -68], [94, -68], [101, -56]], '#9c5a45', (x, y) => (x + 90) % 11 === 0 ? 1 : y < -65 ? 5 : 3); p.plank(-30, -57, 131, 5, RUST, 4)
    for (const x of [-30, 95]) { p.post(x, -54, 6, 55, RUST, .2) } p.plank(-26, -8, 122, 9, RUST, 3); p.plank(-26, -14, 122, 6, WOOD, 4)
    wheel(p, -14, -62, 8, IRON, 3); wheel(p, 80, -64, 8, IRON, 3); p.line(35, -52, 35, -44, '#c3a875', 4); p.edge().shadow(37, 2, 66, 6)
  }],
  // ---- East slope ----
  // The scarecrow without its arm (0), mended (1) and with the hat Pomegranate gave it (2).
  rv_scare: [56, 70, 28, 62, (p, v) => {
    p.post(-2, -48, 4, 49, WOOD); if (v) p.plank(-20, -35, 40, 3, WOOD, 4); else { p.plank(-20, -35, 20, 3, WOOD, 4); p.line(3, -33, 15, -16, WOOD, 3, 3) }
    p.poly([[-9, -37], [9, -37], [11, -14], [-11, -14]], '#6f8f9a', (x, y) => (x + 90) % 6 === 0 ? 2 : (y + 90) % 7 === 0 ? 4 : 3); p.fill(-6, -26, 5, 5, '#c8674a', 3)
    const sleeve = (x, y) => { p.fill(x, y, 8, 7, '#6f8f9a', 3); for (let k = 0; k < 4; k++) p.line(x + 2 + k, y + 5, x + k * 2.4, y + 12, STRAW, 4) }
    sleeve(-19, -37); if (v) sleeve(12, -37); else sleeve(9, -21)
    p.ball(0, -45, 8, 8, CLOTH, { noise: .3 }); p.fill(-4, -47, 2, 2, INK, 0); p.fill(3, -47, 2, 2, INK, 0); p.line(-3, -42, 3, -42, '#a8563f', 2); for (let k = -3; k < 4; k++) p.line(k * 1.6, -37, k * 2.4, -33, STRAW, 3 + k % 2)
    if (v < 2) for (let k = -3; k < 4; k++) p.line(k * 1.5, -52, k * 2.6, -57, STRAW, 4); else { p.ball(0, -50, 13, 3, STRAW); p.ball(0, -54, 7, 5, STRAW); p.fill(-7, -52, 15, 2, RED, 3) }
    for (let k = 0; k < 6; k++) p.line(-8 + k * 3, -14, -9 + k * 3.4, -8, STRAW, 3); p.edge().shadow(3, 1, 12, 4)
  }],
  rv_tree: [150, 146, 74, 134, p => {
    p.line(-2, 0, -6, -44, '#8a5a48', 3, 11); p.line(-5, -40, -30, -74, '#8a5a48', 4, 6); p.line(-3, -42, 24, -78, '#8a5a48', 2, 7); p.line(8, -56, 40, -62, '#8a5a48', 2, 4); p.line(-8, 1, -17, 3, '#8a5a48', 3, 4); p.line(4, 1, 13, 3, '#8a5a48', 2, 4)
    for (let y = -40; y < 0; y += 5) p.fill(-7 + hash3(y + 90, 1, 1) * 6, y, 4, 1, '#8a5a48', 1)
    p.leaves([[-32, -82, 21], [-6, -98, 25], [24, -92, 23], [43, -72, 17], [4, -76, 17], [-14, -72, 14]], '#d2483f', 5, .7)
    for (let k = 0; k < 34; k++) { const a = k * 2.4, r = 6 + (k * 7) % 42; p.fill(4 + Math.cos(a) * r, -84 + Math.sin(a) * r * .5, 2, 2, k % 3 ? '#ffb39a' : '#ffe3b0', 4) }
    p.edge().shadow(4, 3, 38, 9)
  }],
  rv_petals: [96, 34, 48, 17, p => { for (let k = 0; k < 46; k++) { const a = hash3(k, 1, 7) * 6.28, r = Math.sqrt(hash3(k, 2, 7)); p.fill(Math.cos(a) * r * 44, Math.sin(a) * r * 13, 2, hash3(k, 3, 7) < .4 ? 2 : 1, k % 4 ? '#d2483f' : '#ffb39a', 3 + k % 2) } }],
  rv_mound: [46, 28, 23, 20, p => { p.ball(0, 1, 17, 11, '#c67f52', { noise: .5, half: true }); p.ball(3, -2, 6, 4, '#4a2a26', { flat: 1, lo: 0 }); p.edge(.6).shadow(1, 1, 18, 4) }],
  // ---- Living people ----
  // A big cart with a cloth roof: stones that stay warm, and what is cooked on them.
  rv_cart: [146, 112, 36, 100, p => {
    p.fill(-20, -44, 90, 26, '#5b3a32', 2)
    p.poly([[-29, -46], [-20, -76], [71, -76], [81, -46]], '#d9663f', (x, y) => ((x + 100) / 11 | 0) % 2 ? (y < -72 ? 5 : 4) : 1); p.poly([[-26, -48], [-18, -75], [-9, -75], [-15, -48]], CREAM, 4); for (const [a, b] of [[7, 6], [29, 30], [51, 54]]) p.poly([[a - 6, -48], [b - 5, -75], [b + 5, -75], [a + 6, -48]], CREAM, 4)
    for (let k = 0; k < 11; k++) p.ball(-24 + k * 10, -45, 5, 4, k % 2 ? '#d9663f' : CREAM)
    for (const x of [-20, 66]) p.post(x, -46, 4, 30, WOOD); p.plank(-24, -24, 98, 5, WOOD, 4); p.plank(-24, -19, 98, 9, WOOD, 3); p.fill(-20, -16, 90, 3, RED, 3)
    for (let k = 0; k < 6; k++) p.ball(-13 + k * 8, -27, 5, 4, pick(['#a5463a', '#7a4a44', '#c8674a'], k)); for (const x of [41, 51, 60]) p.ball(x, -27, 5, 3, '#a04a5c')
    p.line(2, -46, 2, -38, INK, 2); p.ball(2, -35, 4, 5, IRON); p.line(20, -46, 20, -38, INK, 2); for (let k = 0; k < 4; k++) p.ball(20 + (k % 2) * 2, -39 + k * 3, 2, 2, RED)
    wheel(p, -4, -7, 11); wheel(p, 55, -7, 11); p.line(74, -14, 96, -8, WOOD, 3, 3); p.edge().shadow(26, 3, 58, 7)
  }],
  rv_fire: [52, 48, 26, 40, p => { for (let k = 0; k < 9; k++) { const a = k * .7; p.ball(Math.cos(a) * 13, -1 + Math.sin(a) * 5, 4, 3.4, k % 2 ? '#7a6a68' : '#94807a') } p.line(-9, 0, 8, -4, DARK, 3, 3); p.line(9, 0, -8, -4, DARK, 2, 3); for (const s of [-1, 1]) p.line(s * 17, 1, s * 3, -31, WOOD, 3, 2); p.line(0, -30, 0, -21, IRON, 3); p.ball(0, -16, 9, 7, IRON); p.fill(-9, -21, 19, 3, IRON, 4); p.edge().shadow(1, 1, 20, 5) }],
  rv_chili: [70, 24, 12, 18, p => { p.plank(-10, -4, 60, 6, '#c9a56a', 4); for (let k = 0; k < 42; k++) p.fill(-8 + hash3(k, 1, 4) * 54, -7 + hash3(k, 2, 4) * 6, 4, 2, k % 5 ? RED : '#f0843c', 2 + k % 3); p.edge() }],
  rv_table: [120, 58, 18, 48, p => {
    for (const x of [-9, 52]) p.post(x, -14, 5, 15, DARK); p.plank(-15, -22, 79, 9, WOOD, 4); p.plank(-15, -14, 79, 3, WOOD, 2); p.fill(-15, -21, 79, 1, '#e0b070', 5)
    p.fill(5, -22, 39, 9, CREAM, 4); p.fill(5, -14, 39, 5, CREAM, 3); for (let k = 0; k < 7; k++) p.fill(6 + k * 6, -11, 3, 2, RED, 3)
    p.ball(24, -20, 12, 4, '#8fa6a8'); for (const [x, y] of [[-7, -19], [55, -19]]) { p.ball(x, y, 6, 3, '#e8e0d0'); p.ball(x, y - 1, 4, 1.6, '#c9853f', { flat: 1, lo: 3 }) }
    p.ball(41, -24, 3, 5, '#b0633e'); p.edge().shadow(25, 1, 42, 5)
  }],
  rv_bowl: [18, 14, 9, 10, p => { p.ball(0, -3, 6, 4, '#e8dcc8'); p.ball(0, -5, 5, 1.6, '#7a5a4c', { flat: 1, lo: 1 }); p.edge().shadow(0, 1, 6, 2) }],
  rv_sacks: [40, 26, 20, 20, p => { for (const [x, y] of [[-9, 0], [9, 0], [0, 2]]) { p.ball(x, y - 6, 6, 6, '#d8bd8a', { noise: .3 }); p.fill(x - 1, y - 14, 3, 3, '#d8bd8a', 3); p.fill(x - 2, y - 11, 5, 1, RED, 3) } p.edge().shadow(1, 2, 16, 4) }],
}
