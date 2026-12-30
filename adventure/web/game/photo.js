// Pictures of this page: what the camera (photo/camera.js) needs to know about the game. In couch
// play the host page has the camera and asks both seats through couchApi.photo().
import { title } from '../field/context.js'
import * as ceremony from '../ceremony.js'
import { pageLayers, pageTalk } from '../photo/compose.js'
import { createCamera, PAD_KEY } from '../photo/camera.js'
import { couchSeat, $, pause } from './page.js'
import { ws, state, me } from './session.js'
import { beep } from './sound.js'

// From the opening of a battle to its result there are no pictures: no button, and no key takes one.
export const inBattle = () => !!state && (!!state.fight || ['wildFight', 'wildResult'].includes(state.scene.kind))
// Nor under the pause and evolution screens.
export const photoReady = () => !!(ws && state?.scene.kind === 'field' && !inBattle() && pause.hidden && !ceremony.active())
export function photoPage() {
  if (!photoReady()) return null
  const zone = state.players[me].region
  return { me, zone, place: title(zone), names: state.players.map(p => p?.name || '') }
}
function look() {
  const page = photoPage()
  if (!page) return null
  const w = innerWidth, h = innerHeight
  const talk = pageTalk(document, { x: 0, y: 0, w, h })
  return { w, h, ratio: devicePixelRatio, layers: pageLayers(document), talks: talk ? [talk] : [],
    split: false, place: page.place, names: page.names, at: Date.now() }
}
const camera = couchSeat ? null : createCamera({ parent: $('game'), ready: photoReady, covered: () => !!window.couchApi?.windows().length || !!document.querySelector('.talk-over'), look, sound: () => beep('shutter'), keys: () => document.documentElement.hasAttribute('data-gamepad') ? PAD_KEY : 'P' })
export const takePhoto = () => camera?.take()
export const refreshCamera = () => camera?.refresh()
