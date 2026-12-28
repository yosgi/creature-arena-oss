// The cabin at the halt of the misty woods. Plan, furniture and texts: server/world/rooms/fog_woods.py.
import { K, hash3 } from '../maps/pix.js'
import { board, jar, WOOD, DARK, CREAM, GOLD, IRON, LEAF } from './pieces.js'
import { fire, steam } from './alive.js'

const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
const PALE = '#c9a87c', OLD = '#8a6a50', WOOL = '#d8cdb8', DEW = '#8fc3c9', CLOTH = ['#b4604a', '#6f8f86', '#c79a4c']

// The lamp on its stand below the window, turned to the wood.
function lamp(p) {
  board(p, -9, -20, 18, 20, OLD, { v: 3, step: 6, along: false }); p.plank(-11, -23, 22, 4, PALE, 4); p.fill(-7, -14, 14, 1, OLD, 1); p.ball(0, -10, 1.4, 1.4, GOLD)
  p.fill(-5, -26, 10, 3, IRON, 3); p.fill(-4, -37, 8, 11, '#ffe2a0', 4); p.fill(-1, -34, 3, 7, '#fff6d8', 5); p.fill(-5, -37, 1, 11, IRON, 4); p.fill(4, -37, 1, 11, IRON, 2)
  p.poly([[-7, -37], [7, -37], [3, -42], [-3, -42]], IRON, 3); p.line(-3, -43, 0, -46, IRON, 4); p.line(0, -46, 3, -43, IRON, 2); p.edge().shadow(1, 0, 13, 4)
}
// Two shelves of jars; every one has its paper label.
function jars(p) {
  board(p, -23, -48, 46, 48, DARK, { v: 1, step: 8, along: false }); for (const x of [-24, 22]) p.fill(x, -50, 3, 50, OLD, x < 0 ? 4 : 2)
  range(3, r => { const y = -34 + r * 16; p.plank(-24, y, 49, 3, OLD, 4); range(r === 2 ? 3 : 4, k => { const x = -17 + k * (r === 2 ? 17 : 11.5), hue = [DEW, '#a8705a', DEW, '#8d7a86'][(k + r) % 4]; jar(p, x, y, hue, 9 + (k + r) % 2, 8); p.fill(x - 2, y - 6, 4, 3, CREAM, 4) }) })
  p.edge().shadow(1, 0, 26, 4)
}
// An old mat of felt with a hollow slept into it, and a shallow bowl.
function mat(p) {
  p.ball(-4, -7, 17, 8, OLD, { flat: .5 }); p.ball(-4, -8, 14, 6, WOOL, { flat: .5, noise: .5 }); p.ball(-3, -7, 8, 3, '#b3a48c', { flat: .6 })
  range(9, k => p.set(-14 + hash3(k, 2, 3) * 20, -11 + hash3(k, 3, 3) * 8, K(['#e8e4da', '#8a6f52', '#5b5f73'][k % 3])[4]))
  p.ball(16, -3, 6, 3.4, '#8d7a86'); p.ball(16, -4.6, 4.6, 1.5, DEW, { flat: 1, lo: 4 }); p.edge().shadow(2, 0, 22, 5)
}
// A long bench with three folded blankets.
function bench(p) {
  for (const x of [-22, 18]) p.post(x, -10, 4, 10, DARK, .2)
  p.plank(-25, -14, 50, 5, PALE, 4); p.plank(-25, -28, 50, 4, PALE, 3); for (const x of [-23, 0, 20]) p.fill(x, -25, 3, 11, OLD, 3)
  range(3, k => { const x = -21 + k * 14, w = 12 - k; for (let j = 0; j < 3; j++) { p.fill(x, -17 - j * 3, w, 3, CLOTH[k], j === 2 ? 5 : 3); p.fill(x, -15 - j * 3, w, 1, CLOTH[k], 1) } })
  p.ball(11, -21, 1.8, 1.2, LEAF); p.edge().shadow(1, 0, 27, 4)
}

export const ROOMS = {
  'room.fog_halt': {
    wall: { mat: 'planks', hex: '#a5805e', step: 11, high: 62, low: { mat: 'stone', hex: '#8f978f', h: 12 }, rail: '#7a5a44', beam: '#6a4c3a', posts: [84, 204] },
    floor: { mat: 'boards', hex: '#a87c56' }, cap: '#5d7f70', sill: '#8f978f',
    windows: [{ x: 162, y: 20, w: 34, h: 28, view: 'wood', bars: [2, 2], frame: '#c9a87c', reach: 66 }],
    things: [
      { kind: 'stove', x: 60, y: 94, of: 0, o: { pipe: 82, hex: '#58616b', kettle: '#6f8f86' } },
      { kind: lamp, x: 180, y: 95, of: 1, o: { size: [36, 62, 18, 54], key: 'fog-lamp' } },
      { kind: jars, x: 216, y: 95, of: 2, o: { size: [60, 66, 30, 58], key: 'fog-jars' } },
      { kind: mat, x: 202, y: 166, of: 3, o: { size: [56, 34, 26, 26], key: 'fog-mat' } },
      { kind: bench, x: 48, y: 166, of: 4, o: { size: [64, 48, 32, 40], key: 'fog-bench' } },
      { kind: 'logs', x: 28, y: 94, o: { w: 16, rows: 3 } },
      { kind: 'stool', x: 84, y: 112, o: { seat: '#6f8f86' } },
      { kind: 'rug', x: 132, y: 156, flat: true, o: { w: 66, h: 34, hex: '#5f8276', trim: '#dccfb2', round: true } },
      { kind: 'hanging', x: 118, y: 172, up: 102, o: { hex: '#5d7f70' } },
    ],
    decor(p) {
      // The book of the halt on its shelf, and the board with the times of the little train.
      p.plank(118, 54, 30, 3, OLD, 4); p.fill(121, 57, 2, 5, OLD, 2); p.fill(143, 57, 2, 5, OLD, 2)
      p.fill(122, 46, 11, 8, '#f3e8cf', 4); p.fill(133, 46, 11, 8, '#f3e8cf', 5); p.fill(132, 46, 2, 8, '#f3e8cf', 2); range(3, n => { p.fill(124, 48 + n * 2, 7, 1, '#9a8c78', 3); p.fill(135, 48 + n * 2, 6 - n, 1, '#9a8c78', 3) })
      p.plank(112, 20, 40, 18, '#4d6f64', 3); range(3, n => { p.fill(117, 24 + n * 4, 16, 1, CREAM, 4); p.fill(139, 24 + n * 4, 7, 1, n === 1 ? GOLD : CREAM, 4) }); p.edge()
      // Hooks at the height of a knee, with small towels for wet paws; a broom.
      p.plank(208, 28, 1, 1, OLD, 3)
      p.plank(88, 52, 24, 3, OLD, 4); range(3, n => { const x = 91 + n * 8; p.fill(x, 54, 1, 3, IRON, 4); p.fill(x - 2, 56, 5, 10 - n % 2 * 2, CLOTH[n], 4); p.fill(x + 2, 56, 1, 10 - n % 2 * 2, CLOTH[n], 2) })
      p.line(154, 40, 152, 66, PALE, 4, 2); p.poly([[148, 64], [156, 64], [158, 72], [146, 72]], '#c9a04c', (x) => x % 3 ? 3 : 1)
    },
    lamps: [{ x: 118, y: 140, r: 118 }, { x: 180, y: 66, r: 96, color: [255, 214, 140], always: .55 }, { x: 60, y: 96, r: 92, color: [255, 172, 92], always: .5, flicker: true }],
    live(E) { fire(E, 60, 80, 9, 7, 94.2); steam(E, 66, 54, { y: 95 }) },
  },
}
