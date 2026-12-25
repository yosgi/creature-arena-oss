// The drawing loop.
import * as field from '../field.js'
import * as art from '../art.js'
import { couchSeat } from './page.js'
import { state, me } from './session.js'
import { hosted, updateHosted } from './host_view.js'
import { fieldWorld, pictured, engine } from './arena.js'
import { pollPad } from './controller.js'
import { animatePreview } from './lobby.js'
import { standingNow } from '../world.js'
import { createSeeThrough, inPixels } from '../field/see_through.js'

const letThrough = createSeeThrough([['#fieldNav', '#fieldNav > button, #fieldMoney, #quickBall'], ['#actionDock', '#actionDock button'], ['#wildFocus', '#wildFocus:not(:empty)'],
  ['#photoButton', '#photoButton']])

let lastDraw = 0, lastNow = 0
export function draw(now = 0) {
  if (!couchSeat) pollPad(now)
  const interval = now - lastNow
  lastNow = now
  // The field is drawn every frame (about 1 ms), so creatures and water stay smooth while standing;
  // only low quality drops to 30 fps.
  const low = field.fx.quality === 'low'
  const gap = state?.scene.kind === 'field' ? (low ? 30 : 0) : 30
  updateHosted(!!couchSeat && fieldWorld())
  if (state?.scene.kind === 'field' && !state.fight) field.resume(state, me)
  if (couchSeat || now - lastDraw >= gap || !now) {
    const began = performance.now()
    if (!hosted && (!state?.fight || (!engine.controlOnly && !engine.frame?.classList.contains('active')))) art.draw(pictured(), me)
    // fx gets the time spent drawing, not the interval between frames: at 60 Hz the interval is
    // 16.7 ms anyway, and a single stall (baking, GC) must not lower the quality for the whole
    // session. It drops when frames stay above 20 ms and rises again below 9 ms.
    if (!hosted && state?.scene.kind === 'field' && interval > 0 && interval < 250 && !document.hidden) field.fx.frame(performance.now() - began)
    if (state?.scene.kind === 'lobby' && !state.ready[me]) animatePreview(now)
    lastDraw = now
  }
  letThrough(state?.scene.kind === 'field' && !state.fight ? inPixels(standingNow(me), innerWidth) : [], now)
  requestAnimationFrame(draw)
}
