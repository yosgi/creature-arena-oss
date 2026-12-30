// The inside of the old school in the Mist Pines, painted pixel by pixel like the woods outside: a hall with shoe lockers
// and broken stairs, the corridor with its high windows, and four rooms that one tells apart at a glance. The plan is in
// server/world/zones.py (PLANS), what moves and whoever hides here in ../school.js. Everything that stands on the floor
// is a wall in the plan and is drawn by `furniture`, sorted with the people; `ground` is the rest, painted once.
import { K, Pix, clamp } from '../maps/pix.js'
import { hash3 } from '../terrain.js'

const T = 24, W = 45 * T, H = 16 * T
const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
const BEAM = '#75543f', PLASTER = '#d8c7a4', PANEL = '#6f8a7c', RAIL = '#dcc094', PINE = '#c48f5a', PALE = '#e4c48c', DARK = '#5b4034', INK = '#3a2a30', PAPER = '#f3e6c6', SLATE = '#33604f',
  RED = '#c8604a', BLUE = '#5b8fae', GREEN = '#7fa05a', GOLD = '#e0b04a', LILAC = '#a585c8', IRON = '#7c8088', LACQUER = '#4a3442', IVORY = '#f4ead2'
export const WINDOWS = [3, 13, 19, 25, 32, 40], ROSTER = 5 * T + 4
// The windows in the wall behind us, by the left edge of each in cells.
const SILLS = [12.2, 16.4, 28.4, 31.8, 39, 41.6]

// ---- Floors ----
// Floors stay quiet, so that people and things stand out: only a part of the step from the middle shade.
const quiet = new Map()
const soft = hex => { if (!quiet.has(hex)) { const R = K(hex); quiet.set(hex, R.map((c, n) => c.map((v, i) => R[3][i] + (v - R[3][i]) * (n === 1 ? .7 : .42)))) } return quiet.get(hex) }
const put = (p, x, y, hex, v) => p.set(x, y, soft(hex)[clamp(v, 0, 5)])
// Boards along the room: every board has a shade, grain, a lit upper edge, a dark joint and two nails at each end.
function boards(p, x0, y0, w, h, hex, seed, tall = 10, long = 74) {
  for (let y = 0; y < h; y++) {
    const row = Math.floor(y / tall), j = y % tall, shift = Math.floor(hash3(row, seed, 1) * long)
    for (let x = 0; x < w; x++) {
      const n = Math.floor((x + shift) / long), i = (x + shift) % long, tone = hash3(n, row, seed)
      let v = tone < .22 ? 2 : tone > .8 ? 4 : 3
      const grain = hash3((x0 + x + n * 7) >> 3, y0 + y, seed + 2)
      if (grain < .16) v--
      else if (grain > .94) v++
      if (j === 0) v = Math.min(5, v + 1)
      if (j === tall - 1 || i === 0) v = 1
      if ((i === 3 || i === long - 3) && (j === 3 || j === tall - 4)) v = 1
      put(p, x0 + x, y0 + y, hex, v)
    }
  }
  // Knots.
  range(Math.floor(w * h / 2600), k => { const x = x0 + 6 + hash3(k, seed, 5) * (w - 12), y = y0 + 4 + hash3(k, seed, 6) * (h - 8); p.fill(x - 1, y, 4, 2, hex, 1); p.fill(x, y, 2, 1, hex, 2) })
}
// Short staves in a zigzag: the good floor of the music room.
function herringbone(p, x0, y0, w, h, hex) {
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const col = Math.floor(x / 16), i = x % 16, up = col % 2 ? i : 15 - i, q = y + up, n = Math.floor(q / 7), tone = hash3(col, n, 8)
    let v = tone < .3 ? 2 : tone > .78 ? 4 : 3
    if (q % 7 === 6 || i === 0) v = 1
    else if (q % 7 === 0) v++
    put(p, x0 + x, y0 + y, hex, v)
  }
}
function tiles(p, x0, y0, w, h) {
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const a = Math.floor(x / T), b = Math.floor(y / T), i = x % T, j = y % T, light = (a + b) % 2
    let v = 3 + (hash3((x0 + x) >> 1, (y0 + y) >> 1, 4) > .93 ? 1 : 0) - (hash3((x0 + x) >> 2, (y0 + y) >> 2, 9) > .9 ? 1 : 0)
    if (!i || !j) v = 4; if (i === T - 1 || j === T - 1) v = 1
    put(p, x0 + x, y0 + y, light ? '#9a958c' : '#7f8286', v)
  }
  for (const [a, b] of [[2, 1], [5, 3], [3, 6], [7, 7]]) { const x = x0 + a * T + 5, y = y0 + b * T + 4; p.line(x, y, x + 6, y + 9, '#5f5c60', 1); p.line(x + 6, y + 9, x + 3, y + 16, '#5f5c60', 1); p.line(x + 6, y + 9, x + 13, y + 12, '#5f5c60', 1) }
}
// Light on the floor in the shape of a window with its cross: laid over the boards, so that they only become lighter
// and warmer, or paler by moonlight.
function pool(p, x, y, w, h, lean, k, [r, g, b]) {
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    if (Math.abs(i - w / 2) < 1.6 || Math.abs(j - h / 2) < 1.6) continue
    const u = Math.round(x + i - lean * j / h), v = Math.round(y + j), o = (v * p.w + u) * 4
    if (u < 0 || v < 0 || u >= p.w || v >= p.h) continue
    p.data[o] = r; p.data[o + 1] = g; p.data[o + 2] = b; p.data[o + 3] = 255 * k * (i < 2 || j < 2 || i > w - 3 || j > h - 3 ? .5 : 1)
  }
}
function pools(color) {
  const p = new Pix(W, H, 0, 0)
  for (const x of SILLS) pool(p, x * T + 3, 12 * T + 14, 32, 48, -12, .24, color)
  for (const i of WINDOWS) pool(p, i * T - 2, 3 * T + 3, 34, 64, 32, .3, color)
  return canvasOf(p)
}
function shade(p, x, y, w, h, k) { for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) { const o = ((y + j) * p.w + x + i) * 4, q = 1 - k * (1 - j / h); for (let n = 0; n < 3; n++) p.data[o + n] *= q } }
function rug(p, x, y, w, h, hex, rim) {
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    const e = Math.min(i, j, w - 1 - i, h - 1 - j)
    p.set(x + i, y + j, K(e > 2 && e < 5 ? rim : hex)[(i + j) % 2 ? 3 : (i >> 2) + (j >> 2) & 1 ? 4 : 3])
  }
  for (let j = 1; j < h; j += 2) { p.fill(x - 2, y + j, 2, 1, rim, 4); p.fill(x + w, y + j, 2, 1, rim, 4) }
}

// ---- Walls ----
// Yellowed plaster above, panels below; the plaster has come off in places and shows the laths.
function wall(p, x0, x1, y, h) {
  const foot = 18
  for (let j = 0; j < h; j++) for (let x = x0; x < x1; x++) {
    const n = hash3(x >> 2, (y + j) >> 2, 11), low = j > h - foot
    if (!low) p.set(x, y + j, K(PLASTER)[j < 8 ? 2 : n < .1 ? 2 : n > .9 ? 4 : 3])
    else { const i = (x - x0) % 8, q = j - (h - foot); p.set(x, y + j, K(PANEL)[i === 0 ? 1 : i === 1 ? 4 : q > foot - 4 ? 1 : hash3((x - x0) >> 3, 2, y) > .75 ? 2 : 3]) }
  }
  for (let x = x0 + 12; x < x1 - 14; x += 31) if (hash3(x, y, 12) > .62) { const a = y + 10 + Math.floor(hash3(x, y, 13) * (h - foot - 22)); p.fill(x, a, 9, 6, '#a88d6a', 2); p.fill(x + 1, a + 2, 7, 1, '#a88d6a', 4); p.fill(x + 2, a + 4, 6, 1, '#a88d6a', 4); p.fill(x - 1, a + 1, 1, 4, PLASTER, 4) }
  p.plank(x0, y + h - foot - 1, x1 - x0, 3, RAIL, 4); p.plank(x0, y, x1 - x0, 5, BEAM, 3); p.fill(x0, y + 5, x1 - x0, 1, INK, 1); p.fill(x0, y + h - 2, x1 - x0, 2, INK, 1)
}
// The top of a wall that runs away from us: a beam with a lit edge, no broader than it must be.
function beam(p, x, y, w, h) {
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    const across = w < h, e = across ? i : j, end = across ? w : h, run = across ? j : i
    p.set(x + i, y + j, K(BEAM)[e === 0 || e === end - 1 ? 0 : e === 1 ? 5 : e > end - 4 ? 1 : hash3(run >> 3, e >> 1, 14) < .2 ? 2 : 3])
  }
}
function pane(p, x, y, broken) {
  p.fill(x - 3, y - 4, 42, 43, INK, 1); p.plank(x - 2, y - 3, 40, 41, RAIL, 3)
  for (let j = 0; j < 35; j++) for (let i = 0; i < 34; i++) p.set(x + 1 + i, y + j, K('#a9d3d6')[j < 9 ? 5 : j < 22 ? 4 : 3])
  p.fill(x + 1, y + 28, 34, 7, '#c69352', 3); range(11, k => p.fill(x + 1 + k * 3, y + 28 + k % 3, 3, 1, '#c69352', 4 - k % 2))
  range(4, k => { const a = x + 4 + k * 9, wide = 3 + k % 2; p.post(a, y, wide, 30, '#b8744e'); p.ball(a + 1, y + 1, 7, 4, k % 2 ? '#7a9b50' : '#638a4a', { noise: .7 }) })
  p.line(x + 3, y + 16, x + 12, y + 5, '#eaf6f4', 5); p.line(x + 24, y + 20, x + 32, y + 9, '#eaf6f4', 5)
  if (broken) { p.poly([[x + 20, y + 1], [x + 33, y + 1], [x + 34, y + 17], [x + 27, y + 12], [x + 24, y + 20], [x + 21, y + 10]], '#2c3548', 1); p.line(x + 24, y + 20, x + 20, y + 30, '#f2fbff', 5) }
  p.fill(x + 17, y, 2, 35, RAIL, 2); p.fill(x + 1, y + 17, 34, 2, RAIL, 2); p.plank(x - 5, y + 36, 46, 4, RAIL, 4); p.fill(x - 5, y + 40, 46, 1, INK, 1)
}
// Paper with a child's drawing, held by a pin.
function drawing(p, x, y, n) {
  p.fill(x + 1, y + 1, 19, 15, INK, 1); p.fill(x, y, 19, 15, PAPER, 5); const hex = [RED, BLUE, GREEN, LILAC, GOLD][n % 5]
  if (n % 5 === 0) { p.poly([[x + 5, y + 7], [x + 9, y + 3], [x + 14, y + 7]], hex, 3); p.fill(x + 6, y + 7, 7, 5, GOLD, 4); p.fill(x + 9, y + 9, 2, 3, INK, 2) }
  else if (n % 5 === 1) { p.ball(x + 9, y + 8, 5, 3, hex); p.poly([[x + 3, y + 5], [x + 3, y + 11], [x + 6, y + 8]], hex, 2); p.set(x + 12, y + 7, K(INK)[1]) }
  else if (n % 5 === 2) { p.fill(x + 9, y + 7, 1, 6, GREEN, 2); for (const [a, b] of [[-3, 0], [3, 0], [0, -3], [0, 3]]) p.ball(x + 9 + a, y + 5 + b, 1.6, 1.6, RED); p.set(x + 9, y + 5, K(GOLD)[5]) }
  else if (n % 5 === 3) { p.ball(x + 9, y + 8, 4, 4, hex); p.poly([[x + 5, y + 6], [x + 5, y + 2], [x + 8, y + 5]], hex, 3); p.poly([[x + 13, y + 6], [x + 13, y + 2], [x + 10, y + 5]], hex, 3); p.set(x + 8, y + 7, K(INK)[0]); p.set(x + 11, y + 7, K(INK)[0]) }
  else { p.ball(x + 13, y + 5, 3, 3, hex); p.fill(x + 2, y + 11, 15, 2, GREEN, 3); for (const a of [4, 8]) { p.fill(x + a, y + 7, 1, 4, INK, 2); p.ball(x + a, y + 6, 1.4, 1.4, RED) } }
  p.fill(x + 9, y - 1, 2, 2, RED, 4)
}
function doorway(p, i) {
  const x = i * T
  shade(p, x, 6 * T, T, 40, .42)
  for (const a of [x - 4, x + T - 1]) { p.fill(a, 6 * T - 2, 5, 50, INK, 1); p.post(a + 1, 6 * T - 2, 3, 49, PALE, .1) }
  // The door itself has been slid open behind the wall; its edge still shows.
  p.fill(x + T - 6, 6 * T + 4, 5, 42, PINE, 3); p.fill(x + T - 6, 6 * T + 4, 1, 42, PINE, 5)
}
function blackboard(p, x, y, w, h) {
  p.fill(x - 4, y - 4, w + 8, h + 8, INK, 1); p.plank(x - 3, y - 3, w + 6, 3, PALE, 4); p.plank(x - 3, y + h, w + 6, 3, PALE, 3); p.fill(x - 3, y, 3, h, PALE, 3); p.fill(x + w, y, 3, h, PALE, 2)
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) p.set(x + i, y + j, K(SLATE)[hash3((x + i) >> 3, (y + j) >> 1, 15) > .84 ? 4 : 3])
  p.fill(x + 6, y + h, 5, 1, PAPER, 5); p.fill(x + 14, y + h, 4, 1, '#f0c4d0', 5); p.fill(x + w - 14, y + h - 1, 9, 3, BLUE, 3)
}

export function ground() {
  const p = new Pix(W, H, 0, 0)
  p.fill(0, 0, W, H, '#2f2430', 1)
  // Corridor, polished by many feet: lighter along the middle.
  boards(p, T, 3 * T, 43 * T, 3 * T, '#a9794f', 3, 12, 96)
  for (let y = 4 * T - 4; y < 5 * T + 4; y++) for (let x = T; x < 44 * T; x++) if (hash3(x >> 4, y >> 1, 21) > .55) { const o = (y * W + x) * 4; for (let n = 0; n < 3; n++) p.data[o + n] = Math.min(255, p.data[o + n] * 1.07) }
  tiles(p, T, 6 * T, 8 * T, 9 * T); p.fill(5 * T, 15 * T, T, T, '#7f8286', 2)
  boards(p, 10 * T, 6 * T, 10 * T, 9 * T, '#c08f58', 5); boards(p, 21 * T, 6 * T, 3 * T, 9 * T, '#8f7a68', 6, 14, 60)
  herringbone(p, 26 * T, 6 * T, 9 * T, 9 * T, '#a8604c'); boards(p, 37 * T, 6 * T, 7 * T, 9 * T, '#cda068', 9, 10, 84)
  // North walls, with a shadow at their feet.
  wall(p, T, 44 * T, 0, 3 * T)
  for (const [a, b] of [[9, 10], [11, 22], [23, 27], [28, 37], [38, 44]]) wall(p, a * T, b * T, 6 * T, 2 * T)
  shade(p, T, 3 * T, 43 * T, 9, .4); shade(p, 10 * T, 8 * T, 10 * T, 9, .4); shade(p, 21 * T, 8 * T, 3 * T, 9, .4); shade(p, 26 * T, 8 * T, 9 * T, 9, .4); shade(p, 37 * T, 8 * T, 7 * T, 9, .4)
  for (const i of [10, 22, 27, 37]) doorway(p, i)
  // Walls that run away from us. Two cells between rooms hold cupboards that open to both sides.
  beam(p, T - 9, 0, 9, H); beam(p, 44 * T, 0, 9, H); beam(p, 9 * T + 7, 8 * T, 10, 7 * T); beam(p, 20 * T + 7, 8 * T, 10, 7 * T)
  boards(p, 9 * T, 8 * T, 7, 7 * T, '#8b867e', 5); boards(p, 9 * T + 17, 8 * T, 7, 7 * T, '#b0824f', 5); boards(p, 20 * T, 8 * T, 7, 7 * T, '#b0824f', 5); boards(p, 20 * T + 17, 8 * T, 7, 7 * T, '#84705f', 6)
  for (const x of [24 * T, 35 * T]) { p.fill(x, 8 * T, 2 * T, 7 * T, INK, 1); beam(p, x + 19, 8 * T, 10, 7 * T); cases(p, x, x === 24 * T) }
  beam(p, 0, 15 * T, 5 * T, 11); beam(p, 6 * T, 15 * T, 39 * T, 11)
  // Windows in the wall behind us: only their sills. The light of all windows changes with the hour (`light`).
  for (const x of SILLS) { p.fill(x * T - 3, 15 * T, 40, 11, INK, 1); p.fill(x * T - 1, 15 * T + 2, 36, 7, '#e9d9a0', 4); p.fill(x * T + 16, 15 * T + 2, 2, 7, PALE, 2); }
  WINDOWS.forEach((i, n) => pane(p, i * T - 6, 12, n === 1 || n === 4))
  // On the corridor wall: the roster right of the first window, drawings, hooks with a forgotten hat and a bag.
  p.fill(ROSTER, 15, 32, 31, INK, 1); p.fill(ROSTER + 1, 16, 30, 29, PAPER, 4); p.fill(ROSTER + 1, 16, 30, 5, RED, 3); range(5, k => p.fill(ROSTER + 3, 24 + k * 4, 26, 1, '#a08a6b', 3)); range(4, k => p.fill(ROSTER + 9 + k * 6, 22, 1, 20, '#a08a6b', 3)); p.fill(ROSTER + 4, 40, 23, 3, LILAC, 4)
  ;[8, 9, 10, 15.2, 16.2, 21.2, 22.4, 27.6, 28.7, 34.6, 42.2].forEach((x, n) => drawing(p, Math.round(x * T), 20 + n % 2 * 4, n))
  p.plank(36 * T, 30, 62, 4, PINE, 4); range(6, k => { p.fill(36 * T + 4 + k * 10, 33, 2, 5, IRON, 2) }); p.ball(36 * T + 25, 39, 7, 3, GOLD); p.ball(36 * T + 25, 37, 4, 3, GOLD); p.fill(36 * T + 43, 37, 10, 11, RED, 3); p.fill(36 * T + 43, 37, 10, 4, RED, 4); p.fill(36 * T + 47, 41, 2, 2, GOLD, 5)
  hall(p); first(p); store(p); music(p); last(p)
  // Needles that blew in through the broken windows, a few leaves, chalk dust.
  range(150, k => { const x = T + hash3(k, 1, 31) * 42 * T, y = 3 * T + hash3(k, 2, 31) * 3 * T; if (hash3(k, 4, 31) < (Math.abs(x / T - 13) < 3 || Math.abs(x / T - 32) < 3 ? 1 : .3)) p.line(x, y, x + 3, y + (k % 3) - 1, '#c08a48', 2 + k % 3) })
  range(12, k => { const x = 2 * T + hash3(k, 7, 31) * 40 * T, y = 3 * T + 8 + hash3(k, 8, 31) * 56; p.ball(x, y, 2.4, 1.6, k % 2 ? '#d07a3a' : '#c8a24a') })
  return p
}
// Shelves in the walls of two cells: seen from above and a little from the front, one side for each room.
function cases(p, x, sport) {
  range(5, n => {
    const y = 8 * T + 4 + n * 33
    for (const [a, side] of [[x + 1, 0], [x + 30, 1]]) {
      p.fill(a, y, 17, 30, INK, 1); p.plank(a + 1, y + 1, 15, 28, PINE, 2); p.fill(a + 1, y + 1, 15, 2, PINE, 5); p.fill(a + 2, y + 15, 13, 2, PINE, 5)
      for (const row of [0, 1]) {
        const b = y + 5 + row * 13, music = sport ? side : !side
        p.fill(a + 2, b - 1, 13, 10, INK, 1)
        if (sport && !side) { if ((n + row) % 3 === 0) p.ball(a + 8, b + 4, 5, 4.4, RED); else if ((n + row) % 3 === 1) { p.ball(a + 5, b + 5, 3, 3, IVORY); p.ball(a + 11, b + 5, 3, 3, GOLD) } else { p.fill(a + 3, b + 3, 11, 5, BLUE, 3); p.fill(a + 3, b + 3, 11, 1, BLUE, 5) } }
        else if (music && (n + row) % 3 === 0) { p.ball(a + 8, b + 4, 5, 4, GOLD); p.ball(a + 8, b + 3, 2, 1.4, IVORY) }
        else if (music && (n + row) % 3 === 1) { p.fill(a + 4, b + 1, 9, 7, RED, 3); p.fill(a + 4, b + 1, 9, 2, IVORY, 4) }
        else { let u = a + 2; range(5, k => { const w = 2 + (k + n) % 2, h = 6 + (k * 3 + n) % 3; p.fill(u, b + 8 - h, w, h, [RED, BLUE, GREEN, GOLD, LILAC][(k + n + row) % 5], 3); p.fill(u, b + 8 - h, 1, h, [RED, BLUE, GREEN, GOLD, LILAC][(k + n + row) % 5], 4); u += w }) }
      }
    }
  })
}

// ---- What belongs to one room and lies flat or hangs ----
function hall(p) {
  rug(p, 4 * T + 6, 13 * T + 14, 60, 30, '#a8574a', GOLD)
  p.fill(5 * T, 15 * T + 14, T, 10, '#d3a15f', 3); p.fill(5 * T + 2, 15 * T + 2, T - 4, 12, RED, 3)
}
const LETTERS = [RED, GOLD, GREEN, BLUE, LILAC]
function first(p) {
  blackboard(p, 13 * T, 6 * T + 11, 110, 22)
  // Little flags from wall to wall, and the first signs one learns.
  range(18, k => { const x = 11 * T + 8 + k * 14, y = 6 * T + 6 + Math.round(Math.sin(k / 17 * Math.PI) * 3); p.poly([[x, y], [x + 8, y], [x + 4, y + 7]], LETTERS[k % 5], 3); p.fill(x - 3, y - 1, 14, 1, IVORY, 3) })
  ;[11.4, 12.1, 18, 18.8].forEach((x, n) => drawing(p, Math.round(x * T), 6 * T + 13, n + 1))
  // A corner to read in: a round rug with toys.
  range(3, n => p.ball(11 * T, 12 * T, 25 - n * 7, 17 - n * 5, [BLUE, IVORY, GOLD][n], { flat: 1, lo: 3 })); for (const [x, y, hex] of [[10.4, 11.6, RED], [10.7, 11.75, GREEN], [10.55, 11.4, GOLD]]) { p.fill(x * T, y * T, 8, 7, hex, 3); p.fill(x * T, y * T, 8, 2, hex, 5) }
  // Chalk on the floor: noughts and crosses.
  for (const a of [0, 9]) { p.line(16 * T + 8 + a, 14 * T, 16 * T + 8 + a, 14 * T + 20, IVORY, 5); p.line(16 * T, 14 * T + 6 + a, 16 * T + 25, 14 * T + 6 + a, IVORY, 5) }
}
function store(p) {
  for (const [x, hex] of [[23 * T + 8, GOLD], [23 * T + 21, RED]]) { for (let a = 0; a < 60; a++) { const q = a / 60 * 6.283; p.set(x + Math.cos(q) * 8, 6 * T + 21 + Math.sin(q) * 9, K(hex)[4]); p.set(x + Math.cos(q) * 7, 6 * T + 21 + Math.sin(q) * 8, K(hex)[2]) } p.fill(x - 1, 6 * T + 10, 2, 4, IRON, 2) }
  for (const [x, y] of [[21.3, 9.6], [23.4, 11.2], [22.2, 14.4]]) p.ball(x * T, y * T, 7, 3, '#a8927c', { flat: 1, lo: 3 })
}
function music(p) {
  rug(p, 30 * T + 4, 11 * T + 8, 104, 86, '#8c4456', GOLD)
}
function last(p) {
  blackboard(p, 38 * T + 10, 6 * T + 7, 101, 26)
  // The low platform before the board.
  p.plank(38 * T + 4, 8 * T, 112, 9, PALE, 4); p.fill(38 * T + 4, 8 * T + 9, 112, 3, PINE, 1)
  // Confetti of the last day.
  range(60, k => { const x = 37 * T + 6 + hash3(k, 1, 41) * 156, y = 9 * T + hash3(k, 2, 41) * 5.6 * T; p.fill(x, y, 2, 1 + k % 2, LETTERS[k % 5], 4) })
}

// ---- Furniture ----
// name: [size, foot, paint]. Feet stand on the lower edge of a cell, like everything outdoors.
const legs = (p, xs, h, hex = DARK) => { for (const x of xs) p.post(x, -h, 3, h, hex) }
function chairUp(p, x, y) { p.fill(x, y - 5, 13, 4, PINE, 3); p.fill(x, y - 5, 13, 1, PINE, 5); for (const a of [0, 10]) { p.fill(x + a, y - 15, 2, 10, PINE, 2) } p.fill(x, y - 15, 1, 10, PINE, 4); p.fill(x + 1, y - 1, 11, 2, PINE, 1) }
const DESK_THINGS = [
  p => chairUp(p, -6, -17), p => { p.fill(-8, -20, 9, 6, RED, 3); p.fill(-8, -20, 9, 1, RED, 5); p.fill(-7, -14, 8, 1, IVORY, 5); p.fill(4, -18, 6, 1, GOLD, 4) },
  p => chairUp(p, -7, -17), p => { p.poly([[-7, -16], [-1, -22], [1, -17]], IVORY, 5); p.poly([[-1, -22], [5, -20], [1, -17]], IVORY, 3) },
  p => { p.fill(-9, -18, 12, 5, IVORY, 5); p.fill(-7, -17, 7, 1, BLUE, 3); p.ball(7, -17, 2.4, 2, '#3a4a6a') }, p => chairUp(p, -5, -17),
]
const THINGS = {
  desk: [[34, 50, 17, 42], (p, n) => {
    legs(p, [-11, 8], 9); p.fill(-10, -11, 20, 3, DARK, 1); p.plank(-13, -18, 26, 8, PALE, 3); p.fill(-13, -18, 26, 1, PALE, 5); p.fill(-13, -10, 26, 2, PINE, 1)
    DESK_THINGS[n](p)
  }],
  lockers: [[36, 160, 18, 152], p => {
    p.fill(-13, -142, 26, 143, PINE, 2); p.plank(-14, -146, 28, 6, PALE, 4)
    range(8, j => range(2, i => { const x = -11 + i * 12, y = -138 + j * 17; p.fill(x, y, 10, 14, INK, 1); p.fill(x, y + 12, 10, 2, PINE, 4); const k = (j * 2 + i) % 5; if (k < 3) { p.ball(x + 3, y + 10, 2.4, 2, [RED, BLUE, IVORY][k]); p.ball(x + 7, y + 10, 2.4, 2, [RED, BLUE, IVORY][k]) } }))
    p.fill(1, -19, 10, 4, LILAC, 4)
  }],
  stairs: [[64, 96, 28, 84], p => {
    range(8, j => { p.fill(-10, -70 + j * 9, 46, 9, INK, 1); if (j !== 4) { p.plank(-9, -70 + j * 9, 44, 6, PINE, 3); p.fill(-9, -70 + j * 9, 44, 1, PINE, 5) } })
    p.post(-13, -80, 4, 80, DARK); p.line(-11, -78, 36, -78, PINE, 4, 3); p.plank(-12, -44, 50, 6, BEAM, 3); p.plank(-6, -28, 40, 5, BEAM, 4)
  }],
  shelf: [[34, 58, 17, 50], p => {
    p.fill(-12, -40, 24, 41, DARK, 2); p.plank(-13, -42, 26, 3, PALE, 4)
    range(3, r => { p.fill(-10, -37 + r * 13, 20, 10, INK, 1); let x = -10; range(6, k => { const w = 2 + (k + r) % 3, h = 6 + (k * 5 + r) % 4; if (x + w < 10) p.fill(x, -27 + r * 13 - h, w, h, LETTERS[(k + r) % 5], 3); x += w }) })
    // A globe on top.
    p.ball(0, -47, 5, 5, BLUE); p.ball(-1, -48, 2.4, 2, GREEN); p.fill(-1, -42, 3, 2, GOLD, 3)
  }],
  pot: [[34, 50, 17, 42], p => { range(9, k => { const a = (k - 4) * .32; p.line(0, -12, Math.sin(a) * 16, -14 - Math.cos(a) * 17, k % 2 ? GREEN : '#5f8a4c', 2 + k % 3, 2) }); p.poly([[-7, -13], [7, -13], [5, 0], [-5, 0]], RED, (x, y) => x < -2 ? 4 : 3); p.fill(-8, -14, 16, 3, RED, 5) }],
  box: [[40, 44, 20, 36], p => { p.poly([[-11, -24], [11, -24], [15, 0], [-15, 0]], PINE, (x, y) => (y + 24) % 8 === 0 ? 1 : 3); p.ball(0, -25, 13, 4, IVORY, { flat: .5 }); p.fill(-13, -25, 26, 4, IVORY, 3); for (const y of [-14, -6]) p.fill(-4, y, 8, 2, INK, 1) }],
  // Thick mats in a pile; somebody has slept a hollow into the upper one.
  mats: [[72, 72, 22, 62], p => { for (const [y, hex] of [[0, RED], [-12, IVORY], [-24, GREEN], [-34, BLUE]]) { p.fill(-16, y - 12, 56, 12, hex, 1); p.fill(-16, y - 12, 56, 3, hex, 2); for (const x of [-10, 28]) p.fill(x, y - 9, 6, 3, IVORY, 3) } p.fill(-16, -58, 56, 15, BLUE, 4); p.fill(-16, -58, 56, 1, BLUE, 5); p.ball(12, -50, 17, 5.4, BLUE, { flat: 1, lo: 2 }); p.ball(12, -49, 13, 3.6, '#4a7892', { flat: 1, lo: 3 }) }],
  balls: [[34, 46, 17, 38], p => { for (const [x, y, hex] of [[-6, -21, RED], [5, -21, IVORY], [0, -26, GOLD], [-5, -12, BLUE], [6, -12, RED]]) p.ball(x, y, 5.4, 5.4, hex); for (const x of [-11, -4, 3, 10]) p.fill(x, -23, 1, 23, IRON, 4); for (const y of [-23, -12, -2]) p.fill(-11, y, 22, 1, IRON, 5) }],
  // A grand piano with its lid up, seen from the side of the keys.
  piano: [[96, 96, 36, 86], p => {
    p.poly([[-25, -74], [20, -78], [58, -70], [60, -44], [-28, -42]], LACQUER, (x, y) => (x + y * 2) % 41 < 3 ? 5 : 3); p.poly([[-22, -71], [18, -75], [54, -68], [56, -60], [-24, -60]], '#6d4a58', 4)
    p.poly([[-28, -46], [60, -46], [60, -30], [-28, -30]], GOLD, (x, y) => x % 3 === 0 ? 2 : 4); p.fill(50, -62, 2, 18, PINE, 4)
    legs(p, [-27, 54], 16, LACQUER); p.fill(14, -14, 4, 12, GOLD, 3); p.fill(-30, -32, 92, 18, LACQUER, 2); p.fill(-30, -32, 92, 2, LACQUER, 5)
    p.fill(-26, -29, 84, 9, INK, 0); range(21, k => { if (k !== 8 && k !== 15) p.fill(-26 + k * 4, -28, 3, 9, IVORY, k % 6 ? 5 : 4) }); range(20, k => { if (![2, 6, 9, 13, 16].includes(k)) p.fill(-23 + k * 4, -28, 2, 5, INK, 0) })
    p.fill(-30, -19, 92, 4, LACQUER, 4); p.fill(4, -47, 26, 15, IVORY, 5); range(3, k => p.fill(6, -44 + k * 4, 22, 1, '#a08a6b', 3)); for (const [x, y] of [[9, -43], [15, -39], [22, -42]]) p.fill(x, y, 2, 2, INK, 1)
  }],
  stool: [[30, 30, 15, 22], p => { legs(p, [-7, 5], 9); p.ball(0, -10, 9, 3.4, RED); p.fill(-9, -10, 18, 2, RED, 2) }],
  drum: [[36, 42, 18, 34], p => { p.fill(-12, -20, 24, 18, RED, 3); p.fill(-12, -20, 6, 18, RED, 4); p.fill(7, -20, 5, 18, RED, 2); range(4, k => p.line(-12 + k * 6, -18, -9 + k * 6, -4, GOLD, 4)); p.ball(0, -21, 12, 4, IVORY, { flat: .8 }); p.fill(-12, -3, 24, 2, GOLD, 3); p.line(-8, -25, 4, -21, PINE, 4, 2); p.line(9, -26, 0, -20, PINE, 4, 2) }],
  stand: [[34, 50, 17, 42], p => { p.fill(-1, -22, 2, 21, IRON, 2); p.line(0, -4, -7, 0, IRON, 2); p.line(0, -4, 7, 0, IRON, 2); p.poly([[-11, -36], [9, -38], [11, -24], [-9, -22]], IVORY, 5); range(3, k => p.line(-8, -33 + k * 4, 8, -35 + k * 4, '#a08a6b', 3)); p.fill(-9, -22, 20, 2, IRON, 3) }],
  // Desks pushed together and piled up, as on the last day.
  pile: [[40, 66, 20, 58], p => { legs(p, [-13, 10], 12); p.plank(-15, -21, 30, 9, PALE, 3); p.fill(-15, -12, 30, 2, PINE, 1); for (const x of [-11, 8]) p.post(x, -46, 3, 26, DARK); p.plank(-13, -28, 26, 7, PALE, 4); p.fill(-13, -21, 26, 1, PINE, 1); p.fill(-12, -48, 24, 3, DARK, 2) }],
  // The desk of the teacher: a bell, a pile of exercise books, an apple nobody has eaten.
  teacher: [[64, 50, 18, 42], p => {
    p.fill(-11, -17, 46, 18, PINE, 2); p.plank(-13, -26, 50, 9, PALE, 4); p.fill(-13, -17, 50, 2, PINE, 1); for (const x of [-8, 14]) { p.fill(x, -13, 18, 11, PINE, 3); p.fill(x, -13, 18, 1, PINE, 5); p.fill(x + 7, -9, 4, 2, GOLD, 4) }
    range(4, n => p.fill(-7 + n % 2, -26 - n * 2, 13, 2, LETTERS[n], 4)); p.ball(18, -27, 4, 3.4, GOLD); p.fill(17, -32, 2, 2, GOLD, 5); p.ball(28, -26, 3, 3, RED); p.fill(28, -30, 1, 2, GREEN, 3)
  }],
  photo: [[34, 46, 17, 38], p => {
    legs(p, [-11, 8], 9); p.fill(-10, -11, 20, 3, DARK, 1); p.plank(-13, -18, 26, 8, PALE, 3); p.fill(-13, -18, 26, 1, PALE, 5); p.fill(-13, -10, 26, 2, PINE, 1)
    p.fill(-8, -29, 17, 13, INK, 1); p.fill(-7, -28, 15, 11, IVORY, 5); p.fill(-6, -27, 13, 8, '#a9b8b0', 3); range(4, k => { p.ball(-4 + k * 3, -22, 1.2, 1.8, INK); p.set(-4 + k * 3, -24, K('#e6c29c')[4]) }); p.fill(6, -28, 2, 3, PALE, 3)
  }],
}
// [thing, column, row, number]: the plan has a wall under each of these cells.
const STANDS = [
  ['lockers', 1, 12], ['stairs', 7, 10], ['pot', 8, 14],
  ['shelf', 19, 8], ['pot', 10, 14], ['box', 21, 9], ['mats', 21, 13], ['balls', 23, 9],
  ['piano', 31, 13], ['stool', 32, 14], ['drum', 26, 13], ['stand', 28, 12], ['stool', 28, 14], ['pot', 26, 14],
  ['teacher', 42, 8], ['photo', 43, 10], ['pile', 43, 13], ['pile', 43, 14], ['pot', 37, 14],
]
const canvasOf = p => { const canvas = document.createElement('canvas'); canvas.width = p.w; canvas.height = p.h; canvas.getContext('2d').putImageData(new ImageData(p.data, p.w, p.h), 0, 0); return canvas }
let floor = null
export const room = () => floor ||= canvasOf(ground())
// How much of the light through the windows is the sun's, from 0 by night to 1.
export const sunny = minutes => clamp((7 - Math.abs(minutes / 60 - 12)) / 1.5, 0, 1)
let sun = null, moon = null
export function light(c, minutes) {
  const k = sunny(minutes), old = c.globalAlpha
  if (k > 0) { c.globalAlpha = old * k; c.drawImage(sun ||= pools([255, 238, 145]), 0, 0) }
  if (k < 1) {
    c.globalAlpha = old * (1 - k) * .4; c.drawImage(moon ||= pools([176, 200, 255]), 0, 0)
    c.save(); c.globalCompositeOperation = 'multiply'; c.globalAlpha = old * (1 - k); c.fillStyle = '#39487f'
    for (const i of WINDOWS) c.fillRect(i * T - 5, 12, 34, 35)
    for (const x of SILLS) c.fillRect(Math.round(x * T) - 1, 15 * T + 2, 36, 7)
    c.restore()
  }
  c.globalAlpha = old
}
const made = new Map()
export function thing(c, name, u, v, n = 0) {
  const key = name + n, [size, paint] = THINGS[name]
  if (!made.has(key)) { const p = new Pix(...size); paint(p, n); p.edge().shadow(0, 0, Math.min(size[2], size[0] - size[2]) - 3, 3); made.set(key, canvasOf(p)) }
  c.drawImage(made.get(key), Math.round(u - size[2]), Math.round(v - size[3]))
}
export function furniture(c, objects, view) {
  for (const [name, i, j, n] of STANDS) {
    const u = i * T + 12, v = j * T + 21
    if (u > view.x - 90 && u < view.x + view.w + 90) objects.push([v, () => thing(c, name, u, v, n)])
  }
}
// Names over the doors, written on the screen itself so that they stay sharp.
export function plates(c, names) {
  c.save(); c.font = 'bold 9px "PingFang SC","Microsoft YaHei",system-ui'; c.textAlign = 'center'; c.textBaseline = 'middle'
  for (const [i, text] of names) {
    const x = i * T + 12, y = 6 * T - 7, w = Math.max(38, c.measureText(text).width + 12)
    c.fillStyle = '#2b2033'; c.fillRect(x - w / 2 - 1, y - 8, w + 2, 16); c.fillStyle = '#a77f55'; c.fillRect(x - w / 2, y - 7, w, 14); c.fillStyle = '#fbf0cf'; c.fillRect(x - w / 2 + 1.5, y - 5.5, w - 3, 11)
    c.fillStyle = '#4a2f30'; c.fillText(text, x, y + .5)
  }
  c.restore()
}
