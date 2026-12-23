// What all parts of the field share: the functions given by the page, the latest state and this
// player's seat. Only field.js sets them.
import { index } from '../world.js'

export const $ = id => document.getElementById(id)
export const clamp = (x, a, b) => Math.max(a, Math.min(b, x))
// What the page provides at mount: messages to the server, sound, toast, portraits, and evolve, which
// plays an evolution and resolves at its end.
export let send, beep, toast, portrait, evolve=async()=>{}
export function bindPage(page) { ({send,beep,toast,portrait,evolve}=page) }
// The latest state from the server and this player's seat.
export let state, seat
export function setState(s,me) { state=s; seat=me }
export function title(z) {
  return index.zones[z] || index.rooms[z-index.zones.length] || '远方'
}
export const DIFFICULTY_LABEL={weak:'弱',medium:'中',strong:'强'}
export const tags={gym:'道馆',boss:'霸主',elite:'精英',legend:'传说',clue:'调查',story:'往事',hook:'车站'}
export const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
