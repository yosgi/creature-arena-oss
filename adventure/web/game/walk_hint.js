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
let bar = null, shown = '', room = '', left = 0, at = null, part = 0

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
  // In a part of a story somebody else's feet walk, or nobody's: said again to whoever has to, never to the other.
  const dream = state.scene.trip?.misty?.dream, may = !dream?.placed || dream.walks.includes(me)
  if (dream?.placed && may && part !== dream.at) { if (!part) left = ENOUGH; part = dream.at }
  if (!dream) part = 0
  if (!left || !may) { at = null; return show('') }
  const on = free(), p = state.players[me]
  const now = on ? [...p.pos, p.region] : null
  left = afterStep(left, at, now)
  if (!left) remember('walked.' + code, '1')
  at = now
  show(on && left ? words(document.documentElement.hasAttribute('data-gamepad')) : '')
  if (shown) keepClear()
}
// Where the bar stands: [its middle, how far above the lower edge]. Right above the large button of its
// player, at the edge of the screen: further in, it lay on the sign of the way out of a room.
export function aboveDock(dock, width, screen, gap = 10) {
  const left = dock.left + dock.right < screen.width
  return [Math.round(left ? dock.left + width / 2 : dock.right - width / 2), Math.round(screen.height - dock.top + gap)]
}
// With large text the buttons of the menu reach down to the bar: then it stands beside them, further in.
export function besideMenu([at, up], bar, menu, screen, gap = 10) {
  if (!menu || screen.height - up - bar.height >= menu.bottom || at + bar.width / 2 <= menu.left || at - bar.width / 2 >= menu.right) return [at, up]
  const left = menu.left + menu.right < screen.width
  return [Math.round(left ? menu.right + gap + bar.width / 2 : menu.left - gap - bar.width / 2), up]
}
let placed = ''
function keepClear() {
  const dock = document.getElementById('actionDock')?.getBoundingClientRect()
  if (!document.body.dataset.half || !dock?.width) {
    if (placed) bar.style.left = bar.style.bottom = placed = ''
    return
  }
  const box = bar.getBoundingClientRect(), screen = { width: innerWidth, height: innerHeight }
  const [at, up] = besideMenu(aboveDock(dock, box.width, screen), box, document.getElementById('fieldNav')?.getBoundingClientRect(), screen)
  if (at + ',' + up === placed) return
  placed = at + ',' + up
  bar.style.left = at + 'px'
  bar.style.bottom = up + 'px'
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
