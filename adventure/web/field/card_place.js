// Where the chapter card and the card of a new partner lie. It finds its place once, before anybody sees it, and stays there: the
// camera does not make room for it, as it does for the buttons, or both would move at once.
import { takenNow } from '../world.js'
import { covers, FACE } from '../world/labels.js'
import { bestPlace, bestTop } from './toast_place.js'

const FEET = 14 // from the chin of somebody to their feet

// box: [left, top, width, height] of the card; seen: the view in the world; rects: what is on the
// picture (world/labels.js). Returns the upper edge: where it is, unless that would hide somebody.
export function cardTop(box, screen, seen, rects) {
  const k = screen[0] / seen.w, on = ([a, b, c, d, weight]) => [(a - seen.x) * k, (b - seen.y) * k, (c - seen.x) * k, (d - seen.y) * k, weight]
  const people = rects.filter(r => r[4] === FACE).map(([a, b, c, d]) => on([a, b, c, d + FEET, FACE]))
  if (!covers(...box, people)) return box[1]
  return bestTop([...box], screen[1], [...rects.map(on), ...people], box[1])
}
export function placeCard(el, tries = 20) {
  const paper = el.isConnected && el.querySelector('.epPaper'), { rects, seen } = takenNow()
  if (!paper) return
  if (!seen) return void (tries && requestAnimationFrame(() => placeCard(el, tries - 1)))
  // The paper turns and jumps while it comes in, so its place is that of the row it lies in.
  const row = el.getBoundingClientRect(), w = paper.offsetWidth, h = paper.offsetHeight
  const top = cardTop([row.left + (row.width - w) / 2, row.top, w, h], [innerWidth, innerHeight], seen, rects)
  if (Math.abs(top - row.top) > 4) el.style.top = el.offsetTop + top - row.top + 'px'
}

// The card of a new partner lies in the middle of its area [left, top, right, bottom]. When somebody or what they say is
// there, it goes to the nearest place where it covers neither. Returns [to the side, down].
export function besidePeople(w, h, [left, top, right, bottom], k, seen, rects) {
  const x = (right - left - w) / 2, y = (bottom - top - h) / 2
  const list = rects.filter(r => !(r[4] < 1)).map(([a, b, c, d, weight]) => [(a - seen.x) * k - left, (b - seen.y) * k - top, (c - seen.x) * k - left, (d - seen.y) * k - top, weight])
  if (!covers(x, y, w, h, list)) return [0, 0]
  const [aside, at] = bestPlace([x, 0, w, h], [right - left, bottom - top], list, y)
  return [aside, at - y]
}
export function placePartnerCard(box) {
  const { rects, seen } = takenNow(), paper = box.querySelector('.cr-card'), r = box.getBoundingClientRect()
  const [x, y] = seen && r.width ? besidePeople(paper.offsetWidth, paper.offsetHeight, [r.left, r.top, r.right, r.bottom], innerWidth / seen.w, seen, rects) : [0, 0]
  box.style.translate = x || y ? x + 'px ' + y + 'px' : ''
}
