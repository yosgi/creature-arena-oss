// Windmill Meadow: patterns on the ground, baked into the terrain. q is the cell with the extent
// of its decal; see ground() in map_detail.js.
import { zonePalette } from '../palette.js'
import { hash3 } from './pix.js'
import { plots, STANDING } from './windmill_meadow_fields.js'

const T = 24, LAND = '#acce65'  // as in looks.py
const ink = ramp => ramp.map(c => `rgb(${c.map(Math.round).join()})`)
const { dirt, ground } = zonePalette({ land: LAND }).ramps, DIRT = ink(dirt), GRASS = ink(ground)
const mod = (a, n) => ((a % n) + n) % n
const rough = (x, y, s) => hash3(x >> 1, y >> 1, s) - .5
// The 'land' decal comes before all others of a cell and hands them the plots.
let fields = []
const TULIPS = [['#a82c33', '#e2453f', '#ff8a70'], ['#c98a1e', '#f7c33c', '#fff0a0'], ['#b84f7c', '#f08cb0', '#ffd2e0'], ['#b9a98f', '#f6efe2', '#ffffff'], ['#6d4a9c', '#a37bd0', '#d8bff2'], ['#c25a20', '#f58a3a', '#ffc98a']]
// Corners of the tracks rounded twice, so that the ruts bend like a cart does; then cut into pieces
// [x, y, dx, dy, length, how far along the line] in pixels.
const pieces = new WeakMap()
function smooth(line) {
  if (!pieces.has(line)) {
    let out = line, run = 0
    for (let n = 0; n < 2; n++) out = [out[0], ...out.slice(0, -1).flatMap(([a, b], i) => { const [c, d] = out[i + 1]; return [[a * .75 + c * .25, b * .75 + d * .25], [a * .25 + c * .75, b * .25 + d * .75]] }), out.at(-1)]
    pieces.set(line, out.slice(1).map(([c, d], i) => { const [a, b] = out[i], u = (c - a) * T, w = (d - b) * T, len = Math.hypot(u, w) || 1; run += len; return [a * T + 12, b * T + 12, u, w, len, run - len] }))
  }
  return pieces.get(line)
}
// Distance in pixels from a point to these pieces, and how far along the line.
function along(list, a, b) {
  let best = 1e9, run = 0
  for (const [x, y, u, w, len, from] of list) {
    const k = Math.max(0, Math.min(1, ((a - x) * u + (b - y) * w) / (len * len))), d = Math.hypot(a - x - u * k, b - y - w * k)
    if (d < best) { best = d; run = from + k * len }
  }
  return [best, run]
}
// Only the pieces that come within reach of a cell: a cell far from any road costs nothing.
const beside = (line, x, y, reach) => smooth(line).filter(p => along([p], x * T + 12, y * T + 12)[0] < reach + 17)
function flower(r, a, b, petal, heart, big = 0) {
  r(a, b + 2, 1, 4, '#5b8a3c'); r(a - 1 - big, b, 3 + big * 2, 2, petal); r(a, b - 1, 1 + big, 4, petal); r(a, b, 1, 1, heart)
}

export const GROUND = {
  land(r, x, y, q) { fields = plots(q.v) },
  flow() {}, pins() {},  // the way of the water and the places of the pinwheels, for windmill_meadow_live.js
  // The tracks as people see them: smooth curves with grassy verges, two ruts and a strip of grass
  // between them. It repaints the square cells of the road; narrow paths have no ruts.
  ruts(r, x, y, q) {
    const near = q.v.map(([half, line]) => [half > 1, beside(line, q.x, q.y, 42)]).filter(([, list]) => list.length)
    if (!near.length) return
    const road = q.rows[q.y][q.x] === '='
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, wave = (hash3(a >> 3, b >> 3, 31) - .5) * 4 + rough(a, b, 9) * 2
      let edge = 99, m = 99, s = 0, carts = 0
      for (const [cart, line] of near) { const [d, l] = along(line, a, b); edge = Math.min(edge, d + wave - (cart ? 25 : 13)); if (cart) { if (d < 13) carts++; if (d < m) { m = d; s = l } } }
      if (edge > 0) {
        if (road) r(x + i, y + j, 2, 2, edge < 2.5 ? GRASS[2] : GRASS[hash3(a, b, 32) < .2 ? 4 : hash3(a, b, 33) < .12 ? 2 : 3])
        continue
      }
      const e = Math.abs(m - 9 + rough(a, b, 9) * 1.6)
      let c = DIRT[edge > -2.5 ? 2 : hash3(a, b, 34) < .1 ? 2 : hash3(a, b, 35) < .1 ? 4 : 3]
      if (e < 2) c = Math.floor(s / 3) % 4 ? '#b18249' : '#a37440'
      else if (e < 3.4) c = m > 9 ? '#edcb90' : '#c4965a'
      else if (m < 4 && carts === 1 && rough(a, b, 5) > -.18 && hash3(Math.floor(s / 34), 1, 7) < .78) c = ['#8fb552', '#7da347', '#a9c95f'][(hash3(a, b, 8) * 3) | 0]
      r(x + i, y + j, 2, 2, c)
    }
  },
  // A low hill: a bright top, and on the south side a grassy slope in the shade.
  knoll(r, x, y, q) {
    if (!'.#'.includes(q.rows[q.y][q.x])) return
    const cx = (q.x0 + q.x1 + 1) * 12, rx = (q.x1 - q.x0 + 1) * 12, cy = (q.y0 + q.y1) * 12, ry = (q.y1 - q.y0) * 12, HIGH = 17
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, u = (a - cx) / rx, wide = Math.sqrt(Math.max(0, 1 - u * u)), bump = (hash3(a >> 3, 4, 36) - .5) * 5
      if (Math.abs(u) >= 1) continue
      const foot = cy + ry * wide + bump + Math.sin(a * .05 + cx) * 5, slope = HIGH * Math.min(1, wide * 1.5), d = foot - b  // d: pixels above the foot of the slope
      if (d < -4 || b < cy - ry * wide) continue
      if (d < 0) r(x + i, y + j, 2, 2, '#4f7a3a55')
      else if (d < slope) { const k = d / slope; r(x + i, y + j, 2, 2, hash3(a >> 1, b >> 2, 37) < .3 ? '#6b9a44' : k > .84 ? '#a5cc62' : k > .5 ? '#8ab650' : '#79a648') }
      else if (d < slope + 3) r(x + i, y + j, 2, 2, '#d9f09b')
      else { const k = (1 - Math.hypot(u, (b - cy) / ry)) * 1.6 - ((i + j) % 4 ? .1 : .45); if (k + (hash3(a >> 4, b >> 3, 39) - .5) * .9 > .25 && hash3(a, b, 38) < .4) r(x + i, y + j, 2, 2, '#c9e58577') }
    }
  },
  // Soil and stems under the standing grain; its edge frays into the grass.
  grain(r, x, y, q) {
    const { crop, whole, over } = fields[q.v], kind = whole(q.x, q.y)
    if (kind < 0) return
    const near = !kind && over(q.x, q.y)
    const [soil, dark, light] = crop === 'flax' ? ['#7a9c4c', '#64853f', '#8fb35a'] : crop === 'barley' ? ['#a99f55', '#8d8545', '#c0b56a'] : crop === 'buckwheat' ? ['#8f9a58', '#7a8349', '#a9ad6c'] : ['#b88f45', '#9a7436', '#d2aa57']
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, m = kind ? 30 : near(i, j) + rough(a, b, 12) * 5
      if (m < -4 || m < 1 && hash3(a, b, 13) < .55 || hash3(a, b, 13) < .08) continue
      r(x + i, y + j, 2, 2, m < 1 ? '#8fa650' : hash3(a, b, 14) < .24 ? light : hash3(a >> 2, b, 15) < .4 ? dark : soil)
    }
  },
  // A mown field: pale bands as the scythe left them, with short stubble in rows.
  stubble(r, x, y, q) {
    const { whole, over } = fields[q.v], kind = whole(q.x, q.y)
    if (kind < 0) return
    const near = !kind && over(q.x, q.y)
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, m = kind ? 30 : near(i, j) + (hash3(a >> 3, b >> 3, 40) - .5) * 14
      if (m < 0 || m < 7 && hash3(a, b, 39) < .5) continue
      const bent = b + Math.sin(a * .012) * 16 + a * .12, row = mod(Math.floor(bent / 2), 9), band = mod(Math.floor(bent / 54), 2)
      const c = row === 0 ? '#c9a04c' : row === 1 ? '#f0db8e' : hash3(a, b, 41) < .16 ? '#e9d283' : band ? '#d8c871' : '#cbc068'
      if (row > 1 && hash3(a, b, 42) < .2) continue  // green shows through
      if (row === 0 && hash3(a >> 1, b, 43) < .3) continue
      r(x + i, y + j, 2, 2, c)
    }
  },
  // Tulips in beds that bend with the ditch, a colour to every third row and bare soil between.
  tulipfield(r, x, y, q) {
    const { margin, whole, over } = fields[q.v], kind = whole(q.x, q.y)
    if (kind < 0) return
    const near = !kind && over(q.x, q.y)
    const wave = a => Math.sin(a * .018 + .6) * 13 + Math.sin(a * .047) * 3
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j
      if (!kind && near(i, j) + rough(a, b, 51) * 8 < 0) continue
      const k = mod(b - wave(a), 44)
      if (k > 37 ? hash3(a, b, 52) < .85 : hash3(a, b, 53) < .5) r(x + i, y + j, 2, 2, k > 37 ? (hash3(a, b, 54) < .3 ? '#b08a58' : '#c49f69') : hash3(a, b, 55) < .4 ? '#8a6a3f' : '#7f9a4a')
    }
    const from = q.y * T, plants = []
    for (let i = 0; i < 4; i++) {
      const a = q.x * T + 3 + i * 6 + Math.round(hash3(q.x * 4 + i, q.y, 56) * 2), w = wave(a)
      for (let n = Math.floor((from - w) / 11) - 1; n * 11 + w < from + T + 11; n++) {
        const line = mod(n, 4), seed = n * 97 + q.x * 4 + i, b = Math.round(n * 11 + w + (hash3(seed, 1, 57) - .5) * 5)
        if (line === 3 || b < from || b >= from + T) continue
        const m = kind ? 30 : margin(a, b)
        if (m < 2 || hash3(seed, 2, 57) < (m < 9 ? .45 : .06)) continue
        plants.push([a - q.x * T, b - from, Math.floor(n / 4), seed])
      }
    }
    for (const [i, j, bed, seed] of plants.sort((a, b) => a[1] - b[1])) {
      const [deep, mid, light] = TULIPS[mod(hash3(seed, 3, 57) < .05 ? bed + 2 : bed, 6)], h = 6 + Math.floor(hash3(seed, 4, 57) * 4), a = x + i, b = y + j, lean = hash3(seed, 5, 57) < .3 ? 1 : 0
      r(a, b - h, 1, h + 1, '#3f7a3c'); r(a - 2, b - 4, 1, 4, '#5f9e47'); r(a + 2, b - 5, 1, 4, '#79b85a'); r(a - 1, b - 1, 3, 1, '#4f8a45')
      if (hash3(seed, 6, 57) < .16) { r(a, b - h - 3, 2, 4, mid); r(a, b - h - 3, 1, 2, light) }  // still a bud
      else { r(a - 2 + lean, b - h - 3, 5, 4, mid); r(a - 1 + lean, b - h + 1, 3, 1, deep); r(a + 2 + lean, b - h - 2, 1, 3, deep); r(a - 2 + lean, b - h - 4, 1, 2, mid); r(a + lean, b - h - 4, 1, 2, light); r(a + 2 + lean, b - h - 4, 1, 2, mid); r(a - 2 + lean, b - h - 2, 1, 2, light) }
    }
  },
  // Trodden earth around the ruin, with stones that fell off it.
  yard(r, x, y, q) {
    const [cx, cy, a0, b0] = q.v
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, e = Math.hypot((a - cx * T - 12) / a0 / T, (b - cy * T - 12) / b0 / T) + (hash3(a >> 3, b >> 2, 61) - .5) * .22 + rough(a, b, 62) * .1
      if (e < .98 && !(e > .7 && hash3(a, b, 63) < .5)) r(x + i, y + j, 2, 2, hash3(a, b, 64) < .2 ? '#8f9a58' : hash3(a >> 1, b, 65) < .3 ? '#b49a66' : '#a58c5c')
    }
    if (q.n(1) < .5) { const a = x + 3 + q.n(2) * 14, b = y + 6 + q.n(3) * 12; r(a, b + 1, 7, 4, '#5f584f'); r(a, b, 6, 4, '#978f84'); r(a, b, 6, 1, '#bdb5a8') }
  },
  // The threshing floor: earth stamped hard, and the ring the stone roller goes around in.
  threshing(r, x, y, q) {
    const [cx, cy, a0, b0] = q.v
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, e = Math.hypot((a - cx * T - 12) / a0 / T, (b - cy * T - 12) / b0 / T), way = Math.abs(e - .66), edge = e + rough(a, b, 71) * .06
      if (edge > 1) continue
      let c = hash3(a >> 1, b, 72) < .18 ? '#d9ba80' : hash3(a, b, 73) < .1 ? '#b8935c' : '#cda86e'
      if (edge > .93) c = b > cy * T + 12 ? '#a17c4a' : '#e9cf9a'
      else if (way < .16 && Math.floor(Math.atan2((b - cy * T - 12) * a0 / b0, a - cx * T - 12) * 26) % 2 === 0) c = '#ba945c'
      if (hash3(a, b, 74) < (e < .5 ? .3 : .12)) c = hash3(a, b, 75) < .5 ? '#f0d182' : '#dcb458'  // chaff and ears
      r(x + i, y + j, 2, 2, c)
    }
  },
  // Pumpkin vines creep over the ground.
  vines(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '.' && q.rows[q.y][q.x] !== '#' || q.n(1) > q.k * 1.3) return
    for (let i = 0; i < 24; i += 2) r(x + i, y + 13 + Math.round(Math.sin((q.x * T + i) * .19 + q.y * 2) * 5), 2, 1, '#4f8a45')
    for (let k = 0; k < 5; k++) { const a = x + 2 + q.n(k + 2) * 16, b = y + 4 + q.n(k + 12) * 14; r(a, b + 1, 7, 4, '#3f7a3c'); r(a + 1, b, 5, 5, '#5f9e47'); r(a + 1, b + 1, 2, 2, '#8cc678'); r(a + 3, b, 1, 5, '#4f8a45'); if (k === 3) { r(a + 7, b, 4, 3, '#f2a83a'); r(a + 8, b + 1, 1, 1, '#fff0a0') } }
  },
  // Where something very heavy sleeps on its back, head to the west: the shape of its picture in
  // windmill_meadow_snorlax.js, pressed into the grain. A swathe shows how it rolled to the road.
  flattened(r, x, y, q) {
    if ('=~'.includes(q.rows[q.y][q.x])) return
    const [[cx, cy, a0, b0], line] = q.v, u0 = cx * T + 12, v0 = cy * T + 12, list = beside(line, q.x, q.y, 30)
    const SHAPE = [[8, -20, 60, 27], [-52, -26, 27, 23], [-68, -46, 8, 10], [-41, -49, 8, 9], [60, -14, 17, 14], [46, -10, 16, 13], [-19, 2, 22, 9]]
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, u = a - u0, v = b - v0, e = Math.hypot(u / a0 / T, v / b0 / T), [d, l] = along(list, a, b), way = d + rough(a, b, 21) * 7
      if (e > .99 + rough(a, b, 20) * .1 && way > 23) continue
      const press = (m, n) => Math.min(...SHAPE.map(([s, t, p, o]) => Math.hypot((u + m - s) / p, (v + n - t) / o))) < 1
      const turn = Math.atan2(v / b0, u / a0), lay = hash3((turn * 30 + e * 9) | 0, (e * 26) | 0, 22), here = press(0, 0)
      let c = lay < .3 ? '#d4ab52' : lay < .75 ? '#e2bd64' : '#f0d182'
      if (e < 1.04) {
        if (here) { const flat = hash3(a >> 3, b >> 1, 24); c = !press(0, -5) ? '#7d5524' : !press(-4, 0) ? '#8f6530' : !press(0, 5) ? '#e2b765' : flat < .25 ? '#a5762f' : flat > .85 ? '#c6984a' : '#b68739' }
        else if (press(0, -4) || press(0, 5)) c = '#fbe8a8'
        else if (e > .9) c = lay < .5 ? '#b98f43' : '#d4ab52'
      } else if (way > 19) c = lay < .5 ? '#c39a48' : '#d4ab52'
      else if ((l + (d * d) / 40) % 30 < 4) c = '#b48a40'  // every turn left a dent
      r(x + i, y + j, 2, 2, c)
    }
  },
  // Narrow footpaths through the grain and over the grass, given as lines.
  footpath(r, x, y, q) {
    if ('=~+'.includes(q.rows[q.y][q.x])) return
    const near = q.v.flatMap(line => beside(line, q.x, q.y, 14))
    if (!near.length) return
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, d = along(near, a, b)[0] + rough(a, b, 44) * 3 + (hash3(a >> 3, b >> 3, 45) - .5) * 4
      if (d < 8) r(x + i, y + j, 2, 2, d > 6 ? '#b9a45c' : hash3(a, b, 46) < .15 ? '#c89a5c' : hash3(a, b, 47) < .1 ? '#efd29a' : '#ddb67c')
    }
  },
  // Poppies and cornflowers along the edges of the fields only.
  poppies(r, x, y, q) {
    if (q.rows[q.y][q.x] === '=' || q.rows[q.y][q.x] === '#') return
    const near = fields.filter(f => STANDING.includes(f.crop) && f.whole(q.x, q.y) === 0)
    if (near.length) for (let k = 0; k < 7; k++) {
      const a = 2 + q.n(k + 7) * 19, b = 5 + q.n(k + 17) * 16, m = Math.max(...near.map(f => f.margin(q.x * T + a, q.y * T + b)))
      if (m < -3 && m > -15 && q.n(k) < .6) flower(r, x + a, y + b, k % 4 === 3 ? '#5f86dc' : k % 2 ? '#e2452f' : '#f0603f', '#3a2438', k % 4 === 3 ? 0 : 1)
    }
  },
  // Reeds along every shore; the bank itself is painted by shores.js.
  banks(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '.') return
    for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) if ('~'.includes(q.rows[q.y + j]?.[q.x + i] ?? '.')) for (let k = 0; k < 24; k += 2) {
      if (q.n(k + 60 + j) < (q.n(j + 90) < .3 ? .22 : .015)) { const a = x + (i > 0 ? 18 : i < 0 ? 4 : k), b = y + (j > 0 ? 20 : j < 0 ? 12 : k); for (let n = -1; n < 2; n++) { r(a + n * 3, b - 8 - (n ? 0 : 4), 1, 9 + (n ? 0 : 4), '#5f8a3e'); r(a + n * 3, b - 10 - (n ? 0 : 4), 2, 4, n ? '#8a5a35' : '#7a4a2a') } }
    }
  },
  // Two ridges to a cell with cabbages, beets and carrots, a kind to each ridge.
  beds(r, x, y, q) {
    const LEAVES = [['#4f8f52', '#8cc678', '#d3ecae'], ['#5b8f3f', '#8dbb4c', '#c8506f'], ['#4c9a48', '#7cc65e', '#f0914a']]
    r(x, y, 24, 24, '#8d6841')
    for (let k = 0; k < 2; k++) {
      const top = y + 3 + k * 12, kind = LEAVES[((q.y * 2 + k) * 2 + (q.x0 > 20 ? 1 : 0)) % 3]
      r(x, top, 24, 8, '#a67c50'); r(x, top, 24, 1, '#c79c69'); r(x, top + 8, 24, 2, '#74522f')
      for (let i = 0; i < 2; i++) {
        const a = x + 1 + i * 12 + Math.round(q.n(k * 2 + i) * 2), b = top - 4 + Math.round(q.n(k * 2 + i + 9))
        if (q.n(k * 2 + i + 20) < .1) { r(a + 3, b + 7, 4, 2, '#74522f'); continue }  // already picked
        const [deep, mid, heart] = kind
        r(a + 1, b + 9, 9, 1, '#5b3f2699'); r(a + 1, b + 2, 9, 6, deep); r(a + 2, b + 1, 7, 8, deep); r(a, b + 4, 11, 2, deep)
        r(a + 2, b + 2, 3, 3, mid); r(a + 6, b + 2, 3, 3, mid); r(a + 1, b + 5, 3, 2, mid); r(a + 7, b + 5, 3, 2, mid); r(a + 4, b + 6, 3, 2, mid); r(a + 5, b + 1, 1, 7, deep)
        r(a + 4, b + 4, 3, 2, heart)
      }
    }
  },
}
