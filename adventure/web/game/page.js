// The page itself: which couch seat it is, its host page, its main elements and its stored values.
// Knows nothing about the room or the game.

// Couch play: couch.html embeds this page twice in same-origin iframes, ?couch=1 and ?couch=2 for
// each seat.
export const couchSeat = Number(new URL(location.href).searchParams.get('couch')) || 0
export const couchHost = () => (couchSeat && window.parent !== window ? window.parent.couchHost : null)
if (couchSeat) document.documentElement.dataset.couch = couchSeat
// The side of the screen this seat has now (couch_api.js: half).
if (couchSeat) document.documentElement.dataset.side = couchSeat === 2 ? 'right' : 'left'
// Couch host picture (default in couch.html, off with ?core=0): the host draws both players' fields
// on one canvas, and this page keeps connection, interface and sound. While the host exists
// (couchHost().core), tap markers, travel fades and throws are passed on for it to draw, and it
// returns the camera every frame (couchApi.view).
export const coreHost = () => couchHost()?.core || null
export const storePrefix = couchSeat === 2 ? 'couch2.' : ''
// Retire old mode links without dropping a room invitation or other query flags.
const entryUrl = new URL(location.href)
if (entryUrl.searchParams.has('chapter') || entryUrl.searchParams.has('world')) {
  entryUrl.searchParams.delete('chapter')
  entryUrl.searchParams.delete('world')
  history.replaceState(history.state, '', entryUrl)
}
export const $ = (id) => document.getElementById(id),
  ui = $('ui'),
  pause = $('pause')
export const safeGet = (k) => {
  try {
    return localStorage.getItem(storePrefix + k)
  } catch {
    return ''
  }
}
// Without the seat prefix: the title page checks whether 2P's seat has a key.
export const rawGet = (k) => {
  try {
    return localStorage.getItem(k)
  } catch {
    return ''
  }
}
export function remember(k, v) {
  try {
    localStorage.setItem(storePrefix + k, v)
  } catch {}
}
export const reducedMotion = () => matchMedia("(prefers-reduced-motion: reduce)").matches
