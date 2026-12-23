// A small painter for the pixel art of the Maple Bridge minigames: shapes shaded in the fixed tone
// steps of palette.js with the light from the upper left, and a dark outline as on the characters.
// Everything is painted once, in a worker if there is one, and then only copied (stamp).
import { ramp as steps, parseHex } from './palette.js'

export const OUTLINE = '#2c2233'
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
export const noise = (x, y) => { const v = Math.sin(x * 127.1 + y * 311.7) * 43758.5; return v - Math.floor(v) }
const parsed = new Map(), ramps = new Map()
const rgb = c => { if (typeof c !== 'string') return c; let v = parsed.get(c); if (!v) parsed.set(c, v = parseHex(c)); return v }
// Six tones around a base colour, 0 darkest to 5 lightest; the base is tone 3.
export const tones = (hex, o) => { const key = hex + JSON.stringify(o || 0); let v = ramps.get(key); if (!v) ramps.set(key, v = steps(hex, o).map(rgb)); return v }
// Light from the upper left, slightly towards the viewer.
const LX = -.5, LY = -.64, LZ = .58
const lit = (nx, ny, nz) => nx * LX + ny * LY + nz * LZ
const toneOf = (r, light, shift = 0) => r[clamp(Math.floor(1.25 + light * 4.1 + shift), 0, 5)]

export class Pixels {
  constructor(w, h) { this.w = w; this.h = h; this.data = new Uint8ClampedArray(w * h * 4) }
  put(x, y, color, alpha = 1) {
    x = Math.floor(x); y = Math.floor(y)
    if (x < 0 || y < 0 || x >= this.w || y >= this.h || !color) return
    const c = typeof color === 'string' ? rgb(color) : color, n = (y * this.w + x) * 4, d = this.data
    if (alpha === 1) { d[n] = c[0]; d[n + 1] = c[1]; d[n + 2] = c[2]; d[n + 3] = 255; return }
    const under = d[n + 3] / 255, a = alpha + under * (1 - alpha)
    if (!a) return
    for (let k = 0; k < 3; k++) d[n + k] = (c[k] * alpha + d[n + k] * under * (1 - alpha)) / a
    d[n + 3] = a * 255
  }
  clear(x, y) { x = Math.floor(x); y = Math.floor(y); if (x >= 0 && y >= 0 && x < this.w && y < this.h) this.data[(y * this.w + x) * 4 + 3] = 0 }
  solid(x, y) { return x >= 0 && y >= 0 && x < this.w && y < this.h && this.data[(y * this.w + x) * 4 + 3] > 0 }
  // Calls fn for each pixel of a box with the pixel's centre; the colour it returns is painted.
  fill(x0, y0, x1, y1, fn, alpha = 1) {
    for (let y = Math.max(0, Math.floor(y0)); y < Math.min(this.h, Math.ceil(y1)); y++)
      for (let x = Math.max(0, Math.floor(x0)); x < Math.min(this.w, Math.ceil(x1)); x++) {
        const c = fn(x + .5, y + .5)
        if (c) this.put(x, y, c, alpha)
      }
    return this
  }
  rect(x, y, w, h, color, alpha = 1) { return this.fill(x, y, x + w, y + h, () => color, alpha) }
  // A rounded body. `paint` may replace the tone: (tone colour, nx, ny, x, y) => colour.
  ball(cx, cy, rx, ry, r, { shift = 0, paint, alpha = 1 } = {}) {
    return this.fill(cx - rx, cy - ry, cx + rx, cy + ry, (x, y) => {
      const nx = (x - cx) / rx, ny = (y - cy) / ry, q = nx * nx + ny * ny
      if (q > 1) return null
      const c = toneOf(r, lit(nx, ny, Math.sqrt(1 - q)), shift)
      return paint ? paint(c, nx, ny, x, y) : c
    }, alpha)
  }
  disc(cx, cy, rx, ry, color, alpha = 1) {
    return this.fill(cx - rx, cy - ry, cx + rx, cy + ry, (x, y) => ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1 ? color : null, alpha)
  }
  // A round tube bent into an ellipse. half: 'back' or 'front' paints only that side.
  hoop(cx, cy, rx, ry, tube, r, { half, paint, shift = 0 } = {}) {
    return this.fill(cx - rx - tube, cy - ry - tube, cx + rx + tube, cy + ry + tube, (x, y) => {
      const dx = x - cx, dy = y - cy
      if (half === 'back' && dy >= 0 || half === 'front' && dy < 0) return null
      const q = Math.hypot(dx / rx, dy / ry) || 1e-6, gx = dx / rx / rx / q, gy = dy / ry / ry / q, g = Math.hypot(gx, gy), off = (q - 1) / g / tube
      if (Math.abs(off) > 1) return null
      const c = toneOf(r, lit(gx / g * off, gy / g * off, Math.sqrt(1 - off * off)), shift)
      return paint ? paint(c, Math.atan2(dy / ry, dx / rx), off, x, y) : c
    })
  }
  // A round bar from one point to another, optionally tapered.
  bar(x0, y0, x1, y1, r0, r, { end = r0, shift = 0, paint } = {}) {
    const dx = x1 - x0, dy = y1 - y0, l = Math.hypot(dx, dy) || 1, ux = dx / l, uy = dy / l, m = Math.max(r0, end)
    return this.fill(Math.min(x0, x1) - m, Math.min(y0, y1) - m, Math.max(x0, x1) + m, Math.max(y0, y1) + m, (x, y) => {
      const k = clamp(((x - x0) * ux + (y - y0) * uy) / l, 0, 1), ox = x - x0 - dx * k, oy = y - y0 - dy * k, w = r0 + (end - r0) * k, d = Math.hypot(ox, oy) / w
      if (d > 1) return null
      const c = toneOf(r, lit(ox / w, oy / w, Math.sqrt(1 - d * d)), shift)
      return paint ? paint(c, k, (ox * -uy + oy * ux) / w, x, y) : c
    })
  }
  // A flat face with a light upper left and a dark lower right edge.
  block(x, y, w, h, r, { tone = 3, edge = 1 } = {}) {
    return this.fill(x, y, x + w, y + h, (a, b) => b < y + edge || a < x + edge ? r[Math.min(5, tone + 1)] : b > y + h - edge || a > x + w - edge ? r[Math.max(0, tone - 1)] : r[tone])
  }
  polygon(points, color, alpha = 1) {
    const xs = points.map(p => p[0]), ys = points.map(p => p[1])
    return this.fill(Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys), (x, y) => {
      let inside = false
      for (let i = 0, j = points.length - 1; i < points.length; j = i++) {
        const [a, b] = points[i], [c, d] = points[j]
        if (b > y !== d > y && x < (c - a) * (y - b) / (d - b) + a) inside = !inside
      }
      return inside ? (typeof color === 'function' ? color(x, y) : color) : null
    }, alpha)
  }
  line(x0, y0, x1, y1, color, alpha = 1) {
    const n = Math.max(1, Math.ceil(Math.max(Math.abs(x1 - x0), Math.abs(y1 - y0))))
    let last = ''
    for (let k = 0; k <= n; k++) {
      const x = Math.floor(x0 + (x1 - x0) * k / n), y = Math.floor(y0 + (y1 - y0) * k / n)
      if (last !== (last = x + ',' + y)) this.put(x, y, color, alpha)
    }
    return this
  }
  // Boards with grain, a lit upper edge, a dark joint and staggered ends.
  boards(x, y, w, h, r, { size = 12, length = 74, upright = false, seed = 0, shift = 0 } = {}) {
    return this.fill(x, y, x + w, y + h, (a, b) => {
      const [u, v] = upright ? [b - y, a - x] : [a - x, b - y], row = Math.floor(v / size), at = v - row * size
      const run = u + noise(row, seed) * length, col = Math.floor(run / length), from = run - col * length
      if (at > size - 1 || from < 1) return r[0]
      const base = 3 + (noise(row + col * 7, seed + 3) > .62 ? -1 : 0) + shift
      const wave = Math.sin(at * 2.1 + Math.sin(run * .07 + row * 2) * 1.6 + row * 5)
      return r[clamp(at < 1 ? base + 1 : at > size - 2 ? base - 1 : wave > .86 ? base - 1 : wave < -.93 ? base + 1 : base, 0, 5)]
    })
  }
  // Hanging cloth with folds.
  cloth(x, y, w, h, r, { fold = 17, hem, shift = 0 } = {}) {
    return this.fill(x, y, x + w, y + h, (a, b) => {
      const u = (a - x) / fold * Math.PI * 2 + Math.sin((b - y) * .035 + (a - x) * .02) * .8, v = Math.sin(u) * .5 + Math.sin(u * 2 + 1) * .2
      if (hem && b > y + h - 5) return hem[clamp(Math.floor(3 + v * 3 - (b > y + h - 1 ? 2 : 0)), 0, 5)]
      return r[clamp(Math.floor(2.7 + v * 3 + shift - (b < y + 10 ? 1 : 0)), 0, 5)]
    })
  }
  // A crown of leaves: clumps lit as one round body.
  foliage(cx, cy, rx, ry, r, seed = 0) {
    const n = Math.round(rx * ry / 7), clumps = []
    for (let k = 0; k < n; k++) {
      const a = noise(k, seed) * 6.283, q = Math.sqrt(noise(k, seed + 1)) * .92
      clumps.push([Math.cos(a) * q, Math.sin(a) * q, noise(k, seed + 2)])
    }
    clumps.sort((a, b) => a[1] - b[1])
    for (const [u, v, m] of clumps) {
      const light = lit(u, v, Math.sqrt(Math.max(0, 1 - u * u - v * v))), s = 2.4 + m * 2.2
      this.ball(cx + u * rx, cy + v * ry, s + .8, s, r, { shift: light * 2.4 - 1.7 + (m - .5) * .8 })
    }
    return this
  }
  // Dark line around everything painted so far.
  outline(color = OUTLINE) {
    const edge = []
    for (let y = 0; y < this.h; y++) for (let x = 0; x < this.w; x++)
      if (!this.solid(x, y) && (this.solid(x - 1, y) || this.solid(x + 1, y) || this.solid(x, y - 1) || this.solid(x, y + 1))) edge.push([x, y])
    for (const [x, y] of edge) this.put(x, y, color)
    return this
  }
  // Multiplies everything with a colour, for dusk and night.
  tint(color, k = 1) {
    const c = rgb(color), d = this.data
    for (let n = 0; n < d.length; n += 4) for (let m = 0; m < 3; m++) d[n + m] *= 1 - k + k * c[m] / 255
    return this
  }
  // The shape of what is painted, in one colour.
  shadow(color = '#0d2c40') {
    const out = new Pixels(this.w, this.h)
    for (let y = 0; y < this.h; y++) for (let x = 0; x < this.w; x++) if (this.solid(x, y)) out.put(x, y, color)
    return out.canvas()
  }
  canvas() {
    // The worker sends bare pixels; the page makes the canvas.
    if (typeof document === 'undefined') return { data: this.data, width: this.w, height: this.h }
    const c = document.createElement('canvas')
    c.width = this.w; c.height = this.h
    c.getContext('2d').putImageData(new ImageData(this.data, this.w, this.h), 0, 0)
    return c
  }
}

// Sprites by name, painted on first use. make returns Pixels or a canvas; ox, oy is the origin.
const sheet = new Map()
export function sprite(key, w, h, ox, oy, make) {
  let s = sheet.get(key)
  if (!s) {
    const p = new Pixels(w, h), out = make(p) || p
    sheet.set(key, s = { key, image: out instanceof Pixels ? out.canvas() : out, ox, oy })
  }
  return s
}
// Has the worker (town_painter.js) paint a list of [module, name, ...arguments]. Resolves when they
// are in the sheet; without a worker at once, and each is then painted on first use.
let painter, asked = 0
const waiting = new Map()
export function prepare(list) {
  if (painter === undefined) {
    const without = () => { painter = null; waiting.forEach(done => done()); waiting.clear() }
    try {
      painter = new Worker(new URL('./town_painter.js', import.meta.url), { type: 'module' })
      painter.onerror = without
      painter.onmessage = ({ data: { id, sprites } }) => {
        for (const { key, data, w, h, ox, oy } of sprites) if (!sheet.has(key)) {
          const p = new Pixels(0, 0); p.w = w; p.h = h; p.data = data
          sheet.set(key, { key, image: p.canvas(), ox, oy })
        }
        waiting.get(id)?.(); waiting.delete(id)
      }
    } catch { without() }
  }
  if (!painter) return Promise.resolve()
  return new Promise(done => { waiting.set(++asked, done); painter.postMessage({ id: asked, list }) })
}
// Copies a sprite with its origin at x, y, on whole units so that its pixels stay even.
export function stamp(g, s, x, y, k = 1, flip = false) {
  const w = s.image.width, h = s.image.height
  if (flip) { g.save(); g.translate(Math.round(x), Math.round(y)); g.scale(-1, 1); g.drawImage(s.image, -s.ox * k, -s.oy * k, w * k, h * k); g.restore() }
  else g.drawImage(s.image, Math.round(x - s.ox * k), Math.round(y - s.oy * k), Math.round(w * k), Math.round(h * k))
}
// Soft light, for lamps and spotlights.
export function glow(key, w, h, paint) {
  let s = sheet.get(key)
  if (!s) {
    const c = document.createElement('canvas'); c.width = w; c.height = h
    paint(c.getContext('2d'), w, h)
    sheet.set(key, s = { image: c, ox: w / 2, oy: h / 2 })
  }
  return s
}
