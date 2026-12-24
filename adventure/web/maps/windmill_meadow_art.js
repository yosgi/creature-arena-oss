// Windmill Meadow: helpers shared by its drawing files. The wind, which moves everything on this
// map, and small sprites that are painted once on first use.
import { hash3 } from './pix.js'

export const T = 24, TAU = Math.PI * 2
export const at = (x, y) => [x * T + 12, y * T + 21]
export const mod = (a, n) => ((a % n) + n) % n
// Strength of the wind from the west at a place, 0 to 1: long waves that run east, stronger in
// gusts, and never still in the rain.
export function wind(u, v, t, wet = 0) {
  const gust = .62 + .38 * Math.sin(t * .23 + Math.sin(t * .11) * 2)
  const wave = .5 + .5 * Math.sin(u * .023 + v * .011 - t * 1.75 + Math.sin(v * .017) * 1.3)
  const flutter = .5 + .5 * Math.sin(u * .061 - v * .037 - t * 3.1)
  return Math.min(1, wave * wave * gust * .85 + flutter * .15 + wet * .34)
}

// A sprite from a Pix, kept as a canvas. At most a few are painted per frame, so nothing stalls;
// null until it is ready.
const pics = new Map()
let stamp = -1, spent = 0
export function sprite(key, t, make) {
  if (pics.has(key)) return pics.get(key)
  if (t !== stamp) { stamp = t; spent = 0 }
  if (spent > 3) return null
  const from = globalThis.performance?.now() ?? 0, p = make()
  const canvas = document.createElement('canvas')
  canvas.width = p.w; canvas.height = p.h
  canvas.getContext('2d').putImageData(new ImageData(p.data, p.w, p.h), 0, 0)
  const out = { canvas, ax: p.ax, ay: p.ay, w: p.w, h: p.h }
  pics.set(key, out)
  spent += (globalThis.performance?.now() ?? 0) - from
  return out
}
export const stamped = (c, p, u, v) => p && c.drawImage(p.canvas, Math.round(u - p.ax), Math.round(v - p.ay))
export const jitter = (n, k = 0) => hash3(n, k, 41)
// Seconds since the last call for this object; 0 when another camera asks for the same instant.
export function step(o, t) { const d = o.last == null ? 0 : Math.max(0, Math.min(.1, t - o.last)); o.last = t; return d }
export const nearest = (people, u, v) => people.reduce((d, [a, b]) => Math.min(d, Math.hypot(a - u, b - v)), 1e9)
export const inside = ({ x, y, w, h }, u, v, m = 60) => u > x - m && u < x + w + m && v > y - m && v < y + h + m

// Does grain grow on this quarter of a cell? i, j: -1 or 1, the side of it. Outer corners of a field
// are cut and inner ones filled, so that its edge does not run in steps.
export function planted(rows, x, y, i, j) {
  const grain = (a, b) => rows[b]?.[a] === ',', sideways = grain(x + i, y), upright = grain(x, y + j)
  return grain(x, y) ? sideways || upright : rows[y]?.[x] === '.' && sideways && upright
}
