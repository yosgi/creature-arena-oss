// The empty room: floor, walls and the way out, painted from the plan of the server
// (server/world/rooms/). Any outline works, because everything follows from the floor: where a
// column of floor begins, a wall of full height stands above it; where it ends, the wall towards us
// is cut off low, so nobody disappears behind it. Pure code without a page, painted with Pix like
// everything outdoors. Coordinates are world pixels of the room, a cell is 24.
//
//   wall    { mat, hex, high, low: { mat, hex, h }, rail, beam, posts: [x, ...], skirt } materials in
//           WALLS; `walls: [[from x, to x, wall], ...]` gives parts of the wall another one
//           high may be a function of x, for a gable
//   floor   { mat, hex, ... } materials in FLOORS; `floors: [[x0, y0, x1, y1, floor], ...]` gives parts
//           of the floor another one, with a sill between them
//   cap     colour of the cut walls, seen from above
//   inside  (x, y) => true for floor: a shape of its own (a round tower) instead of the cells
//   sill    colour of the doorstep
//   gym     the rows are the plan of a gym (server/world/gym_plans.py): every cell inside is floor, and
//           the material of the floor paints water, grass and boards by the letters
//   head    pixels of wall above the plan, for a high room. All coordinates of the spec stay those of
//           the map, so what hangs up there has a negative y
import { Pix, K, clamp, hash3, bayer } from '../maps/pix.js'

export const T = 24, HIGH = 62, REACH = 9, CAP = 7
const FIRST = 3  // rows of wall above the floor in the plan of a gym
const INK = [34, 26, 42]
const mod = (a, n) => ((a % n) + n) % n
export const steps = K

// ---- Walls: (u along the wall, v above the floor, h height, wall) => step of the ramp ----
export const WALLS = {
  plaster(u, v) { const n = hash3(u >> 2, v >> 1, 3), patch = hash3(u >> 4, v >> 3, 9); return 4 - (n < .07 ? 1 : 0) - (patch < .1 && n < .5 ? 1 : 0) + (patch > .93 && n < .4 ? 1 : 0) },
  // Whitewash over rough stones.
  wash(u, v) { const row = v / 9 | 0, a = mod(u + hash3(row, 1, 6) * 20 | 0, 17), b = v % 9, tone = hash3((u + hash3(row, 1, 6) * 20) / 17 | 0, row, 2); return (a === 0 || b === 0) && hash3(u >> 1, v >> 1, 5) < .72 ? 2 : b === 8 || a === 1 ? 5 : tone < .2 ? 3 : 4 },
  planks(u, v, h, w) { const n = w.step || 8, k = Math.floor(u / n), e = mod(u, n); return e === 0 ? 1 : e === 1 ? 4 : 3 + (hash3(k, v >> 5, 7) < .3 ? -1 : 0) - (hash3(u, v >> 3, 4) < .13 ? 1 : 0) - (hash3(k, v, 21) < .008 ? 2 : 0) },
  boards(u, v, h, w) { const n = w.step || 7, k = Math.floor(v / n), e = v % n, seam = mod(u + hash3(k, 2, 8) * 60 | 0, 64); return e === 0 ? 1 : seam === 0 ? 1 : e === n - 1 ? 4 : 3 + (hash3(k, u + hash3(k, 2, 8) * 60 >> 6, 7) < .35 ? -1 : 0) - (hash3(u >> 3, v, 4) < .13 ? 1 : 0) },
  brick(u, v) { const row = Math.floor(v / 6), a = u + (row % 2) * 7, n = Math.floor(a / 14), tone = hash3(n, row, 5); return v % 6 === 0 || mod(a, 14) === 0 ? 1 : (v % 6 === 5 ? 4 : 3) + (tone < .22 ? -1 : tone > .84 ? 1 : 0) },
  stone(u, v) { const row = Math.floor(v / 11), a = u + hash3(row, 3, 6) * 30, n = Math.floor(a / 19 + hash3(row, Math.floor(a / 19), 8) * .4), e = mod(a, 19), tone = hash3(n, row, 5); return v % 11 === 0 || e < 1 ? 1 : (v % 11 === 10 || e < 2 ? 4 : 3) + (tone < .3 ? -1 : tone > .8 ? 1 : 0) - (hash3(u >> 1, v >> 1, 4) < .08 ? 1 : 0) },
  tiles(u, v) { const a = mod(u, 9), b = v % 9; return a === 0 || b === 0 ? 2 : b === 8 || a === 1 ? 5 : (a + b) % 7 === 3 && a > 4 ? 5 : hash3(Math.floor(u / 9), v / 9 | 0, 5) < .22 ? 3 : 4 },
  paper(u, v, h, w) { const e = mod(u, 14), dot = mod(u + (Math.floor(v / 12) % 2) * 7, 14) - 7, y = v % 12 - 6; return w.dots ? (dot * dot + y * y < 5 ? 5 : 4) - (hash3(u >> 2, v >> 2, 5) < .06 ? 1 : 0) : (e < 7 ? 4 : 3) + (e === 0 ? 1 : 0) },
  // The inside of a turned boat: strakes that bend, with a rib every forty pixels.
  hull(u, v, h) { const rib = mod(u, 44); if (rib < 6) return rib === 0 ? 5 : rib === 5 ? 1 : 4; const bend = v + Math.round(Math.sin(u / 60) * 2), e = mod(bend, 8), lit = v / h > .7 ? -1 : 0; return e === 0 ? 1 : e === 7 ? 4 : 3 + lit - (rib < 9 ? 1 : 0) - (hash3(u >> 3, bend, 4) < .12 ? 1 : 0) },
}
// ---- Floors: (x, y, floor) => step, or [step, hex] ----
export const FLOORS = {
  boards(x, y) { const k = y / 8 | 0, a = x + hash3(k, 3, 2) * 70 | 0, n = Math.floor(a / 52), e = a % 52, tone = hash3(n, k, 6); return y % 8 === 7 ? 1 : e === 0 ? 1 : (y % 8 === 0 ? 4 : 3) + (tone < .28 ? -1 : tone > .84 ? 1 : 0) - (hash3(a >> 3, y, 4) < .12 ? 1 : 0) - ((e === 3 || e === 48) && y % 8 === 3 ? 2 : 0) },
  tiles(x, y, f) { const n = f.size || 16, i = Math.floor(x / n), j = Math.floor(y / n), a = mod(x, n), b = mod(y, n), tone = hash3(i, j, 5), other = (i + j) % 2; const v = a === n - 1 || b === n - 1 ? 1 : a === 0 || b === 0 ? 5 : (tone < .2 ? 3 : 4) - (hash3(x >> 1, y >> 1, 8) < .05 ? 1 : 0); return [v, other && f.other ? f.other : f.hex] },
  flags(x, y) { const row = Math.floor(y / 15), w = 20 + hash3(row, 1, 4) * 8, a = x + hash3(row, 2, 7) * 40, n = Math.floor(a / w), e = a - n * w, b = y - row * 15, tone = hash3(n, row, 3); return b >= 14 || e < 1 ? 1 : (b < 1 || e < 2 ? 4 : 3) + (tone < .3 ? -1 : tone > .78 ? 1 : 0) - (hash3(x >> 1, y >> 1, 6) < .07 ? 1 : 0) },
  // Stones laid in rings around the middle of a round room.
  rings(x, y, f) { const dx = x - f.cx, dy = (y - f.cy) * (f.flat || 1.5), r = Math.hypot(dx, dy), ring = Math.floor(r / 15), n = Math.max(1, ring * 5 + 3), q = (Math.atan2(dy, dx) / 6.2832 + 1 + hash3(ring, 4, 4)) * n, e = (q % 1) * r * 6.2832 / n, tone = hash3(Math.floor(q) % n, ring, 5); return r % 15 > 13.6 || e < 1.4 ? 1 : (r % 15 < 1.2 ? 4 : 3) + (tone < .3 ? -1 : tone > .78 ? 1 : 0) - (hash3(x >> 1, y >> 1, 6) < .06 ? 1 : 0) },
  earth(x, y) { const n = hash3(x >> 1, y >> 1, 3), m = hash3(x >> 3, y >> 2, 5); return 3 + (n < .1 ? -1 : n > .94 ? 1 : 0) + (m > .86 ? 1 : m < .1 ? -1 : 0) },
}

// Where floor and walls are. floor[y * W + x] is 1 on the floor; top[y * W + x] is the height above
// the floor on a wall face, 0 elsewhere; foot[...] the row where that wall stands.
export const outline = (rows, spec) => drain(outlineSteps(rows, spec))
function* outlineSteps(rows, spec = {}) {
  const head = spec.head || 0, inner = spec.gym ? (i, j) => j >= FIRST && j < rows.length - 2 && i > 0 && i < rows[0].length - 1 : (i, j) => rows[j][i] === '.'
  const W = rows[0].length * T, H = rows.length * T + head, last = rows.length - 2, door = rows[last].indexOf('.'), high = spec.wall?.high || HIGH, highAt = typeof high === 'function' ? high : () => high
  const floor = new Uint8Array(W * H), top = new Uint8Array(W * H), foot = new Int16Array(W * H)
  if (spec.inside) { for (let y = 0; y < last * T + 3; y++) for (let x = 0; x < W; x++) if (spec.inside(x + .5, y + .5)) floor[(y + head) * W + x] = 1 }
  else for (let j = 0; j < last; j++) { if (j % 3 === 2) yield; for (let i = 0; i < rows[0].length; i++) if (inner(i, j))
    for (let y = j * T; y < (j + 1) * T + (inner(i, j + 1) ? 0 : 3); y++) for (let x = i * T - REACH; x < (i + 1) * T + REACH; x++) floor[(y + head) * W + x] = 1 }
  for (let x = 0; x < W; x++) { if (x % 64 === 63) yield; for (let y = 1; y < H; y++) if (floor[y * W + x] && !floor[(y - 1) * W + x])
    for (let v = 1; v <= highAt(x) && y - v >= 0; v++) {
      // A wall between two rooms ends below the floor behind it.
      if (floor[(y - v) * W + x] || y - v - CAP >= 0 && floor[(y - v - CAP) * W + x]) break
      top[(y - v) * W + x] = v; foot[(y - v) * W + x] = y
    } }
  return { W, H, head, floor, top, foot, door, out: last, highAt }
}

// A generator, so that a room can be painted over many frames; paintShell does it all at once.
export function* shellSteps(rows, spec) {
  const plan = yield* outlineSteps(rows, spec)
  yield
  const { W, H, head, floor, top, foot, door, out, highAt } = plan, pause = n => n % 4 === 3
  const p = new Pix(W, H, 0, 0), at = (x, y) => x >= 0 && y >= 0 && x < W && y < H ? y * W + x : -1
  const solid = (x, y) => { const n = at(x, y); return n >= 0 && (floor[n] || top[n]) }
  // The cut walls, seen from above: a band around everything, with a dark line on both sides.
  const cap = K(spec.cap || '#8a5a3c'), far = new Uint8Array(W * H).fill(99), disc = []
  for (let j = -CAP - 1; j <= CAP + 1; j++) for (let i = -CAP - 1; i <= CAP + 1; i++) { const d = Math.hypot(i, j); if (d <= CAP + .8) disc.push([i, j, Math.max(1, Math.round(d))]) }
  for (let y = 0; y < H; y++) { if (pause(y)) yield; for (let x = 0; x < W; x++) {
    if (!solid(x, y) || solid(x - 1, y) && solid(x + 1, y) && solid(x, y - 1) && solid(x, y + 1)) continue
    for (const [i, j, d] of disc) { const n = at(x + i, y + j); if (n >= 0 && far[n] > d) far[n] = d }
  } }
  yield
  for (let y = 0; y < H; y++) { if (y % 64 === 63) yield; for (let x = 0; x < W; x++) {
    const n = y * W + x, d = far[n]
    if (d === 99 || floor[n] || top[n]) continue
    p.set(x, y, d >= CAP || d === 1 ? INK : cap[clamp((d === CAP - 1 ? 4 : d === 2 ? 2 : 3) - (hash3(x >> 3, y >> 1, 3) < .14 ? 1 : 0) + (hash3(x >> 4, y >> 4, 9) < .16 ? 1 : 0), 0, 5)])
  } }
  // Floor, darker along the walls.
  const F = spec.floor || { mat: 'boards', hex: '#b98355' }, lay = typeof F.mat === 'function' ? F.mat : FLOORS[F.mat], base = K(F.hex)
  for (let y = 0; y < H; y++) { if (pause(y)) yield; for (let x = 0; x < W; x++) if (floor[y * W + x]) {
    const other = spec.floors?.find(([a, b, c, d]) => x >= a && y - head >= b && x < c && y - head < d), sill = other && (x === other[0] || x === other[2] - 1 || y - head === other[1] || y - head === other[3] - 1)
    let v = other ? FLOORS[other[4].mat](x, y - head, other[4]) : lay(x, y - head, F, rows), R = other ? K(other[4].hex) : base
    if (sill) { v = 1 }
    if (Array.isArray(v)) { R = K(v[1]); v = v[0] }
    let up = 0, left = 0
    while (up < 9 && y - up > 0 && floor[(y - up - 1) * W + x]) up++
    while (left < 6 && x - left > 0 && floor[y * W + x - left - 1]) left++
    const dim = Math.max((9 - up) / 6, (6 - left) / 7), grain = bayer(x & 3, y & 3)
    v -= Math.floor(dim + grain * .9)
    p.set(x, y, R[clamp(Math.round(v), 0, 5)])
  } }
  // Wall faces. u runs along the wall, so that boards and bricks bend with it.
  let u = 0, before = null
  for (let x = 0; x < W; x++) {
    if (pause(x)) yield
    let here = null
    for (let y = 0; y < H; y++) if (floor[y * W + x] && y && !floor[(y - 1) * W + x]) { here = y; break }
    const bend = here != null && before != null ? here - before : 0
    u += Math.min(3, Math.hypot(1, bend)); before = here
    const w = (spec.walls || []).find(([a, b]) => x >= a && x < b)?.[2] || spec.wall || {}
    const M = WALLS[w.mat || 'plaster'], R = K(w.hex || '#ead9b8'), low = w.low, L = low && K(low.hex), lowMat = low && WALLS[low.mat || 'planks'], beam = K(w.beam || spec.cap || '#8a5a3c'), rail = K(w.rail || w.beam || spec.cap || '#8a5a3c')
    const wide = u | 0, turn = Math.abs(bend) > 8 ? 0 : bend * .8  // a wall that turns to the light or away from it
    for (let y = 0; y < H; y++) {
      const v = top[y * W + x]
      if (!v) continue
      const h = Math.min(Math.round(highAt(x)), foot[y * W + x]), post = w.posts?.find(q => x >= q - 3 && x <= q + 3)
      let c
      if (v > h - 5) c = beam[clamp((v === h ? 5 : v === h - 4 ? 1 : 3) - (hash3(x >> 3, v, 5) < .15 ? 1 : 0), 0, 5)]
      else if (post != null) c = beam[clamp((x === post - 3 ? 1 : x === post - 2 ? 5 : x >= post + 2 ? 1 : 3) - (hash3(x, v >> 3, 6) < .2 ? 1 : 0) - (v > h - 8 ? 1 : 0), 0, 5)]
      else if (low && v > low.h && v <= low.h + 3) c = rail[v === low.h + 3 ? 5 : v === low.h + 2 ? 3 : 1]
      else {
        const lower = low && v <= low.h
        let k = lower ? lowMat(wide, v, low.h, low) : M(wide, v, h, w)
        const S = lower ? L : R, near = post == null && w.posts?.some(q => x > q + 3 && x < q + 6)
        k += turn > .3 ? .6 : turn < -.3 ? -.6 : 0
        if (v > h - 8) k -= 1.2; else if (v > h - 12) k -= bayer(x & 3, v & 3) > .5 ? 1 : 0
        if (near) k -= 1
        if (low && v === low.h) k -= 1
        if (v <= 3 && (w.skirt ?? true)) { c = beam[v === 3 ? 4 : v === 2 ? 2 : 0] }
        else c = S[clamp(Math.round(k), 0, 5)]
      }
      p.set(x, y, c)
    }
  }
  // Where the wall steps back, its corner catches the light on one side and throws a shadow on the
  // other.
  yield
  for (let y = 0; y < H; y++) for (let x = 1; x < W; x++) {
    const n = y * W + x
    if (!top[n] || !top[n - 1] || Math.abs(foot[n] - foot[n - 1]) < 9) continue
    const c = foot[n] < foot[n - 1] ? 0 : 1
    for (let i = -1; i < 5; i++) { const o = (n + (c ? -1 - i : i)) * 4, k = i < 1 ? .5 : i < 3 ? .8 : .9; for (let q = 0; q < 3; q++) p.data[o + q] = p.data[o + q] * k }
    if (true) { const o = (n + (c ? 1 : -2)) * 4; for (let q = 0; q < 3; q++) p.data[o + q] = Math.min(255, p.data[o + q] * 1.16) }
  }
  // The way out: a gap in the front wall with a step of stone outside.
  const S = K(spec.sill || '#b9ac98'), x0 = door * T - 3, x1 = (door + 1) * T + 3, y0 = out * T + head + 2, B = K(w0(spec).beam || spec.cap || '#8a5a3c')
  for (let y = y0 - 1; y < y0 + 17; y++) for (let x = x0 - 5; x < x1 + 5; x++) {
    const inner = x >= x0 && x < x1
    if (!inner) { if (y < y0 + 9) p.set(x, y, x === x0 - 5 || x === x1 + 4 || y === y0 + 8 || y < y0 + 1 ? INK : B[x < x0 ? (x === x0 - 4 ? 5 : x === x0 - 1 ? 2 : 3) : (x === x1 ? 4 : x === x1 + 3 ? 1 : 3)]); continue }
    const b = y - y0
    p.set(x, y, b === 16 || b > 9 && (x === x0 || x === x1 - 1) ? INK : S[clamp(b < 0 ? 1 : b < 9 ? (b === 0 ? 5 : b === 8 ? 1 : 4) - (hash3(x >> 2, y >> 1, 7) < .15 ? 1 : 0) : b === 9 ? 4 : b === 15 ? 1 : 3, 0, 5)])
  }
  p.ay = head
  return { ...plan, p }
}
// Runs a painter to its end; one that is no generator has painted already.
export const drain = steps => { while (steps?.next) { const q = steps.next(); if (q.done) return q.value } }
export const paintShell = (rows, spec) => drain(shellSteps(rows, spec))
const w0 = spec => spec.wall || {}

// ---- Windows ----
// Whether pixel i, j of a window is glass, frame or neither. shape: square, arch, round.
export function paneAt(w, i, j) {
  const rim = w.rim ?? 2
  if (w.shape === 'round') { const a = Math.hypot((i + .5) / w.w - .5, (j + .5) / w.h - .5) * 2, b = Math.hypot((i + .5 - w.w / 2) / (w.w / 2 + rim), (j + .5 - w.h / 2) / (w.h / 2 + rim)); return a <= 1 ? 'glass' : b <= 1 ? 'frame' : '' }
  if (w.shape === 'arch' && j < w.w / 2) { const r = Math.hypot(i + .5 - w.w / 2, w.w / 2 - j - .5); return r <= w.w / 2 ? 'glass' : r <= w.w / 2 + rim ? 'frame' : '' }
  return i >= 0 && j >= 0 && i < w.w && j < w.h ? 'glass' : i >= -rim && j >= -rim && i < w.w + rim && j < w.h + rim ? 'frame' : ''
}
// The opening in the wall: a dark line, the frame and the sill. The glass is painted by the hour.
export function paintFrame(p, w) {
  const F = K(w.frame || '#f1e2c2'), rim = w.rim ?? 2
  for (let j = -rim - 1; j <= w.h + rim; j++) for (let i = -rim - 1; i <= w.w + rim; i++) {
    const here = paneAt(w, i, j)
    if (here === 'frame') p.set(w.x + i, w.y + j, F[j < 0 || i < 0 && j < w.h ? 5 : 2])
    else if (!here && [[1, 0], [-1, 0], [0, 1], [0, -1]].some(([a, b]) => paneAt(w, i + a, j + b))) p.set(w.x + i, w.y + j, INK)
  }
  if (w.sill === false || w.shape === 'round') return
  const y = w.y + w.h + rim
  for (let i = -5; i < w.w + 5; i++) { p.set(w.x + i, y, F[5]); p.set(w.x + i, y + 1, F[i > w.w + 2 ? 2 : 4]); p.set(w.x + i, y + 2, F[1]); p.set(w.x + i, y + 3, INK) }
}
export { INK, mod }
