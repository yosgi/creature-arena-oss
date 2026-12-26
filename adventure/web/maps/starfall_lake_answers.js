// What answers at Starfall Lake when somebody touches it: bottles that swing and light up, the weir that lets the
// water go, frogs that leap into their pond one by one, and the star on the platform, which shines softly at night.
// How long ago a thing was used comes from the server (`ago` in PLAY rows), so both screens show the same.
import { clamp } from './pix.js'
import { BOTTLES } from './starfall_lake_props.js'
import { ears, playsHere } from '../world/ear.js'

const T = 24, ago = (E, id) => E.row(id)?.ago ?? 99
const inView = ({ view }, x, y, w, h) => x + w > view.x && x < view.x + view.w && y + h > view.y && y < view.y + view.h

// ---- Bottles ----
// For each of the four lines in turn: the order in which the bottles ring, from the one that is touched.
const NEAR = [[0, 5, 1, 4, 3, 2, 6], [4, 3, 1, 2, 0, 6, 5], [2, 6, 3, 4, 1, 0, 5], [5, 0, 1, 4, 3, 2, 6]]
const LIT = ['#2fa8e0', '#35c878', '#ff9436', '#b04ef0', '#3f86ff', '#c8dc2e', '#ff5a72'] // their light, stronger than the glass
export function bottles(E, u, v) {
  const { art, c, t } = E, row = E.row('lake_bottles'), since = row?.ago ?? 99, turn = ((row?.n || 0) % 4 + 4) % 4
  BOTTLES.forEach(([x, y, hue], n) => {
    const age = since - NEAR[turn].indexOf(n) * .16, rings = age > 0 && age < 4.5 ? (1 - age / 4.5) ** 1.5 : 0
    const lean = Math.sin(t * 1.1 + n * 1.7) * .05 + Math.sin(age * 8.5) * .55 * rings
    c.save(); c.translate(u + x + .5, v + y); c.rotate(lean)
    if (rings > .02) art.glow(0, 15, 14 + rings * 20, LIT[n])
    art.rect(-.5, 0, 1, 7, '#8a7248'); art.rect(-2.5, 5, 5, 6, '#33404a'); art.rect(-4.5, 9, 9, 14, '#33404a')
    art.rect(-1.5, 6, 3, 5, hue); art.rect(-3.5, 10, 7, 12, rings > .05 ? LIT[n] : hue); art.rect(-3.5, 10, 2, 10, '#ffffffa0'); art.rect(1.5, 12, 2, 9, '#1a283430')
    if (rings > .02) { art.oval(0, 16, 2 + rings * 1.5, 3 + rings * 3, '#fffbe0') }
    c.restore()
    if (rings > .05) E.shine?.push({ x: u + x, y: v + y + 15, r: 18 + rings * 34, color: LIT[n], strength: Math.min(1, rings * 1.5) })
  })
}

// ---- The weir ----
// Its two gates (cells 41 and 42, row 32) go up, the water shoots through and runs down the channel under the bridge.
const GATE = [41 * T, 32 * T], OPEN = 7.5, RUN = 115
function weir(E) {
  const age = ago(E, 'lake_sluice'), [x, y] = GATE
  if (age > OPEN + 3.5 || !inView(E, x, y - 20, 48, 15 * T)) return
  const { art, c, t } = E, up = clamp(Math.min(age * 1.4, (OPEN - age) * 1.1), 0, 1), front = clamp((age - .5) * RUN, 0, 14 * T), back = clamp((age - OPEN + .3) * RUN * 1.3, 0, 14 * T)
  E.objects.push([-2, () => {
    c.save()
    if (up > 0) for (const a of [6, 27]) {
      const lift = Math.round(up * 11)
      art.rect(x + a, y + 4, 15, 20, '#dff4f8'); for (let k = 0; k < 7; k++) art.rect(x + a + (k * 5 + 1) % 14, y + 4 + ((t * 70 + k * 11) % 18), 2, 5, k % 3 ? '#8fcbe0' : '#ffffff')
      art.rect(x + a, y + 3 - lift, 15, 10, '#54483e'); for (let k = 0; k < 3; k++) art.rect(x + a + 1 + k * 5, y + 3 - lift, 4, 9, k % 2 ? '#9a8672' : '#ab967f'); art.rect(x + a, y + 6 - lift, 15, 2, '#5d6668'); art.rect(x + a + 6, y - 6 - lift, 3, 9, '#7d6a58')
    }
    // Foam in the channel: it starts at the gate, and the last of it drifts away once the gates are down.
    c.beginPath(); c.rect(x, y + 24, 48, 48); c.rect(x, y + 5 * T, 48, 10 * T); c.clip()
    for (let k = 0; k < 130; k++) {
      const p = ((k * 47.3 + t * RUN) % (14 * T)), a = (k * 29.7) % 38, thick = 1 - p / (14 * T) * .55
      if (p > front || p < back) continue
      c.globalAlpha = .85 * thick
      art.rect(x + 5 + a + Math.sin(p / 17 + k) * 2.5, y + 24 + p, 2 + k % 3, 7 + k % 4 * 4, k % 4 ? '#c9ecf5' : '#ffffff')
    }
    if (front < 14 * T && front > 0) for (let k = 0; k < 9; k++) { c.globalAlpha = .9; art.oval(x + 5 + k * 5, y + 24 + front + Math.sin(t * 14 + k * 2) * 3, 4, 3, '#ffffff') }
    c.restore()
  }])
}

// ---- The frogs ----
// [leaf x, leaf y, where it lands, colour]; in map pixels.
const FROGS = [[1086, 938, 1094, 960, '#7fae4a'], [1092, 1002, 1076, 980, '#93a84c'], [1158, 936, 1140, 956, '#6fa35c'], [1182, 972, 1160, 986, '#8fb556'], [1144, 1012, 1160, 996, '#7a9c48']]
const NEXT = .32, HOP = .42, UNDER = 1.6, BACK = 15
let first = -99 // when the first of them leapt; whoever comes again meanwhile finds them in the water
function frog({ art }, x, y, hex, flip, puffs) {
  const d = flip ? -1 : 1
  art.oval(x, y, 6, 3.8, '#2f4028'); art.oval(x, y - .6, 5, 3.2, hex); art.oval(x + 3 * d, y - 3.4, 3.6, 3, '#2f4028'); art.oval(x + 3 * d, y - 3.2, 2.8, 2.4, hex)
  for (const k of [1, 5]) { art.oval(x + k * d, y - 6, 1.7, 1.7, '#2f4028'); art.rect(x + k * d - .6, y - 6.6, 1.4, 1.4, '#ffe58a') }
  if (puffs > 0) art.oval(x + 5 * d, y - 1, 1 + puffs * 2.4, 1 + puffs * 2, '#e6e8a8')
}
function frogs(E) {
  if (!inView(E, 1040, 900, 190, 140)) return
  const { art, c, t } = E, since = ago(E, 'lake_frogs'), at = t - since
  if (since < 40 && at - first > BACK) first = at
  const calls = E.dark > .4 || E.wet > .2
  E.objects.push([-1, () => FROGS.forEach(([x, y, a, b, hex], n) => {
    const age = t - first - n * NEXT, back = BACK - 4 + n * .45
    // The leaf dips when the frog leaves it.
    const dip = age > 0 && age < .8 ? Math.sin(age * 16) * 1.6 * (1 - age / .8) : 0
    art.oval(x, y + 2 + dip, 11, 5.5, '#2f6a4a'); art.oval(x, y + 1 + dip, 10, 4.8, '#5fa363'); art.rect(x + 2, y + dip, 9, 1, '#2f6a4a')
    if (n % 2) { art.oval(x - 7, y - 1 + dip, 3, 2.4, '#f3d3e0'); art.oval(x - 7, y - 1.6 + dip, 1.4, 1.2, '#ffe9a0') }
    if (age < 0 || age > back + HOP) return frog(E, x, y - 1, hex, a < x, calls ? Math.max(0, Math.sin(t * 3.1 + n * 2.3) - .5) * 2 : 0)
    if (age < HOP || age > back) { const q = age < HOP ? age / HOP : 1 - (age - back) / HOP; return frog(E, x + (a - x) * q, y - 1 + (b - y) * q - Math.sin(q * Math.PI) * 19, hex, a < x, 0) }
    c.save()
    const s = age - HOP
    if (s < .5) for (let k = 0; k < 7; k++) { const w = k / 7 * 6.283; c.globalAlpha = 1 - s * 2; art.rect(a + Math.cos(w) * s * 26, b - Math.sin(s * 6.28) * 13 + Math.sin(w) * s * 8, 2, 2, '#f2fcff') }
    c.strokeStyle = '#e6f8ff'
    for (let k = 0; k < 3; k++) { const r = s - k * .28; if (r > 0 && r < 1.5) { c.globalAlpha = .8 * (1 - r / 1.5); c.lineWidth = 1.4; c.beginPath(); c.ellipse(a, b, 3 + r * 14, 1.6 + r * 7, 0, 0, 7); c.stroke() } }
    c.restore()
    // Two eyes come up again and look.
    if (s > UNDER) { const up = clamp((s - UNDER) * 3, 0, 1) * 3; for (const k of [-2.5, 2.5]) { art.oval(a + k, b - up, 1.9, 1.8, hex); if (t % 3.7 > .15) art.rect(a + k - .7, b - up - .8, 1.5, 1.5, '#ffe58a') } art.rect(a - 5, b + .6, 10, 1, '#d6f0f866') }
  })])
}

// ---- The star on the platform ----
// By day it is inlaid wood (STAR in starfall_lake_ground.js); at night its rays hold a little light, like the lake.
const STAR = [32 * T + 12, 25 * T, 58]
function star(E) {
  const [x, y, r] = STAR, k = clamp(E.dark, 0, 1)
  if (k < .05 || !inView(E, x - 70, y - 66, 140, 132)) return
  const { art, c, t } = E, breath = .82 + .18 * Math.sin(t * .8)
  E.objects.push([-2, () => {
    c.save(); c.globalAlpha *= k * breath * .85
    for (let n = 0; n < 7; n++) {
      const a = n / 7 * 6.283, dx = Math.sin(a), dy = -Math.cos(a) / 1.12, u = x + dx * r, v = y + dy * r
      c.fillStyle = n % 2 ? '#dfeaff' : '#fff3cf'
      c.beginPath(); c.moveTo(u, v); c.lineTo(x + dy * 5, y - dx * 4.5); c.lineTo(x - dy * 5, y + dx * 4.5); c.fill()
      const spark = .5 + .5 * Math.sin(t * 1.7 + n * 2.4)
      art.rect(Math.round(u) - 1, Math.round(v) - 1, 3, 3, '#fffdf0'); art.rect(Math.round(u - 1 - spark * 3), Math.round(v), 3 + Math.round(spark * 6), 1, '#fffdf0'); art.rect(Math.round(u), Math.round(v - 1 - spark * 3), 1, 3 + Math.round(spark * 6), '#fffdf0')
    }
    c.strokeStyle = '#a9c8ff'; c.lineWidth = 1.6; c.beginPath(); c.ellipse(x, y, r + 4.5, (r + 4.5) / 1.12, 0, 0, 7); c.stroke()
    c.restore()
  }])
  E.shine?.push({ x, y, r: 104, color: '#b9cdff', strength: k * .62 * breath })
}
export function answers(E) { weir(E); frogs(E); star(E) }

// What one hears of it, for the page that plays the sounds: [thing, seconds after the touch, cue, how].
const CUES = [
  ...[0, .22, .42].map((s, n) => ['lake_bottles', s, 'shopBell', { pitch: [0, 5, 9][n], volume: .55 - n * .12 }]),
  ['lake_sluice', .1, 'door', { pitch: -4, volume: .8 }], ['lake_sluice', .7, 'swim', { pitch: -6, volume: 1 }], ['lake_sluice', 2, 'swim', { pitch: -9, volume: .8 }], ['lake_sluice', 3.6, 'swim', { pitch: -7, volume: .6 }],
  ...FROGS.map((_, n) => ['lake_frogs', n * NEXT + HOP, 'splash', { pitch: 7 - n % 3 * 2, volume: .5 }]),
]
const PLACE = { lake_bottles: [1260, 70], lake_sluice: [1008, 790], lake_frogs: [1128, 970] }, FAR = 360 // nobody hears it from further away
const heard = new Map()
// Each cue once for every touch.
export function answerCues(state, me) {
  const out = [], play = state.scene.play, plays = playsHere(state, me), near = ears(state, me).map(p => p.pos)
  CUES.forEach(([id, after, cue, how], n) => {
    const row = play?.find(q => q.id === id), late = (row?.ago ?? 99) - after
    if (late < 0) heard.delete(n)
    else if (late < 1 && !heard.has(n)) { heard.set(n, 1); const loud = 1.25 - Math.min(...near.map(([x, y]) => Math.hypot(x - PLACE[id][0], y - PLACE[id][1]))) / FAR; if (plays && loud > .05) out.push([cue, { ...how, volume: how.volume * Math.min(1, loud) }]) }
  })
  return out
}
