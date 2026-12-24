// The fire that creatures carry: a tail, a mane, the candle in a lantern. The colour of the hour is
// multiplied over the whole picture, and moonlight makes yellow fire green. So each of them is a small
// lamp: its light gives the flame and what is beside it their own colours back, warmed.
//
// art.sprite reports every creature it draws, whoever it belongs to; world.js hands the lamps of a
// picture to its lighting. Whoever is drawn in another way calls addLamp, as steeds.js does.

const FIRE = '#ff9d45', CANDLE = '#ffc25e'
// Flames of a form by the direction it looks in: south, south-east, east, north-east, north, as
// [right of its middle, above its feet, reach, colour] in pixels of its sheet. The other three
// directions are mirrored. Empty where the body hides the flame.
const tail = (r, ...at) => at.map(([x, y]) => [[x, y, r, FIRE]])
const mane = (r, ...rows) => rows.map(row => row.map(([x, y, more = 1]) => [x, y, r * more, FIRE]))
const lantern = (r, y) => [0, 2, 3, 0, 0].map((x, n) => [[x, y, n > 2 ? r * .8 : r, CANDLE]])
export const FIRES = {
  charmander: tail(21, [-7, 17], [-8, 16], [-9, 13], [-8, 10], [-3, 10]),
  charmeleon: [[], ...tail(24, [-7, 19], [-9, 15], [-8, 10], [1, 9])],
  charizard: [[], ...tail(27, [-5, 21], [-11, 20], [-13, 14], [7, 7])],
  ponyta: mane(25, [[0, 20]], [[4, 19], [-6, 17]], [[5, 18], [-8, 12]], [[3, 20], [-7, 12]], [[0, 20], [0, 9]]),
  rapidash: mane(29, [[1, 27], [0, 10, .8]], [[1, 26], [-8, 17]], [[3, 26], [-10, 17]], [[0, 25], [-7, 14]], [[0, 25], [0, 12]]),
  magmar: mane(22, [[-1, 24]], [[1, 25], [-8, 20]], [[2, 23], [-9, 17]], [[2, 22], [-9, 12]], [[0, 24], [0, 9]]),
  lanternwisp: lantern(30, 12),
  lanternshade: lantern(30, 8)
}

const all = [], lit = []
let from = null, on = null
// From here on the creatures drawn on c are asked for their fire. x and y of the lamps count from
// where c stands now, so this comes when it stands at the corner of the world.
export function watchFire(c) { from = c.getTransform(); on = c; lit.length = 0 }
// The lamps since then, as lighting.js and rooms/rooms.js want them. Good until the next watchFire.
export function firesSeen() { from = on = null; return lit }
// One creature drawn with its feet at (x, y): row of its sheet, size, and how much of it is seen.
export function addFire(c, form, x, y, row, scale) {
  const flames = from && FIRES[form]
  if (!flames || c.globalAlpha < .3) return
  const m = c.getTransform(), flip = row > 4
  for (const [dx, up, r, color] of flames[flip ? 8 - row : row] || []) {
    const u = x + (flip ? -dx : dx) * scale, v = y - up * scale
    put((m.a * u + m.c * v + m.e - from.e) / from.a, (m.b * u + m.d * v + m.f - from.f) / from.d, r * scale, color)
  }
}
// A lamp at (x, y) of the world. Outlines are drawn on other canvases and light nothing.
export function addLamp(c, x, y, r, color) { if (from && c === on) put(x, y, r, color) }
function put(x, y, r, color) {
  const L = lit[lit.length] = all[lit.length] ||= { x: 0, y: 0, r: 0, color: '', strength: 1.1, flicker: true, glow: .22 }
  // On whole pixels: breathing must not count as moving, or the light would be painted more often.
  L.x = Math.round(x); L.y = Math.round(y); L.r = Math.round(r); L.color = color
}
// Sheets are called wild_<form>, those of the first partners by their number.
const names = new Map()
export function nameForms(partners) { partners.forEach((p, i) => names.set(String(i), p.id)) }
export const formOf = id => names.get(String(id)) || String(id).slice(5)
