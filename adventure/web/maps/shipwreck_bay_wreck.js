// The great wreck of Shipwreck Bay, broadside on the beach. Origin: the ground in the middle of the
// hatch, which is a break in her planking near the bow. She stands on the cells 28-38 of the drawing in
// server/world/maps/shipwreck_bay.py, so the hull reaches from -240 to 40 and leans a little to the south.
import { K, WOOD, DARK, GREY, STONE, CREAM, IRON, GOLD, BLEACH, clamp, hash3, bayer } from './pix.js'

const HULL = '#8f7257', TAR = '#574d4b', TEAL = '#5c8c8b', INK = '#2b2126', SAIL = '#dccdaa', ROPE = '#c3a875', SANDY = '#d3bd92', WEED = '#6f8a55'
const LEFT = -238, RIGHT = 44
// The line of the rail: lowest amidships, a high stern on the left, the bow broken off on the right.
const sheer = x => {
  if (x < -158) return -150 - (x + 158) * -.09
  const k = (x + 62) / 120, low = -104 - 17 * k * k
  return x < 6 ? low : low + (x - 6) * .42 + (hash3(x >> 2, 3, 5) - .5) * 13 + (hash3(x, 4, 5) - .5) * 5
}
const stern = y => LEFT + (y < -96 ? (y + 96) * .16 : (y + 96) * .30)   // the counter falls inwards to the keel
const bow = y => RIGHT - 4 + (-y) * .10 + (hash3(y >> 2, 7, 5) - .5) * 12
// Holes: [x, y, half width, half height]. The hatch is one, the great wound amidships another.
const HOLES = [[0, -19, 15, 24], [-98, -50, 33, 21], [-176, -25, 11, 8]]
const torn = (x, y) => {
  let best = 9
  for (const [a, b, p, q] of HOLES) best = Math.min(best, Math.hypot((x - a) / p, (y - b) / q) + (hash3((x + 300) >> 3, (y + 300) >> 2, 9) - .5) * .34)
  return best
}
// Courses of planks that follow the sheer.
const course = (x, y) => (y - sheer(clamp(x, -157, 6)) * .55) / 7.2
function planks(p) {
  const wood = K(HULL), tar = K(TAR), band = K(TEAL), weed = K(WEED), hollow = K(INK)
  for (let x = LEFT - 14; x <= RIGHT + 16; x++) {
    const top = Math.round(sheer(x)), foot = 2 + Math.round(Math.sin(x / 17) * 1.6)
    for (let y = top; y <= foot; y++) {
      if (x < stern(y) || x > bow(y)) continue
      const hole = torn(x, y)
      if (hole < 1) {
        // Inside: her ribs, and a little light from the other side.
        const rib = (x + 400 - Math.round((y + 40) * .06)) % 17, deep = clamp(Math.round(1 + hole * 1.3 - (y > -20 ? .6 : 0)), 0, 2)
        if (rib < 4 && hole > .12) p.set(x, y, K(DARK)[rib === 0 ? 3 : rib < 3 ? 2 : 1])
        else p.set(x, y, hollow[deep])
        continue
      }
      const c = course(x, y), n = Math.floor(c), f = c - n, at = x + 400 + hash3(n, 2, 3) * 90, board = Math.floor(at / 61), e = at % 61, tone = hash3(board, n, 11)
      const down = (y - top) / (foot - top), wet = y > -33 + Math.sin(x / 23) * 4
      // The side bulges: bright below the rail, dark where it turns under.
      let v = 3.5 - (down > .55 ? (down - .55) * 3.4 : 0) - (x > -8 ? .5 : 0) + (x < -200 ? .5 : 0) + (tone < .25 ? -.8 : tone > .8 ? .8 : 0)
      if (f < .15) v += .9
      else if (f > .84) v -= 1.8
      if (e < 1) v -= 1.6
      else if ((e < 4 && e > 2 || e > 57 && e < 59) && f > .4 && f < .62) v -= 1.4
      if (hash3(x >> 2, n * 5 + (f * 5 | 0), 12) < .13) v -= .7
      if (hole < 1.16) v += hash3(x, y, 13) < .5 ? 1.1 : .2
      const R = wet ? tar : c - n >= 0 && n >= -7 && n <= -6 && x > -158 ? band : wood
      // Weed and barnacles up to where the spring tides reach.
      if (y > -21 && hash3(x >> 1, y >> 1, 14) < .1 + (y + 21) * .012) { p.set(x, y, hash3(x >> 1, y >> 1, 15) < .35 ? K(CREAM)[3] : weed[hash3(x, y, 16) < .5 ? 2 : 1]); continue }
      p.set(x, y, R[clamp(Math.round(v + (bayer((x + 600) & 1023, (y + 600) & 1023) - .5) * .4), 0, 5)])
    }
  }
}
// Heavy timbers along the side.
function wale(p, dy, hex, h = 5) {
  for (let x = LEFT; x <= RIGHT + 8; x++) {
    const y = Math.round(sheer(clamp(x, -157, 6)) + dy)
    if (x < stern(y) - 2 || x > bow(y) + 1 || torn(x, y) < 1 || x > 6 && y < sheer(x)) continue
    for (let j = 0; j < h; j++) p.set(x, y + j, K(hex)[clamp((j === 0 ? 5 : j === h - 1 ? 1 : 3) - (hash3(x >> 3, j, 21) < .2 ? 1 : 0), 0, 5)])
  }
}
const post = (p, x, y, w, h, hex) => p.post(x, y, w, h, hex, .2)
// A mast with its bands, from the deck up; broken ones end in splinters.
function mast(p, x, foot, top, w, lean, snapped) {
  for (let y = foot; y >= top; y--) {
    const k = (foot - y) / (foot - top), cx = x + lean * k, q = w * (1 - k * .3), end = snapped ? top + hash3(0, 1, x + 999) * 3 : top
    for (let i = -q / 2; i <= q / 2; i++) {
      if (snapped && y < end + 13 * hash3(Math.round(i) + 20, 3, x + 999)) continue
      const u = i / q + .5
      p.set(cx + i, y, K('#9a7049')[clamp((u < .25 ? 4 : u < .55 ? 3 : u < .8 ? 2 : 1) - (hash3(Math.round(i) + 9, y >> 3, 22) < .14 ? 1 : 0), 1, 5)])
    }
    if ((foot - y) % 34 < 3) for (let i = -q / 2 - 1; i <= q / 2 + 1; i++) p.set(cx + i, y, K(IRON)[(foot - y) % 34 === 2 ? 4 : i > 1 ? 1 : 2])
  }
}
const rope = (p, x0, y0, x1, y1, sag = 0, v = 3) => { const n = Math.ceil(Math.hypot(x1 - x0, y1 - y0)); for (let i = 0; i <= n; i++) { const k = i / n; p.set(x0 + (x1 - x0) * k, y0 + (y1 - y0) * k + Math.sin(k * Math.PI) * sag, K(ROPE)[(i >> 1) % 3 ? v : v - 1]) } }
// Sailcloth between points, with its folds and the patches the village has sewn on.
function cloth(p, pts, fold, patches = []) {
  p.poly(pts, SAIL, (x, y) => { const s = Math.sin((x + y * fold) * .32); return s > .8 ? 5 : s < -.86 ? 2 : (x + 400) % 19 === 0 ? 3 : 4 })
  for (const [x, y, w, h, hex] of patches) { p.fill(x, y, w, h, hex, 3); p.fill(x, y, w, 1, hex, 4); for (let i = 0; i < w; i += 3) { p.set(x + i, y - 1, K(DARK)[3]); p.set(x + i, y + h, K(DARK)[3]) } }
}
const PORTS = [-140, -58, -30]
export const LIT = [-140, -84]   // the port where a light burns at night
function details(p) {
  // The stern: a gallery with five small panes, carved rails and a lantern.
  p.fill(-232, -143, 66, 2, GOLD, 2)
  for (let n = 0; n < 5; n++) {
    const x = -229 + n * 12
    p.fill(x, -138, 10, 16, DARK, 1); p.fill(x + 1, -137, 8, 14, '#4c6f78', n === 3 ? 1 : 2)
    if (n !== 3) { p.line(x + 2, -127, x + 7, -135, '#8fb8bc', 4); p.fill(x + 4, -137, 1, 14, DARK, 3); p.fill(x + 1, -131, 8, 1, DARK, 3) } else { p.line(x + 1, -136, x + 8, -125, BLEACH, 4, 2); p.line(x + 8, -136, x + 1, -125, BLEACH, 3, 2) }
  }
  p.plank(-234, -121, 70, 4, WOOD, 4); p.plank(-234, -147, 74, 4, WOOD, 4)
  for (let n = 0; n < 11; n++) post(p, -236 + n * 7, -160, 3, 13, WOOD)
  p.plank(-240, -163, 78, 4, '#a37d57', 4)
  // Gun ports, one of them without its lid: a round light shines there at night.
  for (const x of PORTS) {
    const y = Math.round(sheer(x)) + 27
    p.fill(x - 7, y - 6, 15, 13, DARK, 2); p.fill(x - 5, y - 4, 11, 9, INK, 0)
    if (x !== LIT[0]) { p.plank(x - 7, y - 15, 15, 8, '#7d6450', 3); p.fill(x - 4, y - 8, 2, 3, IRON, 2); p.fill(x + 3, y - 8, 2, 3, IRON, 2) }
  }
  // The rail along the waist, with gaps.
  for (let x = -156; x < 4; x += 9) { const y = Math.round(sheer(x)); if (hash3(x + 400, 2, 31) < .2) continue; post(p, x, y - 11, 3, 12, WOOD) }
  for (let x = -158; x < -2; x++) { const y = Math.round(sheer(x)) - 13; if (hash3((x + 400) >> 4, 5, 32) < .16) continue; for (let j = 0; j < 4; j++) p.set(x, y + j, K('#a37d57')[j === 0 ? 5 : j === 3 ? 1 : 3]) }
}
// The side of the hull that was mended with whatever there was: boards of other ships, a door.
function patches(p) {
  for (const [x, y, w, n, hex] of [[-216, -84, 40, 3, '#8aa0a0'], [-54, -30, 46, 3, '#b58f63'], [-150, -61, 30, 2, '#a8644f']]) for (let k = 0; k < n; k++) {
    const u = x + Math.round(hash3(k, x + 400, 41) * 8) - 4
    p.plank(u, y + k * 7, w, 6, hex, 3); p.fill(u, y + k * 7 + 6, w, 1, INK, 0); for (const a of [2, w - 4]) p.fill(u + a, y + k * 7 + 2, 2, 2, IRON, 1)
  }
}
// The hatch: planks torn away, two broad boards as a ramp and a frame of new wood round it.
function hatch(p) {
  post(p, -18, -44, 5, 44, '#a37d57'); post(p, 14, -44, 5, 44, '#a37d57'); p.plank(-21, -49, 43, 6, '#b48d62', 4)
  for (let y = -43; y < 0; y++) for (let x = -13; x < 14; x++) p.set(x, y, K(INK)[y < -34 ? 0 : y > -9 && Math.abs(x) < 10 ? 2 : 1])
  for (let k = 0; k < 4; k++) p.plank(-9, -4 - k * 5, 18, 3, WOOD, 3 - (k >> 1))   // the first steps down
  p.poly([[-15, 5], [-11, -2], [12, -2], [17, 5]], '#a98e6c', (x, y) => ((x + 40) % 8 === 0 ? 1 : y > 3 ? 2 : 4))
}
function drift(p) {   // sand blown against her
  for (let x = LEFT + 18; x <= RIGHT + 18; x++) {
    if (x > -19 && x < 20) continue
    const h = 4 + 5 * Math.sin(x / 31 + 1) + 3 * Math.sin(x / 11) + (x < -190 ? (-190 - x) * .24 : 0) + (x > 22 ? (x - 22) * .35 : 0), edge = Math.min(1, (x - LEFT - 14) / 26, (RIGHT + 21 - x) / 26)
    for (let y = 0; y < h * edge; y++) p.set(x, 3 - y, K(SANDY, { dark: .05, light: .035, shift: 4 })[clamp(Math.round(3 + (y > h * edge - 2 ? 1 : 0) - (y < 2 ? 1 : 0) + (hash3(x, y, 51) < .1 ? -1 : 0)), 1, 5)])
  }
}
export const WRECK = [330, 306, 262, 294, p => {
  // Behind the hull: masts, yards, shrouds.
  mast(p, -196, -150, -236, 9, 6, false); mast(p, -92, -98, -276, 12, 9, true); mast(p, -14, -100, -158, 11, 5, true)
  for (const [x, y] of [[-132, -106], [-118, -104], [-62, -102], [-50, -101]]) rope(p, x, y, -87, -224, 0)
  for (let k = 1; k < 9; k++) { rope(p, -132 + k * 4.7, -106 - k * 12.6, -118 + k * 3.3, -104 - k * 12.8, 0, 2); rope(p, -62 - k * 2.6, -102 - k * 12.9, -50 - k * 3.9, -101 - k * 13, 0, 2) }
  rope(p, -190, -232, -88, -238, 14); rope(p, -84, -238, -10, -156, 12)
  p.line(-138, -214, -38, -232, '#8a6340', 3, 5); p.line(-138, -217, -38, -235, '#8a6340', 4, 1)
  cloth(p, [[-134, -213], [-44, -229], [-50, -196], [-61, -160], [-73, -176], [-88, -148], [-99, -170], [-118, -154], [-126, -182]], .25, [[-112, -196, 15, 12, '#a8644f'], [-76, -206, 13, 15, '#6f9a9a']])
  p.line(-222, -204, -160, -210, '#8a6340', 3, 4)
  cloth(p, [[-218, -203], [-164, -208], [-172, -199], [-190, -197], [-206, -196]], .1)
  p.edge()
  planks(p); patches(p); wale(p, 9, '#7d6450'); wale(p, 44, '#6b574c', 4); details(p); p.edge()
  hatch(p); p.edge(); drift(p)
  // The lantern on the stern.
  post(p, -238, -184, 3, 24, IRON); p.fill(-243, -194, 13, 11, IRON, 2); p.fill(-241, -192, 9, 8, '#e6c36c', 3); p.fill(-245, -196, 17, 2, IRON, 4)
  // A nest on the yard, somebody's ladder and a line of floats.
  for (let n = 0; n < 9; n++) p.fill(-54 + hash3(n, 1, 61) * 13, -238 + hash3(n, 2, 61) * 5, 7, 1, '#a58a55', 2 + (n % 3))
  for (const dx of [0, 9]) p.line(-212 + dx, 2, -206 + dx, -78, '#b48d62', 3 + (dx ? 0 : 1), 2)
  for (let k = 0; k < 11; k++) p.plank(-211 + k * .55, -5 - k * 7, 10, 2, '#b48d62', 4)
  rope(p, -164, -120, -70, -99, 20); for (let n = 0; n < 6; n++) { const k = (n + .7) / 6.4; p.ball(-164 + 94 * k, -114 + 21 * k + Math.sin(k * Math.PI) * 20, 4, 4, ['#c8604a', '#e0c070', '#5c8c8b'][n % 3]) }
  p.edge().shadow(-92, 5, 158, 9)
}]
