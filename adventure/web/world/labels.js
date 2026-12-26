// One rule for everything written over the picture: key hints, speech bubbles and the text box of
// the page (field/toast_place.js). Per view and frame a list of rectangles [x0, y0, x1, y1, weight]
// in the world says what must stay visible: faces, name tags, the thing being used, the buttons of
// the page and whatever was written before. Each new text takes the nearest free place and joins
// the list. A place is kept while it stays free, so nothing jumps when the camera moves.
import * as actions from '../actions.js'

const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
const EDGE = 4 // px to the edge of the view
export const FACE = 3 // how much covering a face counts
export const LIGHT = .4 // a partner or a townsperson
export const PET = .9 // the face of a partner
export const HOUSE = .2 // a house: its door, its sign and its roof
export const HIGH = 14 // height of a key hint

// ---- Geometry ----
export function covers(x, y, w, h, rects) {
  let sum = 0
  for (const [x0, y0, x1, y1, weight = 1] of rects) sum += weight * Math.max(0, Math.min(x + w + 1.5, x1) - Math.max(x - 1.5, x0)) * Math.max(0, Math.min(y + h + 1.5, y1) - Math.max(y - 1.5, y0))
  return sum
}
// Whether a text has to leave its place: yes or no is cheaper than how much, and this is asked for
// every text in every frame. Whoever walks by does not push a text away; they only count when a
// place is chosen.
export function blocked(x, y, w, h, rects) {
  for (const r of rects) if (!(r[4] < 1) && x + w + 1.5 > r[0] && x - 1.5 < r[2] && y + h + 1.5 > r[1] && y - 1.5 < r[3]) return true
  return false
}
// The first of these corners where a box covers nothing, or the one where it covers least.
export function clearest(w, h, corners, rects, spoils = null) {
  let best = corners[0], least = Infinity
  for (const at of corners) {
    const sum = covers(at[0], at[1], w, h, rects) + (spoils?.(at) || 0)
    if (sum < least) { best = at; least = sum }
    if (!sum) break
  }
  return best
}

// ---- The places taken in this view ----
let cur = { group: 0, t: 0, view: { x: 0, y: 0, w: 1e6, h: 1e6 }, rects: [], half: null, other: null, about: [], still: [], houses: [], heads: [] }
// The face of somebody who stands still. Only a hint under the feet of a trainer asks for these: there it
// has other places to go, while elsewhere a townsperson does not push a text away.
export const standing = (x, y) => cur.still.push([x - 10, y - 40, x + 10, y - 12, FACE])
// A house. Only key hints keep off it, and only as far as there is another place: under the feet of
// whoever stands before it. A speech bubble stays above its speaker.
export const building = box => cur.houses.push([...box, HOUSE])
const byView = new Map(), last = new Map()
// seat: whose camera; group: 'both' when the two halves of a picture show the very same view, so
// that they agree about every place, else the seat: a place in one camera says nothing about the
// other. half: the part of the view that is on the screen, a polygon from its upper left corner.
// other: { view, half } of the other seat, when each has a half of the screen.
export function begin(seat, group, view, t, rects, half = null, other = null) {
  if (group === 'both' && cur.group === 'both' && cur.t === t && (cur.view.x !== view.x || cur.view.y !== view.y)) group = seat
  if (half) group = seat
  cur = { seat, group, t, view, rects, half, other, about: [], still: [], houses: [], heads: [] }
  if (half) rects.push(...beyond(half, view))
  byView.set(seat, cur)
  if (last.size > 80) last.clear()
}
// The rest of the view as strips, which are taken like everything else.
const STRIPS = 16
function row(half, y) { // [left, right] of a convex polygon at this height, or null
  const xs = []
  half.forEach(([a, b], i) => {
    const [p, q] = half[(i + 1) % half.length]
    if (b !== q && (y - b) * (y - q) <= 0) xs.push(a + (p - a) * (y - b) / (q - b))
  })
  return xs.length ? [Math.min(...xs), Math.max(...xs)] : null
}
function beyond(half, { x, y, w, h }) {
  const out = [], step = h / STRIPS
  for (let n = 0; n < STRIPS; n++) {
    const [a, b] = row(half, (n + .5) * step) || [w, w], top = y + n * step
    if (a > 1) out.push([x, top, x + a, top + step])
    if (b < w - 1) out.push([x + b, top, x + w, top + step])
  }
  return out
}
// Whether somebody with their feet at (x, y) is on this part of the screen: nothing is written for
// anybody else.
export const sees = (x, y) => shows(cur, x, y)
// Whether the other half of the screen shows them.
export const elsewhere = (x, y) => !!cur.other && shows(cur.other, x, y)
// Two halves often show the same person: what they say is written once, in the half where they stand nearer
// the middle, and stays there until they are clearly nearer the middle of the other one. (x, y): the feet.
const written = new Map(), CLEAR = 30
export function mine(key, x, y) {
  if (!cur.half || !cur.other) return true
  if (!elsewhere(x, y)) return true
  if (!sees(x, y)) return false
  const far = ({ view, half }) => { const [a, b] = [0, 1].map(i => half.reduce((n, p) => n + p[i], 0) / half.length); return Math.hypot(x - view.x - a, y - 16 - view.y - b) }
  const own = far(cur), theirs = far(cur.other), was = written.get(key)
  const here = was === undefined || cur.t - was.t > 1 || cur.t < was.t ? own < theirs || own === theirs && !cur.seat : was.seat === cur.seat ? own < theirs + CLEAR : own + CLEAR < theirs
  if (written.size > 80) written.clear()
  if (here) written.set(key, { seat: cur.seat, t: cur.t })
  return here
}
function shows({ view: v, half }, x, y) {
  const a = x - v.x, b = y - 16 - v.y
  if (a < -12 || a > v.w + 12 || b < -12 || b > v.h + 24) return false
  const r = half && row(half, clamp(b, 1, v.h - 1))
  return !half || !!r && a >= r[0] - 2 && a <= r[1] + 2
}
export const split = () => !!cur.half
export const taken = () => cur.rects
export const keepFree = box => { if (box) cur.rects.push(box) }
// For the page, whose text box lies over the picture as well.
const forPage = v => (v.about.length ? [...v.rects, ...v.about] : v.rects)
export const takenIn = seat => (byView.has(seat) ? forPage(byView.get(seat)) : [])
// What the text box talks about: the thing being used and whatever moves because of it. Only the box
// keeps clear of that; a hint may lie on the wall above a shelf.
export const talkedAbout = box => cur.about.push(box)
export const takenByPage = () => forPage(cur)
// Where a text was, relative to whoever it belongs to; forgotten half a second after it is gone.
export function held(key) {
  const h = last.get(cur.group + key)
  return h && cur.t - h.t < .5 && cur.t >= h.t ? h : null
}
// looked: a better place has just been looked for.
export function hold(key, dx, dy, more, looked) {
  const old = last.get(cur.group + key)
  last.set(cur.group + key, { t: cur.t, dx, dy, more, look: looked || !old ? cur.t : old.look })
}
// A text that had to go aside returns once the usual place is free again, looked for twice a second.
export const due = key => cur.t - (last.get(cur.group + key)?.look ?? 0) > .5
// Only with some room around the new place, or it would have to leave again at the next step.
const ROOM = 12
export const nearer = (at, old, home, w, h, rects) => Math.hypot(at[0] - home[0], at[1] - home[1]) + 16 < Math.hypot(old[0] - home[0], old[1] - home[1])
  && !covers(at[0] - ROOM, at[1] - ROOM, w + ROOM * 2, h + ROOM * 2, rects.filter(r => r[4] === undefined || r[4] === 1)) && !covers(at[0], at[1], w, h, rects)
const inside = (x, y, w, h) => x >= cur.view.x && y >= cur.view.y && x + w <= cur.view.x + cur.view.w && y + h <= cur.view.y + cur.view.h

// The nearest free place for a box that belongs to the point (x, y). Beyond `corners`, in order of
// preference, it may go up in steps.
// spoils(place): what else a place there would cover, 0 for nothing; spoils.about: for whom. While
// that stays the same, a kept place is only asked about twice a second.
export function settle(key, x, y, w, h, corners, spoils = null, rects = cur.rects) {
  const { view } = cur, h0 = held(key), old = h0 && [x + h0.dx, y + h0.dy], look = due(key)
  const place = at => {
    hold(key, at[0] - x, at[1] - y, spoils?.about, look)
    keepFree([at[0], at[1], at[0] + w, at[1] + h])
    return at
  }
  const stays = old && inside(...old, w, h) && !blocked(...old, w, h, rects) && !(spoils && (look || h0.more !== spoils.about) && spoils(old))
  // A partner who came to stand under it, or a house that it came to lie on: aside, but only when it looks for its place again.
  const pets = rects.filter(r => r[4] === PET || r[4] === HOUSE), onPet = stays && look && covers(...old, w, h, pets)
  if (stays && !look) return place(old)
  const fit = ([u, v]) => [clamp(u, view.x + EDGE, Math.max(view.x + EDGE, view.x + view.w - w - EDGE)), clamp(v, view.y + EDGE, Math.max(view.y + EDGE, view.y + view.h - h - EDGE))]
  const at = clearest(w, h, corners.map(fit), rects, spoils)
  // Not to and fro when every place near by touches one as well: only for less than half of it.
  const off = onPet && covers(...at, w, h, pets) < onPet / 2
  return place(stays && !off && !nearer(at, old, corners[0], w, h, rects) ? old : at)
}

// A speech bubble of a map with its tail at (x, y), just above a head: above, a little higher or to the
// side; at the edge of a view beside the speaker or below, never over the face.
const BESIDE = 17, BELOW = 48
export const above = (key, x, y, w, h) => settle(key, x, y, w, h, [0, 16, 32, 48].flatMap(up => [0, 1, -1].map(side => [x - w / 2 + side * (w / 2 - 9), y - h - up])).concat(
  [[x + BESIDE, y], [x - BESIDE - w, y]], [0, 1, -1].map(side => [x - w / 2 + side * (w / 2 - 9), y + BELOW])))

// ---- People ----
// Head, body and name tag of a trainer at (x, y), the feet; up: pixels higher on a mount.
export function person(x, y, up = 0, tag = 0) {
  const out = [[x - 10, y - 33 - up, x + 10, y - 12 - up, FACE], [x - 8, y - 12 - up, x + 8, y + 2]]
  if (tag) out.push([x - tag / 2, y - 38 - up, x + tag / 2, y - 26 - up, FACE])
  return out
}

export const partner = (x, y) => [[x - 13, y - 26, x + 13, y + 2, LIGHT], [x - 10, y - 26, x + 10, y - 10, PET]]
export const resident = (x, y) => [x - 9, y - 40, x + 9, y + 2, LIGHT] // with the sign above the head

// ---- One bubble over one head ----
// A line of the story, drawn first, silences what the same trainer says of their own accord.
export const speaks = (x, y) => { cur.heads.push([x, y]) }
export const speaking = (x, y) => cur.heads.some(([u, v]) => Math.abs(u - x) < 12 && Math.abs(v - y) < 26)

// ---- Key hints ----
// The front of the house whose door (a cell) is at hand, to be kept free, or null for whoever comes from
// above. Walking up one stops a little short of the middle of that cell or past it: all of it counts.
export function houseFront([i, j], feet) {
  const x = i * 24 + 12, y = j * 24 + 12
  return feet >= y - 12 ? [x - 44, y - 50, x + 44, Math.min(y + 8, feet + 4)] : null
}
// rows: { text ("F 起身\n小桌"), x, y (feet), up, tag (whether a name is above the head), color } by
// seat, or null. crowds(box): how much of the trainer's own bubble would have no place left with a
// hint there, or null (bond.js). Two who can do the same thing next to each other get one hint with
// both keys. below: under the feet first, since what it is about lies above them (or is the water there).
export function sameHint(a, b) {
  if (!a || !b) return false
  const rest = r => r.text.slice(r.text.indexOf(' '))
  // id is what the key would use: two things may have one name.
  if (a.id !== undefined && b.id !== undefined && JSON.stringify(a.id) !== JSON.stringify(b.id)) return false
  return rest(a) === rest(b) && Math.abs(a.x - b.x) < 130 && Math.abs(a.y - b.y) < 44
}
// Places under the feet as [aside, lines lower], ring by ring outwards.
const sides = n => [[-n, 0], [n, 0]]
const UNDER = [[[0, 0], ...sides(14), [0, 1], ...sides(28), [-28, 1], [28, 1]], [...sides(44), [-44, 1], [44, 1], [0, 2]], [...sides(60), [-28, 2], [28, 2], [-60, 1], [60, 1]], [...sides(78), [0, 3], [-44, 3], [44, 3], [0, 4]]]
export function placeHints(c, rows, size) {
  const both = sameHint(rows[0], rows[1]), out = []
  const list = both ? [{ ...rows[0], x: (rows[0].x + rows[1].x) / 2, y: Math.min(rows[0].y, rows[1].y), up: Math.max(rows[0].up, rows[1].up), low: Math.max(rows[0].y, rows[1].y),
    crowds: rows.some(r => r.crowds) ? Object.assign(box => rows.reduce((n, r) => n + (r.crowds?.(box) || 0), 0), { about: rows.map(r => r.crowds?.about).join() }) : null, second: { key: rows[1].text.slice(0, rows[1].text.indexOf(' ')), color: rows[1].color } }] : rows.filter(Boolean)
  // Two who may talk to different people: each prompt stands at its own person, or the two would seem crossed.
  const apart = !both && rows[0]?.head && rows[1]?.head
  for (const r of list) {
    const spoils = r.crowds && (at => r.crowds([at[0], at[1], at[0] + w, at[1] + HIGH]))
    if (spoils) spoils.about = r.crowds.about
    const w = actions.overheadWidth(c, r.text, size, r.second?.key), left = r.x - w / 2, top = r.y - (r.tag ? 59 : 47) - r.up, low = (r.low ?? r.y) + 8
    // Close to the trainer first: over the head, under the feet, beside them; further off only then.
    const line = n => n * (HIGH + 3), beside = v => [[r.x + 16, v], [r.x - 16 - w, v]]
    // With below, a partner who has just walked up behind does not send it to the roof: it stays down there,
    // further aside or lower when the friend or the face of somebody is in the way. A place is kept as
    // long as it is free, so it does not go to and fro.
    const open = [...cur.rects, ...cur.houses], solid = r.below ? [...open, ...cur.still] : open
    // head: over whom it is about (feet x and the top of the head). Before it goes far below, where it would
    // seem to belong to somebody else, it stands there.
    const rings = UNDER.map(ring => ring.map(([u, n]) => [left + u, low + line(n)]))
    const over = r.head && [0, -14, 14, -28, 28].map(u => [r.head[0] - w / 2 + u, r.head[1] - HIGH - 2])
    if (apart) rings.unshift(over, [0, -14, 14, -28, 28].map(u => [r.head[0] - w / 2 + u, r.head[1] + 50]))
    else if (over) rings.splice(1, 0, over)
    const near = !r.below && !apart ? [] : rings.map(ring => ring.filter(([u, v]) => inside(u, v, w, HIGH) && !blocked(u, v, w, HIGH, solid))).find(ring => ring.length) || []
    const corners = near.length ? near : [[left, top], [left, top - line(1)], [left, low], ...beside(top), ...beside(top + 14), ...beside(r.y - 22),
      [left - 14, low], [left + 14, low], [left - 28, low], [left + 28, low], [left, top - line(2)], [left, low + line(1)], [left, top - line(3)], [left, low + line(2)]]
    const [u, v] = settle('hint' + (both ? 'both' : rows.indexOf(r)) + (near.length ? 'below' : ''), r.x, r.y, w, HIGH, corners, spoils, near.length ? solid : open)
    out.push({ ...r, x: u + w / 2, y: v + 9 })
  }
  return out
}
