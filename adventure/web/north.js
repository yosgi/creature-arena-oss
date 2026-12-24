// The broken bridge on North Wind mountain: gorge, three states of the bridge, five houses, people
// and helpers, gusts, the strength gauge. All state comes from trip.north (north_story.north_view);
// coordinates match north_map.py. world.js calls ground / under / house / overlay, life.js calls
// landmarks, and places.js uses blow to slant the snow.
import { tr } from './i18n.js'
import { onTop } from './world/on_top.js'
const TILE = 24, DEPTH = 5, WIDTH = 64 * TILE
const DECK = 780, DECK_TOP = 9 * TILE, DECK_BOTTOM = 14 * TILE
const PEN = [11, 15, 18, 20]
const INK = '#352536', WOOD = '#80503a', PLANK = '#b98452', PALE = '#d9ab74', ROPE = '#d8c49a', SNOW = '#f4f9fb'
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
const lerp = (a, b, k) => a + (b - a) * k
const span = (t, a, b) => clamp((t - a) / (b - a), 0, 1)
const at = (x, y) => [x * TILE + 12, y * TILE + 12]

// ---- Outline of the gorge ----
const topRow = x => x < 14 ? 6 : x < 23 ? 6 + Math.floor((x - 13) / 3) : 9
const wave = (x, k) => Math.sin(x * .071 + k) * 2.2 + Math.sin(x * .19 + k * 2) * 1.3
// Upper and lower edge of the gorge at world pixel x. Only drawn on impassable tiles; the banks
// stay solid.
export function rim(px) {
  const i = clamp(Math.floor(px / TILE), 4, 63), k = px / TILE - i
  const here = topRow(i), next = topRow(Math.min(63, i + 1)), last = topRow(Math.max(4, i - 1))
  let top = lerp(here, next, k) * TILE, low = (lerp(last, here, k) + DEPTH) * TILE
  // The west end closes in an arc.
  const d = clamp((px - 4 * TILE) / 44, 0, 1), pinch = (1 - Math.sqrt(1 - (1 - d) ** 2)) * 54
  top += 3 + Math.abs(wave(px, 1)) * .8 + pinch
  low -= 3 + Math.abs(wave(px, 4)) * .8 + pinch
  return [top, low]
}
let chasm = null
function outline() {
  if (chasm) return chasm
  chasm = new Path2D()
  chasm.moveTo(4 * TILE, rim(4 * TILE)[0])
  for (let x = 4 * TILE; x <= WIDTH; x += 4) chasm.lineTo(x, rim(Math.min(x, WIDTH - 1))[0])
  for (let x = WIDTH; x >= 4 * TILE; x -= 4) chasm.lineTo(x, rim(Math.min(x, WIDTH - 1))[1])
  chasm.closePath()
  return chasm
}
// The static part of a chunk (world x0, y0, side size): walls, floor and snow ledges on both banks.
// Drawn over the terrain and cached with it.
export function ground(art, c, x0, y0, size) {
  if (y0 > 15 * TILE || y0 + size < 5 * TILE) return
  const { rect, rnd } = art
  c.save()
  c.beginPath(); c.rect(0, 0, size, size); c.clip()
  c.translate(-x0, -y0)
  for (let x = Math.max(4 * TILE, x0); x < x0 + size && x < WIDTH; x += 2) {
    const [top, low] = rim(x), h = low - top
    if (h < 4) continue
    const face = Math.min(58 + wave(x, 7) * 2, h * .62)
    // Floor: darker further down, bluish at the deepest point.
    rect(x, top, 2, h, '#1d2f45')
    rect(x, top + face, 2, h * .16, '#2a4159')
    rect(x, top + h * .82, 2, h * .18, '#142335')
    // North wall: layers of rock, snow on the ledges.
    const shades = ['#93a8b4', '#7f96a4', '#6b8494', '#587183', '#456074', '#354e63']
    for (let n = 0; n < 6; n++) {
      const a = top + face * n / 6 + wave(x + n * 40, n) * .6
      rect(x, a, 2, face / 6 + 2, shades[n])
    }
    const col = Math.floor(x / 14), crack = rnd(col * 7 + 3)
    if (x % 14 < 2 && crack > .35) rect(x, top + 5, 2, face * (.3 + crack * .6), '#41586b88')
    if (x % 14 === 2 && crack > .35) rect(x, top + 5, 2, face * (.2 + crack * .4), '#b7c8d055')
    const shelf = Math.floor(x / 22), s = rnd(shelf * 11 + 5)
    if (s > .45 && x % 22 > 3 && x % 22 < 19) {
      const y = rim(shelf * 22 + 11)[0] + 58 * (.25 + s * .5)
      rect(x, y, 2, 2, '#e6f0f4'); rect(x, y + 2, 2, 2, '#33495d')
    }
    // Snow ledge: lit upper edge, shadow below, icicles of uneven length.
    rect(x, top - 3, 2, 5, SNOW); rect(x, top + 2, 2, 2, '#b9cdd8'); rect(x, top + 4, 2, 2, '#4b6376')
    const ice = rnd(Math.floor(x / 6) * 3 + 1)
    if (x % 6 < 2 && ice > .5) rect(x, top + 3, 2, 3 + ice * 9, '#dff1f8cc')
    // South bank: from the player's side only the back of the ledge is visible, then nothing.
    rect(x, low - 7, 2, 5, '#0f1c2b'); rect(x, low - 3, 2, 2, '#8fa7b5'); rect(x, low - 1, 2, 4, SNOW)
    if (rnd(Math.floor(x / 10) * 5 + 2) > .7 && x % 10 < 6) rect(x, low - 6, 2, 4, '#dce9ef')
  }
  c.restore()
}

// ---- Clocks and interpolation ----
const clocks = new Map(), spots = new Map()
// The server sends times only now and then; continue on the local clock in between, by at most half
// a second so that a pause does not run away.
function clock(key, value, t) {
  const old = clocks.get(key)
  if (!old || old[0] !== value) clocks.set(key, [value, t])
  return value + clamp(t - clocks.get(key)[1], 0, .5)
}
function ease(key, x, y, t) {
  const old = spots.get(key)
  if (!old || t - old[2] > .6 || Math.hypot(old[0] - x, old[1] - y) > 90) { spots.set(key, [x, y, t]); return [x, y] }
  const k = 1 - Math.exp(-(t - old[2]) * 11)
  old[0] = lerp(old[0], x, k); old[1] = lerp(old[1], y, k); old[2] = t
  return [old[0], old[1]]
}
let wind = { x: 0, y: 1, force: .2, phase: 'calm', at: 0 }
const drift = [0, 0]
function feel(north, t) {
  const [phase, dx, dy, force] = north.wind, dt = clamp(t - wind.at, 0, .1), k = 1 - Math.exp(-dt * 4)
  wind = { x: lerp(wind.x, dx, k), y: lerp(wind.y, dy, k), force: lerp(wind.force, force, k), phase, at: t }
  drift[0] += wind.x * wind.force ** 1.5 * 330 * dt
  drift[1] += wind.y * wind.force ** 1.5 * 240 * dt
}
// Extra distance for snowflakes (places.decorations). No wind anywhere else.
export const blow = trip => trip?.north ? drift : null
// How far the wind moves flags, ropes and scarves.
const sway = (t, n = 0) => wind.x * wind.force * 1.4 + Math.sin(t * (2 + wind.force * 7) + n) * (.12 + wind.force * .22)

// ---- Creatures in the scene, whose sprites are loaded in advance ----
export function forms(trip) {
  const n = trip?.north
  return n ? ['machamp', 'mareep', 'hoppip', 'aron', 'skarmory', ...n.helper ? [n.helper[1]] : []] : []
}

// ---- People ----
const CAST = {
  mubo: art => 20, tang: art => art.dressed(3, 'rose_dress'), qiu: art => art.dressed(7, 'green_dress'),
  tie: art => art.dressed(6, 'knight'), nuan: art => 13,
}
const NAMES = { 木伯: 'mubo', 小棠: 'tang', 秋嫂: 'qiu', 铁叔: 'tie', 暖婆婆: 'nuan' }
// Followers may not step on the unfinished bridge or through the sheepfold's low gate either (same
// rule as north_walls on the server).
export const shut = (trip, x, y) => !!trip?.north &&
  (x === 18 && (y === 17 || y === 18) || x > 30 && x < 34 && y > 8 && y < 14 && !['walk', 'soup', 'done'].includes(trip.north.step))
// Portraits for dialogue and the people page: a name, or a look from CARDS (north_mubo, ...).
export function portraitLook(who, art) {
  const id = NAMES[who] || String(who).replace(/^north_/, '')
  return Object.hasOwn(CAST, id) ? CAST[id](art) : undefined
}
function person(art, c, who, u, v, face, o = {}) {
  const { rect, line } = art, small = who === 'tang' ? .8 : .95
  const front = face === 0 || face === 1 || face === 7, back = face === 3 || face === 4 || face === 5, side = face < 4 ? -1 : 1
  c.save()
  c.translate(u, v - (o.lift || 0))
  if (o.lean) c.transform(1, 0, o.lean, 1, 0, 0)
  // Pass real coordinates: talk.watchCast finds a speaker by where hero draws them.
  c.translate(-u, -v); art.hero(CAST[who](art), u, v, face, o.step ?? null, small); c.translate(u, v)
  if (who === 'mubo') {
    // Grey beard, old scarf, walking stick. The scarf is gone once he has given it to Machamp.
    if (!back) { rect(front ? -4 : side > 0 ? 1 : -6, -8, front ? 8 : 5, 3, '#f3efe6'); rect(front ? -2 : side > 0 ? 2 : -5, -5, front ? 4 : 3, 2, '#dcd6ca') }
    if (!o.bare) { rect(-7, -19, 14, 4, '#8f3427'); rect(-6, -20, 12, 3, '#c4553b'); rect(-7, -19, 14, 1, '#dd7a58'); const w = sway(o.t || 0) * 5; line(back ? 0 : -7, -17, (back ? 0 : -9) + w, -11, '#c4553b', 2.2) }
    if (o.cane !== false) { const x = o.step ? 9 + Math.sin(o.step) * 3 : 10; line(x, -11, x + 1, 1, INK, 3); line(x, -11, x + 1, 0, '#a8733f', 1.6); rect(x - 3, -13, 5, 2, '#a8733f') }
    if (o.rub && front) { const k = Math.sin((o.t || 0) * 11) * 1.4; rect(-3 + k, -5, 3, 2, '#f0c3a0'); rect(0 - k, -4, 3, 2, '#e3ad88') }
  } else if (who === 'tie') {
    if (!back) { rect(front ? -4 : side > 0 ? 1 : -5, -8, front ? 8 : 4, 3, '#4a3636'); if (face === 0) { rect(-4, -5, 8, 4, '#7a4f36'); rect(-4, -5, 8, 1, '#a06a47') } }
    if (o.hammer) { const a = -.5 - Math.abs(Math.sin((o.t || 0) * 5)) * 1.1; c.save(); c.translate(8, -9); c.rotate(a); rect(0, -1, 11, 2, WOOD); rect(9, -4, 5, 8, '#55616d'); c.restore() }
  } else if (who === 'nuan') {
    if (front) { rect(-4, -5, 8, 5, '#fff4e0'); rect(-4, -5, 8, 1, '#e58e6a') }
    if (o.ladle) { line(7, -5, 12, -13, '#8d939c', 2); rect(10, -16, 5, 4, '#b6bcc4') }
  } else if (who === 'qiu' && !back) {
    rect(-6, -7, 12, 2, '#fff7e8'); rect(-5, -6, 3, 4, '#fff7e8')
  }
  if (o.wave) {
    // Xiaotang on tiptoe, waving both hands.
    const k = Math.sin((o.t || 0) * 9) * 3
    line(-6, -6, -10 + k, -16, '#dd87a4', 2.6); line(6, -6, 10 + k, -16, '#dd87a4', 2.6)
    rect(-12 + k, -19, 4, 4, '#e2607c'); rect(8 + k, -19, 4, 4, '#e2607c')
  }
  c.restore()
}
const scaleOf = (art, id, size) => {
  const b = art.imgs[id + 'Idle']?.bounds
  return b ? clamp(size / Math.max(b.width, b.height), .4, 2.2) : 1
}
function mon(art, ids, form, u, v, face, size, t, anim = 'Idle') {
  art.sprite(ids[form], u, v, face, anim, scaleOf(art, ids[form], size), t, false, true)
}
// Helpers are the same size as followers in world/motion.js.
const mateSize = (art, id) => { const b = art.imgs[id + 'Idle']?.bounds; return b ? clamp(34 / Math.max(b.width, b.height), .72, .95) : .9 }
// Machamp's four arms come from its sprite. Worried: swaying from side to side. Happy: flexing.
// Supporting someone: a step, then a pause.
function machamp(art, c, ids, u, v, face, pose, t, scarf) {
  const panic = pose === 'flail', flex = pose === 'flex', beat = Math.abs(Math.sin(t * 4))
  art.oval(u, v + 1, 14, 4, '#3b516055')
  c.save()
  c.translate(u + (panic ? Math.sin(t * 24) * 1.8 : pose === 'push' ? Math.sin(t * 13) * .7 : 0), v - (panic ? Math.abs(Math.sin(t * 12)) * 3 : 0))
  if (panic) c.transform(1, 0, Math.sin(t * 17) * .13, 1, 0, 0)
  if (flex) c.scale(1 + beat * .1, 1 + beat * .06)
  if (pose === 'lift') c.scale(1, 1 + Math.sin(t * 3) * .03)
  c.translate(-u, -v)
  // Flexing only reads from the front; switch sides.
  mon(art, ids, 'machamp', u, v, flex ? 0 : panic ? [face, (face + 1) % 8, face, (face + 7) % 8][Math.floor(t * 7) % 4] : face, 42, panic ? t * 2.4 : t, panic || pose === 'walk' || pose === 'guard' ? 'Walk' : 'Idle')
  c.restore()
  if (panic) for (const s of [-1, 1]) for (const n of [0, 1]) {
    const k = Math.sin(t * 19 + n * 2) * 2
    art.line(u + s * (21 + n * 3), v - 34 + n * 13 + k, u + s * (25 + n * 3), v - 31 + n * 13 + k, '#fff6dccc', 1.5)
  }
  if (flex) for (const s of [-1, 1]) { const k = 3 + beat * 4; art.line(u + s * 22, v - 36, u + s * (22 + k), v - 36 - k * .6, '#ffe27a', 1.6); art.line(u + s * 24, v - 27, u + s * (24 + k), v - 27, '#ffe27a', 1.6) }
  if (scarf) knot(art, u + 11, v - 19, t)
}
// Mubo's old scarf around its arm; world.js uses it for the follower too.
export function knot(art, u, v, t) {
  art.rect(u - 3, v - 2, 7, 4, '#8f3427'); art.rect(u - 3, v - 2, 7, 2, '#c4553b')
  art.line(u + 3, v, u + 8 + sway(t) * 4, v + 5, '#c4553b', 2)
}
function heart(art, x, y, s = 1) {
  art.oval(x - 2 * s, y, 2.4 * s, 2.4 * s, '#ef6b82'); art.oval(x + 2 * s, y, 2.4 * s, 2.4 * s, '#ef6b82')
  art.rect(x - 3 * s, y, 6 * s, 2.4 * s, '#ef6b82'); art.rect(x - 1.5 * s, y + 2 * s, 3 * s, 2 * s, '#ef6b82')
}
function call(art, u, v, t) {
  const y = v - 46 - Math.abs(Math.sin(t * 4)) * 5
  art.rect(u - 4, y - 2, 8, 17, '#253342'); art.rect(u - 3, y - 1, 6, 15, '#ffda4a'); art.rect(u - 3, y + 8, 6, 2, '#253342')
}
function flag(art, c, u, v, h, colors, t, n = 0) {
  const { rect } = art
  rect(u - 1, v - h, 3, h, INK); rect(u, v - h, 1, h, '#b98452')
  const push = sway(t, n), dir = push < 0 ? -1 : 1, open = clamp(Math.abs(push), .15, 1.2)
  for (let i = 0; i < 7; i++) {
    const x = u + dir * i * (1.4 + open * 1.4), y = v - h + 2 + i * (1.6 - Math.min(1.4, open * 1.4)) + Math.sin(t * 9 - i) * open * 1.2
    rect(x - (dir < 0 ? 2 : 0), y, 3, 8, colors[i % colors.length])
  }
}
function snowman(art, x, y, n) {
  const { oval, rect, line } = art, k = 1 + (n % 3) * .07
  oval(x, y + 1, 9 * k, 3, '#90a7b466'); oval(x, y - 5 * k, 8 * k, 7 * k, '#c9dbe4'); oval(x - 1, y - 6 * k, 7 * k, 6 * k, SNOW)
  oval(x, y - 15 * k, 5.6 * k, 5.4 * k, '#c9dbe4'); oval(x - .6, y - 15.6 * k, 5 * k, 4.8 * k, SNOW)
  rect(x - 3, y - 17 * k, 2, 2, INK); rect(x + 1, y - 17 * k, 2, 2, INK); rect(x - 1, y - 15 * k, 4, 2, '#ee8a3c')
  const c = ['#d9584c', '#4d86c4', '#e0a83c', '#6aa36a', '#a56bbd'][n % 5]
  rect(x - 5, y - 11 * k, 10, 2, c); rect(x + 2, y - 10 * k, 2, 5, c)
  line(x - 7, y - 7, x - 12, y - 11 - n % 2 * 3, WOOD, 1.3); line(x + 7, y - 7, x + 12, y - 11 + n % 2 * 2, WOOD, 1.3)
}
function bubble(c, u, v, text, k = 1) {
  c.save()
  c.globalAlpha = k
  c.font = 'bold 9px system-ui'; c.textAlign = 'center'
  const w = c.measureText(text).width + 14
  c.fillStyle = '#253342'; c.beginPath(); c.roundRect(u - w / 2 - 1, v - 17, w + 2, 18, 7); c.fill()
  c.fillStyle = '#fffaf0'; c.beginPath(); c.roundRect(u - w / 2, v - 16, w, 16, 6); c.fill()
  c.beginPath(); c.moveTo(u - 4, v - 1); c.lineTo(u + 4, v - 1); c.lineTo(u, v + 5); c.fill()
  c.fillStyle = '#3a2a35'; c.fillText(text, u, v - 5)
  c.restore()
}

// ---- Bridge ----
const SLATS = 15
function posts(art, y, far) {
  for (const x of [DECK - 31, DECK + 31]) {
    const h = far ? 26 : 30
    art.oval(x, y + 1, 7, 3, '#2a3c4c66')
    art.rect(x - 5, y - h, 10, h + 1, INK); art.rect(x - 4, y - h + 1, 8, h - 1, WOOD); art.rect(x - 4, y - h + 1, 3, h - 1, '#a06a47')
    art.rect(x - 6, y - h - 3, 12, 4, SNOW); art.rect(x - 5, y - 10, 10, 2, ROPE); art.rect(x - 5, y - 7, 10, 2, '#b69f74')
  }
}
// Planks sink a little under people.
function sag(n, feet, t) {
  const y = DECK_TOP + (n + .5) * (DECK_BOTTOM - DECK_TOP) / SLATS
  let d = Math.sin(n / (SLATS - 1) * Math.PI) * 3
  for (const [a, b] of feet) if (Math.abs(a - DECK) < 40 && b > DECK_TOP - 10 && b < DECK_BOTTOM + 10)
    d += Math.max(0, 1 - Math.abs(b - y) / 46) * (2.2 + Math.sin(t * 8 + n) * 1.1)
  return d
}
function slat(art, n, dx, dy, tone) {
  const y = DECK_TOP + n * (DECK_BOTTOM - DECK_TOP) / SLATS + dy
  art.rect(DECK - 27 + dx, y, 54, 8, INK); art.rect(DECK - 26 + dx, y, 52, 6, tone ? PLANK : PALE)
  art.rect(DECK - 26 + dx, y, 52, 1.5, '#efcb98'); art.rect(DECK - 26 + dx, y + 5, 52, 1.5, '#8d5f3c')
  art.rect(DECK - 22 + dx, y + 2, 2, 2, '#4d5560'); art.rect(DECK + 20 + dx, y + 2, 2, 2, '#4d5560')
}
function beams(art, grow, tilt) {
  const y0 = DECK_BOTTOM + 2, y1 = lerp(DECK_BOTTOM - 6, DECK_TOP - 2, grow)
  for (const s of [-1, 1]) {
    art.line(DECK + s * 17, y0, DECK + s * 17 + tilt * 20, y1, INK, 8)
    art.line(DECK + s * 17, y0, DECK + s * 17 + tilt * 20, y1, '#9a6a45', 5.5)
    art.line(DECK + s * 17 - 1.5, y0, DECK + s * 17 - 1.5 + tilt * 20, y1, '#c69163', 1.5)
  }
}
function hang(art, x0, y0, x1, y1, drop, w = 2, color = ROPE) {
  let [a, b] = [x0, y0]
  for (let n = 1; n <= 10; n++) {
    const k = n / 10, x = lerp(x0, x1, k) + Math.sin(k * Math.PI) * drop * .35 * wind.x, y = lerp(y0, y1, k) + Math.sin(k * Math.PI) * drop
    art.line(a, b, x, y, '#6b563b', w + 1.2); art.line(a, b, x, y, color, w)
    a = x; b = y
  }
}
function bridge(art, c, north, feet, t) {
  const { step } = north, built = ['walk', 'soup', 'done'].includes(step)
  c.save()
  if (built) {
    // A shadow on the gorge floor makes the bridge look suspended.
    c.globalAlpha = .35; art.rect(DECK + 10, DECK_TOP + 34, 50, DECK_BOTTOM - DECK_TOP - 36, '#0a1522'); c.globalAlpha = 1
    beams(art, 1, 0)
    for (let n = 0; n < SLATS; n++) slat(art, n, Math.sin(t * 1.3 + n * .5) * .5 * (1 + wind.force), sag(n, feet, t), n % 2)
    for (const s of [-1, 1]) {
      for (let n = 1; n < SLATS; n += 3) {
        const y = DECK_TOP + n * 8 + sag(n, feet, t)
        art.rect(DECK + s * 27 - 2, y - 11, 4, 14, INK); art.rect(DECK + s * 27 - 1, y - 10, 2, 12, '#a06a47')
      }
      let [a, b] = [DECK + s * 30, DECK_TOP - 14]
      for (let n = 0; n <= SLATS; n++) {
        const x = DECK + s * 28, y = DECK_TOP + n * 8 - 11 + (n < SLATS ? sag(n, feet, t) * 1.2 : 0)
        art.line(a, b, x, y, '#6b563b', 3); art.line(a, b, x, y, ROPE, 1.8); a = x; b = y
      }
    }
    c.restore()
    return
  }
  // Broken: a few crooked planks on each side, rope ends swinging in the wind.
  const nail = step === 'nail', done = nail ? north.studs || 0 : 0
  if (nail || step === 'beam') {
    const [tilt = 0, grow = 1] = nail ? [0, 1] : north.beam || []
    beams(art, grow, nail ? 0 : tilt * .5)
  }
  const near = nail ? 3 + Math.ceil(done / 8 * 6) : 3, far = nail ? 2 + Math.ceil(done / 8 * 5) : 2
  for (let n = 0; n < far; n++) slat(art, n, nail ? 0 : n * 2, nail ? 0 : n * n * 1.5, n % 2)
  for (let n = 0; n < near; n++) slat(art, SLATS - 1 - n, nail ? 0 : -n * 2, nail ? 0 : -n + (n === 2 ? 4 : 0), n % 2)
  if (!nail) {
    art.line(DECK - 14, DECK_TOP + 20, DECK - 20, DECK_TOP + 34, INK, 5); art.line(DECK - 14, DECK_TOP + 20, DECK - 20, DECK_TOP + 33, PLANK, 3)
    for (const [x, n] of [[DECK - 24, 0], [DECK + 25, 2]]) {
      const s = sway(t, n) * 13
      art.line(x, DECK_TOP + 6, x + s * .5, DECK_TOP + 26, ROPE, 2); art.line(x + s * .5, DECK_TOP + 26, x + s, DECK_TOP + 44, ROPE, 2)
    }
  }
  const tied = step === 'beam' || nail
  if (tied) for (const s of [-1, 1]) hang(art, DECK + s * 30, DECK_BOTTOM - 14, DECK + s * 30, DECK_TOP - 14, 7)
  c.restore()
}
// The thrown rope: in flight, just short, caught.
function rope(art, north, t) {
  const [mode, age, , good] = north.rope, k = clock('rope' + mode, age, t)
  const from = [DECK + 10, DECK_BOTTOM + 2], to = [DECK + 10, DECK_TOP - 6]
  if (mode === 'ready') return
  let reach = mode === 'catch' ? 1 : mode === 'fly' ? clamp(k, 0, 1) * (good ? 1 : .55) : .55 * (1 - clamp(k, 0, 1))
  const x = from[0] + Math.sin(reach * 9) * 3, y = lerp(from[1], to[1], reach) - (mode === 'fly' ? Math.sin(clamp(k, 0, 1) * Math.PI) * 26 : 0) + (mode === 'back' ? 14 : 0)
  hang(art, from[0], from[1], x, y, mode === 'back' ? 26 : 10, 2.4)
  art.oval(x, y, 5, 4, '#6b563b'); art.oval(x, y, 3.6, 2.8, ROPE)
}
// After the terrain, before characters: river and mist below, then the bridge.
export function under(art, c, trip, view, t, feet) {
  const north = trip?.north
  if (!north) return
  feel(north, t)
  const { x, y, w, h } = view
  if (y > 15 * TILE || y + h < 5 * TILE) return
  c.save()
  c.clip(outline())
  for (let u = Math.max(100, Math.floor(x / 6) * 6); u < x + w + 6; u += 6) {
    const [top, low] = rim(Math.min(u, WIDTH - 1)), v = top + (low - top) * .74 + Math.sin(u * .023) * 5
    art.rect(u, v, 6, 5, '#3e7396'); art.rect(u, v + 1, 6, 1, '#5f9dbd')
    if ((Math.floor(u / 6) * 7 + Math.floor(t * 5)) % 9 === 0) art.rect(u, v + 2, 5, 1, '#d5f0fb')
  }
  for (let n = 0; n < 11; n++) {
    const wide = w + 260, u = x - 130 + ((art.rnd(n + 9) * wide + t * (5 + n % 4 * 3) * (1 + wind.force * 2)) % wide)
    const [top, low] = rim(clamp(u, 100, WIDTH - 1))
    const v = lerp(top, low, .58 + art.rnd(n + 31) * .34) + Math.sin(t * .4 + n) * 3
    art.oval(u, v, 62 + n % 3 * 18, 9 + n % 2 * 4, n % 2 ? '#d8e8f022' : '#c3d8e51c')
  }
  c.restore()
  if (x > DECK + 80 || x + w < DECK - 80) return
  posts(art, DECK_TOP - 1, true)
  bridge(art, c, north, feet, t)
  if (north.rope) rope(art, north, t)
}

// Houses: baked by prop in world/props.js, origin on the ground at the door.
function roof(art, c, w, h, top, color, dark, ridge = .42) {
  const { rect, rnd } = art, half = w / 2
  c.beginPath(); c.moveTo(-half, top + h); c.lineTo(-half * ridge, top); c.lineTo(half * ridge, top); c.lineTo(half, top + h); c.closePath()
  c.fillStyle = INK; c.fill(); c.lineWidth = 3; c.strokeStyle = INK; c.stroke()
  c.save(); c.clip()
  for (let y = 0; y < h; y += 7) for (let x = -half; x < half; x += 9) rect(x + y % 2 * 4, top + y, 8, 6, (Math.floor(x / 9) + y / 7) % 3 ? color : dark)
  // Snow on the roof with an uneven edge.
  for (let x = -half; x < half; x += 4) rect(x, top - 2, 4, h * .3 + rnd(x + w) * h * .3, SNOW)
  for (let x = -half; x < half; x += 4) rect(x, top + h - 4 - rnd(x + 50) * 4, 4, 9, SNOW)
  c.restore()
  // Icicles under the eaves.
  for (let x = -half + 4; x < half - 3; x += 6) { const n = rnd(x * 3 + w); if (n > .3) { rect(x, top + h, 2, 2 + n * 8, '#dff3fb'); rect(x, top + h, 1, 1 + n * 5, '#ffffff') } }
}
function logs(art, w, h, light = '#a87650', dark = '#80543a') {
  const { rect } = art
  rect(-w / 2 - 1, -h - 1, w + 2, h + 2, INK)
  for (let y = -h; y < 0; y += 6) { rect(-w / 2, y, w, 6, dark); rect(-w / 2, y, w, 4, light); rect(-w / 2, y, w, 1, '#c99a70') }
}
function pane(art, x, y, w = 14, h = 12) {
  const { rect } = art
  rect(x - 2, y - 2, w + 4, h + 4, INK); rect(x - 1, y - 1, w + 2, h + 2, '#c99a70'); rect(x, y, w, h, '#ffd67a'); rect(x, y, w, 4, '#ffe9ad')
  rect(x + w / 2 - 1, y, 2, h, '#80543a'); rect(x - 2, y + h + 1, w + 4, 3, SNOW)
}
function door(art, x, w, h, color) {
  const { rect } = art
  rect(x - 2, -h - 2, w + 4, h + 3, INK); rect(x, -h, w, h, color); rect(x, -h, 3, h, '#ffffff30'); rect(x + w / 2, -h, 1, h, INK); rect(x + w - 4, -h / 2, 2, 3, '#ffd66b')
  rect(x - 4, 0, w + 8, 3, '#8aa0ac'); rect(x - 4, 0, w + 8, 1, SNOW)
}
function chimney(art, x, y, h, w = 14) {
  const { rect } = art
  rect(x - 1, y - h - 1, w + 2, h + 2, INK)
  for (let v = 0; v < h; v += 5) for (let u = 0; u < w; u += 7) rect(x + u, y - h + v, 6, 4, (u + v) % 3 ? '#8d9aa5' : '#75838f')
  rect(x - 3, y - h - 4, w + 6, 4, SNOW)
}
export function house(art, c, kind) {
  if (!kind.startsWith('north_')) return false
  const { rect, oval, line } = art
  oval(4, 1, 66, 8, '#5c778566')
  if (kind === 'north_shed') {
    // Carpenter's shed, open on one side: sawhorse, timber, saws and planes on the wall.
    chimney(art, 34, -52, 24)
    logs(art, 112, 46)
    rect(-54, -40, 58, 40, '#4a3230'); rect(-52, -38, 54, 36, '#5d3f38'); rect(-54, -4, 58, 4, '#3b2829')
    for (const [x, a] of [[-46, 0], [-34, 3], [-22, 1]]) { rect(x, -36 + a, 8, 3, '#b7c0c8'); rect(x + 2, -34 + a, 3, 11, WOOD) }
    line(-12, -33, -2, -24, '#c9d2d9', 3); rect(-15, -36, 5, 5, WOOD)
    rect(-48, -15, 40, 4, PALE); rect(-45, -11, 3, 11, WOOD); rect(-15, -11, 3, 11, WOOD); rect(-42, -20, 26, 5, '#c69163')
    for (let n = 0; n < 5; n++) oval(-40 + n * 6, -2, 3, 1.5, '#ecd0a0')
    door(art, 14, 18, 30, '#a55b3c'); pane(art, 38, -33, 12)
    roof(art, c, 130, 32, -78, '#8d5742', '#74443a', .8)
    for (const [x, y] of [[50, 0], [58, 0], [54, -7]]) { oval(x, y - 4, 5, 5, INK); oval(x, y - 4, 4, 4, '#d9ab74'); oval(x, y - 4, 2, 2, '#a5714a') }
    rect(-64, -40, 5, 41, INK); rect(-63, -40, 3, 40, PALE); rect(-70, -34, 4, 35, INK); rect(-69, -34, 2, 34, '#c69163')
  } else if (kind === 'north_farm') {
    // Sheep barn: red walls under a round roof, hay in the loft, wool drying at the door.
    rect(-52, -53, 104, 54, INK)
    for (let x = -51; x < 51; x += 8) { rect(x, -52, 7, 52, '#b0503f'); rect(x, -52, 2, 52, '#cf6d55') }
    rect(-51, -30, 102, 3, '#f0e2cd')
    rect(-17, -26, 34, 27, INK); rect(-15, -25, 14, 25, '#8a3a32'); rect(1, -25, 14, 25, '#8a3a32')
    line(-15, -25, -1, 0, '#f0e2cd', 2); line(-1, -25, -15, 0, '#f0e2cd', 2); line(1, -25, 15, 0, '#f0e2cd', 2); line(15, -25, 1, 0, '#f0e2cd', 2)
    pane(art, -42, -24, 13); pane(art, 29, -24, 13)
    c.beginPath(); c.moveTo(-60, -48); c.quadraticCurveTo(-54, -92, 0, -96); c.quadraticCurveTo(54, -92, 60, -48); c.closePath()
    c.fillStyle = '#7d8f9c'; c.fill(); c.strokeStyle = INK; c.lineWidth = 3; c.stroke()
    c.save(); c.clip(); for (let x = -60; x < 60; x += 4) rect(x, -100, 4, 27 + art.rnd(x + 7) * 16, SNOW); for (let x = -60; x < 60; x += 4) rect(x, -53 - art.rnd(x) * 3, 4, 8, SNOW); c.restore()
    oval(0, -62, 14, 13, INK); oval(0, -62, 12, 11, '#5d3f38'); for (let n = 0; n < 7; n++) line(-9 + n * 3, -52, -11 + n * 3.6, -63 - n % 3 * 2, '#e3bd5c', 2.4)
    line(-52, -38, -74, -34, ROPE, 1.4); for (const x of [-58, -67]) { oval(x, -30, 5, 6, '#d9d2c4'); oval(x, -31, 4, 5, '#fffaf0') }
    rect(-75, -36, 3, 37, WOOD)
  } else if (kind === 'north_forge') {
    // Smithy: stone walls, a large chimney, an open hearth, an anvil outside.
    chimney(art, -44, -44, 52, 26)
    rect(-53, -47, 106, 48, INK)
    for (let y = 0; y < 47; y += 8) for (let x = 0; x < 104; x += 13) rect(-52 + (x + (y / 8 % 2) * 6) % 104, -46 + y, 12, 7, (x + y) % 5 ? '#7f8c97' : '#93a1ab')
    oval(-30, -16, 17, 18, INK); rect(-47, -16, 34, 17, INK); oval(-30, -14, 13, 14, '#7a2c1c'); rect(-43, -13, 26, 13, '#7a2c1c'); oval(-30, -8, 11, 9, '#f0752c'); oval(-30, -5, 7, 6, '#ffd257')
    door(art, 0, 18, 30, '#5a4a52'); pane(art, 30, -34, 14)
    roof(art, c, 126, 27, -72, '#59636f', '#48515d', .62)
    rect(40, -8, 14, 9, WOOD); rect(36, -14, 22, 6, INK); rect(37, -14, 20, 4, '#737f8b'); rect(31, -13, 7, 3, '#737f8b'); rect(37, -14, 20, 1, '#c3ccd4')
    rect(22, -52, 26, 11, INK); rect(23, -51, 24, 9, '#caa06d'); rect(28, -49, 9, 3, '#55616d'); rect(36, -51, 4, 7, '#55616d')
    for (const x of [58, 63]) { rect(x, -30, 3, 31, INK); rect(x + 1, -30, 1, 30, '#9aa6b0') }
  } else if (kind === 'north_stall') {
    // Tea stall: striped awning, open counter, lanterns, benches.
    rect(-50, -44, 100, 45, INK); rect(-48, -43, 96, 43, '#6b4632'); rect(-48, -20, 96, 21, '#a87650'); rect(-48, -20, 96, 3, '#d9ab74')
    for (const x of [-38, -26, 18, 30]) { rect(x, -38, 8, 9, ['#cfe3ea', '#e58e6a', '#f0d79a', '#a6c79b'][Math.abs(x) % 4]); rect(x, -39, 8, 2, INK) }
    rect(-44, -29, 90, 2, '#c69163')
    for (let x = -46; x < 46; x += 10) rect(x, -16, 8, 13, '#8d5f43')
    oval(-6, -25, 9, 8, INK); oval(-6, -25, 7.5, 6.5, '#50606e'); rect(-9, -34, 6, 3, '#50606e'); line(2, -27, 8, -31, '#50606e', 3); oval(-8, -27, 2, 2, '#a5b6c2')
    for (const x of [20, 30, 38]) { rect(x, -23, 6, 4, '#fff4e0'); rect(x, -22, 6, 1, '#d9584c') }
    c.beginPath(); c.moveTo(-60, -40); c.lineTo(-48, -76); c.lineTo(48, -76); c.lineTo(60, -40); c.closePath(); c.fillStyle = INK; c.fill(); c.strokeStyle = INK; c.lineWidth = 3; c.stroke()
    c.save(); c.clip(); for (let n = 0; n < 8; n++) { c.beginPath(); c.moveTo(-48 + n * 12, -76); c.lineTo(-36 + n * 12, -76); c.lineTo(-45 + n * 15, -40); c.lineTo(-60 + n * 15, -40); c.fillStyle = n % 2 ? '#fff4e0' : '#cf4f43'; c.fill() }
    for (let x = -60; x < 60; x += 4) rect(x, -80, 4, 11 + art.rnd(x + 3) * 11, SNOW); c.restore()
    for (let n = 0; n < 8; n++) oval(-52 + n * 15, -40, 7, 5, n % 2 ? '#fff4e0' : '#cf4f43')
    for (const x of [-54, 54]) { line(x, -38, x, -31, INK, 1); oval(x, -24, 6, 7, INK); oval(x, -24, 5, 6, '#f08a3c'); oval(x, -24, 2.5, 5, '#ffd56b'); rect(x - 3, -32, 6, 2, INK) }
  } else if (kind === 'north_home') {
    // Xiaotang's house: a steep blue roof, a round window, red mittens on the line.
    chimney(art, 20, -58, 26, 12)
    logs(art, 88, 36, '#c9a07a', '#a57b58')
    door(art, -10, 20, 28, '#d9584c'); oval(0, -21, 4, 4, '#ffd67a')
    pane(art, -36, -27, 15); pane(art, 21, -27, 15)
    c.beginPath(); c.moveTo(-60, -30); c.lineTo(0, -100); c.lineTo(60, -30); c.closePath(); c.fillStyle = INK; c.fill(); c.strokeStyle = INK; c.lineWidth = 3; c.stroke()
    c.save(); c.clip(); for (let y = -100; y < -30; y += 7) for (let x = -60; x < 60; x += 9) rect(x + Math.abs(y) % 2 * 4, y, 8, 6, (Math.floor(x / 9) + Math.floor(y / 7)) % 3 ? '#4f7fae' : '#3f6a97')
    for (let x = -60; x < 60; x += 4) { const y = -100 + Math.abs(x) * 1.17; rect(x, y - 3, 4, 13 + art.rnd(x + 21) * 9, SNOW) } rect(-60, -35, 120, 6, SNOW); c.restore()
    for (let x = -54; x < 54; x += 6) if (art.rnd(x) > .35) rect(x, -30, 2, 3 + art.rnd(x + 9) * 7, '#dff3fb')
    oval(0, -52, 10, 10, INK); oval(0, -52, 8, 8, '#ffd67a'); rect(-1, -60, 2, 16, '#80543a'); rect(-8, -53, 16, 2, '#80543a')
    line(46, -24, 68, -20, ROPE, 1.4); rect(67, -23, 3, 24, WOOD); for (const x of [51, 59]) { rect(x, -22, 5, 7, '#e2607c'); rect(x + 4, -20, 2, 3, '#e2607c'); rect(x, -22, 5, 2, '#fff4e0') }
  }
  return true
}
// Smoke, kettle steam and glowing fire move, so they are drawn separately from the baked houses.
const SMOKE = [[39, 18, 41, -106, 1], [52, 16, -31, -122, 1.5], [41, 6, 26, -112, .9], [25, 31, -6, -58, .7]]
function breath(art, objects, view, t) {
  for (const [i, j, dx, dy, big] of SMOKE) {
    const u = i * TILE + 12 + dx, v = j * TILE + 21 + dy
    if (u < view.x - 60 || u > view.x + view.w + 60 || v < view.y - 60 || v > view.y + view.h + 90) continue
    objects.push([j * TILE + 22, () => {
      for (let n = 0; n < 5; n++) {
        const k = (t * .28 + n / 5) % 1
        art.oval(u + sway(t, n) * k * 30, v - k * 34 * big, (3 + k * 7) * big, (2.5 + k * 5) * big, k > .7 ? '#e9f1f422' : '#e9f1f455')
      }
      if (i === 52) art.glow(u + 1, v + 114, 22 + Math.sin(t * 9) * 3, '#ff8a3c66')
    }])
  }
}

// ---- House by house ----
const TANG_CALL = 7
function family(art, c, objects, north, me, t, ids, calls) {
  const { step } = north, done = step === 'done'
  if (step === 'walk' || step === 'soup') return
  const shout = t % TANG_CALL < 2.2 && !done
  const look = (x, y) => (Math.round(Math.atan2(x - me[0], me[1] - y) * 4 / Math.PI) + 8) % 8
  const near = (x, y) => Math.hypot(x - me[0], y - me[1]) < 70
  {
    const [u, v] = done ? at(39, 8) : at(36, 16)
    objects.push([v, () => {
      // Usually stooped and rubbing his hands; when Xiaotang calls he straightens up and looks
      // across.
      const up = shout && step === 'gather'
      person(art, c, 'mubo', u, v, up ? 4 : near(u, v) ? look(u, v) : 0, { t, rub: !up && !done, lean: up ? 0 : .05, lift: up ? 1 : 0, bare: north.gone })
      if (calls.has('north_mubo')) onTop(c, () => call(art, u, v, t))
    }])
  }
  {
    const [u, v] = at(36, 8)
    objects.push([v, () => {
      const hop = done ? Math.max(0, Math.sin(t * 5)) * 2 : shout ? Math.abs(Math.sin(t * 9)) * 3 : 0
      person(art, c, 'tang', u, v, near(u, v) ? look(u, v) : 0, { t, lift: hop, wave: shout || step === 'rope' })
      if (shout && !near(u, v)) for (let n = 0; n < 3; n++) art.line(u - 13 + n * 13, v + 5 + n % 2 * 2, u - 15 + n * 15, v + 10, '#fff6dccc', 1.6)
    }])
  }
  // A row of snowmen, one per day the bridge has been down. Once it stands, one more each day, and
  // two of the trainers after a day away.
  const count = Math.min(north.snowmen, 18)
  for (let n = 0; n < count; n++) {
    const x = 45.2 * TILE + n % 9 * 21, y = (n < 9 ? 7.1 : 8.2) * TILE
    objects.push([y, () => snowman(art, x, y, n)])
  }
}
function guests(art, c, objects, north, players) {
  if (north.step !== 'done' || north.day < 1) return
  players.forEach((p, i) => {
    const x = 54.6 * TILE + i * 26, y = 8.2 * TILE
    objects.push([y, () => {
      snowman(art, x, y, i + 1)
      // The snowmen wear this trainer's hair and hat.
      c.save(); c.beginPath(); c.rect(x - 14, y - 36, 28, 15.5); c.clip()
      art.hero(art.dressed(p.look, p.outfit, p.accessories), x, y - 4, 0, null, .95)
      c.restore()
    }])
  })
}
function hauler(art, c, objects, north, t, ids, calls) {
  const { step } = north, [u, v] = at(30, 15)
  if (step === 'walk' || step === 'soup' || step === 'done' && north.gone) return
  const flex = north.fx.find(e => e[1] === 'flex'), flexing = flex && clock('fx' + flex[0], flex[4], t) < 2.2
  let pose = 'idle', slide = 0
  if (step === 'gather' && !flexing) {
    if (north.mats.length === 3) pose = 'flex'
    else {
      // Pushes the beam, lets go to grab the rope, the beam slides, hugs it again.
      const k = t % 5.4
      slide = k < 2.4 ? k / 2.4 : k < 3.2 ? 1 - span(k, 2.6, 3.2) * 1.15 : -.15 + span(k, 3.8, 5.4) * .15
      pose = k < 2.4 ? 'push' : k < 3.7 ? 'flail' : 'push'
    }
  } else if (flexing) pose = 'flex'
  else if (step === 'bird') pose = 'flail'
  else if (step === 'beam') pose = Math.abs(north.beam?.[0] || 0) > .55 ? 'flail' : 'lift'
  else if (step === 'nail') pose = north.fx.some(e => e[1] === 'bonk' && clock('fx' + e[0], e[4], t) < 1) ? 'flail' : 'idle'
  if (step === 'gather') {
    // The beam reaches across onto the far edge.
    const y = v - 12 - slide * 26
    objects.push([v + 1, () => { art.line(u + 15, y + 8, u + 15, y - 62, INK, 11); art.line(u + 15, y + 8, u + 15, y - 62, '#8d5f43', 8); art.line(u + 13, y + 8, u + 13, y - 62, '#b98452', 2); art.oval(u + 15, y + 9, 5.5, 3.5, INK); art.oval(u + 15, y + 9, 4.4, 2.6, PALE) }])
  }
  objects.push([v, () => {
    machamp(art, c, ids, u, v, step === 'gather' || step === 'beam' || step === 'rope' ? 4 : 0, pose, t)
    if (pose === 'flail') for (let n = 0; n < 3; n++) { const k = (t * 1.6 + n / 3) % 1; art.oval(u - 14 + n * 14, v - 40 - k * 9, 1.6, 2.4, '#bfe8fa') }
    if (step === 'done') { art.rect(u - 26, v - 16, 13, 3, WOOD); art.rect(u - 26, v - 28, 3, 28, INK); art.rect(u - 25, v - 28, 1, 28, '#c69163'); art.rect(u - 15, v - 15, 2, 15, INK) }
    if (calls.has('bridge')) onTop(c, () => call(art, u, v - 6, t))
  }])
  // Borrowed things pile up beside the bridge.
  if (['gather', 'rope', 'bird'].includes(step)) {
    const [a, b] = at(27, 16)
    objects.push([b, () => {
      if (north.mats.includes('timber')) { for (const d of [0, 8]) { art.rect(a - 28, b - 7 - d * .6, 56, 7, INK); art.rect(a - 27, b - 6 - d * .6, 54, 5, '#a06a47'); art.rect(a - 27, b - 6 - d * .6, 54, 1.5, '#d9ab74') } }
      if (north.mats.includes('north_rope') && step === 'gather') { art.oval(a - 14, b - 14, 10, 6, '#6b563b'); art.oval(a - 14, b - 15, 8.5, 5, ROPE); art.oval(a - 14, b - 16, 4, 2, '#8d7434') }
      if (north.mats.includes('stone')) { art.rect(a + 6, b - 24, 16, 11, INK); art.rect(a + 7, b - 23, 14, 9, '#b98452'); for (let n = 0; n < 4; n++) art.rect(a + 8 + n * 3, b - 26, 2, 5, '#aeb9c4') }
    }])
  }
}
// Skarmory circles, steals the rope, lands on the path, and guards the nest on the post once
// reconciled.
function skarmory(art, c, objects, north, t, ids, calls) {
  const { step } = north, post = [34.4 * TILE, 14 * TILE + 8], nested = north.nest
  objects.push([post[1], () => {
    const [u, v] = post
    art.rect(u - 5, v - 46, 11, 47, INK); art.rect(u - 4, v - 45, 9, 45, WOOD); art.rect(u - 4, v - 45, 3, 45, '#a06a47')
    art.oval(u, v - 46, 15, 6, INK); art.oval(u, v - 47, 14, 5, nested ? '#b08a56' : '#8d7048')
    for (let n = 0; n < 9; n++) art.line(u - 13 + n * 3, v - 44, u - 15 + n * 3.6, v - 50 - n % 3, n % 2 ? '#c69163' : '#70503a', 1.4)
    if (nested) {
      hang(art, u - 13, v - 48, u + 13, v - 48, 4, 2)
      for (const [n, dx] of [[0, -7], [1, 1], [2, 8]]) mon(art, ids, 'skarmory', u + dx, v - 47 - Math.max(0, Math.sin(t * 7 + n * 2)) * 2, 0, 15, t + n)
    }
  }])
  if (step === 'bird') {
    const [u, v] = at(32, 19), flap = Math.sin(t * 6)
    objects.push([v, () => {
      hang(art, DECK + 31, DECK_BOTTOM - 8, u + 8, v - 14 + flap, 10, 2.4)
      art.oval(u, v + 1, 16, 5, '#3b516055')
      mon(art, ids, 'skarmory', u, v - Math.max(0, flap) * 2, 0, 46, t)
      if (calls.has('north_bird')) onTop(c, () => call(art, u, v - 12, t))
    }])
  } else if (nested && step !== 'walk') {
    const k = t % 9, away = k < 5 ? 0 : Math.sin((k - 5) / 4 * Math.PI)
    const u = post[0] + 24 + away * 130, v = post[1] - 40 - away * 46
    objects.push([post[1] + 1, () => mon(art, ids, 'skarmory', u, v + Math.sin(t * 8) * (away ? 2 : 0), k > 7 || k < 5 ? 2 : 6, 38, t, away ? 'Walk' : 'Idle')])
  }
}
export function sky(art, c, north, t, ids) {
  if (north.nest || north.step === 'bird') return
  const a = t * .5, u = DECK + 40 + Math.cos(a) * 170, v = 220 + Math.sin(a) * 62
  art.oval(u - 20, v + 74, 13, 4, '#20344755')
  mon(art, ids, 'skarmory', u, v + Math.sin(t * 5) * 2, Math.sin(a) > 0 ? 2 : 6, 40, t, 'Walk')
}
function fold(art, c, objects, north, t, ids, calls, me) {
  const [x0, y0, x1, y1] = PEN, open = north.gate, has = north.mats.includes('north_rope')
  const X0 = x0 * TILE + 12, X1 = x1 * TILE + 12, Y0 = y0 * TILE + 14, Y1 = y1 * TILE + 14
  const post = (x, y, lean = 0) => { art.line(x, y + 1, x + lean, y - 17, INK, 6); art.line(x, y, x + lean, y - 16, '#9a6a45', 4); art.rect(x + lean - 3, y - 19, 6, 3, SNOW) }
  const rail = (xa, ya, xb, yb) => { for (const h of [6, 13]) { art.line(xa, ya - h, xb, yb - h, INK, 4); art.line(xa, ya - h, xb, yb - h, '#b98452', 2.4) } }
  for (const y of [Y0, Y1]) objects.push([y, () => {
    for (let x = X0; x < X1 - 1; x += TILE) rail(x, y, Math.min(X1, x + TILE), y)
    for (let x = X0; x <= X1; x += TILE) post(x, y, !has && y === Y0 && x === X0 + 72 ? 5 : 0)
  }])
  for (let y = y0; y < y1; y++) {
    const a = y * TILE + 14, b = a + TILE
    objects.push([a + 12, () => { rail(X0, a, X0, b); if (y !== 17 && y !== 16 && y !== 18) rail(X1, a, X1, b); if (y > y0) { post(X0, a); if (y !== 18) post(X1, a) } }])
  }
  // The low gate for the sheep, two tiles wide with a low lintel; people wait outside.
  const g0 = 17 * TILE + 2, g1 = 19 * TILE - 2
  objects.push([g1, () => {
    post(X1, g0); post(X1, g1)
    for (const y of [g0, g1]) flag(art, c, X1, y - 12, 18, ['#d9584c', '#fff4e0'], t, y)
    art.line(X1, g0 - 19, X1, g1 - 19, INK, 5); art.line(X1, g0 - 19, X1, g1 - 19, '#cf6d55', 3)
    if (!open) rail(X1, g0, X1, g1)
    else { rail(X1, g1, X1 + 30, g1 + 5); art.line(X1 + 30, g1 + 6, X1 + 30, g1 - 10, INK, 4) }
  }])
  const wool = (u, v, face, walk, n, pet) => {
    art.oval(u, v + 1, 10, 3, '#5c778555')
    mon(art, ids, 'mareep', u, v - (walk ? Math.abs(Math.sin(t * 11 + n)) * 2 : 0), face, 28, t + n, walk ? 'Walk' : 'Idle')
    if (pet) heart(art, u, v - 32 - Math.sin(t * 4 + n) * 2)
  }
  if (north.sheep) north.sheep.forEach(([x, y, face, walk, inside], n) => {
    const [u, v] = ease('sheep' + n, x, y, t)
    objects.push([v, () => { wool(u, v, face, walk, n); if (!inside && Math.hypot(u - me[0], v - me[1]) < 84) { art.oval(u + 9, v - 26, 1.6, 2.4, '#bfe8fa'); art.oval(u + 12, v - 22, 1.3, 2, '#bfe8fa') } }])
  })
  else if (has) for (let n = 0; n < 3; n++) {
    // Stays in the pen afterwards; everyone crowds to the fence when someone comes.
    const close = Math.hypot(me[0] - 15 * TILE - 12, me[1] - 21 * TILE) < 80
    const k = t * .16 + n * 2.3, dest = close ? [13.4 * TILE + n * 30, 19.4 * TILE] : [(14.5 + Math.sin(k) * 1.7) * TILE, (17.6 + Math.sin(k * 1.7 + n) * 1.3) * TILE]
    const old = spots.get('fold' + n), [u, v] = ease('fold' + n, ...dest, t), walk = !!old && Math.hypot(dest[0] - u, dest[1] - v) > 6
    const baa = north.fx.some(e => e[1] === 'baa' && clock('fx' + e[0], e[4], t) < 2)
    objects.push([v, () => wool(u, v, close ? 0 : Math.cos(k) > 0 ? 6 : 2, walk, n, baa)])
  }
  const [u, v] = at(20, 20)
  if (north.step !== 'soup') objects.push([v, () => { person(art, c, 'qiu', u, v, Math.hypot(u - me[0], v - me[1]) < 70 ? (Math.round(Math.atan2(u - me[0], me[1] - v) * 4 / Math.PI) + 8) % 8 : has ? 0 : 6, { t, lift: !has && t % 3 < .8 ? Math.abs(Math.sin(t * 8)) * 2 : 0 }); if (calls.has('north_rope')) onTop(c, () => call(art, u, v, t)) }])
}
const TRAIL = [[46, 20], [49, 24], [45, 27], [49, 29], [51, 33]]
function prints(art, a, b, k = 1) {
  const [u, v] = at(...a), [x, y] = at(...b), d = Math.hypot(x - u, y - v), n = Math.floor(d / 13)
  for (let i = 1; i < n * k; i++) {
    const s = i % 2 ? 3 : -3, p = u + (x - u) * i / n - (y - v) / d * s, q = v + (y - v) * i / n + (x - u) / d * s
    art.oval(p, q, 2.6, 2, '#7d97a5'); art.oval(p, q + .5, 1.8, 1.2, '#5f7a8a')
  }
}
// A nest of rocks to hide a little one: two large ones with a dark gap between.
function nook(art, c, u, v) {
  const { rect, oval } = art
  oval(u, v + 3, 27, 6, '#5c778566'); oval(u + 1, v - 5, 13, 13, INK); oval(u + 1, v - 4, 11, 11, '#1b2532')
  stone(c, u - 15, v + 4, 21, 22); stone(c, u + 16, v + 4, 20, 18, true)
  rect(u - 7, v - 20, 17, 3, SNOW); rect(u - 9, v - 18, 21, 3, SNOW)
}
const poly = (c, x, y, w, h, points) => { c.beginPath(); for (const [a, b] of points) c.lineTo(x + a * w, y + b * h); c.closePath(); c.fill() }
function stone(c, x, y, w, h, flip) {
  const m = flip ? -1 : 1
  const shape = [[-.5, 0], [-.52, -.4], [-.34, -.82], [.05, -1], [.36, -.8], [.52, -.35], [.48, 0]]
  c.fillStyle = INK; poly(c, x, y + 1.5, (w + 4) * m, h + 4, shape)
  c.fillStyle = '#566c83'; poly(c, x, y, w * m, h, shape)
  c.fillStyle = '#7f96a9'; poly(c, x, y, w * m, h, [[-.5, -.05], [-.52, -.4], [-.34, -.82], [.05, -1], [.1, -.5], [-.12, -.08]])
  c.fillStyle = '#a9bcc9'; poly(c, x, y, w * m, h, [[-.42, -.42], [-.3, -.74], [-.02, -.6], [-.1, -.34]])
  c.fillStyle = SNOW; poly(c, x, y, w * m, h, [[-.45, -.58], [-.34, -.84], [.05, -1.06], [.38, -.84], [.45, -.62], [.26, -.7], [.1, -.58], [-.08, -.72], [-.24, -.56]])
}
function pot(art, u, v) {
  art.oval(u, v, 9, 4, INK); art.rect(u - 9, v - 8, 18, 8, INK); art.rect(u - 8, v - 8, 16, 7, '#5b6672'); art.rect(u - 8, v - 8, 4, 7, '#8794a1'); art.oval(u, v - 8, 9, 3.4, INK); art.oval(u, v - 8, 7.4, 2.3, '#2b333c')
  art.rect(u + 3, v - 11, 5, 4, '#a5bcba'); art.rect(u + 2, v - 8, 2, 2, INK) // chipped
}
function smith(art, c, objects, north, t, ids, calls, me) {
  const n = north.trail, home = n === 7
  if (north.step !== 'soup') {
    const [u, v] = at(55, 18)
    objects.push([v, () => { person(art, c, 'tie', u, v, Math.hypot(u - me[0], v - me[1]) < 70 ? (Math.round(Math.atan2(u - me[0], me[1] - v) * 4 / Math.PI) + 8) % 8 : 0, { t, hammer: home }); if (calls.has('stone')) onTop(c, () => call(art, u, v, t)) }])
  }
  if (!home) {
    prints(art, [51, 18], TRAIL[0])
    for (let k = 1; k <= Math.min(4, n - 1); k++) prints(art, TRAIL[k - 1], TRAIL[k])
    const shown = Math.max(1, Math.min(4, n))
    const [a, b] = at(...TRAIL[1]), [d, e] = at(...TRAIL[2]), [g, h] = at(...TRAIL[3])
    if (n <= 1) { const [u, v] = at(...TRAIL[0]); for (let k = 0; k < 6; k++) art.oval(u - 9 + k % 3 * 9, v - 3 + Math.floor(k / 3) * 7, 3, 2.3, '#5f7a8a') }
    if (shown >= 2) objects.push([b, () => { c.save(); c.lineWidth = 5; c.strokeStyle = INK; c.beginPath(); c.arc(a, b - 4, 6, Math.PI * .75, Math.PI * 1.75); c.stroke(); c.lineWidth = 3; c.strokeStyle = '#9aa6b0'; c.stroke(); c.restore(); art.rect(a + 4, b - 9, 2, 2, '#e8eef2') }])
    if (n === 3) objects.push([e, () => pot(art, d, e)])
    if (shown >= 4) objects.push([h, () => { art.line(g - 9, h + 1, g + 5, h - 11, INK, 5); art.line(g - 9, h, g + 5, h - 11, '#b98452', 3); art.rect(g + 3, h - 14, 6, 4, WOOD); art.rect(g - 12, h - 1, 4, 3, '#9aa6b0') }])
    if (shown >= 2 && n < 6) for (const [x, y] of [TRAIL[shown - 1]]) { const [u, v] = at(x, y); if (Math.sin(t * 3) > .6) { art.rect(u + 8, v - 16, 1, 7, '#fff8c8'); art.rect(u + 5, v - 13, 7, 1, '#fff8c8') } }
  }
  if (n === 5) {
    // Three crevices to hide in.
    for (const [x, y] of [[51, 33], [43, 30], [54, 27]]) { const [u, v] = at(x, y); objects.push([v - 1, () => { nook(art, c, u, v) }]) }
  }
  if (north.aron) {
    const [x, y, mode, face, walk] = north.aron, [u, v] = ease('aron', x, y, t), age = mode === 'full'
    objects.push([v, () => {
      if (mode === 'hide') {
        c.save(); c.beginPath(); c.rect(u - 9, v - 13, 18, 15); c.clip(); mon(art, ids, 'aron', u, v + 6 + Math.max(0, Math.sin(t * 1.7)) * 5, 0, 24, t); c.restore()
      } else {
        art.oval(u, v + 1, 9, 3, '#5c778566')
        const fat = age ? 1.14 : 1
        c.save(); c.translate(u, v - (mode === 'dash' ? Math.abs(Math.sin(t * 20)) * 4 : 0)); c.scale(fat, 1); mon(art, ids, 'aron', 0, 0, face, 24, t, walk ? 'Walk' : 'Idle'); c.restore()
        if (mode === 'dash') for (let k = 1; k < 4; k++) art.oval(u - 6 * k, v + 1, 5 - k, 3 - k * .6, '#eef5f8aa')
        if (mode === 'eat') for (let k = 0; k < 3; k++) { const p = (t * 3 + k / 3) % 1; art.rect(u - 12 - p * 8, v - 7 - Math.sin(p * 3) * 7, 2, 2, '#8794a1') }
      }
    }])
  }
  if (north.pot) objects.push([north.pot[1], () => pot(art, ...north.pot)])
  else if (n === 4 || n === 5) objects.push([me[1] + .5, () => { c.save(); c.translate(me[0] + 10, me[1] - 3); c.scale(.72, .72); pot(art, 0, 0); c.restore() }])
  for (const [x, y, age] of north.nails || []) {
    const k = clamp(clock('nail' + x + ',' + y, age, t) / .5, 0, 1), up = Math.sin(k * Math.PI) * 20
    objects.push([y, () => { art.oval(x, y + 1, 5, 2, '#5c778566'); art.line(x - 3, y - 1 - up, x + 3, y - 6 - up, INK, 4.6); art.line(x - 3, y - 1 - up, x + 3, y - 6 - up, '#d5dde3', 2.4); art.line(x, y - 9 - up, x + 6, y - 4 - up, INK, 4.6); art.line(x + 1, y - 8 - up, x + 5, y - 4 - up, '#d5dde3', 2.4); if (Math.sin(t * 5 + x) > .7) art.rect(x + 1, y - 12, 2, 5, '#fff8c8') }])
  }
  if (home && north.step !== 'soup') {
    const [u, v] = at(49, 18), munch = north.fx.find(e => e[1] === 'burp2'), k = munch ? clock('fx' + munch[0], munch[4], t) : 9
    objects.push([v, () => {
      art.oval(u, v + 1, 9, 3, '#5c778566'); c.save(); c.translate(u, v); c.scale(k > 1.4 && k < 1.8 ? 1.15 : 1, k > 1.4 && k < 1.8 ? .9 : 1); mon(art, ids, 'aron', 0, 0, 0, 24, t); c.restore()
      if (k < 1.3) { art.rect(u - 8, v - 12 + Math.sin(t * 20), 9, 2, '#dfe6ec'); art.oval(u - 9, v - 11, 3, 2.4, '#dfe6ec') }
      if (k > 1.4 && k < 3) { const p = span(k, 1.4, 2); art.line(u + 8 + p * 12, v - 9 - Math.sin(p * Math.PI) * 14, u + 12 + p * 12, v - 5 - Math.sin(p * Math.PI) * 14, '#c3ccd4', 2) }
    }])
  }
}
function tea(art, c, objects, north, t, ids, calls, me) {
  const has = north.mats.includes('timber'), [u, v] = at(28, 31)
  const face = (x, y) => (Math.round(Math.atan2(x - me[0], me[1] - y) * 4 / Math.PI) + 8) % 8
  if (north.step !== 'soup') objects.push([v, () => { person(art, c, 'nuan', u, v, Math.hypot(u - me[0], v - me[1]) < 70 ? face(u, v) : 0, { t, ladle: true, lean: Math.sin(t * 1.4) * .03 }); if (calls.has('timber')) onTop(c, () => call(art, u, v, t)) }])
  const puff = (x, y, n, tilt = 0, squash = 1, spin = null) => {
    c.save(); c.translate(x, y); if (tilt) c.rotate(tilt); c.scale(2 - squash, squash)
    mon(art, ids, 'hoppip', 0, 0, spin === null ? 0 : Math.floor(spin) % 8, 25, t + n); c.restore()
  }
  // Back home: once around the old lady's head, then down beside the kettle.
  const rest = n => [22.2 * TILE + n * 17, 34.1 * TILE - Math.abs(Math.sin(t * 1.6 + n)) * 3]
  const twirl = north.fx.some(e => e[1] === 'spin' && clock('fx' + e[0], e[4], t) < 2)
  for (const n of north.homed) {
    const live = north.tufts?.[n], k = live && live[2] === 'home' ? clock('home' + n, live[3], t) : 9, [a, b] = rest(n)
    const ring = span(k, 0, 2.2), angle = ring * Math.PI * 2 - Math.PI / 2
    const x = k < 2.2 ? u + Math.cos(angle) * 23 : lerp(u, a, span(k, 2.2, 3)), y = k < 2.2 ? v - 42 + Math.sin(angle) * 9 : lerp(v - 50, b, span(k, 2.2, 3))
    if (north.step !== 'soup') objects.push([k < 3 ? v + 30 : 34.4 * TILE, () => puff(x, y - (twirl ? 16 * Math.abs(Math.sin(t * 3)) : 0), n, 0, 1, twirl || k < 3 ? t * 12 : null)])
  }
  if (!has) north.tufts?.forEach(([tx, ty, mode], n) => {
    if (north.homed.includes(n)) return
    const [x, y] = ease('tuft' + n, tx, ty, t)
    const warn = wind.phase === 'warn'
    objects.push([y, () => {
      art.oval(x, y + 2, 7, 2.6, '#5c778555')
      if (mode === 'cling') {
        puff(x + Math.sin(t * 34) * .9, y, n, wind.x * .22, .84)
        // A ring of footprints upwind: stand here to shield it.
        const a = x - wind.x * 28, b = y - wind.y * 28
        c.save(); c.strokeStyle = '#fff3b8'; c.lineWidth = 1.6; c.setLineDash([4, 3]); c.lineDashOffset = -t * 9; c.beginPath(); c.ellipse(a, b + 2, 12, 7, 0, 0, 7); c.stroke(); c.restore()
        for (const s of [-3, 3]) art.oval(a + s, b + 2, 1.8, 2.8, '#fff3b8cc')
      } else if (mode === 'blown') puff(x, y - 12 - Math.sin(t * 7) * 4, n, t * 7, 1)
      else puff(x + (mode === 'roam' ? Math.sin(t * 1.3 + n) * 7 : 0), y - Math.abs(Math.sin(t * (mode === 'follow' ? 9 : 2.2) + n)) * (mode === 'follow' ? 5 : 8), n, wind.x * wind.force * .3, 1, mode === 'roam' && !warn ? t * 2 + n : null)
    }])
  })
  flag(art, c, 27.9 * TILE, 31.2 * TILE, 62, ['#cf4f43', '#fff4e0'], t, 1)
}
// Mubo crossing the bridge. The server supplies the time.
const WALK = {
  mubo: [[0, 876, 396, 0], [2, 782, 350], [9, 780, 268], [11.6, 780, 268], [15.4, 780, 212], [17, 812, 200]],
  tang: [[0, 876, 204], [7.2, 876, 204], [8.4, 784, 212], [9.2, 780, 242], [11.6, 780, 242], [14.6, 772, 206], [17, 838, 198]],
  mon: [[0, 732, 372], [2.4, 770, 372], [9.4, 780, 318], [11.6, 780, 318], [15.6, 780, 244], [17, 780, 240]],
}
function track(rows, k) {
  const n = Math.max(1, rows.findIndex(r => r[0] > k)), [a, b] = rows.at(-1)[0] <= k ? [rows.at(-1), rows.at(-1)] : [rows[n - 1], rows[n]]
  const p = a === b ? 1 : span(k, a[0], b[0]), dx = b[1] - a[1], dy = b[2] - a[2]
  return [lerp(a[1], b[1], p), lerp(a[2], b[2], p), Math.hypot(dx, dy) > 3, Math.abs(dx) > Math.abs(dy) ? dx > 0 ? 6 : 2 : dy < 0 ? 4 : 0]
}
function crossing(art, c, objects, k, t, ids) {
  const [a, b, go, f] = track(WALK.mubo, k), [u, v, run, g] = track(WALK.tang, k), [x, y, walk, h] = track(WALK.mon, k)
  const proud = k > 15.6
  objects.push([b, () => person(art, c, 'mubo', a, b, k > 9 && k < 11.6 ? 4 : f, { t, step: go ? t * 5 : null, lean: .04 })])
  objects.push([v, () => person(art, c, 'tang', u, v, k > 9.1 && k < 11.6 ? 0 : k < 7.2 ? 0 : g, { t, step: run ? t * 13 : null, lift: k > 9 && k < 11 ? Math.abs(Math.sin(t * 8)) * 5 : 0, wave: k < 7.2 || k > 9 && k < 11.2 })])
  objects.push([y, () => machamp(art, c, ids, x, y, proud ? 0 : h, proud ? 'flex' : walk ? 'guard' : k > 9 ? 'idle' : 'guard', t)])
  for (let n = 0; n < 9; n++) { const p = 45.2 * TILE + n * 21; objects.push([7.1 * TILE, () => snowman(art, p, 7.1 * TILE, n)]) }
  objects.push([8.2 * TILE, () => snowman(art, 45.2 * TILE, 8.2 * TILE, 9)])
}
// Hot soup at the tea stall: all three households came.
function supper(art, c, objects, north, t, ids, calls) {
  const y = 35 * TILE - 4, x0 = 23.4 * TILE, x1 = 28.2 * TILE
  const sit = [['mubo', 23.6, 33.9, 0], ['tang', 24.4, 33.9, 0], ['nuan', 25.3, 33.7, 0], ['qiu', 26.3, 33.9, 0], ['tie', 27.2, 33.9, 0]]
  sit.forEach(([who, i, j, face], n) => objects.push([j * TILE + 12, () => person(art, c, who, i * TILE + 12, j * TILE + 12, face, { t, cane: false, lift: Math.max(0, Math.sin(t * 2.4 + n * 1.7)) * 1.6, wave: who === 'tang' && t % 6 < 1.4, ladle: who === 'nuan' })]))
  objects.push([y + 6, () => {
    // An Aron under the table, gnawing on a spoon.
    for (const x of [x0 + 5, x1 - 9]) { art.rect(x, y - 4, 5, 15, INK); art.rect(x + 1, y - 4, 3, 14, WOOD) }
    mon(art, ids, 'aron', 26.7 * TILE, y + 11, 0, 21, t); art.rect(26.7 * TILE - 11, y + 2 + Math.sin(t * 18), 9, 2, '#dfe6ec')
    art.rect(x0, y - 13, x1 - x0, 11, INK); art.rect(x0 + 1, y - 12, x1 - x0 - 2, 7, PALE); art.rect(x0 + 1, y - 5, x1 - x0 - 2, 2, PLANK)
    for (let n = 0; n < 7; n++) {
      const a = x0 + 10 + n * 16
      art.oval(a, y - 9, 5, 2.6, INK); art.oval(a, y - 10, 4.4, 2, '#fff4e0'); art.oval(a, y - 10, 3, 1.2, '#e59a4a')
      for (let k = 0; k < 2; k++) { const p = (t * .5 + n * .3 + k / 2) % 1; art.oval(a + Math.sin(p * 6 + n) * 2, y - 13 - p * 13, 2 + p * 2, 2, p > .6 ? '#ffffff22' : '#ffffff55') }
    }
  }])
  objects.push([35.4 * TILE, () => { machamp(art, c, ids, 22.4 * TILE, 35.4 * TILE, 6, 'idle', t); if (calls.has('north_soup')) onTop(c, () => call(art, 22.4 * TILE, 35.4 * TILE - 6, t)) }])
  for (let n = 0; n < 3; n++) { const a = t * .9 + n * 2.1; objects.push([36.5 * TILE, () => mon(art, ids, 'hoppip', 26 * TILE + Math.cos(a) * 66, 32.2 * TILE + Math.sin(a) * 9, Math.floor(t * 3 + n) % 8, 21, t + n)]) }
  objects.push([y + 1, () => { for (const x of [x0 - 12, x1 + 8]) art.glow(x, y - 40, 46, '#ffb85a55') }])
}
function carving(art, objects, t) {
  // The old bridge post with a lighthouse carved into it.
  const [u, v] = at(30, 8)
  objects.push([v - 6, () => {
    art.oval(u, v - 5, 9, 3, '#5c778566'); art.rect(u - 8, v - 38, 16, 33, INK); art.rect(u - 7, v - 37, 14, 32, '#8d5f43'); art.rect(u - 7, v - 37, 4, 32, '#ab7a55'); art.rect(u - 9, v - 41, 18, 5, SNOW)
    art.rect(u - 1, v - 25, 4, 11, '#e9d3ae'); art.rect(u - 2, v - 29, 6, 4, '#e9d3ae'); art.rect(u, v - 32, 2, 3, '#e9d3ae'); art.line(u + 4, v - 28, u + 7, v - 30, '#e9d3ae', 1); art.rect(u - 5, v - 12, 10, 1, '#e9d3ae'); art.rect(u - 5, v - 10, 7, 1, '#e9d3ae')
    if (Math.sin(t * 1.4) > .8) art.glow(u + 1, v - 28, 9, '#ffe89a88')
  }])
}

// Everyone and everything in the story goes into objects, sorted by y. Called by life.landmarks per
// camera.
export function landmarks(art, c, objects, trip, view, me, t, ids, players = []) {
  const north = trip.north
  if (!north) return
  // Skip households out of view (tile coordinates with a margin).
  const sees = (x0, y0, x1, y1) => view.x < x1 * TILE && view.x + view.w > x0 * TILE && view.y < y1 * TILE && view.y + view.h > y0 * TILE
  // talk.js sets talking during dialogue close-ups: no markers then.
  const calls = new Set(art.talking ? [] : trip.spots.filter(s => s.call).map(s => s.id))
  if (sees(24, 3, 62, 20)) family(art, c, objects, north, me, t, ids, calls)
  guests(art, c, objects, north, players)
  hauler(art, c, objects, north, t, ids, calls)
  if (north.step === 'walk') crossing(art, c, objects, clock('walk', north.walk, t), t, ids)
  if (north.step === 'soup') supper(art, c, objects, north, t, ids, calls)
  objects.push([DECK_BOTTOM + 3, () => posts(art, DECK_BOTTOM + 3)])
  carving(art, objects, t)
  skarmory(art, c, objects, north, t, ids, calls)
  if (sees(9, 12, 33, 24)) fold(art, c, objects, north, t, ids, calls, me)
  if (sees(40, 14, 58, 37)) smith(art, c, objects, north, t, ids, calls, me)
  if (sees(3, 25, 34, 42)) tea(art, c, objects, north, t, ids, calls, me)
  breath(art, objects, view, t)
  objects.push([DECK_BOTTOM + 4, () => flag(art, c, DECK - 31, DECK_BOTTOM - 26, 24, ['#4d86c4', '#e8f0f6'], t)])
  if (north.helper) {
    const [, form, x, y, act] = north.helper
    const shut = north.fx.find(e => e[1] === 'gate'), jump = act === 'build' || shut && clock('fx' + shut[0], shut[4], t) < .7
    objects.push([y, () => { art.oval(x, y + 1, 9, 3, '#5c778566'); art.sprite(ids[form], x, y - (jump ? Math.abs(Math.sin(t * 9)) * 6 : 0), act === 'gate' ? 6 : 0, 'Idle', mateSize(art, ids[form]), t, false, true) }])
  }
}

// While building or crossing, the camera leans to the middle of the bridge so that the far bank
// shows, but keeps the player in view. Computed per seat.
const focus = new Map()
// pts: people in this region, self first. When two share a picture both must get the same camera,
// so sort by seat before clamping.
export function camera(trip, me, pts, cx, cy, w, h, t) {
  const north = trip?.north, far = pts.map(([x, y]) => Math.hypot(x - DECK, y - 330)), least = Math.min(...far)
  const reach = !north ? 0 : north.step === 'walk' ? 460 : ['rope', 'beam', 'nail'].includes(north.step) && north.ready !== undefined ? 230 : 0
  const on = reach && least < reach && far[0] < reach + 250
  const old = focus.get(me) || [0, t], k = clamp(old[0] + (on ? 1 : -1) * clamp(t - old[1], 0, .1) / .9, 0, 1)
  focus.set(me, [k, t])
  if (!k) return [cx, cy]
  const e = k * k * (3 - 2 * k), order = pts.length > 1 ? [...me ? [pts[1], pts[0]] : pts, pts[0]] : pts
  let u = lerp(cx, DECK, e), v = lerp(cy, 300, e)
  for (const [px, py] of order) { u = clamp(u, px - w / 2 + 40, px + w / 2 - 40); v = clamp(v, py - h / 2 + 40, py + h / 2 - 50) }
  return [u, v]
}
// Lit at night: stall lanterns, smithy fire, the long table on soup night.
export function lights(trip) {
  if (!trip?.north) return []
  const out = [{ x: 24.5 * TILE - 24, y: 30.6 * TILE, r: 54, color: '#ffb85a' }, { x: 26.7 * TILE + 18, y: 30.6 * TILE, r: 54, color: '#ffb85a' }, { x: 51.3 * TILE, y: 16.3 * TILE, r: 62, color: '#ff9a4a' }]
  if (trip.north.step === 'soup') for (const n of [0, 1, 2]) out.push({ x: (23.6 + n * 2) * TILE, y: 34 * TILE, r: 78, color: '#ffc98a' })
  return out
}

// ---- On top: wind, strength gauge, bubbles, small motions ----
function gauge(art, c, u, v, w, mark, low, high) {
  const { rect } = art
  rect(u - w / 2 - 2, v - 2, w + 4, 11, INK); rect(u - w / 2, v, w, 7, '#5d6f7c'); rect(u - w / 2 + low * w, v, (high - low) * w, 7, '#7ed08a'); rect(u - w / 2 + low * w, v, (high - low) * w, 2, '#c5f2c4')
  const x = u - w / 2 + mark * w
  rect(x - 2, v - 4, 5, 15, INK); rect(x - 1, v - 3, 3, 13, '#ffe27a')
}
function swing(value, t) {
  // The gauge swings on from the position the server gave.
  const m = t / 1.5 % 2
  return m < 1 ? m : 2 - m
}
const POP = {
  heart: (art, x, y, k) => { for (let n = 0; n < 3; n++) heart(art, x - 9 + n * 9 + Math.sin(k * 6 + n) * 2, y - 34 - k * 16 - n % 2 * 6, .9) },
  home: (art, x, y, k) => POP.heart(art, x, y - 12, k),
  baa: (art, x, y, k) => POP.heart(art, x, y - 8, k),
  spin: (art, x, y, k) => POP.heart(art, x, y - 8, k),
  twirl: (art, x, y, k) => { for (let n = 0; n < 6; n++) art.oval(x + Math.cos(k * 8 + n) * (8 + k * 12), y - 10 + Math.sin(k * 8 + n) * 5, 1.8, 1.8, '#bff0a5') },
  nail: (art, x, y, k) => { for (let n = 0; n < 4; n++) art.rect(x - 1 + Math.cos(n * 1.6) * k * 24, y - 8 + Math.sin(n * 1.6) * k * 18, 2, 2, '#fff1a8') },
  clang: (art, x, y, k) => { for (let n = 0; n < 7; n++) art.rect(x + Math.cos(n * .9) * k * 40, y - 6 + Math.sin(n * .9) * k * 26, 3, 2, n % 2 ? '#ffe27a' : '#ffffff') },
  clank: (art, x, y, k) => POP.clang(art, x, y, k * .6),
  gate: (art, x, y, k) => POP.clang(art, x, y - 8, k * .4),
  push: (art, x, y, k) => { for (const s of [-1, 1]) art.line(x + s * (22 + k * 14), y - 12, x + s * (28 + k * 14), y - 15, '#fff6dc', 2) },
  catch: (art, x, y, k) => { for (let n = 0; n < 8; n++) art.line(x + Math.cos(n * .785) * (8 + k * 20), y - 8 + Math.sin(n * .785) * (8 + k * 14), x + Math.cos(n * .785) * (13 + k * 24), y - 8 + Math.sin(n * .785) * (11 + k * 18), '#ffe27a', 2) },
  plop: (art, x, y, k) => { for (let n = 0; n < 5; n++) art.oval(x - 14 + n * 7, y - Math.sin(k * 3) * 9 + n % 2 * 3, 3, 2.4, '#eef5f8aa') },
  dash: (art, x, y, k) => POP.plop(art, x, y, k),
  bonk: (art, x, y, k) => { for (let n = 0; n < 3; n++) art.rect(732 - 12 + n * 12 + Math.sin(k * 14 + n) * 2, 372 - 50 - k * 8, 4, 4, '#ffda4a') },
  burp: (art, x, y, k) => { art.oval(x - 12 - k * 9, y - 13 - k * 7, 4 + k * 4, 3 + k * 3, '#f4f9fb99') },
  burp2: (art, x, y, k) => { if (k > 1.4) POP.burp(art, x, y, k - 1.4) },
  snow: (art, x, y, k) => { for (let n = 0; n < 7; n++) art.oval(x + Math.cos(n) * k * 26, y - 14 + Math.sin(n) * k * 14 + k * k * 12, 2.6, 2.6, '#ffffff') },
  gift: (art, x, y, k) => POP.heart(art, x, y - 24, k),
  flex: (art, x, y, k) => { for (let n = 0; n < 4; n++) { const a = n * 1.57 + k * 2; art.rect(x + Math.cos(a) * 27, y - 26 + Math.sin(a) * 17, 3, 3, '#ffe27a') } },
}
const LASTS = { heart: 1.6, home: 1.6, baa: 1.6, spin: 1.6, gift: 2.6, flex: 1.6, bonk: 1.1, burp2: 2.4, snow: 1.1 }
export function overlay(art, c, trip, view, me, t, ids) {
  const north = trip?.north
  if (!north) return
  const { x, y, w, h } = view
  if (!north.nest) sky(art, c, north, t, ids)
  // Snow slants before a gust, then turns into white streaks.
  if (wind.force > .4) {
    const k = span(wind.force, .4, 1), n = Math.round(w * h / 3400 * (.5 + k)), wide = w + 80, tall = h + 80
    for (let i = 0; i < n; i++) {
      const u = x - 40 + ((art.rnd(i + 5) * wide + drift[0] * 1.6 + t * 9) % wide + wide) % wide, v = y - 40 + ((art.rnd(i + 77) * tall + drift[1] * 1.6 + t * 30) % tall + tall) % tall
      const long = 6 + k * 24 * (.5 + art.rnd(i + 9))
      art.line(u, v + 1.5, u - wind.x * long, v + 1.5 - wind.y * long, '#6f9cb477', 1 + k)
      art.line(u, v, u - wind.x * long, v - wind.y * long, '#ffffff', 1 + k * .5)
    }
  }
  if (wind.phase === 'gust') for (let i = 0; i < 4; i++) {
    // Large curling gusts show the direction at a glance.
    const wide = w + 200, tall = h + 160, u = x - 100 + ((art.rnd(i + 301) * wide + drift[0]) % wide + wide) % wide, v = y - 80 + ((art.rnd(i + 333) * tall + drift[1]) % tall + tall) % tall
    c.save(); c.translate(u, v); c.rotate(Math.atan2(wind.y, wind.x)); c.globalAlpha = span(wind.force, .5, 1) * .85
    for (const [dy, color, width] of [[1.5, '#6f9cb4', 3], [0, '#ffffff', 2]]) { c.strokeStyle = color; c.lineWidth = width; c.lineCap = 'round'; c.beginPath(); c.moveTo(-54, dy); c.quadraticCurveTo(-20, dy - 5, 10, dy); c.arc(12, dy - 8, 8, Math.PI / 2, -Math.PI, true); c.stroke(); c.beginPath(); c.moveTo(-40, dy + 9); c.quadraticCurveTo(-14, dy + 5, 22, dy + 8); c.stroke() }
    c.restore()
  }
  if (north.step === 'walk') {
    // The wind has dropped and the sun reaches the mountain.
    const k = clock('walk', north.walk, t), glow = Math.min(span(k, 0, 3), 1) * .8
    c.save()
    c.globalAlpha = glow * .13; art.rect(x, y, w, h, '#ffb469')
    for (let n = 0; n < 4; n++) {
      c.globalAlpha = glow * (.1 + Math.sin(t * .6 + n) * .03)
      const a = x + w * (.05 + n * .27)
      c.beginPath(); c.moveTo(a + 60, y); c.lineTo(a + 110, y); c.lineTo(a + 20, y + h); c.lineTo(a - 70, y + h); c.closePath(); c.fillStyle = '#fff0b8'; c.fill()
    }
    c.restore()
    for (const [who, from, to, text] of [['mubo', .3, 2.8, tr('我自己走。')], ['tang', 8.3, 11, tr('爷爷！你看，十个了！')], ['mubo', 11.2, 14.2, tr('走，爷爷陪你堆第十一个。')]])
      if (k > from && k < to) { const [u, v] = track(WALK[who], k); bubble(c, clamp(u, x + 70, x + w - 70), Math.max(y + 24, v - (who === 'tang' ? 32 : 34)), text, Math.min(span(k, from, from + .25), 1 - span(k, to - .25, to))) }
    if (k > 9.2 && k < 12) for (let n = 0; n < 4; n++) heart(art, 760 + n * 13 + Math.sin(t * 3 + n) * 3, 226 - (k - 9.2) * 8 - n % 2 * 7, .9)
  } else if (north.step === 'gather' && t % TANG_CALL < 2.2) {
    const [u, v] = at(36, 8)
    if (u > x && u < x + w && v > y - 30 && v < y + h) bubble(c, clamp(u, x + 50, x + w - 50), Math.max(y + 22, v - 32), tr('爷爷——！'), Math.min(1, (2.2 - t % TANG_CALL) * 4))
  }
  for (const [n, kind, u, v, age] of north.fx) {
    const k = clock('fx' + n, age, t)
    if (POP[kind] && k < (LASTS[kind] || .7)) { c.save(); c.globalAlpha = clamp(((LASTS[kind] || .7) - k) * 4, 0, 1); POP[kind](art, u, v, k); c.restore() }
  }
  // The strength gauge for building.
  if (north.ready) {
    // Gauges have fixed positions on the bridge, so that both halves of a merged view join into
    // one.
    if (north.rope && north.rope[0] === 'ready') gauge(art, c, DECK, clamp(DECK_BOTTOM - 52, y + 40, y + h - 60), 74, swing(0, clock('mark', north.rope[1], t)), .28, .72)
    if (north.beam) {
      const [tilt, grow] = north.beam, [, k] = ease('tilt', 0, tilt * 40, t), u = DECK, v = clamp(DECK_TOP + 44, y + 40, y + h - 60)
      art.rect(u - 41, v - 2, 82, 11, INK); art.rect(u - 39, v, 78, 7, '#5d6f7c'); art.rect(u - 19, v, 38, 7, '#7ed08a'); art.oval(u + clamp(k, -36, 36), v + 3.5, 5, 5, INK); art.oval(u + clamp(k, -36, 36), v + 3.5, 3.8, 3.8, Math.abs(tilt) < .5 ? '#fffbe0' : '#ffb14a')
      art.rect(u - 41, v + 12, 82, 6, INK); art.rect(u - 40, v + 13, 80 * grow, 4, '#ffe27a')
    }
    if (north.studs !== undefined) {
      const v = clamp(DECK_TOP + 50, y + 40, y + h - 60)
      art.rect(DECK - 52, v - 5, 104, 14, INK)
      for (let n = 0; n < 8; n++) { art.oval(DECK - 43 + n * 12.3, v + 2, 4.4, 4.4, '#5d6f7c'); if (n < north.studs) art.oval(DECK - 43 + n * 12.3, v + 2, 3.6, 3.6, '#ffe27a') }
      const turn = north.studs % 2, b = (turn ? DECK_TOP - 34 : DECK_BOTTOM - 40) - Math.abs(Math.sin(t * 6)) * 6
      if (north.studs < 8) { c.fillStyle = turn === north.side ? '#ffe27a' : '#cfdbe3'; c.beginPath(); c.moveTo(DECK - 8, b); c.lineTo(DECK + 8, b); c.lineTo(DECK, b + 10); c.fill() }
    }
  }
  if (north.got !== undefined && north.pot && north.nails?.length + north.got > 0) {
    // Nails collected.
    const u = north.pot[0], v = north.pot[1] - 36
    art.rect(u - 26, v - 5, 52, 12, INK); for (let n = 0; n < 8; n++) art.rect(u - 23 + n * 6, v - 2, 3, 6, n < north.got ? '#e3eaef' : '#55636f')
  }
}

// ---- Sound: short existing cues, played only by the nearest seat, so couch play does not double
// them ----
const CUES = {
  nail: ['rockSearch', 7], clang: ['shopBell', -4], clank: ['rockSearch', -3], gate: ['door', 0], home: ['itemGet', 0], catch: ['confirm', 3],
  plop: ['bump', -5], burp: ['bump', 6], burp2: ['bump', 6], bonk: ['bump', 0], push: ['ui', 4], dash: ['rustle', 5], twirl: ['treeShake', 5],
  spin: ['treeShake', 7], baa: ['talk', -3], heart: ['ui', 9], snow: ['rustle', 0], flex: ['jump', -4], gift: ['itemGet', 2],
}
let heard = -1, phase = ''
export function sounds(state, me) {
  const north = state.scene.trip?.north, out = []
  if (!north) { phase = ''; return out }
  const mine = state.players[me], gap = (p, x, y) => Math.hypot(p.pos[0] - x, p.pos[1] - y)
  const nearest = (x, y) => gap(mine, x, y) < 330 && !state.players.some((p, i) => i !== me && p && !state.solo && p.region === mine.region && gap(p, x, y) < gap(mine, x, y) - 1)
  if (north.fx.length && north.fx.at(-1)[0] < heard) heard = -1 // the server restarted and counts from the beginning
  for (const [id, kind, x, y, age] of north.fx) {
    if (id <= heard) continue
    heard = id
    if (CUES[kind] && age < 1.2 && nearest(x, y)) out.push([CUES[kind][0], { pitch: CUES[kind][1] }])
  }
  // A rising gust is only heard on the snow slope; the wind calms once the bridge stands.
  if (north.wind[0] !== phase) { phase = north.wind[0]; if (phase === 'warn' && nearest(16 * TILE, 32 * TILE)) out.push(['rustle', { pitch: -7 }]) }
  return out
}
