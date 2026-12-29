// The five houses of North Wind Mountain. Snow lies thick on every roof and hangs over the walls; below it are logs,
// red boards, stone. The origin is the ground in the middle of the doorstep row. Pure code, no page.
import { K, hash3 } from './pix.js'
import { BEAM, BLUE, FRESH, GLASS, HAY, IRON, RED, SHADY, SLATE, TIMBER, WHITE, WOOLLY, icicles, lit } from './north_wind_props.js'

const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
// Logs lying on each other, their ends sticking out at the corners.
function logs(p, x, w, h, hex, seed) {
  range(h, j => { const n = Math.floor(j / 7), v = j % 7, out = n % 2 ? 3 : 1; for (let i = -out; i < w + out; i++) p.set(x + i, -h + j, lit(K(hex), [4.4, 4, 3.4, 3, 2.4, 1.6, .4][v] - i / w * .8 - (j < 9 ? 1.4 : 0) - (hash3(i + 90 >> 3, n, seed) < .14 ? .8 : 0))) })
}
function boards(p, x, w, h, hex, seed, step = 7) {
  range(w, i => range(h, j => { const n = Math.floor(i / step), e = i % step; p.set(x + i, -h + j, lit(K(hex), e === step - 1 ? .8 : 3.3 + (hash3(n, 1, seed) - .5) * .9 + (e === 0 ? .8 : 0) - i / w * .8 - (j < 8 ? 1.3 : 0) - (hash3(n, j >> 4, seed + 1) < .12 ? .8 : 0))) }))
}
function stones(p, x, w, h, seed) {
  range(w, i => range(h, j => { const r = Math.floor(j / 8), a = i + (r % 2) * 7 + hash3(r, 1, seed) * 5, n = Math.floor(a / 13), u = a - n * 13, v = j % 8, id = hash3(n, r, seed); p.set(x + i, -h + j, lit(K(id < .25 ? '#948e94' : SLATE), u < 1 || v > 6 ? .7 : 3 + (id - .5) * 1.6 + (v < 1 ? 1 : 0) - i / w * .9 - (j < 8 ? 1.2 : 0))) }))
}
function window(p, x, y, w, h, frame = BEAM) {
  p.fill(x - 2, y - 2, w + 4, h + 4, frame, 4); range(w, i => range(h, j => p.set(x + i, y + j, K(GLASS)[(i + j) % 9 < 2 ? 5 : j < h / 2 ? 3 : 2]))); p.fill(x + (w >> 1), y, 1, h, frame, 3); p.fill(x, y + (h >> 1), w, 1, frame, 3)
  range(w + 6, i => p.fill(x - 3 + i, y + h + 1 - (i > 1 && i < w + 3 ? 2 : 0), 1, 4, '#dfeaf2', i > w ? 3 : 4))
}
function door(p, x, w, h, hex, frame = BEAM) {
  p.fill(x - w / 2 - 3, -h - 3, w + 6, h + 3, frame, 3); p.fill(x - w / 2 - 3, -h - 3, w + 6, 2, frame, 5)
  range(w, i => range(h, j => p.set(x - w / 2 + i, -h + j, lit(K(hex), i % 5 === 4 ? 1 : 3.6 - i / w)))); p.ball(x + w / 2 - 4, -h / 2, 1.4, 1.4, '#edb83c')
  p.fill(x - w / 2 - 6, -2, w + 12, 4, SLATE, 4); p.fill(x - w / 2 - 6, 1, w + 12, 1, SLATE, 2)
}
// A roof under snow. edge(k) gives its left and right end at the height k (0 the ridge, 1 the eaves); from `slip` on the
// snow has slid off in places and the tiles look out.
function roof(p, y0, y1, edge, hex, seed, slip = .62) {
  for (let y = y0; y <= y1; y++) {
    const k = (y - y0) / (y1 - y0), [a, b] = edge(k)
    for (let x = Math.round(a); x <= b; x++) {
      const u = (x - a) / Math.max(1, b - a), line = slip + (Math.sin(x * .13 + seed) + Math.sin(x * .31 + seed * 2)) * .08 + (hash3(x + 90 >> 2, 3, seed) - .5) * .13
      const row = Math.floor((y - y0) / 6), tile = (x + 200 + row % 2 * 4) % 8
      if (k > line + .05) p.set(x, y, lit(K(hex), tile === 7 ? .6 : 3.4 - u * 1.3 + ((y - y0) % 6 === 0 ? 1 : (y - y0) % 6 === 5 ? -1.4 : 0) + (hash3(x + 200 + row % 2 * 4 >> 3, row, seed) - .5) * 1))
      else p.set(x, y, k > line ? SHADY[2] : u > .74 + k * .1 ? lit(SHADY, 4.7 - k) : lit(WHITE, 4.7 - u * 1.3 - k * .5 - (hash3(x + 90 >> 3, y + 200 >> 2, seed) < .08 ? .8 : 0)))
    }
  }
  const [a, b] = edge(1)
  // The lip of snow along the eaves, icicles below.
  for (let x = Math.round(a) - 1; x <= b + 1; x++) { const h = 3 + Math.round(Math.sin(x * .21 + seed) * 1.2 + hash3(x + 90 >> 2, 5, seed) * 2); p.fill(x, y1 - 2, 1, h, '#dfeaf2', x > b - 20 ? 2 : 4); p.set(x, y1 - 2 + h, SHADY[2]) }
  icicles(p, a + 2, b - 2, y1 + 3, seed)
}
function chimney(p, x, low, top, w) { range(w, i => range(low - top, j => { const r = Math.floor(j / 5), u = (i + r % 2 * 4) % 8; p.set(x + i, top + j, lit(K(SLATE), u === 7 || j % 5 === 4 ? 1 : 3.8 - i / w * 1.6)) })); p.fill(x - 2, top - 2, w + 4, 3, SLATE, 4); p.fill(x - 1, top - 5, w + 2, 3, '#dfeaf2', 4) }

// Mubo's workshop. The left half stands open: planes and saws on the wall, a bench with an unfinished little horse.
const shed = p => {
  chimney(p, 32, -56, -92, 13); logs(p, -54, 108, 46, TIMBER, 3)
  range(40, i => range(39, j => p.set(-52 + i, -39 + j, K('#5d3f38')[i % 9 === 8 ? 1 : j < 8 ? 1 : 2])))
  for (const [x, l] of [[-48, 12], [-41, 9], [-34, 13]]) { p.fill(x, -34, 5, 3, BEAM, 4); p.fill(x + 1, -31, 3, l, '#b9c6cf', 4); range(l, j => j % 2 && p.set(x + 4, -31 + j, K('#b9c6cf')[2])) }
  p.line(-25, -34, -17, -25, IRON, 4, 2); p.fill(-27, -37, 5, 5, TIMBER, 4)
  p.fill(-50, -15, 34, 4, FRESH, 4); p.fill(-50, -12, 34, 1, FRESH, 1); p.post(-48, -11, 4, 11, BEAM); p.post(-22, -11, 4, 11, BEAM)
  p.fill(-40, -20, 9, 5, FRESH, 4); p.fill(-33, -23, 4, 5, FRESH, 5); p.fill(-40, -16, 2, 2, FRESH, 2); range(14, n => p.ball(-46 + hash3(n, 1, 6) * 32, -1 - hash3(n, 2, 6) * 2, 2, 1.3, '#efd3a4', { lo: 3 }))
  p.post(-55, -44, 5, 45, BEAM); p.post(-13, -44, 4, 45, BEAM); door(p, 3, 17, 30, '#a55b3c'); window(p, 27, -33, 15, 12)
  roof(p, -84, -44, k => [-50 - 15 * k, 50 + 15 * k], '#8d5742', 4)
  range(3, n => { p.ball(48 + n * 5 - (n === 2 ? 7 : 0), -4 - (n === 2 ? 8 : 0), 4.4, 4.4, TIMBER); p.ball(48 + n * 5 - (n === 2 ? 7 : 0), -4 - (n === 2 ? 8 : 0), 3, 3, FRESH, { flat: .7 }) })
  for (const [x, h, hex] of [[-63, 40, FRESH], [-68, 34, '#c99a66']]) p.post(x, -h, 4, h + 1, hex, .1)
}
// Aunt Qiu's barn: a round roof over red boards, hay in the loft.
const farm = p => {
  boards(p, -52, 104, 52, '#b5503f', 5, 8); p.fill(-52, -30, 104, 3, WOOLLY, 4); p.fill(-52, -28, 104, 1, WOOLLY, 2)
  p.fill(-19, -30, 38, 30, WOOLLY, 4); for (const s of [0, 17]) { range(16, i => range(27, j => p.set(-17 + s + i, -27 + j, lit(K('#8f3d33'), i % 5 === 4 ? 1 : 3)))); p.line(-17 + s, -27, -2 + s, -1, WOOLLY, 4, 2); p.line(-2 + s, -27, -17 + s, -1, WOOLLY, 3, 2) } p.fill(-22, -2, 44, 4, SLATE, 4)
  window(p, -43, -23, 13, 11, WOOLLY); window(p, 30, -23, 13, 11, WOOLLY)
  roof(p, -98, -49, k => { const h = 60 * Math.sqrt(1 - (1 - k) ** 2.1) + 1; return [-h, h] }, '#7d8f9c', 6, .7)
  p.ball(0, -65, 14, 14, WOOLLY, { flat: .8, lo: 4 }); p.ball(0, -65, 11.5, 11.5, '#5d3f38', { flat: .9 }); range(40, n => { const x = -9 + hash3(n, 1, 9) * 18; p.line(x, -56, x + (hash3(n, 2, 9) - .5) * 6, -61 - hash3(n, 3, 9) * 7, HAY, 2 + n % 4) }); p.fill(-12, -56, 24, 3, WOOLLY, 4)
}
// The forge, built into the rock. Its hearth is open to the yard.
const forge = p => {
  chimney(p, -46, -42, -104, 24); stones(p, -53, 106, 48, 7)
  for (let y = -34; y <= 0; y++) { const q = y < -17 ? 17 * Math.sqrt(1 - ((y + 17) / 17) ** 2) : 17; for (let x = -q; x <= q; x++) { const f = Math.hypot(x, (y + 5) * .8); p.set(-31 + x, y, f > q * .86 && y < -14 ? K('#5a4a52')[1] : f < 8 ? K('#ffc957')[4] : f < 13 ? K('#ef7a34')[3] : K('#7a2c1c')[y < -20 ? 0 : 2]) } }
  range(20, i => { const u = (i - 9.5) / 9.5; p.fill(-31 + u * 20, -17 - Math.sqrt(1 - u * u) * 19, 3, 4, '#948e94', 4) })
  range(9, n => p.ball(-41 + n * 2.6, -2 - n % 2 * 2, 2.6, 2, '#4a3a3c')); door(p, 4, 17, 30, '#5a4a52', SLATE); window(p, 29, -34, 14, 12, IRON)
  roof(p, -78, -45, k => [-38 - 26 * k, 38 + 26 * k], '#59636f', 8, .6)
  p.plank(18, -52, 26, 11, FRESH, 4); p.fill(22, -49, 12, 4, IRON, 3); p.fill(25, -45, 6, 2, IRON, 2); p.fill(36, -50, 4, 8, IRON, 4); for (const x of [57, 62]) p.post(x, -30, 3, 31, '#9aa6b0', 0)
}
// Granny Nuan's tea stall.
const stall = p => {
  range(98, i => range(43, j => p.set(-49 + i, -43 + j, K('#6b4632')[i % 10 === 9 ? 1 : j < 12 ? 1 : 2]))); p.post(-52, -44, 5, 45, BEAM); p.post(48, -44, 5, 45, BEAM)
  p.fill(-44, -30, 88, 2, TIMBER, 4); for (const [x, hex] of [[-39, '#cfe3ea'], [-28, '#e58e6a'], [16, '#f0d79a'], [27, '#a6c79b'], [37, '#cfe3ea']]) { p.post(x, -39, 7, 9, hex, 0); p.fill(x, -40, 7, 2, BEAM, 3) }
  range(98, i => range(20, j => p.set(-49 + i, -20 + j, lit(K(TIMBER), j < 3 ? 5 - j : i % 12 === 11 ? 1 : 3.2 - i / 98 * .8)))); p.fill(-51, -22, 102, 3, FRESH, 4)
  p.ball(-7, -29, 8, 7, IRON); p.fill(-10, -37, 6, 3, IRON, 4); p.line(1, -31, 6, -35, IRON, 4, 2); for (const x of [15, 24, 33]) { p.fill(x, -26, 6, 4, WOOLLY, 4); p.fill(x, -25, 6, 1, RED, 3) }
  roof(p, -78, -44, k => [-47 - 14 * k, 47 + 14 * k], RED, 9, .34)
  // Below the snow the cloth shows its stripes and its scalloped edge.
  for (let y = -76; y <= -42; y++) for (let x = -62; x <= 62; x++) { const n = (y + p.ay) * p.w + x + p.ax, o = n * 4; if (!p.body[n] || p.data[o] > 195 && p.data[o + 1] > 195 || p.data[o + 2] > p.data[o]) continue; const m = Math.floor((x / (47 + 14 * (y + 78) / 34) + 1) * 5); p.set(x, y, lit(K(m % 2 ? WOOLLY : RED), 3.9 - x / 90 - (y > -45 ? .7 : 0))) }
  range(10, n => { const x = -55 + n * 12.2; p.ball(x, -39, 6, 5, n % 2 ? WOOLLY : RED, { flat: .7 }) })
}
// The house of Tang and her mother: a steep blue roof down to the ground nearly, a round window, a red door.
const home = p => {
  chimney(p, 22, -60, -98, 12); logs(p, -46, 92, 37, '#c9a07a', 11); door(p, 0, 18, 29, '#d2543f'); window(p, -37, -28, 15, 13); window(p, 22, -28, 15, 13)
  roof(p, -112, -34, k => [-2 - 60 * k, 2 + 60 * k], BLUE, 12, .66)
  p.ball(0, -66, 11, 11, WOOLLY, { flat: .8, lo: 4 }); p.ball(0, -66, 8.6, 8.6, GLASS, { flat: .5 }); p.fill(-1, -75, 2, 18, WOOLLY, 4); p.fill(-9, -67, 18, 2, WOOLLY, 4)
  p.ball(0, -114, 3, 3, RED)
}
const place = (paint, shade) => [144, 140, 72, 128, p => { paint(p); p.edge(); p.shadow(...shade) }]
export const STANDS = { north_farm: place(farm, [4, 1, 62, 8]), north_forge: place(forge, [4, 1, 62, 8]), north_stall: place(stall, [4, 1, 60, 7]) }
export const SHED = place(shed, [2, 1, 66, 8]), HOME = place(home, [4, 1, 56, 8])
// Panes that shine at night: x, y, width, height from the origin.
export const PANES = { north_shed: [[27, -33, 15, 12]], north_farm: [[-43, -23, 13, 11], [30, -23, 13, 11]], north_forge: [[29, -34, 14, 12]], north_home: [[-37, -28, 15, 13], [22, -28, 15, 13]] }
