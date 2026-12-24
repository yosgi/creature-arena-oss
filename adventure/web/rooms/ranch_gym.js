// The Wind gym (牧风道馆): the inside of the great barn of the ranch. Light falls through the gable on a
// round of planks and hay, the sled meadow lies in the middle, the wind of the roof mills turns blades,
// pinwheels and chimes. What the room looks like; its puzzle and leader are drawn by gym_wind.js.
import { WALLS } from './shell.js'
import { WOOD, DARK, CREAM, RED, LEAF, IRON, BRASS, TAN, board, block, panels } from './pieces.js'
import { T, STRAW, ROPE, Pix, K, clamp, hash3, bayer, range, mid, step, cellsOf, stamp, patch, grass, strewn, tufts, mud, hay, heap, BALES, rail, railBox, ropes, podium, blades, pillar, notice, lantern, wallLamp } from './gym_kit.js'

const FRONT = 72, W = 600, C = W / 2, LOFT = 6
export const CLOTH = ['#e8604a', '#4f8fc0', '#f2b45c', '#6fb36a'], BEAM = '#6f4634'
const MEADOW = 'hbmsg', isMeadow = k => MEADOW.includes(k)

// Boards of the threshing floor, grass of the meadow, trodden earth under the store of hay.
function ground(x, y, F, rows) {
  const k = rows[Math.floor(y / T)]?.[Math.floor(x / T)] || '#'
  if (isMeadow(k)) return [grass(x, y), '#86ad4c']
  if (k === 'f') return [strewn(x, y, 3) - .6, '#b08a4e']
  if (k === '=') return [1.4 + (patch(x, y, 7, 4) - .5) * 1.6 + (hash3(x >> 1, y, 6) > .85 ? 1 : 0), '#7a5a40']
  const row = Math.floor(y / 12), a = x + hash3(row, 3, 2) * 90 | 0, n = Math.floor(a / 78), e = a % 78, tone = hash3(n, row, 6), b = y - row * 12
  let v = b === 11 || e === 0 ? 1.2 : (b === 0 ? 4 : 3) + (tone < .3 ? -.55 : tone > .8 ? .5 : 0) - (hash3((x + row * 7) >> 3, y, 5) < .16 ? .8 : 0)
  if ((e === 3 || e === 75) && (b === 3 || b === 8)) v = 1
  const straw = hash3((x + y) >> 2, y, 8) < .012 + Math.max(0, patch(x, y, 38, 7) - .6) * .5
  return straw ? [4 + (x & 1), STRAW] : [v + (bayer(x & 3, y & 3) - .5) * .5, '#b87f50']
}

function* decor(p, plan, rows) {
  // ---- The wall: loft, braces, tools ----
  const rake = x => FRONT - plan.highAt(x)
  // The gable catches light: the boards near the window are brighter.
  const G = K('#a9603c')
  for (let y = -92; y < LOFT; y++) { if (y % 4 === 0) yield; for (let x = 16; x < W - 16; x++) { if (y < rake(x) + 6) continue; const d = Math.hypot((x - C) * .7, (y + 26) * 1.2), k = 1 - d / 120; if (k > 0 && k + (bayer(x & 3, y & 3) - .5) * .4 > .42) { const v = WALLS.planks(x, FRONT - y, 0, { step: 11 }); p.set(x, y, step(G, v + 1)) } } }
  yield
  for (const s of [-1, 1]) {
    // Struts from the posts to the rafters.
    for (const [a, b, c, d] of [[C + s * 56, LOFT, C + s * 100, rake(C + s * 100) + 4], [C + s * 196, LOFT, C + s * 168, rake(C + s * 168) + 4]]) { p.line(a, b, c, d, BEAM, 1, 7); p.line(a - 1, b, c - 1, d, BEAM, 3, 5); p.line(a - 3, b, c - 3, d, BEAM, 5, 1) }
  }
  // Hay stays below the rafters.
  const roof = Object.create(p, { set: { value: (x, y, c) => y > rake(Math.round(x)) + 5 && x > 15 && x < W - 15 && p.set(x, y, c) } })
  // The loft: a floor on joists, full of hay on both sides, open in the middle for the light.
  for (const [x, w, h, k] of [[78, 124, 23, 3], [150, 84, 30, 5], [212, 52, 17, 7], [524, 122, 24, 11], [446, 90, 31, 13], [388, 50, 16, 17], [40, 48, 9, 19], [560, 48, 9, 23]]) { heap(roof, x, LOFT, w, h, k); yield }
  yield
  for (const [kind, x] of [['drum', 104], ['roll', 494], ['two', 380], ['square', 222]]) { const q = new Pix(56, 48, 26, 40); BALES[kind](q); stamp(p, q, x, LOFT); yield }
  // A pitchfork in the hay.
  p.line(141, -24, 134, LOFT - 6, '#c79a5c', 4, 2); for (const u of [-4, 0, 4]) p.line(142 + u, -34, 141 + u * .6, -24, IRON, 4)
  p.plank(15, LOFT, W - 30, 5, '#a8704a', 4); p.fill(15, LOFT + 5, W - 30, 4, BEAM, 1)
  for (let x = 24; x < W - 20; x += 24) { p.fill(x, LOFT + 4, 8, 6, BEAM, 3); p.fill(x, LOFT + 4, 8, 1, BEAM, 5); p.fill(x + 7, LOFT + 4, 1, 6, BEAM, 0) }
  for (let y = LOFT + 9; y < LOFT + 17; y++) for (let x = 16; x < W - 16; x++) if (bayer(x & 3, y & 3) > (y - LOFT - 9) / 8) darken(p, x, y, .74)
  yield
  // Fringe of hay over the edge.
  range(90, k => { const x = 18 + hash3(k, 4, 2) * (W - 36); if (Math.abs(x - C) < 66) return; p.line(x, LOFT, x + 2 - hash3(k, 5, 2) * 4, LOFT + 3 + hash3(k, 6, 2) * 6, STRAW, k % 3 ? 4 : 2) })
  yield
  // Below: rakes, a wheel, harness and horseshoes; ribbons of past winners.
  const tool = (x, hex, head) => { p.line(x, 22, x + 5, 68, hex, 4, 2); p.line(x + 1, 22, x + 6, 68, hex, 2, 1); head(x) }
  tool(78, '#c79a5c', x => { p.fill(x - 8, 20, 17, 3, '#c79a5c', 3); range(6, k => p.fill(x - 8 + k * 3, 23, 1, 4, DARK, 2)) })
  tool(94, '#b98a56', x => { for (const u of [-4, 0, 4]) p.line(x + u, 18, x + u, 27, IRON, 4); p.fill(x - 4, 27, 9, 2, IRON, 3) })
  for (let a = 0; a < 6.29; a += .02) for (const [d, v] of [[17, 1], [16, 4], [15, 3], [14, 1]]) p.set(212 + Math.cos(a) * d, 40 + Math.sin(a) * d, step(K('#a8704a'), v))
  range(8, k => { const a = k * .7854; p.line(212, 40, 212 + Math.cos(a) * 14, 40 + Math.sin(a) * 14, '#a8704a', k < 4 ? 4 : 2, 2) }); p.ball(212, 40, 3.6, 3.6, IRON)
  range(3, k => { const x = 28 + k * 13, y = 30 + k % 2 * 5; for (let a = .7; a < 5.6; a += .1) { p.set(x + Math.sin(a) * 4.4, y + Math.cos(a) * 5, K(IRON)[4]); p.set(x + Math.sin(a) * 3.4, y + Math.cos(a) * 4, K(IRON)[2]) } })
  range(5, k => { const x = 492 + k * 13; p.ball(x, 30, 4, 4, CLOTH[k % 4]); p.ball(x, 30, 1.8, 1.8, '#fff1d0', { lo: 4 }); p.line(x - 1, 34, x - 3, 41, CLOTH[k % 4], 3, 2); p.line(x + 1, 34, x + 2, 42, CLOTH[k % 4], 2, 2) })
  yield
  // ---- The floor ----
  // A sill of oak around the meadow, and around the store and the trench of the boardwalk.
  sill(p, 96, 192, 456, 384); yield
  { const all = cellsOf(rows, 'hbsg'); for (let n = 0; n < all.length; n += 24) { tufts(p, all.slice(n, n + 24), 3); yield } }
  for (const [x, y] of cellsOf(rows, 'b')) if (y > 7) for (let j = -9; j < 10; j++) for (let i = -17; i < 18; i++) if ((i / 17) ** 2 + (j / 9) ** 2 < 1 && hash3((i + j) >> 1, j, x) < .45) p.set(mid(x) + i, mid(y) + 6 + j, K(STRAW)[hash3(i, j, 4) < .5 ? 3 : 1])
  for (const [n, [x, y]] of cellsOf(rows, 'm').entries()) { mud(p, mid(x), mid(y), 14, 10, n + 2); yield }
  // Where the sled starts: a mat of straw with an arrow into the meadow.
  for (const [x, y] of cellsOf(rows, 's')) { const u = x * T, v = y * T; board(p, u - 1, v + 1, 26, 25, '#dcae5c', { step: 4 }); for (let j = 0; j < 25; j += 2) for (const e of [0, 25]) p.set(u - 1 + e, v + 1 + j, K(RED)[3]); p.fill(u - 1, v + 1, 26, 2, RED, 3); p.fill(u - 1, v + 24, 26, 2, RED, 3) }
  yield
  // The round of the leader: planks like the spokes of a wheel, a ring of hay, ribbons.
  yield* podium(p, C, 110, 80, 31, 7, '#8a5238', (x, y, d) => {
    const a = Math.atan2(y * 2.58, x), n = (a / 6.2832 + 1) * 28, ray = (n % 1) * d * 18
    if (d > .8) return [2.9 + (hash3((x + y) >> 2, y, 4) > .7 ? 1.3 : hash3(x >> 2, y, 5) < .24 ? -1.4 : 0) - x / 160 - y / 60, STRAW]
    if (d > .77) return [y < 0 ? .6 : 4.6, DARK]
    if (Math.abs(d - .5) < .022) return [4, '#fff1d0']
    if (d < .24) { const q = ((a / 6.2832 * 4 + d * 2.4) % 1 + 1) % 1; return [q < .5 ? 3.4 : 4, q < .5 ? '#e8604a' : '#fff1d0'] }
    return [ray < 1.2 ? 1.2 : 3 + (hash3(Math.floor(n), 3, 5) - .5) * 1.6 + (d > .5 ? -.4 : .4), '#c89058']
  })
  range(14, k => { const a = k * .4488 + .2, x = C + Math.cos(a) * 72, y = 110 + Math.sin(a) * 28; p.line(x, y - 2, x + Math.cos(a) * 9, y + 3, CLOTH[k % 4], 4, 2); p.ball(x, y - 1, 2, 1.6, CLOTH[k % 4]) })
  yield
  // The mat at the door with the sign of the gym, and a runner from it to the meadow.
  for (let y = 438; y < 498; y++) for (let x = 262; x < 338; x++) { const a = Math.min(x - 262, 337 - x), b = Math.min(y - 438, 497 - y), e = Math.min(a, b), weave = (x + y) & 1 ? 0 : -.6, d = Math.hypot(x - 300, (y - 468) * 1.15), q = ((Math.atan2(y - 468, x - 300) / 6.2832 * 4 + d * .03) % 1 + 1) % 1; const [v, hex] = e < 1 ? [1, '#8f4632'] : e < 4 ? [3.4, '#fff1d0'] : e < 6 ? [2, '#8f4632'] : d < 20 && d > 3 && q < .55 ? [4, '#fff1d0'] : d <= 3 ? [4, BRASS] : [3, '#c0563c']; p.set(x, y, step(K(hex), v + weave)) }
}
function darken(p, x, y, k) { const o = ((y + p.ay) * p.w + x + p.ax) * 4; for (let q = 0; q < 3; q++) p.data[o + q] *= k }
function sill(p, x0, y0, x1, y1) {
  const R = K('#8d5c3e')
  for (let y = y0 - 4; y < y1 + 4; y++) for (let x = x0 - 4; x < x1 + 4; x++) {
    const d = Math.min(x - x0, y - y0, x1 - 1 - x, y1 - 1 - y); if (d >= 1 + (hash3(x >> 1, y >> 1, 4) < .4 ? 1 : 0)) continue
    p.set(x, y, step(R, (d === -4 ? 1 : d === -3 ? 5 : d >= 0 ? .4 : 3) - (hash3(x >> 3, y >> 3, 7) < .15 ? 1 : 0)))
  }
}

// ---- Pieces of this gym ----
function weather(p) { // the brass instrument that shows the wind
  block(p, -19, 0, 38, 22, 9, WOOD); panels(p, -17, -18, 34, 15, 3, WOOD, BRASS)
  p.post(-2, -48, 4, 20, BRASS, 0); p.ball(0, -30, 9, 3, BRASS); p.ball(0, -31, 6, 1.6, '#fff4d8', { lo: 4 }); p.edge()
  for (let a = 0; a < 6.28; a += .03) { p.set(Math.cos(a) * 15, -50 + Math.sin(a) * 5, K(BRASS)[Math.sin(a) > 0 ? 5 : 2]); p.set(Math.cos(a) * 15, -49 + Math.sin(a) * 5, K(BRASS)[1]) }
  p.shadow(0, 0, 22, 4)
}
function chimeRack(p) {
  for (const u of [-21, 17]) p.post(u, -50, 4, 50, WOOD, .1); p.plank(-24, -53, 48, 4, WOOD, 4); p.plank(-20, -30, 40, 3, WOOD, 3)
  board(p, -20, -13, 40, 8, WOOD); p.fill(-20, -5, 40, 2, WOOD, 1); p.edge()
  for (const [u, v, hex] of [[-12, -49, '#6fc3cf'], [0, -49, '#f2b45c'], [12, -49, '#e58aa8'], [-6, -27, '#9ccf7a'], [7, -27, '#6fc3cf']]) { p.line(u, v, u, v + 4, ROPE, 4); p.ball(u, v + 7, 4, 3.6, hex); p.set(u - 1, v + 5, [255, 255, 255]); p.line(u, v + 11, u, v + 14, ROPE, 4); p.fill(u - 1, v + 14, 3, 4, '#fff4d8', 4) }
  for (const [u, hex] of [[-12, '#e58aa8'], [-2, '#6fc3cf'], [9, '#f2b45c']]) p.ball(u, -16, 4, 3.4, hex)
  p.edge().shadow(0, 0, 24, 4)
}
// The hay store: everything the wind has not carried off yet.
function store(p, { list }) { for (const [kind, x, y] of list) { const q = new Pix(56, 48, 26, 40); BALES[kind](q); stamp(p, q, x, y) } }
function goal(p) { heap(p, 0, 0, 50, 22, 4); heap(p, 6, 0, 34, 27, 9, '#edc65e'); for (const [u, hex] of [[-21, 0], [21, 1]]) { p.post(u - 1, -34, 3, 34, '#fff1d0', 0); for (let j = 0; j < 11; j++) for (let i = 0; i < 13 - Math.abs(j - 5) * 2.2; i++) p.set(u + 2 + i, -34 + j, step(K(CLOTH[hex]), i % 5 === 4 ? 2 : 4)) } p.edge().shadow(0, 0, 27, 5) }
function haystack(p) { heap(p, 0, 0, 62, 40, 6); heap(p, -10, 0, 40, 26, 9, '#d3a545'); heap(p, 14, 0, 32, 20, 3, '#eac25c'); p.edge().shadow(0, 0, 33, 5) }
function rack(p) { // for the bells above the leader
  for (const u of [-70, 65]) { p.post(u, -62, 6, 62, '#8a5238', .15); p.fill(u - 2, -4, 10, 4, '#8a5238', 4); p.line(u + (u < 0 ? 6 : 0), -44, u + (u < 0 ? 20 : -14), -58, '#8a5238', u < 0 ? 4 : 2, 3) }
  p.plank(-76, -66, 152, 6, '#a8643e', 4); for (const u of [-76, 72]) p.fill(u, -68, 4, 10, RED, 3)
  p.edge(); for (let x = -64; x < 62; x += 21) for (let j = 0; j < 9; j++) for (let i = 0; i < 10 - j; i++) p.set(x + 5 + i - 5 + (j >> 1), -60 + j, step(K(CLOTH[(x + 64) / 21 % 4 | 0]), 4 - (i > 6 - j ? 1 : 0)))
  for (const u of [-70, 70]) lantern(p, u, -54)
  p.shadow(-67, 0, 9, 3).shadow(68, 0, 9, 3)
}
function churns(p) { for (const [x, y, s] of [[-12, -5, 1], [4, -7, .9], [13, 0, 1]]) { for (let j = 0; j < 22 * s; j++) { const w = (j < 14 * s ? 7 : j < 18 * s ? 7 - (j - 14 * s) : 4) * s; for (let i = -w; i <= w; i++) p.set(x + i, y - j, step(K('#b9c2c8'), i < -w * .4 ? 4 : i < w * .2 ? 5 : i < w * .7 ? 3 : 1)) } p.fill(x - 5 * s, y - 23 * s, 10 * s, 3, '#b9c2c8', 4); p.edge() } p.shadow(0, 0, 22, 4) }
function trough(p) { block(p, -26, 0, 52, 10, 9, '#9a6844', { step: 9 }); p.fill(-23, -17, 46, 5, '#4f9ab0', 3); p.fill(-18, -16, 15, 1, '#bfe6e8', 5); p.fill(4, -14, 11, 1, '#bfe6e8', 5); p.edge().shadow(0, 0, 29, 4) }

function things(rows) {
  const out = [], front = y => (y + 1) * T - 3, KIND = ['roll', 'sheaves', 'square', 'drum', 'two', 'roll', 'sheaves']
  cellsOf(rows, 'b').filter(q => q[1] > 7).forEach(([x, y], n) => out.push({ kind: BALES[KIND[n % KIND.length]], x: mid(x), y: front(y), o: { size: [56, 48, 26, 40] } }))
  const [[gx, gy]] = cellsOf(rows, 'g'), [[sx]] = cellsOf(rows, 's')
  out.push({ kind: goal, x: mid(gx), y: front(gy) - 3, o: { size: [70, 60, 34, 48] } }, { kind: haystack, x: 9 * T, y: 94, o: { size: [84, 70, 42, 60] } })
  // Fences: north with a gap at the goal, south with a gap at the start.
  const fence = (x, w, y, o = {}) => out.push({ kind: rail, x, y, base: y + (o.low || 0), o: { w, size: railBox(w), flowers: ['#fff4d8', '#e8604a', '#f2b45c'], ...o } })
  fence(96, gx * T - 10 - 96, 192); fence((gx + 1) * T + 10, 456 - (gx + 1) * T - 10, 192)
  fence(96, sx * T - 4 - 96, 388, { h: 9 }); fence((sx + 1) * T + 4, 456 - (sx + 1) * T - 4, 388, { h: 9 }); fence(18, 78, 386, { flowers: null }); fence(456, 48, 386, { flowers: null }); fence(18, 78, 194, { flowers: null }); fence(456, 48, 194, { flowers: null })
  for (const x of [92, 454, 500]) out.push({ kind: sideFence, x, y: 382, base: 200, o: { size: [12, 214, 4, 208], end: x === 500 } })
  // Left: the store. Right: milk, water and a waggon wheel.
  out.push({ kind: store, x: 55, y: 262, o: { key: 'a', size: [92, 90, 46, 80], list: [['square', -20, -12], ['drum', 12, -11], ['roll', -4, -28], ['two', 20, 0], ['square', -14, 2]] } },
    { kind: store, x: 55, y: 372, o: { key: 'b', size: [92, 80, 46, 70], list: [['drum', -18, -10], ['roll', 16, -8], ['sheaves', -20, 2], ['two', 18, 3]] } },
    { kind: churns, x: 478, y: 246, o: { size: [56, 44, 26, 36] } }, { kind: trough, x: 480, y: 310, o: { size: [64, 36, 32, 28], } }, { kind: BALES.two, x: 478, y: 366, o: { size: [56, 48, 26, 40] } })
  for (const [x, y] of [[84, 202], [468, 202]]) out.push({ kind: pillar, x, y, o: { h: 58, w: 8, brace: 0, size: [54, 120, 26, 108] } })
  for (const x of [84, 498]) out.push({ kind: pillar, x, y: 388, o: { size: [54, 120, 26, 108] } })
  for (const y of [226, 266, 306, 346, 382]) out.push({ kind: 'planter', x: 566, y, o: { w: 20, h: 10, deep: 16, hex: '#9a6844', plants: [['#5f9e47', '#e8604a'], ['#7fae4c', '#fff4d8'], ['#5f9e47', '#f2b45c']], seed: y } })
  for (const [x, y] of [[17, 454], [W - 17, 454], [mid(12) - 20, 520], [mid(12) + 20, 520]]) out.push({ kind: wallLamp, x, y, base: 9000, o: { hex: '#7f4a36', size: [24, 40, 12, 32] } })
  out.push({ kind: weather, x: 72, y: 141, of: 0, o: { size: [48, 74, 24, 64] } }, { kind: chimeRack, x: 528, y: 141, of: 1, o: { size: [60, 72, 30, 62] } },
    { kind: rack, x: C, y: 77, o: { size: [170, 86, 85, 76] } }, { kind: notice, x: mid(3), y: 405, o: { size: [44, 46, 22, 40] } },
    { kind: 'ladder', x: 394, y: 79, o: { h: 78, hex: '#c08a54', lean: -8 } })
  return out
}
// A fence seen along its length.
function sideFence(p) { for (let y = -186; y <= 0; y += 3) { p.fill(0, y - 12, 3, 3, CREAM, 3); p.fill(0, y - 12, 1, 3, CREAM, 5) } for (let y = -180; y <= 0; y += 30) { p.post(-1, y - 16, 5, 17, CREAM, .1); p.fill(-1, y - 17, 5, 1, CREAM, 5) } p.edge() }

const GLASS = { frame: '#d3a066', view: 'meadow' }
export const ROOM = {
  gym: true, head: 96,
  wall: { mat: 'planks', hex: '#8f4f37', step: 11, high: x => 68 + (1 - Math.abs(x - C) / 288) * 92, low: { mat: 'stone', hex: '#a39686', h: 11 }, rail: BEAM, beam: BEAM, posts: [104, 180, 244, 356, 420, 496] },
  floor: { mat: ground, hex: '#b87f50' }, cap: '#7f4a36', sill: '#a89a88',
  // The gable is all light; under the loft it is dim, with two small windows.
  windows: [
    { x: 266, y: -62, w: 68, h: 62, shape: 'arch', bars: [4, 3], reach: 128, glow: .95, sill: false, ...GLASS },
    { x: 160, y: -30, w: 30, h: 30, shape: 'round', bars: [1, 1], glow: .6, reach: 60, ...GLASS, view: 'sky' }, { x: 410, y: -30, w: 30, h: 30, shape: 'round', bars: [1, 1], glow: .6, reach: 60, ...GLASS, view: 'sky' },
    { x: 126, y: 26, w: 32, h: 24, bars: [2, 2], glow: .7, ...GLASS }, { x: 442, y: 26, w: 32, h: 24, bars: [2, 2], glow: .7, ...GLASS },
  ],
  skylights: [{ x: 140, y: 120, w: 62, h: 10, base: 196, reach: 150, bars: [2, 2], shaft: false, glow: .62 }, { x: 330, y: 120, w: 62, h: 10, base: 196, reach: 150, bars: [2, 2], shaft: false, glow: .62 }, { x: 250, y: 330, w: 78, h: 10, base: 394, reach: 84, bars: [2, 1], shaft: false, glow: .62 }],
  things, decor,
  lamps: [{ x: C, y: 92, r: 150 }, { x: 92, y: 150, r: 130 }, { x: 476, y: 158, r: 130 }, { x: 92, y: 332, r: 190 }, { x: 476, y: 332, r: 190 }, { x: C, y: 508, r: 130, halo: false }, { x: 34, y: 446, r: 130, halo: false }, { x: W - 34, y: 446, r: 130, halo: false }],
}
