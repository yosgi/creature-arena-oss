// What moves in the Mist Pines, and its light: long bars of sun between the trunks that turn with the hour, a mist at
// dawn and by night that reaches to the knees, a cone that falls now and then, and the answers of the small things.
import { number } from './mist_pines_numbers.js'

const T = 24, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const hash = (a, b) => { const s = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return s - Math.floor(s) }
const alpha = k => Math.round(clamp(k) * 255).toString(16).padStart(2, '0')
const ago = (E, id) => E.row(id)?.ago ?? 99
const inside = ({ view: { x, y, w, h } }, u, v, far = 80) => u > x - far && u < x + w + far && v > y - far && v < y + h + far
const over = E => ['together', 'stay'].includes(E.trip?.school?.stage)
const HEAP = [7, 18], NURSERY = [48, 34], LEAVES = ['#dd6a34', '#edab3a', '#c94a30']

export const moving = [1, 2, 3].map(n => ['mp_heap', ...HEAP, n]).concat([0, 1].map(n => ['mp_step', 20, 17, n]), [['mp_rake', ...HEAP, 0]])
// What is drawn by `scene` and has no thing of its own in the ground.
export const spots = { mp_rake: { x: U(HEAP[0]), y: V(HEAP[1]) } }

export const live = {
  // The board shivers and its number jumps up; after nine in a row the wood answers.
  mp_post({ art, c, row }, u, v, o, k) {
    const s = row('mp_post' + k)?.ago ?? 99
    if (s < 1.5) { const q = clamp(s * 3), y = v - 40 - q * (2 - q) * 13; c.save(); c.globalAlpha *= clamp((1.5 - s) * 3); number(art, u, y, k, 1.6); c.restore() }
  },
  // The tenth number: it stands there once somebody has counted to the end.
  mp_count(E, u, v) { if (over(E)) number(E.art, u, v - 49, 10, 1, '#9a4a3c') },
  // A squirrel's or a shadow's eyes in the hole of the old pine, by night.
  mp_hide({ art, t, dark }, u, v) { if (dark > .4 && t % 7 > .2 && t % 7 < 5) for (const d of [-2, 1]) art.rect(u + d, v - 38, 1, 2, '#ffe9a0') },
  // Its little wheel of tin turns with the wind.
  mp_weather({ art, t, wet }, u, v) {
    const a = t * (wet > .2 ? 7 : 2.2)
    art.rect(u + 30, v - 82, 1, 18, '#6d7480'); for (let k = 0; k < 3; k++) { const x = Math.cos(a + k * 2.1) * 8; art.line(u + 30.5, v - 82, u + 30.5 + x, v - 82, '#6d7480', 1); art.oval(u + 30.5 + x, v - 81, 2.4, 2, k ? '#efe6d2' : '#c8604a') }
  },
  mp_nest({ art, t, dark }, u, v) { if (dark < .4 && t % 9 < 3.4) { const y = v - 43 + Math.sin(t * 9) * .5; art.oval(u, y, 2.4, 2.2, '#b9835a'); art.rect(u - 1, y - 1, 1, 1, '#2b2033'); art.rect(u + 1, y - 1, 1, 1, '#2b2033'); art.rect(u, y, 1, 1, '#edab3a') } },
  // Three throws fill it; the fourth begins again.
  mp_basket(E, u, v) {
    const row = E.row('mp_cones'), s = row?.ago ?? 99, n = row && s < 40 ? row.n % 3 : -1, { art, people, t } = E
    for (let k = 0; k < n + (s > .7 ? 1 : 0); k++) art.oval(u - 5 + k * 5, v - 17 - (k % 2), 2.6, 2.8, '#8a5a3a')
    if (s < .7 && people.length) {
      const [a, b] = people.reduce((p, q) => Math.hypot(q[0] - u, q[1] - v) < Math.hypot(p[0] - u, p[1] - v) ? q : p), k = s / .7, x = a + (u - a) * k, y = b - 24 + (v - 18 - b + 24) * k - Math.sin(k * Math.PI) * 34
      art.oval(x, y, 3, 3.4, '#6d4630'); art.oval(x - .6, y - .6, 2, 2.2, '#a87248')
    }
  },
  // A rag for a flag on the hut of branches, and by night somebody's small lamp under its roof.
  mp_den({ art, t, dark }, u, v) {
    for (let k = 0; k < 11; k++) art.rect(u + 14 + k, v - 72 + Math.sin(t * 3 - k * .5) * k * .16, 1, 7 - k * .3, k % 4 ? '#c8604a' : '#d97a60')
    art.rect(u + 11, v - 43, 2, 4, '#6b4a35'); art.rect(u + 9, v - 39, 6, 6, '#4a3330'); art.rect(u + 10, v - 38, 4, 4, dark > .3 ? '#ffe9a0' : '#c9b27c')
  },
  mp_tub({ art, row }, u, v) {
    const s = row('mp_leaf')?.ago ?? 99
    if (s < 2.4) for (let k = 0; k < 9; k++) { const q = clamp(s / (1.4 + hash(k, 3))); art.oval(u + (hash(k, 1) - .5) * 60 * q, v - 20 - Math.sin(q * 2.6) * (22 + hash(k, 2) * 16) + q * 14, 2.6, 1.7, LEAVES[k % 3] + alpha((1 - q) * 3)) }
  },
}
export const lamps = { mp_den: [12, -34, 50, '#ffd99a'], mp_shed: [25, -28, 58, '#ffd99a'] }

export const critters = ({ still, flock, family }) => [
  flock('pidgey', 11, 29, 4),
  still('teddiursa', 13.6, 7.6, { scale: .68, face: 6 }),
  still('teddiursa', 42, 20.6, { scale: .6, face: 6 }),
  still('treecko', 53.6, 30.6, { scale: .62, dy: -24, nap: false }),
  family('shroomish', [[26, 8], [30, 10], [27, 11]], [.6, .45], { speed: 5, gap: 16 }),
  family('teddiursa', [[44, 3.4], [48, 3], [46, 2.6]], [.66, .46, .46], { speed: 6, gap: 18 }),
  still('shuppet', 38.4, 12.6, { scale: .6, when: 'night', bob: 3 }),
  still('misdreavus', 8.4, 13.4, { scale: .6, when: 'night', bob: 3 }),
]

// ---- Light ----
// Where the sun comes through: [x, y, length, width], all on open needles or grass.
const SHAFTS = [[7, 8, 118, 30], [10, 11, 130, 26], [13, 14, 120, 32], [7, 17, 110, 26], [14, 20, 90, 24], [27, 9, 120, 34], [36, 10, 100, 26], [28, 21, 120, 32], [38, 19, 130, 36], [43, 14, 100, 26], [30, 27, 90, 24], [36, 36, 130, 34], [29, 39, 110, 30],
  [11, 31, 140, 40], [16, 29, 120, 30], [11, 38, 110, 30], [48, 30, 130, 34], [53, 34, 110, 30], [52, 23, 130, 36], [55, 39, 90, 26], [55, 8, 110, 30], [45, 3, 80, 26], [35, 33, 90, 26], [9, 41, 80, 26]]
function sun(E) {
  const { c, objects, minutes = 600, wet, view } = E, h = minutes / 60, up = clamp((h - 5.6) / 1.2) * clamp((18.9 - h) / 1.2) * clamp(1 - (wet || 0) * 5)
  if (up < .03) return
  // From the east in the morning, from the west in the evening; short and pale at noon.
  const lean = clamp((12.4 - h) / 6, -1, 1), low = Math.abs(lean), hue = low > .6 ? '255,206,120' : '255,236,170', much = up * (.15 + low * .13)
  let n = 0
  for (const [x, y, long, wide] of SHAFTS) {
    const u = U(x), v = V(y)
    if (!inside(E, u, v, 40) || n++ > 5) continue
    const breath = .85 + Math.sin(E.t * .35 + x * 2) * .15, l = long * (.55 + low * .45), dx = -lean * l * .8, dy = l * .55
    objects.push([-1.5, () => {
      const g = c.createLinearGradient(u, v - dy / 2, u + dx, v + dy / 2)
      if (!g) return
      g.addColorStop(0, `rgba(${hue},0)`); g.addColorStop(.25, `rgba(${hue},${much * breath})`); g.addColorStop(.75, `rgba(${hue},${much * breath * .8})`); g.addColorStop(1, `rgba(${hue},0)`)
      c.fillStyle = g
      for (const [k, w] of [[0, wide], [wide * .22, wide * .5]]) { c.beginPath(); c.moveTo(u + k, v - dy / 2); c.lineTo(u + k + w, v - dy / 2); c.lineTo(u + k + w + dx, v + dy / 2); c.lineTo(u + k + dx, v + dy / 2); c.closePath(); c.fill() }
    }])
  }
}
// Moonlight in pale stripes, and dust in the bars by day.
function dust(E) {
  const { art, t, view, objects, dark, wet } = E
  if (wet > .2) return
  const night = dark > .5, x0 = view.x, y0 = view.y
  objects.push([1e5, () => { for (let k = 0; k < (night ? 0 : 14); k++) { const x = x0 + (hash(k, 1) * view.w + t * (3 + k % 4) + 9 * Math.sin(t * .5 + k)) % view.w, y = y0 + (hash(k, 2) * view.h + t * (4 + k % 3)) % view.h; art.rect(x, y, 3, 1, k % 3 ? '#e8bd7299' : '#fff0c0aa') } }])
}
// Low mist between the trunks at dawn and by night: long flat veils that drift past at the height of the knees. The
// ground, the ways and every face stay clear, unlike the fog of the Misty Woods, which closes the view.
let veils = null
function veil() {
  return veils ||= [1, 2, 3].map(seed => {
    const c = document.createElement('canvas'); c.width = 160; c.height = 28
    const g = c.getContext('2d'), im = g.createImageData(160, 28)
    for (let y = 0; y < 28; y++) for (let x = 0; x < 160; x++) {
      // A row of low, flat clouds with a clear lower rim and a ragged top.
      const e = 1 - Math.abs((x - 79.5) / 80) ** 2.6, top = 15 - 6 * Math.sin(x / 11 + seed * 2) - 4 * Math.sin(x / 5.3 + seed * 5), f = clamp((y - top) / 9) * clamp((27 - y) / 8), o = (y * 160 + x) * 4
      im.data[o] = 238; im.data[o + 1] = 243; im.data[o + 2] = 246; im.data[o + 3] = 255 * Math.max(0, e) * f
    }
    g.putImageData(im, 0, 0)
    return c
  })
}
export const misty = (minutes, wet = 0) => { const h = minutes / 60; return Math.max(clamp((8.8 - h) / 1.6) * clamp((h - 3.4) / 1), h > 19.5 || h < 4.4 ? .7 : 0) * (wet > .2 ? .5 : 1) }
function mist(E) {
  const { c, t, view, objects, minutes = 600, wet } = E, much = misty(minutes, wet)
  if (much < .03) return
  // The veils belong to the ground: their places repeat every 900 by 560 pixels, so walking does not drag them along.
  const pics = veil()
  for (let k = 0; k < 18; k++) {
    const w = 240 + k % 4 * 50, h = 40 + k % 3 * 8, wrap = (v, from, size) => ((v - from) % size + size) % size + from
    const x = wrap(hash(k, 31) * 900 + t * (5 + k % 3 * 2), view.x - w, Math.max(900, view.w + w)), y = Math.round(wrap(k * 31 + hash(k, 32) * 24, view.y - 10, Math.max(560, view.h + 50)))
    if (x > view.x + view.w || y > view.y + view.h + 40) continue
    objects.push([y, () => { c.save(); c.globalAlpha = much * (.62 + .1 * Math.sin(t * .3 + k)); c.imageSmoothingEnabled = true; c.drawImage(pics[k % 3], x, y - h * .9, w, h); c.restore() }])
  }
}
// ---- Things without a place in the ground ----
function stones(E) {
  const { people, objects, art, t } = E
  for (const [n, x] of [20, 21].entries()) {
    const u = U(x), v = 17 * T + 13, on = people.some(([a, b]) => Math.abs(a - u) < 13 && Math.abs(b - v) < 15)
    if (!inside(E, u, v)) continue
    const o = E.o, was = o['s' + n]; o['s' + n] = on; if (on && !was) o['w' + n] = t
    const s = t - (o['w' + n] ?? -9)
    objects.push([-2.6, () => {
      art.oval(u, v + 4, 13 + Math.sin(t * 2 + n) * 1, 5, '#e9fbff44')
      E.sprite('mp_step', n % 2, u, v + (on ? 2 : 0))
      if (s < .8) for (let k = 0; k < 5; k++) { const q = s / .8; art.rect(u - 12 + k * 6 + (k - 2) * q * 4, v + 3 - Math.sin(q * Math.PI) * (7 + k % 2 * 4), 2, 2, '#e9fbff' + alpha(1 - q)) }
    }])
  }
}
function heap(E) {
  const [i, j] = HEAP, u = U(i), v = V(j), row = E.row('mp_rake'), n = Math.min(3, row?.n || 0), s = row?.ago ?? 99, { art, objects } = E
  if (!inside(E, u, v)) return
  const pull = s < .9 && !row.in ? Math.sin(s / .9 * Math.PI) : 0
  if (n) objects.push([v, () => E.sprite('mp_heap', n, u, v)])
  // Whoever has jumped in is up to the waist in it: the lower part of the heap once more, in front of them.
  if (row?.in) objects.push([v + 22, () => { const { c } = E; c.save(); c.beginPath(); c.moveTo(u - 40, v - 14); for (let k = 0; k <= 16; k++) c.lineTo(u - 40 + k * 5, v - 14 - hash(k, 7) * 4); c.lineTo(u + 40, v + 6); c.lineTo(u - 40, v + 6); c.closePath(); c.clip(); E.sprite('mp_heap', n, u, v); c.restore() }])
  objects.push([v + 1, () => E.sprite('mp_rake', 0, u + 34 - pull * 18, v + 1 + pull * 2)])
  if (s < 1.6) objects.push([v + 40, () => { for (let k = 0; k < (row.in ? 34 : 9); k++) { const q = clamp(s / (.8 + hash(k, 5) * .8)), far = row.in ? 74 : 34; art.rect(u + (hash(k, 1) - .5) * far * 2 * q, v - 8 - Math.sin(q * 2.7) * (row.in ? 44 : 12) * (.5 + hash(k, 2)) + q * 12, 4, 1, ['#e0b268', '#cf9a52', '#a8713c'][k % 3] + alpha((1 - q) * 3)) } }])
}
// The bed in the nursery that is watered: drops, dark earth, and one more ring of needles for every day of care.
function nursery(E) {
  const row = E.row('mp_water'), u = U(NURSERY[0]), v = V(NURSERY[1]), s = row?.ago ?? 99, { art, objects, t } = E
  if (!row || !inside(E, u, v)) return
  if (row.n) objects.push([-2, () => art.oval(u, v + 1, 34, 5, '#5a3d2a66')])
  objects.push([v + 1, () => {
    for (let k = 0; k < (row.care || 0); k++) { const a = k * 2.4, x = u + Math.cos(a) * 8, y = v - 15 - (k % 4) * 5; art.line(x, y, x + Math.cos(a) * 4, y - 3, '#cfe07e', 1); art.line(x, y, x + Math.cos(a) * 5, y - 1, '#b4cc66', 1) }
    if (s < 1.8) for (let k = 0; k < 16; k++) { const q = (s * 1.7 + hash(k, 1)) % 1; art.rect(u - 26 + hash(k, 2) * 52, v - 34 + q * 34, 1, 3, '#cdeefa' + alpha(clamp((1.8 - s) * 2))) }
  }])
}
// Every so often a cone lets go somewhere in the picture.
function falling(E) {
  const { art, t, view, objects, rows } = E, beat = Math.floor(t / 7), s = t - beat * 7, x = Math.floor((view.x + hash(beat, 1) * view.w) / T), y = Math.floor((view.y + (.3 + hash(beat, 2) * .6) * view.h) / T)
  if (rows[y]?.[x] !== '.' || s > 3) return
  const u = U(x), v = V(y) - 6, k = clamp(s / .6), hop = s > .6 && s < 1 ? Math.sin((s - .6) / .4 * Math.PI) * 7 : 0
  objects.push([v + (k < 1 ? 300 : 0), () => { const a = '#8a5a3a' + alpha((3 - s) * 2); art.oval(u, v + 2, 4 * k, 1.5 * k, '#1b2a2c44'); art.oval(u + (s > .6 ? Math.min(1, (s - .6) * 2.5) * 6 : 0), v - (1 - k * k) * 120 - hop, 2.6, 3, a) }])
}
// The clock of the school stopped at ten long ago. Since somebody counted to ten, it goes.
function clock(E) {
  const u = U(32), v = V(16) - 96, { art, objects, minutes = 600 } = E, h = minutes / 60
  if (!over(E) || !inside(E, u, v)) return
  objects.push([V(16) + .1, () => {
    art.oval(u, v, 9, 9, '#f0e6c8')
    for (let k = 0; k < 12; k++) art.rect(u + Math.sin(k * .5236) * 7.4 - .5, v - Math.cos(k * .5236) * 7.4 - .5, 1, 1, '#2b2033')
    art.line(u, v, u + Math.sin(h * .5236) * 4.4, v - Math.cos(h * .5236) * 4.4, '#2b2033', 1.6); art.line(u, v, u + Math.sin(h * 6.2832) * 7, v - Math.cos(h * 6.2832) * 7, '#2b2033', 1.1)
  }])
}
export function scene(E) { clock(E); sun(E); dust(E); mist(E); stones(E); heap(E); nursery(E); falling(E) }
