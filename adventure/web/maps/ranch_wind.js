// The wind of the ranch. Gusts cross the map from west to east, so grass, wool, chimes and smoke
// answer one after the other. Pure functions of place and time.
const SPAN = 1080, SPEED = 210
// How hard it blows at world pixel u, 0 to 1. A gust passes every five seconds.
export function gust(u, t) {
  const k = (((u - t * SPEED) % SPAN) + SPAN) % SPAN / SPAN
  const size = .62 + .38 * Math.sin(Math.floor((u - t * SPEED) / SPAN) * 2.4)
  return k > .62 ? Math.sin((k - .62) / .38 * Math.PI) ** 2 * size : 0
}
// Where the fronts are now between two world columns.
export function fronts(from, to, t) {
  const out = [], first = Math.floor((from - t * SPEED) / SPAN) - 1
  for (let n = first; ; n++) { const u = (n + .81) * SPAN + t * SPEED; if (u > to + 200) return out; if (u > from - 200) out.push([u, n]) }
}
