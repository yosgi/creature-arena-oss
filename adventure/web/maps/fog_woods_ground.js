// The ground of the Misty Woods, baked into the terrain once: worn paths, moss, needles, the sunk
// hollow, sawdust in the clearing, mud and wheel tracks at the ditch. Called once per cell.
import { hash3 } from './pix.js'
const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const seg = (px, py, [ax, ay], [bx, by]) => { const k = Math.max(0, Math.min(1, ((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2 || 1))); return Math.hypot(px - ax - (bx - ax) * k, py - ay - (by - ay) * k) }
// Smooth blots: about `size` steps of two pixels each.
const soft = (x, y, size, s) => { const u = x / size, v = y / size, i = Math.floor(u), j = Math.floor(v), e = k => k * k * (3 - 2 * k), a = e(u - i), b = e(v - j); return (h2(i, j, s) * (1 - a) + h2(i + 1, j, s) * a) * (1 - b) + (h2(i, j + 1, s) * (1 - a) + h2(i + 1, j + 1, s) * a) * b }
const open = q => '.,'.includes(q.rows[q.y][q.x])
const nearest = (q, reach) => q.v.slice(1).map((b, i) => [q.v[i], b]).filter(([a, b]) => Math.min(Math.abs(a[0] - q.x), Math.abs(b[0] - q.x)) < reach && Math.min(Math.abs(a[1] - q.y), Math.abs(b[1] - q.y)) < reach)
const each = (q, f) => { for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) f(i, j, q.x * 12 + i / 2, q.y * 12 + j / 2) }

// 1 in the middle of the nearest round place of `v` ([x, y, how far]), 0 at its edge.
const round = (q, i, j) => Math.max(0, ...q.v.map(([x, y, far]) => 1 - Math.hypot(q.x + i / 24 - .5 - x, (q.y + j / 24 - .5 - y) * 1.25) / far))
const bare = q => '.,#'.includes(q.rows[q.y][q.x])

export const overRoad = ['fw_road', 'fw_stones', 'fw_platform']
const LEAVES = ['#9a7048', '#7c5a40', '#b08a4e', '#84803f', '#6d4f3d']
export default {
  // The road of a damp wood: dark wet earth, two ruts with a strip of grass between them, water that
  // stays in the ruts, and leaves.
  fw_road(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '=') return
    const near = nearest(q, 3.2)
    if (!near.length) return
    each(q, (i, j, X, Y) => {
      const u = q.x + i / 24 - .5, w = q.y + j / 24 - .5, d = Math.min(...near.map(([a, b]) => seg(u, w, a, b))), n = h2(X, Y, 21), wet = soft(X, Y, 12, 22), rut = Math.abs(d - .46 - (soft(X, Y, 14, 23) - .5) * .16)
      if (rut < .12 && wet > .74) r(x + i, y + j, 2, 2, n < .08 ? '#b9c4c0' : '#869088')
      else if (rut < .13 && n < .9) r(x + i, y + j, 2, 2, n < .4 ? '#8a7662' : '#7d6a58')
      else if (d < .2 && soft(X, Y, 7, 24) > .52 && n < .62) r(x + i, y + j, 2, 2, n < .2 ? '#7f9a6c' : '#6e8c66')
      else if (d < 1.15 && n < (wet - .34) * 1.5) r(x + i, y + j, 2, 2, n < .2 ? '#9a8872' : '#a39079')
    })
    for (let k = 0; k < 3; k++) if (q.n(k + 50) < .4) { const a = x + 2 + q.n(k + 53) * 18, b = y + 2 + q.n(k + 56) * 19, c = LEAVES[Math.floor(q.n(k + 59) * 5)]; r(a, b, 4, 2, c); r(a + 1, b - 1, 2, 4, c); r(a + 1, b, 1, 1, '#d0a66a') }
  },
  // Worn by feet: thin and pale in the middle, crumbling into the moss, fading out at both ends.
  fw_path(r, x, y, q) {
    if (!open(q)) return
    const near = nearest(q, 2.6), tip = [q.v[0], q.v.at(-1)]
    if (near.length) each(q, (i, j, X, Y) => {
      const u = q.x + i / 24 - .5, w = q.y + j / 24 - .5, d = Math.min(...near.map(([a, b]) => seg(u, w, a, b)))
      const end = Math.min(1, Math.min(...tip.map(([a, b]) => Math.hypot(u - a, w - b))) / 1.6 + .25), n = h2(X, Y, 3), wide = (.36 + (soft(X, Y, 9, 4) - .5) * .5) * end
      if (d < wide * .7 ? n < .86 : d < wide * 1.5 && n < 1.1 - d / wide * .62) r(x + i, y + j, 2, 2, n < .3 ? '#a3a077' : n < .62 ? '#8c9068' : '#97946c')
    })
  },
  // The wood's floor: round cushions of moss, brown needles, now and then a small white flower.
  fw_floor(r, x, y, q) {
    if (!open(q)) return
    for (let k = 0; k < 5; k++) r(x + q.n(k) * 20, y + q.n(k + 9) * 22, 3, 1, k % 2 ? '#75704f' : '#4b7560')
    if (q.n(20) < .34) {
      const a = x + 7 + q.n(21) * 9, b = y + 8 + q.n(22) * 8, w = 4 + q.n(23) * 4
      for (let j = -3; j <= 3; j++) { const half = Math.round(w * Math.sqrt(1 - j * j / 12)); r(a - half, b + j, half * 2, 1, j < -1 ? '#86b173' : j < 2 ? '#6b9966' : '#4d7959') }
    }
    if (q.n(30) < .12) { const a = x + 5 + q.n(31) * 12, b = y + 7 + q.n(32) * 10; r(a, b, 1, 4, '#4b7560'); r(a - 1, b - 1, 3, 2, '#eef4ee'); r(a, b - 1, 1, 1, '#f2d98a') }
  },
  // Sunk and soft: shade under the northern rim, light on the southern one, deep moss inside.
  fw_hollow(r, x, y, q) {
    if (!open(q)) return
    const [cx, cy, a, b] = q.v
    each(q, (i, j, X, Y) => {
      const u = (q.x + i / 24 - .5 - cx) / a, w = (q.y + j / 24 - .5 - cy) / b, d = Math.hypot(u, w) + (soft(X, Y, 8, 5) - .5) * .22, n = h2(X, Y, 6), m = soft(X, Y, 10, 7)
      if (d > 1 || d > .9 && n < (d - .9) * 9) return
      const rim = d > .8 ? (d - .8) * 5 : 0
      r(x + i, y + j, 2, 2, rim > .3 && w < -.2 ? '#467160' : rim > .3 && w > .25 && n < .7 ? '#7ca877' : m > .62 ? '#669467' : m < .36 ? '#527f63' : '#5c8a66')
      if (n > .985) r(x + i, y + j, 2, 2, '#a9cf95')
    })
  },
  fw_sawdust(r, x, y, q) {
    if (!bare(q)) return
    each(q, (i, j, X, Y) => { const m = round(q, i, j) * 1.3 + (soft(X, Y, 8, 8) - .5) * .7, n = h2(X, Y, 10); if (n < m * 1.5 - .12) r(x + i, y + j, 2, 2, n < .25 ? '#c4aa80' : '#a99673') })
    if (open(q) && q.n(40) < .12) { const a = x + 3 + q.n(41) * 12, b = y + 5 + q.n(42) * 12; r(a, b, 8, 2, '#8a684a'); r(a + 1, b, 5, 1, '#d8b98a') }
  },
  // Flat stones let into the road, more of them the nearer to the gate (v: the column of the gate).
  fw_stones(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '=') return
    for (let k = 0; k < 2; k++) if (q.n(k) < 1.1 - Math.abs(q.v - q.x) * .13) {
      const a = x + 5 + q.n(k + 3) * 10, b = y + 7 + k * 11 + q.n(k + 5) * 3, w = 5 + q.n(k + 11) * 3
      for (let j = -3; j <= 4; j++) { const half = Math.round(w * Math.sqrt(1 - Math.min(1, j * j / 18))); r(a - half, b + j, half * 2, 1, j > 2 ? '#76706a' : j < -1 ? '#c2beb0' : '#a39f95') }
      if (q.n(k + 7) < .4) r(a, b + 3, 4, 1, '#6f9a5c')
    }
  },
  fw_platform(r, x, y, q) {
    r(x, y, 24, 24, '#5e5148')
    for (let k = 0; k < 4; k++) { const c = ['#a58c6c', '#97805f', '#ad9575'][Math.floor(q.n(k) * 3)]; r(x, y + k * 6, 24, 5, c); r(x, y + k * 6, 24, 1, '#c5ae8c'); if (q.n(k + 5) < .35) r(x + q.n(k + 9) * 18, y + k * 6 + 2, 5, 1, '#7a6650') }
  },
  // Soft mud by the water.
  fw_mud(r, x, y, q) {
    if (bare(q)) each(q, (i, j, X, Y) => { const m = soft(X, Y, 10, 12), n = h2(X, Y, 13); if (n < round(q, i, j) * 3 + (m - .5) * 1.4 - .1) r(x + i, y + j, 2, 2, m > .62 ? '#857760' : n < .2 ? '#8b7d64' : '#75694f') })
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
