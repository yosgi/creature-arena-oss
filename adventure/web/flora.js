// Pixel sprites for trees, pines and rocks: pure functions returning RGBA buffers, testable in
// node. Same shading as the terrain (palette.js): light from the upper left, sphere normals, 4x4
// ordered dithering to six steps, and a one-pixel outline that is a step lighter on the lit side.
// The anchor (ax, ay) is where the object stands.
import { rng, bayer, hash3 } from './terrain.js'
import { parseHex } from './palette.js'

const LIGHT = (() => { const v = [-.55, -.72, .62], n = Math.hypot(...v); return v.map(x => x / n) })()
const SHADOW = parseHex('#1b2a2c')

function canvas(w, h, ax, ay) { return { w, h, ax, ay, data: new Uint8ClampedArray(w * h * 4) } }
function set(s, x, y, rgb, a = 255) {
  x = Math.round(x); y = Math.round(y)
  if (x < 0 || y < 0 || x >= s.w || y >= s.h) return
  const o = (y * s.w + x) * 4
  s.data[o] = rgb[0]; s.data[o + 1] = rgb[1]; s.data[o + 2] = rgb[2]; s.data[o + 3] = a
}
// Ground shadow: a flat ellipse, cool and translucent, dithered at the rim.
function groundShadow(s, cx, cy, rx, ry) {
  for (let y = Math.floor(cy - ry); y <= cy + ry; y++) for (let x = Math.floor(cx - rx); x <= cx + rx; x++) {
    const e = ((x + .5 - cx) / rx) ** 2 + ((y + .5 - cy) / ry) ** 2
    if (e > 1 || (e > .62 && bayer(x, y) > .5)) continue
    set(s, s.ax + x, s.ay + y, SHADOW, 92)
  }
}
const level = (v, x, y, lo = 1) => Math.max(lo, Math.min(5, Math.floor(v * 5.6 + (bayer(x, y) - .5) * .45)))

// Write a map of ramp indices (-1 is transparent) through ramp into the sprite, with an outline.
function paint(s, idx, ramp, outline = true) {
  const { w, h } = s
  const inside = (x, y) => x >= 0 && y >= 0 && x < w && y < h && idx[y * w + x] >= 0
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    let v = idx[y * w + x]
    if (v < 0) continue
    if (outline) {
      if (!inside(x, y + 1) || !inside(x + 1, y)) v = 0
      else if (!inside(x, y - 1) || !inside(x - 1, y)) v = Math.max(1, Math.min(v, 2))
    }
    set(s, x, y, ramp[v])
  }
}

// Broadleaf tree: large spheres of leaves with small tufts on top, a three-tone trunk, a shadow. n
// is the variant, 0-3; maple uses the autumn ramp.
export function treeSprite(pal, { seed = 0, n = 0, maple = false } = {}) {
  const k = .74 + n * .08, r = rng(seed * 31 + n * 7 + (maple ? 3 : 0))
  const s = canvas(72, 84, 36, 78)
  const R = pal.ramps, leaf = maple ? R.maple : R.foliage, bark = R.bark
  groundShadow(s, 2, -1, 18 * k, 5.5 * k)
  // Trunk and roots.
  const tw = Math.round(3.8 * k)
  const trunk = new Int8Array(s.w * s.h).fill(-1)
  for (let y = -20; y <= 0; y++) {
    const flare = y > -3 ? 3 + y : 0
    for (let x = -tw - flare; x <= tw + flare; x++) {
      const u = (x + tw + flare) / (2 * (tw + flare) + 1)
      let v = u < .3 ? 4 : u < .6 ? 3 : 2
      if (hash3(x, y >> 1, seed + 9) < .18) v--
      trunk[(s.ay + y) * s.w + s.ax + x] = v
    }
  }
  paint(s, trunk, bark)
  // Large leaf spheres.
  const big = [[0, -35, 15], [-12, -27, 11.5], [12, -28, 11.5], [-6, -44, 10.5], [7, -43, 10.5], [0, -25, 12]]
    .map(([x, y, rr]) => [x * k + (r() - .5) * 3, y * k + (r() - .5) * 2, rr * k * (.92 + r() * .16)])
  // Small tufts spread over the spheres.
  const tufts = []
  for (const [x, y, rr] of big) for (let q = 0; q < 6; q++) {
    const a = r() * Math.PI * 2, d = Math.sqrt(r()) * rr * .85
    tufts.push([x + Math.cos(a) * d, y + Math.sin(a) * d * .9, 3.6 + r() * 2.2])
  }
  const idx = new Int8Array(s.w * s.h).fill(-1)
  for (let y = -60; y < -8; y++) for (let x = -30; x <= 30; x++) {
    let best = -1e9, nx = 0, ny = 0, nz = 0
    for (const [cx, cy, rr] of big) {
      const dx = x + .5 - cx, dy = y + .5 - cy, h = rr * rr - dx * dx - dy * dy
      if (h <= 0) continue
      const z = Math.sqrt(h), score = z - cy * .15
      if (score > best) { best = score; nx = dx / rr; ny = dy / rr; nz = z / rr }
    }
    if (best === -1e9) continue
    let v = nx * LIGHT[0] + ny * LIGHT[1] + nz * LIGHT[2]
    // The nearest tuft adds local relief.
    let tb = 0
    for (const [cx, cy, rr] of tufts) {
      const dx = x + .5 - cx, dy = y + .5 - cy, h = rr * rr - dx * dx - dy * dy
      if (h <= 0) continue
      const z = Math.sqrt(h) / rr, l = (dx / rr) * LIGHT[0] + (dy / rr) * LIGHT[1] + z * LIGHT[2]
      if (z > tb) { tb = z; v = v * .55 + l * .45 }
    }
    // Darken the lower half, which faces away from the light. Normal dot light is about 0.6 facing
    // the camera; stretching it to 0-1 separates the lit upper left from the shaded lower right.
    v = (v + .14) / 1.3 - Math.max(0, (y + 26 * k) / (18 * k)) * .24
    idx[(s.ay + y) * s.w + s.ax + x] = level(v, x, y)
  }
  // A few bright leaves.
  for (let q = 0; q < 10; q++) {
    const [cx, cy, rr] = big[q % 3 === 0 ? 3 : q % 2 ? 1 : 0]
    const x = Math.round(cx - rr * .35 + (r() - .5) * rr * .6), y = Math.round(cy - rr * .35 + (r() - .5) * rr * .5)
    const o = (s.ay + y) * s.w + s.ax + x
    if (idx[o] >= 3) idx[o] = 5
  }
  paint(s, idx, leaf)
  return s
}

// Pine: four drooping tiers, lit left, a dark edge under each tier; frost adds snow on top.
export function pineSprite(pal, { seed = 0, n = 0, frost = false } = {}) {
  const k = .9 + n * .06, r = rng(seed * 37 + n * 5 + 1)
  const s = canvas(56, 84, 28, 78)
  const R = pal.ramps, leaf = R.pine, snow = R.snow
  groundShadow(s, 2, -1, 14 * k, 4.5 * k)
  const trunk = new Int8Array(s.w * s.h).fill(-1)
  for (let y = -14; y <= 0; y++) for (let x = -2; x <= 2; x++) trunk[(s.ay + y) * s.w + s.ax + x] = x < 0 ? 3 : x === 0 ? 2 : 1
  paint(s, trunk, R.bark)
  const idx = new Int8Array(s.w * s.h).fill(-1), snowy = new Uint8Array(s.w * s.h)
  const tiers = 4
  for (let t = 0; t < tiers; t++) {
    const base = Math.round((-10 - t * 11) * k), top = base - Math.round(17 * k), half = (16 - t * 3.2) * k
    for (let y = top; y <= base + 2; y++) {
      const f = (y - top) / (base - top)
      for (let x = -Math.ceil(half) - 1; x <= half + 1; x++) {
        // Serrated lower edges, narrower towards the top.
        const droop = Math.sin(x * 1.3 + t * 2 + r() * .3) * 1.3
        const w = half * Math.min(1, f * 1.05)
        if (Math.abs(x) > w || y > base + droop) continue
        const u = x / Math.max(1, half)
        let v = .72 - u * .42 - f * .14 + (hash3(x, y, seed + t) - .5) * .18
        if (y > base + droop - 2) v -= .22
        const o = (s.ay + y) * s.w + s.ax + x
        idx[o] = level(v, x, y)
        if (frost && (y - top) < 2.5 + Math.abs(u) * 1.5 + (x < 0 ? 1 : 0) && f < .6) snowy[o] = 1
      }
    }
  }
  paint(s, idx, leaf)
  if (frost) for (let o = 0; o < snowy.length; o++) if (snowy[o] && idx[o] >= 0) {
    const x = o % s.w, y = (o / s.w) | 0
    set(s, x, y, snow[x < s.ax ? 5 : 4])
  }
  return s
}

// Rock: one large and two small facets, shaded with rounded normals as if chiselled, with cracks
// and a bright upper left edge. Moss in woods, snow in frosty regions, a crystal cluster behind
// with crystal.
export function rockSprite(pal, { seed = 0, n = 0, frost = false, moss = false, crystal = false } = {}) {
  const r = rng(seed * 41 + n * 3 + 2)
  const s = canvas(48, 56, 24, 50)
  const R = pal.ramps, stone = R.boulder
  groundShadow(s, 2, -1, 16, 4.5)
  const idx = new Int8Array(s.w * s.h).fill(-1), top = new Uint8Array(s.w * s.h)
  if (crystal) {
    // Three crystals, the middle one tallest, lit left, shaded right, a one-pixel highlight on top.
    const cr = R.crystal, cidx = new Int8Array(s.w * s.h).fill(-1)
    for (let q = 0; q < 3; q++) {
      const h = 9 + (q === 1 ? 9 : 2) + (r() * 3 | 0), x0 = -9 + q * 6, lean = q - 1
      for (let y = 0; y < h; y++) for (let x = 0; x < 5; x++) {
        const yy = -16 - y, xx = x0 + x + Math.round(lean * y / 8)
        if (y > h - 3 && (x === 0 || x === 4)) continue
        cidx[(s.ay + yy) * s.w + s.ax + xx] = y > h - 2 ? 5 : x < 2 ? 4 : x < 4 ? 3 : 2
      }
    }
    paint(s, cidx, cr)
  }
  const rocks = [[0, -11, 13, 11], [-8, -6, 7.5, 6.5], [8.5, -5, 6.5, 5.5]].map(([x, y, a, b], q) =>
    [x + (r() - .5) * 2, y, a * (q ? .9 + r() * .2 : 1), b * (q ? .9 + r() * .2 : 1)])
  for (let y = -26; y <= 0; y++) for (let x = -22; x <= 22; x++) {
    let best = -1e9, N = null
    for (const [cx, cy, a, b] of rocks) {
      const dx = (x + .5 - cx) / a, dy = (y + .5 - cy) / b, e = dx * dx + dy * dy
      if (e >= 1) continue
      const z = Math.sqrt(1 - e), score = z * b - cy * .2
      // Rounding normals to 0.5 gives flat, chiselled faces.
      if (score > best) { best = score; N = [Math.round(dx * 2) / 2, Math.round(dy * 2.2) / 2.2, Math.round(z * 2) / 2 + .2] }
    }
    if (!N) continue
    const len = Math.hypot(...N), v = (N[0] * LIGHT[0] + N[1] * LIGHT[1] + N[2] * LIGHT[2]) / len
    const o = (s.ay + y) * s.w + s.ax + x
    idx[o] = level((v + .3) / 1.3, x, y)
    if (N[1] / len < -.42) top[o] = 1
  }
  // One or two cracks across the main rock.
  for (let q = 0; q < 1 + (n % 2); q++) {
    let x = Math.round(-4 + r() * 8), y = -18 + (r() * 4 | 0)
    for (let step = 0; step < 6; step++) {
      const o = (s.ay + y) * s.w + s.ax + x
      if (idx[o] < 0) break
      idx[o] = 1
      const o2 = o + 1
      if (idx[o2] >= 2) idx[o2] = Math.min(5, idx[o2] + 1)
      y++; x += r() < .5 ? 1 : -1
    }
  }
  paint(s, idx, stone)
  // Moss or snow on top.
  for (let o = 0; o < top.length; o++) {
    if (!top[o] || idx[o] < 2) continue
    const x = o % s.w, y = (o / s.w) | 0
    if (frost) set(s, x, y, R.snow[x < s.ax ? 5 : 4])
    else if (moss && hash3(x >> 1, y >> 1, seed + 5) < .5) set(s, x, y, R.foliage[idx[o] >= 4 ? 4 : 3])
  }
  return s
}
