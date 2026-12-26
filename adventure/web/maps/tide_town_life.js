// What moves in Tide Town: water, boats, smoke, washing, the lamp of the lighthouse, and the things
// to do (server/activities/tide_play.py says how far each has got). Everything follows from the
// time, so two cameras in one frame agree.
import { HOUSES, homePanes } from './tide_town_houses.js'
import { crank, haul } from '../gestures.js'

const T = 24, TAU = Math.PI * 2, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), hash = (n, k = 1) => { const s = Math.sin(n * 127.1 + k * 311.7) * 43758.5453; return s - Math.floor(s) }
const seen = ({ view: { x, y, w, h } }, u, v, m = 90) => u > x - m && u < x + w + m && v > y - m && v < y + h + m
const PLAYER = ['#e8b33c', '#4f9fd0']
const WINCH = [39 * T + 25, V(35) - 17, 5]   // the axle of its handle, and how far the handle goes round

function smoke({ art, t }, u, v, seed, k = 1) {
  for (let i = 0; i < 4; i++) { const q = (t * .16 + i / 4 + seed * .37) % 1; art.oval(u + Math.sin(q * 4 + seed) * 5 * q + q * 13, v - q * 34, 3 + q * 7 * k, 2.4 + q * 5 * k, `rgba(240,238,232,${.42 * (1 - q)})`) }
}
// Warm light behind the panes; now and then somebody walks past the window.
function lit({ art, c, t, dark }, u, v, panes, seed) {
  if (!(dark > .05)) return
  const old = c.globalAlpha
  c.globalAlpha = old * Math.min(1, dark * 1.3)
  panes.forEach(([x, y, w, h, round], n) => {
    if (hash(seed + n, 5) < .18) return   // not every room is used
    if (round) art.oval(u + x + w / 2, v + y + h / 2, w / 2 - 1, h / 2 - 1, '#ffd98a')
    else { art.rect(u + x, v + y, w, h, '#ffd98a'); art.rect(u + x, v + y, w, 2, '#ffbf62'); const p = (t * .07 + hash(seed, n)) % 1; if (p < .12) art.rect(u + x + 1 + p / .12 * (w - 6), v + y + 4, 4, h - 4, '#a8683c99'); art.rect(u + x + (w >> 1) - 1, v + y, 1, h, '#9a6a48'); art.rect(u + x, v + y + (h >> 1) - 1, w, 1, '#9a6a48') }
    art.glow(u + x + w / 2, v + y + h / 2, 17, '#ffc76a44')
  })
  c.globalAlpha = old
}
const HOUSE_LIVE = {
  tide_lab(E, u, v) { for (let i = 0; i < 3; i++) { const a = E.t * 3.1 + i * TAU / 3, x = u - 40 + Math.cos(a) * 8, y = v - 123 + Math.sin(a) * 2.4; E.art.line(u - 40, v - 123, x, y, '#5a6270', 1); E.art.oval(x, y, 2.2, 2, Math.sin(a) > 0 ? '#f4efe0' : '#c9c2b0') } },
  // Drops fall from the curl of the wave and foam runs along its crest; the portholes glow at night.
  gym_tide(E, u, v) {
    for (let i = 0; i < 5; i++) { const k = (E.t * .55 + i * .37) % 1; E.art.oval(u + 57 + i * 4 + k * 3, v - 80 + k * k * 74, 1.8 - k, 2.2 - k, '#eefaf6cc') }
    for (let i = 0; i < 3; i++) { const k = (E.t * .16 + i / 3) % 1, x = -70 + k * 74; E.art.rect(u + x, v - 72 - 7 * Math.sin((x + 78) / 15), 9, 1, '#eefaf6aa') }
    if (E.dark > .05) for (const x of [-45, 45]) E.art.glow(u + x, v - 44, 22, '#8fe0ee66')
  },
  tide_photo(E, u, v) { smoke(E, u + 43, v - 110, 2, .7); const k = (E.t + 3) % 17; if (k < .22) { E.art.glow(u + 18, v - 53, 34, '#ffffffcc'); E.art.rect(u + 15, v - 56, 7, 6, '#ffffff') } },
  tide_tackle(E, u, v) { smoke(E, u - 37, v - 108, 5, .8); const s = Math.sin(E.t * 1.7) * 1.5; E.art.rect(u - 65 + s, v - 29, 1, 3, '#6d7480') },
  tide_boat(E, u, v) { smoke(E, u + 46, v - 114, 8, .8) },
  tide_bakery(E, u, v) { smoke(E, u - 55, v - 123, 1, 1.5); smoke(E, u - 55, v - 123, 1.5, 1.2); E.art.glow(u - 56, v - 10, 13 + Math.sin(E.t * 7) * 2, '#ff9a4a66') },
}
export const houses = Object.fromEntries(Object.entries(HOUSES).map(([kind, h], n) => [kind, {
  paint: [...h.size, h.paint], plate: h.plate || null, ...(kind === 'tide_light' && { lens: [0, -166] }),
  lamps: h.lamps || (kind === 'tide_light' ? [[-20, -26, 40, '#ffd98a']] : h.panes.slice(0, 3).map(([x, y, w, q]) => [x + w / 2, y + q / 2, 34, '#ffc870'])),
  live(E, u, v) { lit(E, u, v, h.panes, n * 7); HOUSE_LIVE[kind]?.(E, u, v) },
}]))
const CHIMNEY = [[29, -128], [-29, -132], [32, -116], [-31, -108], [28, -108]]

// ---- The see-saw: with one rider it lies on their side, with two it goes up and down ----
const tilt = (t, rest) => {
  const on = (rest || []).filter(r => r && r[5] === 'tide_saw'), mid = 36 * T + 12
  return on.length > 1 ? Math.sin(t * 2.6) * .24 : on.length ? (on[0][0] < mid ? -.24 : .24) : .24
}
export const poses = { seesaw: (p, t) => { const a = tilt(t, p.rest); return [0, (p.x < 36 * T + 12 ? -1 : 1) * Math.sin(a) * 32] }, peek: () => [0, 0] }

const CLOTH = [['#f4ead6', '#e8a35c', '#7fb0c8'], ['#e58fa8', '#f4ead6', '#8fbf9a'], ['#b79cf0', '#f2d06a', '#f4ead6']]
// The washing over the rail of the balcony: taken in for the night and in the rain, like that on the lines.
const RAIL = [[-36, 13, 15, '#e8a35c', '#c47f3c'], [6, 10, 12, '#7fb0c8', '#5a8aa4'], [18, 14, 17, '#f1e2c2', '#cdbb95']]
function rail({ art, t }, u, v) {
  for (const [x, w, h, color, fold] of RAIL) {
    for (let i = 0; i < w; i++) art.rect(u + x + i, v - 63, 1, h + Math.sin(t * 2.1 - i * .5 + x) * .8, i % 5 === 4 ? fold : color)
    art.rect(u + x, v - 63, w, 1, '#fff4dc')
  }
}
export const live = {
  tide_home(E, u, v, o, k) { if (k === 1 && !(E.dark > .6 || E.wet > .15)) rail(E, u, v); lit(E, u, v, homePanes[k], k * 11 + 40); glance(E, u, v, k); const [x, y] = CHIMNEY[k]; if (k !== 0) smoke(E, u + x, v + y, k + 7, .8) },
  tt_lamp({ art, t, dark }, u, v) { if (dark > .1) { art.rect(u + 8, v - 41, 5, 7, '#fff2b8'); art.glow(u + 10, v - 37, 17 + Math.sin(t * 3 + u) * 1.5, '#ffd58a77') } },
  tt_line({ art, t, dark, wet }, u, v, o, k) {
    art.line(u, v - 38, u + 24, v - 35, '#e9e0cc', 1); art.line(u + 24, v - 35, u + 48, v - 38, '#e9e0cc', 1)
    // At night and in the rain the washing is in the basket, under a cloth; the pegs stay on the line.
    if (dark > .6 || wet > .15) {
      for (let n = 0; n < 6; n++) art.rect(u + 6 + n * 7, v - 38 + (n % 5 ? 2 : 1), 2, 4, '#b07a48')
      art.oval(u + 22, v - 7, 9, 4, '#6f9fb0'); art.oval(u + 20, v - 9, 6, 2.6, '#a9d0dc'); art.line(u + 13, v - 5, u + 31, v - 5, '#4a7484', 1)
      return
    }
    CLOTH[k % 3].forEach((color, n) => { const x = u + 5 + n * 14, w = 11, h = 13 + n * 3 % 5; for (let i = 0; i < w; i++) { const s = Math.sin(t * 2.4 - i * .5 + n) * 1.6; art.rect(x + i, v - 36, 1, h + s, color); if (Math.sin(t * 2.4 - i * .5 + n) < -.3) art.rect(x + i, v - 34, 1, h + s - 2, '#5a4a6022') } art.rect(x + 1, v - 38, 2, 4, '#b07a48'); art.rect(x + w - 3, v - 38, 2, 4, '#b07a48') })
  },
  tt_crane({ art, t }, u, v) {
    const a = Math.sin(t * .8) * .07, low = 52 + Math.sin(t * .21) * 10, x = u - 45 + Math.sin(a) * low, y = v - 95 + low
    art.line(u - 45, v - 94, x, y, '#4a4450', 1); art.rect(x - 9, y, 18, 12, '#8a5a34'); art.rect(x - 8, y + 1, 16, 4, '#c99a62'); art.rect(x - 8, y + 6, 16, 4, '#b98852'); art.line(x - 8, y, x, y - 6, '#d9c49a', 1); art.line(x + 8, y, x, y - 6, '#d9c49a', 1)
  },
  // Its partner hops onto the plate, small enough to leave the dial free.
  tt_scale(E, u, v) {
    const { art, row, t } = E
    const q = row('tide_scale'), wild = E.wild, ago = q?.ago ?? 99, to = ago < 6 ? [.05, 2.2, TAU * 1.02][q.n || 0] : 0, k = Math.min(1, ago * 1.4), a = -2.4 + to * k + (ago < 3 ? Math.sin(ago * 14) * .3 * Math.max(0, 1 - ago / 2.4) : 0)
    art.line(u, v - 49, u + Math.sin(a) * 8, v - 49 - Math.cos(a) * 8, '#c9402f', 2); art.oval(u, v - 49, 2, 2, '#4a3444')
    if (q?.on) { const hop = ago < .5 ? Math.sin(ago / .5 * Math.PI) * 16 : ago > 4.6 ? (ago - 4.6) * 8 : 0, sink = [0, 1, 2][q.n || 0]; wild(q.on[1], u, v - 5 - hop + sink, 0, 'Idle', [.6, .55, .5][q.n || 0], t) }
  },
  tt_bell({ art, c, t, row, dark }, u, v) {
    const ago = row('tide_bell')?.ago ?? 99, a = ago < 5 ? Math.sin(ago * 7) * .5 * Math.exp(-ago * .7) : Math.sin(t * .9) * .02
    c.save(); c.translate(u + 1, v - 54); c.rotate(a)
    art.rect(-6, 3, 12, 11, '#c98f2e'); art.rect(-6, 3, 4, 11, '#f0c65a'); art.rect(-3, 0, 6, 4, '#a8742a'); art.rect(-9, 13, 18, 4, '#e0ac42'); art.rect(-9, 16, 18, 1, '#8a5c22'); art.oval(0, 19, 2, 2, '#6b4a30'); art.line(0, 20, 0, 33, '#d9c49a', 1)
    c.restore()
    if (ago < 2) for (let i = 0; i < 2; i++) { const r = ago * 26 + i * 12; art.oval(u + 1, v - 44, r, r * .6, `rgba(255,236,170,${.2 * (1 - ago / 2)})`) }
  },
  tt_saw({ art, t, rest }, u, v) {
    const a = tilt(t, rest), x = Math.cos(a) * 40, y = Math.sin(a) * 40
    for (let j = 0; j < 5; j++) art.line(u + 24 - x, v - 15 - y + j, u + 24 + x, v - 15 + y + j, j === 0 ? '#e0b87e' : j === 4 ? '#6b4630' : '#b07a48', 1.5)
    for (const s of [-1, 1]) art.rect(u + 23 + s * 24, v - 22 + s * y * .6, 2, 7, '#7d5238')
  },
  // A lamp at each end of the railings, a flag on the ferry's mast.
  tt_mast({ art, t, dark }, u, v) { for (let i = 0; i < 14; i++) art.rect(u + 3 + i, v - 76 + Math.sin(t * 4 - i * .5) * i * .16, 1, 8, i < 5 ? '#f1e2c2' : '#3f86bd'); if (dark > .1) { art.glow(u - 13, v - 56, 16, '#ff7a6a88'); art.glow(u + 13, v - 56, 16, '#7affa888') } },
  tt_shelter({ art, t, dark }, u, v) { if (dark > .1) { art.glow(u + 12, v - 26, 30, '#ffdf9a66'); art.rect(u - 9, v - 35, 42, 1, '#ffe9a8') } const a = t * .05; art.line(u + 22, v - 27, u + 22 + Math.sin(a) * 4, v - 27 - Math.cos(a) * 4, '#2a2030', 1) },
  tt_caught({ art, t, wet }, u, v) { // the tail of the kite in the wind, and drops from the shoe
    for (let i = 0; i < 9; i++) art.rect(u - 17 - i * 1.6 + Math.sin(t * 3 - i * .7) * i * .22, v - 41 + i * 2 + Math.sin(t * 2.2 - i * .5), 2, 2, i % 3 === 2 ? '#fff6e0' : '#c9402f')
    if (wet > .15) { const k = t * .8 % 1; art.rect(u + 19, v - 15 + k * k * 15, 1, 2, '#bfe6f2') }
  },
  tt_tail({ art, t }, u, v) { // it sways, rests, and sways again
    const sway = Math.sin(t * 1.7) * Math.max(0, Math.sin(t * .45)), at = k => [u - 3 + Math.sin(k * 1.5 + sway * .5) * (4 + sway * 7) * k, v - 11 - k * 17]
    for (const [grow, color] of [[1, '#2a2030'], [0, '#ef9db4']]) for (let n = 0; n <= 8; n++) { const [x, y] = at(n / 8); art.oval(x, y, 4.6 - n * .22 + grow, 3.4 + grow, n > 6 && !grow ? '#fff4ec' : color) }
    for (let n = 1; n < 6; n++) { const [x, y] = at(n / 8); art.oval(x - 1.6, y - .6, 1.3, 1.6, '#ffc4d2') }
  },
  tt_grill({ art, dark }, u, v) { if (dark > .1) art.glow(u + 12, v - 36, 22, '#ffcf8a55') },
  // The fresh boards of the boat on the trestles, wet and shining where the brush just was.
  tt_slip(E, u, v) {
    const q = E.row('tide_paint'), n = q?.n ?? 6560
    // The coat before stays until the new one is baked, so the boat never blinks.
    if (n === 6560) coat = n
    else if (E.sprite('tt_slip', n, u, v)) coat = n
    else if (coat !== 6560) E.sprite('tt_slip', coat, u, v)
    if (q?.ago < 2.4) { const done = [...Array(8)].filter((_, k) => Math.floor(n / 3 ** k) % 3 < 2).length, x = u - 29 + (done - 1) * 7.2; E.art.glow(x + 4, v - 27, 12 * (1 - q.ago / 2.4) + 4, '#ffffff66'); for (let i = 0; i < 3; i++) E.art.rect(x + i * 3, v - 24 + Math.min(20, q.ago * 24 + i * 3), 2, 3, PLAYER[Math.floor(n / 3 ** (done - 1)) % 3] || '#fff') }
  },
  tt_winch({ art, row, t }) { const [u, v, r] = WINCH, a = turned(row('tide_pot'), t), x = u + Math.cos(a) * r, y = v + Math.sin(a) * r; art.line(u, v, x, y, '#2a2030', 4); art.line(u, v, x, y, '#aeb6c2', 2); art.rect(x - 2, y - 3, 5, 6, '#2a2030'); art.rect(x - 1, y - 2, 3, 4, '#b9854f') },
}

let coat = 6560

// ---- On the water ----
// [variant, x, y of the water line, phase]
export const BOATS = [[0, 1286, 972, 0], [1, 704, 948, 2]]
const FLEET = [318, 948], FERRY = [970, 962]   // the boat painted yesterday lies off the beach it was painted on
// All that is drawn with E.sprite, for the painting ahead; the sail far out where it turns.
const cellOf = (x, y) => [(x - 12) / T, (y - 21) / T]
export const moving = [
  ...BOATS.map(([v, x, y]) => ['tt_boat', ...cellOf(x, y), v]), ['tt_boat', ...cellOf(180, 1096), 2], ['tt_ferry', ...cellOf(...FERRY), 0],
  ['tt_shut', 5, 24, 0], ['tt_shut', 58, 23, 1], ['tt_shut', 20, 13, 2], ['tt_shut', 3, 23, 3], ['tt_shut', 60, 22, 3], ['tt_shut', 32, 6, 4],
]
function ripple(art, u, v, w, t) { for (let i = 0; i < 2; i++) { const k = (t * .35 + i / 2) % 1; art.oval(u, v + 2, w * (.8 + k * .3), 3 + k * 4, `rgba(226,248,250,${.34 * (1 - k)})`) } }
function boat(E, kind, v, x, y, phase, w) {
  if (!seen(E, x, y, 130)) return
  const { art, objects, t, dark, row } = E, bob = Math.sin(t * 1.15 + phase) * 1.6, ago = row('tide_bell')?.ago ?? 99
  objects.push([y, () => {
    ripple(art, x, y, w, t + phase); art.oval(x, y + 2, w * .96, 5, '#0f4a5c55')
    E.sprite(kind, v, x, Math.round(y + bob))
    if (kind === 'tt_boat') { const on = ago > .6 && ago < 3 && Math.floor(ago * 4) % 2; if (dark > .2 || on) art.glow(x + (v ? 0 : -8), y - (v ? 18 : 62) + bob, on ? 30 : 16, '#ffe08aaa') }
  }])
}
function sea(E) {
  const { art, c, t, dark, objects, row } = E
  for (const [v, x, y, p] of BOATS) boat(E, 'tt_boat', v, x, y, p, v ? 28 : 52)
  boat(E, 'tt_ferry', 0, ...FERRY, 3, 54)
  if (seen(E, ...FERRY)) objects.push([FERRY[1] + .1, () => smoke(E, FERRY[0] + 9, FERRY[1] - 74, 9, .8)])
  const fleet = row('tide_paint')?.fleet
  if (fleet !== undefined) boat(E, 'tt_painted', fleet, ...FLEET, 1, 29)
  // A sail goes to and fro far out.
  const k = (t / 210) % 2, out = k < 1, x = out ? 180 + k * 1150 : 1330 - (k - 1) * 1150, y = 1096 + Math.sin(t * .2) * 5
  if (seen(E, x, y, 100)) objects.push([y, () => { ripple(art, x, y, 32, t); c.save(); c.translate(Math.round(x), Math.round(y + Math.sin(t * 1.3) * 1.5)); if (out) c.scale(-1, 1); E.sprite('tt_boat', 2, 0, 0); c.restore(); if (dark > .2) art.glow(x, y - 30, 20, '#ffe08a88') }])
  for (const [u, v, n] of [[676, 1000, 0], [1150, 1010, 1]]) if (seen(E, u, v)) objects.push([v, () => {
    const b = Math.sin(t * 1.4 + n * 2) * 2, a = Math.sin(t * 1.1 + n) * .12
    ripple(art, u, v, 9, t + n); c.save(); c.translate(u, v + b); c.rotate(a); art.rect(-6, -9, 12, 10, n ? '#4f9a78' : '#d2483f'); art.rect(-6, -6, 12, 3, '#f1e2c2'); art.rect(-2, -20, 4, 11, '#6d7480'); art.oval(0, -22, 3, 3, dark > .2 && (t + n) % 2.4 < .5 ? '#fff6c0' : '#c9a23c'); c.restore()
    if (dark > .2 && (t + n) % 2.4 < .5) art.glow(u, v - 22, 22, '#ffe08aaa')
  }])
  // A Magikarp jumps now and then.
  const j = t % 11, m = Math.floor(t / 11), u = 620 + hash(m, 3) * 700, w = 1040 + hash(m, 7) * 60
  if (j < 1.3 && seen(E, u, w)) objects.push([w, () => { const q = j / 1.3; if (q > .1 && q < .9) E.wild('magikarp', u + q * 40, w - Math.sin(q * Math.PI) * 34, 6, 'Idle', .55, t); for (const [s, at] of [[0, .05], [40, .88]]) { const r = clamp((q - at) * 5, 0, 1); if (r > 0 && r < 1) art.oval(u + s, w + 3, 5 + r * 12, 2 + r * 4, `rgba(235,252,255,${.6 * (1 - r)})`) } }])
}
// ---- The channel: glints run down it, it falls over two walls, paper boats race on it ----
const LEFT = 53 * T + 6
function channel(E) {
  const { art, objects, t, row } = E
  if (!seen(E, 1284, 560, 260) && !seen(E, 1284, 780, 120)) return
  objects.push([-2.8, () => {
    for (let n = 0; n < 16; n++) { const q = (t * .11 + hash(n, 2)) % 1, y = 412 + q * 328, bridge = y > 548 && y < 602 || y > 692; if (!bridge) art.rect(LEFT + 1 + hash(n, 4) * 9, y, 1 + n % 2, 5, '#d8f6f8aa') }
    for (const [top, h] of [[390, 18], [750, 30]]) { for (let i = 0; i < 12; i += 2) { const q = (t * 1.7 + hash(i, top)) % 1; art.rect(LEFT + i, top + q * (h - 6), 2, 6, '#f2fdffcc') } for (let i = 0; i < 4; i++) { const q = (t * 1.3 + i / 4) % 1; art.oval(LEFT + 6 + (i - 1.5) * 4, top + h + 1 - Math.sin(q * 3.1) * 4, 2.5 * (1 - q) + 1, 2, '#f2fdffbb') } }
    for (let i = 0; i < 2; i++) { const q = (t * .5 + i / 2) % 1; art.oval(LEFT + 6, 788, 8 + q * 20, 3 + q * 7, `rgba(235,252,255,${.45 * (1 - q)})`) }
  }])
  for (const [who, ago, time] of row('tide_float')?.boats || []) {
    const k = clamp(ago / time, 0, 1.2), y = 20.6 * T + (k + .05 * Math.sin(k * 11 + who * 2.5) * (1 - k)) * 254, fall = Math.max(0, y - 748), bridge = y > 550 && y < 604 || y > 694 && y < 744
    if (bridge) continue
    const x = LEFT + 6 + Math.sin(ago * 3 + who * 2) * 2.2 + (who ? 2 : -2), lift = Math.sin(ago * 6 + who) * .8
    objects.push([y, () => { art.oval(x, y + 1, 6, 2, '#0f4a5c44'); for (let i = 0; i < 4; i++) art.rect(x - 6 + i, y - 4 + i + lift, 12 - i * 2, 1, i ? '#fffaf0' : '#d9d2c4'); for (let i = 0; i < 6; i++) art.rect(x - i * .6, y - 10 + i + lift, 1 + i * 1.2, 1, i < 3 ? PLAYER[who] : '#ffffff'); if (fall > 0 && fall < 30) art.oval(x, y + 2, 6, 3, '#f2fdff99') }])
  }
}
// Boats that have arrived bob below the fall, the winner's with a flag; whoever sent one sees the result
// over the head too, wherever the camera is.
function paper(art, x, y, who, s = 1) { for (let i = 0; i < 4; i++) art.rect(x - (6 - i) * s, y - (4 - i) * s, (12 - i * 2) * s, s, i ? '#fffaf0' : '#d9d2c4'); for (let i = 0; i < 6; i++) art.rect(x - i * .6 * s, y - (10 - i) * s, (1 + i * 1.2) * s, s, i < 3 ? PLAYER[who] : '#ffffff') }
function arrived(E) {
  const { art, objects, t, row, trainers } = E
  for (const [who, ago, place] of row('tide_float')?.home || []) {
    const x = LEFT + 6 + (who ? 16 : -14) * Math.min(1, ago), y = 806 + Math.min(1, ago) * 14 + Math.sin(t * 2 + who) * 1.2, old = Math.max(0, 1 - Math.max(0, ago - 6)), me = trainers?.[who], won = place === 1 || place === 'tie'
    objects.push([y, () => { ripple(art, x, y, 7, t + who); paper(art, x, y, who); if (won) { art.rect(x + 1, y - 22, 1, 12, '#7d5238'); art.rect(x + 2, y - 22, 8, 5, '#f2c33c') } if (won && ago < 1.5) for (let i = 0; i < 8; i++) art.rect(x + Math.cos(i) * ago * 22, y - 14 - Math.sin(ago * 2) * 16 + i % 3 * 5, 2, 2, ['#f2c33c', '#e58fa8', '#8fc7d8'][i % 3]) }])
    if (me && ago < 5) objects.push([8e5 + who, () => {
      const u = me[0], v = me[1] - 62 - Math.min(1, ago * 4) * 6
      art.oval(u, v, 17, 13, '#2a2030'); art.oval(u, v, 16, 12, '#8fd0e0'); art.rect(u - 13, v + 6, 26, 2, '#4f9ab8'); paper(art, Math.round(u), Math.round(v) + 6, who, 1.4)
      if (won) for (const s of [-1, 1]) for (let i = 0; i < 4; i++) art.oval(u + s * (12 - i * 1.4), v + 6 - i * 4, 2, 1.5, '#e0a92e')
      else if (place === 2) for (let i = 0; i < 2; i++) art.oval(u + 10, v - 2 - i * 5, 1.5, 2, '#8fc7d8')
    }])
  }
}
// ---- Kites ----
function kites({ art, c, objects, t, row, trainers, o }) {
  for (const [who, ago] of row('tide_kite')?.kites || []) {
    const me = trainers?.[who]
    if (!me) continue
    const q = o['kite' + who] ||= { x: me[0], y: me[1], h: 0, t, run: 0 }, dt = clamp(t - q.t, 0, .1), going = Math.hypot(me[0] - q.x, me[1] - q.y) / Math.max(.01, dt)
    if (dt) { q.run += (clamp(going / 90, 0, 1) - q.run) * Math.min(1, dt * 2); q.h += (58 + q.run * 44 - q.h) * Math.min(1, dt * 1.6); q.x = me[0]; q.y = me[1]; q.t = t }
    if (ago < .3) q.h = Math.min(q.h, 20)
    const hx = me[0] + (who ? 7 : -7), hy = me[1] - 13, x = me[0] + (who ? 34 : -34) + Math.sin(t * .9 + who * 2) * 14, y = me[1] - 26 - q.h + Math.sin(t * 1.7 + who) * 6, a = Math.sin(t * 1.3 + who) * .22 + (who ? .2 : -.2), col = [['#e8b33c', '#fff3d0'], ['#4f9fd0', '#eaf6ff']][who]
    objects.push([7e5 + who, () => {
      art.oval(me[0] + (who ? 34 : -34), me[1] + 5, 7, 2.4, '#1b2a2c33')
      for (let i = 0; i < 8; i++) { const k = i / 8, m = (i + 1) / 8, sag = s => Math.sin(s * Math.PI) * 7; art.line(hx + (x - hx) * k, hy + (y - hy) * k + sag(k), hx + (x - hx) * m, hy + (y - hy) * m + sag(m), '#ffffffcc', .8) }
      c.save(); c.translate(x, y); c.rotate(a)
      for (const [pts, f] of [[[[0, -13], [9, -2], [0, -2]], 1], [[[0, -13], [0, -2], [-9, -2]], 0], [[[-9, -2], [0, -2], [0, 13]], 1], [[[9, -2], [0, 13], [0, -2]], 0]]) { c.fillStyle = col[f]; c.beginPath(); pts.forEach(([m, n]) => c.lineTo(m, n)); c.fill() }
      c.strokeStyle = '#4a3444'; c.lineWidth = 1; c.beginPath(); [[0, -13], [9, -2], [0, 13], [-9, -2], [0, -13]].forEach(([m, n]) => c.lineTo(m, n)); c.stroke(); c.restore()
      for (let i = 0; i < 6; i++) { const s = Math.sin(t * 5 - i * .9 + who) * (1.5 + i * .7); art.rect(x + s - 2, y + 14 + i * 5, 4, 2, col[i % 2]); art.rect(x + s, y + 11 + i * 5, 1, 4, '#ffffffaa') }
      art.rect(hx - 2, hy - 2, 5, 5, '#8a5a34')
    }])
  }
}
// After a knock somebody comes to a window: light, a head, a look down, and the curtain falls again.
const HOMES = ['tide_home_stairs', 'tide_home_balcony', 'tide_home_attic', 'tide_home_pink', 'tide_home_farm']
const HAIR = ['#5b4334', '#d9d2c8', '#3f4a66', '#c9843c', '#6b6a70']
function glance({ art, c, t, row }, u, v, k) {
  const q = row(HOMES[k]), ago = (q?.ago ?? 99) - .5, panes = homePanes[k]
  if (ago < 0 || ago > 4.4) return
  const [x, y, w, h] = panes[(q.n || 0) % panes.length], up = clamp(Math.min(ago * 3, (4.2 - ago) * 3), 0, 1), a = u + x + w / 2, b = v + y + h, look = Math.sin(t * 2.2) * 1.4
  c.save(); c.beginPath(); c.rect(u + x, v + y, w, h); c.clip()
  art.rect(u + x, v + y, w, h, '#ffe2a0'); const n = b + 9 - up * 11
  art.oval(a, n - 3, 5.5, 6, HAIR[(k + (q.n || 0)) % HAIR.length]); art.oval(a, n - 2, 4, 4.4, '#f1c9a2'); art.rect(a - 4, n - 7, 8, 3, HAIR[(k + (q.n || 0)) % HAIR.length]); if (t % 2.1 > .12) { art.rect(a - 3 + look, n - 2, 1.4, 2, '#2a2030'); art.rect(a + 1.4 + look, n - 2, 1.4, 2, '#2a2030') } art.oval(a, n + 7, 6, 5, PLAYER[k % 2])
  for (const s of [0, 1]) art.rect(s ? u + x + w - 3 : u + x, v + y, 3, h, '#d98a7a')
  c.restore(); art.glow(a, v + y + h / 2, 15, '#ffd98a55')
}
// ---- What people do with their hands while they work, see `tools` in index.js ----
// The hands of the gesture g, in the world.
const at = (p, g) => ({ ...g, hands: g.hands.map(h => h && [p.x + h[0], p.y + h[1]]) })
// Few arms (brief of 2026-12-25): a small hop, the thing itself, and the noise it makes.
const pull = (art, c, p, t) => {
  const b = Math.abs(Math.sin(t * 5)) * 5, x = 58 * T + 13
  return { lift: Math.abs(Math.cos(t * 5)) * 3, under() { art.line(x, V(9) - 30, x, p.y - 9 + b, '#d9c49a', 1.5) } }
}
const knocking = (art, c, p, t) => { const k = t * 5 % 1; return { over() { for (const [a, b] of [[-15, -30], [-18, -24], [15, -30], [18, -24]]) if (k < .5) art.line(p.x + a * .8, p.y + b, p.x + a * (1 + k * .4), p.y + b - 2, '#fff7d8', 1.5) } } }
export const tools = {
  tide_bell: pull,
  tide_paint(art, c, p, t) {
    const x = p.x + (p.n ? -11 : 11), y = p.y - 33 + Math.sin(t * 9) * 4
    return { under() { art.rect(x - 1.5, y, 3, 9, '#7d5238'); art.rect(x - 3, y - 5, 7, 6, '#2a2030'); art.rect(x - 2, y - 4, 5, 5, PLAYER[p.n]) } }
  },
  // One turns the handle, the other hauls at the drum behind it.
  tide_pot: (art, c, p, t) => at(p, p.n ? haul(t * 7) : crank(2, WINCH[0] - p.x, WINCH[1] - p.y, t * 7, WINCH[2])),
  tide_skip: (art, c, p) => ({ lift: p.age < .4 ? Math.sin(p.age / .4 * Math.PI) * 5 : 0 }),
  tide_float: (art, c, p) => ({ low: 'crouch', over() { if (p.age < .5) paper(art, p.x + 10 + 6 * p.age, p.y - 8 + p.age * 12, p.n) } }),
  ...Object.fromEntries(HOMES.map(id => [id, knocking])),
}
// ---- Roads that are not open yet: a fence of odd posts, a lantern, and what lies about ----
const TRAIL = [492, 330] // the trestles across the forest path
const NORTH = [780, 138] // and across the road to the meadow
function shut(E) {
  for (const g of E.shut || []) {
    if (g.x === 19 && g.y === 13 && seen(E, TRAIL[0], TRAIL[1])) {
      E.objects.push([TRAIL[1], () => E.sprite('tt_shut', 2, ...TRAIL)])
      E.objects.push([TRAIL[1] + 1, () => { if (E.dark > .1) E.art.glow(TRAIL[0] + 1, TRAIL[1] - 36, 20 + Math.sin(E.t * 3) * 2, '#ffcf7a99') }])
    }
    if (g.x === 32 && g.y === 5 && seen(E, ...NORTH)) {
      E.objects.push([NORTH[1], () => E.sprite('tt_shut', 4, ...NORTH)])
      for (const x of [NORTH[0] - 58, NORTH[0] + 56]) E.objects.push([NORTH[1] - 6, () => E.sprite('tt_shut', 3, x, NORTH[1] - 6)])
      E.objects.push([NORTH[1] + 1, () => { if (E.dark > .1) E.art.glow(NORTH[0] + 16, NORTH[1] - 38, 20 + Math.sin(E.t * 3) * 2, '#ffcf7a99') }])
    }
    const west = g.x === 4 && g.y === 24, side = west ? 5 : 58, low = west ? 0 : -30
    if (!west && !(g.x === 59 && g.y === 24) || !seen(E, U(side), V(24))) continue
    const { art, objects, t, dark } = E
    E.objects.push([V(25) - 14 + low, () => E.sprite('tt_shut', west ? 0 : 1, U(side), V(24) + low)])
    // Beside it the way round is closed as well, on both sides of the road.
    for (const [x, y] of west ? [[42, V(23)], [80, V(23) + 1], [U(5) + 1, V(26) - 4]] : [[U(60) + 4, V(21)], [U(59) + 14, V(25) - 4]]) objects.push([y, () => E.sprite('tt_shut', 3, x, y)])
    objects.push([V(25) - 13 + low, () => { if (dark > .1) art.glow(U(side) + (west ? 11 : -11), V(24) - 42 + low, 20 + Math.sin(t * 3) * 2, '#ffcf7a99') }])
  }
}
// ---- The crab pot on its rope ----
// It comes up over the edge to the left of the winch and is set down on the stones beside whoever turns.
const turned = (q, t) => (q?.ago < 1.4 && q.got === undefined ? t * 7 : (q?.n || 0) * 1.1)
function pot({ art, objects, t, row, wild }) {
  const q = row('tide_pot'), n = q?.n || 0, got = q?.got, x = 38 * T + 10, edge = 36 * T - 6, land = got === undefined ? 0 : clamp(Math.min(q.ago * 3, (5 - q.ago) * 3), 0, 1)
  const y = (edge + 36 - n * 6.5 + Math.sin(t * 1.2)) * (1 - land) + (edge - 3) * land - Math.sin(land * Math.PI) * 12
  objects.push([edge + 30, () => {
    art.rect(x - 2, edge - 30, 3, 26, '#7d5238'); art.line(x - 1, edge - 29, x + 8, edge - 27, '#7d5238', 3); art.line(x + 21, edge - 12, x + 7, edge - 26, '#d9c49a', 1.5); art.line(x + 7, edge - 26, x, y - 10, '#d9c49a', 1.5)
    if (n < 3) { const k = (t * .4) % 1; art.oval(x, edge + 24, 4 + k * 9, 1.5 + k * 3, `rgba(235,252,255,${.5 * (1 - k)})`) }
    if (n < 2) return art.oval(x, y - 6, 8, 5, '#2f6f8055')
    art.rect(x - 9, y - 11, 18, 12, '#7a5a3a'); for (let i = 0; i < 4; i++) { art.rect(x - 8 + i * 4.4, y - 10, 1, 10, '#d9c49a'); art.rect(x - 8, y - 9 + i * 3, 16, 1, '#d9c49a') }
    for (let i = 0; i < 3; i++) art.rect(x - 6 + i * 6, y + 2 + (t * 16 + i * 5) % 12, 1, 3, '#d8f6f8aa')
    if (got === 0) { wild('krabby', x - 5, y - 9, 0, 'Idle', .42, t); wild('krabby', x + 7, y - 10, 0, 'Idle', .42, t + 1) }
    if (got === 1) { art.rect(x - 3, y - 20, 6, 9, '#6b4630'); art.rect(x - 3, y - 13, 11, 4, '#6b4630'); wild('krabby', x, y - 18, 0, 'Idle', .3, t) }
    if (got === 2) wild('staryu', x, y - 9, 0, 'Idle', .4, t)
    if (got === 3) { for (let i = 0; i < 6; i++) art.line(x - 8 + i * 3, y - 10, x - 11 + i * 4 + Math.sin(t * 3 + i), y - 19 + i % 3 * 3, '#4f7f4a', 2.5); art.rect(x - 2, y - 17, 2, 3, '#ffffff'); art.rect(x + 3, y - 17, 2, 3, '#ffffff') }
    if (got === 4) { art.rect(x - 3, y - 20, 6, 10, '#a8dcc8cc'); art.rect(x - 1, y - 23, 2, 4, '#b07a48'); art.rect(x - 2, y - 15, 4, 4, '#3f86bd') }
  }])
}
// ---- Stones skipping over the bay, their rings spreading ----
function stones({ art, objects, row }) {
  for (const [who, ago, n] of row('tide_skip')?.stones || []) {
    const x0 = 56 * T + 12 + (who ? 13 : -10), y0 = 39 * T + 4, at = i => [x0 + (who ? 1 : -1) * (4 + i * 5) + i * 3, y0 + 10 + i * 15], step = 1.9 / 9
    objects.push([y0 + 90, () => {
      const i = Math.floor(ago / step), f = ago / step - i
      for (let k = 0; k <= Math.min(i, n) - 1; k++) { const [u, v] = at(k), q = clamp((ago - (k + 1) * step) / .9, 0, 1); if (q < 1) { art.oval(u, v, 3 + q * 13, 1.4 + q * 5, `rgba(240,253,255,${.75 * (1 - q)})`) } }
      if (i < n) { const [a, b] = i ? at(i - 1) : [x0, y0 - 22], [u, v] = at(i), h = Math.sin(f * Math.PI) * (13 - i); art.oval(a + (u - a) * f, b + (v - b) * f - (i ? h : 0), 3, 2, '#5a5a62') }
      else if (i === n) { const [u, v] = at(n - 1); for (let k = 0; k < 4; k++) art.rect(u + (k - 1.5) * 4, v - Math.sin(f * 3.1) * (8 + k % 2 * 4), 2, 3, '#eefcff') }
    }])
  }
}
function bunting({ art, objects, t }) {
  const x0 = U(27), x1 = U(36), y = V(21) - 65
  objects.push([V(21) + 1, () => {
    const h = x => 14 * Math.sin((x - x0) / (x1 - x0) * Math.PI)
    for (let x = x0; x < x1; x += 2) art.rect(x, y + h(x), 2, 1, '#6b4630')
    for (let n = 0; n < 15; n++) { const x = x0 + 8 + n * 14, s = Math.sin(t * 3 + n * .8) * 1.5; for (let j = 0; j < 9; j++) art.rect(x - (9 - j) * .5 + s * j / 9, y + h(x) + 1 + j, 9 - j, 1, ['#d2483f', '#f1e2c2', '#3f8f92', '#edb83c'][n % 4]) }
  }])
}
// What this file draws itself: the ferry (a ring at its hull would lie under it) and the fallen tree.
export const spots = {
  tide_ferry_shut: { free: [FERRY[0] - 60, FERRY[1] - 84, FERRY[0] + 64, FERRY[1] + 6] },
  tide_north_shut: { x: NORTH[0], y: NORTH[1] + 4, half: 46, free: [NORTH[0] - 46, NORTH[1] - 52, NORTH[0] + 46, NORTH[1]] },
  tide_trail_shut: { x: TRAIL[0], y: TRAIL[1] + 4, half: 42, free: [TRAIL[0] - 46, TRAIL[1] - 50, TRAIL[0] + 46, TRAIL[1]] },
}
export function scene(E) { sea(E); channel(E); arrived(E); shut(E); kites(E); if (seen(E, 948, 880)) pot(E); stones(E); if (seen(E, 756, 470, 130)) bunting(E); }
