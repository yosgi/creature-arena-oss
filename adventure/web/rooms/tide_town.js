// How the houses of Tide Town look inside. Plans, furniture and texts: server/world/rooms/tide_town.py.
import { K, clamp, board, bricks, loaf, range, BRASS, CREAM, RED, GOLD, WOOD, DARK, TAN, IRON, BLUE, BRICK } from './pieces.js'
import { fire, steam, cat } from './alive.js'

const TEAL = '#3f8f92'
const inTower = (x, y) => Math.abs((x - 132) / 115) ** 2.5 + Math.abs((y - 146) / 79) ** 2.5 < 1

export const ROOMS = {
  'room.bakery': {
    wall: { mat: 'plaster', hex: '#f0dcb4', low: { mat: 'planks', hex: '#c58a4e', h: 17, step: 9 }, beam: '#8a5638', posts: [66, 132] },
    walls: [[176, 312, { mat: 'tiles', hex: '#e9e4d4', beam: '#8a5638', low: { mat: 'tiles', hex: '#7fb0b4', h: 18 }, rail: '#f1e2c2' }]],
    floor: { mat: 'tiles', hex: '#cf8f62', other: '#e2b585', size: 16 }, cap: '#9a6240',
    windows: [{ x: 84, y: 46, w: 30, h: 26, view: 'street', bars: [3, 2], cloth: RED }, { x: 144, y: 46, w: 22, h: 26, view: 'street', cloth: RED }],
    things: [
      { kind: 'oven', x: 252, y: 118, of: 0 },
      { kind: 'shelf', x: 47, y: 118, of: 1, o: { w: 64, h: 48, rows: ['bread', 'bread', 'burnt'], per: 5, hex: '#a9683e' } },
      { kind: 'table', x: 228, y: 167, of: 2, o: { w: 70, deep: 15, h: 14, hex: '#c9965a', on: dough, key: 'dough' } },
      { kind: 'counter', x: 83, y: 167, of: 3, o: { w: 118, hex: '#b87848', front: '#8a5638', stripe: RED, glass: [5, 74] } },
      { kind: 'logs', x: 200, y: 95, of: 4, o: { w: 26, rows: 4 } },
      { kind: 'sack', x: 132, y: 118, of: 5, o: { mark: '#5f8fb0' } },
      { kind: 'rug', x: 132, y: 211, flat: true, o: { w: 40, h: 16, hex: '#5f8f8a' } },
      { kind: 'hanging', x: 60, y: 174, up: 78 }, { kind: 'hanging', x: 206, y: 196, up: 92, o: { hex: '#b4644a' } },
      { kind: bag, x: 118, y: 168, up: 21, o: { size: [24, 30, 12, 26] } },
    ],
    decor(p) {
      // A board with today's bread, the peel and a string of onions.
      board(p, 22, 43, 34, 20, '#3f5a52', { v: 2, step: 40 }); range(3, n => p.fill(26, 47 + n * 5, n === 1 ? 16 : 22, 1, CREAM, 4)); loaf(p, 49, 59, 9, 5); p.fill(21, 42, 36, 1, WOOD, 5); p.fill(21, 63, 36, 1, WOOD, 1)
      p.line(176, 88, 180, 38, TAN, 4, 2); p.ball(181, 34, 5, 8, TAN, { flat: .6 })
    },
    lamps: [{ x: 72, y: 128, r: 112 }, { x: 206, y: 132, r: 104 }, { x: 252, y: 104, r: 92, color: [255, 176, 96], always: .5, flicker: true }],
    live(E) {
      fire(E, 252, 103, 34, E.since(0) < 3 ? 27 : 20, 118.5)
      steam(E, 236, 40, { rise: 12, y: 119 })
      cat(E, 132, 97, { y: 118.6, of: 5, hex: '#d98f4a' })
    },
  },
  'room.lighthouse': {
    inside: inTower,
    wall: { mat: 'wash', hex: '#e8e2d4', low: { mat: 'stone', hex: '#c2584e', h: 19 }, rail: '#f3ead6', beam: '#5b6f7c', skirt: false },
    floor: { mat: 'rings', hex: '#a9a69c', cx: 132, cy: 150 }, cap: '#8d9298',
    windows: [{ x: 83, y: 24, w: 13, h: 27, shape: 'arch', view: 'sea', bars: [2, 3], reach: 54 }, { x: 123, y: 17, w: 19, h: 26, shape: 'arch', view: 'sea', bars: [2, 3], reach: 58 }],
    things: [
      { kind: 'spiral', x: 50, y: 134, of: 0, base: 143, o: { h: 96 } },
      { kind: 'lens', x: 168, y: 119, of: 1 },
      { kind: 'table', x: 72, y: 191, of: 2, o: { w: 46, h: 12, deep: 13, on: chart, key: 'chart' } },
      { kind: 'stove', x: 204, y: 119, of: 3, o: { pipe: 90, kettle: '#c9503f' } },
    ],
    decor(p) {
      rose(p, 132, 150)
      // The logbook on its shelf, the ring from the last boat.
      p.plank(116, 57, 33, 4, WOOD, 4); p.fill(116, 61, 33, 1, WOOD, 1); p.line(119, 62, 119, 66, IRON, 2); p.line(145, 62, 145, 66, IRON, 2)
      for (let i = 0; i < 22; i++) { const u = 122 + i, up = Math.abs(i - 10.5) < 1 ? 0 : 1; for (let j = 0; j < 8; j++) p.set(u, 49 + j - up, K('#fff6de')[i < 10 ? 4 : 5]); if (i % 11 > 2 && i % 11 < 9) { p.set(u, 50, K(DARK)[4]); p.set(u, 52, K(DARK)[4]) } p.set(u, 56, K(BLUE)[2]) }
      for (let y = -11; y <= 11; y++) for (let x = -11; x <= 11; x++) { const r = Math.hypot(x, y), a = Math.atan2(y, x) + 6.7; if (r > 4 && r < 11) p.set(109 + x, 37 + y, r < 5 || r > 10 ? [34, 26, 42] : K((a * 1.273 | 0) % 2 ? RED : CREAM)[y < -2 ? 5 : y > 4 ? 2 : 4]) }
    },
    lamps: [{ x: 168, y: 86, r: 104, color: [255, 232, 168] }, { x: 64, y: 176, r: 96 }, { x: 204, y: 112, r: 72, color: [255, 170, 96], always: .3, flicker: true }],
    live(E) { steam(E, 213, 80, { rise: 16, y: 120 }); rainbow(E) },
  },
}

function dough(p, y, w) {
  for (let i = -20; i < 14; i++) for (let j = -9; j < 3; j++) if (hash(i, j) < .5 - Math.hypot(i + 3, j * 2.4 + 6) / 60) p.set(i, y + j, K('#fff6e4')[5])
  p.ball(-12, y - 5, 9, 5, '#f3dfb4'); p.ball(4, y - 4, 5, 3.4, '#f3dfb4'); p.ball(14, y - 6, 4, 3, '#f3dfb4')
  p.line(8, y + 1, 26, y - 5, TAN, 4, 3); p.line(5, y + 2, 8, y + 1, DARK, 3, 2); p.line(26, y - 5, 29, y - 6, DARK, 3, 2)
}
const hash = (i, j) => Math.abs(Math.sin(i * 12.9 + j * 78.2) * 43758.5) % 1
// The paper bag for Ampharos, with its little note.
function bag(p) { for (let j = 0; j < 14; j++) for (let i = -6; i < 6; i++) if (j < 12 || (i + 6) % 4 < 2) p.set(i, -j, K('#d9b27c')[i < -3 ? 5 : i > 3 ? 2 : 4]); p.fill(-3, -9, 6, 5, CREAM, 5); p.fill(-2, -7, 3, 1, RED, 3); p.edge() }
function chart(p, y) {
  for (let i = -18; i < 17; i++) for (let j = -8; j < 2; j++) p.set(i, y + j, K(i > 2 + Math.sin(j) * 2 ? '#e8d6a6' : '#9fcfd0')[i === -18 || j === -8 ? 5 : 4])
  for (let k = 0; k < 9; k++) p.set(-14 + k * 2.6, y - 1 - Math.sin(k * .5) * 4, K(RED)[3])
  p.line(9, y - 5, 12, y - 2, RED, 3); p.line(12, y - 5, 9, y - 2, RED, 3); p.ball(20, y - 4, 3, 3, BRASS)
}
// Whoever turns the lens sends a rainbow around the wall.
function rainbow(E) {
  const age = E.since(1)
  if (age > 6) return
  E.put(-2, () => {
    const mid = 40 + age * 26
    for (let x = Math.max(30, Math.round(mid - 34)); x < Math.min(236, mid + 34); x++) {
      const foot = 146 - 79 * (1 - Math.abs((x - 132) / 115) ** 2.5) ** .4
      E.c.globalAlpha = .6 * Math.min(1, 6 - age) * (1 - Math.abs(x - mid) / 34)
      ;['#ff6a5e', '#ffb04d', '#ffe867', '#7fdc7a', '#63b8ff', '#b78bff'].forEach((hex, n) => E.rect(x, Math.round(foot - 38 + n * 3), 1, 3, hex))
    }
    E.c.globalAlpha = 1
  })
}
// The wind rose in the middle of the floor.
function rose(p, cx, cy) {
  for (let y = -21; y <= 21; y++) for (let x = -31; x <= 31; x++) {
    const a = x, b = y * 1.48, r = Math.hypot(a, b), t = Math.atan2(b, a), q = ((t / 6.2832 * 8 + 8.5) % 1) - .5, n = Math.round(t / 6.2832 * 8 + 8) % 8, long = n % 2 ? 17 : 27
    if (r > 31) continue
    if (r > 28) p.set(cx + x, cy + y, K(TEAL)[r > 30 ? 1 : 3])
    else if (Math.abs(q) * r * .78 < (1 - r / long) * 6.5 && r < long) p.set(cx + x, cy + y, K(n % 2 ? BLUE : CREAM)[q < 0 ? 5 : 2])
  }
  p.ball(cx, cy, 3, 2, GOLD)
}
