// The windmill on its hill, the ruin of the older one, and the small wind pumps.
import { Pix, K, clamp, hash3, WOOD, DARK, CREAM, RED, STONE, IRON, LEAF, GOLD } from './pix.js'
import { sprite, step, wind, TAU } from './windmill_meadow_art.js'

const PLASTER = '#e9dcc0', SHINGLE = '#b5563c', CLOTH = '#f7ead0', LIT = '#ffe08a'
const HUB = [0, -134], ARM = 72

// Rubble: courses of stones of different length with a light upper and a dark lower edge.
function masonry(p, y0, y1, left, right, hex, light) {
  for (let y = y0; y < y1; y++) {
    const a = left(y), b = right(y), course = Math.floor((y - y0) / 7), row = (y - y0) % 7
    for (let x = Math.round(a); x <= b; x++) {
      const u = (x - a) / (b - a), shift = course * 9 + 40, stone = Math.floor((x + shift) / 13), col = (x + shift) % 13
      let k = light(u) + (hash3(stone, course, 3) - .5) * 1.5
      if (row === 0) k += .7
      if (row === 6 || col === 0) k = 1.1
      p.set(x, y, K(hex)[clamp(Math.round(k), 0, 5)])
    }
  }
}
const facet = u => u < .24 ? 4.3 : u < .66 ? 3.5 : 2.2

function window_(p, x, y, w, h, frame = WOOD) {
  p.fill(x - 2, y - 2, w + 4, h + 4, frame, 2); p.fill(x - 2, y - 2, w + 4, 1, frame, 5)
  p.fill(x, y, w, h, '#5d86a0', 3); p.fill(x, y, w, 2, '#5d86a0', 1); p.line(x + 1, y + h - 2, x + w - 2, y + 2, '#5d86a0', 5)
  p.fill(x + (w >> 1), y, 1, h, frame, 4); p.fill(x, y + (h >> 1), w, 1, frame, 4)
  p.fill(x - 3, y + h + 2, w + 6, 2, STONE, 4)
}

export const mill = [168, 214, 84, 200, p => {
  // Stone ground floor, eight-sided, wider at the foot.
  const half = y => y > -50 ? 47 + (y + 50) * .1 : 39 - (-50 - y) * .165
  masonry(p, -50, 1, y => -half(y), half, '#a79a88', facet)
  for (const s of [-1, 1]) for (let y = -50; y < 1; y++) p.set(s * half(y) * (s < 0 ? .52 : .34), y, K('#a79a88')[s < 0 ? 4 : 2])
  // Whitewashed boards up to the cap; weathered at the edges of the facets.
  for (let y = -128; y < -50; y++) {
    const q = half(y)
    for (let x = Math.round(-q); x <= q; x++) {
      const u = (x + q) / (2 * q)
      let k = facet(u) + .5
      if (mod7(y) === 0) k -= 1.2
      if (hash3(x >> 1, Math.floor(y / 7), 9) < .1) k -= .7
      if (Math.abs(u - .24) < .012 || Math.abs(u - .66) < .012) k -= .8
      if (y < -122) k -= 1.4  // shade of the cap
      p.set(x, y, K(PLASTER)[clamp(Math.round(k), 1, 5)])
    }
  }
  // The cap turns with the wind: a rounded roof of red shingles on a wooden ring.
  p.plank(-33, -131, 66, 5, WOOD, 3)
  for (let y = -160; y < -130; y++) {
    const k = (y + 160) / 30, q = 34 * Math.sqrt(Math.min(1, 1 - (1 - k) ** 2.4)) + 1
    for (let x = Math.round(-q); x <= q; x++) {
      const u = (x + q) / (2 * q), row = mod(y, 5), seam = mod(x + Math.floor(y / 5) * 4, 8) === 0
      p.set(x, y, K(SHINGLE)[clamp(Math.round((u < .3 ? 4.3 : u < .7 ? 3.3 : 2) + (k < .2 ? .6 : 0) - (row === 4 || seam ? 1.1 : 0)), 0, 5)])
    }
  }
  p.post(-2, -168, 4, 9, WOOD); p.ball(0, -169, 3, 3, GOLD)
  p.fill(-9, -146, 18, 14, WOOD, 2); p.fill(-9, -146, 18, 1, WOOD, 4)  // the opening of the axle
  // The gallery all around, on braces.
  for (const x of [-46, -30, -12, 10, 28, 44]) p.line(x, -52, x * .82, -39, DARK, 2, 3)
  p.plank(-56, -57, 113, 6, WOOD, 4); p.fill(-56, -52, 113, 2, WOOD, 1)
  for (let x = -55; x <= 56; x += 11) { p.post(x - 1, -72, 3, 15, WOOD, .1) }
  p.plank(-57, -74, 115, 3, WOOD, 4); p.fill(-56, -66, 113, 1, WOOD, 3)
  // Windows, door, hoist, ivy.
  window_(p, -23, -103, 11, 13); window_(p, 11, -91, 11, 13); window_(p, -40, -36, 11, 14); window_(p, 28, -36, 11, 14)
  p.fill(-41, -21, 14, 4, WOOD, 3); p.fill(27, -21, 14, 4, WOOD, 3)
  for (let n = 0; n < 6; n++) { p.ball(-39 + n * 2.2, -22, 2, 2, n % 2 ? RED : GOLD); p.ball(29 + n * 2.2, -22, 2, 2, n % 2 ? '#f2b0c4' : RED) }
  for (let y = -40; y < 1; y++) for (let x = -17; x <= 17; x++) if (y > -27 || (x / 17.5) ** 2 + ((y + 25) / 15.5) ** 2 < 1) p.set(x, y, K(STONE)[clamp(Math.round(4.4 - (x + 17) / 14 - (hash3(x >> 2, y >> 2, 8) < .2 ? 1 : 0)), 1, 5)])
  for (let y = -36; y < 1; y++) for (let x = -12; x <= 12; x++) if (y > -24 || (x / 12.6) ** 2 + ((y + 23) / 12.5) ** 2 < 1) p.set(x, y, K('#8d4a35')[x === 0 ? 0 : mod(x + 12, 6) === 0 ? 1 : x < -4 ? 4 : x < 6 ? 3 : 2])
  for (const y of [-27, -9]) p.fill(-11, y, 22, 2, IRON, 2)
  p.ball(5, -16, 1.6, 1.6, GOLD); p.fill(-15, -1, 31, 3, STONE, 4)
  p.leaves([[-48, -5, 8], [-41, -5, 6], [-48, -13, 7], [-45, -20, 6], [-48, -27, 6], [-46, -34, 5], [-50, -40, 5], [-47, -46, 4]], LEAF, 13)
  p.leaves([[47, -4, 7], [41, -3, 5], [46, -11, 5], [48, -17, 4]], LEAF, 17)
  p.edge().shadow(6, 1, 62, 11)
}]
const mod = (a, n) => ((a % n) + n) % n
const mod7 = y => mod(y, 7)

// One arm: a tapering spar with a ladder of laths and the cloth on its trailing side.
const arm = torn => () => {
  const p = new Pix(30, ARM + 8, 6, 4)
  for (let y = 12; y < ARM; y++) for (let x = 2; x < 19; x++) {
    if (torn && (y > 34 && hash3(x >> 2, y >> 2, 6) < .55 || y > 58)) continue
    const lath = (y - 12) % 9 === 0 || x === 18
    p.set(x, y, lath ? K(WOOD)[3] : K(CLOTH)[clamp(Math.round(4.6 - (x - 2) / 14 - ((y - 12) % 9 < 2 ? 1 : 0)), 2, 5)])
  }
  if (torn) for (let y = 12; y < ARM; y += 9) p.fill(2, y, 16, 1, WOOD, 3)
  for (let y = 0; y < ARM + 2; y++) for (let x = -1; x <= 2; x++) p.set(x, y, K(DARK)[x < 0 ? 4 : x < 2 ? 3 : 1])
  return p.edge()
}
// The four sails, turned by the angle a.
function sails(c, t, u, v, a, size = 1, torn = 0) {
  const p = sprite('sail' + torn, t, arm(torn))
  if (!p) return
  c.save(); c.translate(u, v); c.scale(size, size); c.rotate(a)
  c.imageSmoothingEnabled = true
  for (let n = 0; n < 4; n++) { c.rotate(TAU / 4); c.drawImage(p.canvas, -p.ax, -p.ay) }
  c.imageSmoothingEnabled = false
  c.restore()
}

// Pulling the rope brakes the sails; let go, they catch up with a cloud of flour. scene() of the
// map notes the last pull here, because houses do not get the things to do.
const clock = () => (globalThis.performance?.now() ?? 0) / 1000
export const rope = { at: -99, pulled(ago) { this.at = clock() - ago }, get ago() { return clock() - this.at } }
// One angle for the sails outside and the wheels inside (rooms/windmill.js), so that both go on
// together, also when the two of a shared screen are on either side of the door.
const works = {}
export function milling() {
  const t = clock(), dt = step(works, t), pull = rope.ago
  const goal = pull < 2.4 ? 0 : pull < 7 ? 2.6 : .5 + wind(876, 480, t) * .35
  works.speed = (works.speed ?? .6) + (goal - (works.speed ?? .6)) * Math.min(1, dt * (pull < 2.4 ? 3 : 1.4))
  milling.speed = works.speed
  return works.turn = (works.turn || 0) + works.speed * dt
}
export const MILL = {
  paint: mill, tall: [44, 168], plate: [52, 'red'],
  lamps: [[-20, -30, 58, '#ffd08a'], [-17, -96, 40, LIT], [17, -84, 40, LIT], [-34, -29, 36, LIT], [34, -29, 36, LIT]],
  live({ art, c, t, dark }, u, v) {
    const pull = rope.ago, turn = milling()
    if (dark > .1) {
      c.save(); c.globalAlpha *= Math.min(1, dark * 1.4)
      for (const [x, y, w, h] of [[-23, -103, 11, 13], [11, -91, 11, 13], [-40, -36, 11, 14], [28, -36, 11, 14]]) { art.rect(u + x, v + y, w, h, LIT); art.rect(u + x + 5, v + y, 1, h, '#a8683a'); art.rect(u + x, v + y + (h >> 1), w, 1, '#a8683a') }
      c.restore()
    }
    sails(c, t, u + HUB[0], v + HUB[1], turn)
    art.oval(u, v + HUB[1], 7, 7, '#4a3028'); art.oval(u - 1, v + HUB[1] - 1, 5, 5, '#a5673c'); art.oval(u - 2, v + HUB[1] - 2, 2, 2, '#f0c98a')
    // A lantern swings from the gallery beside the door.
    const a = Math.sin(t * 1.9) * (.12 + wind(u, v, t) * .25), x = u - 24 + Math.sin(a) * 13, y = v - 50 + Math.cos(a) * 13
    art.line(u - 24, v - 51, x, y, '#4a3028', 1); art.rect(x - 3, y, 7, 8, '#4a3a3a'); art.rect(x - 2, y + 1, 5, 6, dark > .1 ? '#ffd873' : '#d9c79a')
    if (dark > .1) art.glow(x + .5, y + 4, 17 + Math.sin(t * 5), '#ffcf7a88')
    // Flour drifts out of the door when the stones run fast.
    if (pull > 2.4 && pull < 8) for (let i = 0; i < 12; i++) { const k = (t * .55 + i / 12) % 1; art.oval(u - 4 + k * 46 + Math.sin(i * 3) * 6, v - 10 - k * 26 + Math.sin(i * 5) * 7, 3 + k * 6, 2 + k * 4, `rgba(255,250,236,${.5 * (1 - k)})`) }
  },
}

// ---- The ruin in the big field ----
export const oldmill = [120, 134, 60, 124, p => {
  const top = x => -88 + Math.abs(x + 6) * .5 + (hash3(x >> 2, 2, 5) - .5) * 15, half = y => 34 + (y + 80) * .09
  for (let y = -104; y < 1; y++) for (let x = -44; x <= 44; x++) {
    const q = half(y)
    if (Math.abs(x) > q || y < top(x)) continue
    const u = (x + q) / (2 * q), course = Math.floor(y / 7), stone = Math.floor((x + course * 9 + 90) / 13), edge = mod(y, 7) === 0 || (x + course * 9 + 90) % 13 === 0
    p.set(x, y, K('#978f84')[clamp(Math.round(facet(u) - .4 + (hash3(stone, course, 6) - .5) * 1.7 - (edge ? 1.4 : 0) + (y < top(x) + 3 ? 1 : 0)), 0, 5)])
  }
  for (let y = -28; y < 1; y++) for (let x = -10; x <= 10; x++) if (y > -18 || (x / 10.5) ** 2 + ((y + 18) / 10.5) ** 2 < 1) p.set(x, y, K('#4a3a3a')[y > -4 ? 2 : 1])
  p.fill(12, -58, 10, 13, '#4a3a3a', 1); p.line(-12, -2, 9, -22, WOOD, 3, 3)
  p.leaves([[-38, -6, 9], [-31, -4, 7], [-37, -16, 8], [-33, -25, 7], [-38, -33, 7], [-34, -42, 6], [-29, -49, 5], [-34, -56, 5]], '#5d8f45', 31); p.leaves([[34, -5, 8], [27, -4, 6], [36, -14, 6], [34, -21, 4]], '#5d8f45', 12)
  p.line(-3, -76, 6, -104, DARK, 3, 4)
  p.edge().shadow(4, 1, 46, 9)
  for (const [x, y, r] of [[-46, -1, 6], [41, 1, 5], [48, -1, 4]]) p.ball(x, y - 3, r, r * .75, '#978f84', { noise: .6 })
}]
export function oldmillLive({ c, t, art }, u, v, o) {
  const dt = step(o, t)
  o.turn = (o.turn ?? .4) + dt * (.07 + wind(u, v, t) * .1)
  sails(c, t, u + 4, v - 98, o.turn, .74, 1)
  art.oval(u + 4, v - 98, 4, 4, '#4a3028')
}

// ---- A wind pump on a wooden tower: many small blades and a tail that points away from the wind ----
export const oldpump = [74, 104, 34, 96, p => {
  p.line(-15, 0, -4, -70, WOOD, 3, 3); p.line(15, 0, 5, -70, WOOD, 2, 3); p.line(-2, -2, 0, -70, DARK, 2, 2)
  for (const [y, w] of [[-14, 13], [-32, 10], [-50, 7]]) { p.plank(-w, y, w * 2, 3, WOOD, 4); p.line(-w, y, w - 2, y - 16, WOOD, 1, 1) }
  p.plank(-7, -72, 15, 4, WOOD, 4)
  p.line(2, -76, 24, -78, IRON, 3, 2); p.poly([[20, -86], [33, -89], [33, -69], [20, -72]], RED, x => x < 24 ? 4 : 3); p.fill(24, -80, 6, 3, CREAM, 4)
  p.post(-24, -13, 14, 13, WOOD, .2); p.ball(-17, -13, 7, 2.5, '#58a8c4', { flat: .8 }); p.line(-2, -20, -12, -17, IRON, 3, 2)
  p.edge().shadow(1, 1, 20, 5)
}]
const wheel = f => () => {
  const p = new Pix(46, 46, 23, 23)
  for (let n = 0; n < 12; n++) {
    const a = (n + f / 4) * TAU / 12, q = (r, d) => [Math.cos(a + d) * r, Math.sin(a + d) * r]
    p.poly([q(6, -.1), q(19, -.13), q(19, .1), q(6, .16)], n % 6 ? CREAM : RED, n < 3 || n > 9 ? 3 : 4)
  }
  p.ball(0, 0, 3.4, 3.4, IRON)
  return p.edge()
}
export function oldpumpLive({ c, t, art }, u, v, o) {
  const dt = step(o, t)
  o.turn = (o.turn || u) + dt * (3 + wind(u, v, t) * 13)
  const f = Math.floor(o.turn) % 4, p = sprite('pump' + f, t, wheel(f))
  if (p) c.drawImage(p.canvas, Math.round(u - 1 - p.ax), Math.round(v - 76 - p.ay))
  // Water falls into the trough with every stroke.
  const k = (o.turn / 9) % 1
  if (k < .5) art.rect(u - 14, v - 16 + k * 8, 2, 4, '#bfeaf5')
}
