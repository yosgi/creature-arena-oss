// The ground of the ranch, baked into the terrain: hoof marks, cobbles, cropped and mown grass, the
// wet meadow, and in the west the valley far below. Called once per cell, see index.js.
import { hash3 } from './pix.js'
const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const inOval = (q, cx, cy, a, b) => ((q.x + .5 - cx) / a) ** 2 + ((q.y + .5 - cy) / b) ** 2
const seg = (px, py, [ax, ay], [bx, by]) => { const k = Math.max(0, Math.min(1, ((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2))); return Math.hypot(px - ax - (bx - ax) * k, py - ay - (by - ay) * k) }
// Round the riding paddock and through the gap in the rail to the pasture.
const COURSE = [[25, 33], [19, 34.4], [12.5, 34.6], [11, 36.5], [16, 38.6], [23, 41], [27, 38], [25, 33]]

export const overRoad = ['hoofs', 'ruts', 'cobbles', 'hillsteps', 'hillramp', 'strawbed']
// The part of a long line that can touch this cell, with its share of the length.
const nearby = (q, reach) => { const list = []; q.v.forEach((p, i) => { if (i && Math.abs(p[0] - q.x - .5) < reach && Math.abs(p[1] - q.y - .5) < reach) list.push(i) }); return list }

export default {
  // Lanes do not stop at a kerb: crumbs of earth and bald spots thin out into the grass.
  fray(r, x, y, q) {
    if (!'.,#'.includes(q.rows[q.y][q.x])) return
    const lanes = []
    for (let j = -1; j < 2; j++) for (let i = -1; i < 2; i++) if (q.rows[q.y + j]?.[q.x + i] === '=') lanes.push([i * 24, j * 24])
    if (!lanes.length) return
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const d = Math.min(...lanes.map(([a, b]) => Math.hypot(Math.max(a - i, 0, i - a - 22), Math.max(b - j, 0, j - b - 22))))
      const X = q.x * 12 + i / 2, Y = q.y * 12 + j / 2, blot = h2(X >> 2, Y >> 1, 21) * .6 + h2(X, Y, 22) * .4
      if (blot > .3 + d / 26) r(x + i, y + j, 2, 2, blot > .62 ? '#d9b888' : '#c7ab72cc')
    }
  },
  // A path nobody laid: worn by the same feet every day, narrower and fainter to its end.
  footpath(r, x, y, q) {
    if (!'.,'.includes(q.rows[q.y][q.x])) return
    const near = nearby(q, 1.9)
    if (!near.length) return
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const X = q.x + i / 24, Y = q.y + j / 24
      let d = 9, k = 0
      for (const n of near) { const e = seg(X - .5, Y - .5, q.v[n - 1], q.v[n]); if (e < d) { d = e; k = n / q.v.length } }
      const wide = .56 - k * .34, a = h2(q.x * 12 + i / 2, q.y * 12 + j / 2, 24)
      if (d < wide * (.55 + a * .75)) r(x + i, y + j, 2, 2, (a < .35 ? '#c9a873' : a < .75 ? '#d6b583' : '#b8b06c') + (d < wide * .5 ? 'dd' : '99'))
    }
  },
  // Two wheel ruts that wander a little apart from the middle of the lane.
  ruts(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '=') return
    const near = nearby(q, 2.2)
    if (!near.length) return
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const X = q.x + i / 24 - .5, Y = q.y + j / 24 - .5
      let d = 9
      for (const n of near) d = Math.min(d, seg(X, Y, q.v[n - 1], q.v[n]))
      if (Math.min(Math.hypot(X - q.v[0][0], Y - q.v[0][1]), Math.hypot(X - q.v.at(-1)[0], Y - q.v.at(-1)[1])) < .7) continue
      const off = d - .5 - Math.sin((X + Y) * .9) * .05
      if (h2(q.x * 3 + (i >> 3), q.y * 3 + (j >> 3), 25) < .16) continue
      if (Math.abs(off) < .075) r(x + i, y + j, 2, 2, off < 0 ? '#a57c50aa' : '#b88d5caa')
      else if (off > 0 && off < .15) r(x + i, y + j, 2, 2, '#ecd2a0aa')
    }
  },
  // What is left where reeds were cut: rows of pale stumps, and trodden stalks.
  stubble(r, x, y, q) {
    if (!'.,'.includes(q.rows[q.y][q.x])) return
    for (let k = 0; k < 9; k++) if (q.n(k + 50) < q.k * .9) { const a = x + 1 + (k % 3) * 8 + q.n(k) * 4, b = y + 6 + (k / 3 | 0) * 8 + q.n(k + 10) * 2; r(a, b - 3, 1, 4, '#b9a860'); r(a + 2, b - 4, 1, 5, '#d8c67c'); r(a + 2, b - 4, 1, 1, '#f3e7ae') }
    if (q.n(30) < q.k * .5) { const a = x + q.n(31) * 14, b = y + 4 + q.n(32) * 16; r(a, b, 9, 1, '#d8c67c'); r(a + 2, b + 1, 7, 1, '#a8954e') }
  },
  // Pairs of small crescents, a wheel rut, a pebble: only where people and animals walk.
  hoofs(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '=') return
    for (let k = 0; k < 4; k++) if (q.n(k) < .5) { const a = x + 2 + Math.floor(q.n(k + 5) * 17), b = y + 2 + Math.floor(q.n(k + 11) * 18); r(a, b, 1, 3, '#a47c4e88'); r(a + 1, b - 1, 1, 2, '#a47c4e88'); r(a + 3, b - 1, 1, 2, '#a47c4e88'); r(a + 4, b, 1, 3, '#a47c4e88'); r(a + 1, b + 3, 3, 1, '#f0d9ac88') }
    if (q.n(20) < .16) { const a = x + 4 + q.n(21) * 14, b = y + 5 + q.n(22) * 12; r(a, b, 4, 3, '#8d8478'); r(a, b, 3, 1, '#c7beae') }
    for (const [dx, dy, a, b, w, h] of [[0, -1, 0, 0, 24, 3], [0, 1, 0, 20, 24, 3]]) if ('.,'.includes(q.rows[q.y + dy]?.[q.x + dx])) for (let i = 1; i < 23; i += 3) if (q.n(i + 30 + dy) < .55) r(x + i, y + b + (dy > 0 ? -1 : 1) + Math.floor(q.n(i + 60) * 2), 1, 3, q.n(i + 90) < .5 ? '#6f9a4a' : '#8fbc5c')
  },
  cobbles(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '=') return
    const inPlace = (X, Y) => { const c = { x: X / 3 - .3, y: Y / 3 - .2 }; return Math.min(inOval(c, 28.5, 24.4, 7.8, 3.7), inOval(c, 23.5, 11.4, 4.2, 1.5)) }
    const cut = (X, Y) => h2(X, Y, 4) < Math.max(0, inPlace(X, Y) - .6) * 2.6 + .03
    for (let row = 0; row < 3; row++) for (let i = 0; i < 3; i++) {
      const X = q.x * 3 + i, Y = q.y * 3 + row
      if (cut(X, Y)) continue
      // Rounded stones, laid in rows that are shifted by half a stone; they never leave their cell.
      const shift = Y & 1 ? 2 : 0, a = x + i * 8 + (i ? shift - 1 : 0), w = (i === 2 ? 24 : i * 8 + 8 + shift - 1) - (a - x) - 1, b = y + row * 8, tall = 7 - (h2(X, Y, 3) < .3 ? 1 : 0)
      const [d, m, l] = h2(X, Y, 5) < .2 ? ['#8d7a62', '#c4ad8d', '#ddc9a8'] : h2(X, Y, 5) < .5 ? ['#7d766f', '#aaa297', '#c6beb1'] : ['#857d75', '#b8b0a3', '#d6cec1']
      if (!cut(X, Y + 1) && !cut(X + 1, Y)) r(a, b, w + 1, 8, '#8d8174bb')
      r(a + 1, b, w - 2, tall, d); r(a, b + 1, w, tall - 2, d); r(a + 1, b, w - 3, tall - 1, m); r(a, b + 1, w - 1, tall - 3, m); r(a + 1, b, w - 3, 1, l); r(a, b + 1, 1, 2, l)
      if (h2(X, Y, 6) < .12) r(a + 2, b + tall, 3, 1, '#86a64f')
    }
  },
  // Three broad stones per cell, with the shade of the next one.
  hillsteps(r, x, y, q) {
    const a = q.x === q.x0 ? 2 : 0, b = q.x === q.x1 ? 2 : 0
    r(x + a, y, 24 - a - b, 24, '#6f665f')
    for (let k = 0; k < 3; k++) { const v = y + k * 8, c = ['#d8d0c0', '#c4bba9', '#aea594'][k]; r(x + a, v, 24 - a - b, 6, c); r(x + a, v, 24 - a - b, 1, '#efe8d8'); if (q.n(k) < .6) r(x + a + 3 + q.n(k + 4) * 14, v + 1, 1, 5, '#857b6e'); if (q.n(k + 9) < .4) r(x + a + q.n(k + 12) * 18, v + 5, 3, 2, '#86a64f') }
  },
  hillramp(r, x, y, q) { if (q.rows[q.y][q.x] === '=') for (const k of [4, 15]) { r(x, y + k + 3, 24, 2, '#a07a4e88'); r(x, y + k, 24, 3, '#8a5f40'); r(x, y + k, 24, 1, '#c79a66'); if (q.n(k) < .5) r(x + q.n(k + 1) * 20, y + k, 2, 3, '#6d4a34') } },
  // Hill grass, combed by the wind: every blade leans east.
  hillside(r, x, y, q) {
    for (let k = 0; k < 3; k++) if (q.n(k) < .55) { const a = x + 1 + q.n(k + 4) * 17, b = y + 6 + q.n(k + 9) * 15; for (let i = 0; i < 3; i++) { r(a + i * 2, b, 1, 2, '#6f9d4b'); r(a + 1 + i * 2, b - 2, 2, 2, '#a9cf72'); r(a + 3 + i * 2, b - 3, 2, 1, '#c4e08a') } }
    if (q.n(30) < .2) { const a = x + 5 + q.n(31) * 12, b = y + 8 + q.n(32) * 9, c = ['#fffaf0', '#c3a5e8', '#ffd95a'][q.n(33) * 3 | 0]; for (const [i, j] of [[0, 0], [5, 2], [2, 5]]) { r(a + i, b + j + 2, 1, 3, '#4f8a45'); r(a + i - 1, b + j, 3, 2, c); r(a + i, b + j, 1, 1, '#f0a03a') } }
  },
  // Grass bitten short, with the odd thistle nobody wants.
  cropped(r, x, y, q) {
    for (let k = 0; k < 7; k++) { const a = x + q.n(k) * 21, b = y + q.n(k + 9) * 22; r(a, b, 2 + (k & 1), 1, k % 3 ? '#a9ce76' : '#7fa952') }
    if (q.n(20) < .045) { const a = x + 8 + q.n(21) * 8, b = y + 14; r(a, b - 5, 1, 7, '#4f7d4a'); r(a - 2, b - 2, 2, 1, '#5f8f55'); r(a + 1, b - 1, 3, 1, '#5f8f55'); r(a - 1, b - 8, 3, 3, '#b07ac8'); r(a - 1, b - 9, 3, 1, '#d6a6e6') }
    if (q.n(24) < .16) { const a = x + 4 + q.n(25) * 14, b = y + 6 + q.n(26) * 12; for (const [i, j] of [[0, 0], [3, 1], [1, 3]]) r(a + i, b + j, 2, 2, '#6a4f3a') }
  },
  strawbed(r, x, y, q) { for (let k = 0; k < 9; k++) if (q.n(k + 40) < .7 * Math.max(.35, q.k)) { const a = x + q.n(k) * 19, b = y + 1 + q.n(k + 12) * 21; if (k % 3) r(a, b, 5, 1, k % 2 ? '#e9c765' : '#c79a3e'); else { r(a, b, 1, 3, '#d6ad4a'); r(a + 1, b + 2, 2, 1, '#f3dc8a') } } },
  // Mown in lanes: a light and a dark stripe, cut hay lying in rows.
  swaths(r, x, y, q) {
    if (!'.,'.includes(q.rows[q.y][q.x])) return
    // The stripes end raggedly and fade at the rim of the meadow.
    const rim = Math.min(q.x - q.x0, q.x1 - q.x, q.y - q.y0 + 1, q.y1 - q.y + 1), hue = q.y & 1 ? '#86b054' : '#bdd982'
    if (rim >= 0) for (let i = 0; i < 24; i += 3) { const X = q.x * 24 + i, a = Math.floor(h2(X, q.y, 11) * 4), b = Math.floor(h2(X, q.y, 12) * 4); r(x + i, y + a, 3, 24 - a - b, hue + (rim < 1 ? '1c' : '38')) }
    for (let i = 0; i < 24; i += 2) { const X = q.x * 24 + i, b = y + 9 + Math.round(Math.sin(X * .045 + q.y) * 2); if (h2(X, q.y, 3) < .8) { r(x + i, b + Math.floor(h2(X, q.y, 4) * 3), 4, 1, h2(X, q.y, 5) < .5 ? '#e6cf78' : '#c2a452'); r(x + i, b + 4, 2, 1, '#a98f4688') } }
    if (q.n(3) < .2) for (let i = 0; i < 4; i++) r(x + 3 + i * 5, y + 18 + (i & 1) * 2, 1, 2, '#6f9a4a')
  },
  // Turf torn by hooves along the course of the ride.
  tracks(r, x, y, q) {
    for (let j = 0; j < 24; j += 3) for (let i = 0; i < 24; i += 3) {
      const X = q.x + i / 24, Y = q.y + j / 24, d = Math.min(...COURSE.slice(1).map((p, n) => seg(X, Y, COURSE[n], p)))
      if (d < .62 + (h2(q.x * 8 + i, q.y * 8 + j, 4) - .5) * .5) r(x + i, y + j, 3, 3, h2(q.x * 8 + i, q.y * 8 + j, 6) < .5 ? '#c9aa78cc' : '#b8955fbb')
    }
    if (q.n(1) < .3) { const a = x + 4 + q.n(2) * 14, b = y + 5 + q.n(3) * 13; r(a, b, 1, 3, '#7a5a3c88'); r(a + 4, b, 1, 3, '#7a5a3c88'); r(a + 1, b - 1, 3, 1, '#7a5a3c88') }
  },
  herbsoil(r, x, y, q) { for (let k = 0; k < 3; k++) { const a = x + q.n(k) * 12, b = y + 2 + k * 7, w = 8 + q.n(k + 5) * 5; r(a, b + 1, w, 5, '#7d7468'); r(a, b, w, 5, '#b9b0a0'); r(a, b, w, 1, '#d8d0c0') } },
  // Towards the lake the ground gets darker and soaks: sedge, puddles, marsh marigolds.
  marsh(r, x, y, q) {
    const wet = Math.min(1, Math.max(0, (q.x - 46) / 12) + (q.y > 35 ? .25 : 0)), road = q.rows[q.y][q.x] === '='
    if (road) return
    for (let k = 0; k < 6; k++) if (q.n(k) < wet) r(x + q.n(k + 7) * 20, y + q.n(k + 14) * 21, 4, 2, '#5f9a5a66')
    if (q.n(21) < wet * .17) {
      // A puddle: a dark rim, water, a piece of sky.
      const a = x + 12, b = y + 12, w = 7 + q.n(22) * 5, h = 3 + q.n(23) * 2.5
      for (let j = -Math.ceil(h) - 1; j <= h + 1; j++) { const k = Math.sqrt(Math.max(0, 1 - (j / (h + 1.2)) ** 2)) * (w + 2), m = Math.sqrt(Math.max(0, 1 - (j / h) ** 2)) * w; if (k > 1) r(Math.round(a - k), b + j, Math.round(k * 2), 1, '#5f8a55'); if (Math.abs(j) < h && m > 1) r(Math.round(a - m), b + j, Math.round(m * 2), 1, j < -h * .3 ? '#4f8f9c' : '#6fb4bf') }
      r(a - 3, b - 1, 6, 1, '#cdeef2'); r(a + 1, b + 1, 4, 1, '#a5dbe2')
    }
    else if (q.n(24) < wet * .6) { const a = x + 5 + q.n(25) * 12, b = y + 14 + q.n(26) * 6; for (let k = -3; k <= 3; k++) { r(a + k, b - 7 + Math.abs(k), 1, 7 - Math.abs(k), k & 1 ? '#4f8a52' : '#8db85e'); r(a + k + (k > 0 ? 1 : k < 0 ? -1 : 0), b - 9 + Math.abs(k), 1, 3, '#a9cf72') } }
    if (q.n(27) < wet * .3) { const a = x + 4 + q.n(28) * 14, b = y + 5 + q.n(29) * 13; for (const [i, j] of [[0, 0], [4, 2]]) { r(a + i - 1, b + j, 3, 3, '#ffd23f'); r(a + i, b + j + 1, 1, 1, '#e08a2a'); r(a + i, b + j + 3, 1, 2, '#4f8a45') } }
  },
  // Beyond the wall the hill drops: hedged fields, a brook and woods, small and pale with distance.
  valley(r, x, y, q) {
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const X = q.x * 24 + i, Y = (q.y - q.y0) * 24 + j, edge = (q.x1 + 1) * 24 - X + Math.sin(Y * .07) * 5 + Math.sin(Y * .19) * 3, top = Y + Math.sin(X * .09) * 5
      if (Math.min(edge, top) < 17) { r(x + i, y + j, 2, 2, Math.min(edge, top) < 5 ? '#93bc61' : h2(X >> 1, Y >> 2, 3) < .4 ? '#6f9448' : '#7fa653'); continue }
      if (Math.min(edge, top) < 25) { r(x + i, y + j, 2, 2, h2(X >> 2, Y >> 2, 4) < .5 ? '#8f8a80' : '#77736d'); continue }
      const s = X * .8 + Y * .35, w = Y * .9 - X * .3, a = Math.floor(s / 26 + Math.sin(w * .02)), b = Math.floor(w / 19), fs = s / 26 + Math.sin(w * .02) - a, fw = w / 19 - b
      const brook = Math.abs(X - 46 - Math.sin(Y * .035) * 22 - Math.sin(Y * .011) * 14)
      let c = ['#c9d79a', '#b4cf98', '#dccf94', '#a9c79a', '#d3dca6', '#bcd3a4'][Math.floor(h2(a, b, 6) * 6)]
      if (((h2(a, b, 7) < .5 ? w : s) | 0) % 5 === 0) c = '#b7c893'
      if (fs < .07 || fw < .1) c = '#8fb08c'
      if (h2(a, b, 8) < .16 && h2(X >> 2, Y >> 2, 5) < .75) c = h2(X >> 1, Y >> 1, 2) < .5 ? '#86a98c' : '#9cbb98'
      if (brook < 3) c = brook < 1.6 ? '#b4dde6' : '#93bfae'
      r(x + i, y + j, 2, 2, c)
    }
  },
}
