// The ground of the ranch, baked into the terrain: hoof marks, cobbles, cropped and mown grass, the
// wet meadow, and in the west the valley far below. Called once per cell, see index.js.
import { hash3 } from './pix.js'
const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const rgb = c => [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16))
const mix = (a, b, k) => { const q = rgb(b); return '#' + rgb(a).map((v, i) => Math.round(v + (q[i] - v) * k).toString(16).padStart(2, '0')).join('') }
const inOval = (q, cx, cy, a, b) => ((q.x + .5 - cx) / a) ** 2 + ((q.y + .5 - cy) / b) ** 2
const seg = (px, py, [ax, ay], [bx, by]) => { const k = Math.max(0, Math.min(1, ((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2))); return Math.hypot(px - ax - (bx - ax) * k, py - ay - (by - ay) * k) }
// Round the riding paddock and through the gap in the rail to the pasture.
const COURSE = [[25, 33], [19, 34.4], [12.5, 34.6], [11, 36.5], [16, 38.6], [23, 41], [27, 38], [25, 33]]

export const overRoad = ['hoofs', 'ruts', 'cobbles', 'windrose', 'hillsteps', 'hillramp', 'strawbed']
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
  // Two wheel ruts that wander a little apart from the middle of the lane. At the western entrance they
  // look as on the road of the windmill meadow, which arrives there: darker, with a strip of grass
  // between them (mead_ruts in windmill_meadow_ground.js). Both fade into the lane of the ranch.
  ruts(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '=') return
    const near = nearby(q, 2.2)
    if (!near.length) return
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const X = q.x + i / 24 - .5, Y = q.y + j / 24 - .5
      let d = 9
      for (const n of near) d = Math.min(d, seg(X, Y, q.v[n - 1], q.v[n]))
      const west = q.v[0][0] < 3 ? Math.max(0, Math.min(1, (10 - X) / 5)) : 0, as = west > h2(q.x * 12 + i / 2, q.y * 12 + j / 2, 26)
      if (as && d < .19 + h2(q.x * 12 + i / 2, q.y * 12 + j / 2, 27) * .07 && h2(Math.floor(X * 1.1 + 9), 1, 7) < .8) { r(x + i, y + j, 2, 2, ['#8fb552', '#7da347', '#a9c95f'][h2(q.x * 12 + i / 2, q.y * 12 + j / 2, 29) * 3 | 0]); continue }
      if (!west && Math.min(Math.hypot(X - q.v[0][0], Y - q.v[0][1]), Math.hypot(X - q.v.at(-1)[0], Y - q.v.at(-1)[1])) < .7) continue
      const off = d - .5 - Math.sin((X + Y) * .9) * .05
      if (!as && h2(q.x * 3 + (i >> 3), q.y * 3 + (j >> 3), 25) < .16) continue
      if (Math.abs(off) < .075) r(x + i, y + j, 2, 2, as ? off < 0 ? '#a37440' : '#b18249' : off < 0 ? '#a57c50aa' : '#b88d5caa')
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
  // Field stones laid in rings: round the wind rose in the yard, and round the door of the gym.
  cobbles(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '=') return
    const yard = q.y > 15, [cx, cy] = yard ? [29.2, 24.7] : [23.5, 7], TAU = Math.PI * 2
    const worn = (u, v) => { const c = { x: u - .5, y: v - .5 }; return yard ? inOval(c, 28.5, 24.4, 7.8, 3.7) : inOval(c, 23.5, 11.4, 4.2, 1.5) }
    for (let j = 0; j < 24; j++) for (let i = 0; i < 24; i++) {
      const dx = (q.x - cx) * 24 + i + .5, dy = ((q.y - cy) * 24 + j + .5) * 1.25, R = Math.hypot(dx, dy) + Math.sin(Math.atan2(dy, dx) * 5) * 2, ring = Math.floor(R / 7.6), f = R / 7.6 - ring
      const n = Math.max(6, Math.round(ring * 7.6 * TAU / 9.4)), a = (Math.atan2(dy, dx) / TAU + .5 + h2(ring, 3, 31)) * n, col = Math.floor(a) % n, g = a - Math.floor(a)
      const back = ((Math.floor(a) + .5) / n - .5 - h2(ring, 3, 31)) * TAU, mid = (ring + .5) * 7.6, su = cx + Math.cos(back) * mid / 24, sv = cy + Math.sin(back) * mid / 30
      if (h2(ring, col, 4) < Math.max(0, worn(su, sv) - .62) * 2.6 + .02) continue
      const edge = Math.min(f, 1 - f, g, 1 - g), hue = h2(ring, col, 5), [d, m, l] = hue < .2 ? ['#8d7a62', '#c4ad8d', '#ddc9a8'] : hue < .55 ? ['#7d766f', '#aaa297', '#c6beb1'] : ['#857d75', '#b8b0a3', '#d6cec1']
      if (edge < .09 || Math.max(Math.abs(f - .5), Math.abs(g - .5)) > .33 && (f - .5) ** 2 + (g - .5) ** 2 > .3) { r(x + i, y + j, 1, 1, h2(ring, col, 6) < .16 ? '#86a64f' : '#8b7f72dd'); continue }
      // Lit from the upper left.
      const c = Math.cos(back), z = Math.sin(back), light = -((f - .5) * c - (g - .5) * z) * .6 - ((f - .5) * z + (g - .5) * c) * .8
      r(x + i, y + j, 1, 1, light > .24 ? l : light < -.26 ? d : m)
    }
  },
  // A compass laid into the yard: on this farm everybody asks first where the wind comes from.
  windrose(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '=') return
    const [cx, cy, size] = q.v, L = size * 24
    for (let j = 0; j < 24; j++) for (let i = 0; i < 24; i++) {
      const u = (q.x - cx) * 24 + i + .5, v = ((q.y - cy) * 24 + j + .5) * 1.25, R = Math.hypot(u, v)
      if (R > L) continue
      const X = q.x * 24 + i, Y = q.y * 24 + j, crack = h2(X >> 2, Y >> 2, 7) < .06
      let c = R > L - 2 ? '#7a6f66' : R > L - 7 ? ((Math.atan2(v, u) + 4) * 6 | 0) & 1 ? '#c9675a' : '#efe2c4' : R > L - 9 ? '#7a6f66' : h2(X >> 3, Y >> 2, 8) < .5 ? '#d9cbaa' : '#cfc09e'
      // Four long points over four short ones, each with a light and a dark half.
      if (R <= L - 9) for (const [long, turn, hues] of [[.62, Math.PI / 4, ['#8fb0bd', '#64899a']], [.93, 0, ['#d9786a', '#a84b44']]]) for (let k = 0; k < 4; k++) {
        const a = turn + k * Math.PI / 2, along = u * Math.cos(a) + v * Math.sin(a), side = -u * Math.sin(a) + v * Math.cos(a), reach = (L - 9) * long, wide = (L - 9) * .2
        if (along < 0 || Math.abs(side) > (along < wide ? along : wide * (reach - along) / (reach - wide))) continue
        c = Math.abs(side) < .7 ? '#6d5148' : hues[side < 0 ? 0 : 1]
      }
      if (R < 5) c = R < 3.4 ? '#f2cf6a' : '#6d5148'
      r(x + i, y + j, 1, 1, c); if (crack) r(x + i, y + j, 1, 1, '#6d5f5633')
    }
  },
  // Light on the edge of a terrace, shade at its foot: v lists the cells of its walls.
  terrace(r, x, y, q) {
    if (!'.,='.includes(q.rows[q.y][q.x])) return
    const walls = q.v.filter(([a, b]) => a === q.x && Math.abs(b - q.y) < 4), goes = (a, b) => q.v.some(w => w[0] === a && w[1] === b)
    for (const [, b] of walls) { const west = goes(q.x - 1, b), east = goes(q.x + 1, b); for (let j = 0; j < 24; j += 2) {
      const d = q.y * 24 + j - (b * 24 + 21), dark = d >= -2 && d < 34 ? 1 - d / 34 : 0, light = d < -34 && d > -78 ? 1 + (d + 34) / 44 : 0
      if (dark || light) for (let i = 0; i < 24; i += 2) if (h2(q.x * 12 + i / 2, q.y * 12 + j / 2, 27) < (dark ? dark * 1.3 : light * .8) * Math.min(1, west ? 1 : i / 20, east ? 1 : (24 - i) / 20)) r(x + i, y + j, 2, 2, dark ? '#2f5f4644' : '#e6f3a64a')
    } }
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
  // Grass bitten short. Thistles, which nobody wants, come in patches.
  cropped(r, x, y, q) {
    for (let k = 0; k < 7; k++) { const a = x + q.n(k) * 21, b = y + q.n(k + 9) * 22; r(a, b, 2 + (k & 1), 1, k % 3 ? '#a9ce76' : '#7fa952') }
    const patch = Math.sin(q.x * .83 + q.y * .41 + 2) + Math.sin(q.y * .97 - q.x * .37) - 1.05
    for (let k = 0; k < 3; k++) if (patch > 0 && q.n(k + 20) < patch * .8) {
      const a = x + 2 + Math.floor(q.n(k + 30) * 19), b = y + 9 + Math.floor(q.n(k + 34) * 13), h = 3 + Math.floor(q.n(k + 38) * 5)
      r(a, b - h, 1, h + 1, '#4f7d4a'); r(a - 2, b - 2, 2, 1, '#5f8f55'); if (h > 4) r(a + 1, b - 3, 2, 1, '#5f8f55'); r(a - 1, b - h - 2, 3, 2, '#b07ac8'); r(a - (k & 1), b - h - 3, 2, 1, '#d6a6e6')
    }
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
  // Raked sand round the post of the ring, with a line of lime and the circle the ponies walk.
  arena(r, x, y, q) {
    if (!'.,#'.includes(q.rows[q.y][q.x])) return
    const [cx, cy, a, b] = q.v
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const X = q.x * 12 + i / 2, Y = q.y * 12 + j / 2, u = (q.x + i / 24 - cx - .5) / a, v = (q.y + j / 24 - cy - .5) / b, e = Math.hypot(u, v), n = h2(X, Y, 26), turn = Math.atan2(v, u)
      if (e > 1 + (h2(X >> 1, Y >> 1, 27) - .5) * .16) continue
      let c = n < .12 ? '#c9a873' : n > .9 ? '#f3e0b4' : '#e2c893'
      if ((e * 26 | 0) % 3 === 0 && n < .7) c = '#d3b681'
      if (Math.abs(e - .56) < .1 && n < .55) c = '#b8955f'
      if (Math.abs(e - .84) < .028 && Math.sin(turn * 14) > -.55) c = '#fff8e6'
      r(x + i, y + j, 2, 2, c)
    }
  },
  herbsoil(r, x, y, q) { for (let k = 0; k < 3; k++) { const a = x + q.n(k) * 12, b = y + 2 + k * 7, w = 8 + q.n(k + 5) * 5; r(a, b + 1, w, 5, '#7d7468'); r(a, b, w, 5, '#b9b0a0'); r(a, b, w, 1, '#d8d0c0') } },
  // Where the marsh comes together: one clear shallow pool, lilies on it and mud round it.
  reedpool(r, x, y, q) {
    if (!'.,#'.includes(q.rows[q.y][q.x])) return
    const [cx, cy, a, b] = q.v
    for (let j = 0; j < 24; j += 1) for (let i = 0; i < 24; i += 2) {
      const X = q.x * 24 + i, Y = q.y * 24 + j, u = (X / 24 - cx - .5) / a, v = (Y / 24 - cy - .5) / b, turn = Math.atan2(v, u), e = Math.hypot(u, v) / (1 + .13 * Math.sin(turn * 3 + 1) + .07 * Math.sin(turn * 5))
      if (e > 1.16 || e > 1.06 && h2(X >> 1, Y, 28) < .5) continue
      const wave = Math.sin(X * .06 + Math.sin(Y * .4)) + Math.sin(Y * .7 + X * .02)
      r(x + i, y + j, 2, 1, e > 1 ? '#6f7f4c' : e > .94 ? '#3f7480' : v < -.5 && e > .8 ? '#4a8794' : wave > 1.5 ? '#c4ecf0' : e < .55 ? '#5ba9b9' : '#74bdc6')
    }
    for (const [u, v, s] of [[-1.5, .3, 4], [-1.1, .55, 3], [1.4, -.4, 4], [1.8, 0, 3], [.3, .7, 3]]) { const X = Math.round((cx + .5 + u - q.x) * 24), Y = Math.round((cy + .5 + v - q.y) * 24); if (X > 3 && X < 21 && Y > 3 && Y < 21) { r(x + X - s, y + Y, s * 2, 3, '#4f8f52'); r(x + X - s + 1, y + Y - 1, s * 2 - 3, 4, '#79b35f'); r(x + X + 1, y + Y, 2, 1, '#74bdc6'); if (s > 3) { r(x + X - 2, y + Y - 3, 3, 3, '#f6b8c8'); r(x + X - 1, y + Y - 4, 1, 2, '#fff2f4') } } }
  },
  // Towards the lake the ground gets darker and soaks: sedge, marsh marigolds, and puddles that are
  // seldom, never of one size, and more frequent near the pools.
  marsh(r, x, y, q) {
    const wet = Math.min(1, Math.max(0, (q.x - 46) / 12) + (q.y > 35 ? .25 : 0)), road = q.rows[q.y][q.x] === '='
    if (road) return
    for (let k = 0; k < 6; k++) if (q.n(k) < wet) r(x + q.n(k + 7) * 20, y + q.n(k + 14) * 21, 4, 2, '#5f9a5a66')
    const low = Math.sin(q.x * .9 + 1) + Math.sin(q.y * .7 + q.x * .3)
    if (low > .7 && q.n(21) < wet * .28) {
      // A puddle: a dark rim, water, a piece of sky.
      const w = 3 + q.n(22) ** 2 * 10, h = 1.6 + w * .22 + q.n(23), a = x + 12 + (q.n(35) - .5) * (20 - w * 1.6), b = y + 12 + (q.n(36) - .5) * 12
      for (let j = -Math.ceil(h) - 1; j <= h + 1; j++) { const k = Math.sqrt(Math.max(0, 1 - (j / (h + 1.2)) ** 2)) * (w + 2), m = Math.sqrt(Math.max(0, 1 - (j / h) ** 2)) * w; if (k > 1) r(Math.round(a - k), Math.round(b + j), Math.round(k * 2), 1, '#5f8a55'); if (Math.abs(j) < h && m > 1) r(Math.round(a - m), Math.round(b + j), Math.round(m * 2), 1, j < -h * .3 ? '#4f8f9c' : '#6fb4bf') }
      if (w > 5) r(a - 3, b - 1, 6, 1, '#cdeef2'); r(a + 1, b + 1, 3, 1, '#a5dbe2')
    }
    else if (q.n(24) < wet * .6) { const a = x + 5 + q.n(25) * 12, b = y + 14 + q.n(26) * 6, s = 2 + Math.floor(q.n(37) * 3); for (let k = -s; k <= s; k++) { r(a + k, b - 7 + Math.abs(k), 1, 7 - Math.abs(k), k & 1 ? '#4f8a52' : '#8db85e'); r(a + k + (k > 0 ? 1 : k < 0 ? -1 : 0), b - 9 + Math.abs(k), 1, 3, '#a9cf72') } }
    if (q.n(27) < wet * (low > .3 ? .5 : .08)) { const a = x + 4 + q.n(28) * 14, b = y + 5 + q.n(29) * 13; for (const [i, j] of [[0, 0], [4, 2]]) { r(a + i - 1, b + j, 3, 3, '#ffd23f'); r(a + i, b + j + 1, 1, 1, '#e08a2a'); r(a + i, b + j + 3, 1, 2, '#4f8a45') } }
  },
  // Beyond the wall the hill breaks off: turf, a rock face, and far below the windmill meadow.
  valley(r, x, y, q) {
    const X0 = (q.x - q.x0) * 24, Y0 = (q.y - q.y0) * 24
    for (let j = 0; j < 24; j++) for (let i = 0; i < 24; i++) r(x + i, y + j, 1, 1, below(X0 + i, Y0 + j, (q.x1 - q.x0 + 1) * 24))
  },
}

// ---- The valley, one colour per pixel; X and Y from its upper left corner ----
const wave = (v, ...f) => f.reduce((s, [k, a, o = 0]) => s + Math.sin(v * k + o) * a, 0)
// The river comes out of the shade of the cliff, passes the village and widens to a lake.
export const river = Y => 74 + wave(Y, [.021, 30, 1.6], [.047, 9, .4])
const LAKE = [66, 372, 50, 34]
// Far woods as round crowns: x, y, radius.
const WOODS = []
for (const [cx, cy, n, a, b] of [[22, 96, 16, 24, 12], [146, 92, 9, 14, 20], [134, 214, 20, 24, 18], [18, 236, 14, 18, 22], [30, 318, 13, 24, 11], [140, 318, 16, 20, 20], [120, 430, 18, 40, 16], [20, 430, 14, 22, 18], [96, 164, 5, 12, 5]])
  for (let i = 0; i < n; i++) { const t = h2(i, cx, 41) * 6.28, k = Math.sqrt(h2(i, cy, 42)); WOODS.push([cx + Math.cos(t) * a * k, cy + Math.sin(t) * b * k, 4 + h2(i, cx + cy, 43) * 3.5]) }
for (let i = 0; i < 26; i++) { const Y = 78 + i * 11; WOODS.push([river(Y) + (i & 1 ? 11 : -11) + h2(i, 1, 44) * 4, Y, 2.2 + h2(i, 2, 44) * 1.6]) }
WOODS.sort((a, b) => a[1] - b[1])
// Roofs of the village on both banks: x, y, half width, colour.
const ROOFS = [[104, 128, 6, 0], [120, 134, 5, 1], [92, 144, 5, 2], [112, 148, 7, 0], [128, 152, 5, 2], [100, 160, 5, 1], [118, 166, 6, 0], [30, 158, 5, 0], [42, 170, 6, 1], [26, 178, 5, 2], [138, 278, 5, 0], [62, 286, 5, 1]]
export const WINDOWS = ROOFS.map(([a, b]) => [a, b + 3])
const RED = ['#d9775c', '#c98a4c', '#8a9fb4'], SHADE = ['#b0523f', '#a06a35', '#677d94']
// The edge of the hill, and where the rock ends and the far land begins: below and left of it.
const lipAt = X => 9 + wave(X, [.09, 3], [.23, 1.6, 2]), sideAt = (Y, wide) => wide - 8 + wave(Y, [.05, 4], [.17, 2, 1])
export const footAt = X => lipAt(X) + 34 + wave(X, [.07, 6, 1], [.21, 3]), wallAt = (Y, wide) => sideAt(Y, wide) - 15 - wave(Y, [.06, 3], [.21, 2, 1])
function below(X, Y, wide) {
  const lip = lipAt(X), side = sideAt(Y, wide), n = h2(X, Y, 45), n2 = h2(X >> 1, Y >> 1, 46)
  if (Y < lip || X > side) return Y > lip - 2 && X <= side || X < side + 2 && Y >= lip ? '#6f9448' : n2 < .2 ? '#a9cf72' : n2 < .35 ? '#7fa653' : '#93bc61'
  // The rock right below the turf, in broken layers; grass keeps a hold on some ledges.
  const foot = footAt(X), wall = wallAt(Y, wide)
  if (Y < foot || X > wall) {
    const d = Y < foot ? Y - lip : (side - X) * 2.2, bed = Y < foot ? Y + wave(X, [.05, 3], [.4, .8]) : Y + wave(X, [.3, 2]), layer = Math.floor(bed / 7), crack = h2((X + layer * 5) >> 3, layer, 47)
    if (d < 4) return '#4f6b3c'
    if (h2(X >> 3, layer, 48) < .16 && bed % 7 < 3) return n < .5 ? '#86a64f' : '#6f9448'
    if (bed % 7 < 1.3) return '#d3c6b0'
    if ((X + layer * 5) % 8 < 1 && crack < .6) return '#5f5752'
    const t = d / 34 + (crack - .5) * .5; return t < .3 ? '#b3a591' : t < .75 ? '#968a7c' : '#776d68'
  }
  // Far things: small, pale, and lit from the upper left.
  const shade = Y < foot + 26 - X * .05 || X > wall - 8 - (Y % 90) * .04, haze = c => mix(shade ? mix(c, '#4d6f86', .34) : c, '#dcecef', .13 + .1 * Math.sin(Y * .02 + 1) + (Y > 300 ? .06 : 0))
  for (const [a, b, w, k] of ROOFS) {
    const u = X - a, v = Y - b
    if (Math.abs(u) <= w && v >= -5 && v <= 1) { if (Math.abs(u) <= w - (v < -2 ? 2 : 0)) return haze(v < -2 ? RED[k] : SHADE[k]) }
    if (Math.abs(u) <= w - 1 && v > 1 && v <= 5) return haze(Math.abs(u - 1) < 1 && v > 2 ? '#7a5a4a' : u < 1 ? '#f8efdc' : '#dccdb4')
    if (u > 0 && u <= w + 4 && v > 4 && v <= 6) return haze('#7f9f72')
  }
  let crown = null
  for (const w of WOODS) { const u = X - w[0], v = (Y - w[1]) * 1.15; if (u * u + v * v < w[2] * w[2]) crown = [u / w[2], v / w[2], w] }
  if (crown) { const l = -crown[0] * .5 - crown[1] * .8 + (n2 - .5) * .7, warm = h2(crown[2][0] | 0, 1, 49) < .16; return haze(l > .42 ? (warm ? '#f0b45c' : '#a9cc7c') : l > -.15 ? (warm ? '#dc8f48' : '#7fae6b') : warm ? '#a9643c' : '#527f5c') }
  for (const w of WOODS) { const u = X - w[0] - 3, v = (Y - w[1] - w[2] * .7) * 2; if (u * u + v * v < w[2] * w[2]) return haze('#7f9f68') }
  const bank = Math.abs(X - river(Y)), half = 4 + Y * .008, lake = ((X - LAKE[0]) / LAKE[2]) ** 2 + ((Y - LAKE[1]) / LAKE[3]) ** 2 + wave(Math.atan2(Y - LAKE[1], X - LAKE[0]), [3, .1], [5, .06])
  if (lake < 1 || bank < half && Y < LAKE[1]) return haze(lake < .7 || bank < half - 2 ? (wave(Y, [.9, 1, X * .08]) > .86 && n2 < .6 ? '#f4fdff' : lake < .45 ? '#69b4d0' : '#86cadd') : '#5b9fb8')
  if (lake < 1.13 || bank < half + 1.5 && Y < LAKE[1]) return haze('#d9cfa0')
  // A white road from the foot of the hill through the village and over the bridge.
  const road = Math.abs(Y - 156 - wave(X, [.05, 7, 1], [.11, 2])), lane = Math.abs(X - 146 - wave(Y, [.03, 9], [.08, 3]))
  if (road < 1.7 || lane < 1.5 && Y > 150) return haze('#f0e3c0')
  // Fields of every size, following the river; hedges are rows of dots.
  const s = X * .95 + Y * .22 + wave(Y, [.03, 9]), v = Y + wave(X, [.035, 11], [.09, 2]), row = Math.floor(v / 25), long = 26 + h2(row, 1, 50) * 26, col = Math.floor(s / long), fs = s - col * long, fv = v - row * 25
  if ((fs < 1.6 || fv < 1.6) && h2((X + Y) >> 1, row + col, 51) < .72) return haze(n < .4 ? '#6d9a63' : '#86ae70')
  const kind = Math.floor(h2(col, row, 52) * 7), line = Math.floor(h2(col, row, 53) < .5 ? v : s)
  const c = [['#c3dc8c', '#b4d07e'], ['#f0d98a', '#e2c672'], ['#aed08a', '#9fc47c'], ['#dfe6a2', '#d0da90'], ['#e9c98c', '#d6b276'], ['#b9d99a', '#a9cc8a'], ['#cfe39a', '#c0d78a']][kind]
  if (kind === 6 && n2 < .06) return haze('#ffffff')
  return haze(line % 4 < 1 || n < .07 ? c[1] : c[0])
}
