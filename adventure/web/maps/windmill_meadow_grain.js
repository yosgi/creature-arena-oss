// Windmill Meadow: standing grain. It runs in waves with the wind, bends in the rain, and opens
// where somebody walks; the way through stays visible until the stalks have risen again.
import { Pix, K, clamp, hash3 } from './pix.js'
import { landOf, plots, STANDING } from './windmill_meadow_fields.js'
import { sprite, wind } from './windmill_meadow_art.js'

const T = 24, BOX = 32, BASE = 28, FRAMES = 10, KINDS = 4
// Frames: 0 to 6 lean ever more to the east, 7 leans west, 8 is trodden down, 9 rises again.
const WEST = 7, FLAT = 8, RISING = 9
const FLATTENED = 9, RISEN = 15  // seconds after somebody walked through
const CROPS = {
  wheat: { stalk: '#c39a45', ear: '#eebd49', tall: 21, awn: 0 },
  barley: { stalk: '#a3a656', ear: '#dcd487', tall: 18, awn: 4 },
  flax: { stalk: '#6da04b', ear: '#6f9be6', tall: 16, awn: 0, bloom: '#f6e27a' },
  buckwheat: { stalk: '#a8705c', ear: '#f3e6e4', tall: 15, awn: 0, bloom: '#e58aa0' },
}

// All frames of one crop in one picture: a column per frame, a row per variation. A tuft is a few
// stalks only, for the edge of a field; its last two variations are short stragglers.
function atlas(crop, tuft) {
  const p = new Pix(BOX * FRAMES, BOX * KINDS, 0, 0), S = K(crop.stalk), E = K(crop.ear)
  for (let kind = 0; kind < KINDS; kind++) for (let f = 0; f < FRAMES; f++) {
    const lean = f <= 6 ? f * 1.25 : f === WEST ? -6 : f === FLAT ? 9 : 5, high = (f === FLAT ? .3 : f === RISING ? .68 : 1) * (tuft ? [1, .9, .72, .55][kind] : 1)
    for (const back of [1, 0]) for (let n = 0; n < (tuft ? 3 : 9); n++) {
      const r = k => hash3(n + kind * 20 + back * 50 + (tuft ? 400 : 0), k, 23), x0 = f * BOX + (tuft ? 11 + n * 3 : 4 + n * 2.75) + r(1) * 2, y0 = kind * BOX + BASE - back * (tuft ? 2 : 4) - r(2) * 2
      const h = (crop.tall - 3 + r(3) * 5) * high * (1 - Math.abs(lean) * .012), dark = back ? 1 : 0
      const side = f === FLAT ? (n % 2 ? 1 : -1) : 1  // trodden stalks fall both ways
      const bend = k => side * lean * k ** 1.7
      for (let j = 0; j <= h; j++) p.set(x0 + bend(j / h), y0 - j, S[clamp((j < h * .2 ? 1 : j < h * .5 ? 2 : 3) - dark + (n % 3 === 0 ? 1 : 0), 0, 5)])
      const tx = x0 + bend(1), ty = y0 - h, lit = (f < 7 && f > 1.5 + r(6) * 4.5 ? 1 : 0) - dark  // one ear after the other turns bright
      if (crop.bloom) {
        if (r(4) < .95) { const c = E[clamp(3 + lit, 1, 5)]; p.set(tx - 1, ty, c); p.set(tx + 1, ty, c); p.set(tx, ty - 1, E[clamp(4 + lit, 1, 5)]); p.set(tx, ty + 1, c); if (n % 2) for (const [a, b] of [[-4, 5], [-5, 6], [-3, 6], [-4, 7]]) p.set(tx + a, ty + b, E[4]); p.set(tx, ty, K(crop.bloom)[4]) } else p.set(tx, ty, S[4])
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

// What stands where, from back to front: rows [y, plants], a plant is [left, foot, crop, tuft?,
// variation, half cell, strip, how much it bends more than the wind says]. Inside a field one picture fills half a row of a cell; along its
// edge tufts follow the line, thinner and shorter towards the outside.
let known = null
const OPEN = '.,#'
function fields(look, rows) {
  if (known?.rows === rows) return known
  const bands = new Map(), land = landOf(look), all = land ? plots(land).filter(q => STANDING.includes(q.crop)) : []
  const add = (v, plant) => { const key = Math.round(v / 4); (bands.get(key) || bands.set(key, []).get(key)).push(plant) }
  for (const { crop, margin, whole } of all) for (let y = 0; y < rows.length; y++) for (let x = 0; x < rows[0].length; x++) {
    const kind = whole(x, y)
    if (kind < 0 || !OPEN.includes(rows[y][x])) continue
    for (const half of [0, 1]) {
      const line = y * 2 + half, v = line * 12 + 11
      if (kind > 0) {
        // Every other row stands half a cell further, and none exactly in line: otherwise the seams
        // of the pictures lie one above the other and the field shows stripes and squares when it bends.
        const plant = i => add(v, [i * 12 - 4 + Math.round((hash3(i, line, 26) - .5) * 5), v + Math.floor(hash3(i, line, 6) * 5) - 2, crop, false, Math.floor(hash3(i, line, 5) * KINDS), i, line, (hash3(i, line, 27) - .5) * 1.3])
        const on = line % 2 && whole(x + 1, y) >= 0 ? 1 : 0
        plant(x * 2 + on)
        if (on && whole(x - 1, y) <= 0) plant(x * 2)
        continue
      }
      for (let i = 0; i < 4; i++) {
        const u = x * T + 3 + i * 6 + Math.round((hash3(x * 4 + i, line, 7) - .5) * 4), w = v + Math.round((hash3(x * 4 + i, line, 8) - .5) * 11), m = margin(u, w - 3)
        if (m < -5 || m < 0 && hash3(x * 4 + i, line, 9) < .72) continue
        const short = m < 4 ? hash3(x * 4 + i, line, 10) < .6 : m < 9 && hash3(x * 4 + i, line, 10) < .25
        add(w, [u - 15, w, crop, true, (short ? 2 : 0) + (hash3(x * 4 + i, line, 11) < .5 ? 0 : 1), Math.floor(u / 12), line, (hash3(x * 4 + i, line, 12) - .5) * 1.6])
      }
    }
  }
  known = { rows, all, list: [...bands].sort((a, b) => a[0] - b[0]).map(([key, plants]) => [key * 4, plants]) }
  return known
}

// Where somebody walked, in strips of half a cell by half a cell.
const trodden = new Map()
let swept = 0
function tread({ people, feet = people, t }, all) {
  for (const [a, b, busy] of feet) if (all.some(q => q.whole(Math.floor(a / T), Math.floor(b / T)) >= 0 && q.margin(a, b) > -4)) {
    const j = Math.round((b - 5) / 12), i = Math.floor(a / 12)
    // Somebody at work has trodden a place around them, so that one sees the hands and what they hold.
    const wide = busy ? [-18, -6, 6, 18] : [-6, 0, 6]
    for (const y of busy ? [j - 1, j, j + 1, j + 2] : [j - 1, j]) for (const d of wide) trodden.set(y * 1000 + Math.floor((a + d) / 12), t)
  }
  if (t - swept > 5 || t < swept) { swept = t; for (const [k, at] of trodden) if (t - at > RISEN || at > t) trodden.delete(k) }
}
const since = (x, y, t) => { const at = trodden.get(y * 1000 + x); return at === undefined || at > t ? 99 : t - at }

export function grain(E) {
  const { look, rows, view, t, c, objects, wet = 0 } = E, { x, y, w, h } = view, { all, list } = fields(look, rows)
  tread(E, all)
  for (const [v, plants] of list) {
    if (v < y - 4 || v > y + h + 24 || !plants.some(([u]) => u > x - BOX && u < x + w)) continue
    objects.push([v, () => {
      for (const [u, foot, name, tuft, kind, i, line, more] of plants) {
        if (u < x - BOX || u > x + w) continue
        const p = sprite((tuft ? 'tuft' : 'grain') + name, t, () => atlas(CROPS[name], tuft))
        if (!p) continue
        const a = since(i, line, t), b = tuft ? a : since(i + 1, line, t), lean = clamp(Math.round(wind(u + 4, foot, t, wet) * 6 + more), 0, 6)
        const put = (f, from, wide) => c.drawImage(p.canvas, f * BOX + from, kind * BOX, wide, BOX, u + from, foot - BASE, wide, BOX)
        // Next to somebody walking, the stalks lean away.
        if (a > RISEN && b > RISEN) put(since(i + 2, line, t) < 3 ? WEST : since(i - 1, line, t) < 3 ? 6 : lean, 0, BOX)
        else {
          const f = ago => ago < FLATTENED ? FLAT : ago < RISEN ? RISING : lean
          if (tuft) put(f(a), 0, BOX); else { put(f(a), 0, 16); put(f(b), 16, 16) }
        }
      }
    }])
  }
}
