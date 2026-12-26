// What the light of the hour needs to know about a region: where its water lies, where lamps are
// mirrored in it, the long shadows of the low sun, and where the moon reaches (moon_field.js). Built once per region in idle moments and
// kept with it; until then the light is only plainer.
import { drawsBoulder } from '../terrain.js'
import { house, heightOf, houseSprite, undersides } from '../map_detail.js'
import { decks } from '../town.js'
import { makeCanvas } from '../lighting.js'
import { idleWork } from './terrain_chunks.js'
import { live } from './regions.js'
import { moonField } from './moon_field.js'
import { index, look } from './catalog.js'

const T = 24, FINE = 4, SOFT = 6
const hash = (a, b) => { const v = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return v - Math.floor(v) }

export const layersOf = R => {
  if (!R.model || R.light) return R.light
  R.light = { water: null, glints: null, shadows: [null, null], moon: null, mirrors: new Map(), mirror: null }
  R.light.mirror = L => mirrorOf(R, L)
  const rows = R.map.rows, W = rows[0].length, H = rows.length, wet = rows.some(r => r.includes('~'))
  if (!wet) { R.light.water = null; idleWork(() => live(R) ? shade(R) : R.light = null); return R.light }
  // One value for 4 x 4 pixels follows the drawn curve of the shore closely enough for light.
  const over = [...decks(R.z), ...undersides(index.regionIds?.[R.z], rows)], dry = (x, y) => over.some(([a, b, c, d]) => x > a && x < a + c && y > b - 1 && y < b + d)
  const n = T / FINE, w = W * n, h = H * n, out = new Uint8ClampedArray(w * h * 4), glints = []
  let j = 0
  const step = () => {
    if (!live(R)) return R.light = null
    for (const to = Math.min(H, j + 4); j < to; j++) for (let i = 0; i < W; i++) {
      // Bridges hide the water below them, up to where they end.
      if (rows[j][i] === '+') continue
      const field = R.model.water(i, j)
      if (!field) continue
      for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
        const v = field[(y * FINE + 2) * T + x * FINE + 2]
        if (v > -1) out[((j * n + y) * w + i * n + x) * 4 + 3] = Math.min(255, (v + 1) * 110)
      }
      if (rows[j][i] === '~') for (let k = 0; k < 3; k++) if (hash(i * 3 + k, j) < .7) {
        const u = i * T + 2 + hash(i, j * 5 + k) * 20, v = j * T + 2 + hash(i + 7, j * 3 + k) * 20
        if (!dry(u, v)) glints.push(u, v, hash(j, i + k * 9) * 40)
      }
    }
    if (j < H) return idleWork(step)
    const image = makeCanvas(w, h)
    const g = image.getContext('2d')
    g.putImageData(new ImageData(out, w, h), 0, 0)
    for (const [a, b, c, d] of over) g.clearRect(a / FINE, b / FINE, c / FINE, d / FINE)
    R.light.water = { image, w: W * T, h: H * T }
    R.light.glints = Float32Array.from(glints)
    idleWork(() => live(R) ? shade(R) : R.light = null)
  }
  idleWork(step)
  return R.light
}

/* Where a lamp is mirrored: straight below it in the first water, at most a few cells away.
   { x, y, h, k: strength }, or null. */
export function mirrorIn(rows, L) {
  const i = Math.floor(L.x / T), reach = L.r >= 54 ? 8 : 5, top = Math.floor(L.y / T)
  for (let j = top; j <= top + reach; j++) {
    if (rows[j]?.[i] !== '~') continue
    let deep = 1
    while (deep < 4 && rows[j + deep]?.[i] === '~') deep++
    const y = Math.max(L.y + 10, j * T + (rows[j - 1]?.[i] === '~' ? 0 : 9)), h = Math.min(96, (j + deep) * T - y - 3)
    return h < 14 ? null : { x: L.x, y, h, k: .95 * (1 - (j - top) / (reach + 2)) }
  }
  return null
}
function mirrorOf(R, L) {
  const all = R.light.mirrors, key = Math.round(L.x) * 4096 + Math.round(L.y)
  let q = all.get(key)
  if (q === undefined) all.set(key, q = mirrorIn(R.map.rows, L))
  return q
}

// ---- Long shadows ----
const CROWN = [22, 60]
// One picture for each side: the evening sun throws shadows to the right, the morning sun to the
// left, both a little towards the viewer. Everything is one flat colour, so overlaps do not add up.
function shade(R) {
  // Houses and things are painted when they first come into view. A shadow needs their size before that,
  // so ask for the missing pictures one after the other, but do not wait for ever.
  const bare = [...(R.map.buildings || []).map(([, , kind]) => [kind, 0]).filter(([kind]) => house(kind)), ...(look(R.z).things || []).map(([kind, , , v]) => [kind, v])]
  const missing = bare.find(([kind, v]) => heightOf(kind, v) === undefined)
  if (missing && (R.light.tries = (R.light.tries || 0) + 1) < bare.length + 40) {
    houseSprite(...missing, false)
    setTimeout(() => idleWork(() => live(R) && R.light ? shade(R) : R.light = null), 250)
    return
  }
  const { map, model } = R, rows = map.rows, W = rows[0].length * T, H = rows.length * T
  for (const morning of [0, 1]) {
    const image = makeCanvas(Math.ceil(W / SOFT), Math.ceil(H / SOFT)), g = image.getContext('2d'), s = morning ? -1 : 1
    g.scale(1 / SOFT, 1 / SOFT)
    g.fillStyle = '#241c4c'
    const shape = points => { g.beginPath(); points.forEach(([a, b], n) => n ? g.lineTo(a, b) : g.moveTo(a, b)); g.fill() }
    const round = (u, v, wide, high) => {
      const reach = Math.min(96, high * .62)
      shape([[u - 5 * s, v - 3], [u + 4 * s, v + 4], [u + reach * s, v + reach * .2 + wide * .3], [u + reach * s, v + reach * .2 - wide * .3]])
      g.beginPath(); g.ellipse(u + reach * s, v + reach * .2, wide * 1.1, wide * .42, .12 * s, 0, 7); g.fill()
    }
    const block = (u, v, wide, high) => {
      const reach = Math.min(110, high * .5), a = wide * .86
      shape([[u - a * s, v - 2], [u + a * s, v - wide * .5], [u + (a + reach) * s, v - wide * .5 + reach * .2], [u + (a + reach) * s, v + reach * .2], [u + (reach - a) * s, v + reach * .2]])
    }
    rows.forEach((row, j) => { for (let i = 0; i < row.length; i++) {
      if (row[i] === 'T') round(i * T + 12, j * T + 19, CROWN[0] * 1.3, CROWN[1] * 1.5)
      else if (row[i] === 'R' && drawsBoulder(model, i, j)) round(i * T + 12, j * T + 18, CROWN[0] * .8, 34)
    } })
    for (const [i, j, kind] of map.buildings || []) {
      const [wide, high] = (house(kind) && heightOf(kind)) || [kind === 'light' ? 18 : 48, kind === 'light' ? 150 : 90]
      ;(high > wide * 2.4 ? round : block)(i * T + 12, j * T + 20, high > wide * 2.4 ? wide * .8 : wide, high)
    }
    for (const [kind, i, j, v] of look(R.z).things || []) {
      const tall = heightOf(kind, v)
      if (tall) round(i * T + 12, j * T + 20, Math.min(66, tall[0] * .5), tall[1])
    }
    // On water a shadow is weak.
    if (R.light.water) { g.setTransform(1, 0, 0, 1, 0, 0); g.globalCompositeOperation = 'destination-out'; g.globalAlpha = .6; g.drawImage(R.light.water.image, 0, 0, W / SOFT, H / SOFT) }
    R.light.shadows[morning] = image
  }
  const steps = moonField(rows, standing(R), R.light.water)
  const step = () => {
    if (!live(R) || !R.light) return R.light = null
    const { done, value } = steps.next()
    if (done) R.light.moon = value
    else idleWork(step)
  }
  idleWork(step)
}
// Houses and tall things: [x, ground, half width, height].
const standing = R => [...(R.map.buildings || []).map(([i, j, kind]) => [i, j, (house(kind) && heightOf(kind)) || [kind === 'light' ? 18 : 48, kind === 'light' ? 150 : 90]]),
  ...(look(R.z).things || []).map(([kind, i, j, v]) => [i, j, heightOf(kind, v)])].filter(q => q[2]).map(([i, j, [wide, high]]) => [i * T + 12, j * T + 21, wide, high])
/* The shadows of trees, rocks and houses on the ground, before anything stands on it. */
export function groundShadows(c, R, view, mood) {
  const image = mood.shade > .01 && R.light?.shadows[mood.morning ? 1 : 0]
  if (!image) return
  c.save()
  c.imageSmoothingEnabled = true
  c.globalAlpha = mood.shade
  c.drawImage(image, view.x / SOFT, view.y / SOFT, view.w / SOFT, view.h / SOFT, view.x, view.y, view.w, view.h)
  c.restore()
}
