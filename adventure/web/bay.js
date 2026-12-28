// Shipwreck Bay's story: huts on fire, Gyarados and its beam, three groups of captive Magikarp,
// grunts, villagers, rain and camera moves. Everything comes from trip.bay (bay_view in
// bay_story.py) in server time. This page first syncs to that clock, then draws by elapsed seconds,
// so both players, both cameras and anyone reconnecting see the same moment. Sprites are in
// bay_art.js. World coordinates, 24 px per tile.
import * as A from './bay_art.js'
import { bakedFlame, bakedHut } from './sprite_bakery.js'
export { wear } from './maps/shipwreck_bay_story.js'
import { drawEmote, EMOTES } from './emotes.js'
import { orangeTag } from './town.js'
import { beam } from './lighting.js'
import { oneScreen, playsHere, running } from './world/ear.js'
import { onTop } from './world/on_top.js'
import { nearBy } from './world/watcher.js'

const T = 24, px = v => v * T + 12
const mix = (a, b, k) => a + (b - a) * k
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const ease = k => { k = clamp(k); return k * k * (3 - 2 * k) }
const hash = n => { const v = Math.sin(n * 91.7 + 13.1) * 43758.5453; return v - Math.floor(v) }
export const heading = (dx, dy) => (Math.round(Math.atan2(-dx, dy) * 4 / Math.PI) + 8) % 8
const WEST = 'bay_west', MAST = 'bay_mast', EAST = 'bay_east'
// Grunt looks; talk.js uses the same table to find a speaker.
export const GRUNTS = { [WEST]: 14, [MAST]: 14, [EAST]: 15 }
// Spots drawn here, skipped by the generic code in life.js.
export const owns = key => key === 'bay' || key.startsWith('bay_') || key.startsWith('hold_')
export const HUTS = [[45, 28], [51, 28], [57, 28], [43, 35], [59, 34]]

// ---- Clock ----
let offset = null
const known = new WeakSet()
export function clock(b, t) {
  if (b.now !== undefined && !known.has(b)) {
    known.add(b)
    const d = t - b.now
    // Jump when far off (just arrived, tab resumed); otherwise drift slowly, so that network jitter
    // does not make motion stutter.
    offset = offset === null || Math.abs(d - offset) > .6 ? d : offset + (d - offset) * (d < offset ? .35 : .06)
  }
  return t - (offset ?? t)
}

// ---- Things that walk by themselves ----
// A new target is walked to, never jumped to. Two cameras at the same instant advance it once.
const movers = new Map()
function glide(key, x, y, speed, t, snap = 300) {
  let m = movers.get(key)
  if (!m || t < m.t || t - m.t > 2 || Math.hypot(m.x - x, m.y - y) > snap) movers.set(key, m = { x, y, t, face: 0, moving: false })
  const dt = Math.min(.1, t - m.t), dx = x - m.x, dy = y - m.y, d = Math.hypot(dx, dy), step = Math.min(d, speed * dt)
  if (dt > 0) {
    if (d > .01) { m.x += dx / d * step; m.y += dy / d * step }
    m.moving = d > 1.5
    if (m.moving) m.face = heading(dx, dy)
    m.t = t
  }
  return m
}
// Position after far pixels along a polyline given in tiles.
function along(path, far) {
  for (let n = 1; n < path.length; n++) {
    const [x0, y0] = path[n - 1].map(px), [x1, y1] = path[n].map(px), d = Math.hypot(x1 - x0, y1 - y0)
    if (far <= d) return { x: mix(x0, x1, far / d), y: mix(y0, y1, far / d), face: heading(x1 - x0, y1 - y0), done: false }
    far -= d
  }
  const [x, y] = path.at(-1).map(px)
  return { x, y, face: 0, done: true, over: far }
}
const length = path => path.slice(1).reduce((n, p, k) => n + Math.hypot(p[0] - path[k][0], p[1] - path[k][1]) * T, 0)

// ---- Sprites: a chosen frame, nothing below the waterline ----
function body(art, c, key, anim, x, y, { face = 0, frame = 0, scale = 1, sink = 0, flip = 1 } = {}) {
  let im = art.imgs[key + anim], size = art.sheets[key + anim]
  if (!im?.bounds) { im = art.imgs[key + 'Idle']; size = art.sheets[key + 'Idle'] }
  if (!im?.bounds) return
  const [w, h, n] = size, rows = Math.floor(im.height / h), row = Math.min((8 - face) % 8, rows - 1)
  const k = ((Math.floor(frame) % n) + n) % n
  // Copy rows only down to the waterline instead of clipping.
  const { mid, bottom } = im.bounds, tall = Math.min(h, bottom - sink / scale)
  if (tall <= 0) return
  c.drawImage(im, k * w, row * h, w, tall, Math.round(x - mid * scale), Math.round(y - tall * scale * flip), w * scale, tall * scale * flip)
}
const put = (c, im, x, y, k = 1) => c.drawImage(im, x - im.width / 4 * k, y - im.height / 2 * k, im.width / 2 * k, im.height / 2 * k)
function shine(c, color, x, y, r, alpha) {
  if (alpha <= .01) return
  c.globalAlpha *= alpha
  c.drawImage(A.glow(color), x - r, y - r, r * 2, r * 2)
  c.globalAlpha /= alpha
}
function ripple(c, x, y, r, alpha, w = 1) {
  if (alpha <= .02) return
  c.beginPath(); c.ellipse(x, y, r, r * .34, 0, 0, 7); c.lineWidth = w; c.strokeStyle = `rgba(226,248,255,${alpha.toFixed(2)})`; c.stroke()
}
// Splash from entering the water or struggling. age in seconds; seed picks the direction.
function splash(art, c, x, y, age, size = 1, seed = 1) {
  if (age < 0 || age > .9) return
  for (let k = 0; k < 9; k++) {
    const a = (hash(k + seed) - .5) * 2.4, v = (34 + hash(k * 3 + seed) * 40) * size
    const u = x + Math.sin(a) * v * age * .9, w = y - v * age * 1.5 + 92 * size * age * age
    if (w < y + 2) art.rect(u, w, size > .8 && k % 3 ? 3 : 2, size > .8 ? 3 : 2, k % 2 ? '#e8f9ff' : '#8fd4ea')
  }
  ripple(c, x, y, 5 * size + age * 26 * size, .8 - age * .85, 1.5)
}
const TAIL = { magikarp: 'wild_magikarp', gyarados: 'wild_gyarados' }
function swimmer(art, c, x, y, face, scale, t, hop = 0) {
  if (hop <= 0) { art.oval(x, y, 9 * scale, 3.4 * scale, '#0d2f5a55'); body(art, c, TAIL.magikarp, 'Walk', x, y, { face, frame: t * 8, scale, sink: 7 * scale }); ripple(c, x, y, (6 + (t * 1.3 % 1) * 8) * scale, .5 * (1 - t * 1.3 % 1)) }
  else { art.oval(x, y, 7 * scale, 2.6 * scale, '#0d2f5a66'); body(art, c, TAIL.magikarp, 'Walk', x, y - hop, { face, frame: t * 14, scale }) }
}

// ---- Huts ----
const FIRES = {
  burning: [[-27, -58, 'm'], [6, -74, 'l'], [33, -52, 'm'], [-9, -36, 's'], [-40, -34, 's'], [44, -30, 's']],
  collapsed: [[16, -30, 'l'], [37, -26, 'm'], [-4, -42, 'm'], [50, -4, 's'], [-38, -34, 's'], [26, 2, 's']],
  charred: [[-22, -6, 's'], [25, -4, 's']],
}
const CAUGHT = [[-24, -66, 's'], [20, -58, 's']]
const SMOKE = { burning: [9, 1], collapsed: [11, 1.25], charred: [5, .6] }
// Rain puts the fires out one by one: seconds after it starts until hut n begins to fade.
// When each hut is out after the first drops: the two by the water first, then along the street.
export const DRENCH = [3.8, 4.6, 5.4, .8, 2]
function flames(c, list, x, y, t, size, seed) {
  if (size <= .02) return
  list.forEach(([dx, dy, kind], k) => {
    if (!A.hasFlame(kind)) return
    const im = A.flame(kind), [w, h] = A.FLAMES[kind]
    const f = Math.floor(t * 11 + k * 5 + seed * 3) % A.FRAMES, s = size * (1 + Math.sin(t * 3 + k * 2) * .06)
    c.drawImage(im, f * w, 0, w, h, Math.round(x + dx - w * s / 2), Math.round(y + dy - h * s + 2), w * s, h * s)
  })
}
function smoke(c, kind, x, y, t, n, strength, seed, tall = 96) {
  const im = A.puff(kind), before = c.globalAlpha
  for (let k = 0; k < n; k++) {
    const a = (t * (.16 + hash(seed) * .03) + k / n) % 1, r = 7 + a * 20
    c.globalAlpha = before * clamp(Math.min(a * 5, (1 - a) * 1.3)) * strength
    c.drawImage(im, x + Math.sin(a * 5 + k * 2 + seed) * 7 + a * a * 40 + (hash(k + seed) - .5) * 34 - r, y - a * tall - r, r * 2, r * 2)
  }
  c.globalAlpha = before
}
// How strongly hut n burns: 1 fully, 0 out.
function heat(b, now, n) {
  if (!FIRES[b.houses[n]]) return 0
  const s = b.scene
  return s?.kind === 'rain' ? 1 - clamp((now - s.at - 3.2 - DRENCH[n]) / 1.6) : 1
}
// The hut as it looks now, or a similar one while prepare() bakes it. A busy sprite worker may need
// seconds for the first one, and a village without houses is worse than a short stall: after LATE
// they are painted here, one per frame.
const LATE = .4
let lacking = null
function overdue(t) {
  if (lacking === null || t < lacking || t - lacking > 5) lacking = t
  if (t - lacking < LATE) return false
  lacking = t - LATE + .012
  return true
}
const shown = []
function hutState(b, now, n) {
  // Switch to the soaked look as each fire dies, or the whole row would change when the rain ends.
  const state = FIRES[b.houses[n]] && heat(b, now, n) < .35 ? 'out' : b.houses[n]
  if (A.hasHut(n, state)) return shown[n] = state
  // Until it is baked, the hut stays as it was; never another state that happens to be there.
  return A.hasHut(n, shown[n]) ? shown[n] : undefined
}
export function hutPicture(b, now, n) {
  const state = hutState(b, now, n), im = state && A.hut(null, n, state)
  return im ? [im, -A.HUT.x / 2, 4 - A.HUT.y / 2, im.width / 2, im.height / 2] : null
}
function house(art, c, b, now, t, n, x, y) {
  const sheet = art.imgs['world-houses']
  if (!sheet) return
  let state = hutState(b, now, n)
  if ((!state || shown[n] !== b.houses[n] && !FIRES[b.houses[n]]) && !A.hasHut(n, b.houses[n]) && overdue(t)) state = b.houses[n]
  if (!state) return // nothing under the entry fade
  const age = now - b.houseAt[n], hit = b.houseAt[n] > 0 && age >= 0 && age < 1.6 && FIRES[b.houses[n]]
  const fire = heat(b, now, n)
  const im = A.hut(sheet, n, state), k = .5, shake = hit ? Math.sin(age * 60) * 2.4 * (1 - age / 1.6) : 0
  const before = c.globalAlpha
  c.drawImage(im, x - A.HUT.x * k + shake, y + 4 - A.HUT.y * k, im.width * k, im.height * k)
  if (fire > .02) {
    const [puffs, dark] = SMOKE[b.houses[n]]
    c.globalCompositeOperation = 'lighter'
    shine(c, '#ff7a26', x, y - 34, 74 + Math.sin(t * 9 + n) * 4, .3 * fire)
    c.globalCompositeOperation = 'source-over'
    smoke(c, 'dark', x + 4, y - 62, t, puffs, Math.min(1, dark) * fire, n * 7 + 1, 104)
    flames(c, FIRES[b.houses[n]], x, y, t, fire, n)
    // Rising sparks.
    for (let j = 0; j < 8; j++) {
      const a = (t * (.45 + hash(j) * .3) + hash(j + n * 9)) % 1
      if (hash(j + 3) < fire) art.rect(x + (hash(j * 5 + n) - .5) * 80 + Math.sin(a * 7 + j) * 6 + a * 16, y - 30 - a * 92, 2, 2, a < .5 ? '#ffd35a' : '#ff8a35')
    }
  }
  if ((state === 'out' || state === 'saved') && (b.rained ? b.phase === 'rain' || b.houses[n] === 'out' : true)) smoke(c, 'white', x, y - 46, t * .8, 6, .62, n * 5 + 2, 70)
  if (state === 'whole' && b.save?.includes(n)) {
    // Sparks have caught on the roof: why it has to be wetted before it burns.
    smoke(c, 'dark', x + 4, y - 62, t, 4, .5, n * 7 + 1, 70)
    flames(c, CAUGHT, x, y, t, 1, n)
  }
  if (b.save?.includes(n)) onTop(c, () => {
    const v = y - 96 - Math.abs(Math.sin(t * 3)) * 4
    art.oval(x, v + 3, 7, 7, '#253342'); art.line(x, v - 9, x, v, '#253342', 7)
    art.oval(x, v + 3, 5, 5, '#7cc9e8'); art.line(x, v - 7, x, v, '#7cc9e8', 4); art.oval(x - 1.5, v + 2, 1.5, 1.8, '#e8f9ff')
  })
  if (state === 'mend') for (const [dx, d] of [[-10, 0], [22, .5]]) {
    // Splinters from hammering.
    const a = (t * 1.1 + d) % 1
    art.rect(x + dx + a * 6, y - 52 + a * a * 44, 2, 1, '#ffe0ac')
  }
  if (hit) {
    // The collapse: a flash, dust to both sides, flying wood.
    c.globalCompositeOperation = 'lighter'; shine(c, '#ffd27a', x, y - 40, 120, .8 * clamp(1 - age / .5)); c.globalCompositeOperation = 'source-over'
    for (let j = 0; j < 8; j++) {
      const r = 10 + age * 22, side = j % 2 ? 1 : -1
      c.globalAlpha = before * clamp(1.2 - age) * .85
      c.drawImage(A.puff('dust'), x + side * (14 + (j >> 1) * 13 + age * 34) - r, y - 8 - (j % 3) * 7 - age * 12 - r, r * 2, r * 2)
    }
    c.globalAlpha = before
    for (let j = 0; j < 12; j++) {
      const v = (hash(j + n) - .5) * 190, u = x + v * age, w = y - 60 - (70 + hash(j * 3) * 60) * age + 190 * age * age
      if (w < y + 6) art.rect(u, w, 5, 2, j % 3 ? '#5b3a26' : '#ff9a3e')
    }
  }
  c.globalAlpha = before
}

// ---- Gyarados ----
// Mouth position relative to the feet at 2x, for the raised head and the forward sweep, facing
// left; mirrored for right.
const MOUTH = { up: [-28, -58], out: [-74, -40] }
const LOW = 46 // how deep it lies when it lowers its back beside the pier
const HOME = [51.4, 38], SHALLOW = [51.6, 36.3]
// Once the rain has fallen it is calm for good: seen half from behind, looking towards the village or out to sea.
// In all other pictures its eyes are red and its mouth is open; those are left to its anger and its long calls.
const TO_VILLAGE = 3, TO_SEA = 5
export function pose(b, now, people, t) {
  const p = posed(b, now, people, t), s = b.scene
  const calm = b.phase === 'calm' || b.phase === 'rain' && (b.step >= 1 || s?.kind === 'rain' && now - s.at > 4.4)
  if (!calm || p.roar || p.anim === 'Attack' && !p.hail) return p
  const touched = p.pet !== undefined && p.pet < 1.6, east = p.anim === 'Walk' && p.face > 4
  return { ...p, anim: p.anim === 'Walk' ? 'Walk' : 'Idle', frame: t * 5, face: east ? TO_SEA : TO_VILLAGE, sink: b.wait ? LOW : 14, lift: touched ? -9 : 0 }
}
function posed(b, now, people, t) {
  const p = { x: px(HOME[0]), y: px(HOME[1]), face: 0, anim: 'Idle', frame: t * 5, lift: 0, sink: 12, mood: 'calm' }
  const s = b.scene, age = s ? now - s.at : 0
  if (b.phase === 'before' || b.phase === 'burn') {
    p.mood = 'rage'
    const m = b.beam
    if (!m) return p
    const a = now - m.at, west = (m.a[0] + m.b[0]) / 2 < m.gx
    p.x = px(mix(m.px, m.gx, ease(a / (m.charge * .55))))
    p.lit = 0
    if (a < 0 || a > m.charge + m.sweep + m.cool) return p
    p.face = west ? 2 : 6
    const side = west ? 1 : -1, from = m.charge * .3
    if (a < from) { p.anim = 'Walk'; p.frame = t * 9; return p }
    p.anim = 'Attack'
    if (a < m.charge) {
      // Head up, light gathering in its mouth.
      p.charge = clamp((a - from) / (m.charge - from))
      p.frame = p.charge < .5 ? 1 : 0; p.lift = ease(p.charge * 1.6) * 13
      p.mouth = [p.x + MOUTH.up[0] * side, p.y + MOUTH.up[1] - p.lift]
      p.lit = p.charge * .7
    } else if (a < m.charge + m.sweep) {
      // Lunges forward and sweeps; the recoil shakes its body.
      const k = (a - m.charge) / m.sweep
      p.fire = k; p.frame = 5 + Math.floor(t * 14) % 3; p.lift = 12 - k * 4
      p.x += side * (2 + Math.sin(t * 46) * 1.3); p.lit = 1
      p.mouth = [p.x + MOUTH.out[0] * side, p.y + MOUTH.out[1] - p.lift]
      p.spot = [px(mix(m.a[0], m.b[0], k)), px(mix(m.a[1], m.b[1], k))]
    } else {
      const k = (a - m.charge - m.sweep) / m.cool
      p.frame = 8 + k * 2; p.lift = 8 * (1 - k); p.lit = .5 * (1 - k); p.vent = k
      p.mouth = [p.x + MOUTH.up[0] * side, p.y + MOUTH.up[1] - p.lift]
    }
    return p
  }
  if (b.phase === 'ready') {
    // Looks down at each child that came back, then up again, eyes still red.
    const beat = t % 7
    p.mood = 'ready'
    if (beat < 4.6) { p.face = [1, 0, 7, 0][Math.floor(beat / 1.15) % 4]; p.lift = -5; p.count = Math.floor(beat / .75) } else p.lift = 7
    return p
  }
  if (b.phase === 'rain') {
    if (b.step === 0 && s?.kind !== 'rain') {
      // Lying in the shallows, panting; then it lifts its head and turns to the village.
      const up = said.line > 0 ? ease((t - said.at) / 1.4) : 0
      if (up > .35) return { ...p, x: px(SHALLOW[0]), y: px(SHALLOW[1]), face: 3, frame: 0, sink: 16, lift: 8 * up, mood: 'spent' }
      return { ...p, x: px(SHALLOW[0]), y: px(SHALLOW[1]), face: 1, anim: 'Sleep', frame: 0, sink: 46, lift: Math.sin(t * 2.4) * 4, mood: 'spent' }
    }
    if (s?.kind === 'rain') {
      const up = ease((age - .5) / 1)
      if (age < .5) return { ...p, x: px(SHALLOW[0]), y: px(SHALLOW[1]), face: 3, frame: 0, sink: 16, lift: 8, mood: 'spent' }
      p.x = px(mix(SHALLOW[0], HOME[0], up)); p.y = px(mix(SHALLOW[1], 37, up)); if (age > 10.2) { const k = ease((age - 10.2) / 1.7); p.x = px(mix(HOME[0], 51.6, k)); p.y = px(mix(37, 38.4, k)) }
      p.roar = age > 1 && age < 3.6
      if (p.roar) { p.anim = 'Attack'; p.frame = 0; p.lift = 14 + Math.sin(t * 30) * .8 } else p.lift = age < 1 ? up * 14 : 6 * (1 - ease((age - 3.6) / 1.5))
      return p
    }
    p.x = px(51.6); p.y = px(38.4); p.face = 2
    if (b.step === 1) {
      if (s?.kind !== 'plank') return { ...p, face: 1 }
      p.x = px(mix(51.6, 50.1, ease((age - 1.4) / 2.4)))
      if (age < 4) { p.anim = 'Walk'; p.frame = t * 7 }
      if (age > 4.1 && age < 4.9) p.x -= Math.sin((age - 4.1) / .8 * Math.PI) * 6
      p.plank = age
      return p
    }
    p.x = px(50.1)
    // After a long look at him, it takes half a step back.
    if (s?.kind === 'part') { const k = ease((age - .8) / 1.5); p.x = px(mix(50.1, 51.7, k)); p.lane = k; if (k > 0 && k < 1) { p.anim = 'Walk'; p.frame = -t * 6 } } else if (b.step >= 3) { p.x = px(51.7); p.lane = 1 }
    return p
  }
  // Waiting by the pier to come along: it swims in and lowers its back to plank height. Once you
  // agree it turns into a ball of light and follows.
  if (b.wait || b.left !== undefined) {
    // Beside the pier and not beyond its end: there the box of the talk would cover it.
    const came = s?.kind === 'home' ? ease((age - .6) / 1.9) : 1
    p.x = px(mix(53.6, 50.1, came)); p.y = px(mix(41, 38.4, came)); p.face = 2
    if (came < 1) { p.anim = 'Walk'; p.frame = t * 6 }
    p.soft = came === 1; p.pet = 99
    if (b.gone) p.leave = now - b.left
    return p
  }
  // After the calm: circles beyond the pier, and comes over with its head down when someone walks
  // to the end or pats it.
  const nearest = people.reduce((d, [x, y]) => Math.min(d, Math.hypot(x - px(47), y - px(39.6))), 1e9)
  const pet = b.pet !== undefined ? now - b.pet : 99, a = t * .17
  const sendoff = s?.kind === 'sendoff'
  const goal = sendoff ? [px(49.8), px(41.4)] : nearest < 105 || pet < 5 ? [px(50.2), px(40.9)] : [px(53) + Math.cos(a) * 52, px(41.7) + Math.sin(a) * 22]
  const m = glide('dragon', ...goal, sendoff ? 90 : nearest < 105 ? 62 : 24, t)
  p.x = m.x; p.y = m.y; p.face = 2
  if (m.moving) { p.face = m.face; p.anim = 'Walk'; p.frame = t * 5 }
  if (sendoff) { p.face = 2; if (age > 1.1 && age < 3.6) { p.anim = 'Attack'; p.frame = 1; p.lift = 15 * ease((age - 1.1) * 2); p.roar = age > 1.5 && age < 3 } }
  else if (!m.moving && nearest < 105) { p.lift = -4; p.soft = true }
  else if (b.back && nearest < 330 && t % 8 < 1.9) { p.face = 2; p.anim = 'Attack'; p.frame = 1; p.lift = 13; p.hail = true }   // recognises you and looks up
  if (pet < 1.6) { p.x -= Math.sin(pet / 1.6 * Math.PI) * 10; p.lift = -7 }
  p.pet = pet
  return p
}
function dragon(art, c, p, t) {
  if (p.leave !== undefined) {
    const k = clamp(p.leave / 1.5), size = 2 * (1 - ease((k - .25) / .75)), x = mix(p.x, px(47), ease((k - .4) / .6)), y = p.y - Math.sin(k * Math.PI) * 26
    if (size > .1) { c.globalAlpha = 1 - k * .5; body(art, c, TAIL.gyarados, 'Idle', x, y, { face: TO_VILLAGE, frame: t * 5, scale: size, sink: LOW * (1 - k) * size / 2 }); c.globalAlpha = 1 }
    c.globalCompositeOperation = 'lighter'; shine(c, '#bfeaff', x, y - 20 * size, 26 + 60 * Math.sin(k * Math.PI), Math.sin(k * Math.PI)); c.globalCompositeOperation = 'source-over'
    for (let n = 0; n < 3; n++) ripple(c, p.x, p.y, 20 + n * 16 + k * 40, .7 * (1 - k), 1.5)
    return splash(art, c, p.x, p.y, p.leave, 1.6, 5)
  }
  const bob = Math.sin(t * 1.7) * 2, y = p.y, sink = Math.max(2, p.sink - p.lift + bob)
  art.oval(p.x, y + 1, 46, 13, '#0b2a4e77'); art.oval(p.x, y + 2, 32, 9, '#08203c66')
  if (p.lit > .02) { c.globalCompositeOperation = 'lighter'; shine(c, '#ff9a3e', p.x, y, 92, .55 * p.lit); c.globalCompositeOperation = 'source-over' }
  body(art, c, TAIL.gyarados, p.anim, p.x, y, { face: p.face, frame: p.frame, scale: 2, sink })
  for (let k = 0; k < 2; k++) { const a = (t * .55 + k / 2) % 1; ripple(c, p.x, y, 30 + a * 30, .62 * (1 - a), 1.5) }
  for (let k = -4; k < 5; k++) art.rect(p.x + k * 8 + Math.sin(t * 2 + k) * 2, y + 1 + Math.abs(k) * -.6 + Math.sin(t * 3 + k * 2), 6, 1, '#dff6ff')
  if (p.mood === 'rage' && p.anim === 'Idle' && t % 2.6 < 1) for (const dx of [-13, 13]) for (let k = 0; k < 3; k++) {
    // Hot breath from its nostrils.
    const a = clamp(t % 2.6 - k * .12)
    c.globalAlpha *= .6 * (1 - a); c.drawImage(A.puff('white'), p.x + dx * (1 + a * 1.6) - 5 - a * 5, y - 58 - a * 12, 10 + a * 10, 10 + a * 10); c.globalAlpha /= .6 * (1 - a) || 1
  }
  if (p.vent !== undefined) smoke(c, 'white', p.mouth[0], p.mouth[1], t * 2, 3, .5 * (1 - p.vent), 3, 26)
  if (p.mood === 'spent') { const a = t * .8 % 1; for (const d of [0, .5]) { const q = (a + d) % 1; ripple(c, p.x - 34 - q * 14, y - 8, 4 + q * 7, .5 * (1 - q)) } }
  if (p.soft && p.pet > 1.4) drawEmote(c, EMOTES.note, p.x - 44, y - 116 + sink, t, 0)
  if (p.pet < 3) drawEmote(c, EMOTES.heart, p.x - 44, y - 116 + sink - p.pet * 5, t, 0)
  if (p.hail) { drawEmote(c, EMOTES.heart, p.x - 44, y - 116 + sink, t, 0); const a = t * .8 % 1; ripple(c, p.x, y, 34 + a * 44, .8 * (1 - a), 2) }
}
function roar(c, x, y, t) {
  for (let k = 0; k < 4; k++) {
    const a = (t * 1.3 + k / 4) % 1
    c.beginPath(); c.arc(x, y, 14 + a * 88, 0, 7); c.lineWidth = 3 * (1 - a) + .5; c.strokeStyle = `rgba(226,246,255,${(.55 * (1 - a)).toFixed(2)})`; c.stroke()
  }
}

// ---- Beam ----
const lanePoint = (m, k) => [px(mix(m.a[0], m.b[0], k)), px(mix(m.a[1], m.b[1], k))]
// Shadow on the ground: shown while charging as a warning, leaving scorch marks afterwards.
function telegraph(art, c, m, now) {
  const a = now - m.at, end = m.charge + m.sweep
  if (a > m.charge * .22 && a < end) {
    const k = clamp((a - m.charge * .22) / (m.charge * .5)), [x0, y0] = lanePoint(m, 0), [x1, y1] = lanePoint(m, 1)
    c.lineCap = 'round'
    c.beginPath(); c.moveTo(x0, y0); c.lineTo(mix(x0, x1, ease(k)), mix(y0, y1, ease(k)))
    c.lineWidth = 24; c.strokeStyle = `rgba(24,10,14,${(.2 + .2 * k).toFixed(2)})`; c.stroke()
    c.lineWidth = 17; c.strokeStyle = `rgba(255,120,44,${(.16 + .14 * Math.abs(Math.sin(a * 7))).toFixed(2)})`; c.stroke()
    c.lineCap = 'butt'
    if (a < m.charge) {
      const beat = a * 2.2 % 1
      c.beginPath(); c.ellipse(x0, y0, 22 * (1.2 - beat * .7), 9 * (1.2 - beat * .7), 0, 0, 7); c.lineWidth = 2; c.strokeStyle = '#ffcf6a'; c.stroke()
      // Arrows show the direction of the sweep.
      const d = Math.hypot(x1 - x0, y1 - y0), ux = (x1 - x0) / d, uy = (y1 - y0) / d
      for (let n = 1; n < 5; n++) {
        const q = (n + a * 3 % 1) / 5, x = mix(x0, x1, q), y = mix(y0, y1, q)
        if (q < k) { c.beginPath(); c.moveTo(x - ux * 4 - uy * 5, y - uy * 4 + ux * 5); c.lineTo(x + ux * 3, y + uy * 3); c.lineTo(x - ux * 4 + uy * 5, y - uy * 4 - ux * 5); c.lineWidth = 2; c.strokeStyle = '#ffe2a0cc'; c.stroke() }
      }
    }
  }
  const burnt = a - m.charge
  if (burnt > 0) for (let n = 0; n < 7; n++) {
    const q = n / 6, since = burnt - q * m.sweep
    if (since < 0 || since > 5) continue
    const [x, y] = lanePoint(m, q)
    if (m.house === null) { splash(art, c, x, y, since, 1.7, n + 2); splash(art, c, x + 5, y, since - .12, 1.2, n + 9); ripple(c, x, y, 6 + since * 12, .7 - since * .6, 2); continue }
    c.globalAlpha = clamp((5 - since) / 2); c.drawImage(A.scorch(), x - 11, y - 5, 22, 10); c.globalAlpha = 1
    if (since < 1.6) flames(c, [[0, 2, 's']], x, y, now, .9 * (1 - since / 1.6), n)
  }
}
function shot(art, c, m, p, now, t) {
  if (p.charge !== undefined) {
    // Motes gather into its mouth, brighter and brighter.
    const [x, y] = p.mouth, k = p.charge
    c.globalCompositeOperation = 'lighter'
    shine(c, '#ffb347', x, y, 14 + k * 34, .4 + k * .6); shine(c, '#fff3c8', x, y, 5 + k * 13 + Math.sin(t * 40) * 1.5, 1)
    c.globalCompositeOperation = 'source-over'
    for (let n = 0; n < 12; n++) { const q = 1 - (t * 1.6 + hash(n)) % 1, a = n * 2.4 + t, r = 8 + q * 46; art.rect(x + Math.cos(a) * r, y + Math.sin(a) * r * .8, 2, 2, n % 3 ? '#ffd35a' : '#fff6d8') }
    return
  }
  if (p.fire === undefined) return
  const [x0, y0] = p.mouth, [x1, y1] = p.spot, k = p.fire, w = Math.min(1, k * 9) * Math.min(1, (1 - k) * 9) * (1 + Math.sin(t * 60) * .12)
  c.lineCap = 'round'
  for (const [wide, color] of [[24, '#ff6a2233'], [16, '#ff8a2e88'], [10, '#ffc04ae0'], [5, '#fffbe2']]) {
    c.beginPath(); c.moveTo(x0, y0); c.lineTo(x1, y1); c.lineWidth = Math.max(.5, wide * w); c.strokeStyle = color; c.stroke()
  }
  c.lineCap = 'butt'
  c.globalCompositeOperation = 'lighter'
  shine(c, '#fff0b8', x0, y0, 26, w); shine(c, '#ff9a3e', x1, y1, 58, .9 * w); shine(c, '#fff3c8', x1, y1, 24, w)
  c.globalCompositeOperation = 'source-over'
  // Impact: sparks and splinters, or a column of water.
  for (let n = 0; n < 16; n++) {
    const q = (t * 2.4 + hash(n * 7)) % 1, a = (hash(n) - .5) * 2.6, v = 26 + hash(n * 3) * 44
    const x = x1 + Math.sin(a) * v * q * 1.3, y = y1 - Math.cos(a) * v * q * 1.4 + 46 * q * q
    if (m.house === null) art.rect(x, y, 3, 3, n % 2 ? '#e8f9ff' : '#8fd4ea')
    else if (n % 4) art.rect(x, y, 2, 2, n % 2 ? '#ffe27a' : '#ff8a35')
    else art.rect(x, y, 5, 2, '#4a2f20')
  }
}

// ---- Captive Magikarp ----
// Each has its own rhythm of flopping and resting. Returns the jump height.
function flop(t, k, hard = 1) {
  const a = (t * .42 + k * .37) % 1
  return a > .58 ? { hop: 0, tired: true, frame: 0 } : { hop: Math.abs(Math.sin(a / .58 * Math.PI * 4)) * 7 * hard * (1 - a * .8), tired: false, frame: t * 9 + k * 3 }
}
function captive(art, c, x, y, t, k, scale, hard = 1, sink = 0) {
  const f = flop(t, k, hard)
  body(art, c, TAIL.magikarp, f.tired ? 'Idle' : 'Hurt', x + (f.tired ? 0 : Math.sin(t * 26 + k) * 1.2), y - f.hop, { face: k % 2 ? 2 : 6, frame: f.tired ? t * 2 + k : f.frame, scale, sink })
  return f
}
// Where each group enters the water and the way home, in tiles.
const RELEASE = {
  [WEST]: { from: [[18.3, 34.2], [19, 34.5], [19.8, 34.1]], into: [18.4, 36.7], path: [[18.4, 36.7], [19.5, 41.5], [36, 43.4], [46.5, 43], [50.6, 40]], first: 0 },
  [MAST]: { from: [[41.5, 39.4], [42.1, 39.5]], into: [43.6, 40.3], path: [[43.6, 40.3], [44.2, 42.4], [47.6, 42.8], [50.6, 40]], first: 3 },
  [EAST]: { from: [[59.9, 37]], into: [56.3, 38.2], path: [[56.3, 38.2], [54.6, 39.4], [52.6, 40.2]], first: 5 },
}
const HOP = .95, SWIM = 84, LOOK = 2.4
const WAIT = [45.5, 39.45]      // the smallest one waits in the water by the pier

const cuts = (site, now) => site.work ? [Math.min(3, site.work[0]), now - site.work[1]] : [0, 9]
function westNet(art, c, objects, site, now, t) {
  const x = px(19), y = px(34) + 8, [cut, since] = cuts(site, now), tug = since < .5 ? Math.sin(since * 40) * 2.5 * (1 - since * 2) : 0
  const posts = [[x - 52, y - 2], [x + 50, y + 2], [x + 6, y - 34]], ends = [[x - 38, y - 1], [x + 38, y - 2], [x + 5, y - 32]]
  if (site.state === 'gone') return
  const tied = site.state === 'guard' || site.state === 'held'
  objects.push([y - 36, () => stake(posts[2], tied && cut < 3)])
  objects.push([y - 3, () => stake(posts[0], tied && cut < 1)])
  objects.push([y + 1, () => stake(posts[1], tied && cut < 2)])
  function stake([u, v], loop) { A.stake(art, u, v, true); if (!loop) { art.line(u, v - 9, u + 4, v - 1, '#e0bd83', 1.5); art.line(u + 4, v - 1, u + 11, v + 1, '#e0bd83', 1.5) } }
  // Whoever cuts the ropes stands in front of the net, the man who guards it behind.
  objects.push([y - 10, () => {
    art.oval(x, y + 1, 44, 9, '#6f4d2f55')
    if (!tied) {
      c.drawImage(A.flatNet(), x - 44, y - 13, 84, 24)
      for (const [dx, dy] of [[-40, 4], [32, 6], [8, -14]]) { art.line(x + dx, y + dy, x + dx + 7, y + dy - 3, '#e0bd83', 1.5); art.line(x + dx + 7, y + dy - 3, x + dx + 13, y + dy + 1, '#e0bd83', 1.5) }
      return
    }
    const shake = [0, 1, 2].map(k => captive(art, c, x + tug + [-20, 1, 21][k], y - [3, 9, 4][k], t, k, 1.2))
    const swell = shake.reduce((n, f) => n + f.hop, 0) / 21
    // With every rope cut the net gives way on that side and lies lower.
    const lower = cut * 7, off = [0, 7, 2][Math.min(2, cut)]
    c.drawImage(A.net(), x - 42 + tug + off, y - 42 - swell * 5 + lower, 84, 46 + swell * 5 - lower)
    orangeTag(art, x + 30 + tug, y - 16, .9) // the same tag as on the nets at Starfall Lake and on Sprout Bio's crates
    // Ropes tied to a stake: every cut snaps one, and its ends spring apart.
    ends.forEach(([u, v], n) => {
      const [p, q] = [posts[n][0], posts[n][1] - 9], order = [0, 1, 2][n]
      if (cut <= order) {
        const taut = Math.sin(t * 13 + n) * swell * 2
        for (const [color, w] of [['#4b3526', 3.4], ['#e0bd83', 1.8]]) { c.beginPath(); c.moveTo(p, q); c.quadraticCurveTo((p + u) / 2, (q + v) / 2 + 3 + taut, u + tug, v); c.lineWidth = w; c.strokeStyle = color; c.stroke() }
      } else if (order === cut - 1 && since < .45) for (let k = 0; k < 7; k++) art.rect((p + u) / 2 + (hash(k) - .5) * 60 * since, (q + v) / 2 - 40 * since * hash(k + 4) + 60 * since * since, 3, 1, '#f3dfb0')
    })
  }])
}
function mastCage(art, c, objects, site, now, t, bang) {
  if (site.state === 'gone') return
  const x = px(41.9), y = px(39.7), [cut, since] = cuts(site, now), tied = site.state !== 'free'
  const jolt = since < .5 ? Math.sin(since * 44) * 3 * (1 - since * 2) : bang < .35 ? Math.sin(bang * 60) * 2.2 * (1 - bang / .35) : 0
  const sway = Math.sin(t * .9) * 1.8 + jolt, top = [px(41.9), px(36.75)]
  objects.push([px(37.4), () => c.drawImage(A.mast(), px(41.9) - 113, px(36.75) - 28, 134, 96)])
  objects.push([y + 4, () => {
    art.oval(x, y + 5, 27, 7, '#0b2a4e66')
    A.chain(art, top[0], top[1], x + sway, y - 40)
    const u = x + sway, v = y - 40
    c.drawImage(A.cageBack(), u - 27, v, 54, 48)
    if (tied) for (const k of [0, 1]) captive(art, c, u + [-10, 11][k], y + 1 - k * 5, t + (bang < .5 ? 3 : 0), k + 3, 1.08, .8)
    // The cage door opens a little with each pry and swings wide on the third.
    const open = tied ? cut * .3 : 1, w = 41 * (1 - open * .82)
    c.drawImage(A.cageDoor(), u - 20 - open * 5, v + 8 + open * 2, w, 35)
    c.drawImage(A.cageFront(), u - 27, v, 54, 48)
    // The lower half is under water.
    c.globalAlpha *= .5; art.rect(u - 28, y - 3, 56, 11, '#2a6c88'); c.globalAlpha /= .5
    for (let k = -3; k < 4; k++) art.rect(u + k * 8 + Math.sin(t * 2 + k) * 2, y - 4 + Math.sin(t * 3 + k * 2) * .8, 5, 1, '#c8f0ff')
    const r = t * .7 % 1; ripple(c, u, y, 22 + r * 14, .5 * (1 - r))
    if (tied && since < .5) for (let k = 0; k < 6; k++) art.rect(u + 8 + (hash(k) - .5) * 70 * since, v + 20 - 40 * since * hash(k + 2) + 80 * since * since, 2, 2, '#ffe27a')
  }])
}
function eastBarrel(art, c, objects, site, now, t) {
  if (site.state === 'gone') return
  const x = px(60), y = px(37.5) + 4, [cut, since] = cuts(site, now), tied = site.state !== 'free'
  const f = flop(t, 5), jolt = since < .5 ? Math.sin(since * 40) * 2 * (1 - since * 2) : tied && !f.tired ? Math.sin(t * 24) * 1.1 : 0
  objects.push([y, () => {
    art.oval(x + 2, y, 21, 6, '#00000038')
    if (!tied) {
      // The emptied barrel lies on its side, its stone behind it: beside it is where one stands to help.
      c.drawImage(A.stone(), x + 12, y - 33, 34, 22)
      c.save(); c.translate(x + 4, y - 6); c.rotate(1.2); c.drawImage(A.barrel(), -19, -26, 38, 40); c.restore()
      art.oval(x - 12, y + 4, 15, 4, '#5a8aa066')
      return
    }
    c.drawImage(A.barrelBack(), x - 19 + jolt, y - 40, 38, 40)
    // The smallest one shows only half its body, pushing upwards.
    body(art, c, TAIL.magikarp, 'Hurt', x - 6 + jolt, y - 30 - f.hop * .9, { face: 2, frame: f.tired ? 0 : t * 9, scale: .95, sink: 9 })
    c.drawImage(A.barrel(), x - 19 + jolt, y - 40, 38, 40)
    const slide = [0, 12, 24][Math.min(2, cut)] + (since < .3 ? -Math.sin(since / .3 * Math.PI) * 3 : 0)
    c.drawImage(A.stone(), x - 5 + slide * .7 + jolt, y - 49 - Math.max(0, f.hop - 2) * .5 + slide * .25, 29, 19)
    if (!f.tired && f.hop > 4) for (let k = 0; k < 4; k++) art.rect(x + (hash(k + Math.floor(t * 6)) - .5) * 34, y - 40 - hash(k * 3 + Math.floor(t * 6)) * 12, 2, 2, '#bfeaff')
    if (since < .4) for (let k = 0; k < 5; k++) art.rect(x + slide + (hash(k) - .5) * 60 * since, y - 30 + 60 * since, 3, 2, '#b9bfba')
  }])
}

// ---- The six Magikarp: 0-2 west beach, 3-4 broken mast, 5 the smallest, east shore ----
// Whoever swims from one side of the pier to the other goes round its head, not over the planks.
export function roundPier(at, goal) {
  const east = v => v > px(47), side = at && east(at.x)
  if (!at || side === east(goal[0])) return goal
  return [px(at.y < px(41.4) === side ? 48.4 : 45.6), px(41.8)]
}
// Where the others gather beside the pier: so far from the shore that nobody leaps over dry sand.
const CROWD = [[45.4, 39.1], [44.3, 39.5], [45.9, 40.2], [43.6, 39.3], [44.8, 40.6]]
function carps(art, c, objects, b, now, t, D, people) {
  const calm = b.phase === 'calm', fed = b.feed !== undefined ? now - b.feed : 99
  const near = people.some(([x, y]) => Math.hypot(x - px(46.4), y - px(36.6)) < (b.gone ? 190 : 100)), group = b.carp || b.gone
  for (const [key, site] of Object.entries(b.sites)) {
    const r = RELEASE[key]
    if (site.state === 'guard' || site.state === 'held') continue
    r.from.forEach((start, n) => {
      const k = r.first + n, small = k === 5, scale = small ? .72 : .95
      if (small && b.carp) {
        // Your companion sees it waiting by the pier and jumps in to circle it.
        if (D && D.leave === undefined && b.wait && b.child === 'magikarp' && (near || b.scene?.kind === 'home')) {
          const a = t * 1.5, x = D.x + Math.cos(a) * 62, y = D.y + 6 + Math.sin(a) * 19
          objects.push([y, () => swimmer(art, c, x, y, heading(-Math.sin(a), Math.cos(a) * .3), scale, t, Math.max(0, Math.sin(t * 2.3)) ** 3 * 16)])
        }
        return
      }
      // Round the calm one they swim to and fro behind it and on its right: its head, on the left, stays free.
      const free = D && (calm || b.step >= 1), turn = t * .55 + k * 1.047, angle = free ? Math.sin(turn) * 1.55 : turn, way = free ? Math.sign(Math.cos(turn)) || 1 : 1
      const home = D ? [D.x + (b.step >= 1 && !calm ? 26 : 0) + Math.cos(angle) * (free ? 50 + k % 3 * 11 : 56), D.y + 9 + Math.sin(angle) * (free ? 19 : 15)] : [px(51.4) + Math.cos(angle) * 62, px(41) + Math.sin(angle) * 20]
      const age = site.freed !== undefined ? now - site.freed - n * .45 : 1e9
      // Just freed: into the water and home. The smallest one stops halfway and looks back.
      if (age < 60 && !calm) {
        const [sx, sy] = start.map(px), [ex, ey] = r.into.map(px)
        if (age < HOP) {
          const q = clamp(age / HOP), x = mix(sx, ex, q), y = mix(sy, ey, q)
          objects.push([Math.max(sy, y) + 2, () => { art.oval(x, y, 7, 2.5, '#0000002e'); body(art, c, TAIL.magikarp, 'Attack', x, y - Math.sin(q * Math.PI) * 30, { face: heading(ex - sx, ey - sy), frame: q * 14, scale }) }])
          return
        }
        let far = (age - HOP) * SWIM, look = false
        const all = length(r.path)
        if (small) { const stop = all * .5; if (far > stop) { const wait = (far - stop) / SWIM; look = wait < LOOK; far = look ? stop : far - LOOK * SWIM } }
        const p = along(r.path, far), wet = age - HOP
        if (!p.done || p.over < 70) {
          const q = p.done ? ease(p.over / 70) : 0, x = mix(p.x, home[0], q), y = mix(p.y, home[1], q)
          objects.push([y, () => { splash(art, c, ex, ey, wet, small ? .7 : 1, k); swimmer(art, c, x, y, look ? 5 : p.done ? heading(home[0] - p.x, home[1] - p.y) : p.face, scale, t + k)
            if (look) drawEmote(c, EMOTES.heart, x, y - 24, t, 0) }])
          return
        }
      }
      let goal = home, speed = 70, hop = 0, wave = 0, tag = 0
      if (small && b.phase === 'rain' && b.step === 0 && b.scene?.kind !== 'rain') goal = [px(SHALLOW[0] - 1.6), px(SHALLOW[1] + .5)]        // tucked under its chin
      else if (small && (calm || b.phase === 'rain' && b.step >= 2)) goal = [px(WAIT[0]) + Math.cos(t * 1.3) * 15, px(WAIT[1]) + Math.sin(t * 1.3) * 5]
      else if (calm && group && (near && (k < 4 || b.gone) || fed < 5)) goal = CROWD[k].map(px)
      const at = glide('carp' + k, ...roundPier(movers.get('carp' + k), goal), fed < 5 ? 130 : speed, t, 420)
      if (calm && (small || group)) {
        // They hop when you come near, and leap one after another when fed.
        const beat = small && near ? (t * .55 + .2) % 1 : fed < 4.6 ? ((fed - .5 - (k % 5) * .22) / 1.05) : b.gone && near && !at.moving ? (t * .4 + k * .23) % 1 : -1     // when the big one left with you, the others greet you with jumps
        const q = beat < 0 ? -1 : fed < 4.6 ? beat % 1 : beat / .5
        if (q >= 0 && q < .62 && (fed >= 4.6 || beat < 4)) { hop = Math.sin(q / .62 * Math.PI) * (fed < 4.6 ? 32 : 20); wave = q }
        else if (q >= .62 && q < 1) wave = q
        if (fed < 4.6 && fed > 1) tag = EMOTES.heart; else if ((small || b.gone) && near) tag = b.day > 0 ? EMOTES.note : EMOTES.heart
      }
      const face = at.moving ? at.face : hop ? (k % 2 ? 2 : 6) : small ? 4 : heading(-Math.sin(angle) * way, Math.cos(angle) * .3 * way)
      objects.push([at.y, () => {
        swimmer(art, c, at.x, at.y, face, scale, t + k * .7, hop)
        if (wave > .6 && wave < 1) splash(art, c, at.x, at.y, (wave - .6) * 1.6, .8, k)
        if (tag && (small || k % 2 === 0)) drawEmote(c, tag, at.x, at.y - 22 - hop, t, 0)
      }])
    })
  }
  if (fed < .8) {
    // Scattered fish food.
    const from = people.reduce((a, p) => !a || Math.hypot(p[0] - px(46), p[1] - px(36)) < Math.hypot(a[0] - px(46), a[1] - px(36)) ? p : a, null) || [px(46), px(36)]
    objects.push([1e5, () => { for (let k = 0; k < 9; k++) { const q = clamp(fed / .6 - k * .03); if (q < 1) art.rect(mix(from[0], px(43.8 + hash(k) * 2.2), q), mix(from[1] - 18, px(38.4 + hash(k + 5) * 1.2), q) - Math.sin(q * Math.PI) * 26, 2, 2, k % 2 ? '#f0c868' : '#b5793c') } }])
  }
}

// ---- Grunts ----
const EXIT = {
  [WEST]: [[19, 34], [20.6, 32.7], [23.2, 32.6], [25, 29.5], [27.4, 26.6], [27.6, 21], [27.6, 17]],
  // Round the bow of the wreck, which lies across columns 28 to 38.
  [MAST]: [[39, 39], [40, 37.4], [39, 35], [40, 33], [40, 31], [38.4, 29], [36, 28.8], [30, 28.4], [27.6, 25], [27.6, 17]],
}
const DOOR = [[38.5, 36.3], [39, 35], [40, 33], [40, 31], [38.4, 29], [36, 28.8], [30, 28.4], [27.6, 25], [27.6, 17]]
const BOAT = [[56.6, 39.3], [56.5, 41], [54.4, 44.4], [54.2, 49]]
const reach = nearBy
const toward = (p, x, y) => heading(p[0] - x, p[1] - y)
function grunt(art, c, objects, b, key, now, t, people) {
  const site = b.sites[key], look = GRUNTS[key], [x, y] = { [WEST]: [px(19), px(33)], [MAST]: [px(39.6), px(39)], [EAST]: [px(58.8), px(38)] }[key]
  const leaving = site.leave !== undefined ? now - site.leave : -1
  if (site.state !== 'guard' && site.leave === undefined) return
  if (site.leave !== undefined && site.leave !== -1) {
    if (key === EAST) return      // their leader leaves by boat, see dinghy
    const p = along(EXIT[key], Math.max(0, leaving - .25) * 74), a = clamp(p.done ? 1 - p.over / 60 : 1)
    if (a > 0) objects.push([p.y, () => { c.globalAlpha *= a; art.hero(look, p.x, p.y, p.face, t * 9, .95); c.globalAlpha /= a; if (leaving < 2.2) drawEmote(c, EMOTES.alert, p.x, p.y - 30, t, 0) }])
    return
  }
  const lost = site.leave === -1, who = reach(people, x, y, lost ? 400 : 78)
  const face = who ? toward(who, x, y) : { [WEST]: 0, [MAST]: 6, [EAST]: 6 }[key]
  objects.push([y, () => {
    art.hero(look, x, y, face, null, key === EAST ? 1.04 : .95)
    if (lost) { for (const d of [0, .5]) { const a = (t * .9 + d) % 1; art.rect(x + 9 + d * 5, y - 27 + a * 9, 2, 3, '#a8e4ff') } return }
    if (key === WEST) {
      // Twirling a loop of rope.
      const a = t * 7, u = x + 8 + Math.sin(a) * 1.5
      art.line(x + 6, y - 12, u, y - 33, '#4b3526', 2.6); art.line(x + 6, y - 12, u, y - 33, '#e0bd83', 1.3)
      for (const [w, color] of [[3, '#4b3526'], [1.6, '#e0bd83']]) { c.beginPath(); c.ellipse(u + Math.cos(a) * 3, y - 37, 13, 4.5, Math.sin(a) * .16, 0, 7); c.lineWidth = w; c.strokeStyle = color; c.stroke() }
      art.oval(u + Math.cos(a) * 14, y - 37 + Math.sin(a) * 4.5, 2, 2, '#fff0c8')
    } else if (key === MAST) {
      // Beating the cage with a stick.
      const q = clubbing(t), a = q < .18 ? mix(-1.5, .25, q / .18) : mix(.25, -1.5, ease((q - .18) / .5))
      const u = x + 7, v = y - 11, e = [u + Math.cos(a) * 21, v + Math.sin(a) * 21]
      art.line(u, v, ...e, '#2f1c12', 4); art.line(u, v, ...e, '#a06c3e', 2.2)
      if (q > .16 && q < .34) for (let k = 0; k < 5; k++) { const r = 5 + (q - .16) * 50, z = k * 1.25; art.line(e[0] + 3 + Math.cos(z) * r * .5, e[1] + Math.sin(z) * r * .5, e[0] + 3 + Math.cos(z) * r, e[1] + Math.sin(z) * r, '#fff0a8', 1.6) }
    } else {
      // Tossing and catching a coin.
      const q = t * .85 % 1, h = Math.sin(Math.min(1, q / .8) * Math.PI) * 26, w = 1 + Math.abs(Math.cos(t * 17)) * 2.4
      art.rect(x - 8 - w / 2 - .5, y - 17 - h, w + 1, 5, '#5b3d10'); art.rect(x - 8 - w / 2, y - 16.5 - h, w, 4, '#ffd95a')
      if (h > 23) { art.rect(x - 11, y - 16 - h, 7, 1, '#fff8d0'); art.rect(x - 8, y - 19 - h, 1, 7, '#fff8d0') }
    }
  }])
}
const clubbing = t => t * .62 % 1
// The boat on the east shore: once beaten, the leader jumps in and leaves the bay with the crew.
function dinghy(art, c, objects, b, now, t) {
  const site = b.sites[EAST], gone = site.leave !== undefined && site.leave !== -1 ? now - site.leave : -1
  if (site.state !== 'guard' && site.leave === undefined) return
  const [sx, sy] = [px(58.8), px(38)], [bx, by] = BOAT[0].map(px), walk = 1.1, jump = .5
  if (gone >= 0 && gone < walk + jump) {
    const q = clamp(gone / walk), h = clamp((gone - walk) / jump), x = h ? mix(px(58), bx + 6, h) : mix(sx, px(58), q), y = h ? mix(px(38.9), by - 6, h) : mix(sy, px(38.9), q)
    objects.push([y + 12, () => art.hero(GRUNTS[EAST], x, y - Math.sin(h * Math.PI) * 15, heading(bx - sx, by - sy), t * 9, 1.04)])
  }
  const sail = gone - walk - jump - .4, p = along(BOAT, sail > 0 ? Math.min(sail * 58, sail * sail * 34) : 0)
  if (p.y > px(47.6)) return
  const x = p.x, y = p.y + Math.sin(t * 1.9) * 1.2
  objects.push([y + 6, () => {
    art.oval(x, y + 8, 31, 8, '#0b2a4e66')
    if (sail > 0) for (let k = 0; k < 5; k++) { const a = (t * .9 + k / 5) % 1; ripple(c, x + (k % 2 ? 5 : -5), y + 2 - a * 34, 8 + a * 16, .6 * (1 - a)) }
    art.hero(14, x - 12, y + 6, sail > 0 ? 0 : 6, null, .9)
    if (gone >= walk + jump) art.hero(GRUNTS[EAST], x + 11, y + 5, 0, null, .98)
    c.drawImage(A.boat(), x - 30, y - 13, 60, 28)
    if (sail > 0) { const a = Math.sin(t * 6) * .5; art.line(x + 26, y - 3, x + 38 + a * 8, y + 13, '#2b1b16', 3.4); art.line(x + 26, y - 3, x + 38 + a * 8, y + 13, '#8a5a34', 1.8) }
    else { art.line(x + 27, y - 4, x + 34, y - 10, '#e0bd83', 1.4) }
  }])
}
function doorman(art, c, objects, b, now, t, people) {
  if (b.phase === 'before' || b.phase === 'burn') {
    if (!b.hold) return
    const [x, y] = DOOR[0].map(px), who = reach(people, x, y, 78)
    objects.push([y, () => art.hero(14, x, y, who ? toward(who, x, y) : 0, null, .95)])
    return
  }
  // With all three groups freed, the guard at the hatch runs as well.
  const last = Math.max(...Object.values(b.sites).map(s => s.freed ?? -1e9)), age = now - last
  if (last < 0 || age > 14) return
  const p = along(DOOR, Math.max(0, age - .8) * 78)
  if (!p.done) objects.push([p.y, () => art.hero(14, p.x, p.y, p.face, age > .8 ? t * 9 : null, .95)])
}

// ---- Villagers ----
const calling = (art, x, y, t) => { const v = y - 46 - Math.abs(Math.sin(t * 4)) * 5; art.rect(x - 4, v - 2, 8, 17, '#253342'); art.rect(x - 3, v - 1, 6, 15, '#ffda4a'); art.rect(x - 3, v + 8, 6, 2, '#253342') }
function cloth(art, c, x, y, t) {
  // A white cloth waved overhead.
  const a = Math.sin(t * 6), u = x + 7 + a * 3, v = y - 32
  art.line(x + 5, y - 13, u, v, '#f1c9a0', 2.6)
  c.beginPath(); c.moveTo(u, v)
  for (let k = 0; k <= 5; k++) c.lineTo(u + k * 3.6, v - 5 + Math.sin(t * 9 - k * .9) * (1 + k * .7))
  for (let k = 5; k >= 0; k--) c.lineTo(u + k * 3.6, v + 7 + Math.sin(t * 9 - k * .9) * (1 + k * .7))
  c.closePath(); c.fillStyle = '#ffffff'; c.fill(); c.lineWidth = 1; c.strokeStyle = '#8fa2ad'; c.stroke()
}
function pail(art, c, x, y, full, t) {
  art.rect(x - 4, y - 7, 9, 8, '#35281f'); art.rect(x - 3, y - 6, 7, 6, '#9a683c'); art.rect(x - 3, y - 4, 7, 1, '#c8d0d2')
  if (full) { art.rect(x - 3, y - 7, 7, 2, '#7cc9e8'); if (t * 5 % 1 < .4) art.rect(x + 5, y - 5 + (t * 5 % 1) * 12, 1, 2, '#a8e4ff') }
}
// A beam of old ship's timber on the shoulder, along the way they walk.
function beamOf(art, x, y, face) {
  const side = face % 4 !== 0, half = side ? 21 : 8, tilt = side ? 1.5 : -5, v = y - 25
  art.line(x - half, v + tilt, x + half, v - tilt, '#3b2718', 6); art.line(x - half, v + tilt, x + half, v - tilt, '#9a6a40', 4)
  art.line(x - half + 2, v + tilt - 1, x + half - 2, v - tilt - 1, '#c08c58', 1)
}
function villager(art, c, objects, b, s, now, t, people) {
  const burning = b.phase === 'before' || b.phase === 'burn', wet = b.scene?.kind === 'rain' && now - b.scene.at > 5 || b.phase === 'rain' && b.rained
  const base = [px(s.x), px(s.y)], look = art.dressed(s.trainer, s.outfit), near = reach(people, ...base, 66)
  let goal = base, speed = s.id === 'bay_aunt' && b.save ? 130 : 74, load = -1
  if (s.id === 'bay_man' && burning && !near) {
    // Draws water at the well, runs to the fire, throws it, runs back.
    const lap = t * .16 % 1, k = lap < .42 ? lap / .42 : lap < .52 ? 1 : lap < .92 ? 1 - (lap - .52) / .4 : 0
    goal = [mix(px(50.1), px(48.6), k), mix(px(33.2), px(31), k)]; speed = 90; load = lap < .46 ? 1 : 0
    s.pour = lap >= .42 && lap < .52
  }
  const m = glide(s.id, ...goal, speed, t), at = [m.x, m.y]
  const table = s.part === 'supper' && !m.moving && !near
  const face = m.moving ? m.face : table ? toward([px(58), px(37)], ...at) : near ? toward(near, ...at) : s.id === 'bay_elder' && b.phase !== 'burn' ? toward([px(51.4), px(39)], ...at) : burning ? toward([px(51.4), px(39)], ...at) : 0
  const cheer = wet && !b.scene?.done && t % 1.1 < .45 ? Math.sin(t % 1.1 / .45 * Math.PI) * 6 : 0
  objects.push([m.y, () => {
    const [x, y] = at
    art.hero(look, x, y - cheer, face, m.moving ? t * 10 : null, .95)
    if (s.id === 'bay_aunt' && !m.moving && (burning || b.back || wet) && !near) cloth(art, c, x, y - cheer, t)
    if (s.id === 'bay_man') {
      if (load >= 0) pail(art, c, x + 9, y - 1, load, t)
      if (s.pour) for (let k = 0; k < 8; k++) { const a = (t * 2.2 + k / 8) % 1; art.rect(x - 12 - a * 24, y - 12 - Math.sin(a * Math.PI) * 9 + a * 12, 3, 2, k % 2 ? '#bfeaff' : '#7cc9e8') }
      if (s.part === 'night') pail(art, c, x + 11, y, 1, 0)
      if (s.part === 'mend' && !near && !m.moving) hammering()
    }
    if (s.id.startsWith('bay_folk')) {
      if (s.load) beamOf(art, x, y, face)
      else if (s.part === 'mend' && !near && !m.moving) hammering()
    }
    function hammering() {
        // Swinging a hammer at the boards.
        const q = t * 1.5 % 1, a = q < .25 ? mix(-2.3, -.2, q / .25) : mix(-.2, -2.3, ease((q - .25) / .6)), u = x + 6, v = y - 13
        art.line(u, v, u + Math.cos(a) * 12, v + Math.sin(a) * 12, '#a06c3e', 2.4); art.rect(u + Math.cos(a) * 12 - 3, v + Math.sin(a) * 12 - 3, 7, 5, '#4b555b')
        if (q > .22 && q < .4) for (const d of [-1, 0, 1]) art.line(u + 14, v - 2, u + 19, v - 2 + d * 5, '#ffe27a', 1.4)
    }
    if (s.id === 'bay_elder') {
      // Smoking a pipe; counts the fish as they return.
      const side = face > 0 && face < 4 ? -1 : 1
      if (face !== 4) { art.rect(x + (side > 0 ? 3 : -8), y - 15, 6, 2, '#4a2c1a'); art.rect(x + (side > 0 ? 8 : -9), y - 18, 3, 5, '#6d4426'); smoke(c, 'white', x + side * 9, y - 19, t * .7, 3, .5, 5, 20) }
      if (b.phase === 'ready') {
        const n = Math.min(6, 1 + Math.floor(t % 7 / .75))
        art.rect(x - 25, y - 51, 51, 15, '#22324a'); art.rect(x - 24, y - 50, 49, 13, '#f6fbff'); art.rect(x - 1, y - 37, 3, 3, '#f6fbff')
        for (let k = 0; k < 6; k++) { const u = x - 19 + k * 8, on = k < n; art.oval(u, y - 43.5, 2.8, 2, on ? '#ef6a3a' : '#c9d3da'); art.rect(u + 2, y - 45.5, 2, 4, on ? '#ffd35a' : '#c9d3da') }
      }
    }
    if (cheer || b.back && b.phase === 'calm' && !near && t % 5 < 2.4) drawEmote(c, EMOTES.heart, x, y - 30 - cheer, t, 0)
    if (s.call && !art.talking) onTop(c, () => calling(art, x, y, t))
  }])
}

// ---- The small fire at the crossroads ----
// Water flying from whoever sprays or throws it.
function spray(art, from, x, y, since, wide = 0) {
  for (let k = 0; k < 16 + wide; k++) {
    const q = clamp(since * 3 - k * .09 * 16 / (16 + wide)), side = (k * 7 % 9 / 4 - 1) * wide
    if (q > 0 && q < 1) art.rect(mix(from[0], x + side, q), mix(from[1] - 12, y, q) - Math.sin(q * Math.PI) * 17, 3, 3, k % 3 ? '#9fe0f5' : '#e8f9ff')
  }
}
function campfire(art, c, objects, b, now, t, people) {
  const x = px(46), y = px(32), [n, at] = b.fireWork || [0, -9], since = now - at
  if (!b.fire && b.phase === 'calm' && b.day > 0) return
  objects.push([y, () => {
    const drown = b.scene?.kind === 'rain' ? 1 - clamp((now - b.scene.at - 4) / 1.6) : 1
    const left = b.fire ? (3 - Math.min(3, n)) / 3 * drown : 0
    const im = left || b.phase === 'before' ? A.hay() : A.ashes()
    c.drawImage(im, x - im.width / 2, y + 8 - im.height)
    if (left) {
      c.globalCompositeOperation = 'lighter'; shine(c, '#ff7a26', x, y - 8, 46, .35 * left); c.globalCompositeOperation = 'source-over'
      smoke(c, 'dark', x, y - 22, t, 4, .7, 4, 54)
      flames(c, [[-13, -8, 's'], [3, -24, 'm'], [13, -6, 's'], [-3, -36, 's']], x, y, t, .45 + left * .6, 2)
    }
    if (since < 1.4) smoke(c, 'white', x, y - 10, t * 1.6, 5, .8 * (1 - since / 1.4), 6, 46)
    if (since < .7) {
      spray(art, reach(people, x, y, 90) || [x - 40, y], x, y - 6, since)
    }
  }])
}

// ---- Frame entry points ----
// people: player positions in this region. Returns Gyarados as of now, for overlay and lights.
let wanted = false
export function stage(art, c, objects, trip, view, people, t, minutes, front) {
  const b = trip.bay
  if (!b) return null
  if (b.phase === undefined) { hold(art, c, objects, b, t); return null }
  if (!wanted) { wanted = true; art.loadWild(['gyarados', 'magikarp'], ['Walk', 'Idle', 'Attack', 'Hurt', 'Sleep']).catch(() => { wanted = false }) }
  const now = clock(b, t), { x, y, w, h } = view, D = b.gone && !(b.left !== undefined && now - b.left < 1.5) ? null : pose(b, now, people, t)
  prepare(art, b)
  const seen = (u, v, r = 90) => u > x - r && u < x + w + r && v > y - 20 && v < y + h + 150
  if (b.beam && (!b.scene || b.scene.kind === 'intro' || b.scene.kind === 'guard')) objects.push([-1e6, () => telegraph(art, c, b.beam, now)])
  HUTS.forEach(([i, j], n) => {
    const u = i * T + 12, v = j * T + 21
    if (!seen(u, v)) return
    const p = hutPicture(b, now, n)
    if (p) front?.(v, p[0], u + p[1], v + p[2], p[3], p[4])
    // Flames and smoke above the roof hide people too. The fire burns on: only a soft spot opens (world/reveal.js).
    if (heat(b, now, n) > .3) front?.(v, null, u - 46, v - 150, 92, 100)
    objects.push([v, () => house(art, c, b, now, t, n, u, v)])
    const wet = b.wet?.find(w => w[0] === n)
    if (wet && now - wet[2] < .9) objects.push([v + .1, () => onTop(c, () => spray(art, reach(people, u, v - 40, 130) || [u - 50, v], u, v - 44, now - wet[2], 22))])
  })
  if (seen(px(51), px(32))) { objects.push([px(32) + 4, () => c.drawImage(A.well(), px(51) - 24, px(32) - 42, 48, 54)]); objects.push([px(33) + 6, () => c.drawImage(A.rack(), px(54.5) - 28, px(33) - 34, 56, 46)]) }
  campfire(art, c, objects, b, now, t, people)
  // Whoever walks behind the burning straw shows through its flames, as behind the houses.
  if (b.fire) front?.(px(32), null, px(46) - 24, px(32) - 74, 48, 82)
  if (seen(px(19), px(34), 120)) westNet(art, c, objects, b.sites[WEST], now, t)
  const bang = b.sites[MAST].state === 'guard' ? (clubbing(t) - .16) / .62 : 9
  if (seen(px(41), px(39), 120)) mastCage(art, c, objects, b.sites[MAST], now, t, bang < 0 ? 9 : bang)
  if (seen(px(60), px(38), 120)) eastBarrel(art, c, objects, b.sites[EAST], now, t)
  for (const key of [WEST, MAST, EAST]) grunt(art, c, objects, b, key, now, t, people)
  dinghy(art, c, objects, b, now, t)
  doorman(art, c, objects, b, now, t, people)
  for (const s of trip.spots) if (s.id === 'bay_aunt' || s.id === 'bay_man' || s.id === 'bay_elder' || s.id.startsWith('bay_folk')) villager(art, c, objects, b, s, now, t, people)
  if (D) {
    objects.push([D.y, () => dragon(art, c, D, t)])
    if (D.plank !== undefined || b.phase === 'rain' && b.step >= 1) {
      // The loose plank: afloat at first, then nudged to the pier with its head.
      const u = D.plank === undefined && b.step < 2 ? px(48.9) + Math.sin(t) * 3 : Math.min(px(48.9), D.x - 62), v = px(38.6)
      objects.push([v, () => { art.oval(u, v + 3, 19, 5, '#0b2a4e55'); c.drawImage(A.plank(), u - 17, v - 5 + Math.sin(t * 2), 34, 10); ripple(c, u, v + 2, 20, .4) }])
    }
    if (D.lane) objects.push([-1e5, () => { for (const s of [-1, 1]) for (let k = 0; k < 6; k++) { const a = (t * .4 + k / 6) % 1; c.globalAlpha = D.lane * (1 - a) * .7; art.rect(px(48.6) + s * (5 + a * 10), px(38.4) + a * 90, 2, 9, '#dff6ff') } c.globalAlpha = 1 }])
  }
  carps(art, c, objects, b, now, t, D, people)
  return { b, D, now }
}
function hold(art, c, objects, b, t) {
  objects.push([px(6) + 6, () => {
    const im = A.blanket(b.photo)
    c.drawImage(im, px(1) - 4, px(6) + 10 - im.height)
    if (!b.photo) { const a = t * .5 % 1; if (a < .3) { const r = Math.sin(a / .3 * Math.PI) * 4; art.rect(px(1) + 36 - r, px(6) - 3, r * 2 + 1, 1, '#fff8d0'); art.rect(px(1) + 36, px(6) - 3 - r, 1, r * 2 + 1, '#fff8d0') } }
  }])
  objects.push([px(6) + 8, () => c.drawImage(A.bell(), px(9) - 20, px(6) - 36, 40, 48)])
}

// As if the eyes fell shut before sunrise: black from .7 to 1.8 s, while the huts change (BLINK in bay_data.py).
export const blink = age => age < 0 ? 0 : ease(age / .7) * (1 - ease((age - 1.8) / .9))
// Drawn above the night tint: beam, roar, dark clouds, spray and letterbox bars. at[i] are the
// player positions, null when elsewhere.
export function overlay(art, c, stageNow, view, at, me, t) {
  if (!stageNow) return
  const { b, D, now } = stageNow, { x, y, w, h } = view, s = b.scene, age = s ? now - s.at : 0
  const shut = b.blink === undefined ? 0 : blink(now - b.blink)
  if (shut > 0) onTop(c, () => art.rect(x - 2, y - 2, w + 4, h + 4, `rgba(8,12,26,${shut.toFixed(3)})`)) // over the signs of the huts, too
  if (D && b.beam) shot(art, c, b.beam, D, now, t)
  if (D?.roar) roar(c, D.x - (D.face === 2 ? 26 : 0), D.y - 84, t)
  ;(b.hits || []).forEach((hit, i) => {
    if (hit === null || !at[i]) return
    const q = now - hit, [u, v] = at[i]
    splash(art, c, u, v, q, 1.1, i + 3)
    if (q < .7) for (let k = 0; k < 8; k++) { const a = k * .785, r = 10 + q * 30; art.line(u + Math.cos(a) * r, v - 10 + Math.sin(a) * r * .7, u + Math.cos(a) * (r + 7), v - 10 + Math.sin(a) * (r + 7) * .7, '#fff3c8', 2 * (1 - q)) }
  })
  if (s?.kind === 'rain' && age > 1.5) {
    // Dark clouds roll in from the sea before the rain falls.
    const k = ease((age - 1.5) / 2) * (1 - ease((age - 9) / 3))
    art.rect(x, y, w, h, `rgba(12,24,48,${(.34 * k).toFixed(3)})`)
    for (let n = 0; n < 9; n++) {
      const u = x + (n * .137 + .02) * w + Math.sin(t * .3 + n) * 10, r = 46 + hash(n) * 34, v = y - 22 + (n % 3) * 9 - (1 - k) * 70
      c.globalAlpha = .9 * k; c.drawImage(A.puff('dark'), u - r, v - r * .5, r * 2, r)
    }
    c.globalAlpha = 1
  }
}
// Whether a point of the picture lies under a letterbox bar: no name tag is written there.
export function barred(stageNow, view, me, together, y) {
  const s = stageNow?.b.scene
  if (!s || !s.seats.includes(me) || together && s.seats.length < 2) return false
  const age = stageNow.now - s.at, bar = view.h * .07 * ease(Math.min(age / .5, (s.span - age) / .5))
  return y < view.y + bar + 8 || y > view.y + view.h - bar - 2
}
// Letterbox bars, drawn above the rain.
// together: both halves of a shared picture. As with the camera, the scene of only one trainer then
// changes nothing.
export function bars(art, stageNow, view, me, together) {
  const s = stageNow?.b.scene
  if (!s || !s.seats.includes(me) || together && s.seats.length < 2) return
  const { x, y, w, h } = view, age = stageNow.now - s.at, k = ease(Math.min(age / .5, (s.span - age) / .5)), bar = Math.round(h * .07 * k)
  if (bar > 0) { art.rect(x, y, w, bar, '#0b1418'); art.rect(x, y + h - bar, w, bar, '#0b1418') }
}

// Night lights for fx.lighting: fire, mouth and impact glow, repaired windows.
export function lights(stageNow) {
  if (!stageNow) return []
  const { b, D, now } = stageNow, out = []
  HUTS.forEach(([i, j], n) => {
    const x = i * T + 12, y = j * T + 21, k = heat(b, now, n), state = b.houses[n]
    if (k > .1) out.push({ x, y: y - 30, r: state === 'charred' ? 50 * k : 92 * k, color: '#ff8436', flicker: true })
    else if (state === 'whole' || state === 'saved' && b.phase === 'calm' || state === 'fixed') out.push({ x: x - 27, y: y - 20, r: 30, color: '#ffbd52' }, { x: x + 27, y: y - 20, r: 30, color: '#ffbd52' })
    else if (state === 'mend') out.push({ x, y: y - 20, r: 34, color: '#ffc768', flicker: true })
  })
  if (b.fire && !(b.scene?.kind === 'rain' && now - b.scene.at > 5)) out.push({ x: px(46), y: px(32) - 8, r: 46, color: '#ff8436', flicker: true, glow: .5 })
  if (D?.mouth && D.lit) out.push({ x: D.mouth[0], y: D.mouth[1], r: 40 + D.lit * 46, color: '#ffb347' })
  if (D?.spot) out.push({ x: D.spot[0], y: D.spot[1], r: 84, color: '#ff9a3e' })
  return out
}

// ---- Camera ----
// Where cutscene cameras go: [second, how far to leave the player, tile x, tile y], interpolated.
const SHOTS = {
  intro: [[0, 0, 51, 36.4], [1, 1, 51, 36.4], [3.3, 1, 50.6, 35.6], [4.3, 1, 47, 29.6], [6.5, 1, 46.4, 29.4], [7.6, 0, 46.4, 29.4]],
  // Gyarados and the foot of the pier in one picture: the beam, the spray, and then the way is closed.
  guard: [[0, 0, 49.2, 36], [.9, 1, 49.2, 36], [3.5, 1, 49.2, 36], [4.2, 0, 49.2, 36]],
  // Gyarados, the trainers on the pier and the two lower huts in one picture; when those are out, slowly
  // up to the street. FLOOR keeps Gyarados in it.
  rain: [[0, 0, 51.4, 35], [.9, 1, 51.4, 35], [6.6, 1, 51.4, 34.6], [9.2, 1, 51, 30], [11, 1, 51, 30], [12, 0, 51, 32]],
  plank: [[0, 0, 49.6, 36.4], [1, 1, 49.6, 36.4], [4.8, 1, 49.2, 36.4], [5.6, 0, 49.2, 36.4]],
  part: [[0, 0, 49.4, 36.6], [.7, 1, 49.4, 36.6], [2.4, 1, 49.6, 36.8], [3, 0, 49.6, 36.8]],
  sendoff: [[0, 0, 48.4, 39], [1.1, 1, 48.4, 39], [3.5, 1, 48.4, 39], [4.4, 0, 48.4, 39]],
}
// In a merged view both cameras must move together or the picture splits: if the other player is
// not in this scene, neither moves. The third value: whether the story leads the camera now.
const lean = [null, null]
// The line on screen of the talk after the battle, and since when (listen, called before the camera).
// low: how far south the trainers stand, in pixels.
// far: how far apart they stand, 1 where one picture parts into two halves.
const said = { line: -1, at: 0, low: 0, far: 0 }
export function listen(talks, t, at = []) {
  const [p, q] = at
  said.far = p && q ? Math.max(Math.abs(p[0] - q[0]) / 224, Math.abs(p[1] - q[1]) / 126) : 0
  said.low = Math.max(0, ...at.filter(Boolean).map(p => p[1]))
  const line = talks.find(o => o.spot === 'bay_down')?.line ?? -1
  if (line !== said.line) { said.line = line; said.at = t }
}
// On its second line the picture goes to the burning street and comes back: [second, how far].
const TURN = [[.5, 0], [1.6, 1], [3.1, 1], [4.3, 0]], STREET = [48.5, 30.5]
function turnTo(t) {
  if (said.line < 1) return 0
  const age = t - said.at, n = TURN.findIndex(k => k[0] > age)
  return n < 1 ? 0 : ease((age - TURN[n - 1][0]) / (TURN[n][0] - TURN[n - 1][0])) * (TURN[n][1] - TURN[n - 1][1]) + TURN[n - 1][1]
}
// The lowest thing a scene must show, and the room above the feet of a trainer with a name tag.
const FLOOR = { rain: 36.4 }, HEAD = 78
export function camera(trip, me, cx, cy, t, together, h = 252) {
  const own = cy
  const b = trip?.bay, s = b?.scene
  // The lines after the victory are about the sea: lower the view so the dialogue box does not
  // cover Gyarados. It stays so below the scenes in between: when they end, the picture of the next
  // talk is there already, one for both.
  const want = (b?.phase === 'rain' || b?.ask || s?.kind === 'home') && Math.hypot(cx - px(50), cy - px(37)) < 420 ? 1 : 0, l = lean[me] ||= { k: 0, t, down: 0 }
  if (b?.now !== undefined || l.k) {
    const dt = clamp(t - l.t, 0, .1)
    // Back from a battle, or just arrived, the picture begins there.
    // Two halves never glide to one place: on the way there the same people would stand in both.
    l.k = together && said.far > 1 ? want : t - l.t > .5 && want ? 1 : clamp(l.k + (want ? dt : -dt) * 1.2)
    l.t = t
    const look = b?.phase === 'rain' && b.step === 0 ? turnTo(t) : 0
    // Before the fight, whoever stands at the very end of the pier stays above the dialogue box, too.
    const need = b?.phase === 'ready' ? clamp(said.low + 10 - h * .22 - px(37), 0, 30) : 0
    l.down += clamp(need - l.down, -40 * dt, 40 * dt)
    cx = mix(cx, px(mix(49.6, STREET[0], look)), ease(l.k)); cy = mix(cy, px(mix(37, STREET[1], look)) + l.down, ease(l.k))
  }
  if (!s || !SHOTS[s.kind] || !s.seats.includes(me) || together && s.seats.length < 2) return [cx, cy, l.k > .5]
  const age = clock(b, t) - s.at, keys = SHOTS[s.kind], n = keys.findIndex(k => k[0] > age)
  if (age < 0 || n < 1) return [cx, cy, l.k > .5]
  const p = keys[n - 1], q = keys[n], k = ease((age - p[0]) / (q[0] - p[0])), glide = mix(p[1], q[1], k), far = together && said.far > 1 ? Number(glide > 0) : glide
  let to = px(mix(p[3], q[3], k))
  if (FLOOR[s.kind]) to = Math.max(to, px(FLOOR[s.kind]) + 6 - h * .43)
  // A trainer who stands near is not cut off by the upper bar.
  const top = own - HEAD + h * .43
  if (top < to && to - top < 72) to = top
  return [mix(cx, px(mix(p[2], q[2], k)), far), mix(cy, to, far), far > .5 || l.k > .5]
}

// ---- Baking hut sprites ahead ----
// The current look and the ones it can turn into, one after the other in the sprite
// worker; done within a second of entering the bay.
const NEXT = { whole: ['burning', 'collapsed'], burning: ['collapsed', 'out', 'saved'], saved: ['fixed'], collapsed: ['out'], charred: ['out'], out: ['tent'], tent: ['frame'], frame: ['mend'], mend: ['fixed'], fixed: [] }
let baking = false
function prepare(art, b) {
  if (baking || !art.imgs['world-houses']) return
  const missing = ([n, s]) => !A.hasHut(n, s), now = b.houses.map((s, n) => [n, s]).find(missing)
  const size = !now && ['s', 'm', 'l'].find(k => !A.hasFlame(k))
  const job = now || !size && b.phase !== 'calm' && b.houses.flatMap((s, n) => NEXT[s].map(k => [n, k])).find(missing)
  if (!job && !size) return
  baking = true
  // Without the worker they are baked here on first use.
  const done = job ? bakedHut(...job).then(im => im ? A.keepHut(...job, im) : A.hut(art.imgs['world-houses'], ...job))
    : bakedFlame(size).then(im => im ? A.keepFlame(size, im) : A.flame(size))
  done.finally(() => { baking = false })
}

// ---- Tide Town: once Ampharos has the old photo, a light on the steps points north at night ----
export function northLight(art, c, buildings, minutes, t) {
  const night = clamp((Math.abs(minutes / 60 - 12) - 5) / 2)
  const tower = night > 0 && buildings.find(([, , kind]) => kind === 'tide_light')
  if (!tower) return
  const x = tower[0] * T + 30, y = tower[1] * T + 24, sway = Math.sin(t * .4) * 3
  beam(c, x, y, -Math.PI / 2 + sway / 250, 270, 64, night, '#fff3b0')
  shine(c, '#ffe88a', x, y, 26, night)
}

// ---- Sound ----
// Safe to call on every state and every frame: each cue plays once at its server time. On one screen
// only one of the two pages plays it (world/ear.js); the silent one keeps count, as it may have to go on.
const heard = new Map()
export function sounds(s, t, me, near, play, couch = oneScreen()) {
  const b = s.scene.trip?.bay, follows = running('bay', s, me, t), plays = follows && playsHere(s, me, couch)
  if (!b || b.phase === undefined) { heard.clear(); return }
  const now = clock(b, t)
  const once = (key, at, cue, volume = 1, late = .5) => {
    if (at === undefined || at === null) return
    const age = now - at
    if (age < 0 || heard.get(key) === at) return
    heard.set(key, at)
    if (plays && age < late) play(cue, volume)
  }
  const m = b.beam, far = .35 + .65 * near
  if (m) {
    once('charge', m.at + m.charge * .25, 'beamCharge', far)
    once('beam', m.at + m.charge, 'beamFire', far)
    if (m.house !== null) { const at = b.houseAt[m.house]; if (at > 0) once('fall' + m.house, at, 'houseFall', far) } else once('surge', m.at + m.charge + .1, 'splash', far)
  }
  // From the arrival on one hears what is wrong before anybody says a word: it calls out at sea, and timber falls.
  if (b.phase === 'before' && !b.scene) {
    const beat = Math.floor(now / 12) * 12
    once('far', beat, 'dragonRoar', .28 + .3 * near, 12)
    once('ruin', beat + 5, 'houseFall', .3 + .4 * near)
  }
  const act = b.scene
  if (act?.kind === 'rain') once('roar', act.at + 1, 'dragonRoar', 1)
  if (act?.kind === 'sendoff') once('roar', act.at + 1.5, 'dragonRoar', .55)
  if (act?.kind === 'home') once('home', act.at + 3, 'dragonPurr', .8)
  if (b.left !== undefined) once('left', b.left + .1, 'splash', .9)
  if (act?.kind === 'plank') once('plank', act.at + 4, 'splash', .6)
  for (const [key, site] of Object.entries(b.sites)) {
    if (site.work) once('work' + key, site.work[1], key === WEST ? 'ropeCut' : key === MAST ? 'cagePry' : 'stoneShift', .9)
    if (site.freed !== undefined) RELEASE[key].from.forEach((_, n) => once('in' + key + n, site.freed + n * .45 + HOP, 'splash', .9))
  }
  for (const [n, count, at] of b.wet || []) once('wet' + n + count, at, 'splash', .8)
  if (b.fireWork) once('douse', b.fireWork[1], 'splash', .7)
  if (b.pet !== undefined) once('pet', b.pet, 'dragonPurr', .8)
  if (b.feed !== undefined) for (let n = 0; n < 4; n++) once('feed' + n, b.feed + 1.2 + n * .8, 'splash', .8)
  // The page that plays for both also plays when the friend is hit.
  for (const i of couch ? [0, 1] : [me]) once('hit' + i, b.hits?.[i], 'splash', 1)
}
