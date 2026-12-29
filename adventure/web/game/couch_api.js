// What the couch host page may ask of this seat (window.couchApi, used by couch.js and core.js):
// state, input, sound and where interface elements are.
import * as field from '../field.js'
import * as ceremony from '../ceremony.js'
import { ui, pause } from './page.js'
import {
  ws, code, me, state, stateAt, refused, updateSession, localSharedFight
} from './session.js'
import { enabled, setOtherBattle, battleMusic, setMusic } from './sound.js'
import { acceptCamera } from './host_view.js'
import { intro } from './battle_start.js'
import { fieldWorld, pictured, sharedHand, shapeChanges, engine, warmEngine } from './arena.js'
import { recheckMenu, padInput } from './controller.js'
import { inTheDark } from './walking.js'
import { reset, connect } from './connection.js'
import { photoPage, inBattle } from './photo.js'
import { talkBox } from '../field/talk_box.js'
import { boxPlace } from '../world/box_place.js'

let hudCache = [], hudAt = 0, hudOf = ''
let slotCache = null
// What fills most of this player's half until it is closed. Cards that go by themselves do not count.
const openWindow = boxPlace(() => document.querySelector('#evoCeremony.open, dialog[open], #pause:not([hidden])') || ui.querySelector('.battle-result'))
window.couchApi = {
  info() {
    return {
      code,
      me,
      online: !!ws,
      joined: !!(ws && state),
      refused: !!refused,
      kind: state?.scene.kind || '',
      fight: !!state?.fight,
      shape: document.body.dataset.battle || '',
      fightId: state?.fight?.id || '',
      rendererActive: !!engine.frame?.classList.contains('active'),
      rendererLoaded: engine.loaded,
      controlsOnly: engine.controlOnly,
      controlsAvailable: state?.fight && engine.lastFrame?.id === state.fight.id &&
        (!state.scene.joining || state.scene.coop && engine.lastFrame.state.mode !== '1v1')
        ? !!engine.lastFrame.controls : null,
      hasRenderer: !!engine.frame || !!engine.loading,
      sharedReady: !!(state?.fight && engine.showing === state.fight.id && state.fight.mounted.every(Boolean) && !(intro.id === state.fight.id && intro.busy)),
      sharedMatch: localSharedFight() ? {
        id: state.fight.id, duel: !!state.scene.duel,
      } : null,
      field: state?.scene.kind === 'field' ? field.couchInfo() : null,
      covering: ceremony.active() || state?.scene.kind === 'wildResult',
      // For swapping halves in the merged view: not while any of these is open, including overlays
      // outside dialogs such as reeling, evolution and rewards.
      busy: state?.scene.kind === 'field' && field.occupied(),
      told: field.storyActive() || state?.scene.kind === 'field' && !!state.scene.trip?.hush?.[0], // a talk or a scene
      menu: field.storyActive() || !!ui.querySelector('dialog[open]') || !pause.hidden || ceremony.active() || field.rewardOpen() || state?.scene.kind === 'wildResult' ||
        !!document.querySelector('#reelGame.show:not(.helping), #townPlay.show, #evoCeremony.open, #signCard.show, #haulCard.show'),
    }
  },
  join(room) {
    if (!ws && /^[A-Z2-9]{8}$/.test(room)) connect(room)
  },
  leave() {
    if (!ws && !refused) return
    updateSession({ refused: '' })
    reset()
  },
  input(p, usingController) {
    if (typeof usingController === 'boolean' &&
        document.documentElement.hasAttribute('data-gamepad') !== usingController) {
      document.documentElement.toggleAttribute('data-gamepad', usingController)
      hudAt = 0
      recheckMenu()
      field.keysChanged()
    }
    padInput(p)
  },
  // The dialogue being read; if both read the same, the host shows one (talk.js). Not while pause,
  // evolution or others cover it.
  talk: () => (ws && state?.scene.kind === 'field' && pause.hidden && !ceremony.active() && !inTheDark() ? field.talkInfo() : null),
  cardWaits: () => field.cardWaits(),
  talkWaits: on => field.talkWaits(on),
  talkTogether: picked => field.talkTogether(picked),
  talkShown: () => field.talkShown(),
  talkComing: ms => field.talkComing(ms),
  talkGo: stage => field.talkGo(stage),
  talkPartner: (id, cmd) => field.talkPartner(id, cmd),
  talkPress: i => field.talkPress(i),
  holds: () => ({ view: field.holdView(), hint: both => field.holdHint(field.holdView(), both), names: field.holdNames(), own: field.holdsAlone(), stuck: field.pressStuck() }),
  holdChoice: cmd => field.holdChoice(cmd),
  leaveTalk: () => field.leaveChoices(),
  // The current Maple Bridge minigame; if both play the same round, the host shows one panel
  // (town_shared.js). Not while pause, evolution or others cover it.
  town: () => (ws && state?.scene.kind === 'field' && !state.fight && pause.hidden && !ceremony.active() ? field.townShared() : null),
  townShare: on => field.townShare(on),
  townPress: k => field.townPress(k),
  // What the couch page's camera needs from this seat; null outside the game.
  photo: photoPage,
  inBattle,
  prewarmBattle: () => engine.preload(),
  warmEngine,
  chooseBattleRenderer: (id, render) => engine.chooseRenderer(id, render),
  arenaCanvas() {
    return engine.frame?.contentDocument?.getElementById('canvas') || null
  },
  // Host mode: where the arena belongs in this page (rectangle and visibility of the placeholder,
  // in viewport coordinates) and what lies above it (countdown, toast, dialogs). The host cuts
  // holes for those, so they stay visible and clickable. null without an arena.
  arenaSlot() {
    const slot = engine.slot
    if (!slot) return null
    // Measuring forces a reflow and the host asks every frame: measure again only on a change, or
    // every 100 ms in battle and 250 ms otherwise (like hud()).
    const at = performance.now(), key = slot.className + '|' + (document.body.dataset.sharedBattle || '') + (document.body.dataset.battle || '') + '|' + shapeChanges
    if (slotCache && slotCache.key === key && at - slotCache.at < (slotCache.active ? 100 : 250)) return slotCache.out
    const r = slot.getBoundingClientRect(), css = getComputedStyle(slot), active = slot.classList.contains('active')
    const holes = [], taken = []
    // The arena covers this page, so everything above it needs a hole: cards, toast, pause and save
    // icon under #ui, and open dialogs outside the cards. Children of an element already cut are
    // skipped, since overlapping holes cancel out under evenodd.
    if (active) for (const el of document.querySelectorAll('#ui > :not([hidden]), #toast:not([hidden]), #pause:not([hidden]), #saveFlash.show, dialog[open]')) {
      // the hand and the opponents' column are outside the arena
      if (el === sharedHand.root || el === sharedHand.info || taken.some(t => t.contains(el))) continue
      const b = el.getBoundingClientRect()
      if (!b.width || !b.height || b.right <= r.left || b.left >= r.right || b.bottom <= r.top || b.top >= r.bottom) continue
      const look = getComputedStyle(el)
      if (look.display === 'none' || look.visibility === 'hidden') continue
      taken.push(el)
      holes.push([b.left, b.top, b.width, b.height, parseFloat(look.borderTopLeftRadius) || 0])
    }
    const out = { rect: [r.left, r.top, r.width, r.height], visible: css.visibility === 'visible', opacity: css.opacity, active, holes, crop: !!document.body.dataset.battle }
    slotCache = { key, at, active, out }
    return out
  },
  mixAudio: () => engine.mixAudio(),
  sharedBattleLayout(on) {
    const value = on ? '1' : ''
    if (document.body.dataset.sharedBattle !== value) {
      document.body.dataset.sharedBattle = value
      engine.centreSound(on)
      if (!on && !engine.controlOnly) sharedHand.clear()
      engine.update()
    }
  },
  soundState: () => ({ enabled, battle: battleMusic() }),
  setSound: (on) => setMusic(on, true),
  sharedBattle: track => setOtherBattle(track),
  // In a merged view the upper layer leaves holes for the buttons of the lower one; these are the
  // visible buttons here (CSS pixels).
  hud() {
    // Measured at most every 250 ms: getBoundingClientRect / getComputedStyle force a reflow.
    const at = performance.now()
    // Another page (a battle is over, a room entered) has other buttons: those of the last one would push the
    // picture aside in its first moment.
    const page = [state?.scene?.kind, !!state?.fight, state?.players?.[me]?.region, fieldWorld()].join()
    if (page === hudOf && at - hudAt < 250) return hudCache
    hudOf = page
    hudAt = at
    const out = (hudCache = [])
    for (const el of document.querySelectorAll('#ui button, #ui .stick, #fieldMoney, #wildFocus, #ui dialog[open], #toast, #requestBar, #nav button, #padHint, #walkHint, #episodeCard .epPaper, .catchCard.show:not([open]) .cr-card, #mapTag, #photoButton, #townPlay.show, #townBar.show')) {
      if (el.closest('dialog[open]') && el.tagName !== 'DIALOG') continue
      // disabled buttons are visible too
      if (el.hidden || el.closest('[hidden]') || getComputedStyle(el).visibility === 'hidden') continue
      const r = el.getBoundingClientRect()
      if (r.width && r.height) out.push([r.left, r.top, r.width, r.height, ...(el.id === 'toast' || el.closest('#episodeCard, .catchCard') ? [1] : [])])
    }
    return out
  },
  talkBox,
  windows: openWindow,
  camera(c) {
    field.couchCamera(c)
  },
  // For the host picture: this seat's latest state (at is when it arrived, comparable across pages)
  // and what only this page knows. world: this page shows the field in this frame (in the field,
  // not in a battle or the battle not covering it yet); the host draws only such seats.
  seatState() {
    if (!state || !ws) return null
    const shown = pictured()
    return { state: shown, me, code, at: stateAt, world: fieldWorld(), stage: shown?.scene?.trip?.stage || null, ...(shown === state ? field.drawInfo() : { act: '', focus: null, target: null, talk: null }) }
  },
  view: cam => acceptCamera(cam, fieldWorld()),
  // side: left or right, where this seat is; merged: both pages lie over the same picture, each with its
  // interface on its own half of it.
  half(at, merged) {
    const root = document.documentElement, side = merged ? at : ''
    const from = root.dataset.side !== at && merged && document.body.dataset.half ? places() : null
    root.dataset.side = at
    if (side) {
      if (document.body.dataset.half !== side) {
        document.body.dataset.half = side
        // after swapping halves the holes must follow at once, without waiting for the 250 ms cache
        // of hud()
        hudAt = 0
      }
    } else if (document.body.hasAttribute('data-half')) {
      delete document.body.dataset.half
    }
    if (from) slide(from)
  },
}
// The panels and keys go out on the old side and come up on the new one: gliding, those of the two
// players would meet in the middle.
const PANELS = '#fieldNav, #actionDock, #reel, #cutLine, #requestBar, #toast, #padHint, #walkHint'
function places() {
  return [...document.querySelectorAll(PANELS)].map(el => [el, el.getBoundingClientRect()]).filter(([, r]) => r.width)
}
export const crossing = (way, seen = 1) => [
  { translate: way + 'px 0', opacity: seen }, { translate: way + 'px 0', opacity: 0, offset: .45 },
  { translate: '0 0', opacity: 0, offset: .45 }, { translate: '0 0', opacity: seen }]
function slide(from) {
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return
  for (const [el, old] of from) {
    const now = el.getBoundingClientRect(), way = (old.left - now.left) / (now.width / el.offsetWidth || 1)
    if (way) el.animate(crossing(way, getComputedStyle(el).opacity), { duration: 420 })
  }
}
