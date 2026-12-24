// The camera puts the people into the part of the screen that the buttons and cards of the page leave
// free (tests/test_labels.py). Pixels of the world, measured from the upper left of the view.
const NEAR = { left: 40, right: 40, up: 78, down: 14 } // room around somebody for the things beside them
const BODY = { left: 14, right: 14, up: 44, down: 8 }
const SECONDS = .45, GAP = 4
const slots = {}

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
// The eased value of a view. Both halves of one picture share a slot, so they never tear.
export function shift(slot, t, w, h, people, rects) {
  const s = slots[slot] ||= { t, now: [0, 0], from: [0, 0], to: [0, 0] }, to = wanted(w, h, people, rects)
  if (t < s.t || t - s.t > 8) s.t = t - 1 // after a longer pause, at once
  if (Math.hypot(to[0] - s.to[0], to[1] - s.to[1]) > 3) Object.assign(s, { from: s.now, to, t })
  const k = Math.max(0, Math.min(1, (t - s.t) / SECONDS)), e = k * k * (3 - 2 * k)
  return s.now = s.from.map((v, i) => v + (s.to[i] - v) * e)
}
