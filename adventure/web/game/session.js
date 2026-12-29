// What this page knows about its room: the server's facts, the connection, the latest state and
// the message format. Other modules read these live bindings and write them only through
// updateSession; opening and closing the connection is connection.js.
import { couchSeat } from './page.js'

// Facts from info.json, read once at start.
export let partners
// Tries a direct connection within the local network; undefined without direct.js.
export let roomRoute
export let roomUrl = '', lanOrigin = ''
// Build id of this page's code (build in info.json).
export let clientBuild = ''
// Number of outdoor regions: lower runtime indices are outdoors, the others rooms (regions.py).
export let outdoorCount = 12
// Look and music ({family, variant}) of each outdoor region.
export let zoneLooks = [], zoneMusic = []
export let regionIds = []
export let trainerNames = []
export function setServerInfo(data, direct) {
  roomUrl = data.roomUrl || ''
  clientBuild = data.build || ''
  lanOrigin = data.lanOrigin || ''
  roomRoute = direct
  outdoorCount = data.field?.zones?.length ?? outdoorCount
  zoneLooks = data.field?.looks || []
  zoneMusic = zoneLooks.map(look => look.music)
  regionIds = data.field?.regionIds || []
  partners = data.partners
  trainerNames = data.field?.trainerNames || []
}
// The room this page is in. state is the latest snapshot, stateAt when it arrived (comparable
// across pages), me this player's seat, route the optional direct connection.
export let ws, route
export let code = '', me = 0, state = null, stateAt = 0
// mode: chosen on the title page (only solo changes the lobby); refused: why the room rejected 2P
// last time.
export let mode = '', refused = ''
export function updateSession(next) {
  if ('ws' in next) ws = next.ws
  if ('route' in next) route = next.route
  if ('code' in next) code = next.code
  if ('me' in next) me = next.me
  if ('state' in next) state = next.state
  if ('stateAt' in next) stateAt = next.stateAt
  if ('mode' in next) mode = next.mode
  if ('refused' in next) refused = next.refused
}
// What this player has entered in the lobby. edited: the name was typed, or came from a save.
export const draft = { look: 0, nick: '', edited: false }

export function wire(packet) {
  return JSON.stringify(packet).replace(/[^\x00-\x7F]/g,
    ch => '\\u' + ch.charCodeAt(0).toString(16).padStart(4, '0'))
}
// Runs before every message to the room (the arena warm-up counts it as activity).
let sending = () => {}
export function onSend(fn) {
  sending = fn
}
// Reading, menus and watching a battle send nothing; the server still has to know that somebody is there
// (server/field/together.py, wake).
let seenAt = 0
export function present() {
  if (performance.now() - seenAt < 9000 || !['field', 'wildFight'].includes(state?.scene.kind)) return
  seenAt = performance.now()
  send('here')
}
export function send(action, value) {
  if (!state || ws?.readyState !== WebSocket.OPEN) return
  sending()
  const command = { action, value, rev: state.rev }
  if (route) route.send(command)
  else ws.send(wire(command))
}
export function ok(val) {
  send('ok', val)
}
// Both couch seats fight in the same battle.
export function localSharedFight() {
  return !!(couchSeat && state?.fight && !state.solo && (state.scene.coop || state.scene.duel || state.scene.joining))
}
