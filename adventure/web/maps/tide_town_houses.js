// The houses of Tide Town. Every one has its own walls, roof and doorstep, so you can tell who
// lives there. Origin: the ground in the middle of the door. `panes` are the windows that light up
// at night; tide_town.js draws their light, the smoke and what turns.
import { K, WOOD, DARK, GREY, STONE, CREAM, RED, BLUE, GOLD, STRAW, LEAF, IRON, BLEACH, TAN, clamp, hash3, bayer, rock } from './pix.js'

const INK = '#4a3a3c', TEAL = '#3f8f92', SLATE = '#5f7387', PLUM = '#8a5a86', ROSE = '#c9705f', AMBER = '#d98f3c', GLASS = '#7fb6c6', COPPER = '#5fa58f'
const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }

// ---- Walls ----
export function boards(p, x, y, w, h, hex, { upright = false, step = 5, seed = 1 } = {}) {
  const R = K(hex)
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    const a = upright ? i : j, b = upright ? j : i, k = Math.floor(a / step), e = a % step
    let v = 3 + (hash3(k, b >> 5, seed) < .28 ? -1 : 0) + (hash3(k, b >> 2, seed + 4) < .1 ? -1 : 0)
    if (e === 0) v = 4
    else if (e === step - 1) v = 1
    if (i < 3) v++
    if (i > w - 9) v--
    if (j < 5) v -= 1                       // under the eaves
    if (j > h - 5 && hash3(i >> 1, j, seed) < .5) v--
    p.set(x + i, y + j, R[clamp(v, 0, 5)])
  }
}
export function plaster(p, x, y, w, h, hex, seed = 1, stones = true) {
  const R = K(hex), S = K(STONE)
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    let v = 4 - (i > w * .72 ? 1 : 0) - (j < 5 ? 1 : 0) + (i < 3 ? 1 : 0)
    const n = hash3((x + i) >> 2, (y + j) >> 1, seed)
    if (n < .08) v--
    p.set(x + i, y + j, R[clamp(v, 1, 5)])
    // Places where the plaster has come off show the stones.
    if (stones && hash3((x + i + 60) >> 4, (y + j + 90) >> 3, seed + 9) < .1 && n > .15) p.set(x + i, y + j, S[(j % 4 === 3 || (i + (j >> 2) * 3) % 7 === 0) ? 1 : 4])
  }
}
export function masonry(p, x, y, w, h, hex, seed = 1, course = 6) {
  const R = K(hex)
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    const row = Math.floor(j / course), u = i + Math.floor(hash3(row, 3, seed) * 9), n = Math.floor(u / 10), e = u % 10, f = j % course, tone = hash3(n, row, seed)
    let v = f === course - 1 || e === 9 ? 1 : f === 0 || e === 0 ? 4 : 3
    if (v > 1) v += (tone < .25 ? -1 : tone > .82 ? 1 : 0) - (i > w * .75 ? 1 : 0)
    p.set(x + i, y + j, R[clamp(v, 0, 5)])
  }
}
const footing = (p, x0, x1, h = 7, hex = STONE) => masonry(p, x0, -h, x1 - x0, h, hex, 7, 4)
const beam = (p, x, y, w, h, hex = DARK) => { for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) p.set(x + i, y + j, K(hex)[(w > h ? j === 0 : i === 0) ? 4 : (w > h ? j === h - 1 : i === w - 1) ? 1 : hash3((x + i) >> 2, (y + j) >> 2, 4) < .2 ? 2 : 3]) }

// ---- Roofs ----
// Shingles in courses; `tile` picks the shape: scale (round), slate (square), thatch.
export function shingle(R, x, y, top, tile, seed, light = 0) {
  if (tile === 'thatch') {
    const strand = hash3(x + ((y - top) >> 3), (y - top) >> 3, seed), lay = (y - top) % 13
    return R[clamp(Math.round(3 + (strand - .5) * 2.4 + light - (lay > 10 ? 1.4 : 0) + (lay < 2 ? .8 : 0)), 0, 5)]
  }
  const h = tile === 'slate' ? 6 : 7, w = tile === 'slate' ? 9 : 8, row = Math.floor((y - top) / h), f = (y - top) % h, u = x + 400 + (row % 2) * (w >> 1), n = Math.floor(u / w), e = u % w, tone = hash3(n, row, seed)
  let v = 3 + light + (tone < .2 ? -1 : tone > .84 ? 1 : 0)
  if (tile === 'scale') {
    const d = Math.abs(e - w / 2 + .5), low = f - (4.6 - d * d * .22)
    if (low > 1.2) return R[clamp(Math.round(v) - 2, 0, 5)]
    if (low > .2) return R[clamp(Math.round(v) - 1, 0, 5)]
    if (f === 0) v--
    if (d < 1.5 && f < 3) v += .8
  } else {
    if (f === h - 1) return R[clamp(Math.round(v) - 2, 0, 5)]
    if (e === 0) v--
    if (f === 0) v--
    if (f === h - 2) v++
  }
  return R[clamp(Math.round(v), 0, 5)]
}
// A roof seen from its long side: ridge from a0 to a1 at y0, eaves from b0 to b1 at y1. sag bends
// the ridge, curl lifts the ends of the eaves.
export function longRoof(p, a0, a1, y0, b0, b1, y1, hex, { tile = 'scale', seed = 3, sag = 0, curl = 0, moss = 0 } = {}) {
  const R = K(hex), M = K('#7d9a52')
  for (let x = Math.min(a0, b0); x <= Math.max(a1, b1); x++) {
    const m = (x - (b0 + b1) / 2) / ((b1 - b0) / 2), top0 = y0 + sag * (1 - m * m), low = y1 - curl * m ** 4
    for (let y = Math.round(top0); y <= low; y++) {
      const k = (y - y0) / (y1 - y0), l = a0 + (b0 - a0) * k, r = a1 + (b1 - a1) * k
      if (x < l || x > r) continue
      let light = .55 - k * .7 - m * .55
      if (x < l + 2) light += 1
      if (x > r - 3) light -= 1.2
      let c = shingle(R, x, y - Math.round(sag * (1 - m * m)), y0, tile, seed, light)
      if (moss && hash3(x >> 2, y >> 1, seed + 7) < moss * k * (m < .3 ? 1 : .3)) c = M[hash3(x, y, 3) < .4 ? 2 : 3]
      if (low - y < 1) c = R[0]
      else if (low - y < 3) c = R[light > 0 ? 5 : 3]
      p.set(x, y, c)
    }
    // The shadow the eaves throw on the wall.
    for (let j = 1; j < 4; j++) { const n = (Math.round(low) + j + p.ay) * p.w + Math.round(x) + p.ax, o = n * 4; if (p.body[n]) for (let q = 0; q < 3; q++) p.data[o + q] = p.data[o + q] * .74 }
  }
  for (let x = a0 - 1; x <= a1 + 1; x++) { const m = (x - (b0 + b1) / 2) / ((b1 - b0) / 2), y = Math.round(y0 + sag * (1 - m * m)); for (let j = -2; j <= 1; j++) p.set(x, y + j, R[j === -2 ? 5 : j === 1 ? 1 : (x + 99) % 8 === 0 ? 1 : 4]) }
}
// A gable towards the street: its wall is painted by `face`, then two slopes as bands.
export function gable(p, cx, y0, half, y1, hex, face, { band = 7, over = 5, tile = 'scale', seed = 5 } = {}) {
  const R = K(hex), h = y1 - y0
  for (let y = y0; y <= y1; y++) { const q = half * (y - y0) / h; for (let x = -Math.floor(q); x <= q; x++) face(cx + x, y) }
  for (let y = y0 - band; y <= y1 + 2; y++) for (const s of [-1, 1]) {
    const q = half * (y - y0) / h
    for (let i = -1; i < band * half / h + 2; i++) {
      const u = q + i
      if (u < 0 || y > y1 + 2 - (i < 1 ? 1 : 0)) continue
      if (u > half + over) continue
      const v = i < 1 ? (s < 0 ? 5 : 3) : i > band * half / h ? (s < 0 ? 2 : 0) : (Math.floor((y + i * h / half) / 4) + 40) % 2 ? (s < 0 ? 4 : 2) : (s < 0 ? 3 : 1)
      p.set(cx + s * u, y, R[v])
    }
  }
}

// ---- Openings ----
export function pane(p, x, y, w, h, { frame = CREAM, bars = 1, glass = GLASS, round = false, sill = true } = {}) {
  const F = K(frame), G = K(glass)
  for (let j = -2; j < h + 2; j++) for (let i = -2; i < w + 2; i++) {
    const u = (i + .5 - w / 2) / (w / 2 + 2), v = (j + .5 - h / 2) / (h / 2 + 2), out = round ? u * u + v * v > 1 : round === null && j < w / 2 && u * u + ((j + 2 - w / 2 - 2) / (w / 2 + 2)) ** 2 > 1 && j < w / 2 - 1
    if (out) continue
    const inner = round ? u * u + v * v < .68 : i >= 0 && j >= 0 && i < w && j < h
    if (!inner) { p.set(x + i, y + j, F[j < 0 || i < 0 ? 5 : 2]); continue }
    let g = 2 - (j < 2 ? 1 : 0) + ((i + j) % 11 < 3 && i + j < w + h - 5 ? 2 : (i + j) % 11 < 5 ? 1 : 0)
    p.set(x + i, y + j, G[clamp(g, 0, 5)])
  }
  range(bars, k => { const u = Math.round((k + 1) * w / (bars + 1)); for (let j = 0; j < h; j++) p.set(x + u - (w % 2 ? 0 : 1), y + j, F[4]) })
  if (bars) for (let i = 0; i < w; i++) p.set(x + i, y + (h >> 1) - 1, F[4])
  if (sill && !round) { p.fill(x - 3, y + h + 2, w + 6, 2, frame, 5); p.fill(x - 3, y + h + 4, w + 6, 1, frame, 1) }
}
export function shutters(p, x, y, w, h, hex) { for (const u of [x - 8, x + w + 3]) { for (let j = 0; j < h + 2; j++) for (let i = 0; i < 5; i++) p.set(u + i, y - 1 + j, K(hex)[i === 0 ? 4 : i === 4 ? 1 : j % 3 === 2 ? 2 : 3]); p.fill(u, y - 1, 5, 1, hex, 5) } }
export function flowerbox(p, x, y, w, colours, seed = 1) {
  p.plank(x, y + 2, w, 4, DARK)
  for (let i = 0; i < w; i++) { const h = 1 + hash3(i, 1, seed) * 3; range(Math.round(h), j => p.set(x + i, y + 1 - j, K(LEAF)[hash3(i, j, seed) < .4 ? 4 : 2])); if (hash3(i, 5, seed) < .4) { p.set(x + i, y - h, K(colours[i % colours.length])[4]); p.set(x + i + 1, y - h, K(colours[i % colours.length])[3]) } if (hash3(i, 6, seed) < .25) range(3, j => p.set(x + i, y + 3 + j, K(LEAF)[3])) }
}
export function door(p, x, y, w, h, hex, { arch = false, window = true, trim = CREAM } = {}) {
  for (let j = -3; j < h; j++) for (let i = -3; i < w + 3; i++) {
    const u = (i + .5 - w / 2), top = arch ? w / 2 : 0, r = Math.hypot(u, j - top)
    const cut = arch && j < top
    if (cut && r > w / 2 + 3) continue
    const inside = cut ? r <= w / 2 : i >= 0 && i < w && j >= 0
    if (!inside) { p.set(x + i, y + j, K(trim)[i < 1 || j < 0 && u < 0 ? 4 : 2]); continue }
    p.set(x + i, y + j, K(hex)[i % 4 === 3 ? 1 : i % 4 === 0 ? 4 : 3 - (j < 3 ? 1 : 0)])
  }
  // No two doors alike: what is let into the wood says who lives behind it.
  const m = x + (w >> 1), t = y + (arch ? 6 : 4)
  if (window === true || window === 'pane') { p.fill(x + 3, t, w - 6, 7, GLASS, 1); p.fill(x + 3, t, w - 7, 2, GLASS, 4) }
  if (window === 'round') { p.ball(m - .5, t + 4, 5, 5, GOLD, { flat: .5 }); p.ball(m - .5, t + 4, 3.4, 3.4, GLASS, { flat: .6 }) }
  if (window === 'lens') { p.ball(m - .5, t + 4, 5, 5, DARK, { flat: 1 }); p.ball(m - .5, t + 4, 3.6, 3.6, GOLD); p.ball(m - .5, t + 4, 2.2, 2.2, '#28405e'); p.set(m - 2, t + 3, [240, 250, 255]) }
  if (window === 'slats') range(4, k => { p.fill(x + 3, t + k * 4, w - 6, 3, hex, 5); p.fill(x + 3, t + 2 + k * 4, w - 6, 1, hex, 0) })
  if (window === 'fan') { for (let k = -5; k <= 5; k++) for (let j = 0; j < 6; j++) if (k * k + (5 - j) ** 2 < 30) p.set(m + k, y + 3 + j, K(Math.abs(k) % 3 === 0 ? CREAM : '#ffd98a')[j < 2 ? 5 : 3]) }
  if (window === 'heart') { p.fill(m - 3, t + 1, 2, 2, DARK, 0); p.fill(m + 1, t + 1, 2, 2, DARK, 0); p.fill(m - 3, t + 2, 6, 2, DARK, 0); p.fill(m - 2, t + 4, 4, 1, DARK, 0); p.fill(m - 1, t + 5, 2, 1, DARK, 0) }
  if (window === 'wreath') { for (let a = 0; a < 6.28; a += .5) p.ball(m - .5 + Math.cos(a) * 4, t + 5 + Math.sin(a) * 4, 1.8, 1.8, LEAF, { noise: .4 }); p.fill(m - 2, t + 8, 4, 2, RED, 4) }
  if (window === 'half') { p.fill(x, y + (h >> 1) - 1, w, 1, hex, 0); p.fill(x, y + (h >> 1), w, 1, hex, 5); p.fill(x + 3, t, w - 6, 6, GLASS, 2); p.fill(m - 1, t, 1, 6, trim, 4); p.fill(x + 3, t + 3, w - 6, 1, trim, 4) }
  if (window === 'knocker') { p.ball(m - .5, t + 5, 3, 3, GOLD, { flat: .4 }); p.ball(m - .5, t + 5, 1.4, 1.4, hex, { flat: 1, lo: 2 }); for (const v of [y + 3, y + h - 8]) p.fill(x + 1, v, w - 2, 2, IRON, 2) }
  p.fill(x + w - 4, y + (h >> 1) + 2, 2, 2, GOLD, 5)
  p.fill(x - 4, -3, w + 8, 3, STONE, 4); p.fill(x - 4, -1, w + 8, 1, STONE, 2); p.fill(x - 6, 0, w + 12, 3, STONE, 3); p.fill(x - 6, 2, w + 12, 1, STONE, 1)
}
// A striped awning, sagging a little, with a scalloped rim.
export function awning(p, x, y, w, h, a, b = CREAM, stripe = 6) {
  for (let i = 0; i < w; i++) {
    const s = Math.floor(i / stripe) % 2 ? b : a, e = (i % stripe) - stripe / 2 + .5, drop = Math.round(3.2 - e * e * .32)
    for (let j = 0; j < h + drop; j++) { const out = Math.round(j * .25); p.set(x + i + (i > w / 2 ? out : -out), y + j, K(s)[j < 2 ? 5 : j < h * .55 ? 4 : j < h ? 3 : 2]) }
  }
  for (let i = -2; i < w + 2; i++) for (let j = 0; j < 4; j++) { const n = (y + h + 4 + j + p.ay) * p.w + x + i + p.ax; if (p.body[n]) for (let q = 0; q < 3; q++) p.data[n * 4 + q] *= .8 }
}
export function chimney(p, x, y, w, h, hex = '#a9715c') { masonry(p, x, y, w, h, hex, 3, 5); p.fill(x - 2, y - 3, w + 4, 4, STONE, 4); p.fill(x - 2, y, w + 4, 1, STONE, 1); p.fill(x + 2, y - 5, w - 4, 2, '#3b3236', 1) }
export function ivy(p, x, y0, y1, w, seed = 1) { for (let y = y0; y < y1; y++) for (let i = -w; i <= w; i++) { const q = w * (.4 + .6 * hash3(y >> 2, 1, seed)) * (.35 + .65 * (y - y0) / (y1 - y0)); if (Math.abs(i) <= q && hash3((x + i) >> 1, y >> 1, seed) < .8) p.set(x + i, y, K('#5c8f48')[hash3(x + i, y, seed) < .2 ? 5 : hash3((x + i) >> 1, y >> 1, seed + 1) < .45 ? 2 : 3]) } }
export const bush = (p, x, y, r, seed, hex = LEAF, bloom) => { p.leaves([[x, y - r * .6, r], [x - r * .8, y - r * .35, r * .65], [x + r * .8, y - r * .35, r * .65]], hex, seed); if (bloom) range(Math.round(r), k => { const a = x + (hash3(k, 1, seed) - .5) * r * 2.4, b = y - r * .3 - hash3(k, 2, seed) * r; p.fill(a, b, 2, 2, bloom, 4); p.set(a, b, K(bloom)[5]) }) }
export const barrel = (p, x, y, hex = WOOD) => { for (let j = 0; j < 17; j++) { const w = 6 + Math.sin(j / 16 * Math.PI) * 2; p.post(x - w, y - j, Math.round(w * 2), 1, hex, .1) } p.fill(x - 7, y - 4, 14, 2, IRON, 2); p.fill(x - 7, y - 13, 14, 2, IRON, 3); p.ball(x, y - 17, 6, 2, DARK, { flat: 1, lo: 1 }) }
export const crate = (p, x, y, w = 15, h = 12, hex = TAN) => { p.fill(x, y - h, w, h, hex, 2); p.fill(x + 1, y - h + 1, w - 2, 3, hex, 4); p.fill(x + 1, y - h + 5, w - 2, 3, hex, 3); p.fill(x + 1, y - 3, w - 2, 2, hex, 3); p.fill(x, y - h, 2, h, hex, 4); p.fill(x + w - 2, y - h, 2, h, hex, 1) }
export const float = (p, x, y, r, hex) => { p.ball(x, y, r, r, hex); p.line(x - r, y, x + r, y, CREAM, 3); p.line(x, y - r - 4, x, y - r, BLEACH, 2) }

function mirror(p) {
  const q = new Uint32Array(p.data.buffer), last = p.ax * 2
  for (let y = 0; y < p.h; y++) {
    const row = q.slice(y * p.w, (y + 1) * p.w), body = p.body.slice(y * p.w, (y + 1) * p.w)
    for (let x = 0; x < p.w; x++) { q[y * p.w + x] = row[last - x] || 0; p.body[y * p.w + x] = body[last - x] || 0 }
  }
}
// ---- The houses ----
const HOUSES = {}

// The research house: white boards bleached by salt, a slate roof with a copper dome, instruments.
HOUSES.tide_lab = { size: [152, 150, 76, 140], panes: [[-46, -34, 14, 14], [28, -34, 14, 14], [-7, -72, 14, 14, 'round'], [47, -25, 16, 20]], paint: p => {
  boards(p, -54, -46, 100, 46, '#e6e4d6', { seed: 2 }); footing(p, -54, 46)
  range(3, k => beam(p, [-55, -2, 44][k], -46, 3, 40, '#cfcab8'))
  // Glass house on the right for seedlings.
  for (let y = -34; y < 0; y++) for (let x = 44; x < 68; x++) p.set(x, y, K('#a8d3c6')[(x - 44) % 8 === 0 || y % 12 === 0 || y > -5 ? 5 : (x + y + 60) % 9 < 3 ? 4 : 2])
  bush(p, 52, -5, 6, 3); bush(p, 61, -5, 5, 4, '#7fae4c', ROSE); for (let y = 0; y < 13; y++) for (let x = 44; x < 71 - y * .4; x++) p.set(x - 1, -34 - y, K('#a8d3c6')[(x + y) % 8 === 0 || y === 12 ? 5 : 3 + ((x + y) % 11 < 3 ? 1 : 0)]); p.fill(43, -5, 26, 5, STONE, 3); p.fill(43, -5, 26, 1, STONE, 5)
  // The copper dome with its slit and telescope stands behind the ridge.
  masonry(p, 14, -100, 32, 18, '#cfc6b4', 5)
  for (let y = -24; y <= 0; y++) for (let x = -19; x <= 19; x++) { const u = x / 19, w = y / 24; if (u * u + w * w > 1) continue; const rib = Math.abs((Math.asin(clamp(u / Math.sqrt(1 - w * w * .999), -1, 1)) * 4 + 20) % 1); p.set(30 + x, -98 + y, K(COPPER)[clamp(Math.round(3.6 - u * 1.4 - w * .9 - (rib < .12 ? 1.2 : 0) + (hash3(x >> 1, y >> 1, 3) - .5) * .7), 0, 5)]) }
  p.poly([[25, -121], [33, -122], [36, -98], [27, -98]], '#2f3a46', 1); p.line(31, -108, 45, -124, GOLD, 3, 5); p.line(30, -109, 44, -125, GOLD, 5, 2); p.ball(46, -125, 3.5, 3.5, GOLD, { flat: .5 })
  p.fill(10, -99, 40, 3, COPPER, 4); p.fill(10, -96, 40, 1, COPPER, 1)
  longRoof(p, -46, 40, -88, -63, 53, -43, SLATE, { tile: 'slate', seed: 8, curl: 2 })
  // A big gable with a round window over the door.
  gable(p, -1, -90, 25, -46, SLATE, (x, y) => p.set(x, y, K('#e6e4d6')[(y + 90) % 5 === 4 ? 2 : x < -4 ? 5 : 4]), { band: 6 })
  pane(p, -8, -73, 14, 14, { round: true, frame: GOLD, bars: 1 })
  pane(p, -46, -34, 14, 14, { bars: 1 }); shutters(p, -46, -34, 14, 14, COPPER); flowerbox(p, -49, -16, 20, [CREAM, BLUE], 3)
  pane(p, 24, -34, 14, 14, { bars: 1 }); shutters(p, 24, -34, 14, 14, COPPER); flowerbox(p, 21, -16, 20, [GOLD, CREAM], 5)
  door(p, -9, -30, 17, 30, COPPER, { window: 'round', arch: true, trim: '#cfcab8' })
  // Rain gauge, a mast for the wind cups (they turn, see tide_town.js) and a chalk board of tides.
  p.post(-41, -122, 2, 36, IRON, 0); p.fill(-46, -112, 12, 1, IRON, 3); p.post(-60, -20, 3, 20, WOOD); p.fill(-62, -27, 7, 9, GLASS, 4); p.fill(-61, -22, 5, 4, BLUE, 3)
  p.fill(12, -20, 10, 14, DARK, 3); p.fill(13, -19, 8, 11, '#3c5450', 2); p.line(14, -13, 16, -16, CREAM, 4); p.line(16, -16, 20, -11, CREAM, 4); p.fill(14, -9, 5, 1, CREAM, 3)
  p.edge().shadow(4, 1, 68, 9)
} }
// The photo studio: a plum mansard roof with a skylight, and a gable that looks like a camera.
HOUSES.tide_photo = { size: [148, 142, 74, 132], panes: [[-52, -34, 28, 24], [24, -34, 14, 16], [-10, -71, 20, 20, 'round'], [-50, -76, 22, 14]], paint: p => {
  plaster(p, -57, -48, 114, 48, '#eadbc6', 3); footing(p, -57, 57, 8, '#a58f8a')
  for (const x of [-58, -20, 17, 54]) beam(p, x, -48, 4, 42, '#7a5468')
  chimney(p, 38, -106, 11, 26, '#a07a86')
  longRoof(p, -50, 50, -90, -65, 65, -45, PLUM, { tile: 'scale', seed: 4, curl: 5 })
  // Skylight for the studio.
  p.poly([[-49, -78], [-25, -78], [-27, -58], [-54, -58]], '#a9d0d8', (x, y) => ((x + 60 - (y + 78) * -.15) % 8 < 1 || y === -68 ? 5 : (x + y + 200) % 13 < 5 ? 4 : 2)); p.line(-50, -79, -25, -79, CREAM, 4, 2); p.line(-55, -57, -26, -57, CREAM, 2, 2)
  gable(p, 0, -96, 30, -48, PLUM, (x, y) => p.set(x, y, K('#5b4a5e')[x < -8 ? 4 : x > 10 ? 2 : 3]), { band: 6 })
  // The lens: rings of brass and glass, a flash lamp beside it.
  p.ball(0, -61, 15, 15, GOLD, { flat: .3 }); p.ball(0, -61, 12.5, 12.5, '#3b3440', { flat: .5 }); p.ball(0, -61, 10, 10, '#4f86a8'); p.ball(1, -60, 6, 6, '#28405e'); p.ball(-4, -65, 2.5, 2, '#f4fbff', { flat: 1, lo: 5 }); p.fill(3, -57, 2, 2, '#bfe4f0', 4)
  p.fill(15, -56, 7, 6, CREAM, 5); p.fill(16, -55, 5, 4, '#fff3b8', 5)
  // Display window with framed pictures and a dressed stand.
  p.fill(-55, -37, 34, 30, DARK, 2); p.fill(-53, -35, 30, 25, '#f3dfae', 4); p.fill(-53, -35, 30, 3, '#f3dfae', 2)
  const photo = (x, y, w, h, sky, sea) => { p.fill(x - 1, y - 1, w + 2, h + 2, DARK, 3); p.fill(x, y, w, h, sky, 4); p.fill(x, y + (h >> 1), w, h - (h >> 1), sea, 3) }
  photo(-51, -31, 8, 6, '#bfe0ea', BLUE); photo(-51, -21, 7, 8, '#f6c98a', '#7a5c86'); photo(-41, -32, 6, 8, '#e8dcc4', LEAF); p.post(-46 + 1, -30, 2, 2, CREAM, 0)
  p.post(-30, -14, 2, 5, DARK); p.poly([[-33, -26], [-26, -26], [-23, -13], [-36, -13]], '#e58fa8', x => x < -30 ? 5 : 3); p.fill(-32, -30, 5, 4, '#e58fa8', 3); p.fill(-33, -22, 8, 1, CREAM, 5); p.fill(-53, -11, 30, 2, WOOD, 4)
  awning(p, -57, -41, 38, 9, '#9a6b9c')
  pane(p, 24, -34, 14, 16, { frame: '#f0e2cf' }); shutters(p, 24, -34, 14, 16, '#8a6a94'); flowerbox(p, 20, -14, 22, ['#e58fa8', '#b79cf0'], 6)
  door(p, -9, -31, 18, 31, '#7a5468', { window: 'lens', arch: true, trim: '#cdb9a6' })
  ivy(p, 55, -50, -4, 4, 6); bush(p, 47, 1, 7, 2, LEAF, '#e58fa8')
  p.edge().shadow(4, 1, 66, 9)
} }
// The tackle shop: tarred driftwood, a crooked sea-green roof and everything that floats.
HOUSES.tide_tackle = { size: [156, 136, 78, 126], panes: [[-48, -33, 18, 14], [27, -33, 18, 14], [-6, -70, 12, 11]], paint: p => {
  boards(p, -56, -45, 112, 45, '#a5917a', { upright: true, step: 7, seed: 5 }); footing(p, -56, 56, 5, '#7f7a74')
  chimney(p, -42, -103, 10, 26, '#8d857c')
  longRoof(p, -50, 48, -88, -66, 65, -42, TEAL, { tile: 'slate', seed: 12, sag: 4, curl: 1, moss: .35 })
  // Patches of new planks on the roof.
  for (const [x, y, w] of [[28, -73, 17], [-40, -60, 13]]) { range(3, k => p.plank(x + k, y + k * 4, w, 4, BLEACH, 4)); p.set(x + 2, y + 1, K(IRON)[1]); p.set(x + w - 3, y + 5, K(IRON)[1]) }
  gable(p, 0, -88, 22, -51, TEAL, (x, y) => p.set(x, y, K('#a5917a')[(x + 70) % 7 === 6 ? 1 : x < -3 ? 4 : 3]), { band: 6 })
  pane(p, -6, -69, 12, 11, { frame: BLEACH })
  pane(p, -48, -33, 18, 14, { frame: BLEACH, bars: 2 }); pane(p, 28, -33, 18, 14, { frame: BLEACH, bars: 2 })
  // Rods and lures in the windows.
  for (const [x, c] of [[-44, RED], [-38, GOLD], [-34, BLUE], [32, GOLD], [38, RED], [42, '#4faf8f']]) { p.line(x, -32, x, -25, CREAM, 4); p.ball(x, -23, 1.6, 2.4, c) }
  door(p, -9, -31, 18, 31, '#4f7f86', { window: 'slats', trim: BLEACH })
  // Crossed oars and a wooden fish over the door.
  p.line(-20, -36, 18, -50, WOOD, 4, 2); p.line(20, -36, -18, -50, WOOD, 3, 2); p.ball(-22, -35, 3, 4, CREAM); p.ball(22, -35, 3, 4, CREAM)
  // Net under the eaves with glass floats.
  for (let x = 22; x < 60; x++) { const low = -39 + 15 * Math.sin((x - 22) / 38 * Math.PI) ** .7; for (let y = -41; y < low; y++) if ((x + y + 90) % 5 === 0 || (x - y + 90) % 5 === 0 || y > low - 1.2) p.set(x, y, K('#c9b48a')[3]) }
  float(p, 30, -24, 4, '#5fb0a8'); float(p, 42, -20, 5, '#e0704f'); float(p, 53, -25, 3.5, '#e8c04a')
  p.line(-62, -46, -74, -46, DARK, 3, 2); p.line(-72, -45, -72, -40, IRON, 2); p.line(-65, -45, -65, -40, IRON, 2)
  p.ball(-68, -35, 7, 4.5, '#5b93b5'); p.poly([[-62, -35], [-57, -40], [-57, -30]], '#5b93b5', 2); p.set(-72, -36, [30, 30, 40]); p.fill(-69, -38, 5, 1, '#5b93b5', 5)
  barrel(p, -46, 1); p.line(-50, -16, -56, -44, WOOD, 4); p.line(-46, -16, -48, -47, WOOD, 3); p.line(-42, -16, -40, -44, WOOD, 4); crate(p, 34, 1, 17, 12, BLEACH); p.ball(39, -13, 3, 2, IRON); p.ball(45, -13, 3, 2, IRON)
  p.edge().shadow(3, 1, 66, 9)
} }
// The bakery: golden tiles baked like a crust, a brick oven growing out of the side.
HOUSES.tide_bakery = { size: [156, 146, 76, 136], panes: [[20, -33, 30, 18], [-34, -34, 12, 14], [-7, -73, 16, 13]], paint: p => {
  plaster(p, -54, -46, 100, 46, '#f0dcb4', 5); footing(p, -54, 46, 7, '#b09880')
  for (const x of [-55, -17, 14, 42]) beam(p, x, -46, 4, 40, '#9a6240'); beam(p, -54, -46, 98, 4, '#9a6240')
  // Oven: a round brick belly with its mouth glowing, and a tall chimney.
  chimney(p, 47, -118, 16, 76, '#b86f52')
  for (let y = -44; y <= 0; y++) for (let x = 40; x <= 72; x++) { const u = (x - 56) / 16.5, w = Math.min(0, y + 24) / 21; if (u * u + w * w > 1) continue; const row = Math.floor((y + 60) / 5), f = (y + 60) % 5; p.set(x, y, K('#b86f52')[clamp((f === 4 || (x + (row % 2) * 4) % 8 === 0 ? 1 : 3) + (u < -.35 ? 1 : u > .4 ? -1 : 0), 0, 5)]) }
  p.ball(56, -14, 8, 9, '#3a2622', { flat: 1, lo: 1 }); p.fill(48, -13, 16, 8, '#3a2622', 1); p.ball(56, -9, 6, 4, '#ef8a35', { lo: 3 }); p.ball(56, -8, 4, 2.5, '#ffd766', { lo: 4 }); p.fill(46, -5, 20, 3, STONE, 4)
  longRoof(p, -44, 38, -90, -64, 53, -43, AMBER, { tile: 'scale', seed: 9, sag: -5, curl: 4 })
  gable(p, -1, -92, 24, -50, AMBER, (x, y) => p.set(x, y, K('#f0dcb4')[x < -4 ? 5 : 4]), { band: 6 })
  pane(p, -9, -73, 16, 13, { bars: 1, frame: '#9a6240' }); flowerbox(p, -11, -58, 20, [RED, CREAM], 8)
  // Bay window full of bread.
  p.fill(-53, -36, 36, 26, '#9a6240', 2); p.fill(-51, -34, 32, 21, '#ffe9b0', 4); p.fill(-51, -34, 32, 3, '#ffe9b0', 2); p.fill(-51, -23, 32, 2, WOOD, 4); p.fill(-51, -13, 32, 3, WOOD, 4)
  for (const [x, y, a, b, c] of [[-46, -26, 4, 2.6, '#c98a43'], [-37, -26, 3.4, 2.8, '#dda253'], [-28, -26, 5, 2.4, '#b9763a'], [-47, -16, 3, 2.6, '#dda253'], [-40, -16, 3, 2.6, '#c98a43'], [-32, -17, 3.4, 3.4, '#e6b566'], [-24, -16, 3, 2.6, '#c98a43']]) { p.ball(x, y, a, b, c); p.line(x - 1, y - 1, x + 1, y - 2, CREAM, 4) }
  awning(p, -57, -42, 43, 9, RED); pane(p, 22, -34, 12, 14, { frame: '#9a6240' }); flowerbox(p, 18, -16, 20, [GOLD, RED], 4)
  door(p, -9, -31, 18, 31, '#a5522f', { window: 'fan', arch: true, trim: '#d9b98a' })
  // A golden pretzel on an iron arm and a rack with trays.
  p.line(13, -41, 25, -41, IRON, 2, 2); for (let a = 0; a < 6.28; a += .14) { p.ball(17 + Math.cos(a) * 3.4, -34 + Math.sin(a) * 3.4, 1.4, 1.4, GOLD); p.ball(23 + Math.cos(a) * 3.4, -34 + Math.sin(a) * 3.4, 1.4, 1.4, GOLD) }
  barrel(p, -48, 2, TAN); p.ball(-48, -17, 6, 3, '#f7efdf'); p.poly([[-37, 1], [-23, 1], [-25, -12], [-35, -12]], '#eadfc8', x => x < -31 ? 5 : 3); p.fill(-33, -8, 6, 1, RED, 3); p.fill(-34, -14, 8, 3, '#eadfc8', 4)
  mirror(p)   // the oven is on the left when you come in, so it is on the left outside too
  p.edge().shadow(-5, 1, 68, 9)
} }
// The lighthouse: tapering, whitewashed, two red bands, a gallery and a lantern with a copper cap.
HOUSES.tide_light = { size: [120, 214, 58, 200], panes: [[-4, -66, 8, 11], [-4, -108, 7, 10], [28, -22, 9, 10]], paint: p => {
  for (let i = 0; i < 9; i++) rock(p, -36 + i * 9, -2 - (i % 2) * 2, 9, 7, '#9a8f84', i + 2)
  // The keeper's lean-to.
  plaster(p, 12, -30, 34, 30, '#e9e0cc', 6); longRoof(p, 10, 38, -45, 8, 51, -28, RED, { tile: 'slate', seed: 3 }); pane(p, 28, -22, 9, 10, { frame: WOOD }); flowerbox(p, 25, -9, 16, [RED, CREAM], 2)
  const half = y => 16 + (-y / 150) ** .8 * -5.5 + (y > -14 ? (y + 14) * .32 : 0), W = K('#f3ecdd'), B = K('#cf5040'), S = K('#a99f92')
  for (let y = -150; y <= 0; y++) for (let x = -Math.floor(half(y)); x <= half(y); x++) {
    const u = x / half(y), band = y < -120 && y > -142 || y < -76 && y > -98 || y < -34 && y > -54, row = Math.floor((y + 160) / 6), f = (y + 160) % 6, n = Math.floor((Math.asin(clamp(u, -1, 1)) * 5 + 20) + (row % 2) * .5), e = (Math.asin(clamp(u, -1, 1)) * 5 + 20 + (row % 2) * .5) % 1
    let v = 4.4 - (u + .25) ** 2 * 3 - (u > .3 ? 1 : 0) + (hash3(n, row, 5) - .5) * .8 - (f === 5 || e < .08 ? .8 : 0)
    if (y > -16) { p.set(x, y, S[clamp(Math.round(v - .6 - (f === 5 || e < .12 ? 1 : 0)), 0, 5)]); continue }
    if (hash3((x + 30) >> 1, (y + 200) >> 3, 9) < .05) v -= 1
    p.set(x, y, (band ? B : W)[clamp(Math.round(v), 0, 5)])
  }
  for (const y of [-66, -108]) pane(p, -4, y, 8, 11, { frame: STONE, round: null, bars: 1, sill: false })
  // Gallery with a rail.
  p.fill(-17, -153, 35, 4, STONE, 4); p.fill(-17, -150, 35, 2, STONE, 1); range(6, k => p.line(-14 + k * 6, -149, -11 + k * 4.6, -143, STONE, 2, 2))
  p.fill(-9, -178, 19, 25, '#ffeaa0', 4); for (let y = -178; y < -153; y++) for (let x = -9; x < 10; x++) { if ((x + 9) % 6 === 0 || y === -166) p.set(x, y, K(IRON)[2]); else if ((x + y + 200) % 13 < 3) p.set(x, y, [255, 252, 230]) }
  p.ball(0, -166, 4, 6, '#ffd45a', { lo: 3 })
  for (let x = -18; x <= 18; x += 4) p.line(x, -163, x, -153, IRON, 3); p.fill(-18, -164, 37, 2, IRON, 4)
  for (let y = -194; y <= -178; y++) { const q = 2 + 11.5 * Math.sqrt((y + 195) / 17); for (let x = -q; x <= q; x++) p.set(x, y, K(COPPER)[clamp(Math.round(4 - x / q * 1.6 - (Math.round(x) % 5 === 0 ? 1 : 0)), 0, 5)]) }
  p.fill(-15, -179, 31, 3, COPPER, 4); p.fill(-15, -176, 31, 1, COPPER, 1); p.ball(0, -196, 2.4, 2.4, GOLD)
  door(p, -8, -28, 16, 28, '#3f7a86', { window: 'knocker', arch: true, trim: STONE }); p.post(-20, -26, 2, 26, IRON, 0); p.fill(-24, -32, 9, 8, IRON, 2); p.fill(-22, -30, 5, 5, '#ffe08a', 4)
  p.edge().shadow(6, 1, 46, 10)
} }

// The Tide gym: a white boathouse under a breaking wave. The wave is painted along its own curves:
// foam on the crest, light water below it, dark streaks that run up into the curl.
const SEA = '#3f9dbb', FOAM = '#eefaf6'
const crest = x => x > 30 ? crest(30) + (x - 30) ** 1.5 * .32 : -78 - 7 * Math.sin((x + 78) / 15) - Math.max(0, x + 22) ** 1.45 * .11
HOUSES.gym_tide = { size: [196, 172, 92, 160], plate: [62, 'blue'], lamps: [[-47, -34, 34, '#ffd58a'], [47, -34, 34, '#ffd58a'], [0, -34, 30, '#9fe6ee']], panes: [], paint: p => {
  const S = K(SEA), W = K(FOAM)
  boards(p, -64, -62, 128, 62, '#e6e8da', { step: 6, seed: 12 }); boards(p, -64, -26, 128, 18, '#4f9fb0', { upright: true, step: 7, seed: 5 })
  p.fill(-64, -28, 128, 2, CREAM, 5); p.fill(-64, -26, 128, 1, '#4f9fb0', 0); footing(p, -65, 65, 8, '#8f9a9c')
  for (const x of [-66, -27, 24, 62]) beam(p, x, -62, 5, 56, '#5d7f92')
  // Portholes half under water, with a small fish in one of them.
  for (const x of [-45, 45]) {
    p.ball(x, -44, 13, 13, GOLD, { flat: .5 }); p.ball(x, -44, 10.5, 10.5, '#2c6f8c', { flat: 1 })
    for (let j = -10; j <= 10; j++) for (let i = -10; i <= 10; i++) { if (i * i + j * j > 98) continue; const top = -1 + Math.sin(i * .7 + x) * 1.2; p.set(x + i, -44 + j, j < top ? K('#a9dfe6')[i + j < -7 ? 5 : 4] : j < top + 1 ? W[5] : S[j > 5 ? 1 : 2]) }
    range(6, k => { const a = k * Math.PI / 3 + .5; p.set(x + Math.cos(a) * 11.8, -44 + Math.sin(a) * 11.8, K(GOLD)[1]) })
  }
  p.ball(-43, -39, 3, 2, '#f08a4a', { lo: 3 }); p.poly([[-47, -41], [-45, -39], [-47, -37]], '#f08a4a', 3); p.fill(49, -40, 1, 4, LEAF, 3); p.fill(51, -41, 1, 6, LEAF, 2)
  // Doors with round windows under a scallop shell.
  p.fill(-20, -42, 41, 42, INK, 1); for (const x of [-18, 1]) { boards(p, x, -40, 18, 40, '#2f7f98', { upright: true, step: 6, seed: x + 30 }); p.ball(x + 8.5, -25, 5, 5, GOLD); p.ball(x + 8.5, -25, 3.6, 3.6, '#bfeff0', { lo: 4 }); p.fill(x + 1, -8, 16, 5, GOLD, 3); p.fill(x + 1, -8, 16, 1, GOLD, 5) }
  p.fill(-3, -20, 2, 7, GOLD, 4); p.fill(2, -20, 2, 7, GOLD, 4)
  for (let y = -64; y <= -38; y++) for (let x = -25; x <= 25; x++) {
    const a = Math.atan2(-37 - y, x), d = Math.hypot(x, (y + 37) * .98), k = a / Math.PI * 9, e = Math.abs(k - Math.floor(k) - .5), edge = 24.5 - e * e * 9
    if (d > edge || y > -39 && Math.abs(x) > 24) continue
    p.set(x, y, K('#f2a48e')[clamp(Math.round(4.6 - e * 5.2 - (d < 8 ? .8 : 0) + (d > edge - 3 ? 1 : 0) - (Math.round(d) % 7 === 0 ? .7 : 0) - x / 40), 0, 5)])
  }
  p.ball(0, -39, 5, 4, '#f7d9c2')
  // The body of the wave.
  const cx = 53, cy = -104
  for (let x = -75; x <= 64; x++) for (let y = Math.floor(crest(x)); y <= -58; y++) {
    const top = y - crest(x), q = top / (-58 - crest(x)), d = Math.hypot(x - cx, y - cy), back = 47 + Math.sin(clamp((y + 104) / 46, 0, 1) * 1.7) * 17
    if (x > back || x < -71 && y > -61 || x > 30 && d < 10) continue
    const flow = Math.sin(top * .52 - x * .035 + Math.sin(x / 13) * 1.2 + hash3(x >> 3, 3, 8) * .6)
    let v = 4.3 - q * 3 + (flow > .72 ? 1.3 : flow < -.8 ? -.9 : 0) + (bayer(x + 100, y + 200) - .5) * .7
    // The curl grows out of the body: its streaks run on for a while.
    const u = (27 - d) / 19, turn = Math.atan2(y - cy, cx - x)
    if (y >= cy && x > 20 && u > .06 && turn < 1.15) v += clamp((1.15 - turn) * 3, 0, 1) * (4.4 - u * 3.4 + (Math.sin(u * 13 - turn * .8) > .7 ? 1 : 0) - v)
    if (x > back - 3) v += 1.4
    p.set(x, y, x < 31 && top < 2.4 + hash3(x >> 1, 2, 4) * 2.2 ? W[top < 1 ? 5 : 4] : S[clamp(Math.round(v), 0, 5)])
  }
  // Its curl: a ring that narrows to a foaming tip.
  for (let y = -34; y <= 34; y++) for (let x = -34; x <= 34; x++) {
    const d = Math.hypot(x, y); let a = Math.atan2(y, x) + Math.PI   // 0 at the left, clockwise over the top
    const k = a / (Math.PI * 1.62); if (k > 1) continue
    const out = 27 - k * k * 7 + (hash3(Math.floor(a * 9), 1, 6) - .5) * 1.6, thick = 19 - k * 12, inn = out - thick
    if (d > out || d < inn) continue
    const u = (out - d) / thick, streak = Math.sin(u * 13 + a * .8)
    const v = u < .2 ? null : 4.4 - u * 3.4 + (streak > .7 ? 1 : streak < -.8 ? -.8 : 0) + (bayer(x + 100, y + 200) - .5) * .6
    p.set(cx + x, cy + y, v === null || k > .9 ? W[k > .9 && hash3(x >> 1, y >> 1, 3) < .3 ? 3 : u < .1 ? 5 : 4] : S[clamp(Math.round(v), 0, 5)])
  }
  for (const [x, y, r] of [[66, -86, 4], [60, -83, 4.4], [70, -92, 3.4], [55, -87, 3], [73, -84, 2], [66, -78, 2], [58, -76, 1.6]]) p.ball(x, y, r, r, FOAM, { lo: 3 })
  // Gutter of rope, lamps, lifebuoy, tide gauge, a starfish and rocks with weed.
  for (let x = -73; x < 68; x++) { p.set(x, -59, K('#d9bd86')[x % 4 < 2 ? 4 : 2]); p.set(x, -58, K('#d9bd86')[x % 4 < 2 ? 3 : 1]) }
  p.fill(-72, -57, 140, 2, '#5d7f92', 0)
  for (const x of [-26, 26]) { p.fill(x - 1, -38, 2, 3, IRON, 1); p.fill(x - 3, -36, 6, 7, IRON, 2); p.fill(x - 2, -35, 4, 5, '#ffe08a', 4) }
  for (let a = 0; a < 6.28; a += .09) p.ball(-45 + Math.cos(a) * 6.5, -15 + Math.sin(a) * 6.5, 1.9, 1.9, Math.floor(a / .785) % 2 ? CREAM : RED)
  p.fill(34, -33, 7, 32, CREAM, 4); p.fill(40, -33, 1, 32, CREAM, 2); range(7, k => p.fill(34, -31 + k * 4, k % 2 ? 3 : 5, 1, RED, 3)); p.fill(34, -12, 7, 11, SEA, 3); p.fill(34, -12, 7, 1, FOAM, 5)
  range(5, k => p.line(57, -15, 57 + Math.cos(k * 1.257 - 1.57) * 5, -15 + Math.sin(k * 1.257 - 1.57) * 5, '#f0a04b', k % 2 ? 3 : 4, 2))
  for (const [x, w, k] of [[-62, 9, 1], [-50, 7, 2], [-33, 6, 3], [30, 6, 4], [49, 8, 5], [63, 9, 6]]) rock(p, x, 1, w, 6, '#85919a', k)
  for (const x of [-57, -30, 54]) range(3, k => p.line(x + k * 2, 1, x + k * 2 - 1 + k % 2, -5 - k, LEAF, 2 + k % 2))
  p.edge().shadow(2, 2, 72, 8)
} }

// The house of the boat builder: a hull turned over on low walls.
HOUSES.tide_boat = { size: [144, 130, 72, 120], panes: [[-39, -28, 14, 12], [24, -28, 14, 12], [-7, -60, 13, 13, 'round']], paint: p => {
  boards(p, -48, -40, 96, 40, '#d9c39a', { upright: true, step: 8, seed: 4 }); footing(p, -48, 48, 6)
  // The hull, keel up, with planks running along it.
  const H = K('#c25a45'), I = K('#f0e4cc')
  for (let x = -64; x <= 64; x++) { const u = x / 65, top = -92 + 34 * u ** 4 + 6 * u * u, low = -37 + 3 * u * u; for (let y = Math.round(top); y <= low; y++) { const k = (y - top) / (low - top), row = Math.floor(k * 8), seam = k * 8 % 1 < .16, white = k > .74; p.set(x, y, (white ? I : H)[clamp(Math.round(4.6 - k * 1.7 - u * 1.1 - (seam ? 1.3 : 0) - (hash3((x + row * 9) >> 4, row, 6) < .22 ? .8 : 0)), 0, 5)]) } }
  for (let x = -56; x <= 56; x++) { const u = x / 65, y = -95 + 34 * u ** 4 + 6 * u * u; for (let j = 0; j < 4; j++) p.set(x, y + j, K(DARK)[j === 0 ? 5 : j === 3 ? 1 : 3]) }
  pane(p, -7, -61, 13, 13, { round: true, frame: GOLD }); for (const [x, y] of [[-40, -62], [34, -64]]) { p.fill(x, y, 8, 5, '#8f4236', 2); p.fill(x, y, 8, 1, '#8f4236', 4) }
  pane(p, -39, -28, 14, 12, { frame: BLEACH }); pane(p, 24, -28, 14, 12, { frame: BLEACH }); door(p, -8, -28, 16, 28, '#4f7f86', { window: 'round', arch: true, trim: BLEACH })
  p.post(44, -108, 5, 22, IRON, .1); p.fill(42, -110, 9, 3, IRON, 4)
  p.ball(-15, -20, 6, 6, RED, { flat: .4 }); p.ball(-15, -20, 2.6, 2.6, '#d9c39a', { flat: .6 }); barrel(p, 42, 2, BLEACH); p.line(-46, 1, -40, -46, WOOD, 4, 2); p.ball(-39, -48, 2.6, 5, TAN)
  p.edge().shadow(4, 1, 60, 9)
} }

// ---- Homes nobody enters ----
// v: 0 a tall blue house of a big family, 1 timber frame with a balcony, 2 the narrow stone house of a
// net maker, 3 the pink house on the east shore, 4 the farm.
const HOMES = [
  { panes: [[-40, -30, 13, 14], [23, -30, 13, 14], [-40, -66, 13, 13], [-6, -66, 13, 13], [24, -66, 13, 13]], paint(p) {
    boards(p, -50, -80, 100, 80, '#8fb3bf', { seed: 21, step: 6 }); footing(p, -50, 50); for (const x of [-51, 48]) beam(p, x, -80, 4, 74, CREAM); beam(p, -50, -44, 100, 4, CREAM)
    chimney(p, 24, -124, 11, 24); longRoof(p, -44, 44, -112, -59, 59, -77, '#a5564a', { tile: 'scale', seed: 6, curl: 3 })
    for (const [x, y] of [[-40, -30], [23, -30], [-40, -66], [-6, -66], [24, -66]]) pane(p, x, y, 13, 14, { bars: 1 })
    for (const [x, y] of [[-40, -66], [24, -66]]) shutters(p, x, y, 13, 14, '#3f6f86')
    flowerbox(p, -42, -12, 18, [RED, GOLD], 1); flowerbox(p, 21, -12, 18, [CREAM, '#e58fa8'], 2); flowerbox(p, -9, -48, 19, [GOLD, RED], 3)
    door(p, -8, -29, 16, 29, '#d9a13c', { window: 'heart' }); for (let y = 0; y < 6; y++) p.fill(-15 - y * .5, -40 + y, 30 + y, 1, '#a5564a', y < 2 ? 5 : 3); p.fill(-17, -34, 34, 1, '#a5564a', 0)
    crate(p, -34, 1, 15, 11); p.ball(-27, -13, 5, 4, LEAF, { noise: .8 }); bush(p, 40, 1, 7, 8, LEAF, BLUE)
  } },
  { panes: [[-44, -32, 14, 13], [26, -32, 14, 13], [-34, -70, 12, 12], [20, -70, 12, 12]], paint(p) {
    plaster(p, -50, -84, 100, 84, '#f2e6cd', 9, false); footing(p, -50, 50, 8, '#a89a8a')
    for (const x of [-51, -18, 15, 47]) beam(p, x, -84, 4, 78); beam(p, -52, -48, 104, 5); beam(p, -50, -84, 100, 4)
    for (const [a, b] of [[-46, -20], [48, 20]]) p.line(a, -46, b, -10, DARK, 2, 3)
    longRoof(p, -42, 42, -118, -60, 60, -80, '#5b7a5a', { tile: 'scale', seed: 14, curl: 4, moss: .15 }); chimney(p, -34, -128, 10, 20)
    pane(p, -34, -72, 12, 13); pane(p, 20, -72, 12, 13); door(p, -7, -76, 14, 26, '#7f9a6a', { window: true }); p.fill(-20, -50, 40, 4, DARK, 2)
    // A balcony with washing over the rail.
    p.plank(-46, -50, 92, 4, WOOD, 4); for (let x = -45; x < 46; x += 6) p.fill(x, -62, 2, 12, WOOD, x < 0 ? 4 : 3); p.plank(-46, -63, 92, 3, WOOD, 4)
    for (const [x, w, h, c] of [[-36, 13, 15, '#e8a35c'], [6, 10, 12, '#7fb0c8'], [18, 14, 17, CREAM]]) for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) p.set(x + i, -63 + j, K(c)[j < 1 ? 5 : i % 5 === 4 ? 2 : j > h - 3 ? 3 : 4])
    pane(p, -44, -32, 14, 13, { frame: DARK }); pane(p, 26, -32, 14, 13, { frame: DARK }); flowerbox(p, -47, -14, 20, ['#e58fa8', CREAM], 4); door(p, -8, -28, 16, 28, '#8c4a3c', { window: 'half', arch: true, trim: TAN })
    crate(p, 24, 1, 16, 10); crate(p, 27, -9, 12, 9, BLEACH); bush(p, -36, 1, 6, 3)
  } },
  { panes: [[-34, -30, 13, 13], [18, -30, 13, 13], [-6, -78, 12, 14]], paint(p) {
    masonry(p, -44, -50, 88, 50, '#b9ab97', 15); chimney(p, 26, -112, 12, 46, '#a89c8c')
    longRoof(p, -40, 40, -92, -54, 54, -47, '#6a7f96', { tile: 'slate', seed: 17, sag: 3, moss: .2 })
    gable(p, 0, -106, 26, -56, '#6a7f96', (x, y) => p.set(x, y, K('#b9ab97')[(y + 110) % 6 === 5 || (x + 50 + (Math.floor((y + 110) / 6) % 2) * 5) % 11 === 0 ? 1 : x < -5 ? 4 : 3]), { band: 7 })
    pane(p, -6, -80, 12, 14, { round: null });
    pane(p, -34, -30, 13, 13, { frame: '#dcd3c0' }); pane(p, 19, -30, 13, 13, { frame: '#dcd3c0' }); shutters(p, -34, -30, 13, 13, '#4f8f8c'); shutters(p, 19, -30, 13, 13, '#4f8f8c'); door(p, -8, -29, 16, 29, '#a5522f', { window: 'wreath', arch: true, trim: '#dcd3c0' })
    ivy(p, -40, -66, -4, 5, 9); for (let x = -28; x < 28; x += 9) float(p, x + 4, -42 + (x % 2) * 2, 3, ['#5fb0a8', '#e0704f', '#e8c04a'][Math.abs(x) % 3])
    bush(p, 36, 1, 7, 5, LEAF, GOLD); barrel(p, -36, 2)
  } },
  { panes: [[-42, -31, 14, 14], [25, -31, 14, 14], [-9, -67, 16, 12]], paint(p) {
    boards(p, -50, -46, 100, 46, '#e3a99a', { seed: 31, step: 6 }); footing(p, -50, 50, 6, '#b7a595'); for (const x of [-51, 48]) beam(p, x, -46, 4, 41, CREAM)
    chimney(p, -36, -104, 10, 26, '#c39a86'); longRoof(p, -46, 46, -90, -61, 61, -43, '#5f8fa3', { tile: 'scale', seed: 23, curl: 3 })
    gable(p, -1, -92, 25, -52, '#5f8fa3', (x, y) => p.set(x, y, K('#e3a99a')[(y + 92) % 6 === 5 ? 2 : x < -4 ? 5 : 4]), { band: 6 }); pane(p, -9, -68, 16, 12, { bars: 2 })
    // A porch with a swing chair.
    p.fill(-54, -41, 108, 4, CREAM, 4); p.fill(-54, -38, 108, 1, CREAM, 1); for (const x of [-52, -19, 16, 50]) p.post(x, -38, 3, 38, CREAM, .05)
    pane(p, -42, -31, 14, 14); pane(p, 25, -31, 14, 14); flowerbox(p, -45, -13, 20, [CREAM, '#b79cf0'], 5); flowerbox(p, 22, -13, 20, [GOLD, CREAM], 7); door(p, -8, -29, 16, 29, '#4f8f8c', { window: 'pane' })
    for (let x = -50; x < -20; x += 5) p.fill(x, -11, 2, 11, CREAM, 4); p.fill(-51, -12, 32, 2, CREAM, 5); p.ball(35, -3, 6, 4, ROSE); p.leaves([[35, -9, 6]], LEAF, 3)
  } },
  { panes: [[-36, -28, 13, 13], [22, -28, 13, 13], [-6, -62, 12, 10]], paint(p) {
    plaster(p, -46, -40, 92, 40, '#efe0c0', 13); footing(p, -46, 46, 8, '#a89a8a'); beam(p, -47, -40, 4, 34, WOOD); beam(p, 43, -40, 4, 34, WOOD)
    chimney(p, 22, -104, 12, 30, '#a89a8a'); longRoof(p, -34, 34, -88, -60, 60, -36, STRAW, { tile: 'thatch', seed: 5, sag: -6, curl: -5 })
    for (let y = -70; y < -47; y++) for (let x = -16; x <= 16; x++) { const d = Math.hypot(x / 16, (y + 48) / 24); if (d < 1) p.set(x, y, d > .72 ? shingle(K(STRAW), x, y, -80, 'thatch', 3, d > .86 ? 1 : -.8) : K('#efe0c0')[3]) }
    pane(p, -6, -62, 12, 10, { frame: WOOD }); pane(p, -36, -28, 13, 13, { frame: WOOD }); pane(p, 23, -28, 13, 13, { frame: WOOD }); shutters(p, -36, -28, 13, 13, LEAF); shutters(p, 23, -28, 13, 13, LEAF); flowerbox(p, 19, -11, 20, [RED, GOLD], 2); door(p, -8, -28, 16, 28, LEAF, { window: 'heart', arch: true, trim: TAN })
    crate(p, -40, 2, 16, 9); for (const [x, c] of [[-36, '#e58a2e'], [-31, '#e58a2e'], [-27, LEAF]]) p.ball(x, -9, 3, 3, c); p.line(40, 1, 45, -36, WOOD, 4, 2); range(4, k => p.line(41 + k * 2.5, -36, 41 + k * 2.5, -42, IRON, 3))
  } },
]
export const homePanes = HOMES.map(h => h.panes)
export const home = [144, 146, 72, 136, (p, v) => { HOMES[v % HOMES.length].paint(p); p.edge().shadow(4, 1, 60, 9) }]
export { HOUSES }
