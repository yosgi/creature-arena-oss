// The story of Windmill Meadow on the map: big Snorlax in the lane and what wakes it, Xiaosui with
// the flour cart, and the three who live from wind and grain. Everything comes from trip.mead and
// the spots with `mead` (server/stories/meadow.py) in server time, so both trainers and every
// camera see the same moment. World coordinates, 24 px per cell.
import { oneScreen, playsHere } from '../world/ear.js'
import { boxOf, bubble, placeBubble } from '../world/bond.js'
import { covers, FACE, keepFree, person as figure, taken } from '../world/labels.js'
import { drawEmote, EMOTES } from '../emotes.js'
import { umbrella } from '../weather.js'
import { tr } from '../i18n.js'
import { markedLook } from '../face_marks.js'
import { carry, push, reach } from '../gestures.js'
import { Pix, clamp } from './pix.js'
import { LIE, UP, lie, pat, up } from './windmill_meadow_snorlax.js'
import { bird, bread, captain, flute, tarp } from './windmill_meadow_small.js'
import { PROPS } from './windmill_meadow_props.js'
import { shutRoads } from './windmill_meadow_shut.js'
import { makeRoom, openGround } from './windmill_meadow_room.js'

const T = 24, INK = '#253342', mix = (a, b, k) => a + (b - a) * k, frac = v => v - Math.floor(v)
const span = (v, a, b) => clamp((v - a) / (b - a), 0, 1), ease = k => k * k * (3 - 2 * k)
const px = v => v * T + 12
// Where it lies in the lane: middle of the picture and ground line.
const LANE = [56.7 * T + 12, 24 * T + 19]
const NAPS = { fight: [51, 28], bread: [28, 19], flute: [54, 13], lullaby: [9, 30] }
const CART = [51, 21], SNORE = 4

// ---- Clock: server seconds from the newest state, carried on smoothly ----
// One frame has one time: a newer state counts from the next frame on, or the two halves would differ.
let offset = null, frame = null, used = 0
const known = new WeakSet()
function clock(m, t) {
  if (t !== frame) { frame = t; used = offset }
  if (!known.has(m)) {
    known.add(m)
    const d = t - m.now
    offset = offset === null || Math.abs(d - offset) > .6 ? d : mix(offset, d, .15)
    if (used === null || Math.abs(used - offset) > .5) used = offset
  }
  return t - used
}

// ---- Pictures, painted once each ----
const baked = new Map()
function picture(key, paint) {
  let img = baked.get(key)
  if (img) return img
  const p = paint()
  img = document.createElement('canvas')
  img.width = p.w; img.height = p.h; img.ax = p.ax; img.ay = p.ay
  img.getContext('2d').putImageData(new ImageData(p.data, p.w, p.h), 0, 0)
  baked.set(key, img)
  return img
}
// Drawn with the ground point at (x, y), turned and squashed around it.
function put(c, img, x, y, { angle = 0, sx = 1, sy = 1 } = {}) {
  if (!angle && sx === 1 && sy === 1) return c.drawImage(img, Math.round(x * 2) / 2 - img.ax, Math.round(y * 2) / 2 - img.ay)
  c.save(); c.translate(x, y); c.rotate(angle); c.scale(sx, sy); c.drawImage(img, -img.ax, -img.ay); c.restore()
}
const lying = o => picture('lie' + JSON.stringify(o), () => lie(o.breath, o))
const upright = o => picture('up' + JSON.stringify(o), () => up(o))
const small = (name, paint, w, h, ax, ay) => picture(name, () => { const p = new Pix(w, h, ax, ay); paint(p); return p })
const BIRD = pose => small('bird' + pose, p => bird(p, pose), 22, 20, 11, 17)
const CAPTAIN = pose => small('captain' + pose, p => captain(p, pose), 30, 28, 15, 24)
const LOAF = () => small('loaf', bread, 22, 16, 11, 12), PIPE = () => small('flute', flute, 22, 8, 3, 5)
const WAGON = () => { const [w, h, ax, ay, paint] = PROPS.flourcart; return small('wagon', paint, w, h, ax, ay) }
const COVER = () => { const [w, h, ax, ay, paint] = PROPS.flourcart; return small('wagonCover', p => { paint(p); tarp(p) }, w, h, ax, ay) }

// Rises for the first part of a snore and falls in the second, in steps so that few pictures exist.
const breathing = now => { const k = frac(now / SNORE); return k < .45 ? ease(k / .45) : k < .55 ? 1 : 1 - ease((k - .55) / .45) }
const steps = (v, n = 8) => Math.round(v * n) / n
const topOf = (breath, dx) => { const rx = 40, ry = 28 + breath * 5; return -36 - breath * 5 - ry * Math.sqrt(Math.max(0, 1 - ((dx - 9) / rx) ** 2)) }

// ---- Effects ----
function dust(art, x, y, k, n = 7, wide = 60) {
  if (k <= 0 || k >= 1) return
  for (let i = 0; i < n; i++) { const a = (i / (n - 1) - .5) * 2; art.oval(x + a * wide * (.5 + k * .6), y - Math.sin(k * 3.1) * (6 + i % 3 * 3), 5 * (1 - k) + 1, 4 * (1 - k) + 1, '#e9ddbfcc') }
}
function note(c, x, y, col, big = 1) {
  c.fillStyle = col
  c.beginPath(); c.ellipse(x, y, 2.6 * big, 2 * big, -.4, 0, 7); c.fill(); c.fillRect(x + 1.6 * big, y - 9 * big, 1.3 * big, 9 * big); c.fillRect(x + 1.6 * big, y - 9 * big, 4.5 * big, 2 * big)
}
const TINTS = ['#fff3b0', '#ffc6d8', '#bfeaff', '#d4f5b4']
function notes(c, x, y, now, n = 4, far = 60, dir = 1) {
  for (let i = 0; i < n; i++) { const k = frac(now * .42 + i / n); c.globalAlpha = Math.min(1, (1 - k) * 2.4); note(c, x + dir * k * far, y - 8 - k * 24 + Math.sin(k * 9 + i) * 5, INK, 1.12); note(c, x + dir * k * far, y - 8 - k * 24 + Math.sin(k * 9 + i) * 5, TINTS[i % 4]) }
  c.globalAlpha = 1
}
function snoreText(c, x, y, now) {
  c.textAlign = 'center'; c.lineJoin = 'round'
  for (let i = 0; i < 3; i++) {
    const k = frac(now / SNORE + .55 + i * .13)
    if (k > .62) continue
    c.globalAlpha = Math.min(1, k * 9, (.62 - k) * 6); c.font = `bold ${9 + i * 3}px system-ui`
    c.strokeStyle = INK; c.lineWidth = 2.6; c.strokeText('Z', x - 8 - i * 9 - k * 14, y - i * 9 - k * 20); c.fillStyle = '#fff8cc'; c.fillText('Z', x - 8 - i * 9 - k * 14, y - i * 9 - k * 20)
  }
  c.globalAlpha = 1
}

// ---- Snorlax ----
// What it looks like now: a picture, where, and what floats around it.
function awake(m, now) {
  const { way, phase, at, n } = m.move, a = now - at, [x, y] = LANE
  const sit = (o, more) => ({ img: upright({ sit: true, ...o }), x: x - 26, y, ...more }), stand = (o, more) => ({ img: upright(o), x: x - 30, y, ...more })
  if (phase === 'wait') return sit({ eyes: 'dizzy', mouth: 'chew', arms: 'out' }, { stars: 1 })
  if (phase === 'leave') return stand({ turn: -1 })
  if (phase === 'hands') {
    const jolt = Math.exp(-a * 3.5) * Math.sin(a * 22)
    return { img: lying({ breath: way === 'bread' ? steps(.3 + .2 * Math.sin(now * 5), 4) : steps(breathing(now)), eyes: n > 2 ? 'half' : n > 1 ? 'one' : 'shut', mouth: way === 'bread' && n > 1 ? 'chew' : 'smile' }),
      x, y, angle: way === 'flute' ? jolt * .03 : 0, sx: 1 + jolt * .012, lying: true, sniff: way === 'bread', low: true }
  }
  // Getting up is a little jump in the squash of the picture.
  const pop = b => { const k = a - b; return k < 0 || k > .5 ? {} : { sy: 1 + Math.sin(k * 12) * .1 * (1 - k * 2), sx: 1 - Math.sin(k * 12) * .08 * (1 - k * 2) } }
  if (way === 'bread') {
    if (a < .8) return { img: lying({ breath: .5, eyes: 'half', mouth: 'chew' }), x, y, lying: true }
    if (a < 2.5) return sit({ turn: -1, arms: a < 1.6 ? 'reach' : 'belly', mouth: a > 1.7 ? 'wide' : 'smile' }, pop(.8))
    if (a < 5) return sit({ mouth: frac(a * 2.4) < .5 ? 'chew' : 'smile', arms: 'belly', eyes: 'happy' }, { crumbs: a, sy: 1 + Math.sin(a * 15) * .012 })
    if (a < 6.4) return sit({ mouth: 'wide', arms: 'up', eyes: 'happy' }, { ...pop(5), hearts: a - 5 })
    if (a < 7.6) return sit({ turn: a < 7 ? -1 : 1, arms: 'belly' }, { rumble: a - 6.4, angle: Math.sin(a * 40) * .012 })
    return stand({ turn: -1 }, { ...pop(7.6), alert: a > 8 })
  }
  if (way === 'flute') {
    if (a < .8) return { img: lying({ breath: .4, eyes: 'half' }), x, y, lying: true }
    const beat = Math.sin(a * 3.9)
    if (a < 5) return sit({ turn: beat > .4 ? 1 : beat < -.4 ? -1 : 0, eyes: 'happy', arms: 'belly' }, { ...pop(.8), angle: beat * .09, tune: 1 })
    if (a < 6.6) return sit({ mouth: 'wide', eyes: 'shut', arms: 'up' }, { ...pop(5), yawn: a - 5 })
    return stand({ turn: beat > 0 ? 1 : -1, step: beat > 0 ? 1 : -1, eyes: 'happy', arms: beat > 0 ? 'belly' : 'down' }, { ...pop(6.6), angle: beat * .07, tune: 1 })
  }
  if (way === 'lullaby') {
    if (a < 1.4) return { img: lying({ breath: .3, eyes: 'one' }), x, y, lying: true }
    if (a < 5) return sit({ turn: a < 2.6 ? 0 : a < 3.6 ? -1 : 1, arms: 'belly' }, { ...pop(1.4), ask: a > 2.8 && a < 4.6 })
    return stand({ turn: -1 }, pop(5))
  }
  if (a < 2.2) return sit({ eyes: 'dizzy', mouth: 'chew', arms: 'out' }, { stars: 1, angle: Math.sin(a * 5) * .05 })
  if (a < 4) return sit({ eyes: 'half', arms: 'belly' }, { rumble: a - 2.2, angle: a > 2.6 ? Math.sin(a * 40) * .012 : 0 })
  if (a < 6) return sit({ eyes: 'happy', mouth: 'wide', arms: a < 4.7 ? 'up' : 'reach', turn: -1 }, { ...pop(4), five: a - 4.7 })
  return stand({ turn: -1 }, pop(6))
}
// Its way to the place where it sleeps next.
function walking(m, now) {
  let left = Math.max(0, now - m.walk.at) * m.walk.speed
  const path = m.walk.path, foot = Math.sin((now - m.walk.at) * 6.2)
  let at = path.at(-1), dx = -1, dy = 0
  for (let i = 1; i < path.length; i++) {
    const [a, b] = path[i - 1], [u, v] = path[i], far = Math.hypot(u - a, v - b)
    if (far && left <= far) { at = [mix(a, u, left / far), mix(b, v, left / far)]; dx = u - a; dy = v - b; break }
    left -= far
  }
  const back = dy < 0 && -dy > Math.abs(dx) * 1.4, turn = back ? 0 : Math.abs(dx) * 1.4 < dy ? 0 : Math.sign(dx)
  const gay = m.nap === 'flute' || m.move?.way === 'flute'
  return { img: upright({ turn, back, step: foot > .3 ? 1 : foot < -.3 ? -1 : 0, eyes: gay ? 'happy' : 'open' }), x: at[0], y: at[1] + 8 - Math.abs(foot) * 2,
    angle: foot * (gay ? .1 : .055), tune: gay, follow: gay && dx, walks: foot }
}
// How far the arm is up, a seconds into the pat.
const raised = a => steps(ease(Math.min(span(a, 0, .4), 1 - span(a, 1.8, 2.2))))
// It sleeps on when somebody says hello, and something moves: an ear, the belly or all of it, in turn.
const HELLO = 2.4, FED = 4.3
function hello(m, now) {
  const f = m.fx?.findLast(q => q[1] === 'paw'), a = f ? now - f[2] : -1
  return a >= 0 && a < HELLO ? { a, kind: (f[4] || 0) % 3 } : null
}
function greeted(o, m, now) {
  const h = hello(m, now), breath = steps(breathing(now))
  if (!h || !o.asleep) return o
  const { a, kind } = h, b = a - .35, on = b > 0
  if (kind === 0) return { ...o, img: lying({ breath, ears: on && b < 1.2 && Math.floor(b * 7) % 2 ? 2 : 0 }), hello: a }
  if (kind === 1) return { ...o, sy: 1 + (on ? Math.sin(b * 15) * .05 * Math.exp(-b * 2.5) : 0), hello: a }
  const k = on ? ease(Math.min(span(b, 0, .5), 1 - span(b, 1.2, 1.8))) : 0
  return { ...o, img: lying({ breath, roll: -Math.round(k * 2) }), x: o.x - k * 4, hello: a }
}
const patting = (...q) => picture('pat' + q, () => pat(...q))
function pose(m, now) {
  if (m.walk) return walking(m, now)
  if (m.move) return awake(m, now)
  if (m.nap) {
    const [cx, cy] = NAPS[m.nap], x = px(cx), y = cy * T + 19, fed = m.fx?.findLast(f => f[1] === 'gulp'), b = fed ? now - fed[2] : -1
    if (b >= 0 && b < FED) {
      const mouth = b < .7 ? 'wide' : b < 2 && frac(b * 2.4) < .5 ? 'chew' : 'smile', nods = b > 2.1
      if (m.up) return { img: upright({ sit: true, turn: -1, mouth, eyes: b < 2 ? 'happy' : 'open', arms: nods && b < 3.8 ? 'reach' : 'belly' }), x, y }
      return { img: lying({ breath: .3, mouth, arm: !nods }), x, y, lying: true, asleep: true, pat: nods ? b - 2.1 : undefined }
    }
    if (m.up) {
      const k = frac(now / 7)
      return m.nap === 'fight' ? { img: upright({ sit: true, arms: k > .55 && k < .75 ? 'up' : 'down', eyes: 'half' }), x, y }
        : m.nap === 'bread' ? { img: upright({ sit: true, arms: 'belly', eyes: k < .06 ? 'shut' : 'open', turn: 1 }), x, y, rumble: (k - .6) * 7 }
          : { img: upright({ sit: true, eyes: 'happy', arms: 'belly', turn: Math.sin(now * 1.6) > 0 ? 1 : -1 }), x, y, angle: Math.sin(now * 1.6) * .06, tune: 1 }
    }
    const jump = Math.min(...(m.hop || []).map(h => h == null || h === false ? 9 : Math.abs((now - h - .5) % 1)))
    const dent = now - Math.max(-99, ...(m.hop || []).filter(Number)) < 3 ? Math.exp(-jump * 5) : 0
    return { img: lying({ breath: steps(breathing(now)) }), x, y, sy: 1 - dent * .1, sx: 1 + dent * .04, lying: true, tune: m.nap === 'flute' && 'soft', asleep: true }
  }
  // Asleep in the lane, and what a push does.
  const [x, y] = LANE, breath = steps(breathing(now)), shove = (m.shove || []).filter(Number).map(v => now - v).filter(v => v > 0)
  const out = { img: lying({ breath }), x, y, lying: true, asleep: true }
  if (shove.length) return { ...out, img: lying({ breath: .25, dent: -26 }), x: x + Math.sin(now * 38) * .6, asleep: false }
  if (!m.react) return out
  const [kind, at] = m.react, a = now - at
  if (kind === 'pat') {
    // One eye half open: somebody steps under its paw, and gets a pat.
    const on = typeof at === 'number' && a < 2.2
    return { ...out, img: lying({ breath: .3, eyes: !at || a < 1.9 ? 'peek' : 'shut', mouth: on && a > .4 && a < 1.9 ? 'soft' : 'smile', arm: !on }), pat: on ? a : undefined, asleep: false }
  }
  if (kind === 'boing' && a < 1.3) return { ...out, img: lying({ breath: a < .12 ? .1 : 1 }), sy: 1 + Math.sin(a * 21) * .12 * Math.exp(-a * 3), sx: 1 - Math.sin(a * 21) * .05 * Math.exp(-a * 3), asleep: false }
  if (kind === 'giggle' && a < 2) return { ...out, img: lying({ breath: .5, eyes: 'happy', mouth: 'chew' }), angle: Math.sin(a * 26) * .018, asleep: false, laugh: a }
  if (kind === 'roll' && a < 2.4) {
    // Over towards the two and back again with a thump.
    const k = a < .5 ? ease(a / .5) : a < 1.1 ? 1 : 1 - ease(span(a, 1.1, 1.7))
    return { ...out, img: lying({ breath: .4, roll: Math.round(k * 3) - (a > 1.7 && a < 1.9 ? 1 : 0) }), x: x + k * 11, angle: k * .07, asleep: false, thump: a - 1.7 }
  }
  return out
}
function snorlax(c, art, m, o, now) {
  const { x, y } = o
  put(c, o.img, x, y, o)
  if (o.asleep) snoreText(c, x - 58, y - 52, now)
  if (o.stars) for (let k = 0; k < 4; k++) { const a = now * 3 + k * 1.57; art.rect(x + Math.cos(a) * 26 - 1.5, y - 104 + Math.sin(a) * 6, 3, 3, '#ffe27a') }
  if (o.tune === 'soft') { if (frac(now / SNORE) > .5) notes(c, x - 60, y - 54, now, 2, 26, -1) } else if (o.tune) notes(c, x + 20, y - 92, now, 3, 40)
  if (o.hearts > 0) for (let k = 0; k < 4; k++) drawHeart(c, x - 34 + k * 23, y - 104 - ((o.hearts * 24 + k * 9) % 30))
  if (o.crumbs) for (let k = 0; k < 6; k++) { const q = frac(o.crumbs * 1.6 + k / 6); art.rect(x - 14 + k * 5 + (k % 2 ? 1 : -1) * q * 12, y - 72 + q * q * 52, 2, 2, '#e0a860') }
  if (o.rumble > 0 && o.rumble < 1.3) for (let k = 0; k < 3; k++) { const q = frac(o.rumble * 1.4 + k / 3); c.strokeStyle = `rgba(37,51,66,${.7 * (1 - q)})`; c.lineWidth = 2; for (const s of [0, Math.PI]) { c.beginPath(); c.arc(x, y - 36, 34 + q * 22, s - .5, s + .5); c.stroke() } }
  if (o.laugh !== undefined) for (let k = 0; k < 3; k++) { c.font = 'bold 9px system-ui'; c.textAlign = 'center'; c.fillStyle = '#fff8cc'; c.strokeStyle = INK; c.lineWidth = 2.4; const q = frac(o.laugh * 1.3 + k / 3); c.strokeText(tr('嘿'), x - 78 + k * 13, y - 50 - q * 14); c.fillText(tr('嘿'), x - 78 + k * 13, y - 50 - q * 14) }
  if (o.sniff) for (let k = 0; k < 2; k++) { const q = frac(now * 1.4 + k * .5); art.line(x - 82 - (1 - q) * 14, y - 24 + k * 5, x - 77 - (1 - q) * 14, y - 24 + k * 5, '#fff8e0cc', 1.5) }
  if (o.alert) drawEmote(c, EMOTES.alert, x, y, now, 104)
  if (o.ask) drawEmote(c, EMOTES.question, x, y, now, 104)
  if (o.thump > 0) dust(art, x, y, o.thump / .7, 9, 80)
  if (o.five > 0) for (let k = 0; k < 8 && o.five < .4; k++) { const a = k * .785; art.line(x - 66 + Math.cos(a) * 8, y - 44 + Math.sin(a) * 8, x - 66 + Math.cos(a) * (14 + o.five * 20), y - 44 + Math.sin(a) * (14 + o.five * 20), '#fff4b8', 2) }
}
// What lies in the grass catches the light every few seconds: a star on the flute, small ones around it.
// Drawn after the night tint, to be just as clear in the dark.
function glint(art, x, y, t) {
  for (const [u, v, from, size] of [[7, -7, 0, 7], [-9, -4, .55, 4], [1, -10, 1.1, 3]]) {
    const k = frac((t - from) / 2.4) * 2.4, r = k < .8 ? Math.round(Math.sin(k / .8 * Math.PI) * size) : 0
    if (!r) continue
    art.rect(x + u - r, y + v - .5, r * 2 + 1, 2, '#fff3a8'); art.rect(x + u - .5, y + v - r, 2, r * 2 + 1, '#fff3a8')
    art.rect(x + u - 1, y + v - 1, 3, 3, '#ffffff')
  }
}
function drawHeart(c, x, y) { c.fillStyle = '#ff7f98'; c.beginPath(); c.arc(x - 2.4, y, 2.8, 0, 7); c.arc(x + 2.4, y, 2.8, 0, 7); c.fill(); c.beginPath(); c.moveTo(x - 5, y + 1); c.lineTo(x + 5, y + 1); c.lineTo(x, y + 7); c.fill() }

// Sparrows ride up and down on the belly and take off when it moves.
function belly(c, o, m, now, many) {
  const breath = breathing(now), calm = o.lying && o.asleep
  for (let i = 0; i < many; i++) {
    const dx = -20 + i * 15 + i % 2 * 4, hop = Math.max(0, Math.sin(clamp((frac(now / SNORE) - .5 - i * .02) * 12, 0, Math.PI))) * 6
    if (calm) put(c, BIRD(frac(now * .23 + i * .37) < .12 ? 'peck' : 'sit'), o.x + dx, o.y + topOf(breath, dx) + 2 - hop, { sx: i % 2 ? -1 : 1 })
    else { const a = now * 2.2 + i * 1.3; put(c, BIRD('fly' + (frac(now * 7 + i * .3) < .5 ? 1 : 0)), o.x + dx + Math.cos(a) * 26, o.y - 112 + Math.sin(a * 1.3) * 9, { sx: Math.sin(a) > 0 ? -1 : 1 }) }
  }
}

// ---- Flour cart ----
const cartAt = (cart, now) => {
  if (cart.at === false || cart.at === null || now < cart.at) return [px(cart.way[0][0]), px(cart.way[0][1]), 0]
  let left = (now - cart.at) * cart.speed
  for (let i = 1; i < cart.way.length; i++) {
    const [a, b] = cart.way[i - 1].map(px), [u, v] = cart.way[i].map(px), far = Math.hypot(u - a, v - b)
    if (left <= far) return [mix(a, u, left / far), mix(b, v, left / far), 1]
    left -= far
  }
  return [...cart.way.at(-1).map(px), 1]
}
function trail(art, points, upto = 1e9) {
  let done = 0
  for (let i = 1; i < points.length; i++) {
    const [a, b] = points[i - 1], [u, v] = points[i], far = Math.hypot(u - a, v - b)
    for (let d = 0; d < far && done + d < upto; d += 5) { const h = Math.sin((done + d) * 7.3) * 43758.5, r = frac(h), k = d / far; art.oval(mix(a, u, k) + r * 5 - 2.5, mix(b, v, k) + 9 + frac(h * 7) * 5, 1.3 + r * 2.2, .8 + r * 1.2, '#fffdf4d0') }
    done += far
  }
}

// ---- The three ----
const smooth = new Map()
function placeOf(spot, t) {
  const at = [spot.px ?? px(spot.x), spot.py ?? px(spot.y)], old = smooth.get(spot.id)
  if (!old || Math.hypot(old.x - at[0], old.y - at[1]) > 60) { smooth.set(spot.id, { x: at[0], y: at[1], t }); return at }
  const k = 1 - Math.exp(-Math.min(.2, Math.max(0, t - old.t)) * 9)
  old.x = mix(old.x, at[0], k); old.y = mix(old.y, at[1], k); old.t = t
  return [old.x, old.y]
}
// The captain is missing while it sits on somebody's head.
function flock(c, x, y, t, n, near, away) {
  for (let i = away ? 1 : 0; i < n; i++) {
    const a = i * 2.4 + .6, r = near ? 17 + i % 3 * 6 : 26 + i % 3 * 9, step = Math.floor(t * .5 + i * .37), k = frac(t * .5 + i * .37)
    const u = x + Math.cos(a + (step % 5) * .22) * r, v = y + Math.sin(a + (step % 5) * .22) * r * .55 + 4
    objectsOf.push([v, () => put(c, i ? BIRD(k < .55 ? 'peck' : 'sit') : CAPTAIN(k < .4 ? 'peck' : 'sit'), u, v - (k > .9 ? Math.sin((k - .9) * 31) * 4 : 0), { sx: (step + i) % 2 ? 1 : -1 })])
  }
}
let objectsOf = []

// ---- What the three show the two ----
// Seconds after the button: the finger in the wind, the sheaf that lands in the arms, the whistle and
// the captain that comes for it. `last` is when the hands are free again.
const JOINT = { wind: { up: .5, last: 3 }, straw: { from: .2, land: .95, last: 3 }, bird: { from: .7, land: 1.5, last: 2 }, spin: { stop: 2.3, last: 4 } }
const TEACHER = { wind: 'mead_pu', straw: 'mead_duo', bird: 'mead_maili', spin: 'road_trainer_xiaoshu' }
// What trainer i does along: { kind, a (seconds), at (the teacher), first (whether i asked) }, or null.
function joint(trip, i, pos, t, solo) {
  const m = trip?.mead, fx = m?.fx?.findLast(f => JOINT[f[1]]), p = pos[i]
  if (!fx || !p) return null
  const [, kind, at, seat] = fx, a = clock(m, t) - at, spot = trip.spots?.find(s => s.id === TEACHER[kind])
  if (a < 0 || a > JOINT[kind].last || !spot) return null
  const q = [spot.px ?? px(spot.x), spot.py ?? px(spot.y)]
  if (seat !== i && !(kind === 'wind' || kind === 'spin' ? solo || Math.hypot(q[0] - p[0], q[1] - p[1]) < 130 : m.worn?.[i] === kind)) return null
  // In the wind each lifts the outer hand, away from the friend.
  const o = pos[1 - i], out = o && Math.abs(o[0] - p[0]) < 40 && Math.abs(o[1] - p[1]) < 30 ? Math.sign(p[0] - o[0]) || (i ? 1 : -1) : wayTo(p, q)
  return { kind, a, at: q, first: seat === i, out }
}
const wayTo = (p, q) => q[0] < p[0] ? -1 : 1
// Whether the straw or the captain has reached the head: until then it is still in the air.
const landed = (s, i, t) => { const m = s.scene.trip?.mead, f = m?.fx?.findLast(q => q[1] === m.worn?.[i]); return !f || clock(m, t) - f[2] >= JOINT[f[1]].land }
// The sheaf and the captain on their way over.
function flying(art, c, objects, trip, pos, t) {
  for (const i of [0, 1]) {
    const g = joint(trip, i, pos, t)
    if (!g || !JOINT[g.kind].from) continue
    const { from, land } = JOINT[g.kind], k = span(g.a, from, land), p = pos[i], d = wayTo(p, g.at), [x0, y0] = [g.at[0] - d * 10, g.at[1] - 12]
    if (k <= 0 || k >= 1) continue
    const sheafs = g.kind === 'straw', x1 = p[0] + (sheafs ? d * 14 : 0), y1 = p[1] + (sheafs ? 2 : -31), u = mix(x0, x1, k), v = mix(y0, y1, k) - Math.sin(k * Math.PI) * 26
    objects.push([Math.max(p[1], g.at[1]) + 20, () => {
      if (!sheafs) return put(c, BIRD('fly' + (frac(t * 7) < .5 ? 1 : 0)), u, v, { sx: d > 0 ? -1 : 1 })
      if (g.first) { c.save(); c.translate(u, v); c.rotate(-d * (1 - k) * 2.4); sheafAt(c, 0, 0); c.restore() }
      for (let n = 0; n < 6; n++) { const q = clamp(k - n * .05, 0, 1); art.rect(mix(x0, x1, q) - 4 + n * 3 % 9, mix(y0, y1, q) - Math.sin(q * Math.PI) * 26 - 8 + n * 5 % 11, 3, 1, n % 2 ? '#edc75c' : '#c9972f') }
    }])
  }
}
// Round and round, faster and faster; then the ground goes on turning for a while.
const whirl = a => Math.floor(a * a * 2.4 + a * 3) % 8
function dizzy(art, x, y, t) {
  for (let n = 0; n < 3; n++) { const a = t * 5 + n * Math.PI * 2 / 3, u = x + Math.cos(a) * 11, v = y - 33 + Math.sin(a) * 3.5; art.rect(u - 2.5, v - 1.5, 5, 3, INK); art.rect(u - 1.5, v - 2.5, 3, 5, INK); art.rect(u - 1.5, v - .5, 3, 1, '#ffe066'); art.rect(u - .5, v - 1.5, 1, 3, '#ffe066') }
}
// How they stand for it, as holds() returns them.
function along(art, c, g, x, y, t, p) {
  const d = wayTo([x, y], g.at), face = d > 0 ? 6 : 2, { a, kind } = g
  if (kind === 'wind') {
    return { x, face: 0, hands: null }  // still, the face to whoever watches
  }
  if (kind === 'spin') {
    const round = a < JOINT.spin.stop, sway = round ? 0 : Math.round(Math.sin(a * 6) * 2)
    return { x: x + sway, face: round ? whirl(a) : 0, hands: null, over() { if (!round) dizzy(art, x + sway, y, a) } }
  }
  if (kind === 'bird') {
    const sounds = a > .2 && a < 1.2
    return a > 1.6 ? null : { x, face, hands: null, over() { if (sounds) notes(c, x + d * 14, y - 14, a + 1, 2, 30, d) } }
  }
  // The sheaf comes down in front of whoever asked, and stands there for a while.
  const { land, last } = JOINT.straw
  return { x, face, hands: null, under() { if (g.first && a >= land) { c.globalAlpha = 1 - span(a, last - .15, last); sheafAt(c, x + d * 15, y + 2); c.globalAlpha = 1 } } }
}
// Where each of the two is while they work, sit or do something along; and room for it
// (windmill_meadow_room.js). pos: ground points; back come the ones to draw. busy(i): their place at a
// thing of the map or on a seat.
export function room(s, pos, here, busy, rows, t) {
  const trip = s.scene.trip, m = trip?.mead, mv = m?.move, p = s.players
  const free = i => here[i] && !p[i].moving && !p[i].ride, asleep = m && m.crumbs && !m.gone
  const at = [0, 1].map(i => {
    if (!free(i)) return null
    const own = busy(i)
    if (own) return own
    if (typeof m?.shove?.[i] === 'number') return [...pos[i], 1]
    const near = Math.hypot(pos[i][0] - CLOSE, pos[i][1] - LANE[1]) < 170
    if (mv?.phase === 'hands' && mv.lead === i && near) return [pos[i][0] + crept(mv, pos[i]), pos[i][1], 1]
    const g = joint(trip, i, pos, t, s.solo)
    return g?.first ? [...pos[i], wayTo(pos[i], g.at)] : null
  })
  // The captain on the head of whoever stands in front would hide the friend behind.
  if (!at[0] && !at[1] && free(0) && free(1)) {
    const low = pos[1][1] >= pos[0][1] ? 1 : 0
    if (m?.worn?.[low] === 'bird') at[1 - low] = [...pos[1 - low], 0, 62]
  }
  const mine = [0, 1].map(i => free(i) && !(mv?.phase === 'show'))
  return makeRoom(pos.map((q, i) => here[i] ? q : null), at, mine, openGround(rows, (x, y) => !!asleep && x > CLOSE && y > 22 * T && y < 26 * T), t).map((q, i) => q || pos[i])
}
export { stepping } from './windmill_meadow_room.js'

// ---- Camera ----
// Big as it is, its face has to be in the picture while it sits up, stands and walks away: the camera
// looks up as far as the two stay in it, and after the battle, when it comes round the two, to the side
// as well: its face stays clear of the buttons there. feet: the ground points to keep.
// mine: in a picture of two halves the trainer this half belongs to, and how much the two are beside each
// other (1) rather than above (0). It turns to the middle between the
// two, wherever that trainer walks, so that nobody misses the great moment because the friend is away.
const TALL = 134, LOW = 84, FLOOR = 26, FACE_ROOM = 118, BELLY_ROOM = 60, looks = new Map()
const ASIDE = [150, 90], FOLLOWS = 300, ABOVE = 210 // so far its face can be in one half with the trainer
const faceOf = o => o.lying ? [o.x - 70, o.y - 40] : [o.x, o.y - 90]
export const faceNow = (m, t) => faceOf(pose(m, clock(m, t)))
// What the slanting line between two halves must not run through while it gets up: its face, by seat.
// Both halves cannot have it when one is above the other: it belongs to whoever wakes it, all the time, or
// to the friend while the other one is far away.
// at: where they stand, or null.
// It comes and goes little by little: the box then lies between the trainer and the face.
// Never higher than what a half can hold together with the feet.
const gaze = { k: 0, t: -1e9, seat: 0 }
export function faceBoxes(trip, at, t) {
  const m = trip?.mead, out = [[], []], g = gaze, dt = t - g.t
  g.t = t
  if (!m || m.crumbs === undefined || m.gone || !(m.walk || m.move)) { g.k = 0; return out }
  const [u, v] = faceNow(m, t), far = at.map(p => p ? Math.hypot(u - p[0], v - p[1] + 16) : 1e9), lead = +!!m.move?.lead, i = far[lead] < FOLLOWS ? lead : 1 - lead
  const sees = (one.owner === undefined || one.owner === i) && far[i] < FOLLOWS - 25 && Math.abs(v - at[i][1] + 16) < ABOVE - 25
  if (dt < 0 || dt > 1 || sees && g.seat !== i) g.k = +sees; else g.k = clamp(g.k + (sees ? dt : -dt), 0, 1)
  if (sees) g.seat = i
  const p = at[g.seat], k = ease(g.k) * (1 - ease(one.k)) // less and less while the halves become one
  if (k && p) { const x = mix(p[0], u, k), y = mix(p[1] - 20, v, k); out[g.seat].push({ box: [x - 30 * k, Math.max(y - 34 * k, p[1] - 180), x + 30 * k, y + 18 * k] }) }
  return out
}
// Whoever is there when it wakes up stands and watches (road_gather on the server), and for two of them it is one
// picture until that scene is over: it follows Snorlax and holds both trainers, from further away when need be.
// It comes and goes little by little. With one of them alone it stays the usual picture of two halves, and only
// the half of `owner`, who is beside Snorlax, looks up at it.
// step: once a frame. at: where the two stand; usual: the middle of each half of the usual picture. Gives how many times more of the world the picture shows.
// FAR: more than this and a frame takes over one and a half times as long as usual.
const FAR = 1.8, COMES = 1.2, GOES = .4, PACE = 110 // times; seconds; seconds; pixels a second
const LAND = [64 * T, 48 * T] // no picture shows more than the map
const one = { on: false, k: 0, far: 1, at: null, off: null, rest: null, takes: COMES, owner: undefined, t: 0 }
const START = { ...one }
export const noPicture = () => { Object.assign(one, START) }
export const onePicture = () => one.k ? { k: ease(one.k), at: one.at, led: one.on } : null
const bodyBox = p => [p[0] - 16, p[1] - 48, p[0] + 16, p[1] + 10], bigBox = o => o.lying ? [o.x - 100, o.y - 78, o.x + 74, o.y + 4] : [o.x - 50, o.y - 126, o.x + 50, o.y + 4]
// Where the camera of seat i looks: usual is its own place. Whoever walks on while the picture goes stays in it.
export const lookFrom = (usual, i, people, w, h) => {
  const k = ease(one.k), b = bodyBox(people[i])
  // Coming together only what parts it from the one picture gets less, so the halves cannot pass each other;
  // going, it returns to where the usual half is by then.
  return k && k < 1 ? usual.map((v, n) => clamp(one.on ? one.at[n] + one.off[i][n] * (1 - k) : v + (one.at[n] - v + one.rest[i][n]) * k,
    b[n + 2] - [w, h][n] / 2, b[n] + [w, h][n] / 2)) : k ? one.at : usual
}
const around = list => [0, 1, 2, 3].map(n => Math[n < 2 ? 'min' : 'max'](...list.map(b => b[n])))
// For the tests: where it is, and its face.
export const where = (m, t) => { const o = pose(m, clock(m, t)); return { box: bigBox(o), face: faceOf(o) } }
// Everything it is going to need, so that the picture stands still while they look.
function scenery(m, o, at) {
  const all = [...at.map(bodyBox), bigBox(o)], way = m.move?.way || m.nap
  if (m.move && m.move.phase !== 'leave') all.push(bigBox({ x: LANE[0], y: LANE[1], lying: true }), bigBox({ x: LANE[0] - 28, y: LANE[1] }))
  // Out of the lane it goes up the path, after the bread along the road.
  if (m.move && way !== 'fight') all.push(bigBox(way === 'bread' ? { x: px(52), y: LANE[1] } : { x: px(54), y: LANE[1] - 66 }))
  if (way === 'fight') {
    all.push(bigBox({ x: px(NAPS.fight[0]), y: NAPS.fight[1] * T + 19, lying: true }))
    // Whoever watches from near steps aside for it.
    if (at.some(p => Math.hypot(p[0] - px(53), p[1] - px(24)) < 168)) all.push(bodyBox([px(47), px(27)]))
  }
  return around(all)
}
export function step(trip, at, usual, w, h, t) {
  const g = one, [cx, cy] = [0, 1].map(n => (usual[0][n] + usual[1][n]) / 2), m = trip?.mead, dt = clamp(t - g.t, 0, .1)
  if (t - g.t > 1 || t < g.t || !m || m.crumbs === undefined || m.gone) noPicture()
  g.t = t
  if (!m || m.crumbs === undefined || m.gone) return 1
  const o = pose(m, clock(m, t)), awake = !!(m.walk || m.move), size = [w, h], need = awake ? scenery(m, o, at) : around([...at.map(bodyBox), bigBox(o)])
  const on = m.crowd?.length === 2, turns = on !== g.on
  g.on = on
  const gap = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]), seen = usual.map((c, i) => [c[0] + (looks.get(i)?.u || 0), c[1] + (looks.get(i)?.d || 0)]) // where each half looks now
  if (on) {
    // Once it lies there they talk about it: all of it stays above the box, and first of all its face.
    const box = [...need.slice(0, 3), need[3] + (!awake || (m.move?.way || m.nap) === 'fight' ? 60 : 0)]
    // Room for the buttons at the sides, as far as there is any.
    const wants = clamp(Math.max((need[2] - need[0]) / w / .8, (box[3] - box[1]) / h / .92), 1, FAR), soft = 1 - Math.exp(-dt * 2.2)
    // Where it is too far off for one picture with a friend who has just come, the two themselves come first.
    const two = around(at.map(bodyBox)), holds = (p, far) => p.map((v, n) => { const half = size[n] * far / 2, a = two[n + 2] - half, b = two[n] + half; return a < b ? clamp(v, a, b) : v })
    const goal = far => holds([cx, cy].map((v, n) => {
      const half = size[n] * far / 2, high = box[n + 2] - box[n], pad = Math.max(0, Math.min([.1, .04][n] * half * 2, half - high / 2))
      return Math.min(Math.max(v, box[n + 2] + pad - half), box[n] - pad + half)
    }), far)
    if (!g.k) { g.far = wants; g.at = goal(wants) }
    // off: how far each half is from it, counted from where the half really looks at the edge of the map.
    const k = ease(g.k), see = c => c.map((v, n) => clamp(v, size[n] / 2, LAND[n] - size[n] / 2))
    if (turns) g.off = seen.map(c => see(c).map((v, n) => v - g.at[n]))
    // As soon as both halves show the same they are one picture, and it goes on from there.
    if (k < 1 && gap(...g.off) * (1 - k) < 3) { g.at = g.at.map((v, n) => v + (g.off[0][n] + g.off[1][n]) / 2 * (1 - k)); g.k = 1; g.far = mix(1, g.far, k) }
    const was = g.at
    g.far += (wants - g.far) * soft
    const to = goal(g.far)
    g.at = g.at.map((v, n) => v + (to[n] - v) * soft)
    // It may walk faster than the picture turns: what has got outside comes back in soon, without a jump.
    const now = around([...at.map(bodyBox), bigBox(o)]), into = (v, a, b, most) => v + clamp(clamp(v, a, b) - v, -most, most)
    g.far = into(g.far, Math.min(FAR, Math.max(...[0, 1].map(n => (now[n + 2] - now[n]) / size[n]))), 9, dt * .8)
    g.at = g.at.map((v, n) => { const half = size[n] * g.far / 2; return into(v, ...[now[n + 2] - half, now[n] + half].sort((a, b) => a - b), dt * 200) })
    const d = Math.hypot(g.at[0] - was[0], g.at[1] - was[1]), slow = Math.min(1, dt * (g.k < 1 ? 150 : 230) / (d || 1)) // the halves come together at the same time
    g.at = holds(was.map((v, n) => v + (g.at[n] - v) * slow), g.far)
  }
  // The further the halves have to go, the longer it takes.
  if (turns && g.at) g.takes = Math.max(on ? COMES : GOES, ...seen.map(c => gap(c, g.at) / PACE))
  if (on) g.rest = seen.map((c, i) => c.map((v, n) => (g.at[n] + g.off[i][n] - v) * (1 / Math.max(ease(g.k), .05) - 1)))
  g.k = clamp(g.k + (on ? dt : -dt) / g.takes, 0, 1)
  // Whose half has its face keeps it until the one picture is there.
  const far = at.map(p => Math.hypot(p[0] - o.x, p[1] - o.y)), lead = m.move ? +!!m.move.lead : -1
  if (!g.k || g.k === 1) g.owner = lead < 0 || g.k ? -1 : far[lead] < FOLLOWS ? lead : far[1 - lead] < FOLLOWS ? 1 - lead : -1
  return 1 + (g.far - 1) * ease(g.k)
}
// Room over whoever jumps on the belly, 0-1 of the highest jump.
const JUMP = 96
const jumping = (m, i, t) => { const at = m?.hop?.[i], a = typeof at === 'number' ? clock(m, t) - at : -1; return a > 0 && a < 3 ? ease(Math.min(1, a / .5, (3 - a) / .5)) : 0 }
export const jumpRoom = (s, i, t) => JUMP * jumping(s.scene.trip?.mead, i, t)
// How far the camera of this seat goes up for it. The friend beside looks up as well as long as their feet stay
// in the picture; where it cannot hold both, it parts.
function lookUpTo(m, me, cy, h, t, feet, mine) {
  const k = [0, 1].map(i => jumping(m, i, t)), most = Math.max(...k)
  if (!most || !NAPS[m.nap]) return 0
  const top = NAPS[m.nap][1] * T + 13 - JUMP - 50, up = Math.min(0, top + h / 2 - cy)
  if (k[me]) return up * k[me]
  return mine ? 0 : up * most * clamp((h - Math.max(...feet.map(q => q[1])) - 10 + top) / 16, 0, 1)
}
// The one picture for two needs none of this (step); owner: only known where two share a screen.
export function camera(trip, me, cx, cy, w, h, t, feet, mine = null) {
  const m = trip?.mead, g = looks.get(me) || { d: 0, u: 0, t }, dt = clamp(t - g.t, 0, .1)
  let goal = 0, side = 0
  // Whether it is beside the picture rather than above or below it.
  const level = o => o.y > cy - h / 2 - 20 && o.y - TALL < cy + h / 2
  if (m && m.crumbs !== undefined && !m.gone && (m.walk || m.move) && (one.owner === undefined || (mine ? one.owner === me : one.owner >= 0))) {
    const o = pose(m, clock(m, t))
    if (mine) {
      const [u, v] = faceOf(o), dx = u - mine[0], dy = v - mine[1] + 16
      if (Math.hypot(dx, dy) < FOLLOWS) {
        // A little beyond the middle between them: then the line passes clear of its face. Beside each other
        // the halves are high: the face comes down to where no button is.
        const tall = mine[2] > .7
        side = clamp(dx / 2 + clamp(dx / 3, -30, 30), -ASIDE[0], ASIDE[0])
        goal = tall ? clamp(dy, -96, 40) : clamp(dy / 2 - (o.lying ? 0 : 22), -ASIDE[1], ASIDE[1])
        goal = Math.max(goal, Math.min(0, mine[1] + 14 - h / 2 - cy)) // the feet stay in the picture
        const k = clamp(Math.min(FOLLOWS - Math.hypot(dx, dy), ABOVE - Math.abs(dy)) / 40, 0, 1) // it turns back little by little
        side *= k; goal *= k
      }
    } else if (Math.abs(o.x - cx) < w / 2 + 50 && level(o))
      goal = Math.min(0, Math.max(o.y - (o.lying ? LOW : TALL) + h / 2, Math.max(...feet.map(q => q[1])) + FLOOR - h / 2) - cy)
    if (!mine && Math.abs(o.x - cx) < w / 2 + 90 && level(o))
      side = clamp(o.x + ((m.move?.way || m.nap) === 'fight' ? FACE_ROOM : BELLY_ROOM) - w / 2 - cx, 0, Math.max(0, Math.min(...feet.map(q => q[0])) - w * .16 + w / 2 - cx))
  }
  // A half turns there and back calmly: about one pixel a frame, for the line may move as well.
  const most = mine ? dt * 70 : 1e9, turn = d => clamp(d * (1 - Math.exp(-dt * 3.5)), -most, most)
  g.t = t; g.d += turn(goal - g.d); g.u += turn(side - g.u)
  // Only a half it has turned: where another story leads, that one decides what is seen of whom.
  if (mine && g.u) g.u = clamp(g.u, mine[0] + 18 - w / 2 - cx, mine[0] - 18 + w / 2 - cx) // however fast they step aside
  if (!goal && Math.abs(g.d) < .3) g.d = 0
  if (!side && Math.abs(g.u) < .3) g.u = 0
  // While the two still have their buttons, what lies over the page counts as well.
  looks.set(me, g)
  return [cx + g.u, cy + g.d + (m && !m.gone ? lookUpTo(m, me, cy + g.d, h, t, feet, mine) : 0), (mine || m?.move?.phase !== 'hands') && (Math.abs(goal) > 2 || Math.abs(side) > 2 || !!mine && Math.hypot(g.d, g.u) > 2)]
}
function person(art, c, objects, s, t, m, now) {
  const [x, y] = placeOf(s, t), look = art.dressed(s.trainer, s.outfit), doing = s.doing
  objectsOf = objects
  // No key hint over them, least of all while they lie in the grass.
  if (doing === 'nap' || doing === 'bed') keepFree([x - 25, y - 32, x + 16, y + 7, FACE]); else figure(x, y).forEach(keepFree)
  if (doing === 'scare' || doing === 'feed') flock(c, x, y, t, doing === 'feed' ? 6 : 5, doing === 'feed', (m?.worn || []).includes('bird'))
  // Grandpa Pu always has the umbrella Xiaosui gave him; A-Duo's stands over her when she sleeps, sits or waits for the end of the rain.
  // The others have their reasons to stay without one, and say so.
  if (m?.wet && (s.id === 'mead_pu' || s.id === 'mead_duo' && !s.moving && (doing === 'nap' || doing === 'rest' || doing === 'wet')))
    objects.push([y + .5, () => umbrella(art, doing === 'nap' ? x - 10 : x, doing === 'nap' ? y + 11 : y, s.id === 'mead_pu' ? 1 : 0)])
  if (doing === 'cut') { objects.push([y - 14, () => { for (let k = 0; k < 2; k++) sheafAt(c, x - 34 - k * 16, y - 4 + k * 5) }]) }
  objects.push([y, () => {
    if (doing === 'nap' || doing === 'bed') {
      if (doing === 'bed') {
        // Straw on the boards, and an empty flour sack for a pillow.
        art.rect(x - 20, y - 11, 42, 16, '#a87c34'); art.rect(x - 19, y - 12, 40, 15, '#dcb458')
        for (let k = 0; k < 13; k++) art.rect(x - 18 + k * 3, y - 11 + k * 5 % 12, 4, 1, k % 2 ? '#f0d182' : '#b98f3c')
        art.rect(x - 21, y - 14, 12, 17, '#b5a07c'); art.rect(x - 21, y - 14, 11, 15, '#efe2c4'); art.rect(x - 19, y - 12, 7, 1, '#fffaf0')
      }
      c.save(); c.translate(x + 12, y - 4); c.rotate(-Math.PI / 2); art.hero(look, 0, 0, 0, null, .95); c.restore()
      // Closed eyes: the picture of a trainer only has open ones.
      const { skin } = art.wearColors(look)
      for (const v of [-7.4, -1.2]) { art.rect(x - 3.2, y + v, 3.6, 2.6, skin); art.rect(x - 1.7, y + v, 1, 2.6, '#352727') }
      if (doing === 'nap') { art.oval(x - 14, y - 7, 9, 6, '#c99a3e'); art.oval(x - 14, y - 9, 5, 4, '#e8c468') } else {
        // The blanket reaches to the chest: the whole face shows, and one hand lies on the hem.
        const breath = Math.sin(t * 1.6) > 0 ? 1 : 0
        art.rect(x + 4, y - 11 - breath, 16, 13 + breath, '#4f7494'); art.rect(x + 4, y - 11 - breath, 15, 12 + breath, '#7fa6c9'); art.rect(x + 7, y - 11 - breath, 12, 2, '#a5c6e0'); art.rect(x + 4, y - 11 - breath, 3, 12 + breath, '#f3ead6')
        for (let k = 0; k < 3; k++) art.rect(x + 9 + k * 4, y - 7 - breath + k % 2 * 4, 2, 2, '#d9e8f2')
        art.rect(x + 3, y - 4 - breath, 5, 4, '#6b4a3a'); art.rect(x + 3, y - 4 - breath, 4, 3, '#f0c49c')
      }
      return drawEmote(c, EMOTES.sleep, x - 14, y, t, doing === 'bed' ? 24 : 18)
    }
    // In the rain the birds sit under his hat: tails and beaks stick out on both sides.
    if (doing === 'wet' && s.id === 'mead_maili') for (const d of [-1, 1]) put(c, BIRD(frac(t * .4 + d * .2) < .2 ? 'peck' : 'sit'), x + d * 10, y - 19, { sx: -d * .8, sy: .8 })
    // Their own hands hold what they work with.
    // A-Duo sits down in the evening, on a sheaf laid across; her sickle lies beside her on it.
    if (doing === 'rest' && s.id === TEACHER.straw && !s.moving) {
      art.oval(x + 5, y + 1, 22, 4, '#1426344d')
      for (let k = 0; k < 6; k++) art.rect(x - 15 + (k === 0 || k === 5 ? 1 : 0), y - 10 + k * 2, 39 - (k === 0 || k === 5 ? 2 : 0), 2, ['#f3d67c', '#e6bf5a', '#edc75c', '#d2a23c', '#c08f33', '#8a6420'][k])
      for (let k = 0; k < 9; k++) art.rect(x - 14 + k * 4 + k % 2, y - 8 + k * 3 % 7, 3, 1, k % 2 ? '#fbe8a4' : '#b98a30')
      for (const u of [-9, 17]) art.rect(x + u, y - 10, 2, 11, '#d2483f')
      c.save(); c.beginPath(); c.rect(x - 40, y - 82, 80, 72); c.clip(); art.hero(look, x - 3, y - 4, 0, null, .97); c.restore()
      for (const u of [-7, -2]) { art.rect(x + u - 1, y - 10, 5, 9, '#2a2338'); art.rect(x + u, y - 10, 3, 6, '#5d6d4c'); art.rect(x + u, y - 4, 3, 2, '#5b3b35') }
      return sickle(art, c, x + 11, y - 9, -.25)
    }
    // Whoever spins does it in turns: round, and then a while until the ground stands still again.
    const asked = m?.fx?.findLast(f => f[1] === 'spin'), since = asked && s.id === TEACHER.spin ? now - asked[2] : 99, { stop, last } = JOINT.spin
    const lap = doing !== 'spin' && doing !== 'old' ? 9 : since >= 0 && since < 6 ? since : frac(t / 6.4) * 6.4, spins = !s.moving && s.heed == null && lap < stop, reels = !s.moving && lap >= stop && lap < last
    const busy = !s.moving, face = s.moving ? s.face : s.heed != null && doing !== 'cut' ? s.heed : spins ? whirl(lap) : reels ? 0 : doing === 'old' ? 4 : doing === 'mill' ? s.face : doing === 'cut' ? 6 : doing === 'wind' ? 0 : s.face || 0, turn = face % 4 ? face < 4 ? -1 : 1 : 0
    const k = frac(t * .8), swing = -1.2 + ease(span(k, .1, .45)) * 2.2 - ease(span(k, .7, 1)) * 2.2, grip = [9 + Math.cos(swing) * 3, -9 + Math.sin(swing) * 4]
    const shoo = busy && doing === 'scare' && frac(t * .4) < .3
    const own = !busy ? null : doing === 'cut' ? [grip, [11, -5]] : doing === 'wind' ? [null, [9, -9]] : doing === 'pipe' ? turn ? [[turn * 9, -11], null] : [null, [9, -11]] : null
    if (busy && doing === 'wind') art.line(x + 9, y - 6, x + 9, y - 30, '#7d5238', 1.5)
    art.hero(look, x + (reels ? Math.round(Math.sin(t * 6) * 2) : 0), y - (shoo ? Math.abs(Math.sin(t * 13)) * 3 : 0), face, s.moving ? t * 8 : null, s.id === 'mead_maili' ? .82 : .97, own)
    if (reels) dizzy(art, x, y, t)
    if (doing === 'cut' && !s.moving) {
      sickle(art, c, x + grip[0], y + grip[1], swing * .8)
      if (k > .3 && k < .7) for (let n = 0; n < 5; n++) art.rect(x + 16 + n * 4 + (k - .3) * 20, y - 8 - Math.sin((k - .3) * 7.8) * (9 + n * 3), 3, 1, '#edc75c')
    }
    if (doing === 'wind' && !s.moving) {
      // A ribbon on a twig: it points where the wind goes.
      const gust = now - (m?.gust ?? -99) < 4 ? 2.4 : 1
      c.strokeStyle = '#e8604c'; c.lineWidth = 2; c.beginPath(); c.moveTo(x + 9, y - 30)
      for (let n = 1; n < 7; n++) c.lineTo(x + 9 + n * 3.2, y - 30 + Math.sin(t * 6 * gust - n * .9) * n * .55 * gust); c.stroke()
    }
    if (doing === 'pipe') { art.rect(x + 8, y - 12, 5, 4, '#f6efe0'); for (let n = 0; n < 2; n++) { const k = frac(t * .4 + n * .5); art.oval(x + 10 + Math.sin(k * 7) * 2, y - 14 - k * 12, 1.6, 2.4, `rgba(255,255,255,${.6 * (1 - k)})`) } }
  }])
}
// A short handle out of the hand, and the blade in an arc.
function sickle(art, c, u, v, q) {
  art.line(u, v, u + Math.cos(q) * 5, v + Math.sin(q) * 5, '#7d5238', 2.4)
  c.strokeStyle = '#4d5a66'; c.lineWidth = 3.4; c.beginPath(); c.arc(u + Math.cos(q) * 5 + Math.cos(q - 1.57) * 7, v + Math.sin(q) * 5 + Math.sin(q - 1.57) * 7, 7, q - .4, q + 1.57); c.stroke()
  c.strokeStyle = '#e8eef0'; c.lineWidth = 1.8; c.stroke()
}
function sheafAt(c, x, y) { c.fillStyle = '#8a6420'; c.beginPath(); c.ellipse(x, y, 7, 3, 0, 0, 7); c.fill(); for (let k = -3; k <= 3; k++) { c.strokeStyle = k % 2 ? '#edc75c' : '#d2a23c'; c.lineWidth = 2; c.beginPath(); c.moveTo(x + k * 1.6, y); c.lineTo(x + k * 2.6, y - 18); c.stroke() } c.fillStyle = '#d2483f'; c.fillRect(x - 5, y - 9, 10, 2) }

// The bread crumbs that lead to its mouth: single ones far away, more and bigger ones near it.
const CRUMBS = Array.from({ length: 34 }, (_, k) => {
  const near = 1 - (1 - k / 33) ** 2.2, r = frac(Math.sin(k * 12.9) * 43758.5), q = frac(Math.sin(k * 78.2) * 24634.6)
  return [mix(px(45.5), px(53) + 4, near) + r * 9 - 4, px(24) + 5 + (q - .5) * (18 - near * 6), .8 + q * r * 1.6 + near * .7]
})

// ---- Called by world.js ----
export const owns = spot => !!spot.mead && spot.mead !== 'flute'
let last = null
// What no hint, bubble or text box may cover: its face and its belly.
export const bodyOf = ({ x, y, lying }) => lying ? [[x - 100, y - 74, x - 42, y - 8, 3], [x - 42, y - 74, x + 72, y - 8]] : [[x - 34, y - 118, x + 34, y - 62, 3], [x - 46, y - 62, x + 46, y - 6]]
// Everything on the ground. art marks the speaker while someone talks.
// front: reveal.js, so that whoever walks behind it still shows.
export function draw(art, c, objects, trip, view, pos, t, front = null) {
  last = null
  const m = trip?.mead, spots = trip?.spots || [], near = (x, y, r = 110) => x > view.x - r && x < view.x + view.w + r && y > view.y - 40 && y < view.y + view.h + 130
  for (const s of spots) {
    if (s.doing && near(px(s.x), px(s.y), 60)) person(art, c, objects, s, t, m, m ? clock(m, t) : 0)
    else if (s.mead === 'mead_cart') { const x = px(s.x), y = px(s.y); trail(art, [[4 * T, px(24)], [x, y + 10]]); objects.push([y + 2, () => { put(c, WAGON(), x, y + 4); put(c, BIRD('white'), x + 12, y - 38) }]) }
  }
  if (m) flying(art, c, objects, trip, pos, t)
  if (!m || m.crumbs === undefined) return
  const now = clock(m, t), { dark, wet } = m
  shutRoads(c, objects, m.shut, near, picture, put, front)
  if (m.crumbs) for (const [u, v, r] of CRUMBS) { art.oval(u, v + 1, r + 1, r * .7 + 1, '#6b4020'); art.oval(u, v, r, r * .7, '#e0a04c'); if (r > 1.4) art.rect(u - 1, v - 1, 1.5, 1, '#fff0c0') }
  if (m.cart) {
    const [x, y, goes] = cartAt(m.cart, now)
    if (goes) trail(art, m.cart.way.map(q => q.map(px)), (now - m.cart.at) * m.cart.speed)
    if (near(x, y)) objects.push([y + 6, () => {
      const bob = goes ? Math.abs(Math.sin(now * 9)) * 1.2 : 0
      if (goes) art.hero(markedLook(18), x - 36, y + 7, 6, t * 11, 1, push(6, .2).hands)
      put(c, goes || !(dark || wet) ? WAGON() : COVER(), x + (goes ? 0 : 8), y + 8 - bob)
      if (goes) for (let k = 0; k < 4; k++) { const q = frac(now * 1.7 + k / 4); art.oval(x - 26 - q * 12, y - 12 - q * 10, 3 * (1 - q) + 1, 2.4 * (1 - q) + 1, '#fffdf4b0') }
      else if (dark) { art.rect(x + 4, y - 24, 13, 9, '#fffaf0'); art.rect(x + 6, y - 21, 9, 1, '#7a6a58'); art.rect(x + 6, y - 18, 6, 1, '#7a6a58') }
    }])
    last = { ...last, cart: [x - 36, y + 7, goes] }
  } else if (m.trail) trail(art, [[51, 23], [59, 24]].map(q => q.map(px)))
  if (m.gone) return
  const o = greeted(pose(m, now), m, now)
  last = { ...last, big: o, now, m }
  if (!near(o.x, o.y, 150)) return
  const around = [...taken()] // without its own body: the words may lie on its belly
  bodyOf(o).forEach(keepFree)
  // What it mumbles comes over its head: a key hint, which looks for its place earlier, leaves that free.
  const line = m.says?.findLast(([who, at, text]) => who === 'snorlax' && now > at - .5 && now - at < 1.7 + text.length * .11)
  if (line) {
    const { w, h } = boxOf(c, line[2], textSize())
    const { at, room } = mumbleAt(o, w, h, view, [...around, ...bodyOf(o).filter(b => b[4] === FACE)])
    last.says = at
    keepFree(last.room = room)
  }
  if (front) { const img = o.lying ? lying({ breath: .5 }) : o.img; front(o.y - (o.lying ? 9 : 0), img, o.x - img.ax, o.y - img.ay, img.width, img.height) }
  objects.push([o.y - (o.lying ? 9 : 0), () => {
    if (o.asleep && m.nap === 'lullaby') for (let k = 0; k < 6; k++) flower(art, o.x - 40 + k * 17, o.y - 20 - k % 2 * 14)
    snorlax(c, art, m, o, now)
    if (o.hello > .5) drawHeart(c, o.x - 20, o.y - 38 - o.hello * 11)  // on the belly, clear of its bubble
    const many = m.nap ? { fight: 1, bread: 0, flute: 3, lullaby: 1 }[m.nap] : 4
    if (!m.walk && !(m.nap && m.up)) belly(c, o, m, now, many)
    if (m.nap === 'bread' && !m.walk && !m.up) { art.oval(o.x + 10, o.y + topOf(breathing(now), 10) + 1, 11, 3.4, '#8f9aa0'); art.oval(o.x + 10, o.y + topOf(breathing(now), 10), 9, 2.4, '#f3f6f4') }
  }])
  if (o.pat !== undefined) {
    const k = raised(o.pat), beat = k < 1 ? 0 : steps(Math.abs(Math.sin((o.pat - .4) * 7)), 4)
    objects.push([o.y - 8.5, () => put(c, patting(k, beat, 'arm'), o.x, o.y)])
    if (k > .9) objects.push([o.y + 14, () => put(c, patting(k, beat, 'paw'), o.x, o.y)]) // it rises behind the trainer and comes down on the hair
  }
  // The sparrows hop after it in a row while it dances home.
  if (o.follow) for (let k = 0; k < 4; k++) { const u = o.x - Math.sign(o.follow) * (52 + k * 17), v = o.y + 2 - Math.abs(Math.sin(now * 6.2 + k)) * 6; objects.push([o.y - 1, () => put(c, k ? BIRD('sit') : CAPTAIN('sit'), u, v, { sx: Math.sign(o.follow) })]) }
  hands(c, objects, m, o, now, pos)
}
const flower = (art, x, y) => { art.line(x, y + 6, x, y, '#4f8f45', 1.5); art.oval(x, y - 2, 3.4, 3, '#e8607a'); art.oval(x - 1, y - 3, 1.4, 1.2, '#ffc2cf') }
// The bread on its way from the hands into the big mouth.
const EATEN = [1.6, 2.3], LOAF_AT = [15, -20]
function hands(c, objects, m, o, now, pos) {
  const mv = m.move, a = mv && now - mv.at, lead = mv && pos[mv.lead]
  if (!lead || mv.way !== 'bread' || mv.phase !== 'show' || a < EATEN[0] || a > EATEN[1] + .05) return
  const k = ease(span(a, ...EATEN)), x = mix(lead[0] + LOAF_AT[0], o.x - 4, k), y = mix(lead[1] + LOAF_AT[1], o.y - 78, k) - Math.sin(k * 3.14) * 30
  objects.push([LANE[1] + 30, () => put(c, LOAF(), x, y)])
}
// What a trainer does with the hands: pushing, the bread, the flute, clapping. The answer is for
// art.hero: { x, face, hands, low, under(art), over(art) }; x: where they are drawn meanwhile.
// Their steps forward are short and eased, so that hands touch what they work at.
const aside = [{ d: 0, t: 0 }, { d: 0, t: 0 }], CLOSE = 1280  // no nearer to its face than this
const crept = (mv, p) => clamp(mv.way === 'bread' ? mv.n * 4 : 0, 0, Math.max(0, CLOSE - p[0]))  // nearer with every press
const edge = y => y < 566 ? 1289 : 1296  // where the hands of a pushing one touch its cheek
export function holds(art, c, s, i, pos, face, step, t) {
  const m = s.scene.trip?.mead, g = aside[i], dt = clamp(t - g.t, 0, .1)
  g.t = t
  const act = step === null && !m?.move && joint(s.scene.trip, i, pos, t, s.solo), own = act && along(art, c, act, ...pos[i], t, s.players[i])
  if (own) return own
  if (!m || m.crumbs === undefined || m.gone) { g.d = 0; return null }
  const now = clock(m, t), mv = m.move, a = mv ? now - mv.at : 0, show = mv?.phase === 'show', p = pos[i]
  const pushing = typeof m.shove?.[i] === 'number', near = Math.hypot(p[0] - CLOSE, p[1] - LANE[1]) < 170
  const acts = !!mv && near && (mv.phase === 'hands' || show) && (mv.lead === i || mv.both !== false), lead = acts && mv.lead === i
  let goal = 0
  if (pushing) goal = clamp(edge(p[1]) - p[0], 0, 40)
  else if (lead && !show && step === null) goal = crept(mv, p)
  g.d += clamp(goal - g.d, -110 * dt, 110 * dt)
  const x = p[0] + g.d, y = p[1], out = { x }, d = face % 4 ? face < 4 ? -1 : 1 : step === null ? 1 : 0
  if (pushing) return { ...out, face: 6, ...push(6, .25 + .25 * Math.sin(now * 9)) }
  if (lead && mv.way === 'bread' && !(show && a > EATEN[1])) {
    // Held out under its nose; when it opens its mouth, up and in with it.
    if (step !== null && !d) return { ...out, ...carry(face), [face === 4 ? 'under' : 'over']() { put(c, LOAF(), x, y - 7) } }
    const up = show ? ease(span(a, 1.2, 1.6)) : 0, h = mix(-7, LOAF_AT[1] + 2, up * (1 - span(a, 1.75, 2.1))), beat = show ? 0 : Math.sin(now * 5)
    return { ...out, face: d > 0 ? 6 : 2, ...reach(d > 0 ? 6 : 2, d * 12, h, true), under() {
      if (!show || a < EATEN[0]) put(c, LOAF(), x + d * LOAF_AT[0], y + mix(-9, LOAF_AT[1], up))
      if (show || step !== null) return
      c.lineWidth = 1.6
      for (let k = 0; k < 3; k++) { const q = frac(now * .8 + k / 3), u = x + 20 + q * 20, v = y - 18 - k * 2 + beat; c.strokeStyle = `rgba(255,248,220,${.8 * (1 - q)})`; c.beginPath(); c.moveTo(u, v); c.quadraticCurveTo(u + 5, v - 4, u + 10, v); c.stroke() }
    } }
  }
  if (lead && mv.way === 'flute' && (!show || a < 9)) {
    // At the mouth, with both hands; the fingers move while it sounds.
    const q = d || 1, sounds = show || a < 1.4, f = sounds ? Math.round(Math.sin(now * 11)) : 0
    return { ...out, face: q > 0 ? 6 : 2, hands: [[q * 9, -11], [q * 13, -11 - Math.max(0, f)]],
      under() { const h = y - lift(s, i, t); put(c, PIPE(), x + 3 * q, h - 13, { sx: q }); if (sounds) notes(c, x + 22 * q, h - 14, now, 4, 78, q) } }
  }
  return Math.abs(g.d) > .5 ? { ...out, hands: null } : null
}

const HOPS = { paw: 0, help: 0, straw: JOINT.straw.land }
// How far a hero is above the ground: on the belly, thrown back, or hopping to the tune.
export function lift(s, i, t) {
  const m = s.scene.trip?.mead
  if (!m || !m.hop) return 0
  const now = clock(m, t), at = m.hop[i]
  if (typeof at === 'number' && now >= at) {
    const a = now - at
    if (a < .5) return Math.sin(a / .5 * 1.57) * 74 + Math.sin(a / .5 * 3.14) * 14
    if (a < 2.5) return 66 + Math.abs(Math.sin((a - .5) * Math.PI)) * 30
    if (a < 3) return 66 * (1 - ease((a - 2.5) * 2)) + Math.sin((a - 2.5) * 6.28) * 22
  }
  // A small hop: for a hello, to help the one with the bread or the flute, and when the straw comes down.
  const hop = m.fx?.findLast(q => q[1] in HOPS && q[3] === i), since = hop ? now - hop[2] - HOPS[hop[1]] : -1
  if (since >= 0 && since < .4) return Math.sin(since / .4 * 3.14) * 6
  const slide = m.slide?.[i]
  if (typeof slide === 'number' && now >= slide && now - slide < .7) return Math.sin((now - slide) / .7 * 3.14) * 26
  if (m.move?.phase === 'show' && s.players[i].region === s.players[0].region) {
    const a = now - m.move.at
    if (m.move.way === 'flute' && a > 1) return Math.abs(Math.sin(now * 3.9 + i)) * 5
    if (m.move.way === 'fight' && a > 4.75 && a < 5.3) return Math.sin((a - 4.75) / .55 * 3.14) * 15
    if (m.move.way === 'bread' && a > 5 && a < 6.2) return Math.abs(Math.sin((a - 5) * 7.8)) * 6
  }
  return 0
}
// The name moves up to make room for the paw on the head and for what sits there.
export function nameLift(s, i, t) {
  const m = s.scene.trip?.mead, [kind, at, seat] = m?.react || []
  const worn = m?.worn?.[i], over = worn && landed(s, i, t) ? { straw: 9, bird: 22 }[worn] || 0 : 0
  return lift(s, i, t) + Math.max(over, kind === 'pat' && seat === i && at ? raised(clock(m, t) - at) * 22 : 0)
}
// A trainer whom the lullaby put to sleep. paint(x, y) draws them standing.
export function dozing(s, i, t) {
  const m = s.scene.trip?.mead, at = m?.doze?.[i]
  return typeof at === 'number' && clock(m, t) >= at
}
export function doze(art, c, s, i, x, y, t, paint) {
  const m = s.scene.trip.mead, k = ease(span(clock(m, t) - m.doze[i], 0, .5)), side = i ? 1 : -1
  c.save(); c.translate(x - side * 12 * k, y - 4 * k); c.rotate(side * k * 1.5); paint(0, 0)
  c.restore()
  if (k === 1) drawEmote(c, EMOTES.sleep, x + side * 10, y, t, 18)
}
// What sits on a head for a while, and the sweat of pushing. (x, y) is the ground point.
export function wear(art, c, s, i, x, y, face, t) {
  const m = s.scene.trip?.mead, what = landed(s, i, t) && m?.worn?.[i]
  if (what === 'bird') put(c, CAPTAIN(frac(t * .3) < .1 ? 'peck' : 'sit'), x, y - 31 - (frac(t * .7) > .9 ? 3 : 0), { sx: face >= 5 ? -1 : 1 })
  if (what === 'straw') for (let k = 0; k < 6; k++) { const a = -2.5 + k * .37; art.line(x + (k - 2.5) * 2, y - 28, x + (k - 2.5) * 2 + Math.cos(a) * 6, y - 28 + Math.sin(a) * 6, k % 2 ? '#edc75c' : '#c9972f', 1.6) }
  const at = m?.shove?.[i]
  if (typeof at === 'number') for (let k = 0; k < 3; k++) { const q = frac(t * 1.8 + k / 3); art.oval(x - 6 - q * 9, y - 27 - k * 2 + q * q * 14, 1.4, 2.1, '#bfeaff') }
}
// The ground shakes a little with every snore and more when it moves.
export function shake(trip, x, y, t) {
  const m = trip?.mead
  if (!m || m.crumbs === undefined || m.gone || typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches) return 0
  const now = clock(m, t), o = pose(m, now), far = Math.hypot(o.x - x, o.y - y)
  if (far > 300) return 0
  const thump = (a, size) => a > 0 && a < .4 ? Math.sin(a * 48) * size * (1 - a / .4) : 0
  const flop = (m.fx || []).findLast(f => f[1] === 'flop')
  return (1 - far / 300) * ((o.asleep ? thump((frac(now / SNORE) - .5) * SNORE, 1.3) : 0) + (o.thump !== undefined ? thump(o.thump, 4.5) : 0) + (o.walks !== undefined ? thump(frac(now * 1.97) * .5, 1.2) : 0) + (flop ? thump(now - flop[2], 4) : 0))
}
// The tail of a bubble stays this far from the edge, so that it has room beside the buttons there.
const SIDE = 46, textSize = () => document.documentElement.classList.contains('big-text') ? 12.5 : 9.5
// What it mumbles comes over its head, or further along its back where the buttons of the page cover that.
const BACK = [-50, -30, -10, 10, 30, 50]
export function mumbleAt(o, w, h, view, avoid) {
  let best = null, least = Infinity
  for (const dx of BACK) {
    const x = clamp(o.x + dx, view.x + SIDE, view.x + view.w - SIDE), y = o.y - 34
    const [left, top] = placeBubble(x, y - 34, w, h, 0, view, undefined, avoid), sum = covers(left, top, w, h, avoid)
    if (sum < least) { best = { at: [x, y], room: [left, top, left + w, top + h] }; least = sum }
    if (!sum) break
  }
  return best
}
// Bubbles and flying things over the night tint.
export function overlay(art, c, s, view, pos, t) {
  const m = s.scene.trip?.mead
  if (!m || m.crumbs === undefined) return
  const now = clock(m, t), size = textSize()
  const flute = s.scene.trip.spots?.find(q => q.mead === 'flute')
  if (flute) glint(art, px(flute.x), px(flute.y), t)
  const gust = now - m.gust
  if (gust < 4) for (let k = 0; k < 26; k++) { const q = frac(gust * .5 + k * .618), v = view.y + frac(k * .377) * view.h; c.globalAlpha = Math.min(1, gust * 2, 4 - gust); art.line(view.x + q * (view.w + 60) - 30, v + Math.sin(q * 9 + k) * 9, view.x + q * (view.w + 60) - 30 + (k % 3 ? 4 : 15), v + Math.sin(q * 9 + k) * 9, k % 3 ? '#fffbe0' : '#ffffff88', k % 3 ? 2.4 : 1.2) }
  c.globalAlpha = 1
  // The song drifts over the meadow.
  const song = m.song ? now - m.song : 99, from = s.scene.trip.eggs?.scene?.cast?.partner?.at || pos.find(Boolean)
  if (song < 13 && from) for (let k = 0; k < 9; k++) { const q = frac(song * .22 + k / 9), a = k * 2.4 + song * .3; c.globalAlpha = Math.min(1, (1 - q) * 2, song, 13 - song); const u = from[0] + Math.cos(a) * q * 190, v = from[1] - 24 + Math.sin(a) * q * 90 - q * 20; note(c, u, v, INK, 1.7); note(c, u, v, TINTS[k % 4], 1.45) }
  c.globalAlpha = 1
  const walker = s.scene.people?.find(p => p[2] === 18 || p[0] === 5), open = new Map()
  for (const [who, at, text] of m.says || []) if (now >= at && now - at < 1.7 + text.length * .11) open.set(who, [text, now - at])
  for (const [who, [text, age]] of open) {
    const spot = s.scene.trip.spots.find(p => p.id === who)
    const at = who === 'A' || who === 'B' ? pos[who === 'B' ? 1 : 0] : who === 'snorlax' ? last?.big && (last.says || [last.big.x - 50, last.big.y - 34])
      : who === 'xiaosui' ? last?.cart?.[2] ? last.cart : walker && [px(walker[3]), px(walker[4])] : spot && [spot.px ?? px(spot.x), spot.py ?? px(spot.y)]
    if (at && at[0] > view.x - 20 && at[0] < view.x + view.w + 20 && at[1] > view.y - 10 && at[1] < view.y + view.h + 40) bubble(c, clamp(at[0], view.x + SIDE, view.x + view.w - SIDE), at[1] - 34, text, 0, view, size, age, '#fffaf0', who === 'snorlax' ? undefined : at[1], who === 'snorlax' ? taken().filter(r => r !== last.room) : undefined)
  }
}

// ---- Sounds: short existing cues, only for the nearest seat ----
const CUES = { song: ['heal', -3], doze: ['ui', -7], draw: ['pageTurn', 3], hand: ['rustle', 0], help: ['jump', 3], show: ['jump', -5], pat: ['bump', 5], boing: ['jump', -3], giggle: ['talk', -5], roll: ['stoneShift', -2], hop: ['jump', 0], paw: ['heal', 5], toot: ['whistle', -7], flop: ['houseFall', -3], gulp: ['bump', 7], wind: ['rustle', -5], straw: ['rustle', 4], bird: ['whistle', 3] }
// These come from the trainer who makes them, the others from Snorlax.
const OWN_SOUNDS = new Set(['gulp', 'wind', 'straw', 'bird', 'toot'])
// Number of a sound -> its time. A restarted server counts from the beginning, at other times.
const heard = new Map()
let breaths = -1
export function sounds(state, me) {
  const m = state.scene.trip?.mead, out = []
  if (!m?.fx) { heard.clear(); return out }
  const mine = state.players[me], other = !state.solo && state.players[1 - me]
  const gap = (p, [x, y] = LANE) => Math.hypot(p.pos[0] - x, p.pos[1] - y)
  // The silent page of a shared screen keeps count too: it may have to go on in the middle.
  const couch = oneScreen(), plays = playsHere(state, me, couch)
  // On one screen the sound belongs to whoever is closer; online everybody hears it from where they are.
  const ears = couch && other && other.region === mine.region && other.onMap !== false && !other.offline ? [mine, other] : [mine]
  for (const [id, kind, at, seat, extra] of m.fx) {
    if (heard.get(id) === at || m.now < at) continue
    heard.set(id, at)
    if (!plays || m.now - at > 1.2 || !CUES[kind]) continue
    const [cue, pitch] = kind === 'hand' && extra === 'flute' ? ['whistle', [0, 4, 7, 12][(m.move?.n || 1) - 1 & 3]] : CUES[kind]
    const by = OWN_SOUNDS.has(kind) && state.players[seat], from = by && by.region === mine.region ? by.pos : ['hop', 'flop', 'boing', 'paw'].includes(kind) && m.nap ? [px(NAPS[m.nap][0]), px(NAPS[m.nap][1])] : LANE
    const volume = clamp(1.25 - Math.min(...ears.map(p => gap(p, from))) / 400, 0, 1)
    if (volume > .03) out.push([cue, { pitch, volume }])
  }
  const n = Math.floor(m.now / SNORE - .1)
  if (n !== breaths) { breaths = n; const far = gap(mine); if (plays && m.crumbs && !m.move && far < 260 && !state.scene.conversation) out.push(['dragonPurr', { pitch: -4, volume: .3 * (1 - far / 260) }]) }
  return out
}
