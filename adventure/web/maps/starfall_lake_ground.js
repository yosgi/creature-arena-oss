// The ground of Starfall Lake, painted over the terrain cell by cell from the drawing in
// server/world/maps/starfall_lake.py (sent along as the variant of one decal; the letters are explained there).
// The curves of terrain.js stay: roads, banks and water are only given their own material where its fields say
// so. The boardwalk, the terrace and the rock ledge are painted whole.
import { noise } from '../terrain.js'
import { hash3, bayer, K } from './pix.js'

const T = 24, WATER = 6, SHORE = 2, PATH = 4
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
const at = (map, x, y) => map[y]?.[x] ?? 'T'
const wet = k => '~vij'.includes(k)

// ---- The boardwalk ----
// [first column, row, last column, row, way one walks]: planks lie across the way. The first that holds a
// cell counts, so the corners belong to the piece that goes north and south.
const PIECES = [
  [19, 23, 21, 28, 'v'], [44, 21, 46, 26, 'v'], [28, 21, 36, 28, 'p'], [32, 18, 33, 20, 'v'], [36, 29, 37, 33, 'v'],
  [15, 33, 17, 36, 'v'], [26, 22, 27, 23, 'f'],
  [9, 23, 18, 25, 'h'], [22, 26, 27, 28, 'h'], [37, 21, 43, 23, 'h'], [47, 24, 55, 26, 'h'], [56, 23, 63, 25, 'h'],
]
const pieceAt = (x, y) => PIECES.find(p => x >= p[0] && x <= p[2] && y >= p[1] && y <= p[3]) || PIECES[7]
// Silver from sun and rain; here and there a new board that Auntie Sedge has put in.
const OLD = ['#ab9f8d', '#b8aa94', '#9d9486', '#ae9d85', '#a39a90'].map(h => K(h)), NEW = K('#cfa86e'), PONTOON = ['#8f9a92', '#87928e', '#9aa298'].map(h => K(h))
const PILE = K('#77695b'), MOSS = K('#6f8f5a'), GAP = [58, 52, 56]
const decked = k => k === 'b' || k === 'e'
// Water seen between the ends of the planks.
const WATERS = K('#317caf')
const deepen = (X, Y) => WATERS[noise(3, X / 9, Y / 5) > .6 ? 2 : 1]

function deck(X, Y, cx, cy, map) {
  const [x0, y0, x1, y1, way] = pieceAt(cx, cy), across = way === 'h'
  // a runs along the way, b along the planks.
  const a = across ? X : Y, b = across ? Y : X, k = Math.floor(a / 6), row = a - k * 6
  const open = (i, j) => !decked(at(map, cx + i, cy + j)) && !'dB'.includes(at(map, cx + i, cy + j))
  const x = X - cx * T, y = Y - cy * T
  const near = across ? [open(0, -1) ? y : 99, open(0, 1) ? T - 1 - y : 99] : [open(-1, 0) ? x : 99, open(1, 0) ? T - 1 - x : 99]
  // Planks end unevenly over the water.
  const uneven = n => way === 'p' || way === 'f' ? 0 : Math.floor(hash3(k, n + 3, 51) * 3)
  if (near[0] < uneven(0) || near[1] < uneven(1)) return wet(at(map, cx + (across ? 0 : near[0] < 9 ? -1 : 1), cy + (across ? near[0] < 9 ? -1 : 1 : 0))) ? deepen(X, Y) : null
  // Ends of the way over water, and the frame of the platform: a beam.
  const rim = Math.min(open(-1, 0) ? x : 99, open(1, 0) ? T - 1 - x : 99, open(0, 1) ? T - 1 - y : 99, open(0, -1) ? y : 99)
  const frame = way === 'p' || way === 'f'
  if (frame && rim < 5) {
    const R = way === 'f' ? PONTOON[1] : OLD[2]
    return R[rim === 0 ? 5 : rim === 4 ? 0 : (rim < 2 ? X + Y : X) % 37 === 0 ? 1 : rim === 1 ? 4 : 3]
  }
  if (!frame && (across ? Math.min(open(-1, 0) ? x : 99, open(1, 0) ? T - 1 - x : 99) : Math.min(open(0, -1) ? y : 99, open(0, 1) ? T - 1 - y : 99)) < 4) return PILE[(across ? x : y) % 4 ? 3 : 1]
  // Where one piece meets the next lies a beam.
  if (way === 'v' && (cx === x0 && x === 0 && decked(at(map, cx - 1, cy)) || cx === x1 && x === 23 && decked(at(map, cx + 1, cy)))) return PILE[0]
  const joint = frame ? (b + Math.floor(hash3(k, 9, 54) * 60)) % 61 : 99, n = frame ? Math.floor((b + Math.floor(hash3(k, 9, 54) * 60)) / 61) : 0
  if (row === 5 || joint === 0) return row === 5 && hash3(k, b >> 2, 58) < .75 ? GAP : PILE[0]
  const id = hash3(k * 7 + n, x0 + y0, 52), tone = hash3(k, n + x0, 53)
  const R = way === 'f' ? PONTOON[Math.floor(id * 3)] : id > .955 ? NEW : OLD[Math.floor(id * 5.2) % 5]
  let v = tone < .25 ? 2 : tone > .8 ? 4 : 3
  if (row === 0) v++
  else if (row === 4) v--
  // Nails over the beams below, worn heads.
  const beam = across ? Math.min(Math.abs(y - (cy === y0 ? 5 : cy === y1 ? 18 : -9)), 9) : Math.min(Math.abs(X - x0 * T - 5), Math.abs((x1 + 1) * T - 6 - X))
  if (row === 2 && beam === 0) return PILE[0]
  // Grain and a wet dark foot near the water.
  if (hash3(b >> 3, k * 3 + (row >> 1), 55) < .15) v--
  if (Math.min(near[0], near[1]) < 5 && hash3(b >> 1, k, 56) < .35) v--
  // Moss in old boards.
  if (id < .14 && noise(57, X / 5, Y / 5) > .66) return MOSS[v]
  return R[clamp(v, 1, 5)]
}
// A star of seven rays let into the platform, in pale and dark wood.
const STAR = [32 * T + 12, 25 * T, 58]
const PALE = K('#d9c9a4'), DUSK = K('#5f7f96')
function inlay(X, Y, c) {
  const u = X - STAR[0], v = (Y - STAR[1]) * 1.12, d = Math.hypot(u, v)
  if (d > STAR[2] + 7) return c
  const l = (c[0] + c[1] + c[2]) / 3, step = l > 178 ? 5 : l > 150 ? 4 : l > 120 ? 3 : l > 80 ? 2 : 0
  if (d > STAR[2] + 2) return DUSK[step]
  const a = Math.atan2(u, -v) / (Math.PI * 2) * 7 + 7.5, q = Math.abs(a % 1 - .5) * 2, edge = STAR[2] * (1 - q * .62) * (q < .02 ? 1 : 1)
  const ray = STAR[2] * .36 / (.36 + q * 1.5)
  if (d < 6) return PALE[step]
  if (d < ray && d < edge) return (a % 1 < .5 ? PALE : DUSK)[step]
  return c
}

// ---- Earth, pebbles, wet ground ----
const EARTH = K('#a98d66', { dark: .055, light: .045, shift: 5 }), NEEDLE = K('#8b6a45'), STONES = ['#a3abb0', '#8f9aa3', '#b9b8ae', '#97a59f', '#c4c2ba'].map(h => K(h)), DAMP = ['#6f7d88', '#64737f', '#7d868a'].map(h => K(h))
const MUD = K('#6d7a56', { dark: .05, light: .04 }), PUDDLE = K('#6f97a6', { dark: .05, light: .06 })
function earth(X, Y, d) {
  const k = noise(31, X / 19, Y / 13) * .7 + noise(32, X / 6, Y / 5) * .3, b = bayer(X & 1023, Y & 1023) * .07
  if (d < 2.2) return EARTH[hash3(X >> 1, Y >> 1, 30) < .5 ? 1 : 2]
  // Needles of the firs, in twos.
  const n = hash3(X >> 2, Y >> 1, 34)
  if (n < .035 && d > 3) return NEEDLE[n < .017 ? 2 : 4]
  let v = k > .62 + b ? 4 : k < .33 + b ? 2 : 3
  if (hash3(X >> 1, Y >> 1, 33) < .016) return STONES[0][4]
  if (hash3(X >> 1, (Y - 1) >> 1, 33) < .016) v = 1
  return EARTH[v]
}
// Round pebbles in a jittered grid; each is a small dome with light from the upper left. w: the waterline here.
function pebbles(X, Y, w) {
  const size = 7, gx = Math.floor(X / size), gy = Math.floor(Y / size)
  let best = 9, bu = 0, bv = 0, id = 0
  for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) {
    const a = gx + i, b = gy + j, r = 2.2 + hash3(a, b, 73) * 2.6, u = (X - (a + .2 + hash3(a, b, 71) * .6) * size) / r, v = (Y - (b + .2 + hash3(a, b, 72) * .6) * size) / (r * .78), d = u * u + v * v
    if (d < best) { best = d; bu = u; bv = v; id = hash3(a, b, 74) }
  }
  const damp = w > -6 + bayer(X & 1023, Y & 1023) * 3, set = damp ? DAMP : STONES, R = set[Math.floor(id * set.length)]
  if (best > 1) return damp ? DAMP[1][1] : best > 1.6 ? STONES[2][3] : STONES[1][1]
  return R[clamp(Math.round(3 - bu * 1 - bv * 1.4 + (id > .8 ? 1 : 0)), 1, 5)]
}
// Wet ground among the reeds: dark moss and puddles that hold a bit of sky. Its edge wanders between the cells.
const near = (map, x, y, kinds) => { for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) if (kinds.includes(at(map, x + i, y + j))) return true; return false }
function soaked(map, X, Y) {
  const u = X / T - .5, v = Y / T - .5, i = Math.floor(u), j = Math.floor(v), fx = u - i, fy = v - j, m = (x, y) => 'mr~d'.includes(at(map, x, y)) ? 1 : 0
  return (m(i, j) * (1 - fx) + m(i + 1, j) * fx) * (1 - fy) + (m(i, j + 1) * (1 - fx) + m(i + 1, j + 1) * fx) * fy + (noise(46, X / 9, Y / 7) - .5) * .55
}
function marsh(X, Y, k) {
  const n = noise(41, X / 21, Y / 11) * .75 + noise(42, X / 6, Y / 5) * .25
  if (k > .8 && n > .66) return PUDDLE[n > .7 ? (hash3(X >> 2, Y, 43) < .1 ? 5 : 3) : 1]
  if (k > .8 && n > .63) return MUD[1]
  if (k < .56) return MUD[4]
  return MUD[clamp((n < .4 ? 3 : 2) + (hash3(X, Y, 45) < .1 ? 1 : 0), 1, 5)]
}

// ---- The star terrace, its steps and the ledge ----
const SLATE = ['#a7aeb0', '#98a2a8', '#b3b3aa', '#9ea6a0'].map(h => K(h)), ROCK = K('#8b8f8c'), LIP = K('#6f9a6a'), SEAM = K('#5d6668')
function flags(X, Y, inside) {
  // Slabs of slate, broken as they came: cells of a jittered grid.
  const size = 17, gx = Math.floor(X / size), gy = Math.floor(Y / (size * .8))
  let d1 = 1e9, d2 = 1e9, id = 0
  for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) {
    const a = gx + i, b = gy + j, u = X - (a + .15 + hash3(a, b, 81) * .7) * size, v = (Y - (b + .15 + hash3(a, b, 82) * .7) * size * .8) * 1.2, d = Math.hypot(u, v)
    if (d < d1) { d2 = d1; d1 = d; id = hash3(a, b, 83) } else if (d < d2) d2 = d
  }
  if (d2 - d1 < 1.5) return noise(84, X / 11, Y / 11) > .5 ? LIP[2] : SEAM[2]
  if (inside < 3) return SEAM[1]
  const R = SLATE[Math.floor(id * 4)]
  return R[clamp((id < .3 ? 2 : id > .75 ? 4 : 3) + (d2 - d1 < 2.6 ? 1 : 0) - (hash3(X, Y, 85) < .05 ? 1 : 0), 1, 5)]
}
function ledge(X, Y, cx, cy, map) {
  let up = 0
  while (at(map, cx, cy - up - 1) === 'K') up++
  let down = 0
  while (at(map, cx, cy + down + 1) === 'K') down++
  const y = Y - (cy - up) * T, tall = (up + down + 1) * T, side = cx === 13 && cy < 12
  if (side) {
    // The flank of the hill, seen half from above: grass hangs over at the left, broken rock falls to the right.
    const x = X - cx * T + (noise(91, Y / 9, 2) - .5) * 6
    // Grass has grown over most of it; rock shows only in places.
    const bare = noise(99, X / 14, Y / 17), end = Math.min(y, tall - y)
    if (x < 2 || end < 26 && Math.abs(x - 12) > 3 + end * .42) return null
    if (bare < .5) return x > 22 ? LIP[1] : LIP[clamp(Math.round(4.2 - x / 7 + (hash3(X >> 1, Y >> 1, 94) - .5) * 1.4), 1, 5)]
    if (x < 6 || bare < .53) return LIP[1]
    if (x > 21) return LIP[1]
    const block = Math.floor((Y + noise(98, X / 5, Y / 40) * 14) / 11)
    return ROCK[clamp(Math.round(4.3 - (x - 6) / 5 + (hash3(block, X >> 3, 92) - .5) * 1.8 - (noise(97, X / 5, Y / 4) > .68 ? 1.5 : 0)), 0, 5)]
  }
  const lip = 7 + noise(93, X / 9, 4) * 7
  if (y < lip - 3) return null
  if (y < lip) return LIP[hash3(X >> 1, Y, 94) < .4 ? 1 : 2]
  if (y > tall - 3 - noise(95, X / 6, 1) * 4) return LIP[1]
  const seam = Math.sin((Y + noise(96, X / 23, 1) * 15) * .5), col = noise(97, X / 6, Y / 17)
  return ROCK[clamp(Math.round(3 + seam * .8 + (col - .5) * 3.4 - (y - lip) / tall * 1.4), 0, 5)]
}
function steps(X, Y, cx, cy, map) {
  const x = X - 7 * T, y = Y - 12 * T, n = Math.floor(y / 8), row = y % 8
  if (x < 3 || x > 44) return ROCK[x < 1 || x > 46 ? 1 : 3]
  if (row > 5) return SEAM[row === 7 ? 0 : 1]
  const j = (x + (n % 2) * 9) % 23
  return SLATE[n % 4][j === 0 ? 1 : row === 0 ? 5 : hash3(X >> 1, Y, 98) < .1 ? 3 : 4]
}

// ---- Water ----
// The front beam, the piles and the shade below a deck; stones on the bottom where it is shallow.
let shade = 1
function water(X, Y, cx, cy, map, w) {
  const x = X - cx * T, y = Y - cy * T, k = (i, j) => at(map, cx + i, cy + j)
  if (decked(k(0, -1)) || k(0, -1) === 'B') {
    const low = pieceAt(cx, cy - 1)[4] === 'f'
    if (low && y < 4) return PONTOON[1][y < 3 ? 1 : 0]
    if (!low && y < 7) return y === 0 ? PILE[4] : y < 5 ? PILE[(X % 48) === 7 ? 0 : 2] : PILE[0]
    const p = (X + 12) % 48, foot = low ? 0 : 20 + (hash3(Math.floor((X + 12) / 48), 2, 59) * 3 | 0)
    if (p < 6 && y < foot) return y > foot - 4 ? MOSS[p < 2 ? 2 : 1] : PILE[p === 0 ? 4 : p < 3 ? 3 : p < 5 ? 2 : 1]
    if (p < 8 && foot && y === foot) return [205, 230, 236]
    shade = y < 13 ? .55 : y < 18 + noise(60, X / 6, 1) * 5 ? .74 : 1
  }
  // No foam towards the stepping stones: the pond goes on between them.
  if (k(1, 0) === 'o' && x > 15) return map.look(X - (x - 15) * 2 - 1, Y)
  if (k(-1, 0) === 'o' && x < 8) return map.look(X + (8 - x) * 2, Y)
  if (decked(k(-1, 0)) && x < 6) shade = Math.min(shade, .74)
  if (w > 2.5 && w < 15) {
    const gx = X >> 3, gy = Y >> 2, q = hash3(gx, gy, 61)
    if (q < .16 * (1 - w / 17)) { const u = (X & 7) - 3.5, v = (Y & 3) - 1.5; if (u * u / 9 + v * v / 2.4 < 1) shade = q < .05 ? 1.17 : .84 }
  }
  return null
}
// The weir of the outflow: two gates of wood between stone piers, and the water that falls over them.
const FALL = K('#a9d8e6')
function weir(X, Y, cx, cy, map) {
  let x0 = cx
  while (at(map, x0 - 1, cy) === 'w') x0--
  let n = 1
  while (at(map, x0 + n, cy) === 'w') n++
  const x = X - x0 * T, y = Y - cy * T, wide = n * T, mid = Math.abs(x - wide / 2)
  if (x < 6 || x >= wide - 6 || mid < 3) return SLATE[(y >> 3) % 4][y < 3 ? 5 : (y & 7) === 7 ? 1 : x % (wide / 2) < 2 ? 4 : 3]
  if (y < 4) return PILE[y === 0 ? 5 : y === 3 ? 0 : 4]
  if (y < 13) return PILE[(y - 4) % 4 === 3 ? 0 : hash3(X >> 2, y >> 2, 99) < .3 ? 2 : 3]
  return FALL[clamp(Math.round(3 + (hash3(X >> 1, 5, 100) - .4) * 3 + (y > 20 ? 1 : 0)), 2, 5)]
}
// Flat stones across the frog pond, worn in the middle, with the pond around them.
function stepping(X, Y, cx, cy, POND, look) {
  const mx = cx * T + 12 + (hash3(cx, cy, 63) - .5) * 5, my = cy * T + 12, u = (X - mx) / 10.5, v = (Y - my) / 8, d = Math.hypot(u, v) + (noise(64, X / 5, Y / 5) - .5) * .2
  if (d < .88) return SLATE[(cy + 1) % 4][clamp(Math.round(3.6 - u * .8 - v * 1.2), 2, 5)]
  if (d < 1 && v > 0) return SEAM[1]
  if (d < 1.22) return v > 0 ? POND[1] : [196, 224, 234]
  const x = X - cx * T
  return look(x < 12 ? cx * T - 9 - x : (cx + 1) * T + 9 + 23 - x, Y) || POND[3]
}

const ROOFED = 'gSKB'
export function lakeGround({ data, w, h }, x0, y0, drawing, model) {
  // look: the colour painted so far at a pixel of the map, null outside this chunk.
  const look = (X, Y) => { const i = X - x0 * T, j = Y - y0 * T, o = (j * w + i) * 4; return i < 0 || j < 0 || i >= w || j >= h ? null : [data[o], data[o + 1], data[o + 2]] }
  const map = Object.assign([...drawing], { look })
  for (let cy = y0; cy < y0 + h / T; cy++) for (let cx = x0; cx < x0 + w / T; cx++) {
    const own = at(map, cx, cy)
    const sea = model.fields[WATER](cx, cy), bank = model.fields[SHORE](cx, cy), road = model.fields[PATH](cx, cy)
    const plain = '.,'.includes(own) && !sea && !bank && !road
    const boggy = near(map, cx, cy, 'mr')
    if (plain && !boggy) continue
    for (let j = 0; j < T; j++) for (let i = 0; i < T; i++) {
      const X = cx * T + i, Y = cy * T + j, n = j * T + i, o = ((Y - y0 * T) * w + X - x0 * T) * 4, old = [data[o], data[o + 1], data[o + 2]]
      const s = sea ? sea[n] : -99, r = road ? road[n] : -99, g = bank ? bank[n] : -99
      shade = 1
      let c = null
      if (decked(own)) { c = deck(X, Y, cx, cy, map) || (s >= 0 ? null : earth(X, Y, 9)); if (c) c = inlay(X, Y, c) }
      else if (own === 'B') c = footbridge(X, Y, cx, cy, map)
      else if (own === 'o') c = stepping(X, Y, cx, cy, model.pal.ramps.shallow, map.look)
      else if (own === 'w') c = weir(X, Y, cx, cy, map)
      else if (own === 'S') c = steps(X, Y, cx, cy, map)
      else if (own === 'K') c = ledge(X, Y, cx, cy, map)
      else if (own === 'g') {
        const out = (a, b) => at(map, cx + a, cy + b) !== 'g', e = Math.min(out(-1, 0) ? i : 99, out(1, 0) ? 23 - i : 99, out(0, -1) ? j : 99, out(0, 1) ? 23 - j : 99) + (noise(86, X / 6, Y / 6) - .5) * 9
        c = e > 1 ? flags(X, Y, e) : r >= 0 ? earth(X, Y, r) : null
      }
      else if (s >= 0) c = water(X, Y, cx, cy, map, s)
      else if (r >= 0 && !ROOFED.includes(own)) c = earth(X, Y, r)
      else if (g >= 0) c = pebbles(X, Y, s)
      if (!c && own === 'K' && g >= 0) c = pebbles(X, Y, s)
      if (!c && s < 0 && r < 0 && boggy && !'TRKS'.includes(own)) { const k = soaked(map, X, Y); if (k > .5) c = marsh(X, Y, k) }
      if (!c) { if (shade !== 1) for (let q = 0; q < 3; q++) data[o + q] = Math.min(255, data[o + q] * shade); continue }
      data[o] = c[0]; data[o + 1] = c[1]; data[o + 2] = c[2]; data[o + 3] = 255
    }
  }
}
// The small bridges over the brook and the outflow: boards lie across the way, with a rounded beam at each side.
function footbridge(X, Y, cx, cy, map) {
  const y = Y - cy * T, k = Math.floor(X / 6), row = X - k * 6, top = at(map, cx, cy - 1) !== 'B', low = at(map, cx, cy + 1) !== 'B'
  if (top && y < 4 || low && y > 19) { const e = top && y < 4 ? y : y - 20; return PILE[e === 0 ? 5 : e === 3 ? 0 : 3] }
  if (row === 5) return GAP
  const id = hash3(k, 5, 66)
  return OLD[Math.floor(id * 5)][clamp((id < .4 ? 3 : 4) + (row === 0 ? 1 : 0) - (hash3(X, Y >> 2, 67) < .15 ? 1 : 0), 1, 5)]
}
