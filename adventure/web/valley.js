// Red Rock Valley, the village without shadows: six red stone houses and the foundations left of
// them, the villagers, Granny Fei, the fire on Ninetales' tails, the reflection in the well,
// Ninetales' memory, the slow vanishing, and an evening that belongs only to the village. Rules and
// dialogue are in valley_story.py; this module draws trip.valley. Houses, foundations and people
// are baked on first use, and advance moves time once per frame, so all cameras agree. Villagers
// have no shadow while players and Ninetales do: this is a clue in the story, so do not add one.
const T = 24
const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x))
const ease = k => k * k * (3 - 2 * k)
const mix = (a, b, k) => a + (b - a) * k
const at = ([x, y]) => [x * T + 12, y * T + 12]
const hash = n => { const v = Math.sin(n * 258.32 + 15) * 732.44; return v - Math.floor(v) }

// Timetable of the vanishing in seconds, the same as in valley_story.py.
const HOUSE_GAP = .95, HOUSE_TIME = 1.5, LAMPS = 5.6, PEOPLE = 7.6, GRANNY = 11, PETAL = 14.5, CARRY = 16.5, LAY = 21, RETURN = 22, FADE_END = 26
const STANDING = new Set(['live', 'odd', 'choice', 'farewell', 'fading', 'kept'])
const OWN = /^(village|well)$|^valley_/
export const owns = id => OWN.test(id)

// ---- State: the server sends it eight times a second; walking and vanishing are smoothed here
// ----
let now = -1, walkers = {}, clock = null, events = {}, stopped = 0
function advance(v, t) {
  if (t === now && clock?.v === v) return
  const dt = clamp(t - now, 0, .2), k = 1 - Math.exp(-dt * 9)
  for (const name of ['granny', 'fox']) {
    const [x, y, face, moving] = v[name], q = walkers[name]
    if (!q || now < 0 || Math.hypot(q.x - x, q.y - y) > 120) walkers[name] = { x, y, face, moving }
    else { q.x += (x - q.x) * k; q.y += (y - q.y) * k; q.face = face; q.moving = moving || Math.hypot(q.x - x, q.y - y) > 2.5 }
  }
  // The vanishing follows the local clock and is corrected only when far off.
  if (v.fade === undefined) clock = { v, start: null }
  else {
    const start = t - v.fade, held = clock?.start
    clock = { v, start: held == null || Math.abs(start - held) > .6 ? start : held + (start - held) * .02 }
  }
  for (const name of ['give', 'pet']) {
    const e = v[name]
    if (!e) delete events[name]
    else if (!events[name] || Math.abs(t - e[1] - events[name].start) > .8 || events[name].seat !== e[0]) events[name] = { seat: e[0], start: t - e[1] }
  }
  // Villagers who stand still: time has stopped for them, and they vanish in that same pose.
  if (!['choice', 'farewell', 'fading'].includes(v.phase)) stopped = t
  now = t
}
const elapsed = t => clock?.start == null ? 0 : t - clock.start
const fadeOf = (v, t, from, time) => v.phase === 'fading' ? 1 - clamp((elapsed(t) - from) / time) : STANDING.has(v.phase) ? 1 : 0
const houseAlpha = (v, t, n) => fadeOf(v, t, n * HOUSE_GAP, HOUSE_TIME)

// Whether the village has houses now, so that followers walk around them (same rule as valley_walls
// on the server).
export function blocked(map, trip, i, j) {
  const V = map.village, v = trip?.valley
  if (!V || !v) return false
  const up = n => STANDING.has(v.phase) && !(v.phase === 'fading' && (v.fade || 0) > n * HOUSE_GAP + HOUSE_TIME)
  if ([V.well, V.grave, V.bench, V.lamp].some(([x, y]) => x === i && y === j)) return true
  if (up(V.houses.length - 1) && [V.oven, V.rack].some(([x, y]) => x === i && y === j)) return true
  return V.houses.some(([x, y], n) => (j === y || j === y - 1) && Math.abs(i - x) <= 2 && (up(n) || j === y - 1 && Math.abs(i - x) === 2))
}

// ---- Evening and camera ----
// How near the camera's centre is to the village: 1 inside, falling to 0 over six tiles. Merged
// halves share a centre, so nothing jumps when they split.
export function closeness(map, [x, y]) {
  const [a, b, c, d] = map.village.rect
  const dx = Math.max((a + 1) * T - x, 0, x - c * T), dy = Math.max((b + 1) * T - y, 0, y - d * T)
  return ease(clamp(1 - Math.hypot(dx, dy) / (6 * T)))
}
const real = minutes => {
  const hour = (minutes ?? 720) / 60
  return [Math.max(0, 1 - Math.min(Math.abs(hour - 6), Math.abs(hour - 18)) / 2), clamp((Math.abs(hour - 12) - 5) / 2)]
}
// The sky for this camera, {k, sky}: k is the share of the village's evening, and weather (rain,
// fog) fades by 1-k.
export function mood(map, trip, centre, minutes) {
  const v = map.village && trip?.valley
  if (!v || !STANDING.has(v.phase)) return { k: 0, sky: null }
  const k = closeness(map, centre), day = real(minutes)
  let dusk = ['choice', 'farewell'].includes(v.phase) ? [.8, .42] : [1, .24]
  if (v.phase === 'fading') {
    // Evening, then the lamps go out one by one and only Ninetales' fire is left, then light at the
    // pass, then morning.
    const e = elapsed(now), night = [0, .98], pink = [1, .2], morning = real(396)
    dusk = [.8, .42]
    const stage = (from, to, a, b) => e > from ? a.map((q, n) => mix(q, b[n], ease(clamp((e - from) / (to - from))))) : null
    dusk = stage(22.5, FADE_END, pink, morning) || stage(16, 22.5, night, pink) || stage(4, 13.5, dusk, night) || dusk
  }
  return { k, sky: { twilight: mix(day[0], dusk[0], k), night: mix(day[1], dusk[1], k) } }
}
// During the vanishing the camera moves by itself: to the far end of the village, along with the
// vanishing houses to the entrance, to Granny Fei, then with Ninetales to the grave, and back to
// the player.
export function eye(map, trip, own, t) {
  const v = map?.village && trip?.valley
  if (!v || v.phase !== 'fading' || !v.watch) return own
  advance(v, t)
  const e = elapsed(t), V = map.village
  const far = [11 * T, 34.6 * T], mouth = [29.6 * T, 33.6 * T], tomb = [V.grave[0] * T + 12, (V.grave[1] + 1.4) * T]
  const keys = [[0, own], [1.1, far], [2, far], [7.4, [24 * T, 34 * T]], [9.5, mouth], [CARRY, mouth], [20, tomb], [RETURN, tomb], [FADE_END, own]]
  for (let n = 1; n < keys.length; n++) if (e < keys[n][0]) {
    const [a, p] = keys[n - 1], [b, q] = keys[n], k = ease(clamp((e - a) / (b - a)))
    return [mix(p[0], q[0], k), mix(p[1], q[1], k)]
  }
  return own
}

// ---- Baking ----
const baked = new Map()
function sheet(key, w, h, scale, paint) {
  let im = baked.get(key)
  if (im) return im
  im = document.createElement('canvas')
  im.width = w * scale; im.height = h * scale
  const g = im.getContext('2d')
  g.imageSmoothingEnabled = false
  g.scale(scale, scale)
  const rect = (x, y, a, b, col) => { g.fillStyle = col; g.fillRect(Math.floor(x), Math.floor(y), Math.ceil(a), Math.ceil(b)) }
  const oval = (x, y, a, b, col) => { g.fillStyle = col; g.beginPath(); g.ellipse(x, y, a, b, 0, 0, 7); g.fill() }
  paint(g, rect, oval, im)
  baked.set(key, im)
  return im
}
// A small glow baked into a picture, to avoid a gradient every frame.
function halo(c, x, y, r, color, alpha = 1) {
  if (alpha <= .01) return
  const im = sheet('halo' + color, 64, 64, 1, g => {
    const q = g.createRadialGradient(32, 32, 0, 32, 32, 32)
    q.addColorStop(0, color); q.addColorStop(.45, color + '66'); q.addColorStop(1, color + '00')
    g.fillStyle = q; g.fillRect(0, 0, 64, 64)
  })
  const old = c.globalAlpha
  c.globalAlpha = old * alpha
  c.drawImage(im, x - r, y - r, r * 2, r * 2)
  c.globalAlpha = old
}
// Dark outline around opaque pixels, as on the trainer sprites.
function outline(g, w, h, col = [54, 32, 44]) {
  const im = g.getImageData(0, 0, w, h), d = im.data, solid = (x, y) => x >= 0 && y >= 0 && x < w && y < h && d[(y * w + x) * 4 + 3] > 200
  const edge = []
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++)
    if (!solid(x, y) && (solid(x - 1, y) || solid(x + 1, y) || solid(x, y - 1) || solid(x, y + 1))) edge.push((y * w + x) * 4)
  for (const n of edge) { d[n] = col[0]; d[n + 1] = col[1]; d[n + 2] = col[2]; d[n + 3] = 255 }
  g.putImageData(im, 0, 0)
}

// ---- Houses ----
const DARK = '#472734', WOOD = '#74402f', SUNNY = '#b87043', STONE = ['#8d4136', '#ab5540', '#c26a4a', '#da8a5f'], MORTAR = '#743530'
const HOUSES = [
  { w: 46, wall: 34, roof: 'thatch', chimney: 22, door: -20, windows: [6, 28], shutter: '#5a7f78', extra: 'jars', who: 'cook' },
  { w: 50, wall: 40, roof: 'flat', chimney: -34, door: 12, windows: [-30, 36], shutter: '#8a5a3c', extra: 'stones', who: 'mason' },
  { w: 48, wall: 38, roof: 'tile', chimney: 26, door: 0, windows: [-29, 29], shutter: '#3f6b86', extra: 'cloth', who: 'sit' },
  { w: 44, wall: 36, roof: 'thatch', chimney: -24, door: 22, windows: [-26, -3], shutter: '#8d5a86', extra: 'pots', who: 'cradle' },
  { w: 52, wall: 40, roof: 'tile', chimney: -28, door: -6, windows: [-34, 30], shutter: '#4f7d4d', extra: 'bread', who: 'sit' },
  { w: 47, wall: 36, roof: 'round', chimney: 25, door: 0, windows: [-29, 28], shutter: '#b0533f', extra: 'flowers', who: '' },
]
const BLOOM = ['#f0644e', '#ffa04f', '#ffd8c0', '#f0527c']
const HW = 144, HH = 136, HX = 72, HY = 124
function stones(rect, x, y, w, h, seed) {
  rect(x, y, w, h, MORTAR)
  for (let j = 0, row = 0; j < h; j += 6, row++) for (let i = -(row % 2) * 6, n = 0; i < w; i += 12, n++) {
    const a = Math.max(0, i), b = Math.min(w, i + 11), r = hash(seed * 97 + row * 13 + n * 5)
    if (b - a < 2) continue
    const tone = r < .25 ? 0 : r < .7 ? 1 : 2, high = Math.min(5, h - j)
    rect(x + a, y + j, b - a, high, STONE[tone])
    rect(x + a, y + j, b - a, 1, STONE[tone + 1])
    if (r > .85) rect(x + a + 2, y + j + 2, 3, 1, STONE[tone + 1])
  }
}
function pane(rect, x, y, shutter) {
  rect(x - 9, y - 9, 18, 18, DARK)
  rect(x - 8, y - 8, 16, 15, WOOD)
  rect(x - 6, y - 6, 12, 12, '#ffb24a')
  rect(x - 6, y - 6, 12, 8, '#ffcf6b')
  rect(x - 5, y - 5, 10, 4, '#ffe9a3')
  for (const s of [-1, 1]) {
    const a = s < 0 ? x - 15 : x + 9
    rect(a, y - 9, 6, 17, DARK); rect(a + 1, y - 8, 4, 15, shutter)
    for (let j = -6; j < 6; j += 3) rect(a + 1, y + j, 4, 1, DARK + '88')
  }
  rect(x - 11, y + 8, 22, 3, DARK); rect(x - 10, y + 8, 20, 2, SUNNY)
}
const bars = (rect, x, y) => { rect(x - 1, y - 6, 1, 12, WOOD); rect(x - 6, y - 1, 12, 1, WOOD) }
const PALE = { tile: ['#5c2831', '#873838', '#a94a3e', '#cd6a4b', '#ef9a67'], thatch: ['#6a4527', '#94652f', '#bd8a3e', '#dcb05a', '#f4d98b'], round: ['#54344a', '#77485d', '#96606c', '#b98081', '#dcaa9c'] }
function house(n) {
  const o = HOUSES[n]
  return sheet('house' + n, HW, HH, 2, (g, rect, oval) => {
    g.translate(HX, HY)
    const { w, wall } = o, top = -wall
    if (o.extra === 'stones') { rect(-w - 8, -8, 14, 9, DARK); rect(-w - 7, -7, 12, 7, STONE[2]); rect(-w - 7, -7, 12, 2, STONE[3]); rect(-w - 5, -14, 10, 7, DARK); rect(-w - 4, -13, 8, 5, STONE[1]) }
    // the chimney is behind the roof
    const cx = o.chimney, peak = o.roof === 'flat' ? top - 10 : top - 30
    rect(cx - 7, peak - 14, 14, 34, DARK); stones(rect, cx - 6, peak - 13, 12, 32, n + 40); rect(cx - 8, peak - 16, 16, 4, DARK); rect(cx - 7, peak - 15, 14, 2, STONE[3])
    // Walls
    rect(-w - 1, top - 2, w * 2 + 2, wall + 2, DARK)
    stones(rect, -w, top, w * 2, wall - 1, n)
    for (const s of [-w, w - 7]) for (let j = top; j < -3; j += 7) { rect(s, j, 7, 6, '#d99068'); rect(s, j, 7, 1, '#f3b88a'); rect(s, j + 5, 7, 1, STONE[0]) }
    rect(-w, -4, w * 2, 4, STONE[0]); rect(-w, -4, w * 2, 1, STONE[2])
    // Door: half open, lit inside
    const d = o.door
    rect(d - 11, -29, 22, 29, DARK); oval(d, -28, 10, 5, DARK)
    rect(d - 9, -27, 18, 27, WOOD); oval(d, -27, 8, 4, WOOD)
    rect(d - 7, -26, 14, 26, '#ffbe58'); rect(d - 7, -26, 14, 9, '#ffe19a')
    rect(d - 7, -27, 9, 27, '#8d5135'); for (let j = -24; j < -2; j += 7) rect(d - 7, j, 9, 1, WOOD)
    rect(d - 7, -27, 1, 27, SUNNY); rect(d - 1, -14, 2, 3, '#ffd873')
    for (let j = 0; j < 2; j++) { rect(d - 12 - j * 2, j * 3 - 1, 24 + j * 4, 4, DARK); rect(d - 11 - j * 2, j * 3 - 1, 22 + j * 4, 2, '#e0a67d') }
    for (const u of o.windows) { pane(rect, u, -20, o.shutter); if (!o.who || u !== o.windows[0]) bars(rect, u, -20) }
    // Shadow of the eaves
    rect(-w, top, w * 2, 6, '#3f1f2f66')
    const c = PALE[o.roof]
    if (o.roof === 'flat') {
      rect(-w - 5, top - 12, w * 2 + 10, 14, DARK)
      rect(-w - 4, top - 11, w * 2 + 8, 12, STONE[1])
      for (let i = -w - 3, k = 0; i < w + 2; i += 11, k++) { rect(i, top - 10, 10, 5, STONE[2 + k % 2]); rect(i - 4, top - 4, 10, 4, STONE[1 + k % 2]) }
      rect(-w - 4, top - 11, w * 2 + 8, 1, '#f3b88a')
      for (let i = -w + 5; i < w; i += 15) { rect(i, top - 1, 5, 5, DARK); rect(i + 1, top, 3, 3, SUNNY) }
      // Strings of chillies drying on the roof and a ladder
      for (const i of [-14, -2, 10]) { rect(i, top - 25, 2, 14, WOOD); for (let k = 0; k < 4; k++) rect(i - 2 + k % 2 * 3, top - 23 + k * 3, 3, 3, k % 2 ? '#d8432f' : '#f0644e') }
      rect(-18, top - 26, 34, 2, WOOD)
      rect(w - 12, top - 22, 2, wall + 21, WOOD); rect(w - 3, top - 22, 2, wall + 21, WOOD)
      for (let j = top - 18; j < -4; j += 6) rect(w - 11, j, 9, 2, SUNNY)
    } else if (o.roof === 'tile') {
      for (let i = 0; i < 6; i++) {
        const a = w + 7 - i * 3, y = top - i * 5
        rect(-a - 1, y - 3, a * 2 + 2, 8, DARK)
        for (let j = -a; j < a - 2; j += 7) { const q = hash(i * 31 + j + n * 7) > .7 ? 1 : 0; rect(j, y - 2, 7, 6, c[0]); rect(j, y - 2, 6, 5, c[1 + q]); rect(j + 1, y - 1, 3, 4, c[2 + q]); rect(j + 2, y + 2, 2, 1, c[4]) }
      }
      rect(-w + 7, top - 32, w * 2 - 14, 6, DARK); rect(-w + 8, top - 31, w * 2 - 16, 3, c[3]); rect(-w + 8, top - 31, w * 2 - 16, 1, c[4])
    } else {
      const high = o.roof === 'round' ? 34 : 31
      for (let j = 0; j < high; j++) {
        const k = j / high, a = (w + 8) * (o.roof === 'round' ? Math.sqrt(1 - k * k * .82) : 1 - k * .42)
        rect(-a - 1, top + 4 - j, a * 2 + 2, 1, DARK)
        rect(-a, top + 4 - j, a * 2, 1, c[j % 9 < 2 ? 0 : j % 9 < 5 ? 1 : 2])
      }
      for (let i = 0; i < 150; i++) {
        const j = hash(i + n * 50) * (high - 3) | 0, k = j / high, a = (w + 5) * (o.roof === 'round' ? Math.sqrt(1 - k * k * .82) : 1 - k * .42)
        rect((hash(i * 3 + n) * 2 - 1) * a, top + 2 - j, 1, 3, c[3 + (i % 5 === 0)])
      }
      const a = (w + 8) * (o.roof === 'round' ? .43 : .6)
      rect(-a - 1, top + 3 - high, a * 2 + 2, 4, DARK); rect(-a, top + 4 - high, a * 2, 2, c[4])
      for (let i = -w - 6; i < w + 6; i += 4) rect(i, top + 5, 2, 1 + hash(i) * 3, c[1])
    }
    // Something different at every door
    if (o.extra === 'jars' || o.extra === 'pots') for (const [x, k] of o.extra === 'jars' ? [[-41, 1], [40, .8]] : [[-39, .8], [2, .7]]) {
      oval(x, -5 * k, 7 * k, 7 * k, DARK); oval(x, -5 * k, 6 * k, 6 * k, '#b0633e'); oval(x - 2, -7 * k, 2, 2, '#efb07a'); rect(x - 4 * k, -13 * k, 8 * k, 3, DARK); rect(x - 3 * k, -12 * k, 6 * k, 1, '#efb07a')
    }
    if (o.extra === 'cloth') { rect(-w - 14, -33, 2, 34, WOOD); rect(-w - 14, -34, 16, 2, SUNNY); [['#3d6f9e', '#7cb0d4'], ['#cf4d4b', '#f39a7a']].forEach(([a, b], k) => { rect(-w - 12 + k * 7, -32, 6, 22 - k * 5, a); rect(-w - 12 + k * 7, -32, 2, 22 - k * 5, b) }) }
    if (o.extra === 'bread') { rect(w - 1, -33, 17, 2, WOOD); rect(w + 1, -31, 16, 12, DARK); rect(w + 2, -30, 14, 10, SUNNY); oval(w + 9, -25, 6, 3.6, '#8a4d2c'); oval(w + 9, -26, 5, 2.6, '#f4cf84') }
    if (o.extra === 'flowers') {
      for (const u of o.windows) { rect(u - 12, -10, 24, 6, DARK); rect(u - 11, -9, 22, 4, SUNNY); for (let k = 0; k < 7; k++) { rect(u - 10 + k * 3, -12 - k % 2, 3, 3, '#5d8a4a'); rect(u - 10 + k * 3, -14 - k % 3, 3, 3, BLOOM[k % 4]) } }
      for (const s of [-1, 1]) for (let k = 0; k < 8; k++) { const y = -4 - k * 4, x = s * (14 + Math.sin(k * 1.7) * 2); rect(x - 1, y, 3, 4, '#4f7a43'); if (k % 2) rect(x - 2 + s, y - 1, 3, 3, BLOOM[k % 4]) }
    }
  })
}
// The remaining foundations: a low ring of stones, with the two rear corners still standing (the
// two tiles that still block).
function ruin(n) {
  const w = HOUSES[n].w, d = HOUSES[n].door
  return sheet('ruin' + n, HW, HH, 2, (g, rect, oval) => {
    g.translate(HX, HY)
    rect(-w + 2, -38, w * 2 - 4, 36, '#7a4a3a55')
    for (let i = 0; i < 22; i++) rect(-w + 6 + hash(i + n) * (w * 2 - 14), -36 + hash(i * 7 + n) * 32, 3, 2, i % 3 ? '#8f5b47aa' : '#c08a6699')
    const low = (x, y, a, b, s) => { rect(x - 1, y - 1, a + 2, b + 2, '#4b2c33'); stones(rect, x, y, a, b, s); rect(x, y, a, 1, '#cf9473') }
    // The rear wall in broken pieces, the front wall with a gap for the door
    for (let i = -w + 14, k = 0; i < w - 20; i += 16, k++) if (hash(k + n * 9) > .3) low(i, -41 + hash(k * 3 + n) * 2, 12, 5 + hash(k + n) * 3, n + k)
    for (const s of [-w, w - 6]) for (let j = -32, k = 0; j < -6; j += 9, k++) if (hash(k * 5 + n + s) > .25) low(s, j, 6, 6, n + k)
    for (let i = -w, k = 0; i < w - 8; i += 13, k++) if (Math.abs(i + 6 - d) > 14 && hash(k * 11 + n * 3) > .22) low(i, -6 - hash(k + n) * 2, 11, 6, n * 3 + k)
    rect(d - 11, -3, 22, 4, '#5b3a38'); rect(d - 10, -3, 20, 2, '#c79a80')
    // A fallen beam and tufts of dry grass
    g.save(); g.translate(n % 2 ? 12 : -14, -20); g.rotate(n % 2 ? .35 : -.28); rect(-20, -2, 40, 5, '#3d2830'); rect(-19, -1, 38, 2, '#7b5a4c'); g.restore()
    for (let i = 0; i < 9; i++) { const x = -w + hash(i * 3 + n * 5) * w * 2, y = -34 + hash(i * 9 + n) * 34; for (let k = -1; k < 2; k++) rect(x + k * 2, y - 4 - (k ? 0 : 2), 1, 5, k ? '#a78650' : '#cfb271') }
  })
}
function corner(n, side) {
  return sheet('corner' + n + side, 40, 40, 2, (g, rect) => {
    g.translate(20, 34)
    const s = side < 0 ? 1 : -1, high = 17 + hash(n * 3 + side) * 9 | 0
    for (let k = 0; k < 3; k++) {
      const tall = Math.max(6, high - k * (5 + n % 3)), x = s > 0 ? -12 + k * 8 : 4 - k * 8
      rect(x - 1, -tall - 1, 10, tall + 2, '#4b2c33'); stones(rect, x, -tall, 8, tall, n + k); rect(x, -tall, 8, 1, '#e0a783')
    }
  })
}

// ---- People: 16 px wide, front / side / back, four-beat walk ----
const FOLK = {
  granny: { skin: '#f3c8a0', shade: '#d99f7c', hair: '#ded8dc', hi: '#ffffff', top: '#8d4f77', topHi: '#b87398', skirt: '#6b3c62', skirtHi: '#8f5580', apron: '#f4e3c4' },
  alu: { skin: '#eab488', shade: '#c98a63', hair: '#5b3428', hi: '#80503a', top: '#c65f3d', topHi: '#ea8c57', skirt: '#4d4356', skirtHi: '#665a70', apron: '#fff4dc', hat: 'cook' },
  gu: { skin: '#dfa67a', shade: '#ba7d58', hair: '#8b6b4b', hi: '#ad8a60', top: '#5e7d57', topHi: '#86a873', skirt: '#5b4638', skirtHi: '#77604c', hat: 'straw' },
  kid1: { skin: '#f6cba2', shade: '#dba179', hair: '#7a3b2b', hi: '#a85a3c', top: '#e0a13f', topHi: '#f8cd73', skirt: '#4b5c7c', skirtHi: '#667aa0', small: 1 },
  kid2: { skin: '#f6cba2', shade: '#dba179', hair: '#33283c', hi: '#54445e', top: '#5a93a8', topHi: '#8cc3cd', skirt: '#a5503f', skirtHi: '#c96e54', small: 1, tails: 1 },
  kid3: { skin: '#f6cba2', shade: '#dba179', hair: '#a5763a', hi: '#d3a255', top: '#b0516a', topHi: '#d97b8d', skirt: '#5b4638', skirtHi: '#77604c', small: 1 },
  guest: { skin: '#e3b088', shade: '#8a5e52', hair: '#3b3240', hi: '#554a5c', top: '#4c6076', topHi: '#6f879e', skirt: '#3f3a48', skirtHi: '#575164', hat: 'wide' },
}
const FW = 44, FH = 48, FX = 22, FY = 42
function flowerAt(rect, x, y, col = 0) {
  rect(x - 1, y - 2, 3, 5, BLOOM[col % 4]); rect(x - 2, y - 1, 5, 3, BLOOM[col % 4]); rect(x, y, 1, 1, '#ffe58a')
}
function folk(kind, view, pose = '', step = 0) {
  const o = FOLK[kind]
  return sheet(['folk', kind, view, pose, step].join(), FW, FH, 1, (g, rect) => {
    g.translate(FX, FY)
    const side = view === 'side', back = view === 'back', dress = kind === 'granny', small = o.small ? 3 : 0
    const swing = [0, 1, 0, -1][step % 4], hop = step % 2 ? 1 : 0, toes = pose === 'give' ? 2 : 0, sit = pose === 'sit', fall = pose === 'fall'
    if (fall) { g.translate(-2, -4); g.rotate(1.25) }
    const lift = -toes - hop + (sit ? 5 : 0)
    // Backpack and things on the back
    if (kind === 'guest' && !side) { rect(-8, -23 + lift, 16, 15, '#7c5a34'); rect(-7, -22 + lift, 14, 4, '#a67d48'); rect(-8, -26 + lift, 16, 4, '#8a9a66') }
    if (kind === 'guest' && side) { rect(2, -22 + lift, 9, 14, '#7c5a34'); rect(3, -21 + lift, 7, 4, '#a67d48'); rect(3, -26 + lift, 8, 4, '#8a9a66') }
    // Legs
    if (!sit) {
      if (dress) { rect(-4 + swing, -2, 3, 2, '#4a2c3c'); rect(1 - swing, -2, 3, 2, '#4a2c3c'); if (toes) { rect(-3, -3, 2, 3, '#4a2c3c'); rect(1, -3, 2, 3, '#4a2c3c') } }
      else if (side) { rect(-2 + swing * 2, -5, 3, 5, o.skirt); rect(-1 - swing * 2, -5, 3, 5, o.skirtHi) }
      else { rect(-4, -5 - (swing > 0 ? 1 : 0), 3, 5, o.skirt); rect(1, -5 - (swing < 0 ? 1 : 0), 3, 5, o.skirt) }
    } else { rect(-5, -3, 4, 3, o.skirt); rect(1, -3, 4, 3, o.skirt); rect(-5, -7, 10, 5, o.skirtHi) }
    // Body
    const y = -13 + lift + small, wide = side ? 4 : 5
    rect(-wide, y, wide * 2, 9 - small, o.top); rect(-wide + 1, y, wide * 2 - 3, 3, o.topHi)
    if (dress) { rect(-wide, y + 5, wide * 2, 6 + toes, o.skirt); rect(-wide - 1, y + 8, wide * 2 + 2, 3 + toes, o.skirt); rect(-wide, y + 6, 2, 5, o.skirtHi) }
    if (o.apron && !back) { rect(side ? -4 : -3, y + 3, side ? 4 : 6, dress ? 7 : 6, o.apron); rect(side ? -4 : -3, y + 3, side ? 4 : 6, 1, '#ffffff') }
    if (dress && !back) { rect(-wide, y, wide * 2, 2, '#c98aa8'); rect(-1, y + 1, 2, 2, '#ffd873') }
    // Head
    const h = y - 12, hw = side ? 6 : 7
    rect(-hw, h + 2, hw * 2, 10, o.skin); rect(-hw + 1, h + 1, hw * 2 - 2, 12, o.skin); rect(-hw + 1, h + 11, hw * 2 - 2, 1, o.shade)
    if (back) { rect(-7, h, 14, 11, o.hair); rect(-6, h - 1, 12, 2, o.hair); rect(-5, h + 1, 6, 2, o.hi) }
    else if (side) { rect(-5, h, 11, 4, o.hair); rect(0, h + 2, 6, 9, o.hair); rect(-4, h - 1, 9, 2, o.hair); rect(-2, h, 5, 1, o.hi); rect(0, h + 6, 2, 3, o.skin) }
    else { rect(-7, h + 1, 14, 4, o.hair); rect(-6, h - 1, 12, 3, o.hair); rect(-7, h + 3, 2, 6, o.hair); rect(5, h + 3, 2, 6, o.hair); rect(-4, h, 6, 1, o.hi) }
    // Face
    if (!back) {
      const eyes = side ? [-4] : [-4, 3]
      if (kind === 'guest') { rect(side ? -6 : -7, h + 3, side ? 8 : 14, 6, '#5a3d3f') }
      else if (dress) { for (const x of eyes) { rect(x - 1, h + 7, 3, 1, '#4a2c34'); rect(x - 1 + (side ? 0 : x > 0 ? 2 : 0), h + 8, 1, 1, '#4a2c34') } for (const x of side ? [-4] : [-6, 4]) rect(x, h + 9, 2, 1, '#ee9c86') }
      else for (const x of eyes) { rect(x, h + 6, 2, 3, '#33232d'); rect(x, h + 6, 1, 1, '#ffffff') }
      if (kind === 'alu') rect(side ? -6 : -3, h + 10, side ? 4 : 6, 1, o.hair)
      else if (!dress && kind !== 'guest' && !side) rect(-1, h + 10, 2, 1, '#b0594a')
    }
    // Hair and hats
    if (dress) { rect(side ? 2 : -3, h - 5, 6, 5, o.hair); rect(side ? 3 : -2, h - 5, 3, 1, o.hi); rect(side ? 2 : -3, h - 1, 6, 1, '#b04a5c'); if (!side && !back) { rect(-1, h + 1, 1, 3, '#b9b0bb') } }
    if (o.tails && !side) { rect(-9, h + 5, 3, 6, o.hair); rect(6, h + 5, 3, 6, o.hair); rect(-9, h + 4, 3, 1, '#ee6a58'); rect(6, h + 4, 3, 1, '#ee6a58') }
    if (o.hat === 'cook') { rect(-6, h - 1, 12, 3, '#e6dcd0'); rect(-7, h - 6, 14, 6, '#fffaf0'); rect(-6, h - 7, 11, 2, '#ffffff'); rect(3, h - 5, 2, 4, '#ddd0c4') }
    if (o.hat === 'straw') { rect(-10, h + 1, 20, 3, '#d9ae55'); rect(-10, h + 1, 20, 1, '#f6da8c'); rect(-6, h - 4, 12, 5, '#e6c06a'); rect(-6, h, 12, 1, '#b0533f') }
    if (o.hat === 'wide') { rect(-11, h + 2, 22, 3, '#4f4038'); rect(-10, h + 1, 20, 2, '#6f5a4a'); rect(-6, h - 4, 12, 6, '#6f5a4a'); rect(-6, h, 12, 1, '#b98a4b'); rect(-5, h - 4, 7, 1, '#8d7560') }
    // Hands and what they hold
    const arm = (x, a, b, c = o.top) => { rect(x, a, 3, b, c); rect(x, a + b - 2, 3, 2, o.skin) }
    if (dress) {
      if (pose === 'give') { rect(side ? -7 : 5, y - 3, 3, 6, o.top); rect(side ? -8 : 6, y - 6, 3, 4, o.skin); flowerAt(rect, side ? -7 : 8, y - 9, 0) }
      else if (!back) arm(side ? -3 : 5, y + 1, 6)
      // Flower basket
      const bx = side ? -9 : -12
      if (!back) {
        rect(bx + 1, y - 1, 1, 6, SUNNY); rect(bx + 8, y - 1, 1, 6, SUNNY); rect(bx + 2, y - 2, 6, 1, SUNNY)
        rect(bx, y + 4, 10, 6, '#8a5530'); rect(bx, y + 4, 10, 2, '#c98a4e'); for (let k = 1; k < 9; k += 3) rect(bx + k, y + 7, 2, 1, '#c98a4e')
        for (let k = 0; k < 4; k++) flowerAt(rect, bx + 1 + k * 2.6, y + 2 - k % 2 * 2, k)
      } else { rect(-9, y + 4, 4, 5, '#8a5530'); flowerAt(rect, -8, y + 2, 1) }
    } else if (pose.startsWith('wave')) {
      arm(-8, y + 1, 6)
      const up = pose === 'wave1' ? 2 : 0
      rect(5, y - 3, 3, 6, o.top); rect(6 + up, y - 7, 3, 5, o.skin)
      rect(3 + up * 2, y - 13, 11, 7, '#a9672f'); rect(4 + up * 2, y - 13, 9, 6, '#f0c274'); rect(5 + up * 2, y - 12, 3, 1, '#fff0b8'); for (const [a, b] of [[6, -10], [10, -11], [8, -9]]) rect(a + up * 2, y + b, 1, 1, '#a9672f')
    } else if (pose.startsWith('fork')) {
      const up = pose === 'fork1' ? -3 : 0
      arm(4, y, 6); arm(-7, y + 1, 5)
      for (let k = 0; k < 20; k++) rect(-14 + k, y - 5 + up + k * .8, 2, 1, WOOD)
      for (let k = 0; k < 3; k++) rect(-17 + k * 2, y - 11 + up + k, 1, 6, '#8d8a92')
      if (!up) for (let k = 0; k < 8; k++) rect(-19 + k, y - 12 + k % 3, 3, 2, k % 2 ? '#e8c35d' : '#c99b3f')
    } else if (sit) { rect(-7, y + 3, 3, 5, o.top); rect(4, y + 3, 3, 5, o.top); rect(-3, y + 6, 3, 2, o.skin); rect(0, y + 6, 3, 2, o.skin); if (kind === 'guest') { rect(-6, y, 12, 3, '#b0533f'); rect(-6, y, 12, 1, '#d97a55') } }
    else if (pose === 'arms' && !fall) { const a = step % 2 ? 3 : 0; rect(-10, y + a, 4, 3, o.top); rect(-11, y - 2 + a * 2, 3, 3, o.skin); rect(6, y + 3 - a, 4, 3, o.top); rect(8, y + 4 - a * 2, 3, 3, o.skin) }
    else if (fall) { rect(-11, y - 3, 5, 3, o.top); rect(-12, y - 4, 3, 3, o.skin); rect(6, y - 3, 5, 3, o.top); rect(9, y - 4, 3, 3, o.skin) }
    else if (!side) { arm(-7, y + 1 + (swing > 0 ? 1 : 0), 6); arm(4, y + 1 + (swing < 0 ? 1 : 0), 6) }
    else arm(-1 + swing * 2, y + 1, 6)
    g.setTransform(1, 0, 0, 1, 0, 0)
    outline(g, FW, FH)
  })
}
// Directions 0-7 become front / side / back, mirrored left and right. Drawn without a shadow.
function person(c, kind, x, y, face = 0, pose = '', step = 0, scale = 1) {
  const view = face === 4 || face === 3 || face === 5 ? 'back' : face === 2 || face === 6 ? 'side' : 'front'
  const flip = view === 'side' ? face === 6 : face === 1 || face === 3
  c.save()
  c.translate(Math.round(x), Math.round(y) + 1)
  c.scale(flip ? -scale : scale, scale)
  c.drawImage(folk(kind, view, pose, step), -FX, -FY)
  c.restore()
}
const LOOKS = { 绯婆婆: 'granny', 阿禄: 'alu', 阿谷: 'gu', 孩子: 'kid1', 旅人: 'guest', 借住的旅人: 'guest', '@granny': 'granny', '@guest': 'guest' }
// Portrait for dialogue and journal. Returns false for anyone who is not from the village.
export function portrait(canvas, who) {
  const kind = LOOKS[who]
  if (!kind) return false
  const g = canvas.getContext('2d')
  g.imageSmoothingEnabled = false
  g.clearRect(0, 0, canvas.width, canvas.height)
  const s = canvas.width / 24, small = FOLK[kind].small ? 3 : 0
  g.drawImage(folk(kind, 'front'), FX - 12, FY - 33 + small, 24, 24, 0, 0, 24 * s, 24 * s)
  return true
}
// The flower Granny Fei puts in a player's hair, worn throughout the village.
export function wear(c, x, y, face, scale = 1) {
  const im = sheet('worn', 11, 11, 1, (g, rect) => { flowerAt(rect, 5, 4); rect(2, 6, 3, 2, '#5d8a4a'); outline(g, 11, 11) })
  const dx = [6, 3, -2, -5, -6, -4, 2, 6][face & 7]
  c.drawImage(im, Math.round(x + dx * scale) - 5, Math.round(y - 22 * scale) - 5)
}

// ---- Ninetales ----
// Tips of the nine tails per direction, relative to the feet.
const FAN = [[0, -11, 200, 340], [2, -11, 215, 350], [5, -11, 255, 390], [6, -12, 330, 420], [0, -12, 10, 170], [-6, -12, 120, 210], [-5, -11, 150, 285], [-2, -11, 190, 325]]
const LYING = [-8, -9, 150, 262]
function tips([x, y, a, b], r, scale) {
  return Array.from({ length: 9 }, (_, k) => { const q = (a + (b - a) * k / 8) * Math.PI / 180; return [(x + Math.cos(q) * r) * scale, (y + Math.sin(q) * r) * scale] })
}
const ORDER = [4, 6, 2, 7, 1, 5, 3, 8, 0]
function flame(c, x, y, t, k, strength = 1) {
  const h = (3.6 + Math.sin(t * 9 + k * 2)) * strength, dx = Math.round(Math.sin(t * 5 + k))
  c.fillStyle = '#ff7a35'; c.fillRect(Math.round(x) - 2, Math.round(y - h * .6), 4, Math.ceil(h * .8))
  c.fillStyle = '#ffd25e'; c.fillRect(Math.round(x) - 1, Math.round(y - h), 2 , Math.ceil(h))
  c.fillStyle = '#fff6c4'; c.fillRect(Math.round(x) - 1 + (dx > 0), Math.round(y - h * .4), 1, 1)
}
function fox(art, c, ids, x, y, face, t, { moving = false, lying = false, lit = 1, strength = 1, tilt = 0, flower = false }) {
  const scale = .92, id = ids.ninetales, sheet = art.imgs[id + 'HitGround']
  c.save()
  c.translate(x, y)
  // Without sprites the stand-in has other frames; it stays on its feet.
  if (lying && sheet && art.sheets[id + 'HitGround'][0] === 40) {
    // Lying down: borrows the low frame of the faint animation and breathes gently.
    const breath = 1 + Math.sin(t * 1.5) * .03
    art.oval(0, 0, 15, 3.4, '#14263455')
    c.save(); c.scale(-scale, scale * breath); c.drawImage(sheet, 160, 0, 40, 40, -20, -27, 40, 40); c.restore()
  } else {
    if (tilt) c.rotate(tilt)
    art.sprite(id, 0, 0, face, moving ? 'Walk' : 'Idle', scale, moving ? t : t * .8, false, true)
  }
  const at = tips(lying ? LYING.map((q, n) => n === 0 ? -q : n > 1 ? 540 - q : q) : FAN[face & 7], lying ? 10 : 14, scale)
  for (let k = 0; k < Math.min(9, lit); k++) flame(c, ...at[ORDER[k]], t, k, strength)
  if (flower) c.drawImage(baked.get('worn') || (wear(c, 1e4, 1e4, 0), baked.get('worn')), (face === 2 ? -17 : 7), lying ? -8 : -14)
  c.restore()
  return at[ORDER[0]].map((q, n) => q + (n ? y : x))
}

// ---- Things on the ground ----
function propArt(name) {
  return sheet(name, 72, 72, 2, (g, rect, oval) => {
    g.translate(36, 60)
    if (name === 'well' || name === 'wellDry') {
      const dry = name === 'wellDry'
      oval(0, -2, 17, 9, DARK)
      for (let j = 0; j < 9; j++) oval(0, -2 - j, 16, 8, j % 4 === 3 ? MORTAR : STONE[1 + (j > 4)])
      for (let k = 0; k < 8; k++) { const a = k * .4 + .2; rect(Math.cos(a) * 15 - 3, -5 + Math.sin(a) * 7 - k % 2 * 4, 5, 3, STONE[2 + k % 2]) }
      oval(0, -11, 15, 7, '#e0a783'); oval(0, -11, 12, 5, dry ? '#2c1c26' : '#2f5f78')
      if (!dry) { oval(0, -10, 10, 3.6, '#ef9a63'); oval(-3, -11, 5, 1.6, '#ffd59a') } else { rect(-7, -10, 5, 1, '#6d4a40'); rect(1, -9, 6, 1, '#6d4a40') }
      if (!dry) {
        for (const x of [-15, 13]) { rect(x, -38, 4, 30, DARK); rect(x + 1, -37, 2, 28, SUNNY) }
        rect(-16, -31, 34, 4, DARK); rect(-15, -30, 32, 2, SUNNY); rect(1, -27, 1, 12, '#e8d3a0')
        for (let j = 0; j < 10; j++) { rect(-22 + j * 1.6, -36 - j, 45 - j * 3.2, 1, DARK); rect(-21 + j * 1.6, -36 - j, 43 - j * 3.2, 1, PALE.tile[j % 4 < 1 ? 1 : 3]) }
        rect(-3, -17, 9, 8, DARK); rect(-2, -16, 7, 6, '#a5683c'); rect(-2, -14, 7, 1, '#e8b878')
      } else { rect(-14, -19, 4, 12, '#4b3038'); rect(-13, -18, 2, 10, '#8a6450'); g.save(); g.translate(19, -2); g.rotate(.9); rect(-4, -4, 8, 3, '#7b5a4c'); rect(-3, 2, 9, 3, '#7b5a4c'); g.restore(); rect(12, 0, 7, 3, '#9a7055') }
    }
    if (name === 'oven') {
      oval(0, -6, 15, 12, DARK); oval(0, -7, 14, 11, '#b9694a'); oval(-3, -11, 8, 5, '#e0936a')
      oval(0, -3, 8, 7, DARK); rect(-8, -3, 16, 5, DARK); oval(0, -2, 6, 5, '#ff9a3c'); rect(-6, -2, 12, 4, '#ffcf5e')
      rect(-5, -22, 6, 6, DARK); rect(-4, -21, 4, 6, STONE[2])
      rect(-15, 2, 30, 4, DARK); rect(-14, 2, 28, 2, SUNNY); for (let k = 0; k < 4; k++) { oval(-10 + k * 7, 1, 4, 2, '#a9672f'); oval(-10 + k * 7, 0, 3.4, 1.6, '#f4cf84') }
    }
    if (name === 'rack') {
      for (const x of [-13, 11]) { rect(x, -25, 3, 26, DARK); rect(x + 1, -24, 1, 24, SUNNY) }
      rect(-16, -22, 32, 3, DARK); rect(-16, -12, 32, 3, DARK)
      for (let k = 0; k < 60; k++) { const x = -15 + hash(k) * 29, y = -26 + hash(k * 3) * 22; rect(x, y, 1, 5, ['#8f6a2b', '#c99b3f', '#e8c35d', '#fbe59a'][k % 4]) }
      for (let j = 0; j < 9; j++) rect(-15 + j * .4, -1 - j, 30 - j * .8, 1, j % 3 ? '#e0b850' : '#b98a35')
    }
    if (name === 'grave') {
      oval(0, 0, 16, 6, '#6b4436'); oval(0, -1, 14, 5, '#8f5c44')
      rect(-8, -22, 16, 22, DARK); oval(0, -21, 8, 5, DARK); rect(-7, -21, 14, 20, '#a99a94'); oval(0, -21, 7, 4, '#a99a94'); rect(-6, -22, 3, 19, '#cfc3ba'); rect(4, -19, 3, 18, '#83736f')
      // the character for "Fei" is too small to write in full, so carve a few strokes that read as
      // one
      for (const [x, y, a, b] of [[-3, -18, 1, 3], [-4, -15, 3, 1], [-4, -12, 3, 1], [-3, -14, 1, 4], [1, -18, 1, 9], [3, -18, 1, 9], [0, -17, 1, 1], [0, -14, 1, 1], [4, -17, 1, 1], [4, -14, 1, 1]]) rect(x, y, a, b, '#51393e')
      for (const [x, y] of [[-12, 1], [11, 1], [-9, 4], [7, 4]]) { oval(x, y, 4, 2.4, DARK); oval(x, y - .6, 3.4, 1.9, STONE[2]) }
    }
    if (name === 'bench') { rect(-17, -10, 34, 4, DARK); rect(-16, -10, 32, 2, SUNNY); for (const x of [-14, 11]) { rect(x, -7, 4, 8, DARK); rect(x + 1, -6, 2, 6, WOOD) } }
    if (name === 'note') { rect(-6, -4, 11, 7, DARK); rect(-5, -4, 9, 5, '#fbe9c0'); for (let j = 0; j < 3; j++) rect(-4, -3 + j * 1.6, 7 - j * 2, 1, '#9a7055'); oval(3, 1, 3, 2, '#8d7468') }
    if (name === 'post') { rect(-3, -34, 6, 35, DARK); rect(-2, -33, 3, 33, SUNNY); rect(-6, -1, 12, 3, DARK) }
    if (name === 'trackStone') { rect(-6, -26, 12, 27, DARK); rect(-5, -25, 10, 25, '#9b8a86'); rect(-5, -25, 3, 25, '#c4b5ac'); rect(-1, -20, 4, 1, '#5e4b4e'); rect(1, -22, 1, 7, '#5e4b4e'); oval(0, 0, 9, 3, '#6b4436') }
    if (name === 'pebble') { oval(0, -2, 7, 5, DARK); oval(0, -3, 6, 4, STONE[2]); oval(-2, -5, 2.5, 1.4, '#f3b88a') }
    if (name === 'lantern') { rect(-1, 0, 2, 2, DARK); rect(-4, 2, 8, 9, DARK); rect(-3, 3, 6, 7, '#ff8d4a'); rect(-2, 3, 3, 7, '#ffd873'); rect(-1, 11, 1, 3, '#c8402f') }
  })
}
const put = (c, name, x, y) => c.drawImage(propArt(name), x - 36, y - 60, 72, 72)
function blossoms(c, x0, y0, x1, y1, count, t, seed, dead) {
  for (let k = 0; k < count; k++) {
    const x = Math.round(x0 + hash(seed + k * 3) * (x1 - x0)), y = Math.round(y0 + (k + hash(seed + k * 7)) / count * (y1 - y0)), s = dead ? 0 : Math.round(Math.sin(t * 1.6 + x * .05) * .8)
    c.fillStyle = dead ? '#9a7a4b' : '#55803f'; c.fillRect(x, y - 5, 1, 6); c.fillRect(x - 2, y - 2, 2, 1); c.fillRect(x + 1, y - 3, 2, 1)
    if (dead) continue
    c.fillStyle = BLOOM[k % 4]; c.fillRect(x - 1 + s, y - 8, 3, 3); c.fillRect(x - 2 + s, y - 7, 5, 1)
    c.fillStyle = '#ffe58a'; c.fillRect(x + s, y - 7, 1, 1)
  }
}

// ---- Drawn once per camera ----
// Flat things are drawn at once, standing ones go into objects sorted by their feet v. Returns the
// lights to draw after the night tint (see glows).
const seenBy = new WeakMap()
export function draw(art, c, objects, trip, map, view, players, t, ids) {
  const v = trip?.valley, V = map?.village
  if (!v || !V) return
  advance(v, t)
  if (art.loadWild && !seenBy.has(art.imgs)) { seenBy.set(art.imgs, 1); art.loadWild(['ninetales'], ['Walk', 'Idle', 'HitGround']).catch(() => {}) }
  const { x, y, w, h } = view, shown = (u, q, r = 80) => u > x - r && u < x + w + r && q > y - 20 && q < y + h + 130
  const still = ['choice', 'farewell', 'fading'].includes(v.phase), T2 = still ? stopped : t
  const e = elapsed(t), standing = STANDING.has(v.phase)
  const layer = (z, alpha, paint) => alpha > .01 && objects.push([z, () => { const old = c.globalAlpha; c.globalAlpha = old * alpha; paint(); c.globalAlpha = old }])
  // Once something seems wrong, houses and people flicker now and then, more clearly at the choice.
  const flicker = seed => v.phase === 'choice' || v.phase === 'farewell' ? (Math.sin(t * 2.1 + seed * 1.7) > .93 ? .45 + .3 * Math.sin(t * 40) : 1) : v.phase === 'odd' && Math.sin(t * .9 + seed * 2.3) > .985 ? .7 : 1
  // Flower field
  const [fa, fb, fc, fd] = V.field, garden = fadeOf(v, t, LAMPS, 2)
  if (shown((fa + 2) * T, fb * T, 90)) {
    if (garden < 1) blossoms(c, fa * T + 4, fb * T + 10, (fc + 1) * T - 4, (fd + 1) * T, 9, t, 5, true)
    c.save(); c.globalAlpha *= garden
    if (garden > 0) { for (let j = 0; j < 3; j++) { const q = (fb + j) * T + 5; c.fillStyle = '#7c4a35'; c.beginPath(); c.roundRect(fa * T + 1, q, (fc - fa + 1) * T - 2, 17, 6); c.fill(); c.fillStyle = '#915a3f'; c.beginPath(); c.roundRect(fa * T + 3, q + 1, (fc - fa + 1) * T - 6, 6, 4); c.fill() } blossoms(c, fa * T + 4, fb * T + 10, (fc + 1) * T - 4, (fd + 1) * T - 3, 128, t, 5, false) }
    c.restore()
  }
  // Houses or foundations
  V.houses.forEach(([i, j], n) => {
    const u = i * T + 12, base = j * T + 21, o = HOUSES[n]
    if (!shown(u, base)) return
    const solid = houseAlpha(v, t, n)
    if (solid < 1) {
      c.drawImage(ruin(n), u - HX, base - HY, HW, HH)
      for (const s of [-1, 1]) objects.push([base - T, () => c.drawImage(corner(n, s), u + s * (o.w - 9) - 20, base - T - 30, 40, 40)])
    }
    if (solid <= 0) return
    const hidden = players.some(([a, b]) => Math.abs(a - u) < o.w + 6 && b < base - 2 && b > base - o.wall - 30)
    layer(base, solid * (hidden ? .42 : 1) * flicker(n), () => {
      c.drawImage(house(n), u - HX, base - HY, HW, HH)
      // The figure in the window
      if (o.who) {
        const [wx] = o.windows, sway = o.who === 'cradle' ? Math.sin(T2 * 1.2) * 2 : o.who === 'mason' ? Math.abs(Math.sin(T2 * 3)) * -2 : Math.sin(T2 * .5 + n) * 2
        c.save(); c.beginPath(); c.rect(u + wx - 6, base - 26, 12, 12); c.clip()
        c.fillStyle = '#8a4a34'; c.fillRect(Math.round(u + wx - 3 + sway), Math.round(base - 23), 5, 5); c.fillRect(Math.round(u + wx - 4 + sway), Math.round(base - 18), 7, 6)
        if (o.who === 'mason') c.fillRect(Math.round(u + wx + 3), Math.round(base - 22 + sway * 2), 2, 6)
        if (o.who === 'cook') c.fillRect(Math.round(u + wx + 2 + sway), base - 17, 4, 2)
        c.restore(); c.fillStyle = WOOD; c.fillRect(u + wx - 1, base - 26, 1, 12); c.fillRect(u + wx - 6, base - 21, 12, 1)
      }
      // Kitchen smoke
      const top = base - o.wall - (o.roof === 'flat' ? 10 : 30) - 17
      for (let k = 0; k < 5; k++) {
        const q = (T2 * .17 + k / 5 + n * .13) % 1, old = c.globalAlpha
        c.globalAlpha = old * (1 - q) * .5
        art.oval(u + o.chimney + Math.sin(q * 5 + n + k) * 3 + q * 9, top - q * 34, 2.5 + q * 5, 2 + q * 4, '#f4dcc8')
        c.globalAlpha = old
      }
    })
    // Sparks rising while it vanishes
    if (v.phase === 'fading' && solid < 1) objects.push([base + 1, () => {
      for (let k = 0; k < 26; k++) { const q = clamp((1 - solid) * 1.5 - hash(k + n) * .5); if (q > 0 && q < 1) art.rect(u + (hash(k * 3 + n) - .5) * 100 + Math.sin(q * 6 + k) * 4, base - hash(k * 7) * 74 - q * 34, q < .5 ? 2 : 1, q < .5 ? 2 : 1, k % 3 ? '#ffc56b' : '#fff0c4') }
    }])
  })
  const lamps = fadeOf(v, t, LAMPS, 1.6), folkA = seed => fadeOf(v, t, PEOPLE + hash(seed) * 1.4, 1.5) * flicker(seed + 9)
  // Lamp strings between the eaves of the three northern houses
  if (lamps > 0) for (const [a, b] of [[1, 2], [2, 5]]) {
    const x0 = V.houses[a][0] * T + 12 + 48, x1 = V.houses[b][0] * T + 12 - 48, y0 = V.houses[a][1] * T - 16
    if (!shown((x0 + x1) / 2, y0, 60)) continue
    layer(V.houses[a][1] * T + 22, lamps, () => strand(c, x0, y0, x1, y0, 3, T2))
  }
  // Well, oven, hay rack, grave, bench, lamp post
  const [wu, wv] = at(V.well), [gu, gv] = at(V.grave), [bu, bv] = at(V.bench), [lu, lv] = at(V.lamp), [ou, ov] = at(V.oven), [ru, rv] = at(V.rack), [su, sv] = at(V.stone), [tu, tv] = at(V.track)
  if (shown(wu, wv)) { if (lamps < 1) layer(wv + 6, 1, () => put(c, 'wellDry', wu, wv + 8)); layer(wv + 6, lamps, () => put(c, 'well', wu, wv + 8)) }
  layer(ov + 9, lamps * flicker(20), () => put(c, 'oven', ou, ov + 6))
  layer(rv + 9, lamps * flicker(21), () => put(c, 'rack', ru, rv + 9))
  layer(lv + 8, lamps, () => { put(c, 'post', lu, lv + 8); c.drawImage(propArt('lantern'), lu - 34 + Math.sin(T2 * 1.3) * .6, lv - 84, 72, 72) })
  put(c, 'pebble', su, sv + 4)
  layer(bv + 4, 1, () => put(c, 'bench', bu, bv + 6))
  if (!standing) layer(bv + 7, 1, () => put(c, 'note', bu + 3, bv + 9))
  if (shown(gu, gv)) {
    const days = v.days ?? 0, real = v.phase === 'ruin'
    if (real) blossoms(c, gu - 32, gv - 6, gu + 34, gv + 14, 3 + days * 4, t, 71, false)
    objects.push([gv + 6, () => {
      put(c, 'grave', gu, gv + 8)
      const lay = v.phase === 'fading' ? e > LAY : real || v.laid
      if (lay) { wear(c, gu - 6, gv + 30, 0); if (v.laid || days > 2) wear(c, gu + 3, gv + 31, 0) }
    }])
  }
  // The old road: two boundary stones. Heat shimmers over it until it opens and shows its paving.
  if (shown(tu, tv, 100)) {
    const open = !['live', 'odd', 'choice'].includes(v.phase)
    if (open) for (let k = 0; k < 14; k++) { const a = tu - 46 + (k >> 1) * 15 + k % 2 * 7, b = tv + (k % 2 ? 4 : -7) + Math.round(hash(k) * 2); art.rect(a, b, 13, 9, '#8a6350'); art.rect(a, b, 12, 8, '#c2a088'); art.rect(a, b, 12, 2, '#e6cdb4') }
    for (const s of [-1, 1]) objects.push([tv + s * 22 + 4, () => put(c, 'trackStone', tu - 3, tv + s * 22 + 4)])
    if (!open) objects.push([tv + 20, () => { for (let k = 0; k < 7; k++) { c.globalAlpha = .16 + .1 * Math.sin(t * 2 + k); art.rect(tu - 34 + Math.sin(t * 1.4 + k) * 5, tv - 22 + k * 6, 46, 3, '#ffe2b8') } c.globalAlpha = 1 }])
  }
  // ---- Villagers ----
  const mark = (name, u, q, top = 32) => art.cast?.(name, u, q, q - top)
  const near = (u, q, r = 90) => players.reduce((best, p) => { const d = Math.hypot(p[0] - u, p[1] - q); return d < best[0] ? [d, p] : best }, [r, null])[1]
  if (standing) {
    // A-Lu raises the flatbread every four seconds and waves twice, exactly the same each time.
    const au = 23 * T + 12, av = 34 * T + 12, beat = T2 % 4, wave = beat < 1.6 ? 'wave' + (Math.floor(beat / .2) % 2) : 'wave0', p = near(au, av)
    layer(av + 3, folkA(1), () => person(c, 'alu', au, av + 3, p && p[0] < au - 14 ? 1 : 0, wave)); mark('阿禄', au, av) // i18n: skip
    // Children: two run around the well, the third trips over the same stone every six seconds.
    const ring = [wu, wv + 2]
    for (const n of [0, 1]) {
      const a = T2 * 1.15 + n * 1.1, u = ring[0] + Math.cos(a) * 44, q = ring[1] + Math.sin(a) * 21
      layer(q, folkA(2 + n), () => person(c, n ? 'kid2' : 'kid1', u, q, -Math.sin(a) > .35 ? 6 : -Math.sin(a) < -.35 ? 2 : Math.cos(a) > 0 ? 0 : 4, 'arms', still ? 1 : Math.floor(T2 * 8) % 4, .92))
    }
    const run = T2 % 6, from = su + 58, u = run < 2 ? mix(from, su + 9, run / 2) : run < 3.6 ? su - 4 : run < 5.6 ? mix(su - 4, from, (run - 3.6) / 2) : from, down = run > 2 && run < 3.4
    layer(sv + 5, folkA(5), () => person(c, 'kid3', u, sv + 5, run < 3.4 ? 2 : run < 5.6 ? 6 : 0, down ? 'fall' : 'arms', down || run > 5.6 ? 0 : Math.floor(T2 * 8) % 4, .92)); mark('孩子', u, sv + 5, 28) // i18n: skip
    // A-Gu turns the hay
    const hu = 23 * T + 22, hv = 39 * T + 8
    layer(hv + 4, folkA(6), () => person(c, 'gu', hu, hv + 4, 1, 'fork' + (T2 % 2.4 < 1.2 ? 0 : 1))); mark('阿谷', hu, hv) // i18n: skip
    layer(bv + 5, folkA(7), () => person(c, 'guest', bu, bv + 1, 0, 'sit')); mark('旅人', bu, bv + 1) // i18n: skip
  }
  // ---- Granny Fei and Ninetales ----
  const G = walkers.granny, F = walkers.fox, give = events.give && t - events.give.start < 3.2 ? events.give : null, pet = events.pet && t - events.pet.start < 4 ? events.pet : null
  const goes = fadeOf(v, t, GRANNY, 3)
  if (standing && goes > 0) {
    const target = give && players[give.seat], face = target ? (target[0] < G.x ? 2 : 6) : G.face, q = give ? t - give.start : 9
    const pose = give && q > .35 && q < 2.2 ? 'give' : ''
    layer(G.y + 5, goes, () => {
      person(c, 'granny', G.x, G.y + 5, pose && Math.abs((target?.[0] ?? G.x) - G.x) < 9 ? 0 : face, pose, G.moving ? Math.floor(t * 6) % 4 : 0)
      drift(c, G, t, v.phase)
    })
    mark('绯婆婆', G.x, G.y + 5, 34) // i18n: skip
    // the flower flies from her hand to the player's hair
    if (target && q > 1 && q < 1.8) objects.push([Math.max(G.y, target[1]) + 9, () => { const k = ease((q - 1) / .8); wear(c, mix(G.x, target[0], k) - 6, mix(G.y - 6, target[1], k) - Math.sin(k * 3.1) * 8, 0) }])
  }
  if (v.claimed) return
  let fu = F.x, fv = F.y, face = F.face, moving = F.moving, lying = false, flower = false
  if (v.phase === 'fading' && e > PETAL) {
    const drop = [F.x - 13, F.y + 7], home = [gu - 40, gv + 4]
    if (e < CARRY) objects.push([fv + 8, () => { const k = clamp((e - PETAL) / (CARRY - PETAL)); wear(c, mix(G.x, drop[0], k) - 6 + Math.sin(k * 9) * 6 * (1 - k), mix(G.y + 2, drop[1] + 22, k), 0) }])
    else {
      // With the flower in its mouth, around her house to the grave: up first, then west; and back
      // the same way.
      const path = [[F.x, F.y], [30 * T - 4, 32 * T], [30 * T - 8, 29 * T + 14], [23 * T + 10, 29 * T + 14], home]
      const out = clamp((e - CARRY) / (LAY - .8 - CARRY)), back = clamp((e - RETURN) / (FADE_END - RETURN)), k = back > 0 ? 1 - back : out
      const s = along(path, k); [fu, fv] = s.at
      moving = k > 0 && k < 1; face = moving ? (back > 0 ? (s.face + 4) % 8 : s.face) : k >= 1 ? 6 : F.face; flower = e < LAY
    }
  } else if (v.phase === 'rest') lying = true
  else if (!moving && v.phase !== 'choice' && Math.hypot(F.x - gu, F.y - gv) < 62) lying = v.phase === 'odd'
  // Standing, it leans its whole body against her leg.
  const lean = !moving && !lying && standing && goes > .5 && !G.moving && Math.hypot(F.x - G.x, F.y - G.y) < 34 && !v.guard && v.phase !== 'fading'
  if (lean) { const s = F.x < G.x ? -1 : 1; fu = mix(F.x, G.x + s * (16 + Math.round(Math.sin(t * 1.3) * .6)), .9); fv = mix(F.y, G.y, .7); face = s < 0 ? 6 : 2 }
  // Stands in front of her
  if (v.guard) { fv += 9; fu = mix(fu, G.x + 12, .4) }
  if (pet) { const p = players[pet.seat]; if (p && !lying && Math.hypot(p[0] - fu, p[1] - fv) > 5) face = p[0] < fu ? 1 : 7 }
  const lit = v.phase === 'ruin' ? 1 + (v.days ?? 0) : v.phase === 'rest' ? 0 : 1
  const weak = v.phase === 'choice' || v.phase === 'farewell' ? .75 + .35 * Math.sin(t * 3) : v.phase === 'fading' ? 1.2 : 1
  objects.push([fv + 5 + (lean ? 1 : 0), () => {
    const nuzzle = pet && !lying ? Math.sin((t - pet.start) * 6) * .05 : 0
    fox(art, c, ids, fu, fv + 5, face, t, { moving, lying, lit, strength: weak, tilt: nuzzle, flower })
    if (v.phase === 'rest') wear(c, fu - 22, fv + 27, 0)
    if (pet) hand(art, c, players[pet.seat], fu, fv, lying, t - pet.start, pet.seat)
  }])
  mark('九尾', fu, fv + 5, 38) // i18n: skip
  lastFox = [fu, fv]
}
let lastFox = null
// Walks a polyline to k (0-1); returns position and direction.
function along(path, k) {
  const legs = path.slice(1).map((p, n) => Math.hypot(p[0] - path[n][0], p[1] - path[n][1])), total = legs.reduce((a, b) => a + b, 0)
  let left = total * k
  for (let n = 0; n < legs.length; n++) {
    if (left <= legs[n] || n === legs.length - 1) {
      const [a, b] = path[n], [p, q] = path[n + 1], s = clamp(left / (legs[n] || 1))
      return { at: [mix(a, p, s), mix(b, q, s)], face: (8 + Math.round(Math.atan2(a - p, q - b) * 4 / Math.PI)) % 8 }
    }
    left -= legs[n]
  }
}
// The flower slipping from the basket floats almost to the ground and is back in her hand. At the
// farewell it no longer returns (see PETAL).
function drift(c, G, t, phase) {
  if (phase === 'fading' || phase === 'farewell') return
  const q = phase === 'choice' ? .45 : t % 6.5 / 6.5
  if (q > .62) return
  const k = q < .4 ? q / .4 : 1 - (q - .4) / .22, side = G.face >= 1 && G.face <= 3 ? -1 : 1
  wear(c, G.x - 9 * side - 6 + Math.sin(k * 7) * 5, G.y + 16 + k * 14, 0)
}
// Petting: a hand strokes back and forth with a few warm sparks; at the grave it wipes off the
// dust.
function hand(art, c, p, u, v, dust, q, seat) {
  const x = u + (dust ? -9 : p && p[0] < u ? -8 : 8) + Math.sin(q * 5) * 3, y = v - (dust ? 8 : 12)
  // From beside it, an arm reaches over from the shoulder, so that the hand does not float.
  if (p && Math.abs(p[0] - u) < 40 && Math.abs(p[1] - v) < 20) {
    const sx = p[0] + Math.sign(u - p[0]) * 6, sy = p[1] - 9, n = Math.max(1, Math.ceil(Math.abs(x - sx) / 2))
    for (const [grow, color] of [[1, '#3a2430'], [0, seat ? '#3f9c93' : '#d9473f']]) for (let k = 0; k <= n; k++) art.rect(Math.round(mix(sx, x, k / n)) - 1 - grow, Math.round(mix(sy, y, k / n)) - 1 - grow, 3 + grow * 2, 3 + grow * 2, color)
  }
  art.rect(x - 4, y - 2, 7, 5, '#3a2430'); art.rect(x - 3, y - 1, 5, 3, '#f6cba2')
  for (let k = 0; k < 6; k++) {
    const s = (q * .55 + k / 6) % 1
    if (dust) art.rect(u - 14 + hash(k) * 26 + s * 9, v - 6 - s * 13, 2, 1, '#cbbbb0')
    else { c.save(); c.globalAlpha *= 1 - s; art.rect(u - 12 + hash(k) * 24, v - 24 - s * 15, 2, 2, '#ffd873'); c.restore() }
  }
  if (!dust && q % 1.6 < 1.1) { const y2 = v - 38 - q % 1.6 * 5; for (const [a, b, w] of [[-3, 0, 3], [1, 0, 3], [-3, 1, 7], [-2, 3, 5], [-1, 4, 3], [0, 5, 1]]) art.rect(u + a, y2 + b, w, a === -3 && b === 1 ? 2 : 1, '#ff7d8e') }
}
function strand(c, x0, y0, x1, y1, count, t) {
  const sag = q => 13 * 4 * q * (1 - q)
  c.fillStyle = DARK
  for (let k = 0; k <= 30; k++) { const q = k / 30; c.fillRect(Math.round(mix(x0, x1, q)), Math.round(mix(y0, y1, q) + sag(q)), 2, 1) }
  for (let k = 1; k <= count; k++) { const q = k / (count + 1); c.drawImage(propArt('lantern'), mix(x0, x1, q) - 36 + Math.sin(t * 1.4 + k) * 1.2, mix(y0, y1, q) + sag(q) - 59, 72, 72) }
}

// ---- After the night tint: windows, lamps, oven and tail fire ----
export function glows(art, c, trip, map, view, k, t) {
  const v = trip?.valley, V = map?.village
  if (!v || !V) return
  const { x, y, w, h } = view, shown = (u, q, r) => u + r > x && u - r < x + w && q + r > y && q - r < y + h
  c.save()
  c.globalCompositeOperation = 'lighter'
  const light = (u, q, r, col, a) => shown(u, q, r) && halo(c, u, q, r, col, a)
  const dim = v.phase === 'choice' || v.phase === 'farewell' ? .6 : 1
  if (STANDING.has(v.phase)) {
    V.houses.forEach(([i, j], n) => {
      const a = houseAlpha(v, t, n) * dim * .5, o = HOUSES[n]
      for (const u of [...o.windows, o.door]) light(i * T + 12 + u, j * T + 21 - (u === o.door ? 8 : 20), u === o.door ? 24 : 21, '#ff9a3c', a)
    })
    const lamps = fadeOf(v, t, LAMPS, 1.6) * dim, [ou, ov] = at(V.oven), [lu, lv] = at(V.lamp)
    for (const [a, b] of [[1, 2], [2, 5]]) for (let n = 1; n < 4; n++) light(mix(V.houses[a][0] * T + 60, V.houses[b][0] * T - 36, n / 4), V.houses[a][1] * T, 17, '#ff8d4a', lamps * .5)
    light(ou, ov + 4, 26 + Math.sin(t * 7), '#ff7a35', lamps * .6)
    light(lu + 1, lv - 16, 36, '#ffa04f', lamps * .6)
  }
  if (!v.claimed && lastFox && v.phase !== 'rest') light(lastFox[0], lastFox[1] - 14, v.phase === 'fading' ? 46 : 24 + Math.min(9, v.days ?? 0) * 2 + Math.sin(t * 6), '#ff8d3a', v.phase === 'fading' ? mix(.75, .4, clamp((elapsed(t) - 20) / 4)) : .45)
  // The morning sun slants in through the pass
  if (v.phase === 'fading' && elapsed(t) > 18) {
    const a = Math.sin(clamp((elapsed(t) - 18) / 8) * Math.PI) * .06
    c.fillStyle = '#ffd9a0'
    // Each beam has two layers, faint at the edge and bright in the middle, with uneven widths and
    // gaps
    for (const [at, thin] of [[-20, 9], [34, 20], [92, 7], [128, 15], [196, 10]]) for (const s of [1, .5]) {
      c.globalAlpha = a; c.beginPath()
      c.moveTo(x + w, y + at - thin * s); c.lineTo(x + w, y + at + thin * s); c.lineTo(x, y + at * 1.3 + h * .45 + thin * 1.7 * s); c.lineTo(x, y + at * 1.3 + h * .45 - thin * 1.7 * s); c.fill()
    }
  }
  c.restore()
}

// ---- Reflection in the well ----
const MR = 62
function realValley(map) {
  return sheet('mirror', MR * 4, MR * 3, 1, (g, rect, oval) => {
    // The well shows the valley as it really is: grey light, broken walls, a collapsed barrel, no
    // colour.
    rect(0, 0, MR * 4, MR * 3, '#8b7480')
    for (let j = 0; j < 40; j++) rect(0, j, MR * 4, 1, `rgb(${120 + j},${138 + j},${158 + j * .6})`)
    for (let k = 0; k < 7; k++) { const a = 18 + hash(k) * 26; for (let j = 0; j < a; j++) rect(k * 42 - 20 + j * .6, 44 - j, 70 - j * 1.2, 1, j > a - 5 ? '#8d8391' : '#6f6276') }
    for (let k = 0; k < 160; k++) rect(hash(k) * MR * 4, 46 + hash(k * 5) * 140, 4, 1, k % 2 ? '#7a636d' : '#a08a8c')
    g.imageSmoothingEnabled = true
    g.drawImage(ruin(1), 4, 6, 132, 125); g.drawImage(ruin(4), 128, -4, 132, 125); g.drawImage(ruin(0), 60, 50, 144, 136)
    for (const [n, s, x, y] of [[1, -1, 14, 58], [4, 1, 214, 46], [0, -1, 78, 104], [0, 1, 166, 104]]) g.drawImage(corner(n, s), x, y, 44, 44)
    rect(168, 140, 14, 3, '#4b3a40'); rect(176, 146, 11, 3, '#4b3a40'); rect(164, 147, 9, 2, '#5f4a4c')
    g.globalCompositeOperation = 'saturation'; g.globalAlpha = .72; rect(0, 0, MR * 4, MR * 3, '#7a7a7a')
    g.globalCompositeOperation = 'source-over'; g.globalAlpha = .16; rect(0, 0, MR * 4, MR * 3, '#3a6d9f'); g.globalAlpha = 1
  })
}
// ---- Ninetales' memory: the carts drive away, she shares her bread, falls asleep, and the tails
// light up one by one ----
function recall(art, c, ids, cx, cy, q, t) {
  const W = 236, H = 122, x = cx - W / 2, y = cy - H / 2, { rect, oval } = art, part = q < 5.5 ? 0 : q < 9.5 ? 1 : 2
  c.save()
  c.beginPath(); c.roundRect(x, y, W, H, 14); c.clip()
  const night = part === 2 ? clamp((q - 9.5) / 1.5) : 0, dawn = part === 2 ? clamp((q - 17) / 4) : 0
  for (let j = 0; j < 12; j++) rect(x, y + j * 6, W, 7, ['#f0c08a', '#edb884', '#e9ae7d', '#e4a477', '#de9a71', '#d7906b'][Math.min(5, j >> 1)])
  oval(x + 178, y + 32, 13, 13, '#fbe0ae')
  for (let k = 0; k < 6; k++) for (let j = 0; j < 22 + k % 3 * 9; j++) rect(x - 24 + k * 48 + j * .8, y + 66 - j, 76 - j * 1.6, 1, '#b0705a')
  rect(x, y + 66, W, H, '#c48562'); for (let k = 0; k < 40; k++) rect(x + hash(k) * W, y + 70 + hash(k * 3) * 50, 5, 1, '#aa6c50')
  // The carts and people leaving, smaller and smaller
  if (part === 0) for (let n = 0; n < 3; n++) {
    const k = clamp(q / 5.5 - n * .1), s = mix(1, .35, k), u = x + 128 + n * 30 + k * 60, v = y + 92 - k * 24 - n * 3
    c.save(); c.translate(u, v); c.scale(s, s)
    rect(-14, -16, 26, 11, '#5f3a35'); rect(-13, -15, 24, 4, '#8a5945'); oval(-1, -17, 11, 6, '#d9b98c'); rect(-6, -26, 9, 7, '#7b4a42')
    for (const a of [-8, 7]) { oval(a, -4, 5, 5, '#45292d'); oval(a, -4, 2.4, 2.4, '#b98a66') }
    c.restore()
    person(c, ['gu', 'alu', 'kid1'][n], u + 20 * s, v, 6, '', Math.floor(t * 5 + n) % 4, s * .8)
  }
  // Granny Fei and Ninetales at the door
  c.save(); c.translate(x + 52, y + 98); c.scale(.92, .92); c.drawImage(house(5), -HX, -HY, HW, HH); c.restore()
  if (night) { c.globalAlpha = .74 * night * (1 - dawn * .8); rect(x, y, W, H, '#17183f'); c.globalAlpha = 1 }
  const gx = x + 92, gy = y + 107
  rect(gx - 9, gy - 6, 18, 7, '#6b4436'); rect(gx - 8, gy - 6, 16, 2, '#c98a5c')
  c.save(); if (part === 2) { c.translate(gx, gy - 4); c.rotate(-.12); c.translate(-gx, 4 - gy) } person(c, 'granny', gx, gy - 4, 0, 'sit'); c.restore()
  fox(art, c, ids, gx + 27, gy + 1, 1, t, { lying: part === 2, lit: part === 2 ? clamp(Math.floor((q - 11) * 1.4), 0, 9) : 0 })
  if (part === 1) { const k = clamp((q - 6.2) / 1.4); oval(mix(gx + 6, gx + 16, k), gy - 13 + k * 2, 4, 2.6, '#a9672f'); oval(mix(gx + 6, gx + 16, k), gy - 14 + k * 2, 3.4, 2, '#f4cf84'); oval(gx + 3, gy - 11, 3, 2, '#f4cf84') }
  if (part === 2 && dawn < .6) for (let k = 0; k < 22; k++) if (Math.sin(t * 2 + k) > -.7) rect(x + hash(k * 3) * W, y + hash(k * 9) * 40, 1, 1, '#fff6d0')
  // Colours of an old photo
  c.globalCompositeOperation = 'soft-light'; c.globalAlpha = .5; rect(x, y, W, H, '#c98a4e')
  c.globalCompositeOperation = 'source-over'; c.globalAlpha = 1
  const edge = c.createRadialGradient(cx, cy, 50, cx, cy, 134)
  edge.addColorStop(0, '#2a162000'); edge.addColorStop(1, '#2a1620dd'); c.fillStyle = edge; c.fillRect(x, y, W, H)
  c.restore()
  c.strokeStyle = '#ffd9a0aa'; c.lineWidth = 1.5; c.beginPath(); c.roundRect(x + .5, y + .5, W - 1, H - 1, 14); c.stroke()
}
let vision = null
export function overlay(art, c, trip, map, view, t, ids) {
  const v = trip?.valley, V = map?.village
  const kind = v?.memory ? 'memory' : v?.mirror ? 'mirror' : ''
  if (!kind) { vision = null; return }
  if (vision?.kind !== kind) vision = { kind, start: t }
  const q = t - vision.start, open = ease(clamp(q / .7)), { x, y, w, h } = view
  c.save()
  c.globalAlpha = open * .5; c.fillStyle = kind === 'memory' ? '#2b1626' : '#13203a'; c.fillRect(x, y, w, h)
  c.globalAlpha = open
  // The dialogue covers the lower half, so the picture goes into the upper one. With merged cameras
  // both positions are equal and match.
  const cx = x + w / 2, cy = y + h * .34
  if (kind === 'memory') { const s = Math.min(1, w / 262, h * .62 / 128); c.translate(cx, cy); c.scale(s, s); recall(art, c, ids, 0, 0, q % 22, t) }
  else {
    const im = realValley(map), r = Math.min(MR * 1.45, h * .31)
    art.oval(cx, cy, r + 9, r * .78 + 9, DARK); art.oval(cx, cy, r + 7, r * .78 + 7, '#c98a68'); art.oval(cx, cy, r + 2, r * .78 + 2, '#5a3a3c')
    c.beginPath(); c.ellipse(cx, cy, r, r * .78, 0, 0, 7); c.clip()
    const rows = 46, sh = im.height / rows, dh = r * 1.56 / rows, wave = 1 + 3 * Math.exp(-q * .9)
    for (let k = 0; k < rows; k++) c.drawImage(im, 0, k * sh, im.width, sh, cx - r * 1.34 + Math.sin(t * 2.2 + k * .45) * wave, cy - r * .78 + k * dh, r * 2.68, dh + .6)
    c.strokeStyle = '#e8f6ff55'; c.lineWidth = 1.2
    for (let k = 0; k < 3; k++) { const s = (t * .22 + k / 3) % 1; c.globalAlpha = open * (1 - s) * .8; c.beginPath(); c.ellipse(cx, cy + r * .1, s * r, s * r * .6, 0, 0, 7); c.stroke() }
  }
  c.restore()
}
