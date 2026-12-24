// Small things of the meadow's story, painted in code: sparrows, bread, flute, moustache, tarpaulin.
import { K, WOOD } from './pix.js'

function sparrow(p, pose, s, cap) {
  const white = pose === 'white', back = white ? '#f3efe4' : '#a8713f', front = white ? '#fffdf6' : '#f2e2c4', fly = pose.startsWith('fly'), peck = pose === 'peck'
  const y = -6 * s
  if (!fly) for (const d of [-2, 2]) p.line(d * s, -2, d * s, 0, '#c9803a', 3)
  p.poly([[5 * s, y], [10 * s, y - 3 * s], [10 * s, y], [5 * s, y + 3 * s]], back, 2)
  p.ball(0, y, 7 * s, 6 * s, back); p.ball(-1.5 * s, y + 1.6 * s, 5 * s, 4 * s, front)
  const hx = peck ? -6 * s : -3.5 * s, hy = peck ? y + 1.5 * s : y - 4.4 * s
  p.ball(hx, hy, 4.4 * s, 4 * s, front); p.ball(hx + .6 * s, hy - 1.6 * s, 4 * s, 2.6 * s, white ? back : '#8a4f2c')
  p.fill(Math.round(hx - 2 * s), Math.round(hy), 1, 2, '#22262e', 0); p.set(hx - 1 * s + 1, hy + 2, K('#e8a08a')[3])
  p.poly([[hx - 4 * s, hy], [hx - 4 * s, hy + 2 * s], [hx - 7 * s, hy + (peck ? 3 : 1) * s]], '#e0a03c', 3)
  if (fly) { const up = pose === 'fly1' ? -1 : 1; p.poly([[-2 * s, y - 1], [4 * s, y - 1], [6 * s, y + up * 8 * s]], back, 4) } else p.ball(2 * s, y + .4 * s, 4 * s, 3 * s, white ? '#e4dfd2' : '#8a5a32')
  if (cap) { p.fill(Math.round(hx - 2), Math.round(hy - 5 * s), 5, 1, '#d2483f', 3); p.set(hx + 1, hy - 5 * s - 1, K('#d2483f')[4]) }
  p.edge(.4)
}
export const bird = (p, pose) => sparrow(p, pose, .85)
export const captain = (p, pose) => sparrow(p, pose, 1.25, true)
export function bread(p) {
  p.ball(0, -4, 9, 5.5, '#d8923e'); for (const x of [-4, 0, 4]) p.line(x - 1, -8, x + 1, -5, '#f7dc9e', 4, 2); p.ball(3, -8, 2.4, 1.2, '#ffd66b', { flat: 1 }); p.edge(.4)
}
export function flute(p) {
  p.plank(0, -3, 17, 3, '#9dbb54', 3); for (const x of [4, 7, 10, 13]) p.set(x, -2, K('#3e5226')[1]); p.fill(15, -3, 1, 3, '#d2483f', 3); p.edge(.4)
}
// Drawn on the faces by an offended Jigglypuff, or one of its family.
export function moustache(p, kind = 'moustache') {
  const ink = K('#2a2230')[1]
  if (kind === 'whiskers') { for (const s of [-1, 1]) for (let r = 0; r < 3; r++) for (let k = 3; k < 7; k++) p.set(s * k, -2 + r * 2 + Math.round((r - 1) * (k - 3) * .3), ink); p.set(0, -2, ink); return }
  if (kind === 'curls') { for (const s of [-1, 1]) for (const [x, y] of [[0, 0], [1, 0], [2, 1], [3, 1], [4, 1], [5, 1], [6, 0], [7, -1], [7, -2], [6, -3], [5, -2], [1, 1], [2, 0]]) p.set(s * x, y, ink); p.fill(0, 3, 1, 2, '#2a2230', 1); return }
  for (const s of [-1, 1]) for (let k = 0; k <= 6; k++) { const y = -1 + Math.sin(k * .6) * 1.4 - (k > 4 ? (k - 4) * 1.4 : 0); for (let n = 0; n < (k < 4 ? 2 : 1); n++) p.set(s * k, y + n, ink) }
}
// Over the sacks of the flour cart, for the night and the rain.
export function tarp(p) {
  p.poly([[-26, -24], [-20, -42], [8, -52], [32, -44], [43, -24]], '#5f86a8', (x, y) => y < -44 ? 4 : (x + y * 2 & 15) < 2 ? 2 : x < 4 ? 4 : x < 26 ? 3 : 2)
  p.line(-26, -23, 43, -23, '#42617c', 2, 2); p.line(-20, -40, -6, -23, '#efe2bd', 3); p.line(32, -43, 20, -23, '#efe2bd', 3); p.plank(-25, -21, 68, 2, WOOD, 3); p.edge(.4)
}
