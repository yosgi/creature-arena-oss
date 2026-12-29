// What stands about in the Mist Pines: what the children of the old school made to count, run and plant, and what the
// forester keeps today. Shapes only; what moves is in mist_pines_live.js.
import { pine } from './mist_pines_trees.js'
import { DARK, IRON, K, WOOD, clamp, hash3 } from './pix.js'

const PINE = '#c98a52', PALE = '#e2bd84', BARK = '#8d5f45', RED = '#c8604a', WHITE = '#efe6d2', BLUE = '#5b8fae', NEEDLE = '#c48a48', CONE = '#8a5a3a', CLAY = '#c07a54', LEAF = '#6f9a48', MAPLE = '#dd6a34', INK = '#4a3330'
const cone = (p, x, y, r = 3) => { p.ball(x, y, r, r + .8, CONE, { noise: .9 }); p.set(x - 1, y - r, K('#c98f5e')[4]) }
const tuft = (p, x, y, hex = '#8ea04e') => { for (let k = -2; k <= 2; k++) p.line(x + k, y, x + k * 2.2, y - 6 + Math.abs(k) * 1.5, hex, 3 + (k & 1)) }
// The numbers as strokes in a box of 9 by 9.
export const NUMBERS = {
  1: [[0, 4, 8, 4]], 2: [[1, 1, 7, 1], [0, 7, 8, 7]], 3: [[1, 0, 7, 0], [1, 4, 7, 4], [0, 8, 8, 8]],
  4: [[0, 1, 8, 1], [0, 1, 0, 7], [8, 1, 8, 7], [0, 7, 8, 7], [3, 1, 2, 4], [5, 1, 5, 4], [5, 4, 7, 4]],
  5: [[1, 0, 7, 0], [4, 0, 3, 8], [1, 4, 7, 4], [7, 4, 7, 8], [0, 8, 8, 8]],
  6: [[4, 0, 4, 1], [0, 3, 8, 3], [3, 5, 1, 8], [5, 5, 7, 8]], 7: [[0, 4, 8, 2], [4, 0, 4, 7], [4, 7, 8, 7], [8, 7, 8, 6]],
  8: [[3, 1, 0, 8], [5, 0, 8, 8]], 9: [[1, 3, 6, 3], [3, 0, 3, 4], [3, 4, 0, 8], [6, 3, 6, 7], [6, 7, 8, 8]],
  10: [[0, 4, 8, 4], [4, 0, 4, 8]],
}
export function number(p, x, y, n, hex = INK, v = 2) { for (const [a, b, c, d] of NUMBERS[n] || NUMBERS[1]) p.line(x + a, y + b, x + c, y + d, hex, v) }
const SIZES = [[13, 7], [20, 9], [29, 12], [40, 15]]
function sapling(p, x, y, size, s) {
  const [h, w] = SIZES[size]
  p.fill(x - 1, y - 4, 2, 4, BARK, 2)
  for (let t = 0; t < size + 2; t++) { const k = t / (size + 2), r = w * (1 - k * .8), v = y - 4 - k * (h - 5); p.ball(x, v, r, 4 + size * .5, s % 2 ? LEAF : '#7fa650', { noise: .5 }) }
  p.line(x, y - h - 2, x, y - h + 3, '#c3d480', 4)
}

export default {
  // Numbers along the road to the school. Under each as many notches as it says, for who cannot read it yet.
  mp_post: [32, 46, 16, 40, (p, v) => {
    const lean = [0, 1, -1, 0, 1, 0, -1, 1, 0, -1][v]
    p.post(-3, -20, 6, 21, BARK); p.fill(-3, -20, 6, 2, DARK, 1)
    p.plank(-10 + lean, -35, 20, 17, PINE, 3); p.plank(-10 + lean, -35, 20, 3, PALE, 4); p.fill(-9 + lean, -20, 18, 1, DARK, 2)
    number(p, -4 + lean, -31, v); p.fill(-8 + lean, -33, 1, 1, IRON, 1); p.fill(7 + lean, -33, 1, 1, IRON, 1)
    for (let k = 0; k < v; k++) p.fill(-2 + (k % 3) * 2, -15 + Math.floor(k / 3) * 4, 1, 3, PALE, 5)
    p.edge(); tuft(p, -7, 1); p.shadow(1, 1, 10, 3)
  }],
  // The oldest pine of all. The children counted with their faces against it, so it keeps their heights.
  mp_count: [100, 152, 50, 142, p => {
    pine(p, { h: 134, bare: .5, w: 38, hex: '#5a8a4c', s: 41, thick: 22, stubs: 1 })
    // Smoothed bark with one line a year.
    p.fill(-6, -44, 12, 40, PALE, 4); for (const [n, y] of [-8, -12, -17, -21, -26, -32].entries()) { p.fill(-5, y, 6 + n % 2 * 2, 1, INK, n === 5 ? 3 : 2); p.set(4, y, K(n === 5 ? '#9a6ac0' : INK)[3]) }
    p.edge(); p.shadow(2, 1, 24, 6)
  }],
  // A pine as broad as two children: one can hide behind it.
  mp_hide: [100, 150, 50, 140, p => {
    pine(p, { h: 132, bare: .52, w: 37, hex: '#4f7f4c', s: 44, thick: 30, stubs: 1 })
    p.ball(-1, -38, 4, 5, DARK, { lo: 0, flat: .8 }); p.ball(-1, -37, 2.6, 3.6, '#2f2328', { flat: 1, lo: 1 })
    p.edge(); p.shadow(2, 1, 27, 6)
  }],
  // The white box with slats that knows the weather.
  mp_weather: [64, 78, 20, 70, p => {
    for (const x of [-9, 28]) { p.post(x, -26, 4, 27, WHITE); p.line(x + 2, -4, 12, -24, WHITE, 2, 2) }
    p.fill(-11, -55, 46, 31, WHITE, 4); for (let y = -52; y < -26; y += 4) { p.fill(-8, y, 18, 2, '#c9cdc4', 3); p.fill(14, y, 18, 2, '#c9cdc4', 3) }
    p.fill(11, -55, 2, 31, '#b8b6ac', 2); p.poly([[-16, -55], [-6, -65], [31, -65], [40, -55]], BLUE, (x, y) => y < -63 ? 5 : (x + 90) % 9 === 0 ? 2 : 3)
    p.fill(8, -42, 2, 4, IRON, 2); p.edge(); p.shadow(12, 1, 27, 5)
  }],
  mp_shed: [74, 82, 24, 74, p => {
    p.fill(-14, -46, 52, 47, '#a87a55', 3); for (let x = -14; x < 38; x += 7) p.fill(x, -46, 1, 47, DARK, 2)
    p.fill(-7, -34, 18, 35, DARK, 1); p.plank(-9, -36, 22, 3, PALE, 4)
    for (const [x, hex] of [[-3, PINE], [4, '#b0683f']]) { p.fill(x, -31, 2, 29, hex, 4); p.fill(x - 2, -6, 6, 5, IRON, 3) }
    p.fill(18, -34, 14, 11, '#3a4a5a', 2); p.fill(18, -34, 14, 2, PALE, 4); p.line(20, -25, 27, -32, '#9fc0cc', 4)
    p.poly([[-21, -45], [-12, -66], [36, -66], [45, -45]], '#7d8a58', (x, y) => (y + 90) % 6 === 0 ? 1 : hash3((x + 90) >> 2, y, 4) < .2 ? 2 : 3); p.plank(-13, -68, 51, 3, DARK, 3)
    for (let k = 0; k < 14; k++) p.fill(-14 + hash3(k, 2, 3) * 50, -62 + hash3(k, 5, 3) * 15, 4, 1, NEEDLE, 4)
    p.edge(); p.shadow(13, 1, 32, 5)
  }],
  // The last wagon of the old mine; somebody planted it.
  mp_cart: [62, 50, 18, 42, p => {
    p.poly([[-14, -24], [36, -24], [31, -6], [-9, -6]], '#8a6a58', (x, y) => (x + 90) % 12 === 0 ? 1 : y < -22 ? 5 : 3); p.fill(-15, -25, 53, 3, IRON, 3)
    for (const x of [-3, 25]) { p.ball(x, -4, 6, 6, IRON, { lo: 1 }); p.ball(x, -4, 2, 2, WHITE, { flat: .6 }) }
    for (const [x, h] of [[-7, 9], [3, 13], [14, 10], [25, 14], [32, 8]]) { p.line(x, -25, x + 1, -25 - h, LEAF, 3); p.ball(x - 2, -24 - h * .6, 4, 3, LEAF, { noise: .5 }); p.ball(x + 1, -26 - h, 3, 2.6, x % 2 ? '#f0c95a' : '#e88a78', { lo: 2 }) }
    p.edge(); p.shadow(12, 1, 27, 5)
  }],
  // Two poles and a stick on nails: over it or under it.
  mp_jump: [54, 50, 27, 44, p => {
    for (const x of [-20, 17]) { p.post(x, -38, 4, 39, WHITE); for (let y = -34; y < -4; y += 8) p.fill(x, y, 4, 3, RED, 3); p.fill(x - 3, -1, 10, 3, DARK, 3) }
    for (let x = -22; x < 23; x++) for (let j = 0; j < 3; j++) p.set(x, -23 + j + Math.round(Math.sin((x + 22) / 45 * 3.14) * 1.5), K(Math.floor((x + 40) / 7) % 2 ? RED : WHITE)[4 - j])
    p.edge(); p.shadow(0, 1, 23, 3)
  }],
  mp_firewood: [62, 50, 18, 42, p => {
    for (let r = 0; r < 4; r++) for (let q = 0; q < 6 - r % 2; q++) { const x = -10 + q * 8.6 + r % 2 * 4.3, y = -5 - r * 7.4; p.ball(x, y, 4.6, 4, BARK, { lo: 1 }); p.ball(x, y, 3.2, 2.7, hash3(q, r, 2) < .4 ? '#e9c892' : PALE, { flat: .8, lo: 3 }); p.set(x, y, K(BARK)[2]) }
    p.post(-17, -34, 3, 35, DARK); p.post(39, -34, 3, 35, DARK); p.poly([[-21, -34], [-15, -40], [38, -40], [45, -34]], '#7d8a58', 3)
    p.edge(); p.shadow(12, 1, 30, 5)
  }],
  // A hut of branches that the children built behind the school: two fit in.
  mp_den: [96, 84, 36, 76, p => {
    p.poly([[-24, 0], [-20, -26], [-4, -50], [28, -50], [44, -26], [48, 0]], BARK, (x, y) => (x * 3 + y) % 7 < 2 ? 2 : 3)
    for (let k = 0; k <= 12; k++) { const x = -25 + k * 6.2, top = 12 + (k - 6) * 2.6; p.line(x, 0, top, -54 - (k % 3) * 2, k % 2 ? PINE : BARK, 3 + k % 2, 2) }
    for (let k = 0; k < 26; k++) { const q = hash3(k, 1, 4), y = -20 - q * 32, w = 34 * (1 - (q * 32) / 60); tuft(p, 12 + (hash3(k, 2, 4) - .5) * 2 * w, y, k % 3 ? '#6f9a48' : '#8ea04e') }
    p.poly([[-15, 1], [-13, -20], [-4, -34], [28, -34], [37, -20], [39, 1]], DARK, () => 1)
    p.line(-15, 0, -4, -35, PALE, 4, 2); p.line(39, 0, 28, -35, PALE, 4, 2); p.line(-6, -35, 30, -35, PALE, 4, 2)
    p.plank(41, -22, 16, 11, PALE, 4); for (const y of [-19, -16]) p.fill(44, y, 10, 1, INK, 2); p.fill(48, -11, 2, 12, BARK, 3)
    p.fill(12, -73, 2, 22, BARK, 3); p.edge(); p.shadow(12, 1, 40, 6)
  }],
  mp_barrow: [54, 40, 22, 32, p => {
    p.line(-20, -17, 4, -8, PINE, 3, 3); p.line(-20, -20, 4, -13, PINE, 4, 2); p.poly([[-8, -22], [23, -22], [17, -8], [-3, -8]], BLUE, (x, y) => y < -20 ? 5 : 3)
    for (let k = 0; k < 9; k++) p.ball(-4 + k * 2.8, -23 - Math.sin(k / 8 * 3.1) * 5, 4, 3, NEEDLE, { noise: 1.2 }); for (const x of [2, 12]) cone(p, x, -28)
    p.ball(18, -4, 5, 5, IRON, { lo: 1 }); p.ball(18, -4, 1.6, 1.6, WHITE); p.line(-6, -8, -8, 0, DARK, 3, 2)
    p.edge(); p.shadow(2, 1, 22, 4)
  }],
  // A tub for the first red leaves.
  mp_tub: [38, 40, 19, 32, p => {
    p.post(-12, -17, 24, 18, PINE, .2); p.fill(-12, -14, 24, 2, IRON, 3); p.fill(-12, -4, 24, 2, IRON, 3); p.ball(0, -18, 12, 4, DARK, { flat: .8 })
    for (let k = 0; k < 13; k++) p.ball(-9 + hash3(k, 1, 2) * 18, -19 - hash3(k, 2, 2) * 7, 3, 2.2, ['#dd6a34', '#edab3a', '#c94a30'][k % 3], { lo: 2 })
    p.edge(); p.shadow(1, 1, 15, 4)
  }],
  // The way home: little arrows, all cut by different hands, all to the meadow.
  mp_home: [50, 52, 25, 45, p => {
    p.post(-3, -36, 6, 37, BARK)
    for (const [y, x, w, hex] of [[-41, -20, 32, PINE], [-30, -17, 30, PALE], [-19, -14, 24, PINE]]) { for (let j = 0; j < 9; j++) p.fill(x - (4 - Math.abs(j - 4)), y + j, w + 4 - Math.abs(j - 4), 1, hex, j ? j === 8 ? 2 : 3 : 5); p.line(x + 4, y + 4, x + 13, y + 4, INK, 2); p.line(x + 4, y + 4, x + 7, y + 1, INK, 2); p.line(x + 4, y + 4, x + 7, y + 7, INK, 2) }
    p.ball(7, -26, 2.4, 2.2, WHITE, { flat: 1 }); p.edge(); tuft(p, 6, 1); p.shadow(1, 1, 11, 3)
  }],
  mp_pots: [44, 40, 22, 32, p => {
    for (const [x, y, r] of [[-8, 0, 8], [9, 1, 6]]) { p.post(x - r, y - r - 3, r * 2, r + 3, CLAY, .1); p.fill(x - r - 1, y - r - 5, r * 2 + 2, 3, CLAY, 4) }
    p.line(3, -10, 7, -2, DARK, 2)
    for (const [x, h, hex] of [[-12, 9, '#f3e9f0'], [-7, 14, '#f3e9f0'], [-3, 8, '#e8b8c8'], [9, 11, '#f0c95a']]) { p.line(x, -13, x, -13 - h, LEAF, 3); p.ball(x, -14 - h, 2.6, 2.2, hex, { lo: 3 }) }
    p.edge(); p.shadow(0, 1, 19, 4)
  }],
  // A plank on two stumps: the children sold cones here, and still do when nobody looks.
  mp_shop: [72, 54, 24, 46, p => {
    for (const x of [-12, 26]) p.post(x, -13, 10, 14, BARK, .2)
    p.plank(-20, -18, 64, 6, PINE, 3); p.plank(-20, -20, 64, 3, PALE, 4)
    for (const x of [-19, 40]) p.post(x, -44, 3, 26, DARK); for (let x = -21; x < 45; x++) for (let j = 0; j < 8 - ((x + 90) % 8 > 5 ? 2 : 0); j++) p.set(x, -45 + j, K(Math.floor((x + 88) / 8) % 2 ? RED : WHITE)[j ? 3 : 5])
    for (const x of [-13, -6, 1]) cone(p, x, -23, 2.6); p.ball(13, -23, 5, 3, PALE); for (const x of [10, 13, 16]) p.ball(x, -26, 1.8, 2, '#a8683a')
    p.ball(28, -24, 4, 4, CLAY); p.line(28, -28, 32, -34, LEAF, 4); p.ball(33, -34, 2, 2, MAPLE)
    p.edge(); p.shadow(12, 1, 33, 5)
  }],
  mp_basket: [34, 34, 17, 26, p => {
    for (let y = 0; y < 14; y++) for (let x = -11 - (y >> 3); x <= 11 + (y >> 3); x++) p.set(x, -y, K(PALE)[((x + 40) >> 1) + (y >> 1) & 1 ? 2 : 4])
    p.ball(0, -15, 13, 4.4, DARK, { flat: .7 }); p.ball(0, -15, 10.6, 3, '#5a4038', { flat: 1, lo: 1 }); p.edge(); p.shadow(0, 1, 14, 3)
  }],
  // Rows of the nursery: 0 to 3 are how high the pines are; from 4 on the first of a row, with its name board.
  mp_sapling: [46, 62, 23, 54, (p, v) => {
    p.ball(0, 0, 10, 3.4, '#8a5f3e', { flat: .5 }); sapling(p, v > 3 ? 5 : 0, 0, v % 4, v)
    if (v > 3) { p.fill(-12, -7, 2, 8, DARK, 3); p.plank(-18, -16, 15, 10, PALE, 4); for (let k = 0; k < [1, 3, 5, 6][v - 4]; k++) p.fill(-16 + (k % 3) * 4, -14 + Math.floor(k / 3) * 4, 2, 2, INK, 2) }
    p.edge(); p.shadow(0, 1, 11, 3)
  }],
  mp_can: [32, 30, 16, 23, p => { p.post(-7, -12, 13, 13, BLUE, 0); p.line(6, -5, 13, -13, BLUE, 3, 2); p.ball(-1, -13, 6, 2, '#33404c', { flat: 1, lo: 1 }); p.line(-7, -10, -11, -6, BLUE, 2, 2); p.edge(); p.shadow(0, 1, 11, 3) }],
  // A nesting box on a pole.
  mp_nest: [30, 66, 15, 60, p => { p.post(-2, -36, 4, 37, BARK); p.fill(-8, -50, 16, 16, PINE, 3); p.ball(0, -43, 3, 3, '#33262a', { flat: 1, lo: 1 }); p.poly([[-12, -50], [0, -57], [12, -50]], RED, 3); p.fill(-4, -37, 8, 1, DARK, 2); p.edge(); p.shadow(1, 1, 8, 3) }],
  // Swept needles: the heap grows with every pull of the rake.
  mp_heap: [72, 46, 36, 37, (p, v) => {
    const r = [0, 15, 22, 29][v], h = [0, 9, 16, 24][v]
    for (let y = 0; y <= h; y++) { const w = r * (1 - (y / h) ** 1.7); for (let x = -w; x <= w; x++) p.set(x, -y, K(hash3((x + 90) >> 2, y + 30, 3) < .3 ? '#a8713c' : '#d3a159')[clamp(Math.round(3.5 - x / r * 1.4 + (hash3(x + 90, (y + 30) >> 1, 4) - .5) * 2), 1, 5)]) }
    cone(p, r * .4, -h * .4, 2.4); p.edge(.6); p.shadow(1, 1, r + 3, 4)
  }],
  mp_rake: [30, 60, 15, 53, p => { p.line(-3, -44, 3, -5, PINE, 4, 2); p.fill(-5, -5, 17, 2, WOOD, 3); for (let x = -5; x < 12; x += 3) p.fill(x, -3, 1, 4, WOOD, 2); p.edge() }],
  // A round stone of the crossing, dry on its top.
  mp_step: [26, 20, 13, 12, (p, v) => { p.ball(0, 0, 10 + v, 5.4, '#a89c90', { noise: .3, flat: .3 }); p.ball(-1, -1.6, 7 + v, 3, '#cfc4b4', { flat: .8, lo: 3 }); p.edge(.55) }],
}
