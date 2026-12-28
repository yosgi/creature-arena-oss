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

export const overRoad = ['mp_road']
export default {
  // Needles everywhere; where they lie thick the ground glows, where they are thin the dry earth shows.
  mp_needles(r, x, y, q) {
    if (!open(q)) return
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
    if (!open(q)) return
    each(q, (i, j, X, Y) => {
      const m = lawn(q, i, j, X, Y), n = h2(X, Y, 7)
      if (n > m * 1.6 - .25) return
      const t = cloud(X, Y, 9, 8)
      r(x + i, y + j, 2, 2, n < .1 ? '#c9c878' : t > .55 ? '#a9b566' : t < .42 ? '#87994f' : '#99a85a')
    })
    if (lawn(q, 12, 12, q.x * 12 + 6, q.y * 12 + 6) > .75) for (let k = 0; k < 3; k++) if (q.n(k + 90) < .55) { const a = x + 3 + q.n(k + 93) * 17, b = y + 6 + q.n(k + 96) * 15; r(a, b - 3, 1, 4, '#6f8743'); r(a + 2, b - 4, 1, 5, '#c3c673'); r(a + 4, b - 2, 1, 3, '#7f954b') }
  },
  // A sandy road: pale in the middle, needles swept to both sides, small stones. Nothing here is ever wet.
  mp_road(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '=') return
    const lines = q.v.flatMap(v => near(q, 3.4, v))
    each(q, (i, j, X, Y) => {
      const u = q.x + i / 24 - .5, w = q.y + j / 24 - .5, d = Math.min(3, ...lines.map(([a, b]) => seg(u, w, a, b))), n = h2(X, Y, 11), m = cloud(X, Y, 10, 12)
      if (d < .55 + m * .4) { if (n < .5) r(x + i, y + j, 2, 2, n < .12 ? '#f4e2b8' : '#ead3a2') }
      else if (d > .9 && n < (d - .75) * 1.5 + (m - .5)) r(x + i, y + j, 2, 2, n < .2 ? '#a8713c' : '#c9994f')
    })
    for (let k = 0; k < 3; k++) if (q.n(k + 30) < .5) needle(r, x + q.n(k + 33) * 19, y + q.n(k + 36) * 20, q.n(k + 39), NEEDLES[2 + k % 2])
    if (q.n(45) < .2) { const a = x + 4 + q.n(46) * 14, b = y + 5 + q.n(47) * 13; r(a, b, 4, 3, '#a7927a'); r(a, b, 3, 1, '#dccbb0') }
  },
  // Worn by feet: the needles are gone, bare pale earth.
  mp_path(r, x, y, q) {
    if (!open(q)) return
    const lines = near(q, 2.8), tip = [q.v[0], q.v.at(-1)]
    if (lines.length) each(q, (i, j, X, Y) => {
      const u = q.x + i / 24 - .5, w = q.y + j / 24 - .5, d = Math.min(...lines.map(([a, b]) => seg(u, w, a, b))), n = h2(X, Y, 14)
      const wide = (.42 + (cloud(X, Y, 8, 15) - .5) * .5) * Math.min(1, Math.min(...tip.map(([a, b]) => Math.hypot(u - a, w - b))) / 1.4 + .3)
      if (d < wide ? n < .88 : n < 1 - (d - wide) * 3.4) r(x + i, y + j, 2, 2, n < .22 ? '#f0dcb0' : n < .6 ? '#dcc08a' : '#d2b27a')
    })
  },
}
