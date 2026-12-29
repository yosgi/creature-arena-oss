// The ground of Red Rock Valley, painted from the drawing in server/world/maps/red_rock_valley.py (sent along as the
// variant of one decal; the letters are explained there). Rock in bands of colour, a river of fire under a
// breaking crust, springs with coloured rims, and the bed of a river that is no longer there.
// Loose materials are looked up at a wobbling position, so no cell border shows; built things keep their edges.
import { noise } from '../terrain.js'
import { hash3, bayer, K } from './pix.js'

const T = 24, LOOSE = '.,dbh'
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
const at = (map, x, y) => map[clamp(y, 0, map.length - 1)][clamp(x, 0, map[0].length - 1)]
const soft = o => ({ dark: .05, light: .04, shift: 5, ...o })
const SAND = K('#c67f52', soft()), PATH = K('#dfae7c', soft({ dark: .06 })), DRY = K('#bd9a50', soft({ dark: .07, light: .05 })), BLADE = K('#a98a3e'), MUD = K('#b5805a', soft({ dark: .07 })), SOIL = K('#94603f', soft({ dark: .07 }))
const PAVE = ['#cf9268', '#c0805c', '#d8a27a', '#b9775a'].map(h => K(h)), JOINT = K('#8a5240'), SLAB = [K('#7a4038'), K('#8c463a'), K('#6d3b38')]
const STONE = [K('#a9715a'), K('#9a6554'), K('#b57f63')], CRUST = K('#4a2f33'), INK = [58, 30, 36]
const FIRE = [[120, 26, 22], [176, 40, 22], [222, 72, 24], [246, 122, 34], [255, 178, 62], [255, 226, 128]]
const mixed = (a, b, k) => [a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k], dim = (c, k) => [c[0] * k, c[1] * k, c[2] * k]
const dith = (X, Y) => bayer(X & 1023, Y & 1023)

// ---- Outlines worked out once for the whole map ----
let S = null
// How much of the surroundings belongs to `letters`, 0 to 1 at every point: its line at one half is the drawing with
// rounded corners. shut: beyond the map the last cell goes on.
function field(map, letters, R) {
  const W = map[0].length * T, H = map.length * T
  let a = new Float32Array(W * H), b = new Float32Array(W * H)
  for (let y = 0; y < H; y++) { const row = map[y / T | 0]; for (let x = 0; x < W; x++) a[y * W + x] = letters.includes(row[x / T | 0]) ? 1 : 0 }
  const blur = (n, m, step, next) => {
    for (let j = 0; j < m; j++) { const o = j * next, first = a[o], last = a[o + (n - 1) * step]; let sum = first * (R + 1); for (let i = 0; i < R; i++) sum += a[o + i * step]
      for (let i = 0; i < n; i++) { sum += i + R < n ? a[o + (i + R) * step] : last; b[o + i * step] = sum / (R * 2 + 1); sum -= i - R >= 0 ? a[o + (i - R) * step] : first } }
    [a, b] = [b, a]
  }
  for (let k = 0; k < 2; k++) { blur(W, H, 1, W); blur(H, W, W, 1) }
  return a
}
function survey(map) {
  const key = map.join('')
  if (S?.key === key) return
  const W = map[0].length * T, H = map.length * T, a = field(map, 'K', 8), rock = new Uint8Array(W * H), foot = new Uint8Array(W * H), rise = new Uint8Array(W * H), west = new Uint8Array(W * H), east = new Uint8Array(W * H)
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const n = y * W + x, v = a[n]
    rock[n] = v > .98 || v > .3 && v + (noise(281, x / 13, y / 11) - .5) * .4 + (noise(282, x / 4, y / 4) - .5) * .16 > .52 ? 1 : 0
    if (rock[n]) { west[n] = x ? Math.min(255, west[n - 1] + 1) : 255; rise[n] = y ? Math.min(255, rise[n - W] + 1) : 255 }
    else foot[n] = y && (rock[n - W] ? 1 : foot[n - W] && Math.min(255, foot[n - W] + 1))
  }
  for (let y = H - 1; y >= 0; y--) for (let x = W - 1; x >= 0; x--) { const n = y * W + x; if (rock[n]) { east[n] = x < W - 1 ? Math.min(255, east[n + 1] + 1) : 255; foot[n] = y < H - 1 ? Math.min(255, foot[n + W] + 1) : 255 } }
  S = { key, W, H, rock, foot, rise, west, east, spring: field(map, 'o', 9), bed: field(map, 'b', 10), fire: field(map, '~', 11) }
}

// ---- Loose ground ----
// Red sand: the wind has drawn it in long low waves, and here and there it is bleached.
function sand(X, Y) {
  const u = X + noise(405, X / 40, Y / 34) * 60 + noise(406, X / 12, Y / 10) * 14, w = Y + noise(407, X / 44, Y / 30) * 40, long = noise(401, u / 74, w / 34), b = dith(X, Y) * .07, wave = Math.sin(Y * .4 + X * .05 + noise(402, X / 30, Y / 22) * 8)
  let v = long > .62 + b ? 4 : long < .33 + b ? 2 : 3
  if (wave > .9 && long > .45) v++
  else if (wave < -.95 && long < .6) v--
  const q = hash3(X >> 1, Y >> 1, 403)
  if (q < .003) return SAND[0]
  if (q > .9975) return PAVE[2][5]
  if (hash3(X, Y, 404) < .012) v--
  return SAND[clamp(v, 1, 5)]
}
function path(X, Y) {
  const k = noise(411, X / 24, Y / 14) * .7 + noise(412, X / 6, Y / 5) * .3, b = dith(X, Y) * .07, bit = hash3(X >> 1, Y >> 1, 413)
  if (bit < .006) return PATH[5]
  if (bit > .985) return PATH[1]
  return PATH[k > .63 + b ? 4 : k < .34 + b ? 2 : 3]
}
// Dry grass: thin golden tufts leaning with the warm wind, sand between them.
function dry(X, Y) {
  for (let r = 0; r < 2; r++) for (let q = -1; q <= 1; q++) {
    const gy = Math.floor(Y / 10) + r, gx = Math.floor(X / 13) + q, seed = hash3(gx, gy, 421)
    if (seed < .4) continue
    const bx = gx * 13 + hash3(gx, gy, 422) * 13, by = gy * 10 + hash3(gx, gy, 423) * 9, up = by - Y, tall = 5 + seed * 8
    if (up < 0 || up > tall) continue
    for (let n = 0; n < 4; n++) { const lean = (n - 1.5) * .42 + .14, x = bx + (n - 1.5) * 1.2 + lean * up; if (Math.abs(X - x) < .75) return up > tall - 2 ? DRY[5] : BLADE[n === 0 ? 1 : up < 3 ? 1 : n === 3 ? 4 : 3] }
  }
  const k = noise(424, X / 21, Y / 14)
  return k > .5 + dith(X, Y) * .16 ? DRY[k > .7 ? 3 : 2] : mixed(sand(X, Y), DRY[2], .25)
}
// Cracked mud: plates that curl up at their rims, with the shells of river mussels between them.
const cell = { gap: 0, u: 0, v: 0, tone: 0 }
function plates(X, Y, w, h, seed) {
  const a = Math.floor(X / w), b = Math.floor(Y / h)
  let one = 99, two = 99
  for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) {
    const u = X - (a + i + .15 + hash3(a + i, b + j, seed) * .7) * w, v = Y - (b + j + .15 + hash3(a + i, b + j, seed + 1) * .7) * h, d = Math.hypot(u / w, v / h) * 16
    if (d < one) { two = one; one = d; cell.u = u / w; cell.v = v / h; cell.tone = hash3(a + i, b + j, seed + 2) } else if (d < two) two = d
  }
  cell.gap = two - one
  return cell
}
function bed(X, Y) {
  const f = S.bed[Y * S.W + X], wide = noise(434, (X + noise(436, X / 30, Y / 20) * 50) / 60, Y / 16), q = hash3(X >> 2, Y >> 1, 433)
  if (q < .0016) return hash3(X >> 2, Y >> 1, 437) < .5 ? [240, 226, 214] : [196, 176, 190]
  // Where the water stood longest the mud has split; the rest is silt, in the lines of the old current.
  const run = Math.sin(Y * .62 + X * .03 + noise(438, X / 40, Y / 14) * 9), { gap, u, v } = plates(X + noise(431, X / 9, Y / 9) * 6, Y, 27, 17, 432)
  const split = clamp((wide - .4) * 6, 0, 1)
  if (gap < 1.2 * split) return MUD[1]
  let k = 3 + (run > .86 ? .8 : run < -.9 ? -.8 : 0) - (f < .62 ? .6 : 0) + (wide > .72 ? .7 : 0)
  if (split > .4) k += -u * .9 - v * 1.1
  return MUD[clamp(Math.round(k + (dith(X, Y) - .5) * .4), 1, 5)]
}
function loose(k, X, Y) { return k === 'd' ? path(X, Y) : k === ',' ? dry(X, Y) : k === 'b' ? bed(X, Y) : k === 'h' ? slab(X, Y) : sand(X, Y) }
// Black slabs over the fire: warm in the joints.
function slab(X, Y) {
  const { gap, u, v, tone } = plates(X, Y, 33, 25, 441), R = SLAB[tone * 3 | 0]
  if (gap < 1.4) return FIRE[noise(442, X / 14, Y / 14) > .5 ? 3 : 1]
  if (gap < 2.6) return R[1]
  return R[clamp(Math.round(3.2 - u * 1.4 - v * 1.7 + (hash3(X >> 1, Y >> 1, 443) < .1 ? -1 : 0)), 1, 5)]
}
const AROUND = [[0, 1], [1, 0], [-1, 0], [0, -1], [.7, .7], [-.7, .7], [.7, -.7], [-.7, -.7]]
function material(X, Y, map, own) {
  const u = X + (noise(451, X / 27, Y / 24) - .5) * 44 + (noise(455, X / 12, Y / 13) - .5) * 20 + (noise(452, X / 5, Y / 5) - .5) * 6, v = Y + (noise(453, X / 27, Y / 24) - .5) * 36 + (noise(454, X / 5, Y / 5) - .5) * 6
  const k = at(map, Math.floor(u / T), Math.floor(v / T))
  // Grass grows in from the edge in tongues, and nowhere along a line.
  if (k === ',') { const q = at(map, Math.floor((u + (noise(456, X / 16, Y / 15) - .5) * 70) / T), Math.floor((v + (noise(457, X / 16, Y / 15) - .5) * 60) / T)); return LOOSE.includes(q) ? q : k }
  if (LOOSE.includes(k)) return k
  if (LOOSE.includes(own)) return own
  for (const r of [10, 18, 27, 36]) for (const [i, j] of AROUND) { const q = at(map, Math.floor((u + i * r) / T), Math.floor((v + j * r) / T)); if (LOOSE.includes(q)) return q }
  return '.'
}

// ---- Rock ----
// The layers of the canyon, from the foot up: each as thick as it likes, the same all over the valley.
const BANDS = [['#8c3f38', 7], ['#b4533e', 9], ['#d98a56', 4], ['#a5463a', 8], ['#c8674a', 7], ['#ecb983', 3], ['#b14f3c', 10], ['#dc9560', 5], ['#9a4238', 6]].map(([h, n]) => [K(h), n])
const LAYERS = BANDS.flatMap(([R, n]) => Array(n).fill(R))
const layer = q => LAYERS[((Math.floor(q) % LAYERS.length) + LAYERS.length) % LAYERS.length]
const edge = q => layer(q) !== layer(q - 1)
function crag(X, Y) {
  const { W, H, rock, foot, rise, west, east } = S, n = Y * W + X
  if (X < 0 || Y < 0 || X >= W || Y >= H || !rock[n]) return null
  const low = foot[n], up = rise[n], l = west[n], r = east[n], all = low + up
  if (low < 2 || up < 2 || l < 2 || r < 2) return INK
  const front = x => x >= 0 && x < W && rock[Y * W + x] && Math.abs(foot[Y * W + x] - low) > 12 && foot[Y * W + x] > low
  const high = Math.min(46, all * .62) + (noise(283, X / 11, 3) - .5) * 9, face = low < high
  if (face && (front(X - 1) || front(X + 1))) return BANDS[0][0][0]
  if (face) {
    // Buttresses: pillars with a lit left side and a dark cleft between them.
    const wide = 15 + noise(461, X / 50, 2) * 12, col = X + (noise(462, X / 14, Y / 30) - .5) * 9, p = (col / wide) - Math.floor(col / wide), id = Math.floor(col / wide)
    const q = low + (noise(463, X / 46, Y / 90) - .5) * 14 + hash3(id, 3, 464) * 3
    let v = 3.9 - p * 2.1 + (hash3(id, 5, 465) - .5) * .9 - (r < 8 ? 1 : 0) + (l < 7 ? .5 : 0) - (low < 7 ? .9 : 0)
    if (p > .93) v = .6
    if (high - low < 3) return SAND[5]
    if (high - low < 5) v -= 1.2
    if (edge(q)) v -= 1.1
    if (hash3(X >> 2, Y >> 1, 466) < .07) v -= .9
    return layer(q)[clamp(Math.round(v), 0, 5)]
  }
  // The top: the same layers, worn into long curves.
  const rim = Math.min(l, r, up) - 2 + (noise(288, X / 7, Y / 7) - .5) * 5, lip = low - high
  if (rim < 7 || lip < 3) return PATH[clamp(Math.round(3.6 + (noise(467, X / 8, Y / 6) - .5) * 2), 3, 5)]
  if (rim < 9 || lip < 5) return SAND[1]
  const q = noise(468, X / 88, Y / 52) * 95 + noise(469, X / 23, Y / 15) * 7, c = layer(q)[edge(q) ? 2 : 3]
  const { gap, tone } = plates(X, Y, 46, 30, 470)
  let out = mixed(c, SAND[2], .52)
  if (gap < 1.1 && tone > .35) out = dim(out, .8)
  if (noise(471, X / 26, Y / 18) > .7) out = mixed(out, dry(X, Y), .75)
  return dim(out, .84)
}

// ---- Fire ----
// A slow river: plates of crust drift on it, thick at the banks, and between them the fire shows. d is how far in
// from the bank a point lies.
function lava(X, Y, d) {
  const f = S.fire[Y * S.W + X], flow = noise(481, X / 40, Y / 26) * 26, { gap, u, v, tone } = plates(X + flow, Y + noise(482, X / 30, Y / 22) * 16, 42, 21, 483)
  const open = (f - .52) * 13 - .6 + (noise(484, X / 60, Y / 24) - .5) * 9 + (tone - .5) * 2.4   // the middle runs free, the banks are nearly shut
  const w = gap - open + dith(X, Y) * .5
  if (d < 2.5) return FIRE[2]
  if (w > 0) {
    if (w < .9) return FIRE[1]
    const lit = 2.6 - u * 1.5 - v * 2.2
    if (hash3(X >> 1, Y >> 1, 485) < .02) return FIRE[2]
    return CRUST[clamp(Math.round(lit), 0, 4)]
  }
  const heat = -w * .34 + noise(486, X / 22 + noise(487, X / 9, Y / 9), Y / 4) * 2.2
  return FIRE[clamp(Math.round(1.6 + heat), 2, 5)]
}
// Land at the river is burnt black, and glows a little.
function bank(X, Y, w) {
  const k = plates(X, Y, 9, 7, 491)
  if (w > -3) return k.gap < 1 ? FIRE[2] : CRUST[k.tone < .5 ? 1 : 2]
  return CRUST[clamp(Math.round(2.4 - k.u * 1.6 - k.v * 2), 0, 4)]
}
// Cold crust one can walk on: thick plates with the fire in the cracks at the sides.
function crossing(X, Y, map, cx, cy) {
  const { gap, u, v, tone } = plates(X, Y, 19, 14, 495), x = X - cx * T, y = Y - cy * T
  const rim = Math.min(at(map, cx, cy - 1) === '~' ? y : 99, at(map, cx, cy + 1) === '~' ? 23 - y : 99, at(map, cx - 1, cy) === '~' ? x : 99, at(map, cx + 1, cy) === '~' ? 23 - x : 99) + (noise(496, X / 7, Y / 7) - .5) * 7
  if (rim < 1) return null
  if (gap < 1.2) return rim < 8 ? FIRE[2] : CRUST[0]
  return K('#6d4a48')[clamp(Math.round(3 - u * 1.5 - v * 2 + (tone - .5) - (rim < 4 ? 1 : 0)), 1, 5)]
}
// The old bridge on the main road: three cells wide, big worn slabs, and a kerb on both sides.
function bridge(X, Y, cx, cy) {
  const x = X - 31 * T, y = Y - 13 * T, end = Math.min(y, 5 * T - 1 - y)
  const side = Math.min(x, 71 - x)
  if (side < 9) {
    const n = Math.floor(y / 17), e = y - n * 17, R = STONE[n % 3]
    if (e === 0 || side === 0) return R[1]
    if (side === 8) return JOINT[0]
    return R[clamp((side < 3 ? 5 : side < 6 ? 4 : 2) - (e > 14 ? 1 : 0) - (hash3(X >> 1, Y >> 1, 501) < .12 ? 1 : 0), 1, 5)]
  }
  const row = Math.floor(y / 14), e = y - row * 14, w = 18 + (row % 2) * 6, u = x - 9 + (row % 2) * 7, n = Math.floor(u / w), f = u - n * w, R = PAVE[Math.floor(hash3(n, row, 502) * 4)]
  if (e === 13 || f === 0) return JOINT[1]
  return R[clamp(3 + (e === 0 ? 1 : 0) - (e === 12 ? 1 : 0) + (hash3(X >> 1, Y >> 1, 503) < .08 ? -1 : 0) + (end < 5 ? -1 : 0), 1, 5)]
}

// ---- Water ----
// The pool that seeps in from the lake: dull and shallow, with a dark wet rim where it eats into the sand.
const RINGS = [K('#8f5340'), K('#a9744a'), K('#8f8258'), K('#6b8070'), K('#4f7378'), K('#456672')]
function spring(X, Y) {
  const f = S.spring[Y * S.W + X] + (noise(511, X / 9, Y / 8) - .5) * .12
  if (f < .3) return null
  if (f < .42) return PATH[f < .34 ? 2 : hash3(X >> 1, Y >> 1, 512) < .3 ? 5 : 4]
  if (f < .455) return RINGS[0][1]
  const q = (f - .455) * 9 + dith(X, Y) * .5, n = clamp(Math.floor(q), 0, 5), ripple = Math.sin(Y * .7 + noise(513, X / 13, Y / 9) * 7)
  return RINGS[n][clamp(3 + (n > 2 && ripple > .93 ? 1 : n > 2 && ripple < -.96 ? -1 : 0) + (noise(514, X / 16, Y / 12) > .6 ? 1 : 0), 1, 5)]
}

// ---- What people built ----
// The street: flat red stones, laid long ago and worn round; the sand comes in from the sides.
function paving(X, Y, map, cx, cy) {
  const x = X - cx * T, y = Y - cy * T, off = (i, j) => !'vs'.includes(at(map, cx + i, cy + j))
  const d = Math.min(off(-1, 0) ? x : 99, off(1, 0) ? 23 - x : 99, off(0, -1) ? y : 99, off(0, 1) ? 23 - y : 99) + (noise(521, X / 9, Y / 9) - .5) * 9 - noise(525, X / 21, Y / 15) * 5
  if (d < 1) return null
  const { gap, u, v, tone } = plates(X, Y, 17, 13, 522), R = PAVE[Math.floor(tone * 4)]
  if (gap < 1.5) return d < 5 || noise(523, X / 10, Y / 10) > .6 ? sand(X, Y) : JOINT[2]
  if (d < 6 && tone > .55) return null
  return R[clamp(Math.round(3.2 - u * 1.2 - v * 1.7 + (hash3(X >> 1, Y >> 1, 524) < .06 ? -1 : 0)), 1, 5)]
}
// Steps up the hill of the grave, two to a cell.
function steps(X, Y, map, cx, cy) {
  const y = Y % 12, x = X - 16 * T, n = Math.floor(Y / 12), side = Math.min(x, 71 - x)
  if (side < 4) return STONE[n % 3][side === 0 ? 1 : side < 3 ? 4 : 2]
  if (y > 8) return JOINT[y === 11 ? 0 : 1]
  const seam = (x + (n % 2) * 9) % 23
  return PAVE[n % 4][seam === 0 ? 1 : y === 0 ? 5 : y < 6 ? 4 : 3]
}
// Fields that nobody tills: low walls of loose stones, and the furrows still to be seen.
function terrace(X, Y, map, cx, cy) {
  const n = (i, j) => at(map, cx + i, cy + j) === 'n', x = X - cx * T, y = Y - cy * T, wob = (noise(531, X / 10, Y / 10) - .5) * 5
  const side = Math.min(n(-1, 0) ? 99 : x, n(1, 0) ? 99 : 23 - x) + wob, up = n(0, -1) ? 99 : y + wob, low = n(0, 1) ? 99 : 23 - y + wob
  if (Math.min(side, up) < 0) return null
  if (low < 9) {
    if (low < 0) return null
    const k = plates(X, Y, 11, 8, 532)
    return k.gap < 1.3 ? JOINT[0] : STONE[k.tone * 3 | 0][clamp(Math.round(3.4 - k.u * 1.6 - k.v * 2.4 - (low < 2 ? 1 : 0)), 1, 5)]
  }
  if (side < 3 || up < 3) return SOIL[2]
  const f = (Y + (noise(533, X / 26, Y / 40) - .5) * 9 + 900) % 10, heap = Math.cos((f - 1) / 10 * Math.PI * 2)
  if (noise(534, X / 19, Y / 13) > .63) return dry(X, Y)
  return SOIL[clamp(Math.round(2.9 + heap * 1.1 - (hash3(X >> 1, Y >> 1, 535) < .1 ? 1 : 0)), 1, 5)]
}
function pixel(X, Y, cx, cy, map, own, w) {
  if (own === '+' && cx > 30 && cx < 34) return bridge(X, Y, cx, cy)
  if (own !== '+') { const c = crag(X, Y); if (c) return c }
  if (own === '+') return crossing(X, Y, map, cx, cy) || lava(X, Y, 9)
  if (w >= 0) return lava(X, Y, w)
  if (own === '~') return bank(X, Y, w)
  const water = spring(X, Y)
  if (water) return water
  if (own === 's') return steps(X, Y, map, cx, cy)
  if (own === 'v') { const c = paving(X, Y, map, cx, cy); if (c) return c }
  if (own === 'n') { const c = terrace(X, Y, map, cx, cy); if (c) return c }
  let c = loose(material(X, Y, map, own), X, Y)
  // The bank of the dry river throws a small shadow into it.
  const b = S.bed[Y * S.W + X], above = Y > 5 ? S.bed[(Y - 5) * S.W + X] : b
  if (b > .5 && above < .5) c = dim(c, .8)
  const d = S.foot[Y * S.W + X]
  if (d && d < 12) c = d > 2 && hash3(X >> 2, Y >> 1, 341) < .08 ? BANDS[1][0][d < 7 ? 2 : 4] : dim(c, .64 + d * .03)
  // Burnt ground beside the fire, and its light on what lies further off.
  const near = S.fire[Y * S.W + X]
  if (near > .2 + dith(X, Y) * .07 + (noise(541, X / 8, Y / 8) - .5) * .12) return bank(X, Y, w)
  if (near > .02) c = mixed(c, [232, 104, 40], Math.min(.36, near * .9) * (dith(X, Y) > .3 ? 1 : .7))
  return c
}
// Paints a baked piece of terrain (ground.js) anew, from cell x0, y0 on.
export function valleyGround({ data, w, h }, x0, y0, map, model) {
  survey(map)
  for (let cy = y0; cy < Math.min(map.length, y0 + h / T); cy++) for (let cx = x0; cx < Math.min(map[0].length, x0 + w / T); cx++) {
    const own = at(map, cx, cy), sea = model.fields[6](cx, cy)
    for (let j = 0; j < T; j++) for (let i = 0; i < T; i++) {
      const c = pixel(cx * T + i, cy * T + j, cx, cy, map, own, sea ? sea[j * T + i] : -99), o = ((cy - y0) * T + j) * w * 4 + ((cx - x0) * T + i) * 4
      data[o] = c[0]; data[o + 1] = c[1]; data[o + 2] = c[2]; data[o + 3] = 255
    }
  }
}
