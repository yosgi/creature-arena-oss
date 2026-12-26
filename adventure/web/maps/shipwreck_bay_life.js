// What moves in Shipwreck Bay, and how the village changes with the story: ash after the fire, timber and
// sailcloth while it is rebuilt, washing and a long table once people live there again. The state comes from the
// server (trip.bay in stories/bay.py); everything else follows from the clock, so two cameras agree.
const T = 24, TAU = Math.PI * 2, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), hash = (n, k = 1) => { const s = Math.sin(n * 127.1 + k * 311.7) * 43758.5453; return s - Math.floor(s) }
const seen = ({ view: { x, y, w, h } }, u, v, m = 90) => u > x - m && u < x + w + m && v > y - m && v < y + h + m
// The doorsteps of the five huts, in the order of `houses` in trip.bay.
export const HUTS = [[45, 28], [51, 28], [57, 28], [43, 35], [59, 34]]
export const TABLE = [58, 37]
// How the village stands: before the fire, in it, or so many days after it.
export function village(bay) {
  if (!bay || bay.phase === 'before') return { homely: true, day: -1 }
  if (bay.phase !== 'calm') return { homely: false, day: -1, fire: true }
  const day = bay.day || 0
  return { homely: day >= 4, day }
}
const ruined = (bay, n) => bay?.phase === 'calm' && bay.houses?.[n] === 'out'

// ---- Things of the map that move ----
const CLOTH = [['#5c8c8b', 13, 19], ['#f1e2c2', 11, 15], ['#a8644f', 12, 21], ['#7d8f55', 10, 14]]
function pane({ art, t, dark }, u, v, w, h, seed) {
  if (dark < .05 || hash(seed, 5) < .15) return
  art.rect(u, v, w, h, `rgba(255,214,132,${Math.min(.95, dark * 1.2).toFixed(2)})`)
  art.glow(u + w / 2, v + h / 2, 15 + Math.sin(t * 2.3 + seed) * .8, '#ffc76a44')
}
export const live = {
  // Four small sails on the pump; they stand still in a calm night.
  sb_pump(E, u, v) {
    const { art, t, wet } = E, a = t * (wet > .15 ? 1.9 : 1.1), y = v - 58
    for (let k = 0; k < 4; k++) {
      const q = a + k * TAU / 4, x1 = u + Math.cos(q) * 25, y1 = y + Math.sin(q) * 25, x2 = u + Math.cos(q + .42) * 22, y2 = y + Math.sin(q + .42) * 22
      for (let i = 0; i < 9; i++) { const s = .3 + i * .08; art.line(u + (x1 - u) * s, y + (y1 - y) * s, u + (x2 - u) * s, y + (y2 - y) * s, i % 4 === 3 ? '#b9a780' : '#e6d9b8', 2) }
      art.line(u, y, x1, y1, '#6b4a31', 2)
    }
    art.oval(u, y, 3, 3, '#6d7480')
    for (let i = 0; i < 3; i++) { const k = (t * .9 + i / 3) % 1; art.rect(u + 38 + k * 3, v - 8 + k * k * 9, 2, 2, '#bfe3e2') }
  },
  sb_post({ art, t, dark }, u, v) { if (dark > .1) { art.rect(u + 10, v - 49, 5, 7, '#fff2b8'); art.glow(u + 12, v - 45, 18 + Math.sin(t * 3 + u) * 1.5, '#ffd58a77') } },
  sb_basket({ art, t, dark }, u, v) {
    if (dark < .15) return
    for (let k = 0; k < 5; k++) { const h = 7 + Math.sin(t * 7 + k * 2) * 3; art.rect(u - 8 + k * 3.4, v - 52 - h, 3, h, k % 2 ? '#ff9a3e' : '#ffd35a') }
    art.glow(u, v - 56, 34 + Math.sin(t * 5) * 2, '#ff9a4a66')
  },
  // The washing is out when somebody lives here, by day and in dry weather.
  sb_wash({ art, t, dark, wet, trip }, u, v) {
    if (dark > .6 || wet > .15 || !village(trip?.bay).homely) return
    CLOTH.forEach(([hex, w, h], k) => {
      const x = u - 3 + k * 15
      for (let i = 0; i < w; i++) art.rect(x + i, v - 44 + Math.sin((x + i - u + 9) / 64 * Math.PI) * 5, 1, h + Math.sin(t * 2.2 - i * .5 + k * 2) * 1.2, i % 5 === 4 ? '#00000022' : hex)
      for (let i = 0; i < w; i++) if (i % 5 === 4) art.rect(x + i, v - 44 + Math.sin((x + i - u + 9) / 64 * Math.PI) * 5, 1, h, hex)
    })
  },
}
// The wreck: a lamp in the stern, light in the great hole and the pennant of patched cloth at the mast.
export function wreckLive(E, u, v) {
  const { art, t, dark } = E
  for (let i = 0; i < 16; i++) art.rect(u - 83 + i, v - 276 + Math.sin(t * 3 - i * .45) * (i * .14), 1, 8 - i * .4, i % 6 === 5 ? '#8a4f3e' : '#a8644f')
  for (let n = 0; n < 5; n++) if (n !== 3) pane(E, u - 228 + n * 12, v - 137, 8, 14, n + 3)
  if (dark > .05) {
    art.glow(u - 98, v - 46, 34 + Math.sin(t * 4) * 1.5, '#ffb35a55'); art.glow(u - 237, v - 188, 24, '#ffd58a77')
    art.glow(u, v - 16, 22, '#ffc76a44'); art.rect(u - 145, v - 82, 11, 9, '#ffd98a')
  }
}

// ---- The village by the day ----
function ash({ art, t }, u, v, n, day) {
  for (let k = 0; k < 9; k++) { const a = hash(n, k) * TAU, r = 18 + hash(k, n + 2) * 46; art.oval(u + Math.cos(a) * r, v - 4 + Math.sin(a) * r * .34, 7 + hash(k, 4) * 9, 2.5 + hash(k, 5) * 2.5, `rgba(58,50,52,${day ? .16 : .3})`) }
  if (!day) for (let k = 0; k < 6; k++) { const q = (t * .11 + hash(k, n + 9)) % 1; art.rect(u - 40 + hash(k, n) * 80 + Math.sin(q * 9 + k) * 6, v - 6 - q * 46, 2, 1, `rgba(120,112,112,${(.7 * (1 - q)).toFixed(2)})`) }
}
// Where timber and trestles stand while a hut is mended: beside it, off the road and the doorstep.
const YARD = [[2, 1], [2, 1], [-3, 1], [3, 0], [-3, 0]]
function rebuild(E) {
  const bay = E.trip?.bay, { day, fire } = village(bay)
  if (day < 0 && !fire) return
  HUTS.forEach(([x, y], n) => {
    const u = U(x), v = V(y)
    if (!seen(E, u, v, 130)) return
    if (day >= 0 && day <= 1 && bay.houses?.[n] !== 'whole') ash(E, u, v, n, day)
    // From the first morning a ruin is cleared and lies under sailcloth until its turn comes.
    if (day >= 1 && ruined(bay, n)) E.objects.push([v + 1, () => E.sprite('sb_cover', 0, u, v)])
    const [i, j] = YARD[n], a = U(x + i) + 6, b = V(y + j)
    if (day >= 1 && ['out', 'mend'].includes(bay.houses?.[n])) E.objects.push([b, () => E.sprite(bay.houses[n] === 'mend' ? 'sb_horse' : 'sb_timber', 0, a, b)])
  })
}
function table(E) {
  const { day } = village(E.trip?.bay), u = U(TABLE[0]), v = V(TABLE[1])
  if (day < 4 || !seen(E, u, v)) return
  E.objects.push([v, () => {
    E.sprite('sb_table', 0, u, v)
    for (let i = 0; i < 4; i++) { const q = (E.t * .25 + i / 4) % 1; E.art.oval(u + 27 + Math.sin(q * 5 + i) * 4, v - 36 - q * 20, 2 + q * 4, 1.6 + q * 3, `rgba(255,250,240,${(.4 * (1 - q)).toFixed(2)})`) }
  }])
}
// ---- Birds: small, white, with dark wing tips. Some glide over the bay, some sit on what is left of the masts ----
function gull({ art }, x, y, flap, k = 1) {
  art.line(x - 8 * k, y - flap * 4, x, y, '#f4f2ea', 2); art.line(x + 8 * k, y - flap * 4, x, y, '#f4f2ea', 2)
  art.rect(x - 9 * k, y - flap * 4 - 1, 2, 2, '#4a4f58'); art.rect(x + 8 * k, y - flap * 4 - 1, 2, 2, '#4a4f58'); art.rect(x - 1, y - 1, 3, 3, '#ffffff')
}
function birds(E) {
  if (E.dark > .5 || E.wet > .3 || E.trip?.bay?.phase === 'burn') return
  for (let k = 0; k < 5; k++) {
    const a = E.t * (.09 + hash(k) * .04) + k * 1.7, x = U([12, 33, 50, 24, 44][k]) + Math.cos(a) * (90 + k * 14), y = V([28, 26, 39, 42, 16][k]) - 70 + Math.sin(a) * 34
    if (seen(E, x, y)) E.objects.push([y + 400, () => { E.art.oval(x, y + 74, 6, 2, '#1b2a2c33'); gull(E, x, y, Math.sin(E.t * 6 + k) * (Math.sin(E.t * .7 + k) > 0 ? 1 : .15)) }])
  }
}
// The garden behind the second hut: cabbages, onions and beans on canes, bare earth for two days after the fire.
function garden(E) {
  const { day, fire } = village(E.trip?.bay), { art, t } = E
  if (!seen(E, U(50), V(22)) || fire) return
  const young = day >= 0 && day < 4
  for (let r = 0; r < 3; r++) for (let k = 0; k < 9; k++) {
    if (young && (day < 2 || hash(k, r) < .4)) continue
    const x = 49 * T + 9 + k * 10, y = 22 * T + 14 + r * 13, s = young ? .55 : 1, sway = Math.sin(t * 1.6 + k + r) * .8
    if (r === 0) { art.rect(x, y - 15 * s, 1, 15 * s, '#b48d62'); for (let i = 0; i < 4; i++) art.rect(x - 2 + (i % 2) * 3 + sway * .5, y - 3 - i * 3 * s, 3, 2, i % 3 ? '#6f9a4f' : '#87b15c'); if (!young && k % 2) art.rect(x + 2, y - 9, 1, 4, '#c8604a') }
    else if (r === 1) { art.oval(x, y - 3, 4.5 * s, 3.6 * s, '#4f7a45'); art.oval(x - .6, y - 4, 3 * s, 2.4 * s, '#8fbb6a'); art.rect(x - 1, y - 5, 2, 1, '#c3dc96') }
    else for (let i = -1; i < 2; i++) art.line(x + i, y, x + i * 3 + sway, y - 9 * s, i ? '#6f9a4f' : '#9cc06a', 1)
  }
}
// ---- What the things to do leave behind (server/activities/bay_play.py) ----
const RAIL = [[3, 23, 3], [7, 22, 3], [10, 21, 4], [14, 22, 4], [18, 23, 2], [20, 24, 3]]   // along the sea side of the boardwalk
function handrail(E) {
  const done = E.row?.('bay_rope')?.n || 0
  RAIL.slice(0, done).forEach(([x, y, n]) => {
    const v = y * T + 2
    if (!seen(E, U(x), v, 140)) return
    E.objects.push([v, () => {
      for (let k = 0; k <= n; k++) { E.art.rect(x * T + k * T - 1, v - 17, 4, 18, '#3a2a26'); E.art.rect(x * T + k * T, v - 16, 2, 16, '#a37d57') }
      for (let i = 0; i < n * T; i++) { const h = v - 13 + Math.sin((i % T) / T * Math.PI) * 4; E.art.rect(x * T + i, h, 1, 2, i % 4 < 2 ? '#d8bf8c' : '#a58a55') }
    }])
  })
}
function played(E) {
  const { art, t } = E, salt = E.row?.('bay_salt'), clam = E.row?.('bay_clam'), hull = E.row?.('bay_knock'), rope = E.row?.('bay_rope')
  if (salt?.n && seen(E, U(21), V(8))) {
    const h = 5 + ((salt.n - 1) % 5) * 3, x = 21 * T + 12, y = 8 * T + 8   // on the ridge, where white shows
    for (let j = 0; j < h; j++) { const w = 15 * (1 - (j / h) ** 1.4); art.rect(x - w, y - j, w * 2, 1, j > h - 3 ? '#ffffff' : '#e3e8e2'); art.rect(x + w * .3, y - j, w * .7, 1, '#c5cec9') }
    if (salt.ago < .6) for (let k = 0; k < 6; k++) art.rect(x - 14 + k * 5, y - h - Math.sin(salt.ago / .6 * Math.PI) * (4 + k % 3 * 3), 2, 2, '#ffffff')
  }
  if (clam?.ago < 4 && seen(E, U(18), V(34))) {
    const x = U(18) + 2, y = V(33) + 10, n = (clam.n - 1) % 4, up = Math.min(1, clam.ago * 4) * 5
    art.oval(x, y, 9, 3.4, '#7d6c55'); art.oval(x, y - .6, 6, 2, '#5a6f74')
    if (n === 0) { art.oval(x, y - up, 5, 3.4, '#efe2c8'); art.rect(x - 4, y - up, 8, 1, '#a58a72'); if (clam.ago < 1) art.line(x, y - up - 2, x + 3, y - up - 16 * Math.sin(clam.ago * Math.PI), '#cfeef2', 1) }
    else if (n === 1) { art.rect(x - 4, y - up - 3, 8, 5, '#f4f6f4'); art.rect(x - 2, y - up - 2, 4, 1, '#3f6fa8') }
    else if (n === 2) { const s = Math.sin(t * 12) * 2; art.oval(x + s, y - up, 5, 3, '#c8604a'); art.rect(x + s - 7, y - up - 3, 3, 3, '#dc7a60'); art.rect(x + s + 5, y - up - 3, 3, 3, '#dc7a60') }
    else { art.oval(x, y - up, 3.4, 3.4, '#b58a3f'); art.oval(x - .6, y - up - .6, 2, 2, '#e3c06c') }
  }
  // Somebody inside knocks back: the planks jump a little and dust falls.
  if (hull?.ago > .5 && hull.ago < 1.6) E.objects.push([1e5, () => { const x = U(33) + 2, y = V(30) + 4, q = hull.ago - .5; for (let k = 0; k < 7; k++) art.rect(x - 16 + k * 5, y + q * (10 + k % 3 * 6), 2, 1, '#e6d9b8'); for (const s of [-1, 1]) if (q % .4 < .2) art.line(x + s * 9, y - 6, x + s * 15, y - 10, '#fff3c8', 2) }])
  if (rope?.ago < 1.4 && seen(E, U(50), V(17))) for (let k = 0; k < 14; k++) art.rect(46 * T + 24 + (k * 21 + t * 60) % 270, V(17) - 29 + k % 3 * 3, 5, 1, '#fff0c8')
}
// The swing between the ribs: two ropes from the beam and a board, below whoever sits on it.
function swing(E) {
  const x = U(47) + 62, y = V(8) - 72, low = V(9) - 38
  if (!seen(E, x, low)) return
  E.objects.push([V(9) - 17, () => {
    for (const u of [x, x + 38]) for (let k = 0; k < low - y; k++) E.art.rect(u, y + k, 2, 1, k % 4 < 2 ? '#d8bf8c' : '#a58a55')
    E.art.rect(x - 5, low - 1, 50, 7, '#2b2126'); E.art.rect(x - 4, low, 48, 5, '#5c8c8b'); E.art.rect(x - 4, low, 48, 1, '#8fbcb8')
  }])
}
export function scene(E) { swing(E); garden(E); handrail(E); played(E); rebuild(E); table(E); birds(E) }
export const moving = [['sb_cover', 45, 28, 0], ['sb_timber', 46, 29, 0], ['sb_horse', 52, 29, 0], ['sb_table', 58, 37, 0]]
