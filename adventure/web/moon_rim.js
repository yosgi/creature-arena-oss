// Creatures in dark water: one-colour copies of their sprite sheets, for the shadow below the
// surface and for the thin edge of moonlight above it. Blue and dark bodies have nearly the colour
// of the water at night; the edge shows their shape without making the night brighter.
import { moonlight } from './daylight.js'

export const RIM = '#eaf4ff', DEEP = '#0d3350'
const sheets = new Map()
// Each copy is made once, when a creature of this kind is first seen in the water.
export function tinted(art, key, color) {
  const name = color + key, src = art.imgs[key]
  if (sheets.has(name)) return sheets.get(name)
  if (!src?.bounds) return null
  const im = document.createElement('canvas'), g = im.getContext('2d')
  im.width = src.width; im.height = src.height
  g.drawImage(src, 0, 0)
  g.globalCompositeOperation = 'source-in'
  g.fillStyle = color
  g.fillRect(0, 0, im.width, im.height)
  sheets.set(name, im)
  return im
}
// How strong the edge is in this mood: 0 by day, in caves and beside lava. It comes early in the dusk,
// when outlines already sink into the water.
export const rimOf = mood => .85 * Math.sqrt(moonlight(mood))
/* The edge around a body drawn at the same place: (sx, sy, w, h) in the sheet, (x, y, dw, dh) on the
   picture. One pixel above and beside the body and nothing where the body is: whoever comes up from
   below is half transparent, and a pale copy behind them would bleach them. */
let edge = null
export function drawRim(art, c, key, k, sx, sy, w, h, x, y, dw, dh) {
  const im = k > .02 && tinted(art, key, RIM)
  if (!im) return
  // One small canvas for all of them, as fine as the picture; it only grows.
  const fine = Math.min(4, Math.max(1, Math.ceil(Math.abs(c.getTransform().a)))), W = Math.ceil((dw + 2) * fine), H = Math.ceil((dh + 1) * fine)
  edge ||= document.createElement('canvas').getContext('2d')
  const g = edge, room = g.canvas
  if (room.width < W || room.height < H) { room.width = Math.max(room.width, W); room.height = Math.max(room.height, H) }
  g.setTransform(1, 0, 0, 1, 0, 0)
  g.globalCompositeOperation = 'source-over'
  g.clearRect(0, 0, W, H)
  g.imageSmoothingEnabled = false
  g.setTransform(fine, 0, 0, fine, 0, 0)
  g.drawImage(im, sx, sy, w, h, 0, 0, dw, dh)
  g.drawImage(im, sx, sy, w, h, 2, 0, dw, dh)
  g.globalCompositeOperation = 'destination-out'
  g.drawImage(im, sx, sy, w, h, 1, 1, dw, dh)
  const before = c.globalAlpha
  c.globalAlpha = before * k
  c.drawImage(room, 0, 0, W, H, x - 1, y - 1, W / fine, H / fine)
  c.globalAlpha = before
}
