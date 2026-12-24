// Materials and pieces for gyms, on top of shell.js and pieces.js: grass, mud, basins with water at
// two levels, decks, hay in several shapes, fences, ropes, podiums, bells and turning blades. Each gym
// takes what it needs (ranch_gym.js, tide_gym.js); the letters are those of server/world/gym_plans.py.
// Pure code without a page. A piece has its origin in the middle of its front edge on the floor.
import { Pix, K, clamp, hash3, bayer, WOOD, DARK, CREAM, RED, TAN, IRON, BRASS, range, board } from './pieces.js'

export const T = 24, STRAW = '#e2b850', ROPE = '#d9bd86'
export { Pix, K, clamp, hash3, bayer, range }
export const mid = n => n * T + 12
export const step = (R, v) => R[clamp(Math.round(v), 0, 5)]
// One picture painted into another, without its shadow.
export function stamp(p, q, x, y) { for (let j = 0; j < q.h; j++) for (let i = 0; i < q.w; i++) { const o = (j * q.w + i) * 4; if (q.data[o + 3] > 200) p.set(x + i - q.ax, y + j - q.ay, [q.data[o], q.data[o + 1], q.data[o + 2]]) } }
export const cellsOf = (rows, kinds) => rows.flatMap((row, y) => [...row].flatMap((k, x) => kinds.includes(k) ? [[x, y, k]] : []))
// Smooth noise from 0 to 1 with patches of n pixels.
export function patch(x, y, n, seed = 1) {
  const a = Math.floor(x / n), b = Math.floor(y / n), u = x / n - a, v = y / n - b, s = k => k * k * (3 - 2 * k), h = (i, j) => hash3(a + i + 64, b + j + 64, seed)
  return (h(0, 0) * (1 - s(u)) + h(1, 0) * s(u)) * (1 - s(v)) + (h(0, 1) * (1 - s(u)) + h(1, 1) * s(u)) * s(v)
}
const dither = (x, y) => bayer(x & 3, y & 3) - .5
// Pixels from here to the nearest cell for which `other` holds, up to 24.
export function gap(rows, x, y, other) {
  const i = Math.floor(x / T), j = Math.floor(y / T), u = x - i * T, v = y - j * T
  let least = T
  for (let b = -1; b <= 1; b++) for (let a = -1; a <= 1; a++) {
    if (!a && !b || !other(rows[j + b]?.[i + a] ?? '#')) continue
    least = Math.min(least, Math.hypot(a < 0 ? u + 1 : a > 0 ? T - u : 0, b < 0 ? v + 1 : b > 0 ? T - v : 0))
  }
  return least
}

// ---- Ground: (x, y) => step of the ramp ----
export function grass(x, y) {
  const big = patch(x, y, 46, 3), low = patch(x, y, 15, 8), comb = Math.sin((x * .55 + y * 1.5) / 11 + big * 5), blade = hash3(x + (y >> 2 & 1), y >> 2, 5)
  return 2.75 + (big - .5) * 1.5 + (low - .5) * .8 + (comb > .82 ? .5 : 0) + (blade > .9 ? 1.1 : blade < .1 ? -1.1 : 0) + dither(x, y) * .7
}
export function strewn(x, y, seed = 1) { const n = hash3((x + (y >> 1)) >> 2, y, seed); return 3 + (n > .8 ? 1.2 : n < .2 ? -1.2 : 0) + (patch(x, y, 9, seed) - .5) * 1.4 }
export const sand = (x, y) => 3.4 + Math.sin((y + Math.sin(x / 13) * 3 + patch(x, y, 30, 2) * 16) * .85) * .55 + (patch(x, y, 24, 5) - .5) * 1.6 + (hash3(x, y, 4) > .95 ? 1 : 0) + dither(x, y) * .6
// d: pixels to the edge. The tiled wall of the basin shines through near the edge.
export function water(x, y, d) {
  const shallow = clamp(1 - d / 17, 0, 1), wave = Math.sin((y + Math.sin(x / 11 + y / 17) * 3.2) * .62 + patch(x, y, 34, 4) * 7), tile = shallow > .2 && ((x % 8 === 0) || (y % 8 === 0))
  return 1.9 + shallow * 1.7 + (wave > .86 ? 1 : wave < -.9 ? -.5 : 0) + (patch(x, y, 40, 6) - .5) * 1.1 - (tile ? .8 : 0) + dither(x, y) * .7
}
export function tufts(p, list, seed = 1) {
  for (const [i, j] of list) range(4, k => {
    const a = hash3(i * 5 + k, j, seed), x = i * T + a * 23, y = j * T + 5 + hash3(i, j * 5 + k, seed + 1) * 18, kind = hash3(i + k, j - k, seed + 2)
    if (kind < .6) for (const u of [-2, 0, 2]) p.line(x + u * .5, y, x + u + 1, y - 4 - (u ? 0 : 2), '#7fa84a', u < 0 ? 5 : 4)
    else if (kind < .7) { for (const [u, v] of [[-1, 0], [1, 0], [0, -1], [0, 1]]) p.set(x + u, y + v, [255, 250, 232]); p.set(x, y, K('#f0b438')[4]) }
    else if (kind < .78) for (const [u, v] of [[-1, 0], [1, 0], [0, -1]]) p.ball(x + u * 1.6, y + v * 1.6, 1.4, 1.2, '#5f9348', { flat: .6, lo: 3 })
  })
}
// A hollow full of wet mud: its far wall is dark, its near rim catches the light, the sky shines in it.
export function mud(p, cx, cy, rx = 15, ry = 11, seed = 1) {
  const E = K('#9a7046'), M = K('#6e4c36')
  for (let y = -ry - 3; y <= ry + 3; y++) for (let x = -rx - 3; x <= rx + 3; x++) {
    const a = Math.atan2(y, x), wob = 1 + (patch(a * 6 + 30, seed * 9, 3, seed) - .5) * .34, d = Math.hypot(x / rx, y / ry) / wob
    if (d > 1.17 || d > 1.06 && hash3((cx + x) >> 1, (cy + y) >> 1, 3) < .4) continue
    if (d > .84) p.set(cx + x, cy + y, step(E, (y > 0 ? 4.2 : 1.6) + dither(x, y)))
    else if (d < .52 && patch(x + 60, y * 1.6 + 60, 7, seed) > .4) p.set(cx + x, cy + y, step(K('#7f9ea4'), 2 + (y + 5) / 5 + dither(x, y)))
    else p.set(cx + x, cy + y, step(M, (y < -ry * .42 ? .6 : 2.2) + Math.sin(d * 13 + a) * .7 + dither(x, y) * .8))
  }
  for (const [u, v, w] of [[-5, -1, 6], [2, 3, 4]]) p.fill(cx + u, cy + v, w, 1, '#dcecec', 5)
  for (const [u, v] of [[5, -2], [-7, 4], [1, -4]]) { p.ball(cx + u, cy + v, 1.7, 1.4, '#7d5a42', { lo: 3 }); p.set(cx + u - 1, cy + v - 1, [230, 236, 226]) }
  range(5, k => { const a = k * 1.3 + seed; p.ball(cx + Math.cos(a) * (rx + 4), cy + Math.sin(a) * (ry + 3), 1.5, 1.1, '#7a5236') })
}
// The front of a deck above a basin: h high, with its piles; weed: how far the sea climbs.
export function deckFace(p, x, y, w, h, hex, { weed = 0, foam } = {}) {
  const R = K(hex), G = K('#5f9468')
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    const X = x + i, pile = ((X % 24) + 24) % 24
    let v = j < 2 ? 4.6 : j === 2 ? 0 : j % 6 === 5 ? .8 : 2.2 - j / h + (hash3(X >> 3, y + j, 4) > .8 ? .6 : 0), S = R
    if (pile < 5 && j > 2) v = [1, 4, 3, 2, 0][pile]
    if (weed && j > h - weed - hash3(X >> 1, 3, 7) * 5) { S = G; v = 1.4 + hash3(X, j, 5) * 2.4 }
    p.set(X, y + j, step(S, v))
  }
  range(w, i => { if (foam) { p.set(x + i, y + h, [236, 250, 246]); if (hash3((x + i) >> 2, 2, 9) < .5) p.set(x + i, y + h + 1, K('#9fdbe0')[4]) } else for (let j = 0; j < 4; j++) { const o = ((y + h + j + p.ay) * p.w + x + i + p.ax) * 4; for (let q = 0; q < 3; q++) p.data[o + q] *= .62 + j * .1 } })
}

// ---- Hay ----
// Straws on any shape: test(x, y) returns the light of a pixel, or null outside.
export function hay(p, x0, y0, x1, y1, light, { hex = STRAW, seed = 1, along = true } = {}) {
  const R = K(hex)
  for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) {
    const l = light(x, y); if (l == null) continue
    const n = along ? hash3((x + 200 + (y >> 1)) >> 2, y + 200, seed) : hash3(x + 200, (y + 200 + (x >> 1)) >> 2, seed)
    p.set(x, y, step(R, l + (n > .78 ? 1 : n < .2 ? -1 : 0) + dither(x, y) * .5))
  }
}
const loose = (p, w, seed, n = 9) => range(n, k => { const x = (hash3(k, seed, 1) - .5) * w, y = -1 + hash3(k, seed, 2) * 4; p.line(x, y, x + 4 - hash3(k, seed, 3) * 8, y - 2 + hash3(k, seed, 4) * 3, STRAW, k % 3 ? 4 : 2) })
const twine = (p, x, y, h, hex = '#b5432f') => range(h, j => p.set(x, y + j, K(hex)[j < 2 ? 5 : 3]))
function block(p, x, y, w, h, deep, seed) {
  hay(p, x, y - h, x + w - 1, y - 1, (u, v) => u === x ? 3.6 : u > x + w - 3 ? 1.6 : 2.7 - (v - y + h) / h * .8, { seed })
  hay(p, x, y - h - deep, x + w - 1, y - h - 1, (u, v) => v === y - h - deep ? 3.4 : 4.3, { seed: seed + 4 })
  range(w, i => p.set(x + i, y - h, K(STRAW)[1])); for (const u of [Math.round(w * .28), Math.round(w * .72)]) twine(p, x + u, y - h - deep, h + deep)
}
function spiral(p, x, y, r, seed = 1) {
  hay(p, x - r, y - r, x + r, y + r, (u, v) => { const d = Math.hypot(u - x, v - y); if (d > r) return null; const a = Math.atan2(v - y, u - x) / 6.2832, s = (d / 3.6 - a + 9) % 1; return 3.2 + (s < .28 ? -1.9 : s > .75 ? .8 : 0) - (u - x + v - y) / r * .55 - (d > r - 1.4 ? 1 : 0) }, { seed })
  p.ball(x, y, 1.6, 1.4, '#8d6428')
}
export const BALES = {
  // Two square bales, one on the other.
  two(p) { block(p, -13, 0, 27, 11, 5, 3); block(p, -10, -12, 22, 9, 6, 7); p.edge(); loose(p, 36, 2) },
  square(p) { block(p, -13, 0, 27, 14, 9, 5); p.edge(); loose(p, 36, 4) },
  // A rolled bale from its end.
  roll(p) { hay(p, -9, -32, 15, -2, (u, v) => Math.hypot(u - 3, v + 17) < 13.5 ? 4.4 - (u - 3) * .1 : null, { seed: 6 }); spiral(p, -1, -14, 13.4, 3); p.edge(); loose(p, 34, 6) },
  // A rolled bale from its side, tied three times.
  drum(p) {
    hay(p, -14, -24, 9, -1, (u, v) => { const k = (v + 24) / 23; return 4.9 - Math.abs(k - .24) * 4.6 }, { seed: 9 })
    for (const u of [-10, -3, 4]) twine(p, u, -24, 23, '#3f7f92')
    hay(p, 5, -25, 16, 0, (u, v) => { const d = Math.hypot((u - 10) / 5.4, (v + 12.5) / 12.2); return d > 1 ? null : 2.6 + (Math.sin(d * 13) > .3 ? .9 : -.7) }, { seed: 2 })
    p.edge(); loose(p, 36, 8)
  },
  // Sheaves leaning on each other, as in the field.
  sheaves(p) {
    for (const [x, lean, h, s] of [[-7, .18, 27, 2], [8, -.2, 26, 5], [0, 0, 24, 8]]) {
      hay(p, x - 9, -h, x + 9, 0, (u, v) => { const k = -v / h, w = k < .55 ? 7 - k * 6.4 : 3.5 + (k - .55) * 11, m = x + lean * -v; if (Math.abs(u - m) > w || k > .9 && hash3(u, s, 4) < .45) return null; return 3.8 - (u - m) / w * 1.3 - (Math.abs(k - .55) < .05 ? 2 : 0) + (k > .8 ? .5 : 0) }, { seed: s, along: false })
      const m = x + lean * h * .55; p.fill(m - 3, -h * .55 - 1, 7, 2, '#b5432f', 4)
    }
    p.edge(); loose(p, 38, 3, 12)
  },
}
// A heap of loose hay of any width.
export function heap(p, x, y, w, h, seed = 1, hex = STRAW) {
  const top = u => { const k = (u - x) / (w / 2); return Math.abs(k) >= 1 ? -1 : h * Math.sqrt(1 - k * k) * (.8 + patch(u + 99, 5, 9, seed) * .4) }
  hay(p, Math.floor(x - w / 2), Math.floor(y - h * 1.25), Math.ceil(x + w / 2), y, (u, v) => { const t = top(u), k = (y - v) / Math.max(1, t); return k > 1 || t < 0 ? null : 2.3 + k * 1.9 - (u - x) / w * 1.3 + (patch(u + 50, v + 90, 7, seed) - .5) * 1.5 }, { hex, seed })
  range(Math.round(w / 5), k => { const u = x + (hash3(k, seed, 5) - .5) * w * .9, v = y - Math.max(0, top(u)); p.line(u, v + 1, u + (hash3(k, seed, 6) - .5) * 7, v - 3 - hash3(k, seed, 7) * 3, hex, k % 2 ? 5 : 3) })
}

// ---- Fences and ropes ----
// A fence along x from 0 to w, standing on y = 0. Post every `every` pixels.
export function rail(p, { w = 48, h = 15, hex = CREAM, every = 24, flowers } = {}) {
  p.plank(0, -h + 2, w, 3, hex, 4); if (h > 12) p.plank(0, -h + 8, w, 3, hex, 3)
  for (let x = 0; x <= w; x += every) { const u = Math.min(x, w - 4); p.post(u, -h - 2, 4, h + 2, hex, .1); p.fill(u, -h - 3, 4, 1, hex, 5) }
  p.edge()
  if (flowers) for (let x = 9; x < w; x += 31) { p.leaves([[x, -h + 3, 4], [x + 4, -h + 5, 3]], '#5f9e47', x); p.ball(x, -h + 1, 1.6, 1.6, flowers[x % flowers.length]); p.ball(x + 4, -h + 4, 1.6, 1.6, flowers[(x + 1) % flowers.length]) }
  range(w, i => { for (let j = 1; j < 3; j++) p.set(i, j, [27, 42, 44], 80, true) })
}
export const railBox = w => [w + 8, 34, 4, 28]
// Brass posts with a rope that hangs between them; at: x of the posts.
export function ropes(p, { at = [0, 48], h = 15, hex = ROPE, post = BRASS } = {}) {
  for (let k = 0; k + 1 < at.length; k++) { const a = at[k], b = at[k + 1], deep = Math.min(6, (b - a) / 9); for (let x = a; x <= b; x++) { const q = (x - a) / (b - a), y = -h + 2 + Math.sin(q * Math.PI) * deep; p.set(x, y, K(hex)[x % 4 < 2 ? 5 : 3]); p.set(x, y + 1, K(hex)[x % 4 < 2 ? 3 : 1]) } }
  for (const x of at) { p.post(x - 1, -h, 4, h, post, 0); p.fill(x - 2, -2, 6, 2, post, 2); p.ball(x + .5, -h - 1, 2.6, 2.4, post) }
  p.edge()
  for (const x of at) p.shadow(x + 1, 0, 6, 2)
}

// ---- Podiums, bells, blades ----
// A round platform h high that people walk on: flat, painted into the floor. top(x, y, d) => [step, hex]
// A generator: yield* it.
export function* podium(p, cx, cy, rx, ry, h, rim, top) {
  const R = K(rim)
  for (let j = 0; j <= ry + h; j++) for (let x = -rx - 1; x <= rx + 1; x++) {
    const e = ry * Math.sqrt(Math.max(0, 1 - (x / (rx + 1)) ** 2)); if (Math.abs(x) > rx || j < e - 1 || j > e + h) continue
    const q = Math.acos(clamp(x / rx, -1, 1)) * rx / 13; p.set(cx + x, cy + j, step(R, (j < e + 1 ? 5 : j > e + h - 1.5 ? 0 : 3 - x / rx) - ((q % 1 + 1) % 1 < .12 ? 1.6 : 0)))
  }
  for (let y = -ry; y <= ry; y++) { if (y % 4 === 0) yield; for (let x = -rx; x <= rx; x++) {
    const d = Math.hypot(x / rx, y / ry); if (d > 1) continue
    const [v, hex] = top(x, y, d); p.set(cx + x, cy + y, step(K(hex), v))
  } }
  for (let i = -rx - 4; i <= rx + 4; i++) { const e = ry * Math.sqrt(Math.max(0, 1 - (i / (rx + 5)) ** 2)); for (let j = 0; j < 4; j++) { const o = ((Math.round(cy + e + h + 1 + j) + p.ay) * p.w + cx + i + p.ax) * 4; for (let q = 0; q < 3; q++) p.data[o + q] *= .6 + j * .1 } }
}
// A bell of r pixels that has swung by the angle a; hangs from 0, 0.
export function bell(p, { r = 10, hex = BRASS, a = 0 } = {}) {
  const R = K(hex), s = Math.sin(a), c = Math.cos(a), put = (u, v, col) => p.set(u * c - v * s, v * c + u * s, col)
  for (let v = 0; v < 3; v += .7) put(0, v, K(IRON)[1])
  for (let v = 0; v <= r * 1.7; v += .6) { const k = v / (r * 1.7), w = k < .2 ? r * (.35 + k * 1.6) : k < .78 ? r * (.67 + (k - .2) * .25) : r * (.82 + (k - .78) * 1.1); for (let u = -w; u <= w; u += .6) { const q = u / w; put(u, v + 3, step(R, (q < -.7 ? 3 : q < -.3 ? 5 : q < .25 ? 4 : q < .7 ? 2.6 : 1.2) - (Math.abs(k - .76) < .04 ? 1.6 : 0))) } }
  put(0, r * 1.7 + 5, K(IRON)[1]); put(0, r * 1.7 + 4, K(IRON)[2]); put(1, r * 1.7 + 4, K(IRON)[1])
  p.edge()
}
// Four blades on a cross. cloth: colours of the blades; wide: their width as a part of r.
export function blades(p, { r = 24, a = 0, cloth = ['#e8604a', '#fff1d0'], wide = .34, wood = '#6b4636', hub = BRASS, bars = 7, dark } = {}) {
  for (let y = -r - 1; y <= r + 1; y++) for (let x = -r - 1; x <= r + 1; x++) {
    if (Math.hypot(x, y) > r + .5) continue
    for (let n = 0; n < 4; n++) {
      const b = a + n * Math.PI / 2, s = x * Math.cos(b) + y * Math.sin(b), q = -x * Math.sin(b) + y * Math.cos(b)
      if (s < 0) continue
      if (dark) { if (Math.abs(q) < 1.5 || s > r * .22 && q > 0 && q < r * wide) p.set(x, y, dark); continue }
      if (Math.abs(q) < 1.1) { p.set(x, y, K(wood)[q < 0 ? 4 : 2]); break }
      if (s > r * .22 && q > 0 && q < r * wide) { const lit = 3.6 + (-x * .5 - y * .7) / r; p.set(x, y, q > r * wide - 1.2 || bars && s % bars < 1.1 ? K(wood)[3] : step(K(cloth[n % cloth.length]), lit + (q < r * wide * .4 ? .5 : 0))); break }
    }
  }
  if (dark) return
  p.ball(0, 0, Math.max(1.6, r * .11), Math.max(1.6, r * .11), hub); p.edge()
}
// A wheel with paddles, for water; turned by a.
export function wheel(p, { r = 17, a = 0, hex = WOOD, n = 8, hub = BRASS } = {}) {
  range(n, k => { const b = a + k * 6.2832 / n, c = Math.cos(b), s = Math.sin(b); p.line(0, 0, c * r, s * r, hex, 2, 2); for (let q = -3; q <= 3; q++) p.line(c * (r - 4) - s * q, s * (r - 4) + c * q, c * (r + 1) - s * q, s * (r + 1) + c * q, TAN, q < 0 ? 4 : 2) })
  for (let b = 0; b < 6.2832; b += .5 / r) for (const [d, v] of [[r - 5, 3], [r - 4, 4], [r - 3, 2]]) p.set(Math.cos(b) * d, Math.sin(b) * d, step(K(hex), v - Math.sin(b + .7)))
  p.ball(0, 0, 3.6, 3.6, hub); p.edge()
}
// A square post with a lantern, for the corners of an arena. Light comes from the lamps of the room.
export function pillar(p, { h = 92, hex = '#8a5a3c', w = 10, light = '#ffd98a', brace = 1 } = {}) {
  p.post(-w / 2, -h, w, h, hex, .2); p.fill(-w / 2 - 2, -5, w + 4, 5, '#9b8f84', 3); p.fill(-w / 2 - 2, -5, w + 4, 1, '#9b8f84', 5); p.fill(-w / 2 - 2, -h, w + 4, 5, hex, 4)
  if (brace) for (const s of [-1, 1]) p.line(s * w / 2, -h + 22, s * (w / 2 + 15), -h + 3, hex, s < 0 ? 4 : 2, 3)
  p.edge(); p.line(w / 2, -h + 34, w / 2 + 7, -h + 34, IRON, 2, 2); p.fill(w / 2 + 3, -h + 36, 8, 10, IRON, 2); p.fill(w / 2 + 4, -h + 38, 6, 7, light, 4); p.set(w / 2 + 6, -h + 40, [255, 252, 230]); p.fill(w / 2 + 2, -h + 35, 10, 2, IRON, 4); p.edge().shadow(1, 0, w, 3)
}
// A lantern with its ring at x, y, for beams; and one that stands on the low wall towards us.
export function lantern(p, x, y, light = '#ffd98a') { p.line(x, y - 4, x, y, IRON, 2); p.fill(x - 4, y, 9, 2, IRON, 4); p.fill(x - 4, y + 2, 9, 9, IRON, 2); p.fill(x - 3, y + 3, 7, 7, light, 4); p.fill(x - 1, y + 4, 2, 5, '#fff8dc', 5); p.fill(x - 4, y + 11, 9, 1, IRON, 1) }
export function wallLamp(p, { hex = WOOD } = {}) { p.fill(-5, -4, 11, 5, hex, 3); p.fill(-5, -4, 11, 1, hex, 5); lantern(p, 0, -16); p.edge() }
// A board to read, on two legs.
export function notice(p, { hex = WOOD, paper = '#fff4d8', ink = RED } = {}) {
  for (const u of [-13, 10]) p.post(u, -30, 3, 30, hex); board(p, -17, -34, 34, 22, hex, { v: 3 }); p.fill(-14, -31, 28, 16, paper, 5)
  p.fill(-11, -28, 12, 2, ink, 3); range(4, k => p.fill(-11, -24 + k * 2, 10 + (k * 7) % 11, 1, DARK, 3)); p.ball(8, -21, 3, 3, ink, { flat: .7 })
  p.edge().shadow(0, 0, 18, 4)
}
