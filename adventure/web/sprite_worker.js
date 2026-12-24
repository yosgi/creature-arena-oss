// Pixel work on sprites, away from the main thread (asked for by sprite_bakery.js): reading pixels
// back and going through them one by one costs 5-50 ms a piece, a visible hitch while walking.
// Request { id, sheet, w, h, n }: where the figures in ./<sheet>.png stand, reply { id, bounds,
// anchors }. Request { id, hut: [n, state] } { id, flame }, { id, trainer: spec } or
// { id, house: [name, w, h, rule] }: reply { id, image }, an ImageBitmap.
import { measureSheet } from './sprite_measure.js'
import { paintSheet, SHEET } from './trainer_art.js'
import { recolour } from './town_houses.js'
import * as bay from './bay_art.js'
const load = async name => createImageBitmap(await (await fetch('./' + name + '.png')).blob())
let houses
async function work({ sheet, w, h, n, hut, flame, trainer, house }) {
  if (sheet) {
    const im = await load(sheet), g = new OffscreenCanvas(im.width, im.height).getContext('2d', { willReadFrequently: true })
    g.drawImage(im, 0, 0)
    return [measureSheet(g.getImageData(0, 0, im.width, im.height), w, h, n)]
  }
  let canvas
  const pixels = (w, h) => (canvas = new OffscreenCanvas(w, h)).getContext('2d', { willReadFrequently: true })
  if (house) recolour(pixels(house[1] * 2, house[2] * 2), await (houses ||= load('world-houses')), ...house)
  else if (trainer) paintSheet(pixels(SHEET, 64), trainer)
  else canvas = hut ? bay.hut(await (houses ||= load('world-houses')), ...hut) : bay.flame(flame)
  const image = canvas.transferToImageBitmap()
  return [{ image }, [image]]
}
onmessage = ({ data }) => work(data).then(([reply, moved]) => postMessage({ id: data.id, ...reply }, moved || []),
  error => postMessage({ id: data.id, error: String(error) }))
