// What moves in Tide Town: water, boats, smoke, washing, the lamp of the lighthouse, and the things
// to do (server/activities/tide_play.py says how far each has got). Everything follows from the
// time, so two cameras in one frame agree.
import { HOUSES, homePanes } from './tide_town_houses.js'

const T = 24, TAU = Math.PI * 2, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), hash = (n, k = 1) => { const s = Math.sin(n * 127.1 + k * 311.7) * 43758.5453; return s - Math.floor(s) }
const seen = ({ view: { x, y, w, h } }, u, v, m = 90) => u > x - m && u < x + w + m && v > y - m && v < y + h + m
const PLAYER = ['#e8b33c', '#4f9fd0']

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
  tide_bakery(E, u, v) { smoke(E, u + 55, v - 123, 1, 1.5); smoke(E, u + 55, v - 123, 1.5, 1.2); E.art.glow(u + 56, v - 10, 13 + Math.sin(E.t * 7) * 2, '#ff9a4a66') },
}
export const houses = Object.fromEntries(Object.entries(HOUSES).map(([kind, h], n) => [kind, {
  paint: [...h.size, h.paint], plate: h.plate || null, tall: h.tall || (kind === 'tide_light' ? [44, 190] : [66, 128]),
  lamps: h.lamps || (kind === 'tide_light' ? [[0, -166, 60, '#fff0b0'], [-20, -26, 40, '#ffd98a']] : h.panes.slice(0, 3).map(([x, y, w, q]) => [x + w / 2, y + q / 2, 34, '#ffc870'])),
  live(E, u, v) { lit(E, u, v, h.panes, n * 7); HOUSE_LIVE[kind]?.(E, u, v) },
}]))
const CHIMNEY = [[29, -128], [46, -114], [-29, -132], [32, -116], [-31, -108], [28, -108]]

// ---- The see-saw: with one rider it lies on their side, with two it goes up and down ----
const tilt = (t, rest) => {
  const on = (rest || []).filter(r => r && r[5] === 'tide_saw'), mid = 37 * T + 12
  return on.length > 1 ? Math.sin(t * 2.6) * .24 : on.length ? (on[0][0] < mid ? -.24 : .24) : .24
}
export const poses = { seesaw: (p, t) => { const a = tilt(t, p.rest); return [0, (p.x < 37 * T + 12 ? -1 : 1) * Math.sin(a) * 32] }, peek: () => [0, 0] }

const CLOTH = [['#f4ead6', '#e8a35c', '#7fb0c8'], ['#e58fa8', '#f4ead6', '#8fbf9a'], ['#b79cf0', '#f2d06a', '#f4ead6']]
export const live = {
  tide_home(E, u, v, o, k) { lit(E, u, v, homePanes[k], k * 11 + 40); const [x, y] = CHIMNEY[k]; if (k !== 0) smoke(E, u + x, v + y, k + 7, .8) },
  tt_lamp({ art, t, dark }, u, v) { if (dark > .1) { art.rect(u + 8, v - 41, 5, 7, '#fff2b8'); art.glow(u + 10, v - 37, 17 + Math.sin(t * 3 + u) * 1.5, '#ffd58a77') } },
  tt_line({ art, t, dark }, u, v, o, k) {
    art.line(u, v - 38, u + 24, v - 35, '#e9e0cc', 1); art.line(u + 24, v - 35, u + 48, v - 38, '#e9e0cc', 1)
    if (dark > .6) return
    CLOTH[k % 3].forEach((color, n) => { const x = u + 5 + n * 14, w = 11, h = 13 + n * 3 % 5; for (let i = 0; i < w; i++) { const s = Math.sin(t * 2.4 - i * .5 + n) * 1.6; art.rect(x + i, v - 36, 1, h + s, color); if (Math.sin(t * 2.4 - i * .5 + n) < -.3) art.rect(x + i, v - 34, 1, h + s - 2, '#5a4a6022') } art.rect(x + 1, v - 38, 2, 4, '#b07a48'); art.rect(x + w - 3, v - 38, 2, 4, '#b07a48') })
  },
  tt_crane({ art, t }, u, v) {
    const a = Math.sin(t * .8) * .07, low = 52 + Math.sin(t * .21) * 10, x = u - 45 + Math.sin(a) * low, y = v - 95 + low
    art.line(u - 45, v - 94, x, y, '#4a4450', 1); art.rect(x - 9, y, 18, 12, '#8a5a34'); art.rect(x - 8, y + 1, 16, 4, '#c99a62'); art.rect(x - 8, y + 6, 16, 4, '#b98852'); art.line(x - 8, y, x, y - 6, '#d9c49a', 1); art.line(x + 8, y, x, y - 6, '#d9c49a', 1)
  },
  tt_scale({ art, row }, u, v) {
    const q = row('tide_scale'), ago = q?.ago ?? 99, to = ago < 6 ? [.05, 2.2, TAU * 1.02][q.n || 0] : 0, k = Math.min(1, ago * 1.4), a = -2.4 + to * k + (ago < 3 ? Math.sin(ago * 14) * .3 * Math.max(0, 1 - ago / 2.4) : 0)
    art.line(u, v - 49, u + Math.sin(a) * 8, v - 49 - Math.cos(a) * 8, '#c9402f', 2); art.oval(u, v - 49, 2, 2, '#4a3444')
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
  tt_grill({ art, dark }, u, v) { if (dark > .1) art.glow(u + 12, v - 36, 22, '#ffcf8a55') },
  tt_winch({ art, row }, u, v) { const n = row('tide_pot')?.n || 0, a = n * 1.1; art.line(u + 13, v - 17, u + 13 + Math.cos(a) * 8, v - 17 + Math.sin(a) * 8, '#8f97a4', 2) },
}

// ---- On the water ----
// [variant, x, y of the water line, phase]
export const BOATS = [[0, 1064, 990, 0], [1, 754, 916, 2]]
const FLEET = [1262, 924]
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
// ---- The crab pot on its rope ----
function pot({ art, objects, t, row, wild }) {
  const q = row('tide_pot'), n = q?.n || 0, got = q?.got, x = 39 * T + 12, edge = 36 * T - 6, y = edge + 36 - n * 8 + Math.sin(t * 1.2)
  objects.push([edge + 30, () => {
    art.line(x + 14, edge - 11, x, edge - 14, '#d9c49a', 1.5); art.line(x, edge - 14, x, y - 10, '#d9c49a', 1.5)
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
    const x0 = 56 * T + (who ? 18 : 6), y0 = 39 * T + 4, at = i => [x0 - 16 - i * 27, y0 + 8 + i * 7], step = 1.9 / 9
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
// The lamp of the lighthouse: two beams sweep over the sea and the roofs, drawn above everything.
function beam({ c, art, objects, t, dark }) {
  if (dark < .1) return
  const x = U(21), y = V(33) - 166
  objects.push([9e5, () => {
    c.save(); c.globalCompositeOperation = 'lighter'
    for (const s of [0, Math.PI]) {
      const a = t * .45 + s, dx = Math.cos(a), dy = Math.sin(a) * .42, near = Math.sin(a), len = 330 + near * 150, w = 15 + 22 * (near + 1), n = Math.hypot(dx, dy)
      const u = x + dx / n * len, v = y + dy / n * len * .9 + 40 * (near + 1), px = -dy / n * w, py = dx / n * w
      // Nested cones of different length: bright at the lamp, nothing at the end.
      for (let k = 1; k <= 7; k++) { const q = k / 7; c.fillStyle = `rgba(255,238,170,${(.05 + near * .014) * dark})`; c.beginPath(); c.moveTo(x, y - 3); c.lineTo(x + (u - x) * q - px * q, y + (v - y) * q - py * q); c.lineTo(x + (u - x) * q + px * q, y + (v - y) * q + py * q); c.lineTo(x, y + 3); c.fill() }
    }
    c.restore(); art.glow(x, y, 30 + Math.max(0, Math.sin(t * .45)) * 14, '#fff0b0aa')
  }])
}
export function scene(E) { sea(E); channel(E); if (seen(E, 948, 880)) pot(E); stones(E); if (seen(E, 756, 470, 130)) bunting(E); beam(E) }
