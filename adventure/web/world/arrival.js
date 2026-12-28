// When an arrival is shown. Whoever comes to a place, by door, road, stone, boat or by opening the
// page, sees it only when the ground, houses and trees of the picture are painted: until then it is
// dark, with everything that stands, is written or can be used there. Whatever draws reports what it
// still has to leave out with gap(), and world.js asks curtain() with what the finished picture lacks.

// Seconds of dark at most. After that the picture opens with what there is; the ground is then
// drawn roughly from the map (coarse.js), never as an empty field.
export const PATIENCE = 4
const FADE = .32
// Arrivals that follow each other sooner than this many seconds after the last dark share one
// PATIENCE, or a way through several places could stay dark for a long time.
const REST = 3

// World pixels: moved farther than this at once is an arrival as well.
export const JUMP = 200

// Seconds between the arrivals of two who go through one door together: each seat hears of it by itself.
const TOGETHER = .5

let gaps = 0
export const gap = () => { gaps++ }
export const gapsNow = () => gaps

const seats = new Map()
export const forgetArrivals = () => seats.clear()
// From when the limit of a new dark counts, after what this seat had before (d): the time already
// waited in the same chain is taken off.
function begin(d, t) {
  if (!d) return t
  const last = d.open === null ? d.seen : d.shown
  return t - last < REST ? t - (last - d.since) : t
}
/* How dark the picture of this seat is, 1-0. place: what it shows. from: when somebody arrived there.
   jumped: when they were last moved within it. lacking: whether something in view was left out.
   Two who come to the same place together see it at the same moment: their halves are one picture. */
export function curtain(seat, place, from, jumped, lacking, t) {
  let d = seats.get(seat)
  if (!d || d.place !== place || d.from !== from) {
    const since = begin(d, t), other = seats.get(1 - seat)
    // Who comes a moment after the other joins in its fade, or in its dark.
    const pair = other?.place === place && Math.abs(other.from - from) < TOGETHER && t - other.seen < .5
    seats.set(seat, d = { place, from, jumped, since, open: lacking ? null : pair ? other.open : from, shown: t })
    if (pair && lacking && other.open !== null && t - other.open < FADE) other.open = null
  }
  else if (d.jumped !== jumped) {
    d.jumped = jumped
    // Moved together, both halves turn dark, although the first one painted what the second needs.
    const other = seats.get(1 - seat), pair = other?.place === place && other.jumped === jumped && t - other.seen < .5
    // (Or starts to fade at once, with no time left to wait.)
    if (d.open !== null && (lacking || pair && (other.open === null || other.open === t))) { d.since = begin(d, t); d.open = null }
    if (pair && lacking && other.open !== null) { other.since = begin(other, t); other.open = null }
    // All is painted there already: it fades in all the same, or the picture would jump without a word.
    if (d.open !== null) d.open = d.shown = t
  }
  d.lacking = lacking
  d.seen = t
  if (d.open === null) {
    const other = seats.get(1 - seat), both = other?.place === place && other.open === null && t - other.seen < .5
    if ((lacking || both && other.lacking) && t - d.since < PATIENCE) return 1
    d.open = d.shown = t
    if (both) other.open = other.shown = t
  }
  return Math.max(0, Math.min(1, 1 - (t - d.open) / FADE))
}
/* Draws the views one after the other. A later half can find ground missing for both (moved together):
   then the ones already drawn are covered within the same frame. */
export function inTurn(views, draw, cover) {
  const open = v => seats.get(v.me)?.open
  const seen = views.map((v, n) => { draw(v, n); return open(v) })
  views.forEach((v, n) => { if (seen[n] !== open(v)) cover(v) })
}
/* When the picture of this seat opened, 0 while it is dark. */
export const openedAt = seat => seats.get(seat)?.open ?? 0
/* Whether this seat sees its place: false while it is dark. */
export const opened = seat => seats.get(seat)?.open !== null
