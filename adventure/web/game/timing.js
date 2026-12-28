// The timed press in a battle: a ring closes on your creature (scripts/view/timing_rings.gd draws
// it), and this page notes when its player pressed. The referee decides what the press was worth
// (scripts/battle/timed_press.gd); it gets the number of the prompt and the time on this screen.
// The button has no other use in battle: RB, E and P for the couch seats on a keyboard, G alone.
import { tr } from '../i18n.js'
import * as pad from '../pad.js'
import { couchSeat, couchHost, safeGet, remember } from './page.js'
import { state, me, send } from './session.js'
import { beep } from './sound.js'

const seconds = () => performance.now() / 1000
const RECENT = 5 // states that tell the time of the moment
let open = null // { prompt, at, moment } while a ring closes: at in the time of the battle, moment on this screen
const GONE = .38 // seconds after its window until the referee drops a prompt (LATENCY + STEP there)
let streak = 0

// Two faint ticks, evenly spaced, lead to the moment. They follow it when it moves.
const LEAD = [.4, .2]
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
      beep('timingLead', 0, 0, { pitch: couchSeat === 2 ? -5 : 0 })
    }, wait * 1000))
  }
}
function close() {
  open = null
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
    if (event.side !== frame.side || !event.type?.startsWith('timing_')) continue
    if (event.type === 'timing_result') {
      if (open?.prompt === event.prompt) close()
      const hit = event.grade === 'perfect' || event.grade === 'good'
      streak = hit ? streak + 1 : 0
      // A streak only sounds a little higher; it is worth nothing more.
      if (hit) beep(event.grade === 'perfect' ? 'timingPerfect' : 'timingGood', 0, 0, { pitch: Math.min(4, streak - 1) })
      if (hit && event.reward) gained(event.reward)
      continue
    }
    if (event.type === 'timing_closed') {
      if (open?.prompt === event.prompt) close()
      continue
    }
    if (event.type !== 'timing_open' && event.type !== 'timing_moved') continue
    if (event.type === 'timing_moved' && open?.prompt !== event.prompt) continue
    if (event.type === 'timing_open') ticked = 0
    open = { side: event.side, prompt: event.prompt, at: event.time + event.left, guesses: [], moment: 0, good: event.good || open?.good || .17 }
  }
  // An event can be much older than the state it came with (rooms/sending.py collects them), and several
  // frames can arrive at once: the state that came through fastest tells the time. Only the last few
  // count: when the referee stood still for a while, the hit comes later too. The arena does the same.
  if (!open) return
  open.guesses = [...open.guesses, seconds() + open.at - frame.state.elapsed].slice(-RECENT)
  open.moment = Math.min(...open.guesses)
  lead()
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
}
// The button was pressed. Returns what the arena needs to stop the ring at once ({side, prompt,
// off}), or null when there was nothing to answer. What the press was worth comes from the referee.
export function press(kind = device()) {
  if (!open) return null
  const off = seconds() - open.moment, { prompt, side } = open
  // The word that took this prompt back got lost: nothing to answer any more.
  if (off > open.good + GONE) return close(), null
  const told = Math.round((off - habit(kind).shift) * 1000) / 1000
  send('timing', { prompt, off: told })
  beep('timingPress', 0, 0)
  learn(kind, off)
  close()
  return { side, prompt, off: told }
}

// The bar or ball that grew lights up for a moment.
function gained(reward) {
  for (const el of document.querySelectorAll(reward === 'ultimate' ? '.shared-charge-track' : '.shared-energy')) {
    el.classList.remove('gained')
    void el.offsetWidth
    el.classList.add('gained')
  }
}

const label = () => pad.fingers() ? tr('点这里') : pad.battleKey('RB')
// For the arena: whose prompts this screen shows, with their buttons and the direction of their
// hands. In couch play both players look at one picture, and each page knows its own button.
export function keys(trainers) {
  const own = label()
  if (!couchSeat) {
    const mine = Object.entries(trainers || {}).find(([, t]) => t.player === me)
    const beside = document.body.dataset.battle
    return mine ? { [mine[0]]: { key: own, tap: pad.fingers(), x: beside === 'side' ? 1 : .5, y: beside === 'side' ? .7 : 1 } } : {}
  }
  const host = couchHost(), known = host ? host.timingKeys ||= {} : {}
  known[couchSeat] = own
  return Object.fromEntries(Object.entries(trainers || {}).flatMap(([side, t]) => {
    if (t.player == null || state.solo && t.player !== me) return []
    const seat = t.player === me ? couchSeat : 3 - couchSeat
    return [[side, { seat, key: known[seat] || (own === 'RB' ? own : pad.COUCH_KEYS[seat].RB), x: (document.documentElement.dataset.side === 'right') === (seat === couchSeat) ? .9 : .1, y: 1 }]]
  }))
}

// The setting belongs to the player and is kept with the save.
export const MODES = { on: tr('开'), wide: tr('更宽松'), off: tr('关') }
export const mode = () => state?.players?.[me]?.timing || 'on'
export const setMode = value => send('timingMode', value)
