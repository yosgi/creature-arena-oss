// Windmill Meadow: the vegetable garden south of the brook with what lies about in it, and the
// milestone at the crossroads.
import { K, Pix, clamp, hash3, WOOD, DARK, STRAW, IRON, CREAM, LEAF, RED, GOLD } from './pix.js'
import { sprite, stamped } from './windmill_meadow_art.js'

const T = 24, CARROT = '#ef8a3a', TOMATO = '#dc4b3a'

// ---- Beds ----
// Each ridge has its own vegetable, one of them two: [kind, from which cell on].
const RIDGES = {
  west: [[['cabbage', 0]], [['cabbage', 0], ['lettuce', 3]], [['carrot', 0]], [['carrot', 0], ['wet', 3], ['carrot', 5]]],
  east: [[['tomato', 0]], [['tomato', 0], ['lettuce', 4]], [['lettuce', 0], ['beet', 2]], [['beet', 0], ['dug', 3]]],
}
const PLANTS = {
  cabbage(r, a, b, n) {
    const big = n < .3 ? 0 : 1
    r(a - 4 - big, b - 3, 10 + big * 2, 4, '#3f7f52'); r(a - 3, b - 6 - big, 8, 7 + big, '#4f9a5c'); r(a - 4, b - 4, 3, 3, '#8cc678'); r(a + 3, b - 5, 3, 3, '#6fb36a')
    r(a - 1, b - 6, 4, 4, '#a9d88c'); r(a, b - 6, 2, 2, '#dcf2b4'); r(a - 3, b - 1, 3, 1, '#b8e29a')
  },
  lettuce(r, a, b, n) {
    const c = n < .5 ? ['#7a3f5c', '#a85a78', '#d88fa0'] : ['#5f9e3c', '#93cc4e', '#d3ee8a']
    r(a - 3, b - 3, 8, 4, c[0]); r(a - 4, b - 4, 3, 3, c[1]); r(a + 3, b - 4, 3, 3, c[1]); r(a - 2, b - 6, 3, 4, c[1]); r(a + 1, b - 5, 3, 4, c[1]); r(a, b - 4, 2, 2, c[2]); r(a - 4, b - 4, 1, 1, c[2]); r(a + 5, b - 4, 1, 1, c[2])
  },
  carrot(r, a, b, n) {
    const h = 7 + Math.floor(n * 4)
    r(a - 1, b - 2, 4, 3, CARROT); r(a - 1, b - 2, 2, 1, '#ffc078')
    for (const [d, k] of [[-4, .7], [-2, 1], [1, 1.1], [3, .9], [5, .6]]) for (let i = 0; i < h * k; i += 2) r(a + d * (i / h) + .5, b - 3 - i, 1 + (i >> 2 & 1), 2, i % 4 ? '#79c257' : '#4a9440')
  },
  beet(r, a, b, n) {
    r(a - 2, b - 2, 5, 3, '#a03a5c'); r(a - 1, b - 2, 2, 1, '#d8708c')
    for (const [d, h] of [[-4, 6], [0, 9], [4, 7]]) { r(a + d * .5, b - h, 1, h - 1, '#c8506f'); r(a + d - 1, b - h - 2 - (n > .5), 4, 5, '#4a8a42'); r(a + d - 1, b - h - 2, 2, 2, '#86c05a') }
  },
  // On canes: green ones, red ones, and some already picked.
  tomato(r, a, b, n) {
    r(a, b - 17, 2, 18, '#a8783c'); r(a, b - 17, 1, 18, '#d9a864')
    for (const [u, v, w] of [[-4, -13, 5], [1, -15, 5], [-3, -8, 5], [2, -9, 5], [-4, -4, 9]]) { r(a + u, b + v, w, 4, '#3f7f3c'); r(a + u, b + v, w - 2, 2, '#6fb34e') }
    for (const [i, [u, v]] of [[-3, -10], [3, -12], [4, -6], [-4, -5]].entries()) if (hash3(Math.floor(n * 997), i, 3) < .72) { const ripe = hash3(Math.floor(n * 991), i, 4) < .7; r(a + u, b + v, 3, 3, ripe ? TOMATO : '#b5cc4e'); r(a + u, b + v, 1, 1, ripe ? '#ffb0a0' : '#e8f2a0') }
  },
  // Freshly sown, with a few first leaves.
  wet(r, a, b, n) { if (n < .5) { r(a, b - 3, 1, 3, '#6fb34e'); r(a - 2, b - 4, 2, 1, '#8cd06a'); r(a + 1, b - 4, 2, 1, '#8cd06a') } },
  dug(r, a, b, n) { r(a - 3, b - 3, 7, 3, '#7a5634'); r(a - 2, b - 4, 4, 2, '#a67c50'); if (n > .6) r(a + 4, b - 1, 2, 2, '#c79c69') },
}
const kindAt = (row, x) => row.findLast(q => x >= q[1])[0]
export function BEDS(r, x, y, q) {
  const side = q.x0 < 20 ? 'west' : 'east', left = q.x0 * T, right = (q.x1 + 1) * T, seed = side === 'west' ? 3 : 9, gx = q.x * T, gy = q.y * T
  // Two ridges to a cell; they swing a little, and grass grows in from the ends.
  const bend = a => Math.sin(a * .045 + seed) * 1.6
  for (let j = 0; j < T; j += 2) for (let i = 0; i < T; i += 2) {
    const a = gx + i, b = gy + j, end = Math.min(a - left, right - a) - hash3(b >> 2, side === 'west' ? 1 : 2, 81) * 8, top = b - q.y0 * T - hash3(a >> 2, 3, 82) * 5
    if (end < 0 || top < 0) continue
    const line = Math.floor(b / 12), kind = kindAt(RIDGES[side][clamp(line - q.y0 * 2, 0, 3)], q.x - q.x0), w = b - line * 12 + bend(a), grain = hash3(a, b, 83)
    let c = w < 2 ? '#cba06c' : w < 8 ? '#a67c50' : w < 10 ? '#8d6841' : '#6d4c2c'
    if (kind === 'wet') c = w < 2 ? '#8a6440' : w < 8 ? '#6f4d30' : '#4f3620'
    if (grain < .1) c = '#8d6841'; else if (grain > .95) c = '#d8b27c'
    if (end < 4 && grain < .5 || top < 2 && grain < .4) c = '#8a9a4c'
    r(x + i, y + j, 2, 2, c)
  }
  for (let k = 0; k < 2; k++) for (let i = 0; i < 2; i++) {
    const line = q.y * 2 + k, n = q.x * 2 + i, kind = kindAt(RIDGES[side][line - q.y0 * 2], q.x - q.x0), v = m => hash3(n, line, 90 + m)
    const a = x + 5 + i * 12 + Math.round((v(1) - .5) * 5), b = y + 7 + k * 12 + Math.round((v(2) - .5) * 3 - bend(gx + i * 12))
    if (kind !== 'wet' && kind !== 'dug' && v(3) < .17) {
      // One is missing: a hole, or a weed that has come instead.
      if (v(4) < .6) { r(a - 2, b - 2, 6, 3, '#5b3f26'); r(a - 1, b + 1, 5, 1, '#c79c69') } else { r(a, b - 5, 1, 5, '#7da347'); r(a - 2, b - 3, 5, 1, '#93b955'); r(a - 1, b - 7, 3, 2, '#ffe27a') }
      continue
    }
    if (kind !== 'dug') r(a - 4, b + 1, 10, 1, '#4f362066')
    PLANTS[kind](r, a, b, v(5))
  }
}

// ---- What lies about in it ----
export const GARDEN = {
  // Left beside the Oddish, still dripping.
  wateringcan: [32, 26, 16, 21, p => {
    const TIN = '#6fa8b8'
    p.ball(-1, -1, 10, 3, '#5a3d26', { flat: .8 })
    p.line(-5, -5, -10, -11, TIN, 2, 2); p.ball(-11, -12, 2.6, 2, TIN)
    p.post(-5, -10, 10, 10, TIN, 0); p.ball(0, -10, 5, 2, '#3f6a78', { flat: .8 }); p.fill(-5, -6, 10, 1, TIN, 5); p.fill(-5, -2, 10, 1, TIN, 1)
    for (let k = 0; k <= 12; k++) { const a = -1.5 + k * .26; p.set(5 + Math.cos(a) * 4, -6 + Math.sin(a) * 4, K(TIN)[k < 6 ? 4 : 2]) }
    p.line(-4, -11, -2, -15, TIN, 4); p.line(-2, -15, 3, -15, TIN, 4); p.line(3, -15, 4, -11, TIN, 2)
    p.edge().shadow(1, 0, 7, 2)
  }],
  // The stand of the smallest pumpkin, which itself is drawn in windmill_meadow_live.js: a box with a sign
  // on it, and a star on the sign.
  champion: [36, 26, 18, 20, p => {
    for (let k = 0; k < 4; k++) p.plank(-12, -12 + k * 3, 24, 3, WOOD, 4 - k % 2)
    p.fill(-12, -12, 24, 1, WOOD, 5); for (const d of [-11, 10]) p.fill(d, -11, 1, 11, WOOD, 1)
    p.plank(-6, -10, 13, 8, CREAM, 4); p.fill(-6, -3, 13, 1, WOOD, 2)
    p.fill(0, -9, 1, 6, GOLD, 4); p.fill(-2, -7, 5, 1, GOLD, 4); p.fill(-1, -5, 1, 2, GOLD, 3); p.fill(1, -5, 1, 2, GOLD, 3)
    p.edge().shadow(1, 1, 14, 3)
  }],
  // The harvest of the morning. The carrot in front has been tasted.
  vegbasket: [32, 28, 15, 23, p => {
    for (const [x, y, l] of [[-5, -9, -3], [-1, -10, 0], [3, -9, 2]]) { p.line(x, y, x + l, y - 6, LEAF, 4); p.line(x + 1, y, x + l + 2, y - 5, LEAF, 3); p.ball(x, y + 1, 2, 3, CARROT) }
    p.ball(6, -9, 3.6, 3.2, '#8cc678', { noise: .5 }); p.ball(-7, -8, 2.2, 2.2, TOMATO); p.ball(1, -8, 2.4, 2.2, TOMATO)
    for (let y = -8; y < 1; y++) { const w = 9 - (y + 8) * .25; for (let x = Math.round(-w); x <= w; x++) p.set(x, y, K(STRAW)[clamp(Math.round(((x >> 1) + (y >> 1)) % 2 ? 3.6 - x / 9 : 2.2 - x / 10), 0, 5)]) }
    p.fill(-10, -8, 20, 1, STRAW, 5)
    p.poly([[8, 2], [14, 0], [14, 3]], CARROT, 4); p.fill(13, 0, 2, 2, CREAM, 4)
    p.edge().shadow(1, 1, 11, 3)
  }],
  // Somebody has only just stopped digging: a fork in the soil, a red cloth on its handle.
  gardenfork: [26, 36, 12, 31, p => {
    p.post(-1, -25, 2, 19, WOOD, .1); p.plank(-4, -27, 8, 2, WOOD, 4)
    p.plank(-4, -7, 8, 2, IRON, 4); for (const d of [-4, -1, 3]) p.fill(d, -5, 1, 5, IRON, 4)
    p.poly([[1, -25], [7, -24], [6, -16], [4, -18], [1, -16]], RED, (x, y) => (x + y) % 5 ? 3 : 4)
    p.ball(-5, 0, 5, 2.4, '#8d6841', { noise: .6 }); p.ball(4, 1, 5, 2.4, '#7a5634', { noise: .6 })
    p.edge().shadow(0, 1, 7, 2)
  }],
}

// ---- The milestone ----
const STONE = '#b3aca0'
function block(p) {
  // Squat, with a round top; whitewashed below, moss where the rain comes from.
  for (let y = -31; y <= 1; y++) { const w = y < -21 ? 11 * Math.sqrt(Math.max(0, 1 - ((y + 21) / 10.5) ** 2)) : 11 + (y > -4 ? 1 : 0); for (let x = Math.round(-w); x <= w; x++) p.set(x, y, K(STONE)[clamp(Math.round(4.2 - (x + 11) / 11 - (y + 31) / 40 + (hash3(x >> 1, y >> 1, 71) - .5) * 1.1), 1, 5)]) }
  for (let y = -27; y < -9; y++) for (let x = -8; x <= 8; x++) if (Math.hypot(x, (y + 18) * .95) < 8.6) p.set(x, y, K('#d8d0bf')[clamp(Math.round(3.4 - x / 14 + (hash3(x, y, 72) - .5) * .8), 2, 5)])
  for (let x = -11; x <= 11; x++) for (let y = -7; y < -4; y++) p.set(x, y, K(DARK)[y === -7 ? 1 : 2])  // a groove
  p.leaves([[-9, -1, 4], [-5, 1, 3], [9, 0, 4]], LEAF, 31); p.leaves([[8, -27, 3]], '#7f9a55', 8)
  for (const [x, y] of [[-11, -5], [11, -4]]) { p.ball(x, y, 2, 2, '#e2452f'); p.set(x, y, K('#3a2438')[1]) }
  p.edge().shadow(1, 1, 14, 4)
}
// Its engraving is a windmill; once somebody has lit it, the sails go round.
export function milestone(art, c, u, v, ink, open, t) {
  const p = sprite('milestone', t, () => { const q = new Pix(40, 44, 19, 37); block(q); return q })
  if (!p) return
  stamped(c, p, u, v)
  const y = v - 20, a = open ? t * .7 : .5
  for (const [w, j] of [[2, 1], [2, 2], [3, 3], [3, 4], [4, 5], [4, 6], [5, 7], [5, 8]]) art.rect(u - w / 2, y + j, w, 1, open ? '#b98a2a' : '#6f6a68')
  for (let n = 0; n < 4; n++) { const k = a + n * Math.PI / 2; art.line(u, y, u + Math.cos(k) * 7, y + Math.sin(k) * 7, ink, 2) }
  art.rect(u - 1, y - 1, 2, 2, open ? '#fff6c4' : '#3f4148')
}
