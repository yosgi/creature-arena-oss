// The hold of the great wreck: tarred ribs, daylight through her broken side, sand that came in with the sea.
// Plan, furniture and texts: server/world/rooms/shipwreck_bay.py. The bell and the blanket are drawn in bay.js.
import { K, board, hash3, range, WOOD, DARK, IRON, CREAM } from './pieces.js'

const TAR = '#5f5350', OAK = '#8f7257', SAND = '#cdb98f', CLOTH = '#d8cba8', ROPE = '#c3a875', TEAL = '#5c8c8b', STRAW = '#e0b74e'
function box(p, x, w, h, hex) { p.plank(x, -h, w, h, hex, 3); p.fill(x, -h + 5, w, 1, DARK, 1); p.fill(x, -6, w, 1, DARK, 1); for (const u of [x, x + w - 3]) p.fill(u, -h, 3, h, hex, u === x ? 4 : 1); p.plank(x - 1, -h - 3, w + 2, 4, hex, 4) }
function crates(p) { box(p, -23, 23, 20, WOOD); box(p, 2, 22, 18, OAK); p.fill(-13, -23, 2, 23, ROPE, 3); p.fill(-23, -12, 23, 2, ROPE, 3); p.fill(12, -21, 2, 21, ROPE, 3); p.edge().shadow(0, 0, 26, 4) }
// Open, with straw hanging out and pale scratches on the boards.
function empty(p) {
  p.fill(-12, -21, 24, 9, DARK, 0); p.plank(-13, -14, 26, 14, WOOD, 3); p.fill(-13, -7, 26, 1, DARK, 1); p.fill(-13, -22, 3, 22, WOOD, 4); p.fill(10, -22, 3, 22, WOOD, 1)
  range(16, k => { const x = -10 + hash3(k, 1, 3) * 20; p.line(x, -14, x + (hash3(k, 2, 3) - .5) * 9, -18 - hash3(k, 3, 3) * 5, STRAW, 3 + k % 2) })
  range(3, k => p.line(-5 + k * 4, -12, -8 + k * 4, -3, CREAM, 4)); p.line(13, 1, 20, -17, WOOD, 4, 3); p.edge().shadow(2, 0, 18, 4)
}
function bucket(p) { p.post(-8, -14, 16, 14, WOOD, .1); p.fill(-8, -11, 16, 2, IRON, 2); p.ball(0, -14, 8, 2.6, '#5f9aa6', { flat: 1, lo: 3 }); p.line(4, -15, 12, -19, OAK, 4, 2); p.edge().shadow(0, 0, 10, 3) }
function hammock(p) { range(60, k => { const x = k - 30, y = -30 + Math.sin(k / 59 * Math.PI) * 13; for (let j = 0; j < 9; j++) p.set(x, y + j, K(CLOTH)[j < 2 ? 5 : j > 6 ? 2 : k % 13 === 0 ? 2 : 4]) }); p.fill(-6, -16, 9, 6, TEAL, 3); p.line(-30, -30, -36, -44, ROPE, 3, 2); p.line(30, -30, 36, -44, ROPE, 3, 2); p.edge() }

// Two bights of new rope on the floor; the pulley hangs from the beam above, its hook moves (live).
function coil(p) { for (const [y, r] of [[-3, 12], [-7, 11], [-11, 9]]) { p.ball(0, y, r, r * .42, ROPE, { lo: 2 }); p.ball(0, y - 1, r - 4, r * .2, DARK, { flat: 1, lo: 0 }) } p.line(9, -2, 17, 1, ROPE, 4, 2); p.edge().shadow(0, 0, 15, 4) }
// A lid laid over a crate: two mugs, a lantern somebody forgot to put out, cards dealt halfway, two kegs to sit on.
function lid(p) {
  for (const x of [-31, 25]) { p.post(x - 1, -13, 13, 14, OAK); p.fill(x - 1, -10, 13, 2, IRON, 2); p.ball(x + 5, -13, 6, 2.4, WOOD, { flat: 1, lo: 3 }) }
  box(p, -15, 30, 12, WOOD); board(p, -21, -26, 42, 12, OAK, { v: 4, step: 6 }); p.fill(-21, -14, 42, 2, DARK, 1)
  for (const [x, y] of [[-14, -22], [9, -18]]) { p.post(x, y - 5, 5, 6, TEAL, 0); p.fill(x + 1, y - 5, 3, 1, '#7a4a2c', 2) }
  for (const [x, y] of [[-6, -20], [-2, -17], [2, -21], [-9, -17], [5, -23]]) { p.fill(x, y, 4, 5, CREAM, 5); p.fill(x, y + 5, 4, 1, DARK, 1); p.set(x + 1, y + 2, K('#d2483f')[3]) }
  p.fill(13, -35, 7, 10, '#ffd58a', 5); p.fill(12, -37, 9, 2, IRON, 2); p.fill(12, -26, 9, 2, IRON, 2); p.fill(12, -35, 1, 9, IRON, 3); p.fill(20, -35, 1, 9, IRON, 1); p.line(14, -40, 18, -40, IRON, 3); p.line(13, -39, 13, -38, IRON, 3); p.line(19, -39, 19, -38, IRON, 3)
  p.edge().shadow(0, 0, 34, 4)
}
function kegs(p) { p.post(-21, -22, 18, 23, WOOD, .1); for (const y of [-19, -8]) p.fill(-21, y, 18, 2, IRON, 2); p.ball(-12, -22, 9, 3, DARK, { flat: 1, lo: 1 }); p.ball(11, -8, 14, 8.5, OAK); for (const x of [3, 16]) range(17, j => { if (Math.abs(j - 8) < 8) p.fill(x, -16 + j, 2, 1, IRON, j < 6 ? 4 : 2) }); p.ball(24, -8, 3, 7, WOOD, { flat: 1, lo: 3 }); p.edge().shadow(2, 1, 27, 4) }
// Broken open with the crowbar that still leans on it; inside, the soft cloth.
function broken(p) {
  p.fill(-17, -17, 30, 9, DARK, 0); range(28, k => p.fill(-16 + k, -13 + Math.round(Math.sin(k * .7) * 1.5), 1, 5, CLOTH, 3 + (k % 7 < 3 ? 1 : 0))); box(p, -18, 32, 10, WOOD); p.fill(-6, -10, 7, 9, DARK, 0); p.fill(-6, -6, 7, 5, CLOTH, 3)
  p.line(15, 0, 24, -20, IRON, 4, 2); p.line(24, -20, 21, -23, IRON, 4, 2); p.line(-23, 3, -4, 6, OAK, 4, 3); range(7, k => p.set(-20 + k * 7, 4 + hash3(k, 1, 4) * 4, K(IRON)[5])); p.edge().shadow(1, 1, 24, 4)
}
// A bed of straw; the blanket on it belongs to the story and is drawn by bay.js.
function straw(p) { range(150, k => { const x = -29 + hash3(k, 1, 21) * 56, y = -4 + hash3(k, 2, 21) * 14, a = hash3(k, 3, 21) * 6.3; p.line(x, y, x + Math.cos(a) * 6, y + Math.sin(a) * 2, STRAW, 2 + k % 3) }); p.shadow(0, 6, 32, 8) }
// How far the hole in her side reaches up and down from its middle, column by column.
const torn = i => 15 + hash3(i >> 2, 1, 5) * 8 - Math.abs(i - 27) * .35

export const ROOMS = {
  'room.wreck_hold': {
    wall: { mat: 'boards', hex: OAK, high: 72, low: { mat: 'boards', hex: TAR, h: 26 }, rail: '#a37d57', beam: DARK, posts: [48, 120, 240, 312] },
    floor: { mat: 'boards', hex: '#84694f' }, cap: '#4e4340', sill: '#a37d57',
    windows: [],
    things: [
      { kind: crates, x: 48, y: 143, of: 0, o: { size: [56, 36, 28, 30] } },
      { kind: empty, x: 108, y: 167, of: 1, o: { size: [48, 36, 20, 28] } },
      { kind: bucket, x: 300, y: 215, of: 2, o: { size: [30, 30, 13, 24] } },
      { kind: hammock, x: 276, y: 95, of: 3, o: { size: [84, 52, 42, 48] } },
      { kind: coil, x: 226, y: 95, of: 4, o: { size: [40, 26, 18, 20] } },
      { kind: lid, x: 288, y: 143, of: 5, o: { size: [76, 50, 38, 43] } },
      { kind: kegs, x: 74, y: 239, of: 6, o: { size: [60, 36, 28, 28] } },
      { kind: broken, x: 288, y: 239, of: 7, o: { size: [64, 38, 32, 26] } },
      { kind: straw, x: 60, y: 155, of: 8, o: { size: [76, 30, 38, 13] } },
    ],
    decor(p, { floor, W }) {
      const on = (x, y) => floor[y * W + x]
      // Her ribs come down the wall and run out over the floor.
      range(7, n => { const x = 30 + n * 46; range(64, k => { const y = 14 + k, u = x + Math.round(Math.sin(k / 64 * 1.5) * 5); p.fill(u, y, 7, 1, DARK, 3); p.fill(u, y, 1, 1, DARK, 5); p.fill(u + 6, y, 1, 1, DARK, 1) }) })
      // The broken planks: a ragged hole with the sky of the bay in it.
      range(54, i => { const x = 142 + i, h = torn(i); range(Math.max(0, Math.round(h * 2)), j => { const y = Math.round(42 - h + j); p.fill(x, y, 1, 1, y > 45 ? '#3f86a0' : '#bfe0e4', y > 45 ? 3 + (hash3(x >> 2, y, 6) > .8 ? 1 : 0) : 4) }) })
      for (const x of [156, 176]) p.fill(x, 22, 5, 40, DARK, 2)
      // What the sea brings in through the hole: a pool on the boards, and sand that thins out around it.
      for (let y = 92; y < 150; y++) for (let x = 60; x < 262; x++) {
        if (!on(x, y)) continue
        const wob = (hash3(x >> 3, y >> 2, 7) - .5) * .16 + Math.sin(x * .13 + y * .2) * .07, pool = Math.hypot((x - 172) / 33, (y - 112) / 11) + wob, d = Math.hypot((x - 166) / 72, (y - 104) / 30) + wob
        if (pool < 1) p.set(x, y, K('#5f98a4')[pool > .88 ? 1 : pool > .8 ? 2 : (y + (x >> 4)) % 7 === 0 && hash3(x >> 3, y, 8) < .6 ? 5 : pool < .45 ? 4 : 3])
        else if (d < 1 && (d < .62 || hash3(x, y, 9) > (d - .62) / .38 + (y % 8 === 7 ? .25 : 0))) p.set(x, y, K(SAND)[pool < 1.12 ? 1 : (y + (x >> 3)) % 9 === 0 ? 4 : hash3(x, y, 9) < .07 ? 2 : 3])
      }
      // A wet streak down the wall from the hole into the pool.
      for (const [x, w] of [[161, 3], [172, 6], [184, 2]]) range(27, k => { if (hash3(x, k >> 2, 5) > .12) p.fill(x + (hash3(x, k >> 3, 6) > .5 ? 1 : 0), 64 + k, w, 1, k % 6 ? '#4d6a70' : '#86adb4', 2) })
      // Drag marks: two pale grooves from the empty crate towards the hatch, where a row of crates stood.
      for (const dx of [0, 17]) range(70, k => { const y = 170 + k, x = Math.round(98 + dx + k * .62 + Math.sin(k / 9) * 1.2); if (on(x, y)) { p.fill(x, y, 3, 1, '#b79a76', 4); p.fill(x + 3, y, 1, 1, DARK, 1) } })
      // Where the crates stood: clean squares in the dust, two rows of four, and one print among them that is small.
      for (let y = 162; y < 226; y++) for (let x = 178; x < 296; x++) if (on(x, y) && hash3(x, y, 11) < .85 * (1 - Math.max(Math.abs(x - 237) / 60, Math.abs(y - 194) / 33) ** 4)) p.set(x, y, K('#ab9880')[hash3(x >> 1, y, 12) < .5 ? 4 : 3])
      range(8, n => { const x = 186 + n % 4 * 27, y = 169 + (n >> 2) * 27 + n % 3; for (let j = 0; j < 19; j++) for (let i = 0; i < 23; i++) if (on(x + i, y + j)) p.set(x + i, y + j, K('#7a5c43')[j === 0 || i === 0 ? 1 : j === 18 || i === 22 ? 5 : j % 8 === 7 ? 2 : hash3((x + i) >> 3, y + j, 13) < .15 ? 2 : 3]) })
      for (const dy of [0, 13]) range(66, k => { const x = 184 - k * .6 + dy * .4, y = 186 + dy * .3 + k * .8; if (on(Math.round(x), Math.round(y))) { p.fill(x, y, 3, 1, '#b79a76', 4); p.fill(x + 3, y, 1, 1, DARK, 1) } })
      // Boots, going to the hatch in long steps.
      range(7, k => { const x = 262 - k * 13, y = 150 + k * 2 + (k % 2) * 5; if (on(x, y)) { p.fill(x, y, 5, 3, DARK, 1); p.fill(x + 6, y, 2, 3, DARK, 1) } })
      // The brass plate with the lighthouse, and the block of the hoist under the beam.
      p.fill(180, 68, 20, 13, DARK, 0); p.fill(181, 69, 18, 11, '#cf9a3f', 3); p.fill(181, 69, 18, 1, '#cf9a3f', 5); p.fill(189, 72, 3, 7, DARK, 1); p.fill(188, 71, 5, 1, DARK, 1); p.fill(194, 73, 3, 1, '#cf9a3f', 5); p.fill(184, 73, 3, 1, '#cf9a3f', 5)
      p.fill(222, 8, 9, 7, DARK, 1); p.ball(226, 20, 7, 7, WOOD); p.ball(226, 20, 3, 3, IRON); range(66, k => p.fill(219, 20 + k, 2, 1, ROPE, k % 3 ? 4 : 2))
    },
    lamps: [{ x: 172, y: 70, r: 120, color: [214, 232, 236] }, { x: 304, y: 112, r: 84, color: [255, 196, 112], flicker: true, always: true }, { x: 226, y: 150, r: 70, color: [255, 214, 150] }, { x: 62, y: 158, r: 74, power: .8 }],
    live(E) {
      const { t, c } = E, sway = Math.sin(t * 1.1) * 3
      // Daylight falls through the hole onto the pool, with specks of dust in it.
      E.put(9989, () => {
        if (E.S && E.S.night > .6) return
        c.save(); c.globalAlpha = .09 * (E.S ? 1 - E.S.night : 1); c.fillStyle = '#e8f6f2'
        for (const n of [0, 7]) { c.beginPath(); c.moveTo(146 + n, 30); c.lineTo(192 - n, 30); c.lineTo(214 - n * 2, 126); c.lineTo(140 + n * 2, 126); c.fill() }
        c.restore()
        range(9, k => { const q = (t * .05 + hash3(k, 1, 8)) % 1; E.rect(Math.round(146 + hash3(k, 2, 8) * 44 + q * 14 + Math.sin(t + k) * 3), Math.round(40 + q * 80), 1, 1, '#fff6dc88') })
      })
      // The sky and the sea out there go dark with the evening.
      if (E.S?.night > .05) E.put(-3, () => {
        c.save(); c.globalAlpha = E.S.night * .8; c.fillStyle = '#16264a'
        range(54, i => { const x = 142 + i, h = torn(i), y = Math.round(42 - h); if (!(x > 155 && x < 161 || x > 175 && x < 181)) c.fillRect(x, y, 1, Math.max(0, Math.round(h * 2))) })
        c.restore()
        range(7, k => E.rect(147 + Math.round(hash3(k, 3, 9) * 44), 28 + Math.round(hash3(k, 4, 9) * 14), 1, 1, E.S.night > .7 ? '#fff6dc' : '#fff6dc44'))
      })
      // Drops from the edge of the hole, and their rings.
      E.put(-1, () => range(2, k => { const q = (t * .45 + k * .53) % 1, x = 164 + k * 17, y = 108 + k * 5; if (q < .22) E.rect(x, Math.round(64 + (y - 64) * (q / .22) ** 2), 1, 3, '#dff4f6'); else if (q < .6) { const r = (q - .22) * 30; c.save(); c.globalAlpha = 1 - (q - .22) / .38; c.strokeStyle = '#dff4f6'; c.lineWidth = 1; c.beginPath(); c.ellipse(x, y, r, r * .36, 0, 0, 7); c.stroke(); c.restore() } }))
      // The hook on its rope, with one black glove.
      E.put(94, () => {
        for (let y = 26; y < 62; y += 2) E.rect(Math.round(232 + sway * ((y - 26) / 36) ** 1.5), y, 2, 2, y % 4 ? '#c3a875' : '#8d7650')
        const x = Math.round(232 + sway), h = '#59606b'
        E.rect(x - 2, 60, 6, 4, '#2b2126'); E.rect(x - 1, 61, 4, 2, h); E.rect(x, 64, 2, 6, h); E.rect(x - 6, 74, 8, 2, h); E.rect(x + 1, 69, 2, 6, h); E.rect(x - 7, 70, 2, 5, h)
        E.rect(x - 11, 71, 8, 9, '#17151a'); E.rect(x - 10, 72, 6, 7, '#3b3842'); for (const n of [0, 2, 4]) E.rect(x - 10 + n, 79, 1, 5, '#3b3842'); E.rect(x - 11, 71, 8, 2, '#6a6675')
      })
    },
  },
}
