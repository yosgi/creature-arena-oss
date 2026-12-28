// What stands about in the Misty Woods: what people built to live with the fog, and what the wood
// grew by itself. Shapes only; what moves is in fog_woods_live.js.
import { boards, door, pane, stones, tint } from './ranch_houses.js'
import { DARK, IRON, clamp, rock, hash3, K } from './pix.js'

const WET = '#7f6a58', PALE = '#b59a78', MOSS = '#6f9a5c', DEEP = '#3f6b57', BRASS = '#d9a84a', LINEN = '#dfe8e4', CLAY = '#a8705a', SLATE = '#7d8a90', FERN = '#5a9468'
const tuft = (p, x, y, n = 3, hex = FERN) => { for (let k = -n; k <= n; k++) p.line(x + k, y, x + k * 2.6, y - 7 + Math.abs(k) * 1.6, hex, 3 + (k & 1)) }
const moss = (p, x, y, w, seed = 1) => { for (let i = 0; i < w; i++) { const d = 1 + Math.floor(hash3(i >> 1, seed, 3) * 3); for (let j = 0; j < d; j++) p.set(x + i, y + j, K(MOSS)[j ? 2 : 4]) } }
const shingles = (p, x0, x1, top, rows, lean) => { for (let r = 0; r < rows; r++) for (let x = x0 - r * lean; x <= x1 + r * lean; x++) for (let j = 0; j < 5; j++) { const n = Math.floor((x + r * 3 + 300) / 7), seam = (x + r * 3 + 300) % 7 === 0; p.set(x, top + r * 5 + j, (hash3(n, r, 4) < .22 ? K(MOSS) : K('#6b7f86'))[clamp((j === 0 ? 4 : j === 4 ? 1 : 3) - (seam ? 1 : 0) - (hash3(n, r, 5) < .3 ? 1 : 0), 0, 5)]) } }

// The cabin beside the halt: planks, a mossy roof that joins the one of the shelter, a stovepipe, and a lamp in the window.
export const cabin = [112, 124, 50, 112, p => {
  stones(p, -36, -10, 72, 10, '#8f978f', 4); boards(p, -36, -56, 72, 47, '#8f6f55', { size: 8, seed: 3 })
  for (const x of [-38, 33]) p.post(x, -58, 6, 58, WET, .25)
  tint(p, -36, -56, 72, 7, .68); door(p, 22, 38, '#5d7f70', { x: 0 }); pane(p, 17, -44, 12, 14, { frame: '#c9a87c' }); pane(p, -30, -44, 12, 14, { frame: '#c9a87c' })
  p.edge()
  p.post(18, -104, 7, 22, IRON, 0); p.fill(16, -106, 11, 3, IRON, 4)
  shingles(p, -32, 32, -90, 7, 1.7); p.plank(-45, -55, 90, 3, WET, 3); p.plank(-32, -92, 65, 3, WET, 4); moss(p, -30, -92, 44, 9); moss(p, -42, -66, 26, 4)
  // Firewood under the eaves and a kettle to catch the drops.
  for (const [x, y] of [[-31, -4], [-24, -4], [-28, -10]]) { p.ball(x, y, 3.8, 3.8, WET); p.ball(x, y, 2.4, 2.4, PALE, { flat: .8 }) }
  p.ball(28, -5, 6, 5, CLAY); p.fill(23, -10, 11, 1, '#8fc3c9', 4); p.edge().shadow(3, 1, 44, 6)
}]
export default {
  // A great fallen trunk, hollow at its left end, with a nest inside and a little bell over the opening.
  fw_hollowlog: [116, 56, 54, 46, p => {
    for (let x = -30; x <= 48; x++) { const q = 17 - (x + 30) / 78 * 6, y = -17 + (x + 30) * .05; for (let j = -q; j <= q; j++) { const u = j / q; p.set(x, y + j, (u < -.35 && hash3(x + 60 >> 2, j + 40 >> 1, 5) < .66 ? K(MOSS) : K(WET))[clamp(Math.round(3.2 - u * 1.7 - (hash3(x + 60 >> 3, j + 40 >> 1, 6) < .24 ? 1 : 0)), 0, 5)]) } }
    p.ball(-30, -17, 10, 17, PALE, { flat: .6 }); p.ball(-30, -16, 7.5, 13.5, '#33292c', { flat: 1, lo: 0 }); p.ball(-30, -6, 6.5, 3.6, '#b9a07a', { noise: .8 }); p.ball(-31, -8, 2, 1.4, '#e8e0d0'); p.ball(-27, -5, 1.6, 1.6, '#a8703f')
    p.line(20, -28, 27, -43, WET, 3, 3); p.line(27, -43, 34, -46, WET, 3); p.line(27, -43, 24, -49, WET, 2)
    for (const [x, y] of [[-6, -33], [2, -32], [10, -31]]) p.ball(x, y, 4.4, 2.6, '#d9c39c', { half: true })
    p.edge().shadow(9, 0, 46, 6); tuft(p, -44, 1, 2); tuft(p, 44, 1, 3)
  }],
  // Where the fox crept in: an old stump, roots spread wide, with a dry hole under them.
  fw_foxstump: [84, 52, 42, 30, p => {
    const D = 5 // low, and a little down in its cell: the road runs behind it, and nobody there may seem to stand on the rim
    for (const [x, y, w] of [[-31, 5, 6], [-19, 9, 5], [21, 9, 5], [32, 4, 6]]) for (let k = 0; k <= 18; k++) { const q = k / 18; p.ball(x * q, D - 14 * (1 - q) ** 2 + y * q, w * (1 - q * .6), 4.6 * (1 - q * .5), WET, { noise: .7 }) }
    for (let y = -24; y < 6; y++) { const k = -y / 24, half = 15 + 6 * Math.max(0, 1 - k) ** 3, ragged = y < -17; for (let x = -half; x <= half; x++) { if (ragged && y < -18 - hash3(Math.round(x + 60) >> 2, 4, 5) * 7) continue; const u = x / half, bark = hash3(Math.round(x + 60) >> 1, (y + 200) >> 3, 9) < .32 ? 1 : 0; p.set(x, y + D, (u < -.4 && hash3(Math.round(x + 60) >> 1, (y + 200) >> 1, 8) < .55 ? K(MOSS) : K(WET))[clamp(Math.round(3 - u * 1.6) - bark, 0, 5)]) } }
    p.ball(0, D - 20, 11, 3.4, PALE, { flat: .6, noise: .7 }); p.ball(1, D - 20, 5.5, 1.7, '#4a3b36', { flat: 1, lo: 1 })
    // The hole: an arch between two roots, leaves and dry grass spilling out of it.
    for (let y = -14; y < 7; y++) { const half = y < -6 ? Math.sqrt(1 - ((y + 6) / 8.5) ** 2) * 9.5 : 9.5; for (let x = -half; x <= half; x++) p.set(x, y + D, K('#33292c')[y < -4 ? 0 : 1]) }
    for (let k = 0; k < 26; k++) { const x = -10 + hash3(k, 1, 7) * 21, y = D + 3 + hash3(k, 2, 7) * 6; p.fill(x, y, 3, 1, ['#b08a4e', '#9a7048', '#c9a96a', '#84803f'][k % 4], 3 + k % 2) }
    moss(p, -15, D - 23, 14, 3); moss(p, 6, D - 15, 8, 6); for (const [x, y] of [[14, D - 11], [17, D - 7]]) p.ball(x, y, 3.6, 2, '#d9c39c', { half: true })
    p.edge().shadow(0, D + 6, 36, 7); tuft(p, -27, D + 8, 2); tuft(p, 26, D + 9, 2)
  }],
  // The home in the hollow: one long trunk that fell across the northern side, soft with moss, glowing caps on it ...
  fw_nestlog: [128, 62, 16, 50, p => {
    for (let x = -12; x <= 86; x++) { const q = 11 + (x + 12) / 98 * 5, y = -13 - (x + 12) * .03 + Math.sin(x * .07) * 1.2; for (let j = -q; j <= q; j++) { const u = j / q; p.set(x, y + j, (u < -.05 + hash3(x + 60 >> 2, 3, 4) * .5 && hash3(x + 60 >> 1, j + 40 >> 1, 5) < .8 ? K(MOSS) : K(WET))[clamp(Math.round(3.2 - u * 1.7 - (hash3(x + 60 >> 3, j + 40 >> 1, 6) < .24 ? 1 : 0)), 0, 5)]) } }
    p.ball(86, -16, 7, 15.5, PALE, { flat: .6, noise: .3 }); p.ball(86, -16, 4, 9, '#8d6f55', { flat: .8 }); p.ball(86, -16, 1.8, 4, PALE, { flat: .8 })
    p.line(-10, -12, -15, -26, WET, 3, 3); p.line(-15, -26, -13, -34, WET, 2, 2); p.line(24, -24, 31, -37, WET, 3, 3); p.line(31, -37, 38, -39, WET, 2, 2); p.line(62, -28, 58, -40, WET, 2, 2)
    for (const [x, y, r] of [[8, -25, 4], [14, -26, 5], [46, -28, 5], [52, -27, 3.6]]) { p.fill(x - 1, y, 2, 5, LINEN, 3); p.ball(x, y, r, r * .7, '#7fc7b8', { half: true }); p.set(x - 2, y - 2, [240, 255, 246]) }
    // Three round holes the little ones look out of.
    for (const x of [2, 33, 68]) { p.ball(x, -11, 5.6, 5, '#33292c', { flat: 1, lo: 0 }); p.fill(x - 3, -7, 7, 2, '#c9a96a', 4) }
    p.edge().shadow(38, 1, 54, 6); tuft(p, -12, 1, 2); tuft(p, 50, 1, 3)
  }],
  // ... and a shorter one on its eastern side, with the root plate towards the viewer.
  fw_nestend: [76, 54, 18, 44, p => {
    for (let x = -4; x <= 46; x++) for (let j = -11; j <= 11; j++) { const u = j / 11; p.set(x, -12 + j, (u < .1 && hash3(x + 60 >> 1, j + 40 >> 1, 5) < .75 ? K(MOSS) : K(WET))[clamp(Math.round(3 - u * 1.7 - (hash3(x + 60 >> 3, j + 40 >> 1, 6) < .24 ? 1 : 0)), 0, 5)]) }
    for (let k = 0; k < 9; k++) { const a = k / 9 * 6.28, l = 12 + hash3(k, 3, 3) * 7; p.line(-3, -13, -3 + Math.cos(a) * l * .7, -13 + Math.sin(a) * l * .95, WET, 2 + k % 3, 3) }
    p.ball(-3, -13, 9, 12, '#7d6247', { noise: .9 }); p.ball(-3, -12, 4, 5, '#33292c', { flat: 1, lo: 0 }); p.edge().shadow(20, 1, 32, 5); tuft(p, 44, 1, 2)
  }],
  // A flat truck of the timber line. Birch logs are gone; moss and small flowers ride on it now.
  fw_truck: [84, 50, 18, 38, p => {
    for (const x of [2, 36]) { p.ball(x, -5, 6.5, 6, IRON); p.ball(x, -5, 3, 2.8, '#8a5a44', { flat: .5 }); p.fill(x - 1, -6, 2, 2, IRON, 5) }
    p.plank(-13, -16, 66, 7, '#8a5a44', 3); p.plank(-15, -20, 70, 5, WET, 4); for (const x of [-13, 50]) p.post(x, -34, 4, 15, IRON, .3)
    p.fill(54, -15, 5, 3, IRON, 3); p.fill(-19, -15, 5, 3, IRON, 3); p.ball(18, -24, 17, 5, WET, { noise: .5 }); p.ball(35, -24, 4, 5, PALE, { flat: .6 })
    moss(p, -8, -21, 24, 4); moss(p, 6, -29, 20, 6); moss(p, 40, -21, 12, 2)
    for (const [x, y, c] of [[-6, -24, '#eef4ee'], [-1, -25, '#b39ada'], [45, -24, '#eef4ee'], [10, -31, '#b39ada'], [15, -32, '#eef4ee']]) { p.line(x, y + 4, x, y, FERN, 3); p.fill(x - 1, y - 1, 3, 2, c, 4) }
    p.edge().shadow(18, 1, 38, 5); tuft(p, -8, 2, 3); tuft(p, 20, 2, 2); tuft(p, 46, 2, 3)
  }],
  // What the stream has left of the bridge of that line.
  fw_piles: [72, 40, 32, 28, p => { for (const [x, y, h] of [[-22, -4, 14], [-22, 6, 9], [0, -4, 20], [0, 7, 12], [22, -4, 11], [22, 6, 17]]) { p.post(x - 2, y - h, 5, h, WET, .3); p.fill(x - 2, y - h, 5, 1, PALE, 4); p.fill(x - 4, y, 9, 1, '#a9cdd0', 4) } p.line(-1, -20, 21, -13, WET, 3, 3); moss(p, -2, -25, 5, 2); p.edge() }],
  // Low rails for the two decks over the stream: posts and a rope behind the people, only stumps in front of them. 1 is the road bridge.
  fw_footrail: [116, 34, 14, 26, (p, v) => { const w = v ? 71 : 95; for (let x = -12; x <= w - 12; x += (w - 4) / 4) p.post(Math.round(x), -13, 4, 17, WET, .2); for (let k = 0; k < 4; k++) { const a = -10 + k * (w - 4) / 4, l = (w - 4) / 4; for (let i = 0; i <= l; i++) p.fill(a + i, -10 + Math.round(Math.sin(i / l * Math.PI) * 3), 1, 2, '#c9b48c', i % 4 < 2 ? 4 : 3) } p.plank(-12, 2, w, 3, WET, 3); p.edge() }],
  fw_footpost: [116, 24, 14, 14, (p, v) => { const w = v ? 71 : 95; p.plank(-12, 1, w, 5, WET, 2); for (const x of [-12, w - 16]) { p.post(x, -8, 5, 14, WET, .2); p.fill(x, -9, 5, 1, PALE, 4) } p.edge() }],
  // The bell itself hangs from the arm and is drawn by fog_woods_live.js, because it swings.
  fw_bellpost: [44, 74, 16, 66, p => {
    rock(p, 0, -1, 8, 5, SLATE, 3); p.post(-2, -56, 5, 54, WET, .2); p.plank(-4, -58, 26, 4, PALE); p.line(2, -46, 13, -55, WET, 2, 2)
    p.fill(-4, -61, 9, 3, WET, 4); moss(p, -4, -62, 9, 2); p.line(-3, -46, -10, -46, IRON, 2); p.fill(-13, -43, 7, 2, IRON, 3); p.fill(-12, -41, 5, 8, '#ffe2a0', 3); p.fill(-13, -33, 7, 2, IRON, 2); p.fill(-10, -46, 1, 3, IRON, 2); p.edge().shadow(2, 1, 11, 4); tuft(p, -8, 1, 2)
  }],
  // Mesh between two tall poles, a gutter below it and a jar at its end.
  fw_net: [112, 92, 16, 82, p => {
    for (const x of [0, 72]) { p.post(x - 2, -74, 5, 75, WET, .2); p.fill(x - 3, -76, 7, 3, PALE, 4) }
    p.plank(2, -72, 69, 2, PALE); p.plank(2, -18, 76, 4, PALE, 3); p.fill(3, -18, 74, 1, '#8fc3c9', 4)
    p.ball(82, -7, 8, 8, CLAY); p.fill(76, -15, 13, 2, CLAY, 4); p.fill(78, -15, 9, 1, '#8fc3c9', 4); p.edge().shadow(40, 1, 46, 4)
    // Wide meshes of thin thread without an outline: whoever walks behind it stays easy to see.
    for (let y = -70; y < -20; y++) for (let x = 3; x < 70; x++) { const sag = Math.round(Math.sin((x - 3) / 67 * Math.PI) * 3); if ((x + y + 200) % 9 === 0 || (x - y + 200) % 9 === 0) p.set(x, y + sag, K(LINEN)[hash3(x, y, 6) < .2 ? 5 : 4], 225) }
  }],
  // Jars that catch the dew, one with a wooden lid.
  fw_jars: [56, 34, 14, 26, p => {
    p.ball(0, -9, 10, 10, CLAY); p.fill(-6, -20, 13, 3, CLAY, 4); p.ball(0, -20, 5, 1.6, '#7fb6bd', { flat: 1, lo: 4 })
    p.ball(22, -8, 9, 9, '#8d7a86'); p.plank(15, -19, 15, 3, PALE); p.fill(20, -21, 5, 2, WET, 3); p.edge().shadow(12, 1, 22, 4); tuft(p, 34, 1, 2)
  }],
  // The halt of the little train: four posts, a mossy roof and a bench under it.
  fw_halt: [140, 104, 14, 92, p => {
    for (const x of [2, 106]) p.post(x - 2, -62, 5, 40, WET, .2)
    p.poly([[8, -58], [102, -58], [102, -22], [8, -22]], '#59696a', 1)
    for (let x = 12; x < 100; x += 8) p.fill(x, -58, 1, 36, '#59696a', 2)
    p.plank(20, -26, 66, 4, PALE, 4); p.plank(20, -20, 66, 3, PALE, 2); for (const x of [24, 80]) p.fill(x, -17, 3, 12, WET, 2)
    p.plank(42, -52, 26, 12, PALE, 4); p.ball(55, -46, 4, 4, IRON); p.fill(54, -48, 1, 3, IRON, 5)
    shingles(p, 0, 108, -84, 6, 1.4); p.plank(-6, -54, 122, 3, WET, 3); moss(p, 4, -86, 100, 7)
    for (const x of [0, 108]) p.post(x - 2, -52, 5, 53, WET, .2)
    p.edge().shadow(54, 1, 62, 5)
  }],
  // A lamp with a wide hat, so that the fog glows below it.
  fw_lamp: [32, 66, 15, 58, p => { p.post(-2, -40, 4, 41, IRON, .1); p.fill(-5, -50, 10, 10, '#ffe2a0', 4); p.fill(-5, -50, 1, 10, IRON, 2); p.fill(4, -50, 1, 10, IRON, 1); p.fill(-1, -50, 1, 10, IRON, 2); p.poly([[-10, -50], [10, -50], [4, -55], [-4, -55]], IRON, 3); p.fill(-1, -57, 3, 3, IRON, 4); p.fill(-6, -40, 12, 2, IRON, 2); p.edge().shadow(1, 1, 8, 3) }],
  // The oldest trees of the wood stand round the hollow: more root than trunk.
  fw_elder: [150, 172, 75, 160, (p, v) => {
    for (const [x, y, w] of [[-38, 0, 9], [-20, 3, 8], [18, 3, 8], [40, 0, 9]]) for (let k = 0; k <= 20; k++) { const q = k / 20; p.ball(x * q, -16 * (1 - q) ** 2 + y * q, w * (1 - q * .7), 5 * (1 - q * .5), WET, { noise: .6 }) }
    for (let y = -86; y < 2; y++) { const k = -y / 86, half = 13 + 9 * (1 - k) ** 3 - k * 3, bend = Math.sin(k * 3 + v) * 4; for (let x = -half; x <= half; x++) { const u = x / half, bark = hash3(Math.round(x + 60) >> 1, (y + 200) >> 3, v + 5) < .3 ? 1 : 0; p.set(x + bend, y, (u < -.45 && hash3(Math.round(x + 60) >> 1, (y + 200) >> 1, 8) < .5 ? K(MOSS) : K(WET))[clamp(Math.round(3 - u * 1.6) - bark, 0, 5)]) } }
    p.ball(3, -34, 6, 9, '#2f2a2c', { flat: 1, lo: 1 })
    p.leaves([[-52, -84, 15], [-40, -98, 19], [-24, -112, 20], [-34, -80, 14], [-12, -88, 17], [4, -128, 21], [-12, -136, 14], [22, -118, 19], [40, -102, 18], [52, -88, 14], [30, -84, 17], [10, -98, 20], [14, -80, 13]].map(([x, y, r]) => [v ? -x : x, y, r]), DEEP, 4 + v)
    for (let n = 0; n < 9; n++) { const x = -52 + n * 13, l = 8 + hash3(n, v, 9) * 16; p.line(x, -74, x + 1, -74 + l, MOSS, n % 2 ? 3 : 4) }
    p.edge().shadow(0, 2, 50, 9)
  }],
  // The stone that gives your words back: two leaning halves with a hollow between them.
  fw_echo: [68, 70, 26, 60, p => { rock(p, -6, -20, 9, 32, SLATE, 5); rock(p, 18, -16, 12, 27, SLATE, 8); p.poly([[1, 0], [9, 0], [8, -14], [5, -24], [2, -14]], '#39444b', 2); moss(p, -13, -46, 13, 3); moss(p, 10, -38, 15, 6); p.edge().shadow(4, 1, 28, 6); tuft(p, -24, 1, 2); tuft(p, 34, 1, 2) }],
  // The light of the two lamps on the bridge (bridgeRails in fog_art.js); only a tuft of moss to see.
  fw_bridgelight: [16, 12, 8, 10, p => { moss(p, -4, -2, 8, 2) }],
  fw_stump: [40, 32, 18, 24, p => { p.post(-11, -13, 23, 14, WET, .3); p.ball(0, -13, 12, 5, PALE, { flat: .7 }); for (const r of [8, 5, 2]) for (let a = 0; a < 40; a++) p.set(Math.cos(a / 6.4) * r, -13 + Math.sin(a / 6.4) * r * .4, K(PALE)[2]); for (const s of [-1, 1]) p.line(s * 10, -4, s * 16, 0, WET, 2, 3); p.edge().shadow(0, 1, 17, 4) }],
  fw_logs: [84, 46, 16, 38, p => { for (const [x, y] of [[0, -7], [17, -7], [34, -7], [51, -7], [8, -20], [25, -20], [42, -20]]) { p.ball(x, y, 8, 7.5, WET); p.ball(x, y, 6, 5.6, PALE, { flat: .8 }); p.ball(x, y, 2.5, 2.2, WET, { flat: .8 }) } for (const x of [-9, 60]) p.post(x, -22, 3, 23, DARK, .2); p.edge().shadow(25, 1, 38, 4) }],
  // A child of the wood with a stake and a strip of cloth. 0 to 5: how many stand (PLAY fw_plant).
  fw_nursery: [112, 40, 14, 32, p => { for (let i = 0; i < 5; i++) { p.ball(i * 21, 0, 8, 3, '#6d5340', { flat: .4 }); p.post(i * 21 + 5, -16, 2, 16, PALE, .1) } p.edge().shadow(42, 2, 52, 4) }],
  // The two stones of the gate stand on both sides of the road. The northern one has a hand cut into it, polished by
  // everybody who came by; the southern one has lost its top, so that it hides less of the road.
  fw_gate: [62, 112, 28, 100, (p, v) => {
    const n = v ? 4 : 6
    for (let r = 0; r < n; r++) { const w = 20 - r * .8 + (hash3(r, v, 2) * 2 | 0), y = -12 - r * 13; for (let j = 0; j < 13; j++) for (let x = -Math.round(w); x <= w; x++) p.set(x, y + j, K(SLATE)[clamp(Math.round(3.2 - x / w * 1.2 - (j > 11 ? 1.4 : j < 2 ? -1 : 0) + (hash3((x + 40) >> 2, r * 5 + (j >> 2), v + 3) - .5)), 0, 5)]) }
    if (v) { p.poly([[-17, -52], [-15, -60], [-6, -57], [2, -66], [9, -58], [17, -55], [17, -51]], SLATE, x => x < 0 ? 4 : 2); p.line(4, -50, -2, -34, SLATE, 1); p.line(-2, -34, 3, -22, SLATE, 1) }
    else { rock(p, 0, -80, 17, 9, SLATE, 4); p.plank(-21, -80, 43, 5, SLATE, 4) }
    if (!v) {
      // A sunk field with a hand in it: a palm, four fingers and a thumb.
      p.fill(-12, -57, 25, 34, SLATE, 1); p.fill(-11, -56, 24, 33, SLATE, 2); p.fill(-11, -56, 24, 1, SLATE, 0); p.fill(-11, -24, 24, 1, SLATE, 5)
      const HAND = '#a9b5b2'
      p.ball(1, -34, 7.4, 7.6, HAND, { flat: .6, lo: 3 })
      for (const [x, y, h] of [[-6, -46, 12], [-2, -51, 16], [2, -52, 17], [6, -48, 13]]) { p.fill(x, y, 3, h, HAND, 4); p.fill(x, y, 1, h, HAND, 5); p.fill(x + 3, y + 1, 1, h - 3, SLATE, 1) }
      p.line(-6, -33, -10, -40, HAND, 4, 3); p.ball(1, -34, 3.4, 3, '#ccd4cc', { flat: 1, lo: 5 })
    }
    moss(p, -16, v ? -57 : -88, 26, 5 + v); moss(p, 6, v ? -26 : -66, 14, 8); p.edge().shadow(2, 1, 25, 6); tuft(p, -20, 1, 3); tuft(p, 20, 1, 2)
  }],
  fw_glow: [32, 26, 15, 19, (p, v) => { for (const [x, y, r] of [[-6, -6, 5], [4, -11, 6], [9, -5, 4]].slice(0, v ? 2 : 3)) { p.fill(x - 1, y, 3, -y, LINEN, 3); p.ball(x, y, r, r * .66, '#7fc7b8', { half: true }); p.set(x - 2, y - 2, [240, 255, 246]) } p.edge().shadow(1, 1, 11, 3) }],
  fw_fern: [34, 26, 16, 20, (p, v) => { for (let k = -4; k <= 4; k++) for (let i = 0; i < 13; i++) { const x = k * i * .3, y = -i * (1.4 - Math.abs(k) * .13) + Math.abs(k) * i * i * .022, q = i > 10 ? 0 : i % 2 ? 2 : 1; for (let a = -q; a <= q; a++) p.set(x + a, y, K(v ? '#4d8f78' : '#79b56a')[a < 0 ? 5 : a ? 2 : 3]) } p.edge().shadow(0, 1, 12, 3) }],
  fw_reeds: [30, 44, 14, 38, (p, v) => { for (let k = 0; k < 11; k++) { const x = -10 + k * 2, l = 15 + hash3(k, v, 3) * 16; p.line(x, 0, x + (k - 5) * .7, -l, '#93a860', 2 + k % 3, k % 2 ? 2 : 1); if (k % 3 === 1) p.fill(x + (k - 5) * .7 - 1, -l - 5, 3, 7, DARK, 3) } p.edge().shadow(0, 1, 12, 3) }],
  fw_boulder: [46, 36, 22, 28, (p, v) => { rock(p, 0, -9, 17, 14, SLATE, 3 + v); moss(p, -11, -22, 19, v + 4); p.edge().shadow(1, 1, 19, 5); tuft(p, -15, 1, 2) }],
  // Whoever dug here left a stake with a triangle of orange cloth.
  fw_stake: [30, 40, 12, 34, p => { p.post(-2, -25, 4, 26, PALE, .1); p.fill(-2, -26, 4, 2, PALE, 5); p.poly([[2, -23], [15, -19], [2, -13]], '#f0893a', (x, y) => y < -19 ? 4 : 3); p.fill(1, -23, 2, 11, IRON, 4); p.edge().shadow(1, 1, 7, 3) }],
  fw_bench: [60, 32, 15, 24, p => { for (const x of [-7, 28]) p.post(x, -11, 4, 12, WET, .2); p.plank(-11, -15, 46, 6, PALE, 4); p.plank(-11, -9, 46, 2, WET, 2); p.edge().shadow(12, 1, 25, 4) }],
}
