// How the windmill looks inside: the same house as outside, eight sides, stone below and whitewash
// above. One shaft comes down from the cap and carries the great wheel; it drives the stones on the
// left and, over a small wheel, the hoist for the sacks on the right. Everything turns with the sails
// outside (milling() in maps/windmill_meadow_mill.js). Plan, furniture and texts:
// server/world/rooms/windmill_meadow.py.
import { K, Pix, clamp, board, hash3, range, WOOD, DARK, GOLD, IRON, TAN, CREAM, RED, BLUE, STONE } from './pieces.js'
import { milling } from '../maps/windmill_meadow_mill.js'
import { sack } from '../maps/windmill_meadow_props.js'
import { mod, TAU } from '../maps/windmill_meadow_art.js'

const OAK = '#a5673c', PALE = '#d9a56c', FLOUR = '#fff8e8', GRAIN = '#eebd49', ROCK = '#a79a88'
// The foot of the wall: from the corner on the left over the back wall to the corner on the right, then
// the two corners in front.
const WIDE = 312, LEFT = 15, BACK = 96, FLANK = 138, CORNER = 72
const inMill = (x, y) => { const u = Math.min(x, WIDE - x); return u > LEFT && y > Math.max(BACK, FLANK - (u - LEFT) * .74) && y < 243 - Math.max(0, 48 - u) * .8 }
const PANE = { x: 116, y: 27, w: 24, h: 30 }
// The middle of the stones and of the great wheel, the hoist, and the rope beside it.
const AXLE = 60, FRONT = 190, WHEEL = 48, HOIST = [228, 214], ROPE = 253

// ---- Round things: a top seen from above and a side below it. tone: step of the ramp ----
function top(p, cx, cy, rx, ry, hex, tone) {
  const R = K(hex)
  for (let y = -Math.ceil(ry); y <= ry; y++) for (let x = -Math.ceil(rx); x <= rx; x++) if ((x / rx) ** 2 + (y / ry) ** 2 <= 1) p.set(cx + x, cy + y, R[clamp(Math.round(tone(x, y)), 0, 5)])
}
function side(p, cx, cy, rx, ry, h, hex, tone) {
  const R = K(hex)
  for (let x = -Math.ceil(rx); x <= rx; x++) {
    if (Math.abs(x) > rx) continue
    const y = Math.round(cy + Math.sqrt(1 - (x / rx) ** 2) * ry), u = x / rx, light = u < -.55 ? 4 : u < .1 ? 3 : u < .65 ? 2 : 1
    for (let j = 0; j < h; j++) p.set(cx + x, y + j, R[clamp(Math.round(light + tone(Math.asin(clamp(u, -1, 1)), j)), 0, 5)])
  }
}
// The stones in their round case on a low stone bed, with a chest where the flour runs out.
function stones(p) {
  side(p, 0, -27, 38, 17, 10, ROCK, (a, j) => (mod(a * 5 + (j > 4 ? .5 : 0), 1) < .12 || j === 4 ? -1.4 : j === 0 ? 1 : 0))
  top(p, 0, -27, 38, 17, ROCK, (x, y) => 4 - (hash3(x >> 1, y >> 1, 3) < .15 ? 1 : 0))
  p.edge()
  side(p, 0, -48, 34, 14, 22, OAK, (a, j) => j > 2 && j < 6 || j > 14 && j < 18 ? -9 : (mod(a * 6.4, 1) < .1 ? -1.4 : 0) + (hash3(a * 13 | 0, j >> 2, 6) < .16 ? -1 : 0) + (j === 0 ? 1 : 0))
  // Two iron hoops.
  for (const j of [3, 15]) side(p, 0, -48 + j, 34, 14, 3, IRON, (a, k) => k === 0 ? 1 : k === 2 ? -1 : 0)
  top(p, 0, -48, 34, 14, PALE, (x, y) => mod(y, 5) < 1 ? 2 : 4 - (hash3(x >> 3, y, 4) < .2 ? 1 : 0) + (y < -11 ? 1 : 0))
  top(p, 0, -48, 26, 10, DARK, () => 0)
  p.edge()
  p.poly([[14, -17], [22, -19], [27, -7], [19, -5]], PALE, (x, y) => x < 18 ? 5 : 3)
  p.plank(12, -9, 30, 9, OAK, 3); p.plank(11, -11, 32, 3, OAK, 5); p.ball(27, -11, 13, 2.6, FLOUR, { flat: .6, lo: 4 })
  p.edge().shadow(3, -4, 42, 9)
}
// Sacks up to the corner, marked like those on the cart outside.
function sacks(p) {
  for (const [x, y, s, tie] of [[-15, -14, 1.1, BLUE], [3, -15, 1.1, RED], [16, -10, 1.05, BLUE], [-6, -28, 1, GOLD], [-13, 0, 1.2, RED], [7, 0, 1.25, GOLD]]) {
    // Each on its own paper, or its outline would grow with every sack.
    const one = new Pix(p.w, p.h, p.ax, p.ay)
    sack(one, x, y, s, tie); one.edge()
    for (let n = 0; n < one.body.length; n++) if (one.body[n]) { p.data.set(one.data.subarray(n * 4, n * 4 + 4), n * 4); p.body[n] = 1 }
  }
  p.shadow(0, 0, 26, 6)
}
// The lowest step of the stairs, a broad block, with floury prints of shoes that only go up.
function doorstep(p) {
  p.plank(-14, -7, 28, 7, OAK, 3); p.plank(-14, -15, 28, 8, PALE, 4); p.fill(-14, -8, 28, 1, OAK, 1)
  for (const [x, y] of [[-11, -10], [0, -13]]) { p.fill(x, y, 2, 2, FLOUR, 4); p.fill(x + 3, y, 5, 2, FLOUR, 5) }
  p.edge().shadow(1, 0, 15, 3)
}
// The oak frame of the hoist; its wheels move. Low enough to see a face behind it.
function frame(p) {
  p.plank(-35, -8, 70, 7, OAK, 3)
  for (const x of [-34, 27]) { p.post(x, -38, 8, 34, OAK, .2); p.line(x < 0 ? -26 : 26, -29, x < 0 ? -20 : 20, -35, OAK, 2, 3) }
  p.plank(-39, -43, 78, 7, OAK, 4); for (const x of [-31, 30]) p.set(x, -40, K(IRON)[5])
  p.edge().shadow(2, 0, 40, 4)
}
const furrow = (p, f) => {  // the running stone, a quarter turn in twelve steps
  top(p, 0, 0, 25, 9, ROCK, (x, y) => { const a = Math.atan2(y / 9, x / 25) - f / 12 * TAU / 4, d = Math.hypot(x / 25, y / 9); return d > .9 ? 2 : mod(a / TAU * 12 + d * .8, 1) < .22 ? 1 : 4 - (hash3(x >> 1, y >> 1, 8) < .14 ? 1 : 0) })
}
function hopper(p) {
  for (const s of [-1, 1]) p.line(s * 20, 0, s * 15, -22, PALE, 3, 2)
  p.poly([[-19, -27], [19, -27], [7, -8], [-7, -8]], OAK, (x, y) => (x < -8 ? 5 : x < 4 ? 3 : 2) - (mod(y, 6) < 1 ? 1 : 0))
  p.ball(0, -27, 19, 4.4, PALE, { flat: .6 }); p.ball(0, -27, 16, 3, GRAIN, { flat: .5, lo: 3 }); p.ball(-4, -28, 8, 1.6, '#ffdf8a', { flat: .8 })
  p.edge()
}
// A lying wheel with pegs below its rim, a quarter turn in n steps.
const lying = (rx, ry, h, pegs, hex, turn) => p => {
  range(pegs, k => { const a = turn + k * TAU / pegs, s = Math.sin(a); if (s > -.05) p.fill(Math.cos(a) * (rx - 2) - 1, s * ry + h - 2, s > .5 ? 3 : 2, 5, PALE, s > .5 ? 4 : 2) })
  side(p, 0, 0, rx, ry, h, hex, (a, j) => j === 0 ? 1 : j === h - 1 ? -1 : 0)
  top(p, 0, 0, rx, ry, hex, (x, y) => 4 - (hash3(x >> 2, y, 5) < .2 ? 1 : 0))
  const [a, b] = [rx * .78, ry * .66]
  for (let y = -Math.ceil(b); y <= b; y++) for (let x = -Math.ceil(a); x <= a; x++) if ((x / a) ** 2 + (y / b) ** 2 <= 1) p.cut(x, y)
  range(2, k => { const q = turn + k * TAU / 4, c = Math.cos(q) * rx * .84, s = Math.sin(q) * ry * .76; p.line(-c, -s, c, s, hex, 3, rx > 20 ? 3 : 2); p.line(-c, -s - 1, c, s - 1, hex, 5, 1) })
  p.edge()
}
// A standing gear with a multiple of four teeth.
const toothed = (r, teeth, hex, turn) => p => {
  for (let y = -r - 3; y <= r + 3; y++) for (let x = -r - 3; x <= r + 3; x++) {
    const d = Math.hypot(x, y), a = Math.atan2(y, x) - turn
    if (d > (mod(a / TAU * teeth, 1) < .5 ? r + 2.6 : r)) continue
    const hole = mod(a / TAU * 4, 1), in_ = d > r * .38 && d < r * .74 && hole > .2 && hole < .8
    if (!in_) p.set(x, y, K(d < 2.4 ? GOLD : hex)[clamp(Math.round(3 - (x + y) / r * .9 + (d > r - 2 && d <= r ? .8 : 0)), 1, 5)])
  }
  p.edge()
}
const pole = (h, w, hex, f) => p => { p.post(-w >> 1, 0, w, h, hex, .1); const x = Math.round((f / 6 - .5) * (w - 2)); p.fill(x, 0, 1, h, hex, 1); p.edge() }

export const ROOMS = {
  'room.windmill': {
    inside: inMill,
    wall: { mat: 'wash', hex: '#ece2cc', high: 84, low: { mat: 'stone', hex: ROCK, h: 24 }, rail: '#d8cbb2', beam: OAK, posts: [CORNER, WIDE - CORNER] },
    floor: { mat: 'boards', hex: '#c08a58' }, cap: '#8f7f70', sill: '#b9ac98',
    windows: [{ ...PANE, view: 'meadow', reach: 74 }],
    things: [
      { kind: stones, x: AXLE, y: FRONT, of: 0, o: { size: [104, 76, 46, 68] } },
      { kind: sacks, x: 264, y: 166, of: 1, o: { size: [72, 66, 36, 58] } },
      { kind: frame, x: HOIST[0], y: HOIST[1], of: 2, o: { size: [88, 66, 44, 58] } },
      { kind: doorstep, x: 198, y: 112, of: 3, o: { size: [36, 26, 18, 20] } },
      { kind: 'rug', x: 156, y: 236, flat: true, o: { w: 44, h: 16, hex: '#5f8f6a' } },
      { kind: 'hanging', x: 180, y: 150, up: 90, o: { hex: '#4f7f86' } },
    ],
    decor(p, { floor, W }) {
      // The ledger on its desk.
      p.shadow(158, 97, 18, 4)
      board(p, 145, 72, 26, 24, OAK, { v: 3, step: 6, along: false }); p.fill(149, 78, 18, 13, OAK, 1); p.fill(150, 79, 16, 11, OAK, 3); p.ball(158, 84, 1.4, 1.4, GOLD); p.fill(145, 95, 26, 1, OAK, 0)
      p.poly([[142, 72], [174, 72], [170, 60], [146, 60]], PALE, (x, y) => y > 70 ? 2 : 4)
      p.poly([[148, 70], [150, 62], [158, 63], [158, 71]], '#fff6de', 5); p.poly([[168, 70], [166, 62], [158, 63], [158, 71]], '#fff6de', 4); p.line(158, 63, 158, 71, OAK, 2)
      range(3, k => { p.fill(151, 64 + k * 2, 5, 1, '#8a7a70', 3); p.fill(160, 64 + k * 2, 5, 1, '#8a7a70', 3) }); p.line(171, 61, 175, 51, CREAM, 5, 2)
      // Stairs along the wall up to the bins.
      range(8, k => { const x = 183 + k * 7, y = 92 - k * 8; p.fill(x, y + 3, 9, 5, DARK, 0); p.plank(x - 1, y, 11, 3, PALE, 4) })
      p.line(181, 97, 241, 28, OAK, 2, 4); p.line(180, 96, 240, 27, OAK, 4, 2)
      range(5, k => { const x = 185 + k * 12, y = 90 - k * 13.7; p.line(x, y, x, y - 14, PALE, 3, 2) }); p.line(182, 79, 238, 15, PALE, 4, 2)
      // On the left a sieve, on the right a scoop and a string of onions.
      const sieve = [33, 92]; p.ball(...sieve, 8, 9, OAK); p.ball(...sieve, 6, 7, CREAM, { flat: .9, lo: 3 }); range(4, k => { p.line(sieve[0] - 4 + k * 3, 87, sieve[0] - 4 + k * 3, 97, TAN, 3); p.line(28, 88 + k * 3, 38, 88 + k * 3, TAN, 3) })
      p.line(283, 72, 283, 86, WOOD, 3, 2); p.ball(283, 90, 4, 5, IRON, { flat: .4 }); p.line(272, 62, 272, 70, TAN, 4); range(4, k => p.ball(271 + k % 2 * 3, 72 + k * 4, 2.8, 2.8, '#c9803f'))
      // Flour gets everywhere: thick around the stones, thin towards the door.
      range(460, k => {
        const a = hash3(k, 1, 11) * TAU, d = 36 + hash3(k, 2, 11) ** 2 * 120, x = Math.round(AXLE + Math.cos(a) * d * 1.25), y = Math.round(176 + Math.sin(a) * d * .6)
        range(1 + hash3(k, 3, 11) * 4 | 0, i => { if (floor[y * W + x + i] && floor[(y - 4) * W + x + i]) p.set(x + i, y, K(hash3(k, 4, 11) < .4 ? '#efe0c4' : '#d9b98f')[4]) })
      })
    },
    lamps: [{ x: 176, y: 134, r: 124 }, { x: 180, y: 64, r: 58, power: .8 }, { x: 200, y: 184, r: 84, color: [255, 196, 112], flicker: true }, { x: 74, y: 150, r: 84, power: .7 }],
    moves: { 0: [18, 36, 116, 192], 2: [190, 20, 270, 216] },
    live(E) {
      const { c, t, S, image, rect } = E, turn = milling(t), fast = clamp(milling.speed || 0, 0, 3), dark = S.night
      const still = (key, size, paint) => image('mill.' + key, () => { const p = new Pix(...size); paint(p); return p })
      const frameOf = (a, n) => Math.floor(mod(a / (TAU / 4), 1) * n)
      // The sails pass the window, behind its bars.
      E.put(-50, () => {
        const { x, y, w, h } = PANE, tone = (hex, v) => { const q = K(hex)[v], k = 1 - dark * .72 - S.wet * .2; return `rgb(${q[0] * k | 0},${q[1] * k | 0},${Math.min(255, q[2] * k + dark * 26) | 0})` }
        c.save(); c.beginPath(); for (const [a, b, d, e] of [[1, 1, 10, 13], [13, 1, 10, 13], [1, 16, 10, 13], [13, 16, 10, 13]]) c.rect(x + a, y + b, d, e); c.clip()
        range(4, n => {
          const q = mod(turn, TAU) + n * TAU / 4, u = Math.cos(q), v = Math.sin(q), at = (d, e) => [x + w / 2 + u * d - v * e, y - 36 + v * d + u * e]
          const strip = (pts, hex) => { c.fillStyle = hex; c.beginPath(); for (const [d, e] of pts) c.lineTo(...at(d, e)); c.fill() }
          strip([[10, 0], [78, 0], [78, 15], [10, 15]], tone('#f7ead0', 4)); strip([[4, -3], [80, -3], [80, 1], [4, 1]], tone(DARK, 2)); range(7, k => strip([[16 + k * 9, 0], [17.6 + k * 9, 0], [17.6 + k * 9, 15], [16 + k * 9, 15]], tone(OAK, 3)))
        })
        c.restore()
      })
      // An iron shaft under the ceiling takes the turning over to the hoist.
      const small = -turn * 7, iron = AXLE + 47
      E.put(-40, () => {
        rect(iron, 17, ROPE - iron + 5, 4, '#2a2030'); rect(iron, 18, ROPE - iron + 4, 2, '#7f8996')
        range(12, k => rect(iron + 5 + mod(k * 12 + turn * 9, 144), 18, 3, 1, '#c3ccd4'))
        E.at(still('pole.iron' + Math.floor(mod(small, 1) * 6), [10, 36, 5, 2], pole(30, 4, IRON, Math.floor(mod(small, 1) * 6))), iron, 18)
        const f = frameOf(small, 8); E.at(still('small' + f, [34, 26, 17, 8], lying(12, 4, 7, 8, PALE, f / 8 * TAU / 4)), iron, WHEEL + 3)
      })
      E.put(FRONT + .1, () => {
        const f = frameOf(turn * 2.6, 12), s = Math.floor(mod(turn * 2.6 * 2, 1) * 6), jog = Math.round(Math.sin(t * 18) * Math.min(1, fast * .5)), y = FRONT - 48
        E.at(still('stone' + f, [56, 24, 28, 12], p => furrow(p, f)), AXLE, y)
        range(5, n => { const q = mod(t * 2.2 + n / 5, 1); rect(AXLE - 3 + n, y - 9 + q * 8, 1, 2, '#ffd873') })
        E.at(still('hopper', [52, 46, 26, 40], hopper), AXLE + jog, y - 2)
        E.at(still('low' + s, [14, 66, 7, 2], pole(y - 30 - WHEEL, 8, OAK, s)), AXLE, WHEEL + 2)
        E.at(still('great' + f, [90, 40, 45, 16], lying(38, 10, 7, 24, OAK, f / 12 * TAU / 4)), AXLE, WHEEL)
        E.at(still('high' + s, [14, 40, 7, 2], pole(WHEEL - 21, 8, OAK, s)), AXLE, 22)
        // Flour runs down the spout, more of it in a strong wind and when somebody feels it.
        const much = fast + (E.since(0) < 3 ? 3 : 0)
        range(3 + much * 3 | 0, n => { const q = mod(t * 1.7 + n * .29, 1); rect(AXLE + 18 + q * 4 + n * 5 % 4, FRONT - 17 + q * 8, 2, 2, '#fffdf6') })
        range(4 + much | 0, n => { const q = mod(t * .22 + n / 6, 1), r = 2 + Math.round(q * 5); c.globalAlpha = .34 * Math.sin(q * Math.PI) * Math.min(1, .5 + much * .3); const u = Math.round(AXLE + 27 + Math.sin(n * 4 + t * .5) * 13), v = Math.round(FRONT - 12 - q * 34); rect(u - r, v - r / 2, r * 2, r, '#fffaf0'); rect(u - r / 2, v - r, r, r * 2, '#fffaf0') })
        c.globalAlpha = 1
      })
      E.put(HOIST[1] + .1, () => {
        const [x, front] = HOIST, y = front - 22, pull = E.since(2), quick = pull < 4 ? pull * 4 : 0, f = frameOf(turn * 2.2 + quick, 12), g = frameOf(-(turn * 2.2 + quick) * 1.5, 12)
        E.at(still('gear' + f, [40, 40, 20, 20], toothed(11, 16, IRON, f / 12 * TAU / 4)), x - 9, y); E.at(still('cog' + g, [30, 30, 15, 15], toothed(7, 12, '#b98a3a', g / 12 * TAU / 4 + .1)), x + 11, y + 3)
        // The rope goes up to the shaft; touched, the hoist lifts a sack to the bins.
        rect(ROPE - 1, 20, 3, front - 62, '#3a2734'); rect(ROPE, 20, 1, front - 62, '#e9cf98'); range(14, n => rect(ROPE, 20 + mod(n * 10 - turn * 14 - quick * 6, front - 65), 1, 3, '#a07c4a'))
        if (pull < 4) { const up = Math.round(pull / 4 * 96); E.at(still('load', [30, 34, 15, 30], p => { sack(p, 0, 0, 1.1, BLUE); p.edge() }), ROPE, front - 50 - up) }
        rect(x - 31, y - 14, 1, 4, '#3a2734'); rect(x - 35, y - 10, 9, 11, '#3a2f3c'); rect(x - 34, y - 8, 7, 7, '#ffe08a'); rect(x - 32, y - 7, 3, 5, '#fff6cf')
      })
      // Whoever stands under the great wheel gets a little flour on the head.
      if (fast > 1) for (const [x, y] of E.people) if (Math.hypot(x - AXLE, (y - 160) * 1.2) < 62) E.put(y + 1, () => range(3, n => { const q = mod(t * .8 + n / 3, 1); rect(x - 7 + n * 6, y - 44 + q * 18, 1, 1, '#fffdf6') }))
    },
  },
}
