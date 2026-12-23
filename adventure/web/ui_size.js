// Interface size: everything drawn over the field (buttons, menus, dialogues, minigames, battle
// cards) grows or shrinks together by the factor chosen in the settings. css/ui_size.css uses it.
export const MIN = .8, MAX = 1.6, STEP = .1
// Both couch seats and their host page are one screen, so they share one value.
const couch = window.parent !== window || location.pathname.endsWith('/couch.html')
const KEY = couch ? 'couch.prologue.ui' : 'prologue.ui', OLD_TV = couch ? 'couch.prologue.tv' : 'prologue.tv'
const tenth = (n) => Math.round(n * 10) / 10
export const clampSize = (n, most = MAX) => tenth(Math.min(most, Math.max(MIN, n)))

// The largest size at which menus still fit a window (or a couch seat's half of it).
export const largest = (width, height) => clampSize(Math.floor(Math.min(width / 320, height / 480) * 10 + 1e-6) / 10 || 1)
function room() {
  let width = innerWidth
  try { if (couch) width = parent.innerWidth / 2 } catch {}
  return Math.max(1, largest(width, innerHeight))
}
function chosen() {
  try {
    const n = parseFloat(localStorage.getItem(KEY))
    // The TV mode of earlier versions was a fixed size.
    return Number.isFinite(n) ? clampSize(n) : localStorage.getItem(OLD_TV) === 'on' ? 1.5 : 1
  } catch { return 1 }
}
let fallback = 0 // when nothing can be stored
export const uiSize = () => Math.min(fallback || chosen(), room())
export const sizeRange = () => ({ min: MIN, max: room() })
export function setUiSize(n) {
  const size = clampSize(n, room())
  try { localStorage.setItem(KEY, size); fallback = 0 } catch { fallback = size }
  changed()
}
export function applySize() {
  const root = document.documentElement, size = uiSize()
  root.style.setProperty('--ui', size)
  // Title and result pages hold more, the battle panels stand beside the field,
  // and the pictures of the town's minigames nearly fill a low window: they grow less.
  root.style.setProperty('--ui-page', Math.min(size, 1.3))
  const battle = Math.max(1, Math.floor(Math.min(size, 1.25, innerHeight / 570) * 100) / 100)
  root.style.setProperty('--ui-battle', battle)
  root.style.setProperty('--ui-play', size < 1 ? size : Math.max(1, Math.floor(Math.min(size, innerWidth / 860, innerHeight / 700) * 100) / 100))
  root.classList.toggle('big-battle', battle > 1)
  root.classList.toggle('sized', size !== 1)
  root.classList.toggle('big-text', size >= 1.25) // names and hints drawn on the map
}
// Layouts that measure themselves listen to resize.
function changed() {
  applySize()
  dispatchEvent(new Event('resize'))
}
applySize()
addEventListener('resize', applySize)
// The other pages of the same screen hear about a new value this way.
addEventListener('storage', (e) => { if (e.key === KEY) changed() })
