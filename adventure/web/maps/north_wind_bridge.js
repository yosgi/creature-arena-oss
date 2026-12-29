// North Wind Mountain: the bridge in its three states, the thrown rope, the gauges and the camera on both banks.
import { outline, rim } from './north_wind_gorge.js'
import { DECK, DECK_BOTTOM, DECK_TOP, INK, PALE, PLANK, ROPE, SNOW, TILE, WIDTH, WOOD, clamp, clock, feel, lerp, sway, wind } from './north_wind_kit.js'

// ---- Bridge ----
const SLATS = 15
export function posts(art, y, far) {
  for (const x of [DECK - 31, DECK + 31]) {
    const h = far ? 26 : 30
    art.oval(x, y + 1, 7, 3, '#2a3c4c66')
    art.rect(x - 5, y - h, 10, h + 1, INK); art.rect(x - 4, y - h + 1, 8, h - 1, WOOD); art.rect(x - 4, y - h + 1, 3, h - 1, '#a06a47')
    art.rect(x - 6, y - h - 3, 12, 4, SNOW); art.rect(x - 5, y - 10, 10, 2, ROPE); art.rect(x - 5, y - 7, 10, 2, '#b69f74')
  }
}
// Planks sink a little under people.
function sag(n, feet, t) {
  const y = DECK_TOP + (n + .5) * (DECK_BOTTOM - DECK_TOP) / SLATS
  let d = Math.sin(n / (SLATS - 1) * Math.PI) * 3
  for (const [a, b] of feet) if (Math.abs(a - DECK) < 40 && b > DECK_TOP - 10 && b < DECK_BOTTOM + 10)
    d += Math.max(0, 1 - Math.abs(b - y) / 46) * (2.2 + Math.sin(t * 8 + n) * 1.1)
  return d
}
function slat(art, n, dx, dy, tone) {
  const y = DECK_TOP + n * (DECK_BOTTOM - DECK_TOP) / SLATS + dy
  art.rect(DECK - 27 + dx, y, 54, 8, INK); art.rect(DECK - 26 + dx, y, 52, 6, tone ? PLANK : PALE)
  art.rect(DECK - 26 + dx, y, 52, 1.5, '#efcb98'); art.rect(DECK - 26 + dx, y + 5, 52, 1.5, '#8d5f3c')
  art.rect(DECK - 22 + dx, y + 2, 2, 2, '#4d5560'); art.rect(DECK + 20 + dx, y + 2, 2, 2, '#4d5560')
}
function beams(art, grow, tilt) {
  const y0 = DECK_BOTTOM + 2, y1 = lerp(DECK_BOTTOM - 6, DECK_TOP - 2, grow)
  for (const s of [-1, 1]) {
    art.line(DECK + s * 17, y0, DECK + s * 17 + tilt * 20, y1, INK, 8)
    art.line(DECK + s * 17, y0, DECK + s * 17 + tilt * 20, y1, '#9a6a45', 5.5)
    art.line(DECK + s * 17 - 1.5, y0, DECK + s * 17 - 1.5 + tilt * 20, y1, '#c69163', 1.5)
  }
}
export function hang(art, x0, y0, x1, y1, drop, w = 2, color = ROPE) {
  let [a, b] = [x0, y0]
  for (let n = 1; n <= 10; n++) {
    const k = n / 10, x = lerp(x0, x1, k) + Math.sin(k * Math.PI) * drop * .35 * wind.x, y = lerp(y0, y1, k) + Math.sin(k * Math.PI) * drop
    art.line(a, b, x, y, '#6b563b', w + 1.2); art.line(a, b, x, y, color, w)
    a = x; b = y
  }
}
function bridge(art, c, north, feet, t) {
  const { step } = north, built = ['walk', 'soup', 'done'].includes(step)
  c.save()
  if (built) {
    // A shadow on the gorge floor makes the bridge look suspended.
    for (let n = 0; n < 9; n++) art.oval(DECK + 34 + n, DECK_TOP + 40 + n * 9, 24, 7, '#0a152226')
    beams(art, 1, 0)
    for (let n = 0; n < SLATS; n++) slat(art, n, Math.sin(t * 1.3 + n * .5) * .5 * (1 + wind.force), sag(n, feet, t), n % 2)
    for (const s of [-1, 1]) {
      for (let n = 1; n < SLATS; n += 3) {
        const y = DECK_TOP + n * 8 + sag(n, feet, t)
        art.rect(DECK + s * 27 - 2, y - 11, 4, 14, INK); art.rect(DECK + s * 27 - 1, y - 10, 2, 12, '#a06a47')
      }
      let [a, b] = [DECK + s * 30, DECK_TOP - 14]
      for (let n = 0; n <= SLATS; n++) {
        const x = DECK + s * 28, y = DECK_TOP + n * 8 - 11 + (n < SLATS ? sag(n, feet, t) * 1.2 : 0)
        art.line(a, b, x, y, '#6b563b', 3); art.line(a, b, x, y, ROPE, 1.8); a = x; b = y
      }
    }
    c.restore()
    return
  }
  // Broken: a few crooked planks on each side, rope ends swinging in the wind.
  const nail = step === 'nail', done = nail ? north.studs || 0 : 0
  if (nail || step === 'beam') {
    const [tilt = 0, grow = 1] = nail ? [0, 1] : north.beam || []
    beams(art, grow, nail ? 0 : tilt * .5)
  }
  const near = nail ? 3 + Math.ceil(done / 8 * 6) : 3, far = nail ? 2 + Math.ceil(done / 8 * 5) : 2
  for (let n = 0; n < far; n++) slat(art, n, nail ? 0 : n * 2, nail ? 0 : n * n * 1.5, n % 2)
  for (let n = 0; n < near; n++) slat(art, SLATS - 1 - n, nail ? 0 : -n * 2, nail ? 0 : -n + (n === 2 ? 4 : 0), n % 2)
  if (!nail) {
    art.line(DECK - 14, DECK_TOP + 20, DECK - 20, DECK_TOP + 34, INK, 5); art.line(DECK - 14, DECK_TOP + 20, DECK - 20, DECK_TOP + 33, PLANK, 3)
    for (const [x, n] of [[DECK - 24, 0], [DECK + 25, 2]]) {
      const s = sway(t, n) * 13
      art.line(x, DECK_TOP + 6, x + s * .5, DECK_TOP + 26, ROPE, 2); art.line(x + s * .5, DECK_TOP + 26, x + s, DECK_TOP + 44, ROPE, 2)
    }
  }
  const tied = step === 'beam' || nail
  if (tied) for (const s of [-1, 1]) hang(art, DECK + s * 30, DECK_BOTTOM - 14, DECK + s * 30, DECK_TOP - 14, 7)
  c.restore()
}
// ---- The rope tells who throws and who catches ----
// It lies coiled at the southern post with a small sandbag on its end. The bag flies in an arc and draws ring after ring
// out of the coil; its shadow shows where it comes down. Caught, it winds itself round the northern post and pulls
// tight; too short, it drops against the rock and is hauled back in.
const COIL = [DECK + 16, DECK_BOTTOM + 10], FAR = [DECK + 31, DECK_TOP - 9], NEAR = [DECK + 31, DECK_BOTTOM - 8]
export const LANDING = [DECK, DECK_TOP - 12]
const FLIGHT = 1.1
export const TIED = 1.7
function strand(art, points, w = 2.4) {
  for (const [wide, color] of [[w + 1.6, '#5b4630'], [w, ROPE]])
    for (let n = 1; n < points.length; n++) art.line(points[n - 1][0], points[n - 1][1], points[n][0], points[n][1], color, wide)
}
export function coil(art, x, y, left = 1) {
  const rings = Math.max(1, Math.round(left * 5))
  art.oval(x, y + 2, 5 + rings * 1.6, 2.6 + rings * .7, '#5c778566')
  for (let n = 0; n < rings; n++) {
    const r = 4.5 + (rings - n) * 1.5, v = y - n * 2.1
    art.oval(x, v, r + 1, r * .5 + 1, '#5b4630'); art.oval(x, v - .4, r, r * .5, n % 2 ? '#c6b083' : ROPE); art.oval(x, v - .4, r - 2.4, r * .5 - 1.2, '#7a6243')
  }
}
function sandbag(art, x, y, turn = 0) {
  const lean = Math.sin(turn) * 2
  art.oval(x, y - 4, 5.6, 5.2, INK); art.oval(x, y - 4, 4.6, 4.2, '#b9894f'); art.oval(x - 1.4, y - 5.4, 2, 1.7, '#dcb277')
  art.rect(x - 2 + lean, y - 11, 4, 4, INK); art.rect(x - 1 + lean, y - 10, 2, 3, '#d9584c')
}
// The bag at part k of its flight: on the ground, and how high above it.
const flight = (k, to) => [lerp(COIL[0], to[0], k), lerp(COIL[1], to[1], k), Math.sin(k * Math.PI) * 50 + (1 - k) * 6]
function trail(k, to, t) {
  const out = []
  for (let n = 0; n <= 26; n++) {
    const s = n / 26, [x, y, high] = flight(k * s, to), late = k * (1 - s)
    const loose = Math.sin(s * Math.PI) * (1 - k * .55) * 7
    out.push([x + Math.sin(s * 15 - t * 5) * loose, y - high * (1 - late * .75) + Math.cos(s * 15 - t * 5) * loose * .45])
  }
  return out
}
function sagging(a, b, drop, shake = 0, t = 0) {
  const out = []
  for (let n = 0; n <= 16; n++) {
    const k = n / 16, bow = Math.sin(k * Math.PI)
    out.push([lerp(a[0], b[0], k) + bow * (drop * .3 * wind.x + Math.sin(t * 34 + k * 9) * shake), lerp(a[1], b[1], k) + bow * drop])
  }
  return out
}
// Rings round a post, wound one after the other.
function wound(art, x, y, rings) {
  for (let n = 0; n < Math.ceil(rings); n++) {
    const part = Math.min(1, rings - n), v = y - n * 3
    art.rect(x - 6, v - 1, 12 * part, 4, '#5b4630'); art.rect(x - 6, v - .4, 12 * part, 2.2, ROPE)
  }
}
export function rope(art, north, t) {
  const [mode, age, , good, aside = 0] = north.rope, k = clock('rope' + mode, age, t)
  const to = [LANDING[0] + aside, LANDING[1]]
  if (mode === 'ready') { coil(art, ...COIL); sandbag(art, COIL[0] - 12, COIL[1] + 2); return }
  if (mode === 'fly') {
    const p = clamp(k / FLIGHT, 0, 1), end = good ? to : [to[0], DECK_TOP + 16], [x, y, high] = flight(p, end)
    if (good) {
      // Where it comes down: the shadow gets smaller and darker, and a ring says stand here.
      const r = lerp(17, 8, p)
      art.oval(to[0], to[1] + 2, r + 2, r * .45 + 1, '#fff3b8' + (p > .1 ? 'cc' : '55')); art.oval(to[0], to[1] + 2, r, r * .45, '#a9bfcd'); art.oval(to[0], to[1] + 2, r * (.4 + p * .5), r * .4 * (.4 + p * .5), '#33495d')
    }
    coil(art, ...COIL, 1 - p * .85)
    strand(art, trail(p, end, t))
    sandbag(art, x, y - high + 4, t * 9)
    return
  }
  if (mode === 'catch') {
    const thud = clamp(k / .25, 0, 1)
    coil(art, ...COIL, .15)
    strand(art, sagging([COIL[0], COIL[1] - 3], [to[0] + 2, to[1] - 4], 12 + thud * 12))
    if (k < .5) for (let n = 0; n < 6; n++) art.oval(to[0] - 14 + n * 5.6, to[1] + 1 - Math.sin(k * 6) * (4 + n % 3 * 3), 2.6, 2.2, '#ffffff')
    art.oval(to[0], to[1] + 3, 8, 3, '#a9bfcd'); sandbag(art, to[0], to[1] + 2)
    return
  }
  if (mode === 'back') {
    // It hangs over the edge, and hand over hand the coil grows again.
    const p = clamp(k, 0, 1), y = lerp(good ? DECK_TOP + 10 : DECK_TOP + 40, DECK_BOTTOM - 4, p), x = lerp(to[0], COIL[0], p) + Math.sin(p * 9) * 5 * (1 - p)
    coil(art, ...COIL, .15 + p * .85)
    strand(art, sagging([COIL[0], COIL[1] - 3], [x, y - 8], 34 * (1 - p)))
    sandbag(art, x, y, p * 8)
    return
  }
  // Two turns round the post, then tight: snow shakes off along the whole rope, from here to there.
  const turn = clamp(k / .6, 0, 1), taut = clamp((k - .6) / .25, 0, 1), calm = clamp((k - .7) / .9, 0, 1), a = turn * Math.PI * 4
  const end = turn < 1 ? [FAR[0] + Math.cos(a) * lerp(26, 8, turn), FAR[1] + 4 + Math.sin(a) * 6] : FAR
  coil(art, ...COIL, .15)
  strand(art, sagging(NEAR, end, lerp(24, 6, taut), k > .6 ? (1 - calm) * 2.4 : 0, t))
  if (turn < 1) sandbag(art, end[0], end[1] + 4, a)
  wound(art, FAR[0], FAR[1] + 2, turn * 2); wound(art, NEAR[0], NEAR[1] + 2, 2)
  if (k > .6) for (let n = 0; n < 12; n++) {
    const p = n / 11, fall = k - .6 - p * .35
    if (fall > 0 && fall < .8) for (const s of [-3, 4]) art.oval(lerp(NEAR[0], FAR[0], p) + s, lerp(NEAR[1], FAR[1], p) + 6 + fall * fall * 46, 1.8, 1.8, '#ffffff')
  }
}
// After the terrain, before characters: river and mist below, then the bridge.
export function under(art, c, trip, view, t, feet) {
  const north = trip?.north
  if (!north) return
  feel(north, t)
  const { x, y, w, h } = view
  if (y > 15 * TILE || y + h < 5 * TILE) return
  c.save()
  c.clip(outline())
  for (let u = Math.max(100, Math.floor(x / 6) * 6); u < x + w + 6; u += 6) {
    const [top, low] = rim(Math.min(u, WIDTH - 1)), v = top + (low - top) * .74 + Math.sin(u * .023) * 5
    art.rect(u, v, 6, 5, '#3e7396'); art.rect(u, v + 1, 6, 1, '#5f9dbd')
    if ((Math.floor(u / 6) * 7 + Math.floor(t * 5)) % 9 === 0) art.rect(u, v + 2, 5, 1, '#d5f0fb')
  }
  for (let n = 0; n < 11; n++) {
    const wide = w + 260, u = x - 130 + ((art.rnd(n + 9) * wide + t * (5 + n % 4 * 3) * (1 + wind.force * 2)) % wide)
    const [top, low] = rim(clamp(u, 100, WIDTH - 1))
    const v = lerp(top, low, .58 + art.rnd(n + 31) * .34) + Math.sin(t * .4 + n) * 3
    art.oval(u, v, 62 + n % 3 * 18, 9 + n % 2 * 4, n % 2 ? '#d8e8f022' : '#c3d8e51c')
  }
  c.restore()
  if (x > DECK + 80 || x + w < DECK - 80) return
  posts(art, DECK_TOP - 1, true)
  bridge(art, c, north, feet, t)
}

// While building or crossing, the camera leans to the middle of the bridge so that the far bank
// shows, but keeps the player in view. Computed per seat. The third value: whether it leads now.
const focus = new Map()
const LANDS = 4.2 // seconds the picture stays with Skarmory when it comes down
const lands = north => north?.step === 'bird' && north.since < LANDS
// pts: people in this region, self first. When two share a picture both must get the same camera,
// so sort by seat before clamping.
export function camera(trip, me, pts, cx, cy, w, h, t) {
  const north = trip?.north, far = pts.map(([x, y]) => Math.hypot(x - DECK, y - 330)), least = Math.min(...far)
  // The rope is one line from bank to bank: from the throw to the knot both cameras go to the same point. The
  // server says when, and ends it when a friend leaves (north_rope_shared).
  const reach = !north ? 0 : north.step === 'walk' || north.show || north.shared || lands(north) ? 460 : ['rope', 'beam', 'nail'].includes(north.step) && north.ready !== undefined ? 230 : 0
  const on = reach && least < reach && far[0] < reach + 250
  const old = focus.get(me) || [0, t, 0], k = clamp(old[0] + (on ? 1 : -1) * clamp(t - old[1], 0, .1) / .9, 0, 1)
  // The end of the walk happens on the northern side: Machamp clears the pass, and the eleventh snowman. The picture
  // goes there with them, also from whoever has stayed in the south, and comes back when it is over.
  const over = north?.step === 'walk' && on ? clamp((clock('walk', north.walk, t) - 17.6) / 1.8, 0, 1) : k ? old[2] : 0
  // Skarmory comes down below the picture of the bridge: it goes along, also for whoever stands in the north, and back.
  const swoop = lands(north) ? clock('bird', north.since, t) : 9, down = north?.step === 'bird' ? clamp(Math.min(swoop / .7, (LANDS - swoop) / .9), 0, 1) : 0
  focus.set(me, [k, t, over])
  if (!k) return [cx, cy]
  const e = k * k * (3 - 2 * k), order = pts.length > 1 ? [...me ? [pts[1], pts[0]] : pts, pts[0]] : pts
  let u = lerp(cx, DECK, e)
  // Halfway over the bridge the picture moves up a little: Tang comes to meet him, and there is room for her words.
  let v = lerp(cy, north?.step === 'walk' ? lerp(306, 276, clamp((clock('walk', north.walk, t) - 8) / 3.5, 0, 1)) : 300, e)
  // While the rope flies, while the bird gets its nest and while Mubo crosses, the two may stand close to the edges, so that one picture has room for both.
  const [foot, head] = north?.shared || north?.show || north?.step === 'walk' ? [8, 46] : [40, 50]
  for (const [px, py] of order) { u = clamp(u, px - w / 2 + 40, px + w / 2 - 40); v = clamp(v, py - h / 2 + foot, py + h / 2 - head) }
  // Nine rows apart is a little more than fits: both cameras then take the middle, and each side gives a few pixels.
  const rows = pts.map(p => p[1]), low = Math.max(...rows) - h / 2 + foot, high = Math.min(...rows) + h / 2 - head
  if (foot < 40 && low > high && low - high < 24) v = lerp(v, (low + high) / 2, e)
  const r = over * over * (3 - 2 * over) * e
  const s = down * down * (3 - 2 * down) * e
  return [lerp(lerp(u, 830, r), 792, s), lerp(lerp(v, 150, r), 396, s), e > .5]
}

// ---- On top: wind, strength gauge, bubbles, small motions ----
export function gauge(art, c, u, v, w, mark, low, high) {
  const { rect } = art
  rect(u - w / 2 - 2, v - 2, w + 4, 11, INK); rect(u - w / 2, v, w, 7, '#5d6f7c'); rect(u - w / 2 + low * w, v, (high - low) * w, 7, '#7ed08a'); rect(u - w / 2 + low * w, v, (high - low) * w, 2, '#c5f2c4')
  const x = u - w / 2 + mark * w
  rect(x - 2, v - 4, 5, 15, INK); rect(x - 1, v - 3, 3, 13, '#ffe27a')
}
export function swing(value, t) {
  // The gauge swings on from the position the server gave.
  const m = t / 1.5 % 2
  return m < 1 ? m : 2 - m
}
