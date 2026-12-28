// The six houses of the village without shadows, and the foundations that are really there. Origin: the
// ground before the door. Red stone from the valley, warm light in every window, and at each door something
// that says who lives there; the same thing lies broken in its foundation. valley.js decides which of the two is
// seen and draws what moves: smoke, the shape in the window, the light at night.
import { Pix, K, WOOD, DARK, GREY, STONE, CREAM, RED, BLUE, GOLD, STRAW, LEAF, IRON, TAN, clamp, hash3, rock } from './pix.js'
import { masonry, longRoof, gable, chimney, bush, barrel, crate, shingle } from './tide_town_houses.js'

const ROCK = '#b4603f', PALE = '#d0865a', DEEP = '#8a4334', THATCH = '#d2a24a', TILE = '#b8472f', CLAY = '#b5653c', DOME = '#b8705a', LIT = '#ffc25e'
const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }

// ---- Walls and openings ----
// Red masonry with pale stones at the corners and darker ones at the foot.
function walls(p, x0, x1, h, seed, hex = ROCK) {
  masonry(p, x0, -h, x1 - x0, h, hex, seed, 6)
  for (const x of [x0 - 1, x1 - 8]) for (let y = -h, k = 0; y < -5; y += 7, k++) { const w = k % 2 ? 9 : 7, a = x === x0 - 1 ? x : x1 + 1 - w; p.fill(a, y, w, 7, PALE, 3); p.fill(a, y, w, 1, PALE, 5); p.fill(a, y + 6, w, 1, PALE, 1); if (x === x0 - 1) p.fill(a, y, 1, 7, PALE, 5) }
  masonry(p, x0 - 2, -6, x1 - x0 + 4, 6, DEEP, seed + 3, 4)
}
// A window with somebody at home. The glass stays empty: valley.js puts the shape of the person in it.
function lit(p, x, y, w = 14, h = 14, frame = WOOD, shutter = null) {
  p.fill(x - 2, y - 2, w + 4, h + 4, frame, 2); p.fill(x - 2, y - 2, w + 4, 1, frame, 5); p.fill(x - 2, y - 2, 1, h + 4, frame, 4)
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) p.set(x + i, y + j, K(LIT)[clamp(Math.round(5 - Math.hypot(i - w / 2, (j - h * .4) * 1.1) / w * 3.2), 2, 5)])
  p.fill(x - 4, y + h + 2, w + 8, 2, PALE, 5); p.fill(x - 4, y + h + 4, w + 8, 1, PALE, 1)
  p.fill(x - 3, y - 5, w + 6, 3, PALE, 4); p.fill(x - 3, y - 3, w + 6, 1, PALE, 2)
  if (shutter) for (const u of [x - 9, x + w + 3]) { for (let j = 0; j < h + 2; j++) for (let i = 0; i < 6; i++) p.set(u + i, y - 1 + j, K(shutter)[i === 0 ? 5 : i === 5 ? 1 : j % 4 === 3 ? 2 : 3]); p.fill(u + 1, y + 1, 4, 1, shutter, 1); p.fill(u + 1, y + h - 3, 4, 1, shutter, 1) }
}
export const bars = (rect, x, y, w = 14, h = 14) => { rect(x + (w >> 1), y, 1, h); rect(x, y + (h >> 1), w, 1) }
// The door stands half open, and it is warm inside.
function ajar(p, x, hex, h = 29, w = 18) {
  for (let y = -h; y < 0; y++) for (let i = -w / 2 - 3; i < w / 2 + 3; i++) {
    const top = -h + w / 2, r = Math.hypot(i + .5, y - top), out = y < top ? r > w / 2 + 3 : false, inner = y < top ? r <= w / 2 : Math.abs(i + .5) < w / 2
    if (out) continue
    if (!inner) { p.set(x + i, y, K(PALE)[(y + 40) % 6 === 0 ? 1 : i < 0 ? 5 : 3]); continue }
    const leaf = i < 1
    p.set(x + i, y, leaf ? K(hex)[i === 0 ? 1 : (i + 20) % 4 === 0 ? 1 : y < -h + 4 ? 2 : 3] : K(LIT)[clamp(Math.round(4.8 + y / 26 + (i - 4) * -.12), 2, 5)])
  }
  p.fill(x - 7, -h + 13, 7, 1, hex, 1); p.fill(x - 7, -8, 7, 1, hex, 1); p.fill(x - 2, -13, 2, 2, GOLD, 5)
  p.fill(x + 1, -2, w / 2 - 1, 2, LIT, 3)
  p.fill(x - w / 2 - 5, -2, w + 10, 3, PALE, 4); p.fill(x - w / 2 - 5, 0, w + 10, 1, PALE, 2); p.fill(x - w / 2 - 7, 1, w + 14, 3, STONE, 4); p.fill(x - w / 2 - 7, 3, w + 14, 1, STONE, 1)
}
// Thatch as thick as a quilt: the eaves hang over the wall in tufts.
function thatch(p, a0, a1, y0, b0, b1, y1, seed, hex = THATCH) {
  longRoof(p, a0, a1, y0, b0, b1, y1, hex, { tile: 'thatch', seed, sag: 2, curl: 3 })
  for (let x = b0 + 2; x < b1 - 1; x++) { const m = (x - (b0 + b1) / 2) / ((b1 - b0) / 2), low = y1 - 3 * m ** 4, n = 1 + hash3(x >> 1, seed, 6) * 4; range(Math.round(n), j => p.set(x, low + j, K(hex)[j > 2 ? 1 : hash3(x, seed, 2) < .4 ? 3 : 2])) }
  // The ridge is tied down with a braid.
  for (let x = a0 - 3; x <= a1 + 3; x++) range(5, j => p.set(x, y0 - 4 + j + Math.round(2 * (1 - ((x - (a0 + a1) / 2) / ((a1 - a0) / 2)) ** 2)), K(hex)[(x + j * 2 + 200) % 9 < 1 ? 1 : j === 0 ? 5 : j === 4 ? 2 : 4]))
}
const jar = (p, x, y, r, hex = CLAY, lid = CREAM) => { p.ball(x, y - r, r, r, hex); p.fill(x - r * .6, y - r * 2 - 2, Math.round(r * 1.2), 3, lid, 4); p.fill(x - r * .6, y - r * 2, Math.round(r * 1.2), 1, RED, 3) }
const mill = (p, x, y, r) => { p.ball(x, y - r, r, r, GREY, { flat: .7 }); p.ball(x, y - r, r * .72, r * .72, GREY, { flat: 1, lo: 2 }); p.ball(x, y - r, 2, 2, DARK, { flat: 1, lo: 0 }); range(8, k => { const a = k * .785; p.line(x + Math.cos(a) * 3, y - r + Math.sin(a) * 3, x + Math.cos(a) * r * .7, y - r + Math.sin(a) * r * .7, GREY, 1) }) }
const stool = (p, x, y) => { p.fill(x - 8, y - 8, 16, 3, WOOD, 4); p.fill(x - 8, y - 6, 16, 1, WOOD, 1); for (const u of [x - 7, x + 5]) { p.fill(u, y - 5, 2, 5, WOOD, 2); p.fill(u, y - 5, 1, 5, WOOD, 4) } }
const BLOOM = ['#f0644e', '#ffa04f', '#ffd8c0', '#f0527c']
const bloom = (p, x, y, k) => { p.fill(x - 1, y - 1, 3, 3, BLOOM[k % 4], 3); p.set(x - 1, y - 1, K(BLOOM[k % 4])[5]); p.set(x, y, [255, 229, 138]) }

// What valley.js has to know of each house: where the door and the windows are (upper left corner, size), who
// moves behind the first one, and the top of the chimney.
export const HOMES = [
  { half: 56, door: -14, panes: [[8, -31, 14, 14], [32, -31, 14, 14]], who: 'cook', smoke: [30, -99], high: 92 },
  { half: 58, door: 12, panes: [[-40, -34, 14, 14], [30, -34, 14, 14]], who: 'mason', smoke: [-34, -82], high: 74 },
  { half: 58, door: 0, panes: [[-39, -33, 14, 14], [25, -33, 14, 14]], who: 'sit', smoke: [32, -99], high: 92 },
  { half: 54, door: 16, panes: [[-38, -25, 18, 13], [-10, -25, 12, 12]], who: 'cradle', smoke: [-30, -72], high: 62 },
  { half: 60, door: -8, panes: [[-45, -34, 14, 14], [15, -34, 14, 14]], who: 'sit', smoke: [-34, -112], high: 92 },
  { half: 54, door: 0, panes: [[-38, -31, 14, 14], [24, -31, 14, 14]], who: '', smoke: [30, -86], high: 86 },
]
const PAINT = [
  // 0: the last house of the village. Pickle jars in a row, dough on the board.
  p => {
    chimney(p, 24, -96, 13, 40, CLAY)
    walls(p, -50, 50, 44, 2)
    thatch(p, -36, 36, -88, -60, 60, -40, 4)
    lit(p, 8, -31, 14, 14, WOOD); lit(p, 32, -31, 14, 14, WOOD)
    ajar(p, -14, '#7d5a3a')
    range(4, k => jar(p, 14 + k * 12, 3 - (k % 2), 5 + (k === 1 ? 1 : 0), [CLAY, '#8f5a4a', CLAY, '#6d7a62'][k], [CREAM, RED, BLUE, CREAM][k]))
    // Garlic and maize hang under the eaves.
    for (const [x, c] of [[-46, CREAM], [-41, GOLD], [-36, GOLD]]) range(5, k => p.ball(x, -36 + k * 4, 2, 2.4, c))
    // The kneading board, white with flour.
    p.plank(-58, -14, 24, 4, WOOD, 4); p.fill(-56, -10, 2, 11, WOOD, 2); p.fill(-38, -10, 2, 11, WOOD, 2); p.fill(-55, -15, 17, 2, '#fff8ea', 5); p.ball(-50, -17, 4, 3, '#fbf0dc'); p.ball(-42, -17, 3, 2.4, '#fbf0dc'); p.line(-57, -18, -47, -21, TAN, 4, 2)
  },
  // 1: the mason. A flat roof with chillies in the sun, millstones, half of one still to be done.
  p => {
    chimney(p, -40, -80, 12, 24, CLAY)
    walls(p, -52, 52, 50, 5, '#bd6a45')
    // The parapet with the ends of the beams.
    masonry(p, -57, -62, 114, 13, PALE, 9, 6); p.fill(-58, -64, 116, 3, PALE, 5); p.fill(-58, -61, 116, 1, PALE, 2); p.fill(-52, -49, 104, 3, DEEP, 1)
    range(8, k => { p.fill(-48 + k * 13, -52, 5, 5, WOOD, 3); p.fill(-48 + k * 13, -52, 5, 1, WOOD, 5); p.fill(-47 + k * 13, -50, 3, 2, WOOD, 1) })
    // Chillies on strings between two poles.
    for (const x of [-20, 22]) p.fill(x, -80, 2, 18, WOOD, 3); p.line(-20, -79, 23, -79, DARK, 2)
    range(9, k => range(4 + k % 2, j => { p.fill(-17 + k * 4.4 + (j % 2), -78 + j * 3, 3, 3, RED, 3 + (k + j) % 2); p.set(-17 + k * 4.4 + (j % 2), -78 + j * 3, K(RED)[5]) }))
    p.ball(38, -65, 11, 3, TAN); p.ball(38, -66, 9, 2, RED, { noise: .8 })
    lit(p, -40, -34, 14, 14, WOOD); lit(p, 30, -34, 14, 14, WOOD, '#8a5a3c')
    ajar(p, 12, '#6b4d3a')
    // The ladder to the roof.
    for (const x of [-17, -8]) p.line(x, 2, x - 3, -68, TAN, x === -17 ? 4 : 2, 2); range(10, k => p.fill(-17 - k * .3, -4 - k * 6.4, 9, 1, TAN, 4))
    mill(p, -53, 3, 11); mill(p, -37, 4, 8); p.fill(-30, -5, 9, 6, STONE, 4); p.fill(-30, -5, 9, 1, STONE, 5); p.line(-28, -7, -19, -12, WOOD, 4, 2); p.fill(-20, -15, 5, 5, IRON, 3)
  },
  // 2: the dyers. Red tiles, three cloths on a pole, vats of colour.
  p => {
    chimney(p, 26, -96, 13, 36, CLAY)
    walls(p, -50, 50, 47, 7)
    longRoof(p, -40, 40, -86, -59, 59, -43, TILE, { tile: 'scale', seed: 6, curl: 5 })
    gable(p, 0, -84, 21, -52, TILE, (x, y) => p.set(x, y, K(ROCK)[(y + 90) % 6 === 5 ? 1 : (x + (y + 90 >> 2) * 5 + 200) % 10 === 0 ? 2 : x < 0 ? 4 : 3]), { band: 6 })
    p.ball(0, -63, 5, 5, WOOD, { flat: .8 }); p.ball(0, -63, 3.4, 3.4, LIT, { flat: 1, lo: 4 })
    lit(p, -39, -33, 14, 14, WOOD, '#3f6b86'); lit(p, 25, -33, 14, 14, WOOD, '#3f6b86')
    ajar(p, 0, '#7a4438')
    // The cloths.
    for (const x of [-70, -46]) p.post(x, -50, 3, 52, '#c9a15c', .1); p.fill(-74, -50, 34, 3, '#c9a15c', 4); p.fill(-74, -48, 34, 1, '#c9a15c', 1)
    const cloth = (x, w, h, hex, spot) => { for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) { const f = Math.sin((i + j * .12) * .9) * .9; p.set(x + i, -47 + j + (j === h - 1 && i % 5 > 2 ? 1 : 0), K(j > h - 5 && j < h - 2 ? CREAM : hex)[clamp(Math.round(3.4 + f - (i > w - 2 ? 1 : 0)), 1, 5)]) } if (spot) range(3, k => p.ball(x + w / 2, -40 + k * 9, 1.6, 1.6, CREAM, { flat: 1, lo: 4 })) }
    cloth(-68, 9, 34, '#3d6f9e', true); cloth(-58, 8, 27, '#e0a83e'); cloth(-49, 7, 31, '#c8485a', true)
    for (const [x, c] of [[40, '#3d6f9e'], [53, '#c8485a']]) { barrel(p, x, 3, WOOD); p.ball(x, -14, 5, 1.7, c, { flat: 1, lo: 3 }) }
  },
  // 3: low and quiet: a cradle in the window, small clothes on the line.
  p => {
    chimney(p, -36, -66, 11, 24, CLAY)
    walls(p, -46, 46, 34, 11)
    thatch(p, -32, 32, -60, -56, 56, -31, 8, '#c99640')
    lit(p, -38, -25, 18, 13, WOOD); lit(p, -10, -25, 12, 12, WOOD)
    ajar(p, 16, '#8d5a86', 26, 17)
    // Small clothes on the line by the door.
    p.post(51, -30, 2, 32, '#c9a15c', 0); p.line(31, -28, 52, -29, CREAM, 3)
    for (const [x, c] of [[32, '#f2d9a0'], [39, '#e58a7a'], [45, '#8fc0c8']]) { p.fill(x, -28, 5, 6, c, 4); p.fill(x - 1, -28, 7, 2, c, 3); p.fill(x + 4, -27, 1, 5, c, 2) }
    jar(p, -47, 3, 6); jar(p, -35, 4, 4.4, '#8f5a4a', BLUE); p.ball(37, 0, 4, 3.4, RED); p.line(34, 0, 40, 0, CREAM, 4)
  },
  // 4: A-Lu bakes for everybody: the great chimney, and the shelf where the bread cools.
  p => {
    walls(p, -50, 50, 47, 13, '#bd6a45')
    longRoof(p, -40, 42, -86, -59, 60, -43, '#c05a35', { tile: 'scale', seed: 11, curl: 4 })
    // The chimney stands before the roof, broad at the foot.
    chimney(p, -43, -108, 18, 62, CLAY); masonry(p, -47, -62, 26, 17, CLAY, 4, 5); p.fill(-48, -64, 28, 3, PALE, 4)
    lit(p, -45, -34, 14, 14, WOOD); lit(p, 15, -34, 14, 14, WOOD, '#4f7d4d')
    ajar(p, -8, '#8a5a30')
    // The shelf under its own small roof.
    p.post(38, -36, 3, 38, WOOD); p.post(62, -36, 3, 38, WOOD)
    range(3, k => { const y = -26 + k * 11; p.plank(37, y, 29, 3, TAN, 4); range(3, i => { p.ball(43 + i * 8, y - 3, 3.8, 2.6, '#d3893f'); p.fill(41 + i * 8, y - 5, 3, 1, '#ffe2a0', 5) }) })
    for (let y = 0; y < 9; y++) for (let x = 33 - (y >> 1); x < 70 + (y >> 1); x++) p.set(x, -44 + y, shingle(K(THATCH), x, y, 0, 'thatch', 5, .3)); p.fill(29, -35, 45, 1, THATCH, 1)
    p.poly([[-60, 2], [-46, 2], [-48, -13], [-58, -13]], '#eadfc8', x => x < -53 ? 5 : 3); p.fill(-57, -8, 7, 1, RED, 3); p.fill(-57, -15, 8, 3, '#eadfc8', 4)
    p.line(29, 1, 24, -30, TAN, 4, 2); p.ball(23, -33, 5, 4, TAN, { flat: .6 })
  },
  // 5: Granny Fei. A round roof, flowers wherever there is room, and the stool she sat on.
  p => {
    chimney(p, 25, -84, 11, 40, CLAY)
    walls(p, -48, 48, 42, 17)
    const R = K(DOME)
    for (let y = -84; y <= -36; y++) { const v = (y + 38) / 47, q = 56 * Math.sqrt(Math.max(0, 1 - v * v * .98)); for (let x = -Math.floor(q); x <= q; x++) { const u = x / q, row = (y + 90) / 7 | 0, f = (y + 90) % 7, e = (x + 300 + (row % 2) * 5) % 10; let l = 3.4 - u * 1.3 - (v + .5) * 1.1; if (f === 6 || e === 0) l -= 1.3; else if (f === 0) l += .7; if (hash3((x + 300 + (row % 2) * 5) / 10 | 0, row, 4) < .2) l -= .7; p.set(x, y, R[clamp(Math.round(l), 0, 5)]) } }
    p.fill(-57, -38, 114, 3, PALE, 4); p.fill(-57, -36, 114, 1, PALE, 1); p.fill(-48, -35, 96, 3, DEEP, 1)
    p.ball(0, -86, 6, 4, PALE); p.fill(-1, -94, 2, 6, GOLD, 4); p.ball(0, -95, 2, 2, GOLD)
    lit(p, -38, -31, 14, 14, WOOD); lit(p, 24, -31, 14, 14, WOOD)
    ajar(p, 0, '#b0533f')
    for (const x of [-42, 20]) { p.plank(x, -13, 22, 5, WOOD, 3); range(7, k => { p.fill(x + 1 + k * 3, -16 - (k % 2), 3, 4, LEAF, 2 + k % 2); bloom(p, x + 2 + k * 3, -17 - (k % 3) * 1.5, k) }) }
    // A climbing plant round the door.
    range(26, k => { const a = Math.PI * (k / 25), x = Math.cos(a) * 15, y = -20 - Math.sin(a) * 15; p.fill(x - 1, y, 3, 3, LEAF, 2 + k % 3); if (k % 3 === 1) bloom(p, x, y, k) })
    for (const s of [-1, 1]) range(9, k => { const y = -k * 2.4, x = s * (15 + Math.sin(k) * 1.3); p.fill(x - 1, y - 2, 3, 3, LEAF, 2 + k % 3); if (k % 4 === 2) bloom(p, x, y - 1, k + 1) })
    bush(p, -50, 3, 8, 4, LEAF, '#f0644e'); bush(p, 49, 3, 7, 6, LEAF, '#ffa04f')
    stool(p, 27, 4)
  },
]

// ---- What is really there ----
// A ring of low walls, open at the door; the two rear corners stand higher (they still block). Each keeps one
// thing of the house it was.
const KEPT = [
  p => { range(4, k => { p.ball(14 + k * 12, 0, 5, 3.4, CLAY, { half: k % 2 === 0 }); p.fill(12 + k * 12, -3, 4, 1, DARK, 1) }); p.line(-56, -4, -38, -1, WOOD, 3, 2) },
  // The other half of this millstone is still in the quarry.
  p => { const q = new Pix(p.w, p.h, p.ax, p.ay); mill(q, -40, 3, 11); for (let y = -20; y < 4; y++) for (let x = -52; x < -39 + (y & 2) - (y >> 3); x++) { const n = (y + p.ay) * p.w + x + p.ax; if (q.body[n]) p.set(x, y, q.data.subarray(n * 4, n * 4 + 3)) } },
  p => { p.post(-70, -20, 3, 22, '#a08a62', .3); p.post(-46, -9, 3, 11, '#a08a62', .3); p.line(-68, 1, -48, 3, '#a08a62', 2, 2); p.fill(-69, -14, 5, 9, '#7d8a98', 3); p.fill(-68, -6, 3, 3, '#7d8a98', 2) },
  p => { p.line(-34, 0, -26, -9, WOOD, 3, 2); for (let a = .5; a < 2.7; a += .06) p.set(-30 + Math.cos(a) * 9, -6 + Math.sin(a) * 7, K(WOOD)[3]) },
  p => { p.post(40, -26, 3, 28, WOOD, .4); p.line(41, -25, 53, -25, IRON, 2, 2); p.line(52, -24, 52, -19, IRON, 3); p.line(48, -18, 52, -18, IRON, 3); masonry(p, -46, -20, 24, 20, CLAY, 4, 5); p.fill(-40, -11, 12, 11, '#2f2226', 1); range(12, k => p.cut(-46 + k * 2, -20 + (hash3(k, 2, 2) * 3 | 0))) },
  p => stool(p, 27, 4),
]
function low(p, x0, x1, y, h, seed) {
  for (let x = x0; x < x1; x++) { const top = Math.round(h * (.55 + .45 * hash3(x >> 3, seed, 1)) - (hash3(x >> 1, seed, 4) < .25 ? 1 : 0)); if (hash3(x >> 3, seed, 7) < .14) continue; range(top, j => { const row = j >> 2, e = (x + 200 + (row % 2) * 5) % 10; p.set(x, y - j, K(j === top - 1 ? '#d79a78' : '#a4614c')[j === top - 1 ? 4 : e === 0 || j % 4 === 3 ? 1 : hash3((x + 200 + (row % 2) * 5) / 10 | 0, row, seed) < .3 ? 2 : 3]) }) }
}
function ruin(p, n) {
  const { half, door } = HOMES[n], w = half - 8
  // The floor: trodden clay with sand blown over it.
  for (let y = -40; y < 0; y++) for (let x = -w; x < w; x++) { const d = hash3(x >> 2, y >> 1, n + 3), rim = Math.min(x + w, w - x, y + 40) ; if (rim < 3 && hash3(x, y, 2) < .5) continue; p.set(x, y, K('#a8664e')[d < .16 ? 2 : d > .9 ? 4 : 3], 205) }
  range(16, k => { const x = -w + 6 + hash3(k, n, 5) * (w * 2 - 12), y = -36 + hash3(k, n, 6) * 32; p.fill(x, y, 3 + k % 3, 2, '#c98f70', 3 + k % 2); p.fill(x, y + 2, 3 + k % 3, 1, '#7a4a3c', 2) })
  low(p, -w, w, -34, 9, n * 5 + 2)
  for (const x of [-w, w - 7]) for (let y = -30; y < -8; y += 4) low(p, x, x + 7, y, 7, n * 3 + (x > 0) + (y & 12))
  // A roof beam fell in, and grass grows by it.
  p.line(-20 + n * 3, -12 - n % 3 * 4, 22 - n * 2, -24 + n % 2 * 8, '#6b4a40', 3, 4); p.line(-20 + n * 3, -14 - n % 3 * 4, 22 - n * 2, -26 + n % 2 * 8, '#8f6a55', 4, 1)
  range(9, k => { const x = -w + 4 + hash3(k, n, 9) * (w * 2 - 8), y = -30 + hash3(k, n, 8) * 28; for (const [i, j] of [[-2, 4], [0, 6], [2, 4]]) p.line(x, y, x + i, y - j, '#c9a457', 3 + (i < 0 ? 1 : 0)) })
  low(p, -w, door - 12, 0, 8, n + 20); low(p, door + 12, w, 0, 8, n + 31)
  p.fill(door - 14, -2, 28, 3, PALE, 3); p.fill(door - 14, 1, 28, 1, PALE, 1); p.fill(door - 9, -2, 13, 1, PALE, 5)
  KEPT[n](p)
}
function corner(p, v) {
  const s = v % 2 ? -1 : 1, n = v >> 1, high = 25 + hash3(n, v, 3) * 9
  range(3, k => { const tall = Math.max(7, Math.round(high - k * (6 + n % 3))), x = s > 0 ? -12 + k * 8 : 4 - k * 8; masonry(p, x, -tall, 8, tall, '#a4614c', n + k, 6); p.fill(x, -tall, 8, 1, '#d79a78', 5) })
  p.edge().shadow(0, 0, 15, 4)
}
export const HOUSE_PROPS = {
  rv_home: [156, 134, 78, 122, (p, n) => { PAINT[n](p); p.edge() }],
  rv_ruin: [156, 60, 78, 50, (p, n) => ruin(p, n)],
  rv_corner: [40, 50, 20, 42, corner],
}
