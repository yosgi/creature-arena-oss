// The buildings of the ranch. Every one is painted here from straw, stone, plaster and boards, with
// what its people work with around the door. The origin is the middle of the doorstep.
import { K, WOOD, DARK, GREY, STONE, CREAM, RED, BLUE, GOLD, STRAW, LEAF, IRON, TAN, clamp, rock, hash3, bayer } from './pix.js'
import { gust } from './ranch_wind.js'

const FIELD = '#9c958a', PLASTER = '#efdfbf', INKY = '#41313a', GLASS = '#5d7f93', PANE = '#ffdc82'
export const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
const wave = (x, s) => Math.sin(x * .21 + s) * 1.2 + Math.sin(x * .083 + s * 2) * 1.6
export const tint = (p, x, y, w, h, k) => {
  for (let j = y; j < y + h; j++) for (let i = x; i < x + w; i++) {
    const n = (j + p.ay) * p.w + i + p.ax
    if (i + p.ax < 0 || i + p.ax >= p.w || n < 0 || n >= p.body.length || !p.body[n]) continue
    for (let c = 0; c < 3; c++) p.data[n * 4 + c] *= typeof k === 'function' ? k(i, j) : k
  }
}

// Field stones in uneven courses with dark joints. mask(x, y) may cut the wall into a shape.
export function stones(p, x0, y0, w, h, hex = FIELD, seed = 1, mask, size = 7) {
  const R = K(hex), M = K('#6f665f')
  let y = y0, row = 0
  while (y < y0 + h) {
    const tall = Math.min(size - 2 + Math.floor(h2(row, seed, 3) * 3), y0 + h - y)
    let x = x0 - Math.floor(h2(row, seed, 4) * 7), n = 0
    while (x < x0 + w) {
      const wide = size + Math.floor(h2(n, row + seed * 9, 5) * size), tone = 2.6 + h2(n, row, seed + 6) * 1.5, warm = h2(n, row, seed + 7) < .2
      for (let j = 0; j < tall; j++) for (let i = 0; i < wide; i++) {
        const a = x + i, b = y + j
        if (a < x0 || a >= x0 + w || mask && !mask(a, b)) continue
        const joint = j === tall - 1 || i === wide - 1 || (i === 0 || i === wide - 2) && (j === 0 || j === tall - 2)
        if (joint) { p.set(a, b, M[1]); continue }
        const l = tone + (j === 0 ? .9 : 0) + (i === 0 ? .5 : 0) - (j === tall - 2 ? .8 : 0) - (i > wide * .7 ? .5 : 0) + (h2(a, b, 8) - .5) * .7
        p.set(a, b, (warm ? K('#b39a78') : R)[clamp(Math.round(l), 1, 5)])
      }
      x += wide; n++
    }
    y += tall; row++
  }
}
export function plaster(p, x0, y0, w, h, hex = PLASTER, seed = 1, mask) {
  const R = K(hex)
  for (let y = y0; y < y0 + h; y++) for (let x = x0; x < x0 + w; x++) {
    if (mask && !mask(x, y)) continue
    const l = 4.1 - (x - x0) / w * 1.1 - (y - y0 < 5 ? 1.2 : 0) + Math.sin(x * .19 + y * .11 + seed) * .25 + (h2(x >> 2, y >> 1, seed) - .5) * .6 + (bayer(x & 1023, y & 1023) - .5) * .5
    p.set(x, y, R[clamp(Math.round(l), 1, 5)])
  }
}
export function boards(p, x0, y0, w, h, hex = DARK, { size = 7, seed = 1, across = false, mask } = {}) {
  const R = K(hex)
  for (let y = y0; y < y0 + h; y++) for (let x = x0; x < x0 + w; x++) {
    if (mask && !mask(x, y)) continue
    const a = across ? y - y0 : x - x0, b = across ? x : y, n = Math.floor(a / size), i = a - n * size
    const grain = h2(across ? b >> 3 : i + n * 9, across ? i + n * 9 : b >> 3, seed), knot = h2(n, (b >> 4), seed + 3) < .12 && Math.abs((b & 15) - 8) < 2 && Math.abs(i - size / 2) < 1.6
    const l = i === size - 1 ? 1 : 3 + (h2(n, seed, 2) - .5) * 1.4 + (i === 0 ? 1 : 0) - (grain < .22 ? 1 : 0) - (knot ? 1.5 : 0) - (x - x0) / w * .6
    p.set(x, y, R[clamp(Math.round(l), 0, 5)])
  }
}
// Straw laid in courses. edge(y) gives the left and right rim; the lower rim is ragged and thick.
export function thatch(p, y0, y1, edge, hex = STRAW, { seed = 1, course = 14, lean = 1, moss = 0, bow = 0 } = {}) {
  const R = K(hex, { dark: .1 }), G = K('#7f9a4a')
  for (let y = y0; y <= y1 + 9; y++) {
    const [a, b] = edge(Math.min(y, y1)), mid = (a + b) / 2
    for (let x = Math.round(a); x <= b; x++) {
      const u = (x - mid) / ((b - a) / 2 || 1), droop = bow * (1 - u * u), rim = y1 + droop + (h2(x, 1, seed) - .5) * 3 + wave(x, seed) * .5
      if (y > rim) continue
      const strand = h2(x + Math.round(u * lean * (y - y0) * .12), Math.floor((y + h2(x, 3, seed) * 9) / 8), seed), k = (((y - y0) + wave(x, seed) + 90) % course) / course
      let l = 3.5 - u * 1.15 + (strand - .5) * 1.7 + (k < .2 ? .7 : k > .84 ? -1.5 : 0) - (y - y0 < 3 ? -.6 : 0)
      const low = rim - y
      if (low < 6) l = low < 1.5 ? 1 : 2 + (strand - .5) * 1.6 + (low > 4 ? .6 : 0)
      const green = moss && h2(x >> 2, y >> 2, seed + 5) < moss * (.4 + (y - y0) / (y1 - y0)) && low > 5
      p.set(x, y, (green ? G : R)[clamp(Math.round(l + (bayer(x & 1023, y & 1023) - .5) * .5), 0, 5)])
    }
  }
}
// The rolled ridge with hazel spars in a zigzag.
export function ridge(p, x0, x1, y, hex = STRAW, h = 7) {
  const R = K(hex, { dark: .1 })
  for (let x = x0; x <= x1; x++) {
    const bend = Math.round(1.6 * Math.sin((x - x0) / (x1 - x0) * Math.PI))
    for (let j = 0; j < h; j++) p.set(x, y - bend + j, R[clamp(Math.round(5 - j / h * 3 - (x - x0) / (x1 - x0) + (h2(x, j, 3) - .5)), 1, 5)])
    if ((x - x0) % 9 < 7) { const z = (x - x0) % 18 < 9 ? (x - x0) % 9 : 8 - (x - x0) % 9; p.set(x, y - bend + 1 + Math.round(z * .6), K(DARK)[2]) }
  }
}
export function chimney(p, x, y0, y1, w = 13, hex = FIELD, seed = 3) {
  stones(p, x, y0, w, y1 - y0, hex, seed, null, 5)
  tint(p, x + w - 4, y0, 4, y1 - y0, .82)
  p.fill(x - 2, y0 - 3, w + 4, 4, hex, 4); p.fill(x - 2, y0, w + 4, 1, hex, 1); p.fill(x + 2, y0 - 7, w - 4, 5, '#b9603f', 3); p.fill(x + 2, y0 - 7, 2, 5, '#b9603f', 4); p.fill(x + 3, y0 - 7, w - 6, 1, '#3a2a2c', 1)
}
// Panes, frame, sill. The lit panes are drawn over it at night, see lit().
export function pane(p, x, y, w, h, { frame = WOOD, bars = 1, round = false, shutter } = {}) {
  const inside = (i, j) => !round || ((i + .5 - w / 2) / (w / 2)) ** 2 + ((j + .5 - h / 2) / (h / 2)) ** 2 <= 1
  const F = K(frame), G = K(GLASS)
  for (let j = -2; j < h + 2; j++) for (let i = -2; i < w + 2; i++) if (round ? ((i + .5 - w / 2) / (w / 2 + 2)) ** 2 + ((j + .5 - h / 2) / (h / 2 + 2)) ** 2 <= 1 : true) p.set(x + i, y + j, F[i < 0 || j < 0 ? 4 : 2])
  for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) if (inside(i, j)) p.set(x + i, y + j, G[clamp(Math.round(2 + (h - j) / h * 1.6 + ((i - j + 40) % 11 < 3 ? 1.2 : 0)), 0, 5)])
  for (let n = 1; n <= bars; n++) for (let j = 0; j < h; j++) { const i = Math.round(w * n / (bars + 1)); if (inside(i, j)) p.set(x + i, y + j, F[4]) }
  for (let i = 0; i < w; i++) if (inside(i, h >> 1)) p.set(x + i, y + (h >> 1), F[3])
  if (shutter) for (const [s, v] of [[x - 9, 3], [x + w + 3, 2]]) { boards(p, s, y - 1, 6, h + 2, shutter, { size: 3 }); p.fill(s, y + 1, 6, 1, shutter, v + 1); p.fill(s, y + h - 2, 6, 1, shutter, v - 1) }
}
export function flowerbox(p, x, y, w, colours) {
  p.plank(x, y, w, 5, WOOD, 3)
  for (let i = 0; i < w; i += 2) { const h = 2 + Math.floor(h2(x + i, 2, 6) * 4); p.fill(x + i, y - h, 2, h, LEAF, 2 + (i >> 1) % 3); if (h2(x + i, 7, 5) < .75) p.ball(x + i + 1, y - h - 1, 1.6, 1.6, colours[(i >> 1) % colours.length]) }
}
export function door(p, w, h, hex, { arch = 5, x = 0, knob = 1 } = {}) {
  const a = x - w / 2, round = (i, j) => { const u = Math.abs(i - x + .5) / (w / 2), k = -h + arch - j; return k <= 0 || u * u + (k / arch) ** 2 <= 1 }
  for (let j = -h - 3; j < 0; j++) for (let i = Math.floor(a - 3); i < a + w + 3; i++) { const u = Math.abs(i - x + .5) / (w / 2 + 3), k = -h + arch - j; if (k <= 0 || u * u + (k / (arch + 3)) ** 2 <= 1) p.set(i, j, K(DARK)[i < x ? 3 : 2]) }
  boards(p, Math.round(a), -h, w, h, hex, { size: 5, seed: 7, mask: round })
  for (const j of [-h + 6, -7]) { p.fill(a + 1, j, w - 3, 2, INKY, 3); p.fill(a + 1, j, 3, 1, IRON, 5) }
  p.ball(x + knob * (w / 2 - 4), -h / 2, 1.8, 1.8, GOLD)
  p.fill(a - 5, -2, w + 10, 4, '#b7ad9e', 4); p.fill(a - 5, 1, w + 10, 2, '#b7ad9e', 2)
}
// A bunch of something hanging from the eaves.
export function bunch(p, x, y, hex, h = 9) { p.line(x, y - 3, x, y, TAN, 2); for (let i = -2; i <= 2; i++) p.line(x, y, x + i * 1.3, y + h - Math.abs(i), hex, 3 + (i < 0 ? 1 : i > 0 ? -1 : 0), 2); p.fill(x - 1, y + 2, 3, 1, CREAM, 4) }
const pot = (p, x, y, hex, leaf = LEAF, seed = 1) => { p.post(x - 5, y - 8, 10, 8, hex, .05); p.fill(x - 6, y - 9, 12, 3, hex, 4); p.leaves([[x - 3, y - 13, 5], [x + 4, y - 13, 4.6], [x, y - 17, 5]], leaf, seed) }
const wheel = (p, x, y, r, hex = WOOD) => { for (let a = 0; a < 6.28; a += .05) { p.set(x + Math.cos(a) * r, y + Math.sin(a) * r, K(hex)[4]); p.set(x + Math.cos(a) * (r - 1), y + Math.sin(a) * (r - 1), K(hex)[2]) } for (let n = 0; n < 4; n++) { const a = n * Math.PI / 4 + .2; p.line(x - Math.cos(a) * (r - 1), y - Math.sin(a) * (r - 1), x + Math.cos(a) * (r - 1), y + Math.sin(a) * (r - 1), hex, 3) } p.ball(x, y, 2, 2, hex) }
const cheese = (p, x, y, r = 6, hex = GOLD) => { p.post(x - r, y - r * .8, r * 2, r * .8, hex, 0); p.ball(x, y - r * .8, r, r * .42, hex, { flat: .8 }) }
const straight = (x0, x1) => () => [x0, x1]

// Windows at night: warm panes and a glow on the wall. list = [x, y, w, h].
export function lit({ art, dark, t }, u, v, list) {
  if (dark < .12) return
  const a = Math.round(clamp(dark * 1.4, 0, 1) * 235).toString(16).padStart(2, '0')
  for (const [n, [x, y, w, h]] of list.entries()) {
    art.rect(u + x, v + y, w, h, PANE + a); art.rect(u + x, v + y + h - 3, w, 3, '#f0a648' + a)
    art.rect(u + x + (w >> 1), v + y, 1, h, '#7a4a34' + a); art.rect(u + x, v + y + (h >> 1), w, 1, '#7a4a34' + a)
    art.glow(u + x + w / 2, v + y + h / 2, 15 + Math.sin(t * 2 + n) * .8, '#ffcf7a55')
  }
}
// Smoke leans with the gust that is passing.
export function smoke({ art, t }, u, v, hue = '#f2ede6', n = 6) {
  const blow = gust(u, t)
  for (let i = 0; i < n; i++) {
    const k = (t * .16 + i / n) % 1, x = u + Math.sin(t * .9 + i * 2) * 3 * k + k * k * (16 + blow * 46), y = v - k * (44 - blow * 18)
    art.oval(x, y, 2.4 + k * 6, 2 + k * 4.4, hue + Math.round((1 - k) * 105).toString(16).padStart(2, '0'))
  }
}
const sway = (u, t, s = 0) => Math.sin(t * (2.2 + gust(u, t) * 3) + s) * (.6 + gust(u, t) * 3.2)

export default {
  // A'mu, his stove and his twelve bells.
  ranch_herder: {
    paint: [168, 152, 84, 138, p => {
      plaster(p, -52, -58, 104, 46, PLASTER, 2); stones(p, -54, -17, 108, 17, FIELD, 4)
      for (const x of [-53, -31, 27, 49]) p.post(x, -58, 5, 45, DARK, .3)
      p.plank(-53, -36, 27, 3, DARK, 3); p.plank(30, -36, 23, 3, DARK, 3); p.line(-48, -35, -32, -18, DARK, 3, 3); p.line(49, -35, 33, -18, DARK, 2, 3)
      chimney(p, 28, -118, -80, 15, FIELD, 5)
      p.edge()
      pane(p, -47, -52, 14, 13, { shutter: null }); pane(p, 34, -52, 14, 13)
      flowerbox(p, -50, -36, 20, ['#e4574a', '#fff2d8', '#e4574a']); flowerbox(p, 31, -36, 20, ['#f3a3b4', '#fff2d8'])
      door(p, 24, 36, '#a4462f', { arch: 7 })
      tint(p, -54, -58, 108, 8, .72)
      thatch(p, -106, -56, y => { const k = (y + 106) / 50; return [-38 - 26 * k ** .7, 38 + 26 * k ** .7] }, '#d9a94a', { seed: 4, bow: -3 })
      // The straw lifts like an eyebrow over the door and the loft window.
      thatch(p, -84, -52, y => { const k = clamp((y + 84) / 32, 0, 1); return [-8 - 18 * Math.sqrt(k), 8 + 18 * Math.sqrt(k)] }, '#e3b657', { seed: 9, bow: -13, course: 11 })
      ridge(p, -40, 40, -110, '#c98f38')
      p.edge()
      pane(p, -7, -71, 14, 9, { bars: 1 })
      // Bells on a string, crook and lantern.
      for (let i = 0; i < 6; i++) { const x = 17 + i * 5.4, y = -45 + Math.round(Math.sin(i / 5 * Math.PI) * 3); if (i < 3) { p.ball(x - 1, y + 5, 2.4, 2.6, GOLD); p.fill(x - 1, y + 8, 1, 1, DARK, 1) } }
      p.line(-21, 0, -18, -34, WOOD, 4, 2); p.line(-18, -34, -14, -38, WOOD, 4, 2); p.line(-14, -38, -11, -33, WOOD, 3, 2)
      p.fill(19, -30, 7, 9, IRON, 2); p.fill(20, -28, 5, 6, GOLD, 5); p.fill(21, -32, 3, 2, IRON, 3)
      // Firewood under the window, a wicker basket.
      for (let j = 0; j < 3; j++) for (let i = 0; i < 5 - (j > 1); i++) { p.ball(-49 + i * 6 + (j & 1) * 2, -3 - j * 5, 2.9, 2.7, TAN, { flat: .7 }); p.set(-49 + i * 6 + (j & 1) * 2, -3 - j * 5, K(TAN)[1]) }
      p.ball(41, -4, 8, 5, TAN, { noise: .7 }); p.ball(41, -8, 7, 3.4, '#fbf6ea', { noise: .5 }); p.fill(35, -6, 13, 1, DARK, 2)
      p.edge().shadow(3, 0, 62, 9)
    }],
    tall: [58, 104], plate: [42, 'red'],
    lamps: [[-40, -44, 46, '#ffd08a'], [41, -44, 46, '#ffd08a'], [22, -26, 40, '#ffdf9a']],
    live(E, u, v) { lit(E, u, v, [[-47, -52, 14, 13], [34, -52, 14, 13], [-7, -71, 14, 9]]); smoke(E, u + 36, v - 126) },
  },
  // Granny Mian: yarn of every colour drying under the eaves, wool spilling out of the loft.
  ranch_wool: {
    paint: [172, 156, 86, 142, p => {
      const roof = y => { const k = clamp((y + 116) / 58, 0, 1); return [-24 - 42 * k, 24 + 42 * k] }
      boards(p, -54, -60, 108, 48, '#96724f', { size: 8, seed: 5 }); stones(p, -56, -14, 112, 14, '#8f8c92', 6)
      for (const x of [-55, 50]) p.post(x, -60, 6, 47, DARK, .3)
      p.edge()
      pane(p, -45, -49, 13, 14, { frame: '#cdb795' }); pane(p, 32, -49, 13, 14, { frame: '#cdb795' })
      door(p, 28, 37, '#6d5a8c', { arch: 3 }); tint(p, -56, -60, 112, 9, .66)
      thatch(p, -116, -59, roof, '#b99a6a', { seed: 12, moss: .16, bow: 2, course: 16 })
      ridge(p, -26, 26, -120, '#9c7a4a'); p.edge()
      // The loft hatch with a beam and a pulley.
      p.poly([[-21, -66], [-21, -88], [0, -103], [21, -88], [21, -66]], DARK, x => x < 0 ? 3 : 2); p.poly([[-17, -66], [-17, -86], [0, -98], [17, -86], [17, -66]], '#4a3230', 1)
      for (const [x, y, r] of [[-9, -72, 8], [7, -72, 9], [-1, -78, 7], [13, -68, 6], [-14, -68, 5]]) p.ball(x, y, r, r * .8, '#f6efe0', { noise: .8, lo: 2 })
      p.plank(-23, -67, 46, 4, WOOD, 4); p.fill(-1, -104, 3, 9, WOOD, 2); p.ball(0, -94, 2.6, 2.6, IRON); p.line(0, -92, 0, -84, TAN, 4)
      p.edge()
      // Skeins on a pole, two baskets with balls of wool, a spinning wheel.
      p.plank(-52, -55, 32, 2, WOOD, 4); p.plank(20, -55, 32, 2, WOOD, 4)
      const dye = ['#c9473f', '#e8a43a', '#4f86b8', '#8a63a8', '#6f9a4a', '#d9799a']
      for (const [n, x] of [-50, -29, -23, 22, 28, 47].entries()) for (let i = 0; i < 4; i++) p.fill(x + i, -54, 1, 13 - (i % 3 ? 0 : 2), dye[n], i === 0 ? 4 : i === 3 ? 2 : 3)
      wheel(p, 33, -12, 11); p.line(33, -11, 27, 0, WOOD, 3, 2); p.line(33, -11, 44, 0, WOOD, 2, 2); p.plank(22, -3, 26, 3, WOOD, 4); p.ball(47, -6, 4, 4, '#f6efe0', { noise: .5 })
      for (const [x, w] of [[-43, 9], [-27, 7]]) { p.ball(x, -4, w, 5, TAN, { noise: .6 }); [dye[0], dye[2], dye[1]].forEach((c, i) => p.ball(x - w * .5 + i * w * .5, -9 - (i & 1) * 2, 3.4, 3.4, c)) ; p.fill(x - w, -6, w * 2, 1, DARK, 2) }
      p.edge().shadow(3, 0, 64, 9)
    }],
    tall: [58, 114], plate: [43, 'blue'],
    lamps: [[-38, -42, 44, '#ffd08a'], [38, -42, 44, '#ffd08a']],
    live(E, u, v) { lit(E, u, v, [[-45, -49, 13, 14], [32, -49, 13, 14]]); const s = sway(u, E.t); E.art.line(u, v - 84, u + s, v - 77, '#caa878', 1); E.art.oval(u + s, v - 75, 4, 3.4, '#f6efe0'); if (gust(u, E.t) > .55) for (let i = 0; i < 3; i++) { const k = (E.t * .5 + i / 3) % 1; E.art.oval(u + 16 + k * 60, v - 74 - Math.sin(k * 5 + i) * 7 + k * 20, 1.6, 1.3, '#fffaf0cc') } },
  },
  // Qinghe: moss on the roof, herbs under it, a round window with bottles, a pot that never cools.
  ranch_herbs: {
    paint: [168, 152, 84, 138, p => {
      const roof = y => { const k = clamp((y + 108) / 54, 0, 1); return [-9 - 52 * k ** .62, 9 + 52 * k ** .62] }
      plaster(p, -46, -56, 92, 46, '#e4dfc0', 5); stones(p, -48, -15, 96, 15, '#949a8c', 9)
      for (const x of [-47, 43]) p.post(x, -56, 5, 42, '#6f5a42', .3)
      chimney(p, -42, -104, -72, 12, '#949a8c', 8); p.edge()
      pane(p, 21, -47, 19, 19, { round: true, bars: 1, frame: '#6f5a42' }); pane(p, -39, -46, 14, 14, { frame: '#6f5a42' })
      ;['#7fb7a0', '#c98a3a', '#8a6aa8', '#d96a6a'].forEach((c, i) => { p.fill(23 + i * 4, -29, 3, 5, c, 3); p.fill(24 + i * 4, -31, 1, 2, c, 4) }); p.plank(19, -25, 23, 3, WOOD, 4)
      door(p, 23, 35, '#4f7d57', { arch: 10 }); tint(p, -48, -56, 96, 8, .7)
      thatch(p, -108, -55, roof, '#b3a35a', { seed: 21, moss: .75, bow: -4, course: 13 })
      for (const [x, y] of [[-30, -76], [-12, -92], [20, -84], [34, -68], [8, -70], [-44, -62]]) { p.leaves([[x, y, 4], [x + 5, y + 1, 3.4]], '#7ba650', x + 60); p.fill(x + 1, y - 5, 2, 2, '#fff4d0', 5); p.fill(x + 6, y - 4, 2, 2, '#f3a3b4', 4) }
      p.edge()
      // Bunches upside down along the eaves.
      ;[['#8a6aa8', -36], ['#7f9f4a', -29], ['#d9a94a', -22], ['#7f9f4a', 19], ['#c9708a', 26], ['#8a6aa8', 33], ['#7f9f4a', 40]].forEach(([c, x], n) => bunch(p, x, -50, c, 8 + n % 3))
      // A vine climbs from the left; pots and a mortar by the door.
      for (let y = 0; y > -54; y -= 3) p.fill(-50 + Math.round(Math.sin(y * .2) * 2), y, 2, 4, '#6f5a42', 3)
      p.leaves([[-50, -14, 6], [-47, -26, 6], [-52, -36, 5], [-46, -47, 7], [-38, -53, 6]], '#5f9a48', 31); for (const [x, y] of [[-51, -18], [-45, -30], [-50, -42], [-40, -55], [-46, -10]]) p.ball(x, y, 1.8, 1.8, '#b79cf0')
      pot(p, -30, 0, '#b9603f', '#6aa24c', 3); pot(p, -17, 1, '#8f7f9f', '#8fb85a', 6); pot(p, 34, 0, '#b9603f', '#4f8f5a', 9)
      p.post(19, -10, 10, 7, GREY, .3); p.fill(18, -11, 12, 2, GREY, 5); p.fill(21, -4, 6, 4, GREY, 3); p.line(25, -11, 30, -19, WOOD, 4, 2)
      p.edge().shadow(3, 0, 56, 9)
    }],
    tall: [54, 104], plate: [41, 'green'],
    lamps: [[-32, -40, 42, '#ffd08a'], [30, -38, 48, '#ffe0a0']],
    live(E, u, v) { lit(E, u, v, [[-39, -46, 14, 14], [23, -44, 15, 13]]); smoke(E, u - 36, v - 113, '#dfeed2', 5) },
  },
  // Old Du: a low stone cottage under a red-brown roof with a second small door beside the large one.
  ranch_dog: {
    paint: [172, 140, 86, 126, p => {
      const gable = (x, y) => y > -46 || Math.abs(x) < 54 - (-46 - y) * 1.12
      chimney(p, 26, -108, -56, 13, '#a89a88', 11); p.edge()
      stones(p, -54, -92, 108, 92, '#a89a88', 14, gable, 8); p.edge()
      pane(p, -42, -41, 15, 13, { shutter: '#4f7a8c' }); pane(p, 29, -41, 15, 13, { shutter: '#4f7a8c' }); pane(p, -6, -76, 12, 12, { round: true })
      door(p, 24, 35, '#8a5a3a', { arch: 4 })
      // Shingles on both sides of the gable, thick at the rim.
      const R = K('#a8553a')
      for (let y = -112; y <= -38; y++) for (let x = -66; x <= 66; x++) {
        const d = Math.abs(x) - (y + 108) * .9, e = d + (h2(Math.floor((y + 200) / 6), x < 0 ? 1 : 2, 4) - .5) * 2
        if (e > 0 || e < -21) continue
        const row = Math.floor((y + 200 + Math.abs(x) * .4) / 6), at = (y + 200 + Math.abs(x) * .4) % 6, col = Math.floor((Math.abs(x) + (row & 1) * 4) / 8), rim = e < -17
        p.set(x, y, (rim ? K(DARK) : R)[clamp(Math.round((x < 0 ? 3.8 : 2.5) + (h2(col, row, x < 0 ? 5 : 6) - .5) * 1.7 - (at > 4.6 ? 1.4 : 0) - ((Math.abs(x) + (row & 1) * 4) % 8 < 1 ? .9 : 0) - (rim ? .6 : 0)), 0, 5)])
      }
      p.edge()
      // Medals on a ribbon, a bone for a sign, leads on a hook, the small door and a full bowl.
      p.line(-19, -57, 19, -57, RED, 3, 2); [[-15, GOLD], [-5, '#c9ced6'], [5, '#c98a4a'], [15, GOLD]].forEach(([x, c]) => { p.fill(x - 1, -56, 3, 4, BLUE, 3); p.ball(x, -50, 2.7, 2.7, c) })
      p.fill(21, -16, 12, 16, DARK, 2); p.fill(22, -14, 10, 14, '#3a2a2c', 1); for (let i = 0; i < 5; i++) p.fill(22 + i * 2, -14, 1, 5, '#c9884a', 3 + i % 2)
      p.ball(43, -2, 6, 3, BLUE); p.ball(43, -4, 5, 2, '#b98a58', { noise: .8 })
      p.line(-20, -32, -20, -14, RED, 3, 2); p.line(-17, -32, -18, -18, TAN, 3, 2); p.ball(-19, -33, 2, 2, IRON)
      p.fill(-46, -9, 24, 9, WOOD, 2); p.plank(-47, -11, 26, 3, WOOD, 4); p.ball(-34, -13, 5, 3, '#c9884a')
      p.leaves([[-53, -4, 6], [-48, -2, 5], [52, -4, 6]], LEAF, 8); for (const x of [-55, -50, 51, 54]) p.ball(x, -8, 1.7, 1.7, GOLD)
      p.edge().shadow(3, 0, 62, 9)
    }],
    tall: [58, 104], plate: [40, 'red'],
    lamps: [[-34, -34, 44, '#ffd08a'], [36, -34, 44, '#ffd08a'], [0, -70, 26, '#ffd08a']],
    live(E, u, v) { lit(E, u, v, [[-42, -41, 15, 13], [29, -41, 15, 13], [-4, -75, 8, 10]]); smoke(E, u + 33, v - 116) },
  },
  // Aunt Tuan: thick stone walls and a roof of turf that goes on into the hill behind it.
  ranch_cheese: {
    paint: [184, 150, 92, 136, p => {
      const roof = y => { const k = clamp((y + 102) / 46, 0, 1); return [-46 - 22 * Math.sqrt(k), 46 + 22 * Math.sqrt(k)] }
      stones(p, -56, -58, 112, 58, '#b8ab98', 19, null, 9)
      chimney(p, -36, -120, -84, 14, '#b8ab98', 12); p.edge()
      pane(p, -46, -43, 17, 15, { frame: CREAM, bars: 2 }); pane(p, 29, -43, 17, 15, { frame: CREAM, bars: 2 })
      door(p, 26, 36, '#4a86a8', { arch: 8 }); tint(p, -56, -58, 112, 9, .68)
      const G = K('#7fae4c'), S = K('#7a5a40')
      for (let y = -104; y <= -50; y++) { const [a, b] = roof(y); for (let x = Math.round(a); x <= b; x++) {
        const rim = -54 + wave(x, 3) + (h2(x, 2, 8) - .5) * 4, top = -102 + wave(x, 7) * 1.2; if (y > rim || y < top) continue
        const u = x / 66, blade = h2(x, Math.floor((y + h2(x, 5, 2) * 6) / 5), 7), low = rim - y
        if (low < 5) { p.set(x, y, S[clamp(Math.round(2.4 + (blade - .5) * 2), 0, 5)]); continue }
        p.set(x, y, G[clamp(Math.round(3.3 - u * .9 + (blade - .5) * 2.1 + Math.sin(x * .09 + y * .13) * .5 - (low < 8 ? 1 : 0)), 0, 5)])
      } }
      for (let i = 0; i < 26; i++) { const x = Math.round((h2(i, 1, 9) - .5) * 108), y = -96 + Math.round(h2(i, 2, 9) * 36), c = ['#fff8e0', '#ffd95a', '#f3a3b4', '#fff8e0'][i % 4]; p.fill(x, y + 2, 1, 3, LEAF, 2); p.fill(x - 1, y, 3, 2, c, 4); p.set(x, y, K(GOLD)[4]) }
      p.plank(-68, -52, 136, 4, DARK, 3); p.edge()
      // Beam ends, a wheel of cheese as a sign, a shelf of cheeses, cans and a butter tub.
      for (let x = -62; x <= 62; x += 15) p.fill(x, -48, 4, 4, DARK, 3)
      p.line(20, -47, 20, -41, IRON, 3); p.ball(20, -36, 6, 6, GOLD, { flat: .4 }); p.ball(18, -37, 1.4, 1.4, '#c98a2c'); p.ball(22, -34, 1.6, 1.6, '#c98a2c'); p.poly([[20, -36], [27, -40], [27, -34]], '#b8ab98', 3)
      p.plank(-52, -20, 32, 3, WOOD, 4); p.plank(-52, -2, 32, 3, WOOD, 4); p.fill(-52, -20, 2, 20, WOOD, 3); p.fill(-22, -20, 2, 20, WOOD, 2)
      cheese(p, -43, -20, 6); cheese(p, -30, -20, 6, '#f1dfae'); cheese(p, -43, -2, 7, '#e3a63a'); cheese(p, -29, -2, 6); cheese(p, -29, -7, 5, '#f1dfae')
      for (const [x, s] of [[27, 1], [40, 1.15]]) { p.post(x - 5 * s, -12 * s, 10 * s, 12 * s, '#aeb6c0', 0); p.fill(x - 3 * s, -16 * s, 6 * s, 4 * s, '#aeb6c0', 3); p.ball(x, -17 * s, 4 * s, 1.6, '#aeb6c0'); p.fill(x - 5 * s, -9 * s, 10 * s, 1, '#aeb6c0', 1) }
      p.edge().shadow(3, 0, 64, 9)
    }],
    tall: [62, 100], plate: [42, 'blue'],
    lamps: [[-37, -36, 48, '#ffd08a'], [37, -36, 48, '#ffd08a']],
    live(E, u, v) { lit(E, u, v, [[-46, -43, 17, 15], [29, -43, 17, 15]]); smoke(E, u - 29, v - 129) },
  },
  // The Wind gym: the largest barn for miles. Its mills and chimes move in live().
  gym_wind: {
    paint: [260, 214, 130, 198, p => {
      const roof = y => { const k = y + 168; return k < 34 ? [-30 - k * 1.15, 30 + k * 1.15] : [-69 - (k - 34) * .55, 69 + (k - 34) * .55] }
      boards(p, -92, -86, 184, 76, '#a8553a', { size: 8, seed: 3 }); stones(p, -96, -17, 192, 17, FIELD, 22)
      for (const x of [-94, -62, 55, 88]) { p.post(x, -86, 7, 74, '#7a3f30', .25) }
      p.edge()
      // Lean-to wings with their own straw.
      for (const s of [-1, 1]) for (let y = -58; y <= -38; y++) { const k = (y + 58) / 20; for (let i = 0; i <= 30 + k * 8; i++) { const x = s * (92 + i) - (s < 0 ? 0 : 0); if (i > 8 + k * 30) continue; p.set(x, y, K(STRAW, { dark: .1 })[clamp(Math.round((s < 0 ? 3.8 : 2.6) + (h2(x, y >> 2, 5) - .5) * 1.8 - (y > -42 ? 1.5 : 0)), 0, 5)]) } }
      for (const s of [-1, 1]) { boards(p, s < 0 ? -118 : 92, -38, 26, 38, '#8a4a38', { size: 6, seed: 8 }); p.ball(s * 105, -8, 10, 8, STRAW, { noise: .8 }); for (let a = 0; a < 16; a += .15) p.set(s * 105 + Math.cos(a) * a * .55, -8 + Math.sin(a) * a * .46, K(STRAW)[1]) }
      p.edge()
      for (const x of [-81, -50, 36, 67]) pane(p, x, -56, 14, 18, { frame: CREAM, bars: 1 })
      // Doors as high as a hay wagon, with white crosses.
      p.fill(-29, -58, 58, 58, '#5c2f28', 1); boards(p, -26, -55, 52, 55, '#8f4632', { size: 6, seed: 4 })
      for (const x of [-26, 1]) { for (const [a, b, w, h] of [[x, -55, 25, 3], [x, -4, 25, 3], [x, -55, 3, 54], [x + 22, -55, 3, 54]]) p.fill(a, b, w, h, CREAM, 4); p.line(x + 2, -52, x + 22, -4, CREAM, 4, 2); p.line(x + 22, -52, x + 2, -4, CREAM, 3, 2) }
      p.fill(-3, -30, 2, 6, IRON, 4); p.fill(2, -30, 2, 6, IRON, 4)
      tint(p, -92, -86, 184, 10, .66)
      thatch(p, -168, -84, roof, '#dcb052', { seed: 33, bow: 1, course: 17 })
      ridge(p, -33, 33, -173, '#c08a36', 9); p.edge()
      // The loft in the gable, open, with hay and the great wheel for the wind rudder.
      p.poly([[-34, -92], [-34, -122], [0, -146], [34, -122], [34, -92]], DARK, x => x < 0 ? 4 : 2); p.poly([[-29, -92], [-29, -119], [0, -139], [29, -119], [29, -92]], '#4a3230', 1)
      for (const [x, y, r] of [[-17, -96, 11], [2, -98, 13], [19, -96, 10], [-6, -105, 8]]) p.ball(x, y, r, r * .8, STRAW, { noise: 1.1, lo: 2 })
      p.plank(-37, -93, 74, 5, WOOD, 4); p.edge()
      // Sockets of the two roof mills and a long rail for the chimes.
      for (const x of [-62, 62]) { p.post(x - 3, -152, 7, 34, '#c9b48e', .1); p.fill(x - 5, -154, 11, 4, '#c9b48e', 4) }
      p.post(-2, -196, 4, 24, '#c9b48e', .05); p.plank(-88, -80, 176, 3, WOOD, 4)
      p.edge().shadow(4, 1, 116, 12)
    }],
    tall: [104, 176], plate: [66, 'blue'],
    lamps: [[-72, -46, 50, '#ffd08a'], [72, -46, 50, '#ffd08a'], [0, -112, 56, '#ffd9a0'], [-29, -46, 30, '#ffd08a'], [29, -46, 30, '#ffd08a']],
    live(E, u, v, o) {
      const { t, art } = E, blow = gust(u, t)
      lit(E, u, v, [[-81, -56, 14, 18], [-50, -56, 14, 18], [36, -56, 14, 18], [67, -56, 14, 18]])
      const dt = o.at === undefined ? 0 : clamp(t - o.at, 0, .1); o.at = t; o.turn = (o.turn || 0) + dt * (.9 + blow * 3.4)
      sails(art, u - 62, v - 154, 34, o.turn, '#e8604a'); sails(art, u + 62, v - 154, 34, -o.turn * .9 + .6, '#4f8fc0')
      // The rooster on top always looks into the wind.
      const s = Math.sin(t * 1.3) * (1.4 - blow); art.line(u - 14, v - 197 - s, u + 13, v - 197 + s, '#5b4a44', 2); art.rect(u - 17, v - 200 - s, 5, 5, '#5b4a44'); art.rect(u - 3, v - 207, 8, 8, '#d9a23a'); art.rect(u + 4, v - 211, 5, 6, '#d9a23a'); art.rect(u + 5, v - 213, 3, 2, '#d2483f'); art.rect(u + 9, v - 209, 2, 2, '#e8743c'); art.rect(u - 7, v - 211, 4, 8, '#b9742c')
      for (let i = 0; i < 9; i++) { if (i === 4) continue; const x = u - 80 + i * 20, a = Math.sin(t * (2 + blow * 5) + i * 1.1) * (.12 + blow * .5), p = x + Math.sin(a) * 9, q = v - 78 + Math.cos(a) * 9, c = ['#6fc3cf', '#f2b45c', '#e58aa8', '#9ccf7a'][i % 4]; art.line(x, v - 78, p, q, '#f4ead2', 1); art.oval(p, q, 3.6, 3, c); art.rect(p - 2, q - 2, 2, 1, '#ffffff'); art.line(p, q + 2, p + Math.sin(a * 1.9) * 8, q + 9, '#f4ead2', 1); art.rect(p + Math.sin(a * 1.9) * 8 - 1, q + 8, 3, 5, ['#e8604a', '#fff1c4'][i % 2]) }
    },
  },
}
// Four canvas sails on a cross, as on the roof mills and in the yard.
export function sails(art, x, y, r, a, colour) {
  for (let n = 0; n < 4; n++) {
    const b = a + n * Math.PI / 2, ca = Math.cos(b), sa = Math.sin(b)
    for (let i = 6; i < r; i += 3) art.line(x + ca * i, y + sa * i, x + ca * i - sa * r * .26, y + sa * i + ca * r * .26, n % 2 ? '#fff1d0' : colour, 3)
    for (let i = 9; i < r; i += 8) art.line(x + ca * i, y + sa * i, x + ca * i - sa * r * .28, y + sa * i + ca * r * .28, '#5b4038', 1)
    art.line(x, y, x + ca * r, y + sa * r, '#5b4038', 2)
  }
  art.oval(x, y, 3.4, 3.4, '#5b4038'); art.oval(x - .6, y - .6, 2, 2, '#e0a83a')
}
