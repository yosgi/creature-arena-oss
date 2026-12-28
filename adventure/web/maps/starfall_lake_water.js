// The water of Starfall Lake. At night the sky lies in it, star by star, and now and then one falls. While the lake is
// angry (trip.lake.water is 'dark') there are no stars: dark patches drift, rings close instead of opening and drops
// rise back out of them. Only open water in view is touched, nothing is allocated for the rest.
import { hash3 } from './pix.js'

const T = 24, HUES = ['#fffdf0', '#cfe4ff', '#ffe9b8', '#d9d2ff']
const wet = (rows, x, y) => rows[y]?.[x] === '~'
// Water on all sides, so that nothing is drawn over a bank or a plank.
const open = (rows, x, y) => { for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) if (!wet(rows, x + i, y + j)) return false; return true }

function inView({ view, rows }, visit) {
  const x0 = Math.max(0, Math.floor(view.x / T)), x1 = Math.min(rows[0].length - 1, Math.floor((view.x + view.w) / T))
  const y0 = Math.max(0, Math.floor(view.y / T)), y1 = Math.min(rows.length - 1, Math.floor((view.y + view.h) / T))
  for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) if (wet(rows, x, y)) visit(x, y)
}

// Up to five stars a cell, thickest in the middle of the lake. Each blinks in its own time and is broken by the ripples.
// The light of the night is laid over them afterwards, so they are painted larger and brighter than they look.
function stars(E, k) {
  const { art, c, t, rows } = E
  c.save()
  inView(E, (x, y) => {
    const deep = open(rows, x, y)
    for (let n = 0; n < (deep ? 5 : 2); n++) {
      const h = hash3(x, y, 401 + n)
      if (h > (deep ? .6 : .4)) continue
      const blink = .5 + .5 * Math.sin(t * (1 + h * 3) + h * 90), u = Math.round(x * T + 4 + hash3(x, y, 411 + n) * 16 + Math.sin(t * .9 + y) * .8), v = Math.round(y * T + 4 + hash3(x, y, 421 + n) * 16)
      const hue = HUES[Math.floor(h * 97) % 4], big = deep && h < .07, size = big ? 3 : h < .32 ? 2 : 1
      c.globalAlpha = k * (.6 + .4 * blink)
      art.rect(u, v, size, size, hue)
      if (big) { const r = 3 + Math.round(blink * 3); art.rect(u - r, v + 1, r * 2 + 3, 1, hue); art.rect(u + 1, v - r, 1, r * 2 + 3, hue); art.glow(u + 1, v + 1, 9 + blink * 5, '#cfe0ff66') }
      // The ripples draw its image out downwards.
      else if (size > 1) { c.globalAlpha *= .45; art.rect(u + Math.round(Math.sin(t * 2 + h * 50)), v + 4, 2, 1, hue); art.rect(u, v + 7, 1, 1, hue) }
    }
  })
  c.restore()
}
// A star that falls: its image crosses the water, and where it ends the lake lights up in rings.
const EVERY = 17, FALL = 1.1
function falling({ art, c, t, rows }, k) {
  const n = Math.floor(t / EVERY), age = t - n * EVERY, x = 14 + hash3(n, 1, 431) * 30, y = 12 + hash3(n, 2, 431) * 6
  if (age > 4 || !open(rows, Math.floor(x), Math.floor(y))) return
  const u = x * T, v = y * T, q = Math.min(1, age / FALL)
  c.save()
  if (q < 1) for (let i = 0; i < 14; i++) { const s = q - i * .018; if (s > 0) { c.globalAlpha = k * (1 - i / 14); art.rect(Math.round(u + (1 - s) * 96), Math.round(v - (1 - s) * 40), i < 2 ? 2 : 1, i < 2 ? 2 : 1, '#fffbe6') } }
  else for (let r = 0; r < 3; r++) {
    const s = (age - FALL) - r * .4
    if (s < 0 || s > 2) continue
    c.globalAlpha = k * .7 * (1 - s / 2); c.strokeStyle = '#ffeebb'; c.lineWidth = 1; c.beginPath(); c.ellipse(u, v, 3 + s * 17, 1.5 + s * 8, 0, 0, 7); c.stroke()
  }
  c.restore()
}
function angry(E) {
  const { art, c, t, rows } = E
  c.save()
  // First all of it loses its colour. One path for all cells, so that nothing is laid over itself; in many
  // thin layers, each a little smaller, so that the rim is soft.
  c.fillStyle = '#1b2a48'
  for (let n = 0; n < 7; n++) {
    const rx = 35 - n * 3, ry = 32 - n * 2.6
    c.globalAlpha = .125
    c.beginPath()
    inView(E, (x, y) => { if (open(rows, x, y)) { const u = x * T + 12, v = y * T + 12; c.moveTo(u + rx, v); c.ellipse(u, v, rx, ry, 0, 0, 7) } })
    c.fill()
  }
  inView(E, (x, y) => {
    if (!open(rows, x, y)) return
    const h = hash3(x, y, 441), u = x * T + 12, v = y * T + 12
    // Long dark streaks that drift, each of three thin ovals, so that none has a hard rim.
    if (h < .2) for (let n = 0; n < 3; n++) { c.globalAlpha = .1; art.oval(u + Math.sin(t * .23 + h * 60) * 12, v + Math.cos(t * .19 + h * 30) * 3, 34 - n * 9, 7 - n * 2, '#101b33') }
    if (h < .86) return
    // Backwards: the ring closes, and out of its middle the drop goes up and is gone.
    const s = (t * .42 + h * 53) % 1, a = u + (h - .93) * 90, b = v + (hash3(x, y, 442) - .5) * 12
    if (s < .6) { const q = s / .6; c.globalAlpha = .25 + .5 * q; c.strokeStyle = '#b9cfe6'; c.lineWidth = 1; c.beginPath(); c.ellipse(a, b, 13 * (1 - q) + 1, 6 * (1 - q) + .5, 0, 0, 7); c.stroke() }
    else { const q = (s - .6) / .4; c.globalAlpha = .9 * (1 - q * q); art.rect(Math.round(a), Math.round(b - 3 - q * 30), 2, 4, '#d5e6f5'); art.rect(Math.round(a), Math.round(b - 4 - q * 30), 1, 1, '#ffffff') }
  })
  c.restore()
}
export const isDark = trip => trip?.lake?.water === 'dark'
export function water(E) {
  const night = Math.max(0, Math.min(1, ((E.dark ?? 0) - .35) / .5))
  E.objects.push([-4, () => { if (isDark(E.trip)) angry(E); else if (night > .02) { stars(E, night); falling(E, night) } }])
}
