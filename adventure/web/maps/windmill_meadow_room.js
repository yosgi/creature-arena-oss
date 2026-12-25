// Windmill Meadow: room for whoever has their hands on something. The picture of a working trainer
// moves a little to where the hands reach (map_detail.js busy, windmill_meadow_story.js holds). A friend
// who stands there takes half a step aside for as long, in the picture only.
import { clamp } from './pix.js'

const T = 24, SPEED = 110, STAY = .8  // px/s; seconds they stay aside after the work, for the next press
// How far away the friend has to be: beside, on the side of the hands, behind, and in front, where the
// head and the name would cover the hands.
const BESIDE = 23, HANDS = 36, BEHIND = 20, FRONT = 36
// at: where somebody works, [x, y, way, front]; way -1 or 1: the side of the hands and what they hold, 0
// without one; front: how far before them the friend hides them, FRONT unless something sits on the friend's head.
const sides = ([, , way = 0]) => [way < 0 ? HANDS : BESIDE, way > 0 ? HANDS : BESIDE]
export const covers = (at, [x, y]) => {
  const [left, right] = sides(at), dx = x - at[0], dy = y - at[1]
  return dx > -left && dx < right && dy > -BEHIND && dy < (at[3] ?? FRONT)
}
// The nearest free place around the worker, rather beside than before or behind.
export function stepAside(at, [x, y], open) {
  if (!covers(at, [x, y])) return [x, y]
  const [left, right] = sides(at), near = (list, v) => list.sort((a, b) => Math.abs(a - v) - Math.abs(b - v))
  const across = near([at[0] - left, at[0] + right], x), along = near([at[1] - BEHIND, at[1] + (at[3] ?? FRONT)], y)
  const ways = [...across.map(u => [u, y]), ...along.map(v => [x, v]), ...across.flatMap(u => [-12, 12, -24, 24].map(d => [u, y + d]))]
  return ways.find(q => open(...q)) || [x, y]
}
const state = [0, 1].map(() => ({ d: [0, 0], goal: null, key: '', until: 0, t: 0, going: false }))
// pos: the ground points of both. at[i]: where i works, or null. may[i]: stands there with free hands.
export function makeRoom(pos, at, may, open, t) {
  return pos.map((p, i) => {
    const g = state[i], dt = clamp(t - g.t, 0, .1), work = at[1 - i]
    if (t < g.t || t - g.t > 1) Object.assign(g, { d: [0, 0], goal: null, key: '', until: 0 })
    g.t = t
    if (!p || !may[i] || at[i]) { g.goal = null; g.key = '' } else if (work) {
      // The same place for as long as neither of the two moves.
      const key = [...work, ...p].map(v => Math.round(v)).join()
      if (key !== g.key) { g.key = key; const q = stepAside(work, p, open); g.goal = [q[0] - p[0], q[1] - p[1]] }
      g.until = t + STAY
    } else if (t > g.until) { g.goal = null; g.key = '' }
    const [u, v] = g.goal || [0, 0], dx = u - g.d[0], dy = v - g.d[1], far = Math.hypot(dx, dy), k = far ? Math.min(1, SPEED * dt / far) : 0
    g.d = [g.d[0] + dx * k, g.d[1] + dy * k]; g.going = far * (1 - k) > .5
    return p && (g.d[0] || g.d[1]) ? [p[0] + g.d[0], p[1] + g.d[1]] : p
  })
}
// Whether this one takes the half step just now.
export const stepping = i => state[i].going
// Where one can stand: both feet on open ground.
export const openGround = (rows, closed = () => false) => (x, y) => [-6, 6].every(d => '.=+,'.includes(rows[Math.floor(y / T)]?.[Math.floor((x + d) / T)] ?? 'T')) && !closed(x, y)
