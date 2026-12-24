// Animated water: glints on open water and foam along the shore, as atlases of small tiles that the
// client draws over the terrain, one per visible cell and frame. Pure functions without the DOM.
import { noise, rng } from './grain.js'
import { parseHex } from './palette.js'

const T = 24, N = T * T
const VARIANTS = 8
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
// Shore foam: the band along the waterline swells and shrinks, with loose bubbles outside. Every
// cell with a waterline has its own tiles, so the foam follows the drawn curve; that can also be a
// land cell whose edge the water licks. Cells are laid out in rows of FOAM_COLUMNS, each with
// FOAM_FRAMES tiles below each other, which stays within the canvas limits of phones.
export const FOAM_COLUMNS = 40
export function foamCells(model) {
  if (model.foam) return model.foam
  const { W, H, rows, water } = model, cells = [], at = new Int16Array(W * H).fill(-1)
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    // Planks and their shadow cover the water below a bridge.
    if (rows[y][x] === '+') continue
    let edge = false
    const kind = rows[y][x] === '~'
    for (let j = -1; j <= 1 && !edge; j++) for (let i = -1; i <= 1; i++) {
      const k = rows[y + j]?.[x + i]
      if (k !== undefined && (k === '~' || k === '+') !== kind) { edge = true; break }
    }
    if (!edge || !water(x, y)?.some(v => v >= 0 && v < 5)) continue
    at[y * W + x] = cells.length
    cells.push([x, y])
  }
  return model.foam = { cells, at }
}
export const foamSize = model => {
  const n = foamCells(model).cells.length
  return { w: Math.max(1, Math.min(n, FOAM_COLUMNS)) * T, h: Math.max(1, Math.ceil(n / FOAM_COLUMNS)) * FOAM_FRAMES * T }
}
const tables = new Map()
function foamTables(seed) {
  let t = tables.get(seed)
  if (t) return t
  t = Array.from({ length: FOAM_FRAMES }, (_, f) => {
    const t = new Float32Array(N)
    for (let y = 0; y < T; y++) for (let x = 0; x < T; x++) t[y * T + x] = noise(seed + 77, (x + f * 1.5) / 4, y / 4, 6)
    return t
  })
  if (tables.size > 8) tables.clear()
  tables.set(seed, t)
  return t
}
// The frames of one cell, below each other, written at (x0, y0) of an image w pixels wide.
function foamInto(out, w, x0, y0, model, cell) {
  const R = model.pal.ramps.shallow, foam = model.pal.lava ? parseHex('#ffe68a') : R[5].map(v => v + (250 - v) * .6)
  const d = model.water(cell[0], cell[1]), noises = foamTables(model.seed)
  for (let k = 0; k < N; k++) {
    const v = d[k]
    if (v < 0 || v >= 4.7) continue
    for (let f = 0; f < FOAM_FRAMES; f++) {
      const swell = 1.2 + 1.3 * (.5 + .5 * Math.sin(f / FOAM_FRAMES * Math.PI * 2))
      const a = v < swell ? 230 : v < swell + 2.2 && noises[f][k] > .62 ? 170 : 0
      if (!a) continue
      const o = ((y0 + f * T + (k / T | 0)) * w + x0 + k % T) * 4
      out[o] = foam[0]; out[o + 1] = foam[1]; out[o + 2] = foam[2]; out[o + 3] = a
    }
  }
}
export function foamAtlas(model) {
  const { cells } = foamCells(model), { w, h } = foamSize(model), out = new Uint8ClampedArray(w * h * 4)
  cells.forEach((c, n) => foamInto(out, w, n % FOAM_COLUMNS * T, (n / FOAM_COLUMNS | 0) * FOAM_FRAMES * T, model, c))
  return { data: out, w, h }
}
// One cell alone, for clients without a worker that build the atlas in idle time.
export function foamTile(model, n) {
  const out = new Uint8ClampedArray(T * FOAM_FRAMES * T * 4)
  foamInto(out, T, 0, 0, model, foamCells(model).cells[n])
  return { data: out, w: T, h: FOAM_FRAMES * T, x: n % FOAM_COLUMNS * T, y: (n / FOAM_COLUMNS | 0) * FOAM_FRAMES * T }
}
