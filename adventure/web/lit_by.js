// Lamps on people: whoever steps into the light of a lamp after dark gets a warm rim on the side that
// faces it. For rooms and for outdoors alike.
//   lamps  [{ x, y, r, color: [r, g, b], power }]  y on the ground below the light
//   dark   0 by day to 1 at night
// litBy is pure; rim() paints. The rims are kept, so a frame seen before costs one drawImage.
const WARM = [255, 206, 130]

// The nearest lamp that reaches (x, y): how much of it arrives (k), on which side it is (dx, -1 to 1,
// positive to the right) and its colour. Null in the dark and by day.
export function litBy(lamps, x, y, dark) {
  if (dark < .05) return null
  let best = null, near = 1
  for (const q of lamps) {
    // The ground is seen at an angle, so light reaches less far up and down the screen.
    const d = Math.hypot(x - q.x, (y - q.y) * 1.35) / (q.r || 60)
    if (d < near) { near = d; best = q }
  }
  if (!best) return null
  const u = 1 - near, k = u * u * (3 - 2 * u) * (best.power ?? 1) * Math.min(1, dark)
  return k < .04 ? null : { k, dx: Math.max(-1, Math.min(1, (best.x - x) / 26)), color: best.color || WARM }
}

const LIMIT = 220, rims = new Map(), sheets = new WeakMap()
let count = 0
const nameOf = im => { if (!sheets.has(im)) sheets.set(im, ++count); return sheets.get(im) }
// The lit edge of one frame of a sheet: two pixels wide towards the lamp, one at the top.
function edgeOf(im, sx, sy, w, h, side, color) {
  const key = `${nameOf(im)} ${sx} ${sy} ${side} ${color}`
  let canvas = rims.get(key)
  if (canvas) { rims.delete(key); rims.set(key, canvas); return canvas }
  if (rims.size >= LIMIT) { const old = rims.keys().next().value; canvas = rims.get(old); rims.delete(old) }
  canvas ||= document.createElement('canvas')
  canvas.width = w; canvas.height = h
  const g = canvas.getContext('2d')
  g.drawImage(im, sx, sy, w, h, 0, 0, w, h)
  g.globalCompositeOperation = 'destination-out'
  g.drawImage(im, sx, sy, w, h, -side * 2, 1, w, h)
  g.globalCompositeOperation = 'source-in'
  g.fillStyle = `rgb(${color})`; g.fillRect(0, 0, w, h)
  rims.set(key, canvas)
  return canvas
}
// Over a figure that was just drawn from (sx, sy, w, h) of `im` to (x, y, dw, dh). `at` is litBy's
// answer for its feet. gain: how strong; outdoors the picture is darker and needs more.
export function rim(c, im, sx, sy, w, h, x, y, dw, dh, at, gain = 1) {
  if (!at) return
  const side = at.dx < -.12 ? -1 : at.dx > .12 ? 1 : 0, alpha = c.globalAlpha
  c.globalAlpha = alpha * Math.min(1, at.k * gain)
  c.drawImage(edgeOf(im, sx, sy, w, h, side, at.color), x, y, dw, dh)
  c.globalAlpha = alpha
}
