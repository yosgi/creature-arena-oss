// Snorlax as big as a hill, painted in code: asleep on its back, sitting, and on its feet.
// windmill_meadow_story.js animates it. No document or window here, so it can be painted in node.
import { bayer } from '../terrain.js'
import { K, Pix, clamp } from './pix.js'

const FUR = '#3d7c88', CREAM = '#efdcae', CLAW = '#fbf4e0', SOLE = '#e2bd8a', INK = '#22303c', MOUTH = '#a83e46'
const ink = K(INK)[1]
// A curve of one colour: points per pixel along x, y = f(x).
const arc = (p, x0, x1, f, c = ink, t = 1) => { for (let x = x0; x <= x1; x++) for (let n = 0; n < t; n++) p.set(x, f(x) + n, c) }
const claws = (p, x, y, dx, dy, n = 3) => { for (let i = 0; i < n; i++) p.poly([[x + dx * i - 2, y + dy * i], [x + dx * i + 2, y + dy * i], [x + dx * i, y + dy * i - 5]], CLAW, 4) }
function foot(p, x, y, s = 1) {
  p.ball(x, y, 14 * s, 12 * s, FUR); p.ball(x, y + 1, 11 * s, 9.5 * s, CREAM, { flat: .35 }); p.ball(x, y + 3, 5.5 * s, 4.5 * s, SOLE, { flat: .5 })
  for (const d of [-7, 0, 7]) p.poly([[x + d * s - 2.4, y - 8 * s], [x + d * s + 2.4, y - 8 * s], [x + d * s, y - 14 * s]], CLAW, 4)
}
// A round limb along points [x, y, radius], shaded like the balls of the body.
function limb(p, points) {
  const R = K(FUR), box = [0, 1].map(n => [Math.min(...points.map(q => q[n] - q[2])), Math.max(...points.map(q => q[n] + q[2]))])
  for (let y = Math.floor(box[1][0]); y <= box[1][1]; y++) for (let x = Math.floor(box[0][0]); x <= box[0][1]; x++) {
    let best = 1, nx = 0, ny = 0
    for (let i = 1; i < points.length; i++) {
      const [a, b, q] = points[i - 1], [u, v, w] = points[i], k = clamp(((x - a) * (u - a) + (y - b) * (v - b)) / ((u - a) ** 2 + (v - b) ** 2 || 1), 0, 1)
      const m = q + (w - q) * k, s = (x - a - (u - a) * k) / m, t = (y - b - (v - b) * k) / m, d = s * s + t * t
      if (d < best) { best = d; nx = s; ny = t }
    }
    if (best < 1) p.set(x, y, R[clamp(Math.floor((-.5 * nx - .65 * ny + .58 * Math.sqrt(1 - best)) * 4.6 + 1.3 + (bayer(x & 1023, y & 1023) - .5) * .6), 1, 5)])
  }
}
// The face around (x, y). turn moves it to the side it looks at.
function face(p, x, y, { eyes = 'shut', mouth = 'smile', turn = 0, tilt = 0 } = {}) {
  const u = turn * 5, dy = d => d * tilt
  // Mask: two rounds for the eyes and one for the jaw.
  for (const s of [-1, 1]) p.ball(x + u + s * 9, y - 3 + dy(s * 9), 11, 9, CREAM, { flat: .55, lo: 3 })
  p.ball(x + u, y + 5, 19, 10, CREAM, { flat: .55, lo: 3 })
  for (const s of [-1, 1]) {
    const a = x + u + s * 9, b = y - 4 + dy(s * 9)
    if (eyes === 'shut') arc(p, a - 5, a + 5, q => b + 1 + ((q - a) / 5) ** 2 * -1.6, ink, 2)
    else if (eyes === 'happy') arc(p, a - 5, a + 5, q => b - 2 + ((q - a) / 5) ** 2 * 3.4, ink, 2)
    else if (eyes === 'dizzy') for (let k = -3; k <= 3; k++) { p.set(a + k, b + k, ink); p.set(a + k, b - k, ink); p.set(a + k + 1, b + k, ink); p.set(a + k + 1, b - k, ink) }
    else if (eyes === 'peek' && s < 0) arc(p, a - 5, a + 5, q => b + 1 + ((q - a) / 5) ** 2 * -1.6, ink, 2)
    else { p.ball(a, b, 4.2, 4.6, '#fffdf4', { flat: 1, lo: 4 }); p.ball(a + turn * 1.5, b + .6, 2.6, 3, INK, { flat: 0, lo: 0 }); p.set(a - 1 + turn, b - 1, [255, 255, 255]); if (eyes === 'peek') for (let q = -5; q <= 5; q++) { const lid = Math.round(-3 + q * q * .1); for (let k = -5; k < lid; k++) if (q * q / 18 + k * k / 22 < 1.1) p.set(a + q, b + k, K(CREAM)[4]); p.set(a + q, b + lid, ink); p.set(a + q, b + lid + 1, ink) } if (eyes === 'half') for (let q = -5; q <= 5; q++) for (let k = -5; k < 0; k++) p.set(a + q, b + k, K(CREAM)[3]) }
  }
  const m = x + u, n = y + 7
  if (mouth === 'smile' || mouth === 'soft') {
    // soft: the corner towards the lifted paw goes up.
    const line = q => n + 1.6 - ((q - m) / 9) ** 2 * (mouth === 'soft' && q > m ? 3.6 : 2)
    arc(p, m - 9, m + 9, line)
    for (const s of [-6, 6]) p.poly([[m + s - 2, n + 1], [m + s + 2, n + 1], [m + s, n - 4]], CLAW, 5)
    if (mouth === 'soft') arc(p, m + 4, m + 9, line)
  }
  else {
    const h = mouth === 'wide' ? 9 : mouth === 'snore' ? 5 : 3.4, w = mouth === 'wide' ? 12 : mouth === 'snore' ? 7 : 8
    p.ball(m, n + 1, w + 1, h + 1, INK, { flat: 1, lo: 0 }); p.ball(m, n + 1, w, h, MOUTH, { flat: .4 })
    if (mouth !== 'chew') p.ball(m, n + h * .6, w * .6, h * .45, '#e88a86', { flat: .5 })
    for (const s of [-1, 1]) p.poly([[m + s * w * .62 - 2, n + 1 + h * .55], [m + s * w * .62 + 2, n + 1 + h * .55], [m + s * w * .62, n - 3 + h * .4]], CLAW, 5)
  }
}
const ear = (p, x, y, s) => { p.poly([[x - 7, y + 9], [x + 7, y + 9], [x + s * 4, y - 9]], FUR, (u, v) => u < x ? 4 : 2); p.poly([[x - 3, y + 8], [x + 3, y + 8], [x + s * 3, y - 2]], '#2c5a66', 2) }

// Where hands press into the belly: dark towards the light, a bright rim on the other side.
function hollow(p, cx, cy, rx, ry) {
  const R = K(CREAM)
  for (let y = -ry; y <= ry; y++) for (let x = -rx; x <= rx; x++) {
    const nx = x / rx, ny = y / ry, d = nx * nx + ny * ny
    if (d <= 1) p.set(cx + x, cy + y, R[clamp(Math.floor(3.4 + (nx * .6 + ny * .8) * d * 2.4 - (1 - d) * 1.3 + (bayer(x & 7, y & 7) - .5) * .7), 1, 5)])
  }
}

// On its back, head to the west, feet to the east. breath 0..1 lifts the belly; roll shifts it.
export const LIE = [164, 104, 78, 94]
export function lie(breath = 0, { eyes = 'shut', mouth = breath > .5 ? 'snore' : 'smile', roll = 0, dent = null, arm = true } = {}) {
  const p = new Pix(...LIE), up = breath * 9, x = roll * 5
  p.ball(6, -20, 58, 21, FUR)                              // the back on the ground
  p.ball(8 + x, -33 - up * .5, 46, 30 + up * .5, FUR)      // the belly's fur rim
  p.ball(9 + x, -36 - up * .55, 40, 28 + up * .55, CREAM, { noise: .1, lo: 2 })
  if (dent) hollow(p, 9 + x + dent, -34, 11, 10)
  // A crease and the navel move with the breath.
  arc(p, 8 + x - 26, 8 + x + 26, q => -13 - ((q - 8 - x) / 26) ** 2 * 5, K(CREAM)[1])
  p.ball(10 + x, -27 - up * .7, 1.6, 1.2, SOLE, { lo: 1 })
  foot(p, 60 + x * .3, -15 - Math.max(0, x) * .5); foot(p, 45 + x * .3, -11 - Math.max(0, x) * .25, 1.05)
  ear(p, -66, -47, -1); ear(p, -40, -52, 1)
  p.ball(-52, -26, 24, 23, FUR)
  face(p, -52, -24, { eyes, mouth, tilt: -.12 + roll * .05, turn: .2 + roll * .28 })
  // The near arm lies across the side of the belly.
  if (arm) { p.ball(-19 + x * .4, -13 - up * .1, 20, 10, FUR); claws(p, -5 + x * .4, -13 - up * .1, 5, 1.6) }
  return p.edge(.4).shadow(4, 0, 68, 9)
}

// The same arm lifted to pat the head of whoever stands beside its cheek (PAT_AT in meadow_data.py).
// k: from its side (0) to over the head (1), up 0..1: how far it is off the hair.
// part: the arm is behind the trainer, the paw on top.
export function pat(k, up, part) {
  const p = new Pix(84, 78, 64, 64), a = -.81 * k, dx = Math.cos(a), dy = Math.sin(a), x0 = -29, y0 = -13 - up * 3
  const x = x0 + dx * 20, y = y0 + dy * 20
  limb(p, [[x0, y0, 9], [(x0 + x) / 2, (y0 + y) / 2, 10], [x, y, 9.5]])
  p.edge(.4)
  // The paw is the front end of the same picture.
  if (part === 'paw') for (let v = 0; v < p.h; v++) for (let u = 0; u < p.w; u++) if ((u - p.ax - x) * dx + (v - p.ay - y) * dy < -4) p.cut(u - p.ax, v - p.ay)
  // The claws lie on the belly at rest and bend down over the hair.
  if (k > .5) for (const d of [-5, 0, 5]) p.poly([[x + d - 1, y + 5], [x + d + 3, y + 5], [x + d + 1, y + 11 - Math.abs(d) * .3]], CLAW, 4)
  else claws(p, x + 3, y, 5, 1.6)
  return p
}

// The same arm with its paw held out to somebody who shakes it (paw_place in meadow_play.py); low: how far
// down, 7 to a hand beside its belly, 15 to somebody in front of it in the lane.
// k: from its side (0) to their hand (1), dy: up and down with it.
export function clasp(k, dy, low = 7) {
  const p = new Pix(84, 78, 64, 64), x0 = -29, y0 = -13, x = -9 + 2 * k, y = -13 + low * k + dy
  limb(p, [[x0, y0, 9.5], [(x0 + x) / 2, (y0 + y) / 2 - 1, 10], [x, y, 8.5]])
  p.edge(.4)
  claws(p, x + 3, y, 5, 1.6)
  return p
}

// Upright. sit: feet towards us; otherwise step -1, 0, 1 lifts the left or right foot.
// arms: down, belly, up, out, reach (towards the side it faces).
export const UP = [128, 128, 64, 118]
export function up({ sit = false, step = 0, eyes = 'open', mouth = 'smile', turn = 0, arms = 'down', squash = 0, back = false } = {}) {
  const p = new Pix(...UP), h = -squash * 6, u = turn * 4
  if (!sit) for (const s of [-1, 1]) { const lift = step === s ? 5 : 0; p.ball(s * 17 + u * .4, -7 - lift, 14, 8, back ? FUR : CREAM, { flat: .2 }); p.ball(s * 17 + u * .4, -12 - lift, 14, 8, FUR); if (!back) for (const d of [-6, 0, 6]) p.poly([[s * 17 + d - 2, -3 - lift], [s * 17 + d + 2, -3 - lift], [s * 17 + d, 1 - lift]], CLAW, 4) }
  const by = sit ? -36 : -42
  p.ball(0, by - h * .4, 42 + squash * 3, 36 - squash * 3, FUR)
  if (!back) p.ball(u, by + 2 - h * .4, 34 + squash * 3, 31 - squash * 3, CREAM, { noise: .1, lo: 2 })
  if (!back) p.ball(u * 1.4, by + 10, 1.6, 1.4, SOLE, { lo: 1 })
  if (sit) { foot(p, -28, -13, 1.05); foot(p, 28, -13, 1.05) }
  const hy = by - 40 - h
  ear(p, -19 + u, hy - 19, -1); ear(p, 19 + u, hy - 19, 1)
  p.ball(u * .8, hy, 27, 22, FUR)
  if (!back) face(p, u, hy + 3, { eyes, mouth, turn })
  const arm = (s, x, y, rx, ry, cx, cy, dx, dy) => { p.ball(s * x, y, rx, ry, FUR); claws(p, s * cx - s * 0, cy, s * dx, dy) }
  if (back) for (const s of [-1, 1]) p.ball(s * 40, by - 2, 10, 17, FUR)
  else if (arms === 'belly') for (const s of [-1, 1]) arm(s, 27, by - 6, 15, 10, 21, by - 2, -5, 2)
  else if (arms === 'up') for (const s of [-1, 1]) arm(s, 41, by - 36, 10, 21, 37, by - 55, 5, 1)
  else if (arms === 'out') for (const s of [-1, 1]) arm(s, 47, by - 12, 15, 9, 53, by - 14, 4, 3)
  else if (arms === 'reach') { const s = turn < 0 ? -1 : 1; arm(-s, 38, by - 2, 10, 17, 35, by + 12, 5, 0); arm(s, 48, by - 14, 17, 9, 56, by - 16, 4, 3) }
  else for (const s of [-1, 1]) arm(s, 39, by - 2, 10, 18, 35, by + 14, 5, -1)
  return p.edge(.4).shadow(0, 0, 44, 8)
}

// Background of the lullaby's picture in the journal (egg_page.js, in the page only): Snorlax sits
// wide awake between the sleepers.
const pictures = new Map()
export function lullabyPicture({ c }, w) {
  let img = pictures.get('awake')
  if (!img) {
    const p = up({ sit: true, eyes: 'open', arms: 'belly' })
    img = document.createElement('canvas')
    img.width = p.w; img.height = p.h
    img.getContext('2d').putImageData(new ImageData(p.data, p.w, p.h), 0, 0)
    pictures.set('awake', img)
  }
  c.drawImage(img, w / 2 - 58, -6, 112, 112 * img.height / img.width)
  c.font = 'bold 11px system-ui'; c.textAlign = 'center'; c.fillStyle = '#fff8cc'; c.strokeStyle = '#253342'; c.lineWidth = 2.4
  for (const [x, y, s] of [[26, 58, 'Z'], [17, 48, 'z']]) { c.strokeText(s, x, y); c.fillText(s, x, y) }
}
