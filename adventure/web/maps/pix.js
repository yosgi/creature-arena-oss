// The painter behind map_props.js and the map files. Pure code without a page, because sprites are
// baked in terrain_worker.js. Six-step ramps, light from the upper left, 4x4 ordered dithering, a
// dark one-pixel outline, an elliptic shadow. The origin is the ground point and up is negative.
import { ramp, parseHex } from '../palette.js'
import { bayer, hash3, rng } from '../terrain.js'

const memo = new Map()
export const K = (hex, o) => { const k = hex + (o ? JSON.stringify(o) : ''); if (!memo.has(k)) memo.set(k, ramp(hex, o)); return memo.get(k) }
export const WOOD = '#b07a48', DARK = '#7d5238', GREY = '#a7a094', STONE = '#8f8a86', CREAM = '#f1e2c2', RED = '#d2483f', BLUE = '#3f86bd', GOLD = '#edb83c',
  STRAW = '#e0b74e', LEAF = '#5f9e47', MAPLE = '#d8662c', IRON = '#6d7480', BLEACH = '#cdb795', TAN = '#c79a5c'
export const clamp = (v, a, b) => Math.max(a, Math.min(b, v))

export class Pix {
  constructor(w, h, ax, ay) { Object.assign(this, { w, h, ax, ay, data: new Uint8ClampedArray(w * h * 4), body: new Uint8Array(w * h) }) }
  set(x, y, c, a = 255, under = false) {
    x = Math.round(x) + this.ax; y = Math.round(y) + this.ay
    if (x < 0 || y < 0 || x >= this.w || y >= this.h) return
    const n = y * this.w + x, o = n * 4
    if (under && this.data[o + 3]) return
    this.data[o] = c[0]; this.data[o + 1] = c[1]; this.data[o + 2] = c[2]; this.data[o + 3] = a
    if (!under) this.body[n] = 1
  }
  cut(x, y) { const n = (Math.round(y) + this.ay) * this.w + Math.round(x) + this.ax; if (n >= 0 && n < this.body.length) { this.data[n * 4 + 3] = 0; this.body[n] = 0 } }
  // Flat block; v is the ramp step.
  fill(x, y, w, h, hex, v = 3) { const c = K(hex)[v]; for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) this.set(x + i, y + j, c) }
  // Cylinder, lit left and dark right (posts, barrels, trunks). grain is the density of the wood
  // grain.
  post(x, y, w, h, hex, grain = .15) {
    const R = K(hex)
    for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
      const u = (i + .5) / w
      let v = u < .22 ? 4 : u < .55 ? 3 : u < .82 ? 2 : 1
      if (hash3(x + i, (y + j) >> 1, 5) < grain) v = Math.max(1, v - 1)
      this.set(x + i, y + j, R[v])
    }
  }
  // Horizontal plank with a lit upper and a dark lower edge.
  plank(x, y, w, h, hex, v = 3) {
    const R = K(hex)
    for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
      let k = j === 0 ? v + 1 : j === h - 1 && h > 2 ? v - 1 : v
      if (hash3((x + i) >> 2, y + j, 3) < .16) k--
      this.set(x + i, y + j, R[clamp(k, 0, 5)])
    }
  }
  // Ball shaded by its normals. noise makes the surface rough.
  ball(cx, cy, rx, ry, hex, { noise = 0, lo = 1, flat = 0, half = false } = {}) {
    const R = K(hex)
    for (let y = -Math.ceil(ry); y <= (half ? 0 : ry); y++) for (let x = -Math.ceil(rx); x <= rx; x++) {
      const nx = x / rx, ny = y / ry, d = nx * nx + ny * ny
      if (d > 1) continue
      const nz = Math.sqrt(1 - d)
      let l = (-.5 * nx - .65 * ny + .58 * nz) * (1 - flat) + .55 * flat
      if (noise) l += (hash3(Math.floor((cx + x) / 2), Math.floor((cy + y) / 2), 7) - .5) * noise
      this.set(cx + x, cy + y, R[clamp(Math.floor(l * 4.6 + 1.3 + (bayer(Math.round(cx + x) & 1023, Math.round(cy + y) & 1023) - .5) * .6), lo, 5)])
    }
  }
  line(x0, y0, x1, y1, hex, v = 3, t = 1) {
    const n = Math.max(1, Math.ceil(Math.hypot(x1 - x0, y1 - y0))), c = K(hex)[v]
    for (let i = 0; i <= n; i++) for (let a = 0; a < t; a++) for (let b = 0; b < t; b++) this.set(x0 + (x1 - x0) * i / n + a - (t >> 1), y0 + (y1 - y0) * i / n + b - (t >> 1), c)
  }
  poly(pts, hex, v = 3) {
    const f = typeof v === 'function' ? v : () => v, R = K(hex), ys = pts.map(p => p[1])
    for (let y = Math.floor(Math.min(...ys)); y <= Math.max(...ys); y++) {
      const hit = []
      for (let i = 0; i < pts.length; i++) {
        const [ax, ay] = pts[i], [bx, by] = pts[(i + 1) % pts.length]
        if ((ay <= y) !== (by <= y)) hit.push(ax + (y - ay) * (bx - ax) / (by - ay))
      }
      hit.sort((a, b) => a - b)
      for (let i = 0; i + 1 < hit.length; i += 2) for (let x = Math.ceil(hit[i]); x <= hit[i + 1]; x++) this.set(x, y, R[clamp(f(x, y), 0, 5)])
    }
  }
  // Clumps of leaves: large balls give the outline, small tufts the relief and the jagged rim.
  leaves(blobs, hex, seed = 1, grain = .55) {
    const R = K(hex), box = [1e9, 1e9, -1e9, -1e9]
    for (const [x, y, r] of blobs) { box[0] = Math.min(box[0], x - r); box[1] = Math.min(box[1], y - r); box[2] = Math.max(box[2], x + r); box[3] = Math.max(box[3], y + r) }
    const r = rng(seed), tufts = []
    for (const [x, y, q] of blobs) for (let n = 0; n < q * .9; n++) { const a = r() * 6.28, d = Math.sqrt(r()) * q * .92; tufts.push([x + Math.cos(a) * d, y + Math.sin(a) * d, 3.4 + r() * 2.6]) }
    const near = new Map()
    for (const t of tufts) for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) { const k = (Math.floor(t[0] / 8) + i) + ',' + (Math.floor(t[1] / 8) + j); (near.get(k) || near.set(k, []).get(k)).push(t) }
    for (let y = Math.floor(box[1]); y <= box[3]; y++) for (let x = Math.floor(box[0]); x <= box[2]; x++) {
      let best = 9, nx = 0, ny = 0
      for (const [bx, by, q] of blobs) { const u = (x - bx) / q, w = (y - by) / q, d = u * u + w * w; if (d < best) { best = d; nx = u; ny = w } }
      if (best > 1 || best > .84 && hash3(x >> 1, y >> 1, seed) < .5) continue
      let l = -.45 * nx - .62 * ny + .5 * Math.sqrt(1 - best), top = 0
      for (const [tx, ty, q] of near.get(Math.floor(x / 8) + ',' + Math.floor(y / 8)) || []) { const u = (x - tx) / q, w = (y - ty) / q, d = u * u + w * w; if (d < 1) top = Math.max(top, (-.5 * u - .7 * w + .4) * (1 - d * .4)) }
      l = l * (1 - grain * .5) + top * grain
      this.set(x, y, R[clamp(Math.floor(l * 4.4 + 1.55 + (bayer(x & 1023, y & 1023) - .5) * .5), 1, 5)])
    }
  }
  // Outline around the body, in a darkened neighbouring colour.
  edge(k = .38) {
    const add = []
    for (let y = 0; y < this.h; y++) for (let x = 0; x < this.w; x++) {
      const n = y * this.w + x
      if (this.body[n]) continue
      for (const [i, j] of [[0, 1], [-1, 0], [1, 0], [0, -1]]) {
        const a = x + i, b = y + j, m = b * this.w + a
        if (a >= 0 && b >= 0 && a < this.w && b < this.h && this.body[m]) { add.push([n, m]); break }
      }
    }
    for (const [n, m] of add) { const o = n * 4, q = m * 4; this.data[o] = this.data[q] * k + 12; this.data[o + 1] = this.data[q + 1] * k + 8; this.data[o + 2] = this.data[q + 2] * k + 20; this.data[o + 3] = 255 }
    for (const [n] of add) this.body[n] = 1
    return this
  }
  shadow(cx, cy, rx, ry) {
    const c = parseHex('#1b2a2c')
    for (let y = -Math.ceil(ry); y <= ry; y++) for (let x = -Math.ceil(rx); x <= rx; x++) {
      const e = (x / rx) ** 2 + (y / ry) ** 2
      if (e <= 1 && !(e > .66 && bayer((x + 512) & 1023, (y + 512) & 1023) > .5)) this.set(cx + x, cy + y, c, 88, true)
    }
    return this
  }
}

// ---- Shared pieces ----
export function trunkCurve(p, x0, dx, h, w) {
  for (let y = 0; y <= h; y++) {
    const k = y / h, x = x0 + dx * k * k, q = w * (1 - k * .35) + (y < 3 ? 2 - y * .7 : 0)
    for (let i = -q / 2; i <= q / 2; i++) p.set(x + i, -y, K(TAN)[clamp((i < -q * .15 ? 4 : i < q * .2 ? 3 : 2) - (y % 5 === 0 ? 1 : 0), 1, 5)])
  }
}
export function palmTop(p, cx, cy, seed) {
  const fr = [[-1, .1], [1, .05], [-.82, -.7], [.8, -.72], [-.35, -1], [.3, -1.05], [-.65, .55], [.7, .5]]
  fr.forEach(([ax, ay], n) => {
    const len = 23 + hash3(n, seed, 3) * 6
    for (let i = 0; i <= len; i++) {
      const k = i / len, x = cx + ax * i, y = cy + ay * i * .62 + 15 * k * k, q = 1 + 4.6 * Math.sin(Math.PI * Math.min(1, k * .85 + .12))
      for (let j = -q * .4; j <= q; j++) if (!(j > q * .45 && (i + n) % 3 === 0)) p.set(x, y + j, K('#4f9a4c')[clamp(j < 0 ? 4 : j < 1 ? 5 - (ay > .3 ? 1 : 0) : j < q * .6 ? 3 : 2, 1, 5) - (ay > .3 ? 1 : 0)])
    }
  })
  p.ball(cx - 3, cy + 3, 3, 3, DARK); p.ball(cx + 3, cy + 4, 3, 3, DARK)
}
export function rock(p, cx, cy, rx, ry, hex, seed = 1, noise = .7) {
  const R = K(hex)
  for (let y = -ry; y <= ry * .55; y++) for (let x = -rx; x <= rx; x++) {
    const wob = 1 + (hash3(Math.floor(Math.atan2(y, x) * 3), seed, 2) - .5) * .22, u = x / (rx * wob), w = y / (ry * wob), d = u * u + w * w
    if (d > 1) continue
    const face = u < -.15 ? (w < -.25 ? 5 : 4) : w < -.45 ? 4 : u > .45 ? 1.4 : 2.6
    this_set(p, cx + x, cy + y, R, face + (hash3((cx + x) >> 2, (cy + y) >> 1, seed) - .5) * noise * 2 - (w > .35 ? .8 : 0))
  }
}
export const this_set = (p, x, y, R, l) => p.set(x, y, R[clamp(Math.round(l), 1, 5)])
export function crystalAt(p, x, y, w, h, lean, hex) {
  const R = K(hex, { light: .1, dark: .1 })
  for (let j = 0; j <= h; j++) {
    const k = j / h, q = j > h - w ? (h - j) : w, cx = x + lean * k
    for (let i = -q; i <= q; i++) p.set(cx + i, y - j, R[clamp(i < -q * .35 ? 5 : i < q * .25 ? 3 : i < q * .7 ? 2 : 1, 0, 5) - (j < 3 ? 1 : 0)])
    if (q > 2) p.set(cx - q * .35, y - j, [255, 250, 255])
  }
}
export function apples(p, x, y, n, spread, seed = 1) { for (let i = 0; i < n; i++) p.ball(x + (i % Math.ceil(n / 2) - (Math.ceil(n / 2) - 1) / 2) * spread + (i >= n / 2 ? 2 : 0), y - (i >= n / 2 ? 3 : 0), 3, 3, hash3(i, seed, 1) < .25 ? GOLD : RED) }
export { bayer, hash3, rng, ramp, parseHex }
