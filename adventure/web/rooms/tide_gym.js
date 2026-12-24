// The Tide gym (潮汐道馆): the inside of the wave that breaks over its roof. The back wall is the wave
// in glazed tiles, its eye a round window; below it lie basins that fill and empty with the tide. Two
// pictures of the floor: `decor` paints high water, `second` the same basins at low water. What the
// room looks like; its puzzle and leader are drawn by gym_tide.js.
import { WOOD, DARK, CREAM, RED, IRON, BRASS, LINEN, board, block, panels } from './pieces.js'
import { T, ROPE, Pix, K, clamp, hash3, bayer, range, mid, step, cellsOf, stamp, patch, gap, sand, water, deckFace, ropes, podium, notice, lantern, wallLamp } from './gym_kit.js'

const FRONT = 72, W = 552, C = 276, EYE = [434, -14, 44]
const WET = '~=+w', isWet = k => WET.includes(k), DECK = '#cfa877', PALE = '#dcc29a', SEA = '#3f9dbb', FOAM = [240, 251, 247]
// The wheels stand on the deck, so their cells are boards.
const pool = k => k === '~' || k === '=' || k === '+', dry = k => !pool(k)
const letter = (rows, x, y) => rows[Math.floor(y / T)]?.[Math.floor(x / T)] || '#'

function boards(x, y, pale) {
  const row = Math.floor(y / 8), a = x + hash3(row, 3, 2) * 80 | 0, n = Math.floor(a / 66), e = a % 66, b = y - row * 8, tone = hash3(n, row, 6)
  let v = b === 7 || e === 0 ? 1.3 : (b === 0 ? 4.2 : 3.1) + (tone < .3 ? -.55 : tone > .8 ? .5 : 0) - (hash3((x + row * 5) >> 3, y, 5) < .13 ? .7 : 0)
  if ((e === 3 || e === 63) && b === 3) return [3, BRASS]
  return [v + (bayer(x & 3, y & 3) - .5) * .5, pale ? PALE : DECK]
}
function ground(x, y, F, rows) {
  const k = letter(rows, x, y)
  // A kerb of pale stone between the basins and the walls.
  if ((x < T || x >= W - T) && y < 18 * T) { const b = y % 16, side = x < T ? T - 1 - x : x - W + T; return [b === 15 || side === 0 ? 1.2 : b === 0 || side === 1 ? 5 : 3.6 + (hash3(x >> 1, y >> 1, 5) - .5), '#b9c2bd'] }
  if (!pool(k)) return boards(x, y, y < 168)
  return [water(x, y, gap(rows, x, y, dry)), SEA]
}
// What the basins look like where they meet the decks. h: how high the decks stand above the water.
function* edges(p, rows, h, low) {
  const land = (x, y) => dry(rows[y]?.[x] ?? '#') && y > 2
  for (const [n, [x, y]] of cellsOf(rows, '~=+').entries()) {
    if (n % 16 === 15) yield
    const u = x * T, v = y * T, L = land(x - 1, y), R = land(x + 1, y)
    if (land(x, y - 1)) deckFace(p, u, v, T, h, '#9a7050', { weed: low ? 9 : 0, foam: !low })
    for (const [on, a, s] of [[L, u, 1], [R, u + T - 1, -1]]) if (on) for (let j = 0; j < T; j++) {
      p.set(a, v + j, K('#9a7050')[1]); p.set(a + s, v + j, K('#9a7050')[3]); p.set(a + s * 2, v + j, K('#9a7050')[0])
      if (!low) { p.set(a + s * 3, v + j, FOAM); if (hash3(v + j >> 2, x, 4) < .5) p.set(a + s * 4, v + j, K('#9fdbe0')[4]) } else if (hash3(v + j >> 1, x, 4) < .6) p.set(a + s * 3, v + j, K('#5f9468')[2])
    }
    if (land(x, y + 1)) for (let i = 0; i < T; i++) { p.set(u + i, v + T - 1, K(PALE)[5]); p.set(u + i, v + T - 2, K('#9a7050')[1]); if (!low) { p.set(u + i, v + T - 3, FOAM); if (hash3(u + i >> 2, y, 4) < .5) p.set(u + i, v + T - 4, K('#9fdbe0')[4]) } }
    if (y === 3) for (let i = 0; i < T; i++) for (let j = 0; j < (low ? 14 : 3); j++) p.set(u + i, v + j, low ? step(K(j > 9 ? '#5f9468' : '#7fa6ae'), j === 0 ? 5 : (u + i) % 8 === 0 || j % 8 === 7 ? 1 : 3) : j === 2 && hash3(u + i >> 1, 3, 5) < .6 ? K('#9fdbe0')[4] : FOAM)
  }
}

function* decor(p, plan, rows) {
  // ---- The wall: a wave of glazed tiles that rises to the right and curls around the window ----
  const [ex, ey, er] = EYE, S = K(SEA), D = K('#2f7f9f'), A = K('#8fd8d6')
  for (let y = -96; y < FRONT - 22; y++) {
    if (y % 3 === 0) yield
    for (let x = 15; x < W - 15; x++) {
      const v = FRONT - y, h = plan.highAt(x); if (v > h) continue
      const top = h - v, q = top / (h - 20), d = Math.hypot(x - ex, (y - ey) * 1.04)
      // Streaks run along the crest, and into the curl near the eye.
      const curl = clamp((er + 34 - d) / 26, 0, 1), turn = Math.atan2(y - ey, x - ex)
      const flow = Math.sin(top * .3 - x * .021 + Math.sin(x / 41) * 1.6), swirl = Math.sin(d * .42 + turn * 2)
      const f = flow * (1 - curl) + swirl * curl
      let l = 4.5 - q * 3.4 + curl * 1.1, R = q < .28 ? A : q > .72 ? D : S
      if (f > .78) { R = A; l += 1.1 } else if (f < -.74) l -= 1.1
      const i = Math.floor(x / 6), j = Math.floor((y + 96) / 6), a = x % 6, b = (y + 96) % 6, tone = hash3(i, j, 5)
      l += tone < .16 ? -.7 : tone > .9 ? .8 : 0; if (a === 5 || b === 5) l -= .9; else if (a === 0 && b === 0) l += .9
      p.set(x, y, step(R, l))
    }
  }
  yield
  // Foam on the crest and at the tip of the curl.
  const froth = (x, y, r) => { for (let j = -Math.ceil(r); j <= r; j++) for (let i = -Math.ceil(r); i <= r; i++) { const X = Math.round(x + i), Y = Math.round(y + j), d = Math.hypot(i, j); if (d > r || X < 15 || X >= W - 15 || FRONT - Y > plan.highAt(X) - 1) continue; p.set(X, Y, d > r - 1 && i + j > 0 ? K('#a9dfe2')[3] : i + j < -r * .4 ? [255, 255, 255] : FOAM) } }
  for (let x = 16; x < W - 16; x += 5) { if (x % 100 === 96) yield; const y = FRONT - plan.highAt(x); froth(x, y + 3, 4 + hash3(x, 2, 4) * 4); if (hash3(x, 5, 4) < .3) froth(x + 3, y + 12 + hash3(x, 7, 4) * 5, 1.6) }
  yield
  for (let a = -2.3; a < 2.2; a += .1) { const k = (a + 2.3) / 4.5; froth(ex + Math.cos(a) * (er - 3 - k * 2), ey + Math.sin(a) * (er - 3 - k * 2), 5.4 - k * 3.4) }
  yield
  // Boards below, a brass rail, the marks of the highest tides.
  for (let y = FRONT - 22; y < FRONT; y++) for (let x = 15; x < W - 15; x++) { const v = FRONT - y, e = x % 10; p.set(x, y, v > 19 ? step(K(BRASS), v === 22 ? 5 : v === 21 ? 3 : 1) : v < 4 ? step(K('#5d7f92'), v) : step(K('#e6ece2'), e === 0 ? 1.4 : e === 1 ? 5 : 4 - (hash3(x / 10 | 0, 2, 4) < .3 ? .7 : 0) - (v > 16 ? 1 : 0))) }
  yield
  // A garland of rope with glass floats, from one side to the other.
  for (let n = 0; n < 6; n++) { const a = 30 + n * 83, y0 = 22; if (n === 2 || n === 3) continue; for (let x = a; x < a + 78; x++) { const k = (x - a) / 78, y = Math.round(y0 + Math.sin(k * Math.PI) * 13); p.set(x, y, K(ROPE)[x % 4 < 2 ? 5 : 2]); p.set(x, y + 1, K(ROPE)[1]) } range(3, k => { const q = (k + 1) / 4, x = a + q * 78, y = y0 + Math.sin(q * Math.PI) * 13 + 6, hex = ['#5fb39a', '#f0a04b', '#7fc4dd'][(k + n) % 3]; p.ball(x, y, 4.6, 4.6, hex, { lo: 2 }); p.set(x - 2, y - 2, [255, 255, 255]); for (const i of [-4, 0, 4]) p.set(x + i, y, K(ROPE)[2]) }) }
  yield
  // Spouts of shell that feed the basins on both sides.
  for (const x of [60, 492]) { for (let j = -11; j <= 0; j++) for (let i = -14; i <= 14; i++) { const a = Math.atan2(-j + .01, i), d = Math.hypot(i, j * 1.25), e = Math.abs((a / Math.PI * 7) % 1 - .5); if (d < 14.5 - e * 3) p.set(x + i, 58 + j, step(K('#f2a48e'), 4.8 - e * 5 - d / 14)) } p.ball(x, 58, 4, 3, '#7a3f3c') }
  // ---- The basins ----
  yield* edges(p, rows, 9, false)
  // The stones wait below the water.
  for (const [x, y] of cellsOf(rows, '=')) for (let j = -7; j <= 7; j++) for (let i = -10; i <= 10; i++) if ((i / 10) ** 2 + (j / 7) ** 2 < 1 && bayer(i & 3, j & 3) < .7) p.set(mid(x) + i, mid(y) + j, K('#2f7f9f')[j < -4 ? 3 : 1])
  yield
  // ---- The decks ----
  // The stage of 潮音: a scallop of pale stone with a wave inlaid, rimmed with brass.
  yield* podium(p, C, 110, 84, 32, 7, '#8fb6bc', (x, y, d) => {
    const a = Math.atan2(y * 2.6 + 44, x), rib = Math.abs((a / Math.PI * 15 + 20) % 1 - .5)
    if (d > .93) return [y < 0 ? 2.6 : 4.4, BRASS]
    if (d > .9) return [.6, '#5d7f92']
    const wave = y + Math.sin(x / 9) * 3
    if (d < .82 && Math.abs(wave - 4) < 2) return [4, '#3f9dbb']
    if (d < .82 && Math.abs(wave - 11) < 1.2) return [4, '#8fd8d6']
    return [4.6 - rib * 3 + (bayer(x & 3, y & 3) - .5) * .6 - y / 60, '#e6c6ae']
  })
  yield
  // The mat at the door: a wave on blue.
  for (let y = 462; y < 520; y++) for (let x = 238; x < 314; x++) { const e = Math.min(x - 238, 313 - x, y - 462, 519 - y), weave = (x + y) & 1 ? 0 : -.6, w = Math.abs((y - 462 + Math.sin((x - 238) / 6) * 3) % 14 - 7); const [v, hex] = e < 1 ? [1, '#1f5f7a'] : e < 4 ? [3.6, '#f2f6ea'] : e < 6 ? [1.6, '#1f5f7a'] : w < 1.6 && e > 9 ? [4, '#d6f2ee'] : [3, '#2f86a4']; p.set(x, y, step(K(hex), v + weave)) }
  yield
  // A compass of brass in the middle of the island.
  const [cx, cy] = [C, 312]
  for (let y = -17; y <= 17; y++) for (let x = -32; x <= 32; x++) { const d = Math.hypot(x / 32, y / 17), a = Math.atan2(y * 1.88, x), s = Math.abs(((a / 6.2832 * 8 + 8.5) % 1) - .5); if (d > 1) continue; const ray = d < .86 - s * 1.5; if (d > .92) p.set(cx + x, cy + y, step(K(BRASS), y < 0 ? 2 : 4)); else if (ray) p.set(cx + x, cy + y, step(K(((a / 6.2832 * 8 + 8.5) | 0) % 2 ? '#3f9dbb' : '#f2f6ea'), (a / 6.2832 * 8 + 8.5) % 1 < .5 ? 4 : 3)) }
}
// The basins at low water: only their own cells are painted.
function* second(p, rows) {
  const S = K('#b9a582'), P = K('#5a9fb2'), ways = cellsOf(rows, '='), xs = ways.map(q => q[0]), x0 = Math.min(...xs) * T, x1 = (Math.max(...xs) + 1) * T, y0 = Math.min(...ways.map(q => q[1])) * T
  // Water stays around the stones, so that only they look like a way.
  const channel = (x, y) => y < y0 ? 0 : .92 - Math.max(0, x0 - x, x - x1) / (150 + patch(x, y, 18, 6) * 160)
  for (const [n, [i, j]] of cellsOf(rows, '~=+').entries()) {
    if (n % 4 === 3) yield
    for (let y = j * T; y < (j + 1) * T; y++) for (let x = i * T; x < (i + 1) * T; x++) {
      const d = gap(rows, x, y, dry), puddle = Math.max(patch(x, y, 26, 12) * clamp(d / 14, .2, 1), channel(x, y))
      if (puddle > .66) p.set(x, y, step(P, 2.6 + (puddle > .7 ? 0 : 1.6) + (Math.sin(y * .8 + x / 9) > .8 ? 1 : 0)))
      else p.set(x, y, step(S, sand(x, y) - (puddle > .6 ? 1.3 : 0) - clamp(1 - d / 10, 0, 1) * 1.2))
    }
  }
  yield
  yield* edges(p, rows, 20, true)
  for (const [x, y] of cellsOf(rows, '~')) {
    const n = Math.floor(hash3(x, y, 17) * 17), u = mid(x) + hash3(x, y, 3) * 8 - 4, v = mid(y) + 2
    if (dry(rows[y - 1][x]) && y > 3) continue
    if (n === 1) range(5, k => p.line(u, v, u + Math.cos(k * 1.257 - 1.57) * 6, v + Math.sin(k * 1.257 - 1.57) * 5, '#f0855a', k % 2 ? 3 : 4, 3))
    if (n === 2) { for (let j = -5; j <= 0; j++) for (let i = -6; i <= 6; i++) { const e = Math.abs((Math.atan2(-j + .01, i) / Math.PI * 5) % 1 - .5); if (Math.hypot(i, j * 1.2) < 6.4 - e * 2) p.set(u + i, v + j, step(K('#f7d9c2'), 5 - e * 5)) } p.fill(u - 5, v + 1, 11, 1, '#a88a5c', 2) }
    if (n === 3 || n === 4) range(4, k => { for (let j = 0; j < 9 + k % 2 * 4; j++) p.set(u - 5 + k * 3 + Math.sin(j * .7 + k) * 1.4, v + 4 - j, K('#4f8a5a')[j % 3 ? 3 : 4]) })
    if (n === 5) { p.ball(u, v, 5, 3.4, '#8f9a9c'); p.ball(u + 6, v + 2, 3, 2.2, '#a7b0ae'); p.fill(u - 3, v - 2, 3, 1, '#5f9468', 4) }
  }
}

// ---- Pieces of this gym ----
function clockCase(p) { // the tide clock: the hand is drawn by gym_tide.js
  block(p, -19, 0, 38, 30, 6, '#8a5a3c'); panels(p, -16, -26, 32, 22, 1, '#8a5a3c', null)
  p.fill(-9, -23, 18, 16, '#2c4f5f', 2); for (let j = 0; j < 7; j++) for (let i = 0; i < 18; i++) p.set(-9 + i, -14 + j, step(K(SEA), j === 0 ? 5 : 3)); p.fill(-1, -23, 2, 10, BRASS, 4); p.ball(0, -12, 3, 3, BRASS); p.edge()
  p.ball(0, -52, 21, 21, BRASS, { flat: .4 }); p.ball(0, -52, 17, 17, '#fff8e6', { flat: 1, lo: 4 })
  for (let a = 0; a < 12; a++) { const q = a * .5236; p.ball(Math.cos(q) * 14, -52 + Math.sin(q) * 14, 1, 1, a % 6 ? '#8a6a4a' : RED) }
  // High: a wave above. Low: sand below.
  for (let i = -8; i <= 8; i++) { const y = Math.round(-61 + Math.sin(i * .8) * 1.3); for (let j = 0; j < 4; j++) p.set(i, y + j, step(K(SEA), j ? 3 : 5)) } for (let i = -7; i <= 7; i++) for (let j = 0; j < 3 - Math.abs(i) / 4; j++) p.set(i, -42 - j, step(K('#dcbd86'), j ? 4 : 2))
  p.edge(); for (const u of [-1, 1]) for (let k = 0; k < 9; k++) p.ball(u * (17 - k), -71 - k * .9, 3 - k * .2, 2.4, FOAMY)
  p.edge().shadow(0, 0, 22, 4)
}
const FOAMY = '#eefaf6'
function buoys(p) {
  for (const u of [-33, 30]) p.post(u, -30, 4, 30, '#5d7f92', 0); p.plank(-36, -33, 72, 4, '#5d7f92', 4); p.plank(-31, -5, 62, 3, '#5d7f92', 3); p.edge()
  for (const [u, r, hex] of [[-20, 10, RED], [2, 9, '#f2b03c'], [20, 6.5, '#4f9ad0']]) { for (let a = 0; a < 6.28; a += .06) for (let d = r * .5; d <= r; d += .6) p.set(u + Math.cos(a) * d, -18 + Math.sin(a) * d, step(K(Math.floor((a + .4) / .785) % 2 ? CREAM : hex), 4.2 - Math.abs(d - r * .72) * .4 - Math.sin(a + .8) * .9)); p.line(u, -30, u, -18 - r, ROPE, 4) }
  p.edge().shadow(0, 0, 36, 4)
}
function shells(p) {
  block(p, -11, 0, 22, 42, 5, '#5d8fa0', { front: '#5d8fa0' })
  range(4, j => { const y = -38 + j * 10; p.fill(-9, y, 18, 8, '#2c4f5f', 1); p.fill(-9, y + 8, 18, 1, '#8fc0cc', 5); range(2, i => { const hex = ['#f7c9b0', '#fff1dc', '#c9b4e0', '#f0a58c', '#ffe0a0'][(i + j * 2) % 5], x = -5 + i * 9; for (let b = -5; b <= 0; b++) for (let a = -3; a <= 3; a++) if (Math.hypot(a, b * .8) < 3.8) p.set(x + a, y + 7 + b, step(K(hex), 4.6 - Math.abs(a % 2) * 1.4 + (b < -3 ? .6 : 0))) }) })
  p.edge().shadow(0, 0, 13, 3)
}
function belfry(p) { // for the bell that tells the turn of the tide
  for (const u of [-52, 46]) { p.post(u, -62, 6, 62, '#e6ece2', .05); for (let y = -58; y < -4; y += 9) p.line(u, y + 4, u + 5, y, '#3f9dbb', 3, 2); p.fill(u - 2, -4, 10, 4, BRASS, 3) }
  for (let x = -60; x <= 60; x++) { const y = Math.round(-64 - Math.sin((x + 60) / 120 * Math.PI) * 9); for (let j = 0; j < 7; j++) p.set(x, y + j, step(K('#8a5a3c'), j === 0 ? 5 : j > 5 ? 1 : 3)) }
  for (const u of [-1, 1]) for (let a = 0; a < 5; a += .12) p.ball(u * (60 + Math.sin(a) * (6 - a)), -62 - 4 + Math.cos(a) * (6 - a), 1.8, 1.8, BRASS)
  for (const u of [-56, 56]) lantern(p, u, -50)
  p.edge().shadow(-49, 0, 8, 2).shadow(49, 0, 8, 2)
}
function post(p) { p.post(-2, -30, 5, 30, '#e6ece2', 0); for (let y = -26; y < -4; y += 8) p.fill(-2, y, 5, 3, '#3f9dbb', 3); p.fill(-5, -42, 11, 12, BRASS, 2); p.fill(-3, -40, 7, 8, '#ffe39a', 4); p.fill(-1, -39, 2, 6, '#fff8dc', 5); p.fill(-6, -43, 13, 2, BRASS, 5); p.ball(0, -45, 2.4, 2, BRASS); p.edge().shadow(1, 0, 6, 2) }

function things() {
  const out = [], rope = (x, y, at) => out.push({ kind: ropes, x, y, o: { at, size: [at.at(-1) + 14, 30, 7, 24] } })
  // Ropes along the edges of the decks; they leave the ways over stones and raft free.
  rope(124, 167, [0, 46, 92, 138, 182]); rope(363, 167, [0, 34, 66])
  rope(172, 267, [0, 44, 84]); rope(268, 267, [0, 38]); rope(364, 267, [0, 18])
  rope(172, 335, [0, 14]); rope(246, 335, [0, 44, 88, 136])
  rope(18, 435, [0, 42, 84]); rope(150, 435, [0, 34]); rope(246, 435, [0, 46, 92, 138, 184, 230, 284])
  // A lamp at both ends of each way.
  for (const [x, y] of [[307, 167], [363, 167], [308, 266], [363, 266], [187, 335], [245, 335], [186, 435], [245, 435]]) out.push({ kind: post, x, y, o: { size: [28, 58, 13, 50] } })
  for (const [x, y] of [[17, 478], [W - 17, 478], [C - 20, 545], [C + 20, 545]]) out.push({ kind: wallLamp, x, y, base: 9000, o: { hex: '#3f7f96', size: [24, 40, 12, 32] } })
  out.push({ kind: clockCase, x: 144, y: 117, of: 0, o: { size: [60, 96, 30, 86] } }, { kind: buoys, x: 348, y: 454, of: 1, o: { size: [88, 50, 44, 42] } }, { kind: shells, x: 37, y: 526, of: 2, o: { size: [36, 62, 18, 54] } },
    { kind: belfry, x: C, y: 78, o: { size: [140, 90, 70, 80] } }, { kind: notice, x: mid(18), y: 454, o: { hex: '#5d8fa0', paper: '#fffaf0', ink: SEA, size: [44, 46, 22, 40] } })
  return out
}
const GLASS = { shape: 'round', frame: BRASS, rim: 5, view: 'sea', bars: [2, 2], cast: [1, 1], glow: .6 }
// The crest of the wave: low on the left, high above the eye, falling behind it.
export const crest = x => { const k = (x - 15) / (W - 30); return 84 + 78 * Math.sin(clamp(k / .82, 0, 1) ** 1.5 * Math.PI / 2) - (k > .82 ? ((k - .82) / .18) ** 2 * 46 : 0) + Math.sin(x / 23) * 3 }
export const ROOM = {
  gym: true, head: 96,
  wall: { mat: 'tiles', hex: SEA, high: crest, beam: '#5d7f92' },
  floor: { mat: ground, hex: DECK }, cap: '#3f7f96', sill: '#b9c2bd',
  windows: [
    { x: 66, y: -4, w: 40, h: 40, reach: 84, ...GLASS, bars: [2, 1] }, { x: C - 31, y: -54, w: 62, h: 62, reach: 120, ...GLASS, glow: .85 },
    { x: EYE[0] - 26, y: EYE[1] - 26, w: 52, h: 52, reach: 110, ...GLASS, bars: [1, 1] },
  ],
  skylights: [{ x: 120, y: 200, w: 70, h: 10, base: 240, reach: 74, shape: 'round', bars: [1, 1], shaft: false, glow: .55 }, { x: 390, y: 220, w: 90, h: 10, base: 260, reach: 90, shape: 'round', bars: [1, 1], shaft: false, glow: .55 }, { x: 250, y: 380, w: 86, h: 10, base: 430, reach: 80, shape: 'round', bars: [1, 1], shaft: false, glow: .55 }],
  things, decor, second,
  lamps: [{ x: C, y: 92, r: 150 }, { x: 144, y: 70, r: 80, power: .7 }, { x: 335, y: 150, r: 84 }, { x: 335, y: 250, r: 90 }, { x: 216, y: 318, r: 92 }, { x: 216, y: 418, r: 96 }, { x: C, y: 530, r: 130, halo: false }, { x: 34, y: 470, r: 130, halo: false }, { x: W - 34, y: 470, r: 130, halo: false }, { x: 80, y: 270, r: 130, color: [130, 214, 226], power: .7 }, { x: 460, y: 290, r: 150, color: [130, 214, 226], power: .7 }],
}
