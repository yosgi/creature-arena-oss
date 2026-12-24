// Furniture with height: a top seen from above, a front and a shadow, in the palette and with the
// outline of the things outdoors. Origin: the middle of the front edge on the floor, up is negative.
// PIECES[kind] = (p, o) => paint, with o the options given in the room. Every option has a default,
// so a room only names what is its own: { w, h, deep, hex, ... }. SIZE says how much paper a piece
// needs. Pure code without a page.
import { Pix, K, clamp, hash3, bayer, rng, WOOD, DARK, GREY, STONE, CREAM, RED, BLUE, GOLD, LEAF, IRON, TAN } from '../maps/pix.js'

const BRASS = '#cf9a3f', LINEN = '#efe3cb', CRUST = '#d08b3f', BRICK = '#b4644a'
export { Pix, K, clamp, hash3, bayer, rng, WOOD, DARK, GREY, STONE, CREAM, RED, BLUE, GOLD, LEAF, IRON, TAN, BRASS, LINEN, CRUST, BRICK }
export const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }

// ---- Parts ----
// Boards seen from above, lit from the upper left. along: the boards run from left to right.
export function board(p, x, y, w, h, hex, { v = 4, step = 5, along = true, seed = 1 } = {}) {
  const R = K(hex)
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    const a = along ? j : i, b = along ? i : j, k = a / step | 0, e = a % step
    let c = v + (hash3(k, 1, seed) < .3 ? -.6 : 0) - (hash3(b >> 2, a, seed + 3) < .12 ? 1 : 0)
    if (e === step - 1 && a < (along ? h : w) - 1) c -= 1.2
    if (j === 0 || i === 0) c += .6
    p.set(x + i, y + j, R[clamp(Math.round(c), 0, 5)])
  }
}
// A block of wood: top `deep` high above a front `h` high that stands on y. The top juts out by `lip`.
export function block(p, x, y, w, h, deep, hex, { lip = 1, front = hex, seed = 1, step = 5, plain } = {}) {
  board(p, x, y - h, w, h, front, { v: 3, step: 6, along: false, seed })
  for (let i = 0; i < w; i++) { p.set(x + i, y - h, K(front)[0]); if (!plain) p.set(x + i, y - h + 1, K(front)[1]); p.set(x + i, y - 1, K(front)[1]) }
  board(p, x - lip, y - h - deep, w + lip * 2, deep, hex, { v: 4, step, seed: seed + 5 })
  for (let i = -lip; i < w + lip; i++) { p.set(x + i, y - h - 1, K(hex)[5]); p.set(x + i, y - h, K(hex)[1]) }
}
// Panels, drawers and doors on a front.
export function panels(p, x, y, w, h, n, hex, knob = GOLD) {
  const q = w / n
  range(n, k => {
    const a = Math.round(x + k * q) + 1, b = Math.round(x + (k + 1) * q) - 1
    for (let j = 0; j < h; j++) for (let i = a; i < b; i++) p.set(i, y + j, K(hex)[j === 0 || i === a ? 1 : j === h - 1 || i === b - 1 ? 5 : 3])
    if (knob) { const m = (a + b) >> 1; p.set(m, y + (h >> 1), K(knob)[5]); p.set(m, y + (h >> 1) + 1, K(knob)[2]) }
  })
}
export function bricks(p, x, y, w, h, hex, seed = 1, test) {
  const R = K(hex)
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) {
    if (test && !test(x + i, y + j)) continue
    const row = Math.floor(j / 5), a = i + (row % 2) * 6, n = a / 12 | 0, tone = hash3(n, row, seed)
    let v = j % 5 === 4 || a % 12 === 11 ? 1 : (j % 5 === 0 ? 4 : 3) + (tone < .25 ? -1 : tone > .82 ? 1 : 0)
    if (i < 3) v++; if (i > w - 6) v--
    p.set(x + i, y + j, R[clamp(v, 0, 5)])
  }
}
export function loaf(p, x, y, w = 11, h = 6, hex = CRUST, kind = 0) {
  if (kind === 2) { p.ball(x, y - 3, 4, 3.4, hex); p.ball(x, y - 3, 1.6, 1.2, DARK, { flat: 1 }); return }      // a ring
  p.ball(x, y - h / 2, w / 2, h / 2, hex)
  if (kind === 1) range(3, k => p.line(x - w * .28 + k * w * .26, y - h + 1.6, x - w * .16 + k * w * .26, y - h * .55, CREAM, 3))
  else { p.set(x - 1, y - h + 1, K(CREAM)[4]); p.set(x, y - h + 2, K(CREAM)[3]); p.set(x + 1, y - h + 1, K(CREAM)[4]) }
}
export function jar(p, x, y, hex, h = 10, w = 7) {
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) p.set(x - (w >> 1) + i, y - 1 - j, j > h - 3 ? K('#cfe3e4')[i === 1 ? 5 : 3] : K(hex)[i === 1 ? 5 : i > w - 3 ? 2 : j === 0 ? 2 : 4])
  range(w - 2, i => { p.set(x - (w >> 1) + 1 + i, y - h - 1, K(WOOD)[4]); p.set(x - (w >> 1) + 1 + i, y - h - 2, K(WOOD)[2]) })
}
export function books(p, x, y, w, seed = 1, h = 11) {
  const tones = ['#b5493f', '#3f6f8f', '#5a8a58', '#d0953f', '#7a5a92', '#dccfae']
  for (let u = x, k = 0; u < x + w - 2; k++) {
    const n = Math.min(x + w - u, 3 + (hash3(k, seed, 2) * 3 | 0)), q = h - (hash3(k, seed, 5) * 4 | 0), R = K(tones[hash3(k, seed, 8) * 6 | 0])
    if (hash3(k, seed, 11) < .12) { u += 3; continue }
    for (let j = 0; j < q; j++) for (let i = 0; i < n; i++) p.set(u + i, y - 1 - j, R[i === 0 ? 4 : i === n - 1 ? 1 : j === q - 3 || j === 2 ? 5 : 3])
    u += n
  }
}
export function flame(p, x, y, h, f = 0) {
  for (let j = 0; j < h; j++) { const k = j / h, w = (1 - k) ** .7 * h * .34, s = Math.sin(j * .7 + f * 2.1) * k * 2.2; for (let i = -w; i <= w; i++) { const d = Math.abs(i) / (w + .5) + k * .55; p.set(x + i + s, y - j, d < .42 ? [255, 246, 196] : d < .72 ? [255, 206, 92] : d < 1.05 ? [250, 146, 50] : [214, 78, 44]) } }
}
// What stands on a shelf: (p, x, y, n, row) puts one thing on the board at y.
export const ON = {
  bread: (p, x, y, n) => loaf(p, x, y, [11, 13, 9][n % 3], [6, 6, 7][n % 3], ['#d08b3f', '#c27a34', '#e0a350'][n % 3], n % 3),
  burnt: (p, x, y, n) => loaf(p, x, y, 10, 6, '#6b4636', n % 2),
  jars: (p, x, y, n) => jar(p, x, y, ['#c9503f', '#d99a3a', '#7a9a4a', '#8a5a86', '#d8b45a'][n % 5], 8 + n % 3, 7),
  books: (p, x, y, n) => books(p, x - 7, y, 14, n + 3),
  baskets: (p, x, y) => { p.ball(x, y - 4, 7, 4, TAN); for (let i = -6; i <= 6; i += 3) p.line(x + i, y - 6, x + i, y - 1, TAN, 1) },
  boxes: (p, x, y, n) => { const h = 6 + n % 3 * 2; board(p, x - 6, y - h, 12, h, ['#c79a5c', '#a8784a', '#8fa3a8'][n % 3], { along: true, step: 4 }); p.fill(x - 2, y - h + 2, 4, 3, CREAM, 4) },
}

// ---- Pieces ----
export const PIECES = {
  // A table on legs, or closed in front (`solid`). on: (p, y of the top, w) => things lying on it.
  table(p, { w = 48, h = 13, deep = 13, hex = WOOD, solid, cloth, on } = {}) {
    const x = -w >> 1
    if (solid) { block(p, x, 0, w, h, deep, hex); panels(p, x + 2, -h + 3, w - 4, h - 5, Math.max(1, Math.round(w / 20)), hex) }
    else {
      for (const u of [x + 1, x + w - 5]) { p.post(u, -h - 4, 4, h + 4, hex); p.fill(u, -3, 4, 1, hex, 1) }
      for (const u of [x + 5, x + w - 9]) p.fill(u, -h, 3, h - 5, hex, 1)
      p.plank(x + 4, -h, w - 8, 4, hex, 2)
      board(p, x - 1, -h - deep, w + 2, deep, hex, { v: 4, step: 5 }); range(w + 2, i => { p.set(x - 1 + i, -h - 1, K(hex)[5]); p.set(x - 1 + i, -h, K(hex)[2]); p.set(x - 1 + i, -h + 1, K(hex)[1]) })
    }
    if (cloth) { const C = K(cloth); for (let i = 2; i < w - 2; i++) for (let j = -h - deep + 1; j < -h + 5 + (i % 6 < 3 ? 1 : 0); j++) p.set(x + i, j, C[j > -h ? (i % 6 < 2 ? 2 : 3) : j === -h ? 5 : ((i >> 2) + (j + 60 >> 2)) % 2 ? 4 : 5]) }
    p.edge()
    on?.(p, -h - 3, w); if (on) p.edge()
    p.shadow(0, -1, w / 2 + 3, 4)
  },
  // Shelves against a wall. rows: names in ON from top to bottom.
  shelf(p, { w = 60, h = 52, hex = WOOD, rows = ['jars', 'books'], per = 4, deep = 5, back = DARK, foot = 6 } = {}) {
    const x = -w >> 1, n = rows.length, step = (h - foot) / n
    board(p, x, -h, w, h, back, { v: 1, step: 7, along: false })
    board(p, x - 2, -h - deep, w + 4, deep, hex, { v: 5, step: 9 })
    for (const u of [x - 2, x + w - 2]) p.post(u, -h, 4, h, hex, .1)
    if (foot) p.plank(x, -foot, w, foot, hex, 2)
    rows.forEach((name, r) => {
      const y = Math.round(-h + (r + 1) * step)
      for (let i = 2; i < w - 2; i++) { p.set(x + i, Math.round(y - step), K(back)[0]); p.set(x + i, Math.round(y - step) + 1, K(back)[0]) }
      range(per, i => ON[name]?.(p, Math.round(x + (i + .5) * w / per), y, i + r * 2, r))
      p.plank(x + 1, y, w - 2, 3, hex, 4); range(w - 4, i => p.set(x + 2 + i, y + 3, K(back)[0]))
    })
    p.edge().shadow(0, -1, w / 2 + 3, 4)
  },
  // A shop counter with a glass case on top.
  counter(p, { w = 116, h = 17, deep = 12, hex = WOOD, front = hex, glass = [6, 78], fill = 'bread', stripe } = {}) {
    const x = -w >> 1
    block(p, x, 0, w, h, deep, hex, { front }); panels(p, x + 2, -h + 3, w - 4, h - 5, Math.round(w / 23), front, null)
    if (stripe) for (let i = 0; i < w; i++) for (let j = 0; j < 4; j++) p.set(x + i, -h + 1 + j, K((i / 8 | 0) % 2 ? CREAM : stripe)[j === 3 ? 2 : 4])
    p.edge()
    if (glass) {
      const [a, b] = [x + glass[0], x + glass[0] + glass[1]], y = -h - 3, n = Math.round(glass[1] / 13)
      for (let i = a; i < b; i++) for (let j = y - 15; j <= y; j++) p.set(i, j, K('#6f7f80')[j > y - 3 ? 3 : 1])
      range(n, k => ON[fill](p, Math.round(a + (k + .5) * (b - a) / n), y - 1, k))
      for (let i = a; i < b; i++) for (let j = y - 15; j < y; j++) if ((i - a + j - y + 200) % 26 < 4) { const o = ((j + p.ay) * p.w + i + p.ax) * 4; range(3, q => { p.data[o + q] = p.data[o + q] * .7 + 74 }) }
      for (let j = y - 16; j <= y; j++) for (const i of [a, b - 1]) p.set(i, j, K(BRASS)[i === a ? 5 : 3])
      board(p, a - 1, y - 20, b - a + 2, 5, '#a9cdd0', { v: 4, step: 9 }); p.fill(a - 1, y - 16, b - a + 2, 1, BRASS, 5); p.fill(a, y, b - a, 1, BRASS, 2)
      p.edge()
    }
    p.shadow(0, -1, w / 2 + 3, 4)
  },
  // The big oven of the bakery: chimney breast, arched mouth, a niche for the peel's ashes.
  oven(p, { w = 78, hex = BRICK, trim = '#cbb9a0' } = {}) {
    const x = -w >> 1, shoulder = 74, body = 30
    bricks(p, x + 14, -112, w - 28, 112 - shoulder, hex, 4)
    for (let k = 0; k < 13; k++) bricks(p, x + 14 - k, -shoulder - 13 + k, w - 28 + k * 2, 1, hex, 4)
    bricks(p, x, -shoulder, w, shoulder, hex, 2)
    // The ledge above the mouth, with what waits there.
    p.fill(x - 3, -shoulder + 15, w + 6, 4, trim, 4); p.fill(x - 3, -shoulder + 15, w + 6, 1, trim, 5); p.fill(x - 3, -shoulder + 18, w + 6, 1, trim, 1); range(w, i => p.set(x + i, -shoulder + 19, K(hex)[0]))
    // Mouth with its ring of stones.
    const cy = -25, r = 21
    for (let j = -r - 5; j <= 11; j++) for (let i = -r - 5; i <= r + 5; i++) {
      const d = j < 0 ? Math.hypot(i, j) : Math.abs(i), a = Math.atan2(j, i)
      if (d > r + 5) continue
      if (d > r) p.set(i, cy + j, K(trim)[j < 0 ? (Math.floor((a + 6.3) * 4.2) % 2 ? 4 : 3) - (d > r + 4 ? 1 : 0) - (Math.abs((a + 6.3) * 4.2 % 1) < .12 ? 2 : 0) : (j % 6 === 0 ? 1 : 3)])
      else { const deepness = Math.min(d / r, 1); p.set(i, cy + j, [[42, 22, 24], [66, 30, 28], [96, 42, 32]][deepness > .86 ? 0 : j > 2 ? 2 : 1]) }
    }
    for (let i = -r; i <= r; i++) for (let j = 8; j < 11; j++) p.set(i, cy + j, K('#5c4a48')[j === 8 ? 3 : 1])
    // Stone sill, then the arch where the logs dry.
    p.fill(x - 4, cy + 11, w + 8, 6, trim, 4); p.fill(x - 4, cy + 11, w + 8, 1, trim, 5); p.fill(x - 4, cy + 15, w + 8, 2, trim, 1)
    for (let j = 0; j < 8; j++) for (let i = -15; i <= 15; i++) if (j > 2 || Math.abs(i) < 11 + j * 1.6) p.set(i, -8 + j, K(DARK)[0])
    range(5, k => { p.ball(-12 + k * 6, -3, 3, 2.6, WOOD); p.ball(-12 + k * 6, -3, 1.4, 1.2, TAN, { flat: 1 }) })
    p.edge()
    loaf(p, x + 9, -shoulder + 15, 12, 7, CRUST, 1); p.ball(x + 24, -shoulder + 12, 5, 3, '#8f9aa0'); p.fill(x + 19, -shoulder + 9, 11, 2, '#8f9aa0', 5); jar(p, -x - 12, -shoulder + 15, '#d99a3a', 9)
    p.edge().shadow(0, 0, w / 2 + 8, 5)
  },
  logs(p, { w = 22, rows = 4 } = {}) {
    range(rows, j => range(rows + 1 - (j >> 1), k => { const x = -w / 2 + 4 + k * (w - 8) / (rows - (j >> 1)), y = -4 - j * 6; p.ball(x, y, 3.6, 3.4, hash3(j, k, 3) < .4 ? DARK : WOOD); p.ball(x, y, 2.4, 2.2, TAN, { flat: .9 }); p.set(x, y, K(WOOD)[1]) }))
    p.edge().shadow(0, -1, w / 2 + 2, 3)
  },
  sack(p, { hex = LINEN, tie = RED, open, mark } = {}) {
    for (let j = 0; j < 20; j++) { const w = j < 3 ? 8 + j * .6 : j < 15 ? 10 - (j - 3) * .1 : 9 - (j - 15) * 1.1; for (let i = -w; i <= w; i++) p.set(i, -j, K(hex)[clamp((i < -w * .3 ? 5 : i < w * .4 ? 4 : i < w * .8 ? 3 : 2) - (hash3(i + j * 2 >> 2, j >> 2, 3) < .16 ? 1 : 0) - (j < 2 ? 1 : 0), 0, 5)]) }
    if (open) { p.ball(0, -20, 8, 3, hex, { flat: .3 }); p.ball(0, -20, 6, 2, '#fffaf0', { flat: 1 }) }
    else { p.fill(-4, -21, 8, 2, tie, 3); p.ball(-3, -24, 3, 2.6, hex); p.ball(3, -24, 3, 2.6, hex) }
    if (mark) { p.ball(0, -10, 4, 4, mark, { flat: 1 }); p.ball(0, -10, 2, 2, hex, { flat: 1 }) }
    p.edge().shadow(0, 0, 12, 4)
  },
  barrel(p, { hex = WOOD, h = 24, w = 18, lid = true } = {}) {
    for (let j = 0; j < h; j++) { const q = w / 2 + Math.sin(j / h * Math.PI) * 2; for (let i = -q; i <= q; i++) { const u = i / q; p.set(i, -j, K(j === 5 || j === h - 6 || j === 6 || j === h - 5 ? IRON : hex)[clamp((u < -.45 ? 4 : u < .2 ? 3 : u < .7 ? 2 : 1) - ((i + 40) % 5 === 0 ? 1 : 0), 0, 5)]) } }
    p.ball(0, -h, w / 2, 4, lid ? hex : '#4b7f92', { flat: .8 }); p.edge().shadow(0, 0, w / 2 + 4, 4)
  },
  stool(p, { hex = WOOD, seat = hex } = {}) { for (const u of [-6, 4]) p.post(u, -10, 3, 10, hex); p.fill(-4, -5, 9, 2, hex, 2); p.ball(0, -11, 8, 3.4, seat, { flat: .5 }); p.edge().shadow(0, 0, 9, 3) },
  chair(p, { hex = WOOD, seat = RED } = {}) { for (const u of [-7, 5]) p.post(u, -27, 3, 27, hex, .1); p.plank(-6, -26, 12, 3, hex, 4); p.plank(-6, -20, 12, 3, hex, 3); board(p, -7, -14, 15, 7, seat, { v: 4, step: 9 }); p.fill(-7, -7, 15, 2, hex, 2); p.edge().shadow(0, 0, 10, 3) },
  basket(p, { hex = TAN, fill } = {}) { for (let j = 0; j < 10; j++) for (let i = -9 - (j >> 2); i <= 9 + (j >> 2); i++) p.set(i, -j, K(hex)[(i + 40 >> 1) % 2 === (j >> 1) % 2 ? 4 : 2]); p.fill(-12, -11, 24, 2, hex, 5); range(4, k => fill && ON[fill](p, -7 + k * 5, -10, k)); p.edge().shadow(0, 0, 12, 3) },
  // An iron stove with its pipe; the kettle on it steams (alive.js).
  stove(p, { hex = '#5b6470', pipe = 96, kettle = '#c9503f' } = {}) {
    p.post(5, -pipe, 6, pipe - 26, hex, 0); for (let y = -pipe + 12; y < -30; y += 22) p.fill(4, y, 8, 2, hex, 5)
    block(p, -11, -4, 22, 21, 8, hex, { step: 20, plain: true }); for (const u of [-10, 7]) p.fill(u, -4, 3, 4, hex, 1)
    p.fill(-7, -20, 14, 10, hex, 1); p.fill(-6, -19, 12, 8, '#f08a3a', 3); range(3, k => p.fill(-4 + k * 4, -19, 1, 8, hex, 1)); p.fill(-7, -8, 14, 3, hex, 2); p.set(0, -7, K(BRASS)[5])
    p.edge()
    if (kettle) { p.ball(-4, -32, 5, 4.4, kettle); p.line(0, -32, 4, -36, kettle, 3, 2); p.line(-8, -37, -1, -37, IRON, 2); p.set(-4, -38, K(IRON)[4]); p.edge() }
    p.shadow(0, 0, 14, 4)
  },
  plant(p, { pot = '#b5654a', leaf = LEAF, h = 16, flower } = {}) {
    for (let j = 0; j < 10; j++) { const w = 5 + j * .3; for (let i = -w; i <= w; i++) p.set(i, -j, K(pot)[i < -w * .3 ? 4 : i < w * .4 ? 3 : 2]) } p.fill(-9, -12, 18, 3, pot, 4)
    p.leaves([[0, -12 - h * .5, h * .55], [-5, -13, h * .36], [5, -14, h * .38]], leaf, 5)
    if (flower) range(5, k => { const x = (hash3(k, 1, 2) - .5) * h, y = -14 - hash3(k, 2, 3) * h * .7; p.ball(x, y, 1.6, 1.6, flower) })
    p.edge().shadow(0, 0, 10, 3)
  },
  // Iron stairs that wind up around a pole and leave through the ceiling.
  spiral(p, { r = 25, h = 104, hex = '#4f7f86', tread = '#8fb3b0', turn = .52, start = 2.5 } = {}) {
    const n = Math.floor(h / 8), R = K(hex), S = K(tread), rail = []
    const step = k => {
      const a = start - k * turn, y = -4 - k * 8, front = Math.sin(a) > -.15
      for (let q = 0; q <= 1; q += .04) for (let d = 3; d <= r; d += .5) { const b = a - q * turn * 1.1, x = Math.cos(b) * d, z = Math.sin(b) * d * .42; p.set(x, y + z, S[clamp((front ? 4 : 2) - (d > r - 1.2 ? 1 : 0) - (q < .1 ? -1 : 0), 0, 5)]); if (d > r - 1 || q > .94) range(front ? 3 : 2, j => p.set(x, y + z + 1 + j, R[front ? 1 : 0])) }
      const x = Math.cos(a) * r, z = Math.sin(a) * r * .42
      rail.push([x, y + z - 17, front]); range(17, j => p.set(x, y + z - j, R[front ? 4 : 1]))
    }
    const all = [...Array(n).keys()]
    for (const k of all.filter(k => Math.sin(start - k * turn) <= -.15)) step(k)
    p.post(-2, -h - 14, 5, h + 14, hex, 0)
    for (const k of all.filter(k => Math.sin(start - k * turn) > -.15)) step(k)
    rail.length = 0
    let old = null
    for (let k = 0; k < n; k += .1) { const a = start - k * turn, x = Math.cos(a) * r, y = -4 - k * 8 + Math.sin(a) * r * .42 - 17, front = Math.sin(a) > -.15; if (front) { p.set(x, y, K(BRASS)[5]); p.set(x, y + 1, K(BRASS)[3]) } else if (old && !p.body[(Math.round(y) + p.ay) * p.w + Math.round(x) + p.ax]) p.set(x, y, K(BRASS)[1]); old = x }
    p.edge().shadow(0, 2, r + 3, 10)
  },
  // The old lens of a lighthouse: rings of green glass in a brass cage.
  lens(p, { h = 66, w = 40 } = {}) {
    block(p, -w / 2 + 3, 0, w - 6, 11, 6, DARK); p.fill(-w / 2 + 1, -18, w - 2, 3, BRASS, 4); p.fill(-w / 2 + 1, -16, w - 2, 1, BRASS, 1)
    const G = K('#8fcfc4', { light: .06, dark: .11 }), y1 = -18, y0 = -18 - h + 18
    for (let y = y0; y < y1; y++) {
      const k = (y - y0) / (y1 - y0), q = w / 2 * Math.sin(Math.PI * (.2 + k * .6)) ** .7, ring = (y - y0) % 5, mid = Math.abs(k - .5) < .16
      for (let x = -q; x <= q; x++) {
        const u = x / q; const eye = Math.hypot(x, (y - (y0 + y1) / 2) * .9); let v = eye < w * .42 && Math.abs(u) < .45 ? (eye < 3 ? 5 : Math.floor(eye) % 4 === 0 ? 1 : Math.floor(eye) % 4 === 1 ? 5 : 3) : mid ? (ring === 0 ? 4 : 3) : (ring === 0 ? 5 : ring === 4 ? 1 : 3) - (u > .5 ? 1 : 0) + (u < -.45 && u > -.7 ? 1 : 0)
        p.set(x, y, G[clamp(v, 0, 5)])
      }
    }
    for (const u of [-1, -.45, .45, 1]) for (let y = y0; y < y1; y++) { const k = (y - y0) / (y1 - y0), q = w / 2 * Math.sin(Math.PI * (.2 + k * .6)) ** .7; p.set(u * q, y, K(BRASS)[u < 0 ? 5 : 3]); p.set(u * q + 1, y, K(BRASS)[2]) }
    p.ball(0, y0 - 1, w * .32, 4, BRASS); p.ball(0, y0 - 6, 3, 3, BRASS)
    p.edge().shadow(0, 0, w / 2 + 3, 5)
  },
  // A lamp on a cable from the ceiling. It hangs over the floor: sort it by the floor below.
  hanging(p, { cable = 40, hex = '#4f7f86', light = '#ffe39a' } = {}) {
    p.line(0, -cable - 12, 0, -12, DARK, 1); for (let j = 0; j < 7; j++) { const w = 2 + j * 1.3; for (let i = -w; i <= w; i++) p.set(i, -12 + j, K(hex)[i < -w * .3 ? 5 : i < w * .3 ? 3 : 2]) } p.ball(0, -4, 3.4, 3, light, { flat: 1 }); p.edge()
  },
  rug(p, { w = 60, h = 30, hex = RED, trim = CREAM, round } = {}) {
    const R = K(hex), C = K(trim)
    for (let y = -h; y < 0; y++) for (let x = -w / 2; x < w / 2; x++) {
      const a = Math.abs(x + .5) / (w / 2), b = Math.abs(y + h / 2 + .5) / (h / 2), d = round ? Math.hypot(a, b) : Math.max(1 - (1 - a) * w / h, b)
      if (d > 1) continue
      const weave = (x + y) & 1 ? 0 : hash3(x >> 1, y, 4) < .3 ? -1 : 0
      p.set(x, y, d > .9 ? R[1] : d > .78 ? C[4 + weave] : d > .7 ? R[2] : d > .34 && d < .42 ? C[3 + weave] : R[3 + weave + (d < .34 ? 1 : 0)])
    }
    if (!round) for (let y = -h + 1; y < 0; y += 2) { p.set(-w / 2 - 1, y, C[3]); p.set(-w / 2 - 2, y, C[2]); p.set(w / 2, y, C[3]); p.set(w / 2 + 1, y, C[2]) }
  },
}
// Paper for a piece: [width, height, x of the origin, y of the origin].
export const SIZE = { oven: [120, 130, 60, 120], spiral: [80, 150, 40, 134], lens: [60, 90, 30, 80], stove: [44, 120, 22, 112], hanging: [40, 110, 20, 98] }
export function piece(kind, o = {}) {
  const make = typeof kind === 'function' ? kind : PIECES[kind]
  if (!make) throw new Error('no piece ' + kind)
  const w = (o.w || 60) + 24, h = (o.h || 40) + 50, p = new Pix(...(o.size || SIZE[kind] || [w, h, w >> 1, h - 10]))
  make(p, o)
  return p
}
