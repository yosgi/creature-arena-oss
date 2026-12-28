// Outdoor weather: rain, lightning, rainbows, cloud shadows, light in the woods, butterflies,
// stars, and rain behind windows. The server decides the weather itself; this module decides how it
// looks.
// - sense(camera, ...) runs once per frame and turns sudden changes into gradual ones (wet: how
//   strong the rain is, soak: how wet the ground is, gloom: how dark it is).
// - ground() draws below people: wet ground, puddles, stars in the water. air() draws on top: rain,
//   lightning, rainbow, cloud shadows, insects.
// - panes() draws windows of rooms, the only places where the weather outside is visible.
//
// Drops and insects have no state: their position follows from the time and is fixed to the ground,
// not the camera, so two cameras do not disturb each other. Lightning follows the wall clock
// (strikes), so picture, sound (audio.js) and both halves of the screen compute the same bolt.
import { tr } from './i18n.js'
const TAU = Math.PI * 2
const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x))
const mod = (a, n) => ((a % n) + n) % n
export const wallClock = () => Date.now() / 1000

// A fixed table of random numbers: cheaper than hashing every frame, and reproducible.
const TABLE = new Float32Array(2048)
for (let i = 0, a = 20261223; i < TABLE.length; i++) {
  a = (a + 0x6d2b79f5) | 0
  let t = Math.imul(a ^ (a >>> 15), 1 | a)
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
  TABLE[i] = ((t ^ (t >>> 14)) >>> 0) / 4294967296
}
const pick = (a, b = 0) => TABLE[(Math.imul(a | 0, 73) + Math.imul(b | 0, 1181)) & 2047]

// ---- Strength of the weather ----
export const RAIN = { 小雨: .34, 阵雨: .62, 雷雨: 1 }
// In snow regions it snows, and no rain reaches caves; the text follows the picture.
const SKY_NAMES = { 晴: tr('晴'), 薄雾: tr('薄雾'), 小雨: tr('小雨'), 阵雨: tr('阵雨'), 雷雨: tr('雷雨') }
export const skyName = (sky, look) => look?.particles === 'snow' && RAIN[sky] ? (sky === '小雨' ? tr('小雪') : tr('大雪')) : SKY_NAMES[sky] ?? sky

// ---- Lightning: slots of 11 s with at most one bolt each, at least 6 s apart ----
export const STRIKE_EVERY = 11
/* The bolt in this slot, or null: at is when it flashes (wall clock, seconds), dist 0 near to 1
   far, heard when the thunder arrives, bolt whether the bolt itself is visible. */
export function strikeIn(slot, near = false) {
  if (pick(slot, 1) > .78) return null
  const at = slot * STRIKE_EVERY + 1 + pick(slot, 2) * 5
  // With Raikou here, thunder is right overhead.
  const dist = near ? .08 + pick(slot, 3) * .3 : .38 + pick(slot, 3) * .62
  return { slot, at, dist, heard: at + .35 + dist * 3.4, bolt: pick(slot, 4) < (near ? .8 : .45) && dist < .8, x: .14 + pick(slot, 5) * .72 }
}
/* Bolts whose thunder falls into [from, to). */
export function rumbles(from, to, near = false) {
  const out = []
  for (let k = Math.floor(from / STRIKE_EVERY) - 1; k <= Math.floor(to / STRIKE_EVERY); k++) {
    const s = strikeIn(k, near)
    if (s && s.heard >= from && s.heard < to) out.push(s)
  }
  return out
}
/* Brightness of the flash (0-1): rises quickly, fades slowly, and lights up only once, without
   flicker. */
export function flashAt(wall, near = false) {
  const s = strikeIn(Math.floor(wall / STRIKE_EVERY), near), k = s ? wall - s.at : -1
  if (k < 0 || k > .9) return { k: 0, strike: null }
  const up = clamp(k / .09), down = Math.exp(-Math.max(0, k - .09) * 5)
  return { k: up * down * (1 - s.dist * .45), strike: s, age: k }
}
const still = () => typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches

// ---- Weather state per camera ----
const slots = new Map()
export const BOW_TIME = 24, SHAKE_TIME = 1.1
/* Whether a rainbow follows this rain: about three times in ten, for some twenty seconds. */
export const bowComes = wall => pick(Math.floor(wall / 60), 9) < .3
const ease = (a, b, rate, dt) => b + (a - b) * Math.exp(-dt * rate)

/* sky: weather from the server; look: the region's look; indoor: in a room; minutes: time of day;
   quiet: the story controls the sky (parting in Misty Pines, the illusion in Red Rock Valley);
   brief: rain brought by Suicune, which comes and goes with the distance to the ferry and never
   leaves a rainbow, or every visit would make one; strength 0-1: how much of the weather remains in
   the illusion; near: Raikou is in this region. */
export function sense(slot, { sky, look = {}, indoor = false, minutes = 720, quiet = false, strength = 1, near = false, brief = false }, t, wall = wallClock()) {
  const rain = RAIN[sky] || 0, storm = sky === '雷雨' ? 1 : 0, mist = sky === '薄雾' ? 1 : 0
  let s = slots.get(slot)
  // Just opened, or not drawn for long (back from a battle): start with the weather as it is.
  if (!s || t - s.t > 20 || t < s.t) slots.set(slot, s = { t, wet: rain, soak: rain ? 1 : 0, storm, mist, clear: sky === '晴' ? 1 : 0, rained: 0, stop: -1e9, bow: false, shook: -1e9 })
  const dt = t - s.t
  s.t = t
  s.wet = ease(s.wet, rain, rain > s.wet ? .5 : .38, dt)
  s.storm = ease(s.storm, storm, .45, dt)
  s.mist = ease(s.mist, mist, .4, dt)
  s.clear = ease(s.clear, sky === '晴' ? 1 : 0, .4, dt)
  // The ground gets wet slowly and dries more slowly.
  s.soak = rain ? Math.min(1, s.soak + dt * (.02 + rain * .05)) : Math.max(0, s.soak - dt / 95)
  if (rain) { s.rained += dt; s.stop = -1e9; s.brief = brief }
  else if (s.rained) {
    // A brief shower while passing the lake does not count; only a proper rain has an aftermath.
    if (s.rained > 25) { s.stop = t; s.bow = !s.brief && bowComes(wall); s.shook = t + 1.6 }
    s.rained = 0
  }
  const hour = minutes / 60, night = clamp((Math.abs(hour - 12) - 5) / 2)
  const after = t - s.stop, snow = look.particles === 'snow', roof = !!look.roof
  const open = indoor || roof || quiet ? 0 : strength
  const falling = s.wet < .015 ? 0 : s.wet
  const e = {
    t, wall, indoor, night, snow, roof, near, hour, strength,
    wet: open * falling, soak: snow ? 0 : open * s.soak, storm: open * s.storm, mist: quiet ? 0 : open * s.mist,
    // How clear the sky is; rain and fog reduce it.
    clear: open * clamp(1 - s.wet * 3) * s.clear * (look.fog ? .4 : 1),
    // The same for the colours of the low sun; a story's own evening is always fair.
    fair: quiet ? 1 : 1 - strength * (1 - clamp(1 - s.wet * 3) * s.clear),
    // After the rain the rainbow comes slowly and fades slowly, and leaves drip for a while.
    bow: open && s.bow && !snow && hour > 6.3 && hour < 17.7 ? clamp((after - 3) / 4) * clamp((BOW_TIME - after) / 7) : 0,
    drip: open && !snow ? clamp(after / 2) * clamp((45 - after) / 20) : 0,
    shake: open && !snow && t >= s.shook && t < s.shook + SHAKE_TIME ? 1 - (t - s.shook) / SHAKE_TIME : 0,
    outside: { wet: falling, night, snow },
    flash: 0, strike: null, age: 0,
  }
  if ((open || indoor) && s.storm > .6 && storm && !still()) {
    const f = flashAt(wall, near)
    e.flash = f.k * (indoor ? 1 : strength); e.strike = f.strike; e.age = f.age
  }
  return e
}
export function reset() { slots.clear() }

// ---- Pre-drawn soft sprites ----
const sprites = new Map()
function sprite(key, w, h, paint) {
  let s = sprites.get(key)
  if (!s) {
    if (sprites.size > 24) sprites.clear()
    s = typeof OffscreenCanvas !== 'undefined' ? new OffscreenCanvas(w, h) : Object.assign(document.createElement('canvas'), { width: w, height: h })
    paint(s.getContext('2d'))
    sprites.set(key, s)
  }
  return s
}
// Something soft (cloud shadow, fog) from several overlapping radial gradients.
function puff(key, color, w = 180, h = 90) {
  return sprite(key, w, h, g => {
    for (let i = 0; i < 9; i++) {
      const r = h * (.2 + pick(i, 21) * .2), x = r + pick(i, 22) * (w - r * 2), y = r + pick(i, 23) * (h - r * 2)
      const q = g.createRadialGradient(x, y, 0, x, y, r)
      q.addColorStop(0, color + '78'); q.addColorStop(.55, color + '48'); q.addColorStop(1, color + '00')
      g.fillStyle = q; g.fillRect(x - r, y - r, r * 2, r * 2)
    }
  })
}
// The shadow of a cloud: a few very soft discs that melt into one shape without an edge.
const shadowSprite = () => sprite('cloud', 160, 80, g => {
  for (const [x, y, r, a] of [[80, 40, 38, .5], [52, 44, 32, .42], [110, 42, 33, .42], [30, 46, 24, .3], [134, 44, 23, .3], [72, 30, 26, .3], [98, 52, 25, .3]]) {
    const q = g.createRadialGradient(x, y, 0, x, y, r)
    for (let i = 0; i <= 8; i++) q.addColorStop(i / 8, `rgba(26,34,74,${(a * (1 - (i / 8) ** 2) ** 2).toFixed(3)})`)
    g.fillStyle = q; g.fillRect(x - r, y - r, r * 2, r * 2)
  }
})
const BOW = ['#ff5f6d', '#ffa24d', '#ffe85e', '#6fdd82', '#4fbcff', '#7c80f5', '#bd74f0']
const bowSprite = (w, h) => sprite('bow' + w + 'x' + h, w, h, g => {
  const r = Math.hypot(w * .5, h) * .86, cx = w / 2, cy = h * .1 + r, band = Math.max(2, h * .017)
  g.lineWidth = band + .6
  BOW.forEach((color, i) => { g.strokeStyle = color; g.beginPath(); g.arc(cx, cy, r - i * band, Math.PI, TAU); g.stroke() })
  // Both ends fade into the sky
  g.globalCompositeOperation = 'destination-in'
  const q = g.createLinearGradient(0, 0, w, 0)
  q.addColorStop(0, '#0000'); q.addColorStop(.2, '#000c'); q.addColorStop(.5, '#000'); q.addColorStop(.8, '#000c'); q.addColorStop(1, '#0000')
  g.fillStyle = q; g.fillRect(0, 0, w, h)
})
const beamSprite = () => sprite('beam', 150, 210, g => {
  const q = g.createLinearGradient(0, 0, 0, 210)
  q.addColorStop(0, '#fff3c400'); q.addColorStop(.3, '#fff3c4'); q.addColorStop(.62, '#fff0b888'); q.addColorStop(1, '#fff0b800')
  g.fillStyle = q
  for (const [a, b] of [[70, 46], [84, 26], [96, 12]]) {
    g.globalAlpha = .34
    g.beginPath(); g.moveTo(a, 0); g.lineTo(a + b * .6, 0); g.lineTo(a - 60 + b * 1.1, 210); g.lineTo(a - 66, 210); g.fill()
  }
})

// ---- Tiles for puddles and star reflections, computed once per map ----
const spots = new WeakMap()
function places(map) {
  let s = spots.get(map)
  if (s) return s
  s = { puddles: [], stars: [], leaves: [] }
  const rows = map.rows
  for (let j = 1; j < rows.length - 1; j++) for (let i = 1; i < rows[j].length - 1; i++) {
    const k = rows[j][i], h = pick(i * 7 + j * 131, 31)
    if (k === '~') { if (h < .11) s.stars.push([i * 24 + 3 + pick(i, j) * 18, j * 24 + 3 + pick(j, i) * 18, h * 60]) }
    else if (k === 'T') { if (h < .3) s.leaves.push([i * 24 + 12, j * 24 + 6, h * 40]) }
    // Only in the middle of open ground, away from water, trees and walls, so puddles do not look
    // like ponds.
    else if ((k === '=' ? h < .032 : k === '.' && h < .022) && [[1, 0], [-1, 0], [0, 1], [0, -1]].every(([a, b]) => '.=,'.includes(rows[j + b][i + a])))
      s.puddles.push([i * 24 + 7 + pick(i, 33) * 10, j * 24 + 9 + pick(j, 34) * 8, 8 + pick(i + j, 35) * 8, h * 100])
  }
  spots.set(map, s)
  return s
}
const inside = (v, x, y, m = 20) => x > v.x - m && x < v.x + v.w + m && y > v.y - m && y < v.y + v.h + m
// Small floating things: each index has a fixed place on a repeating patch of ground and re-enters
// on the other side after leaving the view.
const wrap = (p, at, size) => at - 24 + mod(p - at + 24, size + 48)

// ---- Ground ----
export function ground(c, map, look, view, e, { low = false } = {}) {
  if (e.indoor || e.roof) return
  const { x, y, w, h } = view, { t } = e
  const sandy = look.particles === 'dust' || look.detail === 'shells'
  c.save()
  if (e.soak > .02) {
    c.globalAlpha = e.soak * (sandy ? .15 : .1)
    c.fillStyle = sandy ? '#5a3d24' : '#14284a'
    c.fillRect(x, y, w, h)
    if (!sandy && !look.lava) for (const [u, v, r, seed] of places(map).puddles) {
      if (!inside(view, u, v)) continue
      // What gets wet first fills first; small puddles dry first.
      const k = clamp((e.soak - .25 - pick(seed, 36) * .3) / .4)
      if (!k) continue
      const a = r * (.55 + .45 * k), b = a * .4, side = pick(seed, 37) < .5 ? -1 : 1
      // A large and a small circle form a puddle, surrounded by soaked earth without a hard edge.
      const pool = grow => {
        c.beginPath(); c.ellipse(u, v, a + grow, b + grow * .6, 0, 0, TAU)
        c.ellipse(u + side * a * .75, v + b * .5, a * .55 + grow, b * .6 + grow * .6, 0, 0, TAU); c.fill()
      }
      c.globalAlpha = .13 * k; c.fillStyle = '#1b2a33'; pool(2)
      c.globalAlpha = .5 * k; c.fillStyle = e.night > .5 ? '#3d5a8c' : '#6fb0d6'; pool(0)
      // A patch of reflected sky
      c.globalAlpha = .55 * k; c.fillStyle = e.night > .5 ? '#8fa9d8' : '#d6f0fb'
      c.fillRect(Math.round(u - a * .5), Math.round(v - b * .4), Math.round(a * .55), 1)
      c.fillRect(Math.round(u - a * .2), Math.round(v - b * .4) + 2, Math.round(a * .35), 1)
      if (!low && e.wet > .05) for (let n = 0; n < 2; n++) {
        const q = mod(t * (.9 + n * .2) + seed + n * .5, 1)
        c.globalAlpha = (1 - q) * .7 * k; c.strokeStyle = '#eefaff'; c.lineWidth = .8
        c.beginPath(); c.ellipse(u + (n ? .3 : -.35) * a, v + (n ? .2 : -.1) * b, 1 + q * 4.5, .5 + q * 1.9, 0, 0, TAU); c.stroke()
      }
    }
  }
  // On clear nights the water reflects stars.
  const star = e.night * e.clear
  if (star > .1 && !look.lava) {
    c.fillStyle = '#eef4ff'
    for (const [u, v, seed] of places(map).stars) {
      if (!inside(view, u, v, 2)) continue
      const k = .5 + .5 * Math.sin(t * (.7 + pick(seed, 41)) + seed * 9)
      c.globalAlpha = star * (.15 + k * .7)
      c.fillRect(Math.round(u), Math.round(v), 1, 1)
      if (k > .9) { c.fillRect(Math.round(u) - 1, Math.round(v), 3, 1); c.fillRect(Math.round(u), Math.round(v) - 1, 1, 3) }
    }
  }
  c.restore()
}

// ---- Rain ----
// Every drop has a point on the ground: it falls in the first half of its cycle and splashes there
// in the second (a ripple on water). Near streaks are long, fast, few and do not splash.
const FAR = 210, NEAR = 30
export function drops(view, e, low = false) {
  const area = clamp(view.w * view.h / (640 * 400), .3, 1.1) * (low ? .5 : 1)
  return [Math.round(FAR * area * Math.pow(e.wet, .75)), Math.round(NEAR * area * clamp(e.wet * 1.25 - .2))]
}
function rain(c, map, view, e, low) {
  const { x, y, w, h } = view, { t } = e, [far, near] = drops(view, e, low)
  // Wind comes in gusts; thunderstorms slant much more.
  const slope = (.1 + e.wet * .22) + Math.sin(t * .35) * .05 * e.wet
  const rings = [], pops = []
  c.fillStyle = '#e4f3ff'
  c.globalAlpha = .62 + .14 * e.wet
  c.beginPath()
  for (let i = 0; i < far; i++) {
    const span = .85 + pick(i, 51) * .55, life = t / span + pick(i, 52), n = Math.floor(life), f = life - n
    const u = wrap(pick(i, n) * 4096, x, w), v = wrap(pick(n + 7, i + 3) * 4096, y, h)
    if (f < .5) {
      const up = (1 - f / .5) * 130, a = Math.round(u + up * slope), b = Math.round(v - up)
      const long = 5 + (i & 1) + (e.wet > .5 ? 2 : 0)
      c.rect(a, b - long, 1, long); c.rect(a + (slope > .2 ? 1 : 0), b - long * 2, 1, long)
    } else if (f < .72 && !low) {
      const k = map.rows[Math.floor(v / 24)]?.[Math.floor(u / 24)], q = (f - .5) / .22
      if (k === '~') rings.push(u, v, q)
      else if (k === '.' || k === '=' || k === ',' || k === '+') pops.push(u, v, q)
    }
  }
  c.fill()
  c.globalAlpha = .75
  c.beginPath()
  for (let i = 0; i < pops.length; i += 3) {
    const u = Math.round(pops[i]), v = Math.round(pops[i + 1]), r = 1 + Math.round(pops[i + 2] * 2), up = Math.round(Math.sin(pops[i + 2] * Math.PI) * 2)
    c.rect(u - r, v - up, 1, 1); c.rect(u + r, v - up, 1, 1)
    if (pops[i + 2] < .4) c.rect(u, v - 1, 1, 1)
  }
  c.fill()
  if (rings.length) {
    c.strokeStyle = '#e9f7ff'; c.lineWidth = .8; c.globalAlpha = .55
    c.beginPath()
    for (let i = 0; i < rings.length; i += 3) {
      const r = 1.5 + rings[i + 2] * 5
      c.moveTo(rings[i] + r, rings[i + 1]); c.ellipse(rings[i], rings[i + 1], r, r * .42, 0, 0, TAU)
    }
    c.stroke()
  }
  if (near) {
    c.globalAlpha = .36
    c.beginPath()
    for (let i = 0; i < near; i++) {
      const life = t * (1.7 + pick(i, 61) * .5) + pick(i, 62), n = Math.floor(life), f = life - n
      const b = y - 30 + f * (h + 50), a = x + mod(pick(i, n + 63) * (w + 80) - f * h * slope * .8, w + 80) - 20
      for (let k = 0; k < 4; k++) c.rect(Math.round(a + k * 5 * slope), Math.round(b - k * 5), 1, 5)
    }
    c.fill()
  }
}
// Snow regions: heavier snow still falls slowly.
function snowfall(c, view, e, low) {
  const { x, y, w, h } = view, { t } = e, n = Math.round(230 * clamp(w * h / 256000, .3, 1.1) * (low ? .5 : 1) * e.wet)
  c.fillStyle = '#fffef7'
  // One stroke each for large and small flakes.
  for (const big of [true, false]) {
    c.globalAlpha = big ? .85 : .6
    c.beginPath()
    for (let i = big ? 0 : 1; i < n; i += big ? 5 : i % 5 === 4 ? 2 : 1) {
      const v = wrap(pick(i, 71) * 4096 + t * (big ? 46 : 30 + pick(i, 72) * 10), y, h)
      const u = wrap(pick(i, 73) * 4096 - t * (12 + e.wet * 34) + Math.sin(t * 1.3 + i) * 5, x, w)
      c.rect(Math.round(u), Math.round(v), big ? 2 : 1, big ? 2 : 1)
    }
    c.fill()
  }
}

function lightning(c, view, e) {
  const { x, y, w, h } = view, s = e.strike
  c.save()
  c.globalCompositeOperation = 'screen'
  c.globalAlpha = .26 * e.flash
  c.fillStyle = '#9fb6ee'
  c.fillRect(x, y, w, h)
  c.restore()
  if (!s.bolt || e.age > .42) return
  // A distant bolt comes from the top of the view and fades downwards, so it never strikes anyone.
  const k = 1 - e.age / .42, long = h * (.34 - s.dist * .16), steps = 9
  let u = x + w * s.x, v = y - 6
  const path = [[u, v]]
  for (let i = 1; i <= steps; i++) { u += (pick(s.slot + i * 5, 81) - .5) * 24 * (1.2 - s.dist * .5); v += long / steps; path.push([u, v]) }
  c.lineCap = 'round'
  for (const [width, color, alpha] of [[5, '#a9c4ff', .22], [1.4, '#fbfdff', .9]]) {
    c.strokeStyle = color; c.lineWidth = width * (1.1 - s.dist * .4)
    for (let i = 1; i <= steps; i++) {
      c.globalAlpha = alpha * k * (1 - (i - 1) / steps * .85)
      c.beginPath(); c.moveTo(...path[i - 1]); c.lineTo(...path[i]); c.stroke()
    }
    if (width < 2) {
      const n = 3 + (s.slot % 3), [a, b] = path[n], side = s.slot % 2 ? 1 : -1
      c.globalAlpha = .5 * k
      c.beginPath(); c.moveTo(a, b); c.lineTo(a + side * 11, b + long * .12); c.lineTo(a + side * 16, b + long * .24); c.stroke()
    }
  }
}

// ---- Life in fair weather ----
const FLOWERS = ['daisies', 'wheat', 'fruit', 'lily']
const WINGS = ['#fff3b0', '#ffffff', '#ffb86b', '#9fd4ff', '#ffc2dd']
const FLUFF = ['wheat', 'daisies']
const woods = look => look.music?.family === 'forest' || look.pine
// A gull gliding in a wide circle, its shadow far below on the water.
function gull(c, u, v, t, s, day) {
  const a = t * (.24 + pick(s, 96) * .12) + s, x = Math.round(u + Math.cos(a) * 78), y = Math.round(v + Math.sin(a) * 34), way = Math.sin(a) > 0 ? -1 : 1
  const flap = Math.sin(t * .5 + s) > .3 ? Math.round(Math.sin(t * 9 + s) * 3) : -1
  c.globalAlpha = .16 * day; c.fillStyle = '#0f3040'; c.fillRect(x - 5, y + 34, 10, 2)
  c.globalAlpha = day
  for (let k = 0; k < 9; k++) for (const side of [-1, 1]) {
    c.fillStyle = k > 6 ? '#4a5560' : k > 3 ? '#cfd8dc' : '#ffffff'
    c.fillRect(x + side * k + (side < 0 ? -1 : 0), y - Math.round(Math.sin(k / 8 * 2.4) * 3) + (k > 3 ? Math.round(flap * (k - 3) / 5) : 0), 1, k > 6 ? 1 : 2)
  }
  c.fillStyle = '#ffffff'; c.fillRect(x - 3, y, 6, 3); c.fillRect(x + way * 4 - 1, y - 1, 3, 3); c.fillStyle = '#f0a83c'; c.fillRect(x + way * 6, y, 2, 1)
}
function flutter(c, map, look, view, e) {
  const { x, y, w, h } = view, { t } = e
  const day = e.clear * (1 - e.night)
  if (day > .1 && (FLOWERS.includes(look.detail) || look.tufts)) {
    // Butterflies: at most one per 300 px square, flying and resting around its own patch.
    for (let j = Math.floor((y - 40) / 300); j <= (y + h + 40) / 300; j++) for (let i = Math.floor((x - 40) / 300); i <= (x + w + 40) / 300; i++) {
      const s = i * 17 + j * 59
      if (pick(s, 91) > .6) continue
      const mu = i * 300 + 60 + pick(s, 93) * 180, mv = j * 300 + 60 + pick(s, 94) * 180, wet = (a, b) => map.rows[Math.floor(b / 24)]?.[Math.floor(a / 24)] === '~'
      if (wet(mu, mv)) { if (wet(mu - 90, mv) && wet(mu + 90, mv)) gull(c, mu, mv - 20, t, s, day); continue }
      const k = t * .22 + pick(s, 92) * 20, rest = Math.sin(k * .9) > .75
      const u = Math.round(i * 300 + 60 + pick(s, 93) * 180 + Math.sin(k) * 46 + Math.sin(k * 2.7) * 14)
      const v = Math.round(j * 300 + 60 + pick(s, 94) * 180 + Math.cos(k * .8) * 30 + (rest ? 0 : Math.sin(t * 5 + s) * 3))
      if (!inside(view, u, v, 6) || wet(u, v)) continue
      const wing = Math.abs(Math.sin(t * (rest ? 2 : 13) + s)) > .45 ? 3 : 1
      c.globalAlpha = .16 * day; c.fillStyle = '#1d2b22'; c.fillRect(u - 2, v + 9, 5, 1)
      c.globalAlpha = day; c.fillStyle = WINGS[Math.floor(pick(s, 95) * WINGS.length)]
      c.fillRect(u - wing, v - 2, wing, 3); c.fillRect(u + 1, v - 2, wing, 3)
      c.fillStyle = '#3a2c33'; c.fillRect(u, v - 2, 1, 4)
    }
  }
  if (day > .1 && (FLUFF.includes(look.detail) || woods(look))) {
    // Dandelion seeds over grass, fine pollen in the light beams of woods.
    const pollen = woods(look), n = Math.round((pollen ? 16 : 11) * clamp(w * h / 256000, .3, 1.7))
    c.fillStyle = pollen ? '#fff4bd' : '#ffffff'
    for (let i = 0; i < n; i++) {
      const u = wrap(pick(i, 101) * 4096 + t * (pollen ? 3 : 13 + pick(i, 102) * 8), x, w), v = wrap(pick(i, 103) * 4096 + Math.sin(t * .6 + i * 2) * 14 + t * (pollen ? -2 : 3), y, h)
      c.globalAlpha = day * (pollen ? .3 + .35 * Math.sin(t * .9 + i * 3) : .8)
      if (c.globalAlpha < .08) continue
      c.fillRect(Math.round(u), Math.round(v), 1, 1)
      if (!pollen) { c.fillRect(Math.round(u) - 1, Math.round(v) - 1, 3, 1); c.fillRect(Math.round(u), Math.round(v) + 1, 1, 2) }
    }
  }
}
/* Shooting stars: about one a minute on clear nights. Returns its progress 0-1, or -1 for none. */
export function meteor(wall) {
  const k = Math.floor(wall / 47), at = 5 + pick(k, 111) * 34
  if (pick(k, 112) > .75) return -1
  const q = (wall - k * 47 - at) / 1.1
  return q >= 0 && q < 1 ? q : -1
}

// ---- Topmost layer ----
/* apart: how far the two halves of a split screen are from showing the same ground, in pixels. */
export function air(c, map, look, view, e, { low = false, apart = 0 } = {}) {
  if (e.indoor || e.roof) return
  const { x, y, w, h } = view, { t } = e
  const day = 1 - e.night
  c.save()
  // Rain makes everything a little darker and colder, while people and text stay clear.
  if (e.wet > .01) {
    c.globalAlpha = .07 * Math.min(1, e.wet * 2) + .11 * e.storm
    c.fillStyle = '#0c2347'
    c.fillRect(x, y, w, h)
  }
  // Two halves of a split screen show different ground, and a cloud over only one of them would cut
  // the picture in two along the line: so clouds pass only while both show the same.
  const whole = clamp(1 - apart / 70)
  if (e.clear * whole > .02) {
    const width = map.rows[0].length * 24, height = map.rows.length * 24
    // Cloud shadows: large, few and faint, drifting from west to east.
    if (day > .05) {
      const cloud = shadowSprite()
      for (let i = 0; i < (low ? 1 : 3); i++) {
        const cw = 460 + pick(i, 121) * 240, ch = cw * .5
        const u = mod(pick(i, 122) * width + t * (9 + pick(i, 123) * 5), width + cw) - cw, v = pick(i, 124) * (height - ch * .5)
        if (u > x + w || u + cw < x || v > y + h || v + ch < y) continue
        c.globalAlpha = .17 * day * e.clear * whole
        c.drawImage(cloud, u, v, cw, ch)
      }
    }
  }
  // Slanting light in woods, and a few beams elsewhere just after rain.
  const after = Math.max(e.bow, e.drip * day) * (e.wet > .3 ? 0 : 1), beam = day * Math.max(woods(look) ? e.clear : 0, after * .8)
  if (beam > .05 && !low) {
    const s = beamSprite()
    for (let j = Math.floor((y - 260) / 360); j <= (y + h) / 360; j++) for (let i = Math.floor((x - 220) / 330); i <= (x + w) / 330; i++) {
      const n = i * 23 + j * 71
      if (pick(n, 131) > .7) continue
      const u = i * 330 + pick(n, 132) * 120, v = j * 360 + pick(n, 133) * 90, k = 1 + pick(n, 134) * .4
      if (u > x + w || u + 150 * k < x || v > y + h || v + 210 * k < y) continue
      c.globalAlpha = beam * (.42 + .16 * Math.sin(t * .4 + n))
      c.drawImage(s, u, v, 150 * k, 210 * k)
    }
  }
  if (!low) flutter(c, map, look, view, e)
  // Leaves drip for a while after the rain.
  if (e.drip > .05 && !low) {
    c.fillStyle = '#dff3ff'; c.globalAlpha = .85 * e.drip
    for (const [u, v, seed] of places(map).leaves) {
      const f = mod(t * .7 + seed, 1)
      if (f > .3 || !inside(view, u, v)) continue
      c.fillRect(Math.round(u + (pick(seed, Math.floor(t * .7 + seed)) - .5) * 30), Math.round(v - 34 + f * 110), 1, 3)
    }
  }
  if (e.bow > .01) {
    const bw = Math.round(w / 2 / 8) * 8, bh = Math.round(h * .3 / 8) * 8
    c.globalAlpha = .38 * e.bow
    // The rainbow is far away: it moves very little while the camera moves a lot.
    c.drawImage(bowSprite(bw, bh), x - 10 - clamp(x / (map.rows[0].length * 24)) * 20, y + h * .1, w + 40, bh * 2)
  }
  if (e.mist > .02) {
    // By day the mist is lit and almost white. At night only the moon lights it: darker, bluer and
    // thinner, or it would wash out lamps and faces. Dusk and dawn show both, each in its share.
    const day = 1 - e.night
    if (day > 0) { c.globalAlpha = .17 * e.mist * day; c.fillStyle = '#ccdbe3'; c.fillRect(x, y, w, h) }
    if (e.night > 0) { c.globalAlpha = .1 * e.mist * e.night; c.fillStyle = '#6f86ac'; c.fillRect(x, y, w, h) }
    const fog = day > 0 && puff('fog', '#f2fcff'), moonlit = e.night > 0 && puff('nightfog', '#8ea4c8')
    for (let i = 0; i < (low ? 3 : 7); i++) {
      const u = wrap(pick(i, 141) * 4096 + t * (7 + pick(i, 142) * 6), x - 260, w + 300)
      const v = wrap(pick(i, 143) * 4096, y - 60, h + 60)
      if (fog) { c.globalAlpha = .34 * e.mist * day; c.drawImage(fog, u, v, 300, 110) }
      if (moonlit) { c.globalAlpha = .24 * e.mist * e.night; c.drawImage(moonlit, u, v, 300, 110) }
    }
  }
  if (e.night > .5 && e.clear > .5 && !low) {
    const q = meteor(e.wall)
    if (q >= 0) {
      const n = Math.floor(e.wall / 47), u = x + w * (.25 + pick(n, 113) * .6) - q * 120, v = y + h * (.05 + pick(n, 114) * .12) + q * 46
      c.fillStyle = '#f4f8ff'
      for (let i = 0; i < 14; i++) { c.globalAlpha = Math.sin(q * Math.PI) * (1 - i / 14); c.fillRect(Math.round(u + i * 2.6), Math.round(v - i), i ? 2 : 3, i ? 1 : 2) }
    }
  }
  if (e.wet > 0) (e.snow ? snowfall(c, view, e, low) : rain(c, map, view, e, low))
  if (e.flash > .01) lightning(c, view, e)
  c.restore()
}

// ---- Windows of rooms ----
/* panes: positions of the glass [x, y, w, h] (windowPanes in places.js). */
export function panes(c, list, e) {
  const { wet, night, snow } = e.outside
  if (!list?.length || wet < .02 && night < .02 && !e.flash) return
  c.save()
  for (const [i, [x, y, w, h]] of list.entries()) {
    c.globalAlpha = .72 * night; c.fillStyle = '#1b2752'; c.fillRect(x, y, w, h)
    c.globalAlpha = .5 * Math.min(1, wet * 1.6); c.fillStyle = '#53708f'; c.fillRect(x, y, w, h)
    if (e.flash) { c.globalAlpha = .8 * e.flash; c.fillStyle = '#dbe6ff'; c.fillRect(x, y, w, h) }
    if (wet > .02) {
      c.globalAlpha = .75; c.fillStyle = snow ? '#ffffff' : '#dff1ff'
      for (let n = 0; n < 1 + Math.round(wet * 2); n++) {
        const f = mod(e.t * (snow ? .35 : .9 + pick(i, n) * .5) + pick(n, i + 5), 1), long = snow ? 1 : Math.min(3, h * f + 1)
        c.fillRect(x + Math.floor(pick(i * 5 + n, 151) * (w - 1)), y + Math.floor(f * (h - 3)), 1, long)
      }
    }
  }
  c.restore()
}

// ---- People react ----
const SHADES = [['#d8586b', '#f08a94'], ['#3f86cf', '#74b4ef'], ['#e0a83a', '#ffd379'], ['#4d9a6a', '#83c797'], ['#8a63b5', '#b897dc']]
/* Residents open umbrellas in the rain. (u, v) is at the feet. */
export function umbrella({ rect }, u, v, n = 0) {
  const [dark, light] = SHADES[Math.abs(n) % SHADES.length]
  rect(u + 6, v - 34, 1, 20, '#5b4636')
  for (const [y, half] of [[-41, 4], [-40, 8], [-39, 11], [-38, 13], [-37, 14], [-36, 15]]) rect(u - half + 1, v + y, half * 2, 1, y < -38 ? light : dark)
  for (const x of [-14, -6, 2, 10]) rect(u + x, v - 35, 5, 1, dark)
  rect(u, v - 43, 2, 2, '#5b4636')
}
