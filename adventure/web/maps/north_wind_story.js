// North Wind Mountain: who stands where in the story, scene by scene.
import { onTop } from '../world/on_top.js'
import { faceNear } from '../world/watcher.js'
import { hang, posts, rope } from './north_wind_bridge.js'
import { fold, smith, tea } from './north_wind_homes.js'
import { breath } from './north_wind_houses.js'
import { DECK, DECK_BOTTOM, INK, PALE, PLANK, ROPE, SNOW, TILE, WOOD, at, clock, lerp, span } from './north_wind_kit.js'
import { call, flag, machamp, mateSize, mon, person, snowman } from './north_wind_people.js'

// ---- House by house ----
export const TANG_CALL = 7
function family(art, c, objects, north, t, ids, calls) {
  const { step } = north, done = step === 'done'
  if (step === 'walk' || step === 'soup') return
  const shout = t % TANG_CALL < 2.2 && !done
  {
    const [u, v] = done ? at(39, 8) : at(36, 16)
    objects.push([v, () => {
      // Usually stooped and rubbing his hands; when Xiaotang calls he straightens up and looks
      // across.
      const up = shout && step === 'gather'
      person(art, c, 'mubo', u, v, up ? 4 : faceNear(u, v, 70) ?? 0, { t, rub: !up && !done, lean: up ? 0 : .05, lift: up ? 1 : 0, bare: north.gone })
      if (calls.has('north_mubo')) onTop(c, () => call(art, u, v, t))
    }])
  }
  {
    const [u, v] = at(36, 8)
    objects.push([v, () => {
      const hop = done ? Math.max(0, Math.sin(t * 5)) * 2 : shout ? Math.abs(Math.sin(t * 9)) * 3 : 0
      person(art, c, 'tang', u, v, faceNear(u, v, 70) ?? 0, { t, lift: hop, wave: shout || step === 'rope' })
      if (shout && faceNear(u, v, 70) === null) for (let n = 0; n < 3; n++) art.line(u - 13 + n * 13, v + 5 + n % 2 * 2, u - 15 + n * 15, v + 10, '#fff6dccc', 1.6)
    }])
  }
  // A row of snowmen, one per day the bridge has been down. Once it stands, one more each day, and
  // two of the trainers after a day away.
  const count = Math.min(north.snowmen, 18)
  for (let n = 0; n < count; n++) {
    const x = 45.2 * TILE + n % 9 * 21, y = (n < 9 ? 7.1 : 8.2) * TILE
    objects.push([y, () => snowman(art, x, y, n)])
  }
}
function guests(art, c, objects, north, players) {
  if (north.step !== 'done' || north.day < 1) return
  players.forEach((p, i) => {
    const x = 54.6 * TILE + i * 26, y = 8.2 * TILE
    objects.push([y, () => {
      snowman(art, x, y, i + 1)
      // The snowmen wear this trainer's hair and hat.
      c.save(); c.beginPath(); c.rect(x - 14, y - 36, 28, 15.5); c.clip()
      art.hero(art.dressed(p.look, p.outfit, p.accessories), x, y - 4, 0, null, .95)
      c.restore()
    }])
  })
}
function hauler(art, c, objects, north, t, ids, calls) {
  const { step } = north, [u, v] = at(30, 15)
  if (step === 'walk' || step === 'soup' || step === 'done' && north.gone) return
  const flex = north.fx.find(e => e[1] === 'flex'), flexing = flex && clock('fx' + flex[0], flex[4], t) < 2.2
  let pose = 'idle', slide = 0
  if (step === 'gather' && !flexing) {
    if (north.mats.length === 3) pose = 'flex'
    else {
      // Pushes the beam, lets go to grab the rope, the beam slides, hugs it again.
      const k = t % 5.4
      slide = k < 2.4 ? k / 2.4 : k < 3.2 ? 1 - span(k, 2.6, 3.2) * 1.15 : -.15 + span(k, 3.8, 5.4) * .15
      pose = k < 2.4 ? 'push' : k < 3.7 ? 'flail' : 'push'
    }
  } else if (flexing) pose = 'flex'
  else if (step === 'bird') pose = 'flail'
  else if (step === 'beam') pose = Math.abs(north.beam?.[0] || 0) > .55 ? 'flail' : 'lift'
  else if (step === 'nail') pose = north.fx.some(e => e[1] === 'bonk' && clock('fx' + e[0], e[4], t) < 1) ? 'flail' : 'idle'
  if (step === 'gather') {
    // The beam reaches across onto the far edge.
    const y = v - 12 - slide * 26
    objects.push([v + 1, () => { art.line(u + 15, y + 8, u + 15, y - 62, INK, 11); art.line(u + 15, y + 8, u + 15, y - 62, '#8d5f43', 8); art.line(u + 13, y + 8, u + 13, y - 62, '#b98452', 2); art.oval(u + 15, y + 9, 5.5, 3.5, INK); art.oval(u + 15, y + 9, 4.4, 2.6, PALE) }])
  }
  objects.push([v, () => {
    machamp(art, c, ids, u, v, step === 'gather' || step === 'beam' || step === 'rope' ? 4 : 0, pose, t)
    if (pose === 'flail') for (let n = 0; n < 3; n++) { const k = (t * 1.6 + n / 3) % 1; art.oval(u - 14 + n * 14, v - 40 - k * 9, 1.6, 2.4, '#bfe8fa') }
    if (step === 'done') { art.rect(u - 26, v - 16, 13, 3, WOOD); art.rect(u - 26, v - 28, 3, 28, INK); art.rect(u - 25, v - 28, 1, 28, '#c69163'); art.rect(u - 15, v - 15, 2, 15, INK) }
    if (calls.has('bridge')) onTop(c, () => call(art, u, v - 6, t))
  }])
  // Borrowed things pile up beside the bridge.
  if (['gather', 'rope', 'bird'].includes(step)) {
    const [a, b] = at(27, 16)
    objects.push([b, () => {
      if (north.mats.includes('timber')) { for (const d of [0, 8]) { art.rect(a - 28, b - 7 - d * .6, 56, 7, INK); art.rect(a - 27, b - 6 - d * .6, 54, 5, '#a06a47'); art.rect(a - 27, b - 6 - d * .6, 54, 1.5, '#d9ab74') } }
      if (north.mats.includes('north_rope') && step === 'gather') { art.oval(a - 14, b - 14, 10, 6, '#6b563b'); art.oval(a - 14, b - 15, 8.5, 5, ROPE); art.oval(a - 14, b - 16, 4, 2, '#8d7434') }
      if (north.mats.includes('stone')) { art.rect(a + 6, b - 24, 16, 11, INK); art.rect(a + 7, b - 23, 14, 9, '#b98452'); for (let n = 0; n < 4; n++) art.rect(a + 8 + n * 3, b - 26, 2, 5, '#aeb9c4') }
    }])
  }
}
// Skarmory circles, steals the rope, lands on the path, and guards the nest on the post once
// reconciled.
function skarmory(art, c, objects, north, t, ids, calls) {
  const { step } = north, post = [34.4 * TILE, 14 * TILE + 8], nested = north.nest
  objects.push([post[1], () => {
    const [u, v] = post
    art.rect(u - 5, v - 46, 11, 47, INK); art.rect(u - 4, v - 45, 9, 45, WOOD); art.rect(u - 4, v - 45, 3, 45, '#a06a47')
    art.oval(u, v - 46, 15, 6, INK); art.oval(u, v - 47, 14, 5, nested ? '#b08a56' : '#8d7048')
    for (let n = 0; n < 9; n++) art.line(u - 13 + n * 3, v - 44, u - 15 + n * 3.6, v - 50 - n % 3, n % 2 ? '#c69163' : '#70503a', 1.4)
    if (nested) {
      hang(art, u - 13, v - 48, u + 13, v - 48, 4, 2)
      for (const [n, dx] of [[0, -7], [1, 1], [2, 8]]) mon(art, ids, 'skarmory', u + dx, v - 47 - Math.max(0, Math.sin(t * 7 + n * 2)) * 2, 0, 15, t + n)
    }
  }])
  if (step === 'bird') {
    const [u, v] = at(32, 19), flap = Math.sin(t * 6)
    objects.push([v, () => {
      hang(art, DECK + 31, DECK_BOTTOM - 8, u + 8, v - 14 + flap, 10, 2.4)
      art.oval(u, v + 1, 16, 5, '#3b516055')
      mon(art, ids, 'skarmory', u, v - Math.max(0, flap) * 2, 0, 46, t)
      if (calls.has('north_bird')) onTop(c, () => call(art, u, v - 12, t))
    }])
  } else if (nested && step !== 'walk') {
    const k = t % 9, away = k < 5 ? 0 : Math.sin((k - 5) / 4 * Math.PI)
    const u = post[0] + 24 + away * 130, v = post[1] - 40 - away * 46
    objects.push([post[1] + 1, () => mon(art, ids, 'skarmory', u, v + Math.sin(t * 8) * (away ? 2 : 0), k > 7 || k < 5 ? 2 : 6, 38, t, away ? 'Walk' : 'Idle')])
  }
}
export function sky(art, c, north, t, ids) {
  if (north.nest || north.step === 'bird') return
  const a = t * .5, u = DECK + 40 + Math.cos(a) * 170, v = 220 + Math.sin(a) * 62
  art.oval(u - 20, v + 74, 13, 4, '#20344755')
  mon(art, ids, 'skarmory', u, v + Math.sin(t * 5) * 2, Math.sin(a) > 0 ? 2 : 6, 40, t, 'Walk')
}
// Mubo crossing the bridge. The server supplies the time.
export const WALK = {
  mubo: [[0, 876, 396, 0], [2, 782, 350], [9, 780, 268], [11.6, 780, 268], [15.4, 780, 212], [17, 812, 200]],
  tang: [[0, 876, 204], [7.2, 876, 204], [8.4, 784, 212], [9.2, 780, 242], [11.6, 780, 242], [14.6, 772, 206], [17, 838, 198]],
  mon: [[0, 732, 372], [2.4, 770, 372], [9.4, 780, 318], [11.6, 780, 318], [15.6, 780, 244], [17, 780, 240]],
}
export function track(rows, k) {
  const n = Math.max(1, rows.findIndex(r => r[0] > k)), [a, b] = rows.at(-1)[0] <= k ? [rows.at(-1), rows.at(-1)] : [rows[n - 1], rows[n]]
  const p = a === b ? 1 : span(k, a[0], b[0]), dx = b[1] - a[1], dy = b[2] - a[2]
  return [lerp(a[1], b[1], p), lerp(a[2], b[2], p), Math.hypot(dx, dy) > 3, Math.abs(dx) > Math.abs(dy) ? dx > 0 ? 6 : 2 : dy < 0 ? 4 : 0]
}
function crossing(art, c, objects, k, t, ids) {
  const [a, b, go, f] = track(WALK.mubo, k), [u, v, run, g] = track(WALK.tang, k), [x, y, walk, h] = track(WALK.mon, k)
  const proud = k > 15.6
  objects.push([b, () => person(art, c, 'mubo', a, b, k > 9 && k < 11.6 ? 4 : f, { t, step: go ? t * 5 : null, lean: .04 })])
  objects.push([v, () => person(art, c, 'tang', u, v, k > 9.1 && k < 11.6 ? 0 : k < 7.2 ? 0 : g, { t, step: run ? t * 13 : null, lift: k > 9 && k < 11 ? Math.abs(Math.sin(t * 8)) * 5 : 0, wave: k < 7.2 || k > 9 && k < 11.2 })])
  objects.push([y, () => machamp(art, c, ids, x, y, proud ? 0 : h, proud ? 'flex' : walk ? 'guard' : k > 9 ? 'idle' : 'guard', t)])
  for (let n = 0; n < 9; n++) { const p = 45.2 * TILE + n * 21; objects.push([7.1 * TILE, () => snowman(art, p, 7.1 * TILE, n)]) }
  objects.push([8.2 * TILE, () => snowman(art, 45.2 * TILE, 8.2 * TILE, 9)])
}
// Hot soup at the tea stall: all three households came.
function supper(art, c, objects, north, t, ids, calls) {
  const y = 35 * TILE - 4, x0 = 23.4 * TILE, x1 = 28.2 * TILE
  const sit = [['mubo', 23.6, 33.9, 0], ['tang', 24.4, 33.9, 0], ['nuan', 25.3, 33.7, 0], ['qiu', 26.3, 33.9, 0], ['tie', 27.2, 33.9, 0]]
  sit.forEach(([who, i, j, face], n) => objects.push([j * TILE + 12, () => person(art, c, who, i * TILE + 12, j * TILE + 12, face, { t, cane: false, lift: Math.max(0, Math.sin(t * 2.4 + n * 1.7)) * 1.6, wave: who === 'tang' && t % 6 < 1.4, ladle: who === 'nuan' })]))
  objects.push([y + 6, () => {
    // An Aron under the table, gnawing on a spoon.
    for (const x of [x0 + 5, x1 - 9]) { art.rect(x, y - 4, 5, 15, INK); art.rect(x + 1, y - 4, 3, 14, WOOD) }
    mon(art, ids, 'aron', 26.7 * TILE, y + 11, 0, 21, t); art.rect(26.7 * TILE - 11, y + 2 + Math.sin(t * 18), 9, 2, '#dfe6ec')
    art.rect(x0, y - 13, x1 - x0, 11, INK); art.rect(x0 + 1, y - 12, x1 - x0 - 2, 7, PALE); art.rect(x0 + 1, y - 5, x1 - x0 - 2, 2, PLANK)
    for (let n = 0; n < 7; n++) {
      const a = x0 + 10 + n * 16
      art.oval(a, y - 9, 5, 2.6, INK); art.oval(a, y - 10, 4.4, 2, '#fff4e0'); art.oval(a, y - 10, 3, 1.2, '#e59a4a')
      for (let k = 0; k < 2; k++) { const p = (t * .5 + n * .3 + k / 2) % 1; art.oval(a + Math.sin(p * 6 + n) * 2, y - 13 - p * 13, 2 + p * 2, 2, p > .6 ? '#ffffff22' : '#ffffff55') }
    }
  }])
  objects.push([35.4 * TILE, () => { machamp(art, c, ids, 22.4 * TILE, 35.4 * TILE, 6, 'idle', t); if (calls.has('north_soup')) onTop(c, () => call(art, 22.4 * TILE, 35.4 * TILE - 6, t)) }])
  for (let n = 0; n < 3; n++) { const a = t * .9 + n * 2.1; objects.push([36.5 * TILE, () => mon(art, ids, 'hoppip', 26 * TILE + Math.cos(a) * 66, 32.2 * TILE + Math.sin(a) * 9, Math.floor(t * 3 + n) % 8, 21, t + n)]) }
  objects.push([y + 1, () => { for (const x of [x0 - 12, x1 + 8]) art.glow(x, y - 40, 46, '#ffb85a55') }])
}
function carving(art, objects, t) {
  // The old bridge post with a lighthouse carved into it.
  const [u, v] = at(30, 8)
  objects.push([v - 6, () => {
    art.oval(u, v - 5, 9, 3, '#5c778566'); art.rect(u - 8, v - 38, 16, 33, INK); art.rect(u - 7, v - 37, 14, 32, '#8d5f43'); art.rect(u - 7, v - 37, 4, 32, '#ab7a55'); art.rect(u - 9, v - 41, 18, 5, SNOW)
    art.rect(u - 1, v - 25, 4, 11, '#e9d3ae'); art.rect(u - 2, v - 29, 6, 4, '#e9d3ae'); art.rect(u, v - 32, 2, 3, '#e9d3ae'); art.line(u + 4, v - 28, u + 7, v - 30, '#e9d3ae', 1); art.rect(u - 5, v - 12, 10, 1, '#e9d3ae'); art.rect(u - 5, v - 10, 7, 1, '#e9d3ae')
    if (Math.sin(t * 1.4) > .8) art.glow(u + 1, v - 28, 9, '#ffe89a88')
  }])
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
  if (sees(24, 3, 62, 20)) family(art, c, objects, north, t, ids, calls)
  guests(art, c, objects, north, players)
  hauler(art, c, objects, north, t, ids, calls)
  if (north.step === 'walk') crossing(art, c, objects, clock('walk', north.walk, t), t, ids)
  if (north.step === 'soup') supper(art, c, objects, north, t, ids, calls)
  objects.push([DECK_BOTTOM + 3, () => posts(art, DECK_BOTTOM + 3)])
  if (north.rope) objects.push([DECK_BOTTOM + 30, () => rope(art, north, t)])
  carving(art, objects, t)
  skarmory(art, c, objects, north, t, ids, calls)
  if (sees(9, 12, 33, 24)) fold(art, c, objects, north, t, ids, calls)
  if (sees(40, 14, 58, 37)) smith(art, c, objects, north, t, ids, calls)
  if (sees(3, 25, 34, 42)) tea(art, c, objects, north, t, ids, calls)
  breath(art, objects, view, t)
  objects.push([DECK_BOTTOM + 4, () => flag(art, c, DECK - 31, DECK_BOTTOM - 26, 24, ['#4d86c4', '#e8f0f6'], t)])
  if (north.helper) {
    const [, form, x, y, act] = north.helper
    const shut = north.fx.find(e => e[1] === 'gate'), jump = act === 'build' || shut && clock('fx' + shut[0], shut[4], t) < .7
    objects.push([y, () => { art.oval(x, y + 1, 9, 3, '#5c778566'); art.sprite(ids[form], x, y - (jump ? Math.abs(Math.sin(t * 9)) * 6 : 0), act === 'gate' ? 6 : 0, 'Idle', mateSize(art, ids[form]), t, false, true) }])
  }
}

// Lit at night: stall lanterns, smithy fire, the long table on soup night.
export function lights(trip) {
  if (!trip?.north) return []
  const out = [{ x: 24.5 * TILE - 24, y: 30.6 * TILE, r: 54, color: '#ffb85a' }, { x: 26.7 * TILE + 18, y: 30.6 * TILE, r: 54, color: '#ffb85a' }, { x: 51.3 * TILE, y: 16.3 * TILE, r: 62, color: '#ff9a4a' }]
  if (trip.north.step === 'soup') for (const n of [0, 1, 2]) out.push({ x: (23.6 + n * 2) * TILE, y: 34 * TILE, r: 78, color: '#ffc98a' })
  return out
}
