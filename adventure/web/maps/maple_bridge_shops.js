// The shops of Maple Town: bread, sweets, letters, stars, lanterns, toys and parcels. Same rules as
// maple_bridge_houses.js.
import { K, WOOD, DARK, STONE, CREAM, RED, BLUE, GOLD, LEAF, MAPLE, IRON, TAN, clamp, hash3 } from './pix.js'
import { ashlar, awning, beam, boards, brick, chimney, crate, dim, dome, door, drain, face, flowers, footing, gable, lamp, lantern, ledge, mix, pane, patch, plaster, pot, range, roof, shutters, tiles, vine } from './maple_bridge_parts.js'

export const SHOPS = {}
const at = (n, m) => ((n % m) + m) % m
const PINK = '#e58fa8', MINT = '#8fc7b4'

// The baker: a round oven of field stones leans on the house, with the thickest chimney in town. Loaves in the window.
SHOPS.town_bread = { size: [160, 146, 80, 134], plate: [42, 'brown'], panes: [[-47, -31, 32, 20], [20, -31, 13, 15], [-7, -75, 14, 14]], paint: p => {
  const wall = plaster('#f2ddb4', 12), tile = tiles('#c4703c', 'scale', 9)
  // The oven, and the chimney over it.
  face(p, 37, -112, 17, 78, ashlar('#a58f80', 4), { eaves: 0, foot: false }); ledge(p, 35, -115, 21, 4, STONE); p.fill(39, -121, 5, 6, '#b8694c', 3); p.fill(47, -121, 5, 6, '#b8694c', 2)
  dome(p, 52, 0, 19, 45, '#a58f80', 0, 2.4)
  for (let y = -44; y < 0; y++) for (let x = 33; x < 72; x++) if (at(y + (x >> 3) * 3, 9) === 8 || at(x + at(Math.floor(y / 9), 2) * 5, 11) === 0) dim(p, x, y, .84)
  face(p, -52, -44, 88, 44, wall); footing(p, -53, 37, 8, '#a08a78')
  for (const x of [-53, -11, 13, 33]) beam(p, x, -44, 4, 37, '#7c4f34')
  beam(p, -52, -45, 88, 4, '#7c4f34'); p.line(18, -13, 32, -8, '#7c4f34', 3, 2)
  roof(p, -44, 28, -98, -63, 47, -42, tile, { curl: 3, sag: -3, belly: .1, moss: .2 })
  gable(p, 0, -102, 23, -54, tile, wall, { band: 6 }); beam(p, -14, -66, 28, 3, '#7c4f34'); pane(p, -7, -76, 14, 13, { shape: 'arch', frame: '#8a5638', within: 'curtain pots', cloth: '#f0d9a0' }); flowers(p, -9, -61, 18, [RED, CREAM], 6)
  // The show window with three shelves of bread.
  p.fill(-49, -33, 36, 24, '#7c4f34', 2); p.fill(-49, -33, 36, 1, '#7c4f34', 5)
  for (let y = -31; y < -11; y++) for (let x = -47; x < -15; x++) p.set(x, y, mix(K('#d8944c'), 2.2 + 2.2 * (1 - Math.abs((x + 31) / 17)) - (y < -28 ? 1.3 : 0)))
  for (const y of [-24, -17]) { p.fill(-47, y, 32, 2, '#8a5638', 4); p.fill(-47, y + 2, 32, 1, '#8a5638', 0) }
  const roll = (x, y) => { p.ball(x, y, 3.6, 2.8, '#c98238'); p.line(x - 1, y - 2, x + 1, y + 1, '#f0c98a', 4) }
  roll(-42, -27); roll(-33, -27); roll(-24, -27); for (const x of [-44, -37, -30, -22]) { p.ball(x + 1, -19, 3, 2.2, '#dba052'); p.set(x, -20, K(CREAM)[5]) }
  p.plank(-46, -13, 13, 3, '#c98a44', 4); p.ball(-24, -13, 5, 3.4, '#b87434'); p.fill(-26, -15, 1, 3, '#f0c98a', 4); p.fill(-23, -15, 1, 3, '#f0c98a', 4)
  for (let k = 0; k < 11; k++) { p.set(-46 + k, -21 + k, K('#dce9ea')[5]); if (k < 7) p.set(-39 + k, -31 + k, K('#dce9ea')[5]) }
  p.fill(-51, -9, 40, 2, '#c08a56', 5); p.fill(-51, -7, 40, 1, '#7c4f34', 1)
  awning(p, -52, -41, 42, 7, '#d98a3c'); awning(p, -12, -38, 25, 6, '#d98a3c')
  door(p, -8, -28, 17, 28, '#8a5030', { glass: 14, trim: '#d8b07a' }); pane(p, 20, -30, 11, 14, { frame: '#8a5638', within: 'person', bars: [1, 1] })
  // The mouth of the oven, wood beside it, and a big loaf over the door that hangs on two chains.
  p.ball(53, -8, 8, 9, '#4a3432', { flat: 1, half: false }); p.ball(53, -6, 6, 6, '#f08a34', { flat: .8 }); p.ball(53, -4, 4, 3, '#ffd76a', { flat: 1 }); p.fill(43, 0, 20, 2, STONE, 3)
  for (const [x, y] of [[66, -3], [72, -3], [69, -8]]) { p.ball(x, y, 3, 3, '#a8784c'); p.set(x, y, K('#e0b884')[5]) }
  drain(p, 34, -38, -9, '#a5714f', -1); lamp(p, 15, -21)
  // Sacks of flour and a basket.
  for (const [x, w] of [[-60, 8], [-51, 7]]) { p.ball(x, -6, w, 8, '#e6d6b4', { noise: .3 }); p.fill(x - 3, -15, 6, 3, '#e6d6b4', 3); p.line(x - 3, -12, x + 3, -12, '#a87a4a', 3) }
  p.fill(20, -5, 14, 6, '#b8834c', 3); range(7, k => p.fill(20 + k * 2, -5, 1, 6, '#b8834c', 1)); for (const x of [23, 27, 31]) p.line(x, -5, x + 2, -14, '#d9a050', 4, 2)
  p.edge().shadow(6, 2, 74, 9)
} }

// The sweet shop: a dome wrapped like a sweet, twisted at both ends, and two sticks of rock at the door.
SHOPS.town_candy = { size: [160, 150, 80, 138], plate: [44, 'pink'], panes: [[-46, -32, 27, 19], [19, -32, 27, 19], [-8, -79, 16, 16, 'round']], paint: p => {
  const S = [K('#e8839f'), K('#fbeee0')]
  face(p, -52, -50, 104, 50, plaster('#fbe6dc', 9)); footing(p, -53, 53, 7, '#c79aa0'); range(13, k => dim(p, -48 + k * 8, -12, .96))
  // The wrapped roof: stripes that turn round the dome, and folds of paper left and right.
  for (const s of [-1, 1]) for (let i = 0; i < 17; i++) for (let j = -Math.floor(4 + i * .75); j <= 4 + i * .75; j++) { const f = Math.abs(j) / (5 + i * .75); p.set(s * (54 + i), -62 + j, mix(S[Math.floor((j + 60) / 4) % 2], 4 - f * 1.6 - (s > 0 ? .9 : 0) - (at(j + i, 4) === 0 ? 1.1 : 0))) }
  for (let j = 0; j <= 48; j++) { const q = 58 * Math.sqrt(Math.max(0, 1 - (j / 49) ** 2.3)); for (let i = -Math.floor(q); i <= q; i++) {
    const u = i / Math.max(1, q), a = Math.asin(clamp(u, -1, 1)) / Math.PI + .5 + j * .006
    p.set(i, -48 - j, mix(S[at(Math.floor(a * 11), 2)], 4.3 - (u + .35) ** 2 * 2.3 + (j / 48 - .5) * .9 - (at(a * 11, 1) < .1 ? .9 : 0) + (patch(i, j, 9, 4) - .5) * .5))
  } }
  for (let x = -59; x <= 59; x++) { const e = at(x, 12) - 5.5, d = Math.round(4.5 - e * e * .12); for (let j = 0; j < d + 3; j++) p.set(x, -49 + j, mix(K(CREAM), j < 1 ? 5 : 4.2 - j * .35 - (x > 40 ? .6 : 0))); range(6, j => dim(p, x, -46 + d + j, .62 + j * .06)) }
  // Drops of sugar on the dome, a cherry on top.
  range(17, k => { const a = hash3(k, 1, 4) * 76 - 38, b = -58 - hash3(k, 2, 4) * 27; if (Math.hypot(a, b + 71) > 15) p.line(a, b, a + 2, b - 1, [GOLD, MINT, BLUE, CREAM][k % 4], 5, 2) })
  p.ball(0, -101, 7, 7, '#d8384c'); p.fill(-3, -104, 2, 2, '#ffd9d9', 5); p.line(1, -107, 5, -114, '#7d8a3c', 3, 2); chimney(p, 32, -97, 9, 17, '#c98a94', CREAM)
  p.ball(0, -71, 12, 12, CREAM, { flat: .4 }); pane(p, -8, -79, 16, 16, { shape: 'round', frame: '#c65a78', within: 'jars' })
  for (const x of [-46, 19]) { pane(p, x, -32, 27, 18, { frame: '#c65a78', bars: [0, 1], within: 'jars', glass: '#e0a062' }); range(6, k => { p.ball(x + 3 + k * 4.3, -25, 1.8, 1.8, [PINK, MINT, GOLD, BLUE, RED, CREAM][(k + (x > 0 ? 2 : 0)) % 6]) }); range(5, k => p.fill(x + 2 + k * 5, -18, 3, 3, [GOLD, RED, MINT, CREAM, PINK][k], 4)) }
  awning(p, -50, -40, 35, 6, PINK); awning(p, 15, -40, 35, 6, PINK)
  door(p, -9, -30, 18, 30, '#a8485e', { arch: true, glass: 16, trim: '#f6d2cc' })
  // Sticks of rock with a lollipop on each.
  for (const x of [-15, 13]) { for (let y = -36; y < 0; y++) for (let i = 0; i < 4; i++) p.set(x + i, y, mix(K(at(y + i, 8) < 4 ? RED : CREAM), 4 - i * .7)); const c = x < 0 ? MINT : GOLD; p.ball(x + 1.5, -41, 7, 7, c); for (let k = 0; k < 26; k++) { const a = k * .5, r = k * .22; p.set(x + 1.5 + Math.cos(a) * r, -41 + Math.sin(a) * r, K(CREAM)[5]) } }
  drain(p, 49, -44, -2, '#d79aa0', -1); lamp(p, -51, -29)
  // Jars on a bench, a gum machine and a board.
  p.plank(-51, -8, 26, 3, '#c9896a', 4); p.fill(-49, -5, 2, 6, '#a8644c', 3); p.fill(-29, -5, 2, 6, '#a8644c', 2); for (const [x, c] of [[-48, MINT], [-40, GOLD], [-32, PINK]]) { p.fill(x, -16, 6, 8, '#cfe3e2', 4); p.fill(x + 1, -14, 4, 6, c, 4); p.fill(x + 1, -11, 2, 2, c, 5); p.fill(x, -18, 6, 2, '#a8644c', 3) }
  p.fill(35, -9, 10, 10, RED, 3); p.fill(35, -9, 2, 10, RED, 5); p.ball(40, -15, 7, 7, '#cfe3e2'); range(14, k => p.fill(35 + hash3(k, 1, 2) * 9, -18 + hash3(k, 2, 2) * 7, 2, 2, [RED, GOLD, BLUE, MINT][k % 4], 4)); p.fill(38, -5, 3, 3, IRON, 1)
  p.edge().shadow(3, 2, 68, 9)
} }

// The post office: blue tiles, a flag, and a pigeon loft on the ridge where the letter birds sleep.
SHOPS.town_post = { size: [156, 176, 78, 164], plate: [43, 'red'], panes: [[-46, -31, 17, 16], [29, -31, 17, 16], [-34, -67, 13, 14], [-6, -67, 13, 14], [21, -67, 13, 14]], paint: p => {
  const wall = brick('#c08468', 5, '#d8b89a'), tile = tiles('#4c7396', 'slate', 4)
  face(p, -44, -78, 88, 36, plaster('#efe2cc', 5)); face(p, -52, -42, 104, 42, wall); footing(p, -53, 53, 8, '#9d9288'); ledge(p, -55, -45, 110, 4, '#e8d5b4')
  for (const x of [-52, 45]) range(5, k => p.fill(x + (k % 2 ? 1 : 0), -41 + k * 7, 7 - (k % 2 ? 2 : 0), 6, '#e2cfae', k % 2 ? 3 : 4))
  for (const x of [-45, -16, 12, 41]) beam(p, x, -78, 4, 33, '#66503f')
  roof(p, -36, 36, -118, -56, 56, -76, tile, { curl: 4, belly: -.2 })
  // The loft: a small house on legs, six round holes, a ledge for landing and two birds.
  face(p, -16, -141, 32, 25, boards('#e9dcc2', { step: 5, seed: 2 }), { foot: false }); roof(p, -8, 8, -157, -22, 22, -140, tile, { curl: 2 }); p.fill(-1, -163, 2, 6, IRON, 3); p.ball(0, -163, 2.4, 2.4, GOLD)
  for (const y of [-134, -125]) { for (const x of [-10, 0, 10]) { p.ball(x, y, 3, 3.2, '#4a3834', { flat: 1 }); p.fill(x - 3, y - 4, 6, 1, '#b79c74', 2) } p.fill(-15, y + 4, 30, 2, '#b08a5c', 4); range(30, i => dim(p, -15 + i, y + 6, .7)) }
  const bird = (x, y, s) => { p.ball(x, y, 4, 3.2, '#a98764'); p.ball(x + s * 3, y - 3, 2.4, 2.2, '#c9a47c'); p.fill(x + s * 5, y - 3, 2, 1, '#e58f9a', 3); p.fill(x - s * 6, y, 3, 2, '#7a5a48', 2); p.set(x + s * 4, y - 4, K(DARK)[0]) }
  bird(-20, -119, 1); bird(27, -119, -1); bird(8, -130, -1)
  for (const [x, w] of [[-34, 'lamp curtain'], [-6, 'person'], [21, 'books']]) { pane(p, x, -67, 13, 13, { frame: '#66503f', within: w, cloth: '#7fa0b8' }) }
  for (const x of [-37, 18]) flowers(p, x, -51, 19, [RED, GOLD, CREAM], x + 50)
  pane(p, -46, -31, 17, 15, { frame: '#e8d5b4', bars: [1, 1], within: 'person jars' }); pane(p, 29, -31, 17, 15, { frame: '#e8d5b4', within: 'books lamp' })
  awning(p, -16, -40, 32, 7, '#c8453c'); door(p, -10, -30, 20, 30, '#4a6f94', { glass: 15, trim: '#e8d5b4', two: true })
  // Sign with a horn, letter box, a hand cart full of letters.
  drain(p, -50, -40, -9, '#6d7f8c'); lamp(p, -19, -23); lamp(p, 19, -23)
  p.fill(27, -13, 13, 14, RED, 3); p.fill(27, -13, 3, 14, RED, 4); p.fill(38, -13, 2, 14, RED, 1); p.ball(33.5, -13, 6.5, 4, RED, { half: true }); p.fill(29, -11, 9, 2, '#3a2430', 0); p.fill(30, -7, 7, 5, CREAM, 4); p.line(30, -7, 33, -5, RED, 3); p.line(36, -7, 33, -5, RED, 3); p.fill(25, 1, 17, 2, STONE, 2)
  p.plank(-51, -9, 24, 7, '#5f86a2', 3); p.ball(-46, 0, 3.4, 3.4, DARK); p.ball(-32, 0, 3.4, 3.4, DARK); p.line(-28, -8, -22, -16, IRON, 3, 2); for (const [x, y] of [[-48, -13], [-41, -14], [-35, -12], [-44, -17]]) { p.fill(x, y, 8, 5, CREAM, 4); p.fill(x, y, 8, 1, CREAM, 5); p.line(x, y, x + 4, y + 2, '#a98a6a', 2); p.line(x + 7, y, x + 4, y + 2, '#a98a6a', 2) }
  p.edge().shadow(4, 2, 66, 9)
} }

// The star house: a wooden round tower with a copper dome, whose slit opens at dusk (maple_bridge_life.js),
// and a low wing full of books.
SHOPS.town_star = { size: [156, 172, 78, 160], plate: [42, 'blue'], panes: [[-47, -31, 15, 15], [34, -31, 14, 15], [-9, -78, 18, 17]], paint: p => {
  const wall = boards('#6f7fa2', { upright: true, step: 6, seed: 4 }), tile = tiles('#3f4f7d', 'slate', 8), brass = '#d2a24a'
  face(p, -54, -42, 108, 42, wall); footing(p, -55, 55, 8, '#8c8794')
  roof(p, -44, 44, -66, -64, 64, -40, tile, { curl: 4 })
  // Tower and dome.
  face(p, -29, -98, 58, 58, wall, { round: 1.3, foot: false }); for (let y = -42; y < -38; y++) range(60, i => dim(p, -30 + i, y, .8))
  ledge(p, -33, -101, 66, 5, '#e6d3a8'); range(8, k => p.fill(-31 + k * 8, -96, 3, 4, '#c9b083', k > 5 ? 2 : 3))
  dome(p, 0, -101, 32, 35, '#5f9a8c', 9); for (let y = -135; y < -101; y++) for (let x = -31; x < 32; x++) if (patch(x, y, 9, 7) > .68) dim(p, x, y, 1.13)
  for (let j = 0; j < 33; j++) { const w = 4 - j * .06; for (let i = -w; i <= w; i++) p.set(7 + i - j * .16, -102 - j, mix(K('#c9a24a'), Math.abs(i) > w - 1.4 ? 4.4 : 1.5 + j * .02)) }
  p.fill(-1, -145, 2, 9, brass, 4); p.ball(0, -146, 3, 3, brass); p.fill(-6, -141, 12, 1, brass, 3)
  pane(p, -9, -79, 18, 18, { shape: 'arch', frame: '#d8c79c', bars: [1, 1], within: 'person', glass: '#c98d4c' })
  // Moon and stars in brass on the tower.
  const star = (x, y, r) => { p.fill(x - r, y, r * 2 + 1, 1, brass, 5); p.fill(x, y - r, 1, r * 2 + 1, brass, 5); p.set(x, y, K(CREAM)[5]) }
  star(-20, -84, 2); star(19, -72, 2); star(-17, -62, 1); star(17, -89, 1); star(22, -56, 1)
  pane(p, -47, -31, 15, 14, { frame: '#d8c79c', within: 'books' }); pane(p, 34, -31, 14, 14, { frame: '#d8c79c', within: 'lamp cat' }); flowers(p, -49, -15, 19, ['#b79cf0', CREAM], 5, '#4a5478')
  beam(p, -17, -38, 34, 4, '#e6d3a8'); door(p, -10, -31, 20, 31, '#4a4f7d', { arch: true, glass: 16, trim: '#e6d3a8' }); lamp(p, -19, -24, '#8a6a3c'); drain(p, 50, -36, -9, '#8a8fa8', -1)
  // A sundial, a rolled chart in a barrel, and a globe of the sky.
  p.post(31, -9, 5, 10, STONE); p.fill(26, -11, 15, 3, STONE, 4); p.fill(26, -9, 15, 1, STONE, 1); p.line(33, -12, 37, -18, brass, 4, 2)
  p.fill(-34, -10, 11, 11, '#9a6a48', 3); p.fill(-34, -10, 2, 11, '#9a6a48', 5); p.fill(-34, -7, 11, 1, IRON, 3); p.fill(-34, -2, 11, 1, IRON, 2); for (const [x, h] of [[-32, 9], [-28, 12], [-25, 7]]) { p.post(x, -10 - h, 3, h, CREAM, 0); p.fill(x, -10 - h, 3, 1, '#a98a6a', 2) }
  p.ball(48, -10, 7, 7, '#4f74a8'); star(46, -12, 1); star(50, -8, 1); star(47, -7, 1); p.line(41, -16, 55, -4, brass, 4); p.post(47, -3, 3, 4, '#8a6a3c')
  p.edge().shadow(4, 2, 68, 9)
} }

// The lantern maker: a red timber house with a double roof that sweeps up. Its lanterns hang below the eaves and
// new ones dry on a rack; which of them burn is up to maple_bridge_life.js.
SHOPS.town_lantern = { size: [164, 142, 82, 130], plate: [50, 'red'], panes: [[-46, -30, 25, 18], [21, -30, 25, 18], [-27, -71, 54, 8]], paint: p => {
  const tile = tiles('#56707c', 'pan', 4), red = '#a8432f'
  face(p, -52, -48, 104, 48, plaster('#f0dcb8', 11), { eaves: 9 }); footing(p, -54, 54, 8, '#9a8f88')
  for (const x of [-54, -16, 12, 50]) { p.post(x, -48, 5, 42, red); p.fill(x - 1, -8, 7, 3, STONE, 4) } beam(p, -54, -38, 108, 4, red)
  face(p, -30, -76, 60, 16, boards('#8a4a34', { upright: true, step: 5 }), { foot: false }); for (let x = -27; x < 27; x++) for (let y = -72; y < -64; y++) p.set(x, y, x % 6 === 0 ? K(red)[2] : mix(K('#f0c070'), 3.6 - Math.abs(x) / 24))
  roof(p, -44, 44, -72, -76, 76, -47, tile, { curl: 10, belly: -.55, trim: '#c9803c' }); roof(p, -24, 24, -104, -48, 48, -76, tile, { curl: 9, belly: -.6, sag: 3, trim: '#c9803c' })
  // Ends of the ridge turn up; a golden ball in the middle.
  for (const s of [-1, 1]) { p.line(s * 22, -103, s * 29, -110, '#c9803c', s < 0 ? 5 : 3, 3); p.line(s * 62, -54, s * 72, -59, '#c9803c', s < 0 ? 4 : 2, 3); p.line(s * 72, -59, s * 76, -65, '#c9803c', s < 0 ? 5 : 3, 2) } p.ball(0, -108, 4, 4, GOLD); p.fill(-1, -115, 2, 4, GOLD, 5)
  // Paper windows with the maker at his table.
  for (const x of [-46, 21]) { p.fill(x - 2, -32, 29, 22, '#7a3a2c', 2); for (let j = 0; j < 18; j++) for (let i = 0; i < 25; i++) p.set(x + i, -30 + j, i % 6 === 5 || j === 9 ? K('#7a3a2c')[3] : mix(K('#f6e2b4'), 4.6 - Math.hypot(i - 12, j - 9) * .11)); p.fill(x - 4, -10, 33, 2, '#a85a3c', 5) }
  p.ball(-34, -23, 3.4, 3.4, '#b98f62', { flat: 1 }); p.fill(-38, -19, 9, 7, '#b98f62', 3); p.line(-30, -17, -25, -20, '#b98f62', 3, 2); p.ball(-24, -21, 3, 3.4, '#d08a4a', { flat: .8 }); for (const x of [26, 34, 42]) p.ball(x, -20, 3, 3.6, x === 34 ? '#c98a5a' : '#d08a4a', { flat: .6 })
  door(p, -9, -30, 18, 30, '#7a3a2c', { two: true, trim: red }); for (let x = -9; x < 9; x++) for (let j = 0; j < (Math.abs(x + .5) < 1 ? 0 : 11); j++) p.set(x, -30 + j, mix(K('#a83a34'), 3.4 - (x % 4 === 0 ? 1 : 0) - (j < 2 ? 1 : 0))); p.fill(-6, -26, 4, 4, GOLD, 4); p.fill(3, -26, 4, 4, GOLD, 4)
  for (const [x, c] of [[-63, RED], [-36, '#e08a34'], [36, '#e08a34'], [63, RED]]) lantern(p, x, -32, 6, c)
  // The drying rack, pots of glue and a bundle of bamboo.
  p.line(-62, 2, -58, -17, '#8a6a4a', 3, 2); p.line(-34, 2, -38, -17, '#8a6a4a', 2, 2); p.fill(-61, -17, 26, 2, '#a8845a', 4); for (const [x, c] of [[-54, '#f2e2c0'], [-47, PINK], [-40, '#f2e2c0']]) { p.fill(x, -15, 1, 3, DARK, 2); p.ball(x, -8, 3.6, 4.4, c); for (const y of [-10, -7]) range(7, i => dim(p, x - 3 + i, y, .88)) }
  p.fill(28, -7, 9, 8, '#8c5a44', 3); p.fill(28, -7, 9, 1, '#8c5a44', 5); p.fill(29, -6, 7, 1, '#f0dcb8', 4); p.line(35, -8, 40, -15, '#c9a262', 4, 2); for (const [x, h] of [[45, 30], [48, 26], [51, 32]]) p.post(x, -h, 3, h, '#b9a45a', .05)
  p.edge().shadow(2, 2, 74, 9)
} }

// The toy maker: building blocks at the corners, a train that runs through the window (maple_bridge_life.js), and
// the old rocking horse that has lost its paint.
SHOPS.town_toy = { size: [156, 152, 78, 140], plate: [43, 'blue'], panes: [[-47, -31, 34, 18], [18, -31, 28, 18], [-8, -84, 16, 15]], paint: p => {
  const wall = boards('#f0d69a', { step: 7, seed: 9 }), tile = tiles('#4f8f8f', 'scale', 7), C = [RED, GOLD, '#4f8fae', '#6fa25a']
  face(p, -50, -54, 100, 54, wall); footing(p, -52, 52, 7, '#a1937f')
  for (const x of [-54, 44]) range(5, k => { const c = C[(k + (x > 0 ? 2 : 0)) % 4]; p.fill(x, -54 + k * 10, 10, 10, c, 3); p.fill(x, -54 + k * 10, 10, 1, c, 5); p.fill(x, -54 + k * 10, 1, 10, c, 5); p.fill(x, -45 + k * 10, 10, 1, c, 1); p.fill(x + 9, -54 + k * 10, 1, 10, c, 1); p.fill(x + 3, -51 + k * 10, 4, 4, c, 4); p.fill(x + 3, -48 + k * 10, 4, 1, c, 2) })
  roof(p, -34, 34, -106, -62, 62, -52, tile, { curl: 4, belly: .1 }); gable(p, 0, -112, 30, -60, tile, wall, { band: 7 })
  pane(p, -8, -86, 16, 16, { shape: 'arch', frame: '#a8543c', within: 'cat', bars: [1, 1] }); chimney(p, 32, -112, 11, 24, '#c0785a')
  // A weathercock like a wooden duck.
  p.fill(-1, -122, 2, 11, IRON, 3); p.ball(0, -125, 6, 4, GOLD); p.ball(5, -130, 3, 3, GOLD); p.fill(8, -130, 3, 2, '#e07a34', 3); p.fill(-8, -127, 3, 2, GOLD, 3)
  for (const [x, w] of [[-47, 34], [18, 24]]) { p.fill(x - 2, -33, w + 4, 22, '#a8543c', 2); p.fill(x - 2, -33, w + 4, 1, '#a8543c', 5); for (let j = 0; j < 18; j++) for (let i = 0; i < w; i++) p.set(x + i, -31 + j, mix(K('#d8a054'), 1.6 + 2.7 * clamp(1.15 - Math.hypot((i - w / 2) / w * 1.4, (j - 10) / 20), 0, 1) - (j < 2 ? 1 : 0))); p.fill(x - 4, -11, w + 8, 2, '#c97a54', 5); p.fill(x - 4, -9, w + 8, 1, '#a8543c', 1) }
  // Left: a hill with a tunnel for the train. Right: a shelf of dolls and a robot.
  p.fill(-47, -15, 34, 2, '#7f9a54', 3); p.ball(-30, -15, 8, 8, '#7f9a54', { half: true }); p.ball(-30, -15, 4, 5, '#4a3834', { half: true, flat: 1 }); p.leaves([[-19, -19, 3]], LEAF, 2); p.fill(-43, -21, 5, 6, RED, 4); p.fill(-44, -23, 7, 2, '#a8543c', 2)
  p.fill(18, -23, 24, 1, '#8a5638', 3); for (const [x, c] of [[21, RED], [27, '#4f8fae'], [33, GOLD], [38, PINK]]) { p.fill(x, -27, 4, 4, c, 4); p.ball(x + 1.5, -29, 1.8, 1.8, CREAM) } p.fill(21, -20, 6, 7, '#9fb0b8', 4); p.fill(22, -18, 1, 1, DARK, 0); p.fill(25, -18, 1, 1, DARK, 0); p.ball(35, -16, 4, 3.4, '#b07a48'); p.ball(35, -20, 2.6, 2.4, '#b07a48')
  awning(p, -50, -42, 40, 6, '#4f8fae', '#f4dfa0'); awning(p, 14, -42, 34, 6, '#4f8fae', '#f4dfa0')
  door(p, -8, -30, 18, 30, '#a8543c', { arch: true, glass: 16, trim: '#f3e4bc' }); lamp(p, -12, -26); drain(p, 41, -46, -2, '#8f9c94', -1)
  // The rocking horse and a pile of blocks.
  const h = '#c79a72'; p.line(18, 1, 37, 1, '#8a5638', 3, 2); p.set(17, 0, K('#8a5638')[3]); p.set(38, 0, K('#8a5638')[3]); p.line(22, 0, 23, -7, h, 3, 2); p.line(33, 0, 32, -7, h, 2, 2); p.ball(28, -9, 7, 4, h); p.line(33, -11, 36, -17, h, 4, 3); p.ball(37, -18, 3.4, 2.4, h); p.line(32, -12, 35, -18, '#8a4a34', 3, 2); p.fill(24, -13, 7, 3, RED, 4); p.line(21, -10, 18, -5, '#8a4a34', 2, 2); p.set(38, -19, K(DARK)[0]); range(5, k => p.set(24 + k * 2, -8 + k % 3, K(CREAM)[5]))
  for (const [x, y, c] of [[-45, 2, RED], [-34, 2, GOLD], [-39, -7, '#4f8fae']]) { p.fill(x, y - 9, 10, 9, c, 3); p.fill(x, y - 9, 10, 2, c, 5); p.fill(x + 8, y - 9, 2, 9, c, 1); p.fill(x + 3, y - 6, 4, 3, CREAM, 4) }
  p.edge().shadow(4, 2, 66, 9)
} }

// The parcel station: a brick shed with a loading door, a crane under the gable and parcels everywhere.
SHOPS.town_depot = { size: [160, 140, 80, 128], plate: [43, 'blue'], panes: [[-47, -31, 14, 15], [-8, -73, 16, 14]], paint: p => {
  const wall = brick('#a8745c', 8, '#c9a88c'), tin = '#6d8a94'
  face(p, -54, -52, 108, 52, wall); footing(p, -55, 55, 9, '#8f8a86'); for (const x of [-55, 50]) range(6, k => p.fill(x, -51 + k * 7, 5 + (k % 2) * 2 * (x < 0 ? 1 : 0), 6, '#cdb79c', k % 2 ? 4 : 3))
  // A roof of tin with seams, mended in two places.
  roof(p, -46, 46, -86, -64, 64, -50, (x, y) => [K(tin), at(x, 9) === 8 ? 1 : at(x, 9) === 0 ? 4.6 : 3 + (patch(x, y, 11, 3) - .5) * 1.8], { curl: 2 })
  for (const [x, y] of [[-46, -68], [33, -74]]) { for (let j = 0; j < 9; j++) for (let i = 0; i < 13; i++) p.set(x + i, y + j, mix(K('#b0744c'), 3 - (i === 12 || j === 8 ? 1.4 : 0) + (i === 0 || j === 0 ? 1 : 0) + (hash3(i, j, 3) - .5))); for (const [i, j] of [[1, 1], [11, 1], [1, 7], [11, 7]]) p.set(x + i, y + j, K(CREAM)[5]) }
  gable(p, 0, -104, 34, -56, () => [K(tin), 3], wall, { band: 6 }); pane(p, -8, -76, 16, 14, { frame: '#d8c4a0', bars: [2, 1], within: 'person' })
  // The crane: a beam over the window, a rope and a parcel on its way up.
  beam(p, -3, -88, 6, 5, '#6a4632'); p.line(2, -86, 26, -90, '#6a4632', 4, 3); p.fill(23, -88, 4, 4, IRON, 3); p.fill(25, -84, 1, 21, '#d9c49a', 4); crate(p, 19, -51, 13, 11, '#c9985c'); p.fill(25, -62, 1, 11, '#8a5a3a', 2); p.fill(19, -57, 13, 1, '#8a5a3a', 2)
  // The loading door stands half open; shelves inside.
  p.fill(16, -38, 36, 37, '#d8c4a0', 2); for (let y = -35; y < -3; y++) for (let x = 19; x < 49; x++) p.set(x, y, mix(K('#b07a48'), .5 + 2.6 * clamp(1 - Math.hypot((x - 34) / 24, (y + 14) / 26), 0, 1)))
  for (const y of [-19, -8]) p.fill(19, y, 30, 2, '#6a4632', 3); for (const [x, y, w, h, c] of [[21, -19, 7, 6, '#d2a262'], [29, -19, 9, 8, '#a8b0a0'], [40, -19, 7, 5, '#c98a5a'], [20, -8, 10, 7, '#c98a5a'], [32, -8, 6, 6, '#d2a262'], [39, -8, 9, 8, '#9ab0b8']]) { p.fill(x, y - h, w, h, c, 2); p.fill(x, y - h, w, 1, c, 4); p.fill(x + (w >> 1), y - h, 1, h, RED, 2) }
  for (let y = -36; y < -25; y++) for (let x = 18; x < 50; x++) p.set(x, y, K('#7c95a0')[at(y, 4) === 3 ? 1 : at(y, 4) === 0 ? 5 : 3]); range(32, i => { dim(p, 18 + i, -25, .6); dim(p, 18 + i, -24, .75) }); p.fill(32, -27, 5, 2, GOLD, 4)
  pane(p, -47, -31, 14, 14, { frame: '#d8c4a0', within: 'lamp books' }); awning(p, -17, -39, 30, 6, '#5f86a2'); door(p, -10, -29, 18, 29, '#4f6f86', { glass: 13, trim: '#d8c4a0' }); lamp(p, 12, -30); lamp(p, -51, -27); drain(p, -27, -46, -10, '#7a8c94')
  // Parcels in the yard, a trolley and a scale.
  crate(p, -53, 2, 17, 13, '#c9985c'); crate(p, -35, 2, 12, 10, '#b98a5c'); crate(p, -50, -11, 13, 9, '#d8b27a'); p.fill(-46, -10, 1, 13, '#a8483a', 3); p.fill(-30, -8, 1, 10, '#4f7f9a', 3); p.fill(-49, -17, 4, 3, CREAM, 5)
  p.fill(54, -2, 18, 2, IRON, 4); p.line(71, -2, 74, -20, IRON, 3, 2); p.ball(57, 1, 2.6, 2.6, DARK); p.ball(68, 1, 2.6, 2.6, DARK); crate(p, 55, -2, 14, 11, '#c9985c'); p.fill(61, -13, 2, 11, '#a8483a', 3); crate(p, 57, -13, 9, 7, '#9ab0b8')
  p.edge().shadow(6, 2, 72, 9)
} }
