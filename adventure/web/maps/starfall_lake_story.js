// The people of Starfall Lake and the things of its story (server/stories/lake_folk.py, lake_stage.py):
// rods, bucket, lamp, the mooring posts with their knots, the net and the two men in black.
// The creatures themselves are drawn by life.js, like everywhere else.
import { oneScreen, playsHere, running } from '../world/ear.js'
const T = 24, px = v => v * T + 12
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const PEOPLE = new Set(['lake_bobber', 'lake_sinker', 'lake_sedge', 'lake_dipper'])
export const owns = spot => PEOPLE.has(spot.id) || /^lake_knot\d$/.test(spot.id)

// The clock of the server, going on between two messages.
let mark = { now: null, t: 0 }
export function clock(lake, t) {
  if (mark.now !== lake.now) mark = { now: lake.now, t }
  return lake.now + clamp(t - mark.t, 0, 1)
}

// Where somebody is on a way of corners after so many seconds: [x, y, face, still walking].
export function along(way, seconds, speed) {
  let left = Math.max(0, seconds) * speed
  for (let n = 1; n < way.length; n++) {
    const [a, b] = way[n - 1], [u, v] = way[n], far = Math.hypot(u - a, v - b)
    const face = (Math.round(Math.atan2(a - u, v - b) * 4 / Math.PI) + 8) % 8
    if (left < far) return [a + (u - a) * left / far, b + (v - b) * left / far, face, true]
    left -= far
    if (n === way.length - 1) return [u, v, face, false]
  }
  return [...way[0], 0, false]
}

function rod(art, x, y, side, t, float) {
  // Held out to the side, past the shoulder: from behind the body would hide it.
  const up = side < 0, tip = [x + side * 25, y - (up ? 38 : 16)], a = x + side * 27, sink = y + (up ? -20 : 24) + Math.sin(t * 1.3 + x) * 1.2
  art.line(x + side * 6, y - 11, ...tip, '#4a3222', 3)
  art.line(x + side * 6, y - 11, ...tip, '#b98a54', 1.5)
  art.line(...tip, a, sink, '#f2f6f8', .8)
  art.oval(a, sink, 3.4, 2.2, '#ffffff90')
  art.oval(a, sink - 1, 2.4, 2, float)
  art.rect(a - 1, sink - 4, 2, 2, '#fff6e2')
}
function bucket(art, x, y, stars, t) {
  art.rect(x - 5, y - 9, 10, 9, '#6b5038')
  art.rect(x - 5, y - 7, 10, 1, '#a88458')
  art.oval(x, y - 9, 5, 1.8, stars ? '#26366c' : '#8fb4c4')
  if (stars) for (let k = 0; k < 3; k++) if (Math.sin(t * 2 + k * 2.1) > -.4) art.rect(x - 3 + k * 2.4, y - 10 + k % 2, 1, 1, '#ffe89a')
}
const DOING = {
  fish(art, s, x, y, t) { s.id === 'lake_bobber' ? rod(art, x, y, -1, t, '#e0503c') : rod(art, x, y, 1, t, '#5a7a8a'); bucket(art, x + (s.id === 'lake_bobber' ? 13 : -13), y + 1, false, t) },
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
function post(art, x, y, tied) {
  art.rect(x - 4, y - 21, 8, 24, '#4a3324')
  art.rect(x - 3, y - 21, 6, 22, '#9a7048')
  art.rect(x - 3, y - 21, 2, 22, '#b98a5c')
  if (tied) for (const v of [-15, -12]) { art.rect(x - 5, y + v, 10, 2, '#e6d3aa'); art.rect(x - 5, y + v + 1, 10, 1, '#a88f64') }
}

// The lake stirs before Suicune stands there: rings that close and a light come over from the island, one after another.
export const STIR = 4.4 // seconds the trail takes; the last ring closes where it will stand
function stirs(art, c, objects, lake, now) {
  const { path, at } = lake.scene, age = now - at, whole = path.slice(1).reduce((s, q, n) => s + Math.hypot(q[0] - path[n][0], q[1] - path[n][1]), 0)
  objects.push([-3, () => {
    c.save()
    for (let n = 0; n < 15; n++) {
      const [x, y] = along(path, n / 14, whole), q = (age - n / 14 * (STIR - 1)) / 1.5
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
// Full Moon, the fish the two brothers have waited for: a pale disc with a crescent of gold and a long veil of a tail.
export const HIGH = [0, 26, 52, 92] // how high each jump goes; the third is the one over the boardwalk
const UP = .9, DOWN = 2.7 // seconds of a jump at which it leaves the water and is back
export function leapAt(n, age, way) {
  const q = clamp((age - UP) / (DOWN - UP)), [a, b] = way.map(p => p.map(px))
  const over = n === 3 ? 1 : 0, x = a[0] + (over ? b[0] - a[0] : 34) * q, y = a[1] + (over ? b[1] - a[1] : 0) * q
  return { x, y, up: Math.sin(q * Math.PI) * HIGH[n], q, wet: age < UP || age > DOWN }
}
function fish(art, c, x, y, turn, t) {
  c.save(); c.translate(x, y); c.rotate(turn)
  const wave = Math.sin(t * 9) * 3
  for (const [k, ink] of [[0, '#7f8fb8'], [2, '#dfe6f7']]) { art.line(-9, -4 + k, -26, -9 + wave, ink, 5 - k); art.line(-9, 4 - k, -28, 7 - wave, ink, 5 - k) }
  art.oval(0, 0, 15, 13, '#6b7aa6'); art.oval(0, 0, 14, 12, '#eef2ff'); art.oval(-2, 3, 11, 8, '#cdd7f0')
  art.oval(-3, 0, 8, 9, '#f2c85a'); art.oval(-.5, -1, 7.5, 8.5, '#eef2ff')
  art.oval(8, -3, 2.4, 2.6, '#fffaf0'); art.oval(8.6, -3, 1.4, 1.7, '#2a2f4a'); art.line(11, 4, 14, 3, '#7f8fb8', 1)
  art.line(-2, -12, -7, -18, '#dfe6f7', 3); art.line(1, 9, -3, 14, '#a9b6da', 2.5)
  c.restore()
}
function splash(art, c, x, y, s, big) {
  if (s < 0 || s > 1.1) return
  c.save(); c.globalAlpha = 1 - s / 1.1; c.strokeStyle = '#e9f7ff'; c.lineWidth = 1.5
  for (const k of [1, .6]) { c.beginPath(); c.ellipse(x, y, (8 + s * 34 * big) * k, (3 + s * 14 * big) * k, 0, 0, 7); c.stroke() }
  for (let n = 0; n < 9; n++) { const a = (n / 8 - .5) * 2.4; art.oval(x + Math.sin(a) * s * 34 * big, y - Math.cos(a) * 34 * big * s + 46 * s * s, 1.8, 2.2, n % 2 ? '#ffffff' : '#a9dcf2') }
  c.restore()
}
function moonAndFence({ art, c, trip, t, objects, dark = 0 }) {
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
  if (!f.leap) return
  const [n, at] = f.leap, age = clock({ now: f.clock }, t) - at, o = leapAt(n, age, f.way), from = f.way[0].map(px), to = leapAt(n, DOWN, f.way)
  objects.push([-2, () => {
    if (age < UP) { c.save(); c.globalAlpha = .25 + age * .4; art.oval(from[0] - 30 * (UP - age), from[1], 17, 8, '#eef2ff'); c.restore() }
    else if (!o.wet) { c.save(); c.globalAlpha = .28; art.oval(o.x, o.y, 13, 5, '#16233f'); c.restore() }
  }])
  objects.push([Math.max(o.y, n === 3 && !o.wet ? 24 * 24 : 0) + 6, () => {
    if (!o.wet) fish(art, c, o.x, o.y - o.up - 6, n === 3 ? -.9 + o.q * 1.8 : -.8 + o.q * 1.7, t)
    splash(art, c, from[0], from[1], age - UP, .7 + n * .15)
    splash(art, c, to.x, to.y, age - DOWN, .8 + n * .2)
  }])
}

// While the lake stirs the picture moves up to it, for both halves and the shared one alike: first the lake, then who comes.
const looks = new Map()
export function camera(trip, me, u, v, t) {
  const s = trip?.lake?.scene, age = s?.kind === 'come' ? clock(trip.lake, t) - s.at : -1
  const g = looks.get(me) || { d: 0, t }, goal = age >= 0 ? -58 : 0, dt = clamp(t - g.t, 0, .1)
  g.d += (goal - g.d) * (1 - Math.exp(-dt * 2.4)); g.t = t
  if (Math.abs(g.d) < .3 && !goal) g.d = 0
  looks.set(me, g)
  return [u, v + g.d, age >= 0]
}

// What is to be heard, once: [what, since when, sound, pitch, cell].
function cues(trip) {
  const lake = trip.lake, f = trip.lakeFolk, out = []
  if (lake?.scene?.kind === 'come') out.push(['stir', lake.scene.at + .3, 'rustle', -5, lake.cells.water], ['stands', lake.scene.at + STIR, 'heal', -7, lake.cells.water])
  if (lake?.scene?.kind === 'loose') out.push(['clear', lake.scene.at + .2, 'heal', 3, lake.cells.net])
  lake?.ties?.forEach((tie, n) => tie?.at && out.push(['tie' + n, tie.at, 'rustle', 3, lake.cells.posts[n]]))
  if (f?.leap) out.push(['out', f.leap[1] + UP, 'jump', -5, f.way[0]], ['in', f.leap[1] + DOWN, 'bump', -3, f.way[f.leap[0] === 3 ? 1 : 0]])
  return out
}
const heard = new Map()
export function sounds(state, me) {
  const trip = state.scene?.trip, couch = oneScreen(), out = []
  const goes = running('lake', state, me) && playsHere(state, me, couch), now = trip?.lake?.now ?? trip?.lakeFolk?.clock
  if (now == null) { heard.clear(); return out }
  const mine = state.players[me], other = state.players[1 - me]
  const ears = couch && !state.solo && other?.region === mine.region && !other.offline ? [mine, other] : [mine]
  for (const [id, at, cue, pitch, spot] of cues(trip)) {
    if (now < at || heard.get(id) === at) continue
    heard.set(id, at)
    const far = Math.min(...ears.map(p => Math.hypot(p.pos[0] - px(spot[0]), p.pos[1] - px(spot[1])))), volume = clamp(1.2 - far / 420)
    if (goes && now - at < 1.2 && volume > .03) out.push([cue, { pitch, volume }])
  }
  return out
}

// Everything of the story that is not a creature.
export function scene(E) {
  const { art, c, trip, t, objects } = E
  if (trip?.lakeFolk) moonAndFence(E)
  if (trip?.lake?.scene?.kind === 'come') stirs(art, c, objects, trip.lake, clock(trip.lake, t))
  for (const s of trip?.spots || []) if (PEOPLE.has(s.id)) person(art, objects, s, t)
  const lake = trip?.lake
  if (!lake) return
  const { cells } = lake, now = clock(lake, t), s = lake.scene
  // The net lies over her until the second knot is undone, and sags a little after the first.
  if (lake.net && !lake.net.every(Boolean)) {
    const [u, v] = cells.net.map(px), sag = lake.net.some(Boolean) ? 3 : 0
    objects.push([v + 1, () => {
      art.line(u - 23, v - 15 + sag, u + 26, v - 12 + sag, '#695043', 5)
      for (let j = -2; j <= 2; j++) {
        art.line(u - 23, v - 17 + j * 4 + sag, u + 23, v - 13 + j * 4 + sag, '#dfcba5', 1.5)
        art.line(u + j * 8 - 5, v - 28 + sag, u + j * 8 + 4, v - 5 + sag, '#dfcba5', 1.5)
      }
      tag(art, u + 21, v - 12 + sag)
    }])
  }
  if (lake.net) lake.net.forEach((loose, n) => {
    const [x, y] = cells.posts[n].map(px), [u, v] = cells.net.map(px), tie = lake.ties?.[n]
    // A rope that is being untied goes slack before it falls.
    const slack = loose ? 1 : tie?.at ? clamp((now - tie.at) / 2.2) : 0
    objects.push([y, () => {
      post(art, x, y, !loose)
      if (slack >= 1) return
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
  const walks = s && (s.kind === 'men' || s.kind === 'off')
  if (walks || lake.men) cells.men.forEach((at, n) => {
    const [x, y, face, moving] = walks ? along(s.paths[n], now - s.at, s.kind === 'men' ? 52 : 74) : [...at.map(px), 2, false]
    objects.push([y, () => art.hero(14 + n, x, y, moving ? face : 2, moving ? t * 8 : null, .95)])
  })
}
