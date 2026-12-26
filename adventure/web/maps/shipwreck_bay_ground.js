// The ground of Shipwreck Bay, painted from the drawing in server/world/maps/shipwreck_bay.py (sent along
// as the variant of one decal). Letters: . sand, "," marram grass, d trodden path, p duckboards, c old paving,
// f wet flat, m ridge between the pans, t salt pan, n garden bed, v spillway, o washing pool, B bridge,
// K cliff, X under the hull, + deck on piles, ~ sea, i islet.
// Loose materials are looked up at a wobbling position, so no cell border shows; built things keep their edges.
import { noise } from '../terrain.js'
import { hash3, bayer, K } from './pix.js'

const T = 24, LOOSE = '.,df'
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
// Beyond the edge of the map the last cell goes on: open sea has no shore there.
const at = (map, x, y) => { const row = map[Math.max(0, Math.min(map.length - 1, y))], k = row?.[Math.max(0, Math.min(row.length - 1, x))] ?? 'K'; return k === 'i' ? '.' : k }
const soft = o => ({ dark: .045, light: .035, shift: 4, ...o })
const SAND = K('#dcc79c', soft()), PATH = K('#bfa379', soft({ dark: .05 })), WET = K('#b3a284', soft()), MARRAM = K('#a3a765', soft({ dark: .06, light: .05 })), BLADE = K('#8c9a55')
const BOARD = K('#ab9474'), PILE = K('#75614d'), DECK = K('#a48b69'), PAVE = ['#a3a398', '#969a95', '#aea998', '#8d9291'].map(h => K(h)), MOSS = K('#76915a')
const ROCK = K('#8b8784'), RUST = K('#a5805f'), SPRING = K('#5fb0b8'), SOIL = K('#7f6549'), RIDGE = K('#c9b28a', soft())
const POOL = [K('#6fa7a6', soft()), K('#9cc3bd', soft()), K('#d9b7ab', soft()), K('#dfe5df', soft())], CRUST = [246, 246, 238], FOAM = [220, 240, 238], SKY = [154, 186, 192]
const dim = (c, k) => [c[0] * k, c[1] * k, c[2] * k]
const mixed = (a, b, k) => [a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k]

// Wind has drawn long low ridges in the dry sand; shells and splinters lie about.
function sand(X, Y, w = -99) {
  const long = noise(201, X / 58, Y / 26), wave = Math.sin(Y * .52 + X * .06 + noise(202, X / 26, Y / 19) * 7), b = bayer(X & 1023, Y & 1023)
  let v = long > .62 + b * .06 ? 4 : long < .33 + b * .06 ? 2 : 3
  if (wave > .9 && long > .4) v++
  else if (wave < -.94 && long < .7) v--
  if (hash3(X, Y, 203) < .014) v--
  if (hash3(X >> 1, Y >> 1, 204) < .0016) return [246, 238, 222]
  if (w > -9 + b * 4) return WET[w > -2.6 + b * 1.4 ? 1 : clamp(v, 2, 4)]
  return SAND[clamp(v, 1, 5)]
}
// Trodden sand with crushed shells in it.
function path(X, Y) {
  const k = noise(211, X / 21, Y / 13) * .7 + noise(212, X / 6, Y / 5) * .3, b = bayer(X & 1023, Y & 1023) * .06, bit = hash3(X >> 1, Y >> 1, 213)
  if (bit < .008) return [238, 228, 206]
  let v = k > .64 + b ? 4 : k < .32 + b ? 2 : 3
  if (bit > .985) v = 1
  return PATH[v]
}
// Marram grass: tufts of long blades, all combed by the same wind, on sand that shows between them.
function marram(X, Y) {
  for (let r = 0; r < 3; r++) for (let q = -1; q <= 1; q++) {
    const gy = Math.floor(Y / 9) + r, gx = Math.floor(X / 11) + q, seed = hash3(gx, gy, 221)
    if (seed < .34) continue
    const bx = gx * 11 + hash3(gx, gy, 222) * 11, by = gy * 9 + hash3(gx, gy, 223) * 8, up = by - Y, tall = 8 + seed * 9
    if (up < 0 || up > tall) continue
    for (let n = 0; n < 4; n++) {
      const lean = (n - 1.2) * .34 + .28, x = bx + (n - 1.5) * 1.3 + lean * up + up * up * .018
      if (Math.abs(X - x) < .75 - up / tall * .3) return up > tall - 3 ? MARRAM[5] : BLADE[n === 0 ? 1 : n === 3 ? 4 : up < 3 ? 1 : 3]
    }
  }
  const k = noise(224, X / 17, Y / 12), b = bayer(X & 1023, Y & 1023)
  return k > .46 + b * .16 ? MARRAM[k > .66 ? 3 : 2] : mixed(sand(X, Y), MARRAM[2], .22)
}
// The flat at low tide: ripples that hold water, and the sky in it.
function flat(X, Y) {
  const wave = Math.sin(Y * .8 + Math.sin(X * .045) * 3 + noise(231, X / 18, Y / 12) * 6), pool = noise(232, X / 24, Y / 9), b = bayer(X & 1023, Y & 1023)
  if (pool > .66 + b * .03) return pool < .69 + b * .03 ? WET[1] : wave > .8 ? [196, 216, 216] : SKY
  if (hash3(X >> 1, Y >> 1, 233) < .005) return WET[0]
  return WET[clamp(3 + (wave > .55 ? 1 : wave < -.6 ? -1 : 0), 1, 5)]
}
function loose(k, X, Y, w) { return k === 'd' ? path(X, Y) : k === ',' ? marram(X, Y) : k === 'f' ? flat(X, Y) : sand(X, Y, w) }
// What lies at a point: a wobble moves the lookup, wide and slow for the shape, small and quick for the rim.
const AROUND = [[0, 1], [1, 0], [-1, 0], [0, -1], [.7, .7], [-.7, .7], [.7, -.7], [-.7, -.7]]
function material(X, Y, map, own, cx, cy) {
  const u = X + (noise(241, X / 19, Y / 19) - .5) * 30 + (noise(242, X / 5, Y / 5) - .5) * 7, v = Y + (noise(243, X / 19, Y / 19) - .5) * 26 + (noise(244, X / 5, Y / 5) - .5) * 7
  const k = at(map, Math.floor(u / T), Math.floor(v / T))
  if (LOOSE.includes(k)) return k
  if (LOOSE.includes(own)) return own
  // Bare ground at the edge of a cliff or a bed: the nearest kind around it, with a wavering border as well.
  for (const r of [10, 18, 27, 36]) for (const [i, j] of AROUND) { const q = at(map, Math.floor((u + i * r) / T), Math.floor((v + j * r) / T)); if (LOOSE.includes(q)) return q }
  return '.'
}

// Planks from wrecks and driftwood: none has the length, the colour or the angle of the next one.
const TINT = [K('#ab9474'), K('#9c8a74'), K('#b89c74'), K('#8f8577'), K('#a27f62')]
function duckboards(X, Y, cx, cy, map) {
  const x = X - cx * T, along = at(map, cx - 1, cy) === 'p' || at(map, cx + 1, cy) === 'p', up = at(map, cx, cy - 1) === 'p', low = at(map, cx, cy + 1) === 'p'
  if (along) {
    const y = Y - cy * T, n = Math.floor(X / 6), e = X - n * 6, top = 2 + Math.floor(hash3(n, cy, 251) * 4), end = 21 - Math.floor(hash3(n, cy, 252) * 4)
    if (!up && y < top || !low && y > end + 2) return null
    if (!low && y > end) return PILE[0]
    if (e === 5) return PILE[1]
    if ((y === 7 || y === 17) && (e === 1 || e === 3)) return PILE[1]
    const R = TINT[Math.floor(hash3(n, cy, 253) * 5)]
    return R[clamp(3 + (e === 0 ? 1 : 0) + (y === top && !up ? 1 : 0) - (hash3(n, Y >> 3, 254) < .2 ? 1 : 0), 1, 5)]
  }
  const n = Math.floor(Y / 6), e = Y - n * 6, l = 2 + Math.floor(hash3(n, cx, 255) * 4), r = 21 - Math.floor(hash3(n, cx, 256) * 4)
  if (x < l || x > r) return null
  if (e === 5) return PILE[1]
  if (e === 2 && (x === l + 2 || x === r - 2)) return PILE[1]
  const R = TINT[Math.floor(hash3(n, cx, 257) * 5)]
  return R[clamp(3 + (e === 0 ? 1 : 0) - (hash3(X >> 3, n, 258) < .2 ? 1 : 0), 1, 5)]
}
// The boardwalk from the White Sand: a deck on piles, mended so often that hardly two boards match.
function deck(X, Y, cx, cy, map) {
  const x = X - cx * T, y = Y - cy * T, open = (i, j) => at(map, cx + i, cy + j) !== '+'
  const pier = cx === 47
  if (open(0, -1) && y < 3 && !(pier && cy === 36)) return y === 0 ? DECK[5] : y === 2 ? PILE[0] : DECK[3]
  if (open(-1, 0) && x < 3 && pier) return x === 0 ? DECK[5] : x === 2 ? PILE[0] : DECK[4]
  if (open(1, 0) && x > 20 && pier) return x === 23 ? PILE[1] : x === 21 ? PILE[0] : DECK[3]
  const a = pier ? Y : X, b = pier ? X : Y, n = Math.floor(a / 7), e = a - n * 7, R = TINT[Math.floor(hash3(n, pier ? 1 : cy >> 1, 261) * 5)]
  const lost = !pier && hash3(n, cy, 262) < .035 && y > 5 && y < 18   // a board is missing: the sea looks through
  if (lost) return e < 6 ? [30, 78, 100] : PILE[0]
  if (e === 6) return PILE[0]
  if (e === 3 && (b % T === 5 || b % T === 18)) return PILE[0]
  return R[clamp(3 + (e === 0 ? 1 : 0) - (hash3(n, b >> 3, 263) < .22 ? 1 : 0) + (hash3(n, 3, 264) > .86 ? 1 : 0), 1, 5)]
}
// Below the deck: its beam, crooked piles and dark water. Sets `shade` where the sea shows.
let shade = 1, sea = null
function under(X, Y, cx, cy, map) {
  const x = X - cx * T, y = Y - cy * T
  if (at(map, cx, cy - 1) === '+') {
    if (y < 6) return y === 0 ? DECK[5] : y < 3 ? DECK[3] : y === 3 ? PILE[0] : PILE[2]
    const n = Math.floor((X + 9) / 29), p = X + 9 - n * 29 - Math.round((hash3(n, cy, 271) - .5) * (y / 5)), foot = 19 + Math.floor(hash3(n, 2, 272) * 5)
    if (p >= 0 && p < 5 && y < foot) return y > foot - 4 ? MOSS[1] : PILE[p === 0 ? 4 : p < 3 ? 3 : 1]
    if (p >= -1 && p < 7 && y === foot) return FOAM
    shade = y < 14 ? .56 : y < 20 ? .76 : 1
  }
  if (at(map, cx - 1, cy) === '+' && x < 6) shade = Math.min(shade, .76)
  const n = Y * crags.W + X, d = crags.rock[n] ? 0 : crags.foot[n]
  if (d && d < 11) shade = Math.min(shade, .62 + d * .03)
  return null
}
// Cliffs and crags of grey slate. Their outline is the drawing with its corners rounded off and a rough edge, worked
// out once for the whole map: for every point how far the rock goes on to the foot, the top and both sides. Outside,
// `foot` is the distance to the rock above, for its shadow.
const INK = [50, 46, 54]
let crags = null
function survey(map) {
  const key = map.join('')
  if (crags?.key === key) return crags
  const cols = map[0].length, rows = map.length, W = cols * T, H = rows * T, R = 9
  let a = new Float32Array(W * H), b = new Float32Array(W * H)
  // A corner closed on three sides counts double as open, or the rounding would fill it.
  const weight = map.map((line, y) => [...line].map((k, x) => k === 'K' ? 1 : [[0, 1], [1, 0], [0, -1], [-1, 0]].filter(([i, j]) => at(map, x + i, y + j) === 'K').length > 2 ? -1.1 : 0))
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) a[y * W + x] = weight[y / T | 0][x / T | 0]
  // Twice the mean over a square, first along the rows, then down the columns; beyond the map its last cell goes on.
  const blur = (n, m, step, next) => {
    for (let j = 0; j < m; j++) { const o = j * next, first = a[o], last = a[o + (n - 1) * step]; let sum = first * (R + 1); for (let i = 0; i < R; i++) sum += a[o + i * step]
      for (let i = 0; i < n; i++) { sum += i + R < n ? a[o + (i + R) * step] : last; b[o + i * step] = sum / (R * 2 + 1); sum -= i - R >= 0 ? a[o + (i - R) * step] : first } }
    [a, b] = [b, a]
  }
  for (let k = 0; k < 2; k++) { blur(W, H, 1, W); blur(H, W, W, 1) }
  const foot = new Uint8Array(W * H), rise = new Uint8Array(W * H), west = new Uint8Array(W * H), east = new Uint8Array(W * H), rock = new Uint8Array(W * H)
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const n = y * W + x, v = a[n]
    rock[n] = v > .98 || v > .32 && v + (noise(281, x / 11, y / 10) - .5) * .42 + (noise(282, x / 4, y / 4) - .5) * .2 > .52 ? 1 : 0
    if (rock[n]) { west[n] = x ? Math.min(255, west[n - 1] + 1) : 255; rise[n] = y ? Math.min(255, rise[n - W] + 1) : 255 }
    else foot[n] = y && (rock[n - W] ? 1 : foot[n - W] && Math.min(255, foot[n - W] + 1))
  }
  for (let y = H - 1; y >= 0; y--) for (let x = W - 1; x >= 0; x--) { const n = y * W + x; if (rock[n]) { east[n] = x < W - 1 ? Math.min(255, east[n + 1] + 1) : 255; foot[n] = y < H - 1 ? Math.min(255, foot[n + W] + 1) : 255 } }
  return crags = { key, W, H, rock, foot, rise, west, east }
}
// Blocks of slate, higher than wide: the distance to the gap between them, and where in its block a point lies.
const block = { gap: 0, u: 0, v: 0, tone: 0 }
function slate(X, Y, w, h, seed) {
  const a = Math.floor(X / w), b = Math.floor(Y / h)
  let one = 99, two = 99
  for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) {
    const u = X - (a + i + .2 + hash3(a + i, b + j, seed) * .6) * w, v = Y - (b + j + .2 + hash3(a + i, b + j, seed + 1) * .6) * h, d = Math.max(Math.abs(u) / w, Math.abs(v) / h) * 10 + Math.hypot(u / w, v / h) * 7
    if (d < one) { two = one; one = d; block.u = u / w; block.v = v / h; block.tone = hash3(a + i, b + j, seed + 2) } else if (d < two) two = d
  }
  block.gap = two - one
  return block
}
// The rock at a point, or null where there is none. Loose ground right below it gets its shadow in pixel().
function crag(X, Y) {
  const { W, H, rock, foot, rise, west, east } = crags, n = Y * W + X
  if (X < 0 || Y < 0 || X >= W || Y >= H || !rock[n]) return null
  const low = foot[n], up = rise[n], l = west[n], r = east[n], all = low + up
  if (low < 2 || up < 2 || l < 2 || r < 2) return INK
  // A part that stands further south hides the foot of the one behind it.
  const front = x => x >= 0 && x < W && rock[Y * W + x] && Math.abs(foot[Y * W + x] - low) > 12 && foot[Y * W + x] > low
  const high = Math.min(38, all * .6) + (noise(283, X / 9, 3) - .5) * 9, face = low < high
  if (face && (front(X - 1) || front(X + 1))) return ROCK[0]
  if (face) {
    // Leaning blocks, some split once more, so that it is not a wall somebody built.
    const lean = X + low * .28 + (noise(291, X / 12, Y / 8) - .5) * 13, { gap, u, v, tone } = slate(lean, Y + (noise(292, X / 15, Y / 11) - .5) * 17, 17, 23, 284), blade = noise(285, X / 2.2, 5) * 9 - 2
    if (high - low < blade) return MARRAM[high - low < 1.5 ? 4 : hash3(X, Y >> 1, 286) < .4 ? 1 : 2]
    if (low < 7 && noise(287, X / 6, Y / 4) > .62) return MOSS[low < 4 ? 1 : 3]
    if (gap < 1.1) return ROCK[0]
    if (tone < .4 && Math.abs(u * .7 + v - tone + .2) < .035) return ROCK[1]
    const lit = 2.7 - u * 1.9 - v * 2.6 + (tone - .5) * 1.5 - (r < 9 ? 1 : 0) + (l < 7 ? .6 : 0) - (low < 8 ? .8 : 0)
    return (tone > .8 && noise(293, X / 9, Y / 3) > .55 ? RUST : ROCK)[clamp(Math.round(lit), 1, 5)]
  }
  const rim = Math.min(l, r, up) - 2 + (noise(288, X / 7, Y / 7) - .5) * 5, lip = low - high
  if (rim < 9 || lip < 3) {
    const { gap, u, v } = slate(X, Y, 12, 9, 289)
    return gap < 1.6 ? ROCK[1] : ROCK[clamp(Math.round(4.2 - u * 1.4 - v * 1.6), 3, 5)]
  }
  if (rim < 10.4) return MARRAM[1]
  const { gap, u, v, tone } = slate(X, Y, 19, 13, 290)
  if (tone > .8 && gap > 2.2) return gap < 3.6 ? (v > .1 ? INK : ROCK[2]) : ROCK[clamp(Math.round(4 - u * 1.2 - v * 1.8), 2, 5)]
  return dim(marram(X, Y), .82)  // higher up, darker: it must not read as part of the lawn
}
// Old paving beside the spillway: large worn slabs with moss in the joints.
function paving(X, Y) {
  const row = Math.floor(Y / 13), y = Y - row * 13, w = 21, u = X + Math.floor(hash3(row, 1, 291) * w), n = Math.floor(u / w), x = u - n * w, R = PAVE[Math.floor(hash3(n, row, 292) * 4)]
  if (y > 11 || x > 19) return noise(293, X / 12, Y / 12) > .42 ? MOSS[hash3(X, Y, 2) < .4 ? 3 : 2] : PAVE[1][0]
  if (hash3(n, row, 294) < .16 && noise(295, X / 6, Y / 6) > .4) return sand(X, Y)
  return R[clamp(3 + (y === 0 || x === 0 ? 1 : 0) - (y === 11 || x === 19 ? 1 : 0) + (hash3(X, Y, 296) < .05 ? -1 : 0), 1, 5)]
}
// The spillway: steps of stone under a thin sheet of water; the pool: clear, with washing stones on its rim.
function spill(X, Y, cx, cy, map, own) {
  const x = X - cx * T, y = Y - cy * T, dry = (i, j) => !'voB'.includes(at(map, cx + i, cy + j))
  const d = Math.min(dry(-1, 0) ? x : 99, dry(1, 0) ? 23 - x : 99, dry(0, -1) ? y : 99, dry(0, 1) ? 23 - y : 99)
  const along = dry(-1, 0) && x < 7 || dry(1, 0) && x > 16 ? Y : X
  if (d < 6) return PAVE[Math.floor(along / 11) % 3][d === 5 ? 0 : along % 11 === 0 ? 1 : d === 0 ? 2 : along % 11 === 1 ? 5 : 4]
  if (own === 'v') {
    const step = Y % 36
    if (step < 7) return step === 6 ? SPRING[1] : hash3(X, Y >> 2, 301) < .55 ? [226, 246, 244] : SPRING[5]
    return SPRING[d < 8 ? 1 : noise(302, X / 5, Y / 13) > .6 ? 4 : hash3(X >> 1, Y >> 1, 303) < .05 ? 1 : 3]
  }
  if (d < 9) return SPRING[1]
  const pebble = hash3(X >> 2, Y >> 1, 304)
  return pebble < .08 ? SPRING[2] : pebble > .95 ? PAVE[2][3] : SPRING[noise(305, X / 9, Y / 6) > .62 ? 4 : 3]
}
function bridge(X, Y, cx, cy) {
  const y = Y - cy * T
  if (y < 4 || y > 18) return y > 21 ? PAVE[1][0] : PAVE[2][y === 0 || y === 19 ? 5 : y === 3 || y === 21 ? 1 : 4]
  return paving(X, Y)
}
// The pans: x, y, width, height in cells, and how ripe the brine is. No two have one size, their banks were heaped up
// by hand, and the crust grows in from the rim.
export const PANS = [[17, 5, 4, 4, 2], [22, 6, 4, 3, 3], [17, 10, 3, 2, 1], [21, 10, 5, 3, 2], [17, 13, 4, 4, 0], [22, 14, 3, 2, 1]]
// How far a point lies inside its pan, in pixels; the corners are round and the bank wavers.
function inPan(X, Y, [a, b, w, h], n) {
  const x = X - a * T, y = Y - b * T, r = 26, u = Math.min(x, w * T - x), v = Math.min(y, h * T - y)
  const d = u < r && v < r ? r - Math.hypot(r - u, r - v) : Math.min(u, v)
  return d + (noise(311 + n, X / 25, Y / 21) - .5) * 17 + (noise(331 + n, X / 7, Y / 7) - .5) * 4 - 3
}
function pan(X, Y) {
  let n = -1, d = -99
  PANS.forEach((q, k) => { const e = inPan(X, Y, q, k); if (e > d) { d = e; n = k } })
  if (d < -9) return null
  const lit = hash3(X >> 1, Y >> 1, 324)
  if (d < 0) return RIDGE[clamp((d < -7 ? 3 : d < -3 ? 5 : 4) - (lit < .14 ? 1 : 0), 1, 5)]   // the bank
  if (d < 2.4) return RIDGE[1]
  const age = PANS[n][4], crust = noise(341 + n, X / 13, Y / 9) * 24 - d * 1.05 + age * 11 - 13
  if (crust > 5) return hash3(X, Y, 312) < .16 ? [214, 220, 214] : CRUST
  if (crust > 3) return POOL[age][5]
  if (age === 3 && (Y + Math.round(Math.sin(X / 17) * 3)) % 7 === 0) return CRUST
  return POOL[age][clamp(3 + (noise(313, X / 23, Y / 7) > .6 ? 1 : 0) - (d < 9 ? 1 : 0), 1, 5)]
}
// Between the pans it is sand, trodden hard and white with spilt salt; towards the outside both run out.
function ridge(X, Y) {
  const edge = Math.min(X - 16 * T, 27 * T - X, Y - 5 * T, 18 * T - Y) + (noise(351, X / 30, Y / 26) - .5) * 58 + (noise(352, X / 6, Y / 6) - .5) * 12
  if (edge < 4) return null
  const salt = noise(321, X / 9, Y / 9) - Math.max(0, 26 - edge) * .012
  if (salt > .7 && hash3(X, Y, 322) < .55) return CRUST
  return edge < 15 && bayer(X & 1023, Y & 1023) > (edge - 4) / 11 ? null : RIDGE[clamp(3 + (noise(323, X / 15, Y / 8) > .6 ? 1 : 0) - (hash3(X >> 1, Y >> 1, 324) < .1 ? 1 : 0), 1, 5)]
}
// The garden seen from above: three heaped rows, which the plants of shipwreck_bay_life.js stand on, and a border of
// beach stones. Its edge wavers, or an empty bed looks like a board.
function bed(X, Y, cx, cy, map) {
  const x = X - cx * T, y = Y - cy * T, n = (i, j) => at(map, cx + i, cy + j) === 'n', west = n(-1, 0) ? 99 : x, east = n(1, 0) ? 99 : 23 - x, up = n(0, -1) ? 99 : y, low = n(0, 1) ? 99 : 23 - y
  const a = Math.min(west, east), b = Math.min(up, low), e = (a < 10 && b < 10 ? 10 - Math.hypot(10 - a, 10 - b) : Math.min(a, b)) + (noise(333, X / 9, Y / 8) - .5) * 6 - 1
  if (e < 0) return null
  if (e < 4) { const q = hash3(X >> 2, Y >> 2, 334); return q < .5 ? PAVE[Math.floor(q * 8)][(X & 3) === 3 || (Y & 3) === 3 ? 1 : (Y & 3) === 0 ? 5 : 3] : SOIL[1] }
  const f = (Y - 22 * T + 144 + (noise(335, X / 14, Y / 30) - .5) * 5) % 13, heap = Math.cos((f - 1) / 13 * Math.PI * 2)
  return SOIL[clamp(Math.round(2.4 + heap * 1.5 - (hash3(X >> 1, Y >> 1, 332) < .2 ? 1 : 0) + (hash3(X, Y, 336) < .05 ? 1 : 0)), 0, 5)]
}
// Land that reaches into a sea cell shows what lies next to it.
function foot(X, Y, cx, cy, map, w) {
  const x = X - cx * T, y = Y - cy * T
  let kind = '', least = 99
  for (const [i, j] of [[0, -1], [1, 0], [0, 1], [-1, 0], [1, -1], [1, 1], [-1, 1], [-1, -1]]) {
    const k = at(map, cx + i, cy + j)
    if (k === '~') continue
    const d = Math.hypot(i < 0 ? x : i > 0 ? 23 - x : 0, j < 0 ? y : j > 0 ? 23 - y : 0)
    if (d < least) { least = d; kind = k }
  }
  if (kind === 'K') return ROCK[w > -2 ? 0 : hash3(X >> 1, Y >> 1, 92) < .4 ? 1 : 2]
  if (kind === '+') return null
  return kind === 'f' ? flat(X, Y) : sand(X, Y, w)
}
const NEAR = [[0, 1], [1, 0], [-1, 0], [0, -1], [1, 1], [-1, 1], [1, -1], [-1, -1]]
function pixel(X, Y, cx, cy, map, own) {
  const w = sea ? sea[(Y - cy * T) * T + X - cx * T] : -99
  if (!'vo+'.includes(own)) { const c = crag(X, Y); if (c) return c }
  if (own === '~') return under(X, Y, cx, cy, map) || (w < 0 ? foot(X, Y, cx, cy, map, w) : null)
  if (own === '+') return deck(X, Y, cx, cy, map)
  if (w >= 0 && LOOSE.includes(own)) return null
  if (own === 'v' || own === 'o') return spill(X, Y, cx, cy, map, own)
  if (own === 'B') return bridge(X, Y, cx, cy)
  if (cx > 14 && cx < 28 && cy > 3 && cy < 19) { const c = pan(X, Y) || ('tm'.includes(own) ? ridge(X, Y) : null); if (c) return c }
  if (own === 'n') { const c = bed(X, Y, cx, cy, map); if (c) return c }
  if (own === 'c') return paving(X, Y)
  // Where the rounded rock leaves a bit of its cell to the sea, wet stones lie at its foot.
  if (own === 'K' && w > -99 && !NEAR.some(([i, j]) => LOOSE.includes(at(map, cx + i, cy + j)))) return ROCK[hash3(X >> 2, Y >> 1, 92) < .4 ? 2 : 1]
  if (own === 'p') { const c = duckboards(X, Y, cx, cy, map); if (c) return c }
  let c = loose(material(X, Y, map, own, cx, cy), X, Y, w)
  const d = crags.foot[Y * crags.W + X]
  if (d && d < 9) c = d > 2 && hash3(X >> 2, Y >> 1, 341) < .07 ? ROCK[3] : dim(c, .62 + d * .04)
  if ('Xq'.includes(own) && cx > 28 && cx < 38) c = dim(c, .62)
  return c
}
// Paints over a baked piece of terrain (ground.js), from cell x0, y0 on.
export function bayGround({ data, w, h }, x0, y0, map, model) {
  survey(map)
  for (let cy = y0; cy < y0 + h / T; cy++) for (let cx = x0; cx < x0 + w / T; cx++) {
    const own = at(map, cx, cy)
    if (own === '~') { let land = false; for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) land ||= at(map, cx + i, cy + j) !== '~'; if (!land) continue }
    sea = model.fields[6](cx, cy)
    for (let j = 0; j < T; j++) for (let i = 0; i < T; i++) {
      shade = 1
      const c = pixel(cx * T + i, cy * T + j, cx, cy, map, own), o = ((cy - y0) * T + j) * w * 4 + ((cx - x0) * T + i) * 4
      if (!c) { if (shade < 1) for (let n = 0; n < 3; n++) data[o + n] *= shade; continue }
      data[o] = c[0]; data[o + 1] = c[1]; data[o + 2] = c[2]; data[o + 3] = 255
    }
  }
}
