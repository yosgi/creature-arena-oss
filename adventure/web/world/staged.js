// A scene of the story that names its cast (server/field/staging.py: trip.stage = { boxes, both }): the
// picture holds all of them with whoever watches, above the dialogue, and a large partner is put away.
import { glide } from './free_room.js'
import { bodyAt } from './split_view.js'
import { mainPart, union } from './subjects.js'

const EDGE = 6 // world pixels between them and the edge of the picture or the box
const LARGE = 38 // from this drawn width on, a partner is put away
const FADE = .3 // seconds
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))

// By seat, the cast its trainer reads about or watches: as `things` of the shared picture (split_view.js).
export const castOf = stage => (stage?.boxes || []).map(box => ({ box }))

/* One camera for one trainer. from: its upper left corner as usual; people: where they stand, the own trainer first;
   boxes: dialogue boxes on the view; corner(x, y, low): kept on the map. Returns the corner to use. It glides
   there and back; what does not fit gives way: first the friend, then all but the main parts. */
export function hold(seat, t, { stage, from, people, boxes, corner, w, h }) {
  const [dx, dy] = glide('stage' + seat, t, stage ? aim(stage, from, people, boxes, corner, w, h) : [0, 0])
  return dx || dy ? corner(from[0] + dx, from[1] + dy, h) : from
}
function aim(stage, from, people, boxes, corner, w, h) {
  const cast = stage.boxes, main = castOf(stage).map(q => (q.box[3] - q.box[1] > h / 3 ? mainPart(q, people[0]) : q.box)), bodies = people.map(p => bodyAt(p))
  const low = Math.min(h, ...boxes.filter(b => b[1] > h * .25).map(b => b[1])) - EDGE
  for (const company of [[...cast, ...bodies], [...main, ...bodies], [...cast, bodies[0]], [...main, bodies[0]], main]) {
    const [a, b, c, d] = union(company)
    if (c - a > w - 2 * EDGE || d - b > low - EDGE) continue
    const x = clamp(from[0], c + EDGE - w, a - EDGE), y = clamp(from[1], d - low, b - EDGE), to = corner(x, y, h)
    return [to[0] - from[0], to[1] - from[1]]
  }
  return [0, 0]
}

// How much of a partner is drawn, 1-0. body: its box in the world.
const seen = new Map()
export function shown(seat, stage, body, bodies, t) {
  const hides = q => body[0] < q[2] && body[2] > q[0] && body[1] < q[3] && body[3] > q[1]
  const s = seen.get(seat) || { k: 1, t }, away = !!stage && (body[2] - body[0] > LARGE || [...stage.boxes, ...bodies].some(hides))
  s.k = clamp(s.k + (away ? -1 : 1) * clamp(t - s.t, 0, FADE) / FADE, 0, 1)
  s.t = t
  seen.set(seat, s)
  return s.k
}
