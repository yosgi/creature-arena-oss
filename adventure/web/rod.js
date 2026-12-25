// The fishing rod of a trainer, on land and on a mount: thrown, held while waiting, pulled down by a
// bite, lifted and bent by the fish. Everything is in pixels from the feet; the float is where the
// line ends (life.js). The hands are given to art.hero, as in gestures.js.
import { bobber, elapsed } from './fishing.js'

const THROW = { back: .28, out: .5, land: .85 } // seconds since the cast: the rod goes back, goes out, the float lands
const LIFT = .3 // seconds the rod is up high after a bite was answered
// Where the tip is in each moment and how far the rod bends there: seen from the side (to the right), from
// the front and from behind. The hand on the rod comes first.
const SHAPES = {
  side: { hand: [7, -9], other: [4, -7], back: [-8, -32, 0], out: [29, -15, -2], wait: [26, -23, 0], nibble: [27, -20, 2], bite: [26, -11, 6], lift: [9, -34, 5], fight: [19, -28, 7] },
  front: { hand: [7, -8], other: [3, -7], back: [12, -33, 0], out: [15, -3, 0], wait: [18, -21, 0], nibble: [18, -18, 1], bite: [17, -8, 4], lift: [14, -34, 2], fight: [18, -27, 4] },
  behind: { hand: [7, -9], other: [-6, -8], back: [18, -12, 0], out: [12, -38, 0], wait: [16, -33, 0], nibble: [16, -31, 1], bite: [14, -27, 4], lift: [19, -30, 2], fight: [18, -35, 4] },
}
const mix = (a, b, k) => a.map((v, i) => v + (b[i] - v) * k), ease = k => { k = Math.max(0, Math.min(1, k)); return k * k * (3 - 2 * k) }
const lifted = new Map() // when a line was first seen with a fish on it
function liftedAt(cast, t) {
  const key = cast.id + '/' + cast.bite
  if (!lifted.has(key) || lifted.get(key) > t) lifted.set(key, t)
  if (lifted.size > 16) lifted.delete(lifted.keys().next().value)
  return t - lifted.get(key)
}
// Which way the trainer at (x, y) looks: at the float.
export const toFloat = (cast, x, y) => {
  const dx = cast.x * 24 + 12 - x, dy = cast.y * 24 + 12 - y
  return Math.abs(dx) >= Math.abs(dy) ? dx < 0 ? 2 : 6 : dy < 0 ? 4 : 0
}
// The float lies a little beyond the middle of its cell, where nobody's head or body covers it.
export function floatAt(cast, x, y) {
  const face = toFloat(cast, x, y)
  return [cast.x * 24 + 12 + (face === 2 ? -6 : face === 6 ? 6 : 0), cast.y * 24 + 12 + (face === 4 ? -14 : face === 0 ? 4 : 0)]
}
// { face, hands, grip, tip, bend, fly }: fly, 0-1, is how far the float has flown.
// On a mount seen from the front its head is before the rider, who holds the rod out beside it.
const BESIDE = 10
export function rodOf(cast, x, y, t, mounted = false) {
  const face = toFloat(cast, x, y), { mode, k } = bobber(cast), shape = SHAPES[face === 0 ? 'front' : face === 4 ? 'behind' : 'side']
  const e = mode === 'fight' ? 9 : elapsed(cast)
  let at = shape.wait
  if (mode === 'fight') {
    const up = liftedAt(cast, t)
    at = up < LIFT ? mix(shape.bite, shape.lift, ease(up / .16)) : mix(shape.lift, shape.fight, ease((up - LIFT) / .25))
    if (up > LIFT) at = [at[0] + Math.sin(t * 17), at[1] + Math.sin(t * 23) * 1.5, at[2]]
  } else if (e < THROW.back) at = mix(shape.wait, shape.back, ease(e / THROW.back))
  else if (e < THROW.out) at = mix(shape.back, shape.out, ease((e - THROW.back) / (THROW.out - THROW.back)))
  else if (e < THROW.land + .3) at = mix(shape.out, shape.wait, ease((e - THROW.land) / .3))
  else if (mode === 'nibble') at = mix(shape.wait, shape.nibble, Math.sin(k * Math.PI))
  else if (mode === 'bite') at = mix(shape.wait, shape.bite, k)
  const past = mounted && face === 0 ? BESIDE : 0
  const s = face === 2 ? -1 : 1, pull = mode === 'fight' ? -2 : 0
  const [hand, other] = [shape.hand, shape.other].map(([u, v]) => [u * s + past, v + pull - past * .4])
  return { face, hands: face % 4 ? [hand, other] : [other, hand], grip: hand, tip: [at[0] * s + past, at[1] - past * .4], bend: at[2],
    fly: Math.max(0, Math.min(1, (e - THROW.out + .06) / (THROW.land - THROW.out))) }
}
// The points of the rod from its lower end to the tip, one for each pixel.
export function rodPoints({ grip: [a, b], tip: [u, v], bend }) {
  const far = Math.hypot(u - a, v - b) || 1, dx = (u - a) / far, dy = (v - b) / far
  // It bends upwards in the middle, so the tip hangs down to the fish.
  const side = dx < 0 ? -1 : 1, mid = [(a + u) / 2 + dy * bend * side + dx * bend * .6, (b + v) / 2 - dx * bend * side + dy * bend * .6], out = []
  for (let n = 4; n > 0; n--) out.push([a - dx * n, b - dy * n])
  const steps = Math.ceil(far + Math.abs(bend))
  for (let n = 0; n <= steps; n++) {
    const k = n / steps, q = 1 - k
    out.push([q * q * a + 2 * q * k * mid[0] + k * k * u, q * q * b + 2 * q * k * mid[1] + k * k * v])
  }
  return out
}
// Drawn over the trainer with the feet at (x, y); skin: the colour of the hand that closes round it.
export function drawRod(c, rod, x, y, skin) {
  const points = rodPoints(rod).map(([u, v]) => [Math.round(x + u), Math.round(y + v)]), n = points.length
  c.fillStyle = '#3b2430'
  points.forEach(([u, v], i) => i < n * .7 ? c.fillRect(u - 1, v - 1, 3, 3) : c.fillRect(u, v - 1, 1, 3))
  points.forEach(([u, v], i) => { c.fillStyle = i < 8 ? '#a5673c' : i > n - 4 ? '#ee473b' : i % 7 === 6 ? '#fff0c0' : '#e8b45c'; c.fillRect(u, v, 1, 1) })
  const [u, v] = [Math.round(x + rod.grip[0]), Math.round(y + rod.grip[1])]
  c.fillStyle = '#3b2430'; c.fillRect(u - 1, v + 1, 4, 4)
  c.fillStyle = '#b9c7cf'; c.fillRect(u, v + 2, 2, 2)
  c.fillStyle = skin || '#f2b98a'; c.fillRect(u - 1, v - 1, 3, 2)
}
