// What an offended Jigglypuff draws on a face with a pen: whiskers, a handlebar moustache, or a curled
// one with a small beard. Painted with the head (gear_art.js), so that it breathes, walks, turns and
// lies down with it.
//
// The eyes of a hero reach down to row 18 of the sheet and the mouth is in row 19 (trainer_art.js):
// there is no free row between them. So the strokes are half a pixel fine, the moustaches take the
// row of the old mouth, and a new mouth goes below them.
import { LIGHT_HEADS } from './gear_items.js'

export const MARKS = ['whiskers', 'moustache', 'curls']
const PEN = '#2a2230', LIPS = '#a8574f'
// Strokes [first column, row, length] in half pixels. Columns count from the middle of the face, from
// the front mirrored to the other half; from the side they count towards the nose.
const FRONT = {
  whiskers: [[9, 36, 4], [5, 39, 6], [4, 41, 5], [0, 37, 1]],
  moustache: [[9, 36, 1], [9, 37, 2], [0, 38, 4], [8, 38, 2], [0, 39, 9], [2, 40, 5]],
  curls: [[9, 35, 1], [10, 36, 1], [10, 37, 1], [0, 38, 5], [9, 38, 1], [0, 39, 9], [1, 40, 6], [0, 42, 1], [0, 43, 1]],
}
const SIDE = {
  whiskers: [[0, 36, 5], [2, 39, 7], [3, 41, 6], [12, 36, 1]],
  moustache: [[3, 36, 1], [2, 37, 2], [8, 38, 4], [3, 38, 2], [4, 39, 8], [6, 40, 4]],
  curls: [[2, 36, 2], [1, 37, 1], [4, 37, 1], [1, 38, 1], [3, 38, 1], [8, 38, 4], [1, 39, 1], [5, 39, 7], [2, 40, 7], [8, 42, 2], [8, 43, 2]],
}
const lips = { front: [0, 41, 2], side: [9, 41, 2] }

// (0, 0) is the point between the feet; the side view looks right, art.js mirrors it. bob: -1 while
// a step or a breath lifts the head.
export function drawMark(g, kind, view, bob) {
  const strokes = (view === 'front' ? FRONT : view === 'side' ? SIDE : {})[kind]
  if (!strokes) return
  const row = n => n / 2 - 32 + bob
  const line = ([x, y, long]) => {
    g.fillRect(x / 2, row(y), long / 2, .5)
    if (view === 'front') g.fillRect(-(x + long) / 2, row(y), long / 2, .5)
  }
  g.fillStyle = PEN
  strokes.forEach(line)
  if (kind === 'whiskers') return  // they leave the mouth as it is
  g.fillStyle = LIPS
  line(lips[view])
}

// The opening of a helmet leaves four pixels of the face: a moustache would lie on the metal, and cut
// to the opening it is a black mask. So nothing shows until the helmet is off, or a crown or a
// flower takes its place.
const HELMETS = new Set(['knight', 'gold_armor'])
const closed = p => HELMETS.has(p.outfit) && (!p.accessories?.head || LIGHT_HEADS.has(p.accessories.head))
// Xiaosui is painted at several places: as a resident, in an easter egg and with her cart.
const XIAOSUI = 18, looks = Object.fromEntries(MARKS.map(kind => [kind, { id: XIAOSUI, accessories: { drawn: kind } }]))
let girl = ''
export const markedLook = look => look === XIAOSUI && looks[girl] || look
// Before a frame: puts what the server tells about the faces (trip.mead) on the two trainers and on
// Xiaosui, and takes it off again in the morning.
export function markFaces(s) {
  const mead = s.scene?.trip?.mead
  girl = mead?.hair || ''
  s.players.forEach((p, i) => {
    const kind = MARKS.includes(mead?.worn?.[i]) && !closed(p) ? mead.worn[i] : undefined
    if (p.accessories?.drawn === kind) return
    const { drawn, ...own } = p.accessories || {}
    p.accessories = kind ? { ...own, drawn: kind } : own
  })
}
