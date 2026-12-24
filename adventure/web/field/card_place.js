// Where the chapter card lies. It finds its place once, before anybody sees it, and stays there: the
// camera does not make room for it, as it does for the buttons, or both would move at once.
import { takenNow } from '../world.js'
import { covers, FACE } from '../world/labels.js'
import { bestTop } from './toast_place.js'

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
