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
    ],
    decor(p, { floor, W }) {
      const on = (x, y) => floor[y * W + x]
      // Her ribs come down the wall and run out over the floor.
      range(7, n => { const x = 30 + n * 46; range(64, k => { const y = 14 + k, u = x + Math.round(Math.sin(k / 64 * 1.5) * 5); p.fill(u, y, 7, 1, DARK, 3); p.fill(u, y, 1, 1, DARK, 5); p.fill(u + 6, y, 1, 1, DARK, 1) }) })
      // The broken planks: a ragged hole with the sky of the bay in it.
      range(54, i => { const x = 142 + i, h = 15 + hash3(i >> 2, 1, 5) * 8 - Math.abs(i - 27) * .35; range(Math.max(0, Math.round(h * 2)), j => { const y = Math.round(42 - h + j); p.fill(x, y, 1, 1, y > 45 ? '#3f86a0' : '#bfe0e4', y > 45 ? 3 + (hash3(x >> 2, y, 6) > .8 ? 1 : 0) : 4) }) })
      for (const x of [156, 176]) p.fill(x, 22, 5, 40, DARK, 2)
      // Sand along the seaward side, and what it brought.
for (let y = 92; y < 142; y++) for (let x = 60; x < 262; x++) {
        // A low drift under the hole: closed in the middle, thinning out in long tongues between the boards.
        const d = ((x - 158) / 88) ** 2 + ((y - 94) / 36) ** 2 + (hash3(x >> 4, y >> 2, 7) - .5) * .5 + (y % 8 === 7 ? -.14 : 0)
        if (on(x, y) && d < 1) p.set(x, y, K(SAND)[d > .86 ? 2 : (y + (x >> 3)) % 9 === 0 ? 4 : hash3(x, y, 9) < .07 ? 2 : 3])
      }
      // Drag marks: two pale grooves from the empty crate towards the hatch, where a row of crates stood.
      for (const dx of [0, 17]) range(70, k => { const y = 170 + k, x = Math.round(98 + dx + k * .62 + Math.sin(k / 9) * 1.2); if (on(x, y)) { p.fill(x, y, 3, 1, '#b79a76', 4); p.fill(x + 3, y, 1, 1, DARK, 1) } })
      range(3, n => { const x = 124 + n * 27, y = 146; range(20, i => { if (on(x + i, y)) { p.fill(x + i, y, 1, 1, '#a98c6a', 3); p.fill(x + i, y + 13, 1, 1, '#a98c6a', 3) } }); range(14, j => { p.fill(x, y + j, 1, 1, '#a98c6a', 3); p.fill(x + 20, y + j, 1, 1, '#a98c6a', 3) }) })
      board(p, 214, 40, 34, 18, OAK, { v: 3, step: 6, along: true }); range(4, k => p.fill(219 + k * 7, 46 + k % 2 * 3, 4, 2, CREAM, 4))
    },
    lamps: [{ x: 168, y: 60, r: 120, color: [214, 232, 236] }, { x: 226, y: 150, r: 96, color: [255, 196, 112], flicker: true }, { x: 100, y: 180, r: 80, power: .7 }],
    live(E) {
      // Specks of dust in the light from the hole.
      E.put(9990, () => range(9, k => { const q = (E.t * .05 + hash3(k, 1, 8)) % 1; E.rect(Math.round(140 + hash3(k, 2, 8) * 60 + q * 22 + Math.sin(E.t + k) * 3), Math.round(50 + q * 120), 1, 1, '#fff6dc88') }))
    },
  },
}
