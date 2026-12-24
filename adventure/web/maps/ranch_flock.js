// The eleven sheep of the ranch. By day they graze under the oak, from 17:00 they walk home in
// single file past old Damai, sleep in the fold and go out again at 6:30. Where a sheep is follows
// from the clock alone; only small things (making way, seeking shelter) are remembered.
const T = 24, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v)), mix = (a, b, k) => a + (b - a) * k, soft = k => k * k * (3 - 2 * k)
const rnd = (a, b = 0) => { const s = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return s - Math.floor(s) }
const FACE = (dx, dy) => (Math.round(Math.atan2(-dx, dy) * 4 / Math.PI) + 8) % 8
export const COUNT = 11
const LEAVE = 1020, GAP = 7, OUT = 390, PACE = 13.5  // minutes of the day; pixels per minute
const DOG_ROW = V(25)
// Grazing places in the paddock and sleeping places in the fold.
const GRASS = [[9, 38.4], [10.4, 32.2], [13, 36], [16.6, 36.4], [8.9, 33.4], [11.6, 38.6], [13.4, 40.2], [17.6, 38], [10.8, 40.4], [12.8, 33.2], [16.8, 33.8]]
// What stands in the paddock, as rounded boxes no sheep walks into: oak, both troughs, hay, feed
// post; centre and half size in cells.
const BLOCKS = [[8.5, 42, 1.4], [10, 35, 1.3], [16.5, 42, 1.4], [15.5, 39, 1.4], [18, 31, .9]].map(([x, y, a]) => [U(x), V(y) - 6, a * T, .72 * T])
function keep(u, v) {
  if (v < V(30)) return [u, v]
  for (const [a, b, w, h] of BLOCKS) { const x = (u - a) / w, y = (v - b) / h, d = (x ** 4 + y ** 4) ** .25; if (d < 1) { u = a + (d ? x / d : 1) * w; v = b + (d ? y / d : 0) * h } }
  return [clamp(u, U(8), U(18)), Math.abs(u - U(15)) < 26 ? Math.min(v, V(42)) : clamp(v, V(30.6), V(42))]
}
const BED = [[14, 19], [16, 20], [18, 20], [14.4, 20.6], [15.4, 19.2], [18.4, 19.2], [16.4, 18.4], [17.4, 19.6], [15.2, 17.8], [19, 20.1], [14, 18]]
const GATE = [[14.6, 32], [15.1, 29], [15.4, 25], [15.5, 22], [15.6, 20]]
const paths = GRASS.map((g, i) => [g, ...GATE, BED[i]].map(([x, y]) => [U(x), V(y)]))
const measure = p => p.slice(1).reduce((s, [a, b], n) => s + Math.hypot(a - p[n][0], b - p[n][1]), 0)
const lengths = paths.map(measure)
const toDog = paths.map(p => { let s = 0; for (let n = 1; n < p.length; n++) { const [a, b] = p[n - 1], [x, y] = p[n], d = Math.hypot(x - a, y - b); if (y <= DOG_ROW) return s + d * (b - DOG_ROW) / (b - y); s += d } return s })
const leaves = (() => { // those next to the gate go first, and each passes the dog after the last one
  const order = toDog.map((d, i) => i).sort((a, b) => toDog[a] - toDog[b]), first = toDog[order[0]] / PACE, out = []
  order.forEach((i, n) => { out[i] = LEAVE + first + n * GAP - toDog[i] / PACE }); return out
})()
function along(path, s) {
  for (let n = 1; n < path.length; n++) { const [a, b] = path[n - 1], [x, y] = path[n], d = Math.hypot(x - a, y - b); if (s <= d) return [a + (x - a) * s / d, b + (y - b) * s / d, x - a, y - b]; s -= d }
  return [...path.at(-1), 0, 1]
}
// How many have walked past the dog this evening.
export const passing = minutes => leaves.filter((m, i) => minutes >= m + toDog[i] / PACE).length
// How far sheep i is on its way home, in pixels: 0 on the pasture.
function way(i, m) {
  const out = OUT + (COUNT - 1 - i) * 4
  if (m < out) return lengths[i]
  if (m < leaves[i]) return clamp(lengths[i] - (m - out) * PACE, 0, lengths[i])
  return Math.min(lengths[i], (m - leaves[i]) * PACE)
}
// Between two bites a sheep wanders a few steps.
function browse(i, t, span = 34) {
  const q = t / (11 + i % 4) + i * .37, n = Math.floor(q), k = soft(clamp((q - n) * 4)), at = m => [(rnd(i, m) - .5) * span * 2, (rnd(i, m + 50) - .5) * span], a = at(n), b = at(n + 1)
  return { x: mix(a[0], b[0], k), y: mix(a[1], b[1], k), dx: b[0] - a[0], dy: b[1] - a[1], walk: k > 0 && k < 1 }
}
// The clock of the game runs in whole minutes, three to a second; in between it is smoothed here.
export function clock(o, minutes, dt) {
  if (o.m === undefined || Math.abs(minutes - o.m) > 6) o.m = minutes
  else if (dt) o.m += dt * 3 + (minutes + .5 - o.m - dt * 3) * Math.min(1, dt * .6)
  return o.m
}
const near = (people, u, v) => people.reduce((b, p) => Math.hypot(p[0] - u, p[1] - v) < Math.hypot(b[0] - u, b[1] - v) ? p : b, [-9999, -9999])

export default {
  forms: ['mareep'],
  draw(E) {
    const { t, o, objects, people, view, art } = E, dt = o.t === undefined ? 0 : clamp(t - o.t, 0, .1)
    o.t = t
    const m = clock(o, E.minutes ?? 720, dt)
    if (view.x > 24 * T || view.y > 45 * T || view.y + view.h < 13 * T) return
    o.wet = clamp((o.wet ?? ((E.wet || 0) > .3 ? 1 : 0)) + ((E.wet || 0) > .3 ? dt : -dt) * .16)
    const call = E.row('ranch_bucket')?.ago ?? 99, caller = near(people, U(17), V(32))
    for (let i = 0; i < COUNT; i++) {
      const w = way(i, m), q = browse(i, t), home = w >= lengths[i], grazing = w <= 0
      let [u, v, dx, dy] = along(paths[i], w), walk = !home && !grazing, sleeps = home && (m > 1140 || m < 380)
      if (m < leaves[i] - 1 && !grazing) { dx = -dx; dy = -dy }
      const free = clamp((Math.min(leaves[i] - m, m - 460) / 12)) * (grazing ? 1 : 0)
      if (grazing) { u += q.x * free; v += q.y * free; dx = q.dx; dy = q.dy; walk = q.walk && free > .5 }
      // In the rain they stand together under the oak.
      if (grazing && o.wet) { const a = i * 2.4, k = soft(o.wet), x = U(10.2 + i % 6 * .72), y = V(41.05 + (i / 6 | 0) * .85) + Math.sin(a) * 3; if (k < 1) { dx = x - u; dy = y - v; walk = true } else walk = false; u = mix(u, x, k); v = mix(v, y, k) }
      // The bucket rattles: all of them come running, and go back when it is empty.
      if (grazing && call < 34) {
        const a = 1 + i * .39, x = U(16.2) - Math.sin(a * .8) * (26 + i % 3 * 15) , y = V(33.2) + (i - 4) * 9 * .8 + (i % 3) * 8, far = Math.hypot(x - u, y - v), come = clamp((call - .25 - i * .06) * 135 / far), back = clamp((call - 16 - i * .5) * 38 / far), k = soft(come) * (1 - soft(back))
        const run = come < 1 && come > 0, off = back > 0 && back < 1
        if (k > 0) { if (run) { dx = x - u; dy = y - v } else if (off) { dx = u - x; dy = v - y } else { dx = (caller[0] > 0 ? caller[0] : U(17)) - x; dy = (caller[1] > 0 ? caller[1] : V(32)) - y } walk = run || off; u = mix(u, x, k); v = mix(v, y, k); if (run) v -= Math.abs(Math.sin(t * 11 + i)) * 4 }
      }
      // Whoever walks into them is given way.
      const p = near(people, u, v), d = Math.hypot(p[0] - u, p[1] - v) || 1, give = o[i] ||= [0, 0], push = !sleeps && d < 24 && call > 16 ? 24 - d : 0
      give[0] += ((u - p[0]) / d * push - give[0]) * Math.min(1, dt * 5); give[1] += ((v - p[1]) / d * push - give[1]) * Math.min(1, dt * 5)
      u += give[0]; v += give[1]
      ;[u, v] = keep(u, v)
      if (u < view.x - 40 || u > view.x + view.w + 40 || v < view.y - 10 || v > view.y + view.h + 60) continue
      const face = push > 6 ? FACE(p[0] - u, p[1] - v) : FACE(dx, dy), size = .86 + rnd(i, 3) * .2
      objects.push([v, () => {
        E.wild('mareep', u, v, sleeps ? [1, 7, 2, 6][i % 4] : face, sleeps ? 'Sleep' : walk ? 'Walk' : 'Idle', size, t * (sleeps ? .5 : 1) + i * .7)
        // A blade of grass in the mouth of those who chew.
        if (grazing && !walk && !sleeps && i % 3 === 0 && face !== 4) art.rect(u - 1 + Math.round(Math.sin(t * 5 + i)), v - 9, 4, 1, '#6f9a4a')
        if (sleeps && i % 4 === 0) { const k = (t * .4 + i * .3) % 1; art.rect(u + 9 + k * 5, v - 20 - k * 11, 4, 1, '#ffffffbb'); art.rect(u + 11 + k * 5, v - 19 - k * 11, 1, 1, '#ffffffbb'); art.rect(u + 9 + k * 5, v - 18 - k * 11, 4, 1, '#ffffffbb') }
      }])
    }
  },
}

// Three lambs in the wattle pen. They race, they mob whoever takes the bottle, and at night they
// lie side by side in their shelter.
export const lambs = {
  forms: ['mareep'],
  draw(E) {
    const { t, o, objects, view, people, art, dark } = E, dt = o.t === undefined ? 0 : clamp(t - o.t, 0, .1)
    o.t = t
    if (view.x > 50 * T || view.x + view.w < 34 * T || view.y + view.h < 30 * T || view.y > 45 * T) return
    const call = E.row('ranch_bottle')?.ago ?? 99, who = near(people, U(45), V(36)), night = dark > .6
    for (let i = 0; i < 3; i++) {
      // A race round the hay, then a pause to get their breath back.
      const q = (t * .055 + i * .012) % 1, run = clamp(q / .55), a = soft(run) * Math.PI * 4 + i * .35 + 1, k = run < 1 && run > 0
      let u = U(41) + Math.cos(a) * (64 + i * 7), v = V(38.4) + Math.sin(a) * (38 + i * 4), dx = -Math.sin(a), dy = Math.cos(a), walk = k, hop = k ? Math.abs(Math.sin(t * 9 + i * 1.3)) * 5 : 0
      if (night) { u = U(45.3) + [0, 15, 32][i]; v = V(40) + [3, 6, 4][i]; walk = false; hop = 0 }
      else if (call < 30) {
        const x = U(45) + [-19, 0, 20][i], y = V(36) + [14, 21, 13][i], come = soft(clamp((call - i * .12) / 1.3)), back = soft(clamp((call - 14) / 4)), c = come * (1 - back)
        if (c > 0) { const moving = come < 1 || back > 0 && back < 1; dx = back ? u - x : x - u; dy = back ? v - y : y - v; u = mix(u, x, c); v = mix(v, y, c); if (moving) { walk = true; hop = Math.abs(Math.sin(t * 13 + i)) * 5 } else if (!back) { walk = false; dx = who[0] - u; dy = who[1] - v; u += Math.sin(t * 17 + i) * .8; hop = 0 } }
      }
      const seen = near(people, u, v), close = !walk && !night && call > 30 && Math.hypot(seen[0] - u, seen[1] - v) < 46
      if (close) { dx = seen[0] - u; dy = seen[1] - v; hop = Math.max(0, Math.sin(t * 6 + i * 2)) * 6 }
      objects.push([v, () => { if (hop) art.oval(u, v, 6, 2, '#1b2a2c33'); E.wild('mareep', u, v - hop, night ? [2, 6, 0][i] : FACE(dx, dy), night ? 'Sleep' : walk ? 'Walk' : 'Idle', .56 + i * .04, t * (night ? .5 : 1.6) + i) }])
    }
  },
}
