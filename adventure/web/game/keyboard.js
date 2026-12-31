// Keyboard: walking, field actions, shortcuts and menus. In couch play the host page distributes
// the keys instead.
import * as field from '../field.js'
import * as pad from '../pad.js'
import * as ceremony from '../ceremony.js'
import { couchHost, $, pause, ui } from './page.js'
import { state, present } from './session.js'
import { beep } from './sound.js'
import { pressed, stepAt, steer, inTheDark } from './walking.js'
import { battleKeyDown } from './arena.js'
import { acceptTrip, tapIf, turnPage, sideways } from './controller.js'
import { takePhoto } from './photo.js'

const directions = ['w', 'a', 's', 'd', 'arrowup', 'arrowleft', 'arrowdown', 'arrowright']
const MENU_KEYS = { l: 'bag', b: 'bag', j: 'journal', m: 'map' }
const ARROWS = { w: 'up', a: 'left', s: 'down', d: 'right', arrowup: 'up', arrowleft: 'left', arrowdown: 'down', arrowright: 'right' }
// In menus, panels and the title page the keyboard works like a controller: arrows or WASD move the
// cursor, E, Enter or space confirm, Q / E change menu pages, Esc goes back. Returns true if the
// key was used. Not in the field without a panel, where the arrows walk.
const wentDown = {} // direction key: the panel in which it was pressed
function menuKey(e, k, root) {
  const dialog = root.tagName === 'DIALOG'
  if (!dialog && ($('stick') || state?.fight)) return false
  if (dialog && field.menuPage() && (k === 'q' || k === 'e')) {
    if (!e.repeat) {
      field.turnMenu(k === 'e' ? 1 : -1)
      beep(640, 0.04, 0, 0.04)
    }
    return true
  }
  const list = pad.candidates(root).filter(el => !el.matches('[data-menu-page]'))
  const at = pad.marked() || document.activeElement
  const cur = root.contains(at) && list.includes(at) ? at : null
  if (ARROWS[k]) {
    // Still held from walking or from the page before: it moves nothing here until it is pressed anew.
    if (!e.repeat) wentDown[k] = root
    else if (wentDown[k] !== root) return true
    // A panel just opened: the browser shows its first button, the mark is still on the one that opened it.
    const from = cur || (root.contains(document.activeElement) && list.find(el => el === document.activeElement))
    const next = from ? pad.step(list, from, ARROWS[k]) : pad.preferred(list) || list[0]
    if (dialog && field.scrollGuide(ARROWS[k], next)) return true
    if (next) pad.mark(next)
    else if (from && sideways(root, ARROWS[k])) beep(640, 0.04, 0, 0.04)
    return true
  }
  if (k !== 'e' && k !== 'enter' && k !== ' ') return false
  if (e.repeat || field.shopRests()) return true
  // The cursor is on a button: let the browser click it for Enter and space.
  if (k !== 'e' && cur) return false
  const next = field.talkNext()
  if (next) next.click()
  else if (cur) cur.click()
  else if (dialog || !$('ok')) {
    // No cursor yet: show it first, the next press confirms.
    const first = pad.preferred(list)
    if (first) pad.mark(first)
  } else return false
  return true
}
// The rows of a talk are held (choices.js), so their keys are followed all the time.
const talkHeld = { a: false, b: false, x: false, y: false }
// The keys while a reward card covers a dialogue; no other key reaches the page behind it.
export function cardKey(card, k) {
  const confirm = ['e', ' ', 'enter'].includes(k)
  if (k === 'escape' || confirm && !card.open) return void field.dismissReward(false)
  if (!card.open) return
  const buttons = [...card.querySelectorAll('button')], at = buttons.indexOf(document.activeElement)
  const step = ['arrowright', 'arrowdown', 'd', 's'].includes(k) ? 1 : ['arrowleft', 'arrowup', 'a', 'w'].includes(k) ? -1 : 0
  if (step) buttons[(Math.max(at, 0) + step + buttons.length) % buttons.length]?.focus()
  else if (confirm) buttons[Math.max(at, 0)]?.click()
}
function talkHold(k, down, fresh = false) {
  const key = { e: 'a', ' ': 'a', enter: 'a', q: 'b', y: 'y', f: 'x' }[k]
  if (key) talkHeld[key] = down
  if (field.choosing()) field.choiceKeys({ ...talkHeld, fresh: fresh && !!key, leave: fresh && k === 'escape' })
}
// In couch play a key may be the other player's; padInput knows whose it is.
for (const kind of ['keydown', 'pointerdown']) {
  addEventListener(kind, () => { if (kind !== 'keydown' || !couchHost()) present() }, true)
}
// Keys let go while another window has the focus are never reported.
addEventListener('blur', () => {
  for (const key in talkHeld) talkHeld[key] = false
  for (const key in wentDown) delete wentDown[key]
  if (!couchHost()) field.holdChoice(null)
})
window.onkeydown = (e) => {
  // In couch play the host distributes all keys to the two players first. "Continue" on the
  // evolution screen takes the focus into this page; handling evolution before this would swallow
  // both players' keys for good.
  if (couchHost() && e.target.tagName !== 'INPUT') return couchHost().key(e, true)
  // The camera works everywhere on the map, also while reading, but not in a battle (game/photo.js).
  if (e.code === 'KeyP' && e.target.tagName !== 'INPUT' && !e.metaKey && !e.ctrlKey && !e.altKey) {
    if (!e.repeat) takePhoto()
    return
  }
  if (ceremony.active()) {
    // Evolution: the confirm key reveals first, then continues; no other key reaches the field.
    const k = e.key.toLowerCase()
    if (k === ' ' || k === 'e' || k === 'enter' || k === 'escape') {
      e.preventDefault()
      if (!e.repeat) ceremony.confirm()
    }
    return
  }
  if (e.target.tagName === 'INPUT' || !pause.hidden || e.metaKey || e.ctrlKey || e.altKey) return
  const k = e.key.toLowerCase()
  if (battleKeyDown(e, k)) return
  if (inTheDark() && !ui.querySelector('dialog[open]')) {
    // The browser keeps its own keys (F5, F11, Tab): a map that does not load needs a reload.
    if (k.length === 1 || k === 'enter' || directions.includes(k)) e.preventDefault()
    if (directions.includes(k)) pressed[k] = true
    return
  }
  // The reward card comes before the dialogue, which the styles hide while the card shows (same
  // order as controllers).
  if (field.storyActive() && field.rewardOpen()) {
    e.preventDefault()
    if (!e.repeat) cardKey($('catchReward'), k)
    return
  }
  talkHold(k, true, !e.repeat)
  if (field.choosing()) return e.preventDefault()
  if (field.storyActive()){
    e.preventDefault()
    if (!e.repeat) field.storyKey(k)
    return
  }
  if ((k === 'enter' || k === ' ' || k === 'e') && !e.repeat &&
      !ui.querySelector('dialog[open]') && (field.dismissReward(false) || field.titleSkip())) {
    e.preventDefault()
    return
  }
  // Maple Bridge minigames and train: E / space = A, F = X, Y = Y, Esc / Q = B; arrows act as the
  // stick. A friend's invitation lasts only some thirty seconds, so its own key goes first.
  if (field.townActive() && !ui.querySelector('dialog[open]')) {
    if (k === 'c' && !e.repeat && acceptTrip()) return e.preventDefault()
    const key = { e: 'a', ' ': 'a', enter: 'a', f: 'x', y: 'y', escape: 'b', q: 'b', a: 'left', arrowleft: 'left', d: 'right', arrowright: 'right' }[k]
    if (key) {
      e.preventDefault()
      if (!e.repeat) field.townTap(key)
    }
    if (key && !directions.includes(k) || field.townPlaying() && !directions.includes(k)) return
  }
  if (field.reelActive()) {
    // The four keys around the walking hand, as in a battle.
    const key = field.reelLate(k) || pad.BATTLE_KEYS[k]
    if (['a','b','x','y'].includes(key) || k === 'escape') {
      e.preventDefault()
      if (!e.repeat) {
        if (k === 'escape') tapIf('cutLine')
        else field.reelTap(key)
      }
      return
    }
    // Whoever helps a friend can still walk away.
    if (!field.reelHelping()) return
  }
  if ((k === ' ' || k === 'e' || k === 'enter') && tapIf('reel', e.repeat)) {
    e.preventDefault()
    return
  }
  if (MENU_KEYS[k] && $('fieldMenu') && !e.repeat) {
    const page = field.menuPage()
    // The same key (or L) again closes the menu; another menu key turns to its page.
    if (page && (k === 'l' || page === MENU_KEYS[k])) {
      $('fieldSheet').close()
      return
    }
    if ((page || !ui.querySelector('dialog[open]')) && !$('fieldMenu').disabled) {
      field.openMenu(MENU_KEYS[k])
      return
    }
  }
  // Action keys in the field: E or space does the primary action, F the secondary; while fishing E
  // / space strikes. Only C (or a tap) accepts an invitation, so that neither throwing with space nor
  // opening the journal ever does.
  if ((k === 'e' || k === ' ' || k === 'f' || k === 'y') && $('actionDock') && !ui.querySelector('dialog[open]')) {
    e.preventDefault()
    if (e.repeat) return
    if (k === 'y') tapIf('journalQuick')
    else if (k !== 'f' && !$('reel').hidden) $('reel').click()
    else if (k !== 'f' && (tapIf('joinWild') || tapIf('joinTown'))) return
    else {
      const button = field.actionButton(k === 'f' ? 'chip' : 'primary')
      if (button) button.click()
      else if (k !== 'f') field.actionMissed()
    }
    return
  }
  if (k === 'c' && $('actionDock') && !ui.querySelector('dialog[open]')) {
    e.preventDefault()
    if (!e.repeat) acceptTrip()
    return
  }
  // The third action key, while a friend's battle holds the large one.
  if (k === 'g' && $('actionDock') && !ui.querySelector('dialog[open]')) {
    e.preventDefault()
    if (!e.repeat) tapIf('extra')
    return
  }
  // A friend's minigame waits for an answer: no.
  if ((k === 'q' || k === 'escape') && !e.repeat && !ui.querySelector('dialog[open]') && tapIf('passTown')) {
    e.preventDefault()
    return
  }
  // Sneaking and changing balls have keys too.
  if ((k === 'q' || k === 'r') && $('actionDock') && !ui.querySelector('dialog[open]')) {
    e.preventDefault()
    if (!e.repeat) tapIf(k === 'q' ? 'sneak' : 'quickBall')
    return
  }
  const pageRoot = [...ui.querySelectorAll('dialog[open]')].pop() || ui
  const turn = { pageup: -1, z: -1, pagedown: 1, c: 1 }[k]
  if (turn && turnPage(pageRoot, turn)) {
    e.preventDefault()
    beep(640, 0.04, 0, 0.04)
    return
  }
  if (menuKey(e, k, pageRoot)) { e.preventDefault(); return }
  if (directions.includes(k) && $('stick')) {
    e.preventDefault()
    if (!pressed[k]) {
      pressed[k] = true
      steer()
    }
    return
  }
  if ((k === ' ' || k === 'enter' || k === 'e') && $('ok')) {
    if (e.target.matches('button:focus-visible') && e.target !== $('ok')) return
    e.preventDefault()
    if (!e.repeat && Date.now() - stepAt > 160) $('ok').click()
  }
}
window.onkeyup = (e) => {
  delete wentDown[e.key.toLowerCase()]
  if (!couchHost()) talkHold(e.key.toLowerCase(), false)
  if (couchHost()) return couchHost().key(e, false)
  const k = e.key.toLowerCase()
  if (pressed[k]) {
    delete pressed[k]
    steer()
  }
}
