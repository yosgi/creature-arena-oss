// Windmill Meadow: the larger works of the farm, painted once each: sluice, well, walls that run
// north, the beekeeper's wagon, the rick to climb, the hay barn, sheaves and the stone roller.
import { K, clamp, hash3, rock, rng, WOOD, DARK, STONE, CREAM, RED, BLUE, GOLD, STRAW, LEAF, IRON } from './pix.js'
import { cartwheel, sheaf } from './windmill_meadow_props.js'

const WALL = '#b0a698', GREEN = '#5f8f6a'
const mod = (a, n) => ((a % n) + n) % n
const dab = (p, x, y, hex, l) => p.set(x, y, K(hex)[clamp(Math.round(l), 0, 5)])
// Courses of cut stone, light from the left.
function courses(p, x0, x1, y0, y1, hex, seed = 1, high = 6) {
  for (let y = y0; y < y1; y++) for (let x = x0; x < x1; x++) {
    const row = Math.floor((y - y0) / high), shift = x + row * 7 + seed * 5, stone = Math.floor(shift / 11), edge = mod(y - y0, high)
    let l = 3.4 - (x - x0) / (x1 - x0) * 1.2 + (hash3(stone, row, seed) - .5) * 1.5
    if (edge === 0) l += .8
    if (edge === high - 1 || mod(shift, 11) === 0) l = 1.2
    dab(p, x, y, hex, l)
  }
}
// Loose hay inside an outline: inside(x, y) gives 0 at the rim and 1 in the middle, or less than 0.
function hay(p, x0, y0, x1, y1, inside, seed = 3) {
  for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) {
    const d = inside(x, y)
    if (d < 0 || d < .05 && hash3(x >> 1, y >> 1, seed) < .5) continue
    const side = (x - x0) / (x1 - x0), strand = hash3((x + (y >> 2)) >> 1, y >> 2, seed + 4) - .5
    dab(p, x, y, STRAW, clamp(4.5 - side * 2 - (y - y0) / (y1 - y0) * .9 + strand * 2.2 - (hash3(x >> 2, y >> 1, seed + 1) < .12 ? 1.4 : 0), 1, 5))
  }
}
function straws(p, n, seed, x0, x1, y0, y1) { const r = rng(seed); for (let i = 0; i < n; i++) { const x = x0 + r() * (x1 - x0), y = y0 + r() * (y1 - y0); p.line(x, y, x + (r() - .5) * 9, y + 2 + r() * 3, STRAW, 2 + (r() * 4 | 0)) } }

function sidewall(p, v) {
  // Seen from above: both faces of the wall, capped with flat stones; v 1 north end, 2 a lone stump.
  const from = v ? -21 : -30, seed = 11 + v * 5
  for (let y = from - 18; y < -17; y++) for (let x = -8; x < 9; x++) {
    const row = Math.floor((y + 80 + (x > 0 ? 3 : 0)) / 7), left = x < 0, edge = mod(y + 80 + (left ? 0 : 3), 7)
    let l = (left ? 4 : 3) + (hash3(row, left ? 1 : 2, seed) - .5) * 1.4
    if (edge === 0) l += .7
    if (edge === 6 || x === 0) l = 1.4
    if (x > 6) l -= 1.2
    dab(p, x, y, hash3(row, left ? 4 : 3, seed) < .16 ? '#8ba05f' : WALL, l)
  }
  courses(p, -8, 9, -18, 1, WALL, seed, 5)
  if (v) { rock(p, -11, -1, 5, 4, WALL, 3); rock(p, 12, -2, 4, 3, WALL, 6); p.leaves([[-9, -6, 5], [9, -4, 4]], LEAF, seed) }
  p.edge().shadow(3, 0, 12, 3)
}
function sluice(p) {
  // Two stone piers of one cell each, the frame of the gate between them, a wheel on the left one.
  for (const [a, b, seed] of [[-36, -12, 3], [12, 36, 8]]) {
    courses(p, a, b, -15, 1, '#a79a88', seed, 5)
    for (let y = -25; y < -15; y++) for (let x = a; x < b; x++) dab(p, x, y, '#b9ad9b', 3.9 + (hash3(Math.floor((x + seed) / 8), y >> 2, seed) - .5) * 1.1 - (mod(x + seed, 12) === 0 ? 1.4 : 0))
  }
  p.leaves([[-34, -2, 4], [-31, -5, 3], [35, -2, 5], [31, -1, 3]], LEAF, 21)
  p.post(-15, -56, 5, 57, WOOD, .25); p.post(10, -56, 5, 57, WOOD, .25)
  p.plank(-19, -59, 38, 6, WOOD, 4); p.plank(-14, -39, 28, 3, DARK, 3)
  p.line(-11, -47, -5, -53, WOOD, 2, 2); p.line(10, -47, 4, -53, WOOD, 2, 2)
  p.post(-26, -37, 4, 18, IRON, 0); p.plank(-28, -20, 8, 3, IRON, 3)
  p.line(-24, -38, -14, -50, IRON, 2, 1)
  p.edge(); p.shadow(-24, 1, 14, 3); p.shadow(26, 1, 14, 3)
}
function well(p) {
  for (let y = -17; y <= 2; y++) { const q = 15 * Math.sqrt(Math.max(0, 1 - Math.max(0, (y + 3) / 7) ** 2)); for (let x = Math.round(-q); x <= q; x++) { const row = Math.floor((y + 17) / 5), s = x + row * 5 + 40; dab(p, x, y, WALL, mod(y + 17, 5) === 4 || mod(s, 9) === 0 ? 1.4 : 3.8 - (x + 15) / 13 + (hash3(Math.floor(s / 9), row, 4) - .5)) } }
  p.ball(0, -17, 16, 6, WALL, { flat: .8 }); p.ball(0, -17, 11, 3.6, '#2d5a6a', { flat: .9, lo: 0 })
  p.post(-15, -47, 3, 31, WOOD); p.post(12, -47, 3, 31, WOOD); p.plank(-14, -38, 28, 4, DARK, 3); p.line(17, -36, 21, -31, IRON, 3, 2)
  p.line(1, -36, 1, -28, '#d9c08c', 4); p.post(-3, -29, 8, 8, WOOD, .1); p.fill(-3, -27, 8, 1, IRON, 3)
  for (let y = -66; y < -42; y++) { const q = 6 + (y + 66) * .75; for (let x = Math.round(-q); x <= q; x++) dab(p, x, y, '#b5563c', (x < 0 ? 4 : 2.6) - (mod(y, 5) === 0 || mod(x + Math.floor(y / 5) * 4, 7) === 0 ? 1.1 : 0)) }
  p.plank(-7, -68, 14, 3, WOOD, 4); p.edge().shadow(2, 1, 19, 5)
}
function honeycart(p) {
  // A caravan with its shutter open; the row of jars is for whoever comes by.
  cartwheel(p, -1, -8, 9); cartwheel(p, 31, -8, 9)
  for (let y = -46; y < -10; y++) for (let x = -10; x <= 58; x++) dab(p, x, y, '#e0b25a', 4 - (x + 10) / 40 - (mod(x, 8) === 0 ? 1.3 : 0) - (y > -13 || y < -43 ? .9 : 0))
  for (let y = -61; y < -45; y++) { const k = (y + 61) / 16, q = 41 * Math.sqrt(1 - (1 - k) ** 2.6); for (let x = Math.round(24 - q); x <= 24 + q; x++) dab(p, x, y, GREEN, 4.4 - (x + 16) / 32 - (mod(x + 2, 10) === 0 ? 1 : 0) + (k < .2 ? .7 : 0)) }
  p.plank(-17, -46, 83, 3, DARK, 4)
  for (let x = -15; x < 65; x += 6) p.ball(x + 3, -42, 3, 3, mod(x + 15, 12) ? CREAM : GOLD, { flat: .4 })
  p.post(47, -63, 4, 9, IRON, 0); p.fill(46, -64, 6, 2, IRON, 4)
  p.fill(-3, -38, 34, 18, '#4a3430', 1); p.plank(-5, -20, 38, 3, WOOD, 5); p.plank(-3, -29, 34, 2, WOOD, 3)
  for (let n = 0; n < 6; n++) for (const [y, c] of [[-20, n % 3 === 1 ? '#c8752a' : '#f2a92e'], [-30, n % 2 ? '#f7d06a' : '#e8952a']]) { if (y === -20 && n === 4) continue; const x = -1 + n * 5.4; p.post(x, y - 6, 4, 6, c, 0); p.fill(x, y - 8, 4, 2, CREAM, 4) }
  p.plank(-6, -41, 40, 3, GREEN, 5)
  p.fill(39, -38, 14, 28, '#8d5a3c', 3); for (const x of [43, 48]) p.fill(x, -38, 1, 28, '#8d5a3c', 1); p.fill(42, -34, 8, 8, '#a8d8e0', 4); p.fill(46, -34, 1, 8, CREAM, 3); p.ball(41, -21, 1.3, 1.3, GOLD); p.fill(38, -9, 16, 3, WOOD, 4); p.fill(37, -4, 18, 4, WOOD, 3)
  p.line(-16, -4, -25, 0, WOOD, 2, 3); p.edge().shadow(23, 1, 44, 6)
}
// A round rick with a hollow on top, worn by everybody who climbed up.
const DIP = [12, -57, 25, 9]
const rickShape = (x, y) => { const u = (x - 12) / (y > -30 ? 44 + (y + 30) * .06 : 44 - (-30 - y) * .42), w = y > -30 ? 0 : (-30 - y) / 34; return 1 - Math.max(Math.abs(u) ** 2.4 + w ** 3, 0) }
function rick(p) {
  hay(p, -36, -64, 60, 2, (x, y) => y > 1 - Math.abs(x - 12) * .06 ? -1 : rickShape(x, y), 6)
  for (let y = -68; y < -46; y++) for (let x = -14; x < 39; x++) { const e = Math.hypot((x - DIP[0]) / DIP[2], (y - DIP[1]) / DIP[3]); if (e < 1) dab(p, x, y, STRAW, 1.5 + (e > .8 ? .9 : 0) + (hash3(x >> 1, y, 8) - .5) * 1.6 + (y > DIP[1] ? 1.2 : 0)); else if (e < 1.2 && y < DIP[1] + 2) dab(p, x, y, STRAW, 4.6 + (hash3(x >> 1, y, 9) - .5)) }
  straws(p, 26, 5, -30, 56, -10, 0)
  // A ladder of three rungs leans on it.
  p.line(-22, 0, -12, -44, WOOD, 3, 3); p.line(-10, 2, -1, -44, WOOD, 2, 3); for (const k of [.2, .45, .7]) p.line(-20 + k * 10, -k * 44, -9 + k * 9, 2 - k * 46, WOOD, 4, 2)
  p.line(52, -2, 61, -52, WOOD, 4, 2); for (const d of [-3, 0, 3]) p.line(61 + d, -52, 62 + d, -61, IRON, 4)
  p.edge().shadow(14, 1, 50, 7)
}
// The front rim of the hollow, over the legs of whoever sits in it.
function rickfront(p) {
  for (let y = -58; y < -40; y++) for (let x = -13; x < 38; x++) { const e = Math.hypot((x - DIP[0]) / DIP[2], (y - DIP[1]) / DIP[3]); if (e >= .82 + (hash3(x >> 1, 3, 9) - .5) * .3 && y > DIP[1] && rickShape(x, y) > .02) { const side = (x + 36) / 96; dab(p, x, y, STRAW, clamp(4.5 - side * 2 - (y + 64) / 66 * .9 + (hash3((x + (y >> 2)) >> 1, y >> 2, 10) - .5) * 2.2 + (e < 1.05 ? .7 : 0), 1, 5)) } }
}
function haybarn(p) {
  // Four posts, a shingled roof, hay to the beam on the left, tools on the right.
  p.fill(-12, -58, 74, 50, '#6a4a34', 1); for (let x = -12; x < 62; x += 7) p.fill(x, -58, 1, 50, '#6a4a34', 0)
  hay(p, -12, -50, 38, -1, (x, y) => { const top = -47 + ((x - 6) / 24) ** 2 * 7 + Math.max(0, x - 26) * 2.3; return y < top ? -1 : (y - top) / 30 }, 12)
  for (const [x, y] of [[44, -3], [54, -1]]) { sheaf(p, x, y, .8, x < 50 ? .2 : -.4) }
  p.line(47, -54, 54, -33, WOOD, 4, 2); p.line(47, -54, 36, -50, IRON, 4, 2); p.line(37, -50, 33, -46, IRON, 5)  // the scythe
  p.ball(58, -42, 3, 3, '#d9c08c'); p.ball(58, -42, 1.5, 1.5, '#6a4a34', { lo: 1 })
  for (const x of [-15, 22, 60]) p.post(x, -60, 5, 61, WOOD, .25)
  p.plank(-19, -62, 88, 5, WOOD, 4); for (const [a, b] of [[-10, 1], [27, 1], [58, -1]]) p.line(a, -50, a + b * 8, -57, WOOD, 2, 3)
  for (let y = -92; y < -60; y++) { const k = (y + 92) / 32, a = -4 - k * 21, b = 52 + k * 21; for (let x = Math.round(a); x <= b; x++) { const row = mod(y, 6), tile = mod(x + Math.floor(y / 6) * 5, 9); dab(p, x, y, '#a06a4a', 3.9 - (x - a) / (b - a) * 1.5 + (hash3(Math.floor((x + Math.floor(y / 6) * 5) / 9), Math.floor(y / 6), 15) - .5) * 1.5 - (row === 5 || tile === 0 ? 1.2 : 0) + (row === 0 ? .5 : 0)) } }
  p.plank(-6, -94, 60, 4, WOOD, 5); p.leaves([[62, -66, 6], [57, -72, 5], [65, -60, 4]], LEAF, 9)
  p.edge().shadow(24, 1, 46, 7)
}
// Sheaves as they are left behind: a tent of five, a leaning pair, one that fell over.
function sheaves(p, v) {
  if (v === 0) { sheaf(p, -4, -7, .95, .1); sheaf(p, 7, -7, .95, -.2); sheaf(p, -12, -1, 1, .6); sheaf(p, 13, 0, .95, -.6); sheaf(p, 1, 2, 1.05, 0) }
  else if (v === 1) { sheaf(p, 1, -5, .95); sheaf(p, -9, 0, 1, .5); sheaf(p, 10, 1, .95, -.4) }
  else if (v === 2) { sheaf(p, -7, -1, 1, .3); for (let k = 0; k < 26; k++) for (let j = -5; j <= 5; j++) { const q = k < 11 ? 5.4 - k * .25 : 2.6 + (k - 11) * .24; if (Math.abs(j) <= q) dab(p, 1 + k, -4 + j * .8 - k * .12, STRAW, 3.6 - j * .3 + (hash3(k >> 3, j, 5) - .5) * 1.8) } p.fill(12, -8, 3, 7, RED, 3) }
  else { sheaf(p, -6, 0, 1, .45); sheaf(p, 6, 1, 1, -.45) }
  straws(p, 9, v + 3, -18, 20, -1, 4); p.edge().shadow(1, 1, v === 0 ? 22 : 18, 5)
}

export const FARM = {
  sluice: [82, 74, 41, 64, sluice], sidewall: [40, 60, 20, 52, sidewall], well: [54, 80, 27, 72, well],
  honeycart: [108, 80, 32, 70, honeycart], rick: [116, 82, 44, 72, rick], rickfront: [116, 82, 44, 72, rickfront],
  haybarn: [116, 110, 34, 98, haybarn], sheaves: [66, 50, 30, 42, sheaves],
}
// The stone roller, pushed sideways: its end shows how far it has turned (0 to 1 around).
export const ROLLER = [84, 54, 40, 44]
export function roller(p, turn = 0) {
  const R = 14, DEEP = 11
  for (let d = DEEP; d >= 0; d--) for (let y = -R; y <= R; y++) for (let x = -R; x <= R; x++) {
    const e = Math.hypot(x, y) / R
    if (e > 1.02) continue
    const a = Math.atan2(y, x) / 6.283
    if (d) { const rib = mod((a - turn) * 14, 1); dab(p, x, y - R - d, '#a39c94', 3.6 - x / R * 1.3 - y / R * .8 + (rib < .25 ? -1.6 : rib < .45 ? .7 : 0)); continue }
    const spoke = mod((a - turn) * 6, 1)
    let l = 4.1 - (x + y) / R * .7 + (hash3(x >> 1, y >> 1, 6) - .5) * .8
    if (e > .84) l += .9; else if (e > .74) l = 1.5
    else if (e > .34 && spoke < .2) l = 1.6
    dab(p, x, y - R, '#b5ada3', l)
  }
  // Frame and pole; two worn places on the bar are for the hands.
  p.plank(-21, -17, 43, 5, WOOD, 4); p.ball(0, -14, 3, 3, IRON); p.ball(0, -14, 1.3, 1.3, GOLD)
  p.line(-20, -15, -29, -30, WOOD, 3, 4); p.plank(-35, -34, 13, 4, WOOD, 5); p.fill(-33, -34, 3, 4, WOOD, 3); p.fill(-27, -34, 3, 4, WOOD, 3)
  p.line(19, -19, 13, -28, WOOD, 2, 3)
  p.edge().shadow(1, 0, 18, 4)
}
