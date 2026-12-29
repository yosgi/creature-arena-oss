// North Wind Mountain: who stands where in the story, scene by scene. Where the six people are and what they do comes from
// the server (stories/north_folk.py), and so does what is to be seen at the bridge (stories/north_stage.py).
import { picture } from '../map_detail.js'
import { onTop } from '../world/on_top.js'
import { faceNear } from '../world/watcher.js'
import { hang, posts, rope } from './north_wind_bridge.js'
import { fold, smith, tea } from './north_wind_homes.js'
import { DECK, DECK_BOTTOM, DECK_TOP, INK, PALE, ROPE, TILE, WOOD, at, clamp, clock, ease, lerp, span } from './north_wind_kit.js'
import { call, flag, machamp, mateSize, mon, person } from './north_wind_people.js'

// ---- The six people ----
const WHO = { north_mubo: 'mubo', north_tang: 'tang', north_rope: 'qiu', stone: 'tie', timber: 'nuan', north_mom: 'mom' }
const night = minutes => { const h = (minutes ?? 720) / 60; return h < 6.3 || h > 18.2 }
function folk(art, c, objects, north, t, calls, minutes) {
  const crying = north.cry && clock('cry' + north.cry[0], north.cry[1], t) < 3.4, waits = !['walk', 'soup', 'done'].includes(north.step)
  for (const [key, x, y, look, moving, doing, talking] of north.folk) {
    const who = WHO[key], o = { t, step: moving ? t * (who === 'tang' ? 12 : 6) : null }
    let [u, v] = ease(key, x, y, t), face = moving || talking ? look : faceNear(u, v, 70) ?? look
    if (who === 'mubo') {
      Object.assign(o, { bare: north.choice === 'go', rub: doing === 'wait' && !crying, lean: doing === 'wait' ? .05 : 0, carve: doing === 'carve', cane: doing !== 'carve' && doing !== 'supper' })
      // When she calls he straightens up and looks across.
      if (crying && doing === 'wait') { face = 4; Object.assign(o, { lift: 1, lean: 0 }) }
    } else if (who === 'tang') {
      const calls_ = crying && !moving
      Object.assign(o, { wave: calls_ || north.step === 'rope' && !moving, lift: calls_ ? Math.abs(Math.sin(t * 9)) * 3 : 0, low: doing === 'snow' && !moving && faceNear(u, v, 70) === null && t % 7 < 4 ? 'crouch' : null })
      if (calls_) face = 0
    } else if (who === 'qiu') o.lift = doing === 'sheep' || waits && !north.mats.includes('north_rope') && t % 3 < .8 ? Math.abs(Math.sin(t * 8)) * (doing === 'sheep' ? 0 : 2) : 0
    else if (who === 'tie') o.hammer = doing === 'forge' && !moving
    else if (who === 'nuan') Object.assign(o, { ladle: doing === 'tea' || doing === 'wait' || doing === 'supper', lean: Math.sin(t * 1.4) * .03 })
    // He tries at once how it feels to be carried.
    const carried = who === 'mubo' && north.step === 'soup' && north.choice === 'stay' && ease('ride', ...at(...north.machamp), t)
    if (carried) { u = carried[0]; v = carried[1] - 1; face = 0; Object.assign(o, { cane: false, lean: 0, lift: 21 + Math.sin(t * 3) * .8 }) }
    else if (doing === 'supper' && !moving) Object.assign(o, { lift: Math.max(0, Math.sin(t * 2.4 + u)) * 1.4, wave: who === 'tang' && t % 6 < 1.4 })
    o.lamp = night(minutes) && (waits || moving) && who !== 'nuan'
    objects.push([v, () => { person(art, c, who, u, v, face, o); if (calls.has(key)) onTop(c, () => call(art, u, v, t)) }])
  }
}
// ---- The row of snowmen ----
// One for each day the bridge has been down, from the wind gap towards the house. The biggest, which the two rolled
// together, stands nearest to the bridge; later ones look out between the others.
const ROW = 7 * TILE + 19, place = n => n === 10 ? [923, ROW + 1] : n < 10 ? [1099 - n * 17.4, ROW] : [1090 - (n - 11) % 8 * 17.4, ROW - 13]
function snowmen(art, c, objects, north, t, players) {
  const roll = north.step === 'walk' ? clock('walk', north.walk, t) : -1, count = Math.min(roll > 25 ? 11 : north.snowmen, 19), ours = north.step === 'done' && north.day > 0
  for (let n = 0; n < count; n++) {
    const [x, y] = place(n), kind = n === 10 ? 10 : n === 0 && north.short ? 11 : n === 2 && north.shines ? 12 : n % 7
    objects.push([y, () => {
      const wobble = n === 0 && north.short ? 0 : kind === 12 ? 0 : Math.sin(t * .8 + n) * .2
      picture(c, 'nw_man', x + wobble, y, kind)
      if (kind === 12) { art.glow(x, y - 12, 19 + Math.sin(t * 1.3) * 3, '#a9e6ff88'); if (Math.sin(t * 2.1) > .7) { art.rect(x + 3, y - 23, 1, 5, '#ffffff'); art.rect(x + 1, y - 21, 5, 1, '#ffffff') } }
      const p = ours && n < 2 && players[1 - n]
      // The two at the end wear the hair and hat of the trainers.
      if (p) { c.save(); c.beginPath(); c.rect(x - 14, y - 36, 28, 15.5); c.clip(); art.hero(art.dressed(p.look, p.outfit, p.accessories), x, y - 4, 0, null, .95); c.restore() }
    }])
  }
  // The eleventh: a ball that grows on its way, then the head on top.
  if (roll > 22 && roll <= 25) {
    const k = span(roll, 22, 24.2), [x, y] = place(10), u = lerp(x - 34, x, k), r = 4 + k * 7
    objects.push([y, () => {
      art.oval(u, y + 1, r + 2, 3, '#8fa9c066'); art.oval(u, y - r + 1, r + 1, r + 1, '#7f98b0'); art.oval(u, y - r + 1, r, r, '#c9d9e6'); art.oval(u - 1.5, y - r - 1, r - 2, r - 2.4, '#f2f8fb')
      art.line(u - 4, y - r - 3 + Math.sin(roll * 9) * 2, u + 3, y - r + 2 + Math.cos(roll * 9) * 2, '#c3d5e4', 1)
      if (roll > 24.2) { const q = span(roll, 24.2, 24.8); art.oval(u, y - 2 * r - 6 - (1 - q) * 16, 7.6, 7.6, '#7f98b0'); art.oval(u, y - 2 * r - 6 - (1 - q) * 16, 6.8, 6.8, '#f2f8fb') }
    }])
  }
}
// What somebody has built on the southern rim today: from a ball of snow to a neighbour for the others.
function southMan(art, c, objects, n) {
  if (!n) return
  const [u, v] = [41 * TILE + 12, 14 * TILE + 15]
  objects.push([v, () => {
    if (n >= 5) return picture(c, 'nw_man', u, v, 4)
    art.oval(u, v + 1, 10, 3, '#8fa9c066'); art.oval(u, v - 6, 8.6, 8, '#7f98b0'); art.oval(u, v - 6, 7.6, 7, '#c9d9e6'); art.oval(u - 1, v - 7, 6.2, 5.6, '#f2f8fb')
    if (n > 1) { art.oval(u, v - 18, 6.6, 6.4, '#7f98b0'); art.oval(u, v - 18, 5.6, 5.4, '#c9d9e6'); art.oval(u - .8, v - 18.6, 4.6, 4.4, '#f2f8fb') }
    if (n > 2) { art.rect(u - 3, v - 20, 2, 2, INK); art.rect(u + 2, v - 20, 2, 2, INK) }
    if (n > 3) art.rect(u, v - 18, 5, 2, '#ef8a3a')
  }])
}
// ---- Machamp and the bridge head ----
function log(art, u, y) { art.line(u + 15, y + 8, u + 15, y - 62, INK, 11); art.line(u + 15, y + 8, u + 15, y - 62, '#8d5f43', 8); art.line(u + 13, y + 8, u + 13, y - 62, '#b98452', 2); art.oval(u + 15, y + 9, 5.5, 3.5, INK); art.oval(u + 15, y + 9, 4.4, 2.6, PALE) }
const POST = [34.4 * TILE, 14 * TILE + 8]
function hauler(art, c, objects, north, t, ids, calls) {
  const { step } = north, showing = north.show?.[0], away = north.away?.includes('bridge')
  if (step === 'walk' || step === 'done' && north.gone || away) return pile(art, objects, north)
  let [u, v] = ease('machamp', ...at(...north.machamp), t), face = ['gather', 'beam', 'rope'].includes(step) ? 4 : 0, pose = 'idle', slide = null
  const flex = north.fx.find(e => e[1] === 'flex'), flexing = flex && clock('fx' + flex[0], flex[4], t) < 2.2
  if (step === 'gather') {
    if (flexing || north.mats.length === 3 && showing !== 'look') pose = 'flex'
    else {
      // Pushes the beam, lets go to grab the rope, the beam slides, hugs it again. When somebody comes to see, from
      // the beginning.
      const k = (showing === 'look' ? clock('look', north.show[1], t) : t) % 5.4
      slide = k < 2.4 ? k / 2.4 : k < 3.2 ? 1 - span(k, 2.6, 3.2) * 1.15 : -.15 + span(k, 3.8, 5.4) * .15
      pose = k < 2.4 ? 'push' : k < 3.7 ? 'flail' : 'push'
    }
  } else if (flexing || step === 'soup' && north.choice === 'go') pose = 'flex' // proud of the scarf
  else if (step === 'bird') pose = 'flail'
  else if (showing === 'nest') {
    // It scratches its head, walks to the post, and coil after coil goes up into the nest.
    const k = clock('nest', north.show[1], t), go = span(k, 2, 3.6) * (1 - span(k, 7.9, 9))
    u = lerp(u, POST[0] - 24, go); v = lerp(v, POST[1] + 12, go)
    pose = k > 2 && k < 3.6 || k > 7.9 ? 'walk' : 'idle'; face = k > 7.9 ? 2 : k > 2 ? k > 3.6 ? 5 : 6 : 0
  } else if (step === 'beam') pose = Math.abs(north.beam?.[0] || 0) > .55 ? 'flail' : 'lift'
  else if (step === 'nail') pose = north.fx.some(e => e[1] === 'bonk' && clock('fx' + e[0], e[4], t) < 1) ? 'flail' : 'idle'
  if (slide !== null) objects.push([v + 1, () => log(art, u, v - 12 - slide * 26)])
  objects.push([v, () => {
    machamp(art, c, ids, u, v, face, pose, t, north.choice === 'go')
    if (pose === 'flail') for (let n = 0; n < 3; n++) { const k = (t * 1.6 + n / 3) % 1; art.oval(u - 14 + n * 14, v - 40 - k * 9, 1.6, 2.4, '#bfe8fa') }
    if (step === 'done') { art.rect(u - 26, v - 16, 13, 3, WOOD); art.rect(u - 26, v - 28, 3, 28, INK); art.rect(u - 25, v - 28, 1, 28, '#c69163'); art.rect(u - 15, v - 15, 2, 15, INK) }
    if (calls.has('bridge')) onTop(c, () => call(art, u, v - 6, t))
  }])
  pile(art, objects, north)
}
// Borrowed things pile up beside the bridge.
function pile(art, objects, north) {
  if (!['gather', 'rope', 'bird'].includes(north.step)) return
  const [a, b] = at(27, 15)
  objects.push([b, () => {
    if (north.mats.includes('timber')) { for (const d of [0, 8]) { art.rect(a - 28, b - 7 - d * .6, 56, 7, INK); art.rect(a - 27, b - 6 - d * .6, 54, 5, '#a06a47'); art.rect(a - 27, b - 6 - d * .6, 54, 1.5, '#d9ab74') } }
    if (north.mats.includes('north_rope') && north.step === 'gather') { art.oval(a - 14, b - 14, 10, 6, '#6b563b'); art.oval(a - 14, b - 15, 8.5, 5, ROPE); art.oval(a - 14, b - 16, 4, 2, '#8d7434') }
    if (north.mats.includes('stone')) { art.rect(a + 6, b - 24, 16, 11, INK); art.rect(a + 7, b - 23, 14, 9, '#b98452'); for (let n = 0; n < 4; n++) art.rect(a + 8 + n * 3, b - 26, 2, 5, '#aeb9c4') }
  }])
}
// ---- Skarmory ----
function chicks(art, ids, u, v, t, up) { for (const [n, dx] of [[0, -7], [1, 1], [2, 8]]) mon(art, ids, 'skarmory', u + dx, v - 47 + (1 - up) * 5 - Math.max(0, Math.sin(t * 7 + n * 2)) * 2 * up, 0, 15, t + n) }
function skarmory(art, c, objects, north, t, ids, calls) {
  const { step } = north, [u, v] = POST, showing = north.show?.[0] === 'nest', k = showing ? clock('nest', north.show[1], t) : north.nest ? 99 : -1
  const full = north.nest || k > 6.4
  objects.push([v, () => {
    art.oval(u, v + 1, 9, 3, '#5c778566')
    art.rect(u - 5, v - 46, 11, 47, INK); art.rect(u - 4, v - 45, 9, 45, WOOD); art.rect(u - 4, v - 45, 3, 45, '#a06a47'); art.rect(u - 5, v - 2, 11, 3, '#eef6fa')
    if (step !== 'gather') chicks(art, ids, u, v, t, full ? 1 : 0)
    art.oval(u, v - 45, 15, 6, INK); art.oval(u, v - 46, 14, 5, full ? '#b08a56' : '#8d7048')
    for (let n = 0; n < 9; n++) art.line(u - 13 + n * 3, v - 43, u - 15 + n * 3.6, v - 48 - n % 3, n % 2 ? '#c69163' : '#70503a', 1.4)
    if (full) for (const d of [0, 3]) hang(art, u - 14, v - 47 + d, u + 14, v - 47 + d, 4, 2)
    // Ring after ring of the rest of the rope hops up from Machamp's feet.
    if (k > 3.7 && k < 6.6) for (let n = 0; n < 5; n++) { const q = span(k, 3.7 + n * .45, 4.5 + n * .45); if (q > 0 && q < 1) { const a = lerp(u - 22, u, q), b = lerp(v + 8, v - 47, q) - Math.sin(q * Math.PI) * 20; art.oval(a, b, 8, 4.4, '#5b4630'); art.oval(a, b, 6.8, 3.5, ROPE); art.oval(a, b, 4, 1.8, '#7a6243') } }
    // A gust, and a twig falls out.
    if (k > .8 && k < 2.2) { const q = k - .8; art.line(u + 12 + q * 9, v - 46 + q * q * 24, u + 20 + q * 9, v - 43 + q * q * 24, '#70503a', 2) }
  }])
  if (step === 'bird') {
    // It comes down out of the sky with one end of the rope in its beak, and stands on it.
    const [a, b] = at(32, 19), late = north.since < 3 ? clock('swoop', north.since, t) : 9, q = clamp(late / .9, 0, 1), x = lerp(a + 210, a, q), y = lerp(b - 250, b, q * q), flap = Math.sin(t * 6)
    objects.push([b, () => {
      if (q > .3) hang(art, DECK + 31, DECK_BOTTOM - 8, x + 8, y - 14 + flap, 10 + (1 - q) * 30, 2.4)
      art.oval(a, b + 1, 16 * q, 5 * q, '#3b516055')
      mon(art, ids, 'skarmory', x, y - Math.max(0, flap) * 2, q < 1 ? 1 : 0, 46, t, q < 1 ? 'Walk' : 'Idle')
      if (calls.has('north_bird')) onTop(c, () => call(art, x, y - 12, t))
    }])
  } else if (showing && !north.nest) {
    const [a, b] = at(32, 19), q = span(k, 0, 1.5), bow = k > 7 && k < 8 ? 5 : 0
    objects.push([v + 1, () => mon(art, ids, 'skarmory', lerp(a, u + 24, q) + Math.sin(q * Math.PI) * 40 - bow, lerp(b, v - 40, q) - Math.sin(q * Math.PI) * 24 + bow, q < 1 ? 5 : 2, 40, t, q < 1 ? 'Walk' : 'Idle')])
  } else if (north.nest && step !== 'walk') {
    const n = t % 9, away = n < 5 ? 0 : Math.sin((n - 5) / 4 * Math.PI)
    objects.push([v + 1, () => mon(art, ids, 'skarmory', u + 24 + away * 130, v - 40 - away * 46 + Math.sin(t * 8) * (away ? 2 : 0), n > 7 || n < 5 ? 2 : 6, 38, t, away ? 'Walk' : 'Idle')])
  }
}
// While the nest is not finished it flies its rounds with a twig in its beak, and its shadow slides over the snow.
export function sky(art, c, north, t, ids) {
  if (north.nest || north.step === 'bird' || north.show?.[0] === 'nest') return
  const a = t * .5, u = DECK + 40 + Math.cos(a) * 170, v = 220 + Math.sin(a) * 62, right = Math.sin(a) > 0
  art.oval(u - 20, v + 74, 13, 4, '#20344755')
  mon(art, ids, 'skarmory', u, v + Math.sin(t * 5) * 2, right ? 2 : 6, 40, t, 'Walk')
  art.line(u + (right ? -20 : 20), v - 20, u + (right ? -10 : 10), v - 17, '#80503a', 2)
}
// ---- Nobody goes first ----
// Mubo crosses the bridge: [seconds, x, y, face while he stands]. Two steps, a halt; Machamp keeps one step behind and
// halts when he does. The server supplies the time, 26 seconds.
export const WALK = {
  mubo: [[0, 876, 420, 4], [3, 876, 420, 4], [5.6, 786, 372, 4], [6.6, 780, 340, 4], [7.1, 780, 340, 4], [8, 780, 314, 4], [8.6, 780, 314, 4], [9.5, 780, 290, 4], [10.3, 780, 290, 4], [11.9, 780, 250, 4], [17.6, 780, 250, 4], [19.2, 786, 204, 4], [20.2, 806, 160, 0], [23, 918, 156, 0], [26, 924, 156, 0]],
  tang: [[0, 852, 204, 0], [9, 852, 204, 0], [9.9, 784, 204, 0], [10.4, 780, 222, 0], [17, 780, 222, 0], [17.9, 772, 196, 0], [18.8, 806, 160, 0], [21.4, 944, 156, 0], [26, 948, 156, 0]],
  mon: [[0, 732, 372, 4], [4.6, 732, 372, 4], [6.9, 776, 372, 4], [7.4, 776, 372, 4], [8.3, 780, 348, 4], [9, 780, 348, 4], [9.8, 780, 326, 4], [10.8, 780, 326, 4], [12.3, 780, 290, 4], [18.4, 780, 290, 4], [19.4, 780, 210, 4], [20, 780, 150, 4], [22.6, 780, 150, 0], [24.6, 732, 180, 0]],
}
export function track(rows, k) {
  const n = Math.max(1, rows.findIndex(r => r[0] > k)), [a, b] = rows.at(-1)[0] <= k ? [rows.at(-1), rows.at(-1)] : [rows[n - 1], rows[n]]
  const p = a === b ? 1 : span(k, a[0], b[0]), dx = b[1] - a[1], dy = b[2] - a[2], go = Math.hypot(dx, dy) > 3
  return [lerp(a[1], b[1], p), lerp(a[2], b[2], p), go, !go ? a[3] : Math.abs(dx) > Math.abs(dy) ? dx > 0 ? 6 : 2 : dy < 0 ? 4 : 0]
}
function crossing(art, c, objects, k, t, ids, rest) {
  // The server chooses a place where nobody stands.
  const mon = rest ? [...WALK.mon.slice(0, -1), [24.6, rest[0] * TILE + 12, rest[1] * TILE + 12, 0]] : WALK.mon
  const [a, b, go, f] = track(WALK.mubo, k), [u, v, run, g] = track(WALK.tang, k), [x, y, walk, h] = track(mon, k)
  // Three pushes with the shoulder, the third breaks the snow in the pass; then it is proud.
  const push = k > 19.6 && k < 20.3 ? Math.abs(Math.sin((k - 19.6) * 13)) * 9 : 0, proud = k > 20.8 && k < 22.6
  objects.push([b, () => person(art, c, 'mubo', a, b, f, { t, step: go ? t * 5 : null, lean: .04 })])
  objects.push([v, () => person(art, c, 'tang', u, v, k > 12 && k < 17 && t % 2 < 1 ? 0 : g, { t, step: run ? t * 13 : null, lift: k > 12 && k < 14 ? Math.abs(Math.sin(t * 8)) * 5 : 0, wave: k < 9 || k > 12 && k < 14.6 })])
  objects.push([y, () => machamp(art, c, ids, x, y - push, h, proud ? 'flex' : walk ? 'walk' : 'idle', t)])
}
// ---- Hot soup in the yard ----
let served = -9
const faded = (objects, c, alpha) => ({ push: (...rows) => objects.push(...rows.map(([v, draw]) => [v, () => { c.save(); c.globalAlpha = alpha; draw(); c.restore() }])) })
function supper(art, c, objects, t, ids, calls) {
  const x = 45 * TILE + 12, y = 5 * TILE + 20
  objects.push([y - 6, () => {
    picture(c, 'nw_table', x, y)
    // Aron under the table, gnawing on a spoon.
    c.save(); c.beginPath(); c.rect(x - 8, y - 9, 62, 14); c.clip(); mon(art, ids, 'aron', x + 28, y + 3, 0, 19, t); c.restore(); art.rect(x + 14, y - 4 + Math.sin(t * 18), 9, 2, '#dfe6ec')
    for (const [n, a] of [-9, 2, 24, 41, 52].entries()) for (let k = 0; k < 2; k++) { const p = (t * .5 + n * .3 + k / 2) % 1; art.oval(x + a + Math.sin(p * 6 + n) * 2, y - 20 - (n === 2 ? 8 : 0) - p * 13, 2 + p * 2, 2, p > .6 ? '#ffffff22' : '#ffffff66') }
    for (const a of [-13, 61]) { art.rect(x + a - 2, y - 30, 5, 8, INK); art.rect(x + a - 1, y - 29, 3, 6, '#ffd98a'); art.glow(x + a, y - 26, 26, '#ffb85a3a') }
  }])
  if (calls.has('north_soup')) objects.push([y + 30, () => onTop(c, () => call(art, x + 24, y - 34, t))])
  for (let n = 0; n < 3; n++) { const a = t * .9 + n * 2.1; objects.push([a % 6.283 < 3.14 ? y + 4 : y - 60, () => mon(art, ids, 'hoppip', x + 24 + Math.cos(a) * 62, y - 80 + Math.sin(a) * 7, Math.floor(t * 3 + n) % 8, 21, t + n)]) }
}
function carving(art, c, objects, t) {
  const [u, v] = at(29, 8)
  objects.push([v - 6, () => { picture(c, 'nw_post', u, v - 4); if (Math.sin(t * 1.4) > .8) art.glow(u + 1, v - 36, 10, '#ffe89a88') }])
}
// The stump between Mubo's shed and the fold: arms have worn it smooth, and one day it gives in.
function stump(art, c, objects, north, t) {
  const [u, v] = [27 * TILE + 12, 17 * TILE + 18], busy = north.arms !== undefined && !north.stool
  objects.push([v - 4, () => { picture(c, 'nw_stump', u + (busy ? Math.sin(t * 31) * .7 : 0), v, north.stool ? 1 : 0); if (busy) for (let n = 0; n < 4; n++) { const k = (t * 1.4 + n / 4) % 1; art.rect(u - 9 + n * 6, v - 20 - k * 9, 2, 2, '#e8d2a4') } }])
}

// Everyone and everything in the story goes into objects, sorted by y. Called by life.landmarks per
// camera.
export function landmarks(art, c, objects, trip, view, t, ids, players = []) {
  const north = trip.north
  if (!north) return
  // Skip households out of view (tile coordinates with a margin).
  const sees = (x0, y0, x1, y1) => view.x < x1 * TILE && view.x + view.w > x0 * TILE && view.y < y1 * TILE && view.y + view.h > y0 * TILE
  // talk.js sets talking during dialogue close-ups: no markers then.
  const calls = new Set(art.talking ? [] : trip.spots.filter(s => s.call).map(s => s.id))
  folk(art, c, objects, north, t, calls, north.minutes)
  if (sees(36, 4, 48, 10)) snowmen(art, c, objects, north, t, players)
  if (sees(24, 2, 50, 22)) {
    hauler(art, c, objects, north, t, ids, calls)
    if (north.step === 'walk') crossing(art, c, objects, clock('walk', north.walk, t), t, ids, north.rest)
    if (north.step === 'soup') served = t
    const left = 1 - (t - served) / 1.2 // cleared away once the last words are read
    if (left > 0) supper(art, c, left < 1 ? faded(objects, c, left) : objects, t, ids, calls)
    objects.push([DECK_BOTTOM + 3, () => posts(art, DECK_BOTTOM + 3)])
    if (north.rope) objects.push([DECK_BOTTOM + 30, () => rope(art, north, t)])
    carving(art, c, objects, t); stump(art, c, objects, north, t); southMan(art, c, objects, north.man)
    skarmory(art, c, objects, north, t, ids, calls)
    objects.push([DECK_BOTTOM + 4, () => flag(art, c, DECK - 31, DECK_BOTTOM - 26, 24, ['#4d86c4', '#e8f0f6'], t)])
  }
  if (sees(9, 12, 33, 24)) fold(art, c, objects, north, t, ids, calls)
  if (sees(40, 14, 58, 37)) smith(art, c, objects, north, t, ids, calls)
  if (sees(3, 25, 34, 42)) tea(art, c, objects, north, t, ids, calls)
  if (north.helper) {
    const [, form, x, y, act] = north.helper
    const shut = north.fx.find(e => e[1] === 'gate'), jump = act === 'build' || shut && clock('fx' + shut[0], shut[4], t) < .7
    objects.push([y, () => { art.oval(x, y + 1, 9, 3, '#5c778566'); art.sprite(ids[form], x, y - (jump ? Math.abs(Math.sin(t * 9)) * 6 : 0), act === 'gate' ? 6 : 0, 'Idle', mateSize(art, ids[form]), t, false, true) }])
  }
}

// Lit at night: whoever waits has a lamp, the long table, the lamp on the bridge head, the shining snowman.
export function lights(trip) {
  const north = trip?.north
  if (!north) return []
  const out = [{ x: DECK - 31, y: DECK_BOTTOM - 22, r: 48, color: '#ffc98a' }, { x: DECK + 31, y: DECK_TOP - 16, r: 40, color: '#ffc98a' }]
  if (!['walk', 'soup', 'done'].includes(north.step)) for (const [key, x, y] of north.folk) if (key !== 'timber') out.push({ x: x + 10, y: y - 8, r: 44, color: '#ffd58a' })
  if (north.step === 'soup') for (const n of [0, 1]) out.push({ x: (45.3 + n * 2.3) * TILE, y: 5 * TILE + 2, r: 46, color: '#ffc98a' })
  if (north.lit?.includes('north_lamp')) out.push({ x: 8 * TILE + 12, y: 33 * TILE + 8, r: 78, color: '#ffcf7a' })
  if (north.lit?.includes('north_geode')) out.push({ x: 54 * TILE + 12, y: 28 * TILE + 10, r: 44, color: '#8fdcff' })
  if (north.shines) out.push({ x: place(2)[0], y: ROW - 12, r: 34, color: '#a9e6ff' })
  return out
}

