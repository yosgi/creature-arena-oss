// Rooms with a plan of their own. The server gives the plan and the furniture that blocks
// (server/world/rooms/<zone>.py); web/rooms/<zone>.js says how it looks:
//   wall, walls, floor, cap, inside, sill   the empty room, see shell.js
//   windows  [{ x, y, w, h, shape, view, bars, frame, cloth, reach, glow }] glass on a wall; the hour
//            and the weather show in it and its light falls on the floor (daylight.js)
//   skylights  [{ x, y, w, h, base, reach }] openings in the roof: only their light is seen
//   things   [{ kind, x, y, of, o, key, base, up, flat }] pieces of pieces.js, or a function (p, o)
//            that paints one. x, y is the middle of the front edge on the floor; people whose feet are
//            above y pass behind it. of: number of the furniture it shows, for the outline and for
//            what happens when it is used. base: another y for the order, up: how high it hangs,
//            flat: a rug. An `o` with functions needs a `key`.
//   decor    (p) => paint on the wall or the floor
//   lamps    [{ x, y, r, color, power, always, flicker, halo }] light after dark; always: also by day
//   moves    { of: [x0, y0, x1, y1] } where something stirs away from a piece when it is touched, so
//            that the text about it lies elsewhere
//   live     (E) => what moves, see alive.js
//   gym, head, second   for gyms: see shell.js and, for the other state of the floor, tide_gym.js
// Everything that stands still is painted once when the room is entered.
import { shellSteps, drain, paintFrame } from './shell.js'
import { Pix, piece } from './pieces.js'
import { skyNow, moment, paintPane, sunSteps, shadeSteps, SCALE } from './daylight.js'
import { curtains, dust, wetGlass, at } from './alive.js'
import { photoBench, ROOMS as TIDE_TOWN } from './tide_town.js'
import { ROOMS as RANCH } from './ranch.js'
import { ROOMS as WINDMILL_MEADOW } from './windmill_meadow.js'
import { ROOMS as FOG_WOODS } from './fog_woods.js'
import { ROOMS as SHIPWRECK_BAY } from './shipwreck_bay.js'
import { ROOMS as STARFALL_LAKE } from './starfall_lake.js'
import { ROOMS as NORTH_WIND } from './north_wind.js'
import { ROOMS as MAPLE_BRIDGE } from './maple_bridge.js'
import { ROOM as WIND } from './ranch_gym.js'
import { ROOM as TIDE } from './tide_gym.js'

export const ROOMS = { ...TIDE_TOWN, ...RANCH, ...WINDMILL_MEADOW, ...FOG_WOODS, ...SHIPWRECK_BAY, ...STARFALL_LAKE, ...NORTH_WIND, ...MAPLE_BRIDGE, 'room.wind_gym': WIND, 'room.tide_gym': TIDE }
export const ours = id => !!ROOMS[id]
// The plan of a room: of its own, or for a gym the rows of the map with their letters.
const rowsOf = (id, map) => map.room?.plan || (ROOMS[id]?.gym ? map.rows : null)
// The part of a map that `ahead` needs.
export const planOf = (id, map) => rowsOf(id, map) && { room: map.room, rows: map.rows }
const lower = (list, head) => head ? list.map(q => ({ ...q, y: q.y + head, ...q.base == null ? {} : { base: q.base + head } })) : list
const SMALL = 44  // things lower than this never turn pale
const ready = new Map(), pictures = new Map()

const canvasOf = p => { const canvas = document.createElement('canvas'); canvas.width = p.w; canvas.height = p.h; canvas.getContext('2d').putImageData(new ImageData(p.data, p.w, p.h), 0, 0); return { canvas, ax: p.ax || 0, ay: p.ay || 0, w: p.w, h: p.h } }
// Pictures by key. When there are too many, the one that was not drawn for longest goes.
const MANY = 420
let drawn = 0
function keep(key, picture) {
  if (pictures.size >= MANY) { let old = null, least = Infinity; for (const [k, q] of pictures) if (q.drawn < least) { old = k; least = q.drawn } pictures.delete(old) }
  picture.drawn = ++drawn
  pictures.set(key, picture)
}
export function image(key, make) {
  if (!pictures.has(key)) keep(key, canvasOf(make()))
  const q = pictures.get(key)
  q.drawn = ++drawn
  return q
}
// The moving parts of a room (gym_play.js: parts), painted a few milliseconds per frame once the room
// is ready: first those that somebody would see now, then the rest. Until its picture is there a part
// is shown in another position, or not at all.
const movers = new Map(), missed = new Map()
export const moving = (id, list) => movers.set(id, list)
export function part(q, k) {
  if (pictures.has(q.at[k][0])) return image(q.at[k][0])
  missed.set(q.at[k][0], [q, q.at[k]])
  for (let n = 1; n <= q.at.length / 2; n++) for (const j of [k - n, k + n]) { const key = q.at[(j + q.at.length) % q.at.length][0]; if (pictures.has(key)) return image(key) }
  return null
}
function* wanted(id) {
  for (const q of movers.get(id)) for (const at of q.at) {
    while (missed.size) { const [key, now] = missed.entries().next().value; missed.delete(key); yield now }
    yield [q, at]
  }
}
function* partSteps(id) {
  for (const [q, [key, a]] of wanted(id)) {
    if (pictures.has(key)) continue
    const p = new Pix(...q.size), steps = q.paint(p, a)
    if (steps?.next) yield* steps
    keep(key, canvasOf(p))
    yield
  }
}
// The empty room with everything flat, as one Pix; the rest of what a room needs beside it.
export const paintRoom = (id, rows) => drain(roomSteps(id, rows))
function* roomSteps(id, rows) {
  const spec = ROOMS[id], plan = yield* shellSteps(rows, spec), { p } = plan
  const frames = () => { for (const w of spec.windows || []) paintFrame(p, w) }
  if (!spec.gym) frames()
  yield
  const more = spec.decor?.(p, plan, rows)
  if (more?.next) yield* more  // a large room paints its decor in steps
  if (spec.gym) frames()       // the wall of a gym is a painting of its own
  let second = null
  if (spec.second) { second = new Pix(p.w, p.h, 0, p.ay); yield* spec.second(second, rows) }
  // A lamp on a cable hangs from the ceiling above it, wherever that is; in a plan without a wall there it
  // still gets a short one.
  const ceiling = x => { let y = 0; while (y < plan.H && !plan.top[y * plan.W + x]) y++; return y - plan.head }
  const cable = q => { const long = Math.max(3, q.y - q.up - 12 - ceiling(q.x) + 3); return { cable: long, size: [40, long + 26, 20, long + 16] } }
  const things = []
  for (const q of typeof spec.things === 'function' ? spec.things(rows) : spec.things || []) { yield; things.push({ ...q, picture: piece(q.kind, q.kind === 'hanging' ? { ...q.o, ...cable(q) } : q.o) }) }
  for (const q of things) if (q.flat) lay(p, q.picture, q.x, q.y)
  return { plan, p, second, things: things.filter(q => !q.flat) }
}
function lay(p, from, x, y) {
  for (let j = 0; j < from.h; j++) for (let i = 0; i < from.w; i++) { const o = (j * from.w + i) * 4, a = from.data[o + 3]; if (a > 200) p.set(x + i - from.ax, y + j - from.ay, [from.data[o], from.data[o + 1], from.data[o + 2]]) }
}
// The rooms that are being painted ahead, by id: two trainers may walk to two doors.
const begun = new Map()
function stepsOf(id, rows) {
  if (!begun.has(id)) { if (begun.size > 2) begun.delete(begun.keys().next().value); begun.set(id, prepareSteps(id, rows)) }
  return begun.get(id)
}
function* prepareSteps(id, rows) {
  const { plan, p, second, things } = yield* roomSteps(id, rows), list = []
  delete plan.p
  yield
  const empty = canvasOf(p), other = second && canvasOf(second)
  for (const [n, q] of things.entries()) { if (n % 4 === 3) yield; list.push({ ...q, picture: canvasOf(q.picture), tall: height(q.picture) }) }
  if (ready.size > 3) ready.delete(ready.keys().next().value)
  ready.set(id, { rows, plan, empty, second: other, things: list, panes: null, step: null, parts: movers.has(id) ? partSteps(id) : null })
}
const done = (id, rows) => ready.get(id)?.rows.join() === rows.join()
// A few milliseconds of work for a room that is near. Call it every frame; at the door the room and
// its light are ready, or at least half done.
export function ahead(id, map, { minutes = 720, wet = 0, snow = false } = {}, budget = 3) {
  const until = performance.now() + budget, rows = rowsOf(id, map)
  if (!ROOMS[id] || !rows) return
  while (!done(id, rows)) { if (stepsOf(id, rows).next().done) begun.delete(id); if (performance.now() > until) return }
  const R = ready.get(id)
  while (!lit(R)) { light(id, minutes, wet, snow, true); if (performance.now() > until) return }
  finish(R, until)
}
function finish(R, until) { while (R.parts) { if (R.parts.next().done) R.parts = null; if (performance.now() > until) return } }
const lit = R => !!R.panes && !R.work
// Whether the room and its light are ready: then it is shown. What moves in it follows (part).
export const painted = (id, map) => done(id, rowsOf(id, map)) && lit(ready.get(id))
let nothing = null
// Called when the region is drawn for the first time. Returns the picture of the room, or null.
export function prepare(id, map) {
  const rows = rowsOf(id, map)
  if (!ROOMS[id] || !rows) return null
  if (!done(id, rows)) { drain(stepsOf(id, rows)); begun.delete(id) }
  // What reaches above the map is drawn by the gym itself, with the state of its floor (floors).
  return ROOMS[id].gym ? nothing ||= document.createElement('canvas') : ready.get(id).empty.canvas
}
// How far a piece rises over its front edge.
function height(p) { let n = 3; while (n < p.data.length && p.data[n] < 200) n += 4; return p.ay - Math.floor(n / 4 / p.w) }
// The light outside at this moment, as daylight.js has it; undefined before the first picture.
export const skyOf = id => ready.get(id)?.S
// The room without its furniture, and the other state of its floor, for the picture below everybody.
export const floors = id => { const R = ready.get(id); return R && { empty: R.empty, second: R.second } }
// Pixels of wall above the plan of the map, which the camera may show too.
export const headOf = id => ROOMS[id]?.head || 0
// Outside the walls there is nothing to darken, so the sign beside the door stays readable.
function inside(dark, room) {
  const g = dark.canvas.getContext('2d')
  g.globalCompositeOperation = 'destination-in'; g.drawImage(room.canvas, 0, 0, dark.w, dark.h)
  return dark
}

// The light of this moment, painted in slices and shown when all of it is done; at the door all at once.
// slowly: one slice, for whoever counts the time.
function* lightSteps(R, spec, S) {
  const windows = lower(spec.windows || [], spec.head), panes = []
  for (const [n, w] of windows.entries()) { panes.push(canvasOf(paintPane(w, S, n + 1))); yield }
  const sun = yield* sunSteps(R.plan, [...windows, ...lower(spec.skylights || [], spec.head)], S), ground = canvasOf(sun.ground)
  yield
  const air = canvasOf(sun.air)
  yield
  const night = yield* shadeSteps(R.plan, lower(spec.lamps || [], spec.head), S, spec)
  yield
  Object.assign(R, { panes, ground, air, S, dark: night && { ...inside(canvasOf(night), R.empty), k: night.dark } })
}
function light(id, minutes, wet, snow, slowly) {
  const R = ready.get(id), step = moment(minutes, wet, snow), until = performance.now() + 2
  if (R.step !== step && !R.work) { R.step = step; R.work = lightSteps(R, ROOMS[id], skyNow(minutes, wet, snow)) }
  while (R.work) {
    if (R.work.next().done) R.work = null
    if (slowly || R.panes && performance.now() > until) break
  }
  return R
}
const thing = (c, q) => c.drawImage(q.picture.canvas, q.x - q.picture.ax, q.y - (q.up || 0) - q.picture.ay)

// Everything of the room that stands or moves, in line with the people. Call it after the picture of
// the room and before `objects` is sorted.
export function draw(art, c, objects, { id, map, scene, env, people, pets = [], others = [], t }) {
  if (!ready.has(id)) prepare(id, map)
  const spec = ROOMS[id], out = env.outside || env, R = light(id, scene.minutes ?? 720, out.wet || 0, !!out.snow), touched = new Map((scene.touched || []).map(q => [q[0], q]))
  // Parts dropped from the store since are painted again.
  if (!R.parts && missed.size && movers.has(id)) R.parts = partSteps(id)
  finish(R, performance.now() + 4)
  const used = R.used ||= new Map()
  for (const [k, [, count, age]] of touched) { const old = used.get(k); if (!old || old.count !== count) used.set(k, { count, from: t - age }) }
  const E = { c, t, minutes: scene.minutes ?? 720, S: R.S, flash: env.flash || 0, clear: !R.S.wet && scene.trip?.sky !== '薄雾', people, image, Pix, at: (picture, x, y) => at({ c }, picture, x, y), rect: art.rect, art, put: (y, fn) => objects.push([y, fn]), since: of => used.has(of) ? t - used.get(of).from : 999, count: of => used.get(of)?.count || 0 }
  R.E = E
  for (const [n, w] of (spec.windows || []).entries()) { c.drawImage(R.panes[n].canvas, w.x, w.y); wetGlass(E, w); if (w.cloth) curtains(E, w) }
  c.save(); c.globalCompositeOperation = 'screen'; c.drawImage(R.ground.canvas, 0, -headOf(id)); c.restore()
  for (const q of R.things) {
    const y = q.base ?? q.y, wide = Math.max(q.picture.w / 2 - 12, 9), behind = ([a, b]) => Math.abs(a - q.x) < wide && b < y - 6 && y - b < q.tall - 14
    objects.push([q.up && !q.o?.size ? y + 30 : y, () => {
      // Whoever stands behind something high can still be seen.
      const hidden = q.tall > SMALL && !q.up && (people.some(behind) || pets.some(behind))
      // A lamp in front of a face gives way too.
      const lamp = q.kind === 'hanging', dy = q.y - (q.up || 0), covers = lamp && [...people, ...others].some(([a, b]) => Math.abs(a - q.x) < 20 && dy > b - 50 && dy - 14 < b - 6)
      if (hidden || covers) c.globalAlpha = lamp ? .3 : .55
      thing(c, q)
      c.globalAlpha = 1
    }])
  }
  spec.live?.(E)
  for (const w of spec.windows || []) dust(E, w.x, w.y + w.h, w.w + 6, 74, -R.S.lean * 30)
  return true
}
// The lamps for lit_by.js, or null while they are off.
export function lampsNow(id) {
  const R = ready.get(id), dark = R?.dark?.k || 0
  return dark ? { lamps: ROOMS[id].lamps || [], dark, gain: 1.1 } : null
}
// Things of the story that stand in a room, painted like its furniture: name, options.
const PROPS = { photo_bench: photoBench }
export function prop(c, name, x, y, o = {}) {
  const q = image(name + JSON.stringify(o), () => piece(PROPS[name], { size: [44, 42, 22, 34], ...o }))
  c.drawImage(q.canvas, Math.round(x) - q.ax, Math.round(y) - q.ay)
}
// The night of the room with the lights that move in it: what trainers carry, what an egg brings.
let night = null
function nightWith(R, lights, up) {
  if (!lights.length) return R.dark.canvas
  night ||= document.createElement('canvas')
  const { w, h } = R.dark, g = night.getContext('2d')
  if (night.width !== w || night.height !== h) { night.width = w; night.height = h }
  g.globalCompositeOperation = 'copy'; g.globalAlpha = 1; g.drawImage(R.dark.canvas, 0, 0)
  g.globalCompositeOperation = 'source-atop'
  for (const q of lights) { const r = (q.r || 32) / SCALE; g.globalAlpha = .8 * (q.strength ?? .88); g.drawImage(softOf(q.color || '#fff1bb'), q.x / SCALE - r, (q.y + up) / SCALE - r, r * 2, r * 2) }
  return night
}
const soft = new Map()
function softOf(color) {
  if (soft.has(color)) return soft.get(color)
  const canvas = document.createElement('canvas'), g = canvas.getContext('2d'), n = 48
  canvas.width = canvas.height = n
  const q = g.createRadialGradient(n / 2, n / 2, 0, n / 2, n / 2, n / 2)
  g.fillStyle = color; g.fillRect(0, 0, n, n)
  q.addColorStop(0, '#000'); q.addColorStop(.5, '#0008'); q.addColorStop(1, '#0000')
  g.globalCompositeOperation = 'destination-in'; g.fillStyle = q; g.fillRect(0, 0, n, n)
  if (soft.size > 30) soft.clear()
  soft.set(color, canvas)
  return canvas
}
// Light over the finished picture, in place of fx.lighting. lights: [{ x, y, r, color, strength }]
// that are not part of the room.
export function lighting(c, id, lights = []) {
  const R = ready.get(id), spec = ROOMS[id], E = R.E, up = headOf(id)
  c.save()
  if (R.dark) { c.globalCompositeOperation = 'multiply'; c.imageSmoothingEnabled = false; c.drawImage(nightWith(R, lights, up), 0, 0, R.dark.w, R.dark.h, 0, -up, R.dark.w * SCALE, R.dark.h * SCALE) }
  c.globalCompositeOperation = 'screen'
  c.drawImage(R.air.canvas, 0, -up)
  for (const q of spec.lamps || []) {
    if (q.halo === false) continue  // at a wall: its halo would shine through
    const k = Math.max(q.always || 0, R.dark?.k || 0) * (q.power ?? 1) * (q.flicker ? .88 + .12 * Math.sin(E.t * 9 + q.x) * Math.sin(E.t * 5.3) : 1)
    if (k < .05) continue
    const glow = image('glow' + (q.color || ''), () => glowOf(q.color || [255, 206, 130])), r = q.r * .62
    c.globalAlpha = k * .5; c.drawImage(glow.canvas, q.x - r, q.y - r, r * 2, r * 2)
  }
  // Lightning comes in through the windows, and stays within the walls.
  if (E.flash && (spec.windows?.length || spec.skylights?.length)) { R.white ||= whiteOf(R.empty); c.globalAlpha = .16 * E.flash; c.drawImage(R.white, 0, -up) }
  c.restore()
}
function whiteOf(room) {
  const canvas = document.createElement('canvas'), g = canvas.getContext('2d')
  canvas.width = room.w; canvas.height = room.h
  g.drawImage(room.canvas, 0, 0); g.globalCompositeOperation = 'source-in'; g.fillStyle = '#cfdcff'; g.fillRect(0, 0, room.w, room.h)
  return canvas
}
function glowOf(color) {
  const n = 48, data = new Uint8ClampedArray(n * n * 4)
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) { const d = Math.hypot(x - n / 2 + .5, y - n / 2 + .5) / (n / 2), k = Math.max(0, 1 - d), o = (y * n + x) * 4; data.set(color, o); data[o + 3] = Math.round(k * k * 6) / 6 * 200 }
  return { w: n, h: n, data }
}
// A piece without its shadow.
function solid(from) {
  const { w, h, ax, ay } = from, { data } = from.canvas.getContext('2d').getImageData(0, 0, w, h)
  for (let n = 3; n < data.length; n += 4) if (data[n] < 200) data[n] = 0
  return canvasOf({ w, h, ax, ay, data })
}
// What a text about a piece of furniture must not cover, as [x0, y0, x1, y1]: the piece and, by the
// `moves` of its room, what stirs elsewhere when it is touched. TALK: seconds the piece
// stays free of that text.
export const TALK = 5
export function about(id, of) {
  const R = ready.get(id)
  if (!R) return []
  const known = R.about ||= new Map()
  if (!known.has(of)) { const own = shapeOf(id, of), more = ROOMS[id].moves?.[of]; known.set(of, [...own ? [own[0]] : [], ...more ? [more] : []]) }
  return known.get(of)
}
// The picture of a piece of furniture for its outline: [box, paint], or null when it has none.
export function shapeOf(id, of) {
  const all = ready.get(id)?.things.filter(q => q.of === of)
  if (!all?.length) return null
  const box = [1e9, 1e9, -1e9, -1e9]
  for (const q of all) q.solid ||= solid(q.picture)
  for (const q of all) { const x = q.x - q.picture.ax, y = q.y - (q.up || 0) - q.picture.ay; box[0] = Math.min(box[0], x); box[1] = Math.min(box[1], y); box[2] = Math.max(box[2], x + q.picture.w); box[3] = Math.max(box[3], y + q.picture.h) }
  return [box, g => { for (const q of all) thing(g, { ...q, picture: q.solid }) }]
}
