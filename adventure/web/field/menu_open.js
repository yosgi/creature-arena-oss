// Tells the server whether this player has something open that covers the map: menu, bag, shop, clothes, the
// panel with the friend. A talk for both trainers waits until it is closed (server/field/both.py).
import { send, state } from './context.js'

const AGAIN = 3000 // ms: said again while it is open, since a new connection starts without it
let told = false, toldAt = 0
export function reportMenu(now = performance.now()) {
  const field = state?.scene?.kind === 'field' // a battle closes nothing on this page, but a menu under it is no menu
  // The page of a talk is in the same sheet as the menu.
  const open = field && ([...document.querySelectorAll('dialog[open]')].some(d => !d.querySelector('.storyDialogue')) || !!document.querySelector('#pause:not([hidden])'))
  if (open === told && !(open && now - toldAt > AGAIN)) return
  told = open
  toldAt = now
  send('here', ['menu', open])
}
