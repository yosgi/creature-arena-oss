// Draws the people of the story with the drawing code of the game, which the build copies next to
// this file.
const language = document.documentElement.lang
const { CELL, OUTFIT_LOOKS, SHEET, lookOf, paintTrainer } = await import('./trainer_art.js')
const { drawHat } = await import('./gear_art.js')
const { portrait: villager } = await import('./valley.js')
// The game's language module, which these load, marks the page with the language of the game.
document.documentElement.lang = language

const TALL = 32, WIDE = 24, LEFT = (CELL - WIDE) / 2 // the head and what is on it, without side tails
const FRONT = 3 // fourth group of six frames, see trainer_art.js
const SCALE = 2

// look is a number, or [number, outfit]
function trainer(canvas, look) {
  const [person, outfit] = [look].flat()
  const own = lookOf(person, OUTFIT_LOOKS[outfit])
  const sheet = document.createElement('canvas')
  sheet.width = SHEET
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
  g.drawImage(sheet, FRONT * 6 * CELL + LEFT, 2, WIDE, WIDE, 0, 0, WIDE * SCALE, WIDE * SCALE)
}

for (const canvas of document.querySelectorAll('canvas[data-look]')) {
  const look = JSON.parse(canvas.dataset.look)
  if (typeof look === 'string') villager(canvas, look)
  else trainer(canvas, look)
}
