// 野外地形的像素生成管线（纯函数，不碰 DOM，node 里可测）。
//
// 1. 色阶：palette.js 的 zonePalette(look) 给每种材质一条 6 级色阶。
// 2. 底图：每种材质几张 24×24 的「色阶下标」小图（草叶、土粒、沙纹、石缝……），按区域种子确定性生成；
//    大块的明暗起伏用世界坐标的值噪声 + 4×4 有序抖动（Bayer）叠上去，所以重复的小图看不出接缝和格子。
// 3. 过渡：47 块 blob 自动拼接（8 邻域位掩码，角位只在两条相邻边都在时才算）。
//    47 种形状不手画：按掩码算出格内每个像素到「外侧边 / 内凹角」的距离，再减去边距和一点周期噪声，
//    得到带毛边的距离场；同一图层的相邻格用同一个 24 像素周期的噪声，接缝处严丝合缝。
//    技术参考：blob 自动拼接的位掩码约定见 cr31「Blob tileset」一文；用边缘遮罩合成过渡块的思路参考
//    TilePipe（github.com/aleksandrbazhin/TilePipe，MIT）。这里的代码全部自己写，没有拷任何代码和图片。
// 4. 图层（低 → 高）：地面、林下、沙岸/泥岸、高草、道路、岩崖、水、深水。高的图层在自己的格子里留出边距，
//    露出下面的图层，所以水岸的过渡落在水格里（人走不到），路边的过渡落在路格里。
// 5. 动画层（水面闪光、岸边浪花）另外生成小图集，field.js 每帧只画看得见的水格。
import { zonePalette, parseHex, ACCENTS } from './palette.js'

export const TILE = 24
const T = TILE, N = T * T

// ---- 确定性随机 ----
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
// 值噪声（双线性 + smoothstep）；period>0 时格点按周期回绕，用来做无缝的小图。
export function noise(seed, x, y, period = 0) {
  const xi = Math.floor(x), yi = Math.floor(y), fx = x - xi, fy = y - yi
  const w = v => period ? ((v % period) + period) % period : v
  const a = hash3(w(xi), w(yi), seed), b = hash3(w(xi + 1), w(yi), seed)
  const c = hash3(w(xi), w(yi + 1), seed), d = hash3(w(xi + 1), w(yi + 1), seed)
  const u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy)
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
}
// 4×4 有序抖动阈值（0～1）。
export const BAYER4 = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map(v => (v + .5) / 16)
export const bayer = (x, y) => BAYER4[(y & 3) * 4 + (x & 3)]

// ---- 47 块 blob 自动拼接 ----
// 位：N=1 NE=2 E=4 SE=8 S=16 SW=32 W=64 NW=128（顺时针，从正上方开始）。
export const BIT = { N: 1, NE: 2, E: 4, SE: 8, S: 16, SW: 32, W: 64, NW: 128 }
// 角位只有在两条相邻边都连着时才有意义，否则清掉。这样 256 种掩码归并成 47 种。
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
// inside(dx,dy) 判断邻格是否同属一层。
export function neighbourMask(inside) {
  return (inside(0, -1) ? 1 : 0) | (inside(1, -1) ? 2 : 0) | (inside(1, 0) ? 4 : 0) | (inside(1, 1) ? 8 : 0) |
    (inside(0, 1) ? 16 : 0) | (inside(-1, 1) ? 32 : 0) | (inside(-1, 0) ? 64 : 0) | (inside(-1, -1) ? 128 : 0)
}

// 一块过渡形状的距离场：>=0 在图层里（数值约等于离边界的像素数），<0 露出下面的图层。
// margin 边距、amp 毛边幅度、seed 毛边噪声（24 像素周期，相邻格接得上）。
// 24 像素周期的毛边噪声表（同一个 seed 只算一次，47 种形状共用）。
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
  // 毛边不能超过边距，否则断开的那一侧会有像素顶到格子边上，和邻格接不上。
  amp = Math.min(amp, margin - .5)
  for (let py = 0; py < T; py++) for (let px = 0; px < T; px++) {
    const x = px + .5, y = py + .5
    const q = { N: y - margin, S: T - y - margin, W: x - margin, E: T - x - margin }
    let d = 99
    for (const s of ['N', 'E', 'S', 'W']) if (!has(BIT[s])) d = Math.min(d, q[s])
    // 凸角磨圆：两条相邻边都缺时，角上用圆弧代替直角。
    for (const [a, b] of [['N', 'E'], ['E', 'S'], ['S', 'W'], ['W', 'N']]) {
      if (has(BIT[a]) || has(BIT[b])) continue
      if (q[a] < rr && q[b] < rr) d = Math.min(d, rr - Math.hypot(rr - q[a], rr - q[b]))
    }
    // 内凹角：两条相邻边都在、对角缺时，角上挖掉一个四分之一圆。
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

// ---- 图层 ----
export const L = { GROUND: 0, FOREST: 1, SHORE: 2, TALL: 3, PATH: 4, CLIFF: 5, WATER: 6, DEEP: 7 }
const LAYERS = 8
// [边距, 毛边]：边距决定过渡带落在格子里多深。
const SHAPE = { 1: [4, 3], 2: [1.5, 2], 3: [3, 3], 4: [2.5, 1.6], 5: [1, 1.2], 6: [3, 1.5], 7: [7, 4.5] }
const isWater = k => k === '~' || k === '+'
const PASS = '.=+,'

// 岩块要不要画立着的石头：身边 8 格有能走的地方才画（翻找、碰撞都只在这些格子上发生）；
// 被岩块团团围住、谁也走不到的格子只画岩崖地形，石头堆不再一层叠一层。
export function needsBoulder(rows, i, j) {
  for (let y = j - 1; y <= j + 1; y++) for (let x = i - 1; x <= i + 1; x++)
    if (PASS.includes(rows[y]?.[x] ?? 'R')) return true
  return false
}

// 这一格画不画立着的石头：能走到的岩块都画；走不到、但又不够厚、没进岩崖地形层的零散岩块也画，
// 免得一块挡路的岩块看上去是空地。
export function drawsBoulder(model, i, j) {
  return model.rows[j][i] === 'R' && (needsBoulder(model.rows, i, j) || !model.member[L.CLIFF][j * model.W + i])
}

// 每种材质的底图生成器：返回 576 个「色阶下标」（0～5），16+k 表示点缀色 ACCENTS[k]。
function blank(v = 3) { return new Uint8Array(N).fill(v) }
const put = (b, x, y, v) => { if (x >= 0 && y >= 0 && x < T && y < T) b[y * T + x] = v }
const MAT = {
  grass(r, o) {
    // 草地：密密的短草叶（根暗一级、叶尖亮一级，高 2～3 像素），夹几粒亮点暗点；
    // 都只差 ±1 级，远看是细腻的草纹，不会花。整片的明暗起伏交给世界坐标的噪声。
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
    // 零星的小花点（1 像素），所有草地变体都有一点。
    if (o.flowers) for (let n = 0; n < 2; n++) if (r() < .45) put(b, 2 + (r() * 20 | 0), 2 + (r() * 20 | 0), 16 + (r() * ACCENTS.length | 0))
    if (o.flowers && o.bloom && r() < .5) {
      const x = 4 + (r() * 15 | 0), y = 5 + (r() * 14 | 0), a = 16 + (r() * ACCENTS.length | 0)
      put(b, x, y + 1, 2); put(b, x - 1, y, a); put(b, x + 1, y, a); put(b, x, y - 1, a); put(b, x, y, 18)
      if (r() < .5) { const u = x + 5 + (r() * 3 | 0), w = y + 2 + (r() * 3 | 0); put(b, u, w + 1, 2); put(b, u, w, a) }
    }
    return b
  },
  tall(r) {
    // 茂盛的草（地图上的 ','）：比普通草地密一些，几簇小草丛错开排，叶尖发亮。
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
    // 石板错缝：每行 8 像素高，单双行错开 6 像素，宽 12 像素，正好 24 像素一个周期，各变体只换石头深浅。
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
    // 一道细裂缝：随机游走，旁边一像素亮边。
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
    // 熔岩：偶尔一块圆乎乎的半凝固暗壳（亮边朝上），两三道弯弯的亮纹。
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
// 一种材质的一张底图（确定性：同样的 seed / 材质 / 变体，像素一模一样）。
export function baseTile(material, variant, seed, opts = {}) {
  return MAT[material](rng(seed * 131 + MATERIALS.indexOf(material) * 17 + variant), opts)
}

// ---- 一片野外的模型：图层归属、blob 下标、色阶、底图 ----
export function buildModel(rows, look = {}, seed = look.seed ?? 0) {
  const H = rows.length, W = rows[0].length
  const pal = zonePalette(look)
  const kindAt = (x, y) => rows[Math.max(0, Math.min(H - 1, y))][Math.max(0, Math.min(W - 1, x))]
  // 到最近水格的切比雪夫距离（只算到 3），用来铺沙滩。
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
      // 深水：周围两圈都是水（窄河只有浅水，湖和海中间才变深）。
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
  // 8 个邻格按 N NE E SE S SW W NW 的顺序对应位 1..128；地图外当作和自己一样，边上不会出现假的岸线。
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
  // 每层用哪种材质的底图和色阶。
  const layerMat = [
    [groundMat, R.ground], ['forest', R.forest], [pal.beach ? 'sand' : lavaShore ? 'soil' : 'dirt', R.shore],
    ['tall', R.lush], [pal.path === 'packed' ? 'sand' : pal.path, R[pal.path]], ['cliff', R.cliff],
    [pal.lava ? 'lava' : 'water', R.shallow], [pal.lava ? 'lava' : 'deep', R.deep],
  ]
  // 每层 4 张底图；每格挑哪张由格子坐标的哈希决定。
  const tiles = layerMat.map(([mat]) => Array.from({ length: VARIANTS }, (_, v) =>
    baseTile(mat, v, seed, { tufts: !!look.tufts, flowers: !look.soil && groundMat === 'grass', bloom: v >= 2 })))
  const variants = new Uint8Array(W * H)
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) variants[y * W + x] = Math.floor(hash3(x, y, seed + 3) * VARIANTS)
  // 木桥按连通的一整座桥定方向（包围盒宽就是东西向走），一座桥的木板朝向一致。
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
  // 软图层：茂盛草；沙地区的压实沙路（沙地上的路本来就淡，按格子切会是一块块方斑）。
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
  // 区域花色：从点缀色里按种子挑三种（第一章果园、牧场这类花多的区域花更密）。
  const fr = rng(seed * 3 + 71), pool = ACCENTS.map(parseHex).filter((_, k) => k !== 2)
  const flowers = [0, 1, 2].map(() => pool.splice(Math.floor(fr() * pool.length), 1)[0])
  const flowerRate = look.detail === 'daisies' ? .2 : look.soil ? 0 : .15
  // 深浅水中间的过渡色阶。
  const deepMid = R.shallow.map((c, i) => c.map((v, n) => (v + R.deep[i][n]) >> 1))
  return { rows, W, H, look, seed, pal, member, blob, shape, tiles, variants, layerMat, kindAt, deepMid, bridgeAcross, soft, near, flowers, flowerRate,
    // 给 field.js：某格某层的 blob 下标（不在该层时是 -1）。
    blobAt: (l, x, y) => (x < 0 || y < 0 || x >= W || y >= H) ? -1 : blob[l][y * W + x] }
}

// ---- 合成一块地形（cw×ch 格，从 (cx0, cy0) 格开始）成 RGBA 像素 ----
export function renderChunk(model, cx0, cy0, cw = 8, ch = 8) {
  const { W, H, member, blob, shape, layerMat, seed, rows } = model
  const pw = cw * T, ph = ch * T
  const out = new Uint8ClampedArray(pw * ph * 4)
  const ramps = layerMat.map(m => m[1])
  // 每条色阶的「半级」色：[i*2] 是 i 和 i-1 的中间色，[i*2+1] 是 i 和 i+1 的中间色。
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
  // 某层在世界像素 (x, y) 的距离场值；不在该层是 -99。
  const dAt = (l, x, y) => {
    let i = Math.floor(x / T), j = Math.floor(y / T)
    if (i < 0) i = 0; else if (i >= W) i = W - 1
    if (j < 0) j = 0; else if (j >= H) j = H - 1
    const c = j * W + i
    if (!member[l][c]) return -99
    return shape(l, blob[l][c])[(((y % T) + T) % T) * T + (((x % T) + T) % T)]
  }
  // 大块明暗：世界坐标的两层值噪声。每 4 像素算一个点，中间双线性插值（省掉每像素 8 次哈希）。
  const ox = cx0 * T, oy = cy0 * T
  // 网格四周多留一圈（左上各 4 像素、右下各 8 像素），查本块外一两像素（投影、草丛下沿）时取到的
  // 和相邻块里同一位置的值完全一样，块与块之间不会有接缝。网格点都在世界坐标 4 的倍数上。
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
  // 软图层（茂盛草、沙地上的压实沙路）：不按格子切，而是把格子归属在格心之间平滑插值，再叠一层噪声，
  // 取 0.5 等值线当边界，所以是顺着噪声走的圆润轮廓，不是一格一格的方块。返回 >0.5 在层内。
  const soft = model.soft
  const softField = (l, x, y) => {
    const u = x / T - .5, v = y / T - .5, i0 = Math.floor(u), j0 = Math.floor(v)
    let fx = u - i0, fy = v - j0
    fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy)
    const m = member[l]
    const ia = i0 < 0 ? 0 : i0 >= W ? W - 1 : i0, ib = i0 + 1 >= W ? W - 1 : i0 + 1 < 0 ? 0 : i0 + 1
    const ja = (j0 < 0 ? 0 : j0 >= H ? H - 1 : j0) * W, jb = (j0 + 1 >= H ? H - 1 : j0 + 1 < 0 ? 0 : j0 + 1) * W
    const a = m[ja + ia], b = m[ja + ib], c = m[jb + ia], d = m[jb + ib]
    // 四个格心都在层里或都不在时，只有噪声能把它推过 0.5 的一半，直接判定，省掉插值噪声。
    if (a + b + c + d === 4) return 1.2
    if (a + b + c + d === 0) return -.2
    const f = a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy
    return f + (lerpGrid(grid2, x - ox, y - oy) - .5) * .7
  }
  const topBuf = new Uint8Array(pw * ph)
  // 逐格处理：一格里的图层归属、形状、底图只取一次。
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
      // 最上面盖住这个像素的图层。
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
      // 陆地上的大块明暗起伏（±1 级，抖动过渡）。
      // 大块明暗只差半级（两级之间的中间色），边界只抖动很窄的一圈，远看是柔和的色块，不是满屏网点。
      let half = 0
      if (code < 16) {
        // 水面、沙地、路面的起伏再弱一点，免得发花。
        const gain = top >= L.WATER && !model.pal.lava ? 2 : top === L.PATH || model.pal.ground === 'sand' ? 1.9 : 2.4
        const s = (tone(px, py) - .5) * gain, e = (b - .5) * .16
        half = s > .56 + e ? 1 : s < -.44 + e ? -1 : 0
      }
      if (top === L.TALL) {
        // 草丛下沿暗一级，像隆起的一块。
        if (d < 2.5 && softField(L.TALL, x, y + 1) <= .5) half = -1
      } else if (top === L.PATH) {
        // 路边磨损：最外一圈暗半级（石板路本身有灰缝，不再加）。
        if (d < 1.4 && code < 16 && model.pal.path === 'dirt') half = -1
      } else if (top === L.SHORE) {
        // 水边湿掉的一窄条沙 / 泥。
        const w = dAt(L.WATER, x, y)
        if (w > -99 && w > -2.6 + b) dx -= 1
      } else if (top === L.CLIFF && !(blob[L.CLIFF][c] === FULL && ly >= 2 && ly < 16 && lx > 0 && lx < 23)) {
        // 岩崖：南侧 7 像素是崖壁（竖纹、越往下越暗），上沿一像素亮边，左右描边。
        // （整块被岩崖包住的格子中间部分不可能碰到边，跳过逐像素检查。）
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
        // 岸边：最外一像素浪花，往里两像素浅一点（抖动）。
        if (d < 1) { code = 5; dx = 0 }
        else if (d < 3 && b < .6) { code = Math.max(code, 4); dx = 0 }
      } else if (top === L.DEEP) {
        // 深浅水之间 9 像素用抖动渐变。
        const t = d / 9 + (b - .5) * .1
        if (t < .34) { code = tl[L.WATER][variant][k]; ramp = ramps[L.WATER] }
        else if (t < .67) { code = tl[L.WATER][variant][k]; ramp = model.deepMid }
      }
      // 投影：岩崖往南投 3 像素，高草丛往南投 1 像素。
      // 只有本格或正上方一格属于该层时才可能有投影，先用格子归属筛掉绝大多数像素。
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
  // 地面点缀：每格按种子掷骰，撒小花（区域花色）、草丛、小石子；只画在露出地面 / 茂盛草的像素上。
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
      // 小花：十字花瓣 + 花心，底下一像素花茎影子；偶尔旁边再开一朵小的。
      const fc = flowers[Math.floor(hash3(i, j, seed + 64) * flowers.length)], core = accents[2]
      paint(x, y + 2, gR[1]); paint(x, y + 1, gR[2])
      paint(x - 1, y, fc); paint(x + 1, y, fc); paint(x, y - 1, fc); paint(x, y, core)
      if (h2 < .5) { paint(x + 4, y + 3, gR[1]); paint(x + 4, y + 2, fc) }
    } else if (h1 < model.flowerRate + .42 && pal.ground !== 'sand') {
      // 草丛：五根叶子，根部暗、叶尖亮。
      const lo = pal.ground === 'snow' ? pal.ramps.lush : gR
      for (let k = -2; k <= 2; k++) paint(x + k, y, lo[1])
      paint(x - 2, y - 1, lo[2]); paint(x - 1, y - 1, lo[2]); paint(x, y - 1, lo[2]); paint(x + 1, y - 1, lo[2]); paint(x + 2, y - 1, lo[2])
      paint(x - 2, y - 2, lo[4]); paint(x, y - 2, lo[3]); paint(x, y - 3, lo[5]); paint(x + 2, y - 2, lo[4])
      paint(x - 1, y - 2, lo[3]); paint(x + 1, y - 2, lo[3])
    } else if (h1 > (grass ? .92 : pal.ground === 'sand' ? .9 : .76)) {
      // 小石子：亮面朝左上，右下一像素影子。
      paint(x, y, stone[4]); paint(x + 1, y, stone[3]); paint(x, y + 1, stone[2]); paint(x + 1, y + 1, stone[1])
      paint(x + 2, y + 1, gR[1]); paint(x + 1, y + 2, gR[1])
    }
  }
  // 木桥：横向木板一条条铺满（板缝深、板面上沿亮、两头钉子），和原来的桥一样一眼看得出是能走的桥面；
  // 两侧临水的边描一道深色边，桥下的水投一道影子。
  const wood = pal.ramps.wood
  // 从上一块的最后一行开始扫：那一行的桥投在本块第一行水面上的影子也要画（否则块边上缺一条影子）。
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
    // 桥下（南侧水格）的影子。
    if (rows[j + 1]?.[i] === '~' && j + 1 < cy0 + ch) for (let ly = 0; ly < 3; ly++) for (let lx = 0; lx < T; lx++) {
      if (ly === 2 && bayer(lx, ly) > .5) continue
      const o = (((j + 1 - cy0) * T + ly) * pw + (i - cx0) * T + lx) * 4
      out[o] *= .72; out[o + 1] *= .76; out[o + 2] *= .86
    }
  }
  return { data: out, w: pw, h: ph }
}

// ---- 动画层图集 ----
export const SHIMMER_FRAMES = 8, FOAM_FRAMES = 6
// 水面闪光：VARIANTS 列 × 8 帧，每张 24×24，大部分透明。几道短亮线随帧出现、滑动、消失。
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
// 岸边浪花：47 列（每种水岸形状一列）× 6 帧。浪花带随帧涨落，外侧散着几粒泡沫。
// from / to：只生成第 from～to-1 种岸形（返回的条带从 x = from*24 开始），前端分几次空闲时间拼成整张。
export function foamAtlas(model, from = 0, to = BLOB_MASKS.length) {
  const w = (to - from) * T, h = FOAM_FRAMES * T, out = new Uint8ClampedArray(w * h * 4)
  const R = model.pal.ramps.shallow, foam = model.pal.lava ? parseHex('#ffe68a') : R[5].map(v => v + (250 - v) * .6)
  const seed = model.seed
  // 每帧一张泡沫噪声表，47 种岸形共用。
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
