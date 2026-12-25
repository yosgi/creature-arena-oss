// Pictures of this page: what the camera (photo/camera.js) needs to know about the game. In couch
// play the host page has the camera and asks both seats through couchApi.photo().
import { title } from '../field/context.js'
import * as ceremony from '../ceremony.js'
import { pageLayers, arenaLayer, pageTalk } from '../photo/compose.js'
import { createCamera, PAD_KEY } from '../photo/camera.js'
import { couchSeat, $, pause } from './page.js'
import { ws, state, me } from './session.js'
import { beep } from './sound.js'
import { engine } from './arena.js'

const KINDS = ['field', 'wildFight']
// Not under the pause and evolution screens, nor on the result card, which is all HTML.
export const photoReady = () => !!(ws && state && KINDS.includes(state.scene.kind) && pause.hidden && !ceremony.active())
export function photoPage() {
  if (!photoReady()) return null
  const zone = state.players[me].region
  return { me, zone, place: title(zone), names: state.players.map(p => p?.name || ''), arena: engine.frame }
}
function look() {
  const page = photoPage()
  if (!page) return null
  const w = innerWidth, h = innerHeight
  const arena = state.fight && arenaLayer(page.arena, page.arena)
  const talk = pageTalk(document, { x: 0, y: 0, w, h })
  return { w, h, ratio: devicePixelRatio, layers: [...pageLayers(document), arena].filter(Boolean), talks: talk ? [talk] : [],
    split: false, place: page.place, names: page.names, at: Date.now() }
}
const camera = couchSeat ? null : createCamera({ parent: $('game'), ready: photoReady, covered: () => !!window.couchApi?.windows().length || !!document.querySelector('.talk-over'), look, sound: () => beep('shutter'), keys: () => document.documentElement.hasAttribute('data-gamepad') ? PAD_KEY : 'P' })
export const takePhoto = () => camera?.take()
