// What all parts of the field share: the functions given by the page, the latest state and this
// player's seat. Only field.js sets them.
import { tr } from '../i18n.js'
import { index } from '../world.js'

export const $ = id => document.getElementById(id)
export const clamp = (x, a, b) => Math.max(a, Math.min(b, x))
// What the page provides at mount: messages to the server, sound, toast, portraits, and evolve, which
// plays an evolution and resolves at its end.
export let send, beep, toast, hideToast=()=>{}, portrait, evolve=async()=>{}
export function bindPage(page) { ({send,beep,toast,hideToast=()=>{},portrait,evolve}=page) }
// The latest state from the server and this player's seat.
export let state, seat
export function setState(s,me) { state=s; seat=me }
export function title(z) {
  return index.zones[z] || index.rooms[z-index.zones.length] || tr('远方')
}
export const DIFFICULTY_LABEL={weak:tr('弱'),medium:tr('中'),strong:tr('强')}
export const tags={gym:tr('道馆'),gym_staff:tr('对手'),boss:tr('霸主'),elite:tr('精英'),legend:tr('传说'),clue:tr('调查'),story:tr('往事'),hook:tr('车站')}
export const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
