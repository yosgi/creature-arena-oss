// What the drawings of all gym puzzles share: cells of a plan, values that ease, reactions of the
// leaders, and pictures of moving parts that are painted once for each position (`parts`).
import { image } from './rooms.js'
import { drain } from './shell.js'
import { Pix } from './pieces.js'

export const T = 24, INK = '#352536', CREAM = '#ffe9b8'
export const mid = n => n * T + 12
export const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
export const smooth = k => { k = clamp(k, 0, 1); return k * k * (3 - 2 * k) }
export const seen = (view, x, y, r = 40) => x > view.x - r && x < view.x + view.w + r && y > view.y - r && y < view.y + view.h + r + 30
export const face = (x, y, u, v) => (8 + Math.round(Math.atan2(x - u, v - y) * 4 / Math.PI)) % 8
// Positions of certain cells in a plan, looked up every frame and therefore cached.
const found = new WeakMap()
export function each(rows, kinds, fn) {
  let memo = found.get(rows)
  if (!memo) found.set(rows, memo = new Map())
  let list = memo.get(kinds)
  if (!list) {
    memo.set(kinds, list = [])
    rows.forEach((row, y) => [...row].forEach((k, x) => { if (kinds.includes(k)) list.push([x, y, k]) }))
  }
  for (const [x, y, k] of list) fn(x, y, k)
}
// Values easing to a target (water level, vane angle, doors), advanced once per instant for all
// cameras.
const eased = new Map()
export function toward(key, want, t, rate) {
  let e = eased.get(key)
  if (!e || t - e.t > 1.5 || t < e.t) eased.set(key, e = { v: want, t })
  if (t > e.t) {
    const step = (t - e.t) * rate
    e.v += clamp(want - e.v, -step, step)
    e.t = t
  }
  return e.v
}
// Turn the hand the short way round.
export function turnTo(key, want, t) {
  const e = eased.get(key)
  if (e) { while (want - e.v > Math.PI) want -= Math.PI * 2; while (want - e.v < -Math.PI) want += Math.PI * 2 }
  return toward(key, want, t, 9)
}
export const WAYS = { up: [0, -1], down: [0, 1], left: [-1, 0], right: [1, 0] }
export function arrow({ line: l }, x, y, way, n, col, w = 2) {
  const [dx, dy] = WAYS[way]
  l(x - dx * n, y - dy * n, x + dx * n, y + dy * n, col, w)
  l(x + dx * n, y + dy * n, x + dx * n * .2 - dy * n * .6, y + dy * n * .2 - dx * n * .6, col, w)
  l(x + dx * n, y + dy * n, x + dx * n * .2 + dy * n * .6, y + dy * n * .2 + dx * n * .6, col, w)
}
export function sparkle({ line: l }, x, y, n, col) { l(x - n, y, x + n, y, col, 1); l(x, y - n, x, y + n, col, 1) }
export function burst(art, x, y, k, colors, reach = 34) {
  if (k <= 0 || k >= 1) return
  for (let i = 0; i < 12; i++) {
    const a = i * .52, d = reach * Math.sqrt(k)
    art.rect(x + Math.cos(a) * d * (1 + i % 3 * .25), y + Math.sin(a) * d * .7 + k * k * 22, 3, 3, colors[i % colors.length])
  }
}
// The badge floats from the leader to the challenger.
export function badge(art, x, y, age, col) {
  const k = clamp((age - .8) / 1.4, 0, 1)
  if (age < .8 || age > 4.4) return
  const v = y - 40 + k * 46 + Math.sin(age * 4) * 1.5
  art.glow(x, v, 15, '#fff0a688'); art.oval(x, v, 6, 6, INK); art.oval(x, v, 5, 5, col); art.oval(x - 1, v - 1, 2, 2, '#fffbe0')
  sparkle(art, x + 8 * Math.cos(age * 3), v + 6 * Math.sin(age * 3), 3, '#fff6c0')
}
export const mon = (art, ids, key, x, y, f, want, t, anim = 'Idle', max = 1.15) => {
  const b = art.imgs[ids[key] + 'Idle']?.bounds
  if (b) art.sprite(ids[key], x, y, f, anim, Math.min(max, want / Math.max(b.width, b.height)), t, false, true)
}
export const l3 = (art, x, y, u, v) => { art.line(x, y, u, v, '#f0c777', 2); art.oval(u, v, 2.5, 2.5, '#fff4cf') }

// ---- Moving parts ----
// Each is painted once for every position it can take, by paint(p, angle) on paper of `size`
// [w, h, x and y of the origin]. `parts` keeps them in a list, which rooms.js paints ahead together
// with the room, so that nothing is painted while the trainers look. paint may be a generator.
export function parts() {
  const list = [], add = q => (list.push(q), q)
  return {
    list,
    still: (key, size, paint) => add({ size, at: [[key, 0]], paint }),
    // n positions of something that turns: `whole` is the angle after which it looks the same.
    turning: (key, n, whole, size, paint) => add({ n, whole, size, paint, at: Array.from({ length: n }, (_, k) => [key + k, k * whole / n]) }),
    // 2n + 1 positions of something that swings by at most `most`.
    swinging: (key, n, most, size, paint) => add({ n, most, size, paint, at: Array.from({ length: 2 * n + 1 }, (_, k) => [key + (k - n), (k - n) * most / n]) }),
  }
}
function show(c, q, k, x, y) {
  const [key, a] = q.at[k], m = image(key, () => { const p = new Pix(...q.size); drain(q.paint(p, a)); return p })
  c.drawImage(m.canvas, Math.round(x) - m.ax, Math.round(y) - m.ay)
}
export const put = (c, q, x, y) => show(c, q, 0, x, y)
export const turned = (c, q, a, x, y) => show(c, q, ((Math.round(a / q.whole * q.n) % q.n) + q.n) % q.n, x, y)
export const swung = (c, q, a, x, y) => show(c, q, clamp(Math.round(a / q.most * q.n), -q.n, q.n) + q.n, x, y)
