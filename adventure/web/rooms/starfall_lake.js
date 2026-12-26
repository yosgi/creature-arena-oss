// The reed hut at Starfall Lake, where Auntie Sedge weaves. Plan, furniture and texts:
// server/world/rooms/starfall_lake.py; she herself: server/stories/lake_hut.py.
import { K, clamp, hash3 } from '../maps/pix.js'
import { WOOD, CREAM } from './pieces.js'
import { fire, steam } from './alive.js'

const range = (n, f) => { for (let i = 0; i < n; i++) f(i) }
const REED = '#d2b36a', GREEN = '#9fae62', SILVER = '#a9a59b', PLUM = '#8a5a78', CLAY = '#b9785a', GLASS = '#8fc3c9'

// A sheaf that stands on its cut end, tied twice.
function sheaf(p, x, y, h, w, hex, seed) {
  range(w, i => { const u = i / (w - 1) - .5, top = h - Math.abs(u) * 9 - hash3(i, seed, 1) * 7; range(Math.round(top), j => { const flare = Math.abs(j / h - .45) * 1.5 + .62; p.set(x + u * w * flare, y - j, K(hex)[clamp(Math.round(3.6 - u * 2 + (hash3(i, j >> 4, seed) - .5) * 1.6), 1, 5)]) }) })
  for (const k of [.3, .62]) p.fill(x - w * .42, y - h * k, w * .84, 2, PLUM, 3)
}
function sheaves(p) {
  sheaf(p, -7, -25, 74, 15, GREEN, 3); sheaf(p, 6, -23, 82, 16, REED, 4); p.edge()
  sheaf(p, -4, -10, 66, 17, REED, 5); sheaf(p, 8, -4, 50, 15, GREEN, 6); sheaf(p, -7, 0, 42, 15, REED, 7); p.edge(.7).shadow(2, 0, 20, 5)
}
// The loom: two posts and a beam; the mat hangs down from it, finished below, with loose stems at the upper end.
function loom(p) {
  for (const x of [-34, 30]) p.post(x, -54, 4, 54, WOOD, .2)
  p.plank(-38, -56, 76, 5, WOOD, 4); p.plank(-32, -8, 64, 4, WOOD, 3)
  range(58, i => { const x = -29 + i, loose = 8 + hash3(i >> 1, 2, 8) * 10; range(42, j => {
    const y = -51 + j
    if (j < loose) { if (i % 3 === 0) p.set(x, y, K(REED)[3]); return }
    const band = (j - 6) / 8 | 0, over = ((i >> 2) + (j >> 1)) % 2
    p.set(x, y, K(band % 3 === 1 ? GREEN : REED)[clamp((over ? 4 : 3) - (j % 2 && !over ? 1 : 0) - (i > 53 ? 1 : 0), 1, 5)])
  }) })
  p.edge().shadow(0, 0, 38, 4)
}
// The bed of a small boy: a mat on a low frame, a round pillow, a net for stars against the end.
function cot(p) {
  p.plank(-22, -9, 44, 8, WOOD, 3); range(44, i => range(17, j => p.set(-22 + i, -26 + j, K(REED)[((i >> 2) + (j >> 1)) % 2 ? 4 : 3])))
  range(26, i => range(15, j => p.set(-5 + i, -25 + j, K('#5f7fb0')[i < 2 ? 5 : j > 12 ? 2 : 3]))); for (const [x, y] of [[2, -21], [10, -16], [16, -22], [5, -14]]) { p.set(x, y, K('#ffe9a8')[5]); p.set(x + 1, y, K('#ffe9a8')[4]) }
  p.ball(-14, -18, 6, 4.6, CREAM); for (const x of [-23, 20]) p.post(x, -13, 3, 13, WOOD)
  p.line(24, -1, 19, -44, WOOD, 4, 2); p.ball(18, -48, 6, 6, SILVER); range(3, n => p.fill(14, -51 + n * 3, 9, 1, CREAM, 4)); p.edge().shadow(0, 0, 25, 4)
}
function low(p) {
  p.plank(-13, -13, 26, 7, WOOD, 4); p.fill(-13, -6, 26, 2, WOOD, 1); for (const x of [-11, 8]) p.fill(x, -5, 3, 5, WOOD, 2)
  p.ball(-6, -14, 5, 3, '#7f9fae'); p.ball(-6, -15.4, 3.6, 1.4, '#f3e2b8', { flat: .8, lo: 4 }); p.ball(6, -14, 5, 3, '#7f9fae'); p.ball(6, -17, 5, 1.8, WOOD, { flat: .7 }); p.fill(4, -19, 5, 2, CREAM, 5); p.edge().shadow(0, 0, 15, 3)
}

// Old bottles from the lake hang from the roof, each with a glow-worm; [x, y, colour].
const GLOW = [[78, 84, '#ffd58a'], [146, 78, '#bfe6a0'], [214, 92, '#ffd58a']]
export const ROOMS = {
  'room.reed_hut': {
    wall: { mat: 'planks', hex: REED, step: 5, high: 62, low: { mat: 'planks', hex: '#b08f52', h: 16, step: 5 }, rail: '#8a6a4a', beam: '#6f5640', posts: [70, 192] },
    floor: { mat(x, y) { const a = x >> 2, b = y >> 1; return y % 24 === 0 ? 2 : (a + b) % 2 ? 4 : 3 - (hash3(a, b, 5) < .16 ? 1 : 0) }, hex: '#cdb377' }, cap: '#a98f58', sill: SILVER,
    windows: [{ x: 168, y: 22, w: 26, h: 24, view: 'wood', bars: [1, 1], frame: SILVER, cloth: PLUM, reach: 60 }],
    things: [
      { kind: loom, x: 108, y: 94, of: 0, o: { size: [90, 72, 45, 62], key: 'hut-loom' } },
      { kind: 'stove', x: 60, y: 94, of: 1, o: { pipe: 82, hex: CLAY, kettle: '#4f5a62' } },
      { kind: cot, x: 216, y: 142, of: 2, o: { size: [66, 70, 32, 60], key: 'hut-cot' } },
      { kind: sheaves, x: 36, y: 166, of: 3, o: { size: [54, 122, 26, 112], key: 'hut-reed' } },
      { kind: low, x: 84, y: 166, of: 4, o: { size: [38, 34, 19, 26], key: 'hut-low' } },
      { kind: 'rug', x: 138, y: 156, flat: true, o: { w: 62, h: 30, hex: PLUM, trim: '#eadfb4', round: true } },
      { kind: 'basket', x: 160, y: 98, o: { hex: '#c9964f' } },
    ],
    decor(p) {
      // Bands of plaited reed round the wall, sheaves hung up to dry, and the row of ducks below the window.
      for (const y of [20, 47]) range(216, n => p.set(24 + n, y + (n >> 2) % 2, K('#8a6a4a')[n % 4 === 3 ? 1 : 4]))
      range(6, n => { const x = [30, 86, 104, 122, 140, 222][n], long = 17 + hash3(n, 4, 9) * 9; range(9, i => p.line(x + i * .7, 14, x + (i - 4) * 1.5 + 2, 14 + long - Math.abs(i - 4) * 1.4, n % 2 ? GREEN : REED, 2 + i % 3)); p.fill(x, 16, 7, 2, PLUM, 4) })
      range(7, n => { const x = 164 + n * 5; p.ball(x, 51, 2.4, 1.7, n % 2 ? GREEN : REED); p.set(x + 2, 49, K(REED)[4]); p.set(x + 3, 49, K('#c9763f')[4]) })
      p.plank(160, 53, 42, 2, SILVER, 4)
      // Cut ends and stems on the floor below the loom.
      range(22, n => { const x = 96 + hash3(n, 1, 7) * 74, y = 100 + hash3(n, 2, 7) * 22; p.line(x, y, x + 3 + hash3(n, 3, 7) * 5, y - 2 + hash3(n, 4, 7) * 4, n % 3 ? REED : GREEN, 5) })
    },
    lamps: [{ x: 110, y: 120, r: 122, color: [255, 206, 130], always: .4 }, { x: 60, y: 96, r: 92, color: [255, 168, 88], always: .5, flicker: true }, { x: 214, y: 118, r: 70, color: [255, 220, 150] }, ...GLOW.map(([x, y]) => ({ x, y: y - 28, r: 34, color: [255, 224, 150], always: .3 }))],
    live(E) {
      fire(E, 60, 80, 9, 7, 94.2); steam(E, 56, 56, { y: 95 })
      // The first hangs over the loom, in front of it. Below the others one can stand: they stay behind heads.
      GLOW.forEach(([x, y, hue], n) => E.put(n ? 64 + n : 260, () => {
        // They swing when somebody has touched the sheaves.
        const age = E.since(3), u = x + Math.sin(E.t * .9 + n * 2) * 1.5 + (age < 3 ? Math.sin(age * 7) * 3 * (1 - age / 3) : 0), v = y - 34
        E.rect(Math.round((x + u) / 2), v - 26, 1, 20, '#6f5640'); E.rect(Math.round(u) - 1, v - 6, 3, 4, '#6f5640')
        const a = Math.round(u)
        E.rect(a - 5, v - 1, 11, 13, '#33505a'); E.rect(a - 4, v, 9, 11, GLASS); E.rect(a - 4, v + 5, 9, 6, hue); E.rect(a - 3, v, 2, 9, '#ffffffb0'); E.rect(a - 3, v - 5, 7, 4, '#a5683c')
        E.art.glow(u, v + 6, 20 + Math.sin(E.t * 2 + n * 2) * 3, hue + 'aa'); E.art.oval(u + Math.sin(E.t * 1.3 + n) * 1.5, v + 7 + Math.cos(E.t * 1.7 + n) * 2, 1.7, 1.6, '#fffbe0')
      }))
    },
  },
}
