// Where somebody is drawn who stands at the water. The map is made of cells and one can stand anywhere
// in a cell of land, but the shore is drawn as a curve that cuts its corners (shores.js). Whoever would
// have their shoes in the painted water is drawn a few pixels further inland, up on the bank. The place
// the game counts with, the cells and the shore itself stay as they are.
//
// One rule for people, partners and wild creatures. Swimmers, boats and whoever is on a bridge or pier
// are in cells of water or planks and stay where they are; towards the planks it fades out.
const T = 24, STEPS = 6
// Half the width of two shoes, and how far they reach up and down from the point somebody stands on.
const SIDE = 6, UP = 4, DOWN = 2
const SHOES = [[-5, 0], [5, 0], [-4, -3], [4, -3], [0, 1]]
const PLANKS = 12 // pixels before a bridge within which it fades out

export function dryFeet(model, x, y) {
  const { rows } = model, i = Math.floor(x / T), j = Math.floor(y / T), own = rows[j]?.[i]
  if (!own || own === '~' || own === '+') return [x, y]
  let wet = false, planks = false
  for (let b = -1; b <= 1; b++) for (let a = -1; a <= 1; a++) { const k = rows[j + b]?.[i + a]; wet ||= k === '~'; planks ||= k === '+' }
  if (!wet) return [x, y]
  // Pixels to the drawn waterline, more than 0 in the water, between the middles of the pixels.
  const pixel = (u, v) => { const f = model.water(Math.floor(u / T), Math.floor(v / T)); return f ? f[(v % T + T) % T * T + (u % T + T) % T] : -40 }
  const depth = (u, v) => {
    u -= .5; v -= .5
    const a = Math.floor(u), b = Math.floor(v), p = u - a, q = v - b
    return (pixel(a, b) * (1 - p) + pixel(a + 1, b) * p) * (1 - q) + (pixel(a, b + 1) * (1 - p) + pixel(a + 1, b + 1) * p) * q
  }
  let near = 1
  if (planks) for (let b = -1; b <= 1; b++) for (let a = -1; a <= 1; a++) if (rows[j + b]?.[i + a] === '+') {
    const u = Math.max((i + a) * T - x, x - (i + a + 1) * T, 0), v = Math.max((j + b) * T - y, y - (j + b + 1) * T, 0)
    near = Math.min(near, Math.hypot(u, v) / PLANKS)
  }
  // Which way the water lies from (u, v), and how steeply it deepens there.
  const slope = (u, v) => {
    const gx = (depth(u + 2, v) - depth(u - 2, v)) / 4, gy = (depth(u, v + 2) - depth(u, v - 2)) / 4, g = Math.hypot(gx, gy)
    return g < .05 ? null : [gx / g, gy / g, Math.max(.6, Math.min(1.4, g))]
  }
  let u = x, v = y
  for (let n = 0; n < STEPS; n++) {
    const s = slope(u, v)
    if (!s) break
    const [dx, dy, steep] = s, into = depth(u, v) / steep + SIDE * Math.abs(dx) + (dy < 0 ? UP : DOWN) * Math.abs(dy)
    if (into < .05) break
    u -= dx * into; v -= dy * into
  }
  // Where the shore bends within a shoe's width: whichever edge of the shoes is still in the water.
  for (let n = 0; n < STEPS; n++) {
    let most = -.3, at = null
    for (const [a, b] of SHOES) { const d = depth(u + a, v + b); if (d > most) { most = d; at = [u + a, v + b] } }
    const s = at && slope(...at)
    if (!s) break
    u -= s[0] * (most + .5) / s[2]; v -= s[1] * (most + .5) / s[2]
  }
  // Never into a tree or a wall behind.
  const open = (a, b) => '.,=+'.includes(rows[Math.floor(b / T)]?.[Math.floor(a / T)] ?? 'T')
  while (near > 0 && !open(x + (u - x) * near, y + (v - y) * near)) near = Math.max(0, near - .1)
  return [x + (u - x) * near, y + (v - y) * near]
}
