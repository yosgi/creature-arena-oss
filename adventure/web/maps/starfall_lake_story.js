// The people of Starfall Lake and the things of its story (server/stories/lake_folk.py, lake_stage.py):
// rods, bucket, lamp, the mooring posts with their knots, the net and the two men in black.
// Suicune, Ampharos and Lapras walk here too (lake_walks.py). The jumps of easter egg 5 are in starfall_lake_carp.js.
import { ears, oneScreen, playsHere, running } from '../world/ear.js'
import { placeScale } from '../world/place_size.js'
import { faceTo } from '../world/watcher.js'
import * as carp from './starfall_lake_carp.js'
const T = 24, px = v => v * T + 12
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const PEOPLE = new Set(['lake_bobber', 'lake_sinker', 'lake_sedge', 'lake_dipper'])
const FIGURES = new Set(['lake_first', 'lake_dragon', 'lake_net', 'lake_tied'])
export const owns = spot => PEOPLE.has(spot.id) || FIGURES.has(spot.id) || /^lake_knot\d$/.test(spot.id) || spot.id === 'lake_shore' && !!spot.cove

// The clock of the server, going on between two messages.
let mark = { now: null, t: 0 }
export function clock(lake, t) {
  if (mark.now !== lake.now) mark = { now: lake.now, t }
  return lake.now + clamp(t - mark.t, 0, 1)
}

// Where somebody is on a way of corners after so many seconds: [x, y, face, still walking].
const length = way => way.slice(1).reduce((sum, q, n) => sum + Math.hypot(q[0] - way[n][0], q[1] - way[n][1]), 0)
export function along(way, seconds, speed) {
  let left = Math.max(0, seconds) * speed
  for (let n = 1; n < way.length; n++) {
    const [a, b] = way[n - 1], [u, v] = way[n], far = Math.hypot(u - a, v - b)
    const face = (Math.round(Math.atan2(a - u, v - b) * 4 / Math.PI) + 8) % 8
    if (left < far) return [a + (u - a) * left / far, b + (v - b) * left / far, face, seconds > 0]
    left -= far
    if (n === way.length - 1) return [u, v, face, false]
  }
  return [...way[0], 0, false]
}

// Old Bobber fishes to the north and holds the rod out past his shoulder: from behind his body would hide it.
// Old Sinker fishes to the south, over the edge of the boards; his float lies on the open water before him.
function rod(art, x, y, north, t) {
  const [hand, tip, float] = north ? [[-6, -11], [-25, -38], [-27, -20]] : [[-6, -10], [-13, 7], [-13, 46]]
  const at = ([a, b]) => [x + a, y + b], [a, b] = at(float), sink = b + Math.sin(t * 1.3 + x) * 1.2
  art.line(...at(hand), ...at(tip), '#4a3222', 3)
  art.line(...at(hand), ...at(tip), '#b98a54', 1.5)
  art.line(...at(tip), a, sink, '#f2f6f8', .8)
  art.oval(a, sink, 3.4, 2.2, '#ffffff90')
  art.oval(a, sink - 1, 2.4, 2, north ? '#e0503c' : '#5a7a8a')
  art.rect(a - 1, sink - 4, 2, 2, '#fff6e2')
}
// Reeled in: the rod lies on the boards beside its bucket, the float wound up on it.
function laid(art, x, y, side, float) {
  const a = x + side * 9, b = x + side * 39
  art.line(a, y + 3, b, y - 1, '#4a3222', 3); art.line(a, y + 3, b, y - 1, '#b98a54', 1.5)
  art.line(a + side * 6, y + 1, a + side * 15, y, '#f2f6f8', 1); art.oval(a + side * 17, y, 2.4, 2, float)
}
function bucket(art, x, y, stars, t) {
  art.rect(x - 5, y - 9, 10, 9, '#6b5038')
  art.rect(x - 5, y - 7, 10, 1, '#a88458')
  art.oval(x, y - 9, 5, 1.8, stars ? '#26366c' : '#8fb4c4')
  if (stars) for (let k = 0; k < 3; k++) if (Math.sin(t * 2 + k * 2.1) > -.4) art.rect(x - 3 + k * 2.4, y - 10 + k % 2, 1, 1, '#ffe89a')
}
const DOING = {
  fish(art, s, x, y, t) { const north = s.id === 'lake_bobber'; rod(art, x, y, north, t); bucket(art, x + 13, y + 1, false, t) },
  dry(art, s, x, y, t) { const north = s.id === 'lake_bobber'; laid(art, x, y, north ? -1 : 1, north ? '#e0503c' : '#5a7a8a'); bucket(art, x + (north ? 13 : -13), y + 1, false, t) },
  watch(art, s, x, y, t) { bucket(art, x + 13, y + 1, false, t) },
  cut(art, s, x, y) { for (let k = 0; k < 4; k++) art.line(x + 12 + k * 2, y + 1, x + 9 + k * 3, y - 15 - k % 2 * 3, k % 2 ? '#b9a85a' : '#8f9a48', 1.4) },
  mat(art, s, x, y) { art.rect(x - 26, y - 3, 17, 5, '#a8904e'); for (let k = 0; k < 4; k++) art.rect(x - 26 + k * 4.4, y - 3, 1, 5, '#cdb878') },
  mend(art, s, x, y) { art.rect(x + 10, y - 3, 16, 4, '#8a6238'); art.rect(x + 10, y - 3, 16, 1, '#b98a54') },
  scoop(art, s, x, y, t) { bucket(art, x + 13, y + 1, true, t) },
  door(art, s, x, y, t) { if (s.id === 'lake_sedge') { art.rect(x + 11, y - 9, 6, 8, '#54402f'); art.rect(x + 12, y - 8, 4, 5, Math.sin(t * 5) > -.8 ? '#ffd98a' : '#ffc860') } },
}

function person(art, objects, s, t) {
  const x = s.px, y = s.py
  objects.push([y, () => {
    if (!s.moving) DOING[s.doing]?.(art, s, x, y, t)
    // Whoever dozes nods a little; whoever talks looks at the one before them.
    const nods = s.doing === 'doze' && s.heed == null ? Math.max(0, Math.sin(t * .9)) * 1.4 : 0
    art.hero(art.dressed(s.trainer, s.outfit), x, y + nods, s.moving ? s.face : s.heed ?? s.face, s.moving ? t * 8 : null, .95)
  }])
}

// The orange triangle on the corner of the net. Drawn here, for town.js does not run in the terrain worker.
function tag(art, x, y) {
  art.line(x, y - 3, x, y + 1, '#54402f', 1)
  for (let j = 0; j < 9; j++) art.rect(x - j * .62 - 1, y + j, j * 1.24 + 2, 1, j && j < 8 ? '#f08a24' : '#4a2a18')
}
// A fishing net thrown over her: fine slanting meshes that hang down from her head, a thick rope along the
// lower edge and corks on it.
function net(art, c, u, v, sag) {
  const top = v - 37 + sag, low = v - 1, hem = n => [u - 31 + n * 62 / 8, low + (n % 8 ? 4 : 0) - Math.abs(n - 4) * .8]
  const shape = () => {
    c.beginPath(); c.moveTo(...hem(0))
    c.bezierCurveTo(u - 17, v - 9, u - 17, top + 1, u - 2, top); c.bezierCurveTo(u + 13, top, u + 14, v - 13, ...hem(8))
    for (let n = 7; n >= 0; n--) { const [a, b] = hem(n), [p, q] = hem(n + 1); c.quadraticCurveTo((a + p) / 2, (b + q) / 2 + 4, a, b) }
  }
  c.save(); shape(); c.fillStyle = '#efe3c01c'; c.fill(); c.clip()
  for (const [color, wide] of [['#3d322880', 1.9], ['#f3e8c8', .9]]) {
    c.strokeStyle = color; c.lineWidth = wide; c.beginPath()
    // The meshes fall outwards from the head: narrow above, wide below.
    for (let n = -7; n <= 7; n++) for (const lean of [-1, 1]) {
      c.moveTo(u + n * 5.5 - lean * 8, top - 2); c.quadraticCurveTo(u + n * 7 + lean * 4, (top + low) / 2, u + n * 9.5 + lean * 21, low + 9)
    }
    c.stroke()
  }
  c.restore()
  c.save(); shape(); c.strokeStyle = '#4e3d2b'; c.lineWidth = 2.6; c.stroke(); c.strokeStyle = '#cdb27c'; c.lineWidth = 1.2; c.stroke(); c.restore()
  for (let n = 0; n <= 8; n++) { const [a, b] = hem(n); art.oval(a, b, 2.9, 2.3, '#4e2f1c'); art.oval(a, b - .4, 2.1, 1.6, '#d98a4a') }
}
// What is to be done now: a soft light on the knot and a small arrow above it.
function hint(art, x, y, now) {
  art.glow(x, y - 13, 17 + 3 * Math.sin(now * 3), '#ffe08a99')
  const v = y - 35 + Math.sin(now * 4) * 2.5
  for (const [grow, color] of [[1.5, '#3a2a18'], [0, '#ffe08a']]) for (let k = 0; k < 6; k++) art.rect(x - 6 + k - grow, v + k - grow, 12 - 2 * k + 2 * grow, 1 + 2 * grow, color)
}
function post(art, x, y, tied) {
  art.rect(x - 4, y - 21, 8, 24, '#4a3324')
  art.rect(x - 3, y - 21, 6, 22, '#9a7048')
  art.rect(x - 3, y - 21, 2, 22, '#b98a5c')
  if (tied) for (const v of [-15, -12]) { art.rect(x - 5, y + v, 10, 2, '#e6d3aa'); art.rect(x - 5, y + v + 1, 10, 1, '#a88f64') }
}

// The lake stirs before Suicune comes: rings that close and a light run ahead of it, along its way.
const AHEAD = 1.1 // seconds the rings are ahead of Suicune (STARTS in lake_stage.py)
function stirs(art, c, objects, lake, now) {
  const walk = lake.who?.suicune
  if (!walk) return
  const whole = length(walk.path)
  objects.push([-3, () => {
    c.save()
    for (let n = 0; n < 15; n++) {
      const [x, y] = along(walk.path, n / 14, whole), q = (now - walk.at + AHEAD - n / 14 * whole / walk.speed) / 1.7
      if (q <= 0 || q >= 1) continue
      c.globalAlpha = Math.sin(q * Math.PI)
      art.glow(x, y, 16 + n, '#9fd8f0')
      c.strokeStyle = '#dff4ff'; c.lineWidth = 1.5
      for (const k of [1, .55]) { c.beginPath(); c.ellipse(x, y, 25 * (1 - q) * k + 2, 11 * (1 - q) * k + 1, 0, 0, 7); c.stroke() }
      for (let k = 0; k < 3; k++) art.rect(x - 9 + k * 9, y - 5 - q * 22 - k % 2 * 5, 2, 3, '#e8f8ff')
    }
    c.restore()
  }])
}

// ---- The creatures of the story ----
// Where they are comes from their walks (server/stories/lake_walks.py) and the clock alone, so both halves of
// a shared picture show the same. Rings spread from the feet of whoever is on the water.
const KIND = { suicune: ['lake_first', 'boss'], ampharos: ['lake_dragon', 'story'] }
function ripples(c, x, y, now, moving) {
  c.save(); c.strokeStyle = '#e2f5ff'; c.lineWidth = 1.2
  for (let n = 0; n < (moving ? 3 : 2); n++) {
    const q = (now * (moving ? 1.3 : .45) + n / (moving ? 3 : 2)) % 1
    c.globalAlpha = .55 * (1 - q); c.beginPath(); c.ellipse(x, y + 1, 7 + q * 17, 2.5 + q * 7, 0, 0, 7); c.stroke()
  }
  c.restore()
}
const HOP = .45 // seconds of a start or a nudge
const hop = (now, from, high) => (from != null && now >= from && now < from + HOP ? Math.sin((now - from) / HOP * Math.PI) * high : 0)
function figure(E, name, walk, now) {
  const { art, c, objects, t } = E, id = 'wild_' + name, lake = E.trip.lake, s = lake.scene
  const [x, y, face, moving] = along(walk.path, now - walk.at, walk.speed), begun = now >= walk.at
  // Before its first step on a way it looks at them; afterwards as the server says, or at them again.
  // What it looks at when it has arrived in the middle of a scene; when that is over it turns to them.
  const at = begun && walk.face != null && s && s.kind !== 'come' ? walk.face : null
  // Lapras in the net looks from one post to the other while somebody looks at her.
  const tied = name === 'lapras' && lake.heed != null ? lake.knots?.map(n => (n ? 6 : 2)) || [] : []
  const looks = moving ? face : tied.length ? tied[Math.floor(Math.max(0, now - lake.heed) / 1.2) % tied.length] : at ?? faceTo(x, y)
  const picture = art.imgs[id + 'Idle'], scale = name === 'lapras' ? .9 : placeScale(...KIND[name], picture?.bounds)
  // On its island it stands on grass.
  const water = name !== 'ampharos' && !(x > 672 && x < 864 && y > 264 && y < 384), leaves = name === 'suicune' && s?.kind === 'part'
  let up = 0, down = 0, near = 0
  if (leaves) up = hop(now, s.flash, 7)
  if (name === 'ampharos') { up = hop(now, s?.flash != null ? s.flash - .25 : null, 6); near = hop(now, s?.touch, 1) }
  if (name === 'lapras') {
    // She lowers her back once she lies at the bank.
    const there = walk.at + length(walk.path) / walk.speed
    down = lake.low ? 4 : walk.path.length > 1 ? clamp((now - there - .25) / .7) * 4 : 0
  }
  // It steps out of the mist round its island, which only a very wide window shows.
  const clear = name === 'suicune' && !begun && s?.kind === 'come' ? 0 : name === 'suicune' && s?.kind === 'come' ? clamp((now - walk.at) / .7) : 1
  if (!clear) return
  // The lamp on its tail, and the pale light round Suicune: at night one sees who is coming.
  if (name === 'ampharos') E.shine?.push({ x, y: y - 14, r: 46, color: '#ffd98a' })
  if (name === 'suicune') E.shine?.push({ x, y: y - 14, r: 44 * clear, color: '#a8e2ff' })
  objects.push([-2, () => { if (water) { c.save(); c.globalAlpha = clear; ripples(c, x, y, now, moving); c.restore() } else art.oval(x, y, 9, 3, '#16233f40') }])
  objects.push([y, () => {
    c.save(); c.globalAlpha *= clear
    if (name === 'suicune') art.glow(x, y - 12, 34 + 2 * Math.sin(now * 2), '#a8e2ff55')
    const lean = near * (looks === 2 ? -4 : looks === 6 ? 4 : 0), bob = water && !moving ? Math.sin(t * 2 + x) * 1.2 : 0
    // What is under the water line of a creature that lies low is not to be seen.
    if (down) { c.beginPath(); c.rect(x - 60, y - 90, 120, 92); c.clip() }
    // Its usual idle picture stretches both arms: here it stands and listens, and only breathes.
    const calm = name === 'ampharos' && !moving
    if (calm) { c.translate(x, y); c.scale(1, 1 + Math.sin(t * 2.2) * .012); c.translate(-x, -y) }
    art.sprite(id, x + lean, y + bob - up + down, looks, moving ? 'Walk' : 'Idle', scale, calm ? 0 : undefined)
    c.restore()
  }])
}
// The lightning of Ampharos on the water between them.
function lightning(E, s, now) {
  const { art, c, objects } = E, age = now - s.flash
  if (age < 0 || age > .6) return
  const [x, y] = s.bolt
  E.shine?.push({ x, y: y - 40, r: 170 * Math.min(1, (.6 - age) / .4), color: '#fff3b0' })
  objects.push([y + 30, () => {
    c.save(); c.globalAlpha = Math.min(1, (.6 - age) / .4)
    art.glow(x, y - 8, 130, '#fff3b0aa'); art.glow(x, y, 46, '#ffffff')
    // Two strokes, the second one a little beside the first.
    const lean = age < .16 ? 0 : 5
    let [a, b] = [x + 18 + lean, y - 150]
    for (let n = 1; n <= 7; n++) {
      const u = x + (18 + lean) * (1 - n / 7) + (n < 7 ? (n % 2 ? -9 : 9) : 0), v = y - 150 + n * 150 / 7
      art.line(a, b, u, v, '#ffe46a', 5); art.line(a, b, u, v, '#fffdf0', 2.2); [a, b] = [u, v]
    }
    c.strokeStyle = '#fff6c4'; c.lineWidth = 2
    c.beginPath(); c.ellipse(x, y, 8 + age * 90, 3 + age * 36, 0, 0, 7); c.stroke()
    c.restore()
  }])
}
// Pictures these scenes need before anybody comes into sight.
export function forms(trip) {
  const out = [...carp.forms(trip)]
  if (trip?.lake) out.push('lapras', ...(trip.lake.water === 'dark' || trip.lake.who?.ampharos || trip.lake.who?.suicune ? ['suicune', 'ampharos'] : []))
  return out
}
function fence({ art, trip, objects, dark = 0 }) {
  const f = trip.lakeFolk, [u, v] = f.fence.map(px)
  objects.push([v, () => {
    for (const d of [-22, 0, 22]) { art.rect(u + d - 3, v - 15, 6, 17, '#5c4330'); art.rect(u + d - 2, v - 15, 4, 15, d < 0 ? '#6f93b8' : d ? '#c0675a' : '#a77c52') }
    for (const h of [-11, -5]) { art.rect(u - 25, v + h, 25, 2, '#7ea2c6'); art.rect(u, v + h, 25, 2, '#d17a6a') }
    art.line(u, v - 15, u, v - 26, '#5c4330', 2)
    art.rect(u - 5, v - 37, 10, 11, '#3f3328'); art.rect(u - 3, v - 35, 6, 7, dark > .15 ? '#ffe2a0' : '#d9cdb0'); art.rect(u - 3, v - 39, 6, 2, '#5c4330')
    if (dark > .15) art.glow(u, v - 31, 30, '#ffd98a')
  }])
  // One notch for each jump on the tall post between the brothers, the highest for the highest.
  if (f.leaps) objects.push([24 * 24 - 1, () => { for (let n = 0; n < f.leaps; n++) { art.rect(41 * 24 + 8, 24 * 24 - 13 - n * 7, 8, 2, '#3d2a1e'); art.rect(41 * 24 + 8, 24 * 24 - 11 - n * 7, 8, 1, '#ffe2a0') } }])
}

// During a scene on the water the picture moves up to it, for those who watch it: first the lake, then who comes.
const LIFT = { come: -58, part: -46, swim: -44 }
const looks = new Map()
export function camera(trip, me, u, v, t) {
  const s = trip?.lake?.scene, on = !!LIFT[s?.kind] && s.seats.includes(me)
  const g = looks.get(me) || { d: 0, t }, goal = on ? LIFT[s.kind] : 0, dt = clamp(t - g.t, 0, .1)
  g.d += (goal - g.d) * (1 - Math.exp(-dt * 2.4)); g.t = t
  if (Math.abs(g.d) < .3 && !goal) g.d = 0
  looks.set(me, g)
  return [u, v + g.d, on]
}

// What is to be heard, once: [what, since when, sound, pitch, cell].
function cues(trip) {
  const lake = trip.lake, f = trip.lakeFolk, out = []
  const s = lake?.scene
  if (s?.kind === 'come') out.push(['stir', s.at + .3, 'rustle', -5, lake.cells.water], ['stands', s.till - .7, 'heal', -7, lake.cells.water])
  // The lightning: a crack, and the thunder of it rolling over the water.
  if (s?.flash != null) out.push(['flash', s.flash, 'beamFire', 5, lake.cells.water], ['thunder', s.flash + .12, 'houseFall', -4, lake.cells.water])
  if (s?.touch != null) out.push(['touch', s.touch, 'talk', 4, lake.cells.water])
  if (s?.kind === 'swim') out.push(['swims', s.at + .2, 'swim', -3, lake.cells.net], ['back', s.till - 1.4, 'swim', -5, lake.cells.net])
  if (lake?.scene?.kind === 'loose') out.push(['clear', lake.scene.at + .2, 'heal', 3, lake.cells.net])
  lake?.ties?.forEach((tie, n) => tie?.at && out.push(['tie' + n, tie.at, 'rustle', 3, lake.cells.posts[n]]))
  if (f?.leap) out.push(...carp.cues(f.leap))
  return out
}
const heard = new Map()
export function sounds(state, me) {
  const trip = state.scene?.trip, couch = oneScreen(), out = []
  const goes = running('lake', state, me) && playsHere(state, me, couch), now = trip?.lake?.now ?? trip?.lakeFolk?.clock
  if (now == null) { heard.clear(); return out }
  const near = ears(state, me, couch)
  for (const [id, at, cue, pitch, spot] of cues(trip)) {
    if (now < at || heard.get(id) === at) continue
    heard.set(id, at)
    const far = Math.min(...near.map(p => Math.hypot(p.pos[0] - px(spot[0]), p.pos[1] - px(spot[1])))), volume = clamp(1.2 - far / 420)
    if (goes && now - at < 1.2 && volume > .03) out.push([cue, { pitch, volume }])
  }
  return out
}

// Everything of the story that is not a creature.
export function scene(E) {
  const { art, c, trip, t, objects } = E
  if (trip?.lakeFolk) { fence(E); carp.draw(E, clock({ now: trip.lakeFolk.clock }, t)) }
  for (const s of trip?.spots || []) if (PEOPLE.has(s.id)) person(art, objects, s, t)
  // In the easter egg the brothers are drawn by world/eggs.js; their rods and buckets stay where they are.
  for (const [id, a] of Object.entries(trip?.eggs?.scene?.cast || {})) if (id === 'lake_bobber' || id === 'lake_sinker') objects.push([a.at[1] - .5, () => DOING.fish(art, { id }, ...a.at, t)])
  const lake = trip?.lake
  if (!lake) return
  const { cells } = lake, now = clock(lake, t), s = lake.scene
  if (s?.kind === 'come') stirs(art, c, objects, lake, now)
  for (const [name, walk] of Object.entries(lake.who || {})) figure(E, name, walk, now)
  if (s?.flash != null) lightning(E, s, now)
  // The net lies over her until the second knot is undone, and sags a little after the first.
  // Never without her: while her picture still loads there is no empty net and no rope to it.
  const there = !!art.imgs?.wild_laprasIdle?.bounds
  if (lake.net && !lake.net.every(Boolean) && there) {
    const [u, v] = cells.net.map(px), sag = lake.net.some(Boolean) ? 3 : 0
    objects.push([v + 1, () => { net(art, c, u, v, sag); tag(art, u + 24, v - 9 + sag) }])
  }
  if (lake.net) lake.net.forEach((loose, n) => {
    const [x, y] = cells.posts[n].map(px), [u, v] = cells.net.map(px), tie = lake.ties?.[n]
    // A rope that is being untied goes slack before it falls.
    const slack = loose ? 1 : tie?.at ? clamp((now - tie.at) / 2.2) : 0
    objects.push([y, () => {
      post(art, x, y, !loose)
      if (lake.knots?.includes(n)) hint(art, x, y, now)
      if (slack >= 1 || !there) return
      const shake = slack ? 0 : Math.sin(now * 7) * Math.max(0, Math.sin(now * .8)) * 1.3
      const mid = [(x + u) / 2, (y + v) / 2 - 12 + slack * 14 + shake]
      art.line(x, y - 13, ...mid, '#8a7450', 2)
      art.line(...mid, u + Math.sign(x - u) * 20, v - 8, '#8a7450', 2)
    }])
  })
  else if (lake.heap) for (const at of cells.posts) { const [x, y] = at.map(px); objects.push([y, () => post(art, x, y, false)]) }
  if (lake.heap) {
    const x = px(24.5), y = px(35.6)
    objects.push([y - 8, () => {
      art.oval(x, y, 21, 6, '#7d6b4a'); art.oval(x, y - 2, 18, 5, '#c9b486')
      for (let k = -3; k <= 3; k++) { art.line(x + k * 5 - 4, y - 6, x + k * 5 + 4, y + 2, '#8d7850', 1); art.line(x + k * 5 + 4, y - 6, x + k * 5 - 4, y + 2, '#e6d8b0', 1) }
    }])
  }
  const walks = s?.kind === 'men' ? s : lake.off // they come, or walk off until nobody sees them
  if (walks || lake.men) cells.men.forEach((at, n) => {
    const [x, y, face, moving] = walks ? along(walks.paths[n], now - walks.at, walks === lake.off ? 74 : 52) : [...at.map(px), 2, false]
    objects.push([y, () => art.hero(14 + n, x, y, moving ? face : 2, moving ? t * 8 : null, .95)])
  })
}
