// How the houses of Tide Town look inside. Plans, furniture and texts: server/world/rooms/tide_town.py.
import { K, clamp, board, bricks, loaf, range, BRASS, CREAM, RED, GOLD, WOOD, DARK, TAN, IRON, BLUE, BRICK } from './pieces.js'
import { block, panels, hash3, bayer, LEAF } from './pieces.js'
import { fire, steam, cat, swim } from './alive.js'

const TEAL = '#3f8f92'
const inTower = (x, y) => Math.abs((x - 132) / 115) ** 2.5 + Math.abs((y - 146) / 79) ** 2.5 < 1

export const ROOMS = {
  'room.bakery': {
    wall: { mat: 'plaster', hex: '#f0dcb4', low: { mat: 'planks', hex: '#c58a4e', h: 17, step: 9 }, beam: '#8a5638', posts: [66, 132] },
    walls: [[0, 136, { mat: 'tiles', hex: '#e9e4d4', beam: '#8a5638', low: { mat: 'tiles', hex: '#7fb0b4', h: 18 }, rail: '#f1e2c2' }]],
    floor: { mat: 'tiles', hex: '#cf8f62', other: '#e2b585', size: 16 }, cap: '#9a6240',
    windows: [{ x: 198, y: 46, w: 30, h: 26, view: 'street', bars: [3, 2], cloth: RED }, { x: 146, y: 46, w: 22, h: 26, view: 'street', cloth: RED }],
    things: [
      { kind: 'oven', x: 60, y: 118, of: 0 },
      { kind: 'shelf', x: 265, y: 118, of: 1, o: { w: 64, h: 48, rows: ['bread', 'bread', 'burnt'], per: 5, hex: '#a9683e' } },
      { kind: 'table', x: 84, y: 167, of: 2, o: { w: 70, deep: 15, h: 14, hex: '#c9965a', on: dough, key: 'dough' } },
      { kind: 'counter', x: 229, y: 167, of: 3, o: { w: 118, hex: '#b87848', front: '#8a5638', stripe: RED, glass: [39, 74] } },
      { kind: 'logs', x: 112, y: 95, of: 4, o: { w: 26, rows: 4 } },
      { kind: 'sack', x: 180, y: 118, of: 5, o: { mark: '#5f8fb0' } },
      { kind: 'rug', x: 180, y: 211, flat: true, o: { w: 40, h: 16, hex: '#5f8f8a' } },
      { kind: 'hanging', x: 185, y: 174, up: 104 }, { kind: 'hanging', x: 106, y: 196, up: 92, o: { hex: '#b4644a' } },
      { kind: bag, x: 192, y: 168, up: 21, o: { size: [24, 30, 12, 26] } },
    ],
    decor(p) {
      // A board with today's bread, the peel and a string of onions.
      const x = 256
      board(p, x, 43, 34, 20, '#3f5a52', { v: 2, step: 40 }); range(3, n => p.fill(x + 4, 47 + n * 5, n === 1 ? 16 : 22, 1, CREAM, 4)); loaf(p, x + 27, 59, 9, 5); p.fill(x - 1, 42, 36, 1, WOOD, 5); p.fill(x - 1, 63, 36, 1, WOOD, 1)
      p.line(240, 92, 240, 60, TAN, 4, 2); p.ball(241, 54, 5, 8, TAN, { flat: .6 })
    },
    lamps: [{ x: 240, y: 128, r: 112 }, { x: 106, y: 132, r: 104 }, { x: 60, y: 104, r: 92, color: [255, 176, 96], always: .5, flicker: true }],
    live(E) {
      fire(E, 60, 103, 34, E.since(0) < 3 ? 27 : 20, 118.5)
      steam(E, 76, 40, { rise: 12, y: 119 })
      cat(E, 180, 97, { y: 118.6, of: 5, hex: '#d98f4a' })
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
      { kind: bayModel, x: 190, y: 193, of: 4, o: { size: [76, 60, 38, 50] } },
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
    moves: { 1: [30, 28, 236, 110] },
    live(E) { steam(E, 213, 80, { rise: 16, y: 120 }); rainbow(E); boats(E, 190, 193) },
  },
  // Grey boards over the water.
  'room.tackle_shop': {
    wall: { mat: 'planks', hex: '#b7a68e', step: 11, low: { mat: 'boards', hex: '#5f9a9a', h: 16, step: 8 }, rail: '#d9ccb2', beam: '#6f665e', posts: [100, 190, 285] },
    floor: { mat: 'boards', hex: '#a08c74' }, cap: '#6f6a66', sill: '#a9a59c',
    windows: [{ x: 112, y: 19, w: 26, h: 26, shape: 'round', view: 'sea', frame: GOLD, rim: 3 }, { x: 292, y: 20, w: 20, h: 24, view: 'sea', frame: '#e8e0cc' }],
    things: [
      { kind: creel, x: 132, y: 95, of: 0 },
      { kind: 'tank', x: 240, y: 95, of: 1, o: { w: 88, hex: '#6f665e' } },
      { kind: heap, x: 167, y: 95, of: 2 },
      { kind: 'counter', x: 72, y: 143, of: 3, o: { w: 96, h: 18, hex: '#b99a72', front: '#5f9a9a', glass: [5, 48], fill: 'lures' } },
      { kind: rods, x: 60, y: 93, of: 4, o: { size: [90, 86, 45, 78] } },
      { kind: tideTable, x: 109, y: 143, up: 32, o: { size: [28, 30, 14, 26] } },
      { kind: well, x: 252, y: 168, of: 5, o: { size: [90, 44, 45, 36] } },
      { kind: buckets, x: 24, y: 166, o: { size: [30, 40, 15, 34] } }, { kind: ropes, x: 298, y: 212, o: { size: [44, 30, 22, 22] } },
      { kind: 'hanging', x: 106, y: 168, up: 100, o: { hex: '#d2603f' } }, { kind: 'hanging', x: 190, y: 196, up: 116, o: { hex: '#4f8f92' } },
      { kind: 'rug', x: 204, y: 211, flat: true, o: { w: 42, h: 15, hex: '#5a7f86' } },
    ],
    decor(p) {
      // Timbers of the ship whose planks became this house, bent up to the ceiling.
      for (const [x, s] of [[104, -1], [104, 1], [194, -1], [194, 1], [289, -1]]) range(30, k => { const u = x + s * (4 + (k / 29) ** 2.4 * 22), y = 46 - k * 1.1; for (let j = 0; j < 5; j++) p.set(u, y + j, K('#6f665e')[j === 0 ? 5 : j < 3 ? 3 : 1]); p.set(u + s, y + 2, K('#6f665e')[3]) })
      netOn(p, 147, 14, 188, 60)
      for (const [x, y, hex] of [[152, 52, RED], [166, 58, GOLD], [180, 51, '#4fa3a0']]) { p.ball(x, y, 4, 4, hex); p.fill(x - 3, y, 7, 1, CREAM, 4) }
      woodFish(p, 236, 24)
    },
    lamps: [{ x: 96, y: 126, r: 108 }, { x: 200, y: 142, r: 122 }, { x: 240, y: 72, r: 50, color: [150, 226, 236], always: .25 }],
    moves: { 5: [220, 118, 285, 160] },
    live(E) { swim(E, 197, 283, 53, 77, 95, { of: 1 }); waves(E, 252, 157) },
  },
  // Under a turned boat: ribs, one brass porthole, everything a little low.
  'room.boat_home': {
    inside: (x, y) => { const u = Math.abs((x - 180) / 159), q = u < 1 ? 76 * (1 - u ** 2.2) ** .6 : 0; return Math.abs(y - 144) < q },
    wall: { mat: 'hull', hex: '#c98d5c', low: { mat: 'planks', hex: '#efe0bd', h: 13, step: 9 }, rail: '#c2503f', beam: '#8f4a38', skirt: false },
    floor: { mat: 'boards', hex: '#c9a06e' }, cap: '#a8483c', sill: '#b9ac98',
    windows: [{ x: 168, y: 15, w: 24, h: 24, shape: 'round', view: 'sea', frame: GOLD, rim: 3, reach: 66 }, { x: 106, y: 32, w: 18, h: 16, view: 'street', frame: '#efe0bd' }],
    things: [
      { kind: hammock, x: 108, y: 119, of: 0, o: { size: [96, 60, 48, 52] } },
      { kind: 'table', x: 276, y: 119, of: 1, o: { w: 68, h: 17, deep: 14, hex: '#b98a58', on: planing, key: 'planing' } },
      { kind: 'stove', x: 234, y: 94, of: 2, o: { pipe: 82, hex: '#4f5a62', kettle: '#4f8f92' } },
      { kind: 'table', x: 240, y: 190, of: 3, o: { w: 46, h: 10, deep: 14, hex: '#c98f58', on: supper, key: 'supper' } },
      { kind: 'stool', x: 206, y: 188, o: { seat: '#c2503f' } }, { kind: 'stool', x: 275, y: 184, o: { seat: '#4f8f92' } },
      { kind: shipModel, x: 84, y: 191, of: 4, o: { size: [56, 66, 28, 58] } },
      { kind: 'rug', x: 156, y: 168, flat: true, o: { w: 84, h: 44, hex: '#3f7f8c', trim: '#f1e2c2', round: true } },
      { kind: 'hanging', x: 146, y: 176, up: 96, o: { hex: '#cf9a3f' } },
    ],
    decor(p) {
      // The board with what is left of the name, and tools in a row.
      p.plank(158, 45, 44, 9, '#4f8f92', 3); p.fill(158, 45, 44, 1, '#4f8f92', 5); range(5, n => { if (n === 0 || n === 4) p.fill(162 + n * 8, 48, hash(n, 3) < .5 ? 4 : 2, 1, CREAM, 3) })
range(9, n => p.set(172 + n * 2, 50 - (n % 4 === 1 || n % 4 === 2 ? 1 : 0), K(CREAM)[5]))
      range(4, n => { const x = 252 + n * 11, y = 44 + n * 4; p.fill(x, y, 2, 9, DARK, 4); if (n % 2) p.poly([[x - 3, y + 9], [x + 5, y + 9], [x + 4, y + 17], [x - 2, y + 17]], IRON, 4); else { p.fill(x - 3, y + 9, 8, 4, IRON, 4); p.fill(x - 3, y + 12, 8, 1, IRON, 1) } })
      for (const [x, y] of [[250, 170], [262, 150], [284, 142], [296, 156], [272, 160], [240, 158]]) { p.line(x, y, x + 3, y - 2, '#f0d6a0', 5); p.set(x + 4, y, K('#f0d6a0')[4]); p.set(x, y + 1, K('#f0d6a0')[2]) }
    },
    lamps: [{ x: 160, y: 128, r: 126 }, { x: 236, y: 96, r: 74, color: [255, 170, 96], always: .35, flicker: true }, { x: 268, y: 170, r: 60 }],
    live(E) { swingBed(E, 108, 119); steam(E, 243, 55, { rise: 14, y: 95 }) },
  },
  // Salt-white boards, a slit of sky for the telescope and a glass house full of leaves.
  'room.lab': {
    wall: { mat: 'boards', hex: '#eceee2', step: 8, low: { mat: 'planks', hex: '#6fa69a', h: 17, step: 10 }, rail: '#cf9a3f', beam: '#5a7f86', posts: [100] },
    walls: [[276, 384, { mat: 'planks', hex: '#d8e8e0', step: 24, low: { mat: 'brick', hex: '#c98f6c', h: 14 }, rail: '#f3f6ec', beam: '#8fb8ac' }]],
    floor: { mat: 'tiles', hex: '#dde5db', other: '#a9c9c1', size: 16 }, floors: [[276, 90, 384, 200, { mat: 'flags', hex: '#b59a7c' }]], cap: '#5f8f8a', sill: '#c5c1b4',
    windows: [{ x: 124, y: 13, w: 40, h: 40, shape: 'arch', view: 'sky', bars: [1, 1], frame: '#cf9a3f', reach: 30, glow: .6 }, { x: 58, y: 40, w: 22, h: 24, view: 'meadow', cloth: '#6fa69a' },
      ...[284, 307, 330, 353].map(x => ({ x, y: 39, w: 18, h: 40, view: 'meadow', frame: '#e8f2ea', bars: [1, 3], sill: false, reach: 62, glow: .8 }))],
    skylights: [{ x: 290, y: 60, w: 74, h: 20, base: 118, reach: 70, bars: [3, 2], glow: .5 }],
    things: [
      { kind: 'tank', x: 47, y: 119, of: 0, o: { w: 42, h: 24, hex: '#5a7f86', water: '#6fc0c8' } },
      { kind: 'shelf', x: 229, y: 119, of: 1, o: { w: 62, h: 46, rows: ['glass', 'glass', 'books'], per: 5, hex: '#8fa89c', back: '#4f6a6c' } },
      { kind: 'table', x: 229, y: 191, of: 2, o: { w: 66, h: 15, deep: 15, hex: '#c9b48c', on: microscope, key: 'microscope' } },
      { kind: 'counter', x: 84, y: 167, of: 3, o: { w: 120, h: 18, hex: '#c9b48c', front: '#6fa69a', glass: [5, 52], fill: 'balls' } },
      { kind: notebook, x: 131, y: 168, up: 21, o: { size: [28, 20, 14, 16] } },
      { kind: telescope, x: 144, y: 94, of: 4, o: { size: [70, 90, 32, 82] } },
      { kind: 'planter', x: 324, y: 119, of: 5, o: { w: 66, hex: '#a8784a', plants: [['#5fa35a', '#f2f0e0'], ['#7fae4c', '#e58fa8'], ['#4f8f6a', GOLD]] } },
      { kind: 'plant', x: 352, y: 190, o: { h: 26, pot: '#c9775a' } }, { kind: 'plant', x: 292, y: 191, o: { h: 15, pot: '#6fa69a', leaf: '#7fae4c', flower: '#b79cf0' } },
      { kind: vine, x: 330, y: 120, up: 84, o: { size: [90, 46, 45, 10] } },
      { kind: 'hanging', x: 88, y: 190, up: 118, o: { hex: '#5a7f86' } }, { kind: 'hanging', x: 187, y: 170, up: 98, o: { hex: '#5a7f86' } },
    ],
    decor(p) {
      // The copper dome around the slit, with its ribs.
      for (let y = 12; y < 56; y++) for (let x = 100; x < 189; x++) { const u = (x - 144) / 44, v = (56 - y) / 44, d = Math.hypot(u, v); if (d > 1) continue; if (x > 120 && x < 168 && Math.hypot((x - 144) / 24, Math.min(0, y - 32) / 23) < 1 && y < 56) continue; const rib = Math.abs((Math.atan2(v, u) / Math.PI * 9 + .5) % 1 - .5) < .07; p.set(x, y, K('#5fa58f')[d > .94 ? 1 : rib ? 1 : u < -.4 ? 4 : u > .5 ? 2 : 3]) }
      p.fill(100, 56, 21, 2, '#5fa58f', 5); p.fill(168, 56, 21, 2, '#5fa58f', 5)
      // Who lives best under the apple tree: a drawn sheep.
      p.fill(22, 41, 25, 22, '#cf9a3f', 3); p.fill(22, 41, 25, 1, '#cf9a3f', 5); p.fill(24, 43, 21, 18, CREAM, 5); p.ball(34, 52, 6, 5, '#f2d86a'); p.ball(30, 48, 3, 2.4, '#fff4cc'); p.ball(36, 48, 3, 2.4, '#fff4cc'); p.ball(29, 53, 3, 3, '#5b6fa8'); p.fill(32, 57, 1, 3, DARK, 2); p.fill(37, 57, 1, 3, DARK, 2)
      // Wind and sheep: the chart of the coast, and a dial for the weather outside.
      { board(p, 196, 41, 34, 24, '#f3ead0', { v: 4, step: 40 }); range(4, n => p.line(199, 46 + n * 4, 226, 44 + n * 4 + n % 2 * 3, n % 2 ? BLUE : '#6fa69a', 3)); p.fill(195, 40, 36, 1, DARK, 2); p.fill(195, 65, 36, 1, DARK, 1) }
      roundel(p, 184, 158)
    },
    lamps: [{ x: 76, y: 150, r: 110 }, { x: 214, y: 146, r: 110 }, { x: 324, y: 130, r: 70, color: [214, 246, 190], power: .7 }],
    moves: { 4: [120, 10, 168, 56], 5: [288, 78, 360, 124] },
    live(E) { swim(E, 28, 66, 81, 103, 119, { n: 3, of: 0 }); star(E, 124, 13, 40, 40); if (E.S.night < .5) flutter(E, 324, 82, E.since(5) < 6 ? 5 : 2) },
  },
  // Plum walls, and in the back a stage with light from the roof.
  'room.photo_studio': {
    wall: { mat: 'paper', hex: '#ead7cf', low: { mat: 'planks', hex: '#8a6078', h: 19, step: 12 }, rail: '#d9b48c', beam: '#5b4a5e', posts: [100] },
    walls: [[135, 273, { mat: 'planks', hex: '#75597c', step: 14, beam: '#5b4a5e' }]],
    floor: { mat: 'boards', hex: '#a97f68' }, floors: [[144, 72, 264, 142, { mat: 'boards', hex: '#c9a184' }]], cap: '#6b4f6e', sill: '#b9a7a8',
    windows: [{ x: 160, y: 15, w: 88, h: 15, view: 'sky', bars: [5, 1], frame: '#cbb6c8', sill: false, glow: 0 }, { x: 283, y: 40, w: 24, h: 22, view: 'street', cloth: '#9a6b9c' }, { x: 104, y: 42, w: 16, h: 24, view: 'street', cloth: '#9a6b9c' }],
    skylights: [{ x: 168, y: 20, w: 72, h: 20, base: 96, reach: 52, bars: [4, 2] }],
    things: [
      { kind: darkroom, x: 60, y: 119, of: 0, o: { size: [96, 96, 48, 86] } },
      { kind: cloth, x: 204, y: 95, of: 3, o: { size: [124, 74, 62, 66] } },
      { kind: camera, x: 204, y: 167, of: 1, o: { size: [50, 66, 25, 58] } },
      { kind: 'bench', x: 276, y: 191, of: 2, o: { w: 66, hex: '#7a5468', cushion: '#d9869a', paws: true } },
      { kind: clothes, x: 288, y: 119, of: 4, o: { size: [70, 70, 35, 62] } },
      { kind: 'counter', x: 72, y: 191, of: 5, o: { w: 96, h: 18, hex: '#b98a72', front: '#7a5468', stripe: '#9a6b9c', glass: null, key: 'frames' } },
      { kind: albums, x: 66, y: 192, up: 21, o: { size: [80, 30, 40, 24] } },
      { kind: negatives, x: 108, y: 193, up: 19, o: { size: [30, 26, 15, 22] } },
      { kind: softbox, x: 157, y: 134, o: { size: [36, 80, 18, 72] } }, { kind: softbox, x: 254, y: 134, o: { size: [36, 80, 18, 72], flip: true } },
      { kind: 'rug', x: 204, y: 141, flat: true, o: { w: 62, h: 26, hex: '#b04a64', trim: '#f1d9b0', round: true } },
      { kind: 'hanging', x: 128, y: 214, up: 128, o: { hex: '#8a6078' } },
    ],
    decor(p) { for (const [x, y, n] of [[16, 60, 1], [110, 74, 3], [124, 72, 0], [280, 68, 2], [310, 64, 4]]) photo(p, x, y, n) },
    lamps: [{ x: 84, y: 164, r: 108 }, { x: 204, y: 112, r: 100, color: [255, 236, 200] }, { x: 284, y: 150, r: 66 }, { x: 60, y: 90, r: 34, color: [255, 90, 80], always: .4 }],
    moves: { 1: [188, 80, 220, 122], 3: [144, 28, 264, 98] },
    live(E) { backdrop(E, 204, 95); flash(E, 204, 124) },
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

// ---- The bay on a table ----
function bayModel(p) {
  p.post(-3, -14, 7, 14, DARK); p.fill(-9, -3, 19, 3, DARK, 3)
  for (let y = -13; y <= 13; y++) for (let x = -31; x <= 31; x++) {
    const d = Math.hypot(x / 31, y / 13); if (d > 1) continue
    const land = x < -10 + Math.sin(y * .5) * 3 || y < -8 + Math.sin(x * .3) * 2, n = hash3(x >> 1, y, 5)
    p.set(x, -24 + y, d > .9 ? K(WOOD)[y > 0 ? 3 : 5] : land ? K('#7fae5c')[n < .2 ? 2 : n > .8 ? 5 : 4] : K('#4f9fbc')[n < .15 ? 2 : n > .85 ? 5 : 3])
  }
  for (let x = -30; x <= 30; x++) { const y = Math.sqrt(1 - (x / 31) ** 2) * 13; range(5, k => p.set(x, -23 + y + k, K(WOOD)[k === 4 ? 1 : x < -8 ? 4 : x < 14 ? 3 : 2])) }
  p.edge()
  range(9, k => p.fill(-16, -41 + k * 2, 4 + (k > 4 ? 1 : 0), 2, k % 4 < 2 ? RED : CREAM, 4)); p.ball(-14, -43, 2.4, 2.2, GOLD); p.fill(-17, -45, 6, 1, '#4f8f7c', 3); p.fill(-16, -46, 4, 1, '#4f8f7c', 4)
  for (const [x, y, hex] of [[-24, -25, RED], [-21, -19, '#4f7f92'], [-7, -32, GOLD], [3, -33, RED]]) { p.fill(x, y, 5, 3, CREAM, 4); p.fill(x - 1, y - 2, 7, 2, hex, 3) }
  p.edge().shadow(0, 0, 22, 4)
}
// Boats of the model. They lie outside until the button is pressed, then come home one after another.
function boats(E, x, y) {
  const age = E.since(4), on = age < 9
  E.put(y + .2, () => {
    range(3, k => { const q = on ? clamp((age - k * 1.6) / 3.4, 0, 1) : 0, away = on && age > 7.6 ? (age - 7.6) / 1.4 : 0, m = q * (1 - away), u = Math.round(x + 24 - m * (20 + k * 3) - k * 3), v = Math.round(y - 27 + k * 5 + Math.sin(E.t * 2 + k) * .6 - m * 2); E.rect(u - 2, v, 5, 2, '#8a4a34'); E.rect(u, v - 4, 1, 4, '#fff6de'); E.rect(u + 1, v - 3, 2, 2, '#fff6de') })
    if (on || E.S.night > .4) { const a = E.t * 2.2; E.c.globalAlpha = .4; for (let r = 3; r < 26; r++) { const w = r * .16; E.rect(x - 14 + Math.cos(a) * r, y - 42 + Math.sin(a) * r * .42 - w / 2, 1.5, 1 + w, '#fff2b0') } E.c.globalAlpha = 1 }
  })
}
// The table with the old photo; with the group photo there are two (life.js asks for it).
export function photoBench(p, { photo: two } = {}) {
  block(p, -16, 0, 32, 11, 9, WOOD); panels(p, -13, -9, 26, 6, 1, WOOD); p.edge()
  const frame = (x, hex, sky, mark) => { p.fill(x - 7, -28, 14, 14, hex, 3); p.fill(x - 7, -28, 14, 1, hex, 5); p.fill(x - 7, -15, 14, 1, hex, 1); p.fill(x - 5, -26, 10, 10, sky, 4); p.fill(x - 5, -20, 10, 4, sky, 2); p.fill(x - 3, -24, 2, 7, CREAM, 5); p.fill(x - 3, -22, 2, 2, RED, 3); p.ball(x + 2, -19, 2, 3, mark) }
  frame(two ? -8 : 0, '#8a6a48', '#d9b98a', GOLD); if (two) frame(8, GOLD, '#8fc4d8', RED)
  p.edge().shadow(0, 0, 19, 4)
}

// ---- The gear shop ----
function creel(p) {
  range(3, k => { p.fill(-10 + k * 6, -8 + k % 2, 8, 3, k % 2 ? '#d9b27c' : DARK, 4) })
  for (let j = 0; j < 17; j++) { const w = 9 + Math.sin(j / 16 * 3) * 2.5; for (let i = -w; i <= w; i++) p.set(i, -4 - j, K(TAN)[clamp(((i + 60 >> 1) + (j >> 1)) % 2 ? 4 : 2, 0, 5) + (i < -w * .5 ? 1 : i > w * .6 ? -1 : 0)]) }
  p.fill(-11, -22, 22, 3, TAN, 5); p.fill(-11, -20, 22, 1, TAN, 1); p.line(-8, -22, 0, -31, DARK, 3, 2); p.line(0, -31, 8, -22, DARK, 3, 2); p.edge(); p.fill(-12, -3, 25, 3, WOOD, 4); for (let i = -11; i < 12; i++) for (let j = 0; j < 4; j++) p.set(i, -3 + j, K((i + 20 >> 1) + (j >> 1) & 1 ? CREAM : '#8a5638')[4]); p.fill(-12, 1, 25, 2, WOOD, 2); p.ball(-8, -4, 2, 1.6, RED); p.ball(-2, -2, 2, 1.6, CREAM); p.ball(7, -4, 2, 1.6, RED); p.edge().shadow(0, 0, 14, 4)
}
function ropes(p) { range(3, k => { for (let a = 0; a < 6.3; a += .02) { const q = 15 - k * 1.5; for (let j = 0; j < 4; j++) p.set(Math.cos(a) * q, -5 - k * 4 + Math.sin(a) * q * .36 + j, K('#d2b27c')[clamp((j === 0 ? 5 : j === 3 ? 1 : 3) - (Math.floor(a * 9 + j) % 3 === 0 ? 1 : 0), 0, 5)]) } }); p.ball(0, -14, 8, 2.4, DARK, { flat: 1 }); p.edge().shadow(0, 0, 18, 4) }
function mesh(p, x, y, on) { const a = (x + y * .9 + 400) % 8, b = (x - y * .9 + 400) % 8; if (on && (a < 1 || b < 1)) p.set(x, y, K('#cdb98f')[(x + y) % 3 ? 3 : 5]) }
function netOn(p, x0, y0, x1, y1) { for (let y = y0; y < y1; y++) for (let x = x0; x < x1; x++) { const sag = Math.sin((x - x0) / (x1 - x0) * Math.PI) * 8; if (y - y0 >= sag * .4 && y < y1 - 8 + sag) mesh(p, x, y - Math.round(sag), true) } p.plank(x0 - 3, y0 - 2, x1 - x0 + 6, 3, DARK, 4) }
function heap(p) {
  for (let y = -20; y <= 0; y++) for (let x = -22; x <= 22; x++) { const top = 20 - Math.abs(x) * .62 + Math.sin(x * .7) * 2; if (-y < top) p.set(x, y, K('#a89468')[((x + y * 2 + 200) % 6 < 1 || (x - y * 2 + 200) % 6 < 1) ? 5 : hash3(x >> 1, y >> 1, 3) < .4 ? 1 : 2]) }
  p.edge(); p.ball(-13, -4, 4, 4, RED); p.ball(9, -7, 4, 4, '#4fa3a0'); p.ball(15, -2, 3, 3, GOLD); p.edge().shadow(0, 0, 25, 4)
}
function rods(p) {
  const hues = ['#d2603f', '#4f8f92', GOLD, '#7a5a92', '#5f9e47']
  p.plank(-33, -10, 66, 5, WOOD, 3); p.fill(-33, -5, 66, 5, WOOD, 1); p.edge()
  range(5, k => { const x = -26 + k * 13, h = 60 + k % 3 * 5, bent = k === 3 ? 7 : 1.5; for (let j = 8; j < h; j++) { const u = x + bent * (j / h) ** 3; p.set(u, -j, K(j < 22 ? hues[k] : TAN)[4]); p.set(u + 1, -j, K(j < 22 ? hues[k] : TAN)[2]); if (j < 22) p.set(u + 2, -j, K(hues[k])[1]) } p.ball(x + 3, -19, 2.6, 2.6, IRON); for (let j = 26; j < h; j += 11) p.set(x + 2 + bent * (j / h) ** 3, -j, K(GOLD)[5]) })
  p.plank(-33, -37, 66, 4, WOOD, 4); p.fill(-33, -33, 66, 1, WOOD, 1); p.edge().shadow(0, 0, 36, 4)
}
function tideTable(p) { board(p, -10, -20, 20, 19, WOOD, { v: 3, step: 30 }); p.fill(-8, -18, 16, 15, '#fbf3dd', 5); for (let i = 0; i < 15; i++) { p.set(-7 + i, -11 + Math.round(Math.sin(i * .84) * 3), K(BLUE)[3]); if (i % 5 === 2) p.fill(-7 + i, -5, 1, 1, RED, 3) } p.fill(-10, -1, 20, 1, WOOD, 1); p.edge() }
// A hatch in the floor with the sea under it.
function well(p) {
  const w = 34
  for (let y = -26; y < 0; y++) for (let x = -w; x < w; x++) p.set(x, y, y < -17 ? K(DARK)[y < -24 ? 1 : (x + 60) % 9 === 0 ? 0 : 1] : K('#2f7f97')[clamp(2 + (hash3(x >> 2, y, 3) > .8 ? 1 : 0) - (y < -13 ? 1 : 0), 0, 5)])
  for (const [a, b, c, d] of [[-w - 4, -30, w * 2 + 8, 4], [-w - 4, 0, w * 2 + 8, 4], [-w - 4, -30, 4, 34], [w, -30, 4, 34]]) board(p, a, b, c, d, '#8d7a66', { v: 4, step: 9, along: c > d })
  for (const x of [w - 16, w - 7]) p.fill(x, -33, 2, 24, '#cdb795', 4); range(4, k => p.fill(w - 14, -30 + k * 6, 7, 2, '#cdb795', k > 1 ? 2 : 4))
  p.line(-w - 1, -2, -w + 4, -13, CREAM, 3); p.ball(-w - 1, -1, 2, 2, RED); p.edge(.5)
}
// Water in the hatch. When it is used, something jumps out and in again.
function waves(E, x, y) {
  E.put(168.1, () => {
    range(6, k => { const q = E.t * .7 + k * 1.9, u = Math.round(x - 30 + ((k * 23 + E.t * 4) % 56)), v = y - 3 + Math.round(Math.sin(q) * 2) + k % 3 * 4; E.c.globalAlpha = .35 + .3 * Math.sin(q * 1.3); E.rect(u, v, 6, 1, '#bfeaf0') })
    E.c.globalAlpha = 1
    const a = E.since(5)
    if (a < 1.1) { const q = a / 1.1, u = Math.round(x - 14 + q * 22), v = Math.round(y - Math.sin(q * Math.PI) * 34); E.rect(u - 4, v - 2, 8, 4, '#f08a4a'); E.rect(u - 3, v - 3, 5, 1, '#f6b04a'); E.rect(u - 7, v - 3, 3, 2, '#fff0d0'); E.rect(u - 7, v + 1, 3, 2, '#fff0d0'); E.rect(u - 2, v - 5, 3, 2, '#f4c64a'); E.rect(u + 2, v - 1, 1, 1, '#2b2333') }
    if (a < 2) range(6, k => { const q = (a % 1.1) / .7; if (q < 1) { E.c.globalAlpha = 1 - q; E.rect(x + (a < 1.1 ? -14 : 8) + (k - 2.5) * 4 * q * 2, y - 2 - Math.sin(q * 3.1) * 10 * (k % 2 + .6), 2, 2, '#dff6ff') } })
    E.c.globalAlpha = 1
  })
}
function buckets(p) { for (const [x, y, hex] of [[0, 0, '#5f9a9a']]) { for (let j = 0; j < 14; j++) { const w = 7 + j * .2; for (let i = -w; i <= w; i++) p.set(x + i, y - j, K(hex)[i < -w * .4 ? 5 : i < w * .4 ? 3 : 2]) } p.ball(x, y - 14, 9, 3, '#7fc4d4', { flat: .8 }) } p.edge().shadow(0, 0, 11, 3) }
function woodFish(p, x, y) { for (let i = -20; i <= 18; i++) { const h = Math.abs(Math.sin((i + 20) / 38 * Math.PI)) ** .7 * 8; for (let j = -h; j <= h; j++) p.set(x + i, y + j, K(BLUE)[clamp(Math.round(3.6 - j / (h + .01) * 1.6 - ((i + j + 60) % 7 === 0 ? 1 : 0)), 0, 5)]) } p.poly([[x + 16, y], [x + 27, y - 9], [x + 24, y], [x + 27, y + 9]], BLUE, 3); p.ball(x - 12, y - 2, 2, 2, CREAM); p.set(x - 12, y - 2, K(DARK)[0]); p.line(x - 20, y + 2, x - 16, y + 3, DARK, 1); for (const u of [-6, 8]) p.line(x + u, y - 8, x + u, y - 17, DARK, 2) }

// ---- Under the boat ----
function hammock(p) { for (const u of [-38, 36]) { p.post(u, -44, 4, 44, DARK, .2); p.fill(u - 3, -2, 10, 3, DARK, 2) } p.edge().shadow(0, 0, 40, 3) }
// The hammock itself moves; it swings wide after somebody touched it.
function swingBed(E, x, y) {
  const age = E.since(0), wide = 1.2 + 5 * Math.max(0, 1 - age / 5), f = Math.round(Math.sin(E.t * 1.7) * wide)
  const picture = E.image('hammock' + f, () => {
    const p = new E.Pix(88, 60, 44, 50), R = K('#d8694a'), C = K(CREAM)
    for (let i = -33; i <= 33; i++) { const k = 1 - (i / 34) ** 2, top = -38 + k * 17, low = top + 4 + k * 13; for (let j = Math.round(top); j <= low; j++) p.set(i + f * k, j, ((i + 40 >> 2) % 3 ? R : C)[j < top + 2 ? 5 : j > low - 3 ? 2 : 4 - (i > 12 ? 1 : 0)]) }
    p.ball(-19 + f * .6, -27, 8, 4, '#fffaf0'); for (let i = -6; i < 20; i++) { const k = 1 - (i / 34) ** 2; for (let j = 0; j < 7; j++) p.set(i + f * k, -39 + k * 17 + j - 1, K('#4f8f92')[j === 0 ? 5 : (i + 20) % 8 < 2 ? 5 : 3]) }
    for (const s of [-1, 1]) for (const d of [0, 4]) p.line(s * 33, -38 + d, s * 38, -40, TAN, 4)
    return p.edge()
  })
  E.put(y + .1, () => E.at(picture, x, y))
}
function planing(p, y) {
  for (let i = -24; i < 14; i++) for (let j = 0; j < 4; j++) p.set(i, y + 1 - j, K('#e2bf86')[j === 3 ? 5 : 3]); p.fill(-2, y - 9, 15, 6, DARK, 3); p.fill(-2, y - 9, 15, 1, DARK, 5); p.post(8, y - 14, 3, 5, WOOD, 0); p.fill(2, y - 13, 2, 5, IRON, 5)
  for (const [x, v] of [[-10, -5], [-15, -4], [19, 0], [24, 1]]) { p.line(x, y + v, x + 3, y + v - 2, '#f6dfae', 5); p.set(x + 4, y + v, K('#f6dfae')[3]) }
}
function supper(p, y) { for (const [x, hex] of [[-13, '#4f8f92'], [10, '#d2603f']]) { p.ball(x, y - 2, 6, 3, hex); p.ball(x, y - 4, 5, 2, '#f3dfb4', { flat: .8 }) } p.fill(-3, y - 8, 5, 7, CREAM, 4); p.line(-1, y - 8, 1, y - 13, LEAF, 3); p.ball(1, y - 14, 2, 2, RED) }
function shipModel(p) {
  block(p, -14, 0, 28, 16, 8, WOOD); panels(p, -12, -13, 24, 10, 2, WOOD); p.edge()
  for (let j = 0; j < 8; j++) { const w = 15 - j * j * .16; for (let i = -w; i <= w + (7 - j) * .5; i++) p.set(i, -28 + j, K(j < 2 ? '#c2503f' : '#d8a868')[i < -4 ? 4 : i < 7 ? 3 : 2]) } p.fill(-3, -21, 7, 2, DARK, 2)
  p.fill(0, -50, 1, 23, DARK, 3); p.poly([[2, -48], [2, -31], [14, -31]], CREAM, x => x < 6 ? 5 : 4); p.poly([[-2, -45], [-2, -31], [-10, -31]], CREAM, 3); p.fill(1, -52, 5, 2, RED, 4); p.edge().shadow(0, 0, 17, 4)
}

// ---- The research house ----
function microscope(p, y) {
  p.fill(-16, y - 1, 13, 3, IRON, 2); p.post(-14, y - 14, 3, 14, IRON, 0); p.line(-13, y - 14, -7, y - 11, IRON, 4, 3); p.line(-7, y - 18, -4, y - 6, '#cf9a3f', 4, 4); p.fill(-10, y - 4, 9, 2, IRON, 5)
  p.fill(3, y - 3, 13, 5, CREAM, 5); p.fill(5, y - 2, 8, 1, BLUE, 3); p.fill(5, y, 5, 1, BLUE, 3); for (const [x, hex] of [[21, '#7fc4a0'], [27, '#e2a0b8']]) { p.fill(x, y - 9, 4, 10, hex, 4); p.fill(x, y - 9, 1, 10, hex, 5); p.fill(x, y - 11, 4, 2, DARK, 3) } p.ball(-25, y - 2, 4, 3, '#d9869a')
}
function notebook(p) { p.poly([[-10, 0], [-8, -8], [8, -8], [10, 0]], '#fbf3dd', (x, y) => y < -6 ? 5 : x === 0 ? 2 : 4); range(3, k => { p.fill(-7, -6 + k * 2, 5, 1, '#8a7f86', 3); p.fill(3, -6 + k * 2, 5, 1, '#8a7f86', 3) }); p.fill(-10, 0, 21, 1, '#6fa69a', 2); p.line(11, 0, 14, -6, GOLD, 4); p.edge() }
function telescope(p) {
  for (const s of [-1, 0, 1]) p.line(0, -26, s * 13, -(s === 0 ? 0 : 3), DARK, 3, 3); p.ball(0, -28, 5, 4, IRON)
  for (let k = 0; k < 52; k++) { const u = -13 + k * .62, v = -20 - k * .82, w = k < 8 ? 3 : k < 30 ? 5 : 6.4; for (let q = -w; q <= w; q += .5) p.set(u + q * .8, v + q * .6, K(k === 8 || k === 30 || k > 49 || k === 18 ? '#8a5a2a' : '#e0a83c')[clamp(Math.round(3.6 - q / w * 1.8), 0, 5)]) }
  p.ball(20, -63, 6, 4, '#bfe4ea', { flat: .5 }); p.line(-14, -19, -19, -13, IRON, 3, 3); p.edge()
  p.fill(-20, -6, 11, 6, WOOD, 3); p.fill(-21, -8, 13, 2, WOOD, 5); p.edge().shadow(0, 0, 22, 5)
}
// Now and then a star crosses the slit; at once for whoever looks through the telescope. By day a gull
// flies past, and in rain and mist there is nothing to see.
function star(E, x, y, w, h) {
  if (!E.clear) return
  if (E.S.night <= .5) {
    const q = E.since(4) / 2.2
    if (q < 1) E.put(-3, () => { const u = Math.round(x + 5 + q * (w - 12)), v = Math.round(y + 24 - Math.sin(q * 3.1) * 8), up = Math.floor(E.t * 7) % 2; E.rect(u - 1, v, 3, 2, '#ffffff'); E.rect(u - 4, v - up * 2, 3, 1, '#ffffff'); E.rect(u + 2, v - up * 2, 3, 1, '#ffffff'); E.rect(u - 5, v + 1 - up * 3, 1, 1, '#53606c'); E.rect(u + 5, v + 1 - up * 3, 1, 1, '#53606c') })
    return
  }
  const a = E.since(4), q = a < 1.6 ? a / 1.6 : E.S.night > .5 ? (E.t % 17) / 1.2 : 2
  if (q > 1) return
  E.put(-3, () => range(10, k => { const b = q - k * .025, u = x + w * (.85 - b * .75), v = y + 9 + b * h * .5; if (b > 0) { E.c.globalAlpha = (1 - k / 10) * Math.sin(q * 3.1); E.rect(u, v, 2, 1, '#fffbe0') } E.c.globalAlpha = 1 }))
}
function flutter(E, x, y, n) { E.put(9970, () => range(n, k => { const u = x + Math.sin(E.t * (.5 + k * .13) + k * 2) * 32, v = y + Math.sin(E.t * (.9 + k * .1) + k) * 12 + 14, open = Math.floor(E.t * 7 + k) % 2, hue = ['#fff2a8', '#f2b8d0', '#bfe0ff', '#ffd08a', '#e8d8ff'][k % 5]; E.rect(u - 2 - open, v - 2, 2 + open, 3, hue); E.rect(u + 1, v - 2, 2 + open, 3, hue); E.rect(u, v - 2, 1, 4, '#4a3a4a') })) }
function vine(p) { p.plank(-42, -4, 84, 4, '#8fb8ac', 4); range(7, k => { const x = -37 + k * 12, n = 5 + hash3(k, 3, 1) * 15; for (let j = 0; j < n; j += 3) { const u = x + Math.sin(j * .4 + k) * 2; p.ball(u + (j % 2 ? 2 : -2), j, 2.6, 2.2, k % 2 ? '#5fa35a' : '#7fae4c') } if (k % 3 === 0) p.ball(x, n, 3, 3, '#f0b8c8') }); p.edge() }
function roundel(p, cx, cy) { for (let y = -15; y <= 15; y++) for (let x = -23; x <= 23; x++) { const r = Math.hypot(x, y * 1.5), a = Math.atan2(y * 1.5, x); if (r > 23) continue; if (r > 20 || Math.abs(r - 11) < 1 || r < 10 && (Math.abs(Math.sin(a * 4)) < .24)) p.set(cx + x, cy + y, K('#5f8f8a')[r > 20 ? 2 : 3]) } }

// ---- The photo studio ----
function darkroom(p) {
  block(p, -34, 0, 68, 62, 8, '#6b4a5e'); const R = K('#8f3f52')
  for (let y = -52; y < -3; y++) for (let x = -17; x < 17; x++) { const open = x > 8 - (y + 52) * .1 && y > -46; p.set(x, y, open ? [70, 18, 26] : y < -49 ? K(GOLD)[4] : R[clamp(3 + Math.round(Math.sin(x * .9 + y * .03) * 1.4), 0, 5)]) }
  p.fill(-19, -55, 38, 3, GOLD, 4); p.edge(); p.fill(-6, -64, 12, 4, DARK, 2); p.ball(0, -59, 4, 3, '#ff5a4a', { flat: 1 }); p.fill(-30, -48, 9, 12, CREAM, 5); p.fill(-29, -47, 7, 7, '#7fb0c4', 3); p.fill(22, -44, 9, 9, CREAM, 5); p.fill(23, -43, 7, 5, '#d9a06a', 3); p.edge().shadow(0, 0, 38, 4)
}
function camera(p) {
  for (const [a, b] of [[-14, 0], [14, 0], [0, 2]]) { p.line(0, -28, a, -2 + b, WOOD, 4, 3) } p.fill(-6, -30, 12, 3, GOLD, 4)
  board(p, -11, -47, 22, 17, '#8a5638', { v: 3, step: 9 }); for (let j = 0; j < 23; j++) { const w = 12 + j * .16; for (let i = -w; i <= w; i++) if (j < 20 || (i + 40) % 5 < 3) p.set(i, -49 + j, K('#4a3a52')[clamp((i + 40) % 7 < 2 ? 1 : i < -4 ? 4 : 3, 0, 5)]) } p.fill(-13, -50, 26, 2, '#4a3a52', 5); p.line(13, -38, 18, -26, RED, 3); p.ball(18, -24, 3, 3, RED); p.edge().shadow(0, 0, 18, 5)
}
function clothes(p) {
  for (const x of [-30, 28]) p.post(x, -48, 3, 48, WOOD, 0); p.fill(-32, -50, 65, 3, WOOD, 4); p.fill(-32, -48, 65, 1, WOOD, 1); p.edge()
  ;[['#d9869a', 30], ['#4f8f92', 25], ['#e0a83c', 27], ['#5b6fa8', 31], ['#c9503f', 14]].forEach(([hex, h], k) => { const x = -22 + k * 11; p.line(x, -48, x, -45, IRON, 3); for (let j = 0; j < h; j++) { const w = (j < 4 ? 2 + j * .6 : 4 + j * .09) * (k === 4 ? .75 : 1); for (let i = -w; i <= w; i++) p.set(x + i, -45 + j, K(hex)[i < -w * .4 ? 5 : i > w * .5 ? 2 : (i + 20) % 4 === 0 ? 2 : 3]) } if (k % 2 === 0) p.fill(x - 3, -34, 7, 2, CREAM, 4) })
  for (const x of [-18, -4, 12]) { p.fill(x, -5, 8, 4, DARK, 3); p.fill(x, -2, 9, 2, DARK, 1) } p.edge().shadow(0, 0, 34, 4)
}
// What one looks at here (inspect): a strip of old negatives leaning at the end of the counter, Ampharos on the middle one.
function negatives(p) {
  p.fill(-11, -17, 23, 17, '#2f2a33', 4); p.edge()
  range(6, k => { p.fill(-10 + k * 4, -16, 2, 1, CREAM, 4); p.fill(-10 + k * 4, -2, 2, 1, CREAM, 4) })
  for (const x of [-10, -3, 4]) p.fill(x, -13, 6, 9, '#c98a4a', x === -3 ? 5 : 3)
  p.fill(-1, -11, 2, 2, '#4a3020', 3); p.fill(-1, -9, 3, 4, '#4a3020', 3); p.fill(2, -7, 1, 1, '#fff2b8', 5)
}
function albums(p) { const f = (x, hex, sky) => { p.fill(x, -16, 13, 16, hex, 4); p.fill(x, -1, 13, 1, hex, 1); p.fill(x + 2, -14, 9, 11, sky, 4); p.fill(x + 2, -8, 9, 5, sky, 2) }; f(-34, GOLD, '#dfe8ea'); f(-17, '#8a6078', '#ece0cf'); f(0, '#4f8f92', '#dfe8ea'); p.edge() ; range(3, k => p.fill(19 - k, -4 - k * 4, 15, 4, ['#c9503f', '#4f7f92', '#d9a85a'][k], 3)); range(3, k => p.fill(20 - k, -2 - k * 4, 14, 1, CREAM, 4)); p.edge() }
function softbox(p, { flip } = {}) { const s = flip ? -1 : 1; for (const a of [-7, 7, 0]) p.line(0, -10, a, 0, IRON, 2, 2); p.fill(-1, -48, 2, 40, IRON, 3); for (let y = -16; y <= 16; y++) for (let x = -11; x <= 11; x++) { const d = Math.hypot(x / 11, y / 16); if (d <= 1) p.set(x + s * 2, -54 + y, K(d > .85 ? '#8a6078' : '#fff3d8')[d > .85 ? 2 : (x * s > 2 ? 5 : 4)]) } p.edge().shadow(0, 0, 11, 3) }
function photo(p, x, y, n) { const w = 11; p.fill(x - 1, y - 1, w + 2, 15, n % 2 ? GOLD : '#7a5468', 3); p.fill(x, y, w, 13, ['#a9d4e0', '#f0c08a', '#c8b8e0', '#bfd8a0', '#e8b8b0'][n], 4); p.fill(x, y + 8, w, 5, ['#4f93b0', '#c9705a', '#6b5a92', '#6fa04f', '#8a6078'][n], 3); p.ball(x + 5, y + 7, 2.4, 3.4, [CREAM, GOLD, CREAM, RED, GOLD][n]); p.fill(x - 1, y + 14, w + 2, 1, DARK, 1) }
// The frame behind the painted cloth, with the cord that changes it.
function cloth(p) { p.fill(-52, -56, 104, 53, '#4a3a52', 2); for (const x of [-56, 53]) p.post(x, -62, 4, 62, WOOD, 0); p.line(-59, -58, -59, -22, RED, 4); p.ball(-59, -20, 2, 3, GOLD); p.edge().shadow(0, 0, 58, 3) }
// The painted cloth: the sea, a meadow, a sky of stars. It rolls up and another comes down.
const SCENES = [
  (x, y) => x > 26 && x < 40 && y > 8 && y < 27 && (x < 33 ? x - 26 > (27 - y) * .38 : 39 - x > (27 - y) * .3) ? K(x < 33 ? '#fff6de' : '#e8d8b8')[x === 33 ? 1 : 4] : y > 27 && y < 31 && Math.abs(x - 33) < 9 - (y - 27) ? K('#c9503f')[y < 29 ? 4 : 2] : y < 22 ? K('#a9dcea')[(x - 78) ** 2 + (y - 12) ** 2 < 40 ? 5 : y > 17 ? 5 : 4] : y < 40 ? K('#4f9fbc')[hash3(x >> 2, y, 3) > .8 ? 5 : 3] : K('#ecd9a8')[hash3(x, y, 3) < .1 ? 3 : 4],
  (x, y) => y < 20 + Math.sin(x * .09) * 5 ? K('#cfeaf0')[Math.sin(x * .15) + Math.sin(y * .5) > 1.2 ? 5 : 4] : y < 32 + Math.sin(x * .06 + 2) * 4 ? K('#9cc46c')[4] : hash3(x >> 1, y >> 1, 9) < .06 ? K(['#fff', '#f0a0b0', GOLD][x % 3] === '#fff' ? CREAM : ['#fff', '#f0a0b0', GOLD][x % 3])[5] : K('#6fa850')[hash3(x, y >> 1, 4) < .2 ? 2 : 3],
  (x, y) => hash3(x, y, 8) < .018 ? [255, 250, 214] : (x - 82) ** 2 + (y - 13) ** 2 < 49 && (x - 78) ** 2 + (y - 11) ** 2 > 40 ? [255, 240, 180] : y > 38 + Math.sin(x * .12) * 4 ? K('#3a4a72')[1] : K('#4a5a9c')[y < 14 ? 1 : y < 27 ? 2 : 3],
]
function backdrop(E, x, y) {
  const n = E.count(3), age = E.since(3), q = age < .5 ? 1 - age / .5 : age < 1.1 ? (age - .5) / .6 : 1, scene = (age < .5 ? Math.max(0, n - 1) : n) % 3
  const picture = E.image('backdrop' + scene, () => { const p = new E.Pix(116, 60, 58, 56); for (let j = 0; j < 52; j++) for (let i = 0; i < 104; i++) { const c = SCENES[scene](i, j), k = (i + 200) % 26 < 2 ? .94 : 1; p.set(i - 52, j - 52, c.map(v => v * k)) } p.edge(); return p })
  const roll = E.image('roll', () => { const p = new E.Pix(124, 16, 62, 8); p.plank(-56, -4, 112, 7, CREAM, 4); p.fill(-56, 2, 112, 1, CREAM, 1); for (const s of [-59, 56]) p.ball(s + 1, -1, 3, 4, GOLD); return p.edge() })
  E.put(y + .1, () => { const h = Math.max(2, Math.round(52 * q)); E.c.drawImage(picture.canvas, 0, 56 - h, 116, h + 1, x - 58, y - 56, 116, h + 1); E.rect(x - 53, y - 57 + h, 106, 2, '#6b4a3a'); E.at(roll, x, y - 61) })
}
// The flash of the camera, and a fresh print that floats up.
function flash(E, x, y) {
  const a = E.since(1)
  if (a < .45) E.put(9999, () => { const light = E.c.createRadialGradient(x, y - 20, 0, x, y - 20, 130); light.addColorStop(0, '#ffffff'); light.addColorStop(.45, '#ffffffd0'); light.addColorStop(1, '#ffffff00'); E.c.globalAlpha = .9 * (1 - a / .45); E.rect(x - 130, y - 150, 260, 260, light); E.c.globalAlpha = 1 })
  if (a > .4 && a < 3.4) E.put(9981, () => { const q = (a - .4) / 3, u = Math.round(x + Math.sin(q * 9) * 5), v = Math.round(y - 14 - q * 20); E.c.globalAlpha = Math.min(1, (1 - q) * 3); E.rect(u - 7, v - 8, 14, 17, '#4a3a4a'); E.rect(u - 6, v - 7, 12, 15, '#fffaf0'); E.rect(u - 5, v - 6, 10, 9, q < .3 ? '#6a6470' : '#8fc4d8'); if (q >= .3) { E.rect(u - 3, v - 3, 3, 6, '#d8605a'); E.rect(u + 1, v - 2, 3, 5, '#f0c04a') } E.c.globalAlpha = 1 })
}
