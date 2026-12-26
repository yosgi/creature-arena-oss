// The fog of the Misty Woods, drawn over the finished picture. It is put together in a tiny picture,
// one pixel for eight of the map, and laid over the view in a single stretched draw: soft by itself
// and cheap at any size. Two layers of baked noise drift through it, anchored to the ground, and
// around people, lamps and ringing bells it opens. Nothing is allocated per frame.
import { hash3 } from './pix.js'

const CELL = 8, SIZE = 128, HOLE = 32
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v)), ease = k => k * k * (3 - 2 * k)
const canvasOf = (w, h) => { const c = document.createElement('canvas'); c.width = w; c.height = h; return c }

// Smooth noise that repeats at its edges, 0 to 1.
export function noiseAt(x, y, seed = 1) {
  let sum = 0, all = 0
  for (const [cells, weight] of [[4, 1], [8, .55], [16, .28]]) {
    const u = x / SIZE * cells, v = y / SIZE * cells, i = Math.floor(u), j = Math.floor(v), a = ease(u - i), b = ease(v - j)
    const at = (p, q) => hash3((p % cells + cells) % cells, (q % cells + cells) % cells, seed + cells)
    sum += weight * ((at(i, j) * (1 - a) + at(i + 1, j) * a) * (1 - b) + (at(i, j + 1) * (1 - a) + at(i + 1, j + 1) * a) * b)
    all += weight
  }
  return sum / all
}
let banks = null, hole = null, copies = 0
// `wide` cells have to fit into one draw from any starting point: two draws side by side would show
// their common edge as a line, because the edge of a picture at half a cell is half transparent.
function bake(wide) {
  copies = Math.ceil(wide / SIZE) + 1
  banks = [1, 2].map(seed => {
    const c = canvasOf(SIZE, SIZE), g = c.getContext('2d'), image = g.createImageData(SIZE, SIZE)
    for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) { const n = (y * SIZE + x) * 4; image.data[n] = image.data[n + 1] = image.data[n + 2] = 255; image.data[n + 3] = 255 * ease(clamp((noiseAt(x, y, seed) - .3) / .42)) }
    const all = canvasOf(SIZE * copies, SIZE * copies), to = all.getContext('2d')
    for (let j = 0; j < copies; j++) for (let i = 0; i < copies; i++) to.putImageData(image, i * SIZE, j * SIZE)
    return all
  })
  hole = canvasOf(HOLE * 2, HOLE * 2)
  const g = hole.getContext('2d'), q = g.createRadialGradient(HOLE, HOLE, 0, HOLE, HOLE, HOLE)
  for (let i = 0; i <= 8; i++) q.addColorStop(i / 8, `rgba(0,0,0,${((1 - (i / 8) ** 2) ** 1.6).toFixed(3)})`)
  g.fillStyle = q; g.fillRect(0, 0, HOLE * 2, HOLE * 2)
}

// How thick it lies: [everywhere, in the banks, how far a trainer sees]. 2 while the two are apart, 1
// while the fog is at home here, 0 where it has run out.
export const THICK = { 0: [.05, .42, 128], 1: [.16, .56, 118], 2: [.975, .6, 138] }
const DAY = [220, 232, 234], DUSK = [198, 190, 212], NIGHT = [104, 124, 152]
export function hue(minutes) {
  const h = minutes / 60, night = clamp(Math.abs(h - 12.5) - 6, 0, 1.6) / 1.6, dusk = clamp(1 - Math.abs(Math.abs(h - 12.2) - 5.9) / 1.1)
  return DAY.map((v, i) => { const w = v + (DUSK[i] - v) * dusk * .8; return Math.round(w + (NIGHT[i] - w) * ease(night)) })
}

// opens: [x, y, radius, strength] in map pixels. slot keeps the pictures of two cameras apart.
const slots = new Map(), level = new Map()
export function fog(c, view, { t, thick = 1, minutes = 720, opens = [], slot = 0 }) {
  const w = Math.ceil(view.w / CELL) + 3, h = Math.ceil(view.h / CELL) + 3
  if (!banks || Math.max(w, h) + 2 > (copies - 1) * SIZE) bake(Math.max(w, h, 100) + 2)
  let s = slots.get(slot)
  if (!s || s.width !== w || s.height !== h) slots.set(slot, s = canvasOf(w, h))
  // It thickens and thins out over seconds, never at once.
  const goal = THICK[thick] || THICK[0], old = level.get(slot), dt = old ? clamp(t - old.t, 0, .1) : 0
  const now = old && t >= old.t && t - old.t < 5 ? old : { v: [...goal], t }
  now.v.forEach((v, i) => { now.v[i] = v + (goal[i] - v) * Math.min(1, dt * .9) })
  now.t = t; level.set(slot, now)
  const [base, bank, sight] = now.v, g = s.getContext('2d')
  // Whole cells of the ground, so that the fog stays where it is while the camera moves.
  const x0 = Math.floor(view.x / CELL) - 1, y0 = Math.floor(view.y / CELL) - 1
  g.globalCompositeOperation = 'source-over'
  g.globalAlpha = 1; g.clearRect(0, 0, w, h)
  g.fillStyle = '#fff'; g.globalAlpha = base; g.fillRect(0, 0, w, h)
  banks.forEach((picture, n) => {
    g.globalAlpha = bank * (n ? .8 : 1)
    const dx = x0 - t * (n ? .55 : 1.1), dy = y0 + (n ? t * .22 : Math.sin(t * .07) * 4), u = ((dx % SIZE) + SIZE) % SIZE, v = ((dy % SIZE) + SIZE) % SIZE
    g.drawImage(picture, u, v, w, h, 0, 0, w, h)
  })
  g.globalCompositeOperation = 'destination-out'
  for (const [x, y, r, k = 1] of opens) {
    const q = (r || sight) / CELL, u = x / CELL - x0, v = y / CELL - y0
    if (k <= 0 || u < -q || v < -q || u > w + q || v > h + q) continue
    g.globalAlpha = Math.min(1, k); g.drawImage(hole, u - q, v - q, q * 2, q * 2)
  }
  g.globalCompositeOperation = 'source-in'
  g.globalAlpha = 1; g.fillStyle = `rgb(${hue(minutes).join()})`; g.fillRect(0, 0, w, h)
  c.save()
  c.beginPath(); c.rect(view.x, view.y, view.w, view.h); c.clip()
  c.imageSmoothingEnabled = true
  c.drawImage(s, x0 * CELL, y0 * CELL, w * CELL, h * CELL)
  c.restore()
}
