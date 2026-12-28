// North Wind Mountain: the gorge, painted over the terrain and cached with it.
import { DEPTH, SNOW, TILE, WIDTH, clamp, lerp } from './north_wind_kit.js'

// ---- Outline of the gorge ----
const topRow = x => x < 14 ? 6 : x < 23 ? 6 + Math.floor((x - 13) / 3) : 9
const wave = (x, k) => Math.sin(x * .071 + k) * 2.2 + Math.sin(x * .19 + k * 2) * 1.3
// Upper and lower edge of the gorge at world pixel x. Only drawn on impassable tiles; the banks
// stay solid.
export function rim(px) {
  const i = clamp(Math.floor(px / TILE), 4, 63), k = px / TILE - i
  const here = topRow(i), next = topRow(Math.min(63, i + 1)), last = topRow(Math.max(4, i - 1))
  let top = lerp(here, next, k) * TILE, low = (lerp(last, here, k) + DEPTH) * TILE
  // The west end closes in an arc.
  const d = clamp((px - 4 * TILE) / 44, 0, 1), pinch = (1 - Math.sqrt(1 - (1 - d) ** 2)) * 54
  top += 3 + Math.abs(wave(px, 1)) * .8 + pinch
  low -= 3 + Math.abs(wave(px, 4)) * .8 + pinch
  return [top, low]
}
let chasm = null
export function outline() {
  if (chasm) return chasm
  chasm = new Path2D()
  chasm.moveTo(4 * TILE, rim(4 * TILE)[0])
  for (let x = 4 * TILE; x <= WIDTH; x += 4) chasm.lineTo(x, rim(Math.min(x, WIDTH - 1))[0])
  for (let x = WIDTH; x >= 4 * TILE; x -= 4) chasm.lineTo(x, rim(Math.min(x, WIDTH - 1))[1])
  chasm.closePath()
  return chasm
}
// The static part of a chunk (world x0, y0, side size): walls, floor and snow ledges on both banks.
// Drawn over the terrain and cached with it.
export function ground(art, c, x0, y0, size) {
  if (y0 > 15 * TILE || y0 + size < 5 * TILE) return
  const { rect, rnd } = art
  c.save()
  c.beginPath(); c.rect(0, 0, size, size); c.clip()
  c.translate(-x0, -y0)
  for (let x = Math.max(4 * TILE, x0); x < x0 + size && x < WIDTH; x += 2) {
    const [top, low] = rim(x), h = low - top
    if (h < 4) continue
    const face = Math.min(58 + wave(x, 7) * 2, h * .62)
    // Floor: darker further down, bluish at the deepest point.
    rect(x, top, 2, h, '#1d2f45')
    rect(x, top + face, 2, h * .16, '#2a4159')
    rect(x, top + h * .82, 2, h * .18, '#142335')
    // North wall: layers of rock, snow on the ledges.
    const shades = ['#93a8b4', '#7f96a4', '#6b8494', '#587183', '#456074', '#354e63']
    for (let n = 0; n < 6; n++) {
      const a = top + face * n / 6 + wave(x + n * 40, n) * .6
      rect(x, a, 2, face / 6 + 2, shades[n])
    }
    const col = Math.floor(x / 14), crack = rnd(col * 7 + 3)
    if (x % 14 < 2 && crack > .35) rect(x, top + 5, 2, face * (.3 + crack * .6), '#41586b88')
    if (x % 14 === 2 && crack > .35) rect(x, top + 5, 2, face * (.2 + crack * .4), '#b7c8d055')
    const shelf = Math.floor(x / 22), s = rnd(shelf * 11 + 5)
    if (s > .45 && x % 22 > 3 && x % 22 < 19) {
      const y = rim(shelf * 22 + 11)[0] + 58 * (.25 + s * .5)
      rect(x, y, 2, 2, '#e6f0f4'); rect(x, y + 2, 2, 2, '#33495d')
    }
    // Snow ledge: lit upper edge, shadow below, icicles of uneven length.
    rect(x, top - 3, 2, 5, SNOW); rect(x, top + 2, 2, 2, '#b9cdd8'); rect(x, top + 4, 2, 2, '#4b6376')
    const ice = rnd(Math.floor(x / 6) * 3 + 1)
    if (x % 6 < 2 && ice > .5) rect(x, top + 3, 2, 3 + ice * 9, '#dff1f8cc')
    // South bank: from the player's side only the back of the ledge is visible, then nothing.
    rect(x, low - 7, 2, 5, '#0f1c2b'); rect(x, low - 3, 2, 2, '#8fa7b5'); rect(x, low - 1, 2, 4, SNOW)
    if (rnd(Math.floor(x / 10) * 5 + 2) > .7 && x % 10 < 6) rect(x, low - 6, 2, 4, '#dce9ef')
  }
  c.restore()
}
