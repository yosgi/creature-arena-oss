// The two rooms on North Wind Mountain, one on each side of the gorge: old Mubo's workshop, and the house of Tang and her
// mother Arong. Plans, furniture and texts: server/world/rooms/north_wind.py; who is in them: server/stories/north_folk.py.
import { K, hash3 } from '../maps/pix.js'
import { WOOD, CREAM } from './pieces.js'
import { fire, steam } from './alive.js'

const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
const PINE = '#d9b07a', DARK = '#6b4a36', RED = '#c9503f', BLUE = '#4d86c4', YELLOW = '#e0b24a', STEEL = '#aab6c0', WOOL = '#f0e6d4'

// ---- The workshop ----
// The bridge once more, two spans long: posts, fifteen boards, a rope on both sides and two tiny people in the middle.
function model(p) {
  p.plank(-24, -11, 48, 8, WOOD, 4); p.fill(-24, -4, 48, 2, WOOD, 1); for (const x of [-21, 18]) p.post(x, -5, 4, 6, WOOD)
  const sag = i => Math.sin(i / 14 * Math.PI) * 4
  for (const x of [-22, 20]) p.post(x, -28, 3, 17, DARK)
  range(15, i => p.fill(-20 + i * 2.8, -19 + sag(i), 2, 6, PINE, i % 2 ? 4 : 3))
  for (const lift of [0, 5]) range(40, i => p.set(-20 + i, -25 + lift + sag(i / 39 * 14), K('#c9a468')[lift ? 2 : 4]))
  for (const [x, hex] of [[-3, '#6f8a5a'], [2, RED]]) { p.fill(x, -21, 3, 4, hex, 4); p.fill(x, -23, 3, 2, '#f1c9a0', 4) }
  p.edge().shadow(0, 0, 26, 4)
}
function shavings(p) {
  range(26, n => { const x = (hash3(n, 1, 3) - .5) * 24, y = -hash3(n, 2, 3) * 12 * (1 - Math.abs(x) / 15), hex = n % 3 ? PINE : '#c9764a'; p.ball(x, y - 2, 3, 2.2, hex); p.set(x, y - 2, K(hex)[1]); p.set(x + 1, y - 2, K(hex)[1]) })
  p.edge(.6).shadow(0, 0, 14, 3)
}
function tools(p) {
  // The board on the wall; the smallest saw has a red grip.
  p.plank(-24, -50, 48, 32, DARK, 4)
  const saw = (x, y, long, hex) => { range(long, i => range(5, j => { if (j < 5 - i * 3 / long) p.set(x + i, y + j, K(STEEL)[j === 0 ? 5 : i % 2 && j > 3 - i * 3 / long ? 2 : 4]) })); p.fill(x - 5, y - 1, 6, 6, hex, 4); p.fill(x - 3, y + 1, 2, 2, DARK, 2) }
  saw(-15, -46, 32, WOOD); saw(-15, -37, 22, WOOD); saw(-15, -29, 11, RED)
  range(4, n => { const x = 4 + n * 5; p.fill(x, -30 + n, 2, 6 - n, STEEL, 5); p.fill(x, -25, 2, 4, WOOD, 4) }); p.plank(11, -38, 11, 5, PINE, 4); p.fill(14, -41, 3, 3, WOOD, 3)
  p.plank(-24, -13, 48, 8, WOOD, 4); p.fill(-24, -6, 48, 2, WOOD, 1); for (const x of [-22, 18]) p.post(x, -5, 4, 5, WOOD); p.ball(-9, -14, 5, 3, PINE); p.edge().shadow(0, 0, 25, 4)
}
const bed = (quilt, dog) => p => {
  p.plank(-13, -45, 26, 11, WOOD, 3); p.fill(-12, -36, 24, 34, WOOL, 4); p.ball(0, -31, 8, 5, WOOL)
  range(24, i => range(24, j => p.set(-12 + i, -26 + j, K(quilt)[j < 2 ? 5 : (i >> 2) + (j >> 2) & 1 ? 3 : 4]))); p.plank(-13, -6, 26, 7, WOOD, 4)
  if (dog) { p.ball(8, -31, 4, 3, PINE); p.ball(10, -35, 3, 2.6, PINE); p.set(8, -38, K(DARK)[3]); p.set(11, -38, K(DARK)[3]); p.set(11, -35, K(DARK)[1]) }
  p.edge().shadow(0, 0, 14, 3)
}
// A carved animal for every year: ears, back and tail differ.
function carved(p, x, y, n) {
  const hex = [PINE, '#c98f5a', '#b87850', '#e0c08a'][n % 4], h = 4 + n % 3
  p.ball(x, y - h, 4, h - 1, hex); p.ball(x + 3, y - h - 3, 2.6, 2.4, hex); p.fill(x - 3, y - 2, 2, 2, hex, 2); p.fill(x + 2, y - 2, 2, 2, hex, 2)
  if (n % 3 === 0) { p.fill(x + 2, y - h - 7, 1, 3, hex, 4); p.fill(x + 4, y - h - 7, 1, 3, hex, 4) } else if (n % 3 === 1) p.line(x - 4, y - h, x - 6, y - h - 4, hex, 4); else p.fill(x + 1, y - h - 6, 5, 1, hex, 5)
}

// ---- The house ----
function wool(p) { range(12, j => { for (let i = -11; i <= 11; i++) p.set(i, -j, K('#b98a56')[(i + j) % 4 < 2 ? 4 : 2]) }); for (const [x, y, hex] of [[-6, -13, RED], [2, -15, BLUE], [7, -12, YELLOW], [-1, -12, WOOL]]) { p.ball(x, y, 4.6, 4.2, hex); p.line(x - 3, y - 1, x + 2, y + 2, hex, 2) } p.edge().shadow(0, 0, 13, 3) }
// The long scarf hangs from a chair and lies in folds on the floor.
function scarf(p) {
  for (const x of [-8, 6]) p.post(x, -30, 3, 30, WOOD); p.plank(-8, -30, 17, 4, WOOD, 4); p.plank(-9, -14, 19, 5, WOOD, 4)
  range(30, j => range(12, i => p.set(-6 + i, -31 + j, K((j >> 2) % 3 === 2 ? WOOL : RED)[i % 3 ? 4 : 3]))); range(3, n => { p.ball(3 + n * 2, -1 - n * 3, 10 - n * 2, 2.6, n % 2 ? WOOL : RED) }); p.line(-9, -35, 6, -29, WOOL, 5); p.line(-4, -37, 8, -28, WOOL, 4)
  p.edge().shadow(2, 0, 13, 3)
}
// Four chairs; the tall one has waited for a year.
function dinner(p) {
  p.post(-24, -34, 3, 34, DARK); p.post(-15, -34, 3, 34, DARK); p.plank(-25, -35, 14, 4, DARK, 5); p.plank(-24, -25, 12, 3, DARK, 4); p.ball(-18, -13, 7, 3, BLUE)
  for (const x of [15, 22]) p.post(x, -24, 2, 24, WOOD); p.plank(14, -25, 11, 3, WOOD, 4)
  p.plank(-13, -17, 28, 10, WOOD, 4); p.fill(-13, -8, 28, 3, WOOD, 2); for (const x of [-11, 10]) p.post(x, -6, 4, 6, WOOD)
  range(10, i => p.fill(-4 + i, -17, 1, 11 - (i % 3 === 2 ? 1 : 0), i % 4 < 2 ? RED : CREAM, 4)); for (const x of [-9, 11]) { p.ball(x, -14, 3.4, 2, '#8fb0c0'); p.ball(x, -15, 2.4, 1, WOOL) }
  p.edge().shadow(0, 0, 25, 4)
}
const boards = { mat: 'planks', hex: '#c3935f', step: 8 }
export const ROOMS = {
  'room.north_shed': {
    wall: { mat: 'planks', hex: '#b5835a', step: 9, high: 62, rail: DARK, beam: DARK, posts: [84, 178] }, floor: boards, cap: '#8a6448', sill: WOOD,
    windows: [{ x: 118, y: 20, w: 28, h: 24, view: 'sky', bars: [1, 1], frame: DARK, cloth: RED, reach: 60 }],
    things: [
      { kind: model, x: 144, y: 142, of: 0, o: { size: [60, 44, 30, 36], key: 'nw-model' } }, { kind: shavings, x: 36, y: 166, of: 1, o: { size: [36, 28, 18, 22], key: 'nw-shave' } },
      { kind: tools, x: 192, y: 94, of: 2, o: { size: [60, 64, 30, 56], key: 'nw-tools' } }, { kind: bed('#6f8a5a'), x: 228, y: 166, of: 3, o: { size: [36, 60, 18, 52], key: 'nw-bed-m' } },
      { kind: 'stove', x: 36, y: 118, of: 4, o: { pipe: 96, hex: '#5b6470', kettle: RED } },
      { kind: 'rug', x: 104, y: 150, flat: true, o: { w: 56, h: 26, hex: '#7a8f6a', trim: WOOL, round: true } },
    ],
    decor(p) {
      for (const [x, y] of [[62, 32], [62, 52]]) { p.plank(x - 34, y, 48, 3, DARK, 5); range(5, n => carved(p, x - 27 + n * 9, y, n + y)) }
      range(24, n => { const x = 40 + hash3(n, 1, 9) * 150, y = 100 + hash3(n, 2, 9) * 60; p.set(x, y, K(PINE)[5]); p.set(x + 1, y - 1, K(PINE)[4]) })
    },
    lamps: [{ x: 120, y: 120, r: 116, color: [255, 206, 130], always: .3 }, { x: 36, y: 112, r: 88, color: [255, 160, 84], always: .5, flicker: true }, { x: 192, y: 86, r: 58, color: [255, 216, 150] }],
    live(E) { fire(E, 36, 104, 9, 7, 118.2); steam(E, 32, 80, { y: 119 }) },
  },
  'room.north_home': {
    wall: { mat: 'planks', hex: '#c9a07a', step: 9, high: 62, low: { mat: 'planks', hex: '#7f9cc4', h: 16, step: 6 }, rail: WOOL, beam: DARK, posts: [100] }, floor: boards, cap: '#8fa9c4', sill: WOOL,
    windows: [{ x: 118, y: 20, w: 28, h: 24, view: 'sky', bars: [1, 1], frame: WOOL, cloth: BLUE, reach: 60 }],
    things: [
      { kind: wool, x: 60, y: 142, of: 0, o: { size: [34, 34, 17, 26], key: 'nw-wool' } }, { kind: scarf, x: 84, y: 94, of: 1, o: { size: [44, 50, 20, 42], key: 'nw-scarf' } },
      { kind: bed(YELLOW, true), x: 228, y: 142, of: 2, o: { size: [36, 60, 18, 52], key: 'nw-bed-t' } }, { kind: 'stove', x: 36, y: 94, of: 3, o: { pipe: 82, hex: '#8a5a4a', kettle: '#5f7f8a' } },
      { kind: dinner, x: 144, y: 166, of: 4, o: { size: [60, 48, 30, 42], key: 'nw-dinner' } },
      { kind: 'rug', x: 144, y: 122, flat: true, o: { w: 62, h: 28, hex: RED, trim: WOOL, round: true } },
    ],
    decor(p) {
      // Drawings of snowmen, one for each day without a bridge, and paper grandfather on the sill.
      range(6, n => { const x = 162 + n % 3 * 17, y = 20 + (n > 2) * 18; p.fill(x, y, 13, 14, WOOL, 5); p.ball(x + 6, y + 9, 3.4, 3, '#a9c4de'); p.ball(x + 6, y + 5, 2.4, 2.2, '#a9c4de'); p.fill(x + 4, y + 7, 5, 1, [RED, BLUE, YELLOW][n % 3], 4) })
      p.fill(136, 36, 5, 7, '#6f8a5a', 4); p.fill(136, 32, 5, 4, '#f1c9a0', 4); p.fill(135, 30, 7, 2, RED, 4)
    },
    lamps: [{ x: 134, y: 120, r: 120, color: [255, 212, 140], always: .4 }, { x: 36, y: 92, r: 88, color: [255, 160, 84], always: .5, flicker: true }, { x: 226, y: 110, r: 60, color: [255, 220, 150] }],
    live(E) { fire(E, 36, 80, 9, 7, 94.2); steam(E, 32, 56, { y: 95, n: 6 }) },
  },
}
