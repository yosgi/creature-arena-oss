// The camera puts the people into the part of the screen that the buttons, the cards and the dialogue
// box of the page leave free (tests/test_labels.py, tests/test_small_screen.py). Pixels of the world,
// measured from the upper left of the view.
const NEAR = { left: 40, right: 40, up: 78, down: 14 } // room around somebody for the things beside them
export const BODY = { left: 14, right: 14, up: 44, down: 8 }
// Pull towards the place: about .35 s for most of the way, without ever going past it.
const PULL = 13, AWAY = 1
export const GAP = 4
const slots = {}
// A picture that begins, after a battle, in another place or in another room, is where it belongs at once and
// does not slide there. For a moment longer, since the buttons of the page come in just then.
const BEGINS = .3, UNDRAWN = .25
const begun = {} // by view: { place, t: last drawn, from }
const viewOf = slot => /^(room)?\d$/.test(slot) ? String(slot) : 'split'
export const begins = (view, t) => t - (begun[view]?.from ?? -1e9) < BEGINS && t >= begun[view].from
// Called for each picture before anything of it glides. view: 'split' or the slot of a single one.
export function draws(view, place, t) {
  const b = begun[view]
  if (!b || b.place !== place || t < b.t || t - b.t > UNDRAWN) begun[view] = { place, t, from: t }
  else b.t = t
}

const around = (people, m) => [Math.min(...people.map(p => p[0])) - m.left, Math.min(...people.map(p => p[1])) - m.up, Math.max(...people.map(p => p[0])) + m.right, Math.max(...people.map(p => p[1])) + m.down]
const hits = ([a, b, c, d], rects) => rects.some(([x0, y0, x1, y1]) => a < x1 && c > x0 && b < y1 && d > y0)
// The shortest way out for one box, at most `most` pixels, or null.
function out(box, rects, w, h, most) {
  const xs = [0], ys = [0]
  for (const r of rects) { ys.push(r[3] - box[1] + GAP); xs.push(r[2] - box[0] + GAP, r[0] - box[2] - GAP) }
  let best = null, least = most
  for (const dx of xs) for (const dy of ys) {
    const far = Math.hypot(dx, dy), at = [box[0] + dx, box[1] + dy, box[2] + dx, box[3] + dy]
    if (far > least || dy < 0 || at[0] < 0 || at[2] > w || at[3] > h * .82 && dy > 0 || hits(at, rects)) continue
    best = [dx, dy]
    least = far
  }
  return best
}
// How far the picture has to move. people: feet in the view. Only what comes from the upper part of
// the screen counts: the stick and the action keys come and go at the bottom, where nobody stands.
export function wanted(w, h, people, rects) {
  const upper = rects.filter(r => r[1] < h * .45 && r[3] < h * .7)
  if (!people.length || !upper.length) return [0, 0]
  return out(around(people, NEAR), upper, w, h, h * .17) || out(around(people, BODY), upper, w, h, h * .34) || [0, 0]
}
// How far the picture goes up for the box of a dialogue, so that everybody who listens stays visible
// above it, and whoever speaks as well where there is room for all.
export function lift(people, speaker, boxes) {
  const need = p => Math.max(0, ...boxes.filter(b => p[0] + BODY.right > b[0] && p[0] - BODY.left < b[2] && p[1] - BODY.up < b[3]).map(b => p[1] + BODY.down + GAP - b[1]))
  const room = p => Math.max(0, p[1] - BODY.up)
  const far = list => Math.min(Math.max(...list.map(need)), ...list.map(room))
  if (!people.length || !boxes.length) return 0
  return Math.max(0, far(people), speaker ? far([...people, speaker]) : 0)
}
// The box as it is taken into account: the highest it has been in this talk, or the picture would
// nod with every longer or shorter line, and for a moment longer, until the next one opens.
const STAY = .35
export function heldBoxes(s, t, boxes) {
  if (boxes.length) {
    const old = s.boxes?.length === boxes.length ? s.boxes : boxes
    s.boxes = boxes.map((b, i) => [b[0], Math.min(b[1], old[i][1]), b[2], b[3]])
    s.boxed = t
  } else if (!(t >= s.boxed && t - s.boxed < STAY)) s.boxes = null
  return s.boxes || []
}
// The eased value of a view. It keeps its speed when the place changes, so that it stays with somebody
// who walks. Both halves of one picture share a slot, so they never tear.
// talk: { people, speaker, boxes }, everybody and the boxes in the view, for `lift`.
export function shift(slot, t, w, h, people, rects, talk = null) {
  const s = slots[slot] ||= { t, now: [0, 0], speed: [0, 0], to: [0, 0] }, to = wanted(w, h, people, rects)
  const boxes = heldBoxes(s, t, talk?.boxes || [])
  if (boxes.length) {
    const moved = p => p && [p[0] + to[0], p[1] + to[1]]
    to[1] -= lift((talk?.people || people).map(moved), moved(talk?.speaker), boxes)
  }
  return ease(s, t, to, begins(viewOf(slot), t))
}
// Pulls the value of a slot towards `to`, at once when it was not drawn for a while.
function ease(s, t, to, fresh = false) {
  if (Math.hypot(to[0] - s.to[0], to[1] - s.to[1]) > 3 || !to[0] && !to[1]) s.to = to
  const dt = t - s.t, away = fresh || dt < 0 || dt > AWAY // not drawn for a while: at once
  const k = away ? 0 : Math.exp(-PULL * dt)
  s.t = t
  s.to.forEach((goal, i) => {
    const d = s.now[i] - goal, run = s.speed[i] + PULL * d
    s.now[i] = goal + (d + run * dt) * k
    s.speed[i] = away ? 0 : (s.speed[i] - PULL * run * dt) * k
    if (away || Math.abs(s.now[i] - goal) < .05 && Math.abs(s.speed[i]) < 1) { s.now[i] = goal; s.speed[i] = 0 }
  })
  return [...s.now]
}
export const glide = (slot, t, to) => ease(slots[slot] ||= { t, now: [0, 0], speed: [0, 0], to: [0, 0] }, t, to, begins(viewOf(slot), t))
// Where the last `shift` of this slot is going.
export const aimed = slot => [...slots[slot]?.to || [0, 0]]
