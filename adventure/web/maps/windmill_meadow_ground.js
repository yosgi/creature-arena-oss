// Windmill Meadow: patterns on the ground, baked into the terrain. q is the cell with the extent
// of its decal; see ground() in map_detail.js.
import { zonePalette } from '../palette.js'
import { hash3 } from './pix.js'
import { planted } from './windmill_meadow_art.js'

const T = 24, LAND = '#acce65'  // as in looks.py
const ink = ramp => ramp.map(c => `rgb(${c.map(Math.round).join()})`)
const { dirt, ground } = zonePalette({ land: LAND }).ramps, DIRT = ink(dirt), GRASS = ink(ground)
const rough = (x, y, s) => hash3(x >> 1, y >> 1, s) - .5
const grown = (q, i, j) => q.rows[q.y + j]?.[q.x + i] === ','
// Distance in pixels from a point to a line of cells, and how far along it.
function along(line, a, b) {
  let best = [1e9, 0], run = 0
  for (let n = 0; n + 1 < line.length; n++) {
    const [x0, y0] = line[n].map(v => v * T + 12), [x1, y1] = line[n + 1].map(v => v * T + 12), u = x1 - x0, w = y1 - y0, len = Math.hypot(u, w) || 1
    const k = Math.max(0, Math.min(1, ((a - x0) * u + (b - y0) * w) / (len * len))), d = Math.hypot(a - x0 - u * k, b - y0 - w * k)
    if (d < best[0]) best = [d, run + k * len]
    run += len
  }
  return best
}
// Corners of the tracks rounded twice, so that the ruts bend like a cart does.
const rounded = new Map()
function smooth(line) {
  const key = JSON.stringify(line)
  if (!rounded.has(key)) {
    let out = line
    for (let n = 0; n < 2; n++) out = [out[0], ...out.slice(0, -1).flatMap(([a, b], i) => { const [c, d] = out[i + 1]; return [[a * .75 + c * .25, b * .75 + d * .25], [a * .25 + c * .75, b * .25 + d * .75]] }), out.at(-1)]
    rounded.set(key, out)
  }
  return rounded.get(key)
}
function flower(r, a, b, petal, heart, big = 0) {
  r(a, b + 2, 1, 4, '#5b8a3c'); r(a - 1 - big, b, 3 + big * 2, 2, petal); r(a, b - 1, 1 + big, 4, petal); r(a, b, 1, 1, heart)
}

export const GROUND = {
  flow() {},  // only the path of the water; the boats need it, see windmill_meadow_live.js
  // The tracks as people see them: smooth curves with grassy verges, two ruts and a strip of grass
  // between them. It repaints the square cells of the road; narrow paths have no ruts.
  ruts(r, x, y, q) {
    const near = q.v.filter(([, line]) => line.some(([a, b], n) => n && Math.min(a, line[n - 1][0]) < q.x + 3 && Math.max(a, line[n - 1][0]) > q.x - 3 && Math.min(b, line[n - 1][1]) < q.y + 3 && Math.max(b, line[n - 1][1]) > q.y - 3)).map(([half, line]) => [half > 1, smooth(line)])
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
      const foot = cy + ry * wide + bump, slope = HIGH * Math.min(1, wide * 1.5), d = foot - b  // d: pixels above the foot of the slope
      if (d < -4 || b < cy - ry * wide) continue
      if (d < 0) r(x + i, y + j, 2, 2, '#4f7a3a55')
      else if (d < slope) { const k = d / slope; r(x + i, y + j, 2, 2, hash3(a >> 1, b >> 2, 37) < .3 ? '#6b9a44' : k > .84 ? '#a5cc62' : k > .5 ? '#8ab650' : '#79a648') }
      else if (d < slope + 3) r(x + i, y + j, 2, 2, '#d9f09b')
      else { const k = (1 - Math.hypot(u, (b - cy) / ry)) * 1.6 - ((i + j) % 4 ? .1 : .45); if (k > .1 && hash3(a, b, 38) < .5) r(x + i, y + j, 2, 2, '#c9e58577') }
    }
  },
  // Soil and stems under the standing grain, with ragged edges.
  grain(r, x, y, q) {
    const [soil, dark, light] = q.v === 'flax' ? ['#7a9c4c', '#64853f', '#8fb35a'] : q.v === 'barley' ? ['#a99f55', '#8d8545', '#c0b56a'] : ['#b88f45', '#9a7436', '#d2aa57']
    for (const n of [-1, 1]) for (const m of [-1, 1]) if (planted(q.rows, q.x, q.y, m, n)) for (let j = n < 0 ? 0 : 12; j < (n < 0 ? 12 : 24); j += 2) for (let i = m < 0 ? 0 : 12; i < (m < 0 ? 12 : 24); i += 2) {
      const a = q.x * T + i, b = q.y * T + j
      if (hash3(a, b, 13) < .08) continue
      r(x + i, y + j, 2, 2, hash3(a, b, 14) < .24 ? light : hash3(a >> 2, b, 15) < .4 ? dark : soil)
    }
  },
  // A mown field: pale bands as the scythe left them, with short stubble in rows.
  stubble(r, x, y, q) {
    if (q.rows[q.y][q.x] === ',') return
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, u = (a - (q.x0 + q.x1 + 1) * 12) / ((q.x1 - q.x0 + 1) * 12), w = (b - (q.y0 + q.y1 + 1) * 12) / ((q.y1 - q.y0 + 1) * 12)
      if (u ** 6 + w ** 6 + (hash3(a >> 3, b >> 3, 40) - .5) * .5 > .72) continue
      const row = Math.floor((b + Math.sin(a * .016) * 7) / 2) % 9, band = Math.floor((b + Math.sin(a * .016) * 7) / 54) % 2
      const c = row === 0 ? '#c9a04c' : row === 1 ? '#f0db8e' : hash3(a, b, 41) < .16 ? '#e9d283' : band ? '#d8c871' : '#cbc068'
      if (row > 1 && hash3(a, b, 42) < .2) continue  // green shows through
      if (row === 0 && hash3(a >> 1, b, 43) < .3) continue
      r(x + i, y + j, 2, 2, c)
    }
  },
  // Where something very heavy slept on its back: head with two ears, round body, arms and feet,
  // pressed into the grain. A swathe shows how it rolled down to the road.
  flattened(r, x, y, q) {
    if ('=~'.includes(q.rows[q.y][q.x])) return
    const [[cx, cy], line] = q.v, u0 = cx * T + 12, v0 = cy * T + 12
    const SHAPE = [[0, 10, 39, 33], [0, -28, 24, 17], [-17, -42, 7, 10], [17, -42, 7, 10], [-42, -4, 14, 9], [42, -4, 14, 9], [-21, 43, 12, 9], [21, 43, 12, 9]]
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, u = a - u0, v = b - v0, e = Math.hypot(u / 72, v / 66), [d, l] = along(line, a, b), way = d + rough(a, b, 21) * 7
      if (e > 1 + rough(a, b, 20) * .08 && way > 23) continue
      const press = (m, n) => Math.min(...SHAPE.map(([s, t, p, o]) => Math.hypot((u + m - s) / p, (v + n - t) / o))) < 1
      const lay = hash3(a >> 2, b >> 1, 22), here = press(0, 0)
      let c = lay < .3 ? '#d4ab52' : lay < .75 ? '#e2bd64' : '#f0d182'
      if (e < 1.02) { if (here) { const turn = Math.sin(Math.atan2(v - 8, u) * 3 + Math.hypot(u, v) * .11); c = !press(0, -4) ? '#7d5524' : !press(0, 4) ? '#dcae5a' : turn + lay > 1.1 ? '#c6984a' : turn + lay < -.1 ? '#a5762f' : '#b68739' }; else if (press(0, -4)) c = '#fbe8a8' }
      else if (way > 19) c = lay < .5 ? '#c39a48' : '#d4ab52'
      else if ((l + (d * d) / 40) % 30 < 4) c = '#b48a40'  // every turn left a dent
      r(x + i, y + j, 2, 2, c)
    }
  },
  // Narrow footpaths through the grain and over the grass, given as lines.
  footpath(r, x, y, q) {
    if ('=~+'.includes(q.rows[q.y][q.x])) return
    for (let j = 0; j < 24; j += 2) for (let i = 0; i < 24; i += 2) {
      const a = q.x * T + i, b = q.y * T + j, d = Math.min(...q.v.map(line => along(smooth(line), a, b)[0])) + rough(a, b, 44) * 3 + (hash3(a >> 3, b >> 3, 45) - .5) * 4
      if (d < 8) r(x + i, y + j, 2, 2, d > 6 ? '#b9a45c' : hash3(a, b, 46) < .15 ? '#c89a5c' : hash3(a, b, 47) < .1 ? '#efd29a' : '#ddb67c')
    }
  },
  // Poppies and cornflowers at the edge of the fields only.
  poppies(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '.' || ![[1, 0], [-1, 0], [0, 1], [0, -1]].some(([i, j]) => grown(q, i, j))) return
    for (let k = 0; k < 6; k++) if (q.n(k) < .62) flower(r, x + 2 + q.n(k + 7) * 19, y + 3 + q.n(k + 17) * 16, k % 4 === 3 ? '#5f86dc' : k % 2 ? '#e2452f' : '#f0603f', '#3a2438', k % 4 === 3 ? 0 : 1)
  },
  // Mud, tufts and reeds along every shore.
  banks(r, x, y, q) {
    if (q.rows[q.y][q.x] !== '.') return
    for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) if ('~'.includes(q.rows[q.y + j]?.[q.x + i] ?? '.')) for (let k = 0; k < 24; k += 2) {
      const w = 3 + Math.round(rough(q.x * T + (i ? 0 : k), q.y * T + (i ? k : 0), 25) * 4), c = k % 6 ? '#8f8a4a' : '#7c7a42'
      if (i) r(x + (i > 0 ? 24 - w : 0), y + k, w, 2, c); else r(x + k, y + (j > 0 ? 24 - w : 0), 2, w, c)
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
