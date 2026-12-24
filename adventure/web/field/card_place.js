// Where the chapter card lies. The camera puts people into the free part of the screen
// (world/free_room.js), but not beyond the edge of the map: whoever arrives there would stand under
// the card, so then the card moves instead.
import { takenNow, width, height } from '../world.js'
import { covers, FACE } from '../world/labels.js'
import { wanted } from '../world/free_room.js'
import { bestTop } from './toast_place.js'

const LATE = 900, EVERY = 250 // ms: the camera has had its time by then
const FEET = 14 // from the chin of somebody to their feet
const over = ([a, b, w, h], rects) => covers(a, b, w, h, rects) > 0

// box: [left, top, width, height] of the card; seen: the view in the world; map: its size; rects: what
// is on the picture (world/labels.js); late: the camera cannot do any more. Returns the new upper
// edge, or null where the card may stay.
export function cardTop(box, screen, seen, map, rects, late) {
  const k = screen[0] / seen.w, on = ([a, b, c, d, weight]) => [(a - seen.x) * k, (b - seen.y) * k, (c - seen.x) * k, (d - seen.y) * k, weight]
  const people = rects.filter(r => r[4] === FACE).map(([a, b, c, d]) => [a, b, c, d + FEET])
  if (!over(box, people.map(on))) return null
  if (!late) {
    const card = [box[0] / k, box[1] / k, (box[0] + box[2]) / k, (box[1] + box[3]) / k]
    const feet = people.map(([a, , c, d]) => [(a + c) / 2 - seen.x, d - seen.y]), [dx, dy] = wanted(seen.w, seen.h, feet, [card])
    const x = seen.x - dx, y = seen.y - dy
    if ((dx || dy) && x >= 0 && y >= 0 && x + seen.w <= map[0] && y + seen.h <= map[1]) return null
  }
  // The card is on the list itself.
  const card = ([a, b, c, d]) => Math.abs(a - box[0]) + Math.abs(c - box[0] - box[2]) < 40 && Math.abs(b - box[1]) + Math.abs(d - box[1] - box[3]) < 40
  return bestTop(box, screen[1], [...rects.map(on).filter(r => !card(r)), ...people.map(r => [...on(r).slice(0, 4), FACE])], box[1])
}
export function placeCard(el, since = performance.now()) {
  const paper = el.isConnected && el.querySelector('.epPaper'), { rects, seen } = takenNow()
  if (!paper || el.classList.contains('out')) return
  setTimeout(() => placeCard(el, since), EVERY)
  if (!seen) return
  // The paper turns and jumps while it comes in, so its place is that of the row it lies in.
  const row = el.getBoundingClientRect(), w = paper.offsetWidth, h = paper.offsetHeight
  const top = cardTop([row.left + (row.width - w) / 2, row.top, w, h], [innerWidth, innerHeight], seen, [width, height], rects, performance.now() - since > LATE)
  if (top !== null && Math.abs(top - row.top) > 4) el.style.top = el.offsetTop + top - row.top + 'px'
}
