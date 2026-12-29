// The ground of the Mist Pines, baked into the terrain once: a dry carpet of golden needles, thin and thick, with
// cones on it, sandy roads with needles blown to their edges, short grass where children play. Called once per cell.
import { hash3 } from './pix.js'

const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const seg = (px, py, [ax, ay], [bx, by]) => { const k = Math.max(0, Math.min(1, ((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2 || 1))); return Math.hypot(px - ax - (bx - ax) * k, py - ay - (by - ay) * k) }
const soft = (x, y, size, s) => { const u = x / size, v = y / size, i = Math.floor(u), j = Math.floor(v), e = k => k * k * (3 - 2 * k), a = e(u - i), b = e(v - j); return (h2(i, j, s) * (1 - a) + h2(i + 1, j, s) * a) * (1 - b) + (h2(i, j + 1, s) * (1 - a) + h2(i + 1, j + 1, s) * a) * b }
const cloud = (x, y, size, s) => (soft(x * .83 + y * .56 + 500, y * .83 - x * .56 + 900, size, s) + soft(x * .47 - y * .88 + 900, y * .47 + x * .88 + 500, size * .7, s + 50)) / 2
const open = q => '.,#'.includes(q.rows[q.y][q.x])
const each = (q, f) => { for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) f(i, j, q.x * 12 + i / 2, q.y * 12 + j / 2) }
const near = (q, reach, v = q.v) => v.slice(1).map((b, i) => [v[i], b]).filter(([a, b]) => Math.min(Math.abs(a[0] - q.x), Math.abs(b[0] - q.x)) < reach && Math.min(Math.abs(a[1] - q.y), Math.abs(b[1] - q.y)) < reach)
const NEEDLES = ['#e0b268', '#cf9a52', '#a8713c', '#8f5f36']
// One needle pair, lying any way.
const needle = (r, x, y, n, c) => { if (n < .34) r(x, y, 5, 1, c); else if (n < .6) { r(x, y, 3, 1, c); r(x + 2, y + 1, 3, 1, c) } else if (n < .84) { r(x + 2, y, 3, 1, c); r(x, y + 1, 3, 1, c) } else { r(x, y, 1, 3, c); r(x + 1, y + 2, 1, 2, c) } }
const cone = (r, x, y, n) => { const w = n < .5 ? 5 : 4; r(x - 1, y + 4, w + 2, 1, '#7a5533'); r(x, y, w, 4, '#6d4630'); r(x, y, w - 1, 3, '#96633f'); r(x + 1, y, 1, 1, '#c98f5e'); r(x + w - 2, y + 1, 1, 1, '#c98f5e') }
// How green the ground is, 0 to 1: places are [x, y, half width, half height].
const lawn = (q, i, j, X, Y) => { let m = 0; for (const [x, y, a, b] of q.v) m = Math.max(m, 1.5 - 1.25 * Math.hypot((q.x + i / 24 - .5 - x) / a, (q.y + j / 24 - .5 - y) / b)); return m + (cloud(X, Y, 11, 5) - .5) * 1.1 }

// Where one crosses on stones (mist_pines_live.js) there are no planks: clear, shallow water over pebbles, and a
// ragged bank on both sides.
const rgb = c => [1, 3, 5].map(n => parseInt(c.slice(n, n + 2), 16))
const FORD = ['#6fb3b8', '#7dbfc1', '#64a7ae', '#8fb4a8', '#b5cdbb', '#d9eeea', '#b3834a', '#8f5f36'].map(rgb)
export function ford({ data, w, h }, x0, y0, _, { rows: map }) {
  const at = (x, y) => map[y]?.[x]
  for (let v = 0; v < h; v++) for (let u = 0; u < w; u++) {
    const X = x0 * 24 + u, Y = y0 * 24 + v, i = Math.floor(X / 24), j = Math.floor(Y / 24), low = j === 18 && Y % 24 < 3
    if (!(j === 17 && at(i, j) === '+' || low && at(i, 17) === '+' && at(i, 18) === '~')) continue
    const x = X % 24, bank = Math.min('~+'.includes(at(i - 1, j)) ? 99 : x, '~+'.includes(at(i + 1, j)) ? 99 : 23 - x) - 2 - h2(1, Y >> 2, 23) * 4
    const m = cloud(X >> 1, Y >> 1, 7, 21), stone = h2(X >> 2, Y >> 1, 22)
    const c = FORD[bank < -1.5 ? 6 : bank < 0 ? 7 : bank < 1.5 ? 5 : stone < .07 ? 4 : stone < .16 ? 3 : m > .56 ? 1 : m < .43 ? 2 : 0], o = (v * w + u) * 4
    data[o] = c[0]; data[o + 1] = c[1]; data[o + 2] = c[2]
  }
}
export const overRoad = ['mp_needles', 'mp_lawn', 'mp_path', 'mp_road']
export default {
  // Needles everywhere; where they lie thick the ground glows, where they are thin the dry earth shows.
  mp_needles(r, x, y, q) {
    if (!open(q) && q.rows[q.y][q.x] !== '=') return   // under the road as well: its rim is ragged
    each(q, (i, j, X, Y) => {
      const m = cloud(X, Y, 15, 2), n = h2(X, Y, 3)
      if (m > .56 && n < (m - .5) * 5) r(x + i, y + j, 2, 2, n < .18 ? '#d3a159' : '#c4914f')
      else if (m < .4 && n < (.46 - m) * 4) r(x + i, y + j, 2, 2, n < .2 ? '#93683f' : '#9f7446')
    })
    for (let k = 0; k < 9; k++) needle(r, x + q.n(k) * 19, y + q.n(k + 20) * 20, q.n(k + 40), NEEDLES[Math.floor(q.n(k + 60) * 4)])
    if (q.n(80) < .13) cone(r, x + 4 + q.n(81) * 13, y + 5 + q.n(82) * 12, q.n(83))
  },
  // Short, dry-green grass of the yard, the track, the garden and the snow view.
  mp_lawn(r, x, y, q) {
    const road = q.rows[q.y][q.x] === '='   // up to the sand, which is laid over it next
    if (!open(q) && !road) return
    each(q, (i, j, X, Y) => {
      const m = lawn(q, i, j, X, Y), n = h2(X, Y, 7)
      if (n > m * 1.6 - .25) return
      const t = cloud(X, Y, 9, 8)
      r(x + i, y + j, 2, 2, n < .1 ? '#c9c878' : t > .55 ? '#a9b566' : t < .42 ? '#87994f' : '#99a85a')
    })
    if (!road && lawn(q, 12, 12, q.x * 12 + 6, q.y * 12 + 6) > .75) for (let k = 0; k < 3; k++) if (q.n(k + 90) < .55) { const a = x + 3 + q.n(k + 93) * 17, b = y + 6 + q.n(k + 96) * 15; r(a, b - 3, 1, 4, '#6f8743'); r(a + 2, b - 4, 1, 5, '#c3c673'); r(a + 4, b - 2, 1, 3, '#7f954b') }
  },
  // A sandy road: pale in the middle, needles swept to both sides, small stones. Nothing here is ever wet.
  mp_road(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '=') return
    const lines = q.v.flatMap(v => near(q, 3.4, v))
    each(q, (i, j, X, Y) => {
      const u = q.x + i / 24 - .5, w = q.y + j / 24 - .5, d = Math.min(3, ...lines.map(([a, b]) => seg(u, w, a, b))), n = h2(X, Y, 11), m = cloud(X, Y, 10, 12)
      if (d < .98 + (m - .5) * .5) r(x + i, y + j, 2, 2, d < .55 + m * .4 && n < .5 ? n < .12 ? '#f4e2b8' : '#ead3a2' : n < .85 ? '#dfc28c' : '#d3b27a')
      if (d > .86 && d < 1.15 && n < (d - .75) * 1.3 + (m - .5) * .6) r(x + i, y + j, 2, 2, n < .2 ? '#a8713c' : '#c9994f')
    })
    for (let k = 0; k < 3; k++) if (q.n(k + 30) < .5) needle(r, x + q.n(k + 33) * 19, y + q.n(k + 36) * 20, q.n(k + 39), NEEDLES[2 + k % 2])
    if (q.n(45) < .2) { const a = x + 4 + q.n(46) * 14, b = y + 5 + q.n(47) * 13; r(a, b, 4, 3, '#a7927a'); r(a, b, 3, 1, '#dccbb0') }
  },
  // Worn by feet: the needles are gone, bare pale earth.
  mp_path(r, x, y, q) {
    if (!open(q) && q.rows[q.y][q.x] !== '=') return   // under the ragged rim of the road too, which is laid over it next
    // An end in the open thins out over three steps; one at a road runs into it.
    const lines = near(q, 2.8), tip = [q.v[0], q.v.at(-1)].filter(([a, b]) => q.rows[Math.round(b)]?.[Math.round(a)] !== '=')
    if (lines.length) each(q, (i, j, X, Y) => {
      const u = q.x + i / 24 - .5, w = q.y + j / 24 - .5, d = Math.min(...lines.map(([a, b]) => seg(u, w, a, b))), n = h2(X, Y, 14)
      const whole = Math.min(1, ...tip.map(([a, b]) => Math.hypot(u - a, w - b) / 3 + .08))
      const wide = (.42 + (cloud(X, Y, 8, 15) - .5) * .5) * whole
      if (d < wide ? n < .3 + whole * .58 : n < whole - (d - wide) * 3.4) r(x + i, y + j, 2, 2, n < .22 ? '#f0dcb0' : n < .6 ? '#dcc08a' : '#d2b27a')
    })
  },
  // Two lanes of old lime, more gone than there.
  mp_track(r, x, y, q) {
    if (!open(q)) return
    const chalk = (a, b, w, h) => { for (let j = 0; j < h; j += 2) for (let i = 0; i < w; i += 2) if (h2(a + i, b + j, 31) < .62) r(a + i, b + j, 2, 2, h2(a + i, b + j, 32) < .4 ? '#f6efd9' : '#e3dcb8') }
    if ([29, 30, 31].includes(q.y) && q.x >= 10 && q.x <= 17) chalk(x, y + (q.y === 30 ? 10 : q.y === 29 ? 2 : 18), 24, 2)
    if ((q.x === 10 || q.x === 17) && q.y >= 29 && q.y <= 31) chalk(x + (q.x === 10 ? 0 : 20), y + (q.y === 29 ? 2 : 0), 4, q.y === 31 ? 20 : 24)
  },
  // Hopscotch in chalk: one square, two squares, one, two.
  mp_hop(r, x, y, q) {
    if (!open(q)) return
    for (const a of q.y % 2 ? [0, 12] : [6]) { const u = x + a, v = y + 6; for (let k = 0; k < 13; k += 2) for (const [i, j] of [[k, 0], [k, 22], [0, k * 1.8], [11, k * 1.8]]) if (h2(u + i, v + j, 33) < .8 && i < 12) r(u + i, v + j, i === k ? 2 : 1, i === k ? 1 : 3, '#f6efd9') }
  },
  // Flat stones of the old road from the valley, half under the needles.
  mp_slabs(r, x, y, q) {
    if (!open(q) || q.n(70) < .45) return
    const a = x - 3 + q.n(71) * 13, b = y - 2 + q.n(72) * 13, w = 11 + q.n(73) * 11, h = 10 + q.n(74) * 4
    r(a + 1, b, w - 2, h, '#9d8d7c'); r(a, b + 1, w, h - 2, '#9d8d7c'); r(a + 1, b, w - 3, 2, '#cbbba4'); r(a + 1, b + 2, w - 3, h - 5, '#b5a591'); r(a + w * .4, b + 2, 1, h - 4, '#8a7a6a')
  },
}
