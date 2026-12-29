// The large houses of Maple Town: the central station, the clock tower, the flats, the glasshouse and
// the white tower of Sprout Biotech. Same rules as maple_bridge_houses.js.
import { K, WOOD, DARK, STONE, CREAM, RED, BLUE, GOLD, LEAF, MAPLE, IRON, clamp, hash3 } from './pix.js'
import { ashlar, awning, beam, boards, brick, dim, dome, door, drain, face, flowers, footing, gable, lamp, ledge, mix, pane, patch, plaster, pot, range, roof, tiles, vine } from './maple_bridge_parts.js'

export const TALLS = {}
const at = (n, m) => ((n % m) + m) % m
const NAVY = '#46586e'

// The central station: a great arch of iron and glass between two brick halls, with the big clock in it.
TALLS.town_station = { size: [192, 172, 96, 160], plate: [47, 'blue'], panes: [[-74, -36, 16, 23], [58, -36, 16, 23]], paint: p => {
  const wall = brick('#b0604a', 6, '#d3a48c'), slate = tiles('#5c6f80', 'slate', 4), sand = '#ead3aa'
  // The halls.
  for (const s of [-1, 1]) {
    const x = s < 0 ? -84 : 38
    face(p, x, -58, 46, 58, wall); footing(p, x - 1, x + 47, 9, '#a3968a'); roof(p, x + 8, x + 38, -80, x - 6, x + 52, -57, slate, { curl: 2, trim: '#c8b087' })
    range(6, k => { p.fill(x, -56 + k * 8, 6 + k % 2 * 2, 7, sand, k % 2 ? 3 : 4); p.fill(x + 40 - k % 2 * 2, -56 + k * 8, 6 + k % 2 * 2, 7, sand, k % 2 ? 2 : 3) })
    pane(p, x + 14 + (s < 0 ? -4 : 6), -40, 16, 26, { shape: 'arch', frame: sand, bars: [1, 2], within: s < 0 ? 'person lamp' : 'person books' }); ledge(p, x - 2, -49, 50, 3, sand)
    p.fill(x + 21, -88, 4, 10, '#c8b087', 3); p.ball(x + 22.5, -90, 3, 3, GOLD)
  }
  // The arch: brick piers, a band of stone, and the glass with its iron ribs.
  face(p, -44, -78, 88, 78, wall); footing(p, -45, 45, 9, '#a3968a')
  const cx = 0, cy = -78, R = 45
  for (let y = -R - 6; y <= 0; y++) for (let x = -R - 6; x <= R + 6; x++) {
    const d = Math.hypot(x, y); if (d > R + 5) continue
    const a = Math.atan2(-y, x) / Math.PI
    if (d > R - 3) p.set(cx + x, cy + y, mix(K(at(a * 17, 1) < .5 || d > R + 2 ? sand : '#c98a64'), 4.6 - a * -.4 - (1 - a) * 1.6 - (d > R + 3 ? -.5 : d < R - 1 ? 1.4 : 0)))
    else {
      const rib = at(a * 9, 1) < .085 && d > 21 || Math.abs(d - 33) < .8 || d > R - 5
      const g = 3.4 - d / R * 1.5 + (at(x + y, 26) < 5 ? .9 : 0) + (patch(x, y, 9, 3) - .5) * .7
      p.set(cx + x, cy + y, rib ? K(NAVY)[x < 0 ? 4 : 2] : mix(K('#dba665'), g + .4))
    }
  }
  // Glass below the arch, with waiting people as shadows, and the doors.
  for (let y = -78; y < -9; y++) for (let x = -38; x < 38; x++) {
    const rib = at(x + 38, 19) < 2 || at(y, 23) === 0
    p.set(x, y, rib ? K(NAVY)[at(x + 38, 19) === 0 ? 4 : 2] : mix(K('#d79a58'), 2.3 + 1.7 * clamp(1 - Math.hypot(x / 46, (y + 28) / 44), 0, 1) - (y < -72 ? .5 : 0) + (at(x + y, 31) < 4 ? .8 : 0)))
  }
  for (const [x, h] of [[-31, 25], [-25, 20], [24, 24], [32, 19]]) { p.ball(x, -9 - h + 3, 3, 3, '#8a5a40', { flat: 1, lo: 1 }); p.fill(x - 3, -9 - h + 6, 7, h - 6, '#8a5a40', 2) }
  p.fill(-41, -57, 82, 5, NAVY, 3); p.fill(-41, -57, 82, 1, NAVY, 5); range(82, i => { dim(p, -41 + i, -52, .6); dim(p, -41 + i, -51, .75) })
  // A canopy of iron with a fringe, lamps under it.
  for (let x = -46; x <= 46; x++) { p.set(x, -43, K(NAVY)[5]); p.set(x, -42, K(NAVY)[3]); p.set(x, -41, K(NAVY)[2]); if (at(x, 6) < 4) p.set(x, -40, K(NAVY)[2]); if (at(x, 6) > 0 && at(x, 6) < 3) p.set(x, -39, K(NAVY)[1]); range(5, j => dim(p, x, -38 + j, .62 + j * .07)) }
  for (const s of [-1, 1]) { p.line(s * 45, -43, s * 38, -54, NAVY, 3); lamp(p, s * 17, -35, NAVY); lamp(p, s * 42, -34, NAVY) }
  door(p, -12, -30, 24, 30, '#4c6a7a', { two: true, glass: 20, trim: sand })
  // The clock, held by two scrolls. maple_bridge_life.js draws the hands.
  p.ball(0, -90, 19, 19, '#c8a254', { flat: .35 }); p.ball(0, -90, 16, 16, NAVY, { flat: .8 }); p.ball(0, -90, 14, 14, '#fbf4e2', { flat: .85, lo: 3 }); range(12, k => { const a = k * Math.PI / 6; p.fill(Math.cos(a) * 11.4 - .5, -90 + Math.sin(a) * 11.4 - .5, 2, k % 3 ? 1 : 2, NAVY, 1) })
  ledge(p, -10, -131, 20, 5, sand); p.fill(-1, -141, 2, 10, IRON, 3); p.ball(0, -142, 3, 3, GOLD); vine(p, 62, 84, -56, -2, 8, { down: false }); drain(p, -42, -52, -9, '#6a7a86'); drain(p, 40, -52, -9, '#6a7a86')
  // A trunk trolley, a bench and tubs of flowers.
  p.fill(-83, -4, 22, 2, IRON, 4); p.line(-83, -4, -86, -19, IRON, 3, 2); p.ball(-79, 0, 2.6, 2.6, DARK); p.ball(-65, 0, 2.6, 2.6, DARK); p.fill(-81, -13, 16, 9, '#9a5a3c', 3); p.fill(-81, -13, 16, 1, '#9a5a3c', 5); p.fill(-77, -13, 2, 9, GOLD, 3); p.fill(-69, -13, 2, 9, GOLD, 2); p.fill(-78, -20, 11, 7, '#5f86a2', 3); p.fill(-78, -20, 11, 1, '#5f86a2', 5)
  p.plank(52, -7, 26, 3, WOOD, 4); p.plank(52, -14, 26, 3, WOOD, 3); p.fill(54, -13, 2, 14, IRON, 2); p.fill(74, -13, 2, 14, IRON, 2); pot(p, -25, 3, [RED, CREAM], 4); pot(p, 26, 3, [GOLD, CREAM], 6)
  p.edge().shadow(4, 2, 88, 10)
} }

// The clock tower: weathered brick on a stone foot, a deep doorway, louvres for the bell, a green copper roof.
TALLS.town_clock = { size: [96, 228, 48, 216], plate: [58, 'red'], panes: [[-5, -47, 10, 16], [-5, -82, 10, 14]], paint: p => {
  const wall = brick('#a9553f', 4, '#c98f78'), sand = '#e8d0a4', tile = tiles('#5b9488', 'scale', 6)
  face(p, -34, -24, 68, 24, ashlar('#a89c8c', 5)); ledge(p, -36, -27, 72, 4, '#c4b7a4'); footing(p, -36, 36, 6, '#8f867c')
  face(p, -25, -114, 50, 88, wall, { foot: false }); for (const x of [-27, 21]) range(11, k => p.fill(x + (k % 2 && x > 0 ? -2 : 0), -112 + k * 8, 6 + k % 2 * 2, 7, sand, k % 2 ? 3 : 4))
  vine(p, -30, -6, -96, -24, 5, { hex: '#b8502e', thick: .7 })
  ledge(p, -31, -118, 62, 6, sand); range(8, k => p.fill(-28 + k * 7.4, -112, 4, 4, sand, 2))
  face(p, -27, -160, 54, 42, plaster('#ecd8b0', 8), { foot: false }); for (const x of [-29, 23]) p.fill(x, -160, 6, 42, sand, x < 0 ? 4 : 2)
  // The face of the clock.
  p.ball(0, -138, 18, 18, '#b98a44', { flat: .3 }); p.ball(0, -138, 15, 15, '#fbf4e2', { flat: .85, lo: 3 }); range(12, k => { const a = k * Math.PI / 6; p.fill(Math.cos(a) * 12 - .5, -138 + Math.sin(a) * 12 - .5, 2, k % 3 ? 1 : 2, '#4a3834', 1) })
  roof(p, -5, 5, -200, -35, 35, -158, tile, { curl: 4, belly: -.45, trim: '#8a6a44' }); p.fill(-1, -212, 2, 12, IRON, 3); p.ball(0, -212, 2.6, 2.6, GOLD); p.fill(1, -209, 9, 5, RED, 3); p.fill(1, -209, 9, 1, RED, 5)
  // A small bell gable in the roof, with the bell inside.
  p.fill(-8, -180, 16, 17, '#8a6a44', 2); p.fill(-6, -178, 12, 14, '#4a3834', 1); p.ball(0, -171, 4, 4.6, GOLD, { half: false }); p.fill(-5, -168, 10, 2, GOLD, 3); p.set(0, -165, K(GOLD)[1]); for (let k = 0; k < 11; k++) { p.set(-k, -190 + k, K('#5b9488')[5]); p.set(k, -190 + k, K('#5b9488')[2]); for (let j = 1; j < 11 - k; j++) { p.set(-k, -190 + k + j, K('#5b9488')[4]); p.set(k, -190 + k + j, K('#5b9488')[2]) } }
  for (const y of [-48, -83]) { pane(p, -5, y, 10, 15, { shape: 'arch', frame: sand, bars: [1, 1], within: y > -50 ? 'person' : 'lamp' }) }
  // Stairs shine through three slits; pigeons sit on the ledges.
  for (const [x, y] of [[-17, -66], [14, -62], [-17, -100]]) { p.fill(x, y, 3, 8, '#4a3834', 1); p.fill(x, y + 2, 2, 5, '#e0a050', 4) }
  for (const [x, y, s] of [[-29, -121, 1], [18, -121, -1], [26, -121, -1], [-31, -30, 1]]) { p.ball(x, y, 3.4, 2.6, '#8f8a98'); p.ball(x + s * 2.6, y - 2.4, 2, 1.8, '#6f7a90'); p.fill(x - s * 4, y, 3, 1, '#6a6474', 2) }
  // The doorway lies deep in the stone.
  for (let j = 0; j < 27; j++) for (let i = -13; i <= 13; i++) if (j > 12 || Math.hypot(i, j - 13) < 13.5) p.set(i, -27 + j, mix(K('#7d7266'), i < -9 ? 1 : i > 9 ? 3 : .8)); door(p, -8, -21, 16, 21, '#7a4a34', { arch: true, trim: '#6a5f55' }); lamp(p, -19, -20); lamp(p, 19, -20)
  p.edge().shadow(3, 2, 42, 8)
} }

// The flats: four floors, and every balcony tells who lives there.
TALLS.town_flats = { size: [150, 182, 75, 170], plate: [40, 'red'], panes: range2(4, f => range2(4, k => f === 3 && (k === 1 || k === 2) ? null : [-47 + k * 25, -128 + f * 31, 19, 17])).flat().filter(Boolean), paint: p => {
  const wall = plaster('#ecd3a6', 14), trim = '#f6e9d0'
  face(p, -56, -136, 112, 136, wall); for (let y = -136; y < -10; y++) if (patch(-50, y, 9, 2) > .6) range(6, i => dim(p, -56 + i, y, .93))
  face(p, -56, -38, 112, 38, brick('#b8705a', 3, '#d8a890')); footing(p, -57, 57, 8, '#9a8f86'); ledge(p, -59, -40, 118, 4, trim); ledge(p, -61, -143, 122, 6, trim)
  for (let x = -58; x < 58; x++) { p.set(x, -145, K('#6f94a0')[5]); p.set(x, -144, K('#6f94a0')[3]) }
  // On the roof: a water tank, an aerial, washing and a tree in a tub.
  p.post(-46, -160, 18, 15, '#9a6a48', .3); p.fill(-47, -157, 20, 1, IRON, 2); p.fill(-47, -150, 20, 1, IRON, 2); for (let k = 0; k < 6; k++) p.fill(-47 + k * 1.6, -161 - k, 20 - k * 3.2, 1, '#6f94a0', 4 - (k >> 1)); p.fill(18, -165, 1, 20, IRON, 3); for (const y of [-165, -161, -157]) p.fill(13, y, 12, 1, IRON, 3)
  p.leaves([[42, -157, 7], [37, -153, 5], [47, -152, 5]], MAPLE, 4); p.fill(38, -148, 9, 4, '#a8644c', 3); p.line(-26, -156, 12, -156, '#d9cdb8', 3); range(5, k => p.fill(-22 + k * 7, -155, 5, 7, [CREAM, RED, '#7fb0c8', GOLD, '#e58fa8'][k], 4))
  const life = ['curtain', 'person', 'cat curtain', 'books lamp', 'lamp', 'curtain plant', 'person curtain', 'jars', 'plant', 'cat', 'books', 'person lamp', 'curtain', '', '', 'pots'], cloths = [RED, '#7fb0c8', '#8fbf9a', GOLD, '#b79cf0', '#e58fa8']
  for (let f = 0; f < 4; f++) for (let k = 0; k < 4; k++) {
    if (f === 3 && (k === 1 || k === 2)) continue
    const x = -47 + k * 25, y = -128 + f * 31, n = f * 4 + k, tint = ['#5f8f9a', '#b8604a', '#7f9a5a', '#c08a3c'][n * 7 % 4]
    pane(p, x, y, 19, 17, { frame: trim, within: life[n], cloth: cloths[n * 5 % 6], sill: f === 3 })
    if (f === 3) { flowers(p, x - 1, y + 17, 21, [RED, CREAM, GOLD], n); continue }
    // Balcony: a floor, a rail, and something on it.
    for (let i = -2; i < 21; i += 3) p.fill(x + i, y + 11, 1, 11, tint, 3); p.fill(x - 3, y + 10, 25, 2, tint, 5); p.fill(x - 3, y + 21, 25, 3, tint, 3); p.fill(x - 3, y + 23, 25, 1, tint, 1); range(25, i => { dim(p, x - 3 + i, y + 24, .66); dim(p, x - 3 + i, y + 25, .8) })
    const kind = n * 5 % 7
    if (kind === 0) { p.fill(x + 2, y + 11, 13, 9, cloths[n % 6], 4); p.fill(x + 2, y + 11, 13, 1, cloths[n % 6], 5); p.fill(x + 2, y + 15, 13, 2, CREAM, 4); p.fill(x + 2, y + 19, 13, 1, cloths[n % 6], 1) }
    else if (kind === 1) flowers(p, x - 1, y + 10, 21, [RED, '#ffd66b', '#b79cf0'], n, null)
    else if (kind === 2) { p.ball(x + 15, y + 17, 4, 3, '#d9a066'); p.ball(x + 12, y + 15, 2.4, 2.2, '#d9a066'); p.set(x + 11, y + 13, K('#d9a066')[2]); p.set(x + 13, y + 13, K('#d9a066')[2]) }
    else if (kind === 3) { p.leaves([[x + 4, y + 11, 5], [x + 9, y + 14, 4]], LEAF, n); p.fill(x + 1, y + 17, 7, 4, '#b8694c', 3) }
    else if (kind === 4) { p.ball(x + 5, y + 16, 5, 5, IRON, { flat: 1 }); p.ball(x + 5, y + 16, 3, 3, '#d9cdb8', { flat: 1 }); p.ball(x + 15, y + 16, 5, 5, IRON, { flat: 1 }); p.ball(x + 15, y + 16, 3, 3, '#d9cdb8', { flat: 1 }); p.line(x + 5, y + 16, x + 10, y + 10, RED, 4); p.line(x + 10, y + 10, x + 15, y + 16, RED, 4) }
    else if (kind === 5) range(3, q => { p.fill(x + 1 + q * 6, y + 12, 5, 7, cloths[(n + q) % 6], 4); p.fill(x + 1 + q * 6, y + 18, 5, 1, cloths[(n + q) % 6], 1) })
    else { p.ball(x + 10, y + 8, 4, 4.6, '#e8973c'); p.fill(x + 10, y + 2, 1, 3, DARK, 2) }
  }
  drain(p, 55, -134, -10, '#8f9aa0', -1); drain(p, -24, -134, -42, '#8f9aa0')
  door(p, -12, -32, 24, 32, '#5f7f86', { two: true, glass: 21, trim }); awning(p, -20, -42, 40, 7, '#5f8f9a'); lamp(p, -17, -25); lamp(p, 17, -25)
  // Letter boxes, a bicycle and pots by the door.
  p.fill(-34, -24, 11, 13, '#a8a49a', 3); for (const y of [-23, -19, -15]) for (const x of [-33, -28]) { p.fill(x, y, 4, 3, '#a8a49a', 5); p.fill(x, y + 2, 4, 1, '#a8a49a', 1) }
  pot(p, -25, 3, [GOLD, CREAM], 3); pot(p, 25, 3, [RED, CREAM], 5)
  for (const x of [38, 52]) { for (let k = 0; k < 24; k++) { const a = k * Math.PI / 12; p.set(x + Math.cos(a) * 5.5, -4 + Math.sin(a) * 5.5, K(IRON)[1]) } } p.line(38, -4, 45, -11, RED, 4); p.line(45, -11, 52, -4, RED, 4); p.line(44, -4, 45, -11, RED, 3); p.line(38, -4, 44, -4, RED, 3); p.fill(42, -13, 5, 2, DARK, 2); p.line(51, -5, 50, -13, IRON, 3); p.fill(48, -14, 5, 1, DARK, 2)
  p.edge().shadow(4, 2, 66, 9)
} }

// The glasshouse of the gardener: white iron, palms that press against the roof, damp on the panes.
TALLS.town_green = { size: [156, 142, 78, 130], plate: [46, 'green'], panes: [[-44, -44, 26, 30], [18, -44, 26, 30]], paint: p => {
  const W = K('#f4f6ec'), G = K('#a9d8c4'), L = [K('#4f8f52'), K('#7fb060'), K('#3f7a58')]
  for (let y = -114; y <= -7; y++) for (let x = -59; x <= 59; x++) {
    const up = y < -56, q = up ? 60 * Math.sqrt(Math.max(0, 1 - ((-56 - y) / 47) ** 2)) : 57, lantern = y < -99 && Math.abs(x) < 17
    if (Math.abs(x) > q && !lantern) continue
    const bend = up ? x / Math.max(.2, q / 57) : x, rib = Math.abs(at(bend + 57, 19) - 9.5) > 8.6 || Math.abs(x) > q - 2 || y === -56 || y === -57 || y === -31 || y === -84 || y === -100
    if (rib) { p.set(x, y, mix(W, 4.8 - (x + 57) / 60 * .9 - (y === -56 || y === -31 ? 1.6 : 0))); continue }
    // Leaves behind the glass: big palms in the middle, ferns below, all under a veil of light.
    const leaf = Math.max(...[[-34, -40, 26], [2, -66, 34], [35, -46, 27], [-12, -26, 18], [20, -22, 17], [-48, -20, 13], [48, -18, 14]].map(([a, b, r], n) => { const u = x - a, v = y - b, d = Math.hypot(u, v * 1.15) / r, ray = Math.abs(Math.sin(Math.atan2(v, u) * (n % 2 ? 5 : 4) + n)); return d < .25 + ray * .75 ? 1 - d + n * .01 : 0 }))
    const deep = leaf > 0 ? mix(L[Math.floor(patch(x, y, 12, 6) * 2.99)], 1.6 + leaf * 2.4 + (hash3(x + 200, y + 400, 3) - .5)) : mix(G, 3 + (patch(x, y, 15, 3) - .5) * 1.6 - (y + 60) / 120), shine = at(x + y * .8, 38) < 6 ? .42 : at(x + y * .8, 38) < 9 ? .2 : .1
    p.set(x, y, deep.map((n, k) => k < 3 ? n + ([226, 244, 238][k] - n) * shine : n))
  }
  // Fruit and flowers against the panes; a watering can, a coat on its hook.
  for (const [x, y, c] of [[-30, -52, '#f0a03c'], [-38, -44, '#f0a03c'], [6, -80, '#e25a6a'], [-4, -72, '#e25a6a'], [33, -58, GOLD], [40, -50, GOLD], [22, -28, '#e58fa8'], [-14, -34, '#e58fa8'], [47, -24, CREAM]]) p.ball(x, y, 2.4, 2.4, c)
  face(p, -58, -9, 116, 9, brick('#b07a60', 2, '#d2aa92'), { eaves: 0 }); p.fill(-59, -11, 118, 3, '#f4f6ec', 4); ledge(p, -20, -117, 40, 4, '#e4e9dc'); p.fill(-1, -124, 2, 7, '#e4e9dc', 4); p.ball(0, -125, 3, 3, GOLD)
  // The two flaps in the roof stand open.
  for (const s of [-1, 1]) { p.poly([[s * 24, -96], [s * 42, -88], [s * 46, -96], [s * 27, -104]], '#cfeae0', s < 0 ? 5 : 3); p.line(s * 24, -96, s * 27, -104, '#f4f6ec', 4); p.line(s * 27, -104, s * 46, -96, '#f4f6ec', 5) }
  door(p, -12, -32, 24, 32, '#dfe8da', { two: true, glass: 24, trim: '#f4f6ec' }); for (let y = -28; y < -9; y++) for (let x = -10; x < 10; x++) if (x < -2 || x > 1) p.set(x, y, mix(G, 2.6 + (at(x + y, 9) < 3 ? 1.4 : 0) - (y > -16 ? .8 : 0)))
  lamp(p, -17, -26, '#7f9a8a'); lamp(p, 17, -26, '#7f9a8a'); vine(p, 40, 60, -60, -8, 12, { hex: '#7fa052', thick: .5 }); drain(p, -56, -50, -9, '#cfd8cc')
  for (const [x, c, s] of [[-47, '#f0a03c', 3], [-33, '#e58fa8', 5], [32, CREAM, 7], [47, '#b79cf0', 9]]) pot(p, x, 3, [c, CREAM], s, 6, '#b8694c')
  p.fill(-23, -6, 7, 6, '#7f9aa4', 3); p.fill(-23, -6, 7, 1, '#7f9aa4', 5); p.line(-16, -3, -13, -7, '#7f9aa4', 3); p.line(-23, -5, -26, -7, '#7f9aa4', 3)
  p.edge().shadow(3, 2, 68, 9)
} }

// The gym is a lunch shop: an open lunch box as large as a cart stands on its roof. Steam and side lanterns are in gyms.js.
TALLS.gym_maple = { size: [168, 146, 84, 134], plate: [58, 'red'], panes: [[-54, -44, 24, 22], [30, -44, 26, 22]], paint: p => {
  const tile = tiles('#b34c3a', 'pan', 7), wood = '#8a5638'
  face(p, -62, -56, 124, 56, plaster('#f2ddb2', 10), { eaves: 9 }); face(p, -62, -20, 124, 20, boards(wood, { upright: true, step: 6, seed: 5 }), { eaves: 1 }); footing(p, -64, 64, 5, '#968c84')
  for (const x of [-64, -28, 24, 59]) { beam(p, x, -56, 5, 52, '#74432f') } beam(p, -62, -24, 124, 3, '#74432f')
  face(p, 46, -106, 9, 26, () => [K('#8d8a90'), 3], { eaves: 0, foot: false, round: 1 }); p.fill(43, -107, 15, 4, '#8d8a90', 5); p.fill(43, -104, 15, 1, '#8d8a90', 1)
  roof(p, -48, 48, -88, -74, 74, -56, tile, { curl: 7, belly: -.4, trim: '#8c3a30' })
  for (const s of [-1, 1]) { p.line(s * 46, -88, s * 52, -94, '#8c3a30', s < 0 ? 5 : 3, 3); p.line(s * 62, -62, s * 73, -68, '#8c3a30', s < 0 ? 5 : 3, 3) }
  // The box: lacquer, rice with a red plum, rolled omelette, sausages, broccoli and a maple leaf cut from a carrot.
  p.fill(-36, -122, 72, 36, '#5c2a26', 2); p.fill(-36, -122, 72, 3, '#8a4436', 5); p.fill(-36, -122, 3, 36, '#8a4436', 4); p.fill(33, -122, 3, 36, '#5c2a26', 1); p.fill(-36, -89, 72, 3, '#5c2a26', 1); p.fill(-2, -119, 3, 30, '#8a4436', 3); p.fill(1, -105, 32, 2, '#8a4436', 3)
  for (let y = -118; y < -89; y++) for (let x = -32; x < -3; x++) { const g = hash3((x + 200) >> 1, y + 400, 3); p.set(x, y, mix(K('#f3ead6'), 4.6 - (y + 118) / 40 + (g > .72 ? .8 : g < .22 ? -1.1 : 0) - (y < -116 ? 1.4 : 0))) } p.ball(-18, -104, 5, 5, '#c8383c'); p.set(-20, -106, K(CREAM)[5])
  range(4, k => { p.ball(6 + k * 7, -112, 4.4, 5, '#f2c445'); p.ball(6 + k * 7, -112, 2, 2.6, '#d99a2c', { flat: .6 }) })
  for (const [x, y] of [[6, -100], [8, -94]]) { p.ball(x + 2, y, 6, 2.8, '#c9543c'); for (let k = -3; k < 6; k += 3) p.line(x + k, y - 2, x + k + 1, y + 1, '#8a2f28', 2) } p.leaves([[19, -99, 4.6], [16, -95, 3.4]], '#5f9a4a', 6)
  const leaf = (x, y, n, c, v) => { for (const a of [-2.6, -2, -1.57, -1.14, -.54]) p.line(x, y, x + Math.cos(a) * n, y + Math.sin(a) * n, c, v, 2); p.fill(x - 2, y - 2, 5, 3, c, v); p.line(x, y, x, y + n * .55, c, v - 1) }
  leaf(27, -95, 6, '#e8742c', 4)
  // Left the counter where one looks into the kitchen, right the window with two boxes that look the same.
  pane(p, -54, -46, 24, 22, { frame: wood, bars: [1, 1], within: 'pots person' }); p.fill(28, -48, 30, 26, wood, 2); p.fill(28, -48, 30, 1, wood, 5); for (let y = -46; y < -25; y++) for (let x = 30; x < 56; x++) p.set(x, y, mix(K('#d99a50'), 1.8 + 2.4 * clamp(1 - Math.hypot((x - 43) / 20, (y + 34) / 18), 0, 1) - (y < -44 ? 1 : 0)))
  p.fill(30, -28, 26, 2, wood, 4); for (const x of [32, 44]) { p.fill(x, -36, 10, 8, '#5c2a26', 2); p.fill(x, -36, 10, 1, '#8a4436', 5); p.fill(x + 1, -34, 4, 5, CREAM, 5); p.set(x + 2, -32, K(RED)[3]); p.fill(x + 6, -34, 3, 2, GOLD, 4); p.fill(x + 6, -31, 3, 2, RED, 4) } p.fill(26, -22, 34, 2, wood, 5); range(34, i => dim(p, 26 + i, -20, .7)); for (let k = 0; k < 9; k++) p.set(47 + k, -46 + k, K('#dce9ea')[5])
  door(p, -14, -40, 28, 40, '#7a4230', { two: true, glass: 26, trim: '#74432f' })
  for (let i = 0; i < 44; i++) { const cut = i % 11 === 10, d = 17 + (Math.abs(i % 11 - 5) < 3 ? 1 : 0); if (!cut) for (let j = 0; j < d; j++) p.set(-22 + i, -46 + j, mix(K('#3f5f8c'), 3.4 - (j < 2 ? 1.2 : 0) + (i % 11 < 2 ? .8 : i % 11 > 8 ? -.9 : 0))) } p.fill(-24, -48, 48, 2, '#74432f', 4); leaf(0, -36, 6, CREAM, 4)
  lamp(p, -25, -34, '#74432f'); lamp(p, 25, -34, '#74432f'); drain(p, 57, -52, -7, '#7a6a62', -1)
  // Rice sacks, a barrel of pickles under its stone, a menu board, chairs for those who wait.
  p.post(-60, -14, 14, 15, '#a8744a', .3); p.fill(-61, -11, 16, 1, IRON, 2); p.fill(-61, -4, 16, 1, IRON, 2); p.ball(-53, -16, 5, 3, STONE); p.ball(-39, -5, 7, 7, '#e8d8b4', { noise: .3 }); p.fill(-41, -13, 5, 3, '#e8d8b4', 3); p.fill(-42, -5, 6, 3, RED, 3)
  p.fill(26, -17, 14, 17, wood, 3); p.fill(28, -15, 10, 12, '#3f4f4a', 2); for (const y of [-13, -10, -7]) p.fill(29, y, 4 + (y & 3), 1, CREAM, 4); p.fill(26, 0, 2, 3, wood, 2); p.fill(38, 0, 2, 3, wood, 2); for (const x of [45, 57]) { p.plank(x, -7, 9, 3, '#c25a44', 4); p.fill(x + 1, -4, 2, 6, wood, 3); p.fill(x + 6, -4, 2, 6, wood, 2) }
  p.edge().shadow(4, 2, 74, 9)
} }

// How far right of the middle of its hall the tower stands, so that the star house beside it is all to be seen.
export const SHAFT = 22
// Sprout Biotech: a tower of white tiles and mint glass, spotless, without a leaf on its roof garden out of line.
TALLS.sprout = { size: [212, 262, 106, 248], plate: [71, 'green'], panes: range2(6, f => [-39 + SHAFT, -192 + f * 20, 78, 12]), paint: p => {
  const tileWall = (x, y) => [K('#e4efec'), at(x, 12) === 0 || at(y, 10) === 0 ? 3.2 : 4.3 - (hash3(Math.floor(x / 12) + 99, Math.floor(y / 10) + 99, 4) < .2 ? .35 : 0)], M = '#57b79c', glass = '#8ccbc8'
  const shape = (x, y, w, h, r) => (i, j) => { const u = Math.min(i, w - 1 - i), v = j; return u >= 0 && (v >= r || u >= r || Math.hypot(r - u - .5, r - v - .5) <= r) }
  const block = (x, y, w, h, r, tex, foot) => { const inside = shape(x, y, w, h, r); for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) if (inside(i, j)) { const [R, v] = tex(x + i, y + j), u = i / w; p.set(x + i, y + j, mix(R, v + .5 - u * 1.5 - (u > .93 ? .8 : 0) + (u < .02 ? .5 : 0) - (foot && j > h - 14 ? (j - h + 14) * .06 : 0) + (patch(x + i, y + j, 21, 8) - .5) * .5)) } }
  block(-55 + SHAFT, -218, 110, 214, 25, tileWall, false)
  // Seven floors behind ribbons of glass that run round the corner; people and plants stand behind them.
  for (let f = 0; f < 7; f++) { const y = -194 + f * 20
    for (let j = 0; j < 13; j++) for (let x = -49; x < 49; x++) {
      const shine = at(x + j * 1.4 + f * 17, 47), post = at(x + 49, 14) === 0
      const lit = hash3(f + 3, Math.floor((x + 49) / 14), 6)
      let c = mix(K(lit > .72 ? '#e8d3a0' : glass), 2.7 + (1 - (x + 49) / 98) * 1.4 - (j < 2 ? 1.3 : 0) + (shine < 7 ? 1 : shine < 10 ? .5 : 0))
      const inRoom = at(x + 49, 14) - 7, kind = Math.floor(hash3(f, Math.floor((x + 49) / 14), 9) * 5)
      if (kind === 0 && (Math.hypot(inRoom, j - 6) < 2.4 || j > 8 && Math.abs(inRoom) < 3.4)) c = K('#5f9a9a')[2]; if (kind === 1 && j > 6 && Math.hypot(inRoom, (j - 10) * .8) < 3.6) c = K('#5f9e6a')[inRoom < 0 ? 3 : 2]; if (kind === 2 && j > 9 && Math.abs(inRoom) < 5) c = K('#cfe0dc')[3]
      p.set(x + SHAFT, y + j, post ? K('#dfecea')[x < 0 ? 5 : 3] : c)
    }
    range(98, i => { p.set(-49 + SHAFT + i, y - 1, K('#c4d8d4')[2]); p.set(-49 + SHAFT + i, y + 13, K('#ffffff')[5] || K(CREAM)[5]); dim(p, -49 + SHAFT + i, y + 14, .88) })
  }
  // The round sign with two leaves.
  p.ball(SHAFT, -148, 29, 27, '#cfe2de', { flat: .45 }); p.ball(SHAFT, -148, 26, 24, '#f8fbf6', { flat: .8, lo: 4 })
  for (const s of [-1, 1]) for (let y = -170; y < -136; y++) for (let x = 0; x < 26; x++) { const a = (x - 12 - (y + 153) ) * .7071, b = (x - 12 + (y + 153)) * .7071, d = Math.hypot(a / 14, b / (6.6 - a * .12)); if (d <= 1) p.set(SHAFT + s * x, y, mix(K(s > 0 ? M : '#8fd0a0'), Math.abs(b) < .8 ? 1.9 : 3.3 - b * .12 - s * .2)) }
  p.fill(SHAFT - 1, -142, 3, 13, M, 3); p.fill(SHAFT - 1, -142, 1, 13, M, 5)
  // Roof garden: clipped round, all of one size.
  range(9, k => p.leaves([[SHAFT - 34 + k * 8.5, -221 - (k % 2) * 2, 6]], '#6db07c', k + 2, .35)); p.fill(SHAFT - 40, -217, 80, 3, '#e4efec', 5); p.fill(SHAFT + 41, -231, 1, 16, IRON, 3); p.ball(SHAFT + 41, -232, 1.8, 1.8, RED)
  // The wide hall at the foot: glass, a mint band, revolving door, a screen that shows a creature growing.
  block(-84, -62, 168, 62, 11, tileWall, true); p.fill(-84, -52, 168, 4, M, 3); p.fill(-84, -52, 168, 1, M, 5); range(168, i => dim(p, -84 + i, -48, .8))
  for (const s of [-1, 1]) for (let k = 0; k < 3; k++) { const x = s < 0 ? -78 + k * 18 : 26 + k * 18; for (let j = 0; j < 36; j++) for (let i = 0; i < 16; i++) p.set(x + i, -44 + j, i < 1 || j < 1 ? K('#b7cfcb')[2] : mix(K(j > 20 && patch(x + i, j, 7, 5) > .55 ? '#6da87a' : glass), 2.6 + (at(i + j, 21) < 4 ? 1.5 : at(i + j, 21) < 7 ? .7 : 0) + (1 - j / 36) * .8 - s * .25)); p.fill(x, -8, 16, 1, '#ffffff', 4) }
  p.fill(-71, -34, 5, 5, '#7fb0a8', 2); p.fill(-72, -29, 7, 14, '#7fb0a8', 2); p.ball(52, -30, 3, 3, '#7fb0a8', { flat: 1 }); p.fill(49, -27, 7, 12, '#7fb0a8', 2)
  p.fill(-22, -47, 44, 47, '#d3e2de', 4); p.fill(-22, -47, 2, 47, '#d3e2de', 5); p.fill(20, -47, 2, 47, '#d3e2de', 2)
  for (let y = -43; y < 0; y++) for (let x = -18; x < 18; x++) p.set(x, y, mix(K('#b5e0d8'), 3.4 + (at(x + y, 19) < 4 ? 1.2 : 0) - (y < -40 ? 1.2 : 0) - Math.abs(x) * .035)); for (const x of [-18, -1, 0, 17]) p.fill(x, -43, 1, 43, '#8fb5ae', x < 0 ? 4 : 2); p.fill(-6, -24, 2, 9, '#8fb5ae', 1); p.fill(4, -24, 2, 9, '#8fb5ae', 1); p.fill(-24, -1, 48, 4, '#c9d6d2', 4); p.fill(-24, 2, 48, 1, '#c9d6d2', 1)
  p.fill(-50, -80, 100, 19, '#3f8f7a', 2); p.fill(-49, -79, 98, 17, M, 3); p.fill(-49, -79, 98, 1, M, 5); p.fill(-49, -63, 98, 1, M, 1)
  // Two trees cut into balls.
  for (const s of [-1, 1]) { p.fill(s * 68 - 7, -9, 14, 11, '#e4efec', 4); p.fill(s * 68 - 7, -9, 14, 1, '#e4efec', 5); p.fill(s * 68 + 5, -9, 2, 11, '#e4efec', 2); p.fill(s * 68 - 7, -5, 14, 2, M, 3); p.fill(s * 68 - 1, -17, 3, 8, '#8a6a4a', 3); p.leaves([[s * 68, -25, 11]], '#5fa06e', 5, .3) }
  p.edge(.5).shadow(4, 2, 92, 11)
} }
function range2(n, f) { return Array.from({ length: n }, (_, i) => f(i)) }
