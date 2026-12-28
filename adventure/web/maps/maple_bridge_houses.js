// The houses of Maple Town, one picture for each, so that a house says who lives in it. Every house
// covers five cells at its foot (the clock tower three, Sprout Biotech seven). `panes` light up at
// night; maple_bridge_life.js draws their light, the smoke and whatever moves on a house.
import { K, WOOD, DARK, STONE, CREAM, RED, BLUE, GOLD, STRAW, LEAF, MAPLE, IRON, TAN, clamp, hash3 } from './pix.js'
import { ashlar, awning, beam, boards, brick, chimney, crate, dim, drain, dome, door, eyebrow, face, flowers, footing, gable, lamp, lantern, ledge, pane, plaster, pot, range, roof, shutters, tiles, vine } from './maple_bridge_parts.js'
import { SHOPS } from './maple_bridge_shops.js'
import { TALLS } from './maple_bridge_tall.js'

const HOUSES = {}
const ROSE = '#e58fa8', TEAL = '#3f8f92', SLATE = '#5f7387', OCHRE = '#d9a13c', THATCH = '#b3935a'

// The inn: three floors of dark timber with a balcony each. The guests' socks hang over the rail and
// maple ivy has taken the left corner up to the roof.
HOUSES.town_inn = { size: [156, 176, 78, 164], plate: [43, 'red'], panes: [[-48, -30, 16, 15], [32, -30, 16, 15], [-44, -68, 14, 17], [-7, -68, 14, 17], [30, -68, 14, 17], [-36, -103, 13, 15], [-6, -103, 13, 15], [23, -103, 13, 15], [-6, -133, 12, 11]], paint: p => {
  const wall = plaster('#f3e3c4', 4), tile = tiles('#a8483a', 'pan', 5)
  chimney(p, 36, -160, 12, 34, '#9a6a58')
  face(p, -42, -110, 84, 36, wall); face(p, -52, -74, 104, 40, wall); face(p, -56, -38, 112, 38, boards('#b98a58', { seed: 6 })); footing(p, -57, 57, 8, '#a59684')
  for (const x of [-43, -17, 13, 39]) beam(p, x, -110, 4, 36, '#7a4632')
  for (const x of [-53, -22, 18, 49]) beam(p, x, -74, 4, 40, '#7a4632')
  for (const x of [-57, -20, 16, 53]) beam(p, x, -38, 4, 32, '#6a3c2e')
  // A skirt roof between the floors, then the big one with its gable.
  roof(p, -44, 44, -82, -58, 58, -73, tile, { curl: 4 }); roof(p, -54, 54, -46, -64, 64, -35, tile, { curl: 4 })
  roof(p, -34, 34, -146, -54, 54, -108, tile, { curl: 5, belly: -.35 })
  gable(p, 0, -150, 24, -112, tile, wall, { band: 6 }); pane(p, -6, -134, 12, 11, { shape: 'arch', frame: '#7a4632', bars: [1, 0], within: 'cat' })
  for (const [x, y, w, h, within] of [[-36, -103, 13, 15, 'curtain'], [-6, -103, 13, 15, 'person'], [23, -103, 13, 15, 'curtain lamp'], [-44, -68, 14, 17, 'lamp'], [-7, -68, 14, 17, 'curtain'], [30, -68, 14, 17, 'person curtain']]) pane(p, x, y, w, h, { frame: '#8a5638', sill: false, within, cloth: '#d98a70' })
  // Balconies: a rail in front of each upper floor, with what the guests hang out to dry.
  for (const [y, half] of [[-87, 46], [-51, 56]]) {
    for (let x = -half; x < half; x += 5) p.fill(x, y - 9, 2, 11, WOOD, x < half * .3 ? 4 : 3)
    p.plank(-half - 2, y - 11, half * 2 + 4, 3, '#c98a4e', 4); p.plank(-half - 2, y + 1, half * 2 + 4, 4, '#8a5638', 3)
  }
  const sock = (x, y, c) => { p.fill(x, y, 4, 8, c, 4); p.fill(x, y + 6, 7, 4, c, 3); p.fill(x, y, 4, 2, CREAM, 5); p.fill(x, y + 8, 7, 1, c, 1) }
  sock(-32, -98, RED); sock(-24, -98, RED); sock(14, -98, '#6fae8c'); sock(27, -62, BLUE); sock(36, -62, GOLD)
  p.fill(-14, -62, 26, 11, '#f7eede', 4); p.fill(-14, -62, 26, 2, '#f7eede', 5); for (let x = -11; x < 11; x += 6) p.fill(x, -62, 2, 11, ROSE, 4); p.fill(-14, -52, 26, 1, '#f7eede', 1)
  flowers(p, 43, -61, 13, [RED, CREAM], 3, null)
  vine(p, -58, -30, -146, 0, 6)
  pane(p, 32, -30, 16, 15, { frame: '#8a5638', within: 'lamp books' }); pane(p, -46, -30, 16, 15, { frame: '#8a5638', within: 'person curtain', cloth: '#d98a70' }); drain(p, 51, -34)
  door(p, -11, -30, 22, 30, '#8c4a34', { two: true, glass: 17, trim: '#d9b98a' })
  lamp(p, -17, -24); lamp(p, 17, -24); pot(p, -28, 3, [RED, CREAM], 3); pot(p, 27, 3, [GOLD, CREAM], 5)
  // A luggage cart by the door.
  p.fill(39, -4, 20, 2, IRON, 3); p.line(58, -4, 61, -18, IRON, 3, 2); p.ball(43, 0, 2.4, 2.4, DARK); p.ball(55, 0, 2.4, 2.4, DARK); crate(p, 40, -4, 15, 9, '#5f8a9a'); crate(p, 43, -13, 11, 6, '#c9804a')
  p.edge().shadow(4, 2, 68, 9)
} }

// The old tea house: low, under a thick straw roof that nearly touches the ground, with a round
// window and three generations of teapots below the eaves.
HOUSES.town_tea = { size: [160, 128, 80, 116], plate: [40, 'green'], panes: [[-48, -29, 20, 20, 'round'], [26, -26, 22, 14], [-36, -62, 12, 11], [24, -62, 12, 11]], paint: p => {
  face(p, -54, -40, 108, 40, plaster('#e6d3ac', 7)); footing(p, -54, 54, 6, '#9c9284')
  for (const x of [-55, -20, 16, 51]) beam(p, x, -40, 4, 35, '#5f4334')
  chimney(p, 25, -104, 10, 26, '#8d8272')
  // Straw, cut thick at the eaves, tied down along the ridge with green growing on it.
  roof(p, -34, 34, -92, -70, 70, -34, tiles(THATCH, 'thatch', 5), { sag: -7, curl: -4, belly: .35, moss: .43 })
  for (const x of [-30, 30]) eyebrow(p, x, -52, 17, tiles(THATCH, 'thatch', 8), plaster('#e6d3ac'))
  for (let x = -68; x <= 68; x++) { const m = x / 70, y = -34 + Math.round(4 * Math.abs(m) ** 5); range(5, j => p.set(x, y + 1 + j, K('#8f6f42')[j > 3 ? 0 : hash3(x + 200, j, 4) < .4 ? 1 : hash3(x + 200, j, 5) > .8 ? 3 : 2])) }
  range(9, k => { const x = -32 + k * 8, y = -97 + Math.round((x / 34) ** 2 * 5); p.line(x - 3, y + 6, x, y - 3, '#8a6a3f', 3, 2); p.line(x + 3, y + 6, x, y - 3, '#8a6a3f', 2, 2) })
  p.leaves([[-20, -96, 5], [-13, -98, 4], [18, -97, 4]], '#7fa052', 4)
  // The round window with a branch across it.
  p.ball(-38, -19, 13, 13, '#6a4a38', { flat: .5 }); for (let j = -10; j <= 10; j++) for (let i = -10; i <= 10; i++) if (i * i + j * j < 108) p.set(-38 + i, -19 + j, K('#f7ecd0')[i + j < -6 ? 5 : i + j > 9 ? 3 : 4])
  p.line(-47, -13, -31, -23, '#6a4a38', 2, 2); for (const [x, y] of [[-42, -18], [-36, -22], [-33, -18], [-30, -25], [-40, -14]]) { p.fill(x, y, 4, 3, MAPLE, 4); p.fill(x + 1, y + 1, 3, 2, MAPLE, 3) }
  // A sliding paper screen on the right, with the shadow of somebody who pours tea, half open on the shelves.
  p.fill(24, -28, 26, 20, '#6a4a38', 2); p.fill(26, -26, 22, 16, '#f7ecd0', 4); for (let x = 26; x < 48; x += 5) p.fill(x, -26, 1, 16, '#6a4a38', 3); p.fill(26, -19, 22, 1, '#6a4a38', 3)
  p.ball(38, -21, 3, 3, '#b99b74', { flat: 1 }); p.fill(35, -18, 7, 8, '#b99b74', 3); p.line(35, -16, 31, -14, '#b99b74', 3, 2); p.fill(29, -14, 4, 4, '#b99b74', 2); drain(p, 49, -28, -7, '#7d6a4a', -1)
  // Door with a split curtain.
  door(p, -9, -27, 18, 27, '#8a6a48', { trim: '#5f4334' }); for (let x = -9; x < 9; x++) for (let j = 0; j < 12 - (x === -1 || x === 0 ? 12 : 0); j++) p.set(x, -27 + j, K('#4f7f5c')[x % 4 === 0 ? 4 : j < 2 ? 1 : 3]); p.fill(-6, -23, 4, 4, CREAM, 5); p.fill(3, -23, 4, 4, CREAM, 5)
  // Teapots hanging below the straw.
  for (const [x, c, r] of [[-15, '#5f8a7a', 3.4], [14, '#b5674a', 3.4], [21, '#4f6a8a', 2.8], [53, '#8a7a5a', 3]]) { p.fill(x, -30, 1, 3, DARK, 2); p.ball(x, -24, r, r * .85, c); p.line(x + r, -24, x + r + 2, -26, c, 3); p.fill(x - 1, -27 - (r > 3 ? 1 : 0), 3, 1, c, 5) }
  // Stones, a bench with a red cloth, bamboo.
  p.plank(26, -7, 26, 3, '#a8623e', 4); p.fill(28, -4, 3, 6, '#8a5638', 3); p.fill(47, -4, 3, 6, '#8a5638', 2); p.fill(30, -8, 14, 4, '#c2503e', 4); p.fill(30, -5, 14, 2, '#c2503e', 2); p.ball(40, -10, 3, 2.4, '#f2ead6')
  for (const [x, h] of [[-60, 44], [-64, 34], [-57, 30]]) { p.post(x, -h, 2, h, '#8aa04c', 0); for (let y = -h + 6; y < 0; y += 9) p.fill(x, y, 2, 1, '#8aa04c', 5); p.leaves([[x - 2, -h, 5], [x + 4, -h + 7, 4]], '#6f9a48', h) }
  p.edge().shadow(2, 2, 66, 9)
} }

// The florist: half a white cottage, half a glasshouse; flowers pour out of the window under the roof.
HOUSES.town_flower = { size: [156, 146, 78, 134], plate: [41, 'green'], panes: [[-44, -31, 18, 15], [-34, -73, 14, 14], [16, -40, 38, 34]], paint: p => {
  const pinks = [ROSE, '#ffd66b', CREAM, '#b79cf0', RED]
  face(p, -54, -46, 70, 46, boards('#f4e6dc', { step: 6, seed: 3 })); footing(p, -54, 14, 6, '#b7a69c'); beam(p, -55, -46, 4, 41, '#fff6ec'); beam(p, 13, -46, 4, 46, '#fff6ec')
  roof(p, -50, 10, -92, -63, 22, -43, tiles('#c86a86', 'scale', 6), { curl: 3 })
  gable(p, -27, -98, 24, -52, tiles('#c86a86'), boards('#f4e6dc', { step: 6 }), { band: 6 })
  pane(p, -34, -74, 14, 14, { shape: 'arch', bars: [1, 1], frame: '#fff6ec', within: 'cat' })
  // Flowers falling from the window.
  p.leaves([[-37, -55, 6], [-29, -53, 7], [-20, -55, 6], [-14, -50, 5], [-41, -49, 4]], LEAF, 7); range(34, k => { const x = -46 + hash3(k, 1, 5) * 36, y = -61 + hash3(k, 2, 5) * 17, c = K(pinks[k % 5]); p.fill(x, y, 2, 2, pinks[k % 5], 4); p.set(x, y, c[5]) })
  // The glasshouse: a curved roof on white ribs, green shadows inside.
  const G = K('#a5d8cc'), W = K('#fdfaf2')
  for (let y = -72; y <= -4; y++) for (let x = 15; x <= 61; x++) {
    const k = y < -44 ? Math.sqrt(1 - ((-44 - y) / 29) ** 2) : 1
    if (x > 15 + 45 * k) continue
    const rib = at(x - 15, 11) === 0 || y === -44 || y === -24 || x > 14 + 45 * k
    const g = hash3(x >> 2, y >> 2, 8), low = -4 - y < 14 + hash3(x >> 1, 1, 4) * 13
    p.set(x, y, rib ? W[x < 40 ? 5 : 3] : low ? K(g > .8 ? pinks[(x >> 2) % 5] : LEAF)[g < .4 ? 2 : 4] : G[at(x + y, 17) < 4 ? 5 : y < -50 ? 4 : 3])
  }
  drain(p, 12, -42, -2, '#c9b6ac', -1); lamp(p, -13, -22); face(p, 14, -5, 48, 5, brick('#b98474', 3), { eaves: 0 }); range(48, i => dim(p, 14 + i, -43, .85))
  pane(p, -45, -31, 18, 15, { bars: [2, 0], frame: '#fff6ec', within: 'curtain plant', cloth: ROSE }); shutters(p, -45, -31, 18, 15, '#7fae8c'); flowers(p, -48, -14, 24, pinks, 4, '#8fb89a')
  awning(p, -17, -39, 32, 7, '#e58fa8'); door(p, -9, -28, 18, 28, '#6f9f86', { glass: 14, trim: '#fff6ec' })
  // Steps of buckets on both sides.
  const bucket = (x, y, c, s) => { range(9, j => p.fill(x - 5 + (j >> 2) * .5, y - 9 + j, 10 - (j >> 2), 1, '#9fb0b4', j < 2 ? 5 : 3)); p.leaves([[x, y - 12, 5.6]], LEAF, s); range(8, k => { const a = x - 5 + hash3(k, s, 2) * 9, b = y - 17 + hash3(k, s, 3) * 7; p.fill(a, b, 3, 2, c, 4); p.set(a, b, K(c)[5]); p.set(a + 1, b + 2, K(c)[3]) }) }
  p.plank(18, -9, 40, 3, '#c9a27a', 4); p.fill(20, -6, 2, 7, '#a87a54', 3); p.fill(54, -6, 2, 7, '#a87a54', 2)
  bucket(25, -9, '#ffd66b', 2); bucket(37, -9, RED, 3); bucket(49, -9, '#b79cf0', 4); bucket(22, 3, CREAM, 5); bucket(35, 3, ROSE, 6); bucket(48, 3, '#f0a04a', 7); bucket(-20, 3, ROSE, 8); bucket(-33, 3, '#7fb0e0', 9); bucket(-46, 3, '#ffd66b', 1)
  p.edge().shadow(4, 2, 66, 9)
} }
const at = (n, m) => ((n % m) + m) % m

Object.assign(HOUSES, SHOPS, TALLS)
export { HOUSES }
