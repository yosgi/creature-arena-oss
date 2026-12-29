// Red Rock Valley, the village without shadows: when its houses, foundations and people are there, Granny
// Fei, the fire on Ninetales' tails, the reflection in the well, Ninetales' memory, the slow vanishing, and
// an evening that belongs only to the village. Rules and words are in server/stories/valley.py; this module
// draws trip.valley with the pictures of web/maps/red_rock_valley_*.js, and advance moves time once per
// frame, so all cameras agree. Villagers have no shadow while players, Ninetales and the two who live by
// the road do: this is a clue in the story, so do not add one.
import { picture } from './map_detail.js'
import { Pix } from './maps/pix.js'
import { FEET, HIGH, SMALL, WIDE, paintBread, paintFolk, petal } from './maps/red_rock_valley_folk.js'
import { HOMES, HOUSE_PROPS, bars } from './maps/red_rock_valley_houses.js'
import { nearBy } from './world/watcher.js'
import { keepFree } from './world/labels.js'

const T = 24
const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x))
const ease = k => k * k * (3 - 2 * k)
const mix = (a, b, k) => a + (b - a) * k
const at = ([x, y]) => [x * T + 12, y * T + 12]
const hash = n => { const v = Math.sin(n * 258.32 + 15) * 732.44; return v - Math.floor(v) }

// Timetable of the vanishing in seconds, the same as in server/stories/valley.py.
const HOUSE_GAP = .95, HOUSE_TIME = 1.5, LAMPS = 5.6, PEOPLE = 7.6, GRANNY = 11, PETAL = 14.5, CARRY = 16.5, LAY = 22, RETURN = 23, FADE_END = 27
const STANDING = new Set(['live', 'odd', 'choice', 'farewell', 'fading', 'kept'])
const OWN = /^(village|well)$|^valley_/
export const owns = id => OWN.test(id)

// ---- State: the server sends it eight times a second; walking and vanishing are smoothed here
// ----
let now = -1, walkers = {}, clock = null, events = {}, stopped = 0
// The two children run round the well. While somebody says "look at the ground" they run on to the open place west
// of it and stop there, side by side (PLAYING in server/stories/valley_words.py).
const RUN = 1.15, APART = 1.1, HALT = Math.PI - APART
let ring = 0, halted = false
function advance(v, t) {
  if (t === now && clock?.v === v) return
  const dt = clamp(t - now, 0, .2), k = 1 - Math.exp(-dt * 9)
  for (const name of ['granny', 'fox']) {
    const [x, y, face, moving] = v[name], q = walkers[name]
    if (!q || now < 0 || Math.hypot(q.x - x, q.y - y) > 120) walkers[name] = { x, y, face, moving }
    else { q.x += (x - q.x) * k; q.y += (y - q.y) * k; q.face = face; q.moving = moving || Math.hypot(q.x - x, q.y - y) > 2.5 }
  }
  // The vanishing follows the local clock and is corrected only when far off.
  if (v.fade === undefined) clock = { v, start: null }
  else {
    const start = t - v.fade, held = clock?.start
    clock = { v, start: held == null || Math.abs(start - held) > .6 ? start : held + (start - held) * .02 }
  }
  for (const name of ['give', 'pet']) {
    const e = v[name]
    if (!e) delete events[name]
    else if (!events[name] || Math.abs(t - e[1] - events[name].start) > .8 || events[name].seat !== e[0]) events[name] = { seat: e[0], start: t - e[1], both: !!e[2] }
  }
  // Villagers who stand still: time has stopped for them, and they vanish in that same pose.
  if (!['choice', 'farewell', 'fading'].includes(v.phase)) stopped = t
  if (stopped === t) {
    const left = ((HALT - ring) % (2 * Math.PI) + 2 * Math.PI) % (2 * Math.PI), go = dt * RUN
    halted = !!v.look && (halted || left <= go * 2)
    if (halted) ring += Math.min(go, left < 1 ? left : 0)
    else ring += go * (v.look && left > 1.5 ? 2 : 1)
  }
  now = t
}
const elapsed = t => clock?.start == null ? 0 : t - clock.start
const fadeOf = (v, t, from, time) => v.phase === 'fading' ? 1 - clamp((elapsed(t) - from) / time) : STANDING.has(v.phase) ? 1 : 0
const houseAlpha = (v, t, n) => fadeOf(v, t, n * HOUSE_GAP, HOUSE_TIME)

// Whether the village has houses now, so that followers walk around them (same rule as valley_walls
// on the server).
export function blocked(map, trip, i, j) {
  const V = map.village, v = trip?.valley
  if (!V || !v) return false
  const up = n => STANDING.has(v.phase) && !(v.phase === 'fading' && (v.fade || 0) > n * HOUSE_GAP + HOUSE_TIME)
  if ([V.well, V.grave, V.bench, V.lamp].some(([x, y]) => x === i && y === j)) return true
  if (up(V.houses.length - 1) && ([V.oven, V.rack, [V.oven[0], V.oven[1] + 1]].some(([x, y]) => x === i && y === j) || j === V.table[1] && i >= V.table[0] && i <= V.table[0] + 2)) return true
  return V.houses.some(([x, y], n) => (j === y || j === y - 1) && Math.abs(i - x) <= 2 && (up(n) || j === y - 1 && Math.abs(i - x) === 2))
}

// ---- Evening and camera ----
// How near the camera's centre is to the village: 1 inside, falling to 0 over six tiles. Merged
// halves share a centre, so nothing jumps when they split.
export function closeness(map, [x, y]) {
  const [a, b, c, d] = map.village.rect
  const dx = Math.max((a + 1) * T - x, 0, x - c * T), dy = Math.max((b + 1) * T - y, 0, y - d * T)
  return ease(clamp(1 - Math.hypot(dx, dy) / (6 * T)))
}
// The sky for this camera, {k, sky}: k is the share of the village's evening (daylight.js mixes it
// with the hour), and weather (rain, fog) fades by 1-k.
const LONG = 1.8 // two long shadows on the ground, and none under the villagers
export function mood(map, trip, centre) {
  const v = map.village && trip?.valley
  if (!v || !STANDING.has(v.phase)) return { k: 0, sky: null }
  const k = closeness(map, centre)
  let own = 1
  let dusk = ['choice', 'farewell'].includes(v.phase) ? [.8, .42] : [1, .1]
  if (v.phase === 'fading') {
    // Evening, then the lamps go out one by one and only Ninetales' fire is left, then light at the
    // pass, then morning.
    const e = elapsed(now), night = [0, .98], pink = [1, .2]
    dusk = [.8, .42]
    const stage = (from, to, a, b) => e > from ? a.map((q, n) => mix(q, b[n], ease(clamp((e - from) / (to - from))))) : null
    dusk = (e > 22.5 ? pink : null) || stage(16, 22.5, night, pink) || stage(4, 13.5, dusk, night) || dusk
    // At the end the real hour takes over.
    own = 1 - ease(clamp((e - 22.5) / (FADE_END - 22.5)))
  }
  return { k, sky: { k: k * own, twilight: dusk[0], night: dusk[1] }, long: mix(1, LONG, k * own) }
}
// During the vanishing the camera moves by itself: to the far end of the village, along with the
// vanishing houses to the entrance, to Granny Fei, then with Ninetales to the grave, and back to
// the player.
export function eye(map, trip, own, t) {
  const v = map?.village && trip?.valley
  if (!v || v.phase !== 'fading' || !v.watch) return own
  advance(v, t)
  const e = elapsed(t), V = map.village
  const far = [11 * T, 34.6 * T], mouth = [29.6 * T, 33.6 * T], tomb = [V.grave[0] * T + 12, (V.grave[1] + 1.4) * T]
  const keys = [[0, own], [1.1, far], [2, far], [7.4, [24 * T, 34 * T]], [9.5, mouth], [CARRY, mouth], [20.5, tomb], [RETURN, tomb], [FADE_END, own]]
  for (let n = 1; n < keys.length; n++) if (e < keys[n][0]) {
    const [a, p] = keys[n - 1], [b, q] = keys[n], k = ease(clamp((e - a) / (b - a)))
    return [mix(p[0], q[0], k), mix(p[1], q[1], k)]
  }
  return own
}

// ---- Baking ----
const baked = new Map()
function sheet(key, w, h, scale, paint) {
  let im = baked.get(key)
  if (im) return im
  im = document.createElement('canvas')
  im.width = w * scale; im.height = h * scale
  const g = im.getContext('2d')
  g.imageSmoothingEnabled = false
  g.scale(scale, scale)
  const rect = (x, y, a, b, col) => { g.fillStyle = col; g.fillRect(Math.floor(x), Math.floor(y), Math.ceil(a), Math.ceil(b)) }
  const oval = (x, y, a, b, col) => { g.fillStyle = col; g.beginPath(); g.ellipse(x, y, a, b, 0, 0, 7); g.fill() }
  paint(g, rect, oval, im)
  baked.set(key, im)
  return im
}
// A small glow baked into a picture, to avoid a gradient every frame.
function halo(c, x, y, r, color, alpha = 1) {
  if (alpha <= .01) return
  const im = sheet('halo' + color, 64, 64, 1, g => {
    const q = g.createRadialGradient(32, 32, 0, 32, 32, 32)
    q.addColorStop(0, color); q.addColorStop(.45, color + '66'); q.addColorStop(1, color + '00')
    g.fillStyle = q; g.fillRect(0, 0, 64, 64)
  })
  const old = c.globalAlpha
  c.globalAlpha = old * alpha
  c.drawImage(im, x - r, y - r, r * 2, r * 2)
  c.globalAlpha = old
}
// ---- Houses and people, painted at once where a picture is needed that may not be baked yet ----
const DARK = '#472734', WOOD = '#74402f', BLOOM = ['#f0644e', '#ffa04f', '#ffd8c0', '#f0527c']
function painted(kind, v) {
  const [w, h, ax, ay, paint] = HOUSE_PROPS[kind]
  return Object.assign(sheet(kind + v, w, h, 1, g => {
    const p = new Pix(w, h, ax, ay)
    paint(p, v); g.putImageData(new ImageData(p.data, w, h), 0, 0)
  }), { ax, ay })
}
const quick = (c, kind, v, x, y, k = 1) => { const im = painted(kind, v); c.drawImage(im, x - im.ax * k, y - im.ay * k, im.width * k, im.height * k) }
const folk = (kind, view, pose = '', step = 0) => sheet(['folk', kind, view, pose, step].join(), WIDE, HIGH, 1, g => paintFolk(g, kind, view, pose, step))
// Directions 0-7 become front / side / back; the side looks right. Drawn without a shadow.
function person(c, kind, x, y, face = 0, pose = '', step = 0, scale = 1) {
  const view = face === 4 || face === 3 || face === 5 ? 'back' : face === 2 || face === 6 ? 'side' : 'front'
  c.save()
  c.translate(Math.round(x), Math.round(y) + 1)
  c.scale(view === 'side' && face === 2 ? -scale : scale, scale)
  c.drawImage(folk(kind, view, pose, step), -FEET[0], -FEET[1])
  c.restore()
}
const LOOKS = { 绯婆婆: 'granny', 阿禄: 'alu', 阿谷: 'gu', 孩子: 'kid1', 旅人: 'guest', 借住的旅人: 'guest', 石榴婶: 'auntie', 小灶: 'tinder', '@granny': 'granny', '@guest': 'guest', '@auntie': 'auntie', '@tinder': 'tinder' }
// Portrait for dialogue and journal. Returns false for anyone who is not from the village.
export function portrait(canvas, who) {
  const kind = LOOKS[who]
  if (!kind) return false
  const g = canvas.getContext('2d')
  g.imageSmoothingEnabled = false
  g.clearRect(0, 0, canvas.width, canvas.height)
  const s = canvas.width / 24, small = SMALL.has(kind) ? 2 : 0
  g.drawImage(folk(kind, 'front'), FEET[0] - 12, FEET[1] - 34 + small, 24, 24, 0, 0, 24 * s, 24 * s)
  return true
}
// The flower Granny Fei puts in a player's hair, worn throughout the village.
export function wear(c, x, y, face, scale = 1) {
  const im = sheet('worn', 11, 11, 1, (g, rect) => { rect(1, 2, 8, 5, '#5a2734'); rect(2, 1, 6, 7, '#5a2734'); rect(3, 0, 4, 9, '#5a2734'); rect(2, 6, 4, 2, '#5d8a4a'); petal(rect, 5, 4) })
  const dx = [6, 3, -2, -5, -6, -4, 2, 6][face & 7]
  c.drawImage(im, Math.round(x + dx * scale) - 5, Math.round(y - 22 * scale) - 5)
}

// ---- Ninetales ----
// Tips of the nine tails per direction, relative to the feet.
const FAN = [[0, -11, 200, 340], [2, -11, 215, 350], [5, -11, 255, 390], [6, -12, 330, 420], [0, -12, 10, 170], [-6, -12, 120, 210], [-5, -11, 150, 285], [-2, -11, 190, 325]]
const LYING = [-8, -9, 150, 262]
function tips([x, y, a, b], r, scale) {
  return Array.from({ length: 9 }, (_, k) => { const q = (a + (b - a) * k / 8) * Math.PI / 180; return [(x + Math.cos(q) * r) * scale, (y + Math.sin(q) * r) * scale] })
}
const ORDER = [4, 6, 2, 7, 1, 5, 3, 8, 0]
function flame(c, x, y, t, k, strength = 1) {
  const h = (3.6 + Math.sin(t * 9 + k * 2)) * strength, dx = Math.round(Math.sin(t * 5 + k))
  c.fillStyle = '#ff7a35'; c.fillRect(Math.round(x) - 2, Math.round(y - h * .6), 4, Math.ceil(h * .8))
  c.fillStyle = '#ffd25e'; c.fillRect(Math.round(x) - 1, Math.round(y - h), 2 , Math.ceil(h))
  c.fillStyle = '#fff6c4'; c.fillRect(Math.round(x) - 1 + (dx > 0), Math.round(y - h * .4), 1, 1)
}
function fox(art, c, ids, x, y, face, t, { moving = false, lying = false, lit = 1, strength = 1, tilt = 0, flower = false }) {
  const scale = .92, id = ids.ninetales, sheet = art.imgs[id + 'HitGround']
  c.save()
  c.translate(x, y)
  // Without sprites the stand-in has other frames; it stays on its feet.
  if (lying && sheet && art.sheets[id + 'HitGround'][0] === 40) {
    // Lying down: borrows the low frame of the faint animation and breathes gently.
    const breath = 1 + Math.sin(t * 1.5) * .03
    art.oval(0, 0, 15, 3.4, '#14263455')
    c.save(); c.scale(-scale, scale * breath); c.drawImage(sheet, 160, 0, 40, 40, -20, -27, 40, 40); c.restore()
  } else {
    if (tilt) c.rotate(tilt)
    art.sprite(id, 0, 0, face, moving ? 'Walk' : 'Idle', scale, moving ? t : t * .8, false, true)
  }
  const at = tips(lying ? LYING.map((q, n) => n === 0 ? -q : n > 1 ? 540 - q : q) : FAN[face & 7], lying ? 10 : 14, scale)
  for (let k = 0; k < Math.min(9, lit); k++) flame(c, ...at[ORDER[k]], t, k, strength)
  if (flower) c.drawImage(baked.get('worn') || (wear(c, 1e4, 1e4, 0), baked.get('worn')), (face === 2 ? -17 : 7), lying ? -8 : -14)
  c.restore()
  return at[ORDER[0]].map((q, n) => q + (n ? y : x))
}

// ---- Things on the ground ----
const put = (c, name, x, y, v = 0) => picture(c, name, x, y, v)
function blossoms(c, x0, y0, x1, y1, count, t, seed, dead) {
  for (let k = 0; k < count; k++) {
    const x = Math.round(x0 + hash(seed + k * 3) * (x1 - x0)), y = Math.round(y0 + (k + hash(seed + k * 7)) / count * (y1 - y0)), s = dead ? 0 : Math.round(Math.sin(t * 1.6 + x * .05) * .8)
    c.fillStyle = dead ? '#9a7a4b' : '#55803f'; c.fillRect(x, y - 5, 1, 6); c.fillRect(x - 2, y - 2, 2, 1); c.fillRect(x + 1, y - 3, 2, 1)
    if (dead) continue
    c.fillStyle = BLOOM[k % 4]; c.fillRect(x - 1 + s, y - 8, 3, 3); c.fillRect(x - 2 + s, y - 7, 5, 1)
    c.fillStyle = '#ffe58a'; c.fillRect(x + s, y - 7, 1, 1)
  }
}

// ---- Drawn once per camera ----
// Flat things are drawn at once, standing ones go into objects sorted by their feet v. Returns the
// lights to draw after the night tint (see glows).
const seenBy = new WeakMap()
export function draw(art, c, objects, trip, map, view, players, t, ids) {
  const v = trip?.valley, V = map?.village
  if (!v || !V) return
  advance(v, t)
  if (art.loadWild && !seenBy.has(art.imgs)) { seenBy.set(art.imgs, 1); art.loadWild(['ninetales'], ['Walk', 'Idle', 'HitGround']).catch(() => {}) }
  const { x, y, w, h } = view, shown = (u, q, r = 80) => u > x - r && u < x + w + r && q > y - 20 && q < y + h + 130
  const still = ['choice', 'farewell', 'fading'].includes(v.phase), T2 = still ? stopped : t
  const e = elapsed(t), standing = STANDING.has(v.phase)
  const layer = (z, alpha, paint) => alpha > .01 && objects.push([z, () => { const old = c.globalAlpha; c.globalAlpha = old * alpha; paint(); c.globalAlpha = old }])
  // Once something seems wrong, houses and people flicker now and then, more clearly at the choice.
  const flicker = seed => v.phase === 'choice' || v.phase === 'farewell' ? (Math.sin(t * 2.1 + seed * 1.7) > .93 ? .45 + .3 * Math.sin(t * 40) : 1) : v.phase === 'odd' && Math.sin(t * .9 + seed * 2.3) > .985 ? .7 : 1
  // Flower field
  const [fa, fb, fc, fd] = V.field, garden = fadeOf(v, t, LAMPS, 2)
  if (shown((fa + 2) * T, fb * T, 90)) {
    if (garden < 1) blossoms(c, fa * T + 4, fb * T + 10, (fc + 1) * T - 4, (fd + 1) * T, 9, t, 5, true)
    c.save(); c.globalAlpha *= garden
    if (garden > 0) { put(c, 'rv_bed', fa * T, fb * T); blossoms(c, fa * T + 4, fb * T + 10, (fc + 1) * T - 4, (fd + 1) * T - 3, 128, t, 5, false) }
    c.restore()
  }
  // Houses or foundations
  V.houses.forEach(([i, j], n) => {
    const u = i * T + 12, base = j * T + 21, o = HOMES[n]
    if (!shown(u, base, 110)) return
    const solid = houseAlpha(v, t, n)
    if (solid < 1) {
      put(c, 'rv_ruin', u, base, n)
      for (const s of [0, 1]) objects.push([base - T, () => put(c, 'rv_corner', u + (s ? 48 : -48), base - T, n * 2 + s)])
    }
    if (solid <= 0) return
    const hidden = players.some(([a, b]) => Math.abs(a - u) < o.half + 8 && b < base - 2 && b > base - o.high)
    layer(base, solid * (hidden ? .42 : 1) * flicker(n), () => {
      put(c, 'rv_home', u, base, n)
      const rect = (a, b, w, h) => { c.fillStyle = WOOD; c.fillRect(Math.round(a), Math.round(b), w, h) }
      // The figure in the first window, then the bars of all of them
      if (o.who) {
        const [wx, wy, ww, wh] = o.panes[0], mx = u + wx + ww / 2, my = base + wy, sway = o.who === 'cradle' ? Math.sin(T2 * 1.2) * 2 : o.who === 'mason' ? Math.abs(Math.sin(T2 * 3)) * -2 : Math.sin(T2 * .5 + n) * 2
        const dark = (a, b, w, h) => { c.fillStyle = '#8a4a34'; c.fillRect(Math.round(a), Math.round(b), w, h) }
        c.save(); c.beginPath(); c.rect(u + wx, my, ww, wh); c.clip()
        if (o.who === 'cradle') { c.translate(mx, my + wh - 1); c.rotate(sway * .06); dark(-6, -5, 12, 4); dark(-7, -8, 2, 5); dark(-4, -7, 5, 3) }
        else { dark(mx - 3 + sway, my + 3, 6, 5); dark(mx - 4 + sway, my + 8, 8, 7); if (o.who === 'mason') dark(mx + 4, my + 4 + sway * 2, 2, 7); if (o.who === 'cook') dark(mx + 3 + sway, my + 9, 4, 2) }
        c.restore()
      }
      for (const [a, b, w, h] of o.panes) bars(rect, u + a, base + b, w, h)
      // Kitchen smoke
      for (let k = 0; k < 5; k++) {
        const q = (T2 * .17 + k / 5 + n * .13) % 1, old = c.globalAlpha
        c.globalAlpha = old * (1 - q) * .5
        art.oval(u + o.smoke[0] + Math.sin(q * 5 + n + k) * 3 + q * 9, base + o.smoke[1] - q * 34, 2.5 + q * 5, 2 + q * 4, '#f4dcc8')
        c.globalAlpha = old
      }
    })
    // Sparks rising while it vanishes
    if (v.phase === 'fading' && solid < 1) objects.push([base + 1, () => {
      for (let k = 0; k < 26; k++) { const q = clamp((1 - solid) * 1.5 - hash(k + n) * .5); if (q > 0 && q < 1) art.rect(u + (hash(k * 3 + n) - .5) * 100 + Math.sin(q * 6 + k) * 4, base - hash(k * 7) * 74 - q * 34, q < .5 ? 2 : 1, q < .5 ? 2 : 1, k % 3 ? '#ffc56b' : '#fff0c4') }
    }])
  })
  const lamps = fadeOf(v, t, LAMPS, 1.6), folkA = seed => fadeOf(v, t, PEOPLE + hash(seed) * 1.4, 1.5) * flicker(seed + 9)
  // Lamp strings between the eaves of the three northern houses
  if (lamps > 0) for (const [a, b] of [[1, 2], [2, 5]]) {
    const x0 = V.houses[a][0] * T + 12 + 54, x1 = V.houses[b][0] * T + 12 - 54, y0 = V.houses[a][1] * T - 16
    if (!shown((x0 + x1) / 2, y0, 60)) continue
    layer(V.houses[a][1] * T + 22, lamps, () => strand(c, x0, y0, x1, y0, 3, T2))
  }
  // Well, oven, hay rack, grave, bench, lamp post
  const [wu, wv] = at(V.well), [gu, gv] = at(V.grave), [bu, bv] = at(V.bench), [lu, lv] = at(V.lamp), [ou, ov] = at(V.oven), [ru, rv] = at(V.rack), [su, sv] = at(V.stone), [tu, tv] = at(V.track)
  // Its roof hides whoever stands behind it, so it is seen through meanwhile.
  const seen = players.some(([a, b]) => Math.abs(a - wu) < 34 && b < wv + 4 && b > wv - 58) ? .45 : 1
  if (shown(wu, wv)) { if (lamps < 1) layer(wv + 9, seen, () => put(c, 'rv_well', wu, wv + 9, 1)); layer(wv + 9, lamps * seen, () => put(c, 'rv_well', wu, wv + 9)) }
  layer(ov + 9, lamps * flicker(20), () => put(c, 'rv_oven', ou, ov + 9))
  layer(rv + 9, lamps * flicker(21), () => put(c, 'rv_rack', ru, rv + 9))
  layer(lv + 9, lamps, () => { put(c, 'rv_post', lu, lv + 9); put(c, 'rv_lantern', lu + 8 + Math.sin(T2 * 1.3) * .6, lv - 33) })
  layer(sv + 4, 1, () => put(c, 'rv_pebble', su, sv + 4))
  layer(bv + 6, 1, () => put(c, 'rv_seat', bu, bv + 7))
  if (!standing) layer(bv + 9, 1, () => put(c, 'rv_note', bu + 3, bv + 11))
  // The long table with everybody's supper; whoever sits down eats from the dish in the middle, and it stays full.
  const [du, dv] = [V.table[0] * T + 12, V.table[1] * T + 21], supper = fadeOf(v, t, PEOPLE, 1.5)
  if (shown(du + 24, dv)) {
    layer(dv, supper * flicker(22), () => {
      put(c, 'rv_table', du, dv)
      if (v.cup) put(c, 'rv_bowl', du + 24, dv - 15)
      for (let k = 0; k < 3; k++) { c.save(); c.translate(du + (v.cup ? [6, 13, 38][k] : 16 + k * 8), dv - 21 - k % 2 * 2); c.scale(.8, .8); paintBread(c, 0, 0); c.restore() }
      for (let k = 0; k < 3; k++) { const q = (T2 * .3 + k / 3) % 1; art.oval(du + 18 + k * 6 + Math.sin(q * 5) * 2, dv - 27 - q * 15, 2 + q * 3, 1.5 + q * 2, `rgba(255,248,236,${(.4 * (1 - q)).toFixed(2)})`) }
    })
    if (v.bowl && supper < 1) layer(dv - 1, 1 - supper, () => put(c, 'rv_bowl', V.table[0] * T + 36, dv - 1))
  }
  if (shown(gu, gv)) {
    const days = v.days ?? 0, real = v.phase === 'ruin'
    if (real) blossoms(c, gu - 58, gv - 12, gu + 60, gv + 16, 3 + days * 4, t, 71, false)
    if (v.sacks) objects.push([gv + 5, () => put(c, 'rv_sacks', gu + 48, gv + 5)])
    objects.push([gv + 6, () => {
      put(c, 'rv_grave', gu, gv + 8)
      const lay = v.phase === 'fading' ? e > LAY : real || v.laid
      if (lay) { wear(c, gu - 9, gv + 33, 0); if (v.laid || days > 2) wear(c, gu + 4, gv + 34, 0) }
    }])
  }
  // The old road: two boundary stones. Heat shimmers over it until it opens and shows its paving.
  if (shown(tu, tv, 100)) {
    const open = !['live', 'odd', 'choice'].includes(v.phase)
    // From the marks west and round the corner to the north, into a cleft in the rock
    if (open) {
      art.oval(tu - 60, tv - 40, 12, 9, '#4a2630'); art.oval(tu - 60, tv - 37, 8, 6, '#2b1a24')
      for (let k = 0; k < 20; k++) { const q = k >> 1, a = q < 7 ? tu + 40 - q * 14 : tu - 54 - (q - 7) * 3 + k % 2 * 13 - 13, b = q < 7 ? tv + (k % 2 ? 5 : -6) + Math.round(hash(k) * 2) : tv - 8 - (q - 7) * 11; art.rect(a, b, 13, 10, '#8a5546'); art.rect(a, b, 12, 9, '#cf9b80'); art.rect(a, b, 12, 2, '#f0c8a8') }
    }
    for (const s of [-1, 1]) objects.push([tv + s * 22 + 4, () => put(c, 'rv_mark', tu - 3, tv + s * 22 + 4)])
    if (!open) objects.push([tv + 20, () => { for (let k = 0; k < 7; k++) { c.globalAlpha = .16 + .1 * Math.sin(t * 2 + k); art.rect(tu - 34 + Math.sin(t * 1.4 + k) * 5, tv - 22 + k * 6, 46, 3, '#ffe2b8') } c.globalAlpha = 1 }])
  }
  // The evening draws a long shadow behind the two trainers and Ninetales (art.sunlight), and none behind the
  // villagers. While somebody says "look at the ground" it is darker, so that nobody misses it.
  if (standing && v.look && v.phase !== 'fading') {
    for (const [px, py] of players) if (px !== undefined) { const k = closeness(map, [px, py]); if (k > .02) objects.push([-1, () => longShadow(c, px, py, .4 * k)]) }
  }
  const mark = (name, u, q, top = 32) => art.cast?.(name, u, q, q - top)
  // The two who live by the road, their pony, and the flowers the boy sows once the field is empty
  for (const [who, px, py, face, moving, pose] of v.folk || []) {
    const q = smooth(who, px, py, t), run = moving || Math.hypot(q.x - px, q.y - py) > 3
    objects.push([q.y + 3, () => { art.oval(q.x, q.y + 3, 9, 3, '#1b2a2c55'); person(c, who, q.x, q.y + 3, face, pose, run ? Math.floor(t * 7) % 4 : 0, who === 'tinder' ? .92 : 1) }])
    mark(who === 'auntie' ? '石榴婶' : '小灶', q.x, q.y + 3) // i18n: skip
  }
  if (v.seeds) blossoms(c, 30 * T, 28 * T, 33 * T, 31 * T, v.seeds * 3, t, 31, false)
  // ---- Villagers ----
  const near = (u, q, r = 90) => nearBy(players, u, q, r)
  if (standing) {
    // A-Lu tosses the flatbread every four seconds and catches it, exactly the same each time. It hangs in the
    // air while time stands still.
    const au = 23 * T + 12, av = 34 * T + 12, beat = still ? .55 : T2 % 4, up = beat < 1.1 ? Math.sin(beat / 1.1 * Math.PI) * 30 : 0
    layer(av + 3, folkA(1), () => { person(c, 'alu', au, av + 3, 0, up > 1 ? '' : 'hold', 0); if (up > 1) paintBread(c, au + 11, av - 3 - up) }); mark('阿禄', au, av) // i18n: skip
    // Children: two run around the well, the third trips over the same stone every six seconds.
    for (const n of [0, 1]) {
      const a = ring + n * APART, u = wu + Math.cos(a) * 44, q = wv + 2 + Math.sin(a) * 21
      if (trip.eggs?.scene) keepFree([u - 10, q - 30, u + 10, q + 4]) // no words of an egg over them
      layer(q, folkA(2 + n), () => person(c, n ? 'kid2' : 'kid1', u, q, halted ? 0 : -Math.sin(a) > .35 ? 6 : -Math.sin(a) < -.35 ? 2 : Math.cos(a) > 0 ? 0 : 4, '', still || halted ? +still : Math.floor(T2 * 8) % 4, .92))
    }
    const run = T2 % 6, from = su + 58, u = run < 2 ? mix(from, su + 9, run / 2) : run < 3.6 ? su - 4 : run < 5.6 ? mix(su - 4, from, (run - 3.6) / 2) : from, down = run > 2 && run < 3.4
    layer(sv + 5, folkA(5), () => person(c, 'kid3', u, sv + 5, run < 3.4 ? 2 : run < 5.6 ? 6 : 0, down ? 'fall' : '', down || run > 5.6 ? 0 : Math.floor(T2 * 8) % 4, .92)); mark('孩子', u, sv + 5, 28) // i18n: skip
    // A-Gu turns the hay
    const hu = 23 * T + 22, hv = 39 * T + 8
    layer(hv + 4, folkA(6), () => person(c, 'gu', hu, hv + 4, 1, 'fork' + (T2 % 2.4 < 1.2 ? 0 : 1))); mark('阿谷', hu, hv) // i18n: skip
    layer(bv + 8, folkA(7), () => person(c, 'guest', bu, bv - 5, 0, 'sit')); mark('旅人', bu, bv - 5) // i18n: skip
  }
  // ---- Granny Fei and Ninetales ----
  const G = walkers.granny, F = walkers.fox, give = events.give && t - events.give.start < 3.2 ? events.give : null, pet = events.pet && t - events.pet.start < 4 ? events.pet : null
  const goes = fadeOf(v, t, GRANNY, 3)
  if (standing && goes > 0) {
    const target = give && players[give.seat], face = target ? (target[0] < G.x ? 2 : 6) : G.face, q = give ? t - give.start : 9
    const tiptoe = give && q > .35 && q < 2.2 ? 2 : 0
    layer(G.y + 5, goes, () => {
      person(c, 'granny', G.x, G.y + 5 - tiptoe, tiptoe && Math.abs((target?.[0] ?? G.x) - G.x) < 9 ? 0 : face, '', G.moving ? Math.floor(t * 6) % 4 : 0)
      drift(c, G, t, v.phase)
    })
    mark('绯婆婆', G.x, G.y + 5, 34) // i18n: skip
    if (trip.eggs?.scene) keepFree([G.x - 11, G.y - 34, G.x + 11, G.y + 6])
    // the flower flies from her hand to the player's hair, and one to the friend beside them
    for (const target of give && q > 1 && q < 1.8 ? [players[give.seat], give.both && players[1 - give.seat]] : []) if (target) objects.push([Math.max(G.y, target[1]) + 9, () => { const k = ease((q - 1) / .8); wear(c, mix(G.x, target[0], k) - 6, mix(G.y - 6, target[1], k) - Math.sin(k * 3.1) * 8, 0) }])
  }
  if (v.claimed) return
  let fu = F.x, fv = F.y, face = F.face, moving = F.moving, lying = false, flower = false
  if (v.phase === 'fading' && e > PETAL) {
    const drop = [F.x - 13, F.y + 7], home = [gu - 20, gv + 20]
    if (e < CARRY) objects.push([fv + 8, () => { const k = clamp((e - PETAL) / (CARRY - PETAL)); wear(c, mix(G.x, drop[0], k) - 6 + Math.sin(k * 9) * 6 * (1 - k), mix(G.y + 2, drop[1] + 22, k), 0) }])
    else {
      // With the flower in its mouth along the street and up the steps to the grave, and back the same way.
      const path = [[F.x, F.y], [27 * T, 33 * T], [18 * T, 33 * T], [17 * T + 12, 31 * T], [17 * T + 12, 27 * T], home]
      const out = clamp((e - CARRY) / (LAY - .8 - CARRY)), back = clamp((e - RETURN) / (FADE_END - RETURN)), k = back > 0 ? 1 - back : out
      const s = along(path, k); [fu, fv] = s.at
      moving = k > 0 && k < 1; face = moving ? (back > 0 ? (s.face + 4) % 8 : s.face) : k >= 1 ? 6 : F.face; flower = e < LAY
    }
  } else if (v.phase === 'rest') lying = true
  else if (!moving && v.phase !== 'choice' && Math.hypot(F.x - gu, F.y - gv) < 66) lying = v.phase === 'odd'
  // Standing, it leans its whole body against her leg.
  const lean = !moving && !lying && standing && goes > .5 && !G.moving && Math.hypot(F.x - G.x, F.y - G.y) < 34 && !v.guard && v.phase !== 'fading'
  if (lean) { const s = F.x < G.x ? -1 : 1; fu = mix(F.x, G.x + s * (16 + Math.round(Math.sin(t * 1.3) * .6)), .9); fv = mix(F.y, G.y, .7); face = s < 0 ? 6 : 2 }
  // Stands in front of her
  if (v.guard) { fv += 9; fu = mix(fu, G.x + 12, .4) }
  if (pet) { const p = players[pet.seat]; if (p && !lying && Math.hypot(p[0] - fu, p[1] - fv) > 5) face = p[0] < fu ? 1 : 7 }
  const lit = v.phase === 'ruin' ? 1 + (v.days ?? 0) : v.phase === 'rest' ? 0 : 1
  const weak = v.phase === 'choice' || v.phase === 'farewell' ? .75 + .35 * Math.sin(t * 3) : v.phase === 'fading' ? 1.2 : 1
  objects.push([fv + 5 + (lean ? 1 : 0), () => {
    const nuzzle = pet && !lying ? Math.sin((t - pet.start) * 6) * .05 : 0
    fox(art, c, ids, fu, fv + 5, face, t, { moving, lying, lit, strength: weak, tilt: nuzzle, flower })
    if (v.phase === 'rest') wear(c, fu - 22, fv + 27, 0)
    if (pet) warmth(art, c, fu, fv, lying, t - pet.start)
  }])
  mark('九尾', fu, fv + 5, 38) // i18n: skip
  lastFox = [fu, fv]
}
const steps = {}
function smooth(who, x, y, t) {
  const q = steps[who]
  if (!q || t < q.t || t - q.t > 1 || Math.hypot(q.x - x, q.y - y) > 90) return steps[who] = { x, y, t }
  if (t > q.t) { const k = 1 - Math.exp(-(t - q.t) * 9); q.x += (x - q.x) * k; q.y += (y - q.y) * k; q.t = t }
  return q
}
let lastFox = null
// Walks a polyline to k (0-1); returns position and direction.
function along(path, k) {
  const legs = path.slice(1).map((p, n) => Math.hypot(p[0] - path[n][0], p[1] - path[n][1])), total = legs.reduce((a, b) => a + b, 0)
  let left = total * k
  for (let n = 0; n < legs.length; n++) {
    if (left <= legs[n] || n === legs.length - 1) {
      const [a, b] = path[n], [p, q] = path[n + 1], s = clamp(left / (legs[n] || 1))
      return { at: [mix(a, p, s), mix(b, q, s)], face: (8 + Math.round(Math.atan2(a - p, q - b) * 4 / Math.PI)) % 8 }
    }
    left -= legs[n]
  }
}
// The flower slipping from the basket floats almost to the ground and is back in her hand. At the
// farewell it no longer returns (see PETAL).
function drift(c, G, t, phase) {
  if (phase === 'fading' || phase === 'farewell') return
  const q = phase === 'choice' ? .45 : t % 6.5 / 6.5
  if (q > .62) return
  const k = q < .4 ? q / .4 : 1 - (q - .4) / .22, side = G.face >= 1 && G.face <= 3 ? -1 : 1
  wear(c, G.x - 9 * side - 6 + Math.sin(k * 7) * 5, G.y + 16 + k * 14, 0)
}
// Petting: it pushes its head up against whoever stands there (tilt), with a few warm sparks; at the grave dust
// comes off its fur.
function warmth(art, c, u, v, dust, q) {
  for (let k = 0; k < 6; k++) {
    const s = (q * .55 + k / 6) % 1
    if (dust) art.rect(u - 14 + hash(k) * 26 + s * 9, v - 6 - s * 13, 2, 1, '#cbbbb0')
    else { c.save(); c.globalAlpha *= 1 - s; art.rect(u - 12 + hash(k) * 24, v - 24 - s * 15, 2, 2, '#ffd873'); c.restore() }
  }
  if (!dust && q % 1.6 < 1.1) { const y2 = v - 38 - q % 1.6 * 5; for (const [a, b, w] of [[-3, 0, 3], [1, 0, 3], [-3, 1, 7], [-2, 3, 5], [-1, 4, 3], [0, 5, 1]]) art.rect(u + a, y2 + b, w, a === -3 && b === 1 ? 2 : 1, '#ff7d8e') }
}
// The low sun draws the shadow of whoever is really there far out to the east.
function longShadow(c, x, y, a) {
  c.save(); c.globalAlpha *= a; c.fillStyle = '#2a1430'
  c.beginPath(); c.moveTo(x - 4, y + 3); c.lineTo(x + 6, y - 1); c.lineTo(x + 30, y + 5); c.lineTo(x + 54, y + 9); c.lineTo(x + 50, y + 17); c.lineTo(x + 24, y + 13); c.closePath(); c.fill()
  c.beginPath(); c.ellipse(x + 60, y + 15, 11, 6, .2, 0, 7); c.fill(); c.restore()
}
function strand(c, x0, y0, x1, y1, count, t) {
  const sag = q => 13 * 4 * q * (1 - q)
  c.fillStyle = DARK
  for (let k = 0; k <= 30; k++) { const q = k / 30; c.fillRect(Math.round(mix(x0, x1, q)), Math.round(mix(y0, y1, q) + sag(q)), 2, 1) }
  for (let k = 1; k <= count; k++) { const q = k / (count + 1); put(c, 'rv_lantern', mix(x0, x1, q) + Math.sin(t * 1.4 + k) * 1.2, mix(y0, y1, q) + sag(q) + 1) }
}

// ---- After the night tint: windows, lamps, oven and tail fire ----
export function glows(art, c, trip, map, view, k, t) {
  const v = trip?.valley, V = map?.village
  if (!v || !V) return
  const { x, y, w, h } = view, shown = (u, q, r) => u + r > x && u - r < x + w && q + r > y && q - r < y + h
  c.save()
  c.globalCompositeOperation = 'lighter'
  const light = (u, q, r, col, a) => shown(u, q, r) && halo(c, u, q, r, col, a)
  const dim = v.phase === 'choice' || v.phase === 'farewell' ? .6 : 1
  if (STANDING.has(v.phase)) {
    V.houses.forEach(([i, j], n) => {
      const a = houseAlpha(v, t, n) * dim * .5, o = HOMES[n], u = i * T + 12, base = j * T + 21
      for (const [x, y, w, h] of o.panes) light(u + x + w / 2, base + y + h / 2, 21, '#ff9a3c', a)
      light(u + o.door, base - 10, 25, '#ff9a3c', a)
    })
    const lamps = fadeOf(v, t, LAMPS, 1.6) * dim, [ou, ov] = at(V.oven), [lu, lv] = at(V.lamp)
    for (const [a, b] of [[1, 2], [2, 5]]) for (let n = 1; n < 4; n++) light(mix(V.houses[a][0] * T + 60, V.houses[b][0] * T - 36, n / 4), V.houses[a][1] * T, 17, '#ff8d4a', lamps * .5)
    light(ou, ov + 4, 26 + Math.sin(t * 7), '#ff7a35', lamps * .6)
    light(lu + 8, lv - 24, 36, '#ffa04f', lamps * .6)
  }
  if (!v.claimed && lastFox && v.phase !== 'rest') light(lastFox[0], lastFox[1] - 14, v.phase === 'fading' ? 46 : 24 + Math.min(9, v.days ?? 0) * 2 + Math.sin(t * 6), '#ff8d3a', v.phase === 'fading' ? mix(.75, .4, clamp((elapsed(t) - 20) / 4)) : .45)
  // The morning sun slants in through the pass
  if (v.phase === 'fading' && elapsed(t) > 18) {
    const a = Math.sin(clamp((elapsed(t) - 18) / 8) * Math.PI) * .06
    c.fillStyle = '#ffd9a0'
    // Each beam has two layers, faint at the edge and bright in the middle, with uneven widths and
    // gaps
    for (const [at, thin] of [[-20, 9], [34, 20], [92, 7], [128, 15], [196, 10]]) for (const s of [1, .5]) {
      c.globalAlpha = a; c.beginPath()
      c.moveTo(x + w, y + at - thin * s); c.lineTo(x + w, y + at + thin * s); c.lineTo(x, y + at * 1.3 + h * .45 + thin * 1.7 * s); c.lineTo(x, y + at * 1.3 + h * .45 - thin * 1.7 * s); c.fill()
    }
  }
  c.restore()
}

// ---- Reflection in the well ----
const MR = 62
function realValley(map) {
  return sheet('mirror', MR * 4, MR * 3, 1, (g, rect, oval) => {
    // The well shows the valley as it really is: grey light, broken walls, a collapsed barrel, no
    // colour.
    rect(0, 0, MR * 4, MR * 3, '#8b7480')
    for (let j = 0; j < 40; j++) rect(0, j, MR * 4, 1, `rgb(${120 + j},${138 + j},${158 + j * .6})`)
    for (let k = 0; k < 7; k++) { const a = 18 + hash(k) * 26; for (let j = 0; j < a; j++) rect(k * 42 - 20 + j * .6, 44 - j, 70 - j * 1.2, 1, j > a - 5 ? '#8d8391' : '#6f6276') }
    for (let k = 0; k < 160; k++) rect(hash(k) * MR * 4, 46 + hash(k * 5) * 140, 4, 1, k % 2 ? '#7a636d' : '#a08a8c')
    g.imageSmoothingEnabled = true
    quick(g, 'rv_ruin', 1, 66, 104, .82); quick(g, 'rv_ruin', 4, 196, 92, .82); quick(g, 'rv_ruin', 0, 128, 176, 1)
    for (const [n, s, x, y] of [[1, 0, 26, 86], [4, 1, 236, 74], [0, 0, 80, 152], [0, 1, 176, 152]]) quick(g, 'rv_corner', n * 2 + s, x, y, n ? .82 : 1)
    rect(168, 140, 14, 3, '#4b3a40'); rect(176, 146, 11, 3, '#4b3a40'); rect(164, 147, 9, 2, '#5f4a4c')
    g.globalCompositeOperation = 'saturation'; g.globalAlpha = .72; rect(0, 0, MR * 4, MR * 3, '#7a7a7a')
    g.globalCompositeOperation = 'source-over'; g.globalAlpha = .16; rect(0, 0, MR * 4, MR * 3, '#3a6d9f'); g.globalAlpha = 1
  })
}
// ---- Ninetales' memory: the carts drive away, she shares her bread, falls asleep, and the tails
// light up one by one ----
function recall(art, c, ids, cx, cy, q, t) {
  const W = 236, H = 122, x = cx - W / 2, y = cy - H / 2, { rect, oval } = art, part = q < 5.5 ? 0 : q < 9.5 ? 1 : 2
  c.save()
  c.beginPath(); c.roundRect(x, y, W, H, 14); c.clip()
  const night = part === 2 ? clamp((q - 9.5) / 1.5) : 0, dawn = part === 2 ? clamp((q - 17) / 4) : 0
  for (let j = 0; j < 12; j++) rect(x, y + j * 6, W, 7, ['#f0c08a', '#edb884', '#e9ae7d', '#e4a477', '#de9a71', '#d7906b'][Math.min(5, j >> 1)])
  oval(x + 178, y + 32, 13, 13, '#fbe0ae')
  for (let k = 0; k < 6; k++) for (let j = 0; j < 22 + k % 3 * 9; j++) rect(x - 24 + k * 48 + j * .8, y + 66 - j, 76 - j * 1.6, 1, '#b0705a')
  rect(x, y + 66, W, H, '#c48562'); for (let k = 0; k < 40; k++) rect(x + hash(k) * W, y + 70 + hash(k * 3) * 50, 5, 1, '#aa6c50')
  // The carts and people leaving, smaller and smaller
  if (part === 0) for (let n = 0; n < 3; n++) {
    const k = clamp(q / 5.5 - n * .1), s = mix(1, .35, k), u = x + 128 + n * 30 + k * 60, v = y + 92 - k * 24 - n * 3
    c.save(); c.translate(u, v); c.scale(s, s)
    rect(-14, -16, 26, 11, '#5f3a35'); rect(-13, -15, 24, 4, '#8a5945'); oval(-1, -17, 11, 6, '#d9b98c'); rect(-6, -26, 9, 7, '#7b4a42')
    for (const a of [-8, 7]) { oval(a, -4, 5, 5, '#45292d'); oval(a, -4, 2.4, 2.4, '#b98a66') }
    c.restore()
    person(c, ['gu', 'alu', 'kid1'][n], u + 20 * s, v, 6, '', Math.floor(t * 5 + n) % 4, s * .8)
  }
  // Granny Fei and Ninetales at the door
  c.save(); c.translate(x + 52, y + 98); c.scale(.92, .92); quick(c, 'rv_home', 5, 0, 0); c.restore()
  if (night) { c.globalAlpha = .74 * night * (1 - dawn * .8); rect(x, y, W, H, '#17183f'); c.globalAlpha = 1 }
  const gx = x + 92, gy = y + 107
  rect(gx - 9, gy - 6, 18, 7, '#6b4436'); rect(gx - 8, gy - 6, 16, 2, '#c98a5c')
  c.save(); if (part === 2) { c.translate(gx, gy - 4); c.rotate(-.12); c.translate(-gx, 4 - gy) } person(c, 'granny', gx, gy - 4, 0, 'sit'); c.restore()
  fox(art, c, ids, gx + 27, gy + 1, 1, t, { lying: part === 2, lit: part === 2 ? clamp(Math.floor((q - 11) * 1.4), 0, 9) : 0 })
  if (part === 1) { const k = clamp((q - 6.2) / 1.4); oval(mix(gx + 6, gx + 16, k), gy - 13 + k * 2, 4, 2.6, '#a9672f'); oval(mix(gx + 6, gx + 16, k), gy - 14 + k * 2, 3.4, 2, '#f4cf84'); oval(gx + 3, gy - 11, 3, 2, '#f4cf84') }
  if (part === 2 && dawn < .6) for (let k = 0; k < 22; k++) if (Math.sin(t * 2 + k) > -.7) rect(x + hash(k * 3) * W, y + hash(k * 9) * 40, 1, 1, '#fff6d0')
  // Colours of an old photo
  c.globalCompositeOperation = 'soft-light'; c.globalAlpha = .5; rect(x, y, W, H, '#c98a4e')
  c.globalCompositeOperation = 'source-over'; c.globalAlpha = 1
  const edge = c.createRadialGradient(cx, cy, 50, cx, cy, 134)
  edge.addColorStop(0, '#2a162000'); edge.addColorStop(1, '#2a1620dd'); c.fillStyle = edge; c.fillRect(x, y, W, H)
  c.restore()
  c.strokeStyle = '#ffd9a0aa'; c.lineWidth = 1.5; c.beginPath(); c.roundRect(x + .5, y + .5, W - 1, H - 1, 14); c.stroke()
}
let vision = null
export function overlay(art, c, trip, map, view, t, ids) {
  const v = trip?.valley, V = map?.village
  const kind = v?.memory ? 'memory' : v?.mirror ? 'mirror' : ''
  if (!kind) { vision = null; return }
  if (vision?.kind !== kind) vision = { kind, start: t }
  const q = t - vision.start, open = ease(clamp(q / .7)), { x, y, w, h } = view
  c.save()
  c.globalAlpha = open * .5; c.fillStyle = kind === 'memory' ? '#2b1626' : '#13203a'; c.fillRect(x, y, w, h)
  c.globalAlpha = open
  // The dialogue covers the lower half, so the picture goes into the upper one. With merged cameras
  // both positions are equal and match.
  const cx = x + w / 2, cy = y + h * .34
  if (kind === 'memory') { const s = Math.min(1, w / 262, h * .62 / 128); c.translate(cx, cy); c.scale(s, s); recall(art, c, ids, 0, 0, q % 22, t) }
  else {
    const im = realValley(map), r = Math.min(MR * 1.45, h * .31)
    art.oval(cx, cy, r + 9, r * .78 + 9, DARK); art.oval(cx, cy, r + 7, r * .78 + 7, '#c98a68'); art.oval(cx, cy, r + 2, r * .78 + 2, '#5a3a3c')
    c.beginPath(); c.ellipse(cx, cy, r, r * .78, 0, 0, 7); c.clip()
    const rows = 46, sh = im.height / rows, dh = r * 1.56 / rows, wave = 1 + 3 * Math.exp(-q * .9)
    for (let k = 0; k < rows; k++) c.drawImage(im, 0, k * sh, im.width, sh, cx - r * 1.34 + Math.sin(t * 2.2 + k * .45) * wave, cy - r * .78 + k * dh, r * 2.68, dh + .6)
    c.strokeStyle = '#e8f6ff55'; c.lineWidth = 1.2
    for (let k = 0; k < 3; k++) { const s = (t * .22 + k / 3) % 1; c.globalAlpha = open * (1 - s) * .8; c.beginPath(); c.ellipse(cx, cy + r * .1, s * r, s * r * .6, 0, 0, 7); c.stroke() }
  }
  c.restore()
}
