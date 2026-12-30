// What stands about on North Wind Mountain: brown wood, grey stone, wool, and snow on everything. The origin is the
// ground in the middle of the first cell. Pure code, no page.
import { K, clamp, hash3, rock } from './pix.js'

const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
export const TIMBER = '#a9744c', BEAM = '#80563f', FRESH = '#dcb27c', SLATE = '#8b97a5', IRON = '#66727f', WOOLLY = '#f0e6d4', ROPE = '#d8c49a', HAY = '#dfbb62', RED = '#c9503f', BLUE = '#4f7fae', GLASS = '#a9d6e4'
export const WHITE = K('#dfeaf2', { dark: .07, light: .035 }), SHADY = K('#a9c0d6', { dark: .06, light: .05 })
export const lit = (R, v) => R[clamp(Math.round(v), 0, 5)]

// New snow lies on every edge that looks up: white, a little blue on the right, hanging over by a pixel here and there.
export function snowed(p, deep = 3, seed = 1, from = -999, to = 999, low = 999) {
  const has = (x, y) => x >= 0 && y >= 0 && x < p.w && y < p.h && p.body[y * p.w + x], tops = []
  for (let y = 0; y < p.h; y++) for (let x = 0; x < p.w; x++) if (has(x, y) && !has(x, y - 1)) tops.push([x, y])
  const up = new Set(tops.map(([x, y]) => x + ',' + y)), near = (x, y) => [-1, 0, 1].some(d => up.has(x + ',' + (y + d)))
  for (const [x, y] of tops) {
    if (!near(x - 1, y) || !near(x + 1, y) || x - p.ax < from || x - p.ax > to || y - p.ay > low) continue
    const wide = near(x - 2, y) && near(x + 2, y), n = Math.round((wide ? deep : deep * .5) + (hash3(x >> 1, y >> 2, seed) - .5) * 2)
    for (let j = -1; j < n; j++) p.set(x - p.ax, y - p.ay + j, j < 0 || j < n - 1 ? WHITE[j < 0 ? 5 : 4] : SHADY[4])
  }
  return p
}
export function icicles(p, x0, x1, y, seed) {
  for (let x = Math.round(x0); x < x1; x += 2) { const r = hash3(x >> 1, 4, seed), n = r > .45 ? Math.round((r - .4) * (r - .4) * 34) : 0; range(n, j => p.set(x, y + j, K('#bfe3ee')[j < n - 2 ? 4 : 5])); if (n > 6) range(n >> 1, j => p.set(x + 1, y + j, K('#bfe3ee')[2])) }
}
const wheel = (p, x, y, r, hex) => { for (let a = 0; a < 40; a++) p.set(x + Math.cos(a * .157) * r, y + Math.sin(a * .157) * r, K(hex)[a > 20 ? 4 : 2]); p.fill(x - 1, y - 1, 2, 2, hex, 3) }
const plate = (p, x, y, w, h, hex) => { range(w, i => range(h, j => p.set(x + i, y + j, lit(K(hex), 4 - j / h * 1.4 - i / w * .8)))) }
// The five icicles of the harp: x, length. The page lets them ring (north_wind_live.js).
export const CHIMES = [[-4, 27], [8, 22], [20, 18], [32, 14], [44, 10]]
// A log seen from its end, as in a pile.
const round = (p, x, y, r) => { p.ball(x, y, r, r, BEAM, { flat: .5 }); p.ball(x, y, r - 1.3, r - 1.3, FRESH, { flat: .7 }); p.ball(x, y, 1.2, 1.2, TIMBER) }

const make = (size, paint, { shade, deep = 3, low } = {}) => [...size, (p, v) => { paint(p, v); if (deep) snowed(p, deep, 3 + v, -999, 999, low); p.edge(); if (shade) p.shadow(...shade) }]
export const PROPS = {
  // A hurdle of plaited twigs that keeps the wind off. One stake leans.
  nw_break: make([86, 46, 18, 39], (p, v) => {
    range(5, n => p.post(-12 + n * 17, -27 - (n + v) % 3 * 2, 4, 28 + (n + v) % 3 * 2, BEAM))
    range(73, i => range(8, r => { const wave = Math.sin(i * .37 + r * 3.14) > 0; p.set(-12 + i, -22 + r * 3 - (wave ? 1 : 0), K(r % 2 ? TIMBER : '#b08a5a')[wave ? 4 : 2]); p.set(-12 + i, -21 + r * 3 - (wave ? 1 : 0), K(TIMBER)[wave ? 3 : 1]) }))
    range(8, n => { const x = 2 + n * 7; p.ball(x, 1, 7, 3.4 + hash3(n, v, 1) * 3, '#dfeaf2', { lo: 3 }) })
  }, { shade: [24, 2, 42, 5] }),
  nw_hay: make([50, 48, 25, 40], (p, v) => {
    if (v) { p.ball(0, -13, 16, 14, HAY, { noise: .5 }); range(4, r => range(26, a => p.set(Math.cos(a * .24) * (3 + r * 3.4), -13 + Math.sin(a * .24) * (2.6 + r * 3), K(HAY)[r % 2 ? 2 : 4]))) } else {
      for (let y = -31; y <= 0; y++) { const h = 17 * Math.sqrt(Math.min(1, (y + 33) / 20)); for (let x = -h; x <= h; x++) p.set(x, y, lit(K(HAY), 3.6 - x / 17 * 1.4 + (hash3(Math.round(x), y >> 2, 2) - .5) * 2.4)) }
      p.line(9, -24, 15, 1, TIMBER, 3, 2); p.line(9, -24, 5, -33, IRON, 3); p.line(9, -24, 13, -34, IRON, 3); p.line(9, -24, 9, -34, IRON, 4)
    }
  }, { shade: [3, 1, 19, 5], deep: 4 }),
  // Yarn that Aunt Qiu has dyed, hung up to dry between two posts.
  nw_wool: make([84, 52, 18, 45], p => {
    p.post(-12, -38, 4, 39, BEAM); p.post(56, -38, 4, 39, BEAM); p.fill(-13, -35, 74, 3, TIMBER, 4); p.fill(-13, -33, 74, 1, TIMBER, 2)
    ;['#d9685a', WOOLLY, '#6f9cc4', '#e2b45a', WOOLLY, '#7fae86'].forEach((hex, n) => { const x = -3 + n * 10, h = 17 + hash3(n, 2, 5) * 5; for (let j = 0; j < h; j++) { const q = 3.4 + Math.sin(j / h * Math.PI) * 1.4; for (let i = -q; i <= q; i++) p.set(x + i, -34 + j, lit(K(hex), 3.7 - i / q * .9 + (j + Math.round(i)) % 3 * -.5)) } p.fill(x - 3, -34, 7, 2, hex, 2) })
  }, { shade: [24, 1, 38, 4] }),
  nw_cans: make([40, 38, 17, 31], p => { for (const [x, y, s] of [[-6, -1, 1], [8, 1, .85]]) { p.post(x - 6 * s, y - 15 * s, 12 * s | 0, 15 * s | 0, '#b9c6cf', .04); p.post(x - 4 * s, y - 20 * s, 8 * s | 0, 6 * s | 0, '#9fb0bc', 0); p.fill(x - 5 * s, y - 23 * s, 10 * s | 0, 3, '#c9d6dd', 4); p.fill(x - 6 * s, y - 9 * s, 12 * s | 0, 1, '#7c93a3', 2) } }, { shade: [2, 1, 15, 4], deep: 2 }),
  // A lantern on a bent pole, wrapped in red wool below so that nobody gets stuck with bare hands.
  nw_lamp: make([44, 70, 16, 62], p => {
    range(48, y => { const x = Math.sin(y * .09) * 1.3; range(4, i => p.set(x - 2 + i, -y, K(BEAM)[[4, 3, 2, 1][i]])) })
    p.line(0, -47, 9, -51, BEAM, 4, 3); p.line(9, -51, 13, -48, BEAM, 3, 2); p.line(13, -48, 13, -44, IRON, 3)
    p.fill(9, -44, 9, 2, IRON, 4); plate(p, 9, -42, 9, 9, '#f3d489'); p.fill(13, -42, 1, 9, IRON, 3); p.fill(8, -33, 11, 2, IRON, 2)
    range(4, n => p.fill(-3, -23 + n * 3, 6, 2, RED, n % 2 ? 3 : 4)); p.ball(0, 0, 7, 3, '#dfeaf2', { lo: 3 })
  }, { shade: [3, 1, 9, 3] }),
  nw_saw: make([70, 46, 20, 38], p => {
    for (const x of [-4, 26]) { p.line(x - 6, 0, x + 5, -22, BEAM, 3, 4); p.line(x + 6, 0, x - 5, -22, TIMBER, 3, 4) }
    for (let x = -15; x <= 41; x++) for (let j = -5; j <= 5; j++) p.set(x, -20 + j, lit(K(TIMBER), 3.2 - j / 5 * 1.5 - (hash3(x >> 3, j + 9 >> 1, 7) < .2 ? 1 : 0)))
    round(p, 42, -20, 5.4); range(26, n => p.set(4 + hash3(n, 1, 8) * 20, 1 - hash3(n, 2, 8) * 4, K(FRESH)[3 + n % 3]))
  }, { shade: [12, 1, 30, 5] }),
  nw_planks: make([70, 40, 20, 32], p => { range(5, n => { p.plank(-14 + n % 2 * 3, -6 - n * 4, 52 - n * 3, 4, n % 2 ? FRESH : '#c99a66', 4); p.fill(-14 + n % 2 * 3, -6 - n * 4, 1, 4, FRESH, 5) }); p.post(-9, -2, 5, 3, BEAM); p.post(28, -2, 5, 3, BEAM) }, { shade: [12, 1, 30, 4], deep: 4 }),
  // Stones people have put up on both rims. Rings in the rock look like a voice.
  nw_echo: make([44, 56, 21, 49], (p, v) => {
    for (let y = -42; y <= 2; y++) { const k = (y + 42) / 44, q = 6 + k ** .6 * 9, lean = (1 - k) * (v ? -3 : 3); for (let x = -q; x <= q; x++) p.set(x + lean, y, lit(K(SLATE), 3.9 - x / q * 1.7 - (hash3(x + 40 >> 2, y + 60 >> 2, 9 + v) < .2 ? .9 : 0) - k * .4)) }
    range(3, r => { for (let a = -.9; a < .9; a += .1) p.set((v ? -3 : 3) * .5 - 4 + Math.cos(a) * (4 + r * 4), -24 + Math.sin(a) * (4 + r * 4), K(SLATE)[1]) })
    p.ball(-11, 1, 6, 4, SLATE, { noise: .5 }); p.ball(12, 2, 5, 3, SLATE, { noise: .5 })
  }, { shade: [3, 2, 17, 5], deep: 4, low: -26 }),
  nw_stump: make([42, 34, 21, 26], (p, v) => {
    if (v) { p.post(-8, -11, 17, 12, BEAM, .3); p.ball(0, -12, 10, 4, FRESH, { flat: .8 }); p.ball(0, -12, 6, 2.4, '#c99a66', { flat: .8 }); return } // cut down to a small stool
    p.post(-11, -15, 23, 16, BEAM, .3); p.line(-12, 0, -16, 2, BEAM, 3, 3); p.line(11, 0, 15, 2, BEAM, 2, 3)
    p.ball(0, -16, 12, 5, FRESH, { flat: .8 }); for (const r of [9, 6, 3]) range(30, a => p.set(Math.cos(a * .21) * r, -16 + Math.sin(a * .21) * r * .42, K('#c99a66')[2]))
  }, { shade: [2, 1, 16, 4], deep: 0 }),
  nw_bench: make([70, 44, 20, 36], (p, v) => {
    for (const x of [-9, 28]) { p.post(x, -12, 5, 13, BEAM); if (!v) p.post(x, -29, 4, 18, BEAM) }
    p.plank(-14, -15, 53, 4, TIMBER, 4); p.fill(-14, -11, 53, 2, BEAM, 2); if (!v) { p.plank(-13, -28, 51, 4, TIMBER, 4); p.plank(-13, -22, 51, 3, TIMBER, 3) } else { range(18, i => p.fill(-2 + i, -16, 1, 5, '#c9584a', i % 6 < 2 ? 5 : 3)); range(18, i => p.fill(-2 + i, -11, 1, 2 + i % 2, '#c9584a', 2)) }
  }, { shade: [12, 1, 30, 4], deep: 2 }),
  nw_wood: make([70, 46, 20, 38], p => { for (let r = 0; r < 4; r++) for (let n = 0; n < 6 - r; n++) round(p, -8 + n * 9 + r * 4.5, -4 - r * 7, 4.6); p.post(-15, -20, 3, 21, BEAM); p.post(43, -20, 3, 21, BEAM) }, { shade: [13, 1, 32, 5], deep: 4 }),
  // Two spare sledges leaning on a post at the start of the run.
  nw_sleds: make([48, 56, 23, 48], p => {
    p.post(-3, -38, 5, 39, BEAM); p.fill(-12, -40, 26, 9, FRESH, 4); p.fill(-12, -33, 26, 2, FRESH, 2); p.line(-7, -36, 6, -36, RED, 3, 2); p.line(6, -36, 2, -38, RED, 3); p.line(6, -36, 2, -34, RED, 3)
    for (const [x, hex] of [[-14, RED], [9, BLUE]]) { p.line(x, 0, x + 3, -26, TIMBER, 4, 3); p.line(x + 8, 0, x + 9, -26, TIMBER, 3, 3); range(4, n => p.plank(x, -5 - n * 6, 11, 3, hex, 4)) }
  }, { shade: [2, 1, 20, 4] }),
  // The end of the run: two poles and a string of small flags.
  nw_goal: make([86, 62, 18, 54], p => { for (const x of [-12, 56]) { p.post(x, -44, 4, 45, BEAM); p.ball(x + 2, -46, 3, 3, RED); range(5, n => p.fill(x, -34 + n * 8, 4, 4, WOOLLY, 4)) } range(66, i => p.set(-8 + i, -40 + Math.sin(i / 66 * Math.PI) * 7, K(ROPE)[4])); range(8, n => { const x = -4 + n * 8, y = -39 + Math.sin((x + 8) / 66 * Math.PI) * 7; range(6, j => p.fill(x + (j >> 1), y + j, 6 - j, 1, [RED, WOOLLY, BLUE, '#e2b45a'][n % 4], 4)) }) }, { deep: 0 }),
  // The logs of the Machop, one of them polished by all the hands.
  nw_logs: make([88, 42, 20, 33], p => {
    const log = (x0, x1, y, r, hex) => { for (let x = x0; x <= x1; x++) for (let j = -r; j <= r; j++) p.set(x, y + j, lit(K(hex), 3.3 - j / r * 1.7 - (hash3(x + 40 >> 3, j + 9 >> 1, 12) < .2 ? 1 : 0))); round(p, x1 + 1, y, r + .4) }
    log(-13, 44, -17, 6, BEAM); log(-6, 58, -6, 6.5, TIMBER); range(10, i => p.set(8 + i, -11, K(FRESH)[5]))
  }, { shade: [24, 2, 42, 5], deep: 4, low: -10 }),
  // A door in the snow: cabbages sleep behind it.
  nw_cellar: make([92, 56, 22, 46], p => {
    for (let y = -38; y <= 4; y++) { const k = (y + 39) / 43, q = 42 * Math.sqrt(1 - (1 - k) ** 2); for (let x = -q; x <= q; x++) p.set(24 + x, y, x > q * .35 ? lit(SHADY, 4.6 - x / q * 1.2) : lit(WHITE, 4.1 - k * .8 - x / q * .7)) }
    range(28, i => range(27, j => p.set(10 + i, -26 + j, K(BEAM)[1]))); range(26, i => range(24, j => p.set(11 + i, -23 + j, lit(K(TIMBER), i % 6 === 5 ? 1 : 3.3 - j * .02))))
    p.fill(8, -28, 32, 4, BEAM, 4); p.post(8, -26, 4, 28, BEAM); p.post(36, -26, 4, 28, BEAM); p.fill(11, -16, 26, 2, IRON, 3); p.fill(11, -6, 26, 2, IRON, 3); p.ball(32, -11, 2, 2, IRON)
    range(12, n => p.line(9 + n * 2.6, 2, 8 + n * 2.6 + hash3(n, 1, 5) * 4, 4, HAY, 4))
  }, { shade: [26, 4, 44, 5], deep: 2, low: -24 }),
  // Icicles somebody has hung up by length. Each has its own note.
  nw_harp: make([98, 60, 18, 52], p => { p.post(-13, -44, 5, 45, BEAM); p.post(55, -44, 5, 45, BEAM); p.fill(-16, -45, 80, 5, TIMBER, 4); p.fill(-16, -41, 80, 1, TIMBER, 2); p.line(-13, -30, -4, -41, BEAM, 3, 2); p.line(58, -30, 50, -41, BEAM, 3, 2); for (const [x] of CHIMES) p.fill(x - 1, -40, 2, 3, ROPE, 4); p.line(60, -4, 66, -14, TIMBER, 4, 2); p.ball(66, -15, 3, 3, RED) }, { shade: [24, 1, 40, 4], deep: 4 }),
  nw_vane: make([44, 90, 20, 82], p => { p.post(-3, -58, 6, 59, BEAM); p.ball(0, 0, 11, 6, SLATE, { noise: .5 }); p.fill(-15, -46, 30, 2, IRON, 4); p.fill(-1, -50, 2, 10, IRON, 3); p.ball(0, -59, 4, 3, IRON) }, { shade: [3, 2, 14, 4] }),
  // A shelter on the way along the cliff: three walls of boards, a bench, and a post with marks for how tall Tang was.
  nw_hut: make([104, 82, 28, 74], p => {
    range(74, i => range(44, j => p.set(-13 + i, -50 + j, lit(K('#8b6148'), i % 8 === 7 ? 0 : 2.4 - j * .02 - (j < 9 ? 1 : 0)))))
    p.plank(-8, -14, 64, 4, TIMBER, 4); p.fill(-8, -10, 64, 5, BEAM, 1); p.post(-15, -52, 6, 53, TIMBER); p.post(57, -52, 6, 53, TIMBER); range(5, n => p.fill(-14, -16 - n * 6, 4, 1, WOOLLY, 5))
    for (let y = -70; y <= -47; y++) { const k = (y + 70) / 23, a = -5 - k * 17, b = 53 + k * 17; for (let x = a; x <= b; x++) p.set(x, y, x > b - 14 * k ? SHADY[3] : lit(WHITE, 4.6 - k * 1.1 - (hash3(x + 40 >> 2, y + 80 >> 1, 5) < .1 ? 1 : 0))) }
    range(92, i => p.fill(-22 + i, -47, 1, 3 + hash3(i >> 2, 1, 14) * 3 | 0, '#dfeaf2', i > 70 ? 2 : 3)); icicles(p, -20, 68, -44, 15)
  }, { shade: [26, 2, 44, 5], deep: 0 }),
  nw_bellows: make([68, 46, 20, 38], p => {
    p.post(-12, -9, 5, 10, BEAM); p.post(26, -9, 5, 10, BEAM); p.poly([[-15, -13], [24, -24], [30, -17], [24, -8]], '#8a4a3c', (x, y) => (x + 60) % 6 < 2 ? 1 : 3); p.poly([[-16, -14], [25, -27], [31, -22], [-14, -11]], TIMBER, 4); p.poly([[-15, -11], [25, -9], [28, -5], [-14, -8]], TIMBER, 2)
    p.line(-15, -12, -22, -10, IRON, 4, 3); p.line(29, -25, 40, -31, TIMBER, 4, 3); p.ball(41, -31, 2.6, 2.6, RED)
  }, { shade: [10, 1, 28, 4], deep: 0 }),
  nw_anvil: make([44, 38, 21, 30], p => { p.post(-8, -11, 16, 12, BEAM, .3); p.fill(-7, -16, 14, 5, IRON, 2); p.fill(-13, -22, 24, 6, IRON, 3); p.fill(-13, -22, 24, 2, IRON, 5); p.line(-13, -21, -18, -20, IRON, 4, 3); p.fill(-4, -14, 8, 2, IRON, 4); p.line(4, -24, 14, -27, TIMBER, 4, 2); p.fill(1, -28, 6, 6, IRON, 4) }, { shade: [2, 1, 14, 4], deep: 0 }),
  nw_ore: make([44, 38, 21, 30], (p, v) => { range(7, n => rock(p, [-10, 1, 11, -5, 6, 1, -13][n] + v, [-4, -3, -4, -10, -10, -16, 0][n], 7, 6, n % 3 === 1 ? '#a87a5e' : SLATE, n + v * 9)); for (const [x, y] of [[-4, -12], [8, -6], [1, -18]]) { p.fill(x, y, 2, 2, '#e8c06a', 5); p.set(x + 2, y + 1, K('#e8c06a')[3]) } }, { shade: [2, 1, 18, 5] }),
  // The rails of the mine: they come out from under the snow, and end at a wooden block. The cart is drawn by the page.
  nw_rail: [40, 160, 20, 14, p => {
    range(10, n => { const y = -8 + n * 14; p.plank(-13, y, 26, 5, BEAM, 3); if (hash3(n, 3, 16) < .5) p.fill(-13 + hash3(n, 1, 16) * 14, y, 9, 3, '#dfeaf2', 4) })
    for (const x of [-9, 7]) { p.fill(x, -10, 2, 138, IRON, 5); p.fill(x + 2, -10, 1, 138, IRON, 1) }
    p.fill(-14, 126, 28, 8, TIMBER, 4); p.fill(-14, 131, 28, 4, TIMBER, 2); p.edge(.5)
  }],
  // The washing line of the house. The gloves are drawn by the page, because they swing.
  nw_wash: make([84, 48, 18, 41], p => { p.post(-12, -33, 4, 34, BEAM); p.post(56, -33, 4, 34, BEAM); p.fill(-15, -34, 10, 2, TIMBER, 4); p.fill(53, -34, 10, 2, TIMBER, 4) }, { shade: [24, 1, 36, 3] }),
  nw_rock: make([56, 46, 27, 37], (p, v) => { rock(p, -3, -9, 17, 17, SLATE, v + 21); rock(p, 13, -3, 10, 9, '#9b979c', v + 22); if (v) rock(p, -15, -2, 7, 6, SLATE, v + 23) }, { shade: [3, 2, 24, 6], deep: 6, low: -5 }),
  nw_barrel: make([34, 48, 16, 41], (p, v) => { for (let y = -23; y <= 0; y++) { const q = 9 + Math.sin((y + 23) / 23 * Math.PI) * 2.4; for (let x = -q; x <= q; x++) p.set(x, y, lit(K(TIMBER), 3.8 - (x / q + .3) * 1.6 - ((x + 40 | 0) % 5 === 0 ? 1 : 0))) } for (const y of [-19, -5]) range(21, i => p.fill(-10 + i, y, 1, 2, IRON, i < 7 ? 4 : i < 14 ? 3 : 1)); if (v) { p.ball(0, -23, 9, 3, '#7ab0c8', { flat: .6 }); p.line(3, -24, 10, -33, TIMBER, 4, 2) } }, { shade: [2, 1, 13, 4], deep: 3 }),
  // ---- What the page places itself (north_wind_live.js, north_wind_story.js) ----
  // The snow lamp by how far it is built: a ring of balls, a second one, the top; then a candle that shines through.
  nw_snowlamp: make([42, 42, 21, 35], (p, v) => {
    const ball = (x, y) => p.ball(x, y, 4.6, 4.4, v > 4 ? '#ffe7b4' : '#dfeaf2', { flat: .5 })
    if (!v) {
      p.line(12, -2, 12, -31, '#7a4b30', 3); for (let n = 0; n < 9; n++) p.fill(3 + n, -31 + (n < 4 ? 3 - n * .7 : 0) | 0, 1, n < 4 ? 2 + n * 1.4 | 0 : 8, '#ffb02e', 4)
      p.ball(-9, -4, 8, 7, '#cfe0ee', { flat: .3 }); p.ball(-5, -13, 5, 4.6, '#dfeaf2', { flat: .4 }); p.ball(10, -3, 7, 5, '#cfe0ee', { flat: .3 }); p.fill(-4, -10, 9, 10, '#ea4a35', 4); p.fill(-4, -10, 2, 10, '#ff8a6a', 5); p.fill(-5, -12, 11, 2, '#e9eff4', 5); p.line(-4, -12, 0, -17, '#6b4a38', 2); p.line(0, -17, 4, -12, '#6b4a38', 2); return }
    for (const x of [-10, -3.4, 3.4, 10]) ball(x, -4)
    if (v > 1) for (const x of [-6.6, 0, 6.6]) ball(x, -11)
    if (v > 2) { ball(-3.3, -18); ball(3.3, -18); ball(0, -24) }
    if (v > 3) { p.fill(-2, -10, 5, 7, '#5b4a4a', 1); p.fill(0, -8, 2, 5, WOOLLY, 4); if (v > 4) { p.fill(-2, -10, 5, 7, '#ff9f45', 4); p.fill(0, -9, 2, 4, '#fff1b0', 5) } }
  }, { shade: [1, 1, 14, 4], deep: 0 }),
  // The round stone: whole, struck, cracked, open with blue crystals inside.
  nw_geode: make([48, 40, 24, 32], (p, v) => {
    if (v < 3) {
      p.ball(0, -10, 13, 11, SLATE, { flat: .3 }); p.ball(-4, -14, 4, 2, '#a7b2be')
      if (v) p.line(-3, -20, 0, -14, '#3f4a58', 1)
      if (v > 1) { p.line(0, -14, -4, -8, '#3f4a58', 1); p.line(-4, -8, 1, -2, '#3f4a58', 1); p.fill(-2, -11, 2, 3, '#8fe0f5', 5) }
      return
    }
    for (const s of [-1, 1]) {
      p.ball(s * 11, -7, 10, 10, SLATE, { flat: .3 }); p.ball(s * 13, -13, 6, 4, '#a7b2be', { flat: .5 }); p.ball(s * 9, -7, 5.6, 6.6, '#2f5f8c', { flat: .8 })
      for (const [x, y, h] of [[-4, -4, 6], [-1, -3, 9], [3, -4, 7]]) { p.line(s * 9 + x, y, s * 9 + x, y - h, '#5fb4dc', 4); p.set(s * 9 + x, y - h, K('#d8f6ff')[5]); p.line(s * 9 + x + 1, y, s * 9 + x + 1, y - h + 2, '#3a86b8', 3) }
    }
  }, { shade: [1, 1, 18, 5], deep: 2, low: -14 }),
  // A snowman: scarf and size by number; 10 the one of grandfather and child, 11 after a warm visit, 12 of clear ice.
  nw_man: make([44, 60, 22, 52], (p, v) => {
    const big = v === 10 ? 1.34 : v === 11 ? .72 : .96 + v % 3 * .06, wide = v === 11 ? 1.32 : 1, ice = v === 12
    const ball = (y, r) => { for (let j = -r; j <= r; j++) for (let i = -r * wide; i <= r * wide; i++) { const a = i / r / wide, b = j / r; if (a * a + b * b > 1) continue; const l = -a * .5 - b * .62 + .5 * Math.sqrt(1 - a * a - b * b); p.set(i, y + j, ice ? lit(K('#8fd0ea', { light: .09 }), l * 3.4 + 2.2) : l < -.12 ? SHADY[l < -.34 ? 2 : 3] : lit(WHITE, 2.6 + l * 2.4)) } }
    ball(-6.4 * big, 7.6 * big); ball(-18 * big, 5.6 * big)
    const y = Math.round(-19 * big), hex = v === 10 ? '#b5402f' : ['#d9584c', '#4d86c4', '#e0a83c', '#6aa36a', '#a56bbd', '#e2896a', '#4fa5a0'][v % 7]
    p.fill(-3, y, 2, 2, '#3a2f3f', 1); p.fill(2, y, 2, 2, '#3a2f3f', 1); p.fill(0, y + 2, 5, 2, '#ef8a3a', 4); p.fill(0, y + 3, 4, 1, '#ef8a3a', 2)
    const s = Math.round(-12.4 * big); p.fill(-5, s, 11, 3, hex, 3); p.fill(-5, s, 11, 1, hex, 5); p.fill(3, s + 2, 3, v === 10 ? 9 : 6, hex, 3); p.fill(3, s + (v === 10 ? 9 : 6), 3, 1, WOOLLY, 4); for (let i = -4; i < 6; i += 3) p.fill(i, s + 1, 1, 1, v === 10 ? '#e07a58' : WOOLLY, 4)
    const w = 7 * big * wide; p.line(-w, -8 * big, -w - 5, -12 * big - v % 2 * 3, BEAM, 3); p.line(w, -8 * big, w + 5, -12 * big + v % 2 * 2, BEAM, 2)
    p.fill(-1, Math.round(-7 * big), 2, 2, '#3a2f3f', 2); if (v === 10) { p.fill(-7, y - 7, 15, 3, '#6b4a3a', 3); p.fill(-4, y - 12, 9, 6, '#6b4a3a', 4) } else if (v % 4 === 2) { p.ball(0, y - 6, 4, 3, hex); p.fill(-5, y - 5, 11, 2, WOOLLY, 4) }
  }, { shade: [1, 1, 10, 3], deep: 0 }),
  // The snow that has come down in the pass: 0 as high as a house, with a board stuck in it; 1 what is left at the sides.
  nw_slide: make([130, 162, 65, 136], (p, v) => {
    // Lumps of snow that have rolled onto each other, small ones above, large ones below; blue where they meet.
    const lump = (x, y, r) => { for (let b = -r; b <= r; b++) for (let a = -r * 1.25; a <= r * 1.25; a++) { const u = a / r / 1.25, w = b / r, d = u * u + w * w; if (d > 1) continue; const l = -u * .45 - w * .75 + .35 * Math.sqrt(1 - d); p.set(x + a, y + b, d > .84 && w > -.2 ? SHADY[1] : l < -.3 ? SHADY[2] : l < -.02 ? SHADY[3] : lit(WHITE, 3 + l * 2.6)) } }
    if (v) { for (const [x, y, r] of [[-41, -20, 9], [40, -17, 8], [-38, -9, 11], [41, -6, 10], [-28, -4, 7], [31, -2, 6], [-43, 0, 7], [43, 2, 5]]) lump(x, y, r); return }
    for (let row = 0; row < 11; row++) { const y = -106 + row * 10.6, half = 27 + Math.min(row, 5) * 3.6, n = 5 - (row & 1); for (let k = 0; k <= n; k++) lump(-half + k / n * half * 2 + (hash3(k, row, 33) - .5) * 9, y + (hash3(k, row, 34) - .5) * 7 + Math.abs(k / n - .5) * 9, 9 + row * .45 + hash3(k, row, 35) * 5) }
    if (!v) { p.post(-2, -36, 4, 38, BEAM); p.fill(-21, -44, 43, 17, FRESH, 4); p.fill(-21, -29, 43, 2, FRESH, 1); for (let n = 0; n < 3; n++) p.fill(-16, -41 + n * 4, [31, 25, 17][n], 1, BEAM, 2); rock(p, 32, -52, 9, 7, SLATE, 35); rock(p, -30, -74, 8, 6, SLATE, 36); p.line(24, -84, 40, -92, BEAM, 3, 3); p.line(30, -87, 34, -96, BEAM, 3, 2) }
  }, { deep: 0 }),
  // A sledge from the side one sees when it comes down: 0 the body, 1 the front board that covers the feet.
  nw_sled: make([40, 34, 20, 24], (p, v) => { if (v) { p.plank(-9, -7, 19, 5, RED, 4); p.plank(-10, -2, 21, 3, TIMBER, 4); p.line(-11, 3, -8, -8, TIMBER, 4, 2); p.line(11, 3, 9, -8, TIMBER, 2, 2) } else { for (let n = 0; n < 4; n++) p.plank(-9, -16 + n * 4, 19, 3, n % 2 ? RED : '#d9685a', 4); p.line(-11, -17, -11, 3, TIMBER, 4, 2); p.line(11, -17, 11, 3, TIMBER, 2, 2) } }, { deep: 0 }),
  nw_cart: make([44, 44, 21, 36], p => { p.poly([[-14, -20], [15, -20], [11, -4], [-10, -4]], IRON, (x, y) => (x + 40) % 9 === 0 ? 1 : 3); p.fill(-15, -22, 31, 3, IRON, 5); for (const [x, y, r] of [[-7, -24, 6], [3, -26, 7], [10, -23, 5]]) rock(p, x, y, r, r - 1, x === 3 ? '#a87a5e' : SLATE, x + 40); p.fill(4, -29, 2, 2, '#e8c06a', 5); wheel(p, -8, -2, 4, IRON); wheel(p, 9, -2, 4, IRON) }, { shade: [1, 2, 15, 3], deep: 0 }),
  // The table in the yard; the bowls steam in north_wind_story.js.
  nw_table: make([92, 50, 22, 40], p => {
    for (const x of [-12, 54]) p.post(x, -8, 5, 10, BEAM); p.fill(-15, -22, 78, 14, FRESH, 4); for (let n = 1; n < 3; n++) p.fill(-15, -22 + n * 5, 78, 1, FRESH, 2); p.fill(-15, -9, 78, 3, TIMBER, 3); p.fill(-15, -6, 78, 1, TIMBER, 1)
    for (let i = 0; i < 24; i++) p.fill(12 + i, -23, 1, 16 - (i % 4 === 3 ? 1 : 0), i % 6 < 3 ? RED : WOOLLY, 4)
    p.ball(24, -24, 9, 6, IRON); p.ball(24, -28, 8, 3, '#e8a54e', { flat: .7 }); for (const x of [-9, 2, 41, 52]) { p.ball(x, -16, 4.6, 3, WOOLLY); p.ball(x, -17.4, 3.4, 1.6, '#e8a54e', { flat: .8 }) }
  }, { shade: [23, 1, 40, 5], deep: 0 }),
  // One small white flower in the lee of a stone (easter egg 9 of the valley).
  nw_flower: make([44, 34, 24, 26], p => { rock(p, -11, -6, 9, 9, SLATE, 41); rock(p, -2, -1, 5, 4, '#9b979c', 42); p.line(6, 1, 7, -9, '#5f9a5a', 3); p.line(6, -2, 10, -4, '#5f9a5a', 4); p.line(6, -1, 3, -4, '#5f9a5a', 3); for (const [x, y] of [[7, -13], [4, -11], [10, -11], [5, -8], [9, -8]]) p.ball(x, y, 2, 2, '#f4f0ff', { lo: 4 }); p.ball(7, -10, 1.3, 1.3, '#f2c14e', { lo: 4 }) }, { shade: [-2, 2, 16, 3], deep: 0 }),
  // The old bridge post with the lighthouse that somebody has carved into it.
  nw_post: make([40, 70, 20, 62], p => { p.post(-8, -42, 17, 44, BEAM, .3); p.fill(-10, -47, 21, 6, '#dfeaf2', 4); p.fill(-10, -42, 21, 1, '#a9c0d6', 3); const c = '#efd9b2'; p.fill(-2, -26, 5, 13, c, 4); p.fill(-3, -13, 7, 2, c, 4); p.fill(-3, -31, 7, 4, c, 5); p.fill(-1, -34, 3, 3, c, 4); p.line(5, -29, 7, -30, c, 4); p.line(-5, -29, -7, -30, c, 4); p.fill(-6, -8, 12, 1, c, 3); p.fill(-6, -6, 9, 1, c, 3) }, { shade: [2, 1, 12, 4], deep: 0 }),
  // Three cushions for Hoppip beside the kettle.
  nw_cushions: make([80, 24, 20, 16], p => { for (let n = 0; n < 3; n++) { p.ball(-6 + n * 20, -3, 9, 4, ['#d9685a', '#7f9cc4', '#d8b45a'][n]); p.fill(-10 + n * 20, -5, 6, 1, WOOLLY, 4) } }, { shade: [14, 1, 30, 3], deep: 0 }),
}
