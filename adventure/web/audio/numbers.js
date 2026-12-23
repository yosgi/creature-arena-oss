// Small calculations shared by music and effects: seeded random numbers, pitch and limits.

export function mulberry32(a) {
  return function () {
    a |= 0; a = (a + 0x6d2b79f5) | 0
    let t = Math.imul(a ^ (a >>> 15), 1 | a)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}
export function hash(...parts) {
  let h = 2166136261
  for (const ch of parts.join('|')) { h ^= ch.charCodeAt(0); h = Math.imul(h, 16777619) }
  return h >>> 0
}
export const mtof = m => 440 * Math.pow(2, (m - 69) / 12)
export const clamp = (v, a, b) => Math.min(b, Math.max(a, v))
export const pick = (rng, arr) => arr[Math.floor(rng() * arr.length)]
