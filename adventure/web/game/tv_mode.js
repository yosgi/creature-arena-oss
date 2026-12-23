// TV mode: larger interface for a screen across the room, switched by URL, setting or device.
import { tr } from '../i18n.js'
import * as pad from '../pad.js'
import { couchSeat } from './page.js'

// TV mode: ?tv=1 forces it on, ?tv=0 off; then the remembered setting; otherwise on with a
// controller, a window >= 1600 px and a coarse or no pointer. Couch iframes follow the parent page,
// since each is only half as wide. A computer connected to a TV often reports a fine pointer; use
// ?tv=1 or the setting there.
function followTvMode() {
  const q = new URLSearchParams(location.search), root = document.documentElement
  const parentTv = () => { try { return window.parent !== window && parent.document.documentElement.classList.contains('tv') } catch { return false } }
  const padOn = () => [...pad.gamepads()].some(g => g && g.connected)
  const pref = () => { try { return localStorage.getItem('prologue.tv') } catch { return null } }
  const want = () => q.get('tv') === '1' || parentTv() ||
    (q.get('tv') !== '0' && window.parent === window && (pref() === 'on' || (pref() !== 'off' && innerWidth >= 1600 &&
     matchMedia('(pointer: coarse), (pointer: none)').matches && padOn())))
  const apply = () => root.classList.toggle('tv', want())
  apply()
  window.prologueTv = apply
  for (const e of ['gamepadconnected', 'gamepaddisconnected', 'resize', 'storage']) addEventListener(e, apply)
  if (window.parent !== window) setInterval(apply, 2000)
}
followTvMode()
// The setting concerns the whole screen, so both couch seats share one key.
const tvKey = couchSeat ? 'couch.prologue.tv' : 'prologue.tv'
export const TV_LABEL = { auto: tr('自动'), on: tr('开'), off: tr('关') }
export function tvPref() {
  try { return TV_LABEL[localStorage.getItem(tvKey)] ? localStorage.getItem(tvKey) : 'auto' } catch { return 'auto' }
}
export function setTv(mode) {
  try { localStorage.setItem(tvKey, mode) } catch {}
  window.prologueTv?.()
  try { if (couchSeat) parent.prologueTv?.() } catch {}
}
