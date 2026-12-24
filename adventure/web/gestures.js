// What people do with their hands, for every map. Each function returns { hands, low } for art.hero:
//   hands: pixels from the feet, [near, far] seen from the side, [left, right] on the picture from the
//          front and from behind; null for a hand that hangs down (paintReach in trainer_art.js)
//   low:   'crouch', 'sit' or 'write' (LOW in trainer_art.js), null while standing
// face as in art.hero: 0 down, 4 up, 1-3 left, 5-7 right. What is held is drawn by the caller, at the
// hands returned here.
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
const aside = face => face % 4 !== 0, way = face => face < 4 ? -1 : 1

// An arm is 13 pixels long, and a hand at the height of the face stays beside it.
export function within([x, y]) {
  y = clamp(y, -24, -2); x = clamp(x, -13, 13)
  if (y < -10.5 && Math.abs(x) < 8) x = x < 0 ? -8 : 8
  return [Math.round(x), Math.round(y)]
}
// One hand on something at (dx, dy) from the feet, or both, a little apart.
export function reach(face, dx, dy, both = false) {
  const hand = within([dx, dy])
  if (aside(face)) return { hands: [hand, both ? within([dx - way(face), dy - 2]) : null], low: null }
  if (both) return { hands: [within([dx - 4, dy]), within([dx + 4, dy])], low: null }
  return { hands: dx < 0 ? [hand, null] : [null, hand], low: null }
}
// Both hands on a handle at (dx, dy), which goes round: a is its angle, r its radius.
export const crank = (face, dx, dy, a, r = 4) => reach(face, dx + Math.cos(a) * r, dy + Math.sin(a) * r, true)
// Hand over hand on a drum or a rope right in front.
export const haul = (a, dy = -4) => ({ hands: [[-5, dy - Math.round(Math.max(0, Math.sin(a)) * 3)], [5, dy - Math.round(Math.max(0, -Math.sin(a)) * 3)]].map(within), low: null })
// Both arms stretched against something heavy; k, 0-1: how far they give way.
export const push = (face, k = 0) => aside(face) ? { hands: [within([way(face) * (12 - 3 * k), -9]), within([way(face) * (12 - 3 * k), -11])], low: null }
  : { hands: [within([-6, -9 + 3 * k]), within([6, -9 + 3 * k])], low: null }
// A hand waving beside the head.
export const wave = (face, t) => { const up = [aside(face) ? way(face) * 9 : 10 + Math.round(Math.sin(t * 9) * 1.5), -20 + Math.round(Math.cos(t * 9))]; return { hands: aside(face) ? [up, null] : [null, up], low: null } }
// On one knee with something in the open hand; k, 0-1: how far it is held out.
export const feed = (face, k = 1) => aside(face) ? { hands: [within([way(face) * (6 + 6 * k), -6]), within([way(face) * 5, -5])], low: 'crouch' }
  : { hands: [within([-3, -4]), within([3, -4])], low: 'crouch' }
// Sitting on the ground, a sheet in the lap: one hand holds it, the other writes. pen: where the pen is.
export function write(face, t, busy = true) {
  const a = busy ? Math.round(Math.sin(t * 9) * 1.2) : 0, b = busy ? Math.round((t * .9) % 3) : 0
  return aside(face) ? { hands: [[way(face) * (7 + a), -6 + (b >> 1)], [way(face) * 5, -7]], low: 'write' } : { hands: [[-4 + a, -6 + b], [6, -5]], low: 'write' }
}
// Sitting and holding something up beside the head, on the side `to` (-1 left, 1 right).
export const show = (to, t = 0) => { const up = [to * 10, -12 + Math.round(Math.sin(t * 3))]; return { hands: to < 0 ? [up, null] : [null, up], low: 'sit' } }
// Something in both arms, also while walking.
export const carry = face => ({ hands: aside(face) ? [[way(face) * 6, -8], [way(face) * 7, -9]] : [[-5, -8], [5, -8]], low: null })
