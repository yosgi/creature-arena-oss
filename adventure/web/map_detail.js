// Field details placed by map_detail.py: how they are drawn and move. Shapes are in map_props.js,
// each baked once. This module has ground(), patterns baked into terrain chunks at no cost per
// frame; things(), standing objects with small motions and the creatures living there; and sit(),
// where and how a seated person is drawn (positions come from map_play.py). Reactions depend only
// on time and positions, so all cameras in a frame agree, and asking twice for the same instant
// does not advance anything twice.
import { KINDS, propSprite, shades, TULIP, CHIMES } from './map_props.js'
import { drawEmote, EMOTES } from './emotes.js'
import { HOUSES, MAPS, all } from './maps/index.js'
import { lampAt } from './daylight.js'
import { gap } from './world/arrival.js'

const T = 24, U = x => x * T + 12, V = y => y * T + 21
const TAU = Math.PI * 2, hash = (n, k = 1) => { const s = Math.sin(n * 127.1 + k * 311.7) * 43758.5453; return s - Math.floor(s) }
const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), near = (list, u, v) => { let d = 1e9; for (const [a, b] of list) d = Math.min(d, Math.hypot(a - u, b - v)); return d }
const css = (hex, v) => { const [r, g, b] = shades(hex)[v]; return `rgb(${r},${g},${b})` }

// ---- Sprite cache ----
const pics = new Map(), known = new Set(KINDS)
let spent = 0, stamp = -1, baker = null
const asked = new Map(), failed = new Set()
function keep(key, p) {
  const canvas = document.createElement('canvas')
  canvas.width = p.w; canvas.height = p.h
  canvas.getContext('2d').putImageData(new ImageData(p.data, p.w, p.h), 0, 0)
  const out = { canvas, ax: p.ax, ay: p.ay, w: p.w, h: p.h }
  pics.set(key, out)
  return out
}
// Large trees take tens of ms, so the terrain worker bakes them (see world/terrain_chunks.js) and they appear when
// done. Without a worker, a little is baked per frame. The pictures of a whole map wait in a queue
// here and only a few lie with the worker: what somebody is looking at, and the ground, go first.
let queue = [], posted = 0
const DEEP = 2
function send() { while (baker && posted < DEEP && queue.length) { const [, kind, v] = queue.shift(); posted++; baker.postMessage({ prop: kind, v }) } }
function ask(key, kind, v, first) {
  if (!asked.has(key)) { asked.set(key, first); queue[first ? 'unshift' : 'push']([key, kind, v]) }
  else if (first && !asked.get(key)) { asked.set(key, true); const n = queue.findIndex(q => q[0] === key); if (n > 0) queue.unshift(...queue.splice(n, 1)) }
  send()
}
// p: null when the worker does not know the thing.
export function baked(key, p) { posted = Math.max(0, posted - 1); asked.delete(key); if (p) keep(key, p); else failed.add(key); send() }
export function forget() { baker = null; asked.clear(); queue = []; posted = 0 }
function pic(kind, v = 0, first = true) {
  const key = kind + ':' + v
  if (pics.has(key)) return pics.get(key)
  // A page left open during an update may be told of things it cannot paint yet.
  if (!known.has(kind) || failed.has(key)) return null
  if (first) gap()
  if (baker) { ask(key, kind, v, first); return null }
  if (spent > 5) return null
  const t0 = performance.now(), out = keep(key, propSprite(kind, v))
  spent += performance.now() - t0
  return out
}
// The pictures one thing needs: [kind, variant].
function* parts(kind, v = 0) {
  if (kind === 'pinwheel') for (let f = 0; f < 4; f++) yield [kind, (v % 4) * 4 + f]
  else if (kind === 'leafpile') { yield [kind, v]; yield [kind, v + 3] }
  else if (kind === 'biglog') { yield [kind, 0]; yield ['biglogin', 0] }
  else if (kind === 'castle' || kind === 'cairn' && !v) for (let f = 0; f <= 6; f++) { if (kind === 'cairn' || f < 6) yield [kind, f] }
  else yield [kind, kind === 'cairn' ? 4 + v : v]
  if (kind === 'pavilion') yield ['pavilionroof', 0]
  if (FRONT[kind]) yield [FRONT[kind][0], 0]
}
const standing = (look, buildings) => [...buildings.filter(b => HOUSES[b[2]]).map(([i, j, kind]) => [kind, i, j, 0]), ...look.things || []]
// The look of a region with what its map file moves about itself (its part `moving`), for the painting ahead.
const whole = new WeakMap()
export function lookOf(id, look) {
  const more = MAPS[id]?.moving
  if (!more) return look
  if (!whole.has(look)) whole.set(look, { ...look, things: [...look.things || [], ...more] })
  return whole.get(look)
}
// On entering a region, queue all its sprites, those nearest to `at` (pixels) first, so that they
// are ready when you get there.
export function prepare(look, worker, buildings = [], at = null) {
  baker = worker
  if (!baker) return
  const all = standing(look, buildings), far = at && new Map(all.map(q => [q, Math.hypot(U(q[1]) - at[0], V(q[2]) - at[1])]))
  if (at) all.sort((a, b) => far.get(a) - far.get(b))
  for (const [kind, , , v = 0] of all) for (const [k, n] of parts(kind, v)) pic(k, n, false)
}
// Whether the picture of a building of a map module is painted; true for all others.
export const painted = kind => !HOUSES[kind] || !known.has(kind) || pics.has(kind + ':0') || failed.has(kind + ':0')
// Where the houses stand in the picture: [x0, y0, x1, y1].
export const houseBoxes = buildings => buildings.map(([i, j, kind]) => {
  const [wide, high] = HOUSES[kind] && heightOf(kind) || [kind === 'light' ? 18 : 48, kind === 'light' ? 150 : 90]
  return [U(i) - wide, V(j) - high * .85, U(i) + wide, V(j)] // only the point of the roof is higher
})
// Whether everything around `at` is painted; what is missing there is asked for, before
// everything else when `first`.
export function paintedAround(look, buildings, [x, y], w = 360, h = 230, first = true) {
  let all = true
  for (const [kind, i, j, v = 0] of standing(look, buildings)) {
    if (Math.abs(U(i) - x) > w || y - V(j) > h || V(j) - y > h + 130) continue
    for (const [k, n] of parts(kind, v)) if (known.has(k) && !failed.has(k + ':' + n) && !pic(k, n, first)) all = false
  }
  return all
}
const put = (c, p, u, v) => p && c.drawImage(p.canvas, Math.round(u - p.ax), Math.round(v - p.ay))

// Lamps lit at night in this region, for fx.lighting: [dx, dy, radius, colour, glow], or a list of them. glow: less than 1 where a flame is painted.
const LAMPS = { beacon: [0, -42, 74, '#ffd98a'], lantern: [0, -26, 48, '#ffd08a'], campfire: [0, -8, 88, '#ffae5c', .4], treehouse: [12, -98, 60, '#ffe39a'], pavilion: [48, -34, 74, '#ffd9a0'],
  bigcrystal: [12, -34, 70, '#b9b4ff'], crystal: [0, -14, 34, '#b9b4ff'], chime: [0, -16, 24, '#e2c8ff'], stall: [24, -36, 46, '#ffdf9a'], mushroom: [0, -14, 22, '#ffd6b8'], picnic: [13, -20, 40, '#ffd9a0'] }
Object.assign(LAMPS, all('lamps'))
const lampsOf = (kind, u, v) => { const q = LAMPS[kind] || HOUSES[kind]?.lamps; return !q ? [] : (Array.isArray(q[0]) ? q : [q]).map(([a, b, r, color, glow = 1]) => ({ x: u + a, y: v + b, r, color, glow })) }
export const lights = (look, buildings = []) => [...(look.things || []), ...buildings.map(([i, j, kind]) => [kind, i, j])].flatMap(([kind, i, j]) => lampsOf(kind, U(i), V(j)))

// ---- Ground patterns ----
const FLOWERS = ['#fffdfa', '#ffe27a', '#f59ab5', '#b79cf0']
export const GROUND = {
  ripples(r, x, y, q) { for (let k = 0; k < 3; k++) for (let i = 0; i < 24; i += 2) { const w = (q.x * 24 + i), b = k * 8 + 4 + Math.round(2.4 * Math.sin(w * .11 + (q.y * 3 + k) * 1.3) + Math.sin(w * .043)); if (Math.sin(w * .06 + (q.y * 3 + k) * 2.2) > -.35) { r(x + i, y + b, 2, 1, '#d3ac68'); r(x + i, y + b + 1, 2, 1, '#fbe7b4') } } },
  tideline(r, x, y, q) {
    let d = 9
    for (let j = -2; j <= 2; j++) for (let i = -2; i <= 2; i++) if (q.rows[q.y + j]?.[q.x + i] === '~') d = Math.min(d, Math.max(Math.abs(i), Math.abs(j)))
    if (d !== 2) return
    for (let i = 0; i < 24; i += 3) r(x + i, y + 11 + Math.round(3 * Math.sin((q.x * 24 + i) * .16 + q.y)), 3, 1, '#fff7dfaa')
    if (q.n(1) < .5) { const a = x + 4 + q.n(2) * 14, b = y + 6 + q.n(3) * 10, c = ['#f2a59a', '#fdf3e2', '#c98ad0'][q.n(4) * 3 | 0]; r(a - 2, b, 5, 2, c); r(a - 1, b - 1, 3, 1, '#fffaf0'); r(a, b + 2, 1, 1, '#a8704e') }
    if (q.n(5) < .3) for (let i = 0; i < 4; i++) r(x + 3 + i * 4, y + 15 + (i % 2) * 2, 3, 1, '#5f8a54')
    if (q.n(6) < .08) { const a = x + 12, b = y + 8; r(a - 4, b, 9, 2, '#e8743c'); r(a - 1, b - 4, 3, 9, '#e8743c'); r(a - 3, b + 3, 2, 2, '#e8743c'); r(a + 2, b + 3, 2, 2, '#e8743c'); r(a, b, 1, 1, '#ffd0a0') }
  },
  planks(r, x, y, q) {
    const across = q.x1 - q.x0 >= q.y1 - q.y0 && q.x1 - q.x0 > 2
    for (let k = 0; k < 4; k++) { const c = css('#c79f6c', 3 + ((q.x * 7 + q.y * 5 + k) % 3 === 0)), d = css('#c79f6c', 1); if (across) { r(x + k * 6, y, 6, 24, c); r(x + k * 6 + 5, y, 1, 24, d) } else { r(x + 1, y + k * 6, 22, 6, c); r(x + 1, y + k * 6 + 5, 22, 1, d); r(x + 3, y + k * 6 + 2, 1, 1, d); r(x + 20, y + k * 6 + 2, 1, 1, d) } }
    if (!across) { r(x, y, 1, 24, '#8a683f'); r(x + 23, y, 1, 24, '#8a683f') }
  },
  towel(r, x, y, q) { const [a, b] = [['#e4574a', '#fdf1dc'], ['#4faf8f', '#fdf1dc'], ['#3f86bd', '#ffe08a']][q.v || 0]; for (let i = 0; i < 6; i++) r(x + 2 + i * 3, y + 1, 3, 21, i % 2 ? b : a); r(x + 2, y + 22, 18, 1, '#b88a52'); r(x + 5, y + 2, 12, 4, '#fffaf0') },
  moat(r, x, y, q) { for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) { const e = Math.hypot((q.x * 24 + i - 708) / 32, (q.y * 24 + j - 834) / 15); if (e < 1) r(x + i, y + j, 2, 2, e > .82 ? '#b98c50' : '#cfa463') } },
  tulips(r, x, y, q) { const c = TULIP[(q.v || 0) % TULIP.length]; r(x, y + 7, 24, 4, '#8a6a3f55'); r(x, y + 19, 24, 4, '#8a6a3f55'); for (let k = 0; k < 8; k++) { const a = x + 1 + (k % 4) * 6 + Math.round(q.n(k) * 2), b = y + (k < 4 ? 8 : 20) - Math.round(q.n(k + 9) * 2); r(a + 1, b - 5, 1, 7, css('#5f9e47', 2)); r(a - 1, b - 1, 2, 3, css('#5f9e47', 3)); r(a + 2, b - 2, 2, 3, css('#5f9e47', 4)); r(a - 1, b - 9, 5, 4, css(c, 3)); r(a - 1, b - 10, 1, 1, css(c, 4)); r(a + 1, b - 10, 1, 1, css(c, 4)); r(a + 3, b - 10, 1, 1, css(c, 3)); r(a - 1, b - 8, 1, 2, css(c, 5)); r(a + 3, b - 8, 1, 3, css(c, 2)) } },
  daisies(r, x, y, q) { if (q.n(1) < .45 * q.k) for (let k = 0; k < 4; k++) { const a = x + 2 + q.n(k + 3) * 18, b = y + 3 + q.n(k + 13) * 17, c = FLOWERS[(q.n(2) * 2.6 + k * .4) | 0]; r(a + 1, b + 2, 1, 3, '#4f8a45'); r(a, b, 3, 3, c); r(a + 1, b + 1, 1, 1, c === '#ffe27a' ? '#e79a35' : '#ffd34e') } },
  flowers(r, x, y, q) { if (q.n(1) < .62 * q.k) for (let k = 0; k < 6; k++) { const a = x + 2 + q.n(k + 3) * 18, b = y + 3 + q.n(k + 13) * 17, c = FLOWERS[(q.n(2) * 4) | 0]; r(a + 1, b + 2, 1, 3, '#4f8a45'); r(a - 1, b + 1, 5, 1, c); r(a, b, 3, 3, c); r(a + 1, b + 1, 1, 1, '#ffcf4a') } },
  petals(r, x, y, q) { if (q.n(1) < .6 * q.k) for (let k = 0; k < 3; k++) r(x + q.n(k + 3) * 21, y + q.n(k + 9) * 21, 3, 2, ['#79b04c', '#c9a94c', '#8dc05a'][k]) },
  straw(r, x, y, q) { if (q.n(1) < .75 * q.k) for (let k = 0; k < 6; k++) { const a = x + q.n(k + 3) * 19, b = y + q.n(k + 13) * 21; r(a, b, 4, 1, k % 2 ? '#e8c45c' : '#c79a3e'); if (k % 3 === 0) r(a + 1, b + 1, 1, 3, '#d6ad4a') } },
  windfall(r, x, y, q) { if (q.n(1) < .3) { const a = x + 5 + q.n(2) * 12, b = y + 8 + q.n(3) * 10; r(a - 2, b, 5, 4, '#a93430'); r(a - 1, b - 1, 4, 4, '#dc4b40'); r(a - 1, b - 1, 1, 1, '#ffb9a8'); r(a + 1, b - 3, 1, 2, '#5d7a3a') } if (q.n(4) < .5) for (let k = 0; k < 2; k++) r(x + q.n(k + 5) * 20, y + q.n(k + 8) * 20, 3, 2, '#7fae49') },
  // Tilled soil in rows with uneven ends.
  furrows(r, x, y, q) {
    for (let k = 0; k < 12; k++) {
      const row = (q.y - q.y0) * 12 + k, last = (q.y1 - q.y0 + 1) * 12 - 1, end = Math.min(row, last - row)
      const a = q.x === q.x0 ? 2 + Math.round(hash(q.y * 4 + (k >> 2), 3) * 7) + (end < 2 ? 5 - end * 2 : 0) : 0, b = q.x === q.x1 ? 2 + Math.round(hash(q.y * 4 + (k >> 2), 8) * 7) + (end < 2 ? 5 - end * 2 : 0) : 0
      r(x + a, y + k * 2, 24 - a - b, 2, css('#a07a4e', k % 4 === 3 ? 1 : k % 4 === 2 ? 2 : k % 4 ? 3 : 4))
    }
    for (let k = 0; k < 2; k++) if (q.n(k) < .7) { const a = x + 3 + k * 11 + q.n(k + 4) * 4, b = y + 4 + q.n(k + 6) * 12; r(a - 2, b, 7, 3, '#4f8a45'); r(a - 1, b - 1, 3, 2, '#79b04c'); r(a + 2, b + 1, 3, 2, '#79b04c') } },
  slabs(r, x, y, q) { if (q.n(1) < .3 * q.k) { const w = 12 + q.n(2) * 7 | 0, h = 6 + q.n(3) * 5 | 0, a = x + q.n(4) * (23 - w), b = y + 3 + q.n(5) * (18 - h); r(a + 1, b, w - 2, h + 1, '#7a6e60'); r(a, b + 1, w, h - 1, '#7a6e60'); r(a + 1, b, w - 2, h - 1, '#a2967f'); r(a + 1, b, w - 3, 1, '#c6baa0'); r(a + w / 2 | 0, b + 2, 1, h - 4, '#857962') } else if (q.n(6) < .25) for (let k = 0; k < 3; k++) { const a = x + 3 + q.n(k + 7) * 17, b = y + 4 + q.n(k + 11) * 15; r(a, b, 4, 2, '#8b7f6c'); r(a, b - 1, 3, 1, '#c6baa0') } },
  leafcarpet(r, x, y, q) { const m = q.n(1) < q.k * 1.2 ? 3 + q.k * 12 : 1; for (let k = 0; k < m; k++) r(x + q.n(k + 3) * 21, y + q.n(k + 33) * 21, 2 + k % 2, 2, ['#c9532a', '#e39a35', '#a8382a', '#e6b94a', '#d8742e'][k % 5]) },
  steps(r, x, y, q) { r(x + 1, y + 2, 22, 9, '#7d776f'); r(x + 1, y + 1, 21, 8, '#aaa294'); r(x + 2, y + 1, 19, 1, '#cbc4b4'); r(x + 3, y + 14, 19, 8, '#7d776f'); r(x + 3, y + 13, 18, 7, '#a29a8c'); r(x + 4, y + 13, 16, 1, '#c5beae') },
  ferns(r, x, y, q) { if (q.n(1) < .34 * q.k) { const a = x + 8 + q.n(2) * 8, b = y + 16 + q.n(3) * 4; for (let k = -3; k <= 3; k++) for (let i = 0; i < 7; i++) r(a + k * i * .5, b - i * (1.7 - Math.abs(k) * .3) + Math.abs(k) * i * i * .05, 2, 1, i % 2 ? '#3f7f42' : '#79b85a') } else if (q.n(5) < .22) for (let k = 0; k < 3; k++) { const a = x + 4 + q.n(k + 6) * 15, b = y + 6 + q.n(k + 12) * 13; r(a, b, 1, 4, '#4f8a45'); r(a - 1, b - 2, 3, 3, ['#b79cf0', '#9fc8ff', '#fffdfa'][q.n(9) * 3 | 0]) } },
  needles(r, x, y, q) { for (let k = 0; k < 7; k++) r(x + q.n(k) * 20, y + q.n(k + 9) * 22, 4, 1, k % 2 ? '#8a6a45' : '#6f9a4a') },
  fairyring(r, x, y, q) {
    const cx = (q.x0 + q.x1 + 1) * 12, cy = (q.y0 + q.y1 + 1) * 12
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) { const e = Math.hypot((q.x * 24 + i - cx) / 58, (q.y * 24 + j - cy) / 42); if (e < .9) { if ((i + j) % 4 === 0) r(x + i, y + j, 2, 2, '#9ccb6a88') } else if (e < 1.08) r(x + i, y + j, 2, 2, '#4f8f4a88') }
    for (let k = 0; k < 18; k++) { const a = cx + Math.cos(k / 18 * TAU) * 57 - q.x * 24, b = cy + Math.sin(k / 18 * TAU) * 41 - q.y * 24; if (a < 0 || b < 0 || a >= 24 || b >= 24) continue; r(x + a, y + b - 3, 2, 4, '#f6e6c6'); r(x + a - 2, y + b - 5, 6, 3, k % 3 ? '#d2483f' : '#e58a2e'); r(x + a - 1, y + b - 6, 4, 1, k % 3 ? '#e8705c' : '#f2b45c'); r(x + a, y + b - 5, 1, 1, '#fff6e6') }
  },
  glowmoss(r, x, y, q) { if (q.n(1) < .5 * q.k) { const m = 3 + q.n(2) * 5; for (let k = 0; k < m; k++) { const a = x + 3 + q.n(k + 3) * 16, b = y + 4 + q.n(k + 13) * 15; r(a - 1, b, 5, 2, '#3f8f8a'); r(a, b - 1, 3, 2, '#6fd8c0'); if (k % 3 === 0) r(a + 1, b - 1, 1, 1, '#e4fff2') } } },
  sunpatch(r, x, y, q) { const cx = (q.x0 + q.x1 + 1) * 12, cy = (q.y0 + q.y1 + 1) * 12; for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) { const e = Math.hypot((q.x * 24 + i - cx) / 74, (q.y * 24 + j - cy) / 58) + (hash(q.x * 24 + i, q.y * 24 + j) - .5) * .22; if (e < 1) r(x + i, y + j, 2, 2, css('#86b868', e < .5 ? 4 : e < .8 ? 3 : 2)) } if (q.n(1) < .7 * q.k) GROUND.daisies(r, x, y, { ...q, k: 3 }) },
  poolrim(r, x, y) {},   // see rims(): the stones lie above the water and cannot be baked into the ground
  rails(r, x, y) { for (let k = 0; k < 3; k++) { r(x + 1 + k * 8, y + 3, 4, 19, '#5a4038'); r(x + 1 + k * 8, y + 3, 1, 19, '#8a6450') } for (const b of [7, 17]) { r(x, y + b, 24, 1, '#c8ccd6'); r(x, y + b + 1, 24, 1, '#7a7f8c'); r(x, y + b + 2, 24, 1, '#3a3644') } },
}
Object.assign(GROUND, all('ground'))
const OVER_ROAD = new Set(['planks', 'rails', ...Object.values(MAPS).flatMap(m => m.overRoad || [])])
// Added on top of a baked terrain chunk, called once per tile.
export function ground(art, look, rows, i, j, x, y, noise) {
  const kind = rows[j][i]
  const land = '.,=#'.includes(kind)
  if (!look.decals) return   // # is a tile with an object on it; the ground below is still ground
  for (const [name, x0, y0, x1, y1, v] of look.decals) {
    if (i < x0 || i > x1 || j < y0 || j > y1 || kind === '=' && !OVER_ROAD.has(name) || !land) continue
    // k thins the pattern towards the edges so no rectangle shows.
    const k = 1 - clamp(Math.hypot((i - (x0 + x1) / 2) / Math.max(1, (x1 - x0 + 1) / 2), (j - (y0 + y1) / 2) / Math.max(1, (y1 - y0 + 1) / 2)) - .35, 0, .9)
    GROUND[name]?.(art.rect, x, y, { x: i, y: j, x0, y0, x1, y1, v, k, rows, n: n => noise(n * 7 + 301 + name.length * 13) })
  }
}

// ---- Buildings painted in the map files ----
// One picture without its moving parts, for places that belong to a story.
export const picture = (c, kind, u, v, shape = 0) => put(c, pic(kind, shape), u, v)
export const house = kind => HOUSES[kind]
export const houseSprite = (kind, v = 0, first = true) => pic(kind, v, first)
// The thing somebody at the pixel (x, y) uses: { x (middle), y (ground), half (width), free (the part
// that must stay visible: `free` of the map file, else all of a small thing) }, or null.
export function thingAt(look, x, y) {
  let best = null, least = 40
  for (const [kind, i, j, v = 0] of look.things || []) {
    if (Math.abs(U(i) - x) > 160 || Math.abs(V(j) - y) > 60 || FLAT.has(kind) || FREE[kind] === null) continue
    const p = pics.get(kind + ':' + v) || pics.get(kind + ':0')
    if (!p) continue
    const u = U(i), g = V(j), mid = u - p.ax + p.w / 2, far = Math.hypot(Math.max(0, Math.abs(mid - x) - p.w * .4), g - y)
    if (far >= least) continue
    least = far
    const f = FREE[kind] || (p.w <= 76 && p.h <= 92 ? [-p.ax, -p.ay, p.w - p.ax, 0] : null)
    best = { x: mid, y: g, half: p.w / 2, box: [u - p.ax, g - p.ay, u - p.ax + p.w, g - p.ay + p.h], free: f && [u + f[0], g + f[1], u + f[2], g + f[3]] }
  }
  return best
}
// The same for one thing to do: a map draws some of them itself (its part `spots`).
export const usedThing = (map, play, look, x, y) => MAPS[map]?.spots?.[play] || thingAt(look, x, y)
export function drawHouse(E, kind, u, v) {
  put(E.c, pic(kind), u, v)
  const l = HOUSES[kind].lamps && lampsOf(kind, u, v)[0]
  if (l) E.dark = lampAt(l.x, l.y, E.minutes)
  HOUSES[kind].live?.(E, u, v, state(E.region, kind + u + ',' + v))
}

// ---- Moving parts ----
// State per object, keyed "region:id". at(o, t) returns the time since the last call, 0 when asked
// again for the same instant.
const states = new Map()
function state(region, n) { const k = region + ':' + n; if (!states.has(k)) states.set(k, { t: -1 }); return states.get(k) }
const tick = (o, t) => { const d = o.t < 0 ? 0 : clamp(t - o.t, 0, .1); o.t = t; return d }
const ease = (o, k, to, dt, speed = 6) => (o[k] = (o[k] ?? to) + (to - (o[k] ?? to)) * Math.min(1, dt * speed))
// Flying leaves and petals store only their start; positions follow from time.
let bits = []
function fling(u, v, n, colors, t, power = 1) { for (let i = 0; i < n && bits.length < 160; i++) { const a = hash(i, t) * TAU, s = (14 + hash(i, t + 1) * 30) * power; bits.push({ u, v, a: Math.cos(a) * s, b: Math.sin(a) * s * .45, h: 34 + hash(i, t + 2) * 40 * power, c: colors[i % colors.length], t, life: 1 + hash(i, t + 3) * .7 }) } }
const LEAFS = ['#c9532a', '#e39a35', '#a8382a', '#e6b94a']
// Half width and height of a thing or house that throws a long shadow in the evening; null for low, flat and
// unknown ones, undefined while its picture is not painted yet.
export function heightOf(kind, v = 0) {
  if (FLAT.has(kind) || !known.has(kind)) return null
  const p = pics.get(kind + ':' + v) || pics.get(kind + ':0')
  return p && (p.ay >= 40 ? [p.w / 2, p.ay] : null)
}
// A map's own gusts, if it has some, for wind.js.
export const gustOf = id => MAPS[id]?.gust
// Piles and boards painted over the water below a deck, `under` pixels high (map files): the light on the water leaves
// them out, or they shine in the colour of the evening. As [x, y, width, height].
export const undersides = (id, rows) => !MAPS[id]?.under ? [] : rows.flatMap((r, j) => [...r].flatMap((c, i) => c === '~' && rows[j - 1]?.[i] === '+' ? [[i * 24, j * 24, 24, MAPS[id].under]] : []))
// What labels must not cover on a thing in use: [left, top, right, bottom] around its ground point.
const FREE = all('free')

function flame(art, u, v, t) {
  for (let i = 0; i < 9; i++) { const k = (t * (1.1 + i * .07) + i * .37) % 1, x = u + Math.sin(i * 2.4 + t * 5) * (6 - k * 5) + (i % 3 - 1) * 3; art.rect(x - 2 * (1 - k), v - 4 - k * 19, Math.max(1, 5 * (1 - k)), Math.max(1, 6 * (1 - k)), k < .3 ? '#fff0a0' : k < .6 ? '#ffb13d' : '#e8542f') }
  for (let i = 0; i < 3; i++) { const k = (t * .35 + i / 3) % 1; art.oval(u + Math.sin(t + i * 2) * 5 * k, v - 26 - k * 34, 3 + k * 5, 2 + k * 3, `rgba(235,232,228,${.32 * (1 - k)})`) }
}
const swingAngle = (t, busy, phase) => Math.sin(t * 2.1 + phase) * (busy ? .34 : .05)
const SWINGS = [[-34, -68], [58, -72]]

// Extra motion of standing objects: (environment, x, ground y, state, variant).
const LIVE = {
  windsock({ art, t }, u, v) { for (let i = 0; i < 6; i++) { const y = v - 78 + i * 1.6 + Math.sin(t * 3.4 - i * .7) * (1 + i * .55), h = 11 - i * 1.2; art.rect(u + 2 + i * 6, y, 6, h, i % 2 ? '#fbf0dc' : '#ee7a34'); art.rect(u + 2 + i * 6, y + h - 2, 6, 2, i % 2 ? '#d6c4a4' : '#b9501f') } },
  oak({ art, c, t, rest }, u, v) {
    SWINGS.forEach(([dx, top], n) => {
      const sits = rest.some(r => r && r[2] === 'swing' && Math.abs(r[0] - u - dx) < 30), a = swingAngle(t, sits, n), L = -22 - top, x = u + dx + Math.sin(a) * L, y = v + top + Math.cos(a) * L
      art.line(u + dx - 8, v + top, x - 8, y, '#cdb27c', 1.5); art.line(u + dx + 8, v + top, x + 8, y, '#cdb27c', 1.5); art.rect(x - 11, y, 22, 4, '#6b4630'); art.rect(x - 11, y, 22, 2, '#b98a58')
      art.oval(u + dx + Math.sin(a) * L, v + 4, 11, 3, '#1b2a2c44')
    })
  },
  campfire({ art, t }, u, v) { flame(art, u, v, t); art.glow(u, v - 8, 34 + Math.sin(t * 9) * 2, '#ffae5c55') },
  hive({ art, t }, u, v, o, k) { for (let i = 0; i < 3; i++) { const a = t * (1.7 + i * .3) + i * 2 + k; const x = u + Math.cos(a) * (15 + i * 4), y = v - 24 + Math.sin(a * 1.7) * 9; art.rect(x - 1, y, 3, 2, '#f2c33c'); art.rect(x, y, 1, 2, '#3a2a20'); art.rect(x - 1, y - 2, 3, 1, Math.floor(t * 20 + i) % 2 ? '#ffffffcc' : '#ffffff55') } },
  beacon({ art, t, dark }, u, v) { if (dark > .1) { art.rect(u - 1, v - 43 - Math.sin(t * 8), 3, 5, '#ffcf5a'); art.glow(u, v - 41, 20 + Math.sin(t * 6), '#ffcf7a88') } },
  lantern({ art, t, dark }, u, v) { if (dark > .1) { art.rect(u - 3, v - 28, 6, 5, '#ffd27a'); art.glow(u, v - 26, 15 + Math.sin(t * 5 + u), '#ffcf7a77') } },
  stall({ art, c, t, row, people }, u, v) { if ((row('orch_stall')?.ago ?? 9) < 2.6) { const [a, b] = people.reduce((p, q) => Math.hypot(q[0] - u - 24, q[1] - v) < Math.hypot(p[0] - u - 24, p[1] - v) ? q : p); drawEmote(c, EMOTES.heart, a, b, t, 42) } for (let i = 0; i < 2; i++) { const a = t * 1.3 + i * 3; art.rect(u + 24 + Math.cos(a) * 26, v - 38 + Math.sin(a * 2) * 5, 2, 2, '#fff3b0') } },
  bigcrystal({ art, t, dark }, u, v, o, k) { art.glow(u + 12, v - 34, 46 + Math.sin(t * 1.4 + k) * 5, k ? '#8fd4ff3a' : '#b2a8ff3a'); const s = (t * .45 + k * .5) % 1; if (s < .16) { const x = u + 16 + k * 3, y = v - 58, r = Math.sin(s / .16 * Math.PI) * 6; art.rect(x - r, y, r * 2 + 1, 1, '#ffffff'); art.rect(x, y - r, 1, r * 2 + 1, '#ffffff') } },
  crystal({ art, t }, u, v, o, k) { art.glow(u, v - 13, 20 + Math.sin(t * 1.8 + u) * 3, ['#b99af53a', '#8fd4ff3a', '#f0a6dc3a'][k % 3]) },
  // One strike lights up the bars in turn from the one that was hit.
  chime({ art, t, row }, u, v, o, k) {
    const ago = row('cave_chime')?.ago ?? 99, first = (row('cave_chime')?.n || 0) % 5, late = ago - ((k - first + 5) % 5) * .22, on = late > 0 && late < 1.6 ? 1 - late / 1.6 : 0
    art.glow(u, v - 16, 13 + on * 26, CHIMES[k % 5] + (on ? 'aa' : '33'))
    if (on) { art.oval(u, v, 8 + (1 - on) * 40, 3 + (1 - on) * 14, CHIMES[k % 5] + Math.round(on * 60).toString(16).padStart(2, '0')); art.rect(u - 1, v - 30 - k * 3 - (1 - on) * 16, 3, 3, '#ffffff') }
  },
  minecart({ art, t }, u, v) { art.glow(u + 14, v - 34, 14 + Math.sin(t * 2) * 2, '#8fd4ff55') },
  // A blowhole: bubbles, then a spout, then falling spray.
  blowhole({ art, t }, u, v) {
    const k = t % 9
    if (k < 1.4) for (let i = 0; i < 4; i++) art.oval(u + (hash(i, Math.floor(t * 6)) - .5) * 9, v - 9 - hash(i, 3) * 3, 1.6, 1.3, '#dff6ff')
    if (k > 1.2 && k < 3.6) { const s = (k - 1.2) / 2.4, h = Math.sin(Math.min(1, s * 1.7) * Math.PI / 2) * 74 * (1 - Math.max(0, s - .6) * 2.3); for (let i = 0; i < 26; i++) { const q = hash(i, 5), y = v - 10 - h * q, w = 1.5 + q * 7 * s; art.rect(u + (hash(i, Math.floor(t * 14)) - .5) * w * 2, y, 3, 5, q > .7 ? '#ffffff' : '#c2ecf8cc') } for (let i = 0; i < 14; i++) { const p = (s * 1.4 + hash(i, 9)) % 1, d = (hash(i, 2) - .5) * 60 * p; art.rect(u + d, v - 10 - h * (1 - p * p) , 2, 3, '#e6fbffcc') } }
  },
  telescope({ art, t, dark }, u, v) { if (dark > .3) for (let i = 0; i < 3; i++) { const s = Math.sin(t * 2 + i * 2); if (s > .2) art.rect(u + 14 + i * 9, v - 52 - i * 8, 2, 2, '#fff8c8') } },
  treehouse({ art, t, dark }, u, v) { if (dark > .1) art.glow(u + 12, v - 98, 30 + Math.sin(t * 3), '#ffdf8a55') },
  feeder({ art, t, row }, u, v) { const ago = row('ever_feed')?.ago ?? 99; if (ago < 25) for (let i = 0; i < 10; i++) { const p = Math.min(1, ago * 1.6 + hash(i, 1) * .3), dx = (hash(i, 2) - .5) * 64 * p; art.rect(u + dx, v + 3 + hash(i, 4) * 9 - Math.sin(p * Math.PI) * 30, 2, 1, '#f0d27a') } },
}
Object.assign(LIVE, all('live'))
// The layer in front of a seated person: [sprite, how much later than the object].
const FRONT = { tub: ['tubfront', 18], treehouse: ['treerail', 2.5], ...all('front') }
const FLAT = new Set(['picnic', 'pavilion', ...Object.values(MAPS).flatMap(m => m.flat || [])])

export function things(E) {
  const { look, view, t, art, c, objects, region } = E
  E.sprite = (kind, v, a, b) => { const p = pic(kind, v); put(c, p, a, b); return !!p }   // for what a map file moves about itself
  if (stamp !== t) { stamp = t; spent = 0; bits = bits.filter(b => t - b.t < b.life) }
  const { x, y, w, h } = view, people = E.people
  ;(look.things || []).forEach(([kind, i, j, k = 0], n) => {
    const u = U(i), v = V(j)
    if (u < x - 200 || u > x + w + 120 || v < y - 20 || v > y + h + 215) return
    if (kind === 'biglog') return bigLog(E, u, v, state(region, n))
    if (kind === 'leafpile') return leafPile(E, u, v, k, n)
    if (kind === 'pinwheel') return pinwheel(E, u, v, k, state(region, n))
    let shape = k
    if (kind === 'castle') shape = E.row('sand_castle')?.n || 0
    if (kind === 'cairn') shape = k ? 4 + k : E.row('rock_cairn')?.n || 0
    const p = pic(kind, shape)
    if (!p || u + p.w < x || u - p.ax > x + w || v - p.ay > y + h || v + p.h - p.ay < y) return
    if (!FLAT.has(kind) && p.h > 24 && !MAPS[E.id]?.sheer?.includes(kind)) E.front?.(v, p.canvas, u - p.ax, v - p.ay, p.w, p.h)
    objects.push([FLAT.has(kind) ? -3 : v, () => {
      const lift = kind === 'castle' || kind === 'cairn' ? Math.max(0, 1 - (E.row(kind === 'castle' ? 'sand_castle' : 'rock_cairn')?.ago ?? 9) * 4) : 0
      put(c, p, u, v - (k && kind === 'cairn' ? 0 : lift * 3))
      if (LIVE[kind]) {
        // Every lamp is lit at its own minute, together with the light it throws (daylight.js).
        const all = E.dark
        if (LAMPS[kind]) { const [l] = lampsOf(kind, u, v); E.dark = lampAt(l.x, l.y, E.minutes) }
        LIVE[kind](E, u, v, state(region, n), k)
        E.dark = all
      }
    }])
    if (FRONT[kind] && E.rest.some(r => r && Math.abs(r[0] - u) < 70 && Math.abs(r[1] - v) < 110)) { const f = pic(FRONT[kind][0]); objects.push([v + FRONT[kind][1], () => put(c, f, u, v)]) }
    if (kind === 'pavilion') roof(E, u, v, state(region, n))
  })
  rims(E)
  prints(E)
  if (E.ball) ball(E)
  for (const [n, q] of (CRITTERS[E.id] || []).entries()) q.draw({ ...E, o: state(region, 'c' + n) })
  MAPS[E.id]?.scene?.({ ...E, o: state(region, 'scene') })
  if (bits.length) objects.push([1e6, () => { for (const b of bits) { const k = (t - b.t) / b.life; art.rect(b.u + b.a * k, b.v + b.b * k - Math.sin(Math.min(1, k * 1.1) * Math.PI) * b.h * .6 - 2, 3, 2, b.c) } }])
}
// One prop by itself, for things that come and go (world/eggs.js) and for pictures. False while its
// sprite is still being baked. An unknown kind, for instance from a save of another version, draws
// nothing.
export function single(E, kind, u, v, shape = 0) {
  if (!known.has(kind)) return true
  if (stamp !== E.t) spent = 0
  const p = pic(kind, shape)
  if (!p) return false
  put(E.c, p, u, v)
  LIVE[kind]?.({ row: () => null, people: [[u, v]], rest: [], dark: 0, ...E }, u, v, {}, shape)
  return true
}
export const lampsAt = (kind, u, v) => (known.has(kind) ? lampsOf(kind, u, v) : [])
// Round stones along the edge of a pool, larger at corners to hide the grid. Baked once per pool.
const STONES = [['#55504a', '#8e877b', '#c6bead'], ['#38335a', '#6a6290', '#b1a9d6'], ['#94683c', '#cba063', '#f8e2b0']]
function rimOf(rows, [, x0, y0, x1, y1, v = 0]) {
  const wet = (i, j) => rows[j]?.[i] === '~', solid = (i, j) => !'.,=+'.includes(rows[j]?.[i] ?? 'R'), done = new Set(), list = []
  for (let j = y0; j <= y1; j++) for (let i = x0; i <= x1; i++) {
    if (!wet(i, j) || done.has(i + ',' + j)) continue
    const pool = [[i, j]]
    done.add(i + ',' + j)
    let open = false   // connected to the outside: sea, not a pool
    for (const [a, b] of pool) for (const [m, n] of [[a + 1, b], [a - 1, b], [a, b + 1], [a, b - 1]]) if (wet(m, n) && !done.has(m + ',' + n)) { if (m < x0 || m > x1 || n < y0 || n > y1) open = true; else { done.add(m + ',' + n); pool.push([m, n]) } }
    if (open) continue
    for (const [a, b] of pool) {
      const k = n => hash(a * 31 + b * 57 + n, 6), x = a * T, y = b * T
      ;[[1, 0], [-1, 0], [0, 1], [0, -1]].forEach(([dx, dy], e) => {
        if (wet(a + dx, b + dy) || solid(a + dx, b + dy)) return
        for (let n = 0; n < 3; n++) if (k(e * 9 + n) > .22) { const s = 4 + n * 8 + k(e * 9 + n + 3) * 5 - 2, o = 1 + k(e * 9 + n + 5) * 3; list.push([dx ? x + (dx > 0 ? 24 + o : -o) : x + s, dy ? y + (dy > 0 ? 25 + o : -o) : y + s, 3.5 + k(e * 9 + n + 7) * 3]) }
      })
      for (const dx of [-1, 1]) for (const dy of [-1, 1]) if (!wet(a + dx, b) && !wet(a, b + dy)) for (const [m, n, r] of [[4, 4, 7.5], [11, 2, 5], [2, 11, 5]]) list.push([dx > 0 ? x + 24 - m : x + m, dy > 0 ? y + 24 - n : y + n, r + k(dx * 3 + dy) * 1.5])
    }
  }
  const canvas = document.createElement('canvas'), u = x0 * T - 24, w = y0 * T - 24
  canvas.width = (x1 - x0 + 3) * T; canvas.height = (y1 - y0 + 3) * T
  const c = canvas.getContext('2d'), [dark, mid, light] = STONES[v]
  for (const [a, b, r] of list.sort((p, q) => p[1] - q[1])) {
    const h = Math.round(r * .72), row = (dy, ink, k, off = 0) => { const s = Math.round(Math.sqrt(Math.max(0, 1 - dy * dy / (h * h + 1))) * r * k); c.fillStyle = ink; c.fillRect(Math.round(a - u) - s + off, Math.round(b - w) + dy, s * 2 + 1, 1) }
    for (let dy = -h; dy <= h + 1; dy++) row(Math.min(dy, h), dark, 1)
    for (let dy = 1 - h; dy < h; dy++) row(dy, mid, .82)
    for (let dy = 1 - h; dy < 0; dy++) row(dy, light, .5, -1)
  }
  return { canvas, u, v: w }
}
const rimPics = new Map()
function rims({ look, region, rows, view: { x, y, w, h }, objects, c }) {
  (look.decals || []).forEach((d, n) => {
    if (d[0] !== 'poolrim' || d[1] * T - 24 > x + w || (d[3] + 2) * T < x || d[2] * T - 24 > y + h || (d[4] + 2) * T < y) return
    const key = region + ':' + n
    if (!rimPics.has(key)) rimPics.set(key, rimOf(rows, d))
    const p = rimPics.get(key)
    objects.push([-2.5, () => c.drawImage(p.canvas, p.u, p.v)])
  })
}
// The tea pavilion's roof fades when someone is inside.
function roof({ people, c, objects, t }, u, v, o) {
  const p = pic('pavilionroof'), inside = people.some(([a, b]) => a > u - 26 && a < u + 122 && b > v - 112 && b < v + 6)
  const a = ease(o, 'a', inside ? .22 : 1, tick(o, t))
  objects.push([v + 6, () => { c.globalAlpha = a; put(c, p, u, v); c.globalAlpha = 1 }])
}
// The fallen log: its inside lies under your feet, its shell above you, fading once you enter.
function bigLog({ people, c, objects, t }, u, v, o) {
  const inner = pic('biglogin'), shell = pic('biglog'), inside = people.some(([a, b]) => a > u - 20 && a < u + 188 && b > v - 74 && b < v - 14), behind = people.some(([a, b]) => a > u - 20 && a < u + 188 && b <= v - 74 && b > v - 120)
  const a = ease(o, 'a', inside ? .16 : behind ? .6 : 1, tick(o, t))
  objects.push([-3, () => a < .99 && put(c, inner, u, v)], [v, () => { c.globalAlpha = a; put(c, shell, u, v); c.globalAlpha = 1 }])
}
// A leaf pile bursts when stepped on; the wind gathers it again once you are gone.
function leafPile(E, u, v, k, n) {
  const { people, objects, c, t, region } = E, o = state(region, n), d = near(people, u, v - 4)
  if (o.burst && t - o.burst > 16 && d > 90) o.burst = 0
  if (!o.burst && d < 15) { o.burst = t; fling(u, v, 26, LEAFS, t) }
  const p = pic('leafpile', o.burst ? 3 + k : k), shy = SENTRET.includes((u - 12) / T + ',' + (v - 21) / T) && o.burst ? t - o.burst : 0
  objects.push([o.burst ? -2 : v, () => put(c, p, u, v)])
  // Two piles hide a Sentret, which stands up and looks at you.
  if (shy > .25) objects.push([v + 1, () => { const s = Math.min(1, (shy - .25) * 5); c.save(); c.translate(u, v); c.scale(1, s); E.wild('sentret', 0, 0, 0, 'Idle', .72, t); c.restore(); if (shy < 3) drawEmote(c, EMOTES.alert, u, v, t, 26); else if (d < 60) drawEmote(c, EMOTES.heart, u, v, t, 26) }])
}
const SENTRET = ['20,20', '41,32']
// Pinwheels turn slowly and spin fast when someone passes.
function pinwheel({ people, objects, c, t }, u, v, k, o) {
  const dt = tick(o, t), d = near(people, u, v), gust = 1.6 + Math.sin(t * .5 + u * .01) * 1.1
  ease(o, 'speed', d < 34 ? 17 : gust, dt, d < 34 ? 7 : .8)
  o.turn = (o.turn || k) + o.speed * dt
  const p = pic('pinwheel', (k % 4) * 4 + (Math.floor(o.turn / (Math.PI / 8)) % 4))
  objects.push([v, () => put(c, p, u, v)])
}
// Footprints on the white sand, left and right, smoothed by the wind after a while.
let steps = []
function prints({ id, people, t, art, objects, rows }) {
  if (id !== 'white_sand') return
  people.forEach(([a, b], n) => {
    const last = steps.findLast(s => s.n === n)
    if (last && Math.hypot(last.a - a, last.b - b) < 11 || rows[Math.floor(b / T)]?.[Math.floor(a / T)] !== '.') return
    const side = last ? -last.side : 1, along = last ? Math.atan2(b - last.b, a - last.a) : 0
    steps.push({ n, a, b, side, t, u: a - Math.sin(along) * 3 * side, v: b + Math.cos(along) * 2 * side + 1 })
  })
  if (steps.length > 90) steps.splice(0, steps.length - 90)
  steps = steps.filter(s => t - s.t < 14 && t >= s.t)
  if (steps.length) objects.push([-1, () => { for (const s of steps) art.oval(s.u, s.v, 2.6, 1.7, `rgba(150,110,58,${.42 * (1 - (t - s.t) / 14)})`) }])
}
function ball({ ball: [u, v, roll], art, objects, c }) {
  objects.push([v + 3, () => {
    art.oval(u, v + 3, 7, 2.5, '#1b2a2c55'); c.save(); c.translate(u, v - 5); c.rotate(roll)
    for (let i = 0; i < 6; i++) { c.beginPath(); c.moveTo(0, 0); c.arc(0, 0, 8, i * TAU / 6, (i + 1) * TAU / 6); c.closePath(); c.fillStyle = ['#e4574a', '#fdf6e6', '#3f86bd', '#fdf6e6', '#f2bf45', '#fdf6e6'][i]; c.fill() }
    c.restore(); c.strokeStyle = '#4a3444'; c.lineWidth = 1; c.beginPath(); c.arc(u, v - 5, 8, 0, TAU); c.stroke(); art.oval(u - 3, v - 9, 2, 1.4, '#ffffffcc')
  }])
}

// ---- Resident creatures ----
// Scenery only: no battles, no collision. They react when you come close and mostly sleep at night.
// Tiles.
const FACE = (dx, dy) => (Math.round(Math.atan2(-dx, dy) * 4 / Math.PI) + 8) % 8
// Walk a polyline back and forth with a rest at each end. Returns position, facing and whether it
// walks.
function stroll(path, t, speed, rest = 3) {
  const legs = [], pts = [...path, ...path.slice(1, -1).reverse(), path[0]]
  let total = 0
  for (let i = 0; i + 1 < pts.length; i++) { const [a, b] = pts[i], [d, e] = pts[i + 1], len = Math.hypot(d - a, e - b) / speed; legs.push([a, b, d, e, len]); total += len + rest }
  let k = ((t % total) + total) % total
  for (const [a, b, d, e, len] of legs) { if (k < len) return { u: a + (d - a) * k / len, v: b + (e - b) * k / len, face: FACE(d - a, e - b), walk: true }; k -= len; if (k < rest) return { u: d, v: e, face: k < rest / 2 ? FACE(d - a, e - b) : 0, walk: false }; k -= rest }
  return { u: pts[0][0], v: pts[0][1], face: 0, walk: false }
}
const px = path => path.map(([x, y]) => [U(x), V(y) - 4])
const inView = ({ view: { x, y, w, h } }, u, v, m = 40) => u > x - m && u < x + w + m && v > y - m && v < y + h + m + 20
// A family out for a walk in a row; the first one stops, looks at you and shows a heart. At night
// they huddle.
const family = (form, path, scales, { speed = 16, gap = 17, nap = true, night = false } = {}) => ({ forms: [form], draw(E) {
  const { t, dark, objects, people, o, c } = E, pts = px(path), dt = tick(o, t)
  if (!inView(E, (pts[0][0] + pts.at(-1)[0]) / 2, (pts[0][1] + pts.at(-1)[1]) / 2, 260)) return
  if (nap && dark > .5 && !night) return scales.forEach((s, n) => { const u = pts[0][0] + n * 13 - 10, v = pts[0][1] + (n % 2) * 6; objects.push([v, () => { E.wild(form, u, v, n % 2 ? 1 : 7, 'Sleep', s, t * .5 + n); if (!n) drawEmote(c, EMOTES.sleep, u, v, t, 24) }]) })
  const head = stroll(pts, o.clock || 0, speed), d = near(people, head.u, head.v)
  // Decided once for a moment, or the second camera would see it stop a step earlier.
  const stop = o.stop = dt || o.stop === undefined ? d < 44 : o.stop
  o.clock = (o.clock || 0) + (stop ? 0 : dt)
  scales.forEach((s, n) => { const q = stroll(pts, o.clock - n * gap / speed, speed), look = stop && people.reduce((a, b) => Math.hypot(b[0] - q.u, b[1] - q.v) < Math.hypot(a[0] - q.u, a[1] - q.v) ? b : a); objects.push([q.v + n * .01, () => { E.wild(form, q.u, q.v, stop ? FACE(look[0] - q.u, look[1] - q.v) : q.face, q.walk && !stop ? 'Walk' : 'Idle', s, t + n * .4); if (stop && !n) drawEmote(c, EMOTES.heart, q.u, q.v, t, 26) }]) })
} })
// Crabs dig into the sand when you come near, leaving only their eyes, and return later.
const crab = (x, y, form = 'krabby') => ({ forms: [form], draw(E) {
  const { t, objects, people, o, c, art } = E, u0 = U(x), v = V(y) - 6, dt = tick(o, t)
  if (!inView(E, u0, v)) return
  const hid = ease(o, 'hid', near(people, u0, v) < 58 ? 1 : 0, dt, 8), u = u0 + Math.sin(t * .7 + x) * 13 * (1 - hid), walk = hid < .1 && Math.abs(Math.cos(t * .7 + x)) > .35
  objects.push([v, () => {
    if (hid > .15) { art.oval(u, v, 12 * hid, 4 * hid, '#a8814f66'); art.oval(u, v - 1, 9 * hid, 3 * hid, '#e2bd7c') }
    if (hid < .92) { c.save(); c.beginPath(); c.rect(u - 26, v - 50, 52, 51); c.clip(); E.wild(form, u, v + hid * 18, 0, walk ? 'Walk' : 'Idle', .62, t); c.restore() }
    else { const wink = Math.floor(t * 1.3 + x) % 5 === 0; for (const s of [-3, 3]) { art.rect(u + s - 1, v - 5, 2, 4, '#c8553a'); art.rect(u + s - 1, v - 7, 3, wink ? 1 : 3, '#fff7ea'); if (!wink) art.rect(u + s, v - 6, 1, 1, '#2a2028') } }
  }])
} })
// Stays in place. when: only during day or night; bob: floating in water; act: extra motion to
// draw.
const still = (form, x, y, { face = 0, scale = .72, when, bob = 0, nap = true, emote, act, dy = 0, turns = true } = {}) => ({ forms: [form], draw(E) {
  const { t, dark, objects, people, c } = E, u = U(x) + (bob ? Math.sin(t * .5 + x) * bob * 3 : 0), v = V(y) - 4 + dy + Math.sin(t * 1.6 + y) * bob, night = dark > .5
  if (when && (when === 'night') !== night || !inView(E, u, v)) return
  const sleep = night && nap && when !== 'night', d = near(people, u, v)
  objects.push([V(y) - 4, () => {
    if (bob) E.art.oval(u, v + 2, 13 * scale / .72, 4, '#e8fbff66')
    E.wild(form, u, v, sleep || !turns ? face : d < 60 ? FACE(people[0][0] - u, people[0][1] - v) : face, sleep ? 'Sleep' : 'Idle', scale, t + x)
    if (sleep && d < 130) drawEmote(c, EMOTES.sleep, u, v, t, 24)
    else if (!sleep && d < 46) drawEmote(c, emote || EMOTES.heart, u, v, t, 30)
    act?.(E, u, v, sleep)
  }])
} })
// Small birds pecking: they fly into the trees when you come near and return later. After bird food
// they are not afraid. Absent at night.
const flock = (form, x, y, n) => ({ forms: [form], draw(E) {
  const { t, dark, objects, people, o, art } = E, u0 = U(x), v0 = V(y), dt = tick(o, t), fed = (E.row('ever_feed')?.ago ?? 99) < 25
  if (!inView(E, u0, v0, 120)) return
  const up = ease(o, 'up', dark > .5 || !fed && near(people, u0, v0) < 74 ? 1 : 0, dt, dark > .5 ? 2 : 2.6)
  if (up > .97) return
  for (let i = 0; i < n; i++) {
    const a = i / n * TAU + 1, beat = Math.floor(t * .6 + hash(i, 3) * 9), r = 26 + hash(i, beat) * 13, r1 = 26 + hash(i, beat + 1) * 13, k = clamp((t * .6 + hash(i, 3) * 9 - beat - .8) * 5, 0, 1)
    const rr = r + (r1 - r) * k, gu = u0 + Math.cos(a) * rr * 1.25, gv = v0 + 3 + Math.sin(a) * rr * .55, lift = up * up * 130, u = gu + up * (60 + i * 12) * (i % 2 ? 1 : -1), v = gv
    objects.push([v + (up > .05 ? 400 : 0), () => { if (up > .05) art.oval(u, v, 6 * (1 - up), 2, '#1b2a2c33'); E.wild(form, u, v - lift - Math.sin(k * Math.PI) * 6, up > .05 ? (i % 2 ? 6 : 2) : FACE(u0 - gu, v0 - gv), up > .05 ? 'Walk' : 'Idle', .5, t * (up > .05 ? 2 : 1) + i) }])
  }
} })
// A Hoppip family drifts across the meadow and rests under the large oak at night.
const drift = (forms, y, speed) => ({ forms: [...new Set(forms)], draw(E) {
  const { t, dark, objects, art } = E
  if (dark > .5) return forms.forEach((f, n) => { const u = U(18) + n * 21, v = V(20) + (n % 2) * 7; if (inView(E, u, v)) objects.push([v, () => E.wild(f, u, v, 0, 'Sleep', .55, t * .5 + n)]) })
  forms.forEach((f, n) => {
    const span = 64 * T + 240, u = (t * speed + n * 46 + hash(n, 4) * 20) % span - 120, v = V(y) + Math.sin(u * .008 + n) * 60 + n % 2 * 18, up = 24 + Math.sin(t * 1.1 + n * 1.7) * 9
    if (inView(E, u, v)) objects.push([v, () => { art.oval(u, v, 7, 2, '#1b2a2c33'); E.wild(f, u, v - up, 6, 'Idle', .58, t + n) }])
  })
} })
// Oddish show only their leaves by day and dance around the mushroom ring at night.
const oddishRing = (x, y) => ({ forms: ['oddish'], draw(E) {
  const { t, dark, objects, people, art, c, o } = E, u0 = (x + .5) * T, v0 = (y + .5) * T, dt = tick(o, t)
  if (!inView(E, u0, v0, 90)) return
  const up = ease(o, 'up', dark > .4 ? 1 : 0, dt, 1.2), close = near(people, u0, v0) < 70
  for (let i = 0; i < 6; i++) {
    const a = i / 6 * TAU + (up > .5 ? t * .45 : 0), u = u0 + Math.cos(a) * 36, v = v0 + Math.sin(a) * 22 + 6, hop = up * Math.abs(Math.sin(t * 3.2 + i * Math.PI)) * 7
    objects.push([v, () => {
      if (up > .9) { E.wild('oddish', u, v - hop, FACE(-Math.sin(a), Math.cos(a)), 'Walk', .55, t + i); if (close && i % 3 === 0) drawEmote(c, EMOTES.note, u, v - hop, t, 26); return }
      const shy = close ? Math.sin(t * 22 + i) * .8 : 0
      art.oval(u, v, 6, 2.5, '#6b4a3466'); for (const [dx, h] of [[-5, 7], [-2, 10], [2, 10], [5, 7]]) { art.line(u, v, u + dx + shy, v - h, '#2f7a3a', 3); art.line(u, v - 1, u + dx * .9 + shy, v - h + 1, '#7ac65c', 1) }
    }])
  }
} })
// A Geodude posing as a rock opens its eyes when you come close.
const pretend = (x, y) => ({ forms: ['geodude'], draw(E) {
  const { t, objects, people, o, art, c } = E, u = U(x), v = V(y) - 3, dt = tick(o, t)
  if (!inView(E, u, v)) return
  const seen = ease(o, 'seen', near(people, u, v) < 52 ? 1 : 0, dt, 7)
  objects.push([v, () => { if (seen < .5) { art.oval(u, v, 13, 4, '#1b2a2c55'); art.oval(u, v - 7, 12, 9, '#4e4a5c'); art.oval(u - 1, v - 8, 10, 7, '#817b8f'); art.oval(u - 4, v - 11, 4, 2.5, '#aaa4b6') } else { E.wild('geodude', u, v - Math.sin(clamp(seen, 0, 1) * Math.PI) * 14, 0, 'Idle', .72, t); if (seen < .985) drawEmote(c, EMOTES.alert, u, v, t, 28) } }])
} })
// A crow on the scarecrow's arm, not scared at all.
const perch = (form, x, y, dx, dy, scale) => ({ forms: [form], draw(E) {
  const { t, dark, objects, c } = E, u = U(x) + dx, v = V(y) + dy, ago = E.row('orch_crow')?.ago ?? 99, hop = ago < .9 ? Math.abs(Math.sin(ago * 7)) * 10 : 0
  if (inView(E, u, v)) objects.push([V(y) + .5, () => { E.wild(form, u, v - hop, 7, dark > .5 ? 'Sleep' : 'Idle', scale, t); if (ago < 2.5) drawEmote(c, dark > .5 ? EMOTES.sleep : EMOTES.note, u, v, t, 24) }])
} })
// Slowpoke fishing with its tail, which dips now and then: it sits at the very edge (dy) with its back
// to the water, whoever comes.
// The tail belongs to its own picture; only the rings around the tip and the bite are added.
const tailFisher = (x, y, dy = 0) => still('slowpoke', x, y, { face: 4, turns: false, dy, scale: .8, emote: EMOTES.question, act({ art, t, c }, u, v, sleep) {
  const k = t % 13, tug = !sleep && k > 11
  for (let i = 0; i < 2; i++) { const r = ((t * (tug ? 1.6 : .6) + i / 2) % 1); art.oval(u + 1, v + 6, 4 + r * 9, 1.5 + r * 3, `rgba(235,252,255,${.45 * (1 - r)})`) }
  if (tug && k < 12.4) drawEmote(c, EMOTES.alert, u, v, t, 32)
} })
// Staryu blinking on the shore at night.
const starryShore = spots => ({ forms: ['staryu'], draw(E) {
  const { t, dark, objects, art } = E
  if (dark < .4) return
  spots.forEach(([x, y], n) => { const u = U(x), v = V(y); if (inView(E, u, v)) objects.push([v, () => { E.wild('staryu', u, v, 0, 'Idle', .55, t + n); const s = Math.max(0, Math.sin(t * 1.8 - n * 1.1)); if (s > .05) art.glow(u, v - 9, 8 + s * 14, '#ff6a5a88') }]) })
} })
// An Aipom in the fruit tree drops an apple when someone walks below.
const appleThief = (x, y) => ({ forms: ['aipom'], draw(E) {
  const { t, dark, objects, people, o, art, c } = E, u = U(x), v = V(y), dt = tick(o, t), d = near(people, u, v + 10)
  if (!inView(E, u, v, 80)) return
  ease(o, 'gap', 0, dt, .1)
  if (dark < .5 && d < 46 && (!o.drop || t - o.drop > 14)) o.drop = t
  const a = Math.sin(t * 2 + x) * .3, k = o.drop ? t - o.drop : 99
  objects.push([v + 1, () => {
    c.save(); c.translate(u + 9, v - 44); c.rotate(dark > .5 ? 0 : a); E.wild('aipom', 0, 24, 0, dark > .5 ? 'Sleep' : 'Idle', .58, t); c.restore()
    if (k < 6) { const f = Math.min(1, k * 2.4), b = k > .42 && k < .8 ? Math.sin((k - .42) / .38 * Math.PI) * 8 : 0; art.oval(u + 20, v + 7, 4, 1.6, '#1b2a2c44'); art.oval(u + 20, v + 4 - 38 * (1 - f * f) - b, 4, 4, '#dc4b40'); art.rect(u + 18, v + 1 - 38 * (1 - f * f) - b, 2, 1, '#ffb9a8') }
    if (k < 2.2) drawEmote(c, EMOTES.note, u + 9, v - 18, t, 30)
  }])
} })
// Who lives on each map: web/maps/<zone>.js, `critters`. It gets the makers above.
const MAKERS = { family, crab, still, flock, drift, oddishRing, pretend, perch, tailFisher, starryShore, appleThief }
const CRITTERS = Object.fromEntries(Object.entries(MAPS).filter(([, m]) => m.critters).map(([id, m]) => [id, m.critters(MAKERS)]))
export const forms = id => [...new Set((CRITTERS[id] || []).flatMap(q => q.forms))].concat(id === 'maple_wood' ? 'sentret' : [])

// ---- Sitting ----
const eased = new Map()
// Where a person is drawn now: on the seat, gliding there and back. Null when not sitting.
// Hands on a thing (`work` in PLAY): for a moment the person n steps to it and the arms drawn here
// reach it. a, b: where the person stands. Null while there is nothing to do.
const HANDS = all('hands')
// Where one stands beside a thing that grows, instead of the fixed place of the server: x of the feet.
const PLACES = all('places')
export function busy(play, n, a, b, t) {
  for (const row of play || []) {
    const by = HANDS[row.id] && row.by?.find(q => q[0] === n)
    if (!by) continue
    const key = 'hands' + n, o = eased.get(key) || {}, [, age, dx, dy, face, side] = by
    // The server counts in steps; between them the time runs on here.
    // Pressed again while the hands are still there, they stay.
    if (o.id !== row.id || Math.abs(t - o.start - age) > .4) { o.kept = o.id === row.id && t - o.t < .2 && age < .5 ? o.k : 0; o.id = row.id; o.start = t - age }
    eased.set(key, o)
    const s = Math.max(0, t - o.start), k = clamp((o.kept || 0) + s * 6, 0, 1) * clamp(((row.hold || 1.7) - s) * 6, 0, 1), e = k * k * (3 - 2 * k), x = PLACES[row.id]?.(side, row) ?? row.x * T + 12 + dx, y = (row.y + 1) * T + 12 + dy
    o.k = k; o.t = t
    if (!k || Math.hypot(x - a, y - b) > 90) return null
    return { x: a + (x - a) * e, y: b + (y - b) * e, face, s, k, side, row, id: row.id, to: [x, y] }
  }
  return null
}
// Where the person n works or sits, without the way there: [x, y, way] on the ground, way as in
// maps/windmill_meadow_room.js; or null.
export function placeOf(play, rest, n) {
  const r = rest?.[n]
  if (r) return [r[0], r[1] + 9, 0]
  for (const row of play || []) {
    const by = HANDS[row.id] && row.by?.find(q => q[0] === n)
    if (by) return [PLACES[row.id]?.(by[5], row) ?? row.x * T + 12 + by[2], (row.y + 1) * T + 12 + by[3], by[4] < 4 ? -1 : 1]
  }
  return null
}
// What a map says about its hands: { hands: [[x, y], …] in the world or none, lean: [dx, dy], face, low, under(), over() }.
// The arms are part of the picture of the person (trainer_art.js).
export function working(E, p, who) {
  const own = HANDS[p.id](E, p.x, p.y, p.s, p.side, p.row), [lx, ly] = own.lean || [0, 0], x = Math.round(p.x + lx * p.k), y = Math.round(p.y + ly * p.k)
  if (p.k < .5) return who(x, y, p.face)
  own.under?.()
  who(x, y, own.face ?? p.face, own.hands?.map(h => h && [h[0] - x, h[1] - y]), own.low)
  own.over?.()
}
// The camera of seat me while it looks at a far place (`eye` in PLAY). shared: both seats are in one
// picture, which only turns when both look.
const gazes = [{ k: 0, t: 0 }, { k: 0, t: 0 }]
export function gaze(play, me, cx, cy, t, shared) {
  const g = gazes[me] || gazes[0], row = (play || []).find(r => r.eye && r.by?.some(q => q[0] === me)), go = row && (!shared || row.by.length > 1)
  if (go) g.eye = [U(row.eye[0]), V(row.eye[1])]
  g.k = clamp(g.k + clamp(t - g.t, 0, .1) * (go ? .8 : -1.2), 0, 1); g.t = t
  const k = g.k * g.k * (3 - 2 * g.k)
  return k ? [cx + (g.eye[0] - cx) * k, cy + (g.eye[1] - cy) * k, k > .5] : [cx, cy]
}
export function sit(rest, n, a, b, t) {
  const r = rest?.[n], o = eased.get(n) || { k: 0, t }, far = o.r?.[2] === 'work' ? Math.max(1, Math.hypot(o.r[0] - a, o.r[1] - b) / 20) : 1
  o.k = clamp(o.k + (r ? 1 : -1) * clamp(t - o.t, 0, .1) * 6 / far, 0, 1); o.t = t
  if (r) o.r = r
  eased.set(n, o)
  if (!o.r || !o.k) return null
  const e = o.k * o.k * (3 - 2 * o.k), [x, y, pose, face, sort] = o.r
  if (Math.hypot(x - a, y - b) > 170) return null
  // Standing at work: she walks there, and the map file puts the tool in the hands.
  if (pose === 'work') {
    if (!r) o.at = 0; else o.at ||= t
    const walk = o.k < 1 && Math.hypot(x - a, y - b) > 9, s = r ? 1 : -1, v = b + (y - b) * o.k
    return { x: a + (x - a) * o.k, y: v, pose, id: o.r[5], age: o.at ? t - o.at : 9, walk, face: walk ? FACE((x - a) * s, (y - b) * s) : face, sort: v, n }
  }
  return { x: a + (x - a) * e, y: b + (y + (pose === 'recline' || pose === 'stomp' ? 0 : 9) - b) * e - Math.sin(e * Math.PI) * 9, pose: o.k > .8 ? pose : 'jump', rest, face, sort: o.k > .5 ? sort : b, n, id: o.r[5] }
}
// Some maps draw the boat of their landing stage themselves.
export const ownFerry = id => !!MAPS[id]?.ferry
// Poses of one map: (person, t) => how far they are moved now.
const POSES = all('poses'), TOOLS = all('tools')
// The partner of this seat stands on a thing of the map and does not follow meanwhile.
export const borrowed = (scene, seat) => !!scene.play?.some(p => p.on?.[0] === seat)
// What somebody on a seat has in the hands: (person, t) => hands as in gestures.js.
const HELD = all('held')
export function seated(art, c, p, who, t, pants = '#3f4a66') {
  const { x, y, pose, face } = p, legs = seat => { for (const s of [-4, 1]) { art.rect(x + s - 1, seat, 5, 8, '#2a2338'); art.rect(x + s, seat, 3, 5, pants); art.rect(x + s, seat + 5, 3, 2, '#5b3b35') } }
  if (pose === 'jump' || pose === 'recline') return who(x, y, 0)
  if (pose === 'work') {
    if (p.walk) return who(x, y, face, t * 9)
    // { hands, low, lift, under, over }: hands in the world, what is drawn before and after her.
    const own = TOOLS[p.id]?.(art, c, p, t) || {}, v = y - (own.lift || 0)
    own.under?.()
    who(x, v, face, null, own.hands?.map(h => h && [h[0] - x, h[1] - v]), own.low)
    return own.over?.()
  }
  if (pose === 'stomp') return who(x, y - Math.abs(Math.sin(t * 5 + p.n * 1.6)) * 6, 0)
  if (pose === 'lie') { c.save(); c.translate(x + 14, y - 5 + Math.sin(t * 1.4) * 1.2); c.rotate(-Math.PI / 2); who(0, 0, 0); return c.restore() }
  let u = x, v = y - 9
  if (pose === 'swing') { const a = swingAngle(t, true, x > 530 ? 1 : 0); u += Math.sin(a) * 46; v -= (1 - Math.cos(a)) * 46 }
  if (POSES[pose]) { const [du, dv] = POSES[pose](p, t); u += du; v += dv }
  c.save()
  // Seated: the body down to the belt (row 27 of 32), with the lower legs drawn separately below
  // the seat.
  c.beginPath(); c.rect(u - 40, v - 70, 80, 71); c.clip(); who(u, v + 6, face, null, HELD[p.id]?.(p, t)); c.restore()
  if (pose !== 'high') { c.save(); c.translate(u - x, 0); legs(v); c.restore() }
}
