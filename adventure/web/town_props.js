// Props of the Maple Bridge minigames as pixel sprites: nets and splashes, prizes and rope rings, drums
// and lanterns, fruit, baskets and the robot arm, hats, hearts and medals. The painter and the
// cache are in town_pixels.js, the backgrounds in town_scenes.js.
// Creatures are never drawn here: the pages use their sprites.
import { Pixels, tones, noise, sprite, glow, OUTLINE } from './town_pixels.js'

const PI = Math.PI
const WOOD = tones('#b5794a'), PALE = tones('#d8a970'), DARKWOOD = tones('#7a4a34'), RED = tones('#cf4a3a'), CREAM = tones('#f3e2bd', { at: 4 }), GOLD = tones('#eab545'),
  STEEL = tones('#9fb0bd'), WHITE = tones('#f4f1ea', { at: 4 }), TEAL = tones('#45a89c'), BLUE = tones('#4a86d0'), GREEN = tones('#6cae52'), PINK = tones('#ee7f95'), INK = tones('#4c4660')
// The two players' colours, as on their name tags.
const SEATS = [tones('#f0b93a'), tones('#55b9ea')]

// ---- Scooping fish ----
// The paper net. life counts down as the paper soaks, 0 is torn; dip 0 to 2 lets it sag under water.
export const net = (seat, life, dip = 0) => sprite('net' + [seat, life, dip], 66, 70, 22, 22, p => {
  p.bar(33, 32, 56, 60, 2.6, PALE, { end: 3.4, paint: (c, k) => k > .5 && k < .93 ? null : c })
  p.bar(44.5, 46, 54.5, 58, 3.4, SEATS[seat], { paint: (c, k, v) => (k * 7 + v * .5) % 1 < .24 ? SEATS[seat][1] : c })
  p.hoop(22, 22, 16, 14, 2.4, PALE, { paint: (c, a) => Math.abs(((a + PI * 1.75) % (PI * 2)) - PI) > 2.9 ? SEATS[seat][2] : c })
  p.outline()
  const paper = (x, y) => {
    const dx = (x - 22) / 14, dy = (y - 22) / 12, q = Math.hypot(dx, dy)
    if (q > 1) return null
    if (!life) {
      // Only ragged strips are left around the frame.
      const a = Math.atan2(dy, dx), rag = .62 + Math.sin(a * 5 + 1) * .13 + Math.sin(a * 11) * .1
      if (q < rag) return null
      return q < rag + .08 ? '#ffffff' : '#dfeef0'
    }
    const sag = (dx * .5 + dy * .64) * (.6 + dip * .5) * q, weave = (Math.floor(x) % 4 === 0 || Math.floor(y) % 4 === 0) ? .16 : 0
    let wet = 0
    for (let k = 0; k < 5 - life; k++) { const u = Math.cos(k * 2.4 + 1) * .46, v = Math.sin(k * 2.4 + 1) * .46; wet = Math.max(wet, 1 - Math.hypot(dx - u, dy - v) / (.32 + k * .05)) }
    const tone = Math.max(0, Math.min(3, Math.floor(1.2 - sag * 2 + weave * 4)))
    if (wet > .5) return ['#8fc6dd', '#7fb8d2', '#74adca', '#6aa3c2'][tone]
    if (wet > 0) return ['#c3e2ea', '#b3d8e4', '#a5cedd', '#9ac6d6'][tone]
    return dip ? ['#e6f5f6', '#d3ebf0', '#bfe0e8', '#aad3e0'][tone] : ['#ffffff', '#f8f6ec', '#e9e8dc', '#d5dad6'][tone]
  }
  p.fill(7, 9, 37, 35, paper, dip ? .74 : .9)
  if (life) p.line(12, 16, 17, 12, '#ffffff').line(12, 18, 14, 16, '#ffffff')
})
export const spoon = (seat, dip = 0) => sprite('spoon' + [seat, dip], 66, 70, 22, 22, p => {
  p.bar(33, 32, 56, 60, 2.8, WOOD, { end: 3.6 })
  p.bar(44.5, 46, 54.5, 58, 3.6, SEATS[seat], { paint: (c, k, v) => (k * 7 + v * .5) % 1 < .24 ? SEATS[seat][1] : c })
  p.ball(22, 22, 16, 13, WOOD)
  p.outline()
  // The hollow is lit on the far side; dipped it holds water.
  p.ball(22, 21.5, 13, 10, dip ? tones('#58b4d2') : DARKWOOD, { paint: (c, nx, ny) => (dip ? tones('#58b4d2') : WOOD)[Math.max(0, Math.min(5, Math.floor(1.8 + (nx * .5 + ny * .64) * 2.6)))] })
  p.hoop(22, 21.5, 14, 11, 1.1, PALE)
  if (dip) p.line(16, 19, 21, 17, '#e8fbff').line(26, 24, 29, 23, '#e8fbff')
})
// Eight steps of a splash: a crown of drops over a widening ring.
export const SPLASH = 8
export const splash = (n, big) => sprite('splash' + [n, +big], 120, 84, 60, 48, p => {
  const k = (n + .5) / SPLASH, r = (big ? 18 : 11) + k * (big ? 38 : 16)
  p.hoop(60, 48, r, r * .62, Math.max(.8, 2.2 * (1 - k)), tones('#d6f6fb', { at: 4 }))
  if (k < .75) p.hoop(60, 48, r * .62, r * .38, Math.max(.7, 1.4 * (1 - k)), tones('#a9e2ef', { at: 4 }))
  for (let m = 0; m < (big ? 14 : 9); m++) {
    const a = m / (big ? 14 : 9) * PI * 2 + noise(m, 3), d = r * (.55 + noise(m, 5) * .5), h = Math.sin(Math.min(1, k * 1.15) * PI) * (big ? 26 : 19) * (.6 + noise(m, 8) * .5), s = (1 - k * .75) * (1.3 + noise(m, 2) * 1.3)
    if (k < .88) p.ball(60 + Math.cos(a) * d, 48 + Math.sin(a) * d * .62 - h, s, s * 1.25, tones('#bdeaf4', { at: 4 }))
  }
})
// The bowl for what was caught, in front and behind its guest.
export const bowl = half => sprite('bowl' + half, 26, 20, 13, 10, p => {
  if (half === 'back') { p.ball(13, 8, 11, 4.6, BLUE, { shift: -1 }); p.disc(13, 8, 9.4, 3.4, '#7fd0e6'); p.line(7, 7, 11, 6, '#e4fbff'); p.outline(); return }
  p.fill(1, 8, 25, 19, (x, y) => { const dx = (x - 13) / 11, dy = (y - 8) / 9.5, q = dx * dx + dy * dy; return q > 1 || dx * dx + ((y - 8) / 4.6) ** 2 < 1 ? null : WHITE[Math.max(1, Math.min(5, Math.floor(4.6 - dx * 1.7 - dy * 1.9)))] })
  p.fill(1, 11, 25, 14, (x, y) => p.solid(Math.floor(x), Math.floor(y)) && Math.sin(x * 1.4) > -.2 ? BLUE[3] : null)
  p.outline()
})

// ---- Ring toss ----
const PRIZES = {
  // Only the stand: the page puts the creature's own sprite on it.
  doll(p) {
    p.ball(16, 26, 11, 4.4, DARKWOOD); p.ball(16, 24, 11, 4.4, RED); p.outline(); p.hoop(16, 24, 9, 3, .8, GOLD)
  },
  mask(p) {
    for (const s of [-1, 1]) p.polygon([[16 + s * 3, 11], [16 + s * 11, 2], [16 + s * 12, 14]], (x, y) => Math.abs(x - 16) > 6 && Math.abs(x - 16) < 9.4 && y > 7 ? RED[3] : WHITE[s < 0 ? 5 : 3])
    p.fill(3, 7, 29, 29, (x, y) => { const v = (y - 16) / (y < 16 ? 8.5 : 12), w = 11.5 * Math.sqrt(Math.max(0, 1 - v * v)) * (y > 16 ? 1 - (y - 16) * .02 : 1), u = (x - 16) / Math.max(.1, w); return Math.abs(u) > 1 ? null : WHITE[Math.max(1, Math.min(5, Math.floor(4.7 - u * 1.2 - v * 1)))] })
    p.outline()
    for (const s of [-1, 1]) { p.line(16 + s * 3, 16, 16 + s * 8, 13, OUTLINE).line(16 + s * 3, 17, 16 + s * 7, 15, OUTLINE); p.line(16 + s * 6, 19, 16 + s * 10, 18, RED[3]).line(16 + s * 6, 21, 16 + s * 9, 21, RED[3]) }
    p.disc(16, 9.5, 1.6, 2.4, RED[3]); p.disc(16, 23, 1.6, 1.2, OUTLINE); p.line(14, 25.5, 16, 26, RED[2]).line(16, 26, 18, 25, RED[2])
  },
  cup(p) {
    p.hoop(24.5, 17, 4.6, 5.4, 1.6, WHITE)
    p.fill(5, 7, 25, 28, (x, y) => { const u = (x - 14.5) / 9.4, end = 26 + Math.sqrt(Math.max(0, 1 - u * u)) * 2; return Math.abs(u) > 1 || y > end ? null : WHITE[Math.max(1, Math.min(5, Math.floor(4.4 - u * 1.9 - (u < -.8 ? 1 : 0))))] })
    p.ball(14.5, 7.5, 9.4, 3.2, WHITE); p.disc(14.5, 7.8, 7.6, 2.2, '#7a4a34'); p.line(10, 8, 14, 9, '#a86e48'); p.outline()
    leaf(p, 14, 18, .52, RED)
    p.line(11, 3, 12, 1, '#ffffff').line(17, 4, 16, 1, '#ffffff')
  },
  snow(p) {
    p.ball(16, 27, 11, 3.6, DARKWOOD); p.fill(6, 23, 26, 28, (x, y) => DARKWOOD[x < 9 ? 4 : x > 22 ? 1 : y < 24 ? 5 : 3])
    p.ball(16, 14, 11, 11, tones('#a9dcec', { at: 4 })); p.outline()
    p.fill(6, 17, 26, 25, (x, y) => ((x - 16) / 10) ** 2 + ((y - 14) / 10) ** 2 < 1 && y > 19 + Math.sin(x) * .6 ? (y < 20.6 ? '#ffffff' : '#d5e9f3') : null)
    p.block(12, 13, 8, 7, tones('#f0d9ae')); p.polygon([[10, 14], [16, 8], [22, 14]], (x) => RED[x < 16 ? 4 : 2]); p.rect(15, 16, 2, 4, DARKWOOD[1]); p.line(11, 13, 15, 9, '#ffffff')
    for (const [x, y] of [[9, 11], [21, 8], [23, 14], [13, 5], [18, 5], [8, 16]]) p.put(x, y, '#ffffff')
    p.line(8, 10, 10, 6, '#ffffff').line(9, 11, 10, 8, '#ffffff'); p.rect(13, 25, 6, 2, GOLD[4])
  },
  boat(p) {
    p.bar(15, 4, 15, 22, 1.1, DARKWOOD)
    p.polygon([[17, 4], [27, 19], [17, 19]], (x, y) => CREAM[y > 17 ? 2 : x < 19 ? 5 : 4]); p.polygon([[13, 7], [13, 19], [6, 19]], (x, y) => RED[y > 17 ? 2 : 3 + (x < 11 ? 1 : 0)])
    p.fill(2, 20, 30, 29, (x, y) => { const v = (y - 20) / 8.5, w = 13 - v * v * 6, u = (x - 16) / w; return Math.abs(u) > 1 || v > 1 ? null : WOOD[y < 21.4 ? 5 : Math.floor(y) === 24 ? 1 : Math.max(1, Math.min(4, Math.floor(3.6 - v * 1.6 - u * .7)))] })
    p.polygon([[15, 2], [21, 4], [15, 6]], RED[4]); p.outline()
  },
  bell(p) {
    p.line(16, 1, 16, 4, OUTLINE)
    p.fill(5, 4, 27, 19, (x, y) => { const u = (x - 16) / 10.5, v = (y - 14) / 10.5; return u * u + v * v > 1 || y > 18 ? null : tones('#8fd3e8', { at: 4 })[Math.max(1, Math.min(5, Math.floor(4.5 - u * 1.5 - v * 1)))] })
    p.outline(); p.line(6, 17, 26, 17, '#e9fbff'); p.line(9, 11, 12, 7, '#ffffff').line(10, 12, 12, 9, '#ffffff')
    for (const [x, y] of [[14, 12], [21, 13], [18, 9]]) { p.disc(x, y, 1.7, 1.7, PINK[3]); p.put(x - 1, y - 1, PINK[5]) }
    p.line(16, 18, 16, 22, OUTLINE); p.block(13, 22, 6, 8, PINK); p.line(15, 24, 15, 28, WHITE[5]).line(17, 24, 17, 27, WHITE[5])
    for (const [x, y, h] of [[12, 21, 9], [19, 21, 9]]) p.rect(x, y, 1, h, OUTLINE); p.rect(13, 30, 6, 1, OUTLINE)
  },
  kite(p) {
    p.polygon([[16, 1], [26, 11], [16, 24], [6, 11]], (x, y) => { const r = (x < 16) === (y < 11) ? RED : GOLD; return r[x < 16 ? 4 : 2] }); p.outline()
    p.line(16, 2, 16, 23, OUTLINE).line(7, 11, 25, 11, OUTLINE); p.line(8, 10, 15, 3, '#ffffff')
    let x = 16, y = 24
    for (let n = 0; n < 3; n++) { const a = 16 + [4, -2, 3][n], b = y + 2.4; p.line(x, y, a, b, OUTLINE); p.block(a - 2, b - 1, 4, 2, [BLUE, GOLD, RED][n]); x = a; y = b }
  },
  train(p) {
    p.block(3, 13, 16, 9, RED); p.bar(5, 14.5, 18, 14.5, 2, RED, { shift: .8 }); p.block(17, 5, 11, 17, tones('#b83a36')); p.block(15, 3, 15, 3, INK, { tone: 3 })
    p.block(5, 6, 5, 8, INK, { tone: 3 }); p.block(4, 4, 7, 3, INK, { tone: 4 }); p.block(19, 8, 7, 6, tones('#bfe8ef', { at: 4 }), { tone: 4 }); p.rect(1, 20, 3, 4, INK[2]); p.rect(3, 17, 16, 1, GOLD[4])
    for (const x of [7, 14]) p.ball(x, 25, 3.6, 3.6, STEEL); p.ball(23.5, 24, 4.6, 4.6, STEEL); p.outline()
    for (const x of [7, 14]) p.disc(x, 25, 1.3, 1.3, INK[1]); p.disc(23.5, 24, 1.7, 1.7, INK[1]); p.line(7, 25, 23, 25, GOLD[4]); p.line(20, 9, 22, 8, '#ffffff'); p.ball(3, 15.5, 1.6, 1.6, GOLD)
  },
  drum(p) {
    p.bar(16, 18, 16, 30, 1.4, WOOD)
    for (const s of [-1, 1]) { p.line(16 + s * 9, 11, 16 + s * 12, 15, DARKWOOD[1]); p.ball(16 + s * 13, 16.5, 2.3, 2.3, GOLD) }
    p.ball(16, 11.5, 10, 9.6, RED); p.outline(); p.ball(16, 11, 7.6, 7.2, CREAM); p.hoop(16, 11, 7.6, 7.2, .9, GOLD)
    leaf(p, 16, 11.5, .46, RED)
  },
}
export const prize = kind => sprite('prize' + kind, 32, 32, 16, 30, PRIZES[kind])
// A maple leaf with its veins.
export function leaf(p, x, y, k, r, turn = 0) {
  const shape = [[0, -11], [2.4, -5.6], [6.4, -7.4], [6, -3], [11, -2.4], [7.4, 1.6], [8, 4.6], [1, 4.4], [.8, 10], [-.8, 10], [-1, 4.4], [-8, 4.6], [-7.4, 1.6], [-11, -2.4], [-6, -3], [-6.4, -7.4], [-2.4, -5.6]]
  const c = Math.cos(turn), s = Math.sin(turn), at = ([a, b]) => [x + (a * c - b * s) * k, y + (a * s + b * c) * k]
  p.polygon(shape.map(at), (u, v) => r[u - x + (v - y) < -2 * k ? 4 : u - x + (v - y) > 5 * k ? 2 : 3])
  if (k > .7) for (const q of [[0, -8], [6, -2], [-6, -2]]) p.line(...at([0, 4]), ...at(q), r[1])
}
// A wave that curls over, with foam on its back and on the tip.
function wave(p, x, y, k) {
  const at = ([a, b]) => [x + a * k, y + b * k], water = tones('#3f9fd0')
  p.polygon([[-11, 10], [-10, 3], [-7, -4], [-2, -9], [4, -10], [9, -7], [11, -2], [10, 2], [7, 0], [5, -3], [2, -3], [0, 0], [0, 4], [4, 7], [11, 7], [11, 10]].map(at),
    (u, v) => { const a = (u - x) / k, b = (v - y) / k; return b > 7.5 ? water[1] : a + b < -8 || b < -6.5 || a > 7 && b < 3 ? WHITE[4] : a < -3 ? water[4] : water[3] })
}
// A small bell of the wind with its clapper and its strip of paper.
function windBell(p, x, y, k) {
  const at = ([a, b]) => [x + a * k, y + b * k]
  p.polygon([[-1, -11.6], [1, -11.6], [1, -9], [-1, -9]].map(at), () => GOLD[1])
  p.polygon([[-2.6, -10], [2.6, -10], [5, -8], [6, -4], [6.4, -1.4], [8.4, 1.4], [-8.4, 1.4], [-6.4, -1.4], [-6, -4], [-5, -8]].map(at), (u, v) => (v - y) / k > -1 ? GOLD[1] : (u - x) / k < -2 ? GOLD[4] : GOLD[3])
  p.line(...at([0, 1.4]), ...at([0, 6]), OUTLINE)
  p.polygon([[-2, 5], [2, 5], [2, 10.4], [-2, 10.4]].map(at), (u, v) => (v - y) / k > 8.4 ? RED[2] : RED[4])
}
// The badges of the gyms: on the result, in the journal, and when the leader hands them over. Painted for each size (in
// pixels), so that the edge stays clean. Null for a badge without a picture.
const BADGES = { '浪花徽章': wave, '风铃徽章': windBell, '枫叶徽章': (p, x, y, k) => leaf(p, x, y, k, RED) } // i18n: skip
export const badgePicture = (id, size = 28) => BADGES[id] ? sprite('badge' + id + size, size, size, size / 2, size / 2, p => { BADGES[id](p, size / 2, size * .518, size * .04); p.outline() }) : null
// Twisted rope with a ribbon in the player's colour. ry is how far it tilts; half as in hoop.
export const rope = (seat, ry, half) => sprite('rope' + [seat, ry, half], 38, 30, 19, 15, p => {
  const twist = r => (c, a, off) => { const n = r.findIndex(q => q[0] === c[0] && q[1] === c[1]); return Math.sin(a * 13 + off * 1.8) > .35 ? r[Math.max(0, n - 1)] : c }
  p.hoop(19, 15, 14, ry, 2.5, PALE, { half, paint: twist(PALE) })
  p.hoop(19, 15, 14, ry, 2.9, SEATS[seat], { half, paint: (c, a) => Math.abs(Math.cos(a - .5)) > .9 || Math.abs(Math.cos(a - 1.9)) > .95 ? c : null })
  p.outline()
})
// One of the rings still in hand.
export const coil = seat => sprite('coil' + seat, 14, 12, 7, 6, p => { p.hoop(7, 6, 4.6, 3.2, 1.5, PALE, { paint: (c, a) => Math.sin(a * 4) > .2 ? SEATS[seat][3] : c }); p.outline() })
// The gauge beside the stall, marked at the three shelves.
export const gauge = () => sprite('gauge', 18, 108, 9, 104, p => {
  p.block(2, 2, 14, 102, DARKWOOD); p.outline(); p.rect(4, 4, 10, 98, '#1f3a46')
  p.fill(4, 4, 14, 102, (x, y) => { const v = (102 - y) / 100, on = [.3, .58, .86].some(q => Math.abs(v - q) < .1); return (on ? GREEN : TEAL)[Math.max(0, (on ? 4 : 1) - (x > 11 ? 1 : 0) + (x < 6 && on ? 1 : 0) - (Math.floor(y) % 5 === 0 ? 1 : 0))] })
  for (const x of [3, 14]) for (const y of [3, 102]) p.put(x, y, GOLD[5])
})
export const pointer = (seat, left) => sprite('pointer' + [seat, +left], 12, 12, left ? 1 : 11, 6, p => {
  p.polygon(left ? [[1, 6], [10, 1], [10, 11]] : [[11, 6], [2, 1], [2, 11]], (x, y) => SEATS[seat][y < 6 ? 5 : 3]); p.outline()
})
export const arrow = seat => sprite('arrow' + seat, 18, 18, 9, 9, p => { p.polygon([[9, 1], [16, 15], [9, 11.5], [2, 15]], (x) => SEATS[seat][x < 9 ? 5 : 3]); p.outline() })

// ---- Drums ----
// skin 0 at rest, 1 struck, 2 springing back.
export const drum = (right, skin) => sprite('drum' + [+right, skin], 96, 64, 48, 24, p => {
  const side = right ? TEAL : tones('#e59a35')
  // Barrel of staves with two hoops.
  p.fill(8, 24, 88, 62, (x, y) => {
    const u = (x - 48) / 38, v = (y - 24) / 20
    if (Math.abs(u) > 1 + Math.sin(Math.min(1, Math.max(0, v)) * PI) * .05 || y > 40 + Math.sqrt(Math.max(0, 1 - u * u)) * 19) return null
    const a = Math.asin(Math.max(-1, Math.min(1, u))), joint = Math.abs(Math.sin(a * 9)) < .12, band = y - 24 - Math.sqrt(Math.max(0, 1 - u * u)) * 19
    const r = band > 11 && band < 15 ? side : RED
    return r[Math.max(0, Math.min(5, Math.floor(3.9 - u * 1.9 - (joint && r === RED ? 1 : 0) - (band > 14.5 ? 1 : 0) + (u < -.55 && u > -.72 ? 1 : 0))))]
  })
  p.ball(48, 24, 39, 20, tones('#a8352e')); p.outline()
  const deep = skin === 1 ? 2.4 : skin === 2 ? -1 : 0
  p.fill(14, 6, 82, 42, (x, y) => {
    const dx = (x - 48) / 33, dy = (y - 23 - (skin === 1 ? 1 : 0)) / 16, q = Math.hypot(dx, dy)
    if (q > 1) return null
    if (q > .93) return CREAM[1]
    const wave = skin ? Math.sin(q * 9 - skin * 1.6) * .8 : 0, light = 4.5 - (dx * .5 + dy * .64) * 1.1 + (dx * .5 + dy * .64) * deep * (1 - q) * 2 + wave - (skin === 1 ? .7 : 0)
    return CREAM[Math.max(1, Math.min(5, Math.floor(light)))]
  })
  p.hoop(48, 23 + (skin === 1 ? 1 : 0), 26, 12, .8, side, { paint: c => skin === 1 ? side[5] : c })
  for (let n = 0; n < 22; n++) { const a = n / 22 * PI * 2; p.ball(48 + Math.cos(a) * 36, 24 + Math.sin(a) * 18, 1.6, 1.4, GOLD) }
})
export const bean = (right, bright) => sprite('bean' + [+right, +bright], 36, 32, 18, 16, p => {
  const r = right ? TEAL : tones('#f0a03a')
  p.ball(18, 16, 14.5, 12, r, { shift: bright ? .5 : 0 }); p.outline()
  leaf(p, 18, 17, .62, bright ? WHITE : r.map((_, n) => r[Math.max(0, n - 2)]))
  p.disc(12.5, 10, 3.2, 1.8, '#ffffff', .85); p.put(17, 8, '#ffffff'); p.fill(6, 18, 30, 28, (x, y) => { const q = Math.hypot((x - 18) / 14.5, (y - 16) / 12); return q > .82 && q < .93 && x + y > 40 ? r[4] : null })
})
export const lantern = (warm = true) => sprite('lantern' + +warm, 26, 40, 13, 2, p => {
  const r = warm ? tones('#f08a3c') : tones('#f6c552')
  p.bar(13, 0, 13, 5, .8, DARKWOOD)
  p.ball(13, 17, 10.5, 11, r, { paint: (c, nx, ny, x, y) => { const lamp = Math.hypot(nx, ny - .1); return lamp < .42 ? '#fff3b8' : lamp < .62 ? r[5] : Math.floor(y) % 4 === 0 ? r[1] : c } })
  p.block(8, 5, 10, 3, INK); p.block(8, 26, 10, 3, INK); p.outline()
  p.rect(12, 29, 2, 3, GOLD[4]); for (const x of [10, 12, 14]) p.line(x + .5, 32, x + .5, 37, RED[x === 12 ? 4 : 3]); p.rect(10, 31, 5, 1, GOLD[3])
})
export const lampGlow = () => glow('lampGlow', 72, 72, (g, w) => { const q = g.createRadialGradient(w / 2, w / 2, 2, w / 2, w / 2, w / 2); q.addColorStop(0, '#ffd98acc'); q.addColorStop(.4, '#ffb35c55'); q.addColorStop(1, '#ff9a4a00'); g.fillStyle = q; g.fillRect(0, 0, w, w) })
export const shock = (right, n) => sprite('shock' + [+right, n], 120, 64, 60, 32, p => {
  const k = (n + 1) / 5, r = right ? TEAL : GOLD
  p.hoop(60, 32, 32 + k * 24, 15 + k * 13, 2.2 * (1 - k) + .6, r, { shift: 1.4 })
  for (let m = 0; m < 8; m++) { const a = m / 8 * PI * 2 + .3; p.ball(60 + Math.cos(a) * (36 + k * 20), 32 + Math.sin(a) * (17 + k * 11) - 5, 2.2 * (1 - k) + .5, 2.2 * (1 - k) + .5, r, { shift: 1 }) }
})

// ---- Sorting fruit ----
export const fruit = blue => sprite('fruit' + +blue, 30, 34, 15, 21, p => {
  const r = blue ? BLUE : tones('#dc4836')
  p.bar(15, 11, 17, 4, 1.1, DARKWOOD)
  if (blue) {
    // A round, bumpy one with a pale crown.
    p.ball(15, 21, 11, 10.4, r, { paint: (c, nx, ny, x, y) => { const n = r.findIndex(q => q[0] === c[0] && q[2] === c[2]); return Math.sin(nx * 9 + 1) * Math.sin(ny * 9) > .7 ? r[Math.min(5, n + 1)] : c } })
    p.disc(15, 12.6, 3.4, 1.6, r[1])
  } else {
    p.ball(11.6, 20.6, 8, 10, r); p.ball(18.6, 20.6, 8, 10, r, { shift: -.5 }); p.fill(8, 13, 22, 30, (x, y) => Math.abs(x - 15.2) < 4 && y > 15 ? r[Math.max(1, Math.min(4, Math.floor(4 - (y - 14) / 6)))] : null)
    p.disc(15, 12.8, 3.2, 1.7, r[0])
    for (const [x, y] of [[9, 23], [13, 26], [19, 24], [21, 19]]) p.put(x, y, r[5])
  }
  p.polygon([[17, 7], [22, 2], [28, 3], [25, 8], [19, 9]], (x, y) => GREEN[y < 5 ? 5 : 3]); p.outline(); p.line(19, 7, 25, 4, GREEN[1])
  p.disc(10, 16.5, 2.4, 1.6, '#ffffff', .9); p.put(8, 20, '#ffffff', .7)
})
// The rope around a fruit that belongs to one player, or (who 2) to both.
export const tag = who => sprite('tag' + who, 36, 34, 18, 17, p => {
  p.hoop(18, 17, 14.5, 13.5, 2, SEATS[who === 2 ? 0 : who], { paint: (c, a, off, x) => who === 2 && x > 18 ? SEATS[1][Math.max(1, SEATS[0].indexOf(c))] : c }); p.outline()
})
export const basket = blue => sprite('basket' + +blue, 108, 56, 54, 26, p => {
  const paint = blue ? BLUE : tones('#d44a35')
  p.ball(54, 16, 48, 13, DARKWOOD, { shift: -1.4 })
  p.fill(4, 14, 104, 54, (x, y) => {
    const u = (x - 54) / (48 - (y - 16) * .16), lip = 16 + Math.sqrt(Math.max(0, 1 - u * u)) * 13, end = 38 + Math.sqrt(Math.max(0, 1 - u * u)) * 13
    if (Math.abs(u) > 1 || y < lip || y > end) return null
    const cell = Math.floor((x + 200) / 6), row = Math.floor((y - lip) / 4.4), over = (cell + row) % 2 === 0, fx = ((x + 200) % 6) / 6, fy = ((y - lip) % 4.4) / 4.4
    const tone = (over ? 4 : 2.6) - Math.abs(fx - .4) * (over ? 1.6 : .8) - Math.abs(fy - .35) * 1.4 - u * .9
    return PALE[Math.max(0, Math.min(5, Math.floor(tone)))]
  })
  p.hoop(54, 16, 48, 13, 2.8, PALE, { paint: (c, a, off) => { const n = PALE.findIndex(q => q[0] === c[0] && q[1] === c[1]); return Math.sin(a * 34 + off * 2) > .3 ? PALE[Math.max(0, n - 1)] : c } })
  p.outline()
  p.disc(54, 16, 44, 10.4, DARKWOOD[1]); p.fill(10, 6, 98, 20, (x, y) => { const q = Math.hypot((x - 54) / 44, (y - 16) / 10.4); return q < 1 && y < 13 ? DARKWOOD[q > .8 ? 2 : 0] : null })
  // Name plate; the word is written by the page.
  p.block(26, 32, 56, 17, paint); for (const x of [28, 79]) for (const y of [34, 46]) p.put(x, y, GOLD[5]); p.fill(25, 31, 83, 50, (x, y) => x < 26 || x > 82 || y < 32 || y > 49 ? OUTLINE : null)
})
// The arm leans towards the basket it serves: -2 to 2.
export const arm = lean => sprite('arm' + lean, 110, 104, 55, 100, p => {
  const elbow = [55 + lean * 6, 54], hand = [55 + lean * 15, 20 + Math.abs(lean) * 5]
  p.block(38, 88, 34, 13, STEEL); p.block(42, 82, 26, 8, TEAL)
  p.bar(55, 84, ...elbow, 5.4, WHITE, { end: 4.4 }); p.bar(...elbow, ...hand, 4, WHITE, { end: 3.2 })
  p.ball(55, 82, 7, 7, TEAL); p.ball(...elbow, 6, 6, TEAL)
  for (const s of [-1, 1]) { p.bar(hand[0] + s * 3, hand[1] - 2, hand[0] + s * 8, hand[1] - 9, 1.9, STEEL); p.bar(hand[0] + s * 8, hand[1] - 9, hand[0] + s * 4.6, hand[1] - 15, 1.7, STEEL) }
  p.ball(...hand, 5, 5, TEAL); p.outline()
  for (const [x, y] of [[55, 82], elbow, hand]) { p.disc(x, y, 1.8, 1.8, INK[2]); p.put(x - 1, y - 1, STEEL[5]) }
  p.rect(48, 93, 3, 3, '#7dff9f'); p.rect(53, 93, 3, 3, GOLD[4])
})

// ---- Ferris wheel ----
// The round view of a telescope, in the player's colour.
export const lens = (seat, wide) => sprite('lens' + [seat, +wide], 58, 58, 29, 29, p => {
  const r = wide ? 26 : 23
  p.hoop(29, 29, r, r, 2.6, SEATS[seat]); p.outline()
  for (const [x, y] of [[0, -1], [0, 1], [-1, 0], [1, 0]]) p.line(29 + x * (r - 7), 29 + y * (r - 7), 29 + x * (r - 3), 29 + y * (r - 3), '#ffffff')
  p.line(29 - r * .55, 29 - r * .45, 29 - r * .25, 29 - r * .7, '#ffffff', .8)
})

// ---- Stage, race and album ----
// who: a seat, for a heart in that player's colour, or nothing for a pink one.
export const heart = who => sprite('heart' + who, 15, 14, 7, 7, p => {
  const r = SEATS[who] || tones('#f0627c')
  p.fill(1, 1, 14, 13, (x, y) => { const u = (x - 7.5) / 5.4, v = -(y - 7.4) / 5.2, q = u * u + v * v - 1; return q * q * q - u * u * v * v * v > 0 ? null : r[Math.max(1, Math.min(5, Math.floor(3.3 - u * 1.3 + v * 1.2)))] })
  p.outline(); p.put(4, 4, '#ffffff'); p.put(5, 4, '#ffffff'); p.put(4, 5, '#ffffff')
})
export const medal = n => sprite('medal' + n, 26, 34, 13, 20, p => {
  for (const s of [-1, 1]) p.polygon([[13 + s * 1, 14], [13 + s * 9, 1], [13 + s * 3, 1], [13 - s * 2, 11]], (x) => (s < 0 ? RED : BLUE)[x < 13 ? 4 : 2])
  const r = [GOLD, STEEL, tones('#c9824e')][n]
  p.ball(13, 21, 9.4, 9.4, r); p.outline(); p.hoop(13, 21, 7, 7, 1, r, { shift: 1 }); p.disc(13, 21, 5.8, 5.8, r[4]); p.line(7, 17, 10, 14, '#ffffff')
})
const HATS = {
  leaf(p) { leaf(p, 20, 21, 1.15, RED); p.outline() },
  straw(p) {
    const r = tones('#e8c46a'), weave = (c, nx, ny, x, y) => { const n = r.findIndex(q => q[0] === c[0] && q[1] === c[1]); return (Math.floor(x) + Math.floor(y) * 2) % 5 === 0 ? r[Math.max(0, n - 1)] : c }
    p.ball(20, 29, 17, 5, r, { paint: weave }); p.ball(20, 23, 9.4, 9, r, { paint: weave }); p.fill(10, 24, 30, 29, (x, y) => Math.abs(x - 20) < 9.6 && y > 24.5 && y < 28.5 ? GREEN[x < 15 ? 4 : x > 25 ? 1 : 3] : null); p.outline()
  },
  party(p) {
    p.polygon([[20, 3], [29.5, 31], [10.5, 31]], (x, y) => { const u = (x - 20) / Math.max(1, (y - 3) * .34), spot = [[17, 26, 2.4], [24, 21, 2], [19, 15, 1.7], [25, 29, 1.6]].find(([a, b, c]) => Math.hypot(x - a, y - b) < c); return (spot ? GOLD : TEAL)[Math.max(0, Math.min(5, Math.floor(3.5 - u * 1.6)))] })
    p.ball(20, 31, 10, 2.4, PINK); p.outline(); p.ball(20, 5, 4, 4, CREAM); p.fill(14, 0, 26, 11, (x, y) => { const q = Math.hypot(x - 20, y - 5); return q > 4 && q < 5 ? OUTLINE : null })
  },
  crown(p) {
    p.polygon([[9, 30], [7, 15], [14, 21], [20, 11], [26, 21], [33, 15], [31, 30]], (x, y) => GOLD[Math.max(1, Math.min(5, Math.floor(4.6 - (x - 9) / 11 - (y > 27 ? 1 : 0))))]); p.outline()
    p.rect(9, 25, 22, 1, GOLD[1]); for (const [x, r] of [[13, BLUE], [20, RED], [27, GREEN]]) p.ball(x, 27.5, 1.9, 1.7, r, { shift: .6 }); for (const [x, y] of [[7, 14], [20, 10], [33, 14]]) p.ball(x, y, 2.2, 2.2, GOLD, { shift: .8 })
  },
  bow(p) {
    for (const s of [-1, 1]) {
      p.polygon([[20 + s * 2, 26], [20 + s * 9, 34], [20 + s * 4, 35]], PINK[2])
      p.polygon([[20, 24], [20 + s * 9, 14], [20 + s * 16, 16], [20 + s * 16, 29], [20 + s * 9, 31]], (x, y) => { const u = Math.abs(x - 20); return PINK[Math.max(1, Math.min(5, Math.floor((s < 0 ? 4.2 : 3.4) - (y - 20) / 9 - (Math.abs(y - 23.5) < 1.2 && u < 11 ? 1.4 : 0))))] })
    }
    p.outline(); p.ball(20, 23.5, 4, 4.6, PINK, { shift: .8 })
  },
  pot(p) {
    p.bar(29, 21, 38, 20, 1.8, DARKWOOD)
    p.fill(8, 16, 32, 32, (x, y) => { const u = (x - 20) / 11; return Math.abs(u) > 1 || y > 28 + Math.sqrt(1 - u * u) * 3 ? null : STEEL[Math.max(0, Math.min(5, Math.floor(3.7 - u * 2 + (u < -.5 && u > -.72 ? 1 : 0))))] })
    p.ball(20, 17, 12, 3.4, STEEL, { shift: .8 }); p.outline(); p.disc(20, 17.4, 9.6, 2, STEEL[1])
  },
}
// Origin at the lower edge of the hat, where it sits on the head.
export const hat = kind => sprite('hat' + kind, 42, 38, 20, 29, HATS[kind])
// A raised hand with two fingers up, in the trainer's own skin and sleeve colours.
export const salute = (skin, sleeve, flip) => sprite('salute' + [skin, sleeve, +flip], 26, 44, 13, 40, p => {
  const d = flip ? -1 : 1, s = tones(skin, { at: 4 }), c = tones(sleeve)
  p.bar(13 - d * 5, 38, 13 + d * 1, 22, 3.4, c, { end: 3 }); p.bar(13 + d * 1, 22, 13 + d * 2, 17, 2.4, s)
  p.bar(13 + d * 1, 14, 13 - d * 2, 5, 1.5, s); p.bar(13 + d * 3.4, 14, 13 + d * 7, 6, 1.5, s); p.ball(13 + d * 2, 15, 3.8, 3.6, s); p.outline(); p.line(13, 16, 13 + d * 3, 17, s[1])
})
export const paper = (w, h) => sprite('paper' + [w, h], w + 12, h + 16, (w + 12) / 2, (h + 16) / 2 + 2, p => {
  p.rect(8, 11, w, h, '#3a2230', .3); p.fill(5, 8, 5 + w, 8 + h, (x, y) => noise(Math.floor(x / 2), Math.floor(y / 2)) > .93 ? '#f3ead6' : x > w + 2 || y > h + 5 ? '#e9dcc2' : '#fdf8ec')
  p.polygon([[w / 2 - 12, 2], [w / 2 + 14, 4], [w / 2 + 13, 13], [w / 2 - 13, 11]], (x) => Math.floor(x) % 5 === 0 ? '#efc65a' : '#ffd97c', .85)
})
