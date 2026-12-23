// Pixel generation of outdoor terrain: pure functions without the DOM, so node can test them.
// 1. Ramps: zonePalette(look) in palette.js gives each material a 6-step colour ramp.
// 2. Base: several 24x24 tiles of ramp indices per material (blades, grains, ripples, cracks),
//    generated from the region seed. Large-scale shading is value noise in world coordinates with
//    4x4 ordered (Bayer) dither, which hides seams and repeats.
// 3. Transitions: 47-tile blob autotiling (8-neighbour bit mask, a corner counts only when both
//    adjacent edges do). The 47 shapes are computed: the distance of each pixel to the outer edges
//    and inner corners, minus a margin and some periodic noise. Neighbours in a layer use noise
//    with the same 24 px period, so seams match exactly.
// 4. Layers from low to high: ground, forest floor, shore, tall grass, road, cliff, water, deep
//    water. A higher layer leaves a margin inside its own tile that shows the layers below, so
//    shore transitions lie in water tiles, where nobody walks, and road edges in road tiles.
// 5. Animation (glints on water, foam at the shore) goes into small atlases; field.js draws only
//    visible water tiles each frame.
//
// The bit mask convention follows cr31's "Blob tileset" article and the edge mask idea TilePipe
// (github.com/aleksandrbazhin/TilePipe, MIT). No code or images were copied.
import { zonePalette, parseHex, ACCENTS } from './palette.js'

export const TILE = 24
const T = TILE, N = T * T

// ---- Deterministic random numbers ----
export function hash3(x, y, s) {
  let h = Math.imul(x | 0, 0x27d4eb2d) ^ Math.imul(y | 0, 0x165667b1) ^ Math.imul(s | 0, 0x5bd1e995)
  h = Math.imul(h ^ (h >>> 15), 0x2c1b3c6d)
  h = Math.imul(h ^ (h >>> 12), 0x297a2d39)
  h ^= h >>> 15
  return (h >>> 0) / 4294967296
}
export function rng(seed) {
  let s = (Math.floor(hash3(seed, 7, 11) * 4294967295) >>> 0) || 1
  return () => { s ^= s << 13; s >>>= 0; s ^= s >>> 17; s ^= s << 5; s >>>= 0; return s / 4294967296 }
}
// Value noise (bilinear with smoothstep). With period > 0 the lattice wraps, for seamless tiles.
export function noise(seed, x, y, period = 0) {
  const xi = Math.floor(x), yi = Math.floor(y), fx = x - xi, fy = y - yi
  const w = v => period ? ((v % period) + period) % period : v
  const a = hash3(w(xi), w(yi), seed), b = hash3(w(xi + 1), w(yi), seed)
  const c = hash3(w(xi), w(yi + 1), seed), d = hash3(w(xi + 1), w(yi + 1), seed)
  const u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy)
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
}
// 4x4 ordered dither thresholds (0-1).
export const BAYER4 = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map(v => (v + .5) / 16)
export const bayer = (x, y) => BAYER4[(y & 3) * 4 + (x & 3)]

// ---- 47-tile blob autotiling ----
// Bits: N=1 NE=2 E=4 SE=8 S=16 SW=32 W=64 NW=128, clockwise from the top.
export const BIT = { N: 1, NE: 2, E: 4, SE: 8, S: 16, SW: 32, W: 64, NW: 128 }
// A corner bit only means something when both adjacent edges are connected; otherwise clear it.
// That reduces 256 masks to 47.
export function reduceMask(m) {
  let r = m & (1 | 4 | 16 | 64)
  if ((m & 2) && (m & 1) && (m & 4)) r |= 2
  if ((m & 8) && (m & 4) && (m & 16)) r |= 8
  if ((m & 32) && (m & 16) && (m & 64)) r |= 32
  if ((m & 128) && (m & 64) && (m & 1)) r |= 128
  return r
}
export const BLOB_MASKS = [...new Set(Array.from({ length: 256 }, (_, m) => reduceMask(m)))].sort((a, b) => a - b)
export const BLOB_INDEX = Int8Array.from({ length: 256 }, (_, m) => BLOB_MASKS.indexOf(reduceMask(m)))
export const FULL = BLOB_INDEX[255]
export const blobIndex = m => BLOB_INDEX[m & 255]
// inside(dx,dy) tells whether the neighbour belongs to the same layer.
export function neighbourMask(inside) {
  return (inside(0, -1) ? 1 : 0) | (inside(1, -1) ? 2 : 0) | (inside(1, 0) ? 4 : 0) | (inside(1, 1) ? 8 : 0) |
    (inside(0, 1) ? 16 : 0) | (inside(-1, 1) ? 32 : 0) | (inside(-1, 0) ? 64 : 0) | (inside(-1, -1) ? 128 : 0)
}

// Edge noise tables with a period of 24 px, one per seed, shared by the 47 shapes. The distance
// field of a shape is >= 0 inside the layer (roughly pixels from the edge) and < 0 where the layer
// below shows; amp is the roughness of the edge.
const edgeTables = new Map()
function edgeTable(seed) {
  let t = edgeTables.get(seed)
  if (!t) {
    t = new Float32Array(N)
    for (let py = 0; py < T; py++) for (let px = 0; px < T; px++) t[py * T + px] = noise(seed, (px + .5) / 6, (py + .5) / 6, 4)
    if (edgeTables.size > 64) edgeTables.clear()
    edgeTables.set(seed, t)
  }
  return t
}
export function blobShape(index, margin, amp, seed) {
  const m = BLOB_MASKS[index], out = new Float32Array(N), table = edgeTable(seed)
  const has = b => (m & b) !== 0
  const rr = Math.max(2, margin)
  // The roughness must stay below the margin, or pixels on a disconnected side touch the tile's
  // edge and do not match the neighbour.
  amp = Math.min(amp, margin - .5)
  for (let py = 0; py < T; py++) for (let px = 0; px < T; px++) {
    const x = px + .5, y = py + .5
    const q = { N: y - margin, S: T - y - margin, W: x - margin, E: T - x - margin }
    let d = 99
    for (const s of ['N', 'E', 'S', 'W']) if (!has(BIT[s])) d = Math.min(d, q[s])
    // Outer corners: where both adjacent edges are missing, an arc replaces the right angle.
    for (const [a, b] of [['N', 'E'], ['E', 'S'], ['S', 'W'], ['W', 'N']]) {
      if (has(BIT[a]) || has(BIT[b])) continue
      if (q[a] < rr && q[b] < rr) d = Math.min(d, rr - Math.hypot(rr - q[a], rr - q[b]))
    }
    // Inner corners: both adjacent edges present but the diagonal missing; cut a quarter circle.
    const corner = [['NE', T, 0], ['SE', T, T], ['SW', 0, T], ['NW', 0, 0]]
    for (const [c, cx, cy] of corner) {
      const [a, b] = [c[0], c[1]]
      if (has(BIT[a]) && has(BIT[b]) && !has(BIT[c])) d = Math.min(d, Math.hypot(x - cx, y - cy) - margin)
    }
    if (d < 50 && amp) d -= amp * (table[py * T + px] - .5) * 2
    out[py * T + px] = d
  }
  return out
}

// ---- Layers ----
export const L = { GROUND: 0, FOREST: 1, SHORE: 2, TALL: 3, PATH: 4, CLIFF: 5, WATER: 6, DEEP: 7 }
const LAYERS = 8
// [margin, roughness]: the margin decides how deep the transition lies inside the tile.
const SHAPE = { 1: [4, 3], 2: [1.5, 2], 3: [3, 3], 4: [2.5, 1.6], 5: [1, 1.2], 6: [3, 1.5], 7: [7, 4.5] }
const isWater = k => k === '~' || k === '+'
const PASS = '.=+,'

// Whether rock needs a standing boulder: only when one of the 8 neighbours can be walked on, since
// searching and collision happen only there. Rock nobody can reach is drawn as cliff terrain.
export function needsBoulder(rows, i, j) {
  for (let y = j - 1; y <= j + 1; y++) for (let x = i - 1; x <= i + 1; x++)
    if (PASS.includes(rows[y]?.[x] ?? 'R')) return true
  return false
}

// Whether this tile gets a standing boulder: all reachable rock, and also unreachable scattered
// rock too thin for the cliff layer, so that a blocking tile never looks empty.
export function drawsBoulder(model, i, j) {
  return model.rows[j][i] === 'R' && (needsBoulder(model.rows, i, j) || !model.member[L.CLIFF][j * model.W + i])
}

// Base tile generators per material: 576 ramp indices (0-5); 16+k means accent colour ACCENTS[k].
function blank(v = 3) { return new Uint8Array(N).fill(v) }
const put = (b, x, y, v) => { if (x >= 0 && y >= 0 && x < T && y < T) b[y * T + x] = v }
const MAT = {
  grass(r, o) {
    // Grass: dense short blades 2-3 px high, one step darker at the root and lighter at the tip,
    // with a few light and dark dots. Everything stays within one step; large-scale shading comes
    // from world noise.
    const b = blank(3)
    for (let n = 0; n < 6; n++) put(b, 1 + (r() * 22 | 0), 1 + (r() * 22 | 0), r() < .5 ? 2 : 4)
    for (let n = 0; n < 24; n++) {
      const x = 1 + (r() * 22 | 0), y = 3 + (r() * 19 | 0), h = r() < .35 ? 3 : 2
      put(b, x, y, r() < .5 ? 1 : 2)
      for (let k = 1; k < h; k++) put(b, x + (k === 2 && r() < .5 ? (r() < .5 ? -1 : 1) : 0), y - k, k === h - 1 && r() < .3 ? 5 : 4)
    }
    const tufts = (o.tufts ? 1 : 0) + (r() < .55 ? 1 : 0)
    for (let n = 0; n < tufts; n++) {
      const x = 3 + (r() * 17 | 0), y = 6 + (r() * 15 | 0)
      put(b, x - 1, y, 1); put(b, x, y, 1); put(b, x + 1, y, 1)
      put(b, x - 1, y - 1, 2); put(b, x, y - 1, 2); put(b, x + 1, y - 1, 2)
      put(b, x - 2, y - 2, 4); put(b, x, y - 2, 4); put(b, x, y - 3, 5); put(b, x + 2, y - 2, 4)
    }
    // A few single-pixel flowers in every variant.
    if (o.flowers) for (let n = 0; n < 2; n++) if (r() < .45) put(b, 2 + (r() * 20 | 0), 2 + (r() * 20 | 0), 16 + (r() * ACCENTS.length | 0))
    if (o.flowers && o.bloom && r() < .5) {
      const x = 4 + (r() * 15 | 0), y = 5 + (r() * 14 | 0), a = 16 + (r() * ACCENTS.length | 0)
      put(b, x, y + 1, 2); put(b, x - 1, y, a); put(b, x + 1, y, a); put(b, x, y - 1, a); put(b, x, y, 18)
      if (r() < .5) { const u = x + 5 + (r() * 3 | 0), w = y + 2 + (r() * 3 | 0); put(b, u, w + 1, 2); put(b, u, w, a) }
    }
    return b
  },
  tall(r) {
    // Lush grass (',' on the map): denser, with staggered tufts and bright tips.
    const b = blank(3)
    for (let n = 0; n < 14; n++) put(b, r() * 24 | 0, r() * 24 | 0, r() < .5 ? 2 : 4)
    const clumps = [[6, 8], [17, 6], [11, 17], [21, 19]]
    for (const [cx, cy] of clumps) {
      if (r() < .25) continue
      const x0 = cx + (r() * 3 | 0) - 1, y0 = cy + (r() * 2 | 0)
      put(b, x0 - 1, y0 + 1, 2); put(b, x0, y0 + 1, 2); put(b, x0 + 1, y0 + 1, 2)
      for (const [dx, h] of [[-2, 2], [0, 3], [2, 2]]) {
        for (let k = 0; k < h; k++) put(b, x0 + dx, y0 - k, k === h - 1 ? 5 : 4)
      }
    }
    return b
  },
  forest(r) {
    const b = blank(3)
    for (let n = 0; n < 40; n++) put(b, r() * 24 | 0, r() * 24 | 0, r() < .55 ? 2 : 4)
    for (let n = 0; n < 3; n++) {
      const x = 3 + (r() * 17 | 0), y = 3 + (r() * 17 | 0)
      put(b, x, y, 1); put(b, x + 1, y + 1, 1); put(b, x + 2, y + 1, 2)
    }
    return b
  },
  dirt(r) {
    const b = blank(3)
    for (let n = 0; n < 34; n++) put(b, r() * 24 | 0, r() * 24 | 0, r() < .5 ? 2 : 4)
    for (let n = 0; n < 2 + (r() * 2 | 0); n++) {
      const x = 2 + (r() * 19 | 0), y = 2 + (r() * 19 | 0)
      put(b, x, y, 4); put(b, x + 1, y, 5); put(b, x, y + 1, 1); put(b, x + 1, y + 1, 1)
    }
    return b
  },
  cobble(r) {
    // Offset paving: rows 8 px high, alternate rows shifted by 6 px, stones 12 px wide, which makes
    // exactly one 24 px period. Variants only change the shade of stones.
    const b = blank(1)
    for (let row = 0; row < 3; row++) for (let s = -1; s < 2; s++) {
      const sx = s * 12 + (row % 2) * 6, sy = row * 8, tone = r() < .3 ? 4 : r() < .25 ? 2 : 3
      for (let y = 1; y < 7; y++) for (let x = 1; x < 11; x++) {
        if ((x === 1 || x === 10) && (y === 1 || y === 6)) continue
        const v = y === 1 || x === 1 ? Math.min(5, tone + 1) : y === 6 || x === 10 ? tone - 1 : tone
        put(b, sx + x, sy + y, v)
      }
      if (r() < .35) put(b, sx + 3 + (r() * 5 | 0), sy + 3 + (r() * 2 | 0), tone - 1)
    }
    return b
  },
  sand(r) {
    const b = blank(3)
    const ph = r() * 24, ph2 = r() * 24
    for (const [y0, p] of [[5, ph], [13, ph2], [20, ph + 9]]) for (let x = 0; x < T; x++) {
      if (noise(91, (x + p) / 5, y0, 0) < .4) continue
      const y = y0 + Math.round(Math.sin((x + p) / T * Math.PI * 2) * 1.2)
      put(b, x, y, 4)
      if (noise(92, (x + p) / 3, y0, 0) < .35) put(b, x, y + 1, 2)
    }
    for (let n = 0; n < 12; n++) put(b, r() * 24 | 0, r() * 24 | 0, r() < .5 ? 2 : 5)
    return b
  },
  soil(r) {
    const b = blank(3)
    for (let n = 0; n < 46; n++) put(b, r() * 24 | 0, r() * 24 | 0, r() < .55 ? 2 : 4)
    // A thin crack: a random walk with a bright pixel beside it.
    if (r() < .7) {
      let x = 4 + (r() * 14 | 0), y = 4 + (r() * 14 | 0)
      for (let k = 0; k < 7; k++) { put(b, x, y, 1); put(b, x + 1, y, 4); x += r() < .5 ? 1 : 0; y += 1; if (r() < .3) x-- }
    }
    for (let n = 0; n < 2; n++) {
      const x = 2 + (r() * 19 | 0), y = 2 + (r() * 19 | 0)
      put(b, x, y, 4); put(b, x + 1, y, 4); put(b, x, y + 1, 1); put(b, x + 1, y + 1, 2)
    }
    return b
  },
  snow(r) {
    const b = blank(4)
    for (let n = 0; n < 8; n++) { const x = r() * 22 | 0, y = r() * 23 | 0; put(b, x, y, 3); put(b, x + 1, y, 3) }
    for (let n = 0; n < 8; n++) put(b, r() * 24 | 0, r() * 24 | 0, 5)
    return b
  },
  water(r) {
    const b = blank(3)
    for (let n = 0; n < 5; n++) {
      const x = 1 + (r() * 16 | 0), y = 2 + (r() * 19 | 0), w = 3 + (r() * 4 | 0)
      for (let k = 0; k < w; k++) { put(b, x + k, y, 4); if (k > 0 && k < w - 1) put(b, x + k, y + 1, 2) }
    }
    return b
  },
  deep(r) {
    const b = blank(3)
    for (let n = 0; n < 3; n++) {
      const x = 1 + (r() * 16 | 0), y = 2 + (r() * 19 | 0), w = 3 + (r() * 3 | 0)
      for (let k = 0; k < w; k++) put(b, x + k, y, k % 3 ? 2 : 4)
    }
    return b
  },
  cliff(r) {
    const b = blank(3)
    for (let n = 0; n < 30; n++) put(b, r() * 24 | 0, r() * 24 | 0, r() < .5 ? 2 : 4)
    for (let n = 0; n < 2; n++) {
      let x = 3 + (r() * 16 | 0), y = 3 + (r() * 16 | 0)
      for (let k = 0; k < 5; k++) { put(b, x, y, 1); put(b, x, y - 1, 4); x++; if (r() < .4) y++ }
    }
    return b
  },
  lava(r) {
    // Lava: now and then a round half-solid crust with a bright upper edge, and two or three curved
    // bright lines.
    const b = blank(3)
    if (r() < .6) {
      const cx = 5 + r() * 14, cy = 5 + r() * 14, rad = 1.8 + r() * 1.6
      for (let y = -4; y <= 4; y++) for (let x = -5; x <= 5; x++) {
        const e = (x / (rad * 1.3)) ** 2 + (y / rad) ** 2
        if (e < 1) put(b, Math.round(cx + x), Math.round(cy + y), y < -rad * .4 ? 2 : 1)
      }
    }
    for (let n = 0; n < 2 + (r() < .5 ? 1 : 0); n++) {
      const x = 2 + (r() * 14 | 0), y = 3 + (r() * 18 | 0), w = 4 + (r() * 5 | 0), ph = r() * 6
      for (let k = 0; k < w; k++) put(b, x + k, y + Math.round(Math.sin(k * .9 + ph) * .8), k === 0 || k === w - 1 ? 4 : 5)
    }
    return b
  },
}
export const MATERIALS = Object.keys(MAT)
export const VARIANTS = 8
// One base tile of a material; the same seed, material and variant give identical pixels.
export function baseTile(material, variant, seed, opts = {}) {
  return MAT[material](rng(seed * 131 + MATERIALS.indexOf(material) * 17 + variant), opts)
}

// ---- Model of an outdoor region: layers, blob indices, ramps, base tiles ----
export function buildModel(rows, look = {}, seed = look.seed ?? 0) {
  const H = rows.length, W = rows[0].length
  const pal = zonePalette(look)
  const kindAt = (x, y) => rows[Math.max(0, Math.min(H - 1, y))][Math.max(0, Math.min(W - 1, x))]
  // Chebyshev distance to the nearest water tile (up to 3), for beaches.
  const wd = new Uint8Array(W * H).fill(9)
  if (!pal.lava) for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) if (isWater(rows[y][x])) {
    for (let j = -3; j <= 3; j++) for (let i = -3; i <= 3; i++) {
      const u = x + i, v = y + j
      if (u >= 0 && v >= 0 && u < W && v < H) wd[v * W + u] = Math.min(wd[v * W + u], Math.max(Math.abs(i), Math.abs(j)))
    }
  }
  const member = Array.from({ length: LAYERS }, () => new Uint8Array(W * H))
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const k = rows[y][x], c = y * W + x
    member[0][c] = 1
    if (k === 'T') member[L.FOREST][c] = 1
    if (k === ',') member[L.TALL][c] = 1
    if (k === '=') member[L.PATH][c] = 1
    if (isWater(k)) {
      member[L.WATER][c] = 1
      member[L.SHORE][c] = 1
      // Deep water: two rings of water all around, so narrow rivers stay shallow.
      let all = true
      for (let j = -2; j <= 2; j++) for (let i = -2; i <= 2; i++) if (!isWater(kindAt(x + i, y + j))) all = false
      if (all) member[L.DEEP][c] = 1
    } else if (pal.beach && '.,=TF'.includes(k) && wd[c] <= pal.beach &&
      (pal.beach > 1 || hash3(x, y, seed + 5) < .75)) member[L.SHORE][c] = 1
    if (k === 'R') {
      let n = 0
      for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) if ((i || j) && kindAt(x + i, y + j) === 'R') n++
      if (n >= 5) member[L.CLIFF][c] = 1
    }
  }
  const blob = Array.from({ length: LAYERS }, () => new Int8Array(W * H).fill(-1))
  // The 8 neighbours N NE E SE S SW W NW map to bits 1..128. Outside the map counts as the same
  // layer, so no false shoreline appears at the border.
  const DIRS = [[0, -1], [1, -1], [1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1]]
  for (let l = 1; l < LAYERS; l++) {
    const mem = member[l]
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      const c = y * W + x
      if (!mem[c]) continue
      let m = 0
      for (let k = 0; k < 8; k++) {
        const u = x + DIRS[k][0], v = y + DIRS[k][1]
        if (u < 0 || v < 0 || u >= W || v >= H || mem[v * W + u]) m |= 1 << k
      }
      blob[l][c] = BLOB_INDEX[m]
    }
  }
  const shapes = Array.from({ length: LAYERS }, () => [])
  const shape = (l, idx) => shapes[l][idx] || (shapes[l][idx] = blobShape(idx, SHAPE[l][0], SHAPE[l][1], seed * 7 + l))
  const groundMat = pal.ground
  const R = pal.ramps
  const lavaShore = pal.lava
  // Material of base tile and ramp for each layer.
  const layerMat = [
    [groundMat, R.ground], ['forest', R.forest], [pal.beach ? 'sand' : lavaShore ? 'soil' : 'dirt', R.shore],
    ['tall', R.lush], [pal.path === 'packed' ? 'sand' : pal.path, R[pal.path]], ['cliff', R.cliff],
    [pal.lava ? 'lava' : 'water', R.shallow], [pal.lava ? 'lava' : 'deep', R.deep],
  ]
  // Four base tiles per layer; a hash of the tile coordinates picks one.
  const tiles = layerMat.map(([mat]) => Array.from({ length: VARIANTS }, (_, v) =>
    baseTile(mat, v, seed, { tufts: !!look.tufts, flowers: !look.soil && groundMat === 'grass', bloom: v >= 2 })))
  const variants = new Uint8Array(W * H)
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) variants[y * W + x] = Math.floor(hash3(x, y, seed + 3) * VARIANTS)
  // A connected bridge has one direction for all its planks: a wide bounding box means east-west.
  const bridge = new Int16Array(W * H).fill(-1), across = []
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    if (rows[y][x] !== '+' || bridge[y * W + x] >= 0) continue
    const id = across.length, todo = [[x, y]]
    let x0 = x, x1 = x, y0 = y, y1 = y
    bridge[y * W + x] = id
    while (todo.length) {
      const [u, v] = todo.pop()
      x0 = Math.min(x0, u); x1 = Math.max(x1, u); y0 = Math.min(y0, v); y1 = Math.max(y1, v)
      for (const [du, dv] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
        const a = u + du, b = v + dv
        if (a < 0 || b < 0 || a >= W || b >= H || rows[b][a] !== '+' || bridge[b * W + a] >= 0) continue
        bridge[b * W + a] = id
        todo.push([a, b])
      }
    }
    across.push(x1 - x0 >= y1 - y0)
  }
  const bridgeAcross = (x, y) => across[bridge[y * W + x]] ?? true
  // Soft layers: lush grass, and packed sand paths in sand regions, which are too faint to be cut
  // along tiles.
  const soft = []
  soft[L.TALL] = true
  if (pal.path === 'packed') soft[L.PATH] = true
  const near = []
  for (let l = 1; l < LAYERS; l++) {
    if (!soft[l]) continue
    near[l] = new Uint8Array(W * H)
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      let any = 0
      for (let j = -1; j <= 1 && !any; j++) for (let i = -1; i <= 1; i++) if (member[l][Math.max(0, Math.min(H - 1, y + j)) * W + Math.max(0, Math.min(W - 1, x + i))]) { any = 1; break }
      near[l][y * W + x] = any
    }
  }
  // Three flower colours per region, picked from the accents by seed; flowery regions get more.
  const fr = rng(seed * 3 + 71), pool = ACCENTS.map(parseHex).filter((_, k) => k !== 2)
  const flowers = [0, 1, 2].map(() => pool.splice(Math.floor(fr() * pool.length), 1)[0])
  const flowerRate = look.detail === 'daisies' ? .2 : look.soil ? 0 : .15
  // Ramp between shallow and deep water.
  const deepMid = R.shallow.map((c, i) => c.map((v, n) => (v + R.deep[i][n]) >> 1))
  return { rows, W, H, look, seed, pal, member, blob, shape, tiles, variants, layerMat, kindAt, deepMid, bridgeAcross, soft, near, flowers, flowerRate,
    // For field.js: blob index of a tile in a layer, -1 when it is not in it.
    blobAt: (l, x, y) => (x < 0 || y < 0 || x >= W || y >= H) ? -1 : blob[l][y * W + x] }
}

// ---- Compose a chunk (cw x ch tiles from tile (cx0, cy0)) into RGBA pixels ----
export function renderChunk(model, cx0, cy0, cw = 8, ch = 8) {
  const { W, H, member, blob, shape, layerMat, seed, rows } = model
  const pw = cw * T, ph = ch * T
  const out = new Uint8ClampedArray(pw * ph * 4)
  const ramps = layerMat.map(m => m[1])
  // Half steps of each ramp: [i*2] lies between i and i-1, [i*2+1] between i and i+1.
  const halfCache = new Map()
  const halves = r => {
    let h = halfCache.get(r)
    if (!h) {
      h = []
      for (let i = 0; i < r.length; i++) {
        const lo = r[Math.max(0, i - 1)], hi = r[Math.min(r.length - 1, i + 1)]
        h.push(r[i].map((v, n) => (v + lo[n]) >> 1), r[i].map((v, n) => (v + hi[n]) >> 1))
      }
      halfCache.set(r, h)
    }
    return h
  }
  const accents = ACCENTS.map(parseHex)
  // Distance field of a layer at world pixel (x, y); -99 outside the layer.
  const dAt = (l, x, y) => {
    let i = Math.floor(x / T), j = Math.floor(y / T)
    if (i < 0) i = 0; else if (i >= W) i = W - 1
    if (j < 0) j = 0; else if (j >= H) j = H - 1
    const c = j * W + i
    if (!member[l][c]) return -99
    return shape(l, blob[l][c])[(((y % T) + T) % T) * T + (((x % T) + T) % T)]
  }
  // Large-scale shading: two layers of value noise in world coordinates, sampled every 4 px and
  // interpolated, to save 8 hashes per pixel.
  const ox = cx0 * T, oy = cy0 * T
  // The grid has a border (4 px upper left, 8 px lower right), so lookups a pixel or two outside
  // the chunk give exactly the values of the neighbouring chunk and no seams appear. Grid points
  // lie on multiples of 4 in world coordinates.
  const gw = pw / 4 + 4, gh = ph / 4 + 4, grid = new Float32Array(gw * gh), grid2 = new Float32Array(gw * gh)
  for (let gy = 0; gy < gh; gy++) for (let gx = 0; gx < gw; gx++) {
    const x = ox - 4 + gx * 4, y = oy - 4 + gy * 4
    grid[gy * gw + gx] = noise(seed + 301, x / 52, y / 52) * .7 + noise(seed + 302, x / 13, y / 13) * .3
    grid2[gy * gw + gx] = noise(seed + 303, x / 11, y / 11)
  }
  const lerpGrid = (g, px, py) => {
    px += 4; py += 4
    px = px < 0 ? 0 : px > pw + 11 ? pw + 11 : px; py = py < 0 ? 0 : py > ph + 11 ? ph + 11 : py
    const gx = px >> 2, gy = py >> 2, fx = (px & 3) / 4, fy = (py & 3) / 4, o = gy * gw + gx
    const a = g[o], b = g[o + 1], c = g[o + gw], d = g[o + gw + 1]
    return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy
  }
  const tone = (px, py) => lerpGrid(grid, px, py)
  // Soft layers are not cut along tiles: membership is interpolated between tile centres, noise is
  // added and the 0.5 contour is the border, which gives rounded outlines. > 0.5 is inside.
  const soft = model.soft
  const softField = (l, x, y) => {
    const u = x / T - .5, v = y / T - .5, i0 = Math.floor(u), j0 = Math.floor(v)
    let fx = u - i0, fy = v - j0
    fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy)
    const m = member[l]
    const ia = i0 < 0 ? 0 : i0 >= W ? W - 1 : i0, ib = i0 + 1 >= W ? W - 1 : i0 + 1 < 0 ? 0 : i0 + 1
    const ja = (j0 < 0 ? 0 : j0 >= H ? H - 1 : j0) * W, jb = (j0 + 1 >= H ? H - 1 : j0 + 1 < 0 ? 0 : j0 + 1) * W
    const a = m[ja + ia], b = m[ja + ib], c = m[jb + ia], d = m[jb + ib]
    // When all four centres agree, noise cannot cross 0.5; decide at once and skip it.
    if (a + b + c + d === 4) return 1.2
    if (a + b + c + d === 0) return -.2
    const f = a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy
    return f + (lerpGrid(grid2, x - ox, y - oy) - .5) * .7
  }
  const topBuf = new Uint8Array(pw * ph)
  // Look up layers, shapes and base tiles once per tile.
  const tl = model.tiles, variants = model.variants
  const cellShapes = new Array(LAYERS)
  for (let j = cy0; j < cy0 + ch; j++) for (let i = cx0; i < cx0 + cw; i++) {
    const c = Math.min(H - 1, j) * W + Math.min(W - 1, i), variant = variants[c]
    let any = 0
    for (let l = 1; l < LAYERS; l++) {
      cellShapes[l] = !soft[l] && member[l][c] ? shape(l, blob[l][c]) : null
      if (cellShapes[l] || (soft[l] && model.near[l][c])) any = 1
    }
    for (let ly = 0; ly < T; ly++) for (let lx = 0; lx < T; lx++) {
      const x = i * T + lx, y = j * T + ly, px = x - ox, py = y - oy, k = ly * T + lx
      // The topmost layer covering this pixel.
      let top = 0, d = 99
      if (any) for (let l = LAYERS - 1; l > 0; l--) {
        if (soft[l]) {
          if (!model.near[l][c]) continue
          const f = softField(l, x, y)
          if (f > .5) { top = l; d = (f - .5) * 16; break }
          continue
        }
        const sh = cellShapes[l]
        if (sh && sh[k] >= 0) { top = l; d = sh[k]; break }
      }
      topBuf[py * pw + px] = top
      let code = tl[top][variant][k], ramp = ramps[top], dx = 0
      const b = BAYER4[(y & 3) * 4 + (x & 3)]
      // Large-scale shading on land differs by only half a step, with a narrow dithered border:
      // soft patches from afar, not a screen full of dots.
      let half = 0
      if (code < 16) {
        // Weaker still on water, sand and roads.
        const gain = top >= L.WATER && !model.pal.lava ? 2 : top === L.PATH || model.pal.ground === 'sand' ? 1.9 : 2.4
        const s = (tone(px, py) - .5) * gain, e = (b - .5) * .16
        half = s > .56 + e ? 1 : s < -.44 + e ? -1 : 0
      }
      if (top === L.TALL) {
        // The lower edge of tufts is a step darker, as if raised.
        if (d < 2.5 && softField(L.TALL, x, y + 1) <= .5) half = -1
      } else if (top === L.PATH) {
        // Worn road edge: the outermost ring is half a step darker, except on paving, which has its
        // own joints.
        if (d < 1.4 && code < 16 && model.pal.path === 'dirt') half = -1
      } else if (top === L.SHORE) {
        // A narrow strip of wet sand or mud at the water.
        const w = dAt(L.WATER, x, y)
        if (w > -99 && w > -2.6 + b) dx -= 1
      } else if (top === L.CLIFF && !(blob[L.CLIFF][c] === FULL && ly >= 2 && ly < 16 && lx > 0 && lx < 23)) {
        // Cliff: the southern 7 px are the face (vertical streaks, darker downwards), with a bright
        // upper edge and outlined sides. The middle of enclosed tiles cannot touch an edge and
        // skips the check.
        let face = 0
        for (let k = 1; k <= 7; k++) if (dAt(L.CLIFF, x, y + k) < 0) { face = k; break }
        if (face) {
          code = face === 1 ? 0 : face <= 3 ? 1 : 2
          if (face > 1 && hash3(x, 0, seed + 17) < .3) code = Math.max(0, code - 1)
          if (face > 2 && (x + (hash3(x >> 2, y >> 3, seed) * 3 | 0)) % 5 === 0) code = Math.min(3, code + 1)
          dx = 0
        } else if (dAt(L.CLIFF, x, y - 1) < 0) { code = 5; dx = 0 }
        else if (dAt(L.CLIFF, x - 1, y) < 0 || dAt(L.CLIFF, x + 1, y) < 0) { code = 1; dx = 0 }
        else if (dAt(L.CLIFF, x, y - 2) < 0) { code = 4; dx = 0 }
      } else if (top === L.WATER) {
        // Shore: one pixel of foam outside, then two lighter dithered pixels.
        if (d < 1) { code = 5; dx = 0 }
        else if (d < 3 && b < .6) { code = Math.max(code, 4); dx = 0 }
      } else if (top === L.DEEP) {
        // A dithered gradient of 9 px between shallow and deep water.
        const t = d / 9 + (b - .5) * .1
        if (t < .34) { code = tl[L.WATER][variant][k]; ramp = ramps[L.WATER] }
        else if (t < .67) { code = tl[L.WATER][variant][k]; ramp = model.deepMid }
      }
      // Shadows: 3 px south of cliffs, 1 px south of tall grass. Only possible when this tile or
      // the one above belongs to the layer, which rules out most pixels.
      const up = j > 0 && ly < 3 ? c - W : c
      if (top < L.CLIFF && (member[L.CLIFF][c] || member[L.CLIFF][up])) {
        if (dAt(L.CLIFF, x, y - 1) >= 0 || (dAt(L.CLIFF, x, y - 2) >= 0) || (dAt(L.CLIFF, x, y - 3) >= 0 && b < .5)) dx -= 2
      }
      if (top < L.TALL && model.near[L.TALL][c] && softField(L.TALL, x, y - 1) > .5) half = -1
      let rgb
      if (code >= 16) rgb = accents[code - 16]
      else {
        const q = Math.max(0, Math.min(5, code + dx))
        rgb = half && q + half >= 0 && q + half <= 5 ? halves(ramp)[q * 2 + (half > 0 ? 1 : 0)] : ramp[q]
      }
      const o = (py * pw + px) * 4
      out[o] = rgb[0]; out[o + 1] = rgb[1]; out[o + 2] = rgb[2]; out[o + 3] = 255
    }
  }
  // Ground details: a seeded roll per tile places flowers, tufts and pebbles, drawn only on exposed
  // ground or lush grass.
  const pal = model.pal, gR = ramps[0], stone = pal.ramps.boulder, flowers = model.flowers
  const paint = (x, y, rgb) => {
    const px = x - ox, py = y - oy
    if (px < 0 || py < 0 || px >= pw || py >= ph) return
    const t = topBuf[py * pw + px]
    if (t !== L.GROUND && t !== L.TALL) return
    const o = (py * pw + px) * 4
    out[o] = rgb[0]; out[o + 1] = rgb[1]; out[o + 2] = rgb[2]
  }
  for (let j = cy0; j < Math.min(H, cy0 + ch); j++) for (let i = cx0; i < Math.min(W, cx0 + cw); i++) {
    const kind = rows[j][i]
    if (kind !== '.' && kind !== ',') continue
    const h1 = hash3(i, j, seed + 61), h2 = hash3(i, j, seed + 62), h3 = hash3(i, j, seed + 63)
    const x = i * T + 3 + Math.floor(h2 * 16), y = j * T + 4 + Math.floor(h3 * 15)
    const grass = pal.ground === 'grass'
    if (grass && h1 < model.flowerRate) {
      // Flower: four petals and a centre, one pixel of stem shadow, sometimes a smaller one beside
      // it.
      const fc = flowers[Math.floor(hash3(i, j, seed + 64) * flowers.length)], core = accents[2]
      paint(x, y + 2, gR[1]); paint(x, y + 1, gR[2])
      paint(x - 1, y, fc); paint(x + 1, y, fc); paint(x, y - 1, fc); paint(x, y, core)
      if (h2 < .5) { paint(x + 4, y + 3, gR[1]); paint(x + 4, y + 2, fc) }
    } else if (h1 < model.flowerRate + .42 && pal.ground !== 'sand') {
      // Tuft: five blades, dark roots, bright tips.
      const lo = pal.ground === 'snow' ? pal.ramps.lush : gR
      for (let k = -2; k <= 2; k++) paint(x + k, y, lo[1])
      paint(x - 2, y - 1, lo[2]); paint(x - 1, y - 1, lo[2]); paint(x, y - 1, lo[2]); paint(x + 1, y - 1, lo[2]); paint(x + 2, y - 1, lo[2])
      paint(x - 2, y - 2, lo[4]); paint(x, y - 2, lo[3]); paint(x, y - 3, lo[5]); paint(x + 2, y - 2, lo[4])
      paint(x - 1, y - 2, lo[3]); paint(x + 1, y - 2, lo[3])
    } else if (h1 > (grass ? .92 : pal.ground === 'sand' ? .9 : .76)) {
      // Pebble: lit from the upper left, one pixel of shadow at the lower right.
      paint(x, y, stone[4]); paint(x + 1, y, stone[3]); paint(x, y + 1, stone[2]); paint(x + 1, y + 1, stone[1])
      paint(x + 2, y + 1, gR[1]); paint(x + 1, y + 2, gR[1])
    }
  }
  // Wooden bridge: planks across with dark gaps, bright upper edges and nails, clearly walkable;
  // dark edges towards the water and a shadow on it.
  const wood = pal.ramps.wood
  // Start with the last row of the chunk above: the shadow of its bridge falls on this chunk's
  // first row.
  for (let j = Math.max(0, cy0 - 1); j < Math.min(H, cy0 + ch); j++) for (let i = cx0; i < Math.min(W, cx0 + cw); i++) {
    if (rows[j][i] !== '+') continue
    if (j >= cy0) {
    const wetL = rows[j][i - 1] === '~', wetR = rows[j][i + 1] === '~'
    for (let ly = 0; ly < T; ly++) for (let lx = 0; lx < T; lx++) {
      const row = ly % 6, board = Math.floor((j * T + ly) / 6)
      let v = row === 0 ? 1 : row === 1 ? 5 : hash3(board, i >> 1, seed + 41) < .5 ? 3 : 4
      if (row === 5) v = 2
      if (row === 3 && (lx === 2 || lx === 21)) v = 0
      if ((wetL && lx === 0) || (wetR && lx === 23)) v = 0
      else if ((wetL && lx === 1) || (wetR && lx === 22)) v = Math.min(v, 2)
      const px = (i - cx0) * T + lx, py = (j - cy0) * T + ly
      const rgb = wood[v], o = (py * pw + px) * 4
      out[o] = rgb[0]; out[o + 1] = rgb[1]; out[o + 2] = rgb[2]
    }
    }
    // Shadow under the bridge on the water tile to the south.
    if (rows[j + 1]?.[i] === '~' && j + 1 < cy0 + ch) for (let ly = 0; ly < 3; ly++) for (let lx = 0; lx < T; lx++) {
      if (ly === 2 && bayer(lx, ly) > .5) continue
      const o = (((j + 1 - cy0) * T + ly) * pw + (i - cx0) * T + lx) * 4
      out[o] *= .72; out[o + 1] *= .76; out[o + 2] *= .86
    }
  }
  return { data: out, w: pw, h: ph }
}

// ---- Animation atlases ----
export const SHIMMER_FRAMES = 8, FOAM_FRAMES = 6
// Glints on water: VARIANTS columns x 8 frames of 24x24, mostly transparent; short bright lines
// appear, slide and vanish.
export function shimmerAtlas(model) {
  const w = VARIANTS * T, h = SHIMMER_FRAMES * T, out = new Uint8ClampedArray(w * h * 4)
  const R = model.pal.ramps.shallow, hi = R[5], mid = R[4]
  for (let v = 0; v < VARIANTS; v++) {
    const r = rng(model.seed * 13 + v + 500)
    const dashes = Array.from({ length: 3 }, () => ({ x: r() * 18 | 0, y: 2 + (r() * 20 | 0), w: 2 + (r() * 4 | 0), p: r() * SHIMMER_FRAMES | 0 }))
    for (let f = 0; f < SHIMMER_FRAMES; f++) for (const s of dashes) {
      const age = (f + s.p) % SHIMMER_FRAMES
      if (age > 4) continue
      const len = age < 2 ? s.w - 1 + age : s.w + 1 - (age - 2)
      for (let k = 0; k < len; k++) {
        const x = (s.x + age + k) % T, y = f * T + s.y, o = (y * w + v * T + x) * 4
        const c = age === 2 ? hi : mid
        out[o] = c[0]; out[o + 1] = c[1]; out[o + 2] = c[2]; out[o + 3] = model.pal.lava ? 200 : 150
      }
    }
  }
  return { data: out, w, h }
}
// Shore foam: 47 columns (one per shore shape) x 6 frames; the band swells and shrinks with loose
// bubbles outside. from / to generate only shapes from..to-1, in a strip starting at x = from*24,
// so that the client can build the atlas in several idle periods.
export function foamAtlas(model, from = 0, to = BLOB_MASKS.length) {
  const w = (to - from) * T, h = FOAM_FRAMES * T, out = new Uint8ClampedArray(w * h * 4)
  const R = model.pal.ramps.shallow, foam = model.pal.lava ? parseHex('#ffe68a') : R[5].map(v => v + (250 - v) * .6)
  const seed = model.seed
  // One foam noise table per frame, shared by the 47 shapes.
  const tables = Array.from({ length: FOAM_FRAMES }, (_, f) => {
    const t = new Float32Array(N)
    for (let py = 0; py < T; py++) for (let px = 0; px < T; px++) t[py * T + px] = noise(seed + 77, (px + f * 1.5) / 4, py / 4, 6)
    return t
  })
  for (let idx = from; idx < to; idx++) {
    if (idx === FULL) continue
    const d = model.shape(L.WATER, idx)
    for (let f = 0; f < FOAM_FRAMES; f++) {
      const swell = 1.2 + 1.3 * (.5 + .5 * Math.sin(f / FOAM_FRAMES * Math.PI * 2))
      for (let py = 0; py < T; py++) for (let px = 0; px < T; px++) {
        const v = d[py * T + px]
        if (v < 0) continue
        const n = tables[f][py * T + px]
        let a = 0
        if (v < swell) a = 230
        else if (v < swell + 2.2 && n > .62) a = 170
        if (!a) continue
        const o = ((f * T + py) * w + (idx - from) * T + px) * 4
        out[o] = foam[0]; out[o + 1] = foam[1]; out[o + 2] = foam[2]; out[o + 3] = a
      }
    }
  }
  return { data: out, w, h }
}
