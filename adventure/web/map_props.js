// Pixel art for field details (coordinates in map_detail.py, placement and motion in
// map_detail.js). Pure functions returning RGBA buffers, usable in node. Same technique as
// flora.js: six-step ramps, light from the upper left, 4x4 ordered dithering, a dark one-pixel
// outline, an elliptic shadow. The origin is the ground point and up is negative; for objects wider
// than two tiles it is the middle of the bottom left tile.
import { ramp, parseHex } from './palette.js'
import { bayer, hash3, rng } from './terrain.js'

const memo = new Map()
const K = (hex, o) => { const k = hex + (o ? JSON.stringify(o) : ''); if (!memo.has(k)) memo.set(k, ramp(hex, o)); return memo.get(k) }
const WOOD = '#b07a48', DARK = '#7d5238', GREY = '#a7a094', STONE = '#8f8a86', CREAM = '#f1e2c2', RED = '#d2483f', BLUE = '#3f86bd', GOLD = '#edb83c',
  STRAW = '#e0b74e', LEAF = '#5f9e47', MAPLE = '#d8662c', IRON = '#6d7480', BLEACH = '#cdb795', TAN = '#c79a5c'
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))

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
function trunkCurve(p, x0, dx, h, w) {
  for (let y = 0; y <= h; y++) {
    const k = y / h, x = x0 + dx * k * k, q = w * (1 - k * .35) + (y < 3 ? 2 - y * .7 : 0)
    for (let i = -q / 2; i <= q / 2; i++) p.set(x + i, -y, K(TAN)[clamp((i < -q * .15 ? 4 : i < q * .2 ? 3 : 2) - (y % 5 === 0 ? 1 : 0), 1, 5)])
  }
}
function palmTop(p, cx, cy, seed) {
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
function rock(p, cx, cy, rx, ry, hex, seed = 1, noise = .7) {
  const R = K(hex)
  for (let y = -ry; y <= ry * .55; y++) for (let x = -rx; x <= rx; x++) {
    const wob = 1 + (hash3(Math.floor(Math.atan2(y, x) * 3), seed, 2) - .5) * .22, u = x / (rx * wob), w = y / (ry * wob), d = u * u + w * w
    if (d > 1) continue
    const face = u < -.15 ? (w < -.25 ? 5 : 4) : w < -.45 ? 4 : u > .45 ? 1.4 : 2.6
    this_set(p, cx + x, cy + y, R, face + (hash3((cx + x) >> 2, (cy + y) >> 1, seed) - .5) * noise * 2 - (w > .35 ? .8 : 0))
  }
}
const this_set = (p, x, y, R, l) => p.set(x, y, R[clamp(Math.round(l), 1, 5)])
function crystalAt(p, x, y, w, h, lean, hex) {
  const R = K(hex, { light: .1, dark: .1 })
  for (let j = 0; j <= h; j++) {
    const k = j / h, q = j > h - w ? (h - j) : w, cx = x + lean * k
    for (let i = -q; i <= q; i++) p.set(cx + i, y - j, R[clamp(i < -q * .35 ? 5 : i < q * .25 ? 3 : i < q * .7 ? 2 : 1, 0, 5) - (j < 3 ? 1 : 0)])
    if (q > 2) p.set(cx - q * .35, y - j, [255, 250, 255])
  }
}
function apples(p, x, y, n, spread, seed = 1) { for (let i = 0; i < n; i++) p.ball(x + (i % Math.ceil(n / 2) - (Math.ceil(n / 2) - 1) / 2) * spread + (i >= n / 2 ? 2 : 0), y - (i >= n / 2 ? 3 : 0), 3, 3, hash3(i, seed, 1) < .25 ? GOLD : RED) }

const HUTS = [RED, BLUE, GOLD], SHADE = [['#e4574a', CREAM], [BLUE, CREAM], ['#f2bf45', '#f7f0e0'], ['#4faf8f', CREAM]]
const CHIMES = ['#f08ab8', '#f2b45c', '#9fe07a', '#6fd0ee', '#b99af5']
const TULIP = ['#e8484a', '#f7c945', '#f08fb4', '#f6f0ea', '#9b6bd0']

// Each kind: [width, height, origin x, origin y, paint]. v is a variant or a progress.
const MAKE = {
  palm: [84, 88, 42, 80, (p, v) => { const dx = [9, -8, 5][v % 3], h = [46, 52, 40][v % 3]; trunkCurve(p, 0, dx, h, 6); palmTop(p, dx, -h, v); p.edge().shadow(3, 0, 17, 5) }],
  hut: [60, 82, 18, 76, (p, v) => {
    const c = HUTS[v % 3]
    for (let i = 0; i < 44; i++) p.fill(-10 + i, -34, 1, 34, i % 11 < 6 ? c : CREAM, i < 4 ? 4 : i > 38 ? 2 : 3)
    p.fill(-10, -3, 44, 3, DARK, 2)
    p.poly([[-15, -33], [12, -57], [39, -33]], CREAM, (x, y) => (x < 12 ? 4 : 2)); p.poly([[-9, -34], [12, -52], [33, -34]], c, x => x < 12 ? 4 : 3)
    p.ball(12, -41, 4, 4, '#8fd0e6'); p.fill(4, -25, 16, 25, CREAM, 2); p.fill(6, -23, 12, 23, c, 2); p.fill(6, -23, 12, 1, c, 1); p.fill(15, -12, 2, 2, GOLD, 5)
    for (let i = 0; i < 4; i++) p.fill(8, -20 + i * 3, 8, 1, c, 4)
    p.edge().shadow(12, 0, 27, 6)
  }],
  umbrella: [64, 64, 32, 58, (p, v) => {
    const [a, b] = SHADE[v % 4]
    p.post(-1, -38, 3, 38, CREAM, 0)
    for (let y = -20; y <= 0; y++) for (let x = -27; x <= 27; x++) {
      const e = (x / 27) ** 2 + (y / 19) ** 2, fold = Math.abs(((x + 27) % 11) - 5.5)
      if (e > 1 || y > -2 + fold * .35) continue
      const sect = Math.floor((x / Math.max(4, Math.sqrt(1 - Math.min(.98, (y / 20) ** 2)) * 27) + 1) * 3.5)
      p.set(x, y - 34, K(sect % 2 ? b : a)[clamp(Math.round(4.2 - (x + 27) / 20 - y / -60), 1, 5)])
    }
    p.ball(0, -54, 2, 2, GOLD); p.edge().shadow(4, 1, 22, 7)
  }],
  loungers: [62, 34, 18, 28, p => {
    for (const x of [0, 24]) {
      p.poly([[x - 9, -5], [x + 9, -5], [x + 7, -22], [x - 7, -22]], CREAM, (a, y) => y < -17 ? 5 : 4)
      for (let i = 0; i < 3; i++) p.fill(x - 8, -8 - i * 5, 16, 2, x ? '#4faf8f' : BLUE, 3)
      p.fill(x - 5, -21, 11, 4, '#fdf6e4', 4); p.post(x - 10, -8, 2, 8, WOOD); p.post(x + 9, -8, 2, 8, WOOD); p.plank(x - 10, -5, 21, 2, WOOD)
    }
    p.edge().shadow(12, 0, 25, 5)
  }],
  cooler: [28, 26, 14, 22, p => { p.fill(-9, -11, 18, 11, RED, 3); p.fill(-9, -11, 4, 11, RED, 4); p.fill(6, -11, 3, 11, RED, 2); p.fill(-10, -15, 20, 5, CREAM, 4); p.fill(-10, -11, 20, 1, CREAM, 2); p.fill(-3, -8, 6, 3, CREAM, 4); p.ball(12, -2, 3, 3, '#4faf8f'); p.edge().shadow(1, 0, 13, 4) }],
  // Sandcastle; v is the number of layers built.
  castle: [60, 62, 30, 54, (p, v) => {
    const S = '#dcb06c'
    p.ball(0, -2, 20, 7, S, { noise: .4 })
    if (v < 1) { p.post(12, -13, 2, 13, WOOD); p.fill(10, -8, 6, 6, BLUE, 3); p.ball(-10, -6, 5, 5, RED); p.fill(-15, -11, 10, 3, RED, 4) }
    if (v >= 1) { p.ball(0, -7, 17, 6, S, { noise: .4 }) }
    if (v >= 2) { p.post(-17, -17, 34, 12, S, .3); for (let i = 0; i < 6; i++) p.fill(-17 + i * 6, -20, 4, 3, S, i < 3 ? 4 : 3); p.fill(-4, -12, 8, 8, S, 0); p.ball(0, -12, 4, 3, S, { flat: 1, lo: 0 }) }
    if (v >= 3) { p.post(-20, -28, 9, 23, S, .3); for (let i = 0; i < 3; i++) p.fill(-20 + i * 3, -31, 2, 3, S, 4) }
    if (v >= 4) { p.post(11, -28, 9, 23, S, .3); for (let i = 0; i < 3; i++) p.fill(11 + i * 3, -31, 2, 3, S, 3); p.fill(15, -42, 1, 12, DARK, 2); p.fill(16, -42, 8, 4, LEAF, 3) }
    if (v >= 5) { p.post(-6, -34, 12, 17, S, .3); p.poly([[-8, -34], [0, -46], [8, -34]], S, x => x < 0 ? 5 : 3); p.fill(-2, -29, 4, 5, S, 0); p.ball(-9, -1, 3, 3, '#f2a59a'); p.ball(9, -1, 3, 3, '#f2a59a') }
    p.edge().shadow(1, 1, 24, 6)
  }],
  lookout: [80, 94, 40, 88, p => {
    p.line(-13, 0, -9, -46, WOOD, 2, 3); p.line(13, 0, 9, -46, WOOD, 2, 3); p.line(-11, -14, 10, -30, WOOD, 1, 2)
    for (let i = 0; i < 6; i++) p.plank(-6, -6 - i * 7, 12, 2, CREAM, 3)
    p.line(-6, 0, -6, -44, CREAM, 3, 2); p.line(6, 0, 6, -44, CREAM, 2, 2)
    p.line(-9, -34, -22, -45, WOOD, 3, 2); p.line(9, -34, 22, -45, WOOD, 2, 2) // braces: the bench seats two
    p.plank(-26, -48, 52, 5, CREAM); p.fill(-25, -62, 2, 15, CREAM, 3); p.fill(24, -62, 2, 15, CREAM, 2); p.plank(-24, -58, 48, 3, RED); p.line(-25, -62, -25, -78, WOOD, 3, 2); p.line(25, -62, 25, -78, WOOD, 2, 2)
    p.poly([[-32, -76], [-25, -85], [25, -85], [32, -76]], RED, x => x < 0 ? 4 : 3); for (let i = 0; i < 6; i++) p.fill(-23 + i * 9, -84, 4, 8, CREAM, 4)
    p.edge().shadow(2, 0, 18, 5)
  }],
  clam: [74, 58, 25, 50, p => {
    const S = '#e7b9a6'
    p.ball(12, -4, 28, 9, S, { noise: .2 })
    for (let y = -40; y <= -8; y++) for (let x = -18; x <= 42; x++) { const u = (x - 12) / 30, w = (y + 8) / 32; if (u * u + w * w > 1 - .06 * Math.abs(Math.sin(u * 14))) continue; const rib = Math.abs(((Math.atan2(-w, u) * 5.2) % 1)); this_set(p, x, y, K(S), 3.6 - u * 1.2 + (rib < .3 ? -1.2 : .5)) }
    p.ball(12, -11, 24, 6, '#f7e6df', { flat: .4 }); p.ball(12, -15, 7, 7, '#fbf6ff', { lo: 3 }); p.edge().shadow(13, 1, 33, 7)
  }],
  driftseat: [72, 34, 22, 28, p => { p.post(-1, -5, 5, 5, BLEACH); p.post(26, -5, 5, 5, BLEACH); for (let j = 0; j < 9; j++) p.fill(-18 + (j < 2 ? 2 : 0), -14 + j, 60 - (j > 6 ? 3 : 0), 1, BLEACH, j < 2 ? 5 : j < 5 ? 4 : j < 7 ? 3 : 2); p.line(-10, -11, 34, -9, BLEACH, 2); p.line(34, -13, 43, -22, BLEACH, 3, 3); p.ball(-17, -10, 4, 5, BLEACH, { flat: .6 }); p.edge().shadow(12, 0, 32, 5) }],
  hammock: [156, 84, 42, 76, p => {
    trunkCurve(p, 0, -8, 46, 6); trunkCurve(p, 72, 9, 48, 6); palmTop(p, -8, -46, 1); palmTop(p, 81, -48, 4)
    for (let x = 3; x <= 69; x++) { const k = (x - 36) / 33, sag = -22 + 13 * (1 - k * k); const deep = Math.abs(k) > .75 ? 1 : 7 * (1 - k * k) + 2; for (let j = 0; j < deep; j++) p.set(x, sag - j + 1, K(Math.floor(x / 5) % 2 ? RED : CREAM)[j < 2 ? 2 : j > deep - 2 ? 5 : 3]) }
    p.edge().shadow(1, 0, 13, 4).shadow(74, 0, 13, 4).shadow(36, 1, 26, 4)
  }],
  // ---- Windmill meadow ----
  oak: [228, 190, 102, 182, p => {
    for (let y = 0; y <= 74; y++) { const f = y < 12 ? (12 - y) * 1.1 : y > 52 ? (y - 52) * .55 : 0, a = -2 - f, b = 26 + f; for (let x = a; x <= b; x++) { const u = (x - a) / (b - a); this_set(p, x, -y, K(DARK), (u < .25 ? 4.3 : u < .6 ? 3.2 : 1.9) - (hash3(Math.round(x), y >> 2, 4) < .28 ? 1 : 0)) } }
    p.line(4, -56, -62, -76, DARK, 2, 5); p.line(20, -56, 74, -78, DARK, 1, 5); p.ball(12, -30, 4, 5, DARK, { flat: 1, lo: 0 })
    p.leaves([[12, -118, 46], [-34, -104, 36], [58, -106, 36], [-60, -88, 24], [84, -90, 24], [-8, -144, 30], [36, -142, 28], [12, -88, 30]], '#5d9a45', 11)
    p.edge().shadow(14, 0, 62, 13)
  }],
  windsock: [20, 92, 10, 86, p => { p.post(-2, -80, 4, 80, CREAM, .05); for (let i = 0; i < 4; i++) p.fill(-2, -70 + i * 22, 4, 7, RED, 3); p.ball(0, -82, 3, 3, GOLD); rock(p, 0, -1, 8, 5, STONE); p.edge().shadow(1, 1, 10, 3) }],
  hayroll: [64, 48, 20, 42, p => {
    for (let y = -30; y <= 0; y++) for (let x = -12; x <= 32; x++) { const w = (y + 15) / 15.5; if (w * w > 1) continue; if (x < 0 && (x / 12) ** 2 + w * w > 1) continue; if (x > 24 && ((x - 24) / 8) ** 2 + w * w > 1) continue; this_set(p, x, y, K(STRAW), 3.6 - w * 1.9 + (hash3(x >> 2, y, 6) - .5) * 1.6) }
    for (let a = 0; a < 26; a += .12) p.set(23 + Math.cos(a) * a * .27, -15 + Math.sin(a) * a * .56, K(STRAW)[1])
    p.edge().shadow(12, 1, 28, 6)
  }],
  haystack: [76, 66, 26, 58, p => {
    for (let y = -46; y <= 0; y++) for (let x = -18; x <= 42; x++) { const u = (x - 12) / (30 - Math.max(0, -y - 14) * .55), w = y / 47; if (u * u + w * w > 1) continue; const s = hash3((x + (y >> 2)) >> 1, y >> 2, 8); this_set(p, x, y, K(STRAW), 3.7 - u * 1.3 + w * -.5 + (s - .5) * 2.2) }
    p.ball(11, -27, 19, 6, STRAW, { flat: .7 }); p.line(38, 0, 46, -44, WOOD, 3, 2); for (const d of [-4, 0, 4]) p.line(46 + d, -44, 47 + d, -54, IRON, 3); p.edge().shadow(13, 1, 34, 8)
  }],
  picnic: [80, 44, 28, 36, p => {
    p.poly([[-24, 0], [-18, -30], [44, -30], [50, 0]], CREAM, (x, y) => 4); for (let y = -30; y < 0; y++) for (let x = -24; x < 50; x++) { const k = (y + 30) / 30, u = (x - 13) / (31 + 6 * k); if (Math.abs(u) > 1) continue; const a = Math.floor((u + 1) * 5) % 2, b = Math.floor((y + 30) / 5) % 2; if (a || b) p.set(x, y, K(RED)[a && b ? 3 : 5]) }
    p.fill(6, -24, 14, 9, TAN, 3); p.fill(6, -24, 14, 2, TAN, 5); p.fill(5, -26, 16, 2, TAN, 4); p.line(8, -26, 13, -32, TAN, 2); p.line(13, -32, 18, -26, TAN, 2); p.ball(27, -12, 3, 3, RED); p.fill(-6, -13, 8, 4, '#f7e2a8', 4); p.fill(-6, -11, 8, 1, LEAF, 3); p.edge(.55)
  }],
  // Pinwheel: v = colour * 4 + frame.
  pinwheel: [26, 40, 13, 36, (p, v) => {
    const c = [RED, BLUE, GOLD, '#4faf8f'][v >> 2], a = (v % 4) * Math.PI / 8
    p.post(-1, -22, 2, 22, CREAM, 0)
    for (let n = 0; n < 4; n++) { const b = a + n * Math.PI / 2, q = (r, o) => [Math.cos(b + o) * r, -24 + Math.sin(b + o) * r]; p.poly([[0, -24], q(10, 0), q(8, .75)], n % 2 ? CREAM : c, n < 2 ? 4 : 3) }
    p.ball(0, -24, 1.6, 1.6, GOLD); p.edge().shadow(1, 0, 5, 2)
  }],
  // ---- Orchard slope ----
  ladder: [36, 62, 18, 56, p => { p.line(-8, 0, -4, -50, WOOD, 4, 2); p.line(9, 0, 5, -50, WOOD, 2, 2); for (let i = 0; i < 7; i++) p.plank(-7 + i * .5, -5 - i * 7, 15 - i, 2, WOOD, 4); p.edge().shadow(1, 0, 11, 3) }],
  basket: [30, 28, 15, 23, p => { p.ball(0, -6, 10, 7, TAN, { noise: .5 }); for (let i = -9; i < 9; i += 3) p.line(i, -8, i + 1, -1, TAN, 1); apples(p, 0, -11, 7, 5); p.plank(-10, -9, 20, 2, TAN, 4); p.edge().shadow(1, 0, 12, 4) }],
  stall: [92, 78, 22, 70, p => {
    p.post(-13, -50, 3, 50, WOOD); p.post(58, -50, 3, 50, WOOD); p.plank(-14, -22, 76, 4, WOOD, 4); for (let i = 0; i < 9; i++) p.fill(-13 + i * 8, -18, 7, 17, WOOD, i % 2 ? 3 : 2)
    for (let i = 0; i < 3; i++) { p.fill(-10 + i * 24, -29, 21, 8, TAN, 3); p.fill(-10 + i * 24, -29, 21, 1, TAN, 5); apples(p, 1 + i * 24, -31, 6, 6, i + 2) }
    for (let i = 0; i < 10; i++) { const x = -17 + i * 8.2; p.poly([[x, -48], [x + 3, -62], [x + 9.5, -62], [x + 8.2, -48]], i % 2 ? CREAM : LEAF, (a, y) => y < -58 ? 5 : 3); p.ball(x + 4, -48, 4, 3, i % 2 ? CREAM : LEAF) }
    p.fill(14, -16, 20, 11, CREAM, 4); p.ball(20, -11, 2, 2, RED); p.fill(24, -13, 7, 1, DARK, 1); p.fill(24, -10, 7, 1, DARK, 1); p.edge().shadow(24, 1, 42, 6)
  }],
  scarecrow: [52, 66, 26, 60, p => {
    p.post(-2, -44, 4, 44, WOOD); p.line(-19, -30, 19, -32, WOOD, 3, 3); p.poly([[-10, -33], [10, -33], [13, -10], [-13, -10]], BLUE, x => x < -2 ? 4 : 2); p.poly([[-20, -34], [-9, -34], [-9, -26], [-20, -27]], BLUE, 3); p.poly([[9, -35], [20, -36], [20, -29], [9, -27]], BLUE, 2)
    for (let i = 0; i < 6; i++) { p.line(-13 + i * 5, -10, -14 + i * 5.5, -5, STRAW, i % 2 ? 4 : 2); } for (let i = 0; i < 3; i++) { p.line(-20, -31, -25, -34 + i * 4, STRAW, 4); p.line(20, -33, 24, -36 + i * 4, STRAW, 3) }
    p.fill(-4, -24, 5, 5, RED, 3); p.ball(0, -40, 7, 7, CREAM); p.fill(-3, -41, 2, 2, DARK, 0); p.fill(2, -41, 2, 2, DARK, 0); p.fill(-2, -37, 5, 1, DARK, 1); p.ball(0, -45, 12, 3, STRAW); p.ball(0, -48, 6, 5, STRAW); p.fill(-6, -47, 12, 2, RED, 3); p.edge().shadow(1, 0, 11, 3)
  }],
  pumpkin: [36, 32, 18, 26, (p, v) => { const r = [12, 10, 8][v % 3]; for (const [d, w] of [[-r * .55, .6], [r * .55, .6], [0, .62]]) p.ball(d, -r * .7, r * w, r * .8, '#e58a2e'); p.line(-r * .32, -r * 1.3, -r * .36, -2, '#e58a2e', 1); p.line(r * .32, -r * 1.3, r * .36, -2, '#e58a2e', 1); p.fill(-1, -r * 1.75, 3, 5, LEAF, 2); p.line(3, -r * 1.5, r, -r * 1.2, LEAF, 3, 2); p.edge().shadow(1, 0, r + 3, 4) }],
  tub: [72, 44, 24, 36, p => { p.post(-16, -18, 56, 18, WOOD, .1); for (let i = 0; i < 9; i++) p.line(-15 + i * 6.6, -16, -14 + i * 6.4, -1, WOOD, 1); p.fill(-16, -14, 56, 2, IRON, 3); p.fill(-15, -5, 54, 2, IRON, 2); p.ball(12, -19, 28, 8, WOOD, { flat: .5 }); p.ball(12, -18, 25, 6, '#a8324a', { flat: .5 }); for (let i = 0; i < 7; i++) p.ball(-6 + i * 6, -18 + (i % 3) * 2 - 2, 2, 2, RED); p.edge().shadow(12, 1, 32, 6) }],
  // The front of the tub, covering the legs of whoever treads the fruit.
  tubfront: [72, 44, 24, 36, p => { p.post(-16, -14, 56, 14, WOOD, .1); for (let x = -16; x < 40; x++) { const e = 1 - ((x - 12) / 28) ** 2; const y = -14 + Math.round(4 * Math.sqrt(Math.max(0, e))) - 3; for (let j = -16; j < y; j++) p.cut(x, j) } for (let i = 0; i < 9; i++) p.line(-15 + i * 6.6, -10, -14 + i * 6.4, -1, WOOD, 1); p.fill(-15, -5, 54, 2, IRON, 2); p.edge() }],
  barrels: [66, 54, 20, 48, p => { const b = (x, y) => { for (let j = 0; j < 20; j++) { const w = 9 + Math.sin(j / 19 * Math.PI) * 2; p.post(x - w, y - j, Math.round(w * 2), 1, WOOD, .1) } p.fill(x - 10, y - 5, 20, 2, IRON, 3); p.fill(x - 10, y - 15, 20, 2, IRON, 3); p.ball(x, y - 19, 9, 3, WOOD, { flat: .8 }) }; b(0, 0); b(24, 0); b(12, -20); p.fill(8, -31, 8, 5, CREAM, 4); p.ball(12, -29, 1.6, 1.6, RED); p.edge().shadow(12, 1, 27, 5) }],
  cart: [78, 50, 24, 42, p => { p.plank(-14, -20, 50, 11, WOOD); p.fill(-14, -15, 50, 1, WOOD, 1); apples(p, 4, -22, 8, 7, 2); apples(p, 24, -22, 6, 7, 3); p.line(36, -13, 50, -22, WOOD, 3, 3); for (const x of [0, 24]) { p.ball(x, -7, 8, 8, DARK, { flat: .6 }); p.ball(x, -7, 5, 5, TAN, { flat: .8 }); p.line(x - 6, -7, x + 6, -7, DARK, 1, 2); p.line(x, -13, x, -1, DARK, 1, 2); p.ball(x, -7, 2, 2, IRON) } p.edge().shadow(12, 1, 32, 5) }],
  hive: [32, 42, 16, 37, (p, v) => { const c = [CREAM, '#a8cfe0', '#f2d489'][v % 3]; p.post(-8, -5, 3, 5, WOOD); p.post(6, -5, 3, 5, WOOD); for (let i = 0; i < 3; i++) { p.fill(-9, -13 - i * 8, 18, 8, c, 3); p.fill(-9, -13 - i * 8, 5, 8, c, 4); p.fill(6, -13 - i * 8, 3, 8, c, 2); p.fill(-9, -6 - i * 8, 18, 1, c, 1) } p.plank(-11, -32, 22, 3, WOOD, 4); p.fill(-5, -7, 10, 2, DARK, 0); p.edge().shadow(1, 0, 12, 4) }],
  // ---- Rocky shore ----
  arch: [212, 152, 32, 142, p => {
    for (let y = -124; y <= 3; y++) for (let x = -16; x <= 160; x++) {
      const w = (hash3(x >> 3, y >> 3, 9) - .5) * 5, u = (x - 72 + w) / 88, k = (y - 2) / 124, inside = ((x - 72 + w) / (44 + (y + 40) * -.04)) ** 2 + (Math.min(0, y + 6) / 84) ** 2 < 1
      if (Math.abs(u) ** 2.6 + Math.abs(k) ** 2.6 > 1 || inside) continue
      const strata = Math.sin((y + x * .12 + hash3(x >> 4, 1, 2) * 5) * .42), lip = ((x - 72 + w) / 52) ** 2 + (Math.min(0, y + 6) / 92) ** 2 < 1
      this_set(p, x, y, K('#a08d78'), 3.1 - u * 1.1 - k * .9 + strata * .55 + (hash3(x >> 1, y >> 1, 3) - .5) * 1.3 - (lip ? 1.5 : 0) - (y > -5 ? .6 : 0))
    }
    p.leaves([[40, -121, 9], [54, -124, 11], [70, -124, 9], [104, -119, 8]], LEAF, 5); p.edge().shadow(10, 1, 34, 8).shadow(134, 1, 34, 8)
  }],
  // Cairn; v is the number of stones.
  cairn: [48, 62, 24, 56, (p, v) => { let y = 0; [[17, 8], [13, 7], [11, 6], [9, 5], [7, 5], [4, 4]].slice(0, Math.max(1, v)).forEach(([rx, ry], n) => { rock(p, [0, 1, -2, 1, 0, 0][n], y - ry * .5, rx, ry, n === 5 ? '#efe9dc' : ['#8f8a86', '#a69a88', '#7f858c'][n % 3], n + 3); y -= Math.round(ry * 1.35) }); if (v < 1) { rock(p, 14, 0, 5, 4, GREY, 9); rock(p, -15, 1, 4, 3, GREY, 7) } p.edge().shadow(1, 1, 20, 5) }],
  nets: [84, 58, 20, 50, p => { for (const x of [-12, 24, 60]) p.post(x - 1, -40, 3, 40, BLEACH); p.plank(-14, -41, 78, 3, BLEACH); const sag = x => -36 + 24 * (1 - (((x + 12) % 36 + 36) % 36 - 18) ** 2 / 500); for (let x = -10; x < 60; x++) for (let y = -38; y < sag(x) + 6; y++) if ((x + y) % 6 === 0 || ((x - y) % 6 + 6) % 6 === 0) p.set(x, y, K('#d8c79a')[y < -30 ? 4 : 2]); for (const x of [-4, 14, 34, 52]) p.ball(x, sag(x) + 6, 2.6, 2.6, x % 4 ? RED : GOLD); p.edge(.5).shadow(24, 1, 42, 4) }],
  boat: [92, 46, 22, 38, p => { for (let y = -24; y <= 0; y++) for (let x = -20; x <= 68; x++) { const u = (x - 24) / 44, top = -24 * Math.sqrt(Math.max(0, 1 - u ** 4)) + Math.abs(u) * 3; if (y < top || Math.abs(u) > 1) continue; const row = Math.floor((y - top) / 6); this_set(p, x, y, K(row === 3 ? CREAM : '#4b8a9a'), 4.2 - row * .75 - u * .6 - ((y - top) % 6 < 1 ? 1.2 : 0) + (hash3(x >> 2, y, 2) - .5)) } p.plank(-6, -26, 60, 3, WOOD); p.line(-2, 1, 52, -3, WOOD, 4, 2); p.edge().shadow(24, 1, 47, 6) }],
  crabpots: [36, 42, 18, 36, p => { const c = (x, y) => { p.fill(x - 9, y - 11, 18, 11, BLEACH, 1); for (let i = 0; i < 5; i++) p.fill(x - 9 + i * 4, y - 11, 2, 11, BLEACH, 4); p.plank(x - 10, y - 12, 20, 2, BLEACH, 4); p.plank(x - 10, y - 2, 20, 2, BLEACH, 3) }; c(0, 0); c(2, -12); p.ball(10, -2, 3, 3, RED); p.edge().shadow(1, 1, 14, 4) }],
  beacon: [44, 72, 22, 66, p => { rock(p, 0, -3, 15, 8, STONE, 4); p.post(-7, -32, 14, 27, GREY, .4); p.fill(-12, -35, 24, 4, GREY, 4); p.fill(-9, -49, 18, 14, GREY, 2); p.fill(-6, -47, 12, 11, '#5a4a3a', 0); p.fill(-1, -40, 3, 4, CREAM, 4); p.poly([[-15, -49], [0, -60], [15, -49]], GREY, x => x < 0 ? 5 : 2); p.ball(0, -61, 3, 3, GREY); p.fill(-6, -20, 4, 2, LEAF, 3); p.edge().shadow(2, 1, 18, 5) }],
  windpine: [92, 84, 30, 78, (p, v) => { for (let y = 0; y <= 46; y++) { const x = 26 * (y / 46) ** 1.7, q = 5 * (1 - y / 80); for (let i = -q; i <= q; i++) p.set(x + i, -y, K(DARK)[clamp((i < -1 ? 4 : i < 2 ? 3 : 2) - (hash3(i + 9, y >> 1, 2) < .3 ? 1 : 0), 1, 5)]) } p.line(12, -30, 0, -40, DARK, 2, 3); for (const [x, y, r] of [[34, -56, 13], [48, -50, 11], [22, -50, 9], [-2, -43, 8], [8, -46, 7], [44, -37, 8]].slice(0, v ? 6 : 5)) p.leaves([[x - r * .7, y, r * .62], [x, y - 2, r * .7], [x + r * .8, y + 1, r * .55]], '#4d7f5a', x + 60); p.edge().shadow(10, 1, 24, 5) }],
  sealrock: [120, 44, 60, 34, p => { rock(p, -16, -4, 32, 12, '#7d7a80', 5); rock(p, 26, -1, 24, 9, '#7d7a80', 8); p.edge(); for (let x = -56; x < 58; x++) if (hash3(x >> 2, 4, 4) < .7) p.set(x, 7 + Math.sin(x * .2) * 2, [230, 250, 252], 190, true) }],
  blowhole: [80, 44, 40, 34, p => { rock(p, -12, -4, 20, 13, '#7d7a80', 6); rock(p, 14, -3, 18, 11, '#7d7a80', 2); p.ball(0, -8, 6, 3, '#2b3540', { flat: 1, lo: 0 }); p.edge(); for (let x = -38; x < 38; x++) if (hash3(x >> 2, 7, 4) < .7) p.set(x, 7 + Math.sin(x * .24) * 2, [230, 250, 252], 190, true) }],
  // ---- Maple wood ----
  bigmaple: [236, 224, 106, 214, p => {
    for (let y = 0; y <= 88; y++) { const f = y < 12 ? (12 - y) * 1.2 : 0, a = -6 - f, b = 30 + f; for (let x = a; x <= b; x++) { const u = (x - a) / (b - a); this_set(p, x, -8 - y, K('#7a5a48'), (u < .25 ? 4.4 : u < .6 ? 3.2 : 1.8) - (hash3(Math.round(x), y >> 2, 4) < .28 ? 1 : 0)) } }
    p.line(4, -66, -56, -100, '#7a5a48', 2, 6); p.line(20, -66, 80, -102, '#7a5a48', 1, 6)
    p.leaves([[12, -152, 48], [-38, -132, 38], [62, -134, 38], [-66, -110, 24], [90, -112, 24], [-10, -178, 30], [38, -176, 28], [12, -118, 30]], MAPLE, 17)
    // a round bench about the roots
    for (let x = -26; x <= 50; x++) { const k = (x - 12) / 38, y = -13 + Math.round(9 * Math.sqrt(Math.max(0, 1 - k * k))); for (let j = 0; j < 5; j++) p.set(x, y + j - 2, K(WOOD)[j < 1 ? 5 : j < 3 ? 4 : 2]); if (x % 13 === 0) p.fill(x, y + 3, 3, 5, WOOD, 2) }
    p.edge().shadow(14, 2, 70, 14)
  }],
  leafpile: [44, 30, 22, 24, (p, v) => { const low = v >= 3, R = [K('#c9532a'), K('#e39a35'), K('#a8382a'), K('#e8c04a')]; for (let y = low ? -4 : -13; y <= 4; y++) for (let x = -18; x <= 18; x++) { const e = (x / 18) ** 2 + (y / (y < 0 ? (low ? 5 : 14) : 5)) ** 2; if (e > 1 || low && hash3(x >> 1, y >> 1, v) < .55) continue; const h = hash3(x >> 1, (y + (x >> 2)) >> 1, v * 7 + 1); p.set(x, y, R[Math.floor(h * 4)][clamp(Math.round(4 - (x + 18) / 14 - (y > 1 ? 1 : 0) + (h * 9 % 1 - .5)), 1, 5)]) } if (!low) p.edge(.5).shadow(1, 3, 21, 4) }],
  logstack: [68, 48, 20, 42, p => { const log = (x, y) => { p.ball(x, y, 6.5, 6.5, DARK, { flat: .4 }); p.ball(x - .5, y - .5, 4.8, 4.8, TAN, { flat: .7 }); p.ball(x, y, 2, 2, TAN, { flat: 1, lo: 1 }) }; for (let i = 0; i < 4; i++) log(-6 + i * 12, -6); for (let i = 0; i < 3; i++) log(i * 12, -16); for (let i = 0; i < 2; i++) log(6 + i * 12, -26); p.edge().shadow(12, 1, 27, 5) }],
  chopping: [44, 48, 20, 42, p => { p.post(-9, -11, 18, 11, DARK, .3); p.ball(0, -11, 9, 4, TAN, { flat: .7 }); p.ball(0, -11, 4, 2, TAN, { flat: 1, lo: 2 }); p.line(1, -13, 13, -32, WOOD, 4, 2); p.poly([[-4, -12], [4, -19], [8, -14], [2, -9]], IRON, (x, y) => x < 1 ? 5 : 3); p.poly([[11, 0], [20, -6], [21, -2], [13, 3]], TAN, 4); p.edge().shadow(1, 0, 14, 4) }],
  campfire: [44, 34, 22, 26, p => { for (let a = 0; a < 6.28; a += .7) rock(p, Math.round(Math.cos(a) * 13), Math.round(-4 + Math.sin(a) * 6), 4, 4, STONE, Math.round(a * 4)); p.ball(0, -4, 9, 4, '#3a3036', { flat: 1, lo: 0 }); p.line(-7, -3, 6, -8, DARK, 2, 3); p.line(7, -3, -6, -8, DARK, 3, 3); p.ball(-4, 0, 4, 2.4, '#9a4a5a'); p.ball(5, 1, 4, 2.4, '#9a4a5a'); p.edge() }],
  logseat: [30, 24, 15, 19, p => { p.post(-9, -8, 18, 8, DARK, .3); p.ball(0, -8, 9, 4, TAN, { flat: .7 }); p.ball(0, -8, 4, 2, TAN, { flat: 1, lo: 2 }); p.edge().shadow(1, 0, 11, 3) }],
  // Tea pavilion: floor, posts, table. The roof is separate (pavilionroof) and fades when someone
  // enters.
  pavilion: [140, 100, 22, 86, p => {
    p.poly([[-10, 2], [-6, -78], [102, -78], [106, 2]], '#b98d62', (x, y) => ((y + 90) % 8 === 0 ? 1 : (y + 90) % 8 === 1 ? 4 : 3) - (hash3(x >> 4, (y + 90) >> 3, 3) < .25 ? 1 : 0)); p.edge(.5)
    p.fill(-10, 3, 117, 4, '#8a6242', 2)
    p.ball(48, -28, 13, 7, DARK); p.ball(48, -31, 13, 6, WOOD, { flat: .7 }); p.ball(48, -36, 4, 4, '#4f8f8c'); p.line(51, -37, 54, -39, '#4f8f8c', 3); p.fill(38, -33, 4, 3, CREAM, 4); p.fill(55, -32, 4, 3, CREAM, 4)
    p.edge(); for (const [x, y] of [[0, -68], [96, -68], [0, 4], [96, 4]]) p.post(x - 2, y - 46, 5, 46, RED, .05); p.edge()
  }],
  pavilionroof: [164, 74, 34, 122, p => {
    for (let y = -114; y <= -48; y++) { const k = (y + 114) / 66, half = 8 + 66 * k ** 1.25, sw = k > .86 ? (k - .86) * 50 : 0; for (let x = 48 - half - sw; x <= 48 + half + sw; x++) { const rib = ((Math.abs(x - 48) / (.35 + k)) % 9) < 1.6; this_set(p, x, y, K('#5b7a80'), (x < 48 ? 3.9 : 2.5) - (rib ? 1.2 : 0) + (y % 6 === 0 ? -.6 : 0) - (k > .95 ? 1 : 0)) } }
    p.ball(48, -117, 4, 4, GOLD); p.edge(); for (const x of [-20, 116]) { p.line(x, -50, x, -45, GOLD, 3) ; p.ball(x, -43, 2.5, 3, GOLD) } p.edge()
  }],
  lantern: [32, 50, 16, 44, p => { p.fill(-7, -4, 14, 4, GREY, 2); p.post(-3, -18, 6, 14, GREY, .3); p.fill(-8, -21, 16, 3, GREY, 4); p.fill(-6, -30, 12, 9, GREY, 2); p.fill(-4, -29, 8, 7, '#5a4a3a', 1); p.poly([[-12, -30], [-5, -37], [5, -37], [12, -30]], GREY, x => x < 0 ? 4 : 2); p.ball(0, -39, 2.4, 2.4, GREY); p.fill(-8, -31, 5, 1, LEAF, 4); p.edge().shadow(1, 0, 10, 3) }],
  // ---- Evergreen wood ----
  // The fallen tree: its inside (biglogin) under people's feet and its shell (biglog), which fades
  // when someone enters. Origin at the bottom left tile. The inside is round as well: rings at both
  // ends, worn heartwood in the middle, a curved inner wall along the top.
  biglogin: [228, 128, 28, 116, p => {
    for (let y = -88; y <= 3; y++) {
      const w = (y + 42) / 46, bulge = Math.sqrt(Math.max(0, 1 - w * w)), a = Math.round(-10 - 12 * bulge), b = Math.round(180 + 10 * bulge)
      for (let x = a; x <= b; x++) {
        const ring = Math.min(x - a, b - x), wall = y < -58 - 3 * Math.sin(x * .05), grain = hash3((x + Math.floor(y / 9) * 7) >> 4, y >> 2, 5) - .5
        if (ring < 6) this_set(p, x, y, K(TAN), ring % 3 === 2 ? 2 : 3.6 - Math.abs(w))
        else this_set(p, x, y, K(wall ? '#5d4032' : '#8d6748'), (wall ? 1.6 + (y + 88) * .04 : 2.9 - Math.max(0, w) * .7) + grain * (wall ? .9 : .7) + ((y + (x >> 5)) % 9 === 0 ? -.7 : 0))
      }
    }
    for (const [x, v] of [[22, 3], [74, 5], [128, 4], [160, 3]]) { p.leaves([[x, -60, v], [x + 5, -58, v - 1]], LEAF, x + 4) }
    for (const [x, y] of [[48, -56], [54, -54], [104, -57]]) { p.fill(x - 1, y - 2, 2, 4, CREAM, 4); p.ball(x, y - 3, 4, 2, RED) }
    p.edge()
  }],
  biglog: [228, 128, 28, 116, p => {
    for (let y = -98; y <= 3; y++) for (let x = -12; x <= 192; x++) {
      const w = (y + 48) / 51, bulge = Math.sqrt(Math.max(0, 1 - w * w)); if (Math.abs(w) > 1) continue
      if (x > 180 + 11 * bulge) continue
      const groove = hash3(x >> 4, Math.floor((y + Math.sin(x * .05) * 3) / 4), 6), moss = y < -72 + Math.sin(x * .09) * 7 + hash3(x >> 2, 3, 3) * 9
      this_set(p, x, y, K(moss ? '#6d9c4a' : '#84593c'), 3.4 - w * 1.9 - (x > 168 ? (x - 168) * .07 : 0) + (groove - .5) * 1.8 + (hash3(x >> 1, y >> 1, 9) - .5) * .7)
    }
    // The openings: on the left you see the rings and the dark inside.
    for (let y = -98; y <= 3; y++) for (let x = -24; x <= 4; x++) { const e = ((x + 10) / 13) ** 2 + ((y + 48) / 50) ** 2; if (e > 1) continue; const c = e > .78 ? K(TAN)[Math.floor(e * 30) % 2 ? 4 : 3] : K('#3a2a2c')[e > .5 ? 2 : 1]; p.set(x, y, c) }
    p.line(60, -92, 52, -112, '#84593c', 3, 6); p.line(118, -94, 130, -108, '#84593c', 2, 5); p.leaves([[132, -110, 7], [138, -106, 5]], LEAF, 3)
    for (const [x, y] of [[34, -88], [44, -84], [148, -86]]) { p.fill(x - 1, y - 2, 3, 5, CREAM, 4); p.ball(x, y - 4, 5, 3, RED) }
    p.ball(96, -30, 7, 9, '#4a3028', { flat: 1, lo: 0 }); p.edge().shadow(84, 3, 104, 8)
  }],
  mushroom: [48, 48, 24, 42, (p, v) => { const c = [RED, '#e58a2e', '#a678d0'][v % 3], h = [18, 14, 21][v % 3], r = [16, 13, 15][v % 3]; p.post(-5, -h, 10, h, CREAM, .1); p.ball(0, -h, r, 3.5, CREAM, { flat: .6, lo: 1 }); for (let y = -r * .85; y <= 1; y++) for (let x = -r; x <= r; x++) { const u = x / r, w = y / (r * .85); if (u * u + w * w > 1) continue; this_set(p, x, y - h, K(c), 3.3 - u * 1.5 - w * .9 + (bayer(x & 31, (y + 64) & 31) - .5)) } for (const [x, y, q] of [[-7, -5, 3], [3, -9, 3.4], [9, -3, 2.4], [-1, -2, 2]]) p.ball(x * r / 16, y * r / 16 - h, q, q * .8, '#fff6e6', { flat: .5 }); p.edge().shadow(1, 0, 13, 4) }],
  feeder: [44, 62, 22, 56, p => { p.post(-2, -28, 4, 28, WOOD); p.plank(-14, -31, 28, 4, WOOD, 4); p.fill(-11, -34, 22, 3, '#e8cf8a', 4); p.post(-12, -44, 2, 13, WOOD); p.post(11, -44, 2, 13, WOOD); p.poly([[-18, -43], [0, -55], [18, -43]], LEAF, x => x < 0 ? 4 : 2); p.edge().shadow(1, 0, 11, 3) }],
  stump: [74, 40, 24, 34, p => { p.post(-14, -17, 52, 17, DARK, .3); p.poly([[-16, 0], [-22, 2], [-12, -8]], DARK, 3); p.poly([[38, -8], [46, 2], [36, 0]], DARK, 2); p.ball(12, -17, 26, 9, TAN, { flat: .75 }); for (let r = 1; r < 6; r++) for (let a = 0; a < 6.28; a += .05) p.set(11 + Math.cos(a) * r * 4.4, -17 + Math.sin(a) * r * 1.5, K(TAN)[2]); p.leaves([[-13, -5, 6], [-7, -2, 5]], LEAF, 6); p.edge().shadow(12, 1, 32, 7) }],
  treehouse: [168, 200, 72, 190, p => {
    for (let y = 0; y <= 120; y++) { const f = y < 12 ? (12 - y) : 0, a = -4 - f, b = 28 + f; for (let x = a; x <= b; x++) { const u = (x - a) / (b - a); this_set(p, x, -y, K(DARK), (u < .25 ? 4.2 : u < .6 ? 3.1 : 1.8) - (hash3(Math.round(x), y >> 2, 4) < .28 ? 1 : 0)) } }
    p.leaves([[12, -150, 32], [-26, -136, 26], [50, -138, 26], [-44, -120, 16], [66, -122, 16]], '#4f9148', 23); p.edge()
    p.poly([[-22, -84], [-14, -112], [38, -112], [46, -84]], TAN, (x, y) => (x % 7 === 0 ? 2 : 3)); p.poly([[-30, -106], [12, -128], [54, -106], [48, -102], [12, -120], [-24, -102]], RED, x => x < 12 ? 4 : 2); p.fill(-6, -104, 12, 10, '#ffe6a0', 4); p.fill(20, -104, 12, 10, '#ffe6a0', 4); p.fill(-1, -104, 1, 10, WOOD, 1); p.fill(25, -104, 1, 10, WOOD, 1)
    p.plank(-34, -64, 92, 6, WOOD, 4); p.line(-26, -58, 0, -36, WOOD, 2, 3); p.line(50, -58, 24, -36, WOOD, 1, 3); p.edge()
    p.line(-3, 2, -3, -62, WOOD, 4, 2); p.line(13, 2, 13, -62, WOOD, 3, 2); for (let i = 0; i < 9; i++) p.plank(-2, -5 - i * 7, 15, 2, WOOD, 4); p.edge().shadow(14, 1, 42, 9)
  }],
  // The railing in front of someone sitting on the tree house platform.
  treerail: [104, 34, 40, 88, p => { p.plank(-34, -76, 92, 3, WOOD, 4); for (let i = 0; i < 12; i++) p.post(-33 + i * 8, -73, 2, 10, WOOD); p.edge() }],
  // ---- Moonview cave ----
  crystal: [44, 48, 22, 42, (p, v) => { const c = ['#a98ae6', '#7fc4ec', '#e59ad8'][v % 3]; crystalAt(p, -7, 0, 4, 18, -5, c); crystalAt(p, 8, 0, 4, 15, 5, c); crystalAt(p, 0, 1, 5, 29, 0, c); p.edge(.5).shadow(1, 1, 15, 4) }],
  bigcrystal: [96, 100, 34, 92, (p, v) => { const c = ['#8f8bee', '#74bdf0'][v % 2]; rock(p, 12, -2, 32, 10, '#655c80', 5); crystalAt(p, -6, -4, 7, 40, -12, c); crystalAt(p, 34, -4, 7, 34, 13, c); crystalAt(p, 2, -2, 8, 58, -3, c); crystalAt(p, 19, -1, 10, 78, 4, c); crystalAt(p, 8, 0, 5, 24, -3, '#e59ad8'); p.edge(.5).shadow(13, 2, 38, 8) }],
  chime: [34, 56, 17, 50, (p, v) => { rock(p, 0, -2, 10, 6, '#655c80', v + 2); crystalAt(p, 0, -4, 5, 22 + v * 3, 0, CHIMES[v % 5]); p.edge(.5).shadow(1, 1, 11, 3) }],
  minecart: [78, 54, 24, 46, p => { p.poly([[-14, -26], [38, -26], [33, -7], [-9, -7]], IRON, (x, y) => (x < 0 ? 4 : x > 26 ? 2 : 3) - (y === -16 ? 1 : 0)); p.plank(-16, -28, 56, 3, IRON, 4); for (const x of [-8, 10, 28]) p.ball(x, -20, 1.2, 1.2, IRON, { lo: 4 }); rock(p, 0, -28, 9, 7, '#655c80', 3); rock(p, 25, -28, 9, 6, '#655c80', 5); crystalAt(p, 11, -28, 4, 14, 3, '#7fc4ec'); crystalAt(p, 19, -28, 3, 9, 2, '#e59ad8'); for (const x of [0, 24]) { p.ball(x, -5, 5.5, 5.5, '#4a4650'); p.ball(x, -5, 2, 2, IRON) } p.edge().shadow(12, 1, 29, 5) }],
  stalagmite: [40, 56, 20, 50, (p, v) => { for (const [x, w, h] of v ? [[-6, 6, 24], [7, 7, 36]] : [[0, 9, 42], [11, 5, 18]]) for (let j = 0; j <= h; j++) { const q = w * (1 - (j / h) ** .8) + .6; for (let i = -q; i <= q; i++) this_set(p, x + i, -j, K('#7b7196'), (i < -q * .3 ? 4 : i < q * .4 ? 3 : 1.8) - (j % 7 < 1 ? .8 : 0)) } p.edge().shadow(1, 0, 14, 4) }],
  // ---- Knee-high things Rapidash can jump (LOW in steeds.py) ----
  lowrail: [84, 34, 18, 26, p => {
    for (const x of [-10, 13, 36, 55]) p.post(x, -15, 5, 16, WOOD, .3)
    p.plank(-12, -13, 73, 4, WOOD, 4); p.plank(-12, -7, 73, 3, WOOD, 3)
    for (const x of [-8, 15, 38, 57]) p.fill(x, -12, 1, 2, IRON, 2)
    for (const x of [-6, 20, 33, 52]) for (let k = -2; k <= 2; k++) p.line(x + k * 2, 1, x + k * 3, -4 - (k & 1) * 2, LEAF, 3 + (k & 1))
    p.edge().shadow(25, 1, 38, 4)
  }],
  // One piece per tile along a vertical fence, so depth sorting works. v=1 is the northernmost,
  // with nothing above it.
  siderail: [22, 52, 11, 45, (p, v) => {
    if (!v) { p.fill(-1, -31, 4, 22, WOOD, 4); p.fill(2, -31, 1, 22, WOOD, 2); p.fill(-1, -9, 3, 4, WOOD, 2) }
    p.post(-2, -15, 6, 16, WOOD, .3); p.fill(-2, -15, 6, 2, WOOD, 5)
    for (let k = -1; k <= 2; k++) p.line(3 + k * 2, 1, 3 + k * 3, -4 - (k & 1) * 2, LEAF, 3 + (k & 1))
    p.edge().shadow(1, 1, 7, 3)
  }],
  fallen: [92, 40, 20, 30, p => {
    const R = K(DARK), M = K(LEAF)
    for (let x = -12; x <= 58; x++) {
      const w = 7 + (hash3(x >> 3, 2, 4) < .4 ? 1 : 0) + (x < -8 ? x + 8 : 0) / 2
      for (let y = -w; y <= w; y++) {
        const l = -y / w, moss = l > .25 && hash3((x + 40) >> 2, (y + 20) >> 1, 9) < .16 + .3 * hash3((x + 40) >> 4, 1, 3)
        let k = l > .55 ? 4 : l > .05 ? 3 : l > -.5 ? 2 : 1
        if ((y + 20) % 4 === 0 && hash3((x + 40) >> 3, y + 20, 6) < .6) k = Math.max(1, k - 1)
        p.set(x, y - 7, (moss ? M : R)[k])
      }
    }
    p.ball(58, -7, 4, 7, TAN, { flat: .7 }); p.ball(58, -7, 2, 4, DARK, { flat: 1, lo: 3 }); p.ball(58, -7, 1, 2, TAN, { flat: 1 })
    p.line(18, -13, 23, -22, DARK, 3, 3); p.line(23, -21, 28, -23, DARK, 2, 2); p.ball(29, -23, 3, 2, LEAF)
    for (const [x, y] of [[36, -14], [41, -13], [2, -14]]) { p.fill(x, y, 2, 3, CREAM, 4); p.ball(x + .5, y - 1, 3, 2, RED) }
    p.edge().shadow(24, 1, 38, 5)
  }],
  // ---- Everywhere ----
  bench: [66, 40, 18, 34, p => { p.plank(-11, -26, 46, 4, WOOD, 4); p.plank(-11, -20, 46, 4, WOOD, 3); p.post(-9, -26, 3, 16, IRON, 0); p.post(31, -26, 3, 16, IRON, 0); p.plank(-12, -13, 48, 6, WOOD, 4); p.fill(-9, -7, 3, 7, IRON, 2); p.fill(31, -7, 3, 7, IRON, 2); p.edge().shadow(12, 0, 27, 4) }],
  telescope: [52, 62, 26, 54, p => { for (let y = -3; y <= 4; y++) for (let x = -20; x <= 20; x++) if ((x / 20) ** 2 + (y / 5) ** 2 <= 1) p.set(x, y, K(WOOD)[(x + 40) % 6 ? 3 : 1]); p.line(0, -24, -11, 0, DARK, 3, 2); p.line(0, -24, 11, 0, DARK, 2, 2); p.line(0, -24, 0, 1, DARK, 3, 2); p.line(-13, -20, 14, -38, GOLD, 3, 6); p.line(-13, -22, 14, -40, GOLD, 5, 2); p.line(12, -36, 17, -40, GOLD, 4, 8); p.ball(0, -27, 3, 3, IRON); p.edge().shadow(1, 3, 22, 5) }],
}
export const KINDS = Object.keys(MAKE)
// Paint one object; null for unknown kinds.
export function propSprite(kind, v = 0) {
  const m = MAKE[kind]
  if (!m) return null
  const p = new Pix(...m.slice(0, 4))
  m[4](p, v)
  return p
}
// What the look of an object depends on, for cache keys.
export { CHIMES, TULIP, K as shades }
