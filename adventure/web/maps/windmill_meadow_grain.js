// Windmill Meadow: standing grain. It runs in waves with the wind, bends in the rain, and opens
// where somebody walks; the way through stays visible until the stalks have risen again.
import { Pix, K, clamp, hash3 } from './pix.js'
import { planted, sprite, wind } from './windmill_meadow_art.js'

const T = 24, BOX = 32, BASE = 28, FRAMES = 10, KINDS = 4
// Frames: 0 to 6 lean ever more to the east, 7 leans west, 8 is trodden down, 9 rises again.
const WEST = 7, FLAT = 8, RISING = 9
const FLATTENED = 9, RISEN = 15  // seconds after somebody walked through
const CROPS = {
  wheat: { stalk: '#c39a45', ear: '#eebd49', tall: 21, awn: 0 },
  barley: { stalk: '#a3a656', ear: '#dcd487', tall: 18, awn: 4 },
  flax: { stalk: '#6da04b', ear: '#6f9be6', tall: 16, awn: 0, bloom: true },
}

// All frames of one crop in one picture: a column per frame, a row per variation.
function atlas(crop) {
  const p = new Pix(BOX * FRAMES, BOX * KINDS, 0, 0), S = K(crop.stalk), E = K(crop.ear)
  for (let kind = 0; kind < KINDS; kind++) for (let f = 0; f < FRAMES; f++) {
    const lean = f <= 6 ? f * 1.25 : f === WEST ? -6 : f === FLAT ? 9 : 5, high = f === FLAT ? .3 : f === RISING ? .68 : 1
    for (const back of [1, 0]) for (let n = 0; n < 9; n++) {
      const r = k => hash3(n + kind * 20 + back * 50, k, 23), x0 = f * BOX + 4 + n * 2.75 + r(1) * 2, y0 = kind * BOX + BASE - back * 4 - r(2) * 2
      const h = (crop.tall - 3 + r(3) * 5) * high * (1 - Math.abs(lean) * .012), dark = back ? 1 : 0
      const side = f === FLAT ? (n % 2 ? 1 : -1) : 1  // trodden stalks fall both ways
      const bend = k => side * lean * k ** 1.7
      for (let j = 0; j <= h; j++) p.set(x0 + bend(j / h), y0 - j, S[clamp((j < h * .2 ? 1 : j < h * .5 ? 2 : 3) - dark + (n % 3 === 0 ? 1 : 0), 0, 5)])
      const tx = x0 + bend(1), ty = y0 - h, lit = (f > 3 && f < 7 ? 1 : 0) - dark
      if (crop.bloom) {
        if (r(4) < .95) { const c = E[clamp(3 + lit, 1, 5)]; p.set(tx - 1, ty, c); p.set(tx + 1, ty, c); p.set(tx, ty - 1, E[clamp(4 + lit, 1, 5)]); p.set(tx, ty + 1, c); if (n % 2) for (const [a, b] of [[-4, 5], [-5, 6], [-3, 6], [-4, 7]]) p.set(tx + a, ty + b, E[4]); p.set(tx, ty, K('#f6e27a')[4]) } else p.set(tx, ty, S[4])
        continue
      }
      for (let j = -2; j < 5; j++) {
        const u = tx + side * lean * .07 * j, v = ty - j * (f === FLAT ? .3 : 1), k = 3 + lit + (j > 2 ? 1 : 0)
        p.set(u, v, E[clamp(k + (j % 2 ? 0 : 1), 1, 5)]); p.set(u + 1, v, E[clamp(k - 1, 1, 5)])
      }
      for (let j = 0; j < crop.awn; j++) p.set(tx + side * (lean * .1 + .3) * (4 + j), ty - 4 - j, E[5])
    }
  }
  return p
}

// What grows in every strip of half a row, from the decals of the map: [column, crop, left, right].
let known = null
function fields(look, rows) {
  if (known?.rows === rows) return known.strips
  const strips = Array.from({ length: rows.length * 2 }, () => [])
  for (const [name, x0, y0, x1, y1, crop] of look.decals || []) if (name === 'grain') for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) for (const half of [0, 1]) {
    const left = planted(rows, x, y, -1, half * 2 - 1), right = planted(rows, x, y, 1, half * 2 - 1)
    if (left || right) strips[y * 2 + half].push([x, crop, left, right])
  }
  known = { rows, strips }
  return strips
}
const growing = (rows, u, v) => rows[Math.floor(v / T)]?.[Math.floor(u / T)] === ','

// Where somebody walked, in strips of half a cell by half a cell.
const trodden = new Map()
let swept = 0
function tread({ people, t, rows }) {
  for (const [a, b] of people) if (growing(rows, a, b)) {
    const j = Math.round((b - 5) / 12), i = Math.floor(a / 12)
    for (const y of [j - 1, j]) for (const x of [i, Math.floor((a + 6) / 12), Math.floor((a - 6) / 12)]) trodden.set(y * 1000 + x, t)
  }
  if (t - swept > 5 || t < swept) { swept = t; for (const [k, at] of trodden) if (t - at > RISEN || at > t) trodden.delete(k) }
}
const since = (x, y, t) => { const at = trodden.get(y * 1000 + x); return at === undefined || at > t ? 99 : t - at }

export function grain(E) {
  const { look, rows, view, t, c, objects, wet = 0 } = E, { x, y, w, h } = view
  tread(E)
  const strips = fields(look, rows), y0 = Math.max(0, Math.floor(y / T)), y1 = Math.min(rows.length - 1, Math.ceil((y + h + 24) / T))
  for (let j = y0; j <= y1; j++) {
    for (const line of [j * 2, j * 2 + 1]) {
      const seen = strips[line].filter(([i]) => i * T > x - 40 && i * T < x + w + 16), v = line * 12 + 11
      if (!seen.length) continue
      objects.push([v, () => {
        for (const [i, name, left, right] of seen) {
          const p = sprite('grain' + name, t, () => atlas(CROPS[name])), u = i * T
          if (!p) continue
          const kind = Math.floor(hash3(i, line, 5) * KINDS), nudge = Math.floor(hash3(i, line, 6) * 3) - 1
          const a = since(i * 2, line, t), b = since(i * 2 + 1, line, t)
          const lean = clamp(Math.round(wind(u, v, t, wet) * 6), 0, 6)
          if (left && right && a > RISEN && b > RISEN) {
            // Next to somebody walking, the stalks lean away.
            const f = since(i * 2 + 2, line, t) < 3 ? WEST : since(i * 2 - 1, line, t) < 3 ? 6 : lean
            c.drawImage(p.canvas, f * BOX, kind * BOX, BOX, BOX, u - 4, v - BASE + nudge, BOX, BOX)
            continue
          }
          for (const [n, ago, here] of [[0, a, left], [1, b, right]]) if (here) {
            const f = ago < FLATTENED ? FLAT : ago < RISEN ? RISING : lean, from = n ? 16 : 0
            c.drawImage(p.canvas, f * BOX + from, kind * BOX, 16, BOX, u - 4 + from, v - BASE + nudge, 16, BOX)
          }
        }
      }])
    }
  }
}
