// North Wind Mountain: where the gorge begins and ends in every column. The ground painter, the river below and the
// bridge all ask here. tests/test_map_north_wind.py compares the table with the drawing in
// server/world/maps/north_wind.py.
import { TILE, clamp } from './north_wind_kit.js'

// First and last row of the gorge, column by column from FIRST on.
const FIRST = 6, LAST = 63
export const TOP = [10, 9, 8, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 8, 8, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 8, 8, 8, 8, 8, 7, 7, 7, 7, 7, 6, 6, 6, 6, 6, 6, 6, 6, 6]
export const LOW = [12, 13, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 12, 12, 12, 12, 12, 11, 11, 11, 11, 11, 10, 10, 10, 10, 10, 10, 10, 10, 10]
export const WEST = FIRST * TILE, FALL = [14 * TILE + 2, 17 * TILE - 4]
const wave = (x, k) => Math.sin(x * .071 + k) * 1.5 + Math.sin(x * .19 + k * 2) * 1.1 + 2.6
const top = i => i < FIRST ? 11.5 : TOP[Math.min(i, LAST) - FIRST], low = i => i < FIRST ? 11.5 : LOW[Math.min(i, LAST) - FIRST] + 1
const soft = k => k * k * (3 - 2 * k)
// Upper and lower edge at world pixel x, rounded where the rows change and never outside the cells of the gorge, so
// that nobody ever stands on air.
export function rim(px) {
  const i = clamp(Math.floor(px / TILE), FIRST, LAST), k = clamp(px / TILE - i, 0, 1)
  const a = top(i) + Math.max(0, top(i + 1) - top(i)) * soft(k) + Math.max(0, top(i - 1) - top(i)) * soft(1 - k)
  const b = low(i) - Math.max(0, low(i) - low(i + 1)) * soft(k) - Math.max(0, low(i) - low(i - 1)) * soft(1 - k)
  const [p, q] = [a * TILE + wave(px, 1), b * TILE - wave(px, 4)]
  return p < q ? [p, q] : [(p + q) / 2, (p + q) / 2]
}
let chasm = null
export function outline() {
  if (chasm) return chasm
  const right = (LAST + 1) * TILE
  chasm = new Path2D()
  chasm.moveTo(WEST, rim(WEST)[0])
  for (let x = WEST; x <= right; x += 4) chasm.lineTo(x, rim(Math.min(x, right - 1))[0])
  for (let x = right; x >= WEST; x -= 4) chasm.lineTo(x, rim(Math.min(x, right - 1))[1])
  chasm.closePath()
  return chasm
}
// How far down one sees the northern wall.
export const wall = (x, a, b) => Math.min(100, (b - a) * .56) + Math.sin(x * .05) * 3
// The page still asks for this once more after the ground has been painted (world/terrain_chunks.js).
export const ground = () => {}
