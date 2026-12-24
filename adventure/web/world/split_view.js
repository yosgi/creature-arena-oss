// One screen for two trainers: where the camera of each half looks and where the line between them runs.
//
// The halves start from the natural places (camera.js: halves). Then each one makes room for what lies
// over the page: the panels in the corners, a dialogue box, an open window of one player. The line runs
// between the two trainers, wherever that has put them, and never through one.
import { halfPlane, parted, seamShown } from './camera.js'
import { aimed, BODY, GAP, shift } from './free_room.js'

const PAD = 7 // world pixels between a trainer and the line
const TURN = .5, STAY = .35, WAIT = .2 // seconds
const SIDE = 34 // how far a trainer stays from the edge of an upright half
const BESIDE = 40 // room a trainer keeps beside the window of the other one, for their hint and partner
const ease = k => k * k * (3 - 2 * k)
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
const mix = (p, q, k) => p.map((v, i) => v + (q[i] - v) * k)

// Head to feet and the name above, of somebody standing at (x, y) in a view. up: higher on a mount;
// wide: how far a swing goes to the sides.
export const bodyAt = ([x, y], { up = 0, wide = 0 } = {}) => [x - BODY.left - wide, y - BODY.up - up, x + BODY.right + wide, y + BODY.down]
export const overlap = (a, b) => a[0] < b[2] && a[2] > b[0] && a[1] < b[3] && a[3] > b[1]

// How far the line has to leave the middle of the picture, along the direction from the first trainer to
// the second, to be clear of both bodies. room: what is left between them.
export function lineOffset(bodies, ux, uy, w, h) {
  const along = ([a, b, c, d]) => [[a, b], [c, b], [a, d], [c, d]].map(([x, y]) => (x - w / 2) * ux + (y - h / 2) * uy)
  const from = Math.max(...along(bodies[0])), to = Math.min(...along(bodies[1]))
  return { off: to - from < 2 * PAD ? (from + to) / 2 : clamp(0, from + PAD, to - PAD), room: to - from }
}

// While a box or a window lies where one of the trainers would be, the halves stand upright beside each
// other, on the sides of the players' panels. They stay so until it is closed.
const upright = { k: 0, on: false, t: -1e9, hit: null, open: -1e9 }
function turned(t, open, hit) {
  const u = upright, dt = t - u.t, away = dt < 0 || dt > 1
  u.t = t
  if (away) { u.on = false; u.hit = null; u.open = -1e9 }
  if (open) u.open = t
  if (!open && t - u.open > STAY) { u.on = false; u.hit = null }
  if (hit) { u.hit ??= t; if (away || t - u.hit >= WAIT) u.on = true }
  else u.hit = null
  u.k = away ? +u.on : clamp(u.k + (u.on ? dt : -dt) / TURN, 0, 1)
  return ease(u.k)
}

// parts: the natural halves; people: by seat { at, up, wide }, where they are drawn in the world;
// corner(x, y, low): that place kept on the map, `low` pixels further down than its edge at most;
// controls: panels, boxes: dialogue boxes, windows: [{ seat, rect }] open for one player, all in the view;
// speakers: by seat, where the one stands who talks to them; right: the seat whose panels are on the
// right; can: whether the halves may be turned upright here.
// Returns { at, u: [ux, uy], off, half, shown }; half is null while both see the same.
export function arrange({ t, w, h, parts, people, corner, controls = [], boxes = [], windows = [], speakers = [], right = null, can = true, bodies = true }) {
  const at = parts.map(p => p.at), k = parted(parts), seats = [0, 1]
  const seen = i => [people[i].at[0] - at[i][0], people[i].at[1] - at[i][1]]
  const onScreen = (q, i) => q && [q[0] - at[i][0], q[1] - at[i][1]]
  const inView = q => q && q[0] > 0 && q[0] < w && q[1] > 0 && q[1] < h + 44 ? q : null
  const feet = seats.map(seen), said = seats.map(i => inView(onScreen(speakers[i], i)))
  // Together they move alike; the further the two pictures part, the more each goes by its own trainer.
  const both = shift('both', t, w, h, feet, controls, { boxes, people: feet, speaker: said.find(Boolean) })
  const own = seats.map(i => shift('half' + i, t, w, h, [feet[i]], controls, { boxes, people: [feet[i]], speaker: said[i] }))
  const place = (i, move) => corner(at[i][0] - move[0], at[i][1] - move[1], Math.max(0, -move[1]))
  let out = seats.map(i => place(i, mix(both, own[i], k)))
  let [ux, uy] = parts.u
  const goal = seats.map(i => place(i, mix(aimed('both'), aimed('half' + i), k)))
  const body = (ats, i) => bodyAt([people[i].at[0] - ats[i][0], people[i].at[1] - ats[i][1]], people[i])
  const open = can && bodies && (boxes.length || windows.length)
  const hit = open && seats.some(i => boxes.some(b => overlap(body(goal, i), b)) || windows.some(q => q.seat !== i && overlap(body(goal, i), [q.rect[0] - BESIDE, q.rect[1], q.rect[2] + BESIDE, q.rect[3]]))
    || k > .5 && lineOffset(seats.map(n => body(goal, n)), ux, uy, w, h).room < 2 * PAD)
  const e = turned(t, open, hit)
  if (e) {
    const left = right === null ? +(ux < 0) : 1 - right
    out = mix2(out, seats.map(i => beside(i, i === left ? 0 : 1)), e)
    const from = Math.atan2(uy, ux), to = left ? Math.PI : 0
    let way = to - from
    if (way > Math.PI) way -= 2 * Math.PI
    ux = Math.cos(from + way * e); uy = Math.sin(from + way * e)
  }
  function beside(i, side) {
    const l = side * w / 2, r = l + w / 2, [x, y] = people[i].at, up = BODY.up + (people[i].up || 0)
    const top = Math.min(h, ...boxes.filter(b => b[2] > l && b[0] < r && b[1] > h * .25).map(b => b[1]))
    const q = speakers[i], near = q && Math.abs(q[0] - x) < w / 4 && Math.abs(q[1] - y) < 80 ? q : null
    const lower = near ? Math.max(0, near[1] - y) : 0, higher = near ? Math.max(0, y - near[1]) : 0
    const v = Math.max(up + GAP, Math.min(Math.max(h * .55, up + higher + GAP), top - BODY.down - GAP - lower))
    const u = near ? clamp((l + r) / 2 - (near[0] - x) / 2, l + SIDE, r - SIDE) : (l + r) / 2
    const [a, b] = corner(x - u, y - v, h)
    return [clamp(a, x - r + SIDE, x - l - SIDE), b]
  }
  const same = Math.hypot(out[0][0] - out[1][0], out[0][1] - out[1][1]) < .01
  const off = same || !bodies ? 0 : lineOffset(seats.map(i => body(out, i)), ux, uy, w, h).off
  return { at: out, u: [ux, uy], off, shown: seamShown([{ at: out[0], half: !same }, { at: out[1] }]),
    half: same ? null : [halfPlane(w, h, -ux, -uy, -off), halfPlane(w, h, ux, uy, off)] }
}
const mix2 = (p, q, k) => p.map((v, i) => mix(v, q[i], k))
