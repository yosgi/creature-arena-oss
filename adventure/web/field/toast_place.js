// Where the text box of the page lies: at its usual height, or at the nearest one where it covers
// nobody, no hint, no bubble and not the thing being used (world/labels.js); with large text, where the
// whole height is taken, also to one side. When both halves of a
// couch picture say the same, one box in the middle says it once.
import { takenNow } from '../world.js'
import { covers, FACE, LIGHT } from '../world/labels.js'

const USUAL = .16, EDGE = 10, EVERY = 80
const SOMEBODY = 6 // where nothing is free it lies on a thing rather than on a face
const HOME = 'toast-moved' // sent to the box when it has gone to the middle
// How long a short text stays, in ms: a moment to notice it, and then the time to read it.
const NOTICE = 1200, HAN = 150, LETTER = 55, SHORTEST = 3500, LONGEST = 9000
export function readingTime(text) {
  const all = [...String(text)], han = all.filter(c => /[\u3000-\u9fff\uff00-\uffef]/.test(c)).length
  return Math.min(LONGEST, Math.max(SHORTEST, NOTICE + han * HAN + (all.length - han) * LETTER))
}
// The best upper edge for a box [left, top, width, height]; rects: what to leave visible.
export const bestTop = (box, screen, rects, usual) => bestHeight(box, screen, rects, usual)[0]
// The same as [upper edge, how much it covers there].
function bestHeight([left, , width, height], screen, rects, usual = Math.round(screen * USUAL)) {
  const tops = [usual]
  for (let top = EDGE; top <= screen - height - EDGE; top += 8) tops.push(top)
  tops.sort((a, b) => Math.abs(a - usual) - Math.abs(b - usual))
  let best = usual, least = Infinity
  for (const top of tops) {
    const sum = covers(left, top, width, height, rects)
    if (sum < least) { best = top; least = sum }
    if (!sum) break
  }
  return [best, least]
}
// [how far to the side, upper edge]: the nearest place aside, only where no height is free in the usual column.
const ASIDE = 24
export function bestPlace(box, [across, screen], rects, usual) {
  const [left, , width, height] = box
  let [top, least] = bestHeight(box, screen, rects, usual), best = [0, top]
  for (let by = ASIDE; least && by < across; by += ASIDE) for (const aside of [by, -by]) {
    if (left + aside < EDGE || left + aside + width > across - EDGE) continue
    const [at, sum] = bestHeight([left + aside, 0, width, height], screen, rects, usual)
    if (sum < least) { best = [aside, at]; least = sum }
    if (!sum) break
  }
  return best
}
// While somebody is busy with a thing their key hint is away. It comes back above the head, or above
// the partner standing there, so a new box leaves that place free too. Pixels of the world.
const HINT = { side: 64, high: 24 }
export function hintsToCome(rects) {
  const who = rects.filter(r => r[4] === FACE || r[4] === LIGHT).sort((p, q) => q[3] - p[3])
  return who.filter(r => r[4] === FACE).map(([a, b, c]) => {
    const x = (a + c) / 2
    let y = b
    for (const r of who) if (r[0] < x + 12 && r[2] > x - 12 && r[1] < y && r[3] > y - HINT.high) y = r[1]
    return [x - HINT.side, y - HINT.high, x + HINT.side, y, LIGHT]
  })
}
// Where a box lies once it has slid in: getBoundingClientRect follows the entrance, which starts a
// whole width further out, and a place chosen for that is wrong for the first quarter second.
export function resting(el) {
  const from = el.offsetParent?.getBoundingClientRect(), { a: size, e: aside } = new DOMMatrix(getComputedStyle(el).transform)
  const [ox] = getComputedStyle(el).transformOrigin.split(' ').map(parseFloat)
  const left = (from?.left || 0) + el.offsetLeft + aside + ox * (1 - size), top = (from?.top || 0) + el.offsetTop
  return { left, top, width: el.offsetWidth * size, height: el.offsetHeight * size, bottom: top + el.offsetHeight * size }
}
let timer = 0, soon = 0, page = null
function atHome(el) {
  el.style.removeProperty('top')
  el.style.removeProperty('margin-left')
}
export function placeToast(el, first = false) {
  clearTimeout(timer)
  cancelAnimationFrame(soon)
  if (el.hidden) return
  timer = setTimeout(() => placeToast(el), EVERY)
  if (el.hasAttribute('popover') || document.querySelector('#townPlay.show')) return atHome(el)
  const r = resting(el), { rects, seen } = takenNow()
  if (!r.width || !seen) return atHome(el)
  const k = innerWidth / seen.w, list = [...rects, ...(first ? hintsToCome(rects) : [])].map(([a, b, c, d, weight]) => [(a - seen.x) * k, (b - seen.y) * k, (c - seen.x) * k, (d - seen.y) * k, weight >= FACE ? weight * SOMEBODY : weight])
  // The text of the other half, when it says something else.
  const friend = other(), theirs = friend && !friend.hidden && !friend.hasAttribute('popover') && !el.dataset.both && resting(friend)
  if (theirs?.width) list.push([theirs.left, theirs.top, theirs.left + theirs.width, theirs.bottom])
  if (el.style.top && r.top >= 0 && r.bottom <= innerHeight && !covers(r.left, r.top, r.width, r.height, list.filter(q => !(q[4] < 1)))) return
  const home = r.left - (parseFloat(el.style.marginLeft) || 0), [aside, top] = bestPlace([home, 0, r.width, r.height], [innerWidth, innerHeight], list)
  // Where nothing is free, a little better is no reason to move: it would wander about while one reads.
  if (el.style.top && !first && covers(home + aside, top, r.width, r.height, list) > .7 * covers(r.left, r.top, r.width, r.height, list)) return
  el.style.top = top + 'px'
  el.style.marginLeft = aside + 'px'
}
// A box that has just come: whoever uses the thing steps to it as the text appears, so look again in
// the next frames, while the box is still nearly invisible.
export function firstPlace(el) {
  el.addEventListener(HOME, moved)
  atHome(el) // where the text before was good
  placeToast(el, true)
  let left = 3
  const again = () => {
    placeToast(el, true)
    if (--left && !el.hidden) soon = requestAnimationFrame(again)
  }
  soon = requestAnimationFrame(again)
}
const moved = e => firstPlace(e.currentTarget)
// The page of the other seat while both lie over one picture.
function other() {
  if (!document.body.dataset.half) return null
  try {
    page ||= [...parent.document.querySelectorAll('#p1, #p2')].map(f => f.contentWindow).find(w => w && w !== window)
    return page?.document.body.dataset.half ? page.document.getElementById('toast') : null
  } catch { return null }
}
// Whether the other half already shows this text; it then moves to the middle for both. Not while a cut runs between
// the two trainers: there is no middle, and whoever is far away would not know that it is for them as well.
export function saidThere(text) {
  const el = other()
  if (el && parent.document.body.hasAttribute('data-apart')) return false
  if (!el || el.hidden || el.hasAttribute('popover') || el.textContent !== text) return false
  el.dataset.both = '1'
  el.dispatchEvent(new Event(HOME))
  return true
}
