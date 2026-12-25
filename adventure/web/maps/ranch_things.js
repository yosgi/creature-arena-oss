// What stands about on the ranch: walls, fences, tools and trees. Shapes only; what moves is in
// ranch_life.js. Pieces of walls are exactly one cell wide, so that a row shows no seams.
import { K, WOOD, DARK, GREY, STONE, CREAM, RED, BLUE, GOLD, STRAW, LEAF, IRON, TAN, BLEACH, clamp, rock, apples, hash3, bayer, this_set } from './pix.js'
import { h2, stones, boards, thatch, ridge, tint, bunch } from './ranch_houses.js'

const FIELD = '#a39c90', LAND = '#93bc61', TIN = '#aeb6c0', WOOL = '#f8f2e4'
// Stones of a dry wall that fit together across cells: cut by the same rows on every piece.
function wallFace(p, x0, x1, top, seed, moss) {
  const R = K(FIELD), courses = [5, 5, 5, 4]
  let y = top
  for (const [row, h] of courses.entries()) {
    const cuts = [x0]
    for (let x = x0 + (row & 1 ? 5 : 0); x < x1; x += 6 + Math.floor(h2(x, row, seed) * 5)) if (x > cuts.at(-1) + 3 && x < x1 - 3) cuts.push(x)
    cuts.push(x1 + 1)
    for (let c = 0; c + 1 < cuts.length; c++) {
      const tone = 2.4 + h2(c, row, seed + 2) * 1.6, warm = h2(c, row, seed + 4) < .25
      for (let j = 0; j < h; j++) for (let x = cuts[c]; x < cuts[c + 1]; x++) {
        const joint = j === h - 1 || x === cuts[c + 1] - 1
        p.set(x, y + j, joint ? K('#5f5752')[1] : (warm ? K('#b59c7c') : R)[clamp(Math.round(tone + (j ? 0 : 1) - (j === h - 2 ? .7 : 0)), 1, 5)])
      }
    }
    y += h
  }
  // Cope stones on edge, with moss.
  for (let x = x0; x <= x1; x++) { const n = Math.floor((x + 48) / 5), up = Math.floor(h2(n, seed, 7) * 3); for (let j = -3 - up; j < 1; j++) p.set(x, top + j, (h2(n, seed, 9) < moss ? K('#86a64f') : R)[(x + 48) % 5 === 4 ? 1 : j === -3 - up ? 5 : 4 - ((x + 48) % 5 > 2 ? 1 : 0)]) }
}
const tuft = (p, x, y, n = 3, hex = LEAF) => { for (let k = -n; k <= n; k++) p.line(x + k * 1.5, y + 1, x + k * 2.4, y - 5 + Math.abs(k), hex, 3 + (k & 1)) }
const wattleFace = (p, x0, x1, top) => {
  for (let x = x0; x <= x1; x++) for (let y = top; y < 0; y++) {
    const n = Math.floor((y - top) / 3), over = Math.sin((x + 12) / 12 * Math.PI + n * Math.PI) , k = (y - top) % 3
    p.set(x, y, K('#a97c50')[clamp(Math.round(3 + over * 1.3 - (k === 2 ? 1.6 : k === 0 ? -.6 : 0)), 0, 5)])
  }
}
const can = (p, x, y, s = 1) => { p.post(x - 6 * s, y - 14 * s, Math.round(12 * s), Math.round(14 * s), TIN, 0); p.ball(x, y - 14 * s, 6 * s, 3 * s, TIN); p.post(x - 3 * s, y - 20 * s, Math.round(6 * s), Math.round(6 * s), TIN, 0); p.ball(x, y - 20 * s, 4.6 * s, 2, TIN); p.fill(x - 6 * s, y - 9 * s, 12 * s, 1, TIN, 1); p.line(x - 7 * s, y - 14 * s, x - 5 * s, y - 18 * s, TIN, 2) }
const wool = (p, blobs, noise = .55) => blobs.forEach(([x, y, r, s = .8]) => p.ball(x, y, r, r * s, WOOL, { noise, lo: 2 }))
const wheel = (p, x, y, r) => { p.ball(x, y, r, r, DARK, { flat: .6 }); p.ball(x, y, r - 2.5, r - 2.5, '#5c4a40', { flat: 1, lo: 1 }); for (let n = 0; n < 4; n++) { const a = n * Math.PI / 4 + .2; p.line(x - Math.cos(a) * (r - 2), y - Math.sin(a) * (r - 2), x + Math.cos(a) * (r - 2), y + Math.sin(a) * (r - 2), WOOD, 4) } p.ball(x, y, 2.2, 2.2, IRON) }
const heap = (p, x0, x1, h, seed, d = 0) => { for (let x = x0; x <= x1; x++) { const u = (x - (x0 + x1) / 2) / ((x1 - x0) / 2), top = -h * Math.sqrt(Math.max(0, 1 - u * u)) - (h2(x, 1, seed) - .5) * 3; for (let y = Math.round(top); y <= 0; y++) this_set(p, x, y + d, K(STRAW), 3.8 - u * 1.2 + (y + h) / h * -.8 + (h2((x + (y >> 1)) >> 1, y >> 2, seed) - .5) * 2) } }

const props = {
  // Variants 0-2 along the wall, 3 the western and 4 the eastern end, 5 the northern end, 6 going
  // south.
  stonewall: [24, 44, 12, 40, (p, v) => {
    if (v < 5) {
      const a = v === 3 ? -10 : -12, b = v === 4 ? 9 : 11
      wallFace(p, a, b, -18, v + 3, .35)
      if (v === 1) tuft(p, 5, 0); if (v === 2) { tuft(p, -6, 0, 2); p.ball(-6, -7, 1.6, 1.6, '#fff2d8') }
      if (v === 3 || v === 4) { p.edge(); return p.shadow(0, 1, 11, 3) }
      for (let x = -12; x < 12; x++) p.set(x, 1, K('#4f4a4a')[0])
      return
    }
    const R = K(FIELD)
    // Seen from above: copes of different length laid across, the shady side to the east.
    for (let y = v === 5 ? -28 : -42; y < -18; y++) { const m = y + 96, n = Math.floor(m / 4), gap = m % 4 === 3, split = Math.round((h2(n, 1, 4) - .5) * 5), ragged = h2(n, 2, 4) < .4 ? 1 : 0; for (let x = -6 + ragged; x <= 5; x++) { const l = 4.2 - (x + 6) * .17 - (gap ? 1.9 : m % 4 === 0 ? -.5 : 0) - (x === split ? 1.6 : 0) + (h2(n, x < split ? 0 : 1, 5) - .5) * 1.6; p.set(x, y, (h2(n, x < split ? 2 : 3, 9) < .2 ? K('#86a64f') : h2(n, x < split ? 2 : 3, 8) < .2 ? K('#b59c7c') : R)[clamp(Math.round(l), 0, 5)]) } }
    wallFace(p, -6, 5, -18, 8, .2); p.edge().shadow(2, 1, 9, 3)
  }],
  // Woven hurdles. 10 plus 1, 2, 4, 8 for a neighbour in the east, west, north and south, so that
  // corners close. Seen from the end: a stake for every cell with the ends of the rods sticking out
  // on both sides, and between two stakes the upper rods with the grass on either side.
  wattle: [24, 60, 12, 52, (p, v) => {
    const m = v - 10, E = m & 1, W = m & 2, N = m & 4, S = m & 8, R = K('#a97c50')
    if (N || S) {
      // Between two stakes the ends of the rods lie along both sides, with grass between them.
      if (N) for (let y = -23; y < -11; y++) for (const s of [-1, 1]) {
        const x = s < 0 ? -5 : 3
        p.set(x, y, R[4]); p.set(x + 1, y, R[2])
      }
      if (!E && !W) {
        for (const y of [-10, -5]) { for (let x = -6; x < 6; x++) { p.set(x, y, R[4]); p.set(x, y + 1, R[3]); p.set(x, y + 2, R[1]) } for (const x of [-7, 6]) { p.set(x, y, R[5]); p.set(x, y + 1, R[3]) } }
        p.post(-2, -13, 4, 14, WOOD, .2); p.fill(-2, -14, 4, 2, WOOD, 5)
      }
    }
    if (E || W) {
      wattleFace(p, W ? -12 : -2, E ? 11 : 2, -14)
      for (const x of [-9, 0, 9]) if (x < 0 ? W : x ? E : 1) { p.post(x - 1, -17 - (x & 1), 3, 18, WOOD, .2); p.fill(x - 1, -18 - (x & 1), 3, 1, WOOD, 5) }
      for (let x = W ? -12 : -2; x < (E ? 12 : 3); x++) p.set(x, 1, K('#6d9246')[1])
    }
    if (E && W && !N && !S) { if (h2(p.w, v, 1) < .5) tuft(p, 4, 0, 2) }
    else if (E || W) { p.post(-3, -21, 6, 22, WOOD, .25); p.fill(-2, -23, 4, 2, WOOD, 5); p.edge().shadow(1, 1, 7, 2) }
    else p.edge().shadow(1, 1, 7, 2)
  }],
  // Red and white: what a horse may jump. Two poles on low stands, along a row and along a column.
  jumprail: [84, 36, 18, 28, p => {
    for (const x of [-10, 24, 57]) { p.post(x - 2, -18, 5, 19, WOOD, .2); p.fill(x - 3, -20, 7, 3, WOOD, 4); p.line(x - 5, 0, x, -7, WOOD, 3, 2); p.line(x + 5, 0, x, -7, WOOD, 2, 2) }
    for (const y of [-15, -8]) for (let x = -14; x <= 61; x++) for (let j = 0; j < 4; j++) p.set(x, y + j, K((x + 14 + (y < -10 ? 0 : 9)) % 18 < 9 ? RED : CREAM)[[5, 4, 3, 2][j]])
    p.edge().shadow(25, 1, 40, 4); tuft(p, -10, 2, 1); tuft(p, 57, 2, 1)
  }],
  // 1 the northern end, 0 between, 2 the southern end: one pole seen from above, a little of the lower
  // one beside it, and a stand with spread feet at the ends.
  jumpside: [28, 60, 14, 52, (p, v) => {
    const stand = y => { p.post(-3, y - 18, 6, 19, WOOD, .2); p.fill(-4, y - 20, 8, 3, WOOD, 4); p.line(-7, y, -2, y - 7, WOOD, 3, 2); p.line(7, y, 2, y - 7, WOOD, 2, 2) }
    if (v === 1) stand(-8)
    for (let y = v === 1 ? -24 : -39; y < (v === 2 ? -14 : -15); y++) {
      for (let j = 0; j < 4; j++) p.set(j - 2, y, K((y + 96) % 18 < 9 ? RED : CREAM)[[5, 4, 3, 2][j]])
      if (y > -34 || v !== 1) for (let j = 0; j < 2; j++) p.set(3 + j, y + 5, K((y + 105) % 18 < 9 ? RED : CREAM)[2 - j])
    }
    if (v === 2) stand(0)
    p.edge().shadow(3, v === 1 ? -7 : 1, v ? 8 : 5, 2)
  }],
  // The post in the middle of the riding ring: ribbons for everybody who stayed in the saddle.
  ringpole: [46, 96, 22, 88, p => {
    p.ball(0, -2, 13, 6, FIELD, { flat: .4 }); p.ball(0, -5, 10, 4, FIELD, { flat: .3 }); p.post(-2, -74, 5, 71, '#d9b27a', .1)
    for (let y = -74; y < -5; y++) for (let x = -2; x < 3; x++) if ((y * 1 + x * 2 + 200) % 16 < 6) p.set(x, y, K(RED)[x < 0 ? 4 : x < 2 ? 3 : 2])
    p.ball(0, -76, 5, 5, GOLD); p.ball(0, -66, 8, 2.6, WOOD, { flat: .6 }); p.post(9, -14, 3, 13, WOOD, .2); p.ball(11, -15, 4, 2, IRON); p.edge().shadow(3, 1, 17, 5)
  }],
  // The face of a terrace: turf hanging over a dry stone wall.
  bank: [24, 52, 12, 44, (p, v) => {
    const a = v === 3 ? -9 : -12, b = v === 4 ? 8 : 11, G = K(LAND)
    // 5 to 8 are open ends: over two cells the wall sinks into the slope.
    const slope = x => v < 5 ? 1 : Math.sin([(x + 12) / 48, (x + 36) / 48, (36 - x) / 48, (12 - x) / 48][v - 5] * Math.PI / 2)
    wallFace(p, a, b, -19, v + 11, .5)
    stones(p, a, -29, b - a + 1, 10, FIELD, v + 4, null, 6)
    for (let x = a; x <= b; x++) {
      const k = slope(x), top = Math.round(-37 * k - (k < 1 ? h2(x >> 2, v, 8) * 3 : 0)), hang = Math.round((6 + Math.floor(h2(x, v, 3) * 7)) * (.6 + k * .4)) + (v === 3 && x < -6 || v === 4 && x > 5 ? 9 : 0) + (v > 4 ? Math.round((1 - k) * 9) : 0)
      for (let y = -44; y < top; y++) p.cut(x, y)
      for (let j = 0; j < hang && top + j < 2; j++) p.set(x, top + j, G[clamp(5 - Math.floor(j / 3) + (h2(x, j >> 2, 5) < .3 ? -1 : 0), 1, 5)])
      if (k > .2) p.set(x, 1, K('#4f4a4a')[0]); if (h2(x, v, 6) < .5) p.set(x, 0, G[2])
    }
    if (v === 0) { tuft(p, -4, 0, 2); p.ball(5, -13, 2.4, 1.6, '#f3a3b4'); p.ball(8, -12, 1.8, 1.4, '#fff2d8') }
    if (v === 1) { p.leaves([[3, -17, 4], [6, -14, 3.4]], '#5f9a48', 9); p.fill(3, -20, 2, 2, '#b79cf0', 4) }
    if (v === 2) tuft(p, 5, 0, 3)
    if (v === 5 || v === 8) { rock(p, v === 5 ? 4 : -4, 1, 6, 5, FIELD, 3); tuft(p, v === 5 ? -4 : 5, 1, 3) }
  }],
  // The old oak by the crossing: the wind has bent it to the east.
  loneoak: [186, 170, 74, 158, p => {
    const bark = '#7c6048'
    for (let y = 0; y <= 74; y++) { const f = y < 14 ? (14 - y) * 1.1 : 0, m = 11 + 20 * (y / 74) ** 1.8, q = 11 - y * .055; for (let x = m - q - f; x <= m + q + f; x++) { const u = (x - m) / (q + f); this_set(p, x, -y, K(bark), (u < -.4 ? 4.3 : u < .15 ? 3.2 : 1.9) - (h2(Math.round(x + y * .2), y >> 2, 4) < .3 ? 1 : 0)) } }
    p.line(22, -50, -12, -78, bark, 3, 6); p.line(28, -58, 70, -84, bark, 2, 7); p.line(30, -64, 40, -100, bark, 2, 6)
    p.ball(8, -30, 4, 6, '#4a342e', { flat: 1, lo: 0 }); p.edge()
    p.leaves([[34, -112, 34], [2, -96, 26], [66, -104, 30], [-22, -84, 18], [90, -88, 20], [48, -130, 24], [16, -122, 22], [74, -80, 18], [30, -84, 20]], '#6b9f45', 41)
    for (const [x, y, r] of [[-3, -1, 7], [28, 0, 6]]) p.ball(x, y, r, 3, '#7ba650'); p.edge().shadow(26, 2, 62, 13)
  }],
  // Open stalls facing the riding paddock, shingles above, tack on the posts.
  stable: [172, 124, 26, 112, p => {
    const wall = '#8a6248'
    boards(p, -10, -50, 140, 50, wall, { size: 7, seed: 6 }); tint(p, -10, -50, 140, 50, (x, y) => y < -20 ? .45 : .6)
    for (const x of [-6, 40, 86]) { p.fill(x, -14, 40, 14, STRAW, 2); for (let i = 0; i < 40; i += 2) p.fill(x + i, -15 - Math.floor(h2(i, x, 3) * 4), 2, 5, STRAW, 3 + (i >> 1) % 2) }
    // half doors with a cross brace, the right one open
    for (const x of [-6, 40]) { boards(p, x, -23, 38, 22, '#b07a48', { size: 6, seed: x + 9 }); p.plank(x, -25, 38, 4, CREAM, 4); p.plank(x, -4, 38, 3, CREAM, 3); p.line(x + 2, -5, x + 35, -21, CREAM, 3, 2); p.fill(x + 32, -14, 4, 3, IRON, 4) }
    p.ball(72, -36, 1, 1, IRON)
    for (const x of [-12, 34, 80, 127]) { p.post(x, -54, 6, 55, DARK, .25); p.fill(x - 1, -2, 8, 3, FIELD, 3) }
    // saddle, reins and a horseshoe
    p.line(37, -44, 34, -30, RED, 3, 2); p.line(37, -44, 40, -30, RED, 2, 2); p.ball(83, -40, 6, 4, '#a8553a'); p.ball(83, -43, 4, 2.4, '#a8553a'); p.fill(82, -37, 2, 8, TAN, 3)
    for (let a = .6; a < 5.7; a += .1) p.set(10 + Math.sin(a) * 4, -47 - Math.cos(a) * 4, K(IRON)[5])
    p.post(94, -16, 12, 16, WOOD, .1); p.fill(93, -13, 14, 2, IRON, 3); p.ball(100, -16, 6, 2.4, '#5aa0be', { flat: .8 }); p.ball(116, -5, 9, 6, STRAW, { noise: 1 })
    p.edge()
    for (let y = -96; y <= -48; y++) { const k = (y + 96) / 48, a = -6 - 13 * k, b = 126 + 13 * k; for (let x = Math.round(a); x <= b; x++) {
      const row = Math.floor((y + 96) / 7), at = (y + 96) % 7, off = (row & 1) * 5, col = Math.floor((x + 40 + off) / 10); p.set(x, y, K('#94624a')[clamp(Math.round(3.8 - k * .7 - (x - 60) / 130 + (h2(col, row, 4) - .5) * 1.8 - (at === 6 ? 1.6 : at === 0 ? -.8 : 0) - ((x + 40 + off) % 10 === 0 ? 1.1 : 0)), 0, 5)]) } }
    for (const [x, y] of [[8, -80], [64, -68], [104, -86]]) p.leaves([[x, y, 4], [x + 6, y + 1, 3]], '#7f9a4a', x + 3)
    p.plank(-8, -98, 136, 5, DARK, 4); tint(p, -12, -47, 146, 5, .6); p.edge().shadow(60, 1, 78, 8)
  }],
  // An open five-bar gate, folded back against the wall.
  fieldgate: [40, 48, 10, 38, (p, v) => {
    const s = v ? 1 : 1; p.post(-4, -26, 6, 27, WOOD, .3); p.fill(-5, -28, 8, 3, WOOD, 4)
    for (let i = 0; i < 5; i++) p.line(2, -23 + i * 4.4, 22 * s, -15 + i * 4.4, WOOD, i ? 3 : 4, 2)
    p.line(21, -16, 21, 5, WOOD, 3, 3); p.line(3, -6, 20, -15, WOOD, 2, 2); p.edge().shadow(8, 4, 15, 3)
  }],
  windbird: [30, 60, 15, 54, (p, v) => { p.post(-2, -40, 4, 41, WOOD, .2); const c = ['#e8604a', '#4f8fc0', '#edb83c', '#5fa88a'][v % 4]; p.ball(0, -44, 7, 4, c); p.ball(7, -47, 3.6, 3.4, c); p.fill(10, -47, 3, 2, GOLD, 4); p.fill(8, -48, 1, 1, DARK, 0); p.poly([[-6, -45], [-13, -49], [-12, -42]], c, 2); p.fill(-3, -43, 6, 1, CREAM, 4); tuft(p, 0, 0, 2); p.edge().shadow(1, 1, 7, 2) }],
  chimepost: [40, 64, 12, 58, (p, v) => { p.post(-3, -52, 5, 53, WOOD, .25); p.line(-1, -50, 20, -52, WOOD, 4, 3); p.line(0, -40, 9, -50, WOOD, 3, 2); p.ball(-1, -53, 3, 2, WOOD); rock(p, -1, 0, 6, 4, STONE, v + 2); p.edge().shadow(1, 1, 9, 3) }],
  woolheap: [86, 58, 26, 48, p => { wool(p, [[-4, -10, 15], [30, -10, 15], [12, -14, 18], [2, -22, 12], [24, -23, 13], [13, -30, 11], [-10, -5, 10], [37, -5, 10], [12, -5, 14]]); p.edge(.55).shadow(13, 1, 36, 7) }],
  // The nearest tufts cover the legs of whoever has jumped in.
  woolfront: [86, 40, 26, 30, p => { wool(p, [[-6, -2, 11], [8, 0, 11], [22, 0, 11], [34, -2, 10], [14, -5, 9]]); p.edge(.6) }],
  shearing: [62, 56, 18, 48, p => {
    p.plank(-12, -17, 48, 5, WOOD, 4); for (const x of [-10, 30]) p.post(x, -12, 4, 13, WOOD, .2); wool(p, [[2, -20, 9], [14, -21, 9], [8, -24, 8]]); p.line(24, -19, 33, -24, IRON, 4, 2); p.line(24, -23, 33, -19, IRON, 3, 2); p.ball(23, -21, 2, 2, RED)
    wool(p, [[6, -3, 7, .5], [18, -2, 6, .5]]); p.edge().shadow(12, 1, 27, 5)
  }],
  fleeces: [66, 54, 18, 46, p => { for (let i = 0; i < 3; i++) { const [x, y] = [[0, 0], [24, 0], [12, -14]][i]; p.ball(x, y - 8, 12, 9, '#c9b38a', { noise: .3 }); p.fill(x - 9, y - 9, 18, 1, DARK, 2); p.ball(x, y - 16, 6, 3.4, WOOL, { noise: .6, lo: 2 }); p.fill(x - 3, y - 8, 6, 4, [RED, BLUE, LEAF][i], 3) } p.edge().shadow(12, 1, 27, 5) }],
  linepost: [18, 64, 9, 58, (p, v) => { p.post(-2, -40, 4, 41, WOOD, .3); p.line(-7, -37, 7, -37, WOOD, 4, 2); rock(p, 0, 0, 5, 3, STONE, v + 5); p.edge().shadow(1, 1, 7, 2) }],
  // Nothing to see either: the place of the rope across the road to the lake (rope in ranch_motion.js).
  lakerope: [40, 24, 26, 21, p => p.set(-26, 0, [150, 138, 124])],
  valleylights: [168, 456, 12, 21, p => p.set(0, 0, [150, 138, 124])],
  woolline: [100, 52, 2, 50, p => p.set(0, 0, [255, 255, 255], 255)],
  milkcans: [62, 46, 18, 40, p => { can(p, -2, 0, 1.15); can(p, 14, -4, 1); can(p, 26, 1, .8); p.edge().shadow(12, 1, 25, 4) }],
  yardlamp: [30, 70, 15, 64, p => { p.post(-2, -46, 4, 47, IRON, 0); p.fill(-5, -2, 10, 3, STONE, 3); p.fill(-6, -58, 12, 12, IRON, 1); p.fill(-4, -57, 8, 10, '#ffe6a0', 3); p.fill(-4, -57, 3, 10, '#ffe6a0', 5); p.poly([[-9, -57], [0, -64], [9, -57]], IRON, x => x < 0 ? 3 : 1); p.plank(-7, -47, 14, 2, IRON, 3); p.edge().shadow(1, 1, 8, 3) }],
  haycart: [108, 76, 24, 66, p => {
    heap(p, -8, 60, 50, 6); for (let y = -16; y < 4; y++) for (let x = -14; x < 64; x++) p.cut(x, y); p.plank(-14, -18, 78, 7, WOOD, 3); p.plank(-14, -24, 78, 3, WOOD, 4); for (const x of [-12, 6, 24, 42, 60]) p.line(x, -14, x + (x < 24 ? -3 : 3), -34, WOOD, 3, 2)
    p.line(62, -12, 80, -3, WOOD, 3, 3); wheel(p, 4, -8, 9); wheel(p, 48, -8, 9); p.line(30, -44, 40, -62, WOOD, 4, 2); for (const d of [-4, 0, 4]) p.line(40 + d, -60, 42 + d, -65, IRON, 3); p.edge().shadow(26, 1, 46, 7)
  }],
  // A wooden frame with strings: the wind plays it when nobody does.
  windharp: [66, 76, 20, 68, p => { p.post(-12, -48, 5, 49, '#a4623f', .2); p.line(-10, -48, 14, -60, '#a4623f', 4, 5); p.line(14, -60, 36, -42, '#a4623f', 3, 5); p.post(34, -44, 5, 45, '#a4623f', .2); p.plank(-14, -8, 54, 6, '#a4623f', 4); p.ball(14, -62, 4, 4, GOLD); rock(p, -10, 0, 7, 4, STONE, 3); rock(p, 36, 0, 7, 4, STONE, 5); p.edge().shadow(13, 1, 30, 5) }],
  feedpost: [42, 52, 18, 46, p => { p.post(-3, -32, 6, 33, WOOD, .3); p.line(0, -28, -15, -28, WOOD, 4, 2); p.ball(-8, -2, 8, 4, '#d8b25e', { noise: .8 }); p.fill(3, -7, 9, 7, TAN, 3); p.fill(3, -8, 9, 2, '#d8b25e', 4); p.edge().shadow(-2, 1, 15, 4) }],
  // Knee-high to a grown-up: the bar of the dasher is at the height of the chest.
  churn: [44, 48, 18, 42, p => { for (let j = 0; j < 15; j++) { const w = 8 - j * .12; p.post(Math.round(-w), -j - 1, Math.round(w * 2), 1, WOOD, .1) } for (const y of [-4, -12]) p.fill(-8, y, 16, 2, IRON, 4); p.ball(0, -15, 6, 2.2, WOOD, { flat: .6 }); p.edge().shadow(2, 1, 11, 3) }],
  cheeserack: [64, 60, 18, 52, p => {
    for (const x of [-11, 32]) p.post(x, -44, 4, 45, WOOD, .2)
    for (const y of [-6, -22, -38]) { p.plank(-11, y, 47, 3, WOOD, 4); for (let i = 0; i < 3; i++) { const c = [GOLD, '#f1dfae', '#e3a63a'][(i + y) & 1 ? 0 : (i + 2) % 3], x = -2 + i * 14; p.post(x - 6, y - 7, 12, 7, c, 0); p.ball(x, y - 7, 6, 2.4, c, { flat: .8 }) } }
    p.poly([[-15, -44], [12, -52], [40, -44]], '#94624a', x => x < 12 ? 4 : 2); p.edge().shadow(12, 1, 27, 5)
  }],
  // The door of the cheese cellar, set into the face of the terrace.
  cellar: [48, 62, 12, 54, p => {
    const G = K(LAND); wallFace(p, -12, 35, -19, 14, .4); stones(p, -12, -39, 48, 20, FIELD, 8, null, 7)
    for (let x = -12; x <= 35; x++) { const top = -44 - 6 * Math.sin((x + 12) / 47 * Math.PI), hang = 6 + Math.floor(h2(x, 4, 3) * 6); for (let j = 0; j < hang + 7; j++) p.set(x, Math.round(top) + j, G[clamp(5 - Math.floor(j / 4) - (h2(x, j >> 2, 5) < .3 ? 1 : 0), 1, 5)]) }
    const arch = (x, y, g = 0) => { const u = Math.abs(x - 11.5) / (13 + g), k = -18 - y; return y < 1 && u <= 1 && (k <= 0 || u * u + (k / (13 + g)) ** 2 <= 1) }
    for (let y = -36; y < 1; y++) for (let x = -6; x < 31; x++) { if (arch(x, y, 4)) p.set(x, y, K('#c4b8a4')[Math.floor(Math.atan2(y + 18, x - 11.5) * 4 + 20) & 1 ? 4 : 3]) }
    boards(p, -2, -32, 28, 33, '#8a5a3a', { size: 6, seed: 5, mask: (x, y) => arch(x, y) }); p.fill(0, -22, 22, 2, IRON, 2); p.fill(0, -8, 22, 2, IRON, 2); p.ball(20, -15, 2, 2, IRON); p.fill(6, -26, 11, 6, '#33252a', 1); for (let i = 0; i < 3; i++) p.fill(8 + i * 3, -26, 1, 6, IRON, 4)
    p.ball(31, -4, 5, 4, GOLD, { flat: .4 }); for (let x = -12; x <= 35; x++) p.set(x, 1, K('#4f4a4a')[0])
  }],
  hayrack: [66, 62, 18, 54, p => { for (const [a, b] of [[-12, 4], [36, 20]]) p.line(a, 0, b, -46, WOOD, 3, 3); heap(p, -10, 34, 44, 11); for (let i = 0; i < 4; i++) { const y = -8 - i * 10, w = 20 - i * 3.6; p.plank(Math.round(12 - w), y, Math.round(w * 2), 2, WOOD, 4) } p.line(12, -44, 12, -52, WOOD, 4, 2); p.edge().shadow(12, 1, 29, 6) }],
  appletree: [74, 88, 36, 80, (p, v) => {
    const bark = '#82624c'; for (let y = 0; y <= 30; y++) { const q = 5 - y * .05 + (y < 5 ? (5 - y) * .7 : 0); for (let x = -q; x <= q; x++) this_set(p, x + Math.sin(y * .1 + v) * 2, -y, K(bark), (x < -q * .3 ? 4 : x < q * .3 ? 3 : 1.8) - (h2(Math.round(x), y >> 2, v) < .28 ? 1 : 0)) }
    p.fill(-5, -14, 10, 8, CREAM, 3); p.line(0, -26, -14, -40, bark, 2, 3); p.line(0, -26, 14, -40, bark, 2, 3); p.edge()
    p.leaves([[0, -52, 21], [-19, -45, 15], [19, -46, 15], [-7, -63, 14], [10, -61, 14]], ['#74a84a', '#6b9f45', '#7fae50'][v % 3], v * 9 + 5)
    for (let i = 0; i < 11; i++) { const a = h2(i, v, 1) * 6.28, r = 6 + h2(i, v, 2) * 18; p.ball(Math.cos(a) * r, -50 + Math.sin(a) * r * .72, 2.7, 2.7, i % 4 ? RED : GOLD); }
    p.edge().shadow(3, 1, 24, 6)
  }],
  // Raised beds, woven at the sides: v 0 lavender and sage, 1 marigold and mint.
  herbbed: [56, 42, 16, 34, (p, v) => {
    p.fill(-12, -17, 46, 13, '#6a4a38', 2); for (let i = 0; i < 40; i++) p.set(-12 + h2(i, 1, 4) * 46, -17 + h2(i, 2, 4) * 13, K('#6a4a38')[4])
    for (let r = 0; r < 2; r++) for (let i = 0; i < 8; i++) { const x = -9 + i * 5.7, y = -11 + r * 8, left = i < 4; const [leaf, bloom] = v ? (left ? ['#5f9a48', '#f0a03a'] : ['#4fa06c', '#dff0c8']) : (left ? ['#7f9f7a', '#9a7fd0'] : ['#9db58a', '#f3c9d8']); p.ball(x, y, 3.4, 3, leaf, { noise: .6 }); p.line(x, y - 2, x + (i & 1) - .5, y - 7, leaf, 4); p.ball(x + (i & 1) - .5, y - 7, 1.7, v && left ? 1.6 : 2.4, bloom) }
    p.plank(-14, -4, 50, 5, '#a97c50', 4); p.plank(-14, -1, 50, 3, '#a97c50', 2); p.edge().shadow(12, 1, 26, 3)
  }],
  herbtable: [46, 58, 22, 50, p => { p.plank(-14, -18, 29, 4, WOOD, 4); p.post(-12, -14, 3, 15, WOOD, .2); p.post(10, -14, 3, 15, WOOD, .2); ;[['#7fb7a0', -9], ['#c98a3a', -3], ['#8a6aa8', 3]].forEach(([c, x]) => { p.fill(x - 2, -25, 5, 7, c, 3); p.fill(x - 2, -25, 2, 7, c, 5); p.fill(x - 1, -28, 3, 3, TAN, 3) }); p.post(-13, -46, 2, 28, WOOD, 0); p.post(12, -46, 2, 28, WOOD, 0); p.plank(-15, -47, 31, 3, WOOD, 4); bunch(p, -7, -42, '#8a6aa8'); bunch(p, 0, -42, '#7f9f4a', 11); bunch(p, 7, -42, '#d9a94a'); p.ball(10, -20, 4, 3, GREY); p.edge().shadow(1, 1, 18, 4) }],
  leanto: [96, 70, 22, 60, p => shed(p, 0)],
  // The same, one cell further forward than its wall: Baitang's straw bed lies under the eaves.
  bedshed: [96, 92, 22, 60, p => shed(p, 18)],
  bottles: [40, 46, 20, 40, p => { p.post(-10, -26, 3, 27, WOOD, .2); p.post(8, -26, 3, 27, WOOD, .2); p.plank(-12, -28, 25, 3, '#5fa3c0', 4); p.plank(-12, -11, 25, 3, '#5fa3c0', 3); for (const x of [-6, 0, 6]) { p.fill(x - 2, -22, 5, 11, '#fffaf0', 4); p.fill(x + 1, -22, 2, 11, '#fffaf0', 2); p.fill(x - 1, -25, 3, 3, '#e8a06a', 3) } p.edge().shadow(1, 1, 13, 3) }],
  // Grown crooked on purpose of nobody: the branch that keeps kites.
  kitetree: [104, 112, 46, 104, p => { const bark = '#7c6048'; for (let y = 0; y <= 44; y++) { const m = -6 * Math.sin(y / 44 * 2.4), q = 6 - y * .05 + (y < 6 ? (6 - y) * .7 : 0); for (let x = m - q; x <= m + q; x++) this_set(p, x, -y, K(bark), (x < m - q * .3 ? 4 : x < m + q * .3 ? 3 : 1.8) - (h2(Math.round(x), y >> 2, 3) < .28 ? 1 : 0)) } p.line(-4, -40, -26, -46, bark, 3, 4); p.line(0, -40, 26, -56, bark, 2, 4); p.edge(); p.leaves([[4, -72, 24], [-20, -62, 16], [28, -66, 17], [-4, -86, 15], [16, -84, 14], [-32, -54, 10]], '#5f9a4a', 61); p.edge().shadow(4, 1, 34, 8) }],
  kennel: [44, 50, 20, 42, p => { boards(p, -12, -20, 26, 21, '#b07a48', { size: 6, seed: 2 }); p.ball(1, -6, 7, 9, '#33252a', { flat: 1, lo: 0 }); p.fill(-6, -4, 14, 5, '#33252a', 1); p.poly([[-18, -18], [1, -34], [20, -18]], '#a8553a', x => x < 1 ? 4 : 2); p.fill(-4, -25, 10, 4, CREAM, 4); p.ball(16, 0, 4, 2, TAN); p.edge().shadow(1, 1, 18, 4) }],
  milestone: [28, 40, 14, 34, p => { for (let y = -26; y <= 0; y++) for (let x = -8; x <= 8; x++) if (y > -20 || (x / 8.4) ** 2 + ((y + 20) / 7) ** 2 <= 1) this_set(p, x, y, K('#a7a094'), 3.7 - x * .14 + (h2(x >> 1, y >> 1, 2) - .5) * 1.4); p.line(-3, -15, 3, -15, DARK, 2); p.line(1, -18, 3, -15, DARK, 2); p.line(1, -12, 3, -15, DARK, 2); tuft(p, -6, 1, 2); tuft(p, 7, 1, 1); p.edge().shadow(1, 1, 11, 3) }],
  trough: [66, 34, 18, 26, p => { p.plank(-13, -14, 50, 5, FIELD, 4); stones(p, -13, -9, 50, 10, FIELD, 4, null, 6); p.fill(-10, -12, 44, 4, '#5aa0be', 4); p.fill(-10, -12, 44, 1, '#2f5f74', 3); p.fill(-2, -10, 12, 1, '#c8ecf6', 5); p.edge().shadow(12, 1, 28, 4) }],
  vegetables: [60, 38, 18, 30, (p, v) => { for (let r = 0; r < 2; r++) for (let i = 0; i < 4; i++) { const x = -6 + i * 12, y = -13 + r * 11; if (v) { p.ball(x, y, 6, 5, '#e58a2e'); p.line(x, y - 4, x, y + 4, '#e58a2e', 1); p.fill(x - 1, y - 7, 2, 3, LEAF, 2); p.leaves([[x + 5, y - 3, 3]], LEAF, i + r * 5) } else { p.leaves([[x - 3, y, 4.4], [x + 3, y, 4.4], [x, y - 3, 4.6]], '#7fbf7a', i + r * 7 + 2); p.ball(x, y - 1, 3, 2.6, '#cfe8a8') } } p.edge() }],
  willow: [110, 116, 54, 106, p => { const bark = '#86705a'; for (let y = 0; y <= 50; y++) { const q = 8 - y * .06 + (y < 6 ? (6 - y) * .8 : 0); for (let x = -q; x <= q; x++) this_set(p, x + y * .06, -y, K(bark), (x < -q * .3 ? 4 : x < q * .3 ? 3 : 1.8) - (h2(Math.round(x), y >> 2, 6) < .3 ? 1 : 0)) } p.edge(); p.leaves([[2, -74, 24], [-18, -66, 18], [24, -68, 18]], '#74a648', 71)
    for (let i = 0; i < 26; i++) { const x = -40 + i * 3.4, top = -74 + ((x - 3) / 40) ** 2 * 18, len = 34 + h2(i, 1, 5) * 24; for (let j = 0; j < len; j++) { const y = top + j, k = x + Math.sin(j * .08 + i) * 2; p.set(k, y, K('#8bb85a')[clamp(4 - Math.floor(j / 18) + (i % 3 ? 0 : -1), 1, 5)]); if ((j + i) % 4 < 2) p.set(k + 1, y, K('#8bb85a')[3]) } } p.edge(.5).shadow(3, 1, 36, 8) }],
  // 3 and 4 have been cut and come up again.
  reeds: [44, 62, 20, 54, (p, v) => { for (let i = 0; i < 17; i++) { const x = -15 + i * 2 + h2(i, v, 2) * 2, h = (18 + h2(i, v, 3) * 22) * (v > 2 ? .5 : 1), lean = 3 + h2(i, v, 4) * 7; for (let j = 0; j < h; j++) p.set(x + lean * (j / h) ** 2, -j + h2(i, v, 5) * 5, K('#7f9f52')[clamp(1 + Math.floor(j / h * 3.4) + (i & 1), 0, 5)]); if (i % 4 === 1) { const a = x + lean, b = -h + h2(i, v, 5) * 5; p.post(Math.round(a - 1), Math.round(b - 7), 3, 8, '#8a5a3a', 0); p.fill(a, b - 10, 1, 3, '#b9a06a', 4) } } p.edge(.5) }],
  punt: [70, 34, 18, 24, p => { for (let y = -14; y <= 2; y++) for (let x = -14; x <= 44; x++) { const u = (x - 15) / 30; if (Math.abs(u) > 1 || y < -12 - Math.abs(u) ** 6 * 3 || y > 2 - Math.abs(u) ** 4 * 8) continue; this_set(p, x, y, K('#8a6a4c'), y < -9 ? 4.4 : y < -6 ? 1 : 3 - (y + 6) * .12 + (h2(x >> 3, y >> 2, 3) - .5)) } p.plank(8, -10, 8, 3, WOOD, 4); p.line(-4, -12, 38, -18, WOOD, 4, 2); p.edge().shadow(15, 2, 32, 4) }],
  // A pool with a ramp on both sides: the sheep swim through before they are shorn.
  sheepwash: [84, 72, 24, 60, p => {
    stones(p, -16, -46, 57, 52, FIELD, 7, null, 7); for (let y = -46; y < 6; y++) for (let x = -16; x < 41; x++) { const e = (Math.abs(x - 12) / 29) ** 5 + (Math.abs(y + 20) / 27) ** 5; if (e > 1) p.cut(x, y) }
    for (let y = -39; y < -1; y++) for (let x = -9; x < 34; x++) { const e = (Math.abs(x - 12) / 22) ** 4 + (Math.abs(y + 20) / 19) ** 4; if (e > 1) continue; const d = y + 39; p.set(x, y, K('#5aa0be')[e > .8 || d < 5 ? 1 : clamp(3 + (h2(x >> 3, y >> 1, 4) - .5) * 2, 2, 5) | 0]) }
    for (let i = 0; i < 4; i++) p.plank(-15 + i * 4, -28 + i, 4, 16 - i * 2, FIELD, 4 - (i >> 1))
    for (const [x, y] of [[-15, -44], [38, -44], [38, 0]]) p.post(x, y - 13, 4, 14, WOOD, .2)
    p.line(-13, -53, 39, -53, WOOD, 4, 2); p.line(39, -53, 39, -10, WOOD, 3, 2)
    p.line(24, -52, 30, -12, WOOD, 4, 2); p.line(30, -12, 34, -15, WOOD, 3, 2); tuft(p, -14, 5, 2); tuft(p, 30, 6, 2); p.edge()
  }],
  // Turnips for the winter under straw and earth, one end open.
  clamp: [78, 48, 26, 40, p => {
    heap(p, -18, 44, 30, 23); for (let x = -18; x < 30; x++) { const u = (x - 13) / 31, top = -26 * Math.sqrt(1 - u * u); for (let y = Math.round(top) + 5; y < 1; y++) if (h2(x >> 1, y >> 1, 9) < .8) this_set(p, x, y, K('#8a6446'), 3.6 - u - (y - top) / 30 + (h2(x >> 2, y >> 1, 3) - .5) * 1.4) }
    for (const [x, y] of [[-10, -6], [2, -9], [14, -5]]) tuft(p, x, y, 2)
    for (const [x, y] of [[31, -4], [38, -3], [45, -1], [34, -10], [41, -9], [36, -15], [28, -1]]) { p.ball(x, y - 2, 4, 3.6, '#f1e4d6'); p.ball(x, y - 4, 3.4, 2, '#a86a9c'); p.line(x, y - 6, x - 1, y - 9, LEAF, 4) }
    p.line(20, 2, 22, -30, WOOD, 4, 2); p.fill(17, -2, 6, 6, IRON, 3); p.edge().shadow(13, 1, 34, 6)
  }],
  // Somebody sleeps in here: a hat on the fork and two boots.
  napstack: [76, 60, 24, 50, p => {
    heap(p, -18, 42, 30, 11); heap(p, -4, 32, 36, 12); p.line(33, -10, 38, -44, WOOD, 4, 2); for (const d of [-3, 0, 3]) p.line(38 + d, -43, 39 + d, -48, IRON, 3)
    p.ball(37, -36, 9, 3.4, STRAW, { flat: .7 }); p.ball(37, -39, 5, 4, STRAW); p.fill(32, -38, 10, 2, RED, 3)
    p.edge().shadow(12, 1, 31, 5); tuft(p, -17, 2, 2); tuft(p, 41, 2, 1)
  }],
  // What lies raked together before anybody helps; the rest is drawn in ranch_motion.js.
  haycock: [52, 22, 25, 14, p => { heap(p, -15, 15, 6, 21); p.edge(.5).shadow(0, 1, 17, 3) }],
  // A stump and two planks: lambs have to climb on something.
  lambstep: [72, 38, 22, 30, p => {
    for (const [a, b, c, d] of [[-18, 0, 6, -13], [44, 0, 20, -13]]) for (let j = 0; j < 5; j++) p.line(a, b - j * .6, c, d - j * .6, WOOD, j ? 4 - (j > 3 ? 1 : 0) : 1, 1.4)
    for (let i = 1; i < 4; i++) for (const s of [-1, 1]) p.fill(13 + s * (7 + i * 7) - 1, -13 + i * 3.6, 2, 3, WOOD, 1)
    p.post(3, -14, 21, 15, '#8a6242', .4); p.ball(13, -14, 10.5, 4, TAN, { flat: .6 }); p.ball(13, -14, 6, 2.2, WOOD, { flat: .8 }); p.ball(13, -14, 2.5, 1, TAN, { flat: .8 })
    p.edge().shadow(13, 1, 30, 4); tuft(p, 2, 2, 1); tuft(p, 26, 2, 1)
  }],
  hurdles: [44, 54, 20, 46, p => { for (let k = 0; k < 3; k++) { const a = -14 + k * 5; for (let y = -34 + k * 2; y < 0; y++) for (let x = 0; x < 20; x++) p.set(a + x + Math.round(y * -.12), y, K('#a97c50')[clamp(3 - k * .2 + ((x >> 2) + (y >> 2) & 1 ? .9 : -.6), 0, 5) | 0]); for (const x of [0, 10, 19]) p.post(a + x, -36 + k * 2, 2, 37 - k * 2, WOOD, .1) } p.edge().shadow(2, 1, 17, 4) }],
  // Cut reed drying: 0 four sheaves leaning together, 1 a single one, 2 bundles lying on a pile.
  stook: [54, 48, 25, 40, (p, v) => {
    const sheaf = (x, y, lean, h, w, seed) => { for (let i = -w; i <= w; i++) p.line(x + i, y, x + lean + i * .5 + (h2(i, seed, 2) - .5) * 5, y - h - h2(i, seed, 3) * 7, i % 3 ? '#cdb964' : '#a8954e', 3 + (i & 1), 2); const m = y - h * .5; p.fill(x + lean * .5 - w * .9, m, w * 1.8, 2, '#7a5a3c', 3); for (let i = 0; i < w - 1; i++) p.ball(x + lean + (h2(i, seed, 5) - .5) * w * 1.6, y - h - 4 - h2(i, seed, 6) * 6, 1.2, 2.4, '#8a5a3a') }
    if (v === 0) { sheaf(-9, -2, 7, 21, 4, 1); sheaf(10, -1, -7, 23, 4, 2); sheaf(0, 0, 1, 24, 5, 3) }
    if (v === 1) { sheaf(0, 0, 3, 23, 5, 7); p.line(8, 1, 16, -2, '#cdb964', 4, 2); p.line(6, 3, 17, 1, '#a8954e', 3) }
    if (v === 2) for (const [x, y] of [[-6, 0], [8, -1], [1, -8]]) { for (let i = 0; i < 8; i++) p.line(x - 13 + h2(i, x, 1) * 4, y - i, x + 12 + h2(i, x, 2) * 6, y - i - 1, i % 3 ? '#cdb964' : '#a8954e', 4 - (i >> 2)); p.fill(x - 4, y - 8, 2, 9, '#7a5a3c', 3); p.fill(x + 5, y - 8, 2, 9, '#7a5a3c', 3); for (let i = 0; i < 4; i++) p.ball(x + 16, y - 1 - i * 2, 2.4, 1.2, '#8a5a3a') }
    p.edge().shadow(1, 1, v === 1 ? 11 : 20, 4)
  }],
  // Where the reeds are combed and tied: a trestle, a heap of loose stalks, sickle and twine.
  reedbench: [72, 48, 22, 38, p => { for (const x of [-12, 34]) { p.line(x - 3, 1, x + 1, -16, WOOD, 3, 2); p.line(x + 5, 1, x + 1, -16, WOOD, 2, 2) } p.plank(-16, -18, 58, 4, WOOD, 4); for (let i = 0; i < 26; i++) p.line(-13 + h2(i, 1, 2) * 8, -19 - i * .4, 22 + h2(i, 2, 2) * 14, -20 - i * .34, i % 3 ? '#cdb964' : '#8f9f52', 3 + (i & 1)); p.ball(36, -20, 3, 2.4, TAN); p.line(-14, -6, -8, -12, IRON, 5, 2); p.line(-8, -12, -3, -9, IRON, 4, 2); p.edge().shadow(12, 1, 29, 5) }],
  // A thatched house on short legs with a plank for the ducks.
  duckhouse: [58, 48, 14, 40, p => { for (const x of [-6, 22]) p.post(x, -6, 3, 7, DARK, .2); boards(p, -8, -21, 35, 16, '#7f9fb0', { size: 5, seed: 8 }); p.ball(2, -10, 5, 6.5, '#33252a', { flat: 1, lo: 0 }); p.fill(-3, -8, 10, 3, '#33252a', 1); p.fill(15, -17, 7, 6, CREAM, 4); p.fill(16, -16, 5, 4, '#33252a', 1); p.edge(); thatch(p, -35, -20, y => [3 - (y + 35) * .95, 15 + (y + 35) * .95], STRAW, { seed: 5, course: 6, bow: 1 }); for (let i = 0; i < 7; i++) p.plank(-1 - i * 1.6, -6 + i, 7, 1, i & 1 ? WOOD : TAN, 4); p.edge().shadow(10, 1, 20, 4) }],
  // The everyday things that people of the ranch talk about. They are places in stories, so
  // life.js decides when and where; see farm() there.
  farmwell: [70, 86, 34, 76, p => {
    stones(p, -19, -17, 38, 18, FIELD, 5, null, 6); for (let x = -19; x < 19; x++) for (let y = -17; y < 2; y++) if (y > 1 - (Math.abs(x + .5) / 19) ** 6 * 5) p.cut(x, y)
    p.ball(0, -17, 20, 7, FIELD, { flat: .4 }); p.ball(0, -17, 15, 4.6, '#24424f', { flat: 1, lo: 1 }); p.fill(-8, -17, 12, 1, '#7fb9cc', 4)
    for (const x of [-16, 13]) p.post(x, -48, 4, 32, WOOD, .2); p.plank(-14, -42, 28, 4, WOOD, 3); p.fill(-4, -43, 9, 6, TAN, 3); p.line(0, -37, 0, -27, TAN, 4); p.post(-5, -27, 10, 8, WOOD, 0); p.fill(-5, -25, 10, 1, IRON, 4)
    p.edge(); for (let y = -66; y < -46; y++) { const k = (y + 66) / 20, w = 7 + k * 20; for (let x = Math.round(-w); x <= w; x++) { const row = Math.floor((y + 66) / 5); p.set(x, y, K('#a8553a')[clamp(Math.round(3.6 - x / 28 + (h2(Math.floor((x + 60 + (row & 1) * 4) / 8), row, 3) - .5) * 1.6 - ((y + 66) % 5 === 4 ? 1.3 : 0)), 0, 5)]) } }
    p.line(19, -40, 25, -40, IRON, 3, 2); p.line(25, -40, 25, -33, IRON, 3, 2); tuft(p, -18, 1, 2); p.ball(23, -4, 6, 5, WOOD, { flat: .5 }); p.ball(23, -7, 5, 2, '#5aa0be', { flat: .8 }); p.edge().shadow(3, 1, 27, 6)
  }],
  farmboard: [56, 60, 28, 52, p => {
    for (const x of [-17, 14]) p.post(x, -34, 4, 35, WOOD, .2); boards(p, -21, -36, 43, 23, '#a4724a', { size: 6, seed: 3, across: true }); p.poly([[-26, -36], [0, -47], [27, -36]], '#94624a', x => x < 0 ? 4 : 2)
    for (const [x, y, w, h, c] of [[-18, -33, 11, 13, '#fff6dc'], [-4, -34, 9, 11, '#f5dca1'], [8, -32, 11, 14, '#d8ecf6']]) { p.fill(x, y, w, h, c, 4); p.fill(x, y + h - 1, w, 1, c, 2); for (let j = 3; j < h - 2; j += 3) p.fill(x + 2, y + j, w - 5 + (j & 1), 1, DARK, 3); p.ball(x + w / 2, y, 1.4, 1.4, RED) }
    p.ball(-3, -18, 3, 2, WOOL, { noise: .5 }); tuft(p, -15, 0, 2); tuft(p, 17, 0, 1); p.edge().shadow(1, 1, 20, 4)
  }],
  farmhay: [72, 62, 36, 54, p => { heap(p, -24, 24, 42, 17); p.line(-8, -36, -20, -56 + 6, WOOD, 4, 2); for (let i = 0; i < 9; i++) p.line(-20 + i * 5, 0, -22 + i * 5.5, 3, STRAW, 3); p.ball(12, -6, 6, 4, '#8a6a34', { flat: .8, lo: 1 }); p.edge().shadow(3, 1, 30, 6) }],
  farmtrough: [66, 38, 32, 30, p => { boards(p, -25, -13, 50, 14, WOOD, { size: 7, seed: 9, across: true }); p.plank(-27, -16, 54, 5, WOOD, 4); p.fill(-23, -15, 46, 4, '#5aa0be', 4); p.fill(-23, -15, 46, 1, '#2f5f74', 2); p.fill(-10, -13, 14, 1, '#d2f0fa', 5); for (const x of [-20, 17]) p.fill(x, -13, 3, 15, IRON, 3); p.post(26, -30, 4, 31, IRON, 0); p.fill(18, -30, 10, 3, IRON, 4); p.fill(18, -28, 3, 4, IRON, 3); tuft(p, -26, 1, 2); p.edge().shadow(1, 1, 29, 4) }],
  farmscarecrow: [66, 76, 32, 68, p => {
    p.post(-2, -40, 4, 41, WOOD, .1); p.line(-24, -36, 24, -38, WOOD, 4, 3); p.poly([[-20, -41], [20, -43], [21, -33], [11, -32], [13, -15], [-12, -15], [-10, -31], [-21, -30]], '#4f7a9c', x => x < 0 ? 4 : 3)
    p.fill(-8, -25, 7, 7, RED, 3); p.line(-8, -25, -2, -19, CREAM, 4); for (const x of [-22, 22]) for (let i = -2; i < 3; i++) p.line(x, -36, x + Math.sign(x) * 5, -34 + i * 2, STRAW, 4); for (let i = -4; i < 5; i++) p.line(i * 2.6, -15, i * 3, -10, STRAW, 3 + (i & 1))
    p.ball(0, -49, 8, 8, '#e6cf98', { flat: .3 }); p.fill(-4, -51, 2, 3, DARK, 1); p.fill(3, -51, 2, 3, DARK, 1); p.line(-3, -45, 3, -45, DARK, 2); p.ball(0, -47, 1.6, 1.4, '#e58a2e'); p.plank(-13, -56, 27, 3, '#b98d34', 4); p.poly([[-7, -56], [-5, -65], [6, -64], [8, -56]], '#b98d34', 3); p.fill(-6, -58, 13, 2, RED, 3); p.edge().shadow(1, 1, 12, 3)
  }],
  // Lost tufts: 0 in a bramble, 1 on a rubbing post, 2 in a nest of grass.
  farmwool: [48, 46, 24, 38, (p, v) => {
    if (v === 0) { p.leaves([[-11, -7, 7], [10, -7, 7], [0, -11, 8]], '#5f8f4a', 4); for (const [x, y] of [[-12, -11], [9, -3], [13, -12]]) p.ball(x, y, 1.8, 1.8, '#8a4a7a') }
    if (v === 1) { p.post(-4, -30, 7, 31, WOOD, .4); p.fill(-3, -20, 5, 6, TAN, 5); tuft(p, -5, 1, 2) }
    if (v === 2) { for (let i = -5; i < 6; i++) p.line(i * 2.6, 1, i * 3.4, -9 + Math.abs(i), '#c9b05e', 3 + (i & 1), 2); p.edge() }
    const y = v === 1 ? -24 : v ? -5 : -13; wool(p, [[-5, y, 5.4], [5, y, 5.4], [0, y - 3, 6]], .5); p.edge().shadow(0, 1, 15, 3)
  }],
  // A steel mill on a lattice tower pumps water up to the cheese terrace.
  windpump: [66, 134, 30, 124, p => {
    for (const s of [-1, 1]) { p.line(s * 17, 0, s * 4, -92, IRON, s < 0 ? 5 : 3, 3); }
    for (let i = 0; i < 5; i++) { const y = -8 - i * 17, w = 16 - (8 + i * 17) * .14; p.line(-w, y, w, y - 1, IRON, 4, 2); p.line(-w, y, w - 2, y - 16, IRON, 2); p.line(w, y, -w + 2, y - 16, IRON, 2) }
    p.plank(-8, -93, 17, 4, WOOD, 4); p.line(0, -92, 0, 0, IRON, 4); for (const s of [-1, 1]) p.fill(s * 17 - 3, -3, 7, 5, STONE, 3); p.edge().shadow(2, 1, 24, 6)
  }],
}
function shed(p, d) {
  boards(p, -10, -34 + d, 68, 34, '#8a6a4c', { size: 7, seed: 12 }); tint(p, -10, -34 + d, 68, 34, .62); heap(p, -8, 56, 13, 5, d)
  for (const x of [-12, 56]) p.post(x, -36 + d, 5, 37, DARK, .2)
  p.edge(); thatch(p, -52 + d, -33 + d, y => [-14 - (y - d + 52) * .25, 62 + (y - d + 52) * .25], STRAW, { seed: 7, course: 9, bow: 1 }); p.edge().shadow(24, 1 + d, 42, 6)
}
export default props
