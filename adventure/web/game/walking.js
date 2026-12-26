// Walking: held keys and the stick become direction messages, sent every 88 ms while moving.
// Keyboard, controller and touch all end here.
import * as field from '../field.js'
import { hushed, veiled } from '../fog_dream.js'
import { watchTouch } from '../pad.js'
import { couchHost, $, pause, ui } from './page.js'
import { state, me, send } from './session.js'

export let pressed = {}
let stick = null
export let stepAt = 0
let walking = false
// The server believes the stick is held although nobody walks: it has yet to hear that it was let go.
let waits = false
// Whether this player has arrived somewhere and does not see it yet: until then nothing they press
// acts. Held directions are remembered and go on when the picture opens.
// Also in the white of the misty woods and in the quiet after its endings, where whoever still reads may read on.
export const inTheDark = () => state?.scene.kind === 'field' && !state.fight && (field.arriving() || (veiled(state.scene.trip, me) || hushed(state.scene.trip)) && !field.storyActive())
export function bindStick() {
  const pad = $('stick')
  function drag(e) {
    const b = pad.getBoundingClientRect(),
      radius = b.width * 0.29
    const x = e.clientX - b.left - b.width / 2,
      y = e.clientY - b.top - b.height / 2,
      dist = Math.hypot(x, y)
    const r = Math.max(radius, dist)
    stick = dist < radius * 0.16 ? [0, 0] : [x / r, y / r]
    pad.firstChild.style.transform = 'translate(' + stick[0] * 31 + 'px,' + stick[1] * 31 + 'px)'
  }
  pad.onpointerdown = (e) => {
    if (state.ready[me] || !e.isPrimary) return
    pad.setPointerCapture(e.pointerId)
    drag(e)
    steer()
  }
  pad.onpointermove = (e) => {
    if (pad.hasPointerCapture(e.pointerId)) drag(e)
  }
  pad.onlostpointercapture = () => {
    stick = null
    pad.firstChild.style.transform = ''
    steer()
  }
}
// The on-screen stick is only for people who use touch; computers hide it (data-touch in
// field_hud.css).
watchTouch()
$('world').onpointerdown = (e) => {
  if (field.storyActive() || inTheDark()) return
  if ($('throwBall') && pause.hidden) return field.tap(e)
}
export function steer() {
  if (field.storyActive() || ui.querySelector('dialog[open]') || !$('stick') || !pause.hidden || state.ready[me]) return
  const down = (a, b) => Number(!!(pressed[a] || pressed[b]))
  let [dx, dy] = stick || [
    down('d', 'arrowright') - down('a', 'arrowleft'),
    down('s', 'arrowdown') - down('w', 'arrowup'),
  ]
  // Some minigames take every push of a direction as one key press instead (town_games.js).
  const dark = inTheDark(), held = dark && !!(dx || dy)
  if (dark || field.townSteer(dx, dy)) dx = dy = 0
  if (dx || dy || walking || (waits && !held)) {
    // The third number: still held, only the picture is not there yet (feel_stick in walking.py).
    send('axis', held ? [0, 0, 1] : [dx, dy])
    walking = !!(dx || dy)
    waits = held
  }
}
// Forgets held keys and stick without sending a stop.
export function releaseKeys() {
  pressed = {}
  stick = null
}
export function setStick(next) {
  stick = next
}
// A new screen was drawn: the touch stick is replaced and must be pressed again. walkOn: the player
// is still in the field, so held keys keep walking and the next tick sends the stop if none is held.
export function resetSteps(walkOn) {
  if (!walkOn) {
    pressed = {}
    waits ||= walking
    walking = false
  }
  stick = null
  stepAt = Date.now()
}
window.onblur = () => {
  if (couchHost()) return couchHost().blur()
  releaseKeys()
  if ($('stick')) $('stick').firstChild.style.transform = ''
  steer()
}
setInterval(steer, 88)
