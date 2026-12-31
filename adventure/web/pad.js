// If the browser or an embedding page blocks gamepads, keyboard, mouse and touch keep working.
import { tr } from './i18n.js'
export function gamepads() {
  try { return navigator.getGamepads?.() || [] } catch { return [] }
}

// Standard layout: 0 A, 1 B, 2 X, 3 Y, 4 LB, 5 RB, 8 Back, 9 Start, 10 L3 (left stick), 12-15
// d-pad. LT and RT turn pages.
export const BUTTONS = { a: 0, b: 1, x: 2, y: 3, lb: 4, rb: 5, lt: 6, rt: 7, back: 8, start: 9, l3: 10 }
// Keys of the couch seats on a shared keyboard, matching KEYS in couch.js (checked by
// test_couch.py). The menu uses the Start key.
export const COUCH_KEYS = {
  1: { A: 'F', B: 'G', X: 'R', Y: 'T', LB: 'Q', RB: 'E', LT: 'Z', RT: 'C', L3: 'Tab', Start: 'Tab' },
  2: { A: 'K', B: 'L', X: 'I', Y: 'O', LB: 'U', RB: 'P', LT: 'J', RT: 'M', L3: tr('回车'), Start: tr('回车') },
}
// Page keys in menus when playing solo on a keyboard. Keys on field buttons are labelled in CSS.
const SOLO_KEYS = { LB: 'Q', RB: 'E', LT: 'Z', RT: 'C' }
// Whether this player uses fingers: then no key is named anywhere. css/keycaps.css hides the caps by
// the same rule. data-touch is set by watchTouch.
export function fingers() {
  const root = globalThis.document?.documentElement
  return !!root?.hasAttribute?.('data-touch') && !root.hasAttribute('data-gamepad') && !root.hasAttribute('data-couch')
}
// Phones and tablets from the start; a computer from the first touch until a key is pressed.
export function watchTouch() {
  const root = document.documentElement, phone = matchMedia('(hover:none), (pointer:coarse)').matches
  if (phone) root.dataset.touch = ''
  addEventListener('pointerdown', e => { if (e.pointerType === 'touch') root.dataset.touch = '' }, true)
  if (!phone) addEventListener('keydown', e => { if (e.isTrusted) delete root.dataset.touch }, true)
}
// The label to show: A / B / X / Y with a controller, or the actual key when a couch seat uses the
// keyboard.
export function keyName(key) {
  const root = globalThis.document?.documentElement
  if (!root?.dataset || root.hasAttribute('data-gamepad')) return key
  return (root.dataset.couch ? COUCH_KEYS[root.dataset.couch] : SOLO_KEYS)?.[key] || key
}
// Keys of the rows in a talk (choices.js); leave is the way out.
export function choiceKey(slot) {
  const root = globalThis.document?.documentElement
  return !root?.dataset || root.hasAttribute('data-gamepad') || root.dataset.couch ? keyName(slot === 'leave' ? 'X' : slot === 'start' ? 'Start' : slot.toUpperCase()) : { a: 'E', b: 'Q', x: 'F', y: 'Y', leave: 'Esc', start: 'Esc' }[slot]
}
// Solo battles on a keyboard: E, Q, F and R play the cards, space the ultimate.
export const BATTLE_KEYS = { e: 'a', q: 'b', f: 'x', r: 'y', ' ': 'lb' }
const SOLO_BATTLE = { A: 'E', B: 'Q', X: 'F', Y: 'R', LB: tr('空格'), Start: '' }
export function battleKey(key) {
  const root = globalThis.document?.documentElement
  if (!root?.dataset || root.hasAttribute('data-gamepad') || root.dataset.couch) return keyName(key)
  return SOLO_BATTLE[key] ?? key
}
// Panels that take keys directly instead of focus (Maple Bridge minigames): controller names, the
// couch seat's own keys, or E / Esc / F / Y in solo play. Left and right are the stick or d-pad, or
// the keys this player walks with.
const SIDE_KEYS = { 0: { left: 'A', right: 'D' }, 1: { left: 'A', right: 'D' }, 2: { left: '←', right: '→' } }
export const actionKey = (k, couch, onPad) => k === 'left' || k === 'right' ?
  (onPad ? { left: '◀', right: '▶' } : SIDE_KEYS[couch || 0])[k] : onPad ? k.toUpperCase() : couch ? COUCH_KEYS[couch][k.toUpperCase()] : { a: 'E', b: 'Esc', x: 'F', y: 'Y' }[k]
// [key, words] of a button in these panels. An arrow is not shown twice when the key is one too.
export function buttonFace(k, label, couch, onPad) {
  const key = actionKey(k, couch, onPad)
  return /^[◀▶]$/.test(label) && /^[◀▶←→]$/.test(key) ? [key, ''] : [key, label]
}
// Replace A / B / X / Y in instructions from the server by this device's keys. No lookbehind: older
// Safari fails to parse it, which breaks the whole client. "A paper net tears." begins with a word, not with a key:
// an instruction names its keys inside the sentence ("press A to aim").
const ARTICLE = /^A [a-z]/
export const sayKeys = (text, name) => text.replace(/(^|[^A-Za-z])([ABXY])(?![A-Za-z])/g, (all, before, k, at) => {
  const from = at + before.length
  return ARTICLE.test(text.slice(from)) && /(^|[.!?…:]["”’)]*\s+)["“‘(]*$/.test(text.slice(0, from)) ? all : before + name(k.toLowerCase())
})
// Fixed key labels in the interface: data-keycap holds the controller name and refreshKeycaps
// rewrites the text when the device changes.
export const keycap = key => '<kbd data-keycap="' + key + '">' + keyName(key) + '</kbd>'
export function refreshKeycaps(root = document) {
  for (const el of root.querySelectorAll('[data-keycap]')) el.textContent = keyName(el.dataset.keycap)
}
export function readPad(g) {
  const dead = v => (Math.abs(v) < 0.22 ? 0 : v)
  const b = n => !!g.buttons[n]?.pressed
  let x = dead(g.axes[0] || 0), y = dead(g.axes[1] || 0)
  const dx = b(15) - b(14), dy = b(13) - b(12)
  if (dx || dy) { x = dx; y = dy }
  const out = { x, y, held: {} }
  for (const [k, n] of Object.entries(BUTTONS)) out.held[k] = b(n)
  out.stick = true
  out.held.left = x < -0.55 && -x >= Math.abs(y)
  out.held.right = x > 0.55 && x >= Math.abs(y)
  return out
}

export function inputState(last = {}) {
  return { last, dir: '', next: 0 }
}
function direction(x, y) {
  if (Math.max(Math.abs(x), Math.abs(y)) < 0.55) return ''
  return Math.abs(x) > Math.abs(y) ? (x > 0 ? 'right' : 'left') : (y > 0 ? 'down' : 'up')
}
// press.left and press.right fire once per push, unlike nav, which repeats while held for menus.
// Each side counts on its own: with quick alternation on a keyboard the second key goes down before
// the first is up, and x stays 0.
export function sample(s, raw, now) {
  const press = {}, held = { ...raw.held }
  // A stick trembling around the threshold is still the same push.
  if (raw.stick) for (const [k, x] of [['left', -raw.x], ['right', raw.x]]) held[k] ||= !!s.last[k] && x > 0.3
  for (const k of [...Object.keys(BUTTONS), 'left', 'right']) press[k] = !!held[k] && !s.last[k]
  s.last = held
  const dir = direction(raw.x, raw.y)
  let nav = ''
  if (dir !== s.dir) { s.dir = dir; nav = dir; s.next = now + 380 }
  else if (dir && now >= s.next) { nav = dir; s.next = now + 140 }
  return { x: raw.x, y: raw.y, nav, press, held: { ...raw.held } }
}

// Focus navigation in menus with a controller: the nearest visible, enabled control in the
// direction. Text inputs are left out, since a controller cannot type.
// Buttons that share the room rather than play.
const MINOR = '#copy, #copy2, #showqr'
const PICK = 'button, input[type=checkbox], input[type=radio], input[type=range], select, summary, a[href]:not([target=_blank]), [tabindex]:not([tabindex="-1"])'

export function visible(el) {
  if (!el || el.hidden || el.disabled || el.closest('[hidden], [data-page-hidden]')) return false
  const r = el.getBoundingClientRect()
  if (!r.width || !r.height) return false
  const s = getComputedStyle(el)
  return s.visibility !== 'hidden' && s.display !== 'none' && s.pointerEvents !== 'none'
}

export function candidates(root) {
  return [...root.querySelectorAll(PICK)].filter(visible)
}

function centre(el) {
  const r = el.getBoundingClientRect()
  return [r.left + r.width / 2, r.top + r.height / 2, r]
}

// Default focus: the gold main button, then the first usable one; tabs and minor buttons such as
// "copy link" come last.
export function preferred(list) {
  // The question of a friend who sets out lies in the menu too (field.js), but the cursor never starts on it.
  // The clothes shop starts on its pieces, not on "buy".
  const minor = el => el.closest('.tripTabs, .popup-pages, #requestBar') || el.matches('.boutique #purchase, [data-rotate], #bulkRelease') || el.matches(MINOR) || (el.closest('#pause') && el.id === 'back')
  // After turning a page while selecting for release, focus the first creature, never the release
  // button. The same if none can be released; A then only explains why.
  const row = list.find(el => el.matches('.monRow[aria-pressed]')) || list.some(el => el.id === 'bulkGo') && list.find(el => el.matches('.monRow'))
  if (row) return row
  // The wardrobe starts on what is worn.
  const worn = list.find(el => el.matches('[data-outfit][aria-pressed=true]'))
  if (worn) return worn
  // The choice of language starts on the one in use, or a second A would change it.
  const spoken = list.find(el => el.matches('.lan-menu .languages > [aria-pressed=true]'))
  if (spoken) return spoken
  // A shop starts on "back": whoever goes on pressing A after the talk must not buy anything (shopRests).
  const out = list.find(el => el.id === 'closeSheet')
  if (out && list.some(el => el.matches('[data-buy], #purchase') && !minor(el))) return out
  const first = list.find(el => el.classList.contains('gold') && !minor(el)) || list.find(el => !minor(el)) || null
  // Only "back" is left (journal): focus the current tab, or the first A would close the page at
  // once.
  return first?.id === 'closeSheet' && list.find(el => el.matches('.tripTabs > .gold')) || first
}

export function step(list, from, dir) {
  const [x, y, a] = centre(from)
  const [vx, vy] = { up: [0, -1], down: [0, 1], left: [-1, 0], right: [1, 0] }[dir]
  const inList = from.closest('#crew #wildList')
  // Sideways out of a grid or a row of settings only to what is beside it: at the edge the page
  // turns instead.
  const grid = vx && from.closest('#crew #wildList, .peopleGrid, .wardrobeChoices, #inventory, .albumGrid, .prefRow')
  // On the title page up and down go line by line, although a narrow button is far from the middle.
  const menu = vy && from.closest('.home')
  const gap = b => vy > 0 ? b.top - a.bottom : a.top - b.bottom
  const line = menu ? Math.min(...list.filter(el => el !== from && menu.contains(el)).map(el => gap(centre(el)[2])).filter(d => d >= -4)) : Infinity
  let best = null, score = Infinity
  for (const el of list) {
    if (el === from) continue
    const [u, v, b] = centre(el)
    if (line < Infinity && !(menu.contains(el) && gap(b) <= line + 8)) continue
    // Compare edges, not centres, so wide buttons can be reached sideways.
    const along = vx ? (vx > 0 ? b.left - a.right : a.left - b.right) : (vy > 0 ? b.top - a.bottom : a.top - b.bottom)
    const centreAlong = (u - x) * vx + (v - y) * vy
    if (centreAlong <= 2 && along < -4) continue
    if (grid && (b.bottom <= a.top || b.top >= a.bottom)) continue
    const across = vx ? Math.abs(v - y) : Math.abs(u - x)
    // The partner list scrolls by itself: finish the list before leaving it, since rows scrolled
    // away overlap the buttons outside.
    const s = Math.max(0, along) + across * 2.2 + (inList && !inList.contains(el) ? 400 : 0)
    if (s < score) { score = s, best = el }
  }
  // "Back" is at the bottom; down wraps to the first item, or the shop, which starts on "back",
  // would seem stuck.
  if (!best && dir === 'down' && from.id === 'closeSheet')
    return list.find(el => el !== from && !el.closest('#fieldMenuTabs, .tripTabs, .wardrobeRotate')) || null
  return best
}

let ring = null
export function mark(el) {
  if (ring && ring !== el) ring.classList.remove('pad-focus')
  ring = el
  if (!el) return
  el.classList.add('pad-focus')
  // Couch play never moves the real focus: jumping between iframes causes a blur that drops the
  // other player's held keys.
  if (!document.documentElement.dataset.couch) el.focus({ preventScroll: true })
  el.dispatchEvent?.(new CustomEvent('padmark', { bubbles: true }))
  if (el.closest('#wildList, #guideBody') || !el.closest('[data-paged], dialog')) el.scrollIntoView({ block: 'nearest', inline: 'nearest' })
}
export function marked() {
  return ring && ring.isConnected && visible(ring) ? ring : null
}
export function clear() {
  mark(null)
}
