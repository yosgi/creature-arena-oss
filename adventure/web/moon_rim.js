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
/* The edge, before the body itself is drawn at the same place: (sx, sy, w, h) in the sheet, (x, y, dw, dh)
   on the picture. It shows one pixel above and beside the body. */
export function drawRim(art, c, key, k, sx, sy, w, h, x, y, dw, dh) {
  const im = k > .02 && tinted(art, key, RIM)
  if (!im) return
  const before = c.globalAlpha
  c.globalAlpha = before * k
  c.drawImage(im, sx, sy, w, h, x - 1, y - 1, dw, dh)
  c.drawImage(im, sx, sy, w, h, x + 1, y - 1, dw, dh)
  c.globalAlpha = before
}
