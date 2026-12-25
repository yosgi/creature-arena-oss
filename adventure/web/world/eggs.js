// Easter eggs on the map (stories/eggs.py): the partner who notices something, the ball that
// wiggles, the people and things of a scene and what they say. The server decides all of it; here
// it only moves smoothly. Things are drawn by the map files (`eggs` in maps/index.js) or, when
// their state is the name of a prop, by map_detail.js.
import { language } from '../i18n.js'
import { oneScreen, playsHere, running } from './ear.js'
import { drawEmote, EMOTES } from '../emotes.js'
import { single, lampsAt } from '../map_detail.js'
import { all } from '../maps/index.js'
import { bubble, rowsOf } from './bond.js'
import { clearest, keepFree, mine, sees, settle, taken } from './labels.js'
import { placeScale, personScale } from './place_size.js'
import { markedLook } from '../face_marks.js'

const INK = '#253342', PAPER = '#fffaf0'
const THINGS = all('eggs')
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
const ease = k => k * k * (3 - 2 * k)
export const eggsOf = s => s.scene?.trip?.eggs || null
export const actorOf = (s, i) => Object.values(eggsOf(s)?.scene?.cast || {}).find(a => a.seat === i) || null

// Sprites to load: who is in the ball, and the people of a scene that may begin soon.
export const forms = (trip, index) => [
  ...(trip?.eggs?.ball || []).filter(Boolean).map(row => row[1]),
  ...Object.values(trip?.eggs?.scene?.cast || {}).map(a => a.form).filter(Boolean),
  ...(trip?.eggs?.hint || []).filter(Boolean).flatMap(at => index?.eggs?.[at[2]]?.forms || []),
]

// When something was first seen; the state comes only a few times a second.
const seen = new Map()
function since(key, t) {
  if (!seen.has(key)) {
    if (seen.size > 80) seen.clear()
    seen.set(key, t)
  }
  return t - seen.get(key)
}
// The same for something that comes and goes: it begins anew each time.
function during(key, on, t) {
  if (on) return since(key, t)
  seen.delete(key)
  return 0
}

// While it holds something it stays in the second picture of its sheet, in which Charizard reaches out.
const holding = a => a.pose?.[0] === 'hold' && !a.walk

// ---- Movement, once per frame ----
const cast = new Map()  // people of the scene who are nobody's follower: name -> { pos, phase, id }
const glide = ([a, b], [x, y], dt) => {
  const d = Math.hypot(x - a, y - b), k = d < .1 || d > 150 ? 1 : Math.min(1, Math.max(50, d * 9) * dt / d)
  return [a + (x - a) * k, b + (y - b) * k]
}
// The follower of this trainer while it plays its part, in the form of companionStep, so that it
// simply walks after its trainer when the scene is over.
export function lead(old, act, owner, dt) {
  const from = old?.pos || act.at, pos = glide(from, act.at, dt), moved = Math.hypot(pos[0] - from[0], pos[1] - from[1])
  return { pos, role: act.form, anchor: [...owner], trail: [[...owner]], length: Math.hypot(pos[0] - owner[0], pos[1] - owner[1]), face: act.face, moving: !!act.walk,
    motionTime: act.walk ? .22 : 0, headingAt: pos, walkPhase: (old?.walkPhase || 0) + Math.min(moved, 9) / 90, idlePhase: holding(act) ? .2 : (old?.idlePhase || 0) + (act.walk ? 0 : dt * .5) }
}
// Whether the follower that has just played its part is no longer the one in front.
export const replaced = (follower, form) => !!follower?.role && !!form && follower.role !== form
// A partner whose trainer stands still steps out beside them, on the side of what it noticed, and
// looks there. rows: the map; friend: where the other trainer is, or null.
const aside = new Map()
export function notice(s, i, follower, owner, friend, rows, dt) {
  const at = eggsOf(s)?.hint?.[i], resting = at && follower && !s.players?.[i]?.moving
  if (!resting) { aside.delete(i); return follower }
  let to = aside.get(i)
  if (!to || Math.hypot(to[2] - owner[0], to[3] - owner[1]) > 3) {
    if (follower.moving) return follower
    const free = (x, y) => '.,=+'.includes(rows[Math.floor(y / 24)]?.[Math.floor(x / 24)] || '#') && !(friend && Math.hypot(friend[0] - x, friend[1] - y) < 20)
    const [x, y] = owner, side = at[0] < x - 4 || Math.abs(at[0] - x) <= 4 && friend && friend[0] > x ? -1 : 1
    const spots = [[side * 25, 3], [-side * 25, 3], [side * 18, -22], [-side * 18, -22]].map(([a, b]) => [x + a, y + b])
    to = [...(spots.find(p => free(...p)) || follower.pos), x, y]
    aside.set(i, to)
  }
  const far = Math.hypot(to[0] - follower.pos[0], to[1] - follower.pos[1]), going = far > 1.5, [u, v] = going ? to : at
  const face = (Math.round(Math.atan2(follower.pos[0] - u, v - follower.pos[1]) * 4 / Math.PI) + 8) % 8
  return lead(follower, { at: [to[0], to[1]], face, walk: going }, owner, dt)
}
// Name tags near a scene fade while it plays, so that they do not hide it: 1 is fully there.
const TAG_NEAR = 6 * 24, tags = [1, 1]
export const tagAlpha = i => tags[i]
function fadeTags(list, dt) {
  const { s } = list.find(q => eggsOf(q.s)?.scene) || list[0] || {}, scene = s && eggsOf(s)?.scene
  for (const i of [0, 1]) {
    const at = s?.players?.[i]?.pos
    const near = scene && !scene.home && at && Object.values(scene.cast).some(a => Math.hypot(a.at[0] - at[0], a.at[1] - at[1]) < TAG_NEAR)
    tags[i] = clamp(tags[i] + (near ? -dt : dt) / .4, 0, 1)
  }
}
export function step(list, dt) {
  fadeTags(list, dt)
  const scene = list.map(q => eggsOf(q.s)?.scene).find(Boolean)
  if (!scene) { cast.clear(); return }
  for (const [name, a] of Object.entries(scene.cast)) {
    if (a.seat !== undefined) continue
    const old = cast.get(name), from = old?.id === scene.id ? old.pos : a.at, pos = glide(from, a.at, dt)
    cast.set(name, { id: scene.id, pos, phase: (old?.phase || 0) + (a.walk ? Math.hypot(pos[0] - from[0], pos[1] - from[1]) / 90 : dt * .5) })
  }
}

// Wild creatures that stroll through a scene fade while they are close to those who play it: how
// clearly creature id at (u, v) is seen. A trace stays, since it can still be met. t: both halves of a
// couch picture ask at the same time and get the same answer.
const strollers = new Map()
export function clearOf(s, id, u, v, dt, t) {
  const on = eggsOf(s)?.scene
  if (!on && !strollers.size) return 1
  const old = strollers.get(id)
  if (old?.t === t) return .2 + old.k * .8
  const close = on && Object.values(on.cast).some(a => Math.hypot(a.at[0] - u, a.at[1] - v) < 44), k = clamp((old?.k ?? 1) + (close ? -dt : dt) * 2.5, 0, 1)
  if (k < 1 || old && old.k < 1) strollers.set(id, { k, t }); else strollers.delete(id)
  return .2 + k * .8
}

// ---- Bodies ----
// Applies pose and flight around the feet; the caller saves and restores the canvas. Returns the
// animation to use. out: 1 comes out of its ball, -1 goes back. asleep: there is a sheet with closed eyes; otherwise it lies low and breathes.
export function stand(c, a, x, y, t, asleep = false) {
  let dx = 0, dy = 0, turn = 0, sx = 1, sy = 1
  const rise = during('up' + (a.seat ?? '') + a.form + a.look, a.up, t)
  if (a.up) dy -= 13 * ease(clamp(rise / .25, 0, 1)) + Math.sin(t * 9) * 1.5
  if (a.air) { const k = ease(a.air); dy -= k * 74; dx += k * 26; c.globalAlpha *= 1 - k * k }
  if (a.out) { const k = clamp(since('out' + a.key + a.out, t) / .3, 0, 1); sx = sy = Math.max(.05, a.out > 0 ? ease(k) + .15 * Math.sin(k * Math.PI) : 1 - ease(k)) }
  const [kind, id, left] = a.pose || []
  if (kind) {
    const p = since('pose' + id, t), fade = clamp(Math.min(p / .16, left === undefined ? 1 : left / .16 + .3), 0, 1)
    if (kind === 'hop') dy -= Math.abs(Math.sin(p * 7.4)) * 8
    else if (kind === 'nod') { sy = 1 - Math.max(0, Math.sin(p * 9)) * .1; dy += Math.max(0, Math.sin(p * 9)) }
    else if (kind === 'shake') dx += Math.sin(p * 27) * 1.8
    else if (kind === 'lean') { const k = [0, .7, 1, .7, 0, -.7, -1, -.7][a.face] || 0; turn = k * .2 * fade; dx += k * 3 * fade; if (!k) { sy = 1 - .08 * fade; dy += (a.face === 4 ? -3 : 2) * fade } }
    else if (kind === 'sleep' && a.look !== undefined) { const k = ease(clamp(p / .5, 0, 1)); turn = -1.5 * k; dx += 12 * k; dy -= 4 * k } // people lie down; only a story's own code asks for it
    else if (kind === 'gaze') { const k = [0, .7, 1, .7, 0, -.7, -1, -.7][a.face] || 0; turn = k * .11 * fade; sy = 1 + .03 * fade } // up into the sky
    else if (kind === 'sleep') { const b = asleep ? 0 : 1; sy = 1 - b * (.24 * fade - Math.sin(p * 2.2) * .025); sx = 1 + b * .1 * fade }
    else if (kind === 'sit') { sy = 1 - .14 * fade; sx = 1 + .06 * fade }
    else if (kind === 'hold') dy -= Math.max(0, Math.sin(p * 7))
    else if (kind === 'puff') { const k = Math.sin(clamp(p / .5, 0, 1) * Math.PI / 2) * fade; sx = 1 + .16 * k; sy = 1 + .12 * k + Math.sin(p * 20) * .015 }
  }
  c.translate(x + dx, y + dy)
  if (turn) c.rotate(turn)
  if (sx !== 1 || sy !== 1) c.scale(sx, sy)
  c.translate(-x, -y)
  return kind === 'sleep' ? 'Sleep' : a.walk ? 'Walk' : 'Idle'
}
export function faceOf(a, t) {
  return a.pose?.[0] === 'spin' ? Math.floor(since('pose' + a.pose[1], t) * 11 + a.face) % 8 : a.face
}
const bodySize = (art, id) => { const b = art.imgs[id + 'Idle']?.bounds; return b ? clamp(34 / Math.max(b.width, b.height), .72, .95) : .9 }
const scaleOf = (art, id, a) => (a.place ? placeScale(...a.place, art.imgs[id + 'Idle']?.bounds) : bodySize(art, id) * (a.scale || 1))
const tallness = (art, id, a = {}) => { const b = art.imgs[id + 'Idle']?.bounds; return b ? b.height * scaleOf(art, id, a) : 28 }

// ---- Things and people, sorted with everything else ----
export function objects(E, s) {
  const eggs = eggsOf(s), { art, c, t, view, ids, objects: out } = E
  if (!eggs) return
  const near = (x, y) => x > view.x - 90 && x < view.x + view.w + 90 && y > view.y - 20 && y < view.y + view.h + 130
  for (const [key, i, j, state, flat] of eggs.props || []) {
    const x = i * 24 + 12, y = j * 24 + 21
    if (near(x, y)) out.push([flat ? -3 : y, () => { if (THINGS[key]) THINGS[key](E, x, y, state); else single(E, state, x, y) }])
  }
  for (const [name, a] of Object.entries(eggs.scene?.cast || {})) {
    if (a.seat !== undefined || a.air >= 1) continue
    a.key = eggs.scene.id + name
    const now = cast.get(name), [x, y] = now?.pos || a.at
    if (near(x, y)) out.push([y, () => {
      c.save()
      const anim = stand(c, a, x, y, t, !!art.imgs[ids[a.form] + 'Sleep']), face = faceOf(a, t)
      if (a.form) art.sprite(ids[a.form], x, y, face, art.imgs[ids[a.form] + anim] ? anim : 'Idle', scaleOf(art, ids[a.form], a), holding(a) ? .2 : now?.phase || 0, !!a.shiny, true)
      else art.hero(a.outfit ? art.dressed(a.look, a.outfit, {}) : markedLook(a.look), x, y, face, a.walk ? t * 8 : null, a.place ? personScale(a.place[0]) : .95 * (a.scale || 1))
      c.restore()
    }])
  }
}
export function lights(s) {
  return (eggsOf(s)?.props || []).flatMap(([key, i, j, state]) => THINGS[key] ? [] : lampsAt(state, i * 24 + 12, j * 24 + 21))
}

// ---- Hints and words, after the night tint ----
// A small paper bubble with "!": it pops up once and then only breathes.
function mark(c, x, y, age, t) {
  const k = clamp(age / .3, 0, 1), pop = k < 1 ? .5 + .5 * k + .18 * Math.sin(k * Math.PI) : 1, up = Math.sin(t * 2.4) * .9
  c.save()
  c.translate(x, y + up)
  c.scale(pop, pop)
  c.globalAlpha *= k
  const shape = (n, color) => { c.fillStyle = color; c.beginPath(); c.roundRect(-6.5 - n, -19 - n, 13 + n * 2, 15 + n * 2, 5 + n); c.fill(); c.beginPath(); c.moveTo(-3.4 - n, -4.4); c.lineTo(3.4 + n, -4.4); c.lineTo(0, 0 + n * 1.4); c.fill() }
  shape(1.3, INK)
  shape(0, PAPER)
  c.fillStyle = '#e8843c'
  c.beginPath(); c.roundRect(-1.5, -16.5, 3, 6.6, 1.3); c.fill()
  c.beginPath(); c.arc(0, -7.5, 1.65, 0, 7); c.fill()
  c.restore()
}
// The ball of a partner further back in the party. It wiggles three times and rests; the bubble
// shows who is in it.
function ball(art, c, ids, [, form, shiny], [x, y], side, age, t) {
  const beat = age % 2.3, on = beat < 1.05 ? Math.sin(beat / 1.05 * Math.PI) : 0, turn = Math.sin(beat * 18) * .42 * on
  const bx = x + side * 15, by = y - 5 - Math.abs(Math.sin(beat * 9)) * 2.2 * on, k = clamp(age / .3, 0, 1)
  c.save()
  c.globalAlpha *= k
  c.fillStyle = '#18273950'
  c.beginPath(); c.ellipse(bx, y + .5, 5.4, 1.8, 0, 0, 7); c.fill()
  c.translate(bx, by)
  c.rotate(turn)
  c.fillStyle = INK
  c.beginPath(); c.arc(0, 0, 6.2, 0, 7); c.fill()
  c.fillStyle = '#fbf6ea'
  c.beginPath(); c.arc(0, 0, 5, 0, 7); c.fill()
  c.fillStyle = '#e2574c'
  c.beginPath(); c.arc(0, 0, 5, Math.PI, 0); c.fill()
  c.fillStyle = '#ff9c8c'
  c.beginPath(); c.ellipse(-2, -2.9, 1.5, .9, -.5, 0, 7); c.fill()
  c.fillStyle = INK
  c.fillRect(-5, -.7, 10, 1.5)
  c.beginPath(); c.arc(0, 0, 2, 0, 7); c.fill()
  c.fillStyle = '#fffdf6'
  c.beginPath(); c.arc(0, 0, 1.1, 0, 7); c.fill()
  c.restore()
  // Small arcs beside it while it moves.
  if (on > .3) { c.save(); c.globalAlpha *= (on - .3) * 1.2; c.strokeStyle = PAPER; c.lineWidth = 1.2; for (const d of [-1, 1]) { c.beginPath(); c.arc(bx, by, 9.5, d < 0 ? 2.7 : -.44, d < 0 ? 3.58 : .44); c.stroke() } c.restore() }
  const id = ids[form], bounds = art.imgs[id + 'Idle']?.bounds
  if (!bounds) return
  const cx = bx + side * 11, cy = by - 24, r = 11.5, size = Math.min(17 / Math.max(bounds.width, bounds.height), .6)
  c.save()
  c.globalAlpha *= k
  for (const [u, v, q] of [[bx + side * 3, by - 9.5, 1.6], [bx + side * 5.5, by - 13, 2.2]]) { c.fillStyle = INK; c.beginPath(); c.arc(u, v, q + 1, 0, 7); c.fill(); c.fillStyle = PAPER; c.beginPath(); c.arc(u, v, q, 0, 7); c.fill() }
  c.fillStyle = INK
  c.beginPath(); c.arc(cx, cy, r + 1.3, 0, 7); c.fill()
  c.fillStyle = PAPER
  c.beginPath(); c.arc(cx, cy, r, 0, 7); c.fill()
  art.sprite(id, cx, cy + bounds.height * size / 2, 0, 'Idle', size, t * .5, !!shiny)
  c.restore()
}
// What nobody in particular says: a quiet line below the scene, where both halves of a split
// screen can show it.
export function placeCaption(x, y, w, h, view, avoid) {
  const right = Math.max(view.x + 6, view.x + view.w - w - 6), low = view.y + view.h - h - 8
  const left = clamp(x - w / 2, view.x + 6, right), top = clamp(y, view.y + 6, low), far = ([u, v]) => Math.abs(u - left) + Math.abs(v - top) * 2
  const lefts = [left, ...avoid.flatMap(r => [r[0] - w - 4, r[2] + 4])].filter(u => u >= view.x + 6 && u <= right)
  const tops = [top, ...avoid.flatMap(r => [r[1] - h - 4, r[3] + 4])].filter(v => v >= view.y + 6 && v <= low)
  return clearest(w, h, [[left, top], ...lefts.flatMap(u => tops.map(v => [u, v])).sort((a, b) => far(a) - far(b))], avoid)
}
// aloft: the view travels with something in the air, so the line keeps its place on the screen.
function caption(c, text, scene, view, size, age, aloft) {
  const at = Object.values(scene.cast).map(a => a.at), x = aloft ? view.x + view.w / 2 : at.reduce((n, p) => n + p[0], 0) / at.length, y = aloft ? view.y + view.h * .8 : Math.max(...at.map(p => p[1])) + 34
  if (!aloft && !mine('caption' + text, x, y - 34)) return // a line that travels stays in both halves
  const { rows, w } = rowsOf(c, text, size, Math.min(view.w * .7, size * 20)), step = Math.round(size * 1.45), wide = w + 22, h = rows.length * step + 9
  const [left, top] = aloft ? placeCaption(x, y, wide, h, view, []) : settle('caption' + text, x, y, wide, h, [placeCaption(x, y, wide, h, view, taken())]), k = clamp(age / .25, 0, 1)
  c.save()
  c.globalAlpha *= k
  c.fillStyle = '#16303ae0'
  c.beginPath(); c.roundRect(left, top + (1 - k) * 4, wide, h, 8); c.fill()
  c.fillStyle = '#fdf3d8'
  c.font = '600 ' + size + 'px system-ui'
  c.textAlign = 'center'
  c.textBaseline = 'middle'
  rows.forEach((row, i) => c.fillText(row, left + wide / 2, top + (1 - k) * 4 + 5 + step * (i + .5)))
  c.restore()
}
// o: pos and followers by seat (null when elsewhere), leads (sprite ids), heads (pixels a bubble
// has to stay above each trainer), view, big (large interface), ids, t. Where bubbles may be: labels.js.
export function draw(art, c, s, o) {
  const eggs = eggsOf(s)
  if (!eggs) return
  const { pos, followers, view, t, big, ids } = o, size = (big ? 12.5 : 9.5) - (language === 'zh' ? 0 : .5), scene = eggs.scene
  for (const i of [0, 1]) {
    const at = eggs.hint?.[i], f = followers[i], row = eggs.ball?.[i]
    const age = during('hint' + o.me + i, at && f, t), rolled = during('ball' + o.me + i, row && pos[i], t)
    if (at && f) mark(c, f[0], f[1] - tallness(art, o.leads[i]) - 5, age, t)
    // Away from the friend, so that two balls never meet.
    if (row && pos[i]) ball(art, c, ids, row, pos[i], pos[1 - i] && pos[1 - i][0] > pos[i][0] ? -1 : 1, rolled, t)
  }
  const said = during('murmur' + o.me, eggs.murmur, t)
  if (eggs.murmur && sees(eggs.murmur[0], eggs.murmur[1]) && mine('murmur', eggs.murmur[0], eggs.murmur[1])) bubble(c, eggs.murmur[0], eggs.murmur[1] - 35, eggs.murmur[2], 0, view, size, said, PAPER, eggs.murmur[1])
  if (!scene) return
  const spots = {}
  for (const [name, a] of Object.entries(scene.cast)) {
    const at = a.seat !== undefined ? followers[a.seat] : cast.get(name)?.pos || a.at
    if (at && !(a.air > .5)) spots[name] = [at[0], at[1], a.form ? tallness(art, ids[a.form], a) + 5 : 35]
  }
  if (scene.says.length) for (const [x, y, up] of Object.values(spots)) keepFree([x - 10, y - up + 4, x + 10, y + 2, 2])
  'AB'.split('').forEach((name, i) => { if (pos[i]) spots[name] = [pos[i][0], pos[i][1], o.heads[i]] })
  for (const [name, a] of Object.entries(scene.cast)) if (a.emote && spots[name]) emote(c, a.emote, spots[name], t)
  const talking = scene.says.filter(([, who, text]) => text && spots[who]).map(([, who]) => spots[who])
  for (const [id, who, text, code] of scene.says) {
    const at = spots[who]
    if (code) { if (at) emote(c, code, at, t); continue }
    if (at && !mine('say' + id, at[0], at[1])) continue // the other half shows it
    if (!who || at && !sees(at[0], at[1])) { caption(c, text, scene, view, size, since('say' + id, t), !!s.scene.trip.ranch?.acts?.bird); continue }
    if (!at) continue
    const other = talking.find(p => p !== at && Math.abs(p[0] - at[0]) < 150 && Math.abs(p[1] - at[1]) < 50)
    bubble(c, at[0], at[1] - at[2], text, !other ? 0 : at[0] < other[0] ? -1 : 1, view, size, since('say' + id, t), PAPER, at[1])
  }
}
// The usual "!" flashes like an alarm; here it is the calm one.
const emote = (c, code, [x, y, up], t) => (code === EMOTES.alert ? mark(c, x, y - up, 1, t) : drawEmote(c, code, x, y, t, up - 3))

// ---- Sounds ----
// Once per cue. On a shared screen one page plays those of the scene (ear.js).
let wiggled = ''
const played = new Set()
export function sounds(s, me, beep, couch = oneScreen()) {
  const eggs = eggsOf(s), plays = running('eggs', s, me) && playsHere(s, me, couch)
  if (!eggs?.scene) played.clear()
  else for (const [id, cue] of eggs.scene.sounds) if (!played.has(id)) {
    played.add(id)
    if (plays) beep(cue)
  }
  const ball = eggs?.ball?.[me], key = ball ? ball[0] + ball[1] : ''
  if (key && key !== wiggled) beep('wobble')
  if (key || !eggs?.ball) wiggled = key
}
