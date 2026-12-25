// The houses of the ranch. Plans: server/world/rooms/ranch.py. Materials: shell.js, pieces: pieces.js.
import { K, clamp } from '../maps/pix.js'
import { block, board, panels, hash3, rubble, WOOD, DARK, RED, CREAM, GOLD, LEAF, IRON, BLUE } from './pieces.js'
import { fire, steam, cat, notes } from './alive.js'

const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
const TAN = '#d9b27c', WOOL = '#f4ecdc', HONEY = '#e2a83c'

export const ROOMS = {
  // Low, brown and warm: a room for one shepherd and twelve sheep.
  'room.herder_hut': {
    wall: { mat: 'plaster', hex: '#eed6a4', high: 60, low: { mat: 'stone', hex: '#a89a88', h: 13 }, rail: '#8a5a3a', beam: '#6f4630', posts: [92, 166] },
    floor: { mat: 'boards', hex: '#b88656' }, cap: '#7a5038', sill: '#a89a88',
    windows: [{ x: 38, y: 28, w: 26, h: 20, view: 'meadow', cloth: HONEY }],
    things: [
      { kind: 'bed', x: 48, y: 118, of: 0, o: { w: 42, deep: 30, quilt: '#c9603f', trim: '#efd9a4', wool: true } },
      { kind: hay, x: 48, y: 166, of: 1, o: { size: [60, 50, 30, 42] } },
      { kind: 'hearth', x: 211, y: 94, of: 2, o: { w: 50, pipe: 80, hex: '#a89a88', on: mantel, key: 'mantel' } },
      { kind: 'table', x: 212, y: 166, of: 3, o: { w: 46, h: 13, deep: 14, hex: '#a8703f', on: twelve, key: 'twelve' } },
      { kind: nest, x: 168, y: 96, of: 4, o: { size: [40, 26, 20, 20] } },
      { kind: 'stool', x: 180, y: 164, o: { seat: HONEY } },
      { kind: 'rug', x: 132, y: 150, flat: true, o: { w: 62, h: 34, hex: '#b4603f', trim: '#efd9a4', round: true } },
      { kind: 'hanging', x: 91, y: 178, up: 104, o: { hex: '#8a5038' } },
    ],
    decor(p) {
      // Twelve bells on two boards: the biggest on the left, the lamb's at the end.
      range(2, r => { p.plank(97, 24 + r * 17, 62, 3, DARK, 4); range(6, n => { const q = 4 - (r * 6 + n) * .17, x = 102 + n * 10.4, y = 27 + r * 17; p.fill(x, y, 1, 2, '#c9503f', 3); for (let j = 0; j < q * 2; j++) { const w = q * .5 + j * q * .09 + .4; for (let i = -w; i <= w; i++) p.set(x + i, y + 2 + j, K(r === 1 && n === 5 ? WOOL : HONEY)[i < -w * .3 ? 5 : i < w * .4 ? 4 : 2]) } p.set(x, y + 3 + q * 2, K(DARK)[1]) }) })
      p.line(76, 85, 82, 40, TAN, 4, 2); p.ball(79, 38, 4, 3, TAN); p.ball(79, 39, 2, 1, '#c8ac7a')
    },
    lamps: [{ x: 88, y: 132, r: 128 }, { x: 211, y: 100, r: 104, color: [255, 172, 92], always: .5, flicker: true }],
    moves: { 4: [98, 24, 184, 86] },
    live(E) { fire(E, 211, 91, 22, 18, 94.2); bells(E, 128, 26); notes(E, 168, 80, E.since(4)) },
  },
  // Whitewash, soft corners, green everywhere and a pot that thinks about its colour.
  'room.herbalist': {
    inside: (x, y) => { const u = Math.abs(x - 156) - 112, v = Math.abs(y - 144) - 42; return Math.hypot(Math.max(0, u), Math.max(0, v)) < 30 && Math.abs(y - 144) < 72 },
    wall: { mat: 'wash', hex: '#f0ecd8', low: { mat: 'wash', hex: '#a9c48c', h: 15 }, rail: '#8a6a44', beam: '#7a5a3c' },
    floor: { mat: 'tiles', hex: '#cf9870', other: '#dcae84', size: 12 }, cap: '#6f8f52', sill: '#b9ac90',
    windows: [{ x: 106, y: 26, w: 32, h: 28, shape: 'round', view: 'meadow', bars: [2, 2], frame: '#8a6a44', reach: 70 }, { x: 146, y: 28, w: 32, h: 28, shape: 'round', view: 'meadow', bars: [2, 2], frame: '#8a6a44', reach: 70 }],
    things: [
      { kind: 'planter', x: 144, y: 95, of: 0, o: { w: 44, plants: [['#5fa35a', '#b79cf0'], ['#7fae4c', '#fff2c8'], ['#4f8f5a', '#e58fa8']], seed: 2 } },
      { kind: 'planter', x: 60, y: 166, of: 1, o: { w: 66, h: 9, plants: [['#8fc46a'], ['#5fa35a', WOOL], ['#8fc46a']], seed: 5 } },
      { kind: 'drawers', x: 228, y: 95, of: 2, o: { w: 68, h: 40, hex: '#b98a58', cols: 7, rows: 4, on: remedies, key: 'remedies' } },
      { kind: 'counter', x: 216, y: 167, of: 3, o: { w: 92, h: 18, hex: '#c9a06a', front: '#7f9f62', glass: null, key: 'herbs' } },
      { kind: scales, x: 238, y: 168, up: 21, o: { size: [64, 34, 32, 28] } },
      { kind: pressed, x: 182, y: 168, up: 21, o: { size: [30, 22, 15, 18] } },
      { kind: cauldron, x: 72, y: 95, of: 4, o: { size: [56, 100, 28, 92] } },
      { kind: 'rug', x: 134, y: 184, flat: true, o: { w: 54, h: 26, hex: '#7f9f62', trim: '#f1e8c8', round: true } },
      { kind: bunches, x: 228, y: 97, up: 76, o: { size: [90, 40, 45, 10] } },
      { kind: 'hanging', x: 184, y: 196, up: 116, o: { hex: '#8a6a44' } },
    ],
    lamps: [{ x: 174, y: 150, r: 128 }, { x: 230, y: 138, r: 78 }, { x: 72, y: 98, r: 74, color: [255, 184, 100], always: .4, flicker: true }],
    moves: { 0: [114, 38, 182, 78] },
    live(E) { brew(E, 72, 95); ladybird(E, 144, 72) },
  },
  // A tall dark barn. The loft keeps the wool; everything pale shines in it.
  'room.wool_shed': {
    wall: { mat: 'planks', hex: '#96694a', step: 12, high: 84, low: { mat: 'stone', hex: '#978a80', h: 10 }, beam: '#5f3f30', posts: [100, 230] },
    floor: { mat: 'boards', hex: '#a87c54' }, cap: '#6a7a48', sill: '#978a80',
    windows: [{ x: 190, y: 55, w: 28, h: 22, view: 'meadow', bars: [2, 2], frame: '#caa06a' }],
    things: [
      { kind: loft, x: 168, y: 97, up: 48, o: { size: [320, 60, 160, 46] } },
      { kind: yarn, x: 48, y: 119, of: 0, o: { size: [60, 50, 30, 42] } },
      { kind: loom, x: 252, y: 143, of: 1, o: { size: [84, 80, 42, 72] } },
      { kind: rack, x: 252, y: 215, of: 2, o: { size: [84, 56, 42, 48] } },
      { kind: 'ladder', x: 132, y: 118, of: 3, o: { h: 70, hex: '#c08a54' } },
      { kind: spinning, x: 48, y: 191, of: 4, o: { size: [60, 60, 30, 52] } },
      { kind: 'rug', x: 156, y: 176, flat: true, o: { w: 76, h: 38, hex: '#7a5a92', trim: '#efe2c8' } },
      { kind: 'hanging', x: 108, y: 196, up: 100, o: { hex: '#7a5a92' } }, { kind: 'hanging', x: 178, y: 206, up: 112, o: { hex: '#7a5a92' } },
      { kind: basketOfWool, x: 24, y: 214, o: { size: [40, 40, 20, 32] } },
    ],
    lamps: [{ x: 108, y: 146, r: 124 }, { x: 212, y: 152, r: 124 }],
    moves: { 3: [96, 48, 170, 146] },
    live(E) { snow(E, 134, 50); sparks(E, 252, 215); cat(E, 86, 52, { y: 97.5, of: 3, hex: '#8a8f9c' }) },
  },
  // Stone up to the gable, a round window, medals in a row and a chair by the fire.
  'room.dog_house': {
    wall: { mat: 'stone', hex: '#b5a898', high: x => 70 - Math.abs(x - 132) * .2, low: { mat: 'planks', hex: '#5f7f9c', h: 18, step: 10 }, rail: '#dcc8a0', beam: '#7a4a38' },
    floor: { mat: 'boards', hex: '#bd8a5c' }, cap: '#b4583f', sill: '#a89c90',
    windows: [{ x: 119, y: 7, w: 26, h: 26, shape: 'round', view: 'meadow', bars: [2, 2], frame: '#dcc8a0' }, { x: 80, y: 36, w: 20, h: 21, view: 'meadow', cloth: '#5f7f9c' }],
    things: [
      { kind: basket, x: 192, y: 142, of: 0, o: { size: [58, 32, 29, 26] } },
      { kind: crooks, x: 48, y: 95, of: 1, o: { size: [60, 72, 30, 64] } },
      { kind: bowls, x: 216, y: 189, of: 2, o: { size: [48, 40, 24, 34] } },
      { kind: 'hearth', x: 204, y: 95, of: 3, o: { w: 62, pipe: 84, hex: '#a39482', on: cups, key: 'cups' } },
      { kind: armchair, x: 36, y: 190, of: 4, o: { size: [46, 50, 23, 42] } },
      { kind: 'rug', x: 126, y: 162, flat: true, o: { w: 86, h: 42, hex: '#5f7f9c', trim: '#efe2c8', round: true } },
      { kind: 'hanging', x: 165, y: 184, up: 106, o: { hex: '#b4583f' } },
    ],
    decor(p) {
      // The dog's own door, low in the wall.
      p.plank(108, 53, 28, 3, DARK, 4); p.fill(110, 56, 24, 17, DARK, 1); p.fill(108, 56, 3, 17, DARK, 3); p.fill(133, 56, 3, 17, DARK, 3)
      range(5, n => { const x = 110 + n * 11, hue = [RED, BLUE, RED, '#7a5a92', BLUE][n]; p.poly([[x - 3, 40], [x + 3, 40], [x + 2, 47], [x - 2, 47]], hue, 4); p.ball(x, 49, 3.6, 3.6, n === 2 ? '#c8ced2' : GOLD); p.set(x, 49, K(n === 2 ? '#c8ced2' : GOLD)[1]) })
    },
    lamps: [{ x: 140, y: 144, r: 122 }, { x: 204, y: 104, r: 112, color: [255, 172, 92], always: .5, flicker: true }],
    moves: { 0: [104, 46, 142, 86] },
    live(E) { fire(E, 204, 92, 28, 20, 95.2); bellAndFlap(E) },
  },
  // Cool stone on the working side, boards and a table on the family's side.
  'room.cheese_house': {
    wall: { mat: 'stone', hex: '#a9adab', low: { mat: 'tiles', hex: '#dfe8e4', h: 20 }, rail: '#5f86a4', beam: '#6f5a4a', posts: [120] },
    walls: [[0, 118, { mat: 'plaster', hex: '#f1e3c2', low: { mat: 'planks', hex: '#5f86a4', h: 18, step: 10 }, rail: '#e8d9b4', beam: '#6f5a4a', posts: [] }]],
    floor: { mat: 'flags', hex: '#aeb0a8' }, floors: [[14, 146, 116, 214, { mat: 'boards', hex: '#c29263' }]], cap: '#7a8f58', sill: '#a9adab',
    windows: [{ x: 84, y: 36, w: 24, h: 24, view: 'meadow', cloth: '#5f86a4' }, { x: 158, y: 34, w: 22, h: 26, shape: 'arch', view: 'meadow', frame: '#dfe8e4' }],
    things: [
      { kind: 'shelf', x: 240, y: 95, of: 0, o: { w: 90, h: 56, rows: ['wheels', 'wheels', 'wheels'], per: 5, hex: '#a8794c', back: '#6f5444' } },
      { kind: churns, x: 48, y: 95, of: 1, o: { size: [56, 46, 28, 38] } },
      { kind: 'table', x: 48, y: 191, of: 2, o: { w: 46, h: 13, deep: 15, hex: '#a8703f', on: three, key: 'three' } },
      { kind: vat, x: 216, y: 166, of: 3, o: { size: [60, 48, 30, 40] } },
      { kind: press, x: 276, y: 166, of: 4, o: { size: [36, 66, 18, 58] } },
      { kind: 'stool', x: 84, y: 189, o: { seat: '#5f86a4' } }, { kind: 'stool', x: 24, y: 212, o: { seat: '#c9603f' } },
      { kind: hatch, x: 180, y: 120, flat: true, o: { size: [56, 40, 28, 33] } },
      { kind: 'rug', x: 132, y: 212, flat: true, o: { w: 42, h: 15, hex: '#5f86a4' } },
      { kind: 'hanging', x: 115, y: 206, up: 128, o: { hex: '#5f86a4' } }, { kind: 'hanging', x: 187, y: 186, up: 118, o: { hex: '#5f86a4' } },
    ],
    decor(p) {
      // The door of the cellar, with the marks of a growing child on its frame, and the shelf of cups.
      p.plank(121, 22, 24, 50, WOOD, 3); board(p, 124, 25, 18, 47, '#5f86a4', { v: 3, step: 6, along: false }); p.ball(139, 50, 1.6, 1.6, GOLD); p.fill(124, 34, 18, 2, IRON, 2); p.fill(124, 60, 18, 2, IRON, 2)
      range(6, n => p.fill(n % 2 ? 145 : 144, 66 - n * 5 + (n > 3 ? 2 : 0), n % 2 ? 4 : 6, 1, n === 5 ? RED : DARK, 2))
      p.plank(22, 46, 52, 3, WOOD, 4); range(4, n => { const h = [8, 7, 7, 4][n], x = 26 + n * 12; p.fill(x, 46 - h, h > 5 ? 7 : 5, h, ['#5f86a4', '#c9603f', CREAM, HONEY][n], 4); p.fill(x + (h > 5 ? 5 : 3), 46 - h, 2, h, ['#5f86a4', '#c9603f', CREAM, HONEY][n], 2) })
      // The kite that waits for wind.
      p.poly([[42, 20], [51, 27], [42, 40], [33, 27]], '#c9603f', (x, y) => (x < 42) === (y < 27) ? 5 : 3); p.line(42, 20, 42, 40, CREAM, 4); p.line(42, 40, 49, 43, CREAM, 5)
    },
    lamps: [{ x: 100, y: 150, r: 116 }, { x: 196, y: 144, r: 118 }, { x: 216, y: 164, r: 54, color: [255, 170, 90], always: .3, flicker: true }],
    live(E) { stir(E, 216, 166) },
  },
}

// ---- The shepherd ----
function hay(p) { for (let y = -30; y <= 0; y++) for (let x = -23; x <= 23; x++) { const top = 31 - x * x * .035 + Math.sin(x * .9) * 1.5; if (-y > top) continue; const n = hash3(x + y >> 1, x - y >> 2, 4); p.set(x, y, K('#e2b44e')[clamp(Math.round(3.4 - x / 20 + y / -22 - 1 + (n < .25 ? -1.4 : n > .75 ? 1 : 0)), 0, 5)]) } p.edge(); for (const [x, y] of [[-20, -22], [-8, -32], [9, -31], [21, -16]]) p.line(x, y, x + (x < 0 ? -4 : 4), y - 4, '#e2b44e', 5); p.ball(6, -9, 4, 4, RED); p.ball(8, -8, 2.4, 3, '#fff0c8', { flat: .8 }); p.edge(.6).shadow(0, 0, 26, 4) }
function mantel(p, y) { p.ball(-14, y - 4, 4, 4, '#5f86a4'); p.fill(-15, y - 9, 3, 2, DARK, 4); p.fill(-2, y - 7, 4, 7, CREAM, 4); p.set(-1, y - 9, K('#ffb84a')[5]); for (const x of [10, 16]) { p.fill(x, y + 6, 4, 6, '#d9b03c', 4); p.fill(x, y + 11, 6, 2, '#d9b03c', 3); p.fill(x, y + 6, 4, 1, '#d9b03c', 5) } }
function twelve(p, y) { range(12, k => { const x = -17 + k % 6 * 5, v = y - 1 + Math.floor(k / 6) * 5 - 3; p.fill(x, v, 4, 3, '#e8b866', 5); p.fill(x, v + 2, 4, 1, '#a86a30', 3) }); p.ball(17, y - 3, 5, 4, '#c9803f') }
function nest(p) { p.ball(0, -7, 15, 9, '#cfa04c'); p.ball(0, -9, 12, 6, WOOL, { flat: .5 }); p.ball(1, -8, 7, 3, '#cfc2ac', { flat: .6 }); range(9, k => p.line(-13 + k * 3, -3, -11 + k * 3, 0, '#cfa04c', k % 2 ? 5 : 2)); p.ball(11, -5, 2.4, 2.4, HONEY); p.edge().shadow(0, 0, 17, 4) }
// The bells sway one after another when somebody comes to them or the nest is touched.
function bells(E, x, y) { const a = E.since(4); if (a > 2.4) return; E.put(9970, () => range(6, k => { const q = (a - k * .12) * 5; if (q > 0 && q < 6) { E.c.globalAlpha = Math.max(0, 1 - q / 6); E.rect(x - 28 + k * 11 + Math.sin(q * 3) * 2, y + 24 - q, 2, 2, '#fff2b0') } E.c.globalAlpha = 1 })) }

// ---- The herbs ----
function remedies(p, y) { range(6, k => { const x = -27 + k * 11, h = [9, 7, 11, 6, 9, 8][k]; p.fill(x, y - h, 6, h, ['#7fae8c', '#d9a85a', '#b79cd0', '#c9775a', '#8fbcc0', '#e0c070'][k], 4); p.fill(x + 4, y - h, 2, h, ['#7fae8c', '#d9a85a', '#b79cd0', '#c9775a', '#8fbcc0', '#e0c070'][k], 2); p.fill(x, y - h - 2, 6, 2, DARK, 4) }) }
function scales(p) { p.fill(-6, -3, 13, 3, GOLD, 3); p.fill(0, -20, 2, 18, GOLD, 4); p.line(-13, -17, 14, -20, GOLD, 5, 2); for (const [x, y] of [[-13, -7], [14, -10]]) { p.line(x, y - 10, x - 5, y, GOLD, 2); p.line(x, y - 10, x + 5, y, GOLD, 2); p.fill(x - 6, y, 13, 2, GOLD, 4); p.fill(x - 4, y + 2, 9, 1, GOLD, 2) } p.leaves([[-15, -10, 3], [-11, -10, 3]], LEAF, 3); p.ball(14, -13, 4, 3, '#b8b4ac'); p.set(13, -13, K(DARK)[0]); p.set(15, -13, K(DARK)[0]); p.edge(.7) }
function pressed(p) { p.fill(-11, -14, 22, 14, '#fbf3dd', 4); p.fill(-1, -14, 2, 14, '#fbf3dd', 2); p.fill(-11, -1, 22, 2, '#7f5a3c', 2); for (const [x, hex] of [[-6, '#b79cf0'], [6, '#e2697a']]) { p.line(x, -3, x, -9, LEAF, 2); p.ball(x, -10, 2.6, 2.6, hex); p.set(x + 2, -5, K(LEAF)[3]) } p.edge() }
function cauldron(p) {
  rubble(p, -21, -88, 42, 60, '#cfc8b4', 4); rubble(p, -23, -10, 46, 10, '#a89a88', 6); for (let j = -34; j < -8; j++) for (let i = -17; i < 18; i++) p.set(i, j, [[48, 30, 30], [70, 40, 34]][j > -16 ? 1 : 0]); p.fill(-24, -38, 48, 4, WOOD, 4); p.fill(-24, -34, 48, 1, WOOD, 1)
  p.edge(); for (let j = 0; j < 17; j++) { const w = 12 + Math.sin(j / 16 * 3) * 3; for (let i = -w; i <= w; i++) p.set(i, -9 - j, K('#4a5560')[i < -w * .5 ? 4 : i < w * .4 ? 2 : 1]) } p.ball(0, -26, 13, 4, '#4a5560'); p.edge().shadow(0, 0, 26, 4)
}
function brew(E, x, y) {
  const hue = (E.count(4) + (E.since(4) < 1.2 ? 1 : 0)) % 2 ? ['#a877d8', '#e0bcff'] : ['#7fbf4c', '#d8f49a'], quick = E.since(4) < 3
  E.put(y + .2, () => { E.rect(x - 10, y - 28, 21, 4, hue[0]); E.rect(x - 8, y - 29, 17, 1, hue[1]); range(quick ? 7 : 3, k => { const q = (E.t * (quick ? 1.3 : .6) + k * .37) % 1; E.c.globalAlpha = 1 - q; E.rect(x - 8 + (k * 7) % 17, y - 29 - q * (quick ? 20 : 7), 2 + k % 2, 2 + k % 2, hue[1]) }); E.c.globalAlpha = 1; range(5, k => E.rect(x - 9 + k * 4, y - 9 - (Math.floor(E.t * 8 + k * 1.7) % 3), 3, 4, k % 2 ? '#ffb03c' : '#ff7a3a')) })
  steam(E, x, y - 32, { rise: 18, y: y + 1 })
}
function ladybird(E, x, y) { const a = E.since(0), fly = a < 4 ? a / 4 : 0, u = x + 6 + (fly ? Math.sin(fly * 9) * 26 : Math.sin(E.t * .2) * 5), v = y - 2 - (fly ? Math.sin(fly * Math.PI) * 26 : 0); E.put(fly ? 9975 : 95.4, () => { E.rect(u - 2, v - 1, 4, 3, '#d8402f'); E.rect(u - 2, v - 1, 1, 1, '#ff8a6a'); E.rect(u, v, 1, 1, '#2b2333'); E.rect(u + 2, v, 1, 2, '#2b2333'); if (fly && Math.floor(E.t * 14) % 2) { E.rect(u - 4, v - 3, 3, 2, '#fff'); E.rect(u + 1, v - 3, 3, 2, '#fff') } }) }
function bunches(p) { p.plank(-38, -4, 76, 4, DARK, 4); range(5, k => { const x = -31 + k * 15.5, hue = ['#8a9f5a', '#b79cd0', '#d9a85a', '#7fae6a', '#c9775a'][k % 5], n = 9 + hash3(k, 1, 4) * 5; p.fill(x - 1, 0, 3, 4, '#c9503f', 4); for (let j = 3; j < n; j++) { const w = 1 + j * .32; for (let i = -w; i <= w; i++) if (hash3(i, j, k) > .15) p.set(x + i, j, K(hue)[clamp(4 - (i > w * .3 ? 2 : 0) - (hash3(i, j, 9) < .3 ? 1 : 0), 0, 5)]) } }); p.edge() }

// ---- The wool ----
function loft(p) {
  // Clouds of wool on the boards, and the wheel with its rope.
  range(9, k => { const x = -138 + k * 26 + hash3(k, 2, 2) * 8, r = 10 + hash3(k, 5, 1) * 6; if (x > 82) return; if (x > -58 && x < -24) return; for (const [a, b, q] of [[0, -r * .5, r], [-r * .8, -r * .2, r * .6], [r * .8, -r * .25, r * .65]]) p.ball(x + a, b, q, q * .75, k % 4 === 3 ? '#e2d2ba' : WOOL) })
  for (const [x, hex] of [[98, '#c9603f'], [112, '#7a5a92'], [126, '#5f8f8a']]) p.ball(x, -5, 7, 6, hex); p.edge()
  board(p, -154, 0, 308, 7, '#c08a54', { v: 4, step: 40 }); p.fill(-154, 6, 308, 2, '#c08a54', 1); for (const x of [-120, -66, 60, 118]) { p.plank(x, 7, 5, 5, DARK, 3) }
  p.edge()
}
function yarn(p) { board(p, -22, -17, 44, 17, '#b98a58', { v: 3, step: 9, along: false }); p.fill(-22, -17, 44, 2, '#b98a58', 5); p.fill(-22, -3, 44, 3, '#b98a58', 1); p.edge(); range(10, k => { const x = -17 + k % 5 * 8.6, y = -20 - Math.floor(k / 5) * 7 + k % 2, hex = ['#fffaf0', '#f4e8cc', '#eadcc0', '#fff4e0', '#f0e4d4'][k % 5]; p.ball(x, y, 5, 5, hex); p.line(x - 3, y - 1, x + 2, y + 2, hex, 2); p.line(x - 1, y - 3, x + 3, y, hex, 2) }); p.edge().shadow(0, 0, 25, 4) }
function loom(p) {
  for (const x of [-35, 31]) { p.post(x, -62, 5, 62, '#a8703f', .2); p.fill(x - 2, -3, 9, 3, DARK, 2) } p.plank(-37, -64, 75, 5, '#a8703f', 4); p.edge()
  for (let j = -58; j < -16; j++) for (let i = -28; i <= 28; i++) { const woven = j > -38; p.set(i, j, woven ? K([WOOL, '#c9603f', WOOL, '#7a5a92', HONEY, '#5f8f8a'][Math.floor((j + 38) / 4) % 6])[(i + j) % 2 ? 4 : 3] : i % 2 ? K('#efe2c8')[4] : K(DARK)[2]) }
  p.plank(-32, -42, 65, 4, WOOD, 4); range(12, k => { p.line(-2 + k * 2.6, -41, -2 + k * 2.6, -40, CREAM, 5) }); p.plank(-33, -17, 67, 6, '#a8703f', 4); p.fill(-33, -12, 67, 1, '#a8703f', 1); for (const x of [-10, 4]) { p.plank(x, -5, 9, 4, WOOD, 4) } p.edge().shadow(0, 0, 39, 4)
}
function rack(p) { for (const x of [-34, 31]) { p.line(x, -40, x - 4, 0, WOOD, 4, 3); p.line(x, -40, x + 4, 0, WOOD, 2, 2) } p.plank(-37, -42, 74, 3, WOOD, 4); p.plank(-36, -22, 72, 3, WOOD, 3); p.edge(); range(5, k => { const x = -26 + k * 13; for (const [a, b, r] of [[0, -34, 6], [-3, -28, 4], [4, -29, 4]]) p.ball(x + a, b, r, r * 1.1, k % 2 ? '#eadcc0' : WOOL) }); range(4, k => p.ball(-20 + k * 13, -15, 5, 5, WOOL)); p.edge().shadow(0, 0, 37, 4) }
function sparks(E, x, y) { const a = E.since(2), n = a < 2 ? 9 : 1; E.put(y + .3, () => range(n, k => { const q = Math.floor(E.t * (n > 1 ? 9 : 1.3) + k * 3), on = hash3(q, k, 3); if (n === 1 && on > .3) return; const u = x - 28 + hash3(q, k, 1) * 56, v = y - 40 + hash3(q, k, 2) * 24; E.rect(u, v, 1, 3, '#fff6b0'); E.rect(u - 1, v + 1, 3, 1, '#ffe05a'); E.rect(u + 1, v + 3, 1, 2, '#ffe05a') })) }
function snow(E, x, y) { const a = E.since(3); if (a < 5) E.put(9960, () => range(16, k => { const q = (a - hash3(k, 1, 1) * 1.6) / 3; if (q < 0 || q > 1) return; const u = x + (hash3(k, 2, 1) - .5) * 60 + Math.sin(q * 7 + k) * 5, v = y + q * (70 + hash3(k, 3, 1) * 24), r = 2 + k % 3; E.c.globalAlpha = Math.min(1, (1 - q) * 3); E.rect(u, v, r + 1, r, '#fffaf0'); E.rect(u, v + r - 1, r + 1, 1, '#d9cbb4') })); E.c.globalAlpha = 1 }
function spinning(p) { for (const [a, b] of [[-14, -18], [4, 16]]) p.line((a + b) / 2, -14, b, 0, WOOD, 3, 3); p.plank(-20, -17, 38, 4, WOOD, 4); for (let a = 0; a < 6.28; a += .03) { p.set(8 + Math.cos(a) * 14, -30 + Math.sin(a) * 14, K(WOOD)[Math.sin(a) < 0 ? 5 : 3]); p.set(8 + Math.cos(a) * 13, -30 + Math.sin(a) * 13, K(WOOD)[2]) } range(4, k => { const a = k * .785 + .3; p.line(8 - Math.cos(a) * 12, -30 - Math.sin(a) * 12, 8 + Math.cos(a) * 12, -30 + Math.sin(a) * 12, WOOD, 3) }); p.ball(8, -30, 2.4, 2.4, GOLD); p.fill(-17, -36, 3, 20, WOOD, 3); p.ball(-16, -38, 6, 7, WOOL); p.line(-12, -38, 6, -44, WOOL, 5); p.edge().shadow(0, 0, 21, 4) }
function basketOfWool(p) { for (let j = 0; j < 12; j++) for (let i = -10; i <= 10; i++) p.set(i, -j, K(TAN)[((i + 40 >> 1) + (j >> 1)) % 2 ? 4 : 2]); p.edge(); p.ball(-4, -14, 6, 5, WOOL); p.ball(4, -14, 6, 5, '#eadcc0'); p.ball(0, -18, 5, 4, WOOL); p.edge().shadow(0, 0, 12, 3) }

// ---- The dog ----
function basket(p) { p.ball(0, -8, 22, 10, '#b4814c'); for (let k = -20; k < 21; k += 4) p.line(k, -7, k + 2, 1, '#b4814c', 1); p.ball(0, -11, 18, 7, '#c9603f', { flat: .4 }); for (let a = 0; a < 6; a += .05) p.set(Math.cos(a) * (12 - a), -11 + Math.sin(a) * (5 - a * .5), K('#c9603f')[1]); p.edge().shadow(0, 0, 24, 4) }
// The worn bell lies in the bed. Touched, it hops out, rolls to the dog's door, knocks and comes back.
// The door swings only when the text above it has gone (2.4 s).
function bellAndFlap(E) {
  const a = E.since(0), KNOCK = 2.5, BED = [193, 131], DOOR = [122, 79]
  const out = clamp((a - .9) / 1.5, 0, 1), back = clamp((a - 4) / 1.5, 0, 1), q = a > 5.6 ? 0 : out - back, ease = q * q * (3 - 2 * q)
  const hop = a < .8 ? Math.abs(Math.sin(a / .8 * Math.PI * 2)) * (a < .4 ? 10 : 5) : back > .85 && back < 1 ? Math.sin((back - .85) / .15 * Math.PI) * 6 : 0
  const x = Math.round(BED[0] + (DOOR[0] - BED[0]) * ease), y = Math.round(BED[1] + (DOOR[1] - BED[1]) * ease + Math.sin(ease * Math.PI) * 9), turn = Math.floor(ease * 22) % 4
  E.put(q > .04 ? y + 3 : 142.2, () => {
    if (q > .04) { E.c.globalAlpha = .3; E.rect(x - 3, y + 2, 7, 2, '#182739'); E.c.globalAlpha = 1 }
    const v = y - Math.round(hop)
    E.rect(x - 3, v - 4, 7, 8, '#7a4a18'); E.rect(x - 4, v - 3, 9, 6, '#7a4a18'); E.rect(x - 2, v - 3, 5, 6, '#e2a83c'); E.rect(x - 3, v - 2, 7, 4, '#e2a83c'); E.rect(x - 2, v - 2, 2, 2, '#ffe9a0')
    E.rect([x, x + 1, x, x - 1][turn], [v + 1, v, v - 2, v][turn], 1, 2, '#6b4220')
  })
  // The flap hangs from its upper edge: swinging, it shows the light of the yard under it.
  const s = a - KNOCK, wide = s > 0 && s < 3 ? Math.abs(Math.sin(s * 5)) * (1 - s / 3) : 0, h = 16 - Math.round(wide * 10)
  E.put(72.1, () => {
    if (h < 16) { E.rect(111, 56, 22, 16, E.S.night > .5 ? '#2c4460' : '#a9d6a0'); E.rect(111, 69, 22, 3, E.S.night > .5 ? '#22384a' : '#6fa860') }
    E.rect(111, 56, 22, h, '#b8804c'); E.rect(111, 56, 22, 1, '#e0b078'); E.rect(111, 55 + h, 22, 1, '#5a3826')
    const p = Math.round(h * .3); E.rect(119, 57 + p + 2, 6, Math.max(1, h * .25 | 0), '#5a3826')
    if (h > 9) for (const [u, v] of [[117, 1], [120, 0], [123, 0], [126, 1]]) E.rect(u, 56 + p + v - 1, 2, 2, '#5a3826')
  })
  if (s > 0 && s < 1.6) notes(E, 122, 50, s)
}
function crooks(p) { p.plank(-22, -12, 44, 12, WOOD, 3); p.fill(-22, -12, 44, 2, WOOD, 5); p.edge(); for (const [x, h, hex] of [[-13, 56, TAN], [1, 50, '#a8703f'], [14, 34, '#d9a45a']]) { p.line(x, -9, x, -h, hex, 4, 2); p.line(x + 2, -9, x + 2, -h, hex, 2); for (let a = 3.1; a < 6.8; a += .08) { p.set(x + 6 + Math.cos(a) * 5, -h + Math.sin(a) * 5, K(hex)[5]); p.set(x + 6 + Math.cos(a) * 4, -h + Math.sin(a) * 4, K(hex)[3]) } } for (const y of [-31, -27, -24]) p.fill(14, y, 2, 1, DARK, 0); p.edge().shadow(0, 0, 25, 4) }
function bowls(p) { for (const [x, r, hex, food] of [[-7, 11, '#5f86a4', '#a8703f'], [14, 7, WOOL, '#d9b27c']]) { for (let j = 0; j < 7; j++) for (let i = -r + j * .2; i <= r - j * .2; i++) p.set(x + i, -6 + j, K(hex)[i < -r * .4 ? 5 : i < r * .4 ? 3 : 2]); p.ball(x, -6, r, 3, hex); p.ball(x, -6, r - 2, 2, food, { flat: .5 }) } p.ball(-8, -8, 3, 2, '#c9905a'); p.edge().shadow(0, 0, 22, 4) }
function cups(p, y) { for (const [x, hex] of [[-20, '#5f86a4'], [-8, '#c9603f']]) { p.fill(x, y - 8, 8, 8, hex, 4); p.fill(x + 6, y - 8, 2, 8, hex, 2); p.fill(x + 8, y - 6, 2, 4, hex, 3) } p.line(-6, y - 8, -4, y - 12, CREAM, 5, 2); p.line(-3, y - 8, -1, y - 11, CREAM, 5, 2); p.fill(8, y - 13, 14, 13, GOLD, 3); p.fill(10, y - 11, 10, 9, '#a9d4e0', 4); p.ball(13, y - 4, 2, 3, '#c9603f'); p.ball(17, y - 4, 3, 2, '#d9a85a') }
function armchair(p) { const C = '#5f8f7a'; for (let j = 0; j < 32; j++) { const w = 15 - (j > 27 ? (j - 27) * 1.2 : 0); for (let i = -w; i <= w; i++) p.set(i, -6 - j, K(C)[clamp(4 - (i > w * .5 ? 1 : 0) - (j < 14 ? 1 : 0) - ((i + 40) % 8 === 0 && j % 7 === 3 ? 2 : 0), 0, 5)]) } p.ball(0, -13, 11, 4, '#7fae96'); p.ball(0, -14, 6, 2, C, { flat: 1 }); for (const x of [-18, 12]) { for (let j = 0; j < 17; j++) for (let i = 0; i < 7; i++) p.set(x + i, -3 - j, K(C)[j > 14 ? 5 : i === 0 ? 5 : i > 4 ? 2 : 3]) } p.fill(-12, -9, 24, 6, C, 3); p.fill(-12, -4, 24, 1, C, 1); for (const x of [-16, 13]) p.fill(x, -3, 4, 4, DARK, 3); p.poly([[2, -38], [14, -38], [15, -24], [4, -24]], '#c9603f', (x, y) => (x + y & 3) === 0 ? 5 : 3); p.edge().shadow(0, 0, 21, 4) }

// ---- The cheese ----
function three(p, y) { p.ball(-14, y - 1, 5, 3, WOOL); p.ball(-14, y - 2, 4, 2, '#e2a83c', { flat: .7 }); p.ball(0, y + 2, 5, 3, WOOL); p.ball(0, y + 1, 4, 2, '#e2a83c', { flat: .7 }); p.ball(13, y - 2, 5, 4, '#5f86a4'); p.fill(8, y + 1, 11, 1, '#5f86a4', 1); p.poly([[3, y - 6], [12, y - 7], [13, y - 3], [4, y - 3]], CREAM, 5); p.line(6, y - 5, 10, y - 4, RED, 3) }
function churns(p) { for (const x of [-12, 11]) { for (let j = 0; j < 30; j++) { const w = j < 19 ? 9 : j < 24 ? 9 - (j - 18) : 5 + (j > 27 ? 1 : 0); for (let i = -w; i <= w; i++) p.set(x + i, -j, K('#b4c0c4')[i < -w * .5 ? 5 : i < 0 ? 4 : i < w * .5 ? 3 : 1]) } p.fill(x - 9, -15, 19, 2, '#5f86a4', 3); for (let k = 0; k < 5; k++) p.set(x - 6 + k * 3, -6 - k * 13 % 11, K('#e8f8ff')[5]) } p.edge().shadow(0, 0, 24, 4) }
function vat(p) {
  rubble(p, -22, -9, 44, 9, '#8f8a84', 4); p.fill(-8, -8, 16, 7, '#4a2430', 2); p.edge()
  for (let j = 0; j < 20; j++) { const w = 17 + Math.sin(j / 19 * 2.6) * 5; for (let i = -w; i <= w; i++) p.set(i, -9 - j, K('#cf7a45')[i < -w * .6 ? 4 : i < -w * .3 ? 5 : i < w * .4 ? 3 : 2]) } for (let i = -20; i < 21; i += 5) p.set(i, -24, K('#cf7a45')[0])
  p.ball(0, -29, 22, 6, '#cf7a45'); p.ball(0, -29, 19, 4.6, '#fff6dc', { flat: .8 }); p.edge().shadow(0, 0, 25, 5)
}
function stir(E, x, y) {
  const a = E.since(3), quick = a < 4, q = E.t * .5 + (quick ? a * 4 : E.count(3) * 16)
  E.put(y + .2, () => { range(2, k => { const r = 5 + k * 6; for (let n = 0; n < 5; n++) { const b = q + k * 2 + n * .22; E.rect(x + Math.cos(b) * r - 1, y - 29 + Math.sin(b) * r * .22, 3, 1, '#e2cfa0') } }); const u = x + Math.cos(q) * 9, v = y - 29 + Math.sin(q) * 2; range(15, k => E.rect(u + k * .5, v - k * 1.6, 2, 2, k % 2 ? '#a8703f' : '#c08a54')); range(3, k => E.rect(x - 6 + k * 5, y - 4 - Math.floor(E.t * 8 + k * 1.7) % 3, 3, 4, k % 2 ? '#ffb03c' : '#ff7a3a')) })
  steam(E, x - 6, y - 34, { rise: 20, y: y + 1 })
}
function press(p) { for (const x of [-13, 10]) p.post(x, -48, 4, 48, WOOD, .1); p.plank(-15, -50, 31, 4, WOOD, 4); p.plank(-14, -12, 29, 5, WOOD, 4); p.edge(); p.fill(-8, -20, 17, 8, HONEY, 4); p.fill(-8, -13, 17, 1, HONEY, 1); p.plank(-10, -23, 21, 3, WOOD, 4); p.ball(0, -31, 9, 8, '#a9a49c'); for (const u of [-4, 3]) p.fill(u, -33, 2, 1, DARK, 0); p.fill(-2, -29, 4, 1, DARK, 0); p.edge().shadow(0, 0, 17, 4) }
// The way down to the cheeses: two blue leaves like the cellar door, in a rim of light stone, with long
// hinges, a rope ring on each and a painted piece of cheese; the light from below shows between them.
function hatch(p) {
  p.fill(-25, -30, 50, 31, '#cfcabb', 3)
  range(7, k => { for (const y of [-30, -3]) { const x = -25 + k * 7 + (y < -9 ? 0 : 3); p.fill(x, y, 1, 4, '#cfcabb', 1); p.fill(x + 1, y, Math.min(5, 23 - x), 1, '#cfcabb', 5) } })
  range(3, k => { for (const x of [-25, 21]) p.fill(x, -23 + k * 7, 4, 1, '#cfcabb', 1) })
  p.fill(-21, -26, 42, 23, '#2b2333', 1); p.fill(-1, -25, 2, 21, '#ffcf6a', 5)
  for (const d of [-1, 1]) {
    const x = d < 0 ? -20 : 2
    board(p, x, -25, 18, 21, '#5f86a4', { v: 3, step: 6, along: false, seed: d + 3 }); p.fill(x, -25, 18, 1, '#5f86a4', 5); p.fill(x, -5, 18, 1, '#5f86a4', 1)
    for (const y of [-22, -9]) { p.fill(d < 0 ? x : x + 5, y, 13, 2, IRON, 1); p.fill(d < 0 ? x : x + 5, y, 13, 1, IRON, 4); p.fill(d < 0 ? x : x + 16, y - 1, 2, 4, IRON, 3) }
    for (const [u, v] of [[-1, 0], [1, 0], [0, -2], [0, 2], [-1, -1], [1, 1], [-1, 1], [1, -1]]) p.set((d < 0 ? -5 : 5) + u, -15 + v, K('#f0d9a0')[v > 0 ? 3 : 5])
  }
  p.poly([[-19, -12], [-10, -19], [-10, -12]], HONEY, (x, y) => y > -14 ? 3 : 5); for (const [x, y] of [[-12, -15], [-15, -13], [-11, -17]]) p.set(x, y, K(HONEY)[1])
  p.edge(.6)
}
