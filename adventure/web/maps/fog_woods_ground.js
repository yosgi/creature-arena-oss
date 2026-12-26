// The ground of the Misty Woods, baked into the terrain once: worn paths, moss, needles, the sunk
// hollow, sawdust in the clearing, mud and wheel tracks at the ditch. Called once per cell.
import { hash3 } from './pix.js'
const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const seg = (px, py, [ax, ay], [bx, by]) => { const k = Math.max(0, Math.min(1, ((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2 || 1))); return Math.hypot(px - ax - (bx - ax) * k, py - ay - (by - ay) * k) }
// Smooth blots: about `size` steps of two pixels each.
const soft = (x, y, size, s) => { const u = x / size, v = y / size, i = Math.floor(u), j = Math.floor(v), e = k => k * k * (3 - 2 * k), a = e(u - i), b = e(v - j); return (h2(i, j, s) * (1 - a) + h2(i + 1, j, s) * a) * (1 - b) + (h2(i, j + 1, s) * (1 - a) + h2(i + 1, j + 1, s) * a) * b }
// Without the squares that one such grid shows when it is cut into steps: two of them, turned against each other.
// Beyond the last point of a track its two wheels would meet in a ring: nothing is drawn there.
const beyond = (q, u, w, d) => [q.v[0], q.v.at(-1)].some(([a, b]) => Math.hypot(u - a, w - b) < d + .02)
const cloud = (x, y, size, s) => (soft(x * .83 + y * .56 + 500, y * .83 - x * .56 + 900, size, s) + soft(x * .47 - y * .88 + 900, y * .47 + x * .88 + 500, size * .7, s + 50)) / 2
const open = q => '.,'.includes(q.rows[q.y][q.x])
const nearest = (q, reach) => q.v.slice(1).map((b, i) => [q.v[i], b]).filter(([a, b]) => Math.min(Math.abs(a[0] - q.x), Math.abs(b[0] - q.x)) < reach && Math.min(Math.abs(a[1] - q.y), Math.abs(b[1] - q.y)) < reach)
const each = (q, f) => { for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) f(i, j, q.x * 12 + i / 2, q.y * 12 + j / 2) }

// 1 in the middle of the nearest round place of `v` ([x, y, how far]), 0 at its edge.
const round = (q, i, j) => Math.max(0, ...q.v.map(([x, y, far]) => 1 - Math.hypot(q.x + i / 24 - .5 - x, (q.y + j / 24 - .5 - y) * 1.25) / far))
const bare = q => '.,#'.includes(q.rows[q.y][q.x])

export const overRoad = ['fw_road', 'fw_stones', 'fw_platform', 'fw_puddles', 'fw_rails']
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
      if (rut < .13 && n < .9 && !beyond(q, u, w, d)) r(x + i, y + j, 2, 2, wet > .62 ? (n < .4 ? '#77675a' : '#6d5e53') : n < .4 ? '#8a7662' : '#7d6a58')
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
  // Sunk and soft: shade under the northern rim, light on the southern one, deep moss inside. The same greens as the
  // ground around it, with cushions of moss that thicken towards the middle.
  fw_hollow(r, x, y, q) {
    if (!open(q)) return
    const [cx, cy, a, b] = q.v
    each(q, (i, j, X, Y) => {
      const u = (q.x + i / 24 - .5 - cx) / a, w = (q.y + j / 24 - .5 - cy) / b, d = Math.hypot(u, w) + (cloud(X, Y, 9, 5) - .5) * .4, n = h2(X, Y, 6)
      if (d > 1 || n < (d - .72) * 3.4) return
      const m = cloud(X, Y, 7, 7) + (n - .5) * .16, shade = d > .74 && w < -.15 ? 1 : 0, light = d > .74 && w > .2 ? 1 : 0
      r(x + i, y + j, 2, 2, shade ? (m > .5 ? '#4c7a62' : '#456f5b') : light ? (m > .5 ? '#739f76' : '#68946f') : m > .6 ? '#6c9a70' : m < .4 ? '#56836a' : '#608e6c')
    })
    if (Math.hypot((q.x - cx) / a, (q.y - cy) / b) > .85) return
    for (let k = 0; k < 2; k++) if (q.n(k + 60) < .5) {
      const u = x + 5 + q.n(k + 62) * 12, v = y + 6 + q.n(k + 64) * 12, w = 3 + q.n(k + 66) * 4
      for (let j = -3; j <= 3; j++) { const half = Math.round(w * Math.sqrt(1 - j * j / 12)); r(u - half, v + j, half * 2, 1, j < -1 ? '#8db881' : j < 2 ? '#72a072' : '#4d7a62') }
      r(u - 1, v - 2, 1, 1, '#c3dcae')
    }
  },
  // Where they sleep: a dent in the moss with a rim of twigs and dry grass, lined with down (v: x, y, half sizes).
  fw_beds(r, x, y, q) {
    if (!open(q)) return
    for (const [cx, cy, a, b] of q.v) {
      if (Math.abs(q.x - cx) > a + 1.2 || Math.abs(q.y - cy) > b + 1.2) continue
      each(q, (i, j, X, Y) => {
        const u = (q.x + i / 24 - .5 - cx) / a, w = (q.y + j / 24 - .5 - cy) / b, thick = Math.min(.42, .3 / a + .1), d = Math.hypot(u, w) + (h2(X, Y, 31) - .5) * .12, n = h2(X, Y, 32)
        if (d > 1 + thick || d > 1 + thick * .7 && n < .5) return
        if (d > 1 - thick * .5) {
          // Twigs lie along the rim, a dark one now and then.
          const turn = Math.floor((Math.atan2(w, u) + d * 2.2) * (5 + a * 5)), m = h2(turn, Math.floor(d * 9), 33)
          r(x + i, y + j, 2, 2, w > .35 && d > 1 + thick * .45 ? '#4a4a3c' : m < .22 ? '#6a5442' : m < .5 ? '#8d7352' : m < .8 ? '#a88d60' : '#c6ad78')
        } else r(x + i, y + j, 2, 2, d > .62 && w < 0 ? '#5f7f62' : w < -.35 ? '#7c9d78' : n < .14 ? '#e6ead8' : cloud(X, Y, 5, 34) > .5 ? '#a4bf97' : '#93b18a')
      })
    }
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
  // Shallow water with a ragged rim of wet earth; the sky lies in it, brighter on the far side.
  fw_puddles(r, x, y, q) {
    if (!'=.,'.includes(q.rows[q.y][q.x])) return
    for (const [cx, cy, a, b] of q.v) {
      if (Math.abs(q.x - cx) > a + 1 || Math.abs(q.y - cy) > b + 1) continue
      each(q, (i, j, X, Y) => {
        const u = (q.x + i / 24 - .5 - cx) / a, w = (q.y + j / 24 - .5 - cy) / b, d = Math.hypot(u, w + Math.sin(u * 3 + cx) * .22) + (cloud(X, Y, 4, 41) - .5) * .95
        if (d > 1.18) return
        r(x + i, y + j, 2, 2, d > .92 ? (w < 0 ? '#5f5148' : '#8d7b68') : w < -.45 ? '#6f8b92' : d < .5 && cloud(X * .4, Y * 1.6, 4, 42) > .56 ? '#c3d8da' : w < .1 ? '#93afb4' : '#83a0a7')
      })
    }
  },
  // Violet caps, in groups: v is x, y, how far, how many of the cells carry some.
  fw_shrooms(r, x, y, q) {
    if (!open(q)) return
    const much = Math.max(...q.v.map(([a, b, far, many]) => many * (1.25 - Math.hypot(q.x - a, q.y - b) / far)))
    for (let k = 0; k < 4; k++) if (q.n(k + 70) < much) {
      const a = Math.round(x + 3 + q.n(k + 74) * 17), b = Math.round(y + 7 + q.n(k + 78) * 14), big = q.n(k + 82) < .4 ? 1 : 0, w = 2 + big
      r(a - w - 1, b + 1, w * 2 + 3, 1, '#3f6b57'); r(a - 1, b - 2 - big, 2, 3 + big, '#e4d8c4'); r(a - w, b - 4 - big, w * 2, 2, '#8f78bd'); r(a - w + 1, b - 5 - big, w * 2 - 2, 1, '#b39ada'); r(a - w + 1, b - 4 - big, 1, 1, '#e9defa')
    }
  },
  // The timber track: two rails on sleepers, clean at the halt, and the further east the more of it is grass and moss.
  fw_rails(r, x, y, q) {
    const ground = q.rows[q.y][q.x]
    if (ground === '~' || ground === '+') return
    const near = q.v.slice(1).map((b, i) => [q.v[i], b]).filter(([a, b]) => Math.abs((a[0] + b[0]) / 2 - q.x) < 2 && Math.abs((a[1] + b[1]) / 2 - q.y) < 2)
    if (!near.length) return
    const road = ground === '='
    each(q, (i, j, X, Y) => {
      const u = q.x + i / 24 - .5, w = q.y + j / 24 - .5
      let best = 9, way = 0
      for (const [a, b] of near) {
        const dx = b[0] - a[0], dy = b[1] - a[1], l = dx * dx + dy * dy || 1, k = Math.max(0, Math.min(1, ((u - a[0]) * dx + (w - a[1]) * dy) / l)), px = u - a[0] - dx * k, py = w - a[1] - dy * k, d = Math.hypot(px, py)
        if (d < Math.abs(best)) { best = d * (px * -dy + py * dx > 0 ? 1 : -1); way = a[2] + (b[2] - a[2]) * k }
      }
      const e = Math.abs(best) * 24, n = h2(X, Y, 51), wild = Math.max(0, Math.min(1, (q.x - 22) / 22)) * .8 + .12, grown = cloud(X, Y, 8, 52) < wild * .8
      if (e > 13) return
      if (e > 4.6 && e < 7.2) { if (!grown || n < .12) r(x + i, y + j, 2, 2, best < 0 ? (n < .3 ? '#8d8580' : '#a39a92') : n < .3 ? '#7a6a62' : '#6a5a55') }
      else if (way % 13 < 5.2 && e < 11.4) { if (n > wild * .75) r(x + i, y + j, 2, 2, way % 13 < 1.8 ? '#8a7059' : n < .5 ? '#6b5444' : '#5d493d') }
      else if (!road && n < (1 - e / 15) * (1 - wild * .75)) r(x + i, y + j, 2, 2, n < .22 ? '#9b9888' : n < .45 ? '#837f70' : '#747561')
      if (grown && e < 11 && n > .9) r(x + i, y + j - 2, 2, 4, '#7fae74')
    })
  },
  // Dug not long ago, straight as a string: a wall in the shade, a dark wet floor, a wall in the light, and the earth
  // thrown up along the northern edge. v: from, to, the row of its middle.
  fw_ditch(r, x, y, q) {
    if (!bare(q)) return
    const [from, to, row] = q.v
    each(q, (i, j, X, Y) => {
      const u = q.x + i / 24 - .5, e = (q.y + j / 24 - .5 - row) * 24 + (h2(X >> 1, 3, 61) - .5) * 2, n = h2(X, Y, 62), end = (to - u) * 24, cut = end < 8 ? Math.sqrt(Math.max(0, 1 - ((8 - end) / 8) ** 2)) : 1
      if (u < from || end < 0) return
      const heap = 17 + cloud(X, 7, 6, 63) * 9
      if (Math.abs(e) > 11 * cut) {
        if (e < 0 && e > -heap && end > 6) { const top = (-e - 11) / (heap - 11); if (n < 1.25 - top) r(x + i, y + j, 2, 2, n < .1 ? '#c09c70' : top > .6 ? '#a07f59' : cloud(X, Y, 3, 64) > .5 ? '#8b6d4d' : '#785c42') }
        else if (e > 0 && e < 15 && n < .5) r(x + i, y + j, 2, 2, '#a98862')
        return
      }
      const spade = Math.floor(X / 3) % 2
      r(x + i, y + j, 2, 2, e < -9 * cut ? '#c2a077' : e < -3 ? (spade ? '#4d3b30' : '#574437') : e < 4 ? (n < .1 ? '#5f7b80' : e > 1 ? '#2b2628' : '#342c2c') : e < 9 * cut ? (spade ? '#8f7050' : '#9c7c59') : '#6a523c')
    })
    // Struts keep the walls apart.
    if (q.x % 3 === 0 && q.x > from && q.x < to - 1 && q.y === Math.round(row)) { r(x + 4, y + 2, 5, 20, '#3a2d26'); r(x + 5, y + 2, 3, 19, '#b99a70'); r(x + 5, y + 2, 1, 19, '#dcc296') }
  },
  // Two wheels of a heavy cart, still wet.
  fw_tracks(r, x, y, q) {
    if (!open(q)) return
    const near = nearest(q, 2.4)
    if (near.length) each(q, (i, j, X, Y) => {
      const u = q.x + i / 24 - .5, w = q.y + j / 24 - .5, d = Math.min(...near.map(([a, b]) => seg(u, w, a, b))), e = Math.abs(d - .5)
      if (e < .22 && beyond(q, u, w, d)) return
      if (e < .13) r(x + i, y + j, 2, 2, (X + Y) % 4 < 1 ? '#6b5743' : '#4d3e31'); else if (e < .22 && h2(X, Y, 14) < .6) r(x + i, y + j, 2, 2, '#94795a')
    })
  },
}
