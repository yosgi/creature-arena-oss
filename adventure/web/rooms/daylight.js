// Light in a room: what the windows show at this hour and in this weather, the sun they throw on the
// floor, and the warm light of lamps and fire after dark. Everything is computed once for a step of
// time (see `moment`) and kept until the next step. Pure code: the results are Pix pictures or plain
// arrays, rooms.js puts them on the canvas.
import { Pix, K, clamp, hash3, bayer } from '../maps/pix.js'
import { paneAt, mod, drain } from './shell.js'

const mix = (a, b, k) => a.map((v, n) => v + (b[n] - v) * k)
// hour, upper sky, sky at the horizon, sunlight, how strong it is
const HOURS = [
  [0, [22, 28, 66], [48, 60, 112], [120, 150, 220], .2], [4.6, [30, 38, 84], [74, 82, 134], [120, 150, 220], .2],
  [6, [92, 112, 178], [250, 182, 142], [255, 190, 140], .55], [7.6, [104, 176, 226], [250, 232, 196], [255, 226, 170], .9],
  [12, [92, 180, 236], [204, 238, 246], [255, 244, 208], 1], [16, [104, 178, 226], [238, 234, 206], [255, 232, 176], 1],
  [17.8, [112, 118, 184], [255, 168, 108], [255, 176, 104], .85], [19.2, [58, 56, 116], [216, 122, 122], [214, 140, 150], .35],
  [20.4, [24, 30, 70], [54, 64, 118], [120, 150, 220], .2], [24, [22, 28, 66], [48, 60, 112], [120, 150, 220], .2],
]
// Everything about the light outside. wet 0 to 1, snow for snowy regions.
export function skyNow(minutes = 720, wet = 0, snow = false) {
  const h = mod(minutes / 60, 24), n = Math.max(1, HOURS.findIndex(q => q[0] > h)), a = HOURS[n - 1], b = HOURS[n], k = (h - a[0]) / (b[0] - a[0])
  const night = clamp((Math.abs(h - 12) - 6.2) / 1.6, 0, 1), dim = Math.min(1, wet * 1.5), grey = mix([150, 164, 178], [38, 46, 74], night)
  const dusk = clamp(1 - Math.abs(h - 18) / 1.7, 0, 1)
  return { h, night, dusk, wet, snow, high: mix(mix(a[1], b[1], k), grey, dim * .85), low: mix(mix(a[2], b[2], k), mix(grey, [205, 212, 216], .3 * (1 - night)), dim * .8),
    sun: mix(mix(a[3], b[3], k), [190, 206, 224], dim * .8), power: (a[4] + (b[4] - a[4]) * k) * (1 - dim * .68),
    lean: clamp((12.5 - h) / 6, -1, 1) * (night > .5 ? 0 : 1), after: dim }
}
// The pictures change in steps of a quarter of an hour of the game, of an hour at night, and with the
// weather.
export const moment = (minutes, wet, snow) => (minutes > 285 && minutes < 1260 ? minutes / 15 | 0 : 'n' + (minutes / 60 | 0)) + ':' + Math.round(Math.min(1, wet * 1.5) * 4) + (snow ? 's' : '')

// ---- What lies outside: (set, w, h, sky, seed) ----
const tint = (hex, step, S) => { const c = K(hex)[step], n = mix(c, [34, 42, 86], S.night * .74); return mix(mix(n, S.low, .16 + S.after * .24), [255, 150, 90], S.dusk * .14) }
const ridge = (x, seed, a) => (Math.sin(x * .23 + seed) + Math.sin(x * .11 + seed * 2.3)) * a
export const VIEWS = {
  sea(set, w, h, S, seed) {
    const y0 = Math.round(h * .58)
    for (let y = y0; y < h; y++) for (let x = 0; x < w; x++) { const n = hash3(x >> 1, y, seed), near = (y - y0) / (h - y0); set(x, y, tint('#3f93b4', clamp(Math.round(4 - near * 1.6 + (n > .82 ? 1 : n < .12 ? -1 : 0)), 0, 5), S)) }
    for (let x = 0; x < w; x++) if (hash3(x, 3, seed) < .5) set(x, y0, mix(tint('#3f93b4', 5, S), S.low, .4))
    const at = Math.round(w * (.3 + hash3(seed, 2, 2) * .4)); if (w > 11) { for (let j = 0; j < 5; j++) for (let i = 0; i <= j >> 1; i++) set(at + i, y0 - 6 + j, tint('#f6ead0', 4, S)); for (let i = -2; i < 4; i++) set(at + i, y0 - 1, tint('#8a4a34', 2, S)) }
  },
  meadow(set, w, h, S, seed) { for (let x = 0; x < w; x++) { const a = h * .55 + ridge(x, seed, 1.4), b = h * .74 + ridge(x * 1.7, seed + 2, 1.2); for (let y = Math.round(a); y < h; y++) set(x, y, tint(y < b ? '#8bb964' : '#6da44e', 3 + (hash3(x, y, seed) > .86 ? 1 : y < a + 1 ? 1 : 0), S)) } },
  wood(set, w, h, S, seed) { for (let x = 0; x < w; x++) { const a = h * .34 + Math.abs(Math.sin(x * .5 + seed)) * -5 + ridge(x, seed, 1.6); for (let y = Math.max(0, Math.round(a)); y < h; y++) set(x, y, tint('#4f8a4c', clamp(3 - ((y - a) / h * 3 | 0) + (hash3(x >> 1, y >> 1, seed) > .7 ? 1 : 0), 0, 4), S)) } },
  street(set, w, h, S, seed) {
    for (let x = 0; x < w; x++) {
      const n = Math.floor((x + seed * 5) / 13), e = mod(x + seed * 5, 13), top = h * (.34 + hash3(n, seed, 3) * .16), roof = top + Math.abs(e - 6) * .8, hex = ['#c8603c', '#4f7f92', '#b8873f'][hash3(n, seed, 6) * 3 | 0]
      for (let y = Math.round(roof); y < h; y++) set(x, y, y < top + 7 ? tint(hex, y < roof + 1 ? 4 : 3, S) : (e === 5 || e === 6) && y > top + 9 && y < top + 13 ? (S.night > .4 ? [255, 214, 120] : tint('#5b8296', 2, S)) : tint('#e6d6b4', e < 9 ? 4 : 3, S))
    }
    for (let x = 0; x < w; x++) for (let y = Math.round(h * .86); y < h; y++) set(x, y, tint('#6da44e', 3 + (hash3(x, y, 2) > .7 ? 1 : 0), S))
  },
  sky() {},
}
// One window at this moment, with its bars: [columns, rows] of panes.
export function paintPane(w, S, seed = 1) {
  const p = new Pix(w.w, w.h, 0, 0), stars = S.night * (1 - S.after)
  const set = (x, y, c) => { if (x >= 0 && y >= 0 && x < w.w && y < w.h) p.set(x, y, c) }
  for (let y = 0; y < w.h; y++) for (let x = 0; x < w.w; x++) {
    let k = y / (w.h * .8) + (bayer((x + 40) & 3, y & 3) - .5) * .16
    set(x, y, mix(S.high, S.low, clamp(k, 0, 1)))
    if (stars > .3 && y < w.h * .6 && hash3(x, y, seed + 31) < .03) set(x, y, mix(S.high, [255, 250, 220], stars))
  }
  const puff = (cx, cy, r) => { for (let y = -r; y <= 0; y++) for (let x = -r * 2; x <= r * 2; x++) if ((x / (r * 2)) ** 2 + (y / r) ** 2 < 1) set(cx + x, cy + y, mix(mix([255, 255, 255], S.low, .35), [70, 80, 124], S.night * .75 + S.after * .3)) }
  puff(w.w * (.25 + .5 * hash3(seed, 1, 1)) | 0, w.h * .3 | 0, 2 + (w.w > 20 ? 1 : 0)); if (S.after > .3) { puff(w.w * .7 | 0, w.h * .2 | 0, 4); puff(w.w * .2 | 0, w.h * .16 | 0, 3) }
  VIEWS[w.view || 'sky']?.(set, w.w, w.h, S, seed)
  // Reflections of the glass, then the bars between the panes.
  const F = K(w.frame || '#f1e2c2'), [nx, ny] = w.bars || [2, 2]
  for (let y = 0; y < w.h; y++) for (let x = 0; x < w.w; x++) {
    const o = (y * w.w + x) * 4, d = mod(x + y, 26)
    if (d < 4 || d === 6) for (let q = 0; q < 3; q++) p.data[o + q] += (255 - p.data[o + q]) * (.3 - S.night * .2)
    const bar = nx > 1 && range1(x, w.w, nx) || ny > 1 && range1(y, w.h, ny)
    if (bar) p.set(x, y, mix(F[3], [40, 46, 80], S.night * .3))
    else if (y === 0 || x === 0) for (let q = 0; q < 3; q++) p.data[o + q] *= .72
    if (paneAt(w, x, y) !== 'glass') p.cut(x, y)
  }
  return p
}
const range1 = (x, size, n) => { for (let k = 1; k < n; k++) if (Math.round(size * k / n) === x || size > 22 && Math.round(size * k / n) - 1 === x) return true; return false }

// ---- Sun on the floor ----
// Light of the windows on the floor (`floor`) and in the air above it (`air`), over the whole room.
// A window may say how far its light reaches (`reach`), and `glow: 0` turns it off.
export const sunlight = (plan, windows, S) => drain(sunSteps(plan, windows, S))
export function* sunSteps(plan, windows, S) {
  const { W, H, floor, top, foot } = plan, ground = new Pix(W, H, 0, 0), air = new Pix(W, H, 0, 0)
  if (S.power < .04) return { ground, air }
  const c = S.sun
  for (const w of windows) {
    const mid = clamp(Math.round(w.x + w.w / 2), 0, W - 1), below = clamp(w.y + w.h + 4, 0, H - 1), base = w.base ?? (foot[below * W + mid] || w.y + w.h + 20), long = (w.reach ?? 46) * (1 + Math.abs(S.lean) * .35), slant = -S.lean * long * .75, first = base + (w.from ?? 7), power = S.power * (w.glow ?? 1)
    if (!power) continue
    const [nx, ny] = w.cast || w.bars || [2, 2]  // cast: other bars in the light than in the glass
    for (let j = 0; j < long; j++) {
      if (j % 24 === 0) yield
      const k = j / long, y = Math.round(first + j), x0 = w.x + slant * (.2 + k), wide = w.w * (1 + k * .16)
      for (let i = -2; i < wide + 2; i++) {
        const x = Math.round(x0 + i), u = i / wide
        if (x < 0 || x >= W || y >= H || !floor[y * W + x] || u < 0 || u >= 1) continue
        if (nx > 1 && range1(Math.round(u * w.w), w.w, nx) || ny > 1 && Math.abs((k * ny) % 1) < .07 && k > .05) continue
        if (w.shape === 'round' && Math.hypot(u - .5, k - .5) > .5 || w.shape === 'arch' && k > .7 && Math.hypot(u - .5, (k - .7) * 1.6) > .5) continue
        const fade = 1 - k * .55, step = Math.floor(fade * 4 + bayer(x & 3, y & 3)) / 4
        ground.set(x, y, c, 118 * power * step)
      }
    }
    // The shaft: from the glass down to the patch. The light of a hatch far above has none.
    if (w.shaft === false) continue
    for (let y = w.y + 2; y < first + long * .8; y++) {
      if ((y - w.y) % 32 === 0) yield
      const k = (y - w.y) / (first + long * .8 - w.y), x0 = w.x + slant * 1.1 * k, wide = w.w * (1 + k * .16)
      for (let i = 0; i < wide; i++) { const x = Math.round(x0 + i); if (x >= 0 && x < W && y < H && (floor[y * W + x] || top[y * W + x]) && k * .8 + bayer(x & 3, y & 3) * .5 < 1) air.set(x, y, c, 30 * power * (1 - k * .55)) }
    }
  }
  return { ground, air }
}

// ---- After dark ----
// The colour the whole room is multiplied with, in pixels of `SCALE`. lamps: [{ x, y, r, color, power }]
// with y a little above the floor. Null while daylight is enough.
export const SCALE = 2
export const shade = (plan, lamps, S, spec) => drain(shadeSteps(plan, lamps, S, spec))
export function* shadeSteps(plan, lamps, S, { dim = 0 } = {}) {
  const dark = clamp(Math.max(S.night, S.dusk * .42, S.after * .34) + dim, 0, 1)
  if (dark < .03) return null
  const W = Math.ceil(plan.W / SCALE), H = Math.ceil(plan.H / SCALE), data = new Uint8ClampedArray(W * H * 4)
  const base = mix([255, 255, 255], S.night > .3 ? [126, 122, 182] : S.dusk > .3 ? [214, 150, 140] : [150, 166, 196], dark)
  const list = lamps.map(q => ({ x: q.x / SCALE, y: q.y / SCALE, r: (q.r || 60) / SCALE, c: q.color || [255, 214, 150], k: (q.power ?? 1) * Math.min(1, dark * 1.6) }))
  for (let y = 0; y < H; y++) { if (y % 20 === 19) yield; for (let x = 0; x < W; x++) {
    let r = base[0], g = base[1], b = base[2]
    for (const q of list) {
      const d = Math.hypot(x - q.x, (y - q.y) * 1.25) / q.r
      if (d >= 1) continue
      // Smooth: a dither would show as a net over the dark floor.
      const f = Math.min(1, q.k * (1 - d) ** 1.25 * 1.25)
      r += (q.c[0] - r) * f; g += (q.c[1] - g) * f; b += (q.c[2] - b) * f
    }
    const o = (y * W + x) * 4
    data[o] = r; data[o + 1] = g; data[o + 2] = b; data[o + 3] = 255
  } }
  return { w: W, h: H, data, dark }
}
export { mix }
