// Where the text box of the page lies: at its usual height, or at the nearest one where it covers
// nobody, no hint, no bubble and not the thing being used (world/labels.js). When both halves of a
// couch picture say the same, one box in the middle says it once.
import { takenNow } from '../world.js'
import { covers, LIGHT } from '../world/labels.js'

const USUAL = .16, EDGE = 10, EVERY = 250
// The best upper edge for a box [left, top, width, height]; rects: what to leave visible.
export function bestTop([left, , width, height], screen, rects, usual = Math.round(screen * USUAL)) {
  const tops = [usual]
  for (let top = EDGE; top <= screen - height - EDGE; top += 8) tops.push(top)
  tops.sort((a, b) => Math.abs(a - usual) - Math.abs(b - usual))
  let best = usual, least = Infinity
  for (const top of tops) {
    const sum = covers(left, top, width, height, rects)
    if (sum < least) { best = top; least = sum }
    if (!sum) break
  }
  return best
}
let timer = 0, first = 0, page = null
// A new text waits for the picture that belongs to it: the same message from the server moves people
// to the thing they use, and the box would lie over their faces for a moment.
export function placeToast(el) {
  clearTimeout(first)
  el.style.visibility = takenNow().seen && !el.hasAttribute('popover') ? 'hidden' : ''
  place(el)
  first = setTimeout(() => { place(el); el.style.visibility = '' }, 70)
}
function place(el) {
  clearTimeout(timer)
  if (el.hidden) return
  timer = setTimeout(() => place(el), EVERY)
  if (el.hasAttribute('popover') || document.querySelector('#townPlay.show')) return el.style.removeProperty('top')
  const r = el.getBoundingClientRect(), { rects, seen } = takenNow()
  if (!r.width || !seen) return el.style.removeProperty('top')
  const k = innerWidth / seen.w, list = rects.map(([a, b, c, d, weight]) => [(a - seen.x) * k, (b - seen.y) * k, (c - seen.x) * k, (d - seen.y) * k, weight])
  if (el.style.top && r.top >= 0 && r.bottom <= innerHeight && !covers(r.left, r.top, r.width, r.height, list.filter(q => q[4] !== LIGHT))) return
  el.style.top = bestTop([r.left, 0, r.width, r.height], innerHeight, list) + 'px'
}
// The page of the other seat while both lie over one picture.
function other() {
  if (!document.body.dataset.half) return null
  try {
    page ||= [...parent.document.querySelectorAll('#p1, #p2')].map(f => f.contentWindow).find(w => w && w !== window)
    return page?.document.body.dataset.half ? page.document.getElementById('toast') : null
  } catch { return null }
}
// Whether the other half already shows this text; it then moves to the middle for both.
export function saidThere(text) {
  const el = other()
  if (!el || el.hidden || el.hasAttribute('popover') || el.textContent !== text) return false
  el.dataset.both = '1'
  return true
}
