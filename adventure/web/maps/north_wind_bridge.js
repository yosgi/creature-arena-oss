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
    c.globalAlpha = .35; art.rect(DECK + 10, DECK_TOP + 34, 50, DECK_BOTTOM - DECK_TOP - 36, '#0a1522'); c.globalAlpha = 1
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
// The thrown rope: in flight, just short, caught.
function rope(art, north, t) {
  const [mode, age, , good] = north.rope, k = clock('rope' + mode, age, t)
  const from = [DECK + 10, DECK_BOTTOM + 2], to = [DECK + 10, DECK_TOP - 6]
  if (mode === 'ready') return
  let reach = mode === 'catch' ? 1 : mode === 'fly' ? clamp(k, 0, 1) * (good ? 1 : .55) : .55 * (1 - clamp(k, 0, 1))
  const x = from[0] + Math.sin(reach * 9) * 3, y = lerp(from[1], to[1], reach) - (mode === 'fly' ? Math.sin(clamp(k, 0, 1) * Math.PI) * 26 : 0) + (mode === 'back' ? 14 : 0)
  hang(art, from[0], from[1], x, y, mode === 'back' ? 26 : 10, 2.4)
  art.oval(x, y, 5, 4, '#6b563b'); art.oval(x, y, 3.6, 2.8, ROPE)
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
  if (north.rope) rope(art, north, t)
}

// While building or crossing, the camera leans to the middle of the bridge so that the far bank
// shows, but keeps the player in view. Computed per seat. The third value: whether it leads now.
const focus = new Map()
// pts: people in this region, self first. When two share a picture both must get the same camera,
// so sort by seat before clamping.
export function camera(trip, me, pts, cx, cy, w, h, t) {
  const north = trip?.north, far = pts.map(([x, y]) => Math.hypot(x - DECK, y - 330)), least = Math.min(...far)
  const reach = !north ? 0 : north.step === 'walk' ? 460 : ['rope', 'beam', 'nail'].includes(north.step) && north.ready !== undefined ? 230 : 0
  const on = reach && least < reach && far[0] < reach + 250
  const old = focus.get(me) || [0, t], k = clamp(old[0] + (on ? 1 : -1) * clamp(t - old[1], 0, .1) / .9, 0, 1)
  focus.set(me, [k, t])
  if (!k) return [cx, cy]
  const e = k * k * (3 - 2 * k), order = pts.length > 1 ? [...me ? [pts[1], pts[0]] : pts, pts[0]] : pts
  let u = lerp(cx, DECK, e), v = lerp(cy, 300, e)
  for (const [px, py] of order) { u = clamp(u, px - w / 2 + 40, px + w / 2 - 40); v = clamp(v, py - h / 2 + 40, py + h / 2 - 50) }
  return [u, v, e > .5]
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
