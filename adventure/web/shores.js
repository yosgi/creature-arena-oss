// Natural edges for water, sand, roads and forest floor. The map is made of square cells, but its
// edges are drawn as curves: every layer has a field in world pixels, > 0 inside, that counts the
// pixels to the drawn edge.
//
// 1. Smoothing: membership (+1 inside, -1 outside) is averaged with a bell curve, as if the map
//    were seen out of focus. Steps become long diagonals, corners become round. The sums are
//    separable and use a table, so a cell costs little.
// 2. Wobble: two sizes of value noise move the line a little, so it never looks ruled.
// 3. Tether: the line may leave the edge of the cells by only a few pixels (KIND: over, into),
//    since the cells decide where one can walk or ride. Bridges have water under their ends, but
//    no water or bank may show between a bridge and the ground it leads to.
//
// Each cell is computed on its own from its 5x5 neighbourhood, never from the chunk being painted,
// so chunks join without seams. Only cells near an edge need a field; the others are FULL or null.
//
// Walls keep their straight line: look.straight lists rectangles [x0, y0, x1, y1] in cells (both
// ends included) for canals, quays and pools with a rim.
import { hash3 } from './grain.js'

const T = 24, N = T * T
// Water steps onto land by at most `over` pixels and leaves at most `into` pixels of its own cells
// to the bank; the same for the other layers. inset moves the whole line inwards, wide and fine
// are the two sizes of wobble, blur the width of the bell curve, thin the weight of strips one
// cell wide (brooks keep their width, so that the foam of both banks leaves water between).
export const KIND = {
  water: { over: 4, into: 8, inset: 3, wide: 2.4, fine: 1.2, blur: 14, thin: 1.5 },
  deep: { over: 12, into: 8, inset: 0, wide: 5, fine: 2, blur: 20, thin: 1.22 },
  sand: { over: 9, into: 9, inset: 0, wide: 4, fine: 1.5, blur: 16, thin: 1.22 },
  road: { over: 8, into: 9, inset: 1.5, wide: 1.6, fine: 1.1, blur: 15, thin: 1.22 },
  // Laid stone keeps closer to its plan.
  paving: { over: 6, into: 6, inset: 1.5, wide: .8, fine: .7, blur: 11, thin: 1.22 },
  forest: { over: 9, into: 9, inset: 2, wide: 4, fine: 2, blur: 15, thin: 1.22 },
}
export const FULL_FIELD = new Float32Array(N).fill(99)
// Beyond this a pixel has no edge near it.
const FAR = 24
// Strips one tile wide would nearly vanish when blurred, and single cells entirely, so both count
// for more.
const LONE = 2.3

// Weight of the cell `d` columns away for the pixel p of a cell: 5 x 24 numbers per blur.
const bells = new Map()
function bell(blur) {
  let w = bells.get(blur)
  if (w) return w
  // Integral of the bell curve (logistic approximation, within 1% of the exact one).
  const upTo = v => 1 / (1 + Math.exp(-(.07056 * v * v * v + 1.5976 * v)))
  w = new Float32Array(5 * T)
  for (let d = -2; d <= 2; d++) for (let p = 0; p < T; p++) {
    const a = d === -2 ? 0 : upTo((d * T - p - .5) / blur), b = d === 2 ? 1 : upTo((d * T + T - p - .5) / blur)
    w[(d + 2) * T + p] = b - a
  }
  bells.set(blur, w)
  return w
}

// Distance of every pixel of a cell to the nearest of the neighbours named in the mask (bits N NE
// E SE S SW W NW), at most FAR.
const reach = new Map()
const AROUND = [[0, -1], [1, -1], [1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1]]
function distanceTo(mask) {
  let t = reach.get(mask)
  if (t) return t
  t = new Float32Array(N).fill(FAR)
  for (let k = 0; k < 8; k++) if (mask >> k & 1) {
    const [i, j] = AROUND[k]
    for (let y = 0; y < T; y++) for (let x = 0; x < T; x++) {
      const dx = i < 0 ? x + .5 : i > 0 ? T - x - .5 : 0, dy = j < 0 ? y + .5 : j > 0 ? T - y - .5 : 0
      t[y * T + x] = Math.min(t[y * T + x], Math.hypot(dx, dy))
    }
  }
  reach.set(mask, t)
  return t
}

// Rounded maximum: joins two lines with a small arc instead of a kink.
const smooth = v => v * v * (3 - 2 * v)
// Fine wobble has a knot every 8 px, wide wobble every 48 px, of which a cell sees the values at
// its four corners.
const EASE = Float32Array.from({ length: 8 }, (_, k) => smooth(k / 8))
function wideAt(seed, x, y) {
  const i = x >> 1, j = y >> 1, u = (x & 1) / 2, v = (y & 1) / 2
  const a = hash3(i, j, seed), b = u ? hash3(i + 1, j, seed) : a, c = v ? hash3(i, j + 1, seed) : a
  const d = u && v ? hash3(i + 1, j + 1, seed) : u ? b : c
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
}
const smax = (a, b) => { const h = 3 - Math.abs(a - b); return (a > b ? a : b) + (h > 0 ? h * h / 12 : 0) }

// Single cells and the last cell of a strip one cell wide are too little for the blur: a pool would
// be a puddle and a road would end in a point. A round shape of this radius keeps them whole.
const POOL = 10.8, TIP = 9

// The fields of one layer. member holds 1 for cells of the layer; loose marks cells that belong to
// it although nothing of it may show at their edge (bridges).
function layerEdges({ W, H, member, loose, kind, seed, straight = [] }) {
  const { over, into, inset, wide, fine, blur, thin } = KIND[kind]
  const at = (x, y) => (y < 0 ? 0 : y >= H ? H - 1 : y) * W + (x < 0 ? 0 : x >= W ? W - 1 : x)
  // Weight of a cell in the blur, worked out when first asked. Thin: in no 2x2 block of its kind.
  const value = new Float32Array(W * H)
  const valueAt = (x, y) => {
    x = x < 0 ? 0 : x >= W ? W - 1 : x; y = y < 0 ? 0 : y >= H ? H - 1 : y
    const c = y * W + x
    if (value[c]) return value[c]
    const m = member[c], same = (i, j) => member[at(x + i, y + j)] === m
    const n = same(0, -1), e = same(1, 0), s = same(0, 1), w = same(-1, 0)
    const block = n && e && same(1, -1) || e && s && same(1, 1) || s && w && same(-1, 1) || w && n && same(-1, -1)
    return value[c] = (m ? 1 : -1) * (block ? 1 : n || e || s || w ? thin : LONE)
  }
  // For a cell that needs it: [from x, from y, to x, to y, radius] in pixels of the map, else null.
  const tips = new Map()
  const tipAt = (x, y) => {
    if (x < 0 || y < 0 || x >= W || y >= H || !member[y * W + x] || loose?.[y * W + x]) return null
    const c = y * W + x
    let q = tips.get(c)
    if (q !== undefined) return q
    const u = x * T + T / 2, v = y * T + T / 2, joined = [[0, -1], [1, 0], [0, 1], [-1, 0]].filter(([a, b]) => member[at(x + a, y + b)])
    q = !joined.length ? [u, v, u, v, POOL] : joined.length === 1 ? [u, v, u + joined[0][0] * T, v + joined[0][1] * T, TIP] : null
    tips.set(c, q)
    return q
  }
  const weights = bell(blur), near = new Float32Array(25), rows = new Float32Array(5 * T), knots = new Float32Array(16), wobble = new Float32Array(T)
  function build(i, j) {
    const c = at(i, j), own = member[c]
    let other = 0, veiled = 0, decks = 0
    for (let k = 0; k < 8; k++) {
      const n = at(i + AROUND[k][0], j + AROUND[k][1])
      if (loose?.[n]) decks |= 1 << k
      if (member[n] !== own) { if (loose?.[n]) veiled |= 1 << k; else other |= 1 << k }
    }
    if (!other && !veiled) return own ? FULL_FIELD : null
    // Ground that only touches a bridge has no shore.
    if (!other && !own) return null
    const out = new Float32Array(N), gap = distanceTo(own ? other | veiled : other), bridge = decks && !loose[c] ? distanceTo(decks) : null
    for (let b = 0; b < 5; b++) for (let a = 0; a < 5; a++) near[b * 5 + a] = valueAt(i + a - 2, j + b - 2)
    for (let b = 0; b < 5; b++) for (let p = 0; p < T; p++) {
      let s = 0
      for (let a = 0; a < 5; a++) s += near[b * 5 + a] * weights[a * T + p]
      rows[b * T + p] = s
    }
    for (let b = 0; b < 4; b++) for (let a = 0; a < 4; a++) knots[b * 4 + a] = (hash3(i * 3 + a, j * 3 + b, seed + 402) - .5) * 2 * fine
    const amp = 2 * wide, wa = (wideAt(seed + 401, i, j) - .5) * amp, wb = (wideAt(seed + 401, i + 1, j) - .5) * amp
    const wc = (wideAt(seed + 401, i, j + 1) - .5) * amp, wd = (wideAt(seed + 401, i + 1, j + 1) - .5) * amp
    const close = straight.filter(r => i >= r[0] - 1 && i <= r[2] + 1 && j >= r[1] - 1 && j <= r[3] + 1), ruled = close.length ? close : null
    const scale = blur * 1.2533
    let ends = null
    if (kind !== 'deep') for (let b = -2; b <= 2; b++) for (let a = -2; a <= 2; a++) { const q = tipAt(i + a, j + b); if (q) (ends ||= []).push(q) }
    for (let y = 0; y < T; y++) {
      const o = (y >> 3) * 4, v = EASE[y & 7], q = y / T, w0 = weights[y], w1 = weights[T + y], w2 = weights[2 * T + y], w3 = weights[3 * T + y], w4 = weights[4 * T + y]
      for (let x = 0; x < T; x++) {
        const p = o + (x >> 3), u = EASE[x & 7]
        const a = knots[p] + (knots[p + 1] - knots[p]) * u, b = knots[p + 4] + (knots[p + 5] - knots[p + 4]) * u
        wobble[x] = a + (b - a) * v + wa + (wb - wa) * (x / T) + (wc - wa) * q + (wa - wb - wc + wd) * q * (x / T)
      }
      for (let x = 0; x < T; x++) {
        const k = y * T + x
        const s = rows[x] * w0 + rows[T + x] * w1 + rows[2 * T + x] * w2 + rows[3 * T + x] * w3 + rows[4 * T + x] * w4
        const edge = own ? gap[k] : -gap[k]
        let line = s * scale - inset + wobble[x]
        if (ends) for (const [u0, v0, u1, v1, r] of ends) {
          const px = i * T + x + .5 - u0, py = j * T + y + .5 - v0, du = u1 - u0, dv = v1 - v0
          const along = Math.max(0, Math.min(1, (px * du + py * dv) / (du * du + dv * dv || 1)))
          line = smax(line, r - Math.hypot(px - du * along, py - dv * along) + wobble[x] * .6)
        }
        let f = smax(line, edge - into)
        const room = bridge ? Math.min(over, bridge[k] * .5 - 1) : over
        f = -smax(-f, -edge - room)
        if (ruled) for (const [x0, y0, x1, y1] of ruled) {
          const wx = i * T + x + .5, wy = j * T + y + .5
          const away = Math.max(x0 * T - wx, wx - (x1 + 1) * T, y0 * T - wy, wy - (y1 + 1) * T, 0)
          if (away < 20) f += (edge - 2 - f) * (1 - away / 20)
        }
        out[k] = f
      }
    }
    return out
  }
  // Fields are kept for the neighbouring chunks, which ask again; the oldest go first.
  const kept = new Map()
  const cell = (i, j) => {
    const key = j * W + i
    let f = kept.get(key)
    if (f === undefined) {
      if (kept.size > 420) kept.delete(kept.keys().next().value)
      kept.set(key, f = build(i, j))
    }
    return f
  }
  return cell
}

// Which way a bank faces: 1 where the ground drops towards the viewer (water to the south), so its
// face is seen, -1 where only its rim is.
const slope = (f, a, b, one) => (f[b] - f[a]) / (b - a === 2 * one ? 2 : 1)
export function bankFacing(water, k) {
  const y = k / T | 0, x = k % T
  const v = slope(water, y ? k - T : k, y < T - 1 ? k + T : k, T), h = slope(water, x ? k - 1 : k, x < T - 1 ? k + 1 : k, 1)
  return v / Math.max(.2, Math.hypot(h, v))
}
// Whether a wall holds the water at this cell: beside a straight rectangle, not past its corners.
export const walled = (straight, i, j) => !!straight?.some(r => {
  const across = i >= r[0] && i <= r[2], down = j >= r[1] && j <= r[3]
  return across && down || across && j >= r[1] - 1 && j <= r[3] + 1 || down && i >= r[0] - 1 && i <= r[2] + 1
})
// Pixels from the waterline, negative on land, to the outer edge of the bank: the field divided by
// its slope, since it flattens in corners and the bank would swell there.
function bankEdge(water, k, size) {
  if (water[k] <= -9 || water[k] > 3) return water[k]
  const y = k / T | 0, x = k % T
  const v = slope(water, y ? k - T : k, y < T - 1 ? k + T : k, T), h = slope(water, x ? k - 1 : k, x < T - 1 ? k + 1 : k, 1)
  const steep = Math.max(.45, Math.min(1.2, Math.hypot(h, v))), n = v / steep
  return water[k] / steep + size * (3.2 + (n > 0 ? 2.6 * Math.min(1, n) : n))
}

// Whether this pixel of the map lies right beside such a wall. The stone ends square where the wall
// ends, and the shore goes on as it is.
export const stoneAt = (straight, x, y) => straight.some(r => {
  const u = Math.max(r[0] * T - x, x - (r[2] + 1) * T + 1), v = Math.max(r[1] * T - y, y - (r[3] + 1) * T + 1)
  return u <= 0 ? v < 9 : v <= 0 && u < 9
})
// The rectangles of a look that make sense: four numbers in order. Anything else is left out, since a
// slip in the data of a map must not keep it from opening (tests/test_shores.py finds the slip).
export const straightOf = look => Array.isArray(look?.straight)
  ? look.straight.filter(r => Array.isArray(r) && r.length === 4 && r.every(Number.isFinite) && r[0] <= r[2] && r[1] <= r[3]) : []

// All curved layers of a map. Returns fields[layer](i, j) for the cell (i, j).
export function edges({ W, H, L, rows, member, seed, beach, straight, paved, crust }) {
  const make = (l, kind, more) => layerEdges({ W, H, member: member[l], kind, seed: seed * 7 + l, ...more })
  const bridges = Uint8Array.from({ length: W * H }, (_, c) => rows[c / W | 0][c % W] === '+' ? 1 : 0)
  const out = []
  const water = out[L.WATER] = make(L.WATER, 'water', { loose: bridges, straight })
  out[L.DEEP] = make(L.DEEP, 'deep')
  out[L.FOREST] = make(L.FOREST, 'forest')
  // A road runs on under the bridge it leads to.
  const roads = member[L.PATH].map((v, c) => v | bridges[c])
  out[L.PATH] = make(L.PATH, paved ? 'paving' : 'road', { member: roads })
  // The bank follows the waterline; a beach also covers the cells marked as sand.
  const sand = beach ? make(L.SHORE, 'sand') : null, kept = new Map()
  out[L.SHORE] = (i, j) => {
    const key = j * W + i
    let f = kept.get(key)
    if (f !== undefined) return f
    const w = water(i, j), s = sand ? sand(i, j) : null
    if (s === FULL_FIELD || w === FULL_FIELD) f = FULL_FIELD
    else if (!w) f = s
    else {
      f = new Float32Array(N)
      for (let k = 0; k < N; k++) {
        const bank = bankEdge(w, k, crust ? .6 : 1)
        f[k] = s && s[k] > bank ? s[k] : bank
      }
    }
    if (kept.size > 420) kept.delete(kept.keys().next().value)
    kept.set(key, f)
    return f
  }
  return out
}
