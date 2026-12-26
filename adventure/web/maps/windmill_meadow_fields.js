// Windmill Meadow: where a field begins and ends, to the pixel. The outlines and everything that
// grain keeps away from (roads, water, paths, trees, clearings) come from the 'land' decal of
// server/world/maps/windmill_meadow.py, which decides the cells by the same rule. So the edges of
// the fields run along the roads and the ditch in curves. Used by the ground painters, which also
// run in the terrain worker, and by the standing grain.
const T = 24, FAR = 60
const px = ([x, y]) => [x * T + 12, y * T + 12]
const segments = (line, closed) => (closed ? line : line.slice(1)).map((q, i) => [...px(closed ? line.at(i - 1) : line[i]), ...px(q)])
function away([a, b, c, d], u, v) {
  const x = c - a, y = d - b, k = Math.max(0, Math.min(1, ((u - a) * x + (v - b) * y) / ((x * x + y * y) || 1)))
  return Math.hypot(u - a - x * k, v - b - y * k)
}
// A slow wave, so that no edge is exactly parallel to its road.
const wobble = (u, v) => 2.2 * (Math.sin(u * .071 + v * .043) + Math.sin(v * .083 - u * .037 + 2))

const lands = new WeakMap()
// { crop, margin(u, v), whole(x, y), over(x, y) } for every plot. margin: pixels inside the edge, negative
// outside, at most FAR; whole: 1 when a cell lies inside with room to spare, -1 outside, 0 mixed.
export function plots(land) {
  if (lands.has(land)) return lands.get(land)
  const lines = land.away.flatMap(([gap, line]) => segments(line).map(s => [s, gap * T]))
  const near = new Map()  // roads, water and paths in reach of a cell; the same for all plots
  const beside = (x, y) => {
    const key = y * 100 + x
    if (!near.has(key)) near.set(key, lines.filter(([s, gap]) => away(s, x * T + 12, y * T + 12) < gap + FAR + 17))
    return near.get(key)
  }
  const out = land.plots.map(([crop, edge]) => {
    const sides = segments(edge, true), mine = new Map()
    const within = (u, v) => { let odd = false; for (const [a, b, c, d] of sides) if ((b > v) !== (d > v) && u < a + (v - b) * (c - a) / (d - b)) odd = !odd; return odd }
    const cell = (x, y) => {
      const key = y * 100 + x, u = x * T + 12, v = y * T + 12
      if (!mine.has(key)) mine.set(key, { edges: sides.filter(s => away(s, u, v) < FAR + 17), side: within(u, v), holes: land.clear.filter(([a, b, p, q]) => Math.abs(a - x) < p + 4 && Math.abs(b - y) < q + 4) })
      return mine.get(key)
    }
    const margin = (u, v) => {
      const x = Math.floor(u / T), y = Math.floor(v / T)
      let m = FAR
      const { edges, holes, side } = cell(x, y)
      for (const s of edges) m = Math.min(m, away(s, u, v))
      if (edges.length ? !within(u, v) : !side) m = -m
      for (const [s, gap] of beside(x, y)) m = Math.min(m, away(s, u, v) - gap)
      for (const [a, b, p, q] of holes) m = Math.min(m, (Math.hypot((u - a * T - 12) / p, (v - b * T - 12) / q) / T - 1) * Math.min(p, q) * T)
      return m + wobble(u, v)
    }
    const kinds = new Map()
    const whole = (x, y) => {
      const key = y * 100 + x
      if (!kinds.has(key)) { const m = margin(x * T + 12, y * T + 12); kinds.set(key, m > 24 ? 1 : m < -24 ? -1 : 0) }
      return kinds.get(key)
    }
    // The margin all over one cell from 25 samples, for painters that ask for every pixel.
    const over = (x, y) => {
      const q = []
      for (let j = 0; j < 5; j++) for (let i = 0; i < 5; i++) q.push(margin(x * T + Math.min(i * 6, 23.9), y * T + Math.min(j * 6, 23.9)))
      return (i, j) => { const a = i / 6 | 0, b = j / 6 | 0, u = i / 6 - a, v = j / 6 - b, n = b * 5 + a; return (q[n] * (1 - u) + q[n + 1] * u) * (1 - v) + (q[n + 5] * (1 - u) + q[n + 6] * u) * v }
    }
    return { crop, margin, whole, over }
  })
  lands.set(land, out)
  return out
}
export const landOf = look => look.decals?.find(d => d[0] === 'land')?.[5]
export const STANDING = ['wheat', 'barley', 'flax', 'buckwheat']
