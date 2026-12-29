// While a trainer talks, handles something or takes part in a scene, their partner keeps out of the
// picture: off the hands, the thing and every face. It walks to a free place beside or behind them, and
// walks after its trainer again once they go on. The server says what each trainer attends to
// (field/placing.py attention). Partners with a part of their own are not asked (world.js).
const HALF = 24     // pixels to the side at which a partner of normal size no longer covers somebody
const FRONT = 34    // pixels further south at which it only covers feet
const RINGS = [30, 38, 48], TURNS = 16
const FAR = 160     // after a jump the partner comes along in the ordinary way, and an older point is void
const gap = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1])
const states = new Map()  // seat -> { key, spot }
// Where each trainer was drawn last: on a bench, or with their hands on something, that is not where they
// stand on the ground.
const drawn = new Map()  // seat -> { ground, seen }
export const bodyAt = (seat, ground, seen) => { drawn.set(seat, { ground: [...ground], seen: [...seen] }) }
export function body(seat, ground) {
  const d = drawn.get(seat)
  return d && gap(d.ground, ground) < 6 ? d.seen : ground
}

export function reach(a, b, free) {
  const n = Math.max(1, Math.ceil(gap(a, b) / 1.5))
  for (let k = 1; k <= n; k++) if (!free(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n)) return false
  return true
}
// How much somebody at q loses when the partner stands at p: their face and hands, or the partner itself
// behind them.
// q[2]: by how much it is wider than a person; p[2]: by how much the partner is.
const covers = (p, q) => {
  const dx = Math.abs(p[0] - q[0]) - (q[2] || 0) - (p[2] || 0), dy = p[1] - q[1]
  if (dx >= HALF || dy <= (q[2] ? -46 : -30) || dy >= FRONT) return 0 // a large creature also hides what is behind it
  return dy > -6 ? 1 : dx < 14 ? .45 : .15
}
// at: what the trainer attends to; look: everybody whose face counts; near: others who stand there.
export function cost(p, at, owner, look, near, free) {
  const hands = [(at[0] + owner[0]) / 2, (at[1] + owner[1]) / 2]
  let sum = 0
  for (const q of [at, owner, hands, ...look]) sum += covers(p, q) * 100
  if (gap(p, at) < 26) sum += 100
  for (const q of near) sum += covers(p, q) * 60 + (gap(p, q) < 20 + (q[2] || 0) ? 60 : 0)
  // Right behind something solid, such as hay or a wall, it is hidden, or shows through it.
  if (!free(p[0], p[1] + 16) || !free(p[0], p[1] + 34)) sum += 45
  return sum
}
// wide: half of what a large partner is wider than a person.
export function choose(at, owner, from, look, near, free, wide = 0) {
  const stays = cost([from[0], from[1], wide], at, owner, look, near, free)
  if (stays < 20 && gap(from, owner) < 60) return null
  let best = null, least = stays - 10
  for (const r of RINGS.map(r => r + wide)) for (let k = 0; k < TURNS; k++) {
    const turn = k * 2 * Math.PI / TURNS, p = [owner[0] + Math.cos(turn) * r, owner[1] + Math.sin(turn) * r, wide]
    // A little preference: near, and rather behind the trainer, seen from the thing.
    const back = ((p[0] - owner[0]) * (at[0] - owner[0]) + (p[1] - owner[1]) * (at[1] - owner[1])) / (r * (gap(at, owner) || 1))
    const sum = cost(p, at, owner, look, near, free) + r * .2 + gap(p, from) * .1 + back * 4
    if (sum >= least || !free(p[0] - 7, p[1]) || !free(p[0] + 7, p[1]) || !reach(owner, p, free)) continue
    best = [p[0], p[1]]
    least = sum
  }
  return best
}
// Two partners that came to rest in one place: one of them goes a little aside and stays there until its
// trainer walks on. follower and other: as motion.companionStep keeps them; near: everybody else there.
const parted = new Set()
export const onOneSpot = (a, b) => Math.abs(a[0] - b[0]) < 22 && Math.abs(a[1] - b[1]) < 20
export function part(seat, owner, moving, follower, other, look, near, free, dt) {
  const key = 'part' + seat
  if (!moving && follower && other && !follower.moving && !other.moving && onOneSpot(follower.pos, other.pos)) parted.add(seat)
  if (moving || !follower || !other) parted.delete(seat)
  if (!parted.has(seat)) return step(key)
  return step(key, owner, owner, moving, follower, look, [other.pos, ...near], free, dt)
}
// What the server wants kept free near this trainer, clear = [boxes, ways] in pixels: { at, near } as step takes them,
// or null. at: whom they look at; near: everybody else of it and points along each way.
const LONG = 18, CLOSE = 130
export function kept(clear, owner) {
  if (!clear) return null
  const feet = clear[0].map(([a, , c, d]) => [(a + c) / 2, d - 8, Math.max(0, (c - a) / 2 - 14)]), near = [...feet]
  for (const way of clear[1]) way.forEach((q, k) => {
    const next = way[k + 1] || q, n = Math.max(1, Math.ceil(gap(q, next) / LONG))
    for (let m = 0; m < n; m++) near.push([q[0] + (next[0] - q[0]) * m / n, q[1] + (next[1] - q[1]) * m / n])
  })
  const close = near.filter(q => gap(q, owner) < CLOSE).sort((p, q) => gap(p, owner) - gap(q, owner))
  if (!close.length) return null
  const at = feet[0] && gap(feet[0], owner) < CLOSE ? feet[0] : close[0]
  return { at, near: close.filter(q => q !== at) }
}
// One frame. owner: where the trainer stands on the ground, which can be walked to; body() says where
// they are seen. follower: as motion.companionStep keeps it. Returns it, moved, or null to follow as usual.
export function step(seat, at, owner, moving, follower, look, near, free, dt) {
  if (!at || moving || !follower || gap(at, owner) > FAR || gap(follower.pos, owner) > FAR) { states.delete(seat); return null }
  let s = states.get(seat)
  const seen = body(seat, owner), faces = gap(seen, owner) > 3 ? [seen, ...look] : look
  const key = [at, owner, ...faces, ...near].map(q => Math.round(q[0] / 4) + ',' + Math.round(q[1] / 4)).join(';')
  if (s?.key !== key) {
    const from = s?.spot || follower.pos
    s = { key, spot: choose(at, owner, from, faces, near, free, follower.wide) || s?.spot || null }
    states.set(seat, s)
  }
  if (!s.spot) return null
  // Straight there, or along the way of its trainer until the place is in sight.
  let trail = follower.trail.map(q => [...q]), goal = s.spot
  const direct = reach(follower.pos, goal, free)
  if (!direct) {
    while (trail.length && gap(trail[0], follower.pos) < 1) trail.shift()
    goal = trail[0] || owner
  }
  const far = gap(follower.pos, goal), k = far < .5 ? 1 : Math.min(1, Math.min(150, Math.max(55, far * 6)) * dt / far)
  let pos = [follower.pos[0] + (goal[0] - follower.pos[0]) * k, follower.pos[1] + (goal[1] - follower.pos[1]) * k]
  if (!free(...pos)) pos = follower.pos  // the very corner of a wall
  if (direct) trail = [[...owner]]
  let length = trail.length ? gap(pos, trail[0]) : 0
  for (let n = 1; n < trail.length; n++) length += gap(trail[n - 1], trail[n])
  const moved = gap(pos, follower.pos), walk = far > 1.5 && moved > 0, [u, v] = walk ? goal : at
  const face = (Math.round(Math.atan2(follower.pos[0] - u, v - follower.pos[1]) * 4 / Math.PI) + 8) % 8
  return { ...follower, pos, anchor: [...owner], trail, length, face, moving: walk, motionTime: walk ? .22 : 0, headingAt: pos,
    walkPhase: follower.walkPhase + moved / 90, idlePhase: follower.idlePhase + (walk ? 0 : dt * .5) }
}
