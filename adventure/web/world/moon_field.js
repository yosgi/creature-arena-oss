// Where the moon reaches in a region by night. One small picture lies in the light of the hour
// (lighting.js): crowns, roofs and open meadows are lighter, the side away from the moon and the
// ground under trees are deeper, and roads stand out a little from the grass. The moon stands at the
// upper left. Together both sides leave a night about as bright as it was.
import { makeCanvas } from '../lighting.js'

const T = 24, SOFT = 6
// The colour of the light itself, so of what the picture is multiplied by. DEEP alone must still show a face.
const PALE = '184,208,255', DEEP = '78,98,178'
const hash = (a, b) => { const v = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return v - Math.floor(v) }

/* rows: the map. standing: houses and tall things, [x, ground, half width, height]. water: the
   water of light_layers.js, which has its own light. All at once this takes a whole frame, so it is
   painted in steps: call next() in idle moments until done, the value is { image, w, h }. */
export function* moonField(rows, standing = [], water = null) {
  const W = rows[0].length, H = rows.length, image = makeCanvas(W * T / SOFT, H * T / SOFT), g = image.getContext('2d')
  const at = (i, j) => rows[Math.max(0, Math.min(H - 1, j))][Math.max(0, Math.min(W - 1, i))]
  let spots = 0
  const spot = (color, x, y, wide, high, strength) => {
    g.setTransform(wide / SOFT, 0, 0, high / SOFT, x / SOFT, y / SOFT)
    const q = g.createRadialGradient(0, 0, 0, 0, 0, 1)
    for (let n = 0; n <= 4; n++) q.addColorStop(n / 4, `rgba(${color},${(strength * (1 - (n / 4) ** 2) ** 1.5).toFixed(3)})`)
    g.fillStyle = q
    g.fillRect(-1, -1, 2, 2)
    spots++
  }
  const open = (i, j, r) => { for (let b = -r; b <= r; b++) for (let a = -r; a <= r; a++) if ('TR#~'.includes(at(i + a, j + b))) return false; return true }
  const enough = () => spots > 150 && !(spots = 0)
  g.fillStyle = `rgba(${DEEP},.17)`
  g.fillRect(0, 0, image.width, image.height)
  // Wide and faint first: glades of moonlight in the open and slow shade between them.
  for (let j = 0; j < H; j += 6) for (let i = 0; i < W; i += 8) {
    const a = i + Math.floor(hash(i, j) * 8), b = j + Math.floor(hash(j, i + 3) * 6), wide = 90 + hash(a, b) * 60
    if (open(a, b, 2)) spot(PALE, a * T, b * T, wide, wide * .55, .62)
    else spot(DEEP, a * T, b * T, wide, wide * .6, .28)
    if (enough()) yield
  }
  for (let j = 0; j < H; j++) for (let i = 0; i < W; i++) {
    const kind = rows[j][i], x = i * T + 12, y = j * T + 12
    if (kind === '=') spot(PALE, x, y, 22, 22, .3)
    else if (kind === ',') spot(DEEP, x, y, 24, 24, .1)
    if (enough()) yield
  }
  // From the back to the front, so that a crown covers the shade of the one behind it.
  const all = [...standing]
  for (let j = 0; j < H; j++) for (let i = 0; i < W; i++) {
    const kind = rows[j][i]
    if (kind === 'T') all.push([i * T + 12, j * T + 21, 25, 72, at(i, j + 1) === 'T' && at(i, j - 1) === 'T'])
    else if (kind === 'R') {
      if (at(i, j - 1) !== 'R') spot(PALE, i * T + 10, j * T + 4, 20, 14, .4)
      if (at(i, j + 1) !== 'R') spot(DEEP, i * T + 14, j * T + 22, 24, 16, .55)
    }
    if (enough()) yield
  }
  all.sort((a, b) => a[1] - b[1])
  for (const [x, y, wide, high, inside] of all) {
    spot(DEEP, x + wide * .35, y + 2, wide * 1.6, Math.min(26, 8 + wide * .4), .62)
    spot(DEEP, x + wide * .3, y - high * .3, wide * 1.15, high * .45, .5)
    spot(PALE, x - wide * .25, y - high * .82, wide * 1.05, high * .36, inside ? .4 : .62)
    if (enough()) yield
  }
  g.setTransform(1, 0, 0, 1, 0, 0)
  if (water) { g.globalCompositeOperation = 'destination-out'; g.drawImage(water.image, 0, 0, image.width, image.height) }
  return { image, w: W * T, h: H * T }
}
