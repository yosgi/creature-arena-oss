// The ground of North Wind Mountain, painted over the terrain pixel by pixel from the drawing in
// server/world/maps/north_wind.py (sent along as the variant of one decal; the letters are explained there).
// Mountains, snow, trodden roads, the gorge with its frozen waterfall, the brook, the pond and the sledge run.
import { noise } from '../terrain.js'
import { K, bayer, clamp, hash3 } from './pix.js'
import { FALL, WEST, rim, wall } from './north_wind_gorge.js'

const T = 24, W = 64, H = 48
const rgb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16))
const at = (map, x, y) => map[clamp(y, 0, H - 1)]?.[clamp(x, 0, W - 1)] ?? 'M'
const step = (R, v) => R[clamp(Math.round(v), 0, 5)]
const cool = { dark: .07, light: .035 }
// Snow in sun and in shade, with a little blue; stone in cold and warm layers.
const SNOW = K('#dde9f1', cool), SHADE = K('#b4c8da', cool), PATH = K('#c6c4c6', { dark: .055, light: .04 }), GRIT = K('#8f8784'), ICE = K('#9fc9dc', { dark: .08, light: .06 })
const STONE = ['#8d98a6', '#7f8a9b', '#98969c', '#75849a', '#8a8f9b', '#6d7b90'].map(h => K(h)), DEEP = K('#33506b'), FROST = ['#4a7391', '#6b97b1', '#8cb6cb', '#abd0df', '#cbe6ee', '#eef9fc'].map(rgb)
const LOG = K('#96694a'), STRAW = K('#d3bb7e'), PLANK = ['#a9805a', '#9b7350', '#b58b61'].map(h => K(h))

// How much of a pixel belongs to cells with one of these letters: the corners get round and the edge wanders.
function part(map, X, Y, kinds, rough = .3, size = 8) {
  const u = X / T - .5, v = Y / T - .5, i = Math.floor(u), j = Math.floor(v), fx = u - i, fy = v - j, m = (x, y) => kinds.includes(at(map, x, y)) ? 1 : 0
  const k = (m(i, j) * (1 - fx) + m(i + 1, j) * fx) * (1 - fy) + (m(i, j + 1) * (1 - fx) + m(i + 1, j + 1) * fx) * fy
  return k <= 0 || k >= 1 ? k : k + (noise(46, X / size, Y / size) - .5) * rough
}
const touches = (map, x, y, kinds) => { for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) if (kinds.includes(at(map, x + i, y + j))) return true; return false }

// ---- Mountains ----
// For the whole map once, in steps of two pixels: how far it is down to the foot of the rock, how thick it is there,
// and how far to its upper edge.
let relief = null
function survey(map) {
  if (relief?.map === map) return relief
  const w = W * T / 2, h = H * T / 2, solid = new Uint8Array(w * h), foot = new Uint8Array(w * h), crest = new Uint8Array(w * h)
  for (let cy = 0; cy < H; cy++) for (let cx = 0; cx < W; cx++) {
    const mine = 'MK'.includes(at(map, cx, cy)), edge = touches(map, cx, cy, mine ? '.dcbBvsiFRT#V' : 'MK')
    for (let j = 0; j < T / 2; j++) for (let i = 0; i < T / 2; i++) {
      const n = (cy * T / 2 + j) * w + cx * T / 2 + i
      solid[n] = edge ? part(map, cx * T + i * 2, cy * T + j * 2, 'MK', .34, 9) > .5 ? 1 : 0 : mine ? 1 : 0
    }
  }
  for (let x = 0; x < w; x++) {
    let d = 255
    for (let y = h - 1; y >= 0; y--) { const n = y * w + x; d = solid[n] ? Math.min(255, d + 1) : 0; foot[n] = d }
    d = 255
    for (let y = 0; y < h; y++) { const n = y * w + x; d = solid[n] ? Math.min(255, d + 1) : 0; crest[n] = d }
  }
  return relief = { map, w, solid, foot, crest }
}
// The peaks: pyramids of all sizes that stand in each other's way, the left side in the sun, the right one blue. Where a
// ridge breaks off, bare rock comes through.
const CELL = [92, 66]
function summit(X, Y) {
  const gx = Math.floor(X / CELL[0]), gy = Math.floor(Y / CELL[1])
  let best = -1e9, second = -1e9, bu = 0, bv = 0, id = 0
  for (let j = -1; j <= 2; j++) for (let i = -1; i <= 1; i++) {
    const a = gx + i + 40, b = gy + j + 40, px = (gx + i + .15 + hash3(a, b, 11) * .7) * CELL[0], py = (gy + j + .1 + hash3(a, b, 12) * .7) * CELL[1], tall = 46 + hash3(a, b, 13) * 34
    // Steep towards the south, where one looks at them; seen from behind they fall away soon.
    const u = X - px, v = Y - py, z = tall - Math.abs(u) * .92 - (v < 0 ? -v * 2.3 : v * .5)
    if (z > best) { second = best; best = z; bu = u; bv = v; id = hash3(a, b, 14) } else if (z > second) second = z
  }
  return [best, best - second, bu, bv, id]
}
function peaks(X, Y, crest) {
  if (crest < 3) return SNOW[5]
  const bend = (noise(15, X / 19, Y / 23) - .5) * 15, [z, gap, u, v, id] = summit(X + bend, Y + (noise(16, X / 23, Y / 17) - .5) * 9), d = (bayer(X & 1023, Y & 1023) - .5)
  if (z < 4) return SHADE[z < 1 ? 3 : 4]
  // The valley between two of them, and the ridge that comes down from the top.
  if (gap < 1.6) return SHADE[2]
  const rib = noise(17, u / 6 + id * 90, v / 34), bare = noise(18, X / 9, Y / 13)
  if (u > -1.5 && u < 1 && v > 0) return SNOW[5]
  if (u < 0) return bare > .76 && v > 6 ? step(STONE[Math.floor(id * 6)], 3.6 + d) : rib + d * .2 > .62 ? SNOW[2] : rib < .3 ? SNOW[4] : SNOW[3]
  if (bare + rib * .35 > .83 && v > 3) return step(STONE[Math.floor(id * 6)], 1.9 + rib * 1.6 + d)
  return SHADE[rib + d * .2 > .6 ? 2 : rib < .33 ? 4 : 3]
}
// Rock in layers that dip a little, broken into slabs of every width, with ledges full of snow and ice below the edge.
// down: pixels below the edge.
const LAYERS = [0, 7, 17, 23, 36, 43, 54, 68, 76, 90, 101, 112, 130]
function cliff(X, down, tall, seed, light = 0) {
  const dip = down + Math.sin(X * .017 + seed) * 6 + (noise(21 + seed, X / 13, 1) - .5) * 11 + (noise(29, X / 41, down / 30) - .5) * 9 + 6
  let n = 0
  while (n < LAYERS.length - 2 && dip >= LAYERS[n + 1]) n++
  const v = dip - LAYERS[n], deep = LAYERS[n + 1] - LAYERS[n], wide = 9 + hash3(n, seed, 26) * 17, lean = X + down * (hash3(n, seed, 27) - .5) * .9 + hash3(n, seed, 22) * 30 + noise(28, X / 11, n) * 9
  const col = Math.floor(lean / wide), u = lean - col * wide, id = hash3(col + 9, n, 23)
  const ice = hash3(X >> 1, seed, 24)
  if (down < 4 + ice * ice * ice * 17 && ice > .5) return FROST[down < 3 ? 5 : X & 1 ? 4 : 3]
  if (down < 3) return STONE[3][0]
  // Snow lies where a layer stands out over the next.
  const shelf = noise(30, X / 23, n + seed)
  if (shelf > .56 && down > 5 && v < 1.5 + (shelf - .56) * 14) return v < 1.4 ? SNOW[4] : SNOW[2]
  if (shelf > .56 && v < 3.5 + (shelf - .56) * 14) return STONE[3][0]
  const R = STONE[(n + (id > .82 ? 2 : 0)) % 6], face = hash3(col, n, 31)
  // Slabs turn towards the light or away from it.
  let l = 2.9 + light - down / tall * 1.5 + (face - .5) * 1.7 + (u < 2 ? 1 : 0) - (v > deep - 1.5 ? 1 : 0) + (hash3(X >> 1, down >> 1, 25) - .5) * .7
  if (u > wide - 1.3 && id < .6) l -= 1.5
  return step(R, l)
}
const side = (R, n, d) => { for (let k = 1; k < 6; k++) if (!R.solid[n + d * k]) return k * 2 - 2; return 99 }
function mountain(X, Y, map, R) {
  const n = (Y >> 1) * R.w + (X >> 1)
  if (!R.solid[n]) return null
  const foot = R.foot[n] * 2 - (Y & 1), crest = R.crest[n] * 2 + (Y & 1), tall = foot + crest, open = R.foot[n] < 255 && Y + foot < H * T
  const face = open ? Math.min(42, tall * .6) + (noise(16, X / 11, 3) - .5) * 9 : 0
  // At the gorge one only sees the back of the rock.
  const back = open && at(map, X / T | 0, (Y + foot + 5) / T | 0) === 'V'
  if (foot <= face && !back) return cliff(X, Math.floor(face - foot), face, 1 + (Y + foot >> 6) % 4)
  if (back ? foot < 4 : foot < face + 3 && face) return SNOW[5]
  // Its flanks: a strip of rock on the shady side, a rim of light on the other.
  const right = side(R, n, 1), left = side(R, n, -1), wild = noise(19, X / 5, Y / 9) * 4
  if (right < 3 + wild) return step(STONE[Math.floor(noise(20, 3, Y / 13) * 6)], right < 1 ? 0 : 1.2 + noise(20, X / 4, Y / 5) * 2.2)
  if (left < 3) return SNOW[5]
  if (left < 6 + wild) return step(STONE[Math.floor(noise(20, 5, Y / 13) * 6)], 2.8 + noise(20, X / 4, Y / 5) * 1.8)
  return peaks(X, Y, crest)
}

// ---- Snow ----
function snow(X, Y, R) {
  // The rock throws its shade to the foot; new snow lies in long soft waves.
  const up = Y > 13 ? R.solid[((Y - 13) >> 1) * R.w + (X >> 1)] : 0, near = Y > 4 ? R.solid[((Y - 5) >> 1) * R.w + (X >> 1)] : 0
  const n = noise(31, X / 47, Y / 21) * .7 + noise(32, X / 15, Y / 8) * .3 + (bayer(X & 1023, Y & 1023) - .5) * .05
  if (near) return noise(33, X / 6, Y / 4) > .55 ? SNOW[3] : SHADE[2]
  if (up) return SHADE[bayer(X & 1023, Y & 1023) > .5 ? 4 : 3]
  const s = hash3(X, Y, 34)
  if (s < .0016) return SNOW[5]
  // Fine lines the wind has drawn.
  if (n > .52 && n < .535 && hash3(X >> 4, Y >> 2, 35) < .5) return SHADE[4]
  return n > .6 ? SNOW[4] : n > .37 ? SNOW[3] : n > .3 ? SNOW[2] : SHADE[4]
}

// ---- Roads ----
function road(X, Y, k, map) {
  // k: how far inside, from .5 at the edge to 1. A rim of pushed snow, shade below it at the upper side.
  if (k < .56) return Y & 1 ? SNOW[5] : SNOW[4]
  const above = part(map, X, Y - 4, 'dcbB', .3) <= .5
  if (above) return SHADE[1]
  const n = noise(41, X / 23, Y / 13) * .62 + noise(42, X / 6, Y / 4) * .38 + (bayer(X & 1023, Y & 1023) - .5) * .08
  const h = hash3(X >> 1, Y >> 1, 43)
  if (h < .02 && k > .7) return GRIT[hash3(X >> 1, Y >> 1, 44) < .5 ? 3 : 2]
  // Trodden in the middle, softer at the sides; here and there somebody's boot has gone through the crust.
  const p = hash3(X >> 3, Y / 5 | 0, 45), u = (X & 7) - 3.5, v = Y % 5 - 2
  if (p < .05 && u * u / 7 + v * v / 2.4 < 1) return PATH[v < 0 ? 1 : 2]
  if (n > .7) return SNOW[2]
  return PATH[clamp((n > .57 ? 4 : n > .33 ? 3 : 2) + (k < .72 ? 1 : 0), 1, 5)]
}
// The boards in front of the southern way out, half buried.
function boards(X, Y, k) {
  const row = Math.floor(Y / 7), v = Y - row * 7, id = hash3(row, 5, 47), a = 31 * T + 3 + hash3(row, 1, 48) * 9, b = 34 * T - 4 - hash3(row, 2, 48) * 9
  if (id < .16 || X < a || X > b || k < .6) return null
  if (noise(49, X / 9, Y / 6) > .7) return SNOW[3]
  if (v === 6) return LOG[0]
  return step(PLANK[Math.floor(id * 3)], 3.4 + (v === 0 ? 1 : v === 5 ? -1 : 0) - (hash3(X >> 3, Y, 50) < .2 ? 1 : 0))
}

// ---- The gorge ----
function gorge(X, Y) {
  if (X < WEST) return null
  const [a, b] = rim(X)
  if (Y < a || Y > b) return null
  const y = Math.floor(Y - a), h = b - a, face = wall(X, a, b)
  // The edge of the snow at the lower side: a hanging lip, dark below.
  if (b - Y < 3) return SNOW[b - Y < 1.5 ? 5 : 4]
  if (b - Y < 6) return SHADE[1]
  if (b - Y < 11 + noise(61, X / 7, 1) * 6) return DEEP[0]
  if (X > FALL[0] && X < FALL[1]) return fall(X, y, face, h)
  if (y < face) {
    const c = cliff(X, y, face, 7, .55)
    // The lower half is in the blue shade of the depth.
    const k = clamp((y / face - .45) * 1.25, 0, .62)
    return k > 0 ? c.map((v, n) => v + (DEEP[2][n] - v) * k) : c
  }
  return depth(X, y, h, face)
}
function depth(X, y, h, face) {
  // Boulders at the foot, then the floor in blue mist, darker towards the river.
  const k = (y - face) / (h - face), n = noise(62, X / 13, y / 6)
  if (k < .16 && n > .5) return SHADE[n > .62 ? 1 : 0]
  const fog = noise(63, X / 60, y / 14) * .6 + noise(64, X / 21, y / 7) * .4
  const v = 1.1 + (1 - k) * 1.3 + (fog > .55 ? 1 : 0) + (bayer(X & 1023, y & 1023) - .5) * .9
  return step(DEEP, v)
}
// The brook has frozen while it jumped: long columns of ice, thinner ones between, a mound of spray below.
function fall(X, y, face, h) {
  const x = X - FALL[0], wide = FALL[1] - FALL[0], mid = Math.abs(x / wide - .5) * 2, end = face + 13 - mid * mid * 15
  if (y > end) { const [m] = [end + 14 - mid * 9]; return y < m && noise(71, X / 6, y / 4) > .3 ? FROST[y < end + 4 ? 5 : 4] : depth(X, y, h, face) }
  const n = Math.floor((x + noise(72, y / 24, 1) * 5) / 6), u = (x + noise(72, y / 24, 1) * 5) - n * 6, long = hash3(n, 1, 73)
  if (y > end - long * 12) return u > 2 && u < 4 ? FROST[4] : cliff(X, y, face, 7)
  if (u < .9) return FROST[0]
  // A red leaf from the other side of the mountain has frozen into it.
  if (x > 25 && x < 30 && y > 25 && y < 30) { const d = Math.abs(x - 27.5) + Math.abs(y - 27.5); if (d < 3) return d < 1.6 ? [214, 84, 52] : [168, 58, 46] }
  return step(FROST, 4.7 - u * .55 + (long - .5) * 1.4 - (y / end) * 1.1 + (hash3(X, y >> 3, 74) < .16 ? 1 : 0) - (y % 23 < 2 && long > .5 ? 1.6 : 0))
}

// ---- Ice ----
function cracks(X, Y, size) {
  const gx = Math.floor(X / size), gy = Math.floor(Y / size)
  let d1 = 1e9, d2 = 1e9
  for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) { const a = gx + i, b = gy + j, d = Math.hypot(X - (a + hash3(a, b, 81)) * size, (Y - (b + hash3(a, b, 82)) * size) * 1.25); if (d < d1) { d2 = d1; d1 = d } else if (d < d2) d2 = d }
  return d2 - d1
}
function pond(X, Y, k) {
  if (k < .57) return SNOW[k < .53 ? 5 : 3]
  if (k < .62) return SHADE[1]
  const n = noise(83, X / 26, Y / 11), c = cracks(X + noise(84, X / 9, Y / 9) * 8, Y, 46)
  if (c < 1 && n < .72) return FROST[5]
  if (c < 2.2 && n < .72) return ICE[1]
  // Snow the wind has blown over it; long lights that lie across.
  if (n > .66 + (bayer(X & 1023, Y & 1023) - .5) * .08) return SNOW[n > .74 ? 3 : 2]
  if ((X + Y * 2.4 + 900) % 61 < 5 && hash3(Y >> 2, X / 61 | 0, 85) < .55) return FROST[4]
  const deep = clamp((k - .6) * 3, 0, 1)
  return step(ICE, 3.6 - deep * 1.5 + n + (hash3(X >> 2, Y >> 1, 86) - .5) * .7)
}
function brook(X, Y, k) {
  if (k < .57) return SNOW[k < .53 ? 5 : 3]
  if (k < .64) return hash3(X >> 2, Y >> 2, 87) < .4 ? STONE[1][3] : ICE[1]
  if (cracks(X, Y, 17) < 1.2) return FROST[5]
  return step(ICE, 3.2 + noise(88, X / 5, Y / 14) * 1.6)
}
// The sledge run: a trough of pressed snow with a raised edge, and two shining tracks in it.
function run(map, X, Y, k) {
  if (k < .57) return SNOW[5]
  const cy = Y / T | 0, mid = q => { const row = map[clamp(q, 0, H - 1)], a = row.indexOf('s'); return a < 0 ? null : (a + row.lastIndexOf('s') + 1) / 2 * T }
  const a = mid(cy), f = Y / T - cy - .5, b = mid(cy + (f < 0 ? -1 : 1)) ?? a, u = a === null ? 0 : X - (a + (b - a) * Math.abs(f)), q = Math.abs(Math.abs(u) - 9)
  if (part(map, X - 4, Y, 's', .3) <= .5) return SHADE[2]
  if (q < 1.6) return q < .7 ? FROST[5] : ICE[3]
  if (q < 2.7) return SHADE[2]
  return step(SHADE, 4.3 + (Math.abs(u) < 7 ? .5 : 0) - (hash3(X >> 1, Y >> 3, 89) < .14 ? 1 : 0))
}
function logs(X, Y, cx, cy) {
  // Logs side by side across the brook, their ends in the snow.
  const n = Math.floor(X / 7), u = X - n * 7, y = Y - 5 * T, end = 2 + hash3(n, 1, 91) * 4
  if (y < end || y > 2 * T - end) return SHADE[3]
  if (noise(92, X / 8, Y / 9) > .72) return SNOW[4]
  return step(LOG, [1, 4, 4.4, 3.6, 3, 2, 0][u] + (y < end + 2 ? 1 : 0) - (hash3(n, Y >> 2, 93) < .2 ? 1 : 0))
}

export function northGround({ data, w, h }, x0, y0, drawing) {
  const map = drawing, R = survey(map)
  for (let cy = y0; cy < y0 + h / T; cy++) for (let cx = x0; cx < x0 + w / T; cx++) {
    if (cx < 0 || cy < 0 || cx >= W || cy >= H) continue
    const own = at(map, cx, cy), next = kinds => touches(map, cx, cy, kinds)
    const has = { V: next('VB'), M: next('MK'), d: next('dcbB'), i: next('i'), s: next('s'), v: next('v') }
    const pen = cx > 11 && cx < 18 && cy > 16 && cy < 21
    for (let j = 0; j < T; j++) for (let i = 0; i < T; i++) {
      const X = cx * T + i, Y = cy * T + j, o = ((Y - y0 * T) * w + X - x0 * T) * 4
      let c = has.V ? gorge(X, Y) : null, k
      if (!c && own === 'b') c = logs(X, Y, cx, cy)
      if (!c && has.M) c = mountain(X, Y, map, R)
      if (!c && has.v && (k = part(map, X, Y, 'vb', .35)) > .5) c = brook(X, Y, k)
      if (!c && has.i && (k = part(map, X, Y, 'i', .3)) > .5) c = pond(X, Y, k)
      if (!c && has.s && (k = part(map, X, Y, 's', .16)) > .5) c = run(map, X, Y, k)
      if (!c && has.d && (k = part(map, X, Y, 'dcbB', .34)) > .5) c = cy > 38 && cx > 29 && cx < 35 && boards(X, Y, k) || road(X, Y, k, map)
      if (!c && pen && noise(51, X / 11, Y / 7) + (hash3(X >> 2, Y >> 1, 52) - .5) * .5 > .5) c = STRAW[2 + Math.floor(hash3(X >> 2, Y, 53) * 3.4)]
      c ||= snow(X, Y, R)
      data[o] = c[0]; data[o + 1] = c[1]; data[o + 2] = c[2]; data[o + 3] = 255
    }
  }
}
