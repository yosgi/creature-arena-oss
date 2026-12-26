// The ground of the Misty Woods, baked into the terrain once: worn paths, moss, needles, the sunk
// hollow, sawdust in the clearing, mud and wheel tracks at the ditch. Called once per cell.
import { hash3 } from './pix.js'
const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const seg = (px, py, [ax, ay], [bx, by]) => { const k = Math.max(0, Math.min(1, ((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2 || 1))); return Math.hypot(px - ax - (bx - ax) * k, py - ay - (by - ay) * k) }
const open = q => '.,'.includes(q.rows[q.y][q.x])
const nearest = (q, reach) => q.v.slice(1).map((b, i) => [q.v[i], b]).filter(([a, b]) => Math.min(Math.abs(a[0] - q.x), Math.abs(b[0] - q.x)) < reach && Math.min(Math.abs(a[1] - q.y), Math.abs(b[1] - q.y)) < reach)
const each = (q, f) => { for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) f(i, j, q.x * 12 + i / 2, q.y * 12 + j / 2) }

export const overRoad = ['fw_stones', 'fw_platform']
export default {
  // Worn by feet, with grass left in the middle and needles on both sides.
  fw_path(r, x, y, q) {
    if (!open(q)) return
    const near = nearest(q, 2)
    if (near.length) each(q, (i, j, X, Y) => {
      const d = Math.min(...near.map(([a, b]) => seg(q.x + i / 24 - .5, q.y + j / 24 - .5, a, b))), n = h2(X, Y, 3)
      if (d < .34 + n * .24) r(x + i, y + j, 2, 2, n < .2 ? '#a08a68' : n < .6 ? '#8f7a5c' : '#97835f')
      else if (d < .78 && n < .3) r(x + i, y + j, 2, 2, '#7b8a63')
    })
  },
  // The wood's floor: cushions of moss, brown needles, now and then a small white flower.
  fw_floor(r, x, y, q) {
    if (!open(q)) return
    for (let k = 0; k < 5; k++) r(x + q.n(k) * 20, y + q.n(k + 9) * 22, 4, 1, k % 2 ? '#7a6a4c' : '#4b7560')
    if (q.n(20) < .4) { const a = x + 4 + q.n(21) * 12, b = y + 6 + q.n(22) * 10, w = 6 + q.n(23) * 6; r(a - 2, b + 1, w + 4, 3, '#547f5b'); r(a, b - 1, w, 5, '#6c9c62'); r(a + 1, b - 1, w - 3, 1, '#94bd78') }
    if (q.n(30) < .12) { const a = x + 5 + q.n(31) * 12, b = y + 7 + q.n(32) * 10; r(a, b, 1, 4, '#4b7560'); r(a - 1, b - 1, 3, 2, '#eef4ee'); r(a, b - 1, 1, 1, '#f2d98a') }
  },
  // Sunk and soft: a pale rim lit from above, deep moss inside. v is [cx, cy, rx, ry] in cells.
  fw_hollow(r, x, y, q) {
    if (!open(q)) return
    const [cx, cy, a, b] = q.v
    each(q, (i, j, X, Y) => {
      const u = (q.x + i / 24 - .5 - cx) / a, w = (q.y + j / 24 - .5 - cy) / b, d = Math.hypot(u, w) + (h2(X >> 2, Y >> 2, 5) - .5) * .09, n = h2(X, Y, 6)
      if (d > 1) return
      if (d > .9) { if (n < .8) r(x + i, y + j, 2, 2, w < 0 ? '#3f6a55' : '#93b87c') }
      else r(x + i, y + j, 2, 2, n < .16 ? '#83ad70' : n < .5 ? '#5f9068' : h2(X >> 2, Y >> 1, 7) < .4 ? '#507f61' : '#588862')
    })
  },
  fw_sawdust(r, x, y, q) {
    if (open(q)) each(q, (i, j, X, Y) => { if (h2(X >> 3, Y >> 2, 8) * .7 + h2(X, Y, 9) * .3 > .62) r(x + i, y + j, 2, 2, h2(X, Y, 10) < .5 ? '#c9ab7c' : '#b3946a') })
    if (open(q) && q.n(40) < .2) { const a = x + 3 + q.n(41) * 12, b = y + 5 + q.n(42) * 12; r(a, b, 8, 2, '#8a684a'); r(a + 1, b, 5, 1, '#d8b98a') }
  },
  // Flat stones let into the road, more of them the nearer to the gate (v: the column of the gate).
  fw_stones(r, x, y, q) {
    if (!'=.,'.includes(q.rows[q.y][q.x])) return
    for (let k = 0; k < 2; k++) if (q.n(k) < 1.1 - Math.abs(q.v - q.x) * .11) { const a = x + 1 + q.n(k + 3) * 7, b = y + 2 + k * 11 + q.n(k + 5) * 3; r(a, b + 1, 15, 7, '#5f6a6e'); r(a, b, 14, 6, '#8e999b'); r(a + 1, b, 11, 1, '#b7c0be'); if (q.n(k + 7) < .5) r(a + 8, b + 4, 6, 2, '#6f9a5c') }
  },
  fw_platform(r, x, y, q) {
    r(x, y, 24, 24, '#5e5148')
    for (let k = 0; k < 4; k++) { const c = ['#a58c6c', '#97805f', '#ad9575'][Math.floor(q.n(k) * 3)]; r(x, y + k * 6, 24, 5, c); r(x, y + k * 6, 24, 1, '#c5ae8c'); if (q.n(k + 5) < .35) r(x + q.n(k + 9) * 18, y + k * 6 + 2, 5, 1, '#7a6650') }
  },
  // Soft mud by the water.
  fw_mud(r, x, y, q) {
    if (open(q)) each(q, (i, j, X, Y) => { const n = h2(X >> 2, Y >> 1, 12) * .6 + h2(X, Y, 13) * .4; if (n > .42) r(x + i, y + j, 2, 2, n > .7 ? '#8b7b62' : '#76694f') })
  },
  // Two wheels of a heavy cart, still wet.
  fw_tracks(r, x, y, q) {
    if (!open(q)) return
    const near = nearest(q, 2.4)
    if (near.length) each(q, (i, j, X, Y) => {
      const d = Math.min(...near.map(([a, b]) => seg(q.x + i / 24 - .5, q.y + j / 24 - .5, a, b))), e = Math.abs(d - .5)
      if (e < .13) r(x + i, y + j, 2, 2, (X + Y) % 4 < 1 ? '#6b5743' : '#4d3e31'); else if (e < .22 && h2(X, Y, 14) < .6) r(x + i, y + j, 2, 2, '#94795a')
    })
  },
}
