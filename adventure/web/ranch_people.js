// The people and creatures of the ranch stories, with their moods: Axiang and Xiaomang
// around the sleeping lamb, old Damai who counts sheep, Baitang, Xiaodou and the kite.
// The server says what happens and since when (stories/ranch_stage.py, trip.ranch); a line of a
// dialogue may name gestures ("axiang:wave lamb:ear", art.acts). life.js calls draw, world.js camera.
import { drawEmote, EMOTES } from './emotes.js'
import * as bird from './maps/ranch_bird.js'
import { page } from './maps/ranch_eggs.js'
import { LAST, passing, sheepTime } from './maps/ranch_flock.js'
import { HOUR, inMinutes } from './world/day.js'
import { LAY, SETTLED, carrying, kneeling, laying, lowering, snuggle } from './ranch_blanket.js'
import * as labels from './world/labels.js'
import { onTop } from './world/on_top.js'
import { watcher } from './world/watcher.js'

const { sin, cos, abs, floor, min, max, hypot, PI } = Math
const TILE = 24, INK = '#352536', MATE = 22 // MATE: Xiaomang's look
const OWN = new Set(['ranch_fraud', 'ranch_sheep', 'farm_dog', 'farm_ewe', 'farm_kid', 'farm_kite', 'farm_weaver', 'farm_shepherd', 'farm_dairy'])
const STEPS = new Set(['ranch_fraud', 'farm_dog', 'farm_kid', 'farm_weaver', 'farm_shepherd', 'farm_dairy'])
export const owns = id => OWN.has(id)
const at = (x, y) => [x * TILE + 12, y * TILE + 12]
const clamp = (v, a = 0, b = 1) => max(a, min(b, v))
const mix = (a, b, k) => a + (b - a) * k
const soft = k => k * k * (3 - 2 * k)
// Which way somebody at (x, y) looks to see (u, v): 0 down, 2 left, 4 up, 6 right, as field/movement.py.
export const toward = (u, v, x, y) => (8 + Math.round(Math.atan2(x - u, v - y) * 4 / PI)) % 8

// ---- The server's clock on this page: snapshots nudge it, frames in between run on ----
let offset = null, stamp = null
function clock(trip, t) {
  const now = trip.ranch.t
  if (now !== stamp) {
    const want = now - t
    stamp = now
    offset = offset === null || abs(want - offset) > .6 ? want : offset + (want - offset) * (want > offset ? .25 : .03)
  }
  return t + offset
}

// ---- Gestures of the line on screen ----
// since: when a gesture was first seen, so that it starts from its beginning. A gesture that is
// asked for by several lines in a row goes on.
const gestures = new Map()
function readActs(acts, t) {
  const wanted = new Set((Array.isArray(acts) ? acts : []).flatMap(a => a.split(' ')))
  for (const act of gestures.keys()) if (!wanted.has(act)) gestures.delete(act)
  for (const act of wanted) if (!gestures.has(act)) gestures.set(act, t)
}
function gesture(who, t) {
  for (const [act, since] of gestures) {
    const [name, pose] = act.split(':')
    if (name === who) return [pose, t - since]
  }
  return [null, 0]
}

// ---- Painting ----
function callMark({ rect }, u, v, t) {
  const y = v - 44 - abs(sin(t * 4)) * 5
  rect(u - 4, y - 2, 8, 17, '#253342'); rect(u - 3, y - 1, 6, 15, '#ffda4a'); rect(u - 3, y + 8, 6, 2, '#253342')
}
const drop = ({ oval, line }, x, y) => { line(x, y - 3, x, y, '#4d8fc0', 1.6); oval(x, y, 1.7, 2, '#8fd0f0') }
// One person with a pose: the way they look, a hop, a mood. Arms are not drawn: what somebody works at
// moves by itself. sink: how far they sit in the grass.
const HOPS = { cheer: 6, jump: 6, wave: 5, clap: 4, beg: 2 }
function person(art, c, look, u, v, face, t, { pose = null, age = 9, step = null, scale = .95 } = {}) {
  const lift = pose === 'shock' ? max(0, sin(min(1, age * 3) * PI)) * 7 : (HOPS[pose] || 0) * abs(sin(t * 7))
  const sink = pose === 'slump' ? 6 : pose === 'crouch' ? 5 : 0, x = u + (pose === 'block' ? sin(t * 16) * 1.2 : 0), y = v - lift
  if (pose === 'show' || pose === 'point') face = 6
  if (sink) {
    art.oval(u, v, 8, 2.6, '#14263455')
    c.save(); c.beginPath(); c.rect(u - 30, v - 60, 60, 60); c.clip()
    art.hero(look, x, y + sink, face, null, scale); c.restore()
  } else art.hero(look, x, y, face, step, scale)
  const top = y + sink - 14 * scale
  if (pose === 'block') drop(art, x + 9, y - 24 + (t * 9) % 6)
  // A bowl of milk in front of the dairywoman, the spoon going round.
  if (pose === 'stir') {
    const a = t * 3, px = x + cos(a) * 4
    art.line(px + 3, top + 1, px, top + 9, '#b98452', 1.8)
    art.oval(x, top + 11, 9, 3.6, INK); art.rect(x - 9, top + 11, 18, 5, INK); art.oval(x, top + 10.5, 7.8, 2.6, '#fff6e0')
    for (let n = 0; n < 3; n++) { const q = (t * .5 + n / 3) % 1; c.save(); c.globalAlpha *= .5 * (1 - q); art.oval(x - 5 + n * 5 + sin(t * 2 + n) * 2, top + 6 - q * 20, 2.2 + q * 2, 2 + q * 2, '#ffffff'); c.restore() }
  }
  if (pose === 'slump' || pose === 'sigh') { drop(art, x + 9, y + sink - 22 + (t * 5) % 5); if (pose === 'sigh') art.oval(x - 11 - (t * 6) % 7, y - 17, 2.6, 1.8, '#ffffffaa') }
  if (pose === 'away' && !art.talking || pose === 'away' && age < 2.5) drawEmote(c, EMOTES.note, x, y, t, 34)
  if (pose === 'shock' && age < 1.4) drawEmote(c, EMOTES.alert, x, y, t, 34)
}
// A creature lying down: its lower part is under the grass line.
function lying(art, c, key, u, v, face, scale, t, down = 5) {
  art.oval(u, v, 12 * scale, 3.2 * scale, '#18273950')
  c.save(); c.beginPath(); c.rect(u - 50, v - 70, 100, 70 + .5); c.clip()
  art.sprite(key, u, v + down * scale - sin(t * 1.6) * .5, face, 'Idle', scale, 0, false, true)
  c.restore()
}
const fit = (art, key, size, anim = 'Idle') => {
  const b = art.imgs[key + anim]?.bounds
  return b ? min(2, size / max(b.width, b.height)) : 1
}
function parasol({ line, oval, rect }, u, v, t, color = '#d9604a', stripe = '#f6d9b0') {
  const a = sin(t * 1.3) * .8
  line(u + 9, v + 3, u + 3 + a, v - 31, INK, 3); line(u + 9, v + 3, u + 3 + a, v - 31, '#b98452', 1.4)
  oval(u + 1 + a, v - 29, 19, 7.5, INK); oval(u + 1 + a, v - 30, 18, 6.5, color)
  for (const [x, w] of [[-10, 3], [0, 4], [10, 3]]) oval(u + 1 + a + x, v - 30, w, 6, stripe)
  rect(u + a, v - 39, 3, 4, INK)
}
function blanket({ rect, oval }, u, v) {
  oval(u + 1, v - 8, 11, 6, '#7b5a86'); oval(u + 1, v - 9, 10, 5, '#c59ad0')
  for (const x of [-5, 0, 5]) rect(u + x, v - 13, 2, 8, '#fff1d0')
}
export function kite({ rect, line, oval }, x, y, t) {
  for (let j = -9; j <= 9; j++) { const w = 9 - abs(j); if (w) rect(x - w * .8, y + j, w * 1.6, 1, j < 0 ? '#5fb2ee' : '#3f86cf') }
  line(x, y - 9, x, y + 9, '#dcefff', 1); line(x - 7, y, x + 7, y, '#dcefff', 1)
  for (let j = 0; j < 4; j++) oval(x + sin(t * 3 + j) * 2.5, y + 13 + j * 5, 1.8, 1.3, j % 2 ? '#ffda79' : '#f28a7a')
}
const letter = ({ rect, line }, x, y) => { rect(x - 4, y - 3, 9, 7, INK); rect(x - 3, y - 2, 7, 5, '#fff6dc'); line(x - 3, y - 2, x + .5, y + 1, '#c9a878', 1); line(x + 4, y - 2, x + .5, y + 1, '#c9a878', 1) }
const strap = ({ rect, line, oval }, x, y) => { line(x - 5, y, x + 5, y - 1, INK, 3.4); line(x - 5, y, x + 5, y - 1, '#a8442f', 2); oval(x, y + 1, 1.6, 1.6, '#e8c069'); rect(x - 6, y - 1, 2, 2, '#e8c069') }
const arc = (a, b, k, h) => [mix(a[0], b[0], k), mix(a[1], b[1], k) - sin(k * PI) * h]

// Whoever stands right below somebody would hide them: they step back to give room.
const steps = new Map()
function stepBack(id, u, v, players, z, t, right = 16) {
  const on = players?.some(p => p?.pos && p.region === z && p.pos[0] > u - 16 && p.pos[0] < u + right && p.pos[1] > v + 4 && p.pos[1] < v + 40)
  const s = steps.get(id) || { k: +!!on, t }, dt = clamp(t - s.t, 0, .1)
  s.t = t; s.k = clamp(s.k + (on ? dt : -dt) * 4); steps.set(id, s)
  return Math.round(soft(s.k) * 15)
}
// And sideways for a trainer who walks right onto them, or two heads would sit on one body. bodies: how
// far to the right the people of this place stand; from, to: how far they can all move on open ground.
// They take the nearest place where every one of them is clear of both trainers.
export const ROOM = { farm_kid: { bodies: [0], from: -28, to: 48 }, ranch_fraud: { bodies: [0, 25], from: -76, to: 76 } }
const RESIDENT = { bodies: [0], from: -26, to: 26 }
const BROAD = { bodies: [0], from: -20, to: 20, touch: 36, clear: 40, deep: 26 } // a large creature of a story
const TOUCH = 13, CLEAR = 18, asides = new Map() // pixels: they move when closer than TOUCH, to CLEAR
export const residentAside = (name, u, v, players, z, t) => stepAside(name, u, v, players, z, t, RESIDENT)
export const broadAside = (id, u, v, players, z, t) => stepAside(id, u, v, players, z, t, BROAD)
export function stepAside(id, u, v, players, z, t, own = ROOM[id]) {
  if (!own) return 0
  const { touch = TOUCH, clear = CLEAR, deep = 14 } = own
  const o = asides.get(id) || { x: 0, to: 0, t }, here = (players || []).filter(p => p?.pos && p.region === z && !p.ride && abs(p.pos[1] - v) < deep)
  const gap = x => min(99, ...here.flatMap(p => own.bodies.map(a => abs(p.pos[0] - u - a - x))))
  if (o.to && gap(0) >= clear) o.to = 0
  else if (gap(o.to) < touch) {
    let best = -1
    for (let n = 0; n <= max(-own.from, own.to) && best < clear; n++) for (const x of [-n, n]) {
      const free = min(clear, gap(x))
      if (x >= own.from && x <= own.to && free > best) { best = free; o.to = x }
    }
  }
  const far = clamp(t - o.t, 0, .1) * max(90, abs(o.to) * 4)
  o.x += clamp(o.to - o.x, -far, far); o.t = t; asides.set(id, o)
  return Math.round(o.x)
}

// The act in which the blanket is laid over a sheep, while it goes on. A step of one's own ends it for
// that trainer.
const layingNow = (trip, t) => trip?.ranch?.acts?.blanket ? laying(trip, clock(trip, t)) : null
const stood = [0, 1].map(() => ({ at: 0, from: null }))
function walkedOff(act, i, at) {
  const o = stood[i]
  if (o.at !== act.at) Object.assign(o, { at: act.at, from: at[i] && [...at[i]], off: false })
  if (!o.from || !at[i] || hypot(at[i][0] - o.from[0], at[i][1] - o.from[1]) > 8) o.off = true
  return o.off
}
// ---- The letter from one to the other ----
// How somebody at (x, y) stands towards (u, v): the way they face, and where they keep the letter, from
// the feet. It is beside the body, so that it is seen from behind too.
const ASKED = .35, GIVEN = 1.3, KEPT = 2.3, AWAY = .4  // seconds: it leaves the one, is with the other, goes into the bag
function turned(u, v, x, y) {
  const face = toward(u, v, x, y), side = face % 4 ? face < 4 ? -1 : 1 : u < x ? -1 : 1
  return { face, hands: null, keeps: [side * 9, -8] }
}
function taking(trip, i, at, step, t) {
  const act = trip?.ranch?.acts?.letter
  if (act?.way !== 'mail' || act.seat !== i || step !== null || !at[i]) return null
  const s = trip.spots.find(q => q.id === 'farm_kid'), age = clock(trip, t) - act.at
  if (!s || age < 0 || age > KEPT + AWAY || hypot(s.x * TILE + 12 - at[i][0], s.y * TILE + 12 - at[i][1]) > 90) return null
  return turned(s.x * TILE + 12, s.y * TILE + 12, ...at[i])
}
// What trainer i does with the blanket or the letter now: hands for art.hero and what is drawn with them, or null.
// at: where the two stand, x: where this one is drawn.
export function withBlanket(trip, i, at, x, face, step, t) {
  const act = layingNow(trip, t)
  if (!act) return taking(trip, i, at, step, t) || carrying(trip, i, at, face, step)
  // A companion who only looks on goes down on one knee too.
  if (!act.seats[i] && step === null && at[i] && kneeling(clock(trip, t) - act.at)) {
    const [u, v] = act.spot.map(n => n * TILE + 12)
    if (hypot(at[i][0] - u, at[i][1] - v) < 90) return { hands: null, face: x < u ? 6 : 2, low: 'crouch' }
  }
  if (!act.seats[i] || stood[i].off || step !== null) return null
  const side = x < act.spot[0] * TILE + 12 ? -1 : 1, age = clock(trip, t) - act.at
  return age > SETTLED ? null : { hands: null, face: side < 0 ? 6 : 2, low: kneeling(age) ? 'crouch' : null }
}

// Two who sit with the old dog or look after the ewe have a place on either side of it, so that
// nobody stands on anybody. on: the id of what is being talked about; at: where everybody stands.
// Returns [x, y, walking, way to look] while somebody is off their place, else null.
const PLACES = { farm_dog: 25, farm_ewe: 31, ranch_sheep: 27, farm_reins: 25 }, moved = [0, 1].map(() => ({ k: 0, t: 0, x: 0, y: 0 }))
export function beside(trip, on, i, at, z, t) {
  const act = layingNow(trip, t)
  if (act?.seats[i] && !walkedOff(act, i, at)) on = act.id
  const o = moved[i], spot = PLACES[on] && trip?.ranch && trip.spots.find(s => s.id === on && s.z === z), p = at[i], dt = clamp(t - o.t, 0, .1)
  o.t = t
  const u = spot ? spot.x * TILE + 12 : 0, v = spot ? spot.y * TILE + 12 : 0, near = q => q && hypot(q[0] - u, q[1] - v) < 80, here = spot && near(p)
  if (here) { const mate = at[1 - i], right = near(mate) && mate[0] !== p[0] ? p[0] > mate[0] : near(mate) ? i === 1 : p[0] >= u; o.x = u + (right ? 1 : -1) * PLACES[on]; o.y = v + 7; o.u = u }
  o.k = clamp(o.k + (here ? dt : -dt) * 3)
  if (!o.k || hypot(o.x - p[0], o.y - p[1]) > 110) return null
  const e = soft(o.k)
  return [mix(p[0], o.x, e), mix(p[1], o.y, e), o.k < 1, o.k < 1 && here ? toward(o.x, o.y, p[0], p[1]) : o.u > o.x ? 6 : 2]
}

// ---- The lamb and the two who claim it ----
// What these talks are about besides whoever speaks: the camera keeps the lamb above the dialogue box
// too (world.js). spot: the place of the talk. The feet, or null.
const ABOUT_LAMB = new Set(['ranch_fraud', 'ranch_return', 'ranch_sheep'])
export function talkSubject(trip, spot) {
  const s = trip?.ranch && ABOUT_LAMB.has(spot) && trip.spots.find(q => q.id === 'ranch_sheep')
  return s ? at(s.x, s.y).map((q, n) => q + (n ? 8 : 6)) : null
}
// aside: the parasol is stuck in the grass beside it, so that whoever stands behind can be seen.
function lamb(art, c, s, u, v, near, t, now, ids, aside, laid, beside = BESIDE) {
  const key = ids.mareep, scale = fit(art, key, 30), [act, since] = gesture('lamb', t), up = act === 'up' || s.awake && act !== 'wake', age = up ? 99 : since
  // At home it stands behind the lamb, so that the blanket and whoever lays it there are to be seen.
  const shade = u + (aside ? 34 : s.back ? 8 : 0), pole = s.back ? v - 9 : v
  if (!up && act !== 'wake') parasol(art, shade, pole, t)
  if (act === 'wake' || up) {
    // It yawns, stands up and trots to Amu, who called it.
    const [hx, hy] = at(...beside), goal = [hx + 13, hy + 18], far = hypot(goal[0] - u, goal[1] - v), k = clamp((age - 1.3) * 70 / max(1, far))
    parasol(art, shade, v, t)
    if (age < 1.3) return art.sprite(key, u + 12, v + 8, 7, 'Idle', scale * (1 + sin(clamp(age / 1.3) * PI) * .12), 0, false, true)
    const x = mix(u + 12, goal[0], k), y = mix(v + 8, goal[1], k)
    art.sprite(key, x + (k === 1 ? sin(t * 6) * 1.3 : 0), y, k < 1 ? toward(goal[0], goal[1], x, y) : 0, k < 1 ? 'Walk' : 'Idle', scale, t, false, true)
    if (k === 1 && age < 8) drawEmote(c, EMOTES.heart, x, y, t, 27)
    return
  }
  const back = act === 'rest' ? clamp(since / .7) : 1
  if (back < 1) { // from Amu's feet to its place in the grass
    const [hx, hy] = at(...beside)
    return art.sprite(key, mix(hx + 13, u, back), mix(hy + 18, v, back), toward(u, v, hx + 13, hy + 18), 'Walk', scale, t, false, true)
  }
  const warm = laid ? now - laid.at : 99, [dx, dy] = snuggle(warm)
  const ear = act === 'ear' && age < .5 || !act && now % 7 < .25
  lying(art, c, key, u + (ear ? 1 : 0) + dx, v + dy, 2, scale, t)
  // The tip of its tail glows while it dreams.
  if (sin(now * 2.2) > .55 || warm > 2.2 && warm < 4.4) art.glow(u + 12 * scale, v - 17 * scale, 9, '#ffe98a')
  if (s.blanket) warm < LAY ? lowering(art, u, v, warm, laid.seats, PLACES.ranch_sheep) : blanket(art, u + dx, v + 3 + dy)
  if (s.call && !art.talking) onTop(c, () => callMark(art, u - 20, v + 4, t))
  if (act === 'ear' && age < 1.6) drawEmote(c, EMOTES.question, u, v, t, 25)
  else if (warm > 2.6 && warm < 5.6) drawEmote(c, EMOTES.heart, u, v, t, 27)
  else if (hypot(u - near[0], v - near[1]) < 150) drawEmote(c, EMOTES.sleep, u - 24, v, t, 18)
}
// What the two do while nobody talks to them. Axiang tries everything to wake the lamb; whenever he
// sits down exhausted, Xiaomang goes over and puts the parasol straight.
const ROUND = 17
function comedy(mood, now, near, u, v) {
  const n = now % ROUND, close = hypot(near[0] - u, near[1] - v) < 230
  // To whoever is near he calls first, hopping, then goes on trying.
  if (mood === 'calling' && close && n < 4) return { man: ['wave', 9], mate: ['away', n], x: 0 }
  if (mood === 'paid') {
    // Tiptoeing towards the road, and back at once when somebody looks.
    const watched = hypot(near[0] - u, near[1] - v) < 120, k = soft(clamp(n < 9 ? n / 9 : (11 - n) / 2))
    return watched ? { man: ['away', n % 5], mate: ['sigh', 9], x: 0 } : { man: [n > 8.4 && n < 9.6 ? 'shock' : null, n - 8.4], mate: ['sigh', 9], x: k * 40, step: n < 8.4 ? now * 4 : n > 9.6 && n < 11 ? now * 12 : null, turn: n < 9.6 ? 6 : 2 }
  }
  if (mood === 'caught') return { man: ['block', 9], mate: ['sigh', 9], x: 0 }
  if (n < 4) return { man: ['clap', 9], mate: ['away', n], x: 0 }
  if (n < 7) return { man: ['jump', 9], mate: ['away', 9], x: 0 }
  // 7 to 16: he sits; 8 to 15: Xiaomang walks to the lamb, crouches beside it and comes back.
  const k = soft(clamp(n < 11 ? (n - 8) / 2 : (15 - n) / 2))
  return { man: ['slump', 9], mate: [k === 1 ? 'crouch' : null, 9], x: 0, k, go: k > 0 && k < 1 ? now * 9 : null, love: k === 1, back: n > 11 }
}
// Whoever stands nearest to (u, v): the same trainer on both screens. me: when nobody is known here.
export const nearest = (players, z, u, v, me) => (players || []).filter(p => p?.pos && p.region === z).map(p => p.pos)
  .reduce((best, p) => hypot(p[0] - u, p[1] - v) < hypot(best[0] - u, best[1] - v) - .01 ? p : best, me)
// Whether the line on screen is about these two. Other talks have gestures as well.
export const theirTalk = (acts, close) => acts.length ? acts.some(a => /^(axiang|xiaomang|lamb):/.test(a)) : close
// Xiaomang leaves the place beside the lamb to whoever comes to it: she steps behind the parasol and
// watches from there, over the top of it, and comes back when they have left.
// While they lay the blanket she stays, or comes over to see it.
const besideLamb = { k: 1, come: 0, t: 0 }
function leaves(taken, blanket, t) {
  const o = besideLamb, dt = clamp(t - o.t, 0, .1)
  o.t = t; o.k = clamp(o.k + (taken ? -dt : dt) * 1.4); o.come = clamp(o.come + (blanket ? dt : -dt) * .7)
  return [o.k, soft(o.come)]
}
const NEAR_LAMB = 66, BEHIND = [10, -35]
// up, moved: how far they have made room; taken: somebody is at the lamb.
export function pair(art, c, objects, s, u, v, near, t, now, up = 0, moved = 0, taken = false, blanket = false) {
  if (s.flee) return flight(art, c, objects, s.flee, now, t)
  const face = (x, y) => toward(near[0], near[1], x, y), talking = art.talking && theirTalk([...gestures.keys()], hypot(near[0] - u, near[1] - v) < 60)
  const play = talking ? { man: gesture('axiang', t), mate: gesture('xiaomang', t), x: 0 } : comedy(s.mood, now, near, u, v)
  const x = u + play.x, home = [u + 25, v + 5], lamb = [u - moved, v + up + TILE * 3], [room, come] = leaves(taken, blanket, t), k = max(play.k || 0, come), called = come > (play.k || 0) && come < 1
  const aside = 1 - soft(room), there = [mix(lamb[0] + 23, lamb[0] + BEHIND[0], aside), mix(lamb[1] + 2, lamb[1] + BEHIND[1], aside)]
  const [a, b] = [mix(home[0], there[0], k), mix(home[1], there[1], k)], steps = room > 0 && room < 1 && k > .1, walks = play.go && k < 1 || steps || called
  const watches = k > 0 && aside > .5, love = play.love && !aside
  objects.push([v, () => {
    person(art, c, s.trainer, x, v, play.turn ?? (play.man[0] === 'away' ? 4 : ['clap', 'jump', 'slump'].includes(play.man[0]) ? 0 : face(x, v)), t, { pose: play.man[0], age: play.man[1], step: play.step ?? null })
    if (s.call && !art.talking) onTop(c, () => callMark(art, x, v - 4, t))
  }])
  objects.push([b, () => {
    const turn = love ? 2 : steps ? (taken ? 4 : 0) : blanket ? 0 : called ? 4 : play.go && k < 1 ? (play.back ? 4 : 0) : play.mate[0] === 'away' ? 6 : watches ? 0 : face(a, b)
    person(art, c, MATE, a, b, turn, t, { pose: aside ? null : play.mate[0], age: play.mate[1], step: walks ? now * 9 : null })
    if (love) drawEmote(c, EMOTES.heart, a, b, t, 30)
  }])
}
// They bow, give back what they took, and run down the lane. Xiaomang looks round once.
function alongPath(path, left) {
  for (let n = 1; n < path.length; n++) {
    const [a, b] = path[n - 1], [p, q] = path[n], step = hypot(p - a, q - b)
    if (left <= step) { const k = step ? left / step : 1; return { x: mix(a, p, k) * TILE + 12, y: mix(b, q, k) * TILE + 12, face: toward(p, q, a, b) } }
    left -= step
  }
  return null
}
function flight(art, c, objects, flee, now, t) {
  const age = now - flee.at - (flee.wait || 0)
  for (const [look, late, dx, dy] of [[8, 0, 0, 0], [MATE, .35, 25, 5]]) {
    // Halfway down Xiaomang stops for a moment and looks back at the lamb.
    const own = age - late, run = look === MATE ? own < 1.1 ? own : max(1.1, own - .8) : own, f = alongPath(flee.path, max(0, run) * flee.speed / TILE)
    if (!f) continue
    const near = clamp(1 - max(0, own) * 2), a = f.x + dx * near, b = f.y + dy * near, looks = look === MATE && own > 1.1 && own < 1.9
    objects.push([b, () => {
      if (own <= 0) return person(art, c, look, a, b, 0, t, { pose: look === 8 ? 'beg' : 'show', age: 9 })
      if (!looks) for (let n = 1; n < 4; n++) art.oval(a - sin(t * 9 + n) * 4, b + 1 - n * (f.face === 4 ? -4 : 4), 3 - n * .6, 2 - n * .3, '#e6d6aa88')
      art.hero(look, a, b, looks ? 4 : f.face, looks ? null : t * 13, .95)
      if (looks) drawEmote(c, EMOTES.heart, a, b, t, 32)
    }])
  }
}
// Lingye on her way between the yard and her gym (stories/reins.py).
function crossing(art, objects, act, now, t) {
  const f = alongPath(act.path, max(0, now - act.at - act.wait) * act.speed / TILE)
  if (f) objects.push([f.y, () => art.hero(9, f.x, f.y, f.face, now - act.at < act.wait ? null : t * 13, .95)])
}
function coins(art, objects, act, now, players, u, v, back) {
  const age = now - act.at - (back ? .5 : 0)
  if (age < 0 || age > 2.4) return
  act.seats.forEach((gave, seat) => {
    const p = players?.[seat]?.pos
    if (!gave || !p) return
    for (let n = 0; n < 7; n++) {
      const k = clamp((age - n * .14) / .8)
      if (k <= 0 || k >= 1) continue
      const hand = [u, v - 14], own = [p[0], p[1] - 14], [x, y] = back ? arc(hand, own, k, 26) : arc(own, hand, k, 26)
      objects.push([9000, () => { const w = 1 + abs(cos(age * 9 + n)) * 2.4; art.oval(x, y, w + 1, 4.2, '#7a4f1e'); art.oval(x, y, w, 3.2, '#ffd45e'); art.rect(x - .5, y - 2, 1, 3, '#fff3b8') }])
    }
  })
}

// ---- Damai counts ----
// One round: eleven nods, he stands up and looks down the road, he sits down again.
const NOD = .9, COUNT = 11 * NOD, LOOK = COUNT + 1, SIT = LOOK + 4.4, REST = SIT + 5
const cameras = [0, 1].map(() => ({ k: 0, x: 0, y: 0, from: null, on: false, t: 0 })) // one per seat: both share a page on the couch
function head(art, c, key, u, v, face, scale, nod) {
  // The head is the upper part of the picture: it dips while the body stays.
  const cut = v - 13 * scale
  c.save(); c.beginPath(); c.rect(u - 40, cut, 80, 60); c.clip(); art.sprite(key, u, v, face, 'Idle', scale, 0, false, true); c.restore()
  c.save(); c.beginPath(); c.rect(u - 40, cut - 60, 80, 60 + nod * 3); c.clip(); art.sprite(key, u + nod, v + nod * 3, face, 'Idle', scale, 0, false, true); c.restore()
}
// The thought over his head: one sheep and a number; the twelfth is only an outline.
export function thought(art, c, u, v, n, missing, k = 1) {
  // The box is moved into the view, so without his head in it nobody would know whose thought it is.
  if (!labels.sees(u, v - 16) || !labels.sees(u, v + 20)) return
  // Not over the face of somebody behind him: then beside his head, or higher (world/labels.js).
  const { rect, oval } = art, [left, top] = labels.settle('damai', u, v, 38, 20, [[u - 21, v - 56], [u + 15, v - 40], [u - 53, v - 40], [u + 15, v - 20], [u - 53, v - 20], [u - 21, v - 88], [u - 21, v - 104]])
  const x = left + 19, y = top + 9, a = max(left + 6, min(left + 32, u)), b = top > v - 50 ? y + 1 : top + 21
  onTop(c, () => {
    c.save(); c.globalAlpha *= k
    for (const [q, w, h] of [[.3, 1.8, 1.5], [.75, 2.8, 2.2]]) { const i = mix(u + (x > u + 8 ? 9 : x < u - 8 ? -9 : 2), a, q), j = mix(v - 26, b, q); oval(i, j, w, h, INK); oval(i, j, w - .8, h - .7, '#fffdf6') }
    c.fillStyle = INK; c.beginPath(); c.roundRect(x - 19, y - 9, 38, 20, 7); c.fill()
    c.fillStyle = '#fffdf6'; c.beginPath(); c.roundRect(x - 18, y - 8, 36, 18, 6); c.fill()
    if (missing) {
      c.strokeStyle = '#8b96a6'; c.lineWidth = 1; c.setLineDash([2, 2]); c.beginPath(); c.ellipse(x - 8, y + 1, 6.5, 4.5, 0, 0, 7); c.stroke(); c.setLineDash([])
    } else {
      for (const d of [-3, 0, 3]) oval(x - 9 + d, y, 3.2, 3.4, '#ecd9a8')
      oval(x - 3.5, y + 1, 2.4, 2.6, '#3f86cf'); rect(x - 12, y + 4, 1.6, 3, INK); rect(x - 7, y + 4, 1.6, 3, INK)
    }
    c.fillStyle = missing ? '#8b96a6' : INK; c.font = 'bold 10px system-ui'; c.textAlign = 'center'; c.textBaseline = 'middle'
    c.fillText(String(n), x + 9, y + 1.5); c.restore()
  })
}
page.thought = thought
function counting(art, c, s, u, v, near, t, now, key, scale, minutes) {
  const d = hypot(near[0] - u, near[1] - v), shown = clamp((200 - d) / 50), talks = art.talking && d < 60
  if (s.state === 'strap' && d < 90) {
    // He has caught the smell: up on his feet, nose towards the bag.
    art.sprite(key, u + sin(t * 14) * .7, v, toward(near[0], near[1], u, v), 'Walk', scale, 0, false, true)
    if (!talks) onTop(c, () => callMark(art, u, v + 8, t))
    return
  }
  // While the flock walks home (maps/ranch_flock.js) he nods at each sheep as it goes by.
  const by = passing(minutes), since = (minutes - LAST) / inMinutes(1), walks = minutes > 1020 && since < 1.3
  if (walks) {
    const just = passing(minutes - inMinutes(.8)) < by
    head(art, c, key, u, v, 6, scale, just ? abs(sin(t * 5)) : 0)
    if (by && shown) thought(art, c, u, v, by, false, shown)
    return
  }
  // Right after the eleventh he gets up; at other hours he goes through them again and again.
  const n = since >= 1.3 && since < 1.3 + REST - COUNT ? COUNT + since - 1.3 : now % REST
  if (n < COUNT) {
    const beat = n % NOD / NOD
    head(art, c, key, u, v, 6, scale, soft(clamp(beat < .4 ? beat / .25 : (.8 - beat) / .3)))
    if (shown) thought(art, c, u, v, floor(n / NOD) + 1, false, shown)
  } else if (n < LOOK || n >= SIT) {
    head(art, c, key, u, v, 6, scale, n >= SIT + .3 && n < SIT + 2.6 ? .8 : 0)
    if (shown && n < SIT) thought(art, c, u, v, 11, false, shown)
  } else {
    // On his feet, looking up and down the road for the one that is missing.
    art.sprite(key, u, v, (n - LOOK) % 2.8 < 1.5 ? 6 : 2, 'Walk', scale, 0, false, true)
    if (shown) thought(art, c, u, v, 12, true, shown)
  }
}
function dog(art, c, objects, s, u, v, near, t, now, ids, run, hour, up) {
  const key = ids.growlithe, scale = fit(art, key, 30)
  if (run && !alongPathDone(run, now)) return reunion(art, c, objects, run, near, t, now, key, scale, up)
  if (s.rain) objects.push([v - .5, () => parasol(art, u + (s.state === 'together' ? -5 : 3), v - 4, t, '#5d8a5a', '#cfdcae')])
  if (s.state !== 'together') return objects.push([v, () => counting(art, c, s, u, v, near, t, now, key, scale, sheepTime(hour * 60))])
  objects.push([v, () => {
    // Beside Baitang: asleep, and in the evening he still counts, now to twelve.
    const evening = hour >= 17 && hour < 18.5, n = now % 16
    if (evening && n < 12 * NOD) {
      const beat = n % NOD / NOD
      head(art, c, key, u, v, 2, scale, soft(clamp(beat < .4 ? beat / .25 : (.8 - beat) / .3)))
      return thought(art, c, u, v, floor(n / NOD) + 1, false)
    }
    art.sprite(key, u, v, 0, art.imgs[key + 'Sleep'] ? 'Sleep' : 'Idle', scale * 1.05, now, false, true)
    if (!art.talking) drawEmote(c, EMOTES.sleep, u, v, t, 24)
  }], [v + 9, () => {
    // Two bowls: Old Du carries the food over here now.
    for (const x of [u - 20, u - 32]) { art.oval(x, v + 8, 5.5, 2.8, INK); art.oval(x, v + 7, 4.6, 2, '#7f9fb8'); art.oval(x, v + 6.6, 3.2, 1.2, '#b9793f') }
  }])
}
const lengthOf = path => path.slice(1).reduce((sum, p, n) => sum + hypot(p[0] - path[n][0], p[1] - path[n][1]), 0)
const alongPathDone = (run, now) => now - run.at - run.wait > lengthOf(run.path) * TILE / run.speed
// The strap lies in front of him. He smells it, stands still, hears an answer from far away, nods
// for the twelfth time, and runs.
function reunion(art, c, objects, run, near, t, now, key, scale, up) {
  const age = now - run.at, [u, w] = at(...run.path[0]), v = w - up
  if (age < 6.4) objects.push([v + 4, () => strap(art, u + 13, v + 3)])
  if (age < run.wait) return objects.push([v, () => {
    if (age < 2.2) { const k = soft(clamp(age / .6)); return head(art, c, key, u + k * 3 + (age > .7 ? sin(t * 17) * .5 : 0), v, 6, scale, k * 1.6) }
    if (age < 4) {
      art.sprite(key, u + 3, v, 6, 'Walk', scale, 0, false, true)
      // An answer from over there.
      if (age > 2.9) for (let n = 0; n < 3; n++) { const r = 9 + n * 6, k = clamp((age - 2.9) * 3 - n); c.save(); c.globalAlpha = k * (1 - clamp(age - 3.5) * 2 > 0 ? 1 - clamp((age - 3.5) * 2) : 0); c.strokeStyle = '#fff6dc'; c.lineWidth = 2; c.beginPath(); c.arc(u + 14, v - 14, r, -.6, .6); c.stroke(); c.restore() }
      return
    }
    if (age < 5.6) { const k = age - 4.1; head(art, c, key, u + 3, v, 6, scale, soft(clamp(k < .5 ? k / .4 : (1.2 - k) / .4)) * 1.3); return thought(art, c, u + 3, v, 12, false) }
    art.sprite(key, u + 3 + sin(t * 22), v, 6, 'Walk', scale, t, false, true)
  }])
  const f = alongPath(run.path, (age - run.wait) * run.speed / TILE)
  if (f) f.y -= up * clamp(1 - (age - run.wait) * 2)
  if (f) objects.push([f.y, () => {
    for (let n = 1; n < 4; n++) art.oval(f.x - cos((f.face - 2) * PI / 4) * -n * 5, f.y + 1, 3 - n * .6, 2 - n * .3, '#e6d6aa88')
    art.sprite(key, f.x, f.y - abs(sin(t * 12)) * 3, f.face, 'Walk', scale, t * 1.7, false, true)
  }])
}
function ewe(art, c, s, u, v, near, t, now, ids, run, laid) {
  const key = ids.mareep, scale = fit(art, key, 34), [act, age] = gesture('ewe', t), since = run ? now - run.at - run.wait : 99
  const met = run ? now - run.at - run.wait - lengthOf(run.path) * TILE / run.speed : 99
  // She rests on straw. Hearing his name, or seeing him come, she lifts her head.
  art.oval(u, v + 1, 19, 6, '#a8893f'); art.oval(u - 1, v, 17, 5, '#d9b95c')
  for (let n = 0; n < 7; n++) art.line(u - 15 + n * 5, v + 3, u - 12 + n * 5, v - 1, '#efd88a', 1)
  // She lifts her head to smell the blanket, and lays her chin on it.
  const warm = laid ? now - laid.at : 99, [dx, dy] = snuggle(warm)
  const up = act === 'up' || act === 'rope' || since > -3.5 && met < 4 || warm > .3 && warm < SETTLED
  lying(art, c, key, u + (act === 'rope' ? sin(t * 9) * 1.2 : 0) + dx, v + dy, s.state === 'together' && !up ? 0 : 2, scale, t, up ? 1.5 : 5)
  // Qinghe's bandage, the blanket, and the strap until she gives it away.
  if (up) art.rect(u + 6, v - 4, 4, 3, '#fff6e8')
  if (s.blanket) warm < LAY ? lowering(art, u, v, warm, laid.seats, PLACES.farm_ewe) : blanket(art, u + 1 + dx, v + (up ? 0 : 3) + dy)
  if (s.call && !art.talking) onTop(c, () => callMark(art, u, v + 6, t))
  if (act === 'rope') { const [x, y] = arc([u - 9, v - 9], [mix(u, near[0], .6), mix(v, near[1], .6)], soft(clamp((age - .6) / .7)), 8); strap(art, x, y) }
  else if (s.rope) strap(art, u - 9, v - 7)
  if (act === 'up' && age < 2) drawEmote(c, EMOTES.alert, u, v, t, 30)
  if (met > 0 && met < 6 || warm > 2.6 && warm < 5.6) drawEmote(c, EMOTES.heart, u, v, t, 30)
}
// The view goes along with him when he runs, for whoever stood beside him. A step of one's own
// brings it back.
// shared: one picture for both; parted: each trainer has a half of their own.
export function camera(trip, me, cx, cy, pos, t, shared, parted = false) {
  const run = trip?.ranch?.acts?.strap, C = cameras[me] || cameras[0]
  let goal = null
  // Somebody waves from afar: whoever he calls looks at him, in the middle of their own half. The friend
  // who is not called goes on seeing themselves.
  const called = !!trip?.ranch?.called?.includes(me)
  if (called) goal = at(32, 30).map((q, n) => !parted || !pos ? q : q + [cx, cy][n] - pos[n])
  if (run && pos) {
    const now = clock(trip, t), age = now - run.at, end = run.wait + lengthOf(run.path) * TILE / run.speed
    if (C.run !== run.at) { C.run = run.at; C.from = [...pos]; C.on = hypot(pos[0] - run.path[0][0] * TILE, pos[1] - run.path[0][1] * TILE) < 240 }
    if (hypot(pos[0] - C.from[0], pos[1] - C.from[1]) > 14) C.on = false
    if (C.on && age > run.wait && age < end + 3.4) { const f = alongPath(run.path, (age - run.wait) * run.speed / TILE), last = run.path.at(-1); goal = f ? [f.x, f.y] : at(...last) }
  }
  // What the lamb does is told on this page ('look:lamb'): it stands clear above the dialogue box.
  const told = trip?.ranch && gesture('look', t)[0] === 'lamb' && trip.spots.find(s => s.id === 'ranch_sheep')
  if (told && pos) { const [u, v] = at(told.x, told.y); if (hypot(pos[0] - u, pos[1] - v) < 240) goal = [u, v + 44] }
  const sky = trip?.ranch ? bird.gaze(trip, clock(trip, t)) : null // every map asks here
  if (sky && pos) {
    if (!C.bird) C.bird = { from: [...pos], on: hypot(pos[0] - sky[0], pos[1] - sky[1]) < 240 }
    if (hypot(pos[0] - C.bird.from[0], pos[1] - C.bird.from[1]) > 14) C.bird.on = false
    if (C.bird.on) goal = sky
  } else C.bird = null
  // Two halves of one picture turn away together or not at all. They are drawn one after the other,
  // so both go by what both wanted in the picture before: a frame apart, the picture would tear.
  const other = cameras[1 - me]
  // A shared picture asks for both cameras while it draws each half: the second time nothing changes.
  if (C.t !== t) C.before = C.wants
  const both = C.before && !!other && (other.t === t ? other.before : other.wants)
  // Once the picture goes back because one of them walked on, it does not turn there again for the friend,
  // unless somebody calls the friend.
  if (!goal) C.done = false
  else if (shared && C.before && !both && C.k && !called) C.done = true
  if (C.done && !called) goal = null
  C.wants = !!goal
  if (goal) C.call = called && parted
  if (shared) goal = both ? goal || [C.x, C.y] : null
  const dt = clamp(t - C.t, 0, .1)
  C.t = t
  if (goal) {
    [C.x, C.y] = goal
    C.far = hypot(C.x - cx, C.y - cy)
  }
  // A long way back takes longer, or the picture would race over the map. Both halves of one picture need
  // the same time.
  const far = max(C.far || 0, shared && other?.far || 0)
  C.k = clamp(C.k + (goal ? dt / .9 : -dt / clamp(far / 450, .7, 1.8)))
  const k = soft(C.k)
  return k ? [mix(cx, C.x, k), mix(cy, C.y, k), k > .5 && !C.call, C.call ? k : 0] : [cx, cy] // true: the story leads the whole view; then: how far one half has left its trainer
}

// ---- Amu calls his lamb ----
// While the two are being shown up he leaves the trainer he followed and goes to the lamb. old: his
// place in world.js, which draws him. Null while he simply follows.
const BESIDE = [32, 31] // where the server names no other place (HERDER_PLACES in ranch.py)
export function herder(trip, old, owner, dt) {
  if (!trip?.ranch || !old) return null
  // After a lost battle he stays with it, for it is wide awake now.
  if (!trip.spots.some(s => s.id === 'ranch_sheep' && s.awake || trip.point?.id === 'ranch_fraud' && s.id === 'ranch_fraud' && s.mood === 'caught')) return null
  const [x, y] = old.pos, [a, b] = at(...trip.ranch.beside || BESIDE), far = hypot(a - x, b - y),
    // Over the lawn he walks. Whoever comes back from elsewhere finds him there: no way through walls.
    k = far > 200 ? 1 : min(1, dt * 110 / max(1, far)), pos = [mix(x, a, k), mix(y, b, k)], moving = far > 1
  return { ...old, pos, anchor: [...owner], trail: [[...owner]], length: hypot(pos[0] - owner[0], pos[1] - owner[1]), headingAt: pos, moving, face: moving ? toward(a, b, x, y) : 7 }
}

// ---- Xiaodou and the kite ----
const isLate = hour => hour >= 18.5 || hour < 6.5
// The lantern beside Xiaodou, for the light of the night (lighting.js).
export function lights(trip) {
  const s = trip?.ranch && isLate(trip.ranch.hour) && trip.spots.find(s => s.id === 'farm_kid' && s.state !== 'sent')
  if (!s) return []
  const [q, v] = at(s.x, s.y), u = q + Math.round(asides.get(s.id)?.x || 0)
  return [{ x: u + 11, y: v - 6, r: 46, color: '#ffcf6a' }]
}
function kid(art, c, objects, s, u, v, near, t, now, trip, players) {
  const act = trip.ranch.acts.letter, age = act ? now - act.at : 99, hour = trip.ranch.hour, late = isLate(hour)
  const taker = act?.way === 'mail' && age < KEPT + AWAY && players?.[act.seat]?.pos, gives = taker && age < .8 ? turned(...taker, u, v) : null
  const look = art.dressed(s.trainer, s.outfit), [pose, since] = gives ? [] : gesture('kid', t), talks = art.talking && hypot(near[0] - u, near[1] - v) < 60
  if (s.rain) objects.push([v + .5, () => parasol(art, u - 2, v + 3, t, '#5a86c4', '#e9f1fb')])
  objects.push([v, () => {
    // Until the letter is on its way the child looks up at the sky, also at night with a lantern.
    const waits = s.state === 'waiting' && !talks, glance = now % 9
    person(art, c, look, u, v, gives ? gives.face : pose === 'look' || waits && glance < 6 ? 4 : waits ? 6 : age < 4 && act?.way !== 'mail' ? 4 : toward(near[0], near[1], u, v), t, { pose: pose || (waits && glance > 6.5 ? 'jump' : s.kite && !talks && now % 12 < 3 ? 'wave' : null), age: since, scale: .82 })
    if (late && s.state !== 'sent') {
      art.rect(u - 6, v - 11, 12, 9, '#7a4d63'); art.rect(u - 5, v - 11, 10, 8, '#c98aa0'); art.rect(u - 5, v - 8, 10, 1, '#f3d5dc')
      art.rect(u + 8, v - 9, 6, 8, INK); art.rect(u + 9, v - 8, 4, 6, '#ffe79a')
    }
    // On his sleeve; while he tells of it, held up for everybody to see.
    if (s.button) button(art, u + 7, v - 8, t, 1.1)
    if (s.button && pose === 'jump') button(art, u + 19, v - 30, t, 2.4)
    if (s.state === 'found' && !s.kite) kite(art, u - 13, v - 12, t)
    if (s.call && !art.talking) onTop(c, () => callMark(art, u, v + 5, t))
  }])
  if (s.kite) {
    // Off it climbs, and the letter follows up the string.
    const k = soft(clamp(age / 3)), x = u + mix(8, 52, k) + sin(t * .8) * 7 * k, y = v + mix(-20, -72, k) + sin(t * 1.3) * 4 * k, up = clamp((age - 3) / 2.6)
    objects.push([v + 1, () => {
      c.save(); c.globalAlpha = .8; c.strokeStyle = '#f4f1e4'; c.lineWidth = 1; c.beginPath(); c.moveTo(u + 5, v - 14); c.quadraticCurveTo(u + 14, v - 40 * k - 14, x, y + 9); c.stroke(); c.restore()
      kite(art, x, y, t)
      if (age > 2.6 && up < 1) letter(art, mix(u + 5, x, up), mix(v - 14, y + 9, up))
      else letter(art, x + 5, y + 21)
    }])
  } else if (taker) {
    const hers = turned(...taker, u, v).keeps, mine = turned(u, v, ...taker).keeps
    const [x, y] = arc([u + hers[0] * .82, v + hers[1] * .82 - 1], [taker[0] + mine[0], taker[1] + mine[1] - 1], soft(clamp((age - ASKED) / (GIVEN - ASKED))), 14)
    if (age < KEPT + AWAY * .7) objects.push([9000, () => letter(art, x, y)])
  }
}
// It flew all night with the letter: asleep at the door of the cheese cellar, a sailor's button at its foot.
const asked = new Set()
function tiredBird(art, c, objects, form, t, ids) {
  const [u, v] = at(44, 16), key = ids[form]
  if (!asked.has(form)) { asked.add(form); art.loadWild?.([form]).catch(() => asked.delete(form)) }
  if (!art.imgs[key + 'Idle']?.bounds) return
  objects.push([v, () => {
    if (art.imgs[key + 'Sleep']) art.sprite(key, u, v, 0, 'Sleep', fit(art, key, 30), t * .5, false, true)
    else lying(art, c, key, u, v, 0, fit(art, key, 30), t, 5)
    button(art, u + 15, v + 4, t, 1.8); drawEmote(c, EMOTES.sleep, u, v, t, 24)
  }])
}
// k: its size. A glint now and then, so that it is seen in the grass.
const button = ({ oval, rect }, x, y, t, k = 1.5) => {
  oval(x, y, 3.2 * k, 3 * k, INK); oval(x, y, 2.4 * k, 2.2 * k, '#ffd45e'); oval(x, y, 1.7 * k, 1.5 * k, '#e9ae34')
  for (const [a, b] of [[-1, -1], [1, -1], [-1, 1], [1, 1]]) rect(x + a * .7 * k - .5, y + b * .6 * k - .5, 1, 1, INK)
  if (t % 2.4 < .5) { const g = sin(t % 2.4 / .5 * PI) * 3 * k; rect(x + 2 * k - .5, y - 2 * k - g, 1, g * 2, '#fffbe0'); rect(x + 2 * k - g, y - 2 * k - .5, g * 2, 1, '#fffbe0') }
}
// Taken down from the tree, the kite sails down to whoever got it.
function kiteDown(art, objects, act, now, t, players) {
  const age = now - act.at, p = players?.[act.seat]?.pos
  if (age > 2.6 || !p) return
  const [u, v] = act.from, k = soft(clamp(age / 1.7)), x = mix(u, p[0], k) + sin(k * PI * 2) * 13, y = mix(v, p[1] - 38, k)
  objects.push([9000, () => { kite(art, x, y, t); letter(art, x + 5, y + 21) }])
}
// While Granny Mian finishes the blanket the loom runs by itself: the shuttle, the bar and a ball that
// grows smaller. The loom of rooms/ranch.js stands at (252, 143).
function weaving(art, objects, t) {
  const [pose, age] = gesture('weaver', t)
  if (pose !== 'weave' && pose !== 'done') return
  // Then the blanket slips off the loom and hangs there until they carry it away.
  const fall = pose === 'done' ? 1 : clamp((age - 3.2) / .7), long = 38 * fall * fall
  if (fall) {
    objects.push([144, () => {
      art.rect(219, 107, 66, long + 2, '#7b5a86'); art.rect(220, 108, 64, long, '#c59ad0'); art.rect(220, 108, 64, 2, '#d9b7e2')
      for (let k = 0; k < 6; k++) art.rect(225 + k * 10, 108, 3, long, '#fff1d0')
      for (let k = 0; k < 16; k++) art.rect(221 + k * 4, 108 + long, 1.6, 3, '#fff1d0')
    }])
    return
  }
  const x = 252, y = 143, way = sin(t * 5), bar = abs(cos(t * 5)) * 4, r = mix(8, 3, clamp(age / 3.2)), roll = x - 52 + sin(t * 2.5) * 5
  objects.push([y + .4, () => {
    art.rect(x - 28, y - 37 + bar, 57, 2, '#d9a066'); art.line(x - 28, y - 32, x + way * 26, y - 32, '#fff6e0', 1)
    art.oval(x + way * 26, y - 32, 6, 2.6, INK); art.oval(x + way * 26, y - 32, 5, 1.8, '#c9603f')
    art.line(x - 30, y - 30, roll, y - r, '#f4ecdc', 1)
    art.oval(roll, y - r, r + 1, r + 1, INK); art.oval(roll, y - r, r, r, '#f4ecdc')
    art.line(roll - cos(t * 6) * r * .7, y - r - sin(t * 6) * r * .7, roll + cos(t * 6) * r * .7, y - r + sin(t * 6) * r * .7, '#c9b99a', 1)
  }])
}
// At home: they look up when somebody comes close; the dairywoman goes on stirring.
const AT_HOME = new Set(['farm_weaver', 'farm_shepherd', 'farm_dairy'])
function atWork(art, c, s, u, v, near, t) {
  const close = hypot(near[0] - u, near[1] - v) < 62, busy = s.id === 'farm_dairy' && (!art.talking || t % 7 < 3)
  person(art, c, art.dressed(s.trainer, s.outfit), u, v, close ? toward(near[0], near[1], u, v) : 0, t, { pose: busy && (!close || toward(near[0], near[1], u, v) < 2) ? 'stir' : null })
  if (s.call && !art.talking) onTop(c, () => callMark(art, u, v, t))
}
// Two of the flock stop on the road to the lake and will go no further (scene 8).
function uneasy(art, c, objects, t, now, ids) {
  for (const [n, x, y] of [[0, 54, 24], [1, 52, 24]]) {
    const [u, v] = at(x, y), near = watcher(u, v), k = (now + n * 1.7) % 7, step = k < 1.6 ? k / 1.6 : k < 2.2 ? 1 : k < 3 ? 1 - (k - 2.2) / .8 : 0
    objects.push([v, () => {
      art.sprite(ids.mareep, u + step * 15 + (k > 1.6 && k < 2.2 ? sin(t * 40) : 0), v, k < 3 ? 6 : 2, k < 1.6 || k > 2.2 && k < 3 ? 'Walk' : 'Idle', 1, t + n, false, true)
      if (n && k > 1.6 && k < 3 && hypot(near[0] - u, near[1] - v) < 190) drawEmote(c, EMOTES.question, u + step * 15, v, t, 27)
    }])
  }
}

// The old dog and the ewe are what one came for: no hint lies on them, while others may be covered a little.
const whole = (u, v) => [u - 17, v - 30, u + 17, v + 3]
const atLamb = (trip, players, z) => {
  const s = trip.spots.find(q => q.id === 'ranch_sheep'), [u, v] = s ? at(s.x, s.y) : [0, 0]
  return !!s && (players || []).some(p => p?.pos && p.region === z && hypot(p.pos[0] - u, p.pos[1] - v) < NEAR_LAMB)
}
export function draw(art, c, objects, trip, view, t, ids, players) {
  if (!trip.ranch) return
  const now = clock(trip, t), acts = trip.ranch.acts, seen = (u, v, m = 90) => u > view.x - m && v > view.y - 30 && u < view.x + view.w + m && v < view.y + view.h + 110
  readActs(art.acts, t)
  const onto = s => acts.blanket?.id === s.id ? acts.blanket : null
  const caught = trip.spots.some(s => s.id === 'ranch_fraud' && s.mood === 'caught')
  for (const s of trip.spots) {
    // Suzuno waits in the rain with an umbrella; she herself is drawn like any other trainer.
    if (s.id === 'farm_reins' && s.rain) { const [u, v] = at(s.x, s.y); if (seen(u, v)) objects.push([v + .5, () => parasol(art, u - 2, v + 3, t, '#7a9a56', '#f1ead0')]) }
    if (!OWN.has(s.id)) continue
    const [q, w] = at(s.x, s.y), u = q + (s.flee ? 0 : stepAside(s.id, q, w, players, s.z, t)), up = s.flee || s.state === 'together' || !STEPS.has(s.id) ? 0 : stepBack(s.id, u, w, players, s.z, t, s.id === 'ranch_fraud' ? 42 : 16)
    // In the rain the old ewe lies under the roof of the shed behind her.
    const dry = s.rain && s.id === 'farm_ewe' ? 20 : 0, v = w - up - dry, near = watcher(u, v)
    if (s.id === 'farm_dog') { if (!acts.strap && seen(u, v)) labels.keepFree(whole(u, v)); if (acts.strap || seen(u, v)) dog(art, c, objects, s, u, v, near, t, now, ids, acts.strap, trip.ranch.hour + (now - trip.ranch.t) / HOUR, acts.strap ? stepBack('dog_runs', ...at(...acts.strap.path[0]), players, s.z, t) : 0); continue }
    if (s.id === 'ranch_fraud' && s.flee) { pair(art, c, objects, s, u, v, near, t, now); continue }
    if (!seen(u, v)) continue
    if (s.id === 'ranch_sheep') labels.partner(u, v).forEach(labels.keepFree)
    else if (s.id !== 'farm_kite') labels.keepFree(s.id === 'farm_ewe' ? whole(u, v) : labels.resident(u, v))
    if (s.id === 'ranch_fraud') labels.keepFree(labels.resident(u + 25, v + 5)) // Xiaomang beside him
    if (s.id === 'ranch_fraud') pair(art, c, objects, s, u, v, nearest(players, s.z, u, v, near), t, now, up, u - q, atLamb(trip, players, s.z), layingNow(trip, t)?.id === 'ranch_sheep')
    else if (s.id === 'ranch_sheep') objects.push([v, () => lamb(art, c, s, u, v, near, t, now, ids, caught, onto(s), trip.ranch.beside)])
    else if (s.id === 'farm_ewe') objects.push([v, () => ewe(art, c, s, u, v, near, t, now, ids, acts.strap, onto(s))])
    else if (AT_HOME.has(s.id)) { if (s.id === 'farm_weaver') weaving(art, objects, t); objects.push([v, () => atWork(art, c, s, u, v, near, t)]) }
    else if (s.id === 'farm_kid') kid(art, c, objects, s, u, v, near, t, now, trip, players)
    else objects.push([v, () => { // caught by its string below the crown of the big tree
      const x = u + s.high[0], y = v + s.high[1] + sin(t * 2) * 1.5
      art.line(u - 26, v - 80, x, y - 8, '#f4f1e4', 1); kite(art, x, y, t)
      // In reach: the ring lies round the kite, not on the grass below.
      if (!art.talking && hypot(near[0] - u, near[1] - v) < s.reach) { c.save(); c.globalAlpha = .75 + sin(t * 5) * .2; c.strokeStyle = '#ffe58a'; c.lineWidth = 1.6; c.beginPath(); c.ellipse(x, y + 4, 17, 21, 0, 0, 7); c.stroke(); c.restore() }
    }])
  }
  const child = trip.spots.find(s => s.id === 'farm_kid')
  if (child?.bird && seen(...at(44, 16))) tiredBird(art, c, objects, child.bird, t, ids)
  bird.handing(art, c, objects, trip, ids, t)
  if (acts.bird) bird.flight(art, c, objects, acts.bird, now, t, ids, trip.eggs?.scene?.cast)
  if (acts.suzuno) crossing(art, objects, acts.suzuno, now, t)
  if (acts.pay) coins(art, objects, acts.pay, now, players, 33 * TILE + 12, 29 * TILE + 12, false)
  if (acts.refund) coins(art, objects, acts.refund, now, players, 33 * TILE + 12, 29 * TILE + 12, true)
  if (acts.kite) kiteDown(art, objects, { ...acts.kite, from: [59 * TILE - 6, 31 * TILE - 38] }, now, t, players)
  if (trip.ranch.uneasy) uneasy(art, c, objects, t, now, ids)
}
