// What the easter egg of Shipwreck Bay shows (server/stories/bay_brigade.py): a bucket worn as a helmet.
const INK = '#2a1a14'
// A wooden bucket upside down, its rim at (x, y).
export function pail(c, x, y, k = 1) {
  const r = (a, b, w, h, color) => { c.fillStyle = color; c.fillRect(Math.round(x + a * k), Math.round(y + b * k), Math.ceil(w * k), Math.ceil(h * k)) }
  r(-6, -12, 12, 12, INK); r(-8, -4, 16, 5, INK)
  r(-5, -11, 10, 10, '#9a683c'); r(-7, -3, 14, 3, '#b98550')
  r(-5, -11, 3, 10, '#b98550'); r(-1, -11, 1, 8, '#7d5238'); r(3, -11, 1, 8, '#7d5238')
  r(-5, -8, 10, 1, '#c8d0d2'); r(-5, -11, 10, 1, '#d8a56c')
}
// On the head, or standing at the feet (HEADS in server/stories/bay_brigade.py).
function put(c, x, y, worn, b, size) {
  const tall = b ? b.height * size : 28
  if (worn) pail(c, x, y - tall + 5, Math.max(.8, Math.min(1.15, tall / 28)))
  else pail(c, x + (b ? b.width * size / 2 : 14) + 4, y + 1, .9)
}
// The partner of this seat, who got the bucket and is still in the bay.
export function wear(c, trip, seat, x, y, bounds, size) {
  if (trip?.bay?.pails?.[seat]) put(c, x, y, trip.bay.pails[seat] === 'head', bounds, size)
}
export const EGG_THINGS = {
  // The state is the form that has it, with _feet if it stands beside it. The size is that of the partner in the scene (world/eggs.js).
  'bay_brigade.pail': ({ art, c, ids }, x, y, state) => {
    const form = String(state).replace('_feet', ''), b = art.imgs[ids?.[form] + 'Idle']?.bounds
    put(c, x, y - 9, form === state, b, b ? Math.max(.72, Math.min(.95, 34 / Math.max(b.width, b.height))) : .9)
  },
}
