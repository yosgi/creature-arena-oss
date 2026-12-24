// Easter egg 4, a partner carries Xiaodou's letter to the sea (stories/ranch_eggs.py): the letter from
// hand to beak, the flight, and the view that goes along. ranch_people.js calls all of it.
import { mouth } from '../world/mouth.js'
import { personScale } from '../world/place_size.js'

const { atan2, cos, max, min, PI, round, sin } = Math
const INK = '#4b3328', SKIN = '#f3c39b'
const clamp = (v, a = 0, b = 1) => max(a, min(b, v)), mix = (a, b, k) => a + (b - a) * k, soft = k => k * k * (3 - 2 * k)
// Seconds into the flight: off the ground, once round the child, away, into the clouds; then the view
// comes down to the child again.
const OFF = .5, ROUND = 3, GONE = 6.3, DOWN = 7.5, OVER = 9.6
const HIGH = 285 // pixels above the ground when it is out of sight

const sceneOf = trip => trip?.eggs?.scene?.cast?.kid && trip.eggs.scene.cast
const letterOf = trip => (trip?.eggs?.props || []).find(row => row[0] === 'letter_bird.letter')
const bodyOf = (art, key, size) => { const b = art.imgs[key + 'Idle']?.bounds; return (b ? clamp(34 / max(b.width, b.height), .72, .95) : .9) * (size || 1) }

function paper({ rect, line }, x, y, k = 1) {
  if (k < .45) return rect(x - 1, y - 1, 2, 2, '#fff6dc')
  const w = max(2, round(4 * k)), h = max(1, round(3 * k)), u = round(x), v = round(y)
  rect(u - w - 1, v - h - 1, w * 2 + 2, h * 2 + 2, INK); rect(u - w, v - h, w * 2, h * 2, '#fff6dc')
  if (k > .8) { line(u - w, v - h, u, v, '#c9a878', 1); line(u + w, v - h, u, v, '#c9a878', 1); rect(u - 1, v, 2, 2, '#e2574c') }
}
function arm({ line, oval }, x, y, a, b, color) {
  line(x, y, a, b, INK, 4); line(x, y, a, b, color, 2.4); oval(a, b, 2, 2, INK); oval(a, b, 1.3, 1.3, SKIN)
}

// ---- Before it leaves ----
let given = { id: 0, state: '', t: 0 }
const beakOf = (art, ids, a) => { const m = mouth(art, ids[a.form], a.form), s = bodyOf(art, ids[a.form], a.scale), d = a.face === 6 ? -1 : 1; return m && [a.at[0] + m[0] * s * d, a.at[1] + m[1] * s] }
export function handing(art, c, objects, trip, ids, t) {
  const cast = sceneOf(trip), row = letterOf(trip), act = trip.ranch.acts.bird
  if (!cast || !row || act) return
  const id = trip.eggs.scene.id, { kid, partner } = cast
  if (given.id !== id || given.state !== row[3]) given = { id, state: row[3], t }
  const [x, y] = kid.at, k = personScale('farm_kid'), sleeve = sleeveOf(art, kid), hand = [x + 11, y - 13 * k - 1]
  const beak = partner && beakOf(art, ids, partner), go = row[3] === 'beak' ? soft(clamp((t - given.t) / .5)) : 0
  const at = go && beak ? [mix(hand[0], beak[0], go), mix(hand[1], beak[1] + 1, go)] : hand, reach = 1 - soft(clamp((t - given.t - .5) * 3)) * +(go > 0)
  objects.push([max(y, partner?.at[1] || 0) + 1, () => {
    if (reach > 0) arm(art, x + 4, y - 14 * k, mix(x + 5, hand[0] - 3, reach), mix(y - 7, hand[1] + 1, reach), sleeve)
    paper(art, at[0], at[1])
  }])
}
const sleeveOf = (art, kid) => art.wearColors?.(art.dressed(kid.look, kid.outfit || '', {}))?.shirt || '#8a6a48'

// ---- In the air ----
// Those whose sprite keeps its wings folded open them here: [wing, tips of the feathers].
const FOLDED = {
  pidgey: ['#a8713e', '#f2dfae'], pidgeotto: ['#a8713e', '#f2dfae'], pidgeot: ['#b5763c', '#f6e3a8'], spearow: ['#a8543a', '#e9b9a0'],
  farfetchd: ['#8d6239', '#d9b98a'], murkrow: ['#39477e', '#6d7dbb'], natu: ['#5fa845', '#e2574c'], xatu: ['#f4f4ea', '#e2574c'],
  clockowl: ['#34406f', '#6877ab'], nestkeeper: ['#7fa0b8', '#cfe0ea'], stormcrest: ['#d9a53c', '#3b3440'], strawcaw: ['#3b3440', '#d9b04a'],
  tapwren: ['#7a5136', '#b98a63'], voltfinch: ['#e0b13e', '#fbe9a0'], thundrel: ['#8b8f9c', '#d8dbe2'], togetic: ['#f4f4ea', '#c9d6e4'], origrane: ['#f1e8dc', '#e2a79b'],
}
// One wing from the shoulder (x, y): beat -1 (down) to 1 (up), away: it is the one behind the body.
function wing(c, [body, tips], x, y, d, beat, away) {
  c.save(); c.translate(x, y); c.scale(d, 1); c.rotate(-beat * .75 - (away ? .35 : 0))
  for (const [grow, main, end] of [[1.2, INK, INK], [0, body, tips]]) {
    c.lineCap = 'round'
    for (const [a, len] of [[.62, 11], [.38, 15], [.16, 18], [-.04, 20]]) { c.strokeStyle = end; c.lineWidth = 3.6 + grow * 2; c.beginPath(); c.moveTo(-2, 0); c.lineTo(-Math.cos(a) * len, Math.sin(a) * len); c.stroke() }
    for (const [a, len] of [[.62, 8], [.38, 11], [.16, 14], [-.04, 16]]) { c.strokeStyle = main; c.lineWidth = 4 + grow * 2; c.beginPath(); c.moveTo(0, 0); c.lineTo(-Math.cos(a) * len, Math.sin(a) * len); c.stroke() }
  }
  c.restore()
}
// Where it is s seconds after it left the place (x, y): over which point of the ground, how high, how large.
export function flying(s, x, y) {
  const up = soft(clamp((s - .25) / .25)) * 9
  if (s < OFF) return { x, y, h: up, size: 1 }
  const k = clamp((s - OFF) / (ROUND - OFF)), a = k * 2 * PI, wide = mix(24, 44, soft(k))
  const out = clamp((s - ROUND) / (GONE - ROUND)), gone = out * out * (2 - out)
  return { x: x - 24 + cos(a) * wide + gone * 150, y: y - sin(a) * 13 - out * 8, h: 9 + soft(k) * 72 + (HIGH - 81) * mix(out, soft(out), .5), size: (1 + sin(k * PI) * .1) * mix(1, .24, out) }
}
const over = f => [f.x, f.y - f.h]
export function flight(art, c, objects, act, now, t, ids, cast) {
  const s = now - act.at, [x, y] = act.spot, key = ids[act.form]
  if (s < 0 || s > OVER + 1) return
  const f = flying(s, x, y), [u, v] = over(f), [p, q] = over(flying(s + .06, x, y))
  if (s < GONE) {
    const turn = s < OFF ? 6 : (8 + round(atan2(u - p, q - v) * 4 / PI)) % 8, size = bodyOf(art, key, act.size) * f.size, thin = clamp((GONE - s) * 1.6)
    // Its shadow stays on the ground, smaller and paler the higher it is.
    objects.push([-1, () => art.oval(f.x, f.y, max(2, 10 * f.size), max(1, 3 * f.size), '#182739' + Math.round(80 * clamp(1 - f.h / 230)).toString(16).padStart(2, '0'))])
    objects.push([f.h > 14 ? 9000 : f.y, () => {
      if (s > .25 && s < .9) for (const d of [-1, 1]) for (let n = 0; n < 3; n++) { const k = (s - .25) / .65; art.oval(x + d * (6 + k * (13 + n * 6)), y - n * 2 * k, 3.4 * (1 - k) + .5, 2.2 * (1 - k) + .4, '#f4ecd2cc') }
      c.save(); c.globalAlpha *= thin
      const crouch = s < .25 ? sin(s / .25 * PI) * .16 : 0, low = v + (s > OFF ? sin(t * 9) * 1.5 * f.size : 0)
      // Seen from the side it lies on the air: head forward, feet behind.
      const b = art.imgs[key + 'Idle']?.bounds, tall = (b?.height || 24) * size, air = clamp((s - .3) * 3), d = turn === 0 || turn === 4 ? 0 : turn < 4 ? -1 : 1
      const beat = sin(t * (s < 1.2 ? 24 : 15)), dress = FOLDED[act.form]
      c.translate(u, low); c.scale(1 + crouch * .5, 1 - crouch); c.translate(0, -tall * .5); c.rotate(d * air * (dress ? .5 : .16)); c.translate(-u, tall * .5 - low)
      const spread = side => { c.save(); c.translate(u, low - tall * .52); c.scale(size, size * air); wing(c, dress, side && !d ? side * 5 : -d * 2, 0, d || -side, beat, side < 0 && !!d); c.restore() }
      if (dress && air) d ? spread(-1) : (spread(-1), spread(1))
      if (art.imgs[key + 'Walk']?.bounds) art.sprite(key, u, low, turn, 'Idle', size, t, !!act.shiny, true)
      const m = mouth(art, key, act.form)
      // Seen from behind it hides the letter.
      if (m && turn !== 4) paper(art, u - m[0] * size * d * (turn % 2 ? .75 : 1), low + m[1] * size + 1, f.size)
      if (dress && air && d) spread(1)
      c.restore()
    }])
  }
  haze(art, c, objects, s, [u, v])
  clouds(art, c, objects, s, over(flying(GONE, x, y)), t)
  if (cast?.kid && s < OVER) watching(art, objects, cast.kid, s, t)
}
// High up the ground turns pale and blue, so that the small bird stays easy to follow.
function haze(art, c, objects, s, [x, y]) {
  const k = soft(clamp((s - 3.2) / 2)) * (1 - soft(clamp((s - GONE) / 1.1)))
  if (!k) return
  objects.push([8999, () => {
    const g = c.createRadialGradient(x, y, 20, x, y, 380)
    g.addColorStop(0, '#cfeafb'); g.addColorStop(.55, '#bfe0f6d0'); g.addColorStop(1, '#bfe0f600')
    c.save(); c.globalAlpha = k * .72; c.fillStyle = g; c.fillRect(x - 380, y - 380, 760, 760); c.restore()
  }])
}
// A few small clouds drift in where it is lost from sight.
function clouds(art, c, objects, s, [x, y], t) {
  const k = soft(clamp((s - 3.6) / 1.4)) * (1 - soft(clamp((s - DOWN) / 1.2)))
  if (!k) return
  objects.push([9001, () => {
    c.save()
    for (const [dx, dy, r, a] of [[-46, 17, .8, .75], [8, -3, 1.25, .92], [62, 13, .9, .7], [-84, -14, .6, .6]]) {
      const u = x + dx + (s - GONE) * 5 * r, v = y + dy + sin(t * .6 + dx) * 1.5
      c.globalAlpha = k * a
      for (const [p, q, w, h] of [[0, 3, 23, 6], [-11, -1, 10, 7], [2, -5, 13, 10], [14, 0, 9, 6]]) art.oval(u + p * r, v + q * r + 2, w * r, h * r, '#cfe2ee')
      for (const [p, q, w, h] of [[0, 3, 22, 5], [-11, -1, 9, 6], [2, -5, 12, 9], [14, 0, 8, 5]]) art.oval(u + p * r, v + q * r, w * r, h * r, '#ffffff')
    }
    c.restore()
  }])
}
// The child waves with both arms while it circles, then holds a hand over the eyes and looks after it.
function watching(art, objects, kid, s, t) {
  if (kid.walk) return
  const [x, y] = kid.at, k = personScale('farm_kid'), top = y - 14 * k, sleeve = sleeveOf(art, kid)
  objects.push([y + .5, () => {
    if (s < ROUND - .2) for (const d of [-1, 1]) arm(art, x + d * 5, top, x + d * (9 + sin(t * 10 + d) * 3), top - 11, sleeve)
    // The elbow points forward, the hand lies on the brim, and the face stays free.
    else if (s < OVER - .3) { art.line(x + 2, top + 1, x + 11, top - 2, INK, 4); art.line(x + 2, top + 1, x + 11, top - 2, sleeve, 2.4); arm(art, x + 11, top - 2, x + 7, top - 10, sleeve) }
  }])
}

// ---- The view ----
// What the camera should show: the two on the lawn, then the flight, and the child again. Null when
// nothing goes on.
export function gaze(trip, now) {
  const act = trip?.ranch?.acts?.bird, s = act ? now - act.at : -1
  if (act && s < OVER) {
    const [x, y] = act.spot, stage = [x - 12, y - 24], bird = over(flying(min(s, GONE), x, y)), to = soft(clamp((s - 1.8) / 1.6)) * (1 - soft(clamp((s - GONE - .2) / (DOWN - GONE))))
    return [mix(stage[0], bird[0], to), mix(stage[1], bird[1], to)]
  }
  const cast = !act && letterOf(trip) && sceneOf(trip)
  return cast ? [cast.kid.at[0] + 12, cast.kid.at[1] - 24] : null
}
