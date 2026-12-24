// Deterministic random numbers, value noise and dither for everything painted in code: the same
// arguments give the same result on every device, without the DOM.
export function hash3(x, y, s) {
  let h = Math.imul(x | 0, 0x27d4eb2d) ^ Math.imul(y | 0, 0x165667b1) ^ Math.imul(s | 0, 0x5bd1e995)
  h = Math.imul(h ^ (h >>> 15), 0x2c1b3c6d)
  h = Math.imul(h ^ (h >>> 12), 0x297a2d39)
  h ^= h >>> 15
  return (h >>> 0) / 4294967296
}
export function rng(seed) {
  let s = (Math.floor(hash3(seed, 7, 11) * 4294967295) >>> 0) || 1
  return () => { s ^= s << 13; s >>>= 0; s ^= s >>> 17; s ^= s << 5; s >>>= 0; return s / 4294967296 }
}
// Value noise (bilinear with smoothstep). With period > 0 the lattice wraps, for seamless tiles.
export function noise(seed, x, y, period = 0) {
  const xi = Math.floor(x), yi = Math.floor(y), fx = x - xi, fy = y - yi
  const w = v => period ? ((v % period) + period) % period : v
  const a = hash3(w(xi), w(yi), seed), b = hash3(w(xi + 1), w(yi), seed)
  const c = hash3(w(xi), w(yi + 1), seed), d = hash3(w(xi + 1), w(yi + 1), seed)
  const u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy)
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
}
// 4x4 ordered dither thresholds (0-1).
export const BAYER4 = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map(v => (v + .5) / 16)
export const bayer = (x, y) => BAYER4[(y & 3) * 4 + (x & 3)]
