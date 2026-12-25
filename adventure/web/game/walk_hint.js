// Couch play: the first time a seat can walk, its walking keys stand on its own side of the screen until
// it has taken a few steps. Once in every room, also after a reload.
import { tr } from '../i18n.js'
import * as field from '../field.js'
import * as ceremony from '../ceremony.js'
import { couchSeat, pause, remember, safeGet, ui } from './page.js'
import { code, me, state } from './session.js'
import { inTheDark } from './walking.js'

export const ENOUGH = 72 // pixels walked: three cells
const JUMP = 40 // further in one step is a door, not walking
const KEYS = [['W', 'A', 'S', 'D'], ['↑', '←', '↓', '→']]
// What is left to walk after a step from a to b ([x, y, region], or null while it cannot walk).
export function afterStep(left, a, b) {
  const step = a && b && a[2] === b[2] ? Math.hypot(b[0] - a[0], b[1] - a[1]) : 0
  return step < JUMP ? Math.max(0, left - step) : left
}
let bar = null, shown = '', room = '', left = 0, at = null

const free = () => state?.scene.kind === 'field' && !state.fight && pause.hidden && !ui.querySelector('dialog[open]')
  && !inTheDark() && !field.storyActive() && !field.rewardOpen() && !ceremony.active() && !state.players[me].ride
const words = pad => tr('{keys} 走动', { keys: pad ? '<b>' + tr('左摇杆') + '</b>' : KEYS[couchSeat - 1].map(k => '<kbd>' + k + '</kbd>').join('') })

// Every frame, whatever is on the screen.
export function walkHint() {
  if (!couchSeat || !state) return show('')
  if (room !== code) {
    room = code
    left = safeGet('walked.' + code) ? 0 : ENOUGH
    at = null
  }
  if (!left) return show('')
  const on = free(), p = state.players[me]
  const now = on ? [...p.pos, p.region] : null
  left = afterStep(left, at, now)
  if (!left) remember('walked.' + code, '1')
  at = now
  show(on && left ? words(document.documentElement.hasAttribute('data-gamepad')) : '')
  if (shown) keepClear()
}
// The middle of the bar, moved towards the middle of the screen as far as the dock [left, right] needs.
export function clearOf(dock, width, middle, screen, gap = 10) {
  if (dock[1] <= dock[0]) return middle
  return dock[0] + dock[1] < screen ? Math.max(middle, dock[1] + gap + width / 2) : Math.min(middle, dock[0] - gap - width / 2)
}
// Long words on the large button, and a large interface.
let placed = ''
function keepClear() {
  const half = document.body.dataset.half, dock = document.getElementById('actionDock')?.getBoundingClientRect()
  if (!half || !dock) {
    if (placed) bar.style.left = placed = ''
    return
  }
  const at = Math.round(clearOf([dock.left, dock.right], bar.getBoundingClientRect().width, innerWidth * (half === 'left' ? .25 : .75), innerWidth))
  if (at !== placed) bar.style.left = (placed = at) + 'px'
}
function show(html) {
  if (html === shown) return
  shown = html
  if (!bar) {
    bar = document.createElement('div')
    bar.id = 'walkHint'
    document.body.append(bar)
  }
  if (html) bar.innerHTML = html
  bar.hidden = !html
}
