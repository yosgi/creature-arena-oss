// While a talk is open the picture moves up just far enough that its box covers nobody who takes part.
// Works in pixels of the world, measured from the middle of the view.
const FEET = 8, HEAD = 36, EDGE = 8 // below the feet, up to the hair, free above the hair
const SECONDS = .45
const lifts = {}

// How far the view has to go down (so the people go up). h: height of the view; top: upper edge of
// the box as a share of the height; feet: the y of everybody taking part. When not all of it fits,
// the heads count.
export function needed(h, top, feet) {
  if (top == null || !feet.length) return 0
  const under = Math.max(...feet) + FEET - (top - .5) * h
  const above = Math.min(...feet) - HEAD - EDGE + h / 2
  return Math.max(0, Math.min(under, above))
}
// The eased value of a view. Both halves of a couch picture share a slot and so never tear.
export function lift(slot, t, h, top, feet) {
  const l = lifts[slot] ||= { t, from: 0, to: 0, at: t, now: 0 }, want = needed(h, top, feet)
  if (Math.abs(want - l.to) > .5) Object.assign(l, { from: l.now, to: want, at: t })
  const k = Math.max(0, Math.min(1, (t - l.at) / SECONDS))
  return l.now = l.from + (l.to - l.from) * k * k * (3 - 2 * k)
}
