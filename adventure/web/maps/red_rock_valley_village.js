// The things in the street of the village without shadows. web/valley.js decides when they are there.
// Origin: the ground in the middle of the cell.
import { K, WOOD, DARK, CREAM, IRON, RED, STRAW, clamp, hash3 } from './pix.js'

const STONE = '#b8674e', PALE = '#d99a72', INK = '#2b1a24', GREY = '#a99a94'
function ring(p, cy, rx, ry, high, hex, seed) {   // a low round wall
  for (let x = -rx; x <= rx; x++) {
    const low = Math.round(cy + ry * Math.sqrt(1 - (x / rx) ** 2)), k = x / rx
    for (let j = 0; j < high; j++) { const row = Math.floor(j / 5), n = Math.floor((x + 60 + (row % 2) * 4) / 8), seam = (x + 60 + (row % 2) * 4) % 8 === 0 || j % 5 === 4; p.set(x, low - j, K(hash3(n, row, seed) < .3 ? PALE : hex)[clamp((k < -.4 ? 4 : k < .3 ? 3 : 2) - (seam ? 2 : 0), 0, 5)]) }
  }
}
const oval = (p, cx, cy, rx, ry, hex, v) => { for (let y = -ry; y <= ry; y++) for (let x = -rx; x <= rx; x++) if ((x / rx) ** 2 + (y / ry) ** 2 <= 1) p.set(cx + x, cy + y, K(hex)[v]) }
export const VILLAGE_PROPS = {
  // 0 with water, roof and bucket; 1 as it really is.
  rv_well: [64, 70, 32, 58, (p, v) => {
    if (v) { p.post(-16, -22, 4, 18, '#8a6a58'); p.line(-14, -22, -11, -27, '#8a6a58', 3, 2) }
    else for (const x of [-17, 14]) p.post(x, -42, 4, 38, WOOD)
    oval(p, 0, -10, 17, 7, PALE, 5); oval(p, 0, -10, 13, 5, v ? '#2c1c26' : '#3a7f96', v ? 1 : 3); if (!v) { oval(p, -2, -9, 9, 3, '#e98f5c', 3); oval(p, -4, -10, 4, 1, '#ffd59a', 5) } else { p.fill(-7, -9, 5, 1, '#6d4a40', 3); p.fill(2, -8, 6, 1, '#6d4a40', 3) }
    ring(p, -8, 17, 7, 10, STONE, 5)
    if (!v) {
      p.plank(-19, -34, 39, 4, WOOD, 4); p.line(0, -30, 0, -19, '#e8d3a0', 4); p.poly([[-26, -40], [-15, -54], [15, -54], [27, -40]], '#a94a3e', (x, y) => (y + 90) % 5 === 0 ? 1 : (x + 90) % 7 === 0 ? 2 : y < -51 ? 5 : 3); p.plank(-16, -56, 33, 3, '#a94a3e', 4)
      p.fill(-5, -19, 10, 8, WOOD, 3); p.fill(-5, -19, 10, 2, WOOD, 5); p.fill(-5, -14, 10, 1, IRON, 2)
    } else { p.poly([[15, 1], [27, -2], [28, 3], [17, 5]], '#8a6a58', 3); p.line(19, 0, 20, 4, IRON, 2); p.line(-26, 3, -18, 1, '#8a6a58', 4, 2) }
    p.edge().shadow(3, 1, 22, 6)
  }],
  rv_oven: [66, 54, 33, 42, p => {
    p.ball(0, -10, 19, 17, STONE, { noise: .25 }); p.fill(-19, -9, 39, 9, STONE, 3); for (let x = -19; x < 20; x += 9) p.fill(x, -9, 1, 9, STONE, 1); p.fill(-6, -32, 9, 8, PALE, 3); p.fill(-7, -34, 11, 3, PALE, 5)
    for (let y = -15; y <= 0; y++) for (let x = -9; x <= 9; x++) if (y > -8 || (x / 9) ** 2 + ((y + 7) / 8) ** 2 < 1) p.set(x, y, K(INK)[1]); oval(p, 0, -3, 6, 3, '#ff9a3c', 3); oval(p, 0, -2, 4, 2, '#ffd873', 4)
    p.plank(-26, 3, 53, 4, WOOD, 4); for (let k = 0; k < 5; k++) { p.ball(-20 + k * 10, 1, 4.6, 2.6, '#c5813a'); p.fill(-22 + k * 10, 0, 3, 1, '#f3cf8c', 4) }
    p.edge().shadow(3, 4, 27, 5)
  }],
  rv_rack: [62, 56, 31, 46, p => {
    for (const x of [-18, 15]) p.post(x, -34, 4, 35, WOOD); for (const y of [-30, -16]) p.plank(-22, y, 45, 3, WOOD, 4)
    for (let k = 0; k < 190; k++) { const x = -20 + hash3(k, 1, 6) * 40, y = (k % 2 ? -29 : -15) + hash3(k, 2, 6) * 3, l = 6 + hash3(k, 3, 6) * 7; p.line(x, y - 3, x + (hash3(k, 4, 6) - .5) * 3, y + l, STRAW, 1 + k % 5) }
    p.ball(-1, 1, 24, 8, STRAW, { noise: .7, half: true }); p.edge().shadow(2, 2, 24, 5)
  }],
  rv_grave: [58, 52, 29, 42, p => {
    p.ball(0, 2, 22, 6, '#9a6a4c', { noise: .4, half: true }); for (let y = -30; y < 0; y++) for (let x = -10; x <= 10; x++) { if (y < -24 && Math.hypot(x / 10, (y + 24) / 7) > 1) continue; p.set(x, y, K(GREY)[clamp((x < -6 ? 5 : x < 4 ? 3 : 2) - (hash3((x + 40) >> 1, y + 60, 3) < .12 ? 1 : 0), 1, 5)]) }
    // One word, too small to be written in full: a few strokes that read as one.
    for (const [x, y, a, b] of [[-5, -23, 1, 3], [-6, -20, 4, 1], [-6, -16, 4, 1], [-5, -19, 1, 6], [-7, -13, 5, 1], [1, -23, 1, 12], [5, -23, 1, 12], [-1, -21, 2, 1], [-1, -17, 2, 1], [6, -21, 2, 1], [6, -17, 2, 1], [6, -13, 2, 1]]) p.fill(x, y, a, b, '#51393e', 2)
    for (const [x, y] of [[-17, 2], [16, 1], [-10, 5], [9, 5], [0, 6]]) p.ball(x, y, 4, 2.6, STONE)
    p.edge().shadow(3, 3, 22, 6)
  }],
  rv_seat: [56, 30, 28, 20, p => { p.plank(-21, -13, 43, 6, WOOD, 4); p.plank(-21, -8, 43, 2, WOOD, 2); for (const x of [-17, 13]) p.post(x, -7, 5, 8, DARK); p.edge().shadow(2, 1, 22, 4) }],
  // Three rows of raked earth, crumbling at the ends, with leaves close to the ground. Origin: the upper left corner.
  rv_bed: [116, 84, 8, 6, p => {
    for (let j = 0; j < 3; j++) {
      const from = [3, -2, 5][j], to = [92, 97, 88][j], cy = 13 + j * 24 + (j === 1 ? 1 : 0)
      for (let x = from - 5; x <= to + 5; x++) {
        const end = clamp(Math.min(x - from + 5, to + 5 - x) / 11, 0, 1), half = 8 * Math.sqrt(end) + (hash3(x >> 2, j, 41) - .5) * 3.4
        for (let y = -Math.round(half); y <= half * .85; y++) {
          const k = y / Math.max(1, half), clod = hash3((x + 20) >> 1, (cy + y) >> 1, 42), comb = (x * 2 + y * 3 + 400) % 13 < 2
          if (Math.abs(k) > .72 && clod < .4) continue
          p.set(x, cy + y, K('#9c5a3e')[clamp((k < -.35 ? 4 : k < .35 ? 3 : 2) + (clod > .86 ? 1 : 0) - (comb ? 1 : 0), 1, 5)])
        }
      }
      for (let n = 0; n < 19; n++) { const x = from + hash3(n, j, 43) * (to - from), y = cy - 4 + hash3(n, j, 44) * 9; p.ball(x, y, 3 + hash3(n, j, 45) * 2, 2, n % 3 ? '#5f8a45' : '#7d9a4c', { noise: .5, half: true }) }
    }
  }],
  rv_note: [20, 16, 10, 11, p => { p.poly([[-6, -5], [5, -7], [6, 1], [-5, 2]], CREAM, 5); for (let j = 0; j < 3; j++) p.fill(-3, -4 + j * 2, 6 - j * 2, 1, '#9a7055', 2); p.ball(4, 1, 3, 2, GREY); p.edge() }],
  rv_post: [30, 60, 15, 52, p => { p.post(-2, -46, 5, 47, WOOD); p.plank(-3, -45, 14, 3, WOOD, 4); p.fill(-6, -2, 12, 4, STONE, 3); p.edge().shadow(2, 1, 8, 3) }],
  rv_lantern: [16, 24, 8, 2, p => { p.fill(0, 0, 1, 3, INK, 1); p.fill(-3, 3, 7, 2, DARK, 2); p.ball(0, 9, 5, 5, '#ff8d4a'); p.fill(-2, 6, 3, 6, '#ffd873', 4); p.fill(-3, 13, 7, 2, DARK, 2); p.fill(0, 15, 1, 4, RED, 3); p.edge() }],
  rv_mark: [30, 46, 15, 38, p => { for (let y = -30; y <= 1; y++) for (let x = -7; x <= 7; x++) if (y > -26 || Math.abs(x) < 7 - (-26 - y)) p.set(x, y, K(GREY)[clamp((x < -4 ? 5 : x < 3 ? 3 : 2) - (hash3((x + 40) >> 1, (y + 60) >> 1, 8) < .15 ? 1 : 0), 1, 5)]); p.line(0, -22, 0, -13, '#5e4b4e', 2, 2); p.line(0, -23, -4, -19, '#5e4b4e', 2, 2); p.line(0, -23, 4, -19, '#5e4b4e', 2, 2); p.edge().shadow(2, 1, 11, 3) }],
  rv_pebble: [28, 18, 14, 13, p => { p.ball(0, -3, 9, 6, STONE, { noise: .3 }); p.edge().shadow(1, 1, 10, 3) }],
}
