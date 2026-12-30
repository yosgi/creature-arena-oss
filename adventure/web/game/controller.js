// Game controller: what its buttons do in the field, menus and battle, and the key badges on
// screen. Reading the device is pad.js; in couch play the host decides which controller belongs to
// which seat.
import { tr } from '../i18n.js'
import { openAtEnd, turnPopup } from '../popup.js'
import * as field from '../field.js'
import { overhead } from '../actions.js'
import * as pad from '../pad.js'
import * as ceremony from '../ceremony.js'
import { couchSeat, $, ui, pause } from './page.js'
import { state, me, send, present } from './session.js'
import { enabled, soundRunning, unlockSound, beep } from './sound.js'
import { toast } from './panels.js'
import { steer, setStick, inTheDark } from './walking.js'
import { walkHint } from './walk_hint.js'
import { takePhoto, inBattle } from './photo.js'
import { turnAlbum } from './album.js'
import { sharedHand, onArenaKey, engine, warm, forgetKeyHint } from './arena.js'

// The normal page reads controllers itself. Couch seats only take what couch.js assigns, or one
// controller would move both players.
// Buttons that B presses.
const BACK = '[data-back], .talkBack, #closeSheet, #lanClose, #lobbyBack, #declineTrip.cancel, #prefLeaveCancel, #askCancel, #cancelPick, #bulkCancel, #hideInfo, [data-act=close]'
let activePad = null, controls = null, backAt = 0
let backFought = false // whether that press came in a battle
export function pollPad(now) {
  if (warm.covered) return releasePad()
  if (document.hidden || !document.hasFocus()) return releasePad()
  const all = pad.gamepads()
  if (activePad !== null && !all[activePad]?.connected) releasePad()
  if (activePad === null) {
    const g = all.find(g => g?.connected &&
      (g.buttons.some(b => b.pressed) || Math.hypot(g.axes[0] || 0, g.axes[1] || 0) > 0.32))
    if (!g) return
    activePad = g.index
    // Reeling and the reward card are timed or explicit, so the first press after switching device
    // must count.
    const immediate = field.reelActive() || field.rewardOpen() ||
      state?.fight
    controls = pad.inputState(immediate ? {} : pad.readPad(g).held)
    document.documentElement.dataset.gamepad = 'on'
    field.keysChanged()
  }
  const p = pad.sample(controls, pad.readPad(all[activePad]), now)
  // The Back / Share button: a tap takes a picture (not in a battle), holding it shows what the buttons do.
  if (p.press.back) { backAt = now; backFought = inBattle() }
  if (backAt && !p.held.back) { backAt = 0; if (!backFought) takePhoto() } // pressed in a battle and let go after it: none
  if (backAt && now - backAt > 600) backAt = 0, toast(tr('左摇杆移动 · A 动作 · B 返回 · X 副键 · Y 手记 · RT 接受邀请 · LB 潜行 · RB 换球 · L3 菜单') + (inBattle() ? '' : ' · ' + tr('中间左边小键 拍照')))
  padInput(p)
}
// The left stick, quantised to 16 directions, or null.
function tilt(p) {
  if (!(Math.hypot(p.x, p.y) > (padWalking ? 0.22 : 0.32))) return null
  const angle = Math.round(Math.atan2(p.y, p.x) / (Math.PI / 8)) * (Math.PI / 8)
  return [Math.round(Math.cos(angle) * 100) / 100, Math.round(Math.sin(angle) * 100) / 100]
}
function releasePad() {
  if (activePad === null) return
  activePad = null
  controls = null
  backAt = 0
  delete document.documentElement.dataset.gamepad
  field.keysChanged()
  field.holdChoice(null)
  if (padWalking) {
    padWalking = false
    setStick(null)
    if ($('stick')) $('stick').firstChild.style.transform = ''
    steer()
  }
  padSneakOff()
  if (padArenaHint) engine.pad({ press: {} })
  if (padArenaHint) forgetKeyHint()
  padArenaHint = ''
  pad.clear()
  padBadges(false)
  padHint('')
}
if (!couchSeat) {
  onArenaKey(releasePad)
  addEventListener('keydown', releasePad, true)
  addEventListener('pointerdown', () => { releasePad(); pad.clear() }, true) // mouse used: put the cursor of controller and keyboard away
  addEventListener('blur', () => { if (!document.hasFocus()) releasePad() })
  document.addEventListener('visibilitychange', () => { if (document.hidden) releasePad() })
}
let padWalking = false, padSentAt = 0, padArenaHint = '', padSneak = false
// 'primary' / 'chip' / 'extra' are the current keys of the action area (field.actionButton); others are
// button ids. Joining a battle comes before everything else only while it has the large key.
const padEl = (id) => (['primary', 'chip', 'extra'].includes(id) ? field.actionButton(id)
  : id === 'joinWild' && $(id)?.dataset.slot !== 'primary' ? null : $(id))
// Answers the friend's question, unless it came only a moment ago. In a menu, where every key turns or closes
// a page, the cursor goes to it.
export const acceptTrip = () => field.answerable() && tapIf('acceptTrip')
export function tapIf(id, ignorePress = false) {
  const el = padEl(id)
  if (!el || !pad.visible(el)) {
    if (id === 'primary') field.actionMissed()
    return false
  }
  if (!ignorePress) el.click()
  return true
}
// Hints in controller mode: key badges on field buttons and a line of help at the bottom of menus.
// Only data attributes change, so a redraw is completed in the next frame. Same order as padField:
// each key goes to the first visible button in the list, and a button already taken gets no second
// badge (X and A can both strike). In the field A is the primary key and X the small secondary one.
// An invitation has a key of its own, which does nothing else in the field: the journal key accepted it when the
// question came just before the press. A never does; A joins what the friend is doing.
const PAD_KEYS = [
  ['A', ['reel', 'joinWild', 'joinTown', 'primary', 'go', 'ok']],
  ['B', ['declineTrip', 'passTown', 'extra']],
  ['X', ['reel', 'chip']],
  ['Y', ['journalQuick']],
  ['RT', ['acceptTrip']],
  ['LB', ['sneak']],
  ['RB', ['quickBall']],
  ['L3', ['fieldMenu']],
  ['Start', ['cutLine']],
]
let badged = [], badgedAt = 0
const bare = el => [...el.childNodes].filter(n => n.nodeName !== 'KBD').map(n => n.textContent).join('')   // without its key cap
function padBadges(on) {
  if (!on && !badged.length) return
  // Asking which buttons are visible makes the page work out its layout, up to 40 ms now and then,
  // so with nothing redrawn it is asked ten times a second instead of every frame.
  const now = performance.now()
  if (on && now - badgedAt < 100 && badged.length && badged.every(el => el.isConnected)) return
  badgedAt = on ? now : 0
  const next = new Map()
  if (on)
    for (const [key, ids] of PAD_KEYS) {
      // In the menu these keys turn and close its pages: a friend's question shows none there.
      const el = ids.map(padEl).find(el => pad.visible(el) && el.dataset.swap !== '' && !el.closest('dialog #requestBar'))
      if (el && !next.has(el)) next.set(el, key)
    }
  // What A does is also shown above the player's head, so nobody has to look into a corner of a
  // split screen.
  const [act, main] = [...next].find(([, key]) => key === 'A') || []
  // Things to do while riding along (fishing, petting) stay on the button only.
  const label = act?.querySelector(':scope > span')
  field.couchPrompt(!act || act.dataset.quiet==='1' ? '' : overhead(pad.keyName(main), bare(label || act), label ? act.querySelector(':scope > small')?.textContent : ''))
  for (const el of badged) if (!next.has(el)) delete el.dataset.pad
  for (const [el, button] of next) {
    const key = pad.keyName(button)
    if (el.dataset.pad !== key) {
      el.dataset.pad = key
      if (getComputedStyle(el).position === 'static') el.style.position = 'relative'
    }
  }
  badged = [...next.keys()]
}
let hintBar = null
function padHint(text) {
  if (!hintBar) {
    hintBar = document.createElement('div')
    hintBar.id = 'padHint'
    document.body.appendChild(hintBar)
  }
  if (hintBar.textContent !== text) hintBar.textContent = text
  if (hintBar.hidden === !!text) hintBar.hidden = !text
}
function padField(p) {
  const e = p.press
  if (field.townActive()) {
    if (e.start && !field.townPlaying()) return void tapIf('fieldMenu')
    if (e.rt && acceptTrip()) return
    for (const key of ['a','b','x','y','left','right']) if (e[key]) field.townTap(key)
    return
  }
  if (field.reelActive()) {
    if (e.start) tapIf('cutLine')
    else {
      const key = ['a','b','x','y'].find(key => e[key])
      if (key) field.reelTap(key)
    }
    return
  }
  if (e.a || e.x) field.reelPulled(e.a ? 'a' : 'x')
  if (e.a) tapIf('reel') || tapIf('joinWild') || tapIf('joinTown') || tapIf('primary') || tapIf('go') || tapIf('ok')
  if (e.b) tapIf('declineTrip') || tapIf('passTown') || tapIf('extra')
  if (e.x) tapIf('reel') || tapIf('chip')
  if (e.rb) tapIf('quickBall')
  if (e.y) tapIf('journalQuick')
  if (e.rt) acceptTrip()
  // Holding LB sneaks. Sneaking is a toggle on the server, so press and release each click once,
  // and only if the player was not sneaking already.
  const sneaking = $('sneak')?.getAttribute('aria-pressed') === 'true'
  if (p.held?.lb && !padSneak && !sneaking && tapIf('sneak')) padSneak = true
  if (!p.held?.lb) padSneakOff()
  if (e.l3 || e.start) tapIf('fieldMenu')
}
function padSneakOff() {
  if (!padSneak) return
  // Regardless of visibility: the button is hidden in rooms and while fishing, but sneaking must
  // still end.
  padSneak = false
  const el = $('sneak')
  if (el) el.click()
  else send('sneak')
}
let menuRoot = null, menuDirty = true
// The field clock and labels can update while a panel is open. Recheck the
// controls only when their structure or availability changes.
const menuChanges = new MutationObserver(records => {
  if (records.some(record => record.type === 'attributes' ||
      [...record.addedNodes, ...record.removedNodes].some(node => node.nodeType === Node.ELEMENT_NODE))) menuDirty = true
})
function watchPadMenu(root) {
  if (root === menuRoot) return
  menuChanges.disconnect()
  menuRoot = root
  menuDirty = true
  if (root) menuChanges.observe(root, {
    subtree: true, childList: true, attributes: true,
    attributeFilter: ['disabled', 'hidden', 'open', 'data-page-hidden'],
  })
}
// LT / RT: the pages of the open list one after the other, then the sub-page beside it (team and
// box, kinds of clothes, journal); lists without sub-pages go round.
export function turnPage(root, dir) {
  if (turnPopup(root, dir, true)) return true
  openAtEnd(dir < 0)
  if (root.id === 'fieldSheet' && (field.menuPage() || root.querySelector('.boutique')) && field.turnTab(dir)) return true
  openAtEnd(false)
  return turnPopup(root, dir)
}
// The cursor pushed over the left or right edge of a list turns its page.
export function sideways(root, dir) {
  // In the settings, left and right belong to the - and + of a row.
  if ((pad.marked() || document.activeElement)?.closest?.('.prefRow')) return false
  return (dir === 'left' || dir === 'right') && turnPopup(root, dir === 'right' ? 1 : -1, true)
}
export function recheckMenu() {
  menuDirty = true
}
addEventListener('resize', recheckMenu)
function padMenu(root, p) {
  watchPadMenu(root)
  if (!menuDirty && !p.nav && !Object.values(p.press).some(Boolean)) return
  menuDirty = false
  const list = pad.candidates(root).filter(el => !el.matches('[data-menu-page]'))
  let cur = pad.marked()
  if (cur && !root.contains(cur)) cur = null
  if (!cur) {
    cur = pad.preferred(list)
    if (cur) pad.mark(cur)
  }
  // With only secondary buttons (such as "back to title" while reconnecting) there is no default
  // focus, to avoid an accidental A; the D-pad selects one.
  if (p.nav && !cur && list[0]) {
    pad.mark((cur = list[0]))
    beep(640, 0.04, 0, 0.04)
  } else if (p.nav && cur) {
    const next = pad.step(list, cur, p.nav)
    if (root.id === 'fieldSheet' && field.scrollGuide(p.nav, next)) beep(640, 0.04, 0, 0.04)
    else if (next) {
      pad.mark(next)
      beep(640, 0.04, 0, 0.04)
    } else if (sideways(root, p.nav)) beep(640, 0.04, 0, 0.04)
  }
  const e = p.press
  const dlg = root.tagName === 'DIALOG' ? root : null
  // No help line in dialogues: A and B are on the buttons (.talkBack and .pad-focus in style.css).
  const talk = root.id === 'storyDialogue' || !!dlg?.querySelector('.storyDialogue')
  const back = (talk && list.find(el => el.matches('.talkBack'))) || list.find(el => el.matches(BACK) && !(dlg && el.closest('#requestBar')) || el.id === 'modes')
  const inFieldMenu = dlg?.id === 'fieldSheet' && field.menuPage()
  if (dlg?.id === 'album' && (e.lt || e.lb ? turnAlbum(-1) : (e.rt || e.rb) && turnAlbum(1))) return
  if ((e.lt || e.rt) && turnPage(root, e.rt ? 1 : -1)) return beep(640, 0.04, 0, 0.04)
  if (dlg && !inFieldMenu && (e.lb || e.rb) && turnPopup(root, e.rb ? 1 : -1)) return beep(640, 0.04, 0, 0.04)
  if (inFieldMenu && (e.l3 || e.start)) return dlg.close()
  if (inFieldMenu && (e.lb || e.rb)) {
    field.turnMenu(e.rb ? 1 : -1)
    return beep(640, 0.04, 0, 0.04)
  }
  if (inFieldMenu==='team' && (e.x || e.y) && field.crewShortcut(e.x ? 'x' : 'y')) return beep(640, 0.04, 0, 0.04)
  if (dlg && $('wardrobeLeft') && (e.x || e.y)) return tapIf(e.x?'wardrobeLeft':'wardrobeRight')
  padBadges(false)
  const k = pad.keyName
  // No help line at the bottom of panels either: the keys are on their buttons.
  if (dlg && !talk) for (const [id, key] of [['closeSheet', 'B'], ['lanClose', 'B'], ['wardrobeLeft', 'X'], ['wardrobeRight', 'Y'], ['bulkRelease', 'X'], ['bulkTwins', 'X'], ['bulkGo', 'Y']]) {
    const el = $(id)
    if (!el || el.dataset.pad === k(key)) continue
    el.dataset.pad = k(key)
    el.style.position = 'relative'
  }
  padHint(list.length && !couchSeat && !talk && !dlg ? back ? tr('✛ 选择 · A 确认 · B 返回') : tr('✛ 选择 · A 确认') : '')
  if (e.a && cur && !field.shopRests()) ((talk && field.talkNext()) || cur).click()
  if (e.b) {
    if (back) back.click()
    // A gym trainee's challenge starts the battle when closed and has no way back, so B does
    // nothing.
    else if (dlg && !dlg.querySelector('#gymGreeting')) dlg.close()
  }

}
// A direction that is still held when a page or a battle opens belongs to the walk, or to the page before: it moves no
// cursor, and picks nobody to come in next, until it was let go. A battle opens twice: when it begins, and when its first
// picture brings the hand.
let pageWas = null, navShut = false
function freshNav(p) {
  const dialog = [...ui.querySelectorAll('dialog[open]')].pop(), fight = state?.fight?.id
  const page = dialog || fight && 'battle ' + fight + (sharedHand.next?.match === fight ? ' hand' : '') ||
    field.storyActive() && field.storyTicket() || null
  const pushed = Math.max(Math.abs(p.x || 0), Math.abs(p.y || 0)) > 0.3
  if (page !== pageWas) { pageWas = page; navShut = !!page && pushed }
  if (!pushed) navShut = false
  return navShut && page ? { ...p, nav: '' } : p
}
export function padInput(p) {
  walkHint()
  p = freshNav(p)
  if (p.nav || [p.press, p.held].some(keys => Object.values(keys || {}).some(Boolean)) || Math.hypot(p.x || 0, p.y || 0) > .5) present()
  // Couch: a confirm just after the partner paged or closed the dialogue does not count, or it
  // would skip a line or start talking again.
  if (couchSeat && p.press.a && field.talkHeld()) p = { ...p, press: { ...p.press, a: false } }
  if (couchSeat && enabled && Object.values(p.press || {}).some(Boolean) && !soundRunning()) unlockSound()
  if (ceremony.active()) {
    padBadges(false)
    padHint(tr('{key} 继续', { key: pad.keyName('A') }))
    if (p.press.a || p.press.b) ceremony.confirm()
    return
  }
  if (!state) {
    const root = [...ui.querySelectorAll('dialog[open]')].pop() || ui
    return padMenu(root, p)
  }
  if (pause.hidden && !ui.querySelector('dialog[open]') && inTheDark()) {
    if (padWalking) { const next = tilt(p); padWalking = !!next; setStick(next); steer() }
    if (!p.held?.lb) padSneakOff()
    watchPadMenu(null)
    padBadges(false)
    return padHint('')
  }
  if (p.press.a && state.scene.kind === 'field' && pause.hidden &&
      !ui.querySelector('dialog[open]') && (field.dismissReward(false) || field.titleSkip())) return
  if (!p.held?.lb) padSneakOff()
  if (state.fight && p.press.start && tapIf('retreat')) return
  if (state.fight && (engine.controlOnly || document.body.dataset.sharedBattle === '1' || document.body.dataset.battle)) {
    watchPadMenu(null)
    padBadges(false)
    padHint('')
    if (p.nav || p.press.a || p.press.b || p.press.x || p.press.y || p.press.lb) sharedHand.input(p.press, p.nav)
    return
  }
  if (state.fight && engine.frame?.classList.contains('active')) {
    watchPadMenu(null)
    // In battle Start retreats, A/B/X/Y play cards and LB uses the ultimate.
    padBadges(false)
    padHint('')
    padSneakOff()
    const k = pad.keyName
    const hint = [tr('{names} 出牌', { names: ['A', 'B', 'X', 'Y'].map(k).join('/') }), tr('{key} 绝招', { key: k('LB') })]
    if (pad.visible($('retreat'))) hint.push(tr('{key} 撤退', { key: k('Start') }))
    const text = hint.join(' · ')
    const e = p.press
    if (p.nav || e.a || e.b || e.x || e.y || e.lb || text !== padArenaHint) {
      padArenaHint = text
      engine.pad({ nav: p.nav, press: { a: e.a, b: e.b, x: e.x, y: e.y, lb: e.lb }, hint: text })
    }
    return
  }
  padArenaHint = ''
  if (pause.hidden && field.rewardOpen() && field.storyActive()) {
    // The card covers the dialogue, so no button may reach what nobody can see. A closed the plain
    // card above; one with choices is a menu. The hints over the heads are for the map, so they go.
    if (padWalking) { padWalking = false; setStick(null) }
    padBadges(false)
    if ($('catchReward').open) padMenu($('catchReward'), p)
    return
  }
  if (pause.hidden && field.choosing()) {
    // Rows to hold (choices.js), in the story box and in the card.
    if (padWalking) { padWalking = false; setStick(null) }
    watchPadMenu(null)
    pad.clear()
    padBadges(false)
    padHint('')
    const { a, b, x, y } = p.held || {}, e = p.press
    field.choiceKeys({ a, b, x, y, fresh: e.a || e.b || e.x || e.y, start: e.start })
    return
  }
  if(field.storyActive() && pause.hidden){
    if(padWalking){padWalking=false;setStick(null)}
    // Search only the story box: the closed dialogue card still has buttons with the same ids.
    const next=field.talkNext()
    if(p.press.a && next){ next.click();pad.clear();return }
    return padMenu($('storyDialogue'),p)
  }
  const dlg = [...ui.querySelectorAll('dialog[open]')].pop()
  const free = !dlg && pause.hidden && $('stick') && !state.ready[me]
  if (free) {
    watchPadMenu(null)
    // This only updates stick, which steer sends every 88 ms. Starting and stopping are sent at
    // once, at least 120 ms apart, so a jittering stick stays below the server's limit of 45
    // messages a second.
    const next = tilt(p)
    if (next || padWalking) {
      const started = !!next !== padWalking
      setStick(next)
      padWalking = !!next
      $('stick').firstChild.style.transform = next ? 'translate(' + next[0] * 31 + 'px,' + next[1] * 31 + 'px)' : ''
      const now = performance.now()
      if (started && now - padSentAt >= 120) {
        padSentAt = now
        steer()
      }
    }
    pad.clear()
    padBadges(true)
    padHint('')
    return padField(p)
  }
  if (padWalking) {
    padWalking = false
    setStick(null)
    steer()
  }
  // The arena is still loading and only "retreat" is on screen: give it no cursor, or repeated
  // presses of A would retreat. Start still does (handled above).
  if (state.fight && !dlg && pause.hidden && pad.candidates(ui).every(el => el.id === 'retreat')) {
    watchPadMenu(null)
    pad.clear()
    padBadges(false)
    padHint('')
    return
  }
  padMenu(dlg || (pause.hidden ? ui : pause), p)
}
