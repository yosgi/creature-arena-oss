// Host renderer for couch play: one world canvas in couch.html behind both seat iframes, drawing
// both players' cameras in one animation frame. Seat pages keep the connection, state, menus, HUD,
// prompts and battles; the field is drawn here from each seat's own state, because the server culls
// it per seat. Region data, sprites, effect quality and canvas transforms belong to this page.
// field.js (interface) must not be imported. couch.js calls render every frame; with ?core=0 this
// module is not loaded.
import { localized } from './i18n.js'
import * as art from './art.js'
import * as world from './world.js'
import { sync as syncLine } from './fishing.js'
import * as skills from './skills.js'
import * as north from './north.js'
import { takenIn } from './world/labels.js'

let zones = 0, ready = false
export async function init() {
  world.startPainter()
  const data = await (await fetch(localized('./info.json'))).json()
  zones = data.field?.zones?.length ?? 0
  await art.init(data)
  ready = true
}
export const isReady = () => ready
const indoor = z => z >= zones
// Whether the two views can merge: both drawn by the host, same room code, different seats, in the same
// region, indoors or out.
export function mergeable(a, b) {
  if (!ready || !a?.world || !b?.world || a.code !== b.code || a.me === b.me || a.state.fight || b.state.fight) return false
  const z = a.state.players[a.me].region
  // When separated in Misty Pines each state masks the other player (region -1): stay split even
  // side by side.
  return z >= 0 && z === b.state.players[b.me].region &&
    a.state.players[b.me].region === z && b.state.players[a.me].region === z
}
// Small rooms are drawn once for both; in larger ones two cameras part as they do outdoors.
export const indoorShared = s => world.wholeRoom(s.state.players[s.me].region)
// Interpolated positions by seat, used for swapping sides in the merged view.
export const positions = () => world.couchPos
// Whether they stood too far apart for one picture in the last frame.
export const apart = () => world.partedHalves()

// Visual events forwarded by seat pages (world.forward). me is the seat, z that page's region.
// Times are restamped with this page's clock.
export const events = {
  arrival(me) { world.markArrival(me) },
  marker(me, z, m) { world.setMarker([m[0], m[1], performance.now() / 1000], me, z) },
  // Both seats report the same throw; keep one.
  effect(me, z, seat, event) {
    if (!world.effects.some(f => f.seat === seat && f.event[0] === event[0])) world.addEffect(seat, event, z)
  },
}

// Regions per seat: want is requested, entered is ready. A camera exists only in an entered region.
// Failures are retried after 1.8 s.
const want = new Map(), entered = new Map()
function track(me, z) {
  if (want.get(me) === z) return
  want.set(me, z)
  entered.delete(me)
  world.requestRegion(z, me)
  world.loadArea(z).then(data => {
    if (want.get(me) !== z) return
    world.enterRegion(z, data, me)
    entered.set(me, z)
  }).catch(() => setTimeout(() => { if (want.get(me) === z && !entered.has(me)) want.delete(me) }, 1800))
}
function release(me) {
  if (!want.has(me)) return
  want.delete(me)
  entered.delete(me)
  world.requestRegion(-1, me)
}
// A new state arrived: load sprites for wild creatures and partners (as session.js does, without
// the dex), and sync the fishing float's local clock.
const seen = new WeakSet()
function arrive(s, me) {
  if (seen.has(s)) return
  seen.add(s)
  const keys = new Set(s.scene.wild.map(m => m[1]))
  for (const p of s.players) if (p) keys.add(p.lead)
  for (const k of world.storyForms(s.scene.trip)) keys.add(k)
  if (s.scene.trip) for (const k of ['dragonite', 'beedrill', 'pikachu', 'machop']) keys.add(k)
  for (const k of north.forms(s.scene.trip)) keys.add(k)
  art.loadWild(keys).catch(() => {})
  const line = s.scene.lines?.[me]
  if (line) syncLine(line)
  // Chopping, smashing and pushing animate from start times recorded by update. The seat page
  // already plays the sounds, so stay silent here.
  skills.update(s.scene, () => {})
}

const board = document.getElementById('world')
let blank = true, lastAt = 0
// seats: per seat { ss, rect, cam } or null. ss is the seat's seatState(), rect defaults to the
// whole canvas, cam goes to world.drawView. keep: seats not drawn now whose region must stay
// loaded, such as those in battle; other undrawn seats release theirs. Returns { view, pos, z, taken, standing, open } per
// seat for the seat page: null when not drawn, view null while the region or this module is not
// ready.
export function render(seats, keep = []) {
  const now = performance.now(), interval = now - lastAt
  lastAt = now
  const list = []
  // A shared small room is drawn once, normally from 1P's state, and 2P uses the same camera. If
  // 1P's region is not ready while 2P is already inside, draw 2P's, so the screen does not go
  // black.
  const here = v => entered.get(v.ss.me) === v.ss.state.players[v.ss.me].region
  const pair = seats.find(v => v?.shared), first = pair && seats.find(v => v && !v.shared)
  const shown = pair && first && !here(first) && here(pair) ? pair : first
  for (const v of seats) {
    if (!v || !ready) continue
    const { state: s, me, at } = v.ss
    arrive(s, me)
    track(me, s.players[me].region)
    if (!pair || v === shown) list.push({ s, me, at, rect: v.rect, cam: v.cam })
  }
  for (const me of [...want.keys()]) if (!seats.some(v => v?.ss.me === me) && !keep.includes(me)) release(me)
  if (!ready || !list.length) {
    if (!blank) {
      const g = board.getContext('2d')
      g.save(); g.setTransform(1, 0, 0, 1, 0, 0); g.clearRect(0, 0, board.width, board.height); g.restore()
      blank = true
    }
    return seats.map(v => v && { view: null, pos: null, z: -1 })
  }
  blank = false
  const far = art.drawViews(list)
  // Quality adapts to the average time per camera: the thresholds assume one camera per page, so
  // two cameras must not lower it early. A story that shows more of the world for a while says nothing about it.
  if (interval > 0 && interval < 250 && !document.hidden && far === 1) world.fx.frame((performance.now() - now) / list.length)
  return seats.map(v => {
    if (!v) return null
    const me = v.ss.me, view = world.viewOf(pair ? shown.ss.me : me)
    const seat = pair ? shown.ss.me : me
    return { taken: takenIn(seat), standing: world.standingIn(seat), view: entered.has(me) ? view : null, pos: world.couchPos, z: entered.get(me) ?? -1, open: world.openTo(seat) }
  })
}
