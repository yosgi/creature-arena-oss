// What the houses of Maple Town are built from. A texture is (x, y) => [ramp, step]; `face` fills a
// shape with one and adds the light from the upper left, the shadow under the eaves and the dirt at
// the foot. The origin is the ground in the middle of the door, up is negative (pix.js).
import { K, STONE, DARK, CREAM, GOLD, LEAF, IRON, clamp, hash3 } from './pix.js'

export const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
const at = (n, m) => ((n % m) + m) % m

// ---- Textures ----
export const brick = (hex, seed = 1, mortar) => (x, y) => {
  const row = Math.floor(y / 5), u = x + at(row, 2) * 5, f = at(y, 5), e = at(u, 10), tone = hash3(Math.floor(u / 10) + 99, row + 99, seed)
  if (f === 4 || e === 9) return [K(mortar || hex), mortar ? 3 : 1]
  return [K(hex), 3 + (f === 0 ? 1 : 0) + (tone < .22 ? -1 : tone > .86 ? 1 : 0)]
}
export const ashlar = (hex, seed = 1) => (x, y) => {
  const row = Math.floor(y / 8), u = x + at(row * 7, 16), f = at(y, 8), e = at(u, 16), tone = hash3(Math.floor(u / 16) + 99, row + 99, seed)
  return [K(hex), f === 7 || e === 15 ? 1 : f === 0 || e === 0 ? 5 : tone < .3 ? 3 : 4]
}
export const plaster = (hex, seed = 1) => (x, y) => [K(hex), 4 - (hash3((x + 200) >> 2, (y + 400) >> 1, seed) < .09 ? 1 : 0)]
export const boards = (hex, { upright = false, step = 6, seed = 1 } = {}) => (x, y) => {
  const a = upright ? x : y, b = upright ? y : x, k = Math.floor(a / step), e = at(a, step)
  return [K(hex), e === 0 ? 4 : e === step - 1 ? 1 : 3 - (hash3(k + 99, (b + 400) >> 5, seed) < .28 ? 1 : 0) - (hash3(k + 99, (b + 400) >> 2, seed + 4) < .1 ? 1 : 0)]
}
// Tiles in courses: scale, slate, pan (long rounded tiles running down), thatch.
export const tiles = (hex, kind = 'scale', seed = 3) => (x, y) => {
  const R = K(hex)
  if (kind === 'thatch') { const s = hash3(x + 200 + (at(y, 400) >> 3), at(y, 400) >> 3, seed), lay = at(y, 13); const deep = lay > 11 ? 2 : lay > 9 ? 1 : 0; return [R, Math.round(3.3 + (s - .5) * 1.6 - deep + (lay < 3 ? .6 : 0))] }
  if (kind === 'pan') { const e = at(x, 7), f = at(y, 9); return [R, e === 6 ? 1 : (e < 2 ? 4 : e < 5 ? 3 : 2) - (f === 8 ? 1 : 0) + (f === 0 && e < 5 ? 1 : 0)] }
  const h = kind === 'slate' ? 6 : 7, w = kind === 'slate' ? 9 : 8, row = Math.floor(y / h), f = at(y, h), u = x + at(row, 2) * (w >> 1), e = at(u, w), tone = hash3(Math.floor(u / w) + 99, row + 99, seed)
  const v = 3 + (tone < .2 ? -1 : tone > .84 ? 1 : 0)
  if (kind === 'slate') return [R, f === h - 1 ? v - 2 : e === 0 ? v - 1 : f === h - 2 ? v + 1 : v]
  const d = Math.abs(e - w / 2 + .5), low = f - (4.6 - d * d * .22)
  return [R, low > 1.2 ? v - 2 : low > .2 ? v - 1 : d < 1.5 && f < 3 ? v + 1 : v]
}

// ---- Faces ----
// A wall. eaves: how many rows lie in the shadow of the roof.
export function face(p, x, y, w, h, tex, { eaves = 5, foot = true, round = 0 } = {}) {
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    const [R, s] = tex(x + i, y + j), u = i / w
    let v = s
    if (round) v += clamp(Math.round((.42 - Math.abs(u - .36)) * round * 2) - (u > .8 ? 1 : 0), -2, 1)
    else v += i < 2 ? 1 : i > w - 7 ? -1 : 0
    if (j < eaves) v -= j < 2 ? 2 : 1
    if (foot && j > h - 4 && hash3((x + i + 200) >> 1, j, 7) < .5) v--
    p.set(x + i, y + j, R[clamp(v, 0, 5)])
  }
}
export function beam(p, x, y, w, h, hex = DARK) {
  const flat = w > h
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) p.set(x + i, y + j, K(hex)[(flat ? j : i) === 0 ? 4 : flat ? (j === h - 1 ? 1 : 3) : i === w - 1 ? 1 : hash3((x + i + 200) >> 2, (y + j + 400) >> 2, 4) < .2 ? 2 : 3])
}
export const footing = (p, x0, x1, h = 7, hex = STONE) => face(p, x0, -h, x1 - x0, h, (x, y) => { const row = Math.floor(y / 4), e = at(x + at(row, 2) * 5, 11), f = at(y, 4); return [K(hex), f === 3 || e === 10 ? 1 : f === 0 ? 4 : 3] }, { eaves: 0, foot: false })
// A moulding that juts out, with its own shadow below.
export function ledge(p, x, y, w, h = 4, hex = CREAM) {
  for (let i = 0; i < w; i++) { for (let j = 0; j < h; j++) p.set(x + i, y + j, K(hex)[clamp((j === 0 ? 5 : j === h - 1 ? 2 : 4) - (i > w - 5 ? 1 : 0), 0, 5)]); dim(p, x + i, y + h, .72); dim(p, x + i, y + h + 1, .84) }
}
export function dim(p, x, y, k) { x = Math.round(x) + p.ax; y = Math.round(y) + p.ay; if (x < 0 || y < 0 || x >= p.w || y >= p.h) return; const n = y * p.w + x; if (p.body[n]) for (let q = 0; q < 3; q++) p.data[n * 4 + q] *= k }

// ---- Roofs ----
// From the ridge (a0, a1 at y0) to the eaves (b0, b1 at y1). curl lifts the ends of the eaves, sag
// bends the ridge, belly makes the slope swell or (negative) sweep like a pagoda.
export function roof(p, a0, a1, y0, b0, b1, y1, tex, { sag = 0, curl = 0, belly = 0, moss = 0, trim } = {}) {
  const mid = (b0 + b1) / 2, half = (b1 - b0) / 2, M = K('#7d9a52')
  for (let x = Math.floor(b0); x <= b1; x++) {
    const m = (x - mid) / half, top0 = y0 + sag * (1 - m * m), low = Math.round(y1 - curl * Math.abs(m) ** 5)
    for (let y = Math.round(top0); y <= low; y++) {
      const k = clamp((y - y0) / (y1 - y0), 0, 1), q = k + belly * k * (1 - k), l = a0 + (b0 - a0) * q, r = a1 + (b1 - a1) * q
      if (x < l || x > r) continue
      let [R, v] = tex(x, y - y0)
      v += Math.round(.55 - k * .7 - m * .55) + (x < l + 2 ? 1 : x > r - 3 ? -1 : 0)
      // Moss grows in cushions: thick where it is damp (low, and away from the sun).
      if (moss) { const near = hash3((x + 200) >> 4, (y + 400) >> 3, 9), grain = hash3((x + 200) >> 1, (y + 400) >> 1, 5); if (near * .7 + grain * .3 < moss * (.35 + k)) { R = M; v = grain < .3 ? 2 : grain > .75 ? 4 : 3 } }
      if (low - y < 3) { R = trim ? K(trim) : R; v = low - y < 1 ? 0 : m < .4 ? 5 : 3 }
      p.set(x, y, R[clamp(v, 0, 5)])
    }
    range(4, j => dim(p, x, low + 1 + j, .72 + j * .06))
  }
  const R = trim ? K(trim) : tex(0, 1)[0]
  for (let x = a0 - 1; x <= a1 + 1; x++) { const m = (x - mid) / half, y = Math.round(y0 + sag * (1 - m * m)); for (let j = -2; j <= 1; j++) p.set(x, y + j, R[j === -2 ? 5 : j === 1 ? 1 : at(x, 8) === 0 ? 1 : 4]) }
}
// A gable towards the street: wall and two slopes as bands.
export function gable(p, cx, y0, half, y1, tex, wall, { band = 7, over = 5 } = {}) {
  const h = y1 - y0
  for (let y = y0; y <= y1; y++) { const q = Math.floor(half * (y - y0) / h); for (let x = -q; x <= q; x++) { const [R, v] = wall(cx + x, y); p.set(cx + x, y, R[clamp(v + (x < -q * .5 ? 1 : x > q * .6 ? -1 : 0) - (Math.abs(x) > q - band * half / h - 3 ? 1 : 0), 0, 5)]) } }
  const R = tex(0, 1)[0], wide = band * half / h
  for (let y = y0 - band; y <= y1 + 2; y++) for (const s of [-1, 1]) for (let i = -1; i < wide + 2; i++) {
    const u = half * (y - y0) / h + i
    if (u < 0 || u > half + over || y > y1 + (i < 1 ? 1 : 2)) continue
    p.set(cx + s * u, y, R[i < 1 ? (s < 0 ? 5 : 3) : i > wide ? (s < 0 ? 2 : 0) : at(Math.floor((y + i * h / half) / 4), 2) ? (s < 0 ? 4 : 2) : (s < 0 ? 3 : 1)])
  }
}
// An eyebrow window in a straw roof: the straw swells over a small round-headed pane.
export function eyebrow(p, cx, y, rx, tex, wall, frame = '#6a4a38') {
  const ry = Math.round(rx * .86)
  for (let j = -ry; j <= 4; j++) for (let i = -rx - 4; i <= rx + 4; i++) {
    const d = Math.hypot(i / rx, Math.min(0, j) / ry)
    if (j > 0 && Math.abs(i) < rx * .62 || d > 1 + Math.max(0, j + 2) * .05) continue
    if (d < .66 && j <= 0) { const [R, v] = wall(cx + i, y + j); p.set(cx + i, y + j, R[clamp(v - (d > .5 ? 2 : 0), 0, 5)]); continue }
    const [R, v] = tex(cx + i, y + j + 300)
    p.set(cx + i, y + j, R[clamp(v + (d > .9 ? 1 : d < .74 ? -2 : 0) + (i < -rx * .3 ? 1 : i > rx * .5 ? -1 : 0), 0, 5)])
  }
  pane(p, cx - 6, y - 10, 12, 11, { shape: 'arch', frame, glass: '#e9a24a', sill: false })
}
// A dome of half width rx and height ry on the line y; ribs: how many seams.
export function dome(p, cx, y, rx, ry, hex, ribs = 7, power = 2) {
  for (let j = 0; j <= ry; j++) {
    const q = rx * (1 - (j / ry) ** power) ** (1 / power)
    for (let i = -Math.floor(q); i <= q; i++) {
      const u = i / Math.max(1, q), a = Math.asin(clamp(u, -1, 1)) / Math.PI + .5
      p.set(cx + i, y - j, K(hex)[clamp(Math.round(4.2 - (u + .3) ** 2 * 2.2 + (j / ry - .5) * .8 - (ribs && (a * ribs) % 1 < .12 ? 1.2 : 0)), 0, 5)])
    }
  }
}

// ---- Openings ----
// shape: 'arch' (round head), 'round'; bars: [upright, across]. The panes light up at night by the list `panes`.
export function pane(p, x, y, w, h, { frame = CREAM, bars = [1, 1], glass = '#7fb6c6', shape, sill = true, deep = 0 } = {}) {
  const F = K(frame), G = K(glass)
  const inside = (i, j, o) => shape === 'round' ? ((i + .5 - w / 2) / (w / 2 + o)) ** 2 + ((j + .5 - h / 2) / (h / 2 + o)) ** 2 <= 1
    : i >= -o && i < w + o && j < h + o && (shape === 'arch' && j < w / 2 ? (i + .5 - w / 2) ** 2 + (j + .5 - w / 2) ** 2 <= (w / 2 + o) ** 2 : j >= -o)
  for (let j = -2; j < h + 2; j++) for (let i = -2; i < w + 2; i++) {
    if (!inside(i, j, 2)) continue
    if (!inside(i, j, 0)) { p.set(x + i, y + j, F[j < 1 || i < 0 ? 5 : 2]); continue }
    const s = at(i + j, 11), g = 2 - (j < 2 + deep ? 1 : 0) + (s < 3 && i + j < w + h - 5 ? 2 : s < 5 ? 1 : 0)
    p.set(x + i, y + j, G[clamp(g, 0, 5)])
  }
  range(bars[0], k => { const u = Math.round((k + 1) * w / (bars[0] + 1)) - (w % 2 ? 0 : 1); for (let j = 0; j < h; j++) if (inside(u, j, 0)) p.set(x + u, y + j, F[4]) })
  range(bars[1], k => { const v = Math.round((k + 1) * h / (bars[1] + 1)); for (let i = 0; i < w; i++) if (inside(i, v, 0)) p.set(x + i, y + v, F[4]) })
  if (sill && shape !== 'round') { p.fill(x - 3, y + h + 2, w + 6, 2, frame, 5); p.fill(x - 3, y + h + 4, w + 6, 1, frame, 1) }
}
export function shutters(p, x, y, w, h, hex) { for (const u of [x - 8, x + w + 3]) for (let j = 0; j < h + 2; j++) for (let i = 0; i < 5; i++) p.set(u + i, y - 1 + j, K(hex)[j === 0 ? 5 : i === 0 ? 4 : i === 4 ? 1 : j % 3 === 2 ? 2 : 3]) }
export function door(p, x, y, w, h, hex, { arch = false, trim = CREAM, glass = 0, step = STONE, two = false } = {}) {
  for (let j = -3; j < h; j++) for (let i = -3; i < w + 3; i++) {
    const u = i + .5 - w / 2, r = Math.hypot(u, j - w / 2), cut = arch && j < w / 2
    if (cut && r > w / 2 + 3) continue
    if (cut ? r > w / 2 : i < 0 || i >= w || j < 0) { p.set(x + i, y + j, K(trim)[i < 1 || j < 0 && u < 0 ? 4 : 2]); continue }
    const e = two ? Math.min(at(i, w / 2), w / 2 - 1 - at(i, w / 2)) : 9
    if (glass && j > (arch ? 4 : 3) && j < glass && i > 2 && i < w - 3 && e > 1) { p.set(x + i, y + j, K('#ffe3a0')[at(i + j, 9) < 3 ? 5 : j < 6 ? 3 : 4]); continue }
    p.set(x + i, y + j, K(hex)[e < 1 ? 1 : i % 4 === 3 ? 2 : i % 4 === 0 ? 4 : 3 - (j < 3 ? 1 : 0)])
  }
  p.fill(x + (two ? (w >> 1) - 3 : w - 4), y + (h >> 1) + 2, 2, 3, GOLD, 5); if (two) p.fill(x + (w >> 1) + 1, y + (h >> 1) + 2, 2, 3, GOLD, 4)
  p.fill(x - 5, -3, w + 10, 3, step, 4); p.fill(x - 5, -1, w + 10, 1, step, 1); p.fill(x - 7, 0, w + 14, 3, step, 3); p.fill(x - 7, 2, w + 14, 1, step, 1)
}
export function awning(p, x, y, w, h, a, b = CREAM, stripe = 6) {
  for (let i = 0; i < w; i++) {
    const s = Math.floor(i / stripe) % 2 ? b : a, e = (i % stripe) - stripe / 2 + .5, drop = Math.round(3.2 - e * e * .32)
    for (let j = 0; j < h + drop; j++) { const out = Math.round(j * .25); p.set(x + i + (i > w / 2 ? out : -out), y + j, K(s)[j < 2 ? 5 : j < h * .55 ? 4 : j < h ? 3 : 2]) }
    range(4, j => dim(p, x + i, y + h + drop + j, .72 + j * .06))
  }
}

// ---- Green things and small things ----
export function flowers(p, x, y, w, colours, seed = 1, box = DARK) {
  if (box) { p.plank(x, y + 2, w, 5, box); range(w, i => dim(p, x + i, y + 7, .75)) }
  range(w, i => {
    const h = Math.round(1 + hash3(i, 1, seed) * 3.4)
    range(h, j => p.set(x + i, y + 1 - j, K(LEAF)[hash3(i, j, seed) < .4 ? 4 : 2]))
    if (hash3(i, 5, seed) < .42) { const c = K(colours[i % colours.length]); p.set(x + i, y - h, c[5]); p.set(x + i + 1, y - h, c[4]); p.set(x + i, y - h + 1, c[3]) }
    if (box && hash3(i, 6, seed) < .3) range(3, j => p.set(x + i, y + 3 + j, K(LEAF)[3]))
  })
}
export function pot(p, x, y, colours, seed = 1, r = 6, hex = '#c07a55') {
  range(8, j => { const q = r - 1 - j * .35; for (let i = -Math.floor(q); i <= q; i++) p.set(x + i, y - 8 + j, K(hex)[j < 2 ? 5 : i < -1 ? 4 : i > 2 ? 2 : 3]) })
  p.leaves([[x, y - 11, r], [x - r * .7, y - 9, r * .6], [x + r * .7, y - 9, r * .6]], LEAF, seed)
  range(r, k => { const c = K(colours[k % colours.length]), a = x + (hash3(k, 1, seed) - .5) * r * 2.4, b = y - 9 - hash3(k, 2, seed) * r; p.set(a, b, c[5]); p.set(a + 1, b, c[4]); p.set(a, b + 1, c[3]); p.set(a + 1, b + 1, c[3]) })
}
// Maple ivy on what is painted already; it hangs from `top` when `down`, otherwise it climbs from the ground.
export function vine(p, x0, x1, top, low, seed, { hex = '#c2502e', down = false, thick = .8 } = {}) {
  for (let y = top; y < low; y++) for (let x = x0; x <= x1; x++) {
    const u = Math.abs((x - (x0 + x1) / 2) / ((x1 - x0) / 2 + 1)), k = down ? 1 - (y - top) / (low - top) : (y - top) / (low - top), edge = (.25 + .75 * k) * (.65 + .5 * hash3((y + 400) >> 3, x > (x0 + x1) / 2 ? 1 : 2, seed))
    if (!p.body[(Math.round(y) + p.ay) * p.w + x + p.ax] || u > edge || hash3((x + 200) >> 1, (y + 400) >> 1, seed) > thick) continue
    const n = hash3((x + 200) >> 1, (y + 400) >> 1, seed + 1)
    p.set(x, y, K(n > .86 ? '#e2a13a' : n < .16 ? '#7d8a3c' : hex)[(x + y) % 3 === 0 ? 4 : n < .5 ? 2 : 3])
  }
}
export function chimney(p, x, y, w, h, hex = '#a9715c', cap = STONE) { face(p, x, y, w, h, brick(hex, 3), { eaves: 0, foot: false }); p.fill(x - 2, y - 3, w + 4, 4, cap, 4); p.fill(x - 2, y, w + 4, 1, cap, 1); p.fill(x + 2, y - 6, w - 4, 3, '#b8694c', 3) }
export function lamp(p, x, y, hex = IRON) { p.fill(x - 1, y - 3, 2, 3, hex, 1); p.fill(x - 3, y, 7, 8, hex, 1); p.fill(x - 2, y + 1, 5, 6, '#ffe08a', 4); p.fill(x - 2, y + 1, 2, 3, '#ffe08a', 5); p.fill(x - 4, y - 1, 9, 2, hex, 3) }
export function lantern(p, x, y, r, hex) { p.fill(x, y - r - 5, 1, 5, DARK, 1); p.ball(x, y, r, r * 1.1, hex, { lo: 2 }); for (let j = -r + 2; j < r; j += 3) for (let i = -r; i <= r; i++) dim(p, x + i, y + j, .88); p.fill(x - 2, y - r - 2, 5, 2, GOLD, 4); p.fill(x - 2, y + r, 5, 2, GOLD, 3); p.fill(x, y + r + 2, 1, 4, '#d2483f', 3) }
export const crate = (p, x, y, w = 15, h = 12, hex = '#c79a5c') => { p.fill(x, y - h, w, h, hex, 2); range(Math.floor(h / 4), k => p.fill(x + 1, y - h + 1 + k * 4, w - 2, 3, hex, k ? 3 : 4)); p.fill(x, y - h, 2, h, hex, 4); p.fill(x + w - 2, y - h, 2, h, hex, 1) }
