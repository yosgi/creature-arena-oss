// North Wind Mountain: measures, colours, clocks and the wind, shared by the other files of this map.
export const TILE = 24, DEPTH = 5, WIDTH = 64 * TILE
export const DECK = 780, DECK_TOP = 9 * TILE, DECK_BOTTOM = 14 * TILE
export const PEN = [11, 16, 18, 21]
export const INK = '#352536', WOOD = '#80503a', PLANK = '#b98452', PALE = '#d9ab74', ROPE = '#d8c49a', SNOW = '#f4f9fb'
export const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
export const lerp = (a, b, k) => a + (b - a) * k
export const span = (t, a, b) => clamp((t - a) / (b - a), 0, 1)
export const at = (x, y) => [x * TILE + 12, y * TILE + 12]

// ---- Clocks and interpolation ----
export const clocks = new Map(), spots = new Map()
// The server sends times only now and then; continue on the local clock in between, by at most half
// a second so that a pause does not run away.
export function clock(key, value, t) {
  const old = clocks.get(key)
  if (!old || old[0] !== value) clocks.set(key, [value, t])
  return value + clamp(t - clocks.get(key)[1], 0, .5)
}
export function ease(key, x, y, t) {
  const old = spots.get(key)
  if (!old || t - old[2] > .6 || Math.hypot(old[0] - x, old[1] - y) > 90) { spots.set(key, [x, y, t]); return [x, y] }
  const k = 1 - Math.exp(-(t - old[2]) * 11)
  old[0] = lerp(old[0], x, k); old[1] = lerp(old[1], y, k); old[2] = t
  return [old[0], old[1]]
}
// How far the sun stands low over the snow: [0-1, whether it is morning]. While it snows there is none.
export function lowSun(north, sky) {
  const h = (north.minutes ?? 720) / 60, up = (a, b) => clamp((h - a) / (b - a), 0, 1)
  if (sky === '阵雨') return [0, false]
  return h < 12 ? [up(5.4, 6.4) * (1 - up(7.4, 8.6)), true] : [up(15.6, 16.8) * (1 - up(18.7, 19.7)), false]
}
export let wind = { x: 0, y: 1, force: .2, phase: 'calm', at: 0 }
export const drift = [0, 0]
export function feel(north, t) {
  const [phase, dx, dy, force] = north.wind, dt = clamp(t - wind.at, 0, .1), k = 1 - Math.exp(-dt * 4)
  wind = { x: lerp(wind.x, dx, k), y: lerp(wind.y, dy, k), force: lerp(wind.force, force, k), phase, at: t }
  drift[0] += wind.x * wind.force ** 1.5 * 330 * dt
  drift[1] += wind.y * wind.force ** 1.5 * 240 * dt
}
// Extra distance for snowflakes (places.decorations). No wind anywhere else.
export const blow = trip => trip?.north ? drift : null
// How far the wind moves flags, ropes and scarves.
export const sway = (t, n = 0) => wind.x * wind.force * 1.4 + Math.sin(t * (2 + wind.force * 7) + n) * (.12 + wind.force * .22)
