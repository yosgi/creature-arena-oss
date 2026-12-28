// The hall of the central station of Maple Town: a glass arch with the big clock over the way to the trains,
// brick and green tiles below, brass lamps. Plan, furniture and texts: server/world/rooms/maple_bridge.py.
import { K, board, hash3, range, WOOD, DARK, IRON, CREAM, GOLD, RED, LEAF } from './pieces.js'
import { hall } from '../maps/maple_state.js'

const BRICK = '#b5674f', TILE = '#4f7f78', SAND = '#ead3aa', NAVY = '#46586e', OAK = '#a9764a', MAPLE = '#d8662c'

// The ticket window: a counter with brass bars, a scale for luggage and the row of punches.
function tickets(p) {
  p.fill(-34, -52, 68, 40, '#5a3f34', 2); range(3, k => p.fill(-31 + k * 22, -49, 19, 26, '#e0a860', k === 1 ? 4 : 3)); p.fill(-34, -56, 68, 5, OAK, 5); p.fill(-34, -52, 68, 1, OAK, 1)
  range(20, k => { if (k % 7 !== 6) p.fill(-30 + k * 3, -49, 1, 26, GOLD, k % 2 ? 4 : 3) }); p.fill(-31, -36, 63, 1, GOLD, 4)
  range(6, k => { p.line(-26 + k * 5, -47, -26 + k * 5, -44, IRON, 1); p.fill(-27 + k * 5, -44, 3, k === 5 ? 2 : 4, IRON, 4) })
  board(p, -37, -24, 74, 9, OAK, { v: 4, step: 5 }); p.fill(-35, -15, 70, 15, '#7c4f34', 3); range(4, k => { p.fill(-33 + k * 17, -13, 15, 11, OAK, 3); p.fill(-33 + k * 17, -13, 15, 1, OAK, 5); p.fill(-33 + k * 17, -3, 15, 1, OAK, 1) })
  p.fill(-8, -23, 16, 4, '#d8c08a', 4); p.fill(-6, -22, 7, 2, CREAM, 5); p.ball(26, -25, 5, 3, GOLD); p.ball(26, -28, 1.5, 1.5, GOLD); range(3, k => p.fill(-30 + k, -26 - k, 9, 2, [CREAM, RED, '#7fb0c8'][k], 4)); p.edge().shadow(0, 0, 38, 4)
}
// The route map on its stand: a loop like a maple leaf, and the dashed line that leaves the sheet.
const LOOP = [[0, -45], [4, -38], [10, -40], [9, -34], [16, -31], [9, -27], [10, -21], [3, -23], [0, -15], [-3, -23], [-10, -21], [-9, -27], [-16, -31], [-9, -34], [-10, -40], [-4, -38]]
function map(p) {
  for (const x of [-19, 17]) p.post(x, -12, 3, 13, OAK, .1); p.fill(-24, -54, 48, 43, OAK, 3); p.fill(-24, -54, 48, 2, OAK, 5); p.fill(-24, -13, 48, 2, OAK, 1); p.fill(-21, -51, 42, 37, '#2f5560', 2)
  range(30, k => p.set(-20 + hash3(k, 1, 4) * 40, -50 + hash3(k, 2, 4) * 35, K('#4f8088')[4]))
  LOOP.forEach(([x, y], n) => { const [a, b] = LOOP[(n + 1) % LOOP.length]; p.line(x, y, a, b, GOLD, 4, 2) })
  range(4, k => p.fill(9 + k * 2, -43 - k * 3, 2, 2, CREAM, 5)); for (const [x, y, c] of [[0, -45, RED], [16, -31, '#57b79c'], [0, -15, GOLD], [-16, -31, '#b79cf0']]) { p.ball(x, y, 2.6, 2.6, c); p.set(x - 1, y - 1, K(CREAM)[5]) }
  p.edge().shadow(0, 0, 25, 4)
}
// The model railway: hills, a lake, a tower like the one outside. Its train runs (live).
function model(p) {
  p.fill(-24, -19, 48, 20, '#7c4f34', 3); range(3, k => { p.fill(-22 + k * 15, -14, 13, 13, OAK, 3); p.fill(-22 + k * 15, -14, 13, 1, OAK, 5); p.fill(-17 + k * 15, -9, 3, 2, GOLD, 5) }); p.fill(-26, -44, 52, 27, OAK, 3); p.fill(-26, -44, 52, 1, OAK, 5); p.fill(-26, -18, 52, 2, OAK, 1)
  for (let y = -42; y < -19; y++) for (let x = -24; x < 24; x++) p.set(x, y, K('#86b060')[hash3(x >> 1, y >> 1, 3) < .2 ? 3 : 4]); for (let k = 0; k < 90; k++) { const a = k / 90 * 6.283; p.fill(Math.cos(a) * 18, -31 + Math.sin(a) * 8, 2, 1, k % 3 ? '#8d7f74' : '#5a3f34', 3) }
  p.ball(4, -31, 7, 3.4, '#5fa0b8', { flat: .8, lo: 3 }); p.fill(-9, -44, 5, 14, BRICK, 3); p.fill(-10, -46, 7, 3, TILE, 4); p.fill(-8, -42, 3, 3, CREAM, 5); for (const [x, y, c] of [[-20, -38, MAPLE], [18, -40, LEAF], [13, -23, MAPLE], [-15, -22, LEAF], [-1, -40, LEAF]]) p.ball(x, y, 3, 3.4, c)
  p.edge().shadow(0, 0, 28, 4)
}
// A long bench with cast-iron ends; the words are carved into the back.
function bench(p, { cloth } = {}) {
  p.fill(-44, -27, 88, 13, OAK, 3); p.fill(-44, -27, 88, 1, OAK, 5); range(10, k => p.fill(-40 + k * 9, -25, 1, 10, OAK, 2)); range(7, k => p.fill(-13 + k * 4, -22, 2, 3, '#6a4630', 1)); board(p, -45, -15, 90, 9, OAK, { v: 4, step: 4 }); if (cloth) { p.fill(-30, -14, 24, 6, cloth, 4); p.fill(-30, -14, 24, 1, cloth, 5); p.fill(8, -14, 24, 6, cloth, 4); p.fill(8, -14, 24, 1, cloth, 5) }
  for (const x of [-47, 44]) { p.fill(x, -29, 4, 30, NAVY, 3); p.fill(x, -29, 1, 30, NAVY, 5); p.ball(x + 1.5, -29, 2.6, 2.4, NAVY) } p.fill(-43, -6, 86, 3, OAK, 1); p.edge().shadow(0, 0, 48, 4)
}
function luggage(p) {
  const box = (x, y, w, h, c, strap = GOLD) => { p.fill(x, y - h, w, h, c, 3); p.fill(x, y - h, w, 2, c, 5); p.fill(x, y - 1, w, 1, c, 1); p.fill(x + w - 2, y - h, 2, h, c, 1); for (const u of [x + 4, x + w - 6]) p.fill(u, y - h, 2, h, strap, 3); p.fill(x + w / 2 - 3, y - h - 2, 6, 2, DARK, 2) }
  box(-23, 0, 28, 17, '#5f86a2'); box(7, 0, 17, 13, '#9a5a3c'); box(-19, -19, 21, 12, '#c0843f', DARK); range(6, k => p.fill(-16 + k * 3, -29 + (k % 3) * 3, 3, 3, [RED, CREAM, TILE, '#e58fa8', '#7fb0c8', GOLD][k], 4)); p.ball(15, -17, 5, 4, '#c25a44'); p.edge().shadow(0, 0, 26, 4)
}
function lost(p) {
  p.fill(-23, -42, 46, 42, '#5a3f34', 2); p.fill(-25, -45, 50, 4, OAK, 5); for (const x of [-25, 22]) p.post(x, -42, 3, 42, OAK, .1); for (const y of [-28, -14, -2]) { p.fill(-22, y, 44, 2, OAK, 4); p.fill(-22, y + 2, 44, 1, DARK, 0) }
  p.ball(-14, -31, 3, 3, RED); p.fill(-17, -34, 2, 4, RED, 4); for (const [x, c] of [[-3, '#4f7fa0'], [2, GOLD], [7, '#b5517a']]) p.line(x, -29, x + 2, -40, c, 3, 2); p.ball(16, -31, 4, 2, '#d9a050'); p.line(16, -33, 18, -38, IRON, 4); p.fill(17, -40, 5, 4, CREAM, 5)
  p.fill(-18, -22, 10, 8, '#7fa07c', 3); p.fill(-4, -20, 9, 6, '#c0843f', 3); p.ball(14, -17, 4, 3, '#b79cf0'); p.fill(-17, -9, 13, 7, '#5f86a2', 3); p.ball(8, -5, 4, 3, CREAM); p.edge().shadow(0, 0, 26, 4)
}
const things = [
  { kind: tickets, x: 60, y: 95, of: 0, o: { size: [80, 66, 40, 60] } },
  { kind: map, x: 120, y: 95, of: 1, o: { size: [56, 64, 28, 58] } },
  { kind: model, x: 312, y: 119, of: 2, o: { size: [60, 56, 30, 50] } },
  { kind: bench, x: 96, y: 167, of: 3, o: { size: [100, 42, 50, 35], cloth: '#b5483c' } },
  { kind: bench, x: 312, y: 167, of: 4, o: { size: [100, 42, 50, 35], cloth: '#4f7f8f' } },
  { kind: luggage, x: 48, y: 215, of: 5, o: { size: [56, 42, 28, 36] } },
  { kind: lost, x: 360, y: 215, of: 6, o: { size: [58, 54, 29, 48] } },
]
const CLOCK = [204, 34]
// Half the outline of a maple leaf, from the tip down to the stalk; the other half is its mirror.
const HALF = [[0, -46], [7, -31], [15, -35], [14, -17], [27, -28], [30, -20], [43, -19], [36, -8], [41, -2], [24, 9], [27, 16], [9, 14], [2.4, 15], [2.4, 34]]
const EDGE = [...HALF, ...HALF.slice(1).reverse().map(([x, y]) => [-x, y])]
function inLeaf(x, y) {
  let odd = false
  EDGE.forEach(([a, b], n) => { const [i, j] = EDGE[(n + 1) % EDGE.length]; if (b > y !== j > y && x < a + (y - b) / (j - b) * (i - a)) odd = !odd })
  return odd
}
export const ROOMS = {
  'room.maple_station': {
    wall: { mat: 'brick', hex: BRICK, high: 72, low: { mat: 'tiles', hex: TILE, h: 24 }, rail: SAND, beam: NAVY, posts: [28, 146, 254, 372] },
    floor: { mat: 'tiles', hex: '#e8d6b4', size: 16 }, cap: '#5a4640', sill: SAND,
    windows: [{ x: 160, y: 6, w: 88, h: 52, shape: 'arch', view: 'street', bars: [7, 2], frame: NAVY, reach: 96 }, { x: 346, y: 14, w: 20, h: 32, shape: 'arch', view: 'street', bars: [1, 2], frame: SAND, reach: 60 }],
    things,
    decor(p, { floor, W }) {
      // A maple leaf in the paving, with the four directions of the trains.
      const cx = 204, cy = 168
      for (let y = 112; y < 226; y++) for (let x = 100; x < 308; x++) {
        if (!floor[y * W + x]) continue
        const u = (x - cx) / 1.25, v = (y - cy) * 1.25, d = Math.hypot(u, v), hex = inLeaf(u, v) ? MAPLE : d > 50 && d < 53 ? '#b98a54' : d > 56 && d < 58 ? NAVY : null
        if (hex) p.set(x, y, K(hex)[hash3(x >> 2, y >> 2, 6) < .22 ? 3 : 4])
      }
      // Under the clock: the board with the fares, whose last row is empty.
      p.fill(168, 52, 72, 19, NAVY, 1); p.fill(168, 52, 72, 1, GOLD, 5); p.fill(168, 70, 72, 1, GOLD, 2); range(4, r => { p.fill(171, 54 + r * 4, 22 - (r % 2) * 5, 2, r < 3 ? CREAM : '#6d8090', 4); if (r < 3) { p.fill(205, 54 + r * 4, 11, 2, GOLD, 4); p.fill(224, 54 + r * 4, 8 + r * 2, 2, CREAM, 3) } })
      // Four frames for the drawings of the town, two on each row; the last two belong to the trainers.
      range(4, n => { const [x, y] = FRAMES[n]; p.fill(x - 14, y - 12, 28, 24, OAK, 2); p.fill(x - 14, y - 12, 28, 1, OAK, 5); p.fill(x - 12, y - 10, 24, 20, '#fbf4e2', 4) })
      // Brass arms for the lamps, and a bell on a cord by the doors.
      for (const x of [88, 330]) { p.fill(x - 1, 14, 2, 8, GOLD, 3); p.fill(x - 4, 21, 9, 3, GOLD, 4); p.ball(x, 27, 4, 4, '#ffe3a0', { flat: .7, lo: 3 }) } p.ball(154, 40, 3.4, 3.6, GOLD); p.fill(153, 44, 2, 8, RED, 3)
    },
    lamps: [{ x: 88, y: 74, r: 92, color: [255, 214, 150] }, { x: 330, y: 74, r: 92, color: [255, 214, 150] }, { x: 204, y: 150, r: 120, color: [255, 222, 170], power: .8 }],
    live(E) {
      const { t, c, minutes } = E, [x, y] = CLOCK
      E.put(-2, () => {
        E.art.oval(x, y, 14, 14, '#8a6a34'); E.art.oval(x, y, 12.4, 12.4, NAVY); E.art.oval(x, y, 11, 11, '#fbf4e2')
        range(12, k => { const a = k * Math.PI / 6; E.rect(Math.round(x + Math.cos(a) * 9 - .5), Math.round(y + Math.sin(a) * 9 - .5), 1, 1, '#3a2c34') })
        for (const [a, r, w] of [[minutes / 720, 5.4, 2], [minutes / 60, 8.6, 1.2]]) E.art.line(x, y, x + Math.sin(a * 6.283) * r, y - Math.cos(a * 6.283) * r, '#3a2c34', w)
        FRAMES.forEach(([u, v], n) => { const d = n < 2 ? { seed: n * 31 + 7 } : hall.drawings[n - 2]; if (d && hall.paint) { c.save(); hall.paint(E.art, c, u - 1, v + 7, d); c.restore() } })
      })
      // The clerk behind the brass bars.
      E.put(95.1, () => {
        c.save(); c.beginPath(); c.rect(29, 46, 63, 26); c.clip(); E.art.hero(E.art.dressed(2, 'maple_wood_guard'), 50, 84, 0, null, .95); c.restore()
        range(20, k => { if (k % 7 !== 6) E.rect(30 + k * 3, 46, 1, 26, k % 2 ? '#e8b54a' : '#b98a34') })
      })
      // The small train: an engine and two carriages, faster for a moment after somebody pushed it.
      E.put(119.1, () => {
        const push = E.since(2), a = t * .55 + (push < 3 ? (1 - (1 - push / 3) ** 2) * 6.283 : 0)
        const cars = [0, 1, 2].map(k => { const q = a - k * .36; return [312 + Math.cos(q) * 18, 88 + Math.sin(q) * 8, k] }).sort((p, q) => p[1] - q[1])
        for (const [u, v, k] of cars) { E.rect(Math.round(u) - 3, Math.round(v) - 5, 7, 5, '#3a2c34'); E.rect(Math.round(u) - 2, Math.round(v) - 4, 5, 3, ['#d2483f', '#e2b03c', '#5f8fae'][k]) }
      })
    },
  },
}
const FRAMES = [[275, 27], [307, 30], [275, 54], [307, 57]]
