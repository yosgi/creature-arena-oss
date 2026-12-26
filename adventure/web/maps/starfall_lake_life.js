// What moves at Starfall Lake: windows that answer a knock, smoke over the hut, light in the panes.
import { clamp } from './pix.js'
import { bottles } from './starfall_lake_answers.js'

// The windows of the divided house, from the ground in the middle: [x, y, width, height], and who looks out.
const HALVES = { lake_halves_blue: [-28, -33, 14, 12, '#d9d2c8', '#5f8fb0'], lake_halves_red: [14, -31, 14, 12, '#8d8780', '#b96a56'] }
// After a knock whoever is at home comes to the window, looks left and right, and goes again.
function answer({ art, c, t, row }, u, v) {
  for (const [id, [x, y, w, h, hair, curtain]] of Object.entries(HALVES)) {
    const play = row(id), ago = (play?.ago ?? 99) - .5
    if (!play?.door || ago < 0 || ago > 4.4) continue // nobody is at home
    const up = clamp(Math.min(ago * 3, (4.2 - ago) * 3), 0, 1), a = u + x + w / 2, b = v + y + h + 9 - up * 11, look = Math.sin(t * 2.2) * 1.4
    c.save(); c.beginPath(); c.rect(u + x, v + y, w, h); c.clip()
    art.rect(u + x, v + y, w, h, '#ffe2a0'); art.oval(a, b - 3, 5.5, 6, hair); art.oval(a, b - 2, 4, 4.4, '#e9bf98'); art.rect(a - 4, b - 7, 8, 2, hair)
    if (t % 2.1 > .12) { art.rect(a - 3 + look, b - 3, 1.5, 2, '#3a2a30'); art.rect(a + 1.5 + look, b - 3, 1.5, 2, '#3a2a30') }
    art.rect(a - 3, b, 6, 1.5, hair); art.rect(u + x, v + y, 2, h, curtain); art.rect(u + x + w - 2, v + y, 2, h, curtain)
    c.restore()
  }
}
const panes = (E, u, v, list) => { if (E.dark > .05) for (const [x, y, w, h] of list) { E.c.save(); E.c.globalAlpha *= Math.min(1, E.dark); E.art.rect(u + x, v + y, w, h, '#ffd98a'); E.art.rect(u + x + (w >> 1), v + y, 1, h, '#8a6a4a'); E.c.restore() } }
function smoke({ art, t }, u, v) {
  for (let n = 0; n < 5; n++) { const k = (t * .16 + n / 5) % 1; art.oval(u + Math.sin(k * 5 + n) * 4 + k * 9, v - k * 34, 2 + k * 4, 2 + k * 3, `rgba(242,239,230,${(.42 * (1 - k)).toFixed(2)})`) }
}
// ---- Roads that are not open yet ----
// [gate as in zones.ROAD_ENDS, where it stands in pixels, picture, its variant]
export const ROPES = [
  [32, 3, 780, 138, 'sl_shut', 0], [32, 43, 780, 1008, 'sl_shut', 0],
  [61, 24, 1403, 573, 'sl_trestle', 2], [61, 24, 1403, 597, 'sl_trestle', 1], [61, 24, 1403, 621, 'sl_trestle', 0],
]
const inView = ({ view }, x, y, w = 60, h = 100) => x > view.x - w && x < view.x + view.w + w && y > view.y - 10 && y < view.y + view.h + h
function shut(E) {
  const closed = (x, y) => (E.shut || []).some(g => g.x === x && g.y === y), flat = (kind, n, u, v) => inView(E, u, v) && E.objects.push([-2.5, () => E.sprite(kind, n, u, v)])
  for (const [x, y, u, v, kind, n] of ROPES) {
    if (!closed(x, y) || !inView(E, u, v)) continue
    E.objects.push([v, () => E.sprite(kind, n, u, v)])
    // A lantern is a lamp like every other: it cuts through the night (world.js draws what stands in `shine`).
    if (kind === 'sl_shut' || n === 2) E.shine?.push({ x: u + .5, y: v - 28, r: 46, color: '#ffcf7a' })
  }
  // The bridge in the east: a piece without planks and the tools, or the new planks once it can be crossed.
  const mending = closed(61, 24)
  flat('sl_gap', mending ? 0 : 1, 1440, 624)
  if (mending && inView(E, 1476, 606)) E.objects.push([606, () => E.sprite('sl_tools', 0, 1476, 606)])
  if (closed(32, 43)) flat('sl_flood', 0, 780, 1066)
}
// ---- The ferry ----
// It lies in the water before the head of its landing stage, and rocks a little.
const FERRY = [396, 781]
function ferry(E) {
  const [x, y] = FERRY, { art, objects, t, dark } = E
  if (!inView(E, x, y, 80)) return
  const bob = Math.round(Math.sin(t * 1.1) * 1.4)
  objects.push([y, () => {
    for (let i = 0; i < 2; i++) { const k = (t * .35 + i / 2) % 1; art.oval(x, y + 2, 54 * (.9 + k * .2), 4 + k * 4, `rgba(226,248,250,${(.3 * (1 - k)).toFixed(2)})`) }
    art.oval(x, y + 3, 52, 5, '#0f3a5c66'); E.sprite('sl_ferry', 0, x, y + bob)
  }])
  if (dark > .2) E.shine?.push({ x: x - 38, y: y - 30 + bob, r: 40, color: '#ffcf7a', strength: Math.min(1, dark) })
}
// ---- The mat Auntie Sedge has not finished ----
// Flat on the grass; in the rain half of it is rolled up, and at night the moon lies on it.
const MAT = [5 * 24 + 4, 33 * 24 + 21]
function mat(E) {
  const [u, v] = MAT, rain = E.wet > .2
  if (!inView(E, u, v)) return
  E.objects.push([-2.5, () => {
    E.sprite('sl_mat', rain ? 1 : 0, u, v)
    if (rain || E.dark < .5) return
    const { c, t } = E
    c.save(); c.globalAlpha *= (E.dark - .5) * 1.1 + Math.sin(t * .7) * .04; c.fillStyle = '#e8f0ff'
    c.beginPath(); c.moveTo(u - 12, v - 24); c.lineTo(u + 36, v - 26); c.lineTo(u + 28, v - 9); c.lineTo(u - 10, v - 7); c.fill(); c.restore()
  }])
  if (!rain && E.dark > .5) E.shine?.push({ x: u + 10, y: v - 16, r: 34, color: '#cfdcff', strength: .5 })
}
// The old spring in the south: a ring of slate, and bubbles in it. Its water follows the lake.
const SPRING = [20 * 24 + 12, 35 * 24 + 9]
function spring({ art, objects, t, trip }) {
  const [u, v] = SPRING, dark = trip?.lake?.water === 'dark'
  objects.push([-2, () => {
    for (let n = 0; n < 11; n++) { const a = n / 11 * 6.283; art.oval(u + Math.cos(a) * 17, v + Math.sin(a) * 9, 5, 3.6, '#4f5a62'); art.oval(u + Math.cos(a) * 17 - .6, v + Math.sin(a) * 9 - 1, 4, 2.6, n % 3 ? '#98a2a8' : '#b3b3aa') }
    for (let n = 0; n < 4; n++) { const s = (t * .5 + n * .27) % 1; art.oval(u - 7 + n * 5, v + 1 - s * 3, .6 + s * 1.6, .5 + s * 1.2, dark ? '#8fa0b8' : '#e6fbff') }
  }])
}
// ---- The brook under its bridges ----
// [x, top, bottom] of the two small bridges. The surf that every shore has must not close the brook there: the shade
// of the bridge lies over it.
const BRIDGES = [[50 * 24, 7 * 24, 9 * 24], [41 * 24, 35 * 24, 37 * 24]]
function under(E) {
  for (const [x, top, low] of BRIDGES) if (inView(E, x + 24, low)) E.objects.push([-2.9, () => {
    for (const [y, step] of [[top, -1], [low, 1]]) for (let k = 0; k < 14; k++) {
      const edge = 6 + Math.round(Math.sin(k * .7 + x) * 1.2)
      E.c.globalAlpha = k < 11 ? 1 : .55 - (k - 11) * .2
      E.art.rect(x + edge, step < 0 ? y - 1 - k : y + k, 48 - edge * 2, 1, k < 5 ? '#1f5078' : k < 9 ? '#27638f' : '#2d72a3')
    }
    E.c.globalAlpha = 1
    for (let n = 0; n < 5; n++) { const q = (E.t * .5 + n * .21) % 1; E.art.rect(x + 10 + n * 6, low + q * 12, 2, 3, '#8fc4dd88') }
  }])
}
export const extras = E => { shut(E); spring(E); ferry(E); mat(E); under(E) }
// Painted ahead, before somebody comes near.
const cellOf = (x, y) => [(x - 12) / 24, (y - 21) / 24]
export const moving = [...ROPES.map(([, , u, v, kind, n]) => [kind, ...cellOf(u, v), n]), ...[0, 1].flatMap(n => [['sl_gap', 59, 25, n], ['sl_mat', 5, 33, n]]), ['sl_tools', 61, 24, 0], ['sl_flood', 32, 43, 0], ['sl_ferry', ...cellOf(...FERRY), 0]]
export const hutLive = (E, u, v) => { panes(E, u, v, [[27, -31, 11, 10]]); smoke(E, u, v - 116) }
export const live = {
  sl_bottles: bottles,
  sl_bath({ art, t }, u, v) {
    for (let n = 0; n < 7; n++) { const k = (t * .13 + n / 7) % 1; art.oval(u + 8 + n * 11 + Math.sin(k * 4 + n) * 5, v - 16 - k * 30, 5 + k * 6, 3 + k * 4, `rgba(246,250,250,${(.34 * Math.sin(k * Math.PI)).toFixed(2)})`) }
  },
  // The glass is clear by day; the flame in it is lit with the light of the lamp.
  sl_lamp({ art, t, dark }, u, v) {
    if (dark < .05) return
    const k = Math.min(1, dark)
    art.oval(u + 14, v - 38, 5, 5.5, `rgba(255,232,170,${(.92 * k).toFixed(2)})`); art.rect(u + 13, v - 42 - Math.sin(t * 7 + u), 2, 7, '#fffbe6'); art.glow(u + 14, v - 38, 17 + Math.sin(t * 5 + u), '#ffd98a55')
  },
  sl_halves(E, u, v) { panes(E, u, v, Object.values(HALVES)); answer(E, u, v) },
  sl_star(E, u, v) { panes(E, u, v, [[-24, -25, 9, 9]]) },
}
