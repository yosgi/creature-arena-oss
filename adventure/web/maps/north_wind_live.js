// What moves on North Wind Mountain besides its people: smoke, fire, panes at night, icicles that ring, the vane, gloves on
// the line, sledges and the cart, voices that cross the gorge, the fish under the ice, footprints. No words in here, for
// this file is also read by terrain_worker.js.
import { clamp } from './pix.js'
import { CHIMES } from './north_wind_props.js'
import { PANES } from './north_wind_houses.js'
import { TILE, lowSun, sway, wind } from './north_wind_kit.js'

const inView = ({ view }, x, y, w = 70, h = 130) => x > view.x - w && x < view.x + view.w + w && y > view.y - 30 && y < view.y + view.h + h
// What was pressed when. Houses are drawn without E.row, so they use the one of the last picture.
let played = () => null
function smoke({ art, t }, u, v, big = 1) {
  for (let n = 0; n < 6; n++) { const k = (t * .17 + n / 6) % 1; art.oval(u + sway(t, n) * k * 30 + Math.sin(k * 6 + n) * 3, v - k * 42 * big, (2 + k * 7) * big, (2 + k * 5) * big, `rgba(238,243,247,${(.5 * (1 - k)).toFixed(2)})`) }
}
function panes(E, kind, u, v) {
  if (E.dark < .05) return
  const { art, c } = E
  c.save(); c.globalAlpha *= Math.min(1, E.dark)
  for (const [x, y, w, h] of PANES[kind]) { art.rect(u + x, v + y, w, h, '#ffd98a'); art.rect(u + x, v + y, w, 3, '#ffe9b8'); art.rect(u + x + (w >> 1), v + y, 1, h, '#8a6a4a'); art.rect(u + x, v + y + (h >> 1), w, 1, '#8a6a4a') }
  c.restore()
}
function answer(E, u, v) {
  // Somebody has knocked: three noses at the window of the barn.
  const ago = (played('north_door')?.ago ?? 99) - .4
  if (ago < 0 || ago > 4) return
  const { art, c } = E, up = clamp(Math.min(ago * 3, (4 - ago) * 3), 0, 1)
  c.save(); c.beginPath(); c.rect(u + 30, v - 23, 13, 11); c.clip(); art.rect(u + 30, v - 23, 13, 11, '#ffe2a0')
  for (let n = 0; n < 2; n++) { const x = u + 33 + n * 7, y = v - 8 - up * 8 + Math.sin(E.t * 5 + n * 2); art.oval(x, y, 4.4, 4.4, '#f6e7b4'); art.oval(x, y + 1, 2.4, 2.6, '#6f8fc4'); art.rect(x - 1.5, y, 1, 1.4, '#2a2436'); art.rect(x + 1, y, 1, 1.4, '#2a2436') }
  c.restore()
}
export const live = {
  north_farm: (E, u, v) => { panes(E, 'north_farm', u, v); answer(E, u, v) },
  north_forge: (E, u, v) => {
    const { art, t } = E, ago = played('north_bellows')?.ago ?? 99, hot = ago < 3 ? 1 - ago / 3 : 0
    panes(E, 'north_forge', u, v); smoke(E, u - 34, v - 110, 1.35)
    for (let n = 0; n < 5; n++) { const h = 7 + Math.abs(Math.sin(t * (6 + n) + n * 2)) * (6 + hot * 14); art.oval(u - 39 + n * 4, v - 4 - h / 2, 2.6, h / 2 + 1, n % 2 ? '#ffd257' : '#f58a3a') }
    art.glow(u - 31, v - 10, 26 + Math.sin(t * 9) * 2 + hot * 60, '#ff8a3c66')
    if (hot) for (let n = 0; n < 9; n++) { const k = (ago * .9 + n / 9) % 1; art.rect(u - 31 + Math.sin(n * 2.4) * 22 * k, v - 14 - k * 46, 2, 2, n % 2 ? '#ffe27a' : '#ff9a4a') }
  },
  north_stall: (E, u, v) => {
    const { art, t } = E
    for (let n = 0; n < 3; n++) { const k = (t * .4 + n / 3) % 1; art.oval(u + 7 + Math.sin(k * 6 + n) * 2 + sway(t, n) * k * 8, v - 38 - k * 16, 1.6 + k * 3, 1.4 + k * 2, `rgba(255,255,255,${(.5 * (1 - k)).toFixed(2)})`) }
    for (const x of [-56, 56]) { const s = sway(t, x) * 3; art.line(u + x, v - 40, u + x + s, v - 33, '#4a3324', 1); art.oval(u + x + s, v - 26, 6, 7, '#352536'); art.oval(u + x + s, v - 26, 5, 6, '#ee7f3a'); art.oval(u + x + s, v - 26, 2.4, 5, '#ffd56b') }
  },
  nw_harp: (E, u, v) => {
    const { art, c, t } = E, row = E.row('north_harp'), ago = row?.ago ?? 99, hit = row?.two ? -1 : (row?.n ?? 0) % CHIMES.length
    CHIMES.forEach(([x, long], n) => {
      const rings = ago < 2.4 && (hit < 0 ? ago > n * .22 : n === hit), age = hit < 0 ? ago - n * .22 : ago
      c.save(); c.translate(u + x, v - 37); c.rotate((rings ? Math.sin(age * 16) * .16 * Math.exp(-age * 2) : 0) + sway(t, n) * .04)
      for (let j = 0; j < long; j++) { const w = 5 * (1 - j / long) + 1; art.rect(-w / 2, j, w, 1, '#7fb4cc'); art.rect(-w / 2 + .6, j, w * .55, 1, j % 9 < 2 ? '#ffffff' : '#cdeaf3') }
      c.restore()
      if (rings && age < 1.4) { c.save(); c.globalAlpha = 1 - age / 1.4; c.strokeStyle = '#d8f3fb'; c.lineWidth = 1.2; c.beginPath(); c.arc(u + x, v - 24, 4 + age * 20, 0, 7); c.stroke(); c.restore() }
    })
  },
  nw_vane: (E, u, v) => {
    // The big arrow follows the same wind as flags and smoke.
    const { art, c, t } = E, a = Math.atan2(wind.y * .5, wind.x || .01) + Math.sin(t * 3) * .05 * (1 + wind.force * 3)
    c.save(); c.translate(u, v - 63); c.rotate(a); art.rect(-20, -2, 40, 4, '#352536'); art.rect(-19, -1, 38, 2, '#c9503f'); c.fillStyle = '#352536'; c.beginPath(); c.moveTo(27, 0); c.lineTo(15, -7); c.lineTo(15, 7); c.fill(); c.fillStyle = '#e07a58'; c.beginPath(); c.moveTo(24, 0); c.lineTo(17, -4.5); c.lineTo(17, 4.5); c.fill()
    art.rect(-26, -7, 9, 14, '#352536'); art.rect(-25, -6, 7, 12, '#f0e6d4'); c.restore()
  },
  nw_wash: (E, u, v) => {
    // One glove is always missing.
    const { art, t } = E, y = k => v - 32 + Math.sin(k * Math.PI) * 4
    for (let n = 0; n < 12; n++) art.line(u - 9 + n * 5.5, y(n / 12), u - 9 + (n + 1) * 5.5, y((n + 1) / 12), '#8a7348', 1)
    ;[[2, '#d9584c'], [12, '#d9584c'], [25, '#4d86c4'], [35, '#4d86c4'], [48, '#e0a83c']].forEach(([x, hex], n) => { const s = sway(t, n) * 2.4, b = y((x + 9) / 66); art.rect(u + x - 1 + s * .3, b, 7, 4, '#352536'); art.rect(u + x + s * .3, b, 5, 3, '#f0e6d4'); art.rect(u + x - 1 + s, b + 3, 7, 7, '#352536'); art.rect(u + x + s, b + 3, 5, 6, hex); art.rect(u + x + 5 + s, b + 4, 3, 3, hex) })
  },
  nw_saw: (E, u, v) => {
    const row = E.row('north_saw'), ago = row?.ago ?? 9, { art } = E
    if (ago > 2.2) return
    const x = u + 12 + Math.sin(ago * 9) * 8, deep = Math.min(9, ago * 5)
    art.rect(x - 20, v - 27 + deep, 40, 5, '#4a5560'); art.rect(x - 20, v - 27 + deep, 40, 3, '#cfd9e0'); for (const s of [-24, 19]) art.rect(x + s, v - 29 + deep, 6, 7, '#a9744c')
    for (let n = 0; n < 7; n++) { const k = (ago * 1.7 + n / 7) % 1; art.rect(u + 12 + (n - 3) * 2 * (1 + k), v - 14 + k * k * 15, 2, 1.5, '#efd3a4') }
  },
  nw_logs: (E, u, v) => {
    const row = E.row('north_logs'), ago = row?.ago ?? 9
    if (ago > 1.8) return
    // One lifts an end only; two lift it all.
    const k = Math.sin(clamp(ago / 1.8, 0, 1) * Math.PI), { art, c } = E
    c.save(); c.translate(u + 58, v - 6); if (row.two) c.translate(0, -k * 9); else c.rotate(k * .13); c.translate(-u - 58, -v + 6)
    art.rect(u - 7, v - 13, 66, 14, '#352536'); art.rect(u - 6, v - 12, 64, 12, '#8d5f43'); art.rect(u - 6, v - 12, 64, 4, '#c08a5c'); art.oval(u + 59, v - 6, 6.6, 6.8, '#352536'); art.oval(u + 59, v - 6, 5.6, 5.8, '#dcb27c'); art.oval(u + 59, v - 6, 2.4, 2.6, '#a9744c'); c.restore()
  },
}
export const shedLive = (E, u, v) => { panes(E, 'north_shed', u, v); smoke(E, u + 38, v - 98, .9) }
export const homeLive = (E, u, v) => {
  panes(E, 'north_home', u, v); smoke(E, u + 28, v - 104, .9)
  if (E.dark > .05) { E.c.save(); E.c.globalAlpha *= Math.min(1, E.dark); E.art.oval(u, v - 66, 8, 8, '#ffd98a'); E.art.rect(u - 1, v - 74, 2, 16, '#c9a07a'); E.art.rect(u - 8, v - 67, 16, 2, '#c9a07a'); E.c.restore() }
}

// ---- The run ----
function sledges(E) {
  for (const [i] of E.row('north_sled')?.riders || []) {
    const p = E.trainers?.[i]
    if (!p) continue
    const [x, y] = p, { art, objects, t } = E
    objects.push([y - .4, () => E.sprite('nw_sled', 0, x, y + 4)])
    objects.push([y + .4, () => {
      E.sprite('nw_sled', 1, x, y + 5)
      for (let n = 0; n < 10; n++) { const k = (t * 2.6 + n / 10) % 1, s = n % 2 ? 1 : -1; art.oval(x + s * (10 + k * 17), y + 6 - Math.sin(k * 3) * 12, 3.4 - k * 2, 2.8 - k * 1.6, `rgba(255,255,255,${(.95 - k * .8).toFixed(2)})`) }
    }])
  }
}
// ---- The mine cart ----
const CART = [59 * TILE + 12, 16 * TILE + 20]
function cart(E) {
  const [x, y0] = CART, ago = E.row('north_cart')?.ago ?? 99
  if (!inView(E, x, y0 + 60)) return
  // Down in one go, a bang at the block, then slowly back by itself.
  const down = ago < 1.1 ? (ago / 1.1) ** 2 : ago < 2 ? 1 - Math.abs(Math.sin((ago - 1.1) * 5)) * .04 : ago < 6.5 ? 1 - (ago - 2) / 4.5 : 0, y = y0 + 6 + down * 74
  E.objects.push([y + 2, () => {
    E.sprite('nw_cart', 0, x + (ago < 1.1 ? Math.sin(ago * 60) * .6 : 0), y)
    const k = ago - 1.1
    if (k > 0 && k < 5) { const u = x - 14 - Math.min(1, k * 1.6) * 12, v = y0 + 92 - Math.sin(Math.min(1, k * 1.6) * Math.PI) * 20; E.art.oval(u, v, 4.6, 3.8, '#352536'); E.art.oval(u, v - .4, 3.6, 2.8, '#a87a5e'); E.art.rect(u - 1, v - 2, 2, 1, '#ffe08a') }
    if (k > 0 && k < .5) for (let n = 0; n < 6; n++) E.art.rect(x + Math.cos(n) * k * 50, y + 6 + Math.sin(n) * k * 26, 2, 2, '#ffe27a')
  }])
}
// ---- Voices over the gorge ----
const STONES = { north_echo_s: [612, 350, -1], north_echo_n: [612, 196, 1] }
function voices(E) {
  for (const [id, [x, y, way]] of Object.entries(STONES)) {
    const ago = E.row(id)?.ago ?? 99
    if (ago > 3.4 || !inView(E, x, y, 90, 170)) continue
    E.objects.push([9000, () => {
      const { c } = E
      for (let n = 0; n < 3; n++) for (const back of [0, 1]) {
        const k = (ago - n * .22 - back * 1.5) / 1.4
        if (k <= 0 || k >= 1) continue
        c.save(); c.globalAlpha = Math.sin(k * Math.PI) * (back ? .55 : .85); c.strokeStyle = '#eef8ff'; c.lineWidth = 2; c.beginPath()
        const from = back ? y + way * 150 : y - 24, to = back ? y - 24 : y + way * 150
        c.ellipse(x, from + (to - from) * k, 10 + (back ? 1 - k : k) * 26, 5 + (back ? 1 - k : k) * 9, 0, (back ? -way : way) > 0 ? .25 : Math.PI + .25, (back ? -way : way) > 0 ? Math.PI - .25 : Math.PI * 2 - .25); c.stroke(); c.restore()
      }
    }])
  }
}
// ---- Under the ice ----
let fish = null
function pond(E) {
  const mid = [50.5 * TILE, 39.6 * TILE]
  if (!inView(E, ...mid, 240, 180)) return
  E.objects.push([-2.6, () => {
    const { art, c, t } = E, looks = (E.row('north_ice')?.ago ?? 99) < 7, p = (E.people || []).find(q => Math.abs(q[0] - mid[0]) < 190 && Math.abs(q[1] - mid[1]) < 110)
    // It follows whoever walks on the ice, or swims its rounds.
    const to = looks ? [50.5 * TILE, 37.9 * TILE] : p ? [clamp(p[0], mid[0] - 120, mid[0] + 120), clamp(p[1] + 16, mid[1] - 34, mid[1] + 34)] : [mid[0] + Math.cos(t * .23) * 110, mid[1] + Math.sin(t * .31) * 30]
    fish ||= { x: to[0], y: to[1], t, a: 0 }
    const dt = clamp(t - fish.t, 0, .1), dx = to[0] - fish.x, dy = to[1] - fish.y, d = Math.hypot(dx, dy), s = Math.min(d, dt * 46)
    if (d > 3) { fish.x += dx / d * s; fish.y += dy / d * s; if (Math.abs(dx) > 2) fish.a = dx < 0 ? -1 : 1 }
    fish.t = t
    const f = fish.a < 0 ? -1 : 1, w = Math.sin(t * (d > 3 ? 6 : 2)) * 3
    c.save(); c.globalAlpha = .5; art.oval(fish.x, fish.y, 21, 7, '#2b5876'); art.oval(fish.x + f * 9, fish.y, 10, 6, '#2b5876'); c.fillStyle = '#2b5876'; c.beginPath(); c.moveTo(fish.x - f * 16, fish.y); c.lineTo(fish.x - f * 31, fish.y - 7 + w); c.lineTo(fish.x - f * 28, fish.y + 7 + w); c.fill()
    c.globalAlpha = .8; if (looks) { const o = E.t % 3 > .15 ? 1.6 : .4; for (const e of [-4, 4]) { art.oval(fish.x + e, fish.y - 1, 2.6, o + .8, '#fff4c8'); art.oval(fish.x + e, fish.y - 1, 1.2, o, '#1b2c3c') } } else art.oval(fish.x + f * 13, fish.y - 2, 1.2, 1.2, '#cfe9f4')
    c.restore()
  }])
}
// ---- Footprints ----
// The last eight seconds of everybody who walks through the snow.
const prints = [], last = new Map()
let trodden = null
export const ground = plan => { trodden = plan }
function steps(E) {
  const { t, art } = E
  while (prints.length && (t - prints[0][3] > 8 || t < prints[0][3])) prints.shift()
  for (const [n, p] of (E.people || []).entries()) {
    const old = last.get(n)
    if (!old || Math.hypot(p[0] - old[0], p[1] - old[1]) > 70) { last.set(n, [p[0], p[1], 1]); continue }
    const d = Math.hypot(p[0] - old[0], p[1] - old[1])
    if (d < 9) continue
    const s = old[2], kind = trodden?.[Math.floor(p[1] / TILE)]?.[Math.floor(p[0] / TILE)]
    if (kind === '.' || kind === undefined) prints.push([p[0] - (p[1] - old[1]) / d * s * 3, p[1] + (p[0] - old[0]) / d * s * 2 + 1, 0, t])
    if (prints.length > 60) prints.shift()
    last.set(n, [p[0], p[1], -s])
  }
  if (prints.length) E.objects.push([-2.7, () => { for (const [x, y, , at] of prints) { E.c.save(); E.c.globalAlpha *= clamp((8 - t + at) / 3, 0, 1) * .8; art.oval(x, y, 2.6, 1.9, '#9db4c8'); art.oval(x, y + .6, 1.9, 1.1, '#7f98b0'); E.c.restore() } }])
}
// ---- The snow in the pass ----
const PASS = [32 * TILE + 12, 5 * TILE - 2] // one can stand right in front of it
function pass(E) {
  const [x, y] = PASS, shut = !!E.row('north_pass_shut'), k = E.trip?.north?.step === 'walk' ? E.trip.north.walk : -1
  if (!inView(E, x, y, 80, 160)) return
  const open = !shut || k >= 20
  E.objects.push([open ? y - 90 : y - 1, () => E.sprite('nw_slide', open ? 1 : 0, x + (k > 18.7 && k < 20 ? Math.sin(E.t * 50) * 1.6 : 0), y)])
  if (k >= 20 && k < 21.6) E.objects.push([y + 40, () => {
    const a = k - 20
    for (let n = 0; n < 34; n++) { const s = Math.sin(n * 12.9) * 43758 % 1, r = Math.cos(n * 4.7) * 9731 % 1; E.art.oval(x + s * (24 + a * 74), y - 20 - Math.abs(r) * 70 - a * 46 + a * a * 74, 7 * (1 - a / 1.7) + 1, 6 * (1 - a / 1.7) + 1, n % 3 ? '#ffffff' : '#c3d5e4') }
  }])
}
// ---- The snow lamp and the round stone ----
function lamp(E) {
  const [x, y] = [8 * TILE + 12, 33 * TILE + 20]
  if (!inView(E, x, y)) return
  const row = E.row('north_lamp'), n = Math.min(5, row?.n ?? 0), { art, t } = E
  E.objects.push([y, () => {
    E.sprite('nw_snowlamp', n, x, y)
    if (n < 5) return
    art.glow(x, y - 11, 20 + (E.dark || 0) * 38 + Math.sin(t * 5) * 1.5, '#ffcf7a66')
    // One of those up in the air has seen it and goes round it.
    const a = t * .5
    E.wild('hoppip', x + Math.cos(a) * 34, y - 34 + Math.sin(a) * 9 + Math.sin(t * 2) * 3, Math.sin(a) > 0 ? 2 : 6, 'Idle', .56, t)
  }])
}
function geode(E) {
  const [x, y] = [54 * TILE + 12, 28 * TILE + 20]
  if (!inView(E, x, y)) return
  const row = E.row('north_geode'), n = Math.min(3, row?.n ?? 0), ago = row?.ago ?? 99, { art, t } = E
  E.objects.push([y, () => {
    E.sprite('nw_geode', n, x + (ago < .35 ? Math.sin(ago * 70) * 1.4 : 0), y)
    if (ago < .5) for (let k = 0; k < 7; k++) art.rect(x + Math.cos(k * .9) * ago * 50, y - 12 + Math.sin(k * .9) * ago * 30, 2, 2, n > 1 ? '#a8ecff' : '#c9d2da')
    if (n < 3) return
    art.glow(x, y - 9, 14 + (E.dark || 0) * 24, '#7fdcff55')
    for (let k = 0; k < 3; k++) { const f = (t * .5 + k / 3) % 1, h = Math.sin(f * Math.PI) * 2.4; art.rect(x - 11 + k * 10, y - 13 - k % 2 * 3 - h, 1, h * 2, '#ffffff'); art.rect(x - 11 + k * 10 - h, y - 13 - k % 2 * 3, h * 2, 1, '#ffffff') }
  }])
}
export function extras(E) { played = E.row; lamp(E); geode(E); steps(E); pond(E); pass(E); sledges(E); cart(E); voices(E); if (inView(E, 732, 900)) E.objects.push([37 * TILE + 20, () => E.sprite('nw_flower', 0, 30 * TILE + 12, 37 * TILE + 20)]) }

// ---- The evening of the story ----
// Gold while Mubo crosses the bridge, night while they eat, only around the bridge and the yard: further off the real
// hour goes on. After the last words it fades within five seconds.
let evening = -99
// The colours of the hour multiplied with blue snow would be grey: the snow stays pale, and north_wind_air.js lays the gold on it.
function hours(north, weather) {
  const [k] = lowSun(north, weather)
  return k ? { k: k * .8, sky: { k: k * .8, twilight: .3, night: 0 }, long: 1 + k * .8 } : null
}
export function sky(trip, [x, y], t) {
  const north = trip?.north
  if (!north) return null
  const story = north.step === 'walk' || north.step === 'soup'
  if (story) evening = t
  const fades = 1 - (t - evening) / 5
  if (!story && !(fades > 0)) return hours(north, trip.sky)
  const far = Math.hypot((x - 960) * .8, y - 210), near = 1 - clamp((far - 330) / 260, 0, 1), walk = north.step === 'walk' ? north.walk || 0 : 26 // seconds of it
  const k = near * clamp(walk / 4, 0, 1) * (story ? 1 : fades), dark = clamp((walk - 20) / 6, 0, 1)
  if (k < .02) return hours(north, trip.sky)
  const much = k * (.42 + dark * .4) // the rose of a full evening would make the snow pink
  return { k: much, sky: { k: much, twilight: 1 - dark * .6, night: dark * .62 }, long: 1 + k * (1 - dark) * .8 }
}
