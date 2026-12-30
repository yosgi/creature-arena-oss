// One screen for two trainers: where the camera of each half looks and where the line between them runs.
//
// The halves start from the natural places (camera.js: halves). Then each one makes room for what lies
// over the page: the panels in the corners, a dialogue box, an open window of one player. The line runs
// between the two trainers, wherever that has put them, and never through one. Whoever or whatever a
// trainer talks to or handles (subjects.js) stays whole in the same half, as far as it fits.
import { halfPlane, parted, seamShown } from './camera.js'
import { aimed, begins, BODY, GAP, glide, heldBoxes, shift } from './free_room.js'
import { mainPart, union } from './subjects.js'

const PAD = 7 // world pixels between a trainer and the line
const TURN = .5, STAY = .35, WAIT = .2 // seconds
const SIDE = 34 // how far a trainer stays from the edge of an upright half
// How far the line has turned to the wrong side for the panels before the halves stand upright, and until when they do. One
// half above the other fits panels on either side (FLAT and STEEP in couch_sides.js).
const CROSSED = .66, UNCROSSED = .45
const OVER = 40 // how far the box of one may reach into the half of the other
const BESIDE = 40 // room a trainer keeps beside the window of the other one, for their hint and partner
const ease = k => k * k * (3 - 2 * k)
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
const mix = (p, q, k) => p.map((v, i) => v + (q[i] - v) * k)

// Head to feet and the name above, of somebody standing at (x, y) in a view. up: higher on a mount;
// wide: how far a swing goes to the sides.
export const bodyAt = ([x, y], { up = 0, wide = 0 } = {}) => [x - BODY.left - wide, y - BODY.up - up, x + BODY.right + wide, y + BODY.down]
export const overlap = (a, b) => a[0] < b[2] && a[2] > b[0] && a[1] < b[3] && a[3] > b[1]

const moved = (b, [dx, dy]) => [b[0] + dx, b[1] + dy, b[2] + dx, b[3] + dy]
const JUST = 8 // px between the two cameras once they are two
const EDGE = 2 // px between a group and the edge of the screen
// The way into the frame; what is larger keeps its upper left part.
const into = (b, f) => [0, 1].map(n => b[n] < f[n] || b[n + 2] - b[n] > f[n + 2] - f[n] ? f[n] - b[n] : Math.min(0, f[n + 2] - b[n + 2]))
// How far a box can go in this direction before it leaves the frame.
const slack = (b, f, d) => Math.max(0, Math.min(...[0, 1].map(n => (Math.abs(d[n]) < 1e-6 ? 1e9 : (d[n] > 0 ? f[n + 2] - b[n + 2] : f[n] - b[n]) / d[n]))))
const LEVELS = [[0, 0], [0, 1], [1, 0], [1, 1]] // by seat: 0 all of its company, 1 the main part of it
// Moves the two cameras apart until the line has room between both groups. at: where the cameras go;
// groups(level): by seat the box of the trainer with their company in the world; floor(box): the top of
// what lies over the picture below it. Returns { at, level, fits }.
function makeRoom({ at, groups, ux, uy, w, h, floor, corner, low }) {
  let first = null
  for (const level of LEVELS) {
    const G = groups(level), out = at.map(p => [...p]), on = i => moved(G[i], [-out[i][0], -out[i][1]])
    const frame = i => [EDGE, EDGE, w - EDGE, floor(on(i)) - EDGE]
    const move = (i, [dx, dy]) => { out[i] = corner(out[i][0] - dx, out[i][1] - dy, low) }
    for (const i of [0, 1]) move(i, into(on(i), frame(i)))
    const room = () => lineOffset([on(0), on(1)], ux, uy, w, h).room - 2 * PAD
    // First both go half of the way, then each what the other could not.
    for (const share of [.5, 1, 1]) for (const i of [0, 1]) {
      const need = -room() * (i || share === 1 ? 1 : share), d = i ? [ux, uy] : [-ux, -uy]
      if (need > 0) { const n = Math.min(need, slack(on(i), frame(i), d)); move(i, [d[0] * n, d[1] * n]) }
    }
    const inside = i => { const b = on(i), f = frame(i); return b[0] > f[0] - 6 && b[1] > f[1] - 6 && b[2] < f[2] + 6 && b[3] < f[3] + 3 }
    const got = { at: out, level, fits: room() > -1 && inside(0) && inside(1) }
    if (got.fits) return got
    first ||= got
  }
  return { ...first, level: [1, 1] }
}

// The same while both share one picture: it moves as a whole until all of them are in it, or at least the
// main parts (fits: all of them).
function makeWhole({ at, groups, w, h, floor, corner, low }) {
  for (const level of [LEVELS[0], LEVELS[3]]) {
    const all = union(groups(level)), on = p => moved(all, [-p[0], -p[1]]), start = on(at[0])
    const frame = [EDGE, EDGE, w - EDGE, floor(start) - EDGE], [dx, dy] = into(start, frame), to = corner(at[0][0] - dx, at[0][1] - dy, low), b = on(to)
    if (b[0] > frame[0] - 1 && b[1] > frame[1] - 1 && b[2] < frame[2] + 1 && b[3] < frame[3] + 1) return { at: [to, to], fits: !level[0] }
  }
  return { at, fits: false }
}

// How far the line has to leave the middle of the picture, along the direction from the first trainer to
// the second, to be clear of both bodies. room: what is left between them.
export function lineOffset(bodies, ux, uy, w, h) {
  const along = ([a, b, c, d]) => [[a, b], [c, b], [a, d], [c, d]].map(([x, y]) => (x - w / 2) * ux + (y - h / 2) * uy)
  const from = Math.max(...along(bodies[0])), to = Math.min(...along(bodies[1]))
  return { off: to - from < 2 * PAD ? (from + to) / 2 : clamp(0, from + PAD, to - PAD), room: to - from, from, to }
}

// While a box or a window lies where one of the trainers would be, or the two stand the other way round
// than their panels, the halves stand upright beside each other, on the sides of the players' panels. They
// stay so until that is over.
const upright = { k: 0, on: false, crossed: false, t: -1e9, hit: null, open: -1e9, left: null, way: null }, lying = {}
function turned(t, open, hit) {
  const u = upright, dt = t - u.t, away = dt < 0 || dt > 1 || begins('split', t)
  u.t = t
  if (away) { u.on = false; u.hit = null; u.open = -1e9 }
  if (open) u.open = t
  if (!open && t - u.open > STAY) { u.on = false; u.hit = null }
  if (hit) { u.hit ??= t; if (away || t - u.hit >= WAIT) u.on = true }
  else u.hit = null
  u.k = away ? +u.on : clamp(u.k + (u.on ? dt : -dt) / TURN, 0, 1)
  if (!u.k && !u.on) u.left = u.way = null
  return ease(u.k)
}
// The way the line turns, chosen when it starts: whoever is on the left then stays there, and it goes on in
// the same direction when the two pass each other meanwhile.
function turnTo(from, left, e) {
  const u = upright, round = 2 * Math.PI
  u.left ??= left
  const to = u.left ? Math.PI : 0, near = e < 1 && u.way !== null ? u.way : 0
  u.way = to - from - round * Math.round((to - from - near) / round)
  return u.way
}

// parts: the natural halves; people: by seat { at, up, wide }, where they are drawn in the world;
// corner(x, y, low): that place kept on the map, `low` pixels further down than its edge at most;
// controls: panels, boxes: dialogue boxes, windows: [{ seat, rect }] open for one player, all in the view;
// A box of one player has their seat.
// speakers: by seat, where the one stands who talks to them; right: the seat whose panels are on the
// right; can: whether the halves may be turned upright here.
// things: by seat, [{ box, face, thing }] in the world, what the trainer talks to or handles.
// oneTalk: both read the same lines: near enough they get one whole picture, with everybody in it.
// Returns { at, u: [ux, uy], off, half, shown }; half is null while both see the same.
export function arrange({ t, w, h, parts, people, corner, controls = [], boxes = [], windows = [], speakers = [], right = null, can = true, bodies = true, things = [[], []], oneTalk = false }) {
  const at = parts.map(p => p.at), k = parted(parts), seats = [0, 1]
  // Two pictures already, however close to each other: from here on the company needs its room.
  const two = clamp(Math.hypot(at[0][0] - at[1][0], at[0][1] - at[1][1]) / JUST, 0, 1)
  const seen = i => [people[i].at[0] - at[i][0], people[i].at[1] - at[i][1]]
  const onScreen = (q, i) => q && [q[0] - at[i][0], q[1] - at[i][1]]
  const inView = q => q && q[0] > 0 && q[0] < w && q[1] > 0 && q[1] < h + 44 ? q : null
  const feet = seats.map(seen), foot = q => q && [(q.box[0] + q.box[2]) / 2, q.box[3] - BODY.down]
  const said = seats.map(i => inView(onScreen(speakers[i] || foot(things[i][0]), i)))
  // Together they move alike; the further the two pictures part, the more each goes by its own trainer.
  const both = shift('both', t, w, h, feet, controls, { boxes, people: feet, speaker: said.find(Boolean) })
  const own = seats.map(i => shift('half' + i, t, w, h, [feet[i]], controls, { boxes, people: [feet[i]], speaker: said[i] }))
  const place = (i, move) => corner(at[i][0] - move[0], at[i][1] - move[1], Math.max(0, -move[1]))
  let out = seats.map(i => place(i, mix(both, own[i], k)))
  let [ux, uy] = parts.u
  const goal = seats.map(i => place(i, mix(aimed('both'), aimed('half' + i), k)))
  const body = (ats, i) => bodyAt([people[i].at[0] - ats[i][0], people[i].at[1] - ats[i][1]], people[i])
  // The two stand the other way round than their panels: the halves keep to the panels until these change.
  const wrong = right === null ? 0 : right ? -ux : ux
  const crossed = upright.crossed = can && bodies && k > (upright.crossed ? 0 : .3) && wrong > (upright.crossed ? UNCROSSED : CROSSED)
  const open = can && bodies && (boxes.length || windows.length || crossed)
  // The box of one over the half of the other hides the ground they walk on, also where they do not stand.
  const reaches = ({ seat, 0: l, 1: a, 2: r, 3: b }) => seat !== undefined && Math.max(...[[l, a], [r, a], [l, b], [r, b]].map(([x, y]) => (seat ? -1 : 1) * ((x - w / 2) * ux + (y - h / 2) * uy))) > OVER
  const hit = open && (crossed || k > .3 && boxes.some(reaches) || seats.some(i => boxes.some(b => overlap(body(goal, i), b)) || windows.some(q => q.seat !== i && overlap(body(goal, i), [q.rect[0] - BESIDE, q.rect[1], q.rect[2] + BESIDE, q.rect[3]]))
    || k > .5 && lineOffset(seats.map(n => body(goal, n)), ux, uy, w, h).room < 2 * PAD))
  // The next line may be shorter or come a moment later: the upright halves keep to the box as it was.
  const over = heldBoxes(lying, t, boxes)
  const company = things.some(q => q.length) && bodies
  // The trainer and their company in the world.
  const group = (i, main) => union([bodyAt(people[i].at, people[i]), ...things[i].map(q => (main ? mainPart(q, people[i].at) : q.box))])
  const groups = level => seats.map(i => group(i, level[i]))
  const floor = b => Math.min(h, ...boxes.filter(q => q[2] > b[0] && q[0] < b[2] && q[1] > h * .25).map(q => q[1]))
  const one = shared(t, oneTalk && can && bodies, two || hit || upright.k, () => gathered({ people, speakers, groups, floor, corner, w, h, from: goal }))
  const plan = company && two ? makeRoom({ at: goal, groups, ux, uy, w, h, floor, corner, low: boxes.length ? h : 0 }) : null
  const whole = company && two < 1 ? makeWhole({ at: goal, groups, w, h, floor, corner, low: boxes.length ? h : 0 }) : null
  const crowded = open && company && !(two < .5 ? whole.fits : plan.fits && !plan.level[0] && !plan.level[1])
  const e = turned(t, open && !one.on, !one.on && (hit || crowded))
  const push = seats.map(i => glide('push' + i, t, [0, 1].map(n => (plan ? (plan.at[i][n] - goal[i][n]) * two : 0) + (whole ? (whole.at[i][n] - goal[i][n]) * (1 - two) : 0))))
  if (push.some(p => p[0] || p[1])) out = seats.map(i => corner(out[i][0] + push[i][0], out[i][1] + push[i][1], h))
  let stand = plan ? plan.at : goal, level = plan?.level || [0, 0], turn = [ux, uy]
  if (e || crowded) {
    const from = Math.atan2(uy, ux), way = turnTo(from, right === null ? +(ux < 0) : 1 - right, e), left = upright.left, to = left ? Math.PI : 0
    const sides = seats.map(i => beside(i, i === left ? 0 : 1))
    out = mix2(out, sides, e)
    ux = Math.cos(from + way * e); uy = Math.sin(from + way * e)
    if (upright.on) { stand = sides; level = seats.map(i => +!fitsBeside(group(i, 0), topBeside(i === left ? 0 : 1))); turn = [Math.cos(to), 0] }
  }
  function topBeside(side) {
    const l = side * w / 2, r = l + w / 2
    return Math.min(h, ...over.filter(b => b[2] > l && b[0] < r && b[1] > h * .25).map(b => b[1]))
  }
  // The place of the trainer in an upright half glides, so that nothing jumps when the line, the box or the
  // speaker changes; once all is closed it stays while the halves turn back.
  function beside(i, side) {
    // Below the map there is nothing to see: the half goes no further down than the box over it is high.
    const [low] = glide('low' + i, t, open ? [h - topBeside(side), 0] : aimed('low' + i))
    const l = side * w / 2, r = l + w / 2, [x, y] = people[i].at
    const [u, v] = glide('side' + i, t, open ? placeBeside(i, side) : aimed('side' + i)), [a, b] = corner(x - u, y - v, low)
    // At the edge of the map the half looks past it rather than cut anybody off.
    const g = around(i, side), [before, after] = glide('margin' + i, t, open ? [Math.max(SIDE, PAD - g[0]), Math.max(SIDE, PAD + g[2])] : aimed('margin' + i))
    return [clamp(a, x - r + after, x - l - before), b]
  }
  // The trainer and what the half has to show, measured from the feet.
  function around(i, side) { return moved(group(i, +!fitsBeside(group(i, 0), topBeside(side))), people[i].at.map(v => -v)) }
  function placeBeside(i, side) {
    const l = side * w / 2, r = l + w / 2, [x, y] = people[i].at, up = BODY.up + (people[i].up || 0)
    const top = topBeside(side)
    if (company && things[i].length) {
      const g = around(i, side)
      return [clamp((l + r - g[0] - g[2]) / 2, l + SIDE, r - SIDE), Math.max(up + GAP, Math.min(Math.max(h * .55, GAP - g[1]), top - GAP - g[3]))]
    }
    const q = speakers[i], near = q && Math.abs(q[0] - x) < w / 4 && Math.abs(q[1] - y) < 80 ? q : null
    const lower = near ? Math.max(0, near[1] - y) : 0, higher = near ? Math.max(0, y - near[1]) : 0
    return [near ? clamp((l + r) / 2 - (near[0] - x) / 2, l + SIDE, r - SIDE) : (l + r) / 2,
      Math.max(up + GAP, Math.min(Math.max(h * .55, up + higher + GAP), top - BODY.down - GAP - lower))]
  }
  // A small room stays one whole picture: all of it moves aside for the window of one of them.
  if (one.k && one.at) out = out.map(p => mix(p, one.at, one.k))
  const [dx] = glide('room', t, [can || !windows.length ? 0 : aside(windows, i => body(out, i), w), 0])
  if (dx) out = out.map(([x, y]) => [Math.round((x - dx) * 2) / 2, y])
  const same = Math.hypot(out[0][0] - out[1][0], out[0][1] - out[1][1]) < .01
  // The line leaves the company alone too; it glides there when a talk begins, always between the trainers.
  const boxAt = (ats, main) => seats.map(i => moved(group(i, main[i]), [-ats[i][0], -ats[i][1]])), plain = (ats, u) => lineOffset(seats.map(i => body(ats, i)), ...u, w, h)
  const besides = company && two ? lineOffset(boxAt(stand, level), ...turn, w, h).off - plain(stand, turn).off : 0
  const [bend] = glide('line', t, [besides, 0])
  let off = 0
  if (!same && bodies) {
    const own = plain(out, [ux, uy])
    off = own.off + bend
    if (bend) off = own.room < 2 * PAD ? own.off : clamp(off, own.from + PAD, own.to - PAD)
  }
  return { at: out, u: [ux, uy], off, shown: seamShown([{ at: out[0], half: !same }, { at: out[1] }]),
    half: same ? null : [halfPlane(w, h, -ux, -uy, -off), halfPlane(w, h, ux, uy, off)] }
}
// One picture for a talk both read, while the friends stand near each other: it comes and goes smoothly.
const joined = { k: 0, on: false, at: null, t: -1e9 }
function shared(t, talk, split, find) {
  const s = joined, dt = t - s.t, away = dt < 0 || dt > 1 || begins('split', t)
  s.t = t
  if (away) Object.assign(s, { k: 0, on: false, at: null })
  const at = talk && (s.on || split) ? find() : null
  if (at) s.at = s.at ? mix(s.at, at, Math.min(1, Math.max(0, dt) * 6)) : at
  s.on = !!at
  if (!s.on && !s.k) s.at = null
  s.k = away ? +s.on : clamp(s.k + (s.on ? dt : -dt) / TURN, 0, 1)
  return { on: s.on, at: s.at, k: ease(s.k) }
}
// Where that picture is, or null when it cannot hold both trainers above the box. Whoever speaks is in it
// and, when there is room, what else they talk about. Somebody who speaks from afar, on their way out,
// does not part two trainers who stand together: the picture goes as far towards them as it can.
function gathered({ people, speakers, groups, floor, corner, w, h, from }) {
  const said = speakers.filter(Boolean).map(q => bodyAt(q)), alone = people.map(q => bodyAt(q.at, q)), low = floor([0, 0, w, h]) - GAP
  for (const company of [[...groups(LEVELS[0]), ...said], [...groups(LEVELS[3]), ...said], [...alone, ...said], alone]) {
    const all = union(company)
    if (all[2] - all[0] > w - 2 * GAP || all[3] - all[1] > low - 2 * GAP) continue
    const far = company === alone && said.length ? union(said) : null, x = (all[0] + all[2] - w) / 2
    const at = corner(far ? clamp((far[0] + far[2] - w) / 2, all[2] + GAP - w, all[0] - GAP) : x,
      clamp(far ? (far[1] + far[3] - low) / 2 : (from[0][1] + from[1][1]) / 2, all[3] - low, all[1] - GAP), h), b = moved(all, [-at[0], -at[1]])
    if (b[0] > -1 && b[1] > -1 && b[2] < w + 1 && b[3] < low + GAP) return at
  }
  return null
}
// How far to the side the picture goes until the friend stands beside the window; 0 where there is no room.
function aside(windows, body, w) {
  const right = windows.map(q => q.rect[0] + q.rect[2] > w)
  if (right.some(v => v !== right[0])) return 0
  const [side, sign] = right[0] ? [0, 1] : [2, -1], edge = right[0] ? EDGE : w - EDGE
  const wall = Math.min(...windows.map(q => q.rect[side] * sign)) // from here on lies the window
  const friends = windows.map(q => body(1 - q.seat)), front = Math.max(...friends.map(b => b[2 - side] * sign)), back = Math.min(...friends.map(b => b[side] * sign))
  if (front - back > wall - edge * sign) return 0
  return sign * Math.max(Math.min(0, wall - BESIDE - front), edge * sign - back)
}
const fitsBeside = (b, top = 1e9) => b[2] - b[0] <= 224 && b[3] - b[1] <= top - 2 * GAP
const mix2 = (p, q, k) => p.map((v, i) => mix(v, q[i], k))
