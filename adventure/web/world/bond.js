// The two trainers with each other, on the map: what they say in bubbles over their heads, a shared
// meal, high fives, gifts, pokes and the flag of a race. Everything follows the state from the
// server (activities/bond.py), so every view shows the same.
import { tr, language } from '../i18n.js'
import { edgeArrow } from '../signs.js'
import { oneScreen, playsHere, running } from './ear.js'
import { blocked, due, nearer, sees, split, clearest, covers, held, hold, keepFree, mine, speaking, speaks, taken } from './labels.js'

const INK = '#253342', PAPER = '#fffaf0'
const HEARTS = ['#ff6f8e', '#ff9db0']
const PARTY = ['#ffd84d', '#ff8d6b', '#7fd6ff', '#9be28c', '#ffffff']
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
export const bondOf = s => s.scene?.trip?.bond || null

// ---- Bubbles ----
// Text broken into rows of about equal length, once per text and size.
const cut = new Map()
const WIDE = /[\u3000-\u9fff\uff00-\uffef]/
const WORDS = /[a-z0-9\u00c0-\u024f'’-]+ ?|[^]/giu // Chinese breaks anywhere, a foreign word in it does not
export function rowsOf(c, text, size, most) {
  const key = size + '|' + text
  const old = cut.get(key)
  if (old) return old
  c.font = '600 ' + size + 'px system-ui'
  const parts = WIDE.test(text) ? text.match(WORDS) || [] : text.match(/[^ ]* |[^ ]+$/g) || []
  const whole = c.measureText(text).width, want = Math.max(size * 4, whole / Math.ceil(whole / most))
  const rows = ['']
  let width = 0
  parts.forEach((part, i) => {
    const w = c.measureText(part).width, left = parts.length - i
    // A row never starts with a closing mark.
    if (width && width + w > want + size * .5 && left > 1 && !/^[，。；！？、…～：」』）]/.test(part)) { rows.push(''); width = 0 }
    rows[rows.length - 1] += part
    width += w
  })
  const out = { rows: rows.map(r => r.trim()), w: 0 }
  out.w = Math.max(...out.rows.map(r => c.measureText(r).width))
  if (cut.size > 120) cut.clear()
  cut.set(key, out)
  return out
}
const seen = new Map()
function age(key, t) {
  if (!seen.has(key)) {
    if (seen.size > 60) seen.clear()
    seen.set(key, t)
  }
  return t - seen.get(key)
}
// side: -1 the box lies to the left of the tail, 1 to the right, 0 in the middle, so that the
// bubbles of two trainers beside each other never overlap. feet: where the speaker stands; when
// there is no room above their head, the bubble goes below them and a third value is true.
// avoid: rectangles [x0, y0, x1, y1] to stay clear of (labels.js). The bubble slides along as far as
// its tail reaches, then goes above what is in the way, then to the other side of the speaker. Below
// it stays right at the feet, or its tail would point at whatever is in between.
export function placeBubble(x, y, w, h, side, view, feet, avoid = []) {
  const lean = side < 0 ? w - 13 : side > 0 ? 13 : w / 2, right = Math.max(view.x + 4, view.x + view.w - w - 4), left = clamp(x - lean, view.x + 4, right)
  const above = Math.max(view.y + 4, y - h - 6), fits = top => top + h + 4 < view.y + view.h, under = feet !== undefined && fits(feet + 10)
  const below = under && y - h - 6 < view.y + 4
  if (!avoid.length) return below ? [left, feet + 10, true] : [left, above]
  const lefts = [left, ...avoid.flatMap(r => [r[0] - w - 4, r[2] + 4]).filter(q => q >= Math.max(view.x + 4, x - w + 9) && q <= Math.min(right, x - 9)).sort((a, b) => Math.abs(a - left) - Math.abs(b - left))]
  const lower = under ? [feet + 10, ...[18, 26].map(q => feet + q).filter(fits)] : []
  const upper = [above, ...avoid.map(r => r[1] - h - 9).filter(q => q < above && q > above - 58 && q >= view.y + 4).sort((a, b) => b - a)]
  const tops = below ? [...lower, ...upper] : [...upper, ...lower]
  const [u, v] = clearest(w, h, tops.flatMap(top => lefts.map(q => [q, top])), avoid)
  return v > above ? [u, v, true] : [u, v]
}
// The place this bubble had, while nothing covers it and it is still on the picture.
function again(key, x, y, w, h, view, avoid) {
  const p = held(key), left = p && x + p.dx, top = p && y + p.dy
  const free = p && left >= view.x && left + w <= view.x + view.w && top >= view.y && top + h <= view.y + view.h && !blocked(left, top, w, h, avoid)
  return free ? [left, top, p.more] : null
}
export function boxOf(c, text, size) {
  const { rows, w } = rowsOf(c, text, size, size * (WIDE.test(text) ? 11.5 : 16)), step = Math.round(size * 1.35)
  return { rows, step, w: Math.ceil(w) + 14, h: rows.length * step + 8 }
}
// The long tail of a bubble that lies higher than usual over the head at (x, y): [from, bend, to] on the side
// with more of the box, or null where the short one is near enough.
const NEAR = 20 // pixels between box and head without one
export function tailOf(left, w, edge, x, y, below) {
  if (below || y - edge < NEAR) return null
  const side = x - left > w / 2 ? -1 : 1, from = clamp(x + side * 24, left + 11, left + w - 11)
  return [[from, edge - 1], [x + side * 21, (edge + y) / 2 + 4], [x + side * 7, y + 3]]
}
// From the box to the head, getting thinner. less: pixels it ends earlier.
function line(c, [[a, b], [p, q], [u, v]], wide, less = 0) {
  c.beginPath(); c.moveTo(a - wide, b); c.quadraticCurveTo(p - wide * .5, q, u, v - less); c.quadraticCurveTo(p + wide * .5, q, a + wide, b); c.fill()
}
// Returns the box it covers. It keeps its place while that stays free.
export function bubble(c, x, y, text, side, view, size, since, tint, feet, avoid = taken()) {
  const { rows, step, w, h } = boxOf(c, text, size)
  const key = 'say' + text, look = due(key), old = again(key, x, y, w, h, view, avoid), fresh = !old || look ? placeBubble(x, y, w, h, side, view, feet, avoid) : null
  const back = old && fresh && nearer(fresh, old, [x - w / 2, y - h - 6], w, h, avoid)
  const [left, top, below] = old && !back ? old : fresh, edge = below ? top : top + h, d = below ? -1 : 1
  const tail = clamp(x, left + 9, left + w - 9), k = clamp(since / .14, 0, 1), pop = .7 + .3 * k + .06 * Math.sin(k * Math.PI)
  hold(key, left - x, top - y, below, look)
  speaks(x, y)
  keepFree([left, top, left + w, top + h])
  c.save()
  if (k < 1) { c.globalAlpha *= k; c.translate(tail, edge); c.scale(pop, pop); c.translate(-tail, -edge) }
  c.fillStyle = INK
  c.beginPath(); c.roundRect(left - 1.3, top - 1.3, w + 2.6, h + 2.6, 7); c.fill()
  // Moved up over somebody who stands in between: the tail reaches past them, down to the one who speaks.
  const reach = tailOf(left, w, edge, x, y, below)
  if (reach) line(c, reach, 6.5)
  else { c.beginPath(); c.moveTo(tail - 6, edge); c.lineTo(tail + 6, edge); c.lineTo(tail, edge + d * 7.5); c.fill() }
  c.fillStyle = tint
  c.beginPath(); c.roundRect(left, top, w, h, 6); c.fill()
  if (reach) line(c, reach, 4, 1.5)
  else { c.beginPath(); c.moveTo(tail - 4, edge - d); c.lineTo(tail + 4, edge - d); c.lineTo(tail, edge + d * 5); c.fill() }
  c.fillStyle = INK
  c.font = '600 ' + size + 'px system-ui'
  c.textAlign = 'left'
  c.textBaseline = 'middle'
  rows.forEach((row, i) => c.fillText(row, left + 7, top + 4.5 + step * (i + .5)))
  c.restore()
  return [left, top, left + w, top + h]
}

// ---- Meal ----
// Where somebody sits while eating, in the form of map_play's seats.
export function mealSeat(s, i) {
  const at = bondOf(s)?.eat?.[i]
  return at ? [at[0], at[1] - 5, 'sit', 0, at[1], 'meal'] : null
}
export function mealMat(art, objects, s) {
  const b = bondOf(s), seats = b?.eat?.filter(Boolean)
  if (!seats?.length) return
  const x = seats.reduce((n, p) => n + p[0], 0) / seats.length, y = Math.max(...seats.map(p => p[1]))
  objects.push([y - 14, () => {
    const { rect: r, oval: o } = art
    o(x, y + 3, 31, 9, '#1d2f2433')
    r(x - 27, y - 7, 54, 14, '#f7efe0')
    for (let i = 0; i < 9; i++) for (let j = 0; j < 2; j++) if ((i + j) % 2 === 0) r(x - 27 + i * 6, y - 7 + j * 7, 6, 7, '#df6a5b')
    r(x - 27, y + 6, 54, 2, '#b84c43')
  }])
}
function mealFood(art, c, b, t) {
  const { rect: r, oval: o } = art
  b.eat.forEach((at, i) => {
    if (!at) return
    const [x, y] = at, bite = Math.sin(t * 5.2 + i * 2.1), left = clamp(1 - b.eaten / 6.4, 0, 1)
    const u = x + 1, v = y - 11 - Math.max(0, bite) * 3
    if (left > .06) {
      o(u, v, 1.6 + 3.2 * left, 1.4 + 2 * left, '#8a5326')
      o(u, v - .6, 1 + 3 * left, .9 + 1.7 * left, '#e6a951')
      r(u - 2 * left, v - 2, 3 * left, 1, '#ffe08a')
    }
    // Crumbs while biting, and now and then a heart.
    for (let k = 0; k < 3; k++) {
      const a = (t * 1.5 + k / 3 + i * .37) % 1
      if (left > .06) r(u - 4 + k * 4 + Math.sin(k * 9) * 2, v + 2 + a * 9, 1, 1, '#e6a951')
    }
  })
  const heart = (b.eaten % 1.7) / 1.7, side = Math.floor(b.eaten / 1.7) % 2, at = b.eat[side]
  if (at) drawHeart(art, at[0] + (side ? 7 : -7), at[1] - 34 - heart * 14, 1 - heart, HEARTS[side], c)
}
function drawHeart({ rect: r }, x, y, alpha, color, c) {
  c.save()
  c.globalAlpha *= clamp(alpha * 1.6, 0, 1)
  r(x - 3, y - 2, 2, 2, color); r(x + 1, y - 2, 2, 2, color); r(x - 4, y - 1, 8, 2, color); r(x - 3, y + 1, 6, 1, color); r(x - 2, y + 2, 4, 1, color); r(x - 1, y + 3, 2, 1, color)
  c.restore()
}

// ---- Short effects ----
// The state only comes a few times a second, so the time runs on from when an effect was first seen.
function burst({ rect: r }, x, y, k, colors, reach) {
  if (k >= 1) return
  for (let i = 0; i < 14; i++) {
    const a = i * .449, d = reach * Math.sqrt(k) * (1 + i % 3 * .25)
    r(x + Math.cos(a) * d, y + Math.sin(a) * d * .75 + k * k * 18, 3, 3, colors[i % colors.length])
  }
}
function effect(art, c, fx, pos, t) {
  const [kind, id, x, y, seat] = fx, k = age('fx' + id, t), { rect: r, line: l } = art
  if (kind === 'five') {
    const v = y - 27
    burst(art, x, v, k / .8, PARTY, 25)
    if (k < .3) for (let i = 0; i < 8; i++) {
      const a = i * Math.PI / 4 + .2, n = 6 + k * 40
      l(x + Math.cos(a) * n, v + Math.sin(a) * n, x + Math.cos(a) * (n + 6), v + Math.sin(a) * (n + 6), '#fff6c8', 2)
    }
  } else if (kind === 'poke' && pos[seat]) {
    const [a, b] = pos[seat], n = 9 + k * 24
    if (k < .35) for (const i of [-1, 0, 1]) l(a + 8 + n * .4, b - 16 + i * 5, a + 12 + n * .7, b - 16 + i * 8, '#fff6c8', 1.5)
  } else if (kind === 'gift' && pos[seat] && pos[1 - seat] && k < 1.3) {
    const [a, b] = pos[1 - seat], [u, v] = pos[seat], q = clamp(k / .55, 0, 1)
    const px = a + (u - a) * q, py = b - 18 + (v - b) * q - Math.sin(q * Math.PI) * 18
    if (k < .7) { r(px - 5, py - 5, 10, 9, '#3b2a2a'); r(px - 4, py - 4, 8, 7, '#ef8f7b'); r(px - 1, py - 4, 2, 7, '#fff1b8'); r(px - 4, py - 2, 8, 1, '#fff1b8') }
    else drawHeart(art, u, v - 38 - (k - .7) * 16, 1.3 - k, HEARTS[0], c)
  } else if (kind === 'race') {
    burst(art, x, y - 18, k / 1.1, PARTY, 34)
    burst(art, x, y - 12, (k - .25) / 1.1, PARTY, 26)
  }
}
// Both jump a little for a high five, and a poked trainer starts.
export function bondHop(s, i, t) {
  const fx = bondOf(s)?.fx
  if (!fx || fx[0] !== 'five' && !(fx[0] === 'poke' && fx[4] === i)) return 0
  const k = age('fx' + fx[1], t) / .34
  return k < 1 ? Math.sin(k * Math.PI) * (fx[0] === 'five' ? 8 : 5) : 0
}

// ---- Race ----
// The starting line under their feet, a little longer than the two are apart.
function chalkLine(objects, { rect: r }, [[a, b], [c, d]]) {
  const side = Math.abs(d - b) > Math.abs(c - a), from = Math.min(side ? b : a, side ? d : c) - 14
  const n = Math.ceil((Math.abs(side ? d - b : c - a) + 28) / 8), x = Math.min(a, c), y = Math.min(b, d)
  if (a !== c && b !== d) return // across a corner it would lead past one of them
  objects.push([y - 40, () => {
    for (let k = 0; k < n; k++) side ? r(x - 2, from + k * 8, 4, 5, '#fffffff0') : r(from + k * 8, y - 2, 5, 4, '#fffffff0')
  }])
}
export function raceFlag(art, objects, s, t) {
  const race = bondOf(s)?.race
  if (!race) return
  const [x, y, wait, ...starts] = race, { rect: r, oval: o } = art
  if (wait > -1 && starts.length) chalkLine(objects, art, starts)
  objects.push([y, () => {
    o(x, y, 15, 5, '#ffffff44')
    o(x, y, 10, 3, '#ffd84d88')
    r(x - 1, y - 36, 2, 36, '#5b3b2a')
    r(x - 2, y - 38, 4, 3, '#ffd84d')
    for (let i = 0; i < 5; i++) for (let j = 0; j < 3; j++) r(x + 1 + i * 4, y - 35 + j * 4 + Math.sin(t * 6 + i * .8) * 1.4, 4, 4, (i + j) % 2 ? '#26303a' : '#ffffff')
  }])
}

// ---- All of it ----
// Called after the night tint, and after everybody else has spoken (labels.speaking). o: pos (null
// for somebody elsewhere), names (whether a name is drawn over each head), lift (pixels up on a
// mount), view, big (large interface), t.
export function draw(art, c, s, o) {
  const b = bondOf(s)
  if (!b) return
  const { pos, view, t, big } = o
  if (b.eat) mealFood(art, c, b, t)
  if (b.fx) effect(art, c, b.fx, pos, t)
  if (b.race) {
    const [x, y, wait] = b.race
    edgeArrow(c, view, x, y - 12, '#ffd84d', tr('终点'), t, big, o.room)
  }
  const lines = [0, 1].map(i => lineOf(b, o, i)).map(q => (q && !speaking(q.x, q.y) ? q : null))
  for (const i of [0, 1]) {
    const q = lines[i], line = b.say?.[i]
    if (q && mine('bond' + i, q.x, q.feet)) bubble(c, q.x, q.y, q.text, q.side, view, q.size, line ? age('say' + line[1], t) : 1, line?.[2] === 'ask' ? '#fff0bd' : PAPER, q.feet)
  }
  if (b.race) countdown(c, b.race, pos, view, big, t) // over everything that is said
}
// What trainer i is saying in this view and where the tail of the bubble is, or null.
function lineOf(b, { me, pos, big, names, lift }, i) {
  const at = pos[i], text = b.say?.[i] ? b.say[i][0] : b.choosing?.[i] ? '…' : ''
  if (!at || !text || (split() ? i !== me : !sees(at[0], at[1]))) return null
  const other = pos[1 - i], near = other && Math.abs(at[0] - other[0]) < 190 && Math.abs(at[1] - other[1]) < 60
  const side = !near ? 0 : at[0] < other[0] || at[0] === other[0] && i === 0 ? -1 : 1
  const up = (names?.[i] ? 41 : 34) + (big ? 4 : 0) + (lift?.[i] || 0)
  return { x: at[0], y: at[1] - up, text, side, size: (big ? 12.5 : 9.5) - (language === 'zh' ? 0 : .5), feet: at[1] }
}
// Hints are placed before the bubbles. For trainer i, a function that tells how much their bubble
// would cover with a hint in this box, or null while they say nothing.
export function crowding(c, s, o, i) {
  const b = bondOf(s), q = b && lineOf(b, o, i)
  if (!q) return null
  const { w, h } = boxOf(c, q.text, q.size)
  const crowds = box => {
    const all = [...taken(), box], [left, top] = placeBubble(q.x, q.y, w, h, q.side, o.view, q.feet, all)
    return covers(left, top, w, h, all)
  }
  crowds.about = q.text
  return crowds
}
// Above the two the count and "go", below them the rule, until then. While they still walk to the line
// nothing is counted.
function countdown(c, [x, y, wait], pos, view, big, t) {
  const gone = age('race' + x + ',' + y + (wait > 0 ? 'a' : 'b'), t), [p, q] = pos
  const n = wait > 3 ? '' : wait > 0 ? String(Math.ceil(wait)) : gone < .8 ? tr('跑！') : ''
  // Side by side they share one, so that it is over nobody's face.
  const both = p && q && Math.hypot(p[0] - q[0], p[1] - q[1]) < 80
  const over = both ? [[(p[0] + q[0]) / 2, Math.min(p[1], q[1]), Math.max(p[1], q[1])]] : pos.filter(Boolean).map(([u, v]) => [u, v, v])
  for (const [u, v, low] of over) {
    if (wait > 0) rule(c, tr('听到「跑！」再出发，先到终点的赢。抢跑的要慢半拍。'), u, low + 26, big ? 12 : 10)
    if (n) shout(c, n, u, Math.max(v - 58, view.y + 34), wait > 0 ? Math.ceil(wait) - wait : gone)
  }
}
function rule(c, text, x, y, size) {
  const { rows, w } = rowsOf(c, text, size, size * 15), h = rows.length * (size + 4) + 8
  c.save()
  c.font = '600 ' + size + 'px system-ui'
  c.textAlign = 'center'
  c.textBaseline = 'middle'
  c.fillStyle = INK + 'e0'
  c.beginPath()
  c.roundRect(x - w / 2 - 8, y, w + 16, h, 6)
  c.fill()
  c.fillStyle = PAPER
  rows.forEach((row, i) => c.fillText(row, x, y + 4 + (i + .5) * (size + 4)))
  c.restore()
}
function shout(c, text, x, y, k) {
  c.save()
  c.translate(x, y)
  const z = 1 + Math.max(0, .3 - k) * 1.6
  c.scale(z, z)
  c.font = '900 20px system-ui'
  c.textAlign = 'center'
  c.lineWidth = 5
  c.lineJoin = 'round'
  c.strokeStyle = INK
  c.strokeText(text, 0, 0)
  c.fillStyle = '#ffe27a'
  c.fillText(text, 0, 0)
  c.restore()
}

// ---- Sound ----
// Once per effect. On a shared screen one page plays it (ear.js).
let last = 0, counted = 0
export function sounds(s, me, beep, couch = oneScreen()) {
  const b = bondOf(s), plays = running('bond', s, me) && playsHere(s, me, couch)
  if (!b) return
  const id = b.fx?.[1] || 0
  if (plays && id && id !== last) beep({ five: 'clap', poke: 'jump', race: 'victory' }[b.fx[0]] || 'ui')
  if (id) last = id
  const n = b.race && b.race[2] > 0 ? Math.ceil(b.race[2]) : 0
  if (plays && n !== counted && n <= 3) { // before that they still walk to the line
    if (n) beep(660, 0.08)
    else if (b.race) beep('confirm')
  }
  counted = n
}
