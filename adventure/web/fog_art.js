// Characters and scenery of the Misty Pines story: Granny Qi, her Hazefox, Weezing and its young,
// the bridge railings, the ditch. People are pixel tables baked on first use; motion depends only
// on time and positions, with no state kept.

import { onTop } from './world/on_top.js'
import { combing } from './fog_dream.js'
import { aside } from './maps/fog_woods_aside.js'

const INK = { 0: '#3a2b38', 1: '#f1eeee', 2: '#c3bcc8', 3: '#f4cba6', 4: '#d9a07e', 5: '#8a5674', 6: '#64405c', 7: '#f8edd0', 8: '#d9c49c', 9: '#c58536', a: '#4f8f8c', b: '#376a6d', c: '#ec9d8c', d: '#54382f' }
const HEAD = [
  '......000000......',
  '.....01111110.....',
  '.....01211210.....',
  '....0022222200....',
  '...011111111110...',
  '..01111111111110..',
  '.0111121111211110.',
  '.0112233333322110.',
  '.0123333333333210.',
  '001233033330332100',
  '012233033330332210',
  '0123cc333333cc3210',
  '.0123333443333210.',
  '..00133333333100..',
  '...000444444000...',
]
// The head with closed eyes differs in two rows.
const SHUT = HEAD.map((row, n) => n === 9 ? '001233333333332100' : n === 10 ? '012230033330032210' : row)
const BODY = [
  '..0aa03333330aa0..',
  '.0aaaaa0000aaaaa0.',
  '0aabaaaaaaaaaabaa0',
  '0aa5baaaaaaaab5aa0',
  '0aa50baaaaaab05aa0',
  '0b55077777777055b0',
  '055507777777705550',
  '033007777777700330',
  '.0007777777777000.',
  '..05777777777750..',
  '..05777788777750..',
  '..05788888888750..',
  '..06666666666660..',
  '...00dd0000dd00...',
  '....0000..0000....',
]
// Sitting: skirt spread, hands on the knees.
const LAP = [
  '..0aa03333330aa0..',
  '.0aaaaa0000aaaaa0.',
  '0aabaaaaaaaaaabaa0',
  '0aabbaaaaaaaabbaa0',
  '0a55077777777055a0',
  '055507733337705550',
  '066077744447770660',
  '.0557777777777550.',
  '055777777777777550',
  '056888888888888650',
  '.0666dd0000dd6660.',
  '..000000..000000..',
]
// Hazefox lying and struggling, taken from its own sprites, facing left. Lying shows no legs.
const LYING = [
  '.....0..................',
  '....010.............00..',
  '...00230...........0450.',
  '..046620..........07850.',
  '.0496330000000..007aa80.',
  '.0b9632266666600633aa70.',
  '06cd666663333333333370..',
  '02eb21776633333333360...',
  '.08f21gga66632236610....',
  '..0000hig6662ji20000....',
  '....00000000000000......',
]
const LYING_INK = { 0: '#18121c', 1: '#8e7d9e', 2: '#62546c', 3: '#d8cdf1', 4: '#f2f4f8', 5: '#fafcff', 6: '#b8a8d0', 7: '#ece6f4', 8: '#7d7e81', 9: '#eceaf5', a: '#f7f4ff', b: '#dcdae5', c: '#bebdc7', d: '#e5e4ef', e: '#aeacb6', f: '#a5a3ab', g: '#7c767f', h: '#6b5980', i: '#a499c3', j: '#8a7aa8', k: '#4a3b57' }
const TRAPPED = [
  '.......0.................',
  '......010................',
  '......020................',
  '...000020................',
  '..0345620...........0....',
  '.07845620..........090...',
  '02a3455620.........09b00.',
  '.0c3222200000.....0defbb0',
  '..0g61215555200.00hdijc0.',
  '...006655555555022hddi0..',
  '....012225555552222hdh0..',
  '....0h1222255551222200...',
  '....0kh1122222221100.....',
  '...0kl000611111000.......',
  '...0kl0..00kk00..........',
  '...0kl0...0kl0...........',
  '....00....0ml0...........',
  '...........0m0...........',
  '............0............',
]
const TRAPPED_INK = { 0: '#18121c', 1: '#8e7d9e', 2: '#b8a8d0', 3: '#dcdae5', 4: '#eceaf5', 5: '#d8cdf1', 6: '#62546c', 7: '#b7b5c0', 8: '#e5e4ef', 9: '#f2f4f8', a: '#bebdc7', b: '#fafcff', c: '#7d7e81', d: '#ece6f4', e: '#c5c4ca', f: '#f9faff', g: '#b7b9bc', h: '#b4aeb9', i: '#f7f4ff', j: '#f3f4fa', k: '#4a3b57', l: '#8a7aa8', m: '#6b5980' }

const baked = new Map()
function image(art, name, rows, ink) {
  if (!baked.has(name)) baked.set(name, art.bake(rows[0].length, rows.length, g => rows.forEach((row, y) => [...row].forEach((k, x) => {
    if (k === '.') return
    g.fillStyle = ink[k]
    g.fillRect(x, y, 1, 1)
  }))))
  return baked.get(name)
}
// Bottom centre at (x, y), scaled by k; flip mirrors, lean rotates around the bottom centre.
function stamp(art, c, name, rows, ink, x, y, { k = 1, flip = false, lean = 0 } = {}) {
  c.save()
  c.imageSmoothingEnabled = false
  c.translate(Math.round(x * 2) / 2, Math.round(y * 2) / 2)
  c.rotate(lean)
  c.scale(flip ? -k : k, k)
  c.drawImage(image(art, name, rows, ink), -rows[0].length / 2, -rows.length)
  c.restore()
}
const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), mix = (a, b, k) => a + (b - a) * k
const ease = k => { k = clamp(k, 0, 1); return k * k * (3 - 2 * k) }

// A leaf in the air or beside the comb.
export function leaf(art, x, y, color = '#7fb85a', turn = 0, size = 1) {
  // Seen from the side it is narrow, from above it is wide.
  const flat = Math.abs(Math.sin(turn)), w = (2.2 + 2 * (1 - flat)) * size, h = (1.2 + 1.6 * flat) * size
  art.oval(x, y, w + 1, h + 1, '#3a2b2088'); art.oval(x, y, w, h, color)
  art.line(x - w * .7, y + h * .3, x + w * 1.2, y - h * .5, '#fff3c077', .7 * size)
}
export function comb(art, x, y) {
  const { rect } = art
  rect(x - 5, y - 1, 10, 2, '#7a4b22'); rect(x - 4, y - 1, 8, 1, '#c58536')
  for (let n = -4; n < 5; n += 2) rect(x + n, y + 1, 1, 3, '#c58536')
}
// Small z's above the head, only while asleep.
function snore(c, x, y, t) {
  c.save()
  c.textAlign = 'left'
  c.fillStyle = '#fff8cc'
  for (let n = 0; n < 2; n++) {
    const k = (t * .35 + n * .5) % 1
    c.globalAlpha = Math.sin(k * Math.PI)
    c.font = 'bold ' + Math.round(7 + k * 4) + 'px system-ui'
    c.fillText('z', x + k * 9 + n * 2, y - k * 15)
  }
  c.restore()
}

// Granny Qi. pose: stand; rest, sitting with eyes closed; sleep, breathing with a hand on the
// Hazefox; gone, head bowed, no breath or z's, the hand fallen and the comb beside it. tool:
// holding the comb. She always combs while standing, by habit, even without one.
export function granny(art, c, u, v, { pose = 'stand', tool = false, pet = false } = {}, t = 0) {
  art.figure?.(9, u, v)
  art.oval(u, v, 9, 2.6, '#14263455')
  if (pose === 'stand') {
    const swing = Math.sin(t * 2.6)
    stamp(art, c, 'body', BODY, INK, u, v)
    stamp(art, c, 'head', HEAD, INK, u, v - 14)
    if (pet) return comb(art, u + 14 + swing * 5, v - 8)
    // One hand holds a tuft combed from the Hazefox, the other combs.
    art.oval(u - 2, v - 6, 5.5, 3, '#3a2b38'); art.oval(u - 2, v - 6.5, 4.5, 2.2, '#d8cdf1')
    if (tool) comb(art, u + swing * 4, v - 10 + Math.abs(swing))
    art.oval(u + 3 + swing * 4, v - 9, 2, 1.8, '#f4cba6')
    return
  }
  const breath = pose === 'gone' ? 0 : Math.sin(t * 1.5) * .6
  stamp(art, c, 'lap', LAP, INK, u, v + 2)
  if (pose === 'gone') {
    stamp(art, c, 'shut', SHUT, INK, u - 1, v - 5, { lean: -.09 })
    art.line(u - 8, v - 5, u - 13, v + 1, '#64405c', 3)
    art.oval(u - 14, v + 2, 2.2, 1.7, '#e8c4a8')
    comb(art, u - 23, v + 2)
    return
  }
  stamp(art, c, 'shut', SHUT, INK, u + (pose === 'sleep' ? 1 : 0), v - 8 + breath, { lean: pose === 'sleep' ? .08 : 0 })
  if (pose === 'sleep') {
    comb(art, u - 3, v - 4)
    snore(c, u + 10, v - 27, t)
  }
}
// Her sleeping hand on the Hazefox's back, drawn after the fox.
export function restingHand(art, u, v) {
  art.line(u + 8, v - 7, u + 17, v - 6, '#8a5674', 3.4)
  art.oval(u + 18, v - 6, 2.4, 1.9, '#f4cba6')
}
// Dialogue portrait of Granny Qi on a 48x48 canvas.
export function grannyPortrait(art, canvas) {
  const g = canvas.getContext('2d')
  g.imageSmoothingEnabled = false
  g.clearRect(0, 0, canvas.width, canvas.height)
  g.drawImage(image(art, 'body', BODY, INK), -1, 34, 45, 37)
  g.drawImage(image(art, 'head', HEAD, INK), -1, 1, 45, 37)
}

// The Hazefox lying down. Its sight is poor, so it rests its chin on the shoes of someone it knows.
// (x, y) is the chin; right means facing right.
export function lyingFox(art, c, x, y, right = false, t = 0) {
  const u = x + (right ? -13 : 13)
  art.oval(u, y + 1, 15, 3, '#18273950')
  stamp(art, c, 'lying', LYING, LYING_INK, u, y + 1 + Math.sin(t * 1.7) * .4, { k: 1.25, flip: right })
}
// The Hazefox following a player. When the player stops it walks to their feet and lies down; mud
// and leaves in its fur come off tuft by tuft with each combing. It lies half a step off at first and comes
// nearer with each stroke, until its chin is on the shoes; combed, it stands up. Positions are per seat (heel) and
// advance once per instant even with two cameras. trail is the follower position, at the player's
// feet, moving whether the player walks.
const heels = new Map()
export function heel(seat, trail, at, moving, t) {
  const old = heels.get(seat), far = old && Math.hypot(old.x - trail[0], old.y - trail[1]) > 170
  const right = at[0] > (old && !far ? old.x : trail[0])
  const [gx, gy] = moving ? trail : [at[0] + (right ? -20 : 20), at[1] + 2]
  const s = !old || far || t < old.t ? { x: trail[0], y: trail[1], face: 0 } : old, dt = clamp(t - (s.t ?? t), 0, .1)
  const dx = gx - s.x, dy = gy - s.y, d = Math.hypot(dx, dy), step = Math.min(d, (moving ? 170 : 90) * dt)
  if (d > .01) { s.x += dx / d * step; s.y += dy / d * step }
  if (d > 3) s.face = (Math.round(Math.atan2(-dx, dy) * 4 / Math.PI) + 8) % 8
  s.t = t
  s.lying = !moving && d <= 3
  s.right = at[0] > s.x
  heels.set(seat, s)
  return s
}
export function followFox(art, c, id, s, care, t) {
  const { y, lying } = s, up = lying && care?.up, dt = clamp(t - (s.seen ?? t), 0, .1)
  s.off ??= 0
  s.off += clamp((up ? 9 : lying && care ? Math.max(0, care.left - 1) * 9 : 0) - s.off, -26 * dt, 26 * dt)
  s.seen = t
  const x = s.x + (s.right ? -s.off : s.off)
  if (up) art.sprite(id, x, y, s.right ? 6 : 2, 'Idle', 1.15, t, false, true)
  else if (lying) lyingFox(art, c, x + (s.right ? 13 : -13), y, s.right, t)
  else art.sprite(id, x, y, s.face, 'Walk', 1.15, t, false, true)
  if (!care) return
  const back = lying && !up ? y - 8 : y - 14
  for (let n = 0; n < care.left; n++) {
    const a = x - 7 + n * 7, b = back + (n % 2) * 3
    art.oval(a, b, 2.8, 2.2, '#5a4128'); art.line(a - 2, b - 1, a + 3, b - 4, n % 2 ? '#a8713a' : '#6f7f3c', 1.6)
  }
  if (!care.stroke) return
  comb(art, x + Math.sin(t * 9) * 9, back - 3)
  for (let n = 0; n < 3; n++) {
    const k = (t * 1.6 + n / 3) % 1
    art.oval(x - 8 + n * 8, back + k * 14, 1.5, 1.2, '#a8713a')
  }
}

// The dug ditch from the river to the hollow, still muddy. (u, v) is the end that traps the
// Hazefox. On the ground layer.
export function ditch(art, u, v) {
  const { oval, rect } = art
  // Draw the whole rim first, then walls and floor, or the segments would look like stacked logs.
  const run = (r, h, dy, color) => { for (let n = 0; n < 44; n++) oval(u - 86 + n * 2, v + dy + Math.sin(n * .22) * 2.5, r, h, color) }
  run(9, 9, 1, '#8a6a44'); oval(u + 4, v, 19, 11.5, '#8a6a44')
  run(7.5, 7, 0, '#5b4229'); oval(u + 4, v - .5, 17, 9.5, '#5b4229')
  run(6.5, 3.6, 1.5, '#33291f')
  oval(u + 4, v + 1, 14, 6, '#33291f'); oval(u + 2, v + 2.5, 9, 2.6, '#4d6a6d'); oval(u - 1, v + 2, 3.5, .8, '#8fb3b2')
  // Clods on the rim and an old stake show that people dug it.
  for (const [x, y] of [[-62, -11], [-40, 11], [-18, -12], [18, -13], [26, 8]]) { oval(u + x, v + y, 4, 2.4, '#6f5233'); oval(u + x - 1, v + y - 1, 2.6, 1.3, '#a5845a') }
  rect(u - 53, v - 21, 4, 14, '#3f2f22'); rect(u - 52, v - 21, 2, 12, '#96724a'); rect(u - 56, v - 19, 10, 2, '#c94f3d')
}
// The trapped Hazefox pulls at its sunken hind legs and shrinks back when someone comes close.
export function trappedFox(art, c, u, v, me, t) {
  const d = Math.hypot(me[0] - u, me[1] - v), shy = clamp((70 - d) / 40, 0, 1)
  const pull = Math.max(0, Math.sin(t * 3.4)) * (Math.sin(t * .9) > -.3 ? 1 : 0)
  c.save()
  c.beginPath(); c.rect(u - 40, v - 50, 80, 52); c.clip()
  stamp(art, c, 'trapped', TRAPPED, TRAPPED_INK, u + 2 + shy * 3 * Math.sign(u - me[0] || 1) - pull * 1.5, v + 9 - pull * 1.5, { k: 1.35, lean: .16 - pull * .05 })
  c.restore()
  // Its legs are covered by the front wall of the ditch (maps/fog_woods_live.js).
  if (pull > .4) for (const n of [-1, 0, 1]) art.oval(u + 10 + n * 6, v - 3 - pull * 6 - Math.abs(n) * -2, 1.4, 1.4, '#4b3722')
}

// How far the Hazefox has come over to somebody it knows, d pixels away: all the way from wherever one can talk to it
// (BRIDGE_REACH in server/stories/fog.py).
export const comesOver = d => ease((104 - d) / 28)

// Weezing and its young. One little one keeps drifting off and is herded back. mood: guard,
// blocking the way with the young behind it; calm, it knows you and they come closer; left, it is
// gone and the rest huddle around an empty place; brave, the smallest takes that place in front.
const NEST = [[-20, -13], [18, -15], [-2, -22], [27, -3]]
const fadeAt = { t: null, seen: 0 }
// Seconds since it was first seen to go.
function fading(u, t) {
  if (fadeAt.t === null || t - fadeAt.seen > 2 || t < fadeAt.t) fadeAt.t = t
  fadeAt.seen = t
  return t - fadeAt.t
}
export function herd(art, c, ids, u, v, me, mood, boss, t) {
  const dx = me[0] - u, dy = me[1] - v, d = Math.hypot(dx, dy) || 1, near = clamp((112 - d) / 36, 0, 1)
  const look = (Math.round(Math.atan2(-dx, dy) * 4 / Math.PI) + 8) % 8
  const alone = mood === 'left' || mood === 'brave', cycle = (t % 7) / 7
  // The stray (no. 3) drifts out for 0-.35, is reached by .5 and brought back by .75.
  const out = mood === 'guard' ? (cycle < .35 ? ease(cycle / .35) : cycle < .5 ? 1 : 1 - ease((cycle - .5) / .25)) * (1 - near) : 0
  const fetch = mood === 'guard' ? (cycle < .3 ? 0 : cycle < .5 ? ease((cycle - .3) / .2) : cycle < .75 ? 1 - ease((cycle - .5) / .25) : 0) * (1 - near) : 0
  const items = [], gone = mood === 'fade' ? fading(u, t) : 0
  NEST.forEach(([a, b], n) => {
    let x = u + a, y = v + b, size = .5, bob = Math.sin(t * 1.6 + n * 2) * 2
    if (n === 3) { x += out * 26; y += out * 15 }
    if (mood === 'guard') {
      // Two at each side of it and never lower than its feet: they are seen wherever the player stands, and no
      // dialogue box covers them. When the player stands beside it, all four are on the other side.
      const side = n < 2 ? -1 : 1, over = side * dx > 0 ? ease(((Math.abs(dx) - Math.abs(dy)) / d - .1) / .4) : 0
      const out = mix(n % 2 ? 28 : 42, n % 2 ? -26 : -48, over), up = mix(n % 2 ? 6 : 16, n % 2 ? 27 : 32, over)
      x = mix(x, u + dx / d * 10 + side * out, near); y = mix(y, v + dy / d * 7 - up, near)
    } else if (mood === 'calm') {
      x = mix(x, u + dx * .55 + (n - 1.5) * 13, near * clamp(d / 40 - .4, 0, 1)); y = mix(y, v + dy * .55 - 6 + (n % 2) * 8, near * clamp(d / 40 - .4, 0, 1))
    } else if (mood === 'past') {
      if (n === 3) return // it is a trainer just now
      // They make room for the smallest, who comes from behind.
      x = u + a * 1.25; y = v + b * 1.1
    } else if (mood === 'fade') {
      // It nudges the smallest over to the others; then they are on their own.
      const k = n === 3 ? ease((gone - 1.2) / 1.2) : 1
      x = mix(u + a, u + a * .62, k); y = mix(v + b, v + b * .8, k)
    } else {
      x = u + a * .62; y = v + b * .8; bob = Math.sin(t * 9 + n) * .5
      if (mood === 'brave' && n === 3) { x = u; y = v + 6; size = .56 + Math.max(0, Math.sin(t * 2.2)) * .09; bob = 0 }
    }
    items.push([y, () => art.sprite(ids.koffing, x, y + bob, mood === 'left' ? (a < 0 ? 2 : 6) : near || mood === 'brave' ? look : n % 2 ? 6 : 2, 'Idle', size)])
  })
  if (mood === 'fade') {
    const push = ease((gone - .6) / .8) * (1 - ease((gone - 2.4) / 1)), left = ease((gone - 3.4) / 2.4)
    if (left < 1) items.push([v, () => {
      const size = art.imgs[ids.weezing + 'Idle']?.bounds
      c.save(); c.globalAlpha *= 1 - left
      art.sprite(ids.weezing, u + push * 13, v - left * 10 + Math.sin(t * 2) * 2, gone < 2.6 ? 6 : 4, 'Idle', size ? Math.min(2, 50 / Math.max(size.width, size.height)) : 1.4)
      c.restore()
    }])
    // The last of the mist gathers round it and goes with it.
    for (let n = 0; n < 7; n++) {
      const k = clamp((gone - 1.6 - n * .15) / 4), a = n * .9 + gone * .5, spread = 40 * (1 - ease(k * 1.4)) + 8
      if (k > 0 && k < 1) items.push([v + 8, () => art.oval(u + Math.cos(a) * spread, v - 8 - k * 34 + Math.sin(a) * spread * .3, 20, 7, '#eef6f6' + Math.round(Math.sin(k * Math.PI) * 120).toString(16).padStart(2, '0'))])
    }
  } else if (!alone && mood !== 'past') {
    const x = mix(u + fetch * 66, u + dx / d * 10, mood === 'guard' ? near : 0), y = mix(v + fetch * 16, v + dy / d * 7, mood === 'guard' ? near : 0)
    items.push([y, () => {
      if (boss) art.glow(x, y - 12, 35, '#ffb05755')
      const size = art.imgs[ids.weezing + 'Idle']?.bounds
      art.sprite(ids.weezing, x, y + Math.sin(t * 2) * 2, near ? look : fetch > .1 ? 6 : 0, 'Idle', size ? Math.min(2, 50 / Math.max(size.width, size.height)) : 1.4)
    }])
  } else if (mood === 'left') {
    // Where it used to be: a ring of mist that will not clear.
    for (let n = 0; n < 4; n++) art.oval(u + Math.sin(t * .5 + n * 1.6) * 13, v + 5 + Math.cos(t * .4 + n) * 4, 10, 3, '#e6eef02e')
  }
  items.sort((a, b) => a[0] - b[0]).forEach(i => i[1]())
}

// The sheltered roots where the Hazefox hides. On the ground layer, and still there after it
// leaves.
export function roots(art, u, v) {
  const { oval, rect, line } = art
  oval(u, v + 2, 27, 8, '#14263440'); oval(u, v + 1, 20, 6, '#6a5334'); oval(u - 3, v, 14, 4, '#8f7443')
  rect(u - 13, v - 31, 26, 27, '#3b2a20'); rect(u - 11, v - 30, 22, 25, '#6d4d35'); rect(u - 9, v - 30, 3, 25, '#8c6747'); rect(u + 4, v - 30, 2, 25, '#4f3727')
  oval(u, v - 31, 13, 5, '#3b2a20'); oval(u, v - 31.5, 11, 3.8, '#b48a5d'); oval(u, v - 31.5, 6, 2, '#8a6241')
  for (const side of [-1, 1]) {
    line(u + side * 9, v - 13, u + side * 25, v + 1, '#3b2a20', 8); line(u + side * 9, v - 13, u + side * 25, v + 1, '#6d4d35', 5)
  }
  oval(u, v - 7, 9, 8, '#241912')
}
// A bouncing exclamation mark shows whom to see next without reading.
export function callMark(art, u, y, t) {
  const v = y - Math.abs(Math.sin(t * 4)) * 5
  art.rect(u - 4, v - 2, 8, 17, '#253342'); art.rect(u - 3, v - 1, 6, 15, '#ffda4a'); art.rect(u - 3, v + 8, 6, 2, '#253342')
}
const d8 = (me, u, v) => (Math.round(Math.atan2(u - me[0], me[1] - v) * 4 / Math.PI) + 8) % 8
// Asked for each story spot by life.landmarks; true means it was drawn here.
export function landmark(art, c, s, u, v, me, t, ids) {
  if (s.id.startsWith('fog_stray')) {
    // Drifted off and a little lost: it circles, and comes closer to whoever is near.
    const near = clamp((90 - Math.hypot(me[0] - u, me[1] - v)) / 60, 0, 1), x = u + Math.sin(t * .8) * 9 * (1 - near) + (me[0] - u) * near * .25
    art.oval(x, v + 2, 7, 2.4, '#14263440')
    art.sprite(ids.koffing, x, v - 5 + Math.sin(t * 2) * 2.5, me[0] < x ? 2 : 6, 'Idle', .5)
  } else if (s.id.startsWith('fog_tuft')) {
    // A tuft of pale hair on a twig, stirring in the wind.
    const a = Math.sin(t * 1.6 + u) * 1.5
    art.line(u - 7, v + 3, u - 1, v - 12, '#4f3727', 2.4); art.line(u - 4, v - 5, u + 7, v - 10, '#4f3727', 1.8)
    art.oval(u + 6 + a * .4, v - 7, 5, 3.6, '#3a2b38'); art.oval(u + 6 + a * .4, v - 7.4, 4.2, 2.8, '#d8cdf1'); art.oval(u + 9 + a, v - 5, 2.4, 1.8, '#f2f4f8')
  } else if (s.young) herd(art, c, ids, u, v, me, s.mood, s.kind === 'boss', t)
  else if (s.id === 'fog_ditch') trappedFox(art, c, u, v, me, t)
  else if (s.id === 'fog_hollow') lyingFox(art, c, u - 12, v + 3, false, t)
  else if (s.id === 'hall_keeper' && s.pet && !s.pose) {
    art.hero(s.trainer, u, v, d8(me, u, v), null, .95)
    lyingFox(art, c, u + 12, v + 1, false, t)
  } else if (s.pose === 'comb') combing(art, c, u, v, t)
  else if (s.pose) {
    const beside = s.pet && s.pose === 'stand'
    if (beside) lyingFox(art, c, u + 12, v + 1, false, t)
    granny(art, c, u, v, { pose: s.pose, tool: s.tool, pet: beside }, t)
    if (s.waits && !beside) {
      // It stands before her with its head low and listens for the comb.
      art.sprite(ids.hazefox, u + 27, v + 4, 2, 'Idle', 1.15, 0, false, true)
    } else if (s.pet && !beside) {
      lyingFox(art, c, u + (s.pose === 'gone' ? 8 : 6), v + (s.pose === 'gone' ? 5 : 0), false, t)
      if (s.pose === 'sleep') restingHand(art, u, v)
    }
  } else if (s.pet) {
    // After the long journey: the Hazefox waits at the bridge beside the comb. Hearing familiar
    // steps, it moves over and lays its chin on your shoe.
    const d = Math.hypot(me[0] - u, me[1] - v), k = s.known ? comesOver(d) : 0, right = me[0] > u
    if (!s.asks) comb(art, u + (right ? -24 : 24), v + 3)
    if (s.leaf) leaf(art, u + (right ? -34 : 34), v + 5, '#8fd06a', .4, 1.3)
    lyingFox(art, c, mix(u + (right ? 13 : -13), me[0] + (right ? -5 : 5), k), mix(v, me[1] + 1, k), right, t)
    if (s.asks) comb(art, mix(u + (right ? 13 : -13), me[0] + (right ? -5 : 5), k) + (right ? 12 : -12), mix(v, me[1] + 1, k) + 3) // pushed forward with its nose
  } else return false
  // No mark over an empty place while the picture of the creature is still on its way.
  const there = !s.form || ids[s.form] == null || art.imgs[ids[s.form] + 'Idle']
  if (s.call && there && !art.talking) onTop(c, () => callMark(art, u, v - (s.form === 'weezing' ? 56 : s.pose === 'stand' ? 48 : 42), t))
  return true
}

// Bridge railings: two rows flaring out at the ends, fog lamps on the posts. x0..x1 spans the deck,
// y0 and y1 are its upper and lower edges.
function post(art, x, y, tall, lamp, t) {
  const { rect, oval, glow } = art
  oval(x, y, 4, 1.6, '#14263455')
  rect(x - 3, y - tall, 6, tall + 1, '#33241d'); rect(x - 2, y - tall + 1, 4, tall - 1, '#8a6241'); rect(x - 2, y - tall + 1, 1, tall - 1, '#b98a5c')
  if (!lamp) return
  glow(x, y - tall - 4, 17 + Math.sin(t * 2 + x) * 1.5, '#ffe2a066')
  rect(x - 4, y - tall - 9, 8, 9, '#33241d'); rect(x - 3, y - tall - 7, 6, 6, '#ffe6a4'); rect(x - 5, y - tall - 10, 10, 2, '#5a4030')
}
function rail(art, x0, y0, x1, y1) {
  for (const [up, w, color] of [[12, 4, '#33241d'], [12, 2.4, '#a5794f'], [5, 3.4, '#33241d'], [5, 2, '#8a6241']]) art.line(x0, y0 - up, x1, y1 - up, color, w)
}
export function bridgeRails(art, objects, [x0, x1, y0, y1], t) {
  objects.push([y0, () => {
    rail(art, x0, y0, x1, y0)
    for (let x = x0 + 12; x < x1 - 6; x += 24) post(art, x, y0, 14, false, t)
    post(art, x1, y0, 21, true, t)
  }])
  // The flared part is behind anyone leaning on it.
  objects.push([y0 - 20, () => {
    rail(art, x1, y0, x1 + 14, y0 - 20); rail(art, x1 + 14, y0 - 20, x1 + 62, y0 - 20)
    post(art, x1 + 38, y0 - 20, 14, false, t); post(art, x1 + 62, y0 - 20, 16, false, t); post(art, x1 + 14, y0 - 20, 16, false, t)
  }])
  objects.push([y1 + 3, () => {
    rail(art, x0, y1, x1, y1); rail(art, x1, y1, x1 + 16, y1 + 14)
    for (let x = x0 + 12; x < x1 - 6; x += 24) post(art, x, y1, 14, false, t)
    post(art, x1 + 16, y1 + 14, 15, false, t); post(art, x1, y1, 21, true, t)
  }])
}
// Permanent scenery of a region (scenery in regions.ZONE_LOOK): ground parts are drawn first,
// standing ones go into objects by depth.
export function scenery(art, objects, list, view, t) {
  for (const [kind, ...at] of list || []) {
    if (kind === 'ditch') {
      const u = at[0] * 24 + 12, v = at[1] * 24 + 12
      if (u > view.x - 40 && u < view.x + view.w + 110 && v > view.y - 30 && v < view.y + view.h + 40) ditch(art, u, v)
    } else if (kind === 'roots') roots(art, at[0] * 24 + 12, at[1] * 24 + 6)
    else if (kind === 'bridge') bridgeRails(art, objects, at.map(n => n * 24), t)
  }
}

// ---- The other side: in solo play, cut to where the partner is ----
// Mist covers the view, the place changes under full cover, and it clears; the same on the way
// back.
const COVER = .8, CLEAR = 1, asides = new Map()
export function asideCamera(trip, me, cx, cy, t) {
  const want = trip?.aside || null
  let a = asides.get(me)
  if (!a) { if (!want) return [cx, cy]; asides.set(me, a = { at: null, next: want, since: t }) }
  if (String(want) !== String(a.next)) { a.next = want; a.since = t }
  if (a.at !== a.next && t - a.since >= COVER) { a.at = a.next; a.since = t; }
  a.k = a.at === a.next ? Math.max(0, 1 - (t - a.since) / CLEAR) : Math.min(1, (t - a.since) / COVER)
  if (!a.at && !a.next && !a.k) { asides.delete(me); return [cx, cy] }
  return a.at ? [a.at[0] * 24 + 26, a.at[1] * 24 + 34, true] : [cx, cy] // true: the story leads the camera
}
// Where the fog of the map has to open for it (maps/fog_woods_live.js).
export const asideSpot = me => { const at = asides.get(me)?.at; return at && [at[0] * 24 + 26, at[1] * 24 + 12] }
aside.spot = asideSpot // handed over, for the terrain worker loads the map without this file
// While the two are apart: whether (x, y) lies in the closed fog, where nobody sees a mark either.
const SEEN = 112
export function lostInFog(trip, me, x, y, pos, players, region) {
  if (trip?.fog !== 2) return false
  const near = q => q && Math.hypot(q[0] - x, q[1] - y) < SEEN
  return !near(asideSpot(me)) && !pos.some((q, i) => players[i]?.region === region && near(q))
}
// The separated partner is masked in this state; show them standing there, listening.
export function asidePartner(art, objects, me, look, t) {
  const at = asides.get(me)?.at
  if (!at) return
  const x = at[0] * 24 + 12 + 31, y = at[1] * 24 + 12 + 5
  objects.push([y, () => { art.oval(x, y, 9, 3, '#00000030'); art.hero(look, x, y, 2, null, 1) }])
}
export function asideMist(c, me, v, t) {
  const k = asides.get(me)?.k
  if (!k) return
  c.globalAlpha = k * k * (3 - 2 * k)
  c.fillStyle = '#dfe9ea'
  c.fillRect(v.x - 1, v.y - 1, v.w + 2, v.h + 2)
  c.globalAlpha = 1
}
