// What moves in Shipwreck Bay, and how the village changes with the story: ash after the fire, timber and
// sailcloth while it is rebuilt, washing and a long table once people live there again. The state comes from the
// server (trip.bay in stories/bay.py); everything else follows from the clock, so two cameras agree.
import { BOTTLES, SAIL_HOLES } from './shipwreck_bay_props.js'

const T = 24, TAU = Math.PI * 2, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), hash = (n, k = 1) => { const s = Math.sin(n * 127.1 + k * 311.7) * 43758.5453; return s - Math.floor(s) }
const seen = ({ view: { x, y, w, h } }, u, v, m = 90) => u > x - m && u < x + w + m && v > y - m && v < y + h + m
// The doorsteps of the five huts, in the order of `houses` in trip.bay.
export const HUTS = [[45, 28], [51, 28], [57, 28], [43, 35], [59, 34]]
export const TABLE = [57, 37]
// How the village stands: before the fire, in it, or how far the slowest hut has come since. Only the server moves a
// hut on, and only while nobody looks (stories/bay.py), so nothing here goes by the day.
const STEPS = ['out', 'tent', 'frame', 'mend']
export function village(bay) {
  if (!bay || bay.phase === 'before') return { homely: !bay, day: -1, fire: !!bay }
  if (bay.phase !== 'calm') return { homely: false, day: -1, fire: true }
  const day = Math.min(...(bay.houses || []).map(s => STEPS.indexOf(s) < 0 ? STEPS.length : STEPS.indexOf(s)), STEPS.length)
  return { homely: day >= STEPS.length, day }
}

// ---- Things of the map that move ----
const CLOTH = [['#5c8c8b', 13, 19], ['#f1e2c2', 11, 15], ['#a8644f', 12, 21], ['#7d8f55', 10, 14]]
function pane({ art, t, dark }, u, v, w, h, seed) {
  if (dark < .05 || hash(seed, 5) < .15) return
  art.rect(u, v, w, h, `rgba(255,214,132,${Math.min(.95, dark * 1.2).toFixed(2)})`)
  art.glow(u + w / 2, v + h / 2, 15 + Math.sin(t * 2.3 + seed) * .8, '#ffc76a44')
}
// Whoever walks behind the cloth, trainer or creature, falls on it as their own outline, over the patches like the
// shadows of hands: faint by day, clear against the lantern.
let pad = null
function behindCloth({ art, c, figures = [] }, x, y, w, h, foot, lit) {
  const near = figures.filter(([a, b]) => a > x - 22 && a < x + w + 22 && b < foot && b > y - 4)
  if (!near.length) return
  const s = c.getTransform().a, W = Math.ceil(w * s), H = Math.ceil(h * s)
  pad ||= document.createElement('canvas').getContext('2d')
  if (pad.canvas.width < W || pad.canvas.height < H) { pad.canvas.width = W; pad.canvas.height = H }
  pad.setTransform(1, 0, 0, 1, 0, 0)
  pad.globalCompositeOperation = 'source-over'
  pad.clearRect(0, 0, pad.canvas.width, pad.canvas.height)
  pad.imageSmoothingEnabled = false
  pad.setTransform(s, 0, 0, s, -x * s, -y * s)
  art.drawOn(pad, () => near.forEach(q => q[2]()))
  pad.setTransform(1, 0, 0, 1, 0, 0)
  pad.globalCompositeOperation = 'source-atop'  // a trace of their own colours stays: hair, scarf, face
  pad.fillStyle = '#2e1a14d2'
  pad.fillRect(0, 0, W, H)
  c.save()
  c.globalAlpha *= .42 + .48 * lit
  c.imageSmoothingEnabled = false
  c.drawImage(pad.canvas, 0, 0, W, H, x, y, W / s, H / s)
  c.restore()
}
// Shadows of hands: gull, crab, Magikarp, sleeping Snorlax, and for four hands a long Gyarados.
const PATCHES = [['#5c8c8b', '#cfe0d6'], ['#a8644f', '#f1d9b8'], ['#7f8fb0', '#eef0ea'], ['#d3a548', '#7a4f2a'], ['#7d8f55', '#e6dfae'], ['#9a5f74', '#ecd9b4'], ['#5f7f9a', '#f1e2c2'], ['#c8604a', '#ffe3b0']]
function shade(E, kind, x, y, ago) {
  const { art, t } = E
  const c = '#2e1a14', q = Math.min(1, ago * 3), fade = ago > 4.4 ? 0 : 1, oval = (a, b, w, h) => art.oval(x + a, y + b, w * q, h * q, c), line = (a, b, d, e, w) => art.line(x + a * q, y + b * q, x + d * q, y + e * q, c, w)
  if (!fade) return
  if (kind === 0) { x += -34 + ago * 15; const f = Math.sin(t * 7) * 9; oval(0, 0, 8, 4); for (const s of [-1, 1]) { line(0, -1, s * 13, -7 + f * .5, 5); line(s * 13, -7 + f * .5, s * 25, -4 + f, 3) } line(6, -1, 12, 0, 3) }
  else if (kind === 1) { x += Math.sin(t * 1.6) * 18; oval(0, 4, 14, 8); for (const s of [-1, 1]) { const f = Math.sin(t * 6 + s) * 2; line(s * 11, 1, s * 20, -8, 4); oval(s * 21, -12, 6, 5); line(s * 21, -13, s * (19 + f), -21, 3); line(s * 23, -13, s * (27 - f), -20, 3); for (let k = 0; k < 3; k++) line(s * (6 + k * 4), 9, s * (12 + k * 5), 16 + Math.sin(t * 9 + k) * 1.5, 2) } }
  else if (kind === 2) {   // from the side: a crown on the back, a fan for a tail, whiskers, and a round mouth that opens and shuts
    const o = 1 + Math.abs(Math.sin(t * 3.4)) * 2.4, w = Math.sin(t * 5) * 2.5
    x += 2; y += 3 + Math.sin(t * 3) * 1.5
    const form = (...at) => { E.c.beginPath(); for (let k = 0; k < at.length; k += 2) E.c.lineTo(x + at[k] * q, y + at[k + 1] * q); E.c.fill() }
    E.c.fillStyle = c
    form(-24, -5, -19, -11, -10, -15, 2, -14, 12, -8, 18, -3, 18, 4, 11, 9, 0, 14, -11, 14, -20, 9, -24, 5)
    form(-13, -13, -14, -25, -7, -18, -3, -27, 2, -18, 9, -23, 7, -10)
    form(16, -2, 24, -13 + w, 35, -17 + w, 31, -8 + w, 36, 1, 31, 9 - w, 35, 18 - w, 24, 14 - w, 16, 3)
    form(-6, 12, -3, 22, 2, 18, 7, 21, 6, 10)
    oval(-25, 0, 4.5, 3.5 + o)
    line(-20, 6, -27, 12, 2); line(-27, 12, -28 + w * .5, 20, 2); line(-15, 11, -19, 17, 2); line(-19, 17, -18 + w * .5, 23, 2)
    art.oval(x - 26.5 * q, y, 2 * q, o * q, '#ffdf9e'); art.oval(x - 14 * q, y - 5 * q, 3.6 * q, 3.6 * q, '#ffdf9e'); oval(-14.6, -5, 1.6, 1.6)
    for (const k of [-3, 4]) { art.line(x + k * q, y - 6 * q, x + (k + 3) * q, y, '#ffdf9e88', 1); art.line(x + (k + 3) * q, y, x + k * q, y + 6 * q, '#ffdf9e88', 1) }
  }
  else if (kind === 3) { const b = Math.sin(t * 1.8) * 1.4; oval(2, 7, 25, 14 + b); oval(-17, -5, 13, 11); line(-26, -11, -27, -20, 5); line(-9, -13, -7, -21, 5); oval(26, 16, 7, 5); oval(8, 18, 7, 4) }
  else {
    const p = k => [32 - k * 62, Math.sin(k * 7.4 + t * 1.2) * 12 * (1 - k * .5) + 4]
    for (let k = 0; k < 26; k++) { const [a, b] = p(k / 26); oval(a, b, 3.4 + k * .16, 3.6 + k * .2) }
    const nod = Math.max(0, Math.sin((ago - 1.4) * 3)) * (ago < 3.6 ? 4 : 0), [a, b] = p(1), h = b - 6 + nod
    oval(a - 1, h, 10, 8); line(a - 6, h + 1, a - 16, h - 3, 5); line(a - 6, h + 5, a - 14, h + 8, 4)
    for (const d of [-3, 3, 9]) line(a + d, h - 5, a + d + 4, h - 16, 4)
    line(a - 13, h - 3, a - 19, h + 9, 2); line(33, 4, 42, -6, 4); line(33, 6, 43, 12, 4)
  }
}
export const live = {
  // Four small sails on the pump; they stand still in a calm night.
  sb_pump(E, u, v) {
    const { art, t, wet } = E, a = t * (wet > .15 ? 1.9 : 1.1), y = v - 58
    for (let k = 0; k < 4; k++) {
      const q = a + k * TAU / 4, x1 = u + Math.cos(q) * 25, y1 = y + Math.sin(q) * 25, x2 = u + Math.cos(q + .42) * 22, y2 = y + Math.sin(q + .42) * 22
      for (let i = 0; i < 9; i++) { const s = .3 + i * .08; art.line(u + (x1 - u) * s, y + (y1 - y) * s, u + (x2 - u) * s, y + (y2 - y) * s, i % 4 === 3 ? '#b9a780' : '#e6d9b8', 2) }
      art.line(u, y, x1, y1, '#6b4a31', 2)
    }
    art.oval(u, y, 3, 3, '#6d7480')
    for (let i = 0; i < 3; i++) { const k = (t * .9 + i / 3) % 1; art.rect(u + 38 + k * 3, v - 8 + k * k * 9, 2, 2, '#bfe3e2') }
  },
  sb_post({ art, t, dark }, u, v) { if (dark > .1) { art.rect(u + 10, v - 49, 5, 7, '#fff2b8'); art.glow(u + 12, v - 45, 18 + Math.sin(t * 3 + u) * 1.5, '#ffd58a77') } },
  sb_basket({ art, t, dark }, u, v) {
    if (dark < .15) return
    for (let k = 0; k < 5; k++) { const h = 7 + Math.sin(t * 7 + k * 2) * 3; art.rect(u - 8 + k * 3.4, v - 52 - h, 3, h, k % 2 ? '#ff9a3e' : '#ffd35a') }
    art.glow(u, v - 56, 34 + Math.sin(t * 5) * 2, '#ff9a4a66')
  },
  // The pennant of patched cloth at the main mast.
  sb_masts({ art, t }, u, v) { for (let i = 0; i < 16; i++) art.rect(u + 11 + i, v - 184 + Math.sin(t * 3 - i * .45) * (i * .14), 1, 8 - i * .4, i % 6 === 5 ? '#8a4f3e' : '#a8644f') },
  // The wheel of the ship: every use turns it once round, the other way each time, and it swings out.
  sb_helm({ art, row }, u, v) {
    const r = row('bay_helm'), n = r?.n || 0, ago = Math.min(r?.ago ?? 9, 3), way = n % 2 ? 1 : -1
    const a = way * (1 - Math.exp(-ago * 2.2) * Math.cos(ago * 3)) * TAU, y = v - 23
    for (let k = 0; k < 8; k++) { const q = a + k * TAU / 8, x1 = u + Math.cos(q) * 14, y1 = y + Math.sin(q) * 14; art.line(u, y, x1, y1, '#3a2a26', 3.4); art.line(u, y, x1, y1, '#b9824f', 1.8) }
    for (let k = 0; k < 24; k++) { const q = k * TAU / 24; art.rect(u + Math.cos(q) * 9.5 - 1.5, y + Math.sin(q) * 9.5 - 1.5, 3, 3, Math.sin(q) < 0 ? '#c99561' : '#8d5f3c') }
    art.oval(u, y, 3, 3, '#d6a94e')
  },
  // A slip of paper rises from the bottle somebody listens to.
  sb_bottles({ art, t, row }, u, v) {
    const r = row('bay_bottles')
    if (!r?.n || !(r.ago < 4)) return
    const [x, y] = BOTTLES[(r.n - 1) % BOTTLES.length], up = Math.min(1, r.ago * 2) * 13, w = Math.sin(t * 3) * 1.5
    art.glow(u + x, v + y - 8, 13, '#fff0c088')
    art.rect(u + x - 5 + w, v + y - 19 - up, 11, 9, '#2b2126'); art.rect(u + x - 4 + w, v + y - 18 - up, 9, 7, '#fbf0d6'); art.rect(u + x - 2 + w, v + y - 16 - up, 5, 1, '#8a7a68'); art.rect(u + x - 2 + w, v + y - 14 - up, 4, 1, '#8a7a68')
  },
  // The sail: holes until somebody sews, patches afterwards. After dark a lantern hangs behind it, and whoever
  // plays with their hands sees the shadow on the cloth.
  sb_sail(E, u, v) {
    const { art, t, dark } = E, r = E.row('bay_sail'), n = r?.n || 0, ago = r?.ago ?? 99, sewn = ago < 1.6 && r?.shade === undefined
    const breath = [0, 1, 2, 1][Math.floor(t * (sewn && n >= SAIL_HOLES.length ? 9 : 2.2)) % 4], lit = clamp((dark - .15) * 1.6, 0, 1)
    E.sprite('sb_sailcloth', breath, u, v)
    if (lit) {
      const f = 1 + Math.sin(t * 5) * .02
      for (const [w, h, a] of [[112, 48, .3], [90, 42, .3], [60, 34, .3], [30, 22, .3]]) art.oval(u + 61, v - 45, w / 2 * f, h / 2 * f, `rgba(255,206,120,${(a * lit).toFixed(2)})`)
      if (r?.shade === undefined || ago > 4.4) art.rect(u + 58, v - 49, 7, 9, `rgba(255,244,200,${(lit * .9).toFixed(2)})`)
      art.glow(u + 61, v - 45, 62, '#ffc76a55')
    }
    SAIL_HOLES.forEach(([x, y], k) => {
      const a = u + x, b = v + y + (breath - 1) * (y > -40 ? 1 : 0)
      if (k >= n) {
        art.oval(a, b, 5, 4, '#8a7552'); art.oval(a, b, 4, 3, lit ? '#ffe9a8' : '#4c4034'); art.line(a + 3, b + 2, a + 6, b + 5, '#8a7552', 1)
        // By day the next patch is already pinned on by one corner, with needle and thread: it flaps until somebody sews.
        if (k === n && !lit && !sewn) {
          const hex = PATCHES[k][0], lift = 3 + Math.sin(t * 3.1) * 2.5 + Math.sin(t * 7.3)
          for (let i = 0; i < 14; i++) { const up = i / 13 * lift; art.rect(a - 7 + i, b - 7 - up, 1, 12, '#2b2126'); art.rect(a - 7 + i, b - 6 - up, 1, 10 - (i % 5 === 4 ? 1 : 0), hex) }
          art.line(a - 9, b - 9, a - 2, b - 2, '#2b2126', 3); art.line(a - 9, b - 9, a - 2, b - 2, '#f4f6f8', 1.4)
          for (let i = 0; i < 11; i++) art.rect(a - 10 - Math.sin(i * .5 + t * 2) * 2, b - 9 + i * 1.6, 1, 2, '#d2483f')
        }
        return
      }
      const [hex, pale] = PATCHES[k], late = sewn && (k === n - 1), s = late ? Math.sin(Math.min(1, ago * 2) * Math.PI) * 2 : 0
      art.rect(a - 8 - s, b - 6 - s, 16 + s * 2, 12 + s * 2, '#2b2126'); art.rect(a - 7 - s, b - 5 - s, 14 + s * 2, 10 + s * 2, hex)
      for (let i = 0; i < 4; i++) { art.rect(a - 6 + i * 4, b - 7, 1, 3, '#f7ecd0'); art.rect(a - 6 + i * 4, b + 4, 1, 3, '#f7ecd0') }
      if (k === 3) { art.oval(a - 1, b, 3.4, 2, pale); art.rect(a + 2, b - 2, 2, 4, pale) } else if (k % 3 === 0) { art.rect(a - 3, b - 1, 6, 1, pale); art.rect(a - 1, b - 3, 1, 6, pale) } else for (let i = -1; i < 2; i++) art.rect(a - 5 + (k % 3 === 1 ? i * 4 + 4 : 0), b + (k % 3 === 1 ? -3 : i * 3), k % 3 === 1 ? 2 : 10, k % 3 === 1 ? 6 : 1, pale)
      if (late && ago < 1.2) art.line(a + 8, b, a + 16, b - 8 + ago * 8, '#f7ecd0', 1)
    })
    behindCloth(E, u + 5, v - 69, 113, 46, v, lit)
    if (r?.shade !== undefined && ago < 5 && lit) shade(E, r.shade, u + 61, v - 45, ago)
  },
  // The washing is out when somebody lives here, by day and in dry weather.
  sb_wash({ art, t, dark, wet, trip }, u, v) {
    if (dark > .6 || wet > .15 || !village(trip?.bay).homely) return
    CLOTH.forEach(([hex, w, h], k) => {
      const x = u - 3 + k * 15
      for (let i = 0; i < w; i++) art.rect(x + i, v - 44 + Math.sin((x + i - u + 9) / 64 * Math.PI) * 5, 1, h + Math.sin(t * 2.2 - i * .5 + k * 2) * 1.2, i % 5 === 4 ? '#00000022' : hex)
      for (let i = 0; i < w; i++) if (i % 5 === 4) art.rect(x + i, v - 44 + Math.sin((x + i - u + 9) / 64 * Math.PI) * 5, 1, h, hex)
    })
  },
}
// The wreck: a lamp in the stern, and light in the great hole.
export function wreckLive(E, u, v) {
  const { art, t, dark } = E
  for (let n = 0; n < 5; n++) if (n !== 3) pane(E, u - 228 + n * 12, v - 113, 8, 14, n + 3)
  if (dark > .05) {
    art.glow(u - 98, v - 31, 34 + Math.sin(t * 4) * 1.5, '#ffb35a55'); art.glow(u - 237, v - 164, 24, '#ffd58a77')
    art.glow(u, v - 16, 22, '#ffc76a44'); art.rect(u - 151, v - 53, 11, 9, '#ffd98a')
  }
}

// ---- The village by the day ----
function ash({ art, t }, u, v, n, day) {
  for (let k = 0; k < 9; k++) { const a = hash(n, k) * TAU, r = 18 + hash(k, n + 2) * 46; art.oval(u + Math.cos(a) * r, v - 4 + Math.sin(a) * r * .34, 7 + hash(k, 4) * 9, 2.5 + hash(k, 5) * 2.5, `rgba(58,50,52,${day ? .16 : .3})`) }
  if (!day) for (let k = 0; k < 6; k++) { const q = (t * .11 + hash(k, n + 9)) % 1; art.rect(u - 40 + hash(k, n) * 80 + Math.sin(q * 9 + k) * 6, v - 6 - q * 46, 2, 1, `rgba(120,112,112,${(.7 * (1 - q)).toFixed(2)})`) }
}
// Where timber and trestles stand while a hut is mended: beside it, off the road and the doorstep.
const TIMBER = [[2, 1], [2, 1], [2, 1], [3, 0], [-1, 2]], TRESTLE = [[2, 1], [2, 1], [-3, 1], [3, 0], [-1, 2]]
function rebuild(E) {
  const bay = E.trip?.bay, { day, fire } = village(bay)
  if (day < 0 && !fire) return
  HUTS.forEach(([x, y], n) => {
    const u = U(x), v = V(y)
    if (!seen(E, u, v, 130)) return
    if (day >= 0 && ['out', 'tent'].includes(bay.houses?.[n])) ash(E, u, v, n, bay.houses[n] === 'out' ? 0 : 1)
    // The server says what stands there (trip.bay.things): each is a wall, set up once everybody has stepped aside.
    for (const [name, kind, places] of [['timber', 'sb_timber', TIMBER], ['trestle', 'sb_horse', TRESTLE]]) {
      if (!bay.things?.includes(name + n)) continue
      const [i, j] = places[n], a = U(x + i) + 6, b = V(y + j)
      E.objects.push([b, () => E.sprite(kind, 0, a, b)])
    }
  })
}
// The village can be smelt and seen from the lake road, long before its first roof: its smoke leans north-west over the
// dunes and the road, flakes of ash come down, and the side of the picture where it lies glows. Ends with the rain.
const FED = { burning: 1, collapsed: 1, charred: .55 }
function pall(E) {
  const bay = E.trip?.bay, { fire } = village(bay)
  if (!fire || bay.rained) return
  const wet = bay.scene?.kind === 'rain' ? clamp((bay.now - bay.scene.at - 5) / 7, 0, 1) : 0, on = 1 - wet
  if (on <= .02) return
  const { art, c, t, dark, view } = E, { x: x0, y: y0, w, h } = view
  E.objects.push([9e4, () => {
    const whole = c.globalAlpha
    HUTS.forEach(([hx, hy], n) => {
      const fed = FED[bay.houses?.[n]]
      if (!fed) return
      const u = U(hx), v = V(hy) - 88, across = U(30 + n * 2.4) - u, up = V(-3 - n % 2 * 2) - v
      for (let k = 0; k < 17; k++) {
        const a = (t * .021 + k / 17 + hash(n, 31)) % 1, z = .45 + a * 1.9, r = 40 * z
        const x = u + across * a ** 1.35 + Math.sin(a * 9 + k * 2.1 + n) * 20 * a, y = v + up * a + Math.sin(t * .4 + k) * 4
        if (x + r < x0 || x - r > x0 + w || y + r < y0 || y - r > y0 + h) continue
        c.globalAlpha = whole * on * fed * Math.min(1, (1 - a) * 5) * (.26 + .42 * clamp((a - .12) * 4, 0, 1)) * (1 - dark * .15)
        c.save(); c.translate(x, y); c.scale(z, z); E.sprite('sb_puff', (k + n) % 3, 0, 0); c.restore()
      }
    })
    c.globalAlpha = whole
  }], [9.1e4, () => {
    for (let k = 0; k < 30; k++) {
      const q = (t * (.05 + hash(k, 41) * .04) + hash(k, 42)) % 1, x = x0 + ((hash(k, 43) * w - q * 70 + Math.sin(t * 1.3 + k) * 9 - x0) % w + w) % w, y = y0 + ((q * h * 1.1 + hash(k, 44) * h - y0) % h + h) % h
      art.rect(x, y, k % 3 ? 3 : 2, k % 4 ? 2 : 1, k % 4 === 0 ? `rgba(255,150,70,${(.85 * on).toFixed(2)})` : `rgba(70,62,64,${(.8 * on).toFixed(2)})`)
    }
  }])
  // As far as the village lies beyond the picture, its light comes in over the edge.
  const gx = U(50), gy = V(30), ex = clamp(gx, x0, x0 + w), ey = clamp(gy, y0, y0 + h), far = Math.hypot(gx - ex, gy - ey)
  if (far > 30) {
    const k = on * Math.min(1, far / 160) * (.8 + Math.sin(t * 7) * .06 + Math.sin(t * 3.1) * .08)
    for (const [r, a] of [[230, .3], [130, .34]]) E.objects.push([9.2e4, () => art.glow(ex, ey, r, '#ff7a2e' + Math.round((a + dark * .16) * k * 255).toString(16).padStart(2, '0'))])
    if (dark > .1) E.shine?.push({ x: ex, y: ey, r: 170, color: '#ff8436', flicker: true, glow: .4 * k })
  }
}
function table(E) {
  const u = U(TABLE[0]), v = V(TABLE[1])
  if (!E.trip?.bay?.things?.includes('table') || !seen(E, u, v)) return
  E.objects.push([v, () => {
    E.sprite('sb_table', 0, u, v)
    for (let i = 0; i < 4; i++) { const q = (E.t * .25 + i / 4) % 1; E.art.oval(u + 27 + Math.sin(q * 5 + i) * 4, v - 36 - q * 20, 2 + q * 4, 1.6 + q * 3, `rgba(255,250,240,${(.4 * (1 - q)).toFixed(2)})`) }
  }])
}
// ---- Birds: small, white, with dark wing tips. Some glide over the bay, some sit on what is left of the masts ----
function gull({ art }, x, y, flap, k = 1) {
  art.line(x - 8 * k, y - flap * 4, x, y, '#f4f2ea', 2); art.line(x + 8 * k, y - flap * 4, x, y, '#f4f2ea', 2)
  art.rect(x - 9 * k, y - flap * 4 - 1, 2, 2, '#4a4f58'); art.rect(x + 8 * k, y - flap * 4 - 1, 2, 2, '#4a4f58'); art.rect(x - 1, y - 1, 3, 3, '#ffffff')
}
function birds(E) {
  if (E.dark > .5 || E.wet > .3 || E.trip?.bay?.phase === 'burn') return
  for (let k = 0; k < 5; k++) {
    const a = E.t * (.09 + hash(k) * .04) + k * 1.7, x = U([12, 33, 50, 24, 44][k]) + Math.cos(a) * (90 + k * 14), y = V([28, 26, 39, 42, 16][k]) - 70 + Math.sin(a) * 34
    if (seen(E, x, y)) E.objects.push([y + 400, () => { E.art.oval(x, y + 74, 6, 2, '#1b2a2c33'); gull(E, x, y, Math.sin(E.t * 6 + k) * (Math.sin(E.t * .7 + k) > 0 ? 1 : .15)) }])
  }
}
// The garden behind the second hut: cabbages, onions and beans on canes, bare earth for two days after the fire.
function garden(E) {
  const { day } = village(E.trip?.bay), { art, t } = E
  if (!seen(E, U(50), V(22))) return
  const young = day >= 0 && day < 4
  for (let r = 0; r < 3; r++) for (let k = 0; k < 9; k++) {
    const x = 49 * T + 9 + k * 10, y = 22 * T + 14 + r * 13
    if (young && day < 2) { art.rect(x, y - 3, 1, 4, '#8a7049'); art.rect(x + 1, y - 4, 2, 1, '#a58a55') }   // stalks
    if (young && (day < 2 || hash(k, r) < .4)) continue
    const s = young ? .55 : 1, sway = Math.sin(t * 1.6 + k + r) * .8
    if (r === 0) { art.rect(x, y - 15 * s, 1, 15 * s, '#b48d62'); for (let i = 0; i < 4; i++) art.rect(x - 2 + (i % 2) * 3 + sway * .5, y - 3 - i * 3 * s, 3, 2, i % 3 ? '#6f9a4f' : '#87b15c'); if (!young && k % 2) art.rect(x + 2, y - 9, 1, 4, '#c8604a') }
    else if (r === 1) { art.oval(x, y - 3, 4.5 * s, 3.6 * s, '#4f7a45'); art.oval(x - .6, y - 4, 3 * s, 2.4 * s, '#8fbb6a'); art.rect(x - 1, y - 5, 2, 1, '#c3dc96') }
    else for (let i = -1; i < 2; i++) art.line(x + i, y, x + i * 3 + sway, y - 9 * s, i ? '#6f9a4f' : '#9cc06a', 1)
  }
}
// ---- What the things to do leave behind (server/activities/bay_play.py) ----
const RAIL = [[3, 23, 3], [7, 22, 3], [10, 21, 4], [14, 22, 4], [18, 23, 2], [20, 24, 3]]   // along the sea side of the boardwalk
function handrail(E) {
  const done = E.row?.('bay_rope')?.n || 0
  RAIL.slice(0, done).forEach(([x, y, n]) => {
    const v = y * T + 2
    if (!seen(E, U(x), v, 140)) return
    E.objects.push([v, () => {
      for (let k = 0; k <= n; k++) { E.art.rect(x * T + k * T - 1, v - 17, 4, 18, '#3a2a26'); E.art.rect(x * T + k * T, v - 16, 2, 16, '#a37d57') }
      for (let i = 0; i < n * T; i++) { const h = v - 13 + Math.sin((i % T) / T * Math.PI) * 4; E.art.rect(x * T + i, h, 1, 2, i % 4 < 2 ? '#d8bf8c' : '#a58a55') }
    }])
  })
}
function played(E) {
  const { art, t } = E, salt = E.row?.('bay_salt'), clam = E.row?.('bay_clam'), hull = E.row?.('bay_knock'), rope = E.row?.('bay_rope')
  if (salt?.n && seen(E, U(21), V(8))) {
    const h = 5 + ((salt.n - 1) % 5) * 3, x = 21 * T + 12, y = 8 * T + 8   // on the ridge, where white shows
    for (let j = 0; j < h; j++) { const w = 15 * (1 - (j / h) ** 1.4); art.rect(x - w, y - j, w * 2, 1, j > h - 3 ? '#ffffff' : '#e3e8e2'); art.rect(x + w * .3, y - j, w * .7, 1, '#c5cec9') }
    if (salt.ago < .6) for (let k = 0; k < 6; k++) art.rect(x - 14 + k * 5, y - h - Math.sin(salt.ago / .6 * Math.PI) * (4 + k % 3 * 3), 2, 2, '#ffffff')
  }
  if (clam?.ago < 4 && seen(E, U(18), V(34))) {
    const x = U(18) + 2, y = V(33) + 10, n = (clam.n - 1) % 4, up = Math.min(1, clam.ago * 4) * 5
    art.oval(x, y, 9, 3.4, '#7d6c55'); art.oval(x, y - .6, 6, 2, '#5a6f74')
    if (n === 0) { art.oval(x, y - up, 5, 3.4, '#efe2c8'); art.rect(x - 4, y - up, 8, 1, '#a58a72'); if (clam.ago < 1) art.line(x, y - up - 2, x + 3, y - up - 16 * Math.sin(clam.ago * Math.PI), '#cfeef2', 1) }
    else if (n === 1) { art.rect(x - 4, y - up - 3, 8, 5, '#f4f6f4'); art.rect(x - 2, y - up - 2, 4, 1, '#3f6fa8') }
    else if (n === 2) { const s = Math.sin(t * 12) * 2; art.oval(x + s, y - up, 5, 3, '#c8604a'); art.rect(x + s - 7, y - up - 3, 3, 3, '#dc7a60'); art.rect(x + s + 5, y - up - 3, 3, 3, '#dc7a60') }
    else { art.oval(x, y - up, 3.4, 3.4, '#b58a3f'); art.oval(x - .6, y - up - .6, 2, 2, '#e3c06c') }
  }
  // Somebody inside knocks back: the planks jump a little and dust falls.
  if (hull?.ago > .5 && hull.ago < 1.6) E.objects.push([1e5, () => { const x = U(35), y = V(34) - 6, q = hull.ago - .5; for (let k = 0; k < 7; k++) art.rect(x - 16 + k * 5, y + q * (10 + k % 3 * 6), 2, 1, '#e6d9b8'); for (const s of [-1, 1]) if (q % .4 < .2) art.line(x + s * 9, y - 6, x + s * 15, y - 10, '#fff3c8', 2) }])
  if (rope?.ago < 1.4 && seen(E, U(50), V(17))) for (let k = 0; k < 14; k++) art.rect(46 * T + 24 + (k * 21 + t * 60) % 270, V(17) - 29 + k % 3 * 3, 5, 1, '#fff0c8')
}
// The swing between the ribs: two ropes from the beam and a board. It follows the same curve as whoever sits on it
// (pose 'swing' in map_detail.js), so board and people never part.
function swing(E) {
  const x = U(47) + 62, y = V(8) - 72, low = V(9) - 38
  if (!seen(E, x, low)) return
  const busy = E.rest?.some(r => r && r[2] === 'swing' && Math.abs(r[0] - x - 19) < 40), a = Math.sin(E.t * 2.1 + 1) * (busy ? .34 : .05), dx = Math.sin(a) * 46, up = (1 - Math.cos(a)) * 46
  E.objects.push([V(9) - 30, () => {   // behind those who sit on it
    const n = low - y - up
    E.art.oval(x + 20 + dx, V(9) - 2, 24, 4, '#1b2a2c3a')
    for (const u of [x, x + 38]) for (let k = 0; k < n; k++) E.art.rect(u + dx * k / n, y + k, 2, 1, k % 4 < 2 ? '#d8bf8c' : '#a58a55')
    const u = x + dx, v = low - up
    E.art.rect(u - 5, v - 1, 50, 7, '#2b2126'); E.art.rect(u - 4, v, 48, 5, '#5c8c8b'); E.art.rect(u - 4, v, 48, 1, '#8fbcb8')
  }])
}
// The ship in layers: gangplank under everybody's feet, far rail behind whoever is on deck, last mast on the stern.
function ship(E) {
  const u = U(37), v = V(35)
  if (!seen(E, u - 100, v - 100, 260)) return
  E.objects.push([-2.5, () => E.sprite('sb_gangplank', 0, U(38), 32 * T + 12)])
  E.objects.push([31 * T + .5, () => E.sprite('sb_farrail', 0, u, v - 117)])
  E.objects.push([v - 1, () => E.sprite('sb_mizzen', 0, u - 196, v - 124)])
}
// ---- The sea ----
const BUOYS = [[9, 34, '#c8604a'], [13, 41, '#e0c070'], [26, 43, '#c8604a'], [54, 43, '#5c8c8b']]
const LEAPS = [[8, 38], [18, 43], [36, 44], [53, 40], [12, 30]]
function sea(E) {
  const { art, t } = E
  BUOYS.forEach(([i, j, hex], n) => {
    const u = U(i), v = V(j) + Math.sin(t * 1.5 + n * 2) * 2, a = Math.sin(t * 1.1 + n) * 2
    if (!seen(E, u, v)) return
    E.objects.push([V(j), () => {
      art.oval(u, V(j) + 2, 10 + Math.sin(t * 1.5 + n * 2), 2.6, '#e8f6f455')
      art.oval(u, v - 2, 6, 5, '#2b2126'); art.oval(u, v - 3, 5, 4, hex); art.rect(u - 5, v - 4, 10, 2, '#f1e2c2')
      art.line(u, v - 6, u + a, v - 17, '#3a2a26', 2); art.rect(u + a, v - 18, 6, 4, hex)
    }])
  })
  // A fish jumps now here, now there, about every five seconds somewhere in the bay.
  LEAPS.forEach(([i, j], n) => {
    const s = t + n * 5.3, turn = Math.floor(s / 26), q = (s % 26) / 1.1, u = U(i) + (hash(turn, n + 3) - .5) * 60, v = V(j)
    if (q > 2 || !seen(E, u, v)) return
    E.objects.push([v, () => {
      const way = hash(turn, n) < .5 ? -1 : 1
      if (q < 1) {
        const x = u + way * (q - .5) * 40, y = v - 3 - Math.sin(q * Math.PI) * 26, tilt = -Math.cos(q * Math.PI) * .9
        for (let i = -9; i <= 7; i++) {   // from the forked tail to the nose
          const h = i < -5 ? -4 - i : 4.4 * Math.sqrt(Math.max(.06, 1 - ((i - 1) / 6.6) ** 2)), a = x + way * i, b = y + tilt * i
          art.rect(a, b - h - 1, 1, h * 2 + 2, '#20384a'); if (i === -9 || i === 7) continue
          art.rect(a, b - h, 1, h, '#4f8ba3'); art.rect(a, b, 1, h, i < -5 ? '#4f8ba3' : '#e4f1ee')
        }
        art.rect(x + way * 4, y + tilt * 4 - 2, 1.5, 1.5, '#16222c'); art.rect(x - 1, y - 7, 3, 2, '#20384a')
      }
      for (const [at, side] of [[0, -1], [1, 1]]) { const k = q - at; if (k > 0 && k < 1) { art.oval(u + way * side * 17, v, 4 + k * 11, 1.5 + k * 3, `rgba(232,246,244,${(.55 * (1 - k)).toFixed(2)})`); if (k < .4) for (let m = -1; m < 2; m++) art.rect(u + way * side * 17 + m * 5, v - 3 - Math.sin(k / .4 * Math.PI) * 7, 2, 2, '#ffffff') } }
    }])
  })
  // Far out a sail goes home, very slowly, at the edge of the picture.
  const u = U(28) + Math.sin(t * .012) * 560, v = 47 * T + 16 + Math.sin(t * .9)
  if (seen(E, u, v)) E.objects.push([48 * T, () => {
    const way = Math.cos(t * .012) < 0 ? -1 : 1
    art.oval(u, v + 1, 21, 2.4, '#e8f6f444')
    for (let y = 0; y < 24; y++) { art.rect(way > 0 ? u : u - y * .55, v - 31 + y, y * .55, 1, y % 8 === 7 ? '#cdbd98' : '#efe2c2'); art.rect(way > 0 ? u - 2 - y * .34 : u + 2, v - 28 + y * .9, y * .34, 1, '#d9c9a4') }
    art.rect(u - 1, v - 33, 2, 28, '#5b4334'); for (let y = 0; y < 6; y++) art.rect(u - 15 + y * 1.3, v - 6 + y, 30 - y * 2.6, 1, y ? '#5b4334' : '#8d6a4d')
    if (E.dark > .2) art.glow(u + way * 11, v - 9, 9, '#ffd58a88')
  }])
}
export function scene(E) { ship(E); sea(E); swing(E); garden(E); handrail(E); played(E); rebuild(E); table(E); pall(E); birds(E) }
export const moving = [['sb_gangplank', 38, 32, 0], ['sb_farrail', 33, 31, 0], ['sb_mizzen', 29, 31, 0], ...[0, 1, 2].map(n => ['sb_puff', 45, 28, n]), ['sb_timber', 46, 29, 0], ['sb_horse', 52, 29, 0], ['sb_table', 57, 37, 0], ...[0, 1, 2].map(n => ['sb_sailcloth', 54, 13, n])]
