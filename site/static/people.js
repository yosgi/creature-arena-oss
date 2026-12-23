// Draws the people of the story with the drawing code of the game, which the build copies next to
// this file.
import { OUTFIT_LOOKS, lookOf, paintTrainer } from './trainer_art.js'
import { drawHat } from './gear_art.js'
import { portrait as villager } from './valley.js'

const CELL = 24, TALL = 32
const FRONT = 3 // fourth group of six frames, see trainer_art.js
const SCALE = 2

// look is a number, or [number, outfit]
function trainer(canvas, look) {
  const [person, outfit] = [look].flat()
  const own = lookOf(person, OUTFIT_LOOKS[outfit])
  const sheet = document.createElement('canvas')
  sheet.width = CELL * 24
  sheet.height = TALL * 2
  const paint = sheet.getContext('2d')
  paintTrainer(paint, own)
  if (own.hat && !own.armor) {
    paint.translate(FRONT * 6 * CELL + CELL / 2, 6)
    drawHat(paint, own.hat, FRONT)
  }
  const g = canvas.getContext('2d')
  g.imageSmoothingEnabled = false
  // Hat to scarf: the lower part of the body does not fit into a portrait.
  g.drawImage(sheet, FRONT * 6 * CELL, 2, CELL, CELL, 0, 0, CELL * SCALE, CELL * SCALE)
}

for (const canvas of document.querySelectorAll('canvas[data-look]')) {
  const look = JSON.parse(canvas.dataset.look)
  if (typeof look === 'string') villager(canvas, look)
  else trainer(canvas, look)
}
