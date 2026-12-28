// The five huts of Shipwreck Bay, each made from another part of a ship, in every state of the story:
// whole, burning, collapsed, charred, out, tent, frame, mend, fixed. Origin: the doorstep. bay_art.js bakes them.
import { Pix, K, WOOD, DARK, CREAM, IRON, STRAW, RED, clamp, hash3 } from './pix.js'
import { noise } from '../terrain.js'

export const SIZE = [140, 128, 70, 116]
const TAR = '#5b5150', TEAL = '#5c8c8b', RUST = '#a8644f', SAIL = '#dccdaa', NEW = '#d9b47c', COAL = '#3b3236', INK = '#2b2126', ROPE = '#c3a875', PALE = '#a99679'
const WALL = 1, ROOF = 2, EXTRA = 3
// Remembers which part of the house a pixel belongs to, so that the fire can treat roof and wall apart.
class House extends Pix {
  constructor() { super(...SIZE); this.tag = new Uint8Array(this.w * this.h); this.part = 0 }
  set(x, y, c, a, under) {
    super.set(x, y, c, a, under)
    const i = Math.round(x) + this.ax, j = Math.round(y) + this.ay
    if (!under && i >= 0 && j >= 0 && i < this.w && j < this.h) this.tag[j * this.w + i] = this.part
  }
}
// ---- Pieces ----
function boards(p, x0, y0, x1, y1, tones, seed, h = 6) {
  for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) {
    const n = Math.floor((y - y0) / h), f = (y - y0) % h, at = x + 200 + Math.floor(hash3(n, seed, 1) * 50), m = Math.floor(at / 37), R = K(tones[Math.floor(hash3(m, n, seed) * tones.length)])
    let v = f === 0 ? 4 : f === h - 1 ? 1 : 3
    if (at % 37 === 0) v = 1
    else if ((at % 37 === 2 || at % 37 === 34) && f === 2) v = 1
    if (hash3(x >> 2, y, seed + 2) < .14) v--
    if (x > x1 - 5) v--
    p.set(x, y, R[clamp(v, 0, 5)])
  }
}
function pane(p, x, y, w = 14, h = 13) {
  const part = p.part; p.part = EXTRA
  p.fill(x - 2, y - 2, w + 4, h + 4, DARK, 3); p.fill(x, y, w, h, '#486a74', 2)
  p.line(x + 2, y + h - 3, x + w - 5, y + 2, '#8fb8bc', 4); p.fill(x + (w >> 1), y, 1, h, DARK, 4); p.fill(x, y + (h >> 1), w, 1, DARK, 4); p.fill(x - 3, y + h + 2, w + 6, 2, WOOD, 4)
  p.part = part
}
function porthole(p, x, y, r = 7) { const part = p.part; p.part = EXTRA; p.ball(x, y, r, r, IRON, { flat: .3 }); p.ball(x, y, r - 2, r - 2, '#486a74', { flat: 1, lo: 2 }); p.line(x - 3, y + 2, x + 2, y - 3, '#9fc6c8', 4); for (const [a, b] of [[0, -r + 1], [0, r - 1], [-r + 1, 0], [r - 1, 0]]) p.set(x + a, y + b, K(IRON)[5]); p.part = part }
// The door is always 20 wide and 32 high, in the middle; the name plate hangs above it (plate height 42).
function door(p, hex) {
  p.fill(-13, -35, 26, 35, DARK, 1); p.fill(-10, -32, 20, 32, hex, 3)
  for (let x = -10; x < 10; x += 5) p.fill(x, -32, 1, 32, hex, 1)
  p.fill(-10, -26, 20, 3, hex, 2); p.fill(-10, -9, 20, 3, hex, 2); p.fill(-10, -32, 20, 1, hex, 5); p.fill(6, -17, 2, 4, IRON, 5)
  p.plank(-15, -38, 30, 4, WOOD, 4); p.plank(-13, -2, 26, 4, PALE, 4)
}
function barrel(p, x, y) { p.post(x - 7, y - 17, 14, 17, WOOD); p.fill(x - 7, y - 14, 14, 2, IRON, 2); p.fill(x - 7, y - 5, 14, 2, IRON, 2); p.ball(x, y - 17, 7, 2.6, '#4f8a98', { flat: 1, lo: 3 }) }
function net(p, x0, y0, x1, y1, drop) {
  for (let x = x0; x <= x1; x++) { const k = (x - x0) / (x1 - x0), top = y0 + (y1 - y0) * k + Math.sin(k * Math.PI) * 5; for (let y = 0; y < drop * (.7 + .3 * Math.sin(k * 9)); y++) if ((x + y) % 5 === 0 || (x - y + 200) % 5 === 0) p.set(x, top + y, K('#6f9a92')[3]) }
  for (let k = 0; k < 5; k++) { const u = (k + .5) / 5; p.ball(x0 + (x1 - x0) * u, y0 + (y1 - y0) * u + Math.sin(u * Math.PI) * 5, 2.4, 2.4, k % 2 ? RED : CREAM) }
}
function shingles(p, inside, hex, h = 7) {
  for (let y = -112; y < 0; y++) for (let x = -70; x < 70; x++) {
    if (!inside(x, y)) continue
    const n = Math.floor((y + 210) / h), f = (y + 210) % h, u = x + 200 + (n % 2) * 5, m = Math.floor(u / 10), R = K(typeof hex === 'string' ? hex : hex[Math.floor(hash3(m, n, 5) * hex.length)])
    p.set(x, y, R[clamp((f === 0 ? 5 : f >= h - 1 ? 1 : 3) - (u % 10 === 0 ? 2 : 0) + (hash3(m, n, 6) < .25 ? -1 : 0) - (x > 34 ? 1 : 0), 0, 5)])
  }
}
// ---- The houses ----
const HOUSES = [
  // 0: under a boat turned upside down, her keel for a ridge.
  { door: TEAL, paint(p) {
    p.part = WALL; boards(p, -47, -44, 47, 0, [PALE, '#937f66', '#b39a72'], 11); pane(p, -39, -27); porthole(p, 31, -21)
    p.part = ROOF
    for (let x = -62; x <= 64; x++) {
      const k = (x - 1) / 63, top = -84 + 34 * Math.abs(k) ** 2.6 - (k > .8 ? (k - .8) * 60 : 0), foot = -39 - 5 * k * k
      for (let y = Math.round(top); y <= foot; y++) { const u = (y - top) / (foot - top), n = Math.floor(u * 6.99), f = u * 6.99 - n; p.set(x, y, K(n === 5 ? TEAL : n === 6 ? '#8d765a' : TAR)[clamp(Math.round(4.4 - u * 2.2 + (f < .2 ? 1 : f > .82 ? -1.6 : 0) - (hash3(x >> 3, n, 8) < .2 ? 1 : 0)), 0, 5)]) }
    }
    for (let x = -50; x <= 52; x++) { const k = (x - 1) / 63, y = -88 + 34 * Math.abs(k) ** 2.6; for (let j = 0; j < 5; j++) p.set(x, y + j, K(WOOD)[j === 0 ? 5 : j > 3 ? 1 : 3]) }
    p.part = EXTRA; barrel(p, 57, 0); p.line(-60, 0, -53, -52, WOOD, 3, 2); p.line(-56, -52, -63, -60, WOOD, 4, 4)
  } },
  // 1: the captain's cabin of the great ship, set down whole on the sand.
  { door: RUST, paint(p) {
    p.part = WALL; boards(p, -50, -58, 50, 0, ['#8f7257', '#9c7f60', '#7f6650'], 21); p.fill(-52, -46, 104, 5, TEAL, 3); p.fill(-52, -46, 104, 1, TEAL, 5); p.fill(-52, -42, 104, 1, TEAL, 1)
    for (const x of [-45, -30, 18, 33]) pane(p, x, -29, 11, 16)
    p.fill(-52, -5, 38, 5, TAR, 2); p.fill(15, -5, 37, 5, TAR, 2)
    p.part = ROOF; shingles(p, (x, y) => y <= -56 && y >= -84 && Math.abs(x) < 57 - (-56 - y) * .3, ['#7f8b92', '#737f88', '#8b9598'])
    for (let n = 0; n < 13; n++) p.post(-47 + n * 7.6, -95, 3, 11, WOOD); p.plank(-50, -98, 100, 4, WOOD, 4); p.plank(-59, -58, 118, 4, WOOD, 4)
    p.part = EXTRA; p.post(-56, -100, 3, 12, IRON); p.fill(-59, -108, 9, 9, IRON, 2); p.fill(-57, -106, 5, 6, '#e6c36c', 3); net(p, 18, -54, 58, -50, 15)
  } },
  // 2: thatch of eelgrass over ship's planks, with a mast for a gable post.
  { door: '#b58a3f', paint(p) {
    p.part = WALL; boards(p, -46, -44, 46, 0, ['#a08a6b', '#b59b75', '#8a9a98'], 31); pane(p, -38, -28); pane(p, 23, -28)
    p.part = ROOF
    for (let y = -96; y <= -36; y++) for (let x = -62; x <= 62; x++) {
      const w = 16 + (y + 96) * .82, rim = -39 + Math.round(hash3(x >> 1, 1, 9) * 5)
      if (Math.abs(x) > w || y > rim) continue
      const layer = (y + 96) % 15, v = 3 + (layer < 2 ? 1 : layer > 12 ? -1.4 : 0) + (hash3(x, y >> 3, 10) - .5) * 1.8 - (x > 20 ? .6 : 0)
      p.set(x, y, K('#b3a063')[clamp(Math.round(v), 0, 5)])
    }
    for (let k = -1; k <= 1; k++) for (let i = 0; i < 10; i++) { p.line(k * 14 - 5, -97 + i * .2, k * 14 + 5, -89, ROPE, 4) }
    p.plank(-19, -98, 38, 4, DARK, 4)
    p.part = EXTRA; p.post(47, -92, 4, 92, WOOD); p.line(49, -90, 62, -78, WOOD, 3, 2); net(p, 48, -78, 66, -70, 34); barrel(p, -57, 0)
  } },
  // 3: small and steep, of driftwood, lashed together; the wheel of a ship over the door.
  { door: '#5f7f9a', paint(p) {
    p.part = WALL; boards(p, -36, -48, 36, 0, ['#a99679', '#bba688', '#96866f'], 41, 7); porthole(p, -25, -19, 6); porthole(p, 25, -19, 6)
    p.part = ROOF
    for (let y = -104; y <= -30; y++) for (let x = -58; x <= 58; x++) {
      const w = 5 + (y + 104) * .66, inner = (y + 78) * .66
      if (Math.abs(x) > w || y > -48 && Math.abs(x) < inner + 6) continue
      const s = Math.abs(x) - w + 200, m = Math.floor(s / 7), f = s % 7
      p.set(x, y, K(['#8f7b62', '#a08b6c', '#7f7466', TEAL][Math.floor(hash3(m, x > 0 ? 1 : 2, 12) * 4)])[clamp((f < 1 ? 1 : f < 3 ? 4 : 3) - (x > 0 ? 1 : 0) - (hash3(x, y >> 2, 13) < .15 ? 1 : 0), 0, 5)])
    }
    p.line(-3, -112, 5, -100, WOOD, 4, 3); p.line(4, -112, -4, -100, WOOD, 3, 3)
    p.part = EXTRA
    for (let a = 0; a < 64; a++) { const u = a / 64 * Math.PI * 2; p.set(Math.cos(u) * 9, -58 + Math.sin(u) * 9, K(WOOD)[4]); p.set(Math.cos(u) * 8, -58 + Math.sin(u) * 8, K(WOOD)[2]) }
    for (let a = 0; a < 4; a++) { const u = a * Math.PI / 4; p.line(-Math.cos(u) * 12, -58 - Math.sin(u) * 12, Math.cos(u) * 12, -58 + Math.sin(u) * 12, WOOD, 4) }
    for (let k = 0; k < 4; k++) p.plank(40, -4 - k * 5, 20, 4, [WOOD, PALE][k % 2], 3)
  } },
  // 4: on short piles above the wet flat, under a patched sail.
  { door: '#7d8f55', paint(p) {
    p.part = WALL; for (const x of [-46, -26, 22, 42]) p.post(x, -7, 5, 9, DARK)
    boards(p, -48, -48, 48, -6, ['#8d9a98', '#a99679', '#9b8468'], 51); pane(p, -39, -31); pane(p, 24, -31); p.plank(-52, -8, 104, 4, WOOD, 4)
    p.part = ROOF
    p.poly([[-62, -38], [-40, -80], [-6, -88], [38, -82], [62, -38], [40, -43], [18, -39], [-4, -44], [-26, -39], [-46, -44]], SAIL, (x, y) => { const f = (x + 200 + Math.round((y + 88) * x * .012)) % 17; return f === 0 ? 2 : f < 4 ? 5 : f > 13 ? 3 : 4 })
    for (const [x, y, w, h, hex] of [[-34, -70, 15, 12, RUST], [14, -62, 17, 13, TEAL], [-8, -80, 11, 9, '#b9a36a']]) { p.fill(x, y, w, h, hex, 3); p.fill(x, y, w, 1, hex, 5); for (let i = 0; i < w; i += 3) { p.set(x + i, y - 1, K(DARK)[3]); p.set(x + i, y + h, K(DARK)[3]) } }
    p.line(-62, -38, -66, 0, ROPE, 3); p.line(62, -38, 66, 0, ROPE, 3)
    p.part = EXTRA; p.post(-3, -102, 4, 18, WOOD); p.poly([[1, -102], [20, -98], [1, -93]], RUST, 3)
  } },
]
// ---- What the fire leaves ----
const at = (p, x, y) => ((y + p.ay) * p.w + x + p.ax)
const inkAt = (p, x, y) => { const i = x + p.ax, j = y + p.ay; return i >= 0 && j >= 0 && i < p.w && j < p.h && p.body[at(p, x, y)] ? p.tag[at(p, x, y)] || EXTRA : 0 }
const each = (p, f) => { for (let y = -p.ay; y < p.h - p.ay; y++) for (let x = -p.ax; x < p.w - p.ax; x++) { const t = inkAt(p, x, y); if (t) f(x, y, t) } }
function soot(p, x, y, k) { const o = at(p, x, y) * 4, c = K(COAL)[2], q = clamp(k, 0, 1); for (let n = 0; n < 3; n++) p.data[o + n] = p.data[o + n] * (1 - q) + c[n] * q }
// Holes with the charred rafters in them; `much` 0 to 1.
function burn(p, seed, much, wet) {
  each(p, (x, y, t) => {
    const f = noise(400 + seed, x / 17 + 9, y / 13 + 20) * .75 + noise(410 + seed, x / 5 + 30, y / 5 + 40) * .25
    if (t === ROOF && f > 1 - much * .72) {
      const rafter = (x + 200) % 15 < 3 || (y + 200) % 23 < 2
      if (rafter) p.set(x, y, K(COAL)[(x + 200) % 15 === 0 ? 4 : 2])
      else if (y < -62) p.cut(x, y)
      else p.set(x, y, K(INK)[f > 1 - much * .72 + .05 ? 0 : 1])
    } else soot(p, x, y, (t === ROOF ? .3 : .12) + much * (f - .25) * 1.5 + (y < -30 ? .12 : 0) + (wet ? .12 : 0))
  })
}
function beamAt(p, x0, y0, x1, y1, w, hex = COAL) { p.line(x0, y0, x1, y1, hex, 2, w); p.line(x0, y0 - (w >> 1), x1, y1 - (w >> 1), hex, 4) }
// Fallen in: stumps of walls, the door frame, a heap of beams. Embers glow while it burns.
function ruin(p, seed, embers) {
  each(p, (x, y, t) => {
    const top = -13 - noise(420 + seed, x / 11 + 9, 3) * 32
    if (t !== WALL || y < top) return p.cut(x, y)
    soot(p, x, y, .45 + (1 - (y - top) / 30) * .5)
  })
  p.fill(-13, -37, 4, 38, COAL, 2); p.fill(10, -31, 4, 32, COAL, 2); p.fill(-9, -31, 19, 30, INK, 1)
  for (let x = -44; x <= 46; x++) { const h = 6 + 9 * noise(430 + seed, x / 9 + 9, 4); if (Math.abs(x) > 11) for (let y = 0; y < h; y++) p.set(x, 1 - y, K(y > h - 2 ? '#8d8583' : COAL)[1 + Math.floor(hash3(x >> 1, y >> 1, seed) * 3)]) }
  const s = seed % 2 ? 1 : -1
  beamAt(p, -46 * s, -3, -8 * s, -45, 5); beamAt(p, 48 * s, 0, 13 * s, -35, 4); beamAt(p, -40 * s, -33, 22 * s, -41, 4); beamAt(p, 26 * s, 1, 42 * s, -29, 4)
  if (embers) for (let k = 0; k < 40; k++) { const x = Math.round((hash3(k, seed, 14) - .5) * 88), y = -Math.round(hash3(k, seed, 15) * 12); if (inkAt(p, x, y)) { p.set(x, y, [255, 150, 60]); p.set(x + 1, y, [255, 206, 110]) } }
}
// Put out in time: the whole house stands, dripping, with soot only along the eaves.
function saved(p, seed) {
  const marks = []
  each(p, (x, y, t) => {
    let k = 0, drip = false
    if (t === ROOF) for (let d = 1; d < 13; d++) if (inkAt(p, x, y + d) !== ROOF) { k = .8 * (1 - d / 13); drip = d === 1; break }
    if (t === WALL) for (let d = 1; d < 10; d++) if (inkAt(p, x, y - d) === ROOF) { k = .6 * (1 - d / 10); break }
    marks.push([x, y, .1 + k * clamp(noise(460 + seed, x / 9 + 30, y / 7 + 40) * 1.9 - .45, 0, 1), drip && (x + 200) % 9 === 0, t])
  })
  for (const [x, y, k] of marks) soot(p, x, y, k)
  // Water runs down the boards and off the roof.
  for (const [x, y, , drip, t] of marks) {
    if (drip) { p.set(x, y, [214, 238, 240]); p.set(x, y + 1, [150, 196, 206]) }
    else if (t !== EXTRA && (x + 200) % 11 === 3 && hash3(x, y >> 3, 470 + seed) < .3) p.set(x, y, [150, 190, 200])
  }
}
// The ruin is cleared: swept sand, what is left of the sill, and over it a tent of sailcloth to sleep in.
function tent(p, seed) {
  p.data.fill(0); p.body.fill(0)
  const rows = [[-46, 40], [-40, 47], [-49, 38], [-37, 36], [-43, 45]][seed], [l, r] = rows, m = seed % 2 ? 4 : -3, top = -58 - seed % 3 * 4, gap = 12
  for (let k = 0; k < 46; k++) { const x = -56 + hash3(k, seed, 21) * 112, y = -2 + hash3(k, seed, 22) * 6; p.set(x, y, K(COAL)[3]) }
  for (const x of [l - 7, r + 4]) p.fill(x, -4, 7, 5, '#8d8583', 3)
  // The two halves of the cloth, hung over a spar; between them it is dark, with a lamp and a blanket.
  p.poly([[m - gap, 0], [m, top + 5], [m + gap, 0]], INK, 1)
  p.fill(m - 9, -5, 18, 5, RUST, 3); p.fill(m - 9, -5, 18, 1, CREAM, 4); p.fill(m - 9, -5, 4, 3, CREAM, 3)
  p.fill(m - 1, top + 6, 1, 14, ROPE, 2); p.fill(m - 3, top + 20, 5, 6, '#ffd98a', 4)
  const fold = (x, y) => { const f = (x + 200 + Math.round((y - top) * (x - m) * .009)) % 15; return f === 0 ? 1 : f < 4 ? 5 : f > 12 ? 2 : x > m ? 3 : 4 }
  p.poly([[m - gap - 1, 0], [m, top], [m - 7, top - 1], [l - 2, -9], [l - 9, 1], [l + 14, -1]], SAIL, fold)
  p.poly([[m + gap + 1, 0], [m, top], [m + 7, top - 1], [r + 2, -9], [r + 9, 1], [r - 14, -1]], SAIL, fold)
  p.poly([[m - gap - 1, 0], [m - 1, top + 3], [m - 6, top + 26], [m - gap - 7, -2]], '#f1e6c8', 4); p.poly([[m + gap + 1, 0], [m + 1, top + 3], [m + 6, top + 26], [m + gap + 7, -2]], '#c9b88f', 3)
  const [a, b] = [[TEAL, RUST], [RUST, '#7d8f55'], ['#b9a36a', TEAL], ['#5f7f9a', RUST], [TEAL, '#b9a36a']][seed]
  for (const [x, y, w, h, hex] of [[l + 12, -23, 12, 10, a], [r - 21, -26, 13, 11, b]]) { p.fill(x, y, w, h, hex, 3); p.fill(x, y, w, 1, hex, 5); for (let i = 1; i < w; i += 3) { p.set(x + i, y - 1, K(DARK)[3]); p.set(x + i, y + h, K(DARK)[3]) } }
  p.post(m - 2, top - 9, 4, 10, WOOD); p.line(m, top - 6, l - 12, 1, ROPE, 3); p.line(m, top - 6, r + 12, 1, ROPE, 3)
}
// New posts, beams and rafters stand and one sees through them; every house keeps its own outline.
function frame(p, seed) {
  const part = new Map(); each(p, (x, y, t) => part.set(x + ',' + y, t))
  const is = (x, y, t) => part.get(x + ',' + y) === t
  for (const [at, t] of part) {
    const [x, y] = at.split(',').map(Number)
    if (t === ROOF) {
      const rim = Math.min(...[1, 2, 3].map(d => is(x, y - d, 0) || !part.has(x + ',' + (y - d)) ? d : 9)), low = !is(x, y + 3, ROOF), n = (x + 200) % 16
      if (rim < 9) p.set(x, y, K(NEW)[rim === 1 ? 5 : rim === 2 ? 3 : 1])
      else if (low) p.set(x, y, K(NEW)[is(x, y + 1, ROOF) ? 3 : 1])
      else if (n < 3) p.set(x, y, K(NEW)[n === 0 ? 5 : n === 2 ? 1 : 3])
      else if ((y + 200) % 24 < 2) p.set(x, y, K(WOOD)[(y + 200) % 24 ? 2 : 4])
      else p.cut(x, y)
    } else p.cut(x, y)
  }
  const wall = [...part].filter(([, t]) => t === WALL).map(([at]) => at.split(',').map(Number)), l = Math.min(...wall.map(q => q[0])), r = Math.max(...wall.map(q => q[0]))
  const top = x => { for (let y = -70; y < -8; y++) if (is(x, y, ROOF)) { while (is(x, y, ROOF)) y++; return y } return -40 }
  p.plank(l - 2, -5, r - l + 5, 5, NEW, 3)
  for (const x of [l, l + Math.round((r - l) * .27), l + Math.round((r - l) * .7), r - 4]) { const y = top(x + 2) - 1; p.post(x, y, 5, -y, NEW, .08) }
  p.line(l + 4, -6, l + Math.round((r - l) * .27), top(l + 4) + 6, NEW, 2, 3); p.line(r - 4, -6, l + Math.round((r - l) * .7) + 4, top(r - 5) + 6, NEW, 2, 3)
  // The first boards of the wall, a coil of rope, a ladder.
  const q = seed % 2 ? r - 25 : l + 4
  for (let k = 0; k < 2 + seed % 2; k++) p.plank(q, -11 - k * 6, 21, 5, NEW, 4)
  p.ball(seed % 2 ? l + 14 : r - 13, -8, 6, 3.4, ROPE); p.ball(seed % 2 ? l + 14 : r - 13, -8, 2.4, 1.2, DARK, { flat: 1, lo: 1 })
  const s = seed % 2 ? -1 : 1
  for (const dx of [0, 9]) p.line(22 * s + dx, 3, 27 * s + dx, -60, WOOD, dx ? 2 : 4, 2)
  for (let k = 0; k < 9; k++) p.plank(23 * s + k * .6 * s, -4 - k * 7, 10, 2, WOOD, 4)
}
// New rafters stand, half of them are boarded over again.
function mend(p, seed) {
  each(p, (x, y, t) => {
    if (t === WALL && noise(440 + seed, x / 14 + 9, y / 7 + 20) > .56) { const f = (y + 200) % 6; p.set(x, y, K(NEW)[f === 0 ? 4 : f === 5 ? 1 : 3]) }
    if (t !== ROOF || x < -14 + (y % 14)) return t === ROOF && p.set(x, y, K(NEW)[(y + 200) % 7 === 0 ? 5 : (y + 200) % 7 === 6 ? 1 : (x + 200 + (y >> 2) * 7) % 31 === 0 ? 1 : 3])
    if ((x + 200) % 15 < 4) p.set(x, y, K(NEW)[(x + 200) % 15 === 0 ? 5 : (x + 200) % 15 === 3 ? 1 : 3])
    else if ((y + 200) % 21 < 3) p.set(x, y, K(NEW)[(y + 200) % 21 === 0 ? 4 : 2])
    else if (y > -58) p.set(x, y, K(INK)[2]); else p.cut(x, y)
  })
  // A ladder against the eaves.
  p.part = EXTRA; for (const dx of [0, 9]) p.line(26 + dx, 2, 32 + dx, -62, WOOD, dx ? 2 : 4, 2); for (let k = 0; k < 9; k++) p.plank(27 + k * .65, -5 - k * 7, 10, 2, WOOD, 4)
}
// Whole again: the same house, mended with fresh boards, straw or cloth, and something bright by the door.
const FRESH = [NEW, NEW, '#dcc26a', NEW, '#f1e6c8']
function fixed(p, seed) {
  each(p, (x, y, t) => {
    if (t === EXTRA || t === WALL && Math.abs(x) < 16) return
    const roof = t === ROOF, tall = roof && seed % 2 === 0 && seed ? 15 : 7, wide = tall > 7 ? 21 : 26, f = (y + 200) % tall, e = (x + 200) % wide
    if (hash3((x + 200) / wide | 0, (y + 200) / tall | 0, 450 + seed) >= (roof ? .26 : .17)) return
    const straw = roof && seed === 2, cloth = roof && seed === 4
    const v = straw ? 3 + (hash3(x, y >> 3, 17) - .5) * 2 : cloth ? (f === 0 || e === 0 || f === tall - 1 ? (x + y) % 3 ? 2 : 4 : 4) : f === 0 ? 5 : f === 6 || e === 0 ? 1 : 3
    p.set(x, y, K(roof ? FRESH[seed] : NEW)[clamp(Math.round(v), 0, 5)])
  })
}
function pots(p, seed) { for (const s of [-1, 1]) { p.fill(s * 19 - 4, -6, 9, 7, RUST, 3); p.fill(s * 19 - 5, -7, 11, 2, RUST, 4); for (let k = 0; k < 6; k++) p.ball(s * 19 + (k % 3 - 1) * 3, -9 - (k >> 1) * 2, 2, 2, k % 2 ? '#6f9a4f' : ['#e9b84a', '#e8857a', '#f3e7cf', '#8fb0d8', '#e58fae'][seed]) } }
// The houses that have fallen in by the end of the fire (DAMAGE in server/stories/bay_data.py): once it is out
// they stay ruins. The others keep their walls.
const FELL = [0, 1, 3]
export function paintHut(n, state) {
  const p = new House(), h = HOUSES[n]
  h.paint(p); p.part = EXTRA
  if (state === 'collapsed' || state === 'out' && FELL.includes(n)) { ruin(p, n + 3, state === 'collapsed'); return p.edge().shadow(1, 1, 56, 7) }
  if (state === 'tent') { tent(p, n); return p.edge().shadow(1, 1, 58, 6) }
  if (state === 'frame') { frame(p, n); return p.edge().shadow(1, 1, 54, 6) }
  if (state === 'mend') mend(p, n)
  if (state === 'fixed') fixed(p, n)
  door(p, h.door)
  if (state === 'fixed') pots(p, n)
  if (state === 'saved') saved(p, n)
  if (state === 'burning') burn(p, n, .45)
  if (state === 'charred' || state === 'out') burn(p, n, .8, state === 'out')
  return p.edge().shadow(1, 1, 56, 7)
}
