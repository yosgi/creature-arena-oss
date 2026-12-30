// Cards played at the right moment. The referee says which card would answer the attack that is coming
// (scripts/battle/timed_press.gd); the hand lights it (shared-hand.js) and the arena darkens around the
// foe and the partner (scripts/view/timed_cards.gd). This page tells the time of the moment on its own
// screen, and the card that is played takes along how far from it the player was. The referee decides
// what that was worth. There is no button of its own: it is the card's usual one.
import { tr } from '../i18n.js'
import * as pad from '../pad.js'
import { couchSeat, safeGet, remember } from './page.js'
import * as field from '../field.js'
import { state, me, send } from './session.js'
import { beep } from './sound.js'

const seconds = () => performance.now() / 1000
const RECENT = 5 // states that tell the time of the moment
let open = null // the lit card, { prompt, card, at, moment, … }: at in the time of the battle, moment on this screen
const GONE = .38 // seconds after its window until the referee drops a prompt (LATENCY + STEP there)
let streak = 0
let called = false // the hand asks for this player's ultimate, for a friend who waits

// Three rising notes lead to the moment. They follow it when it moves.
const LEAD = [.75, .4, .16]
let ticks = [], ticked = 0
function hush() {
  ticks.forEach(clearTimeout)
  ticks = []
}
function lead() {
  hush()
  for (let n = ticked; n < LEAD.length; n++) {
    const wait = open.moment - LEAD[n] - seconds()
    if (wait < 0) { ticked = n + 1; continue }
    ticks.push(setTimeout(() => {
      ticked = n + 1
      // In couch play each seat has its own pitch.
      beep('timingLead', 0, 0, { pitch: n * 5 + (couchSeat === 2 ? -5 : 0) })
    }, wait * 1000))
  }
}
// When the time for a press is over and none was made, the referee hears it: a creature that is about to fall waits for
// nothing else. A press that would count with the learned delay (habit) is still waited for.
let quiet = 0
const FRAME = .03 // a controller is read once a picture
const BEHIND = .08 // the last state is this much older than the battle at most, while the server keeps up (STEP there)
function pass() {
  clearTimeout(quiet)
  if (open.passed) return
  const { prompt } = open, late = Math.max(0, ...['touch', 'pad', 'keys'].map(kind => habit(kind).shift))
  quiet = setTimeout(() => {
    if (open?.prompt !== prompt) return
    // The server is held up, and by its clock the attack may still be on its way: the next state asks again. A field
    // that stands still for this very press (timing_held) has no later state.
    if (!open.held && !(open.told >= open.at + open.good - BEHIND)) return
    open.passed = true
    send('pass', { fight: fighting, prompt })
  }, Math.max(0, open.moment + open.good + late + FRAME - seconds()) * 1000)
}
function close() {
  open = null
  clearTimeout(quiet)
  ticked = 0
  hush()
}

// Screen, sound and controller answer a little late, on a television more so. That delay is the
// same every time, so the middle of the player's own last presses shows it, and later presses are
// judged without it. Kept on this device alone, for each seat and each kind of control. It grows
// slowly and within bounds; the referee believes a corrected press no more than any other.
const KEEP = 8, ENOUGH = 5, STEP = .01, EARLY = -.05, LATE = .12, STRAY = .35
const clamp = (v, low, high) => Math.max(low, Math.min(high, v))
const habits = {}
const device = () => pad.fingers() ? 'touch' : document.documentElement.hasAttribute('data-gamepad') ? 'pad' : 'keys'
function habit(kind) {
  if (habits[kind]) return habits[kind]
  let kept = null
  try { kept = JSON.parse(safeGet('timing.' + kind)) } catch {}
  const last = Array.isArray(kept?.last) ? kept.last.filter(Number.isFinite).slice(-KEEP) : []
  return (habits[kind] = { last, shift: Number.isFinite(kept?.shift) ? clamp(kept.shift, EARLY, LATE) : 0 })
}
function learn(kind, off) {
  if (Math.abs(off) > STRAY) return
  const own = habit(kind)
  own.last = [...own.last, Math.round(off * 1000) / 1000].slice(-KEEP)
  if (own.last.length >= ENOUGH) {
    const sorted = [...own.last].sort((a, b) => a - b), half = sorted.length >> 1
    const middle = sorted.length % 2 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2
    own.shift = Math.round((own.shift + clamp(clamp(middle, EARLY, LATE) - own.shift, -STEP, STEP)) * 1000) / 1000
  }
  remember('timing.' + kind, JSON.stringify(own))
}

// Take the prompts of this seat from a frame, and play the results.
export function read(frame) {
  for (const event of frame.events || []) {
    // Both partners were in time. In couch play one of the two pages is enough.
    if (event.type === 'timing_together' && event.sides?.includes(frame.side) && couchSeat !== 2) beep('timingBoth', 0, .12)
    if (event.type === 'tandem_started' && couchSeat !== 2) beep('timingBoth', 0, .12)
    if (event.side !== frame.side || !event.type?.startsWith('timing_')) continue
    if (event.type === 'timing_result') {
      if (open?.prompt === event.prompt) close()
      const hit = event.grade === 'perfect' || event.grade === 'good'
      streak = hit ? streak + 1 : 0
      // A streak only sounds a little higher; it is worth nothing more.
      if (hit) beep(event.grade === 'perfect' ? 'timingPerfect' : 'timingGood', 0, 0, { pitch: Math.min(4, streak - 1) })
      if (hit && event.reward) gained()
      continue
    }
    if (event.type === 'timing_closed') {
      if (open?.prompt === event.prompt) close()
      continue
    }
    if (event.type === 'timing_held') {
      if (open?.prompt === event.prompt && !open.held) { open.held = true; if (open.moment) pass() }
      continue
    }
    if (event.type === 'timing_moved') {
      if (open?.prompt !== event.prompt) continue
      Object.assign(open, { at: event.time + event.left, guesses: [], told: null })
    } else if (event.type === 'timing_open') {
      ticked = 0
      const foe = frame.state.units?.[event.foe]
      open = { side: event.side, prompt: event.prompt, card: event.card, kind: event.kind, ultimate: !!event.ultimate,
        foe: foe ? field.formName(foe.form) : '', first: !!event.first, good: event.good || .17, from: seconds(),
        at: event.time + event.left, guesses: [], told: null, moment: 0 }
    }
  }
  // A friend waits for this player's ultimate: heard when the hand says so, not while a lit card comes first.
  const { on, first, busy } = frame.controls?.tandem || {}, calls = !!on && first === 'friend' && !busy
  if (calls && !called) beep('timingGood')
  called = calls
  // An event can be much older than the state it came with (rooms/sending.py collects them), and several
  // frames can arrive at once: the state that came through fastest tells the time. Only the last few
  // count: when the referee stood still for a while, the hit comes later too. The arena does the same.
  // While a partner evolves the battle's clock stands still and says nothing new.
  if (!open || open.told === frame.state.elapsed) return
  open.told = frame.state.elapsed
  open.guesses = [...open.guesses, seconds() + open.at - frame.state.elapsed].slice(-RECENT)
  open.moment = Math.min(...open.guesses)
  lead()
  pass()
}
// Prompts are numbered anew in every battle, and the state between two battles may be lost on a slow line.
let fighting = null
export function battle(id) {
  if (fighting === id) return
  fighting = id
  forget()
}
export function forget() {
  close()
  streak = 0
  called = false
}
// The card that is lit now, for the hand: { prompt, card, foe, ultimate, first, from, moment, good }.
export function lit() {
  if (!open || seconds() > open.moment + open.good) return null
  return open
}
// A card of this kind is played. Returns what goes along with it when it answers the lit one:
// { claim: {prompt, off} for the referee, ring: {side, prompt} for the arena }, else null.
export function answer(card, kind = device()) {
  if (!open || open.card !== card) return null
  const off = seconds() - open.moment, { prompt, side } = open
  // The word that took this prompt back got lost: nothing to answer any more.
  if (off > open.good + GONE) return close(), null
  const told = Math.round((off - habit(kind).shift) * 1000) / 1000
  learn(kind, off)
  close()
  return { claim: { prompt, off: told }, ring: { side, prompt } }
}

// The ball that grew lights up for a moment.
function gained() {
  for (const el of document.querySelectorAll('.shared-energy')) {
    el.classList.remove('gained')
    void el.offsetWidth
    el.classList.add('gained')
  }
}

// For the arena: whose prompts this screen shows, and where the hand of each player lies. In couch
// play both players look at one picture.
export function keys(trainers) {
  if (!couchSeat) {
    const mine = Object.entries(trainers || {}).find(([, t]) => t.player === me)
    const beside = document.body.dataset.battle
    return mine ? { [mine[0]]: { x: beside === 'side' ? 1 : .5, y: beside === 'side' ? .7 : 1 } } : {}
  }
  return Object.fromEntries(Object.entries(trainers || {}).flatMap(([side, t]) => {
    if (t.player == null || state.solo && t.player !== me) return []
    const seat = t.player === me ? couchSeat : 3 - couchSeat
    return [[side, { seat, x: (document.documentElement.dataset.side === 'right') === (seat === couchSeat) ? 1 : 0, y: .75 }]]
  }))
}

// The setting belongs to the player and is kept with the save.
export const MODES = { on: tr('开'), wide: tr('更宽松'), off: tr('关') }
export const mode = () => state?.players?.[me]?.timing || 'on'
export const setMode = value => send('timingMode', value)
