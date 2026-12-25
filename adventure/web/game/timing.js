// The timed press in a battle: a ring closes on your creature (scripts/view/timing_rings.gd draws
// it), and this page notes when its player pressed. The referee decides what the press was worth
// (scripts/battle/timed_press.gd); it gets the number of the prompt and the time on this screen.
// The button has no other use in battle: RB, E and P for the couch seats on a keyboard, G alone.
import { tr } from '../i18n.js'
import * as pad from '../pad.js'
import { couchSeat, couchHost } from './page.js'
import { state, me, send } from './session.js'
import { beep } from './sound.js'

const seconds = () => performance.now() / 1000
let open = null // { prompt, at, moment } while a ring closes: at in the time of the battle, moment on this screen
let streak = 0

// Take the prompts of this seat from a frame, and play the results.
export function read(frame) {
  for (const event of frame.events || []) {
    if (event.side !== frame.side || !event.type?.startsWith('timing_')) continue
    if (event.type === 'timing_result') {
      if (open?.prompt === event.prompt) open = null
      const hit = event.grade === 'perfect' || event.grade === 'good'
      streak = hit ? streak + 1 : 0
      // A streak only sounds a little higher; it is worth nothing more.
      if (hit) beep(event.grade === 'perfect' ? 'timingPerfect' : 'timingGood', 0, 0, { pitch: Math.min(4, streak - 1) })
      else beep('timingMiss', 0, 0)
      if (hit && event.reward) gained(event.reward)
      continue
    }
    if (event.type === 'timing_closed') {
      if (open?.prompt === event.prompt) open = null
      continue
    }
    if (event.type === 'timing_moved' && open?.prompt !== event.prompt) continue
    open = { prompt: event.prompt, at: event.time + event.left, moment: Infinity }
  }
  // An event can be much older than the state it came with (rooms/sending.py collects them), and several
  // frames can arrive at once: the state that came through fastest tells the time. The arena does the same.
  if (open) open.moment = Math.min(open.moment, seconds() + open.at - frame.state.elapsed)
}
export function forget() {
  open = null
  streak = 0
}
// The button was pressed. True when it answered a prompt.
export function press() {
  if (!open) return false
  send('timing', { prompt: open.prompt, off: Math.round((seconds() - open.moment) * 1000) / 1000 })
  open = null
  return true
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
    return mine ? { [mine[0]]: { key: own, x: beside === 'side' ? 1 : .5, y: beside === 'side' ? .7 : 1 } } : {}
  }
  const host = couchHost(), known = host ? host.timingKeys ||= {} : {}
  known[couchSeat] = own
  return Object.fromEntries(Object.entries(trainers || {}).flatMap(([side, t]) => {
    if (t.player == null || state.solo && t.player !== me) return []
    const seat = t.player === me ? couchSeat : 3 - couchSeat
    return [[side, { key: known[seat] || (own === 'RB' ? own : pad.COUCH_KEYS[seat].RB), x: (document.documentElement.dataset.side === 'right') === (seat === couchSeat) ? .9 : .1, y: 1 }]]
  }))
}

// The setting belongs to the player and is kept with the save.
export const MODES = { on: tr('开'), wide: tr('更宽松'), off: tr('关') }
export const mode = () => state?.players?.[me]?.timing || 'on'
export const setMode = value => send('timingMode', value)
