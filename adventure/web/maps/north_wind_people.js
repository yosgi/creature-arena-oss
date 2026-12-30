// North Wind Mountain: people, Machamp, snowmen, flags and speech bubbles.
import { onTop, SAYS } from '../world/on_top.js'
import { INK, WOOD, clamp, sway } from './north_wind_kit.js'

// ---- Creatures in the scene, whose sprites are loaded in advance ----
export function forms(trip) {
  const n = trip?.north
  return n ? ['machamp', 'mareep', 'hoppip', 'aron', 'skarmory', ...n.helper ? [n.helper[1]] : []] : []
}

// ---- People ----
const CAST = {
  mubo: art => 20, tang: art => art.dressed(3, 'rose_dress'), qiu: art => art.dressed(7, 'green_dress'),
  tie: art => art.dressed(6, 'knight'), nuan: art => 13, mom: art => 5,
}
const NAMES = { 木伯: 'mubo', 小棠: 'tang', 秋嫂: 'qiu', 铁叔: 'tie', 暖婆婆: 'nuan', 阿绒: 'mom' }
// Followers may not step on the unfinished bridge or through the sheepfold's low gate either (same
// rule as north_walls on the server).
export const shut = (trip, x, y) => !!trip?.north &&
  (x === 18 && (y === 18 || y === 19) || x > 30 && x < 34 && y > 8 && y < 14 && !['walk', 'soup', 'done'].includes(trip.north.step))
// Portraits for dialogue and the people page: a name, or a look from CARDS (north_mubo, ...).
export function portraitLook(who, art) {
  const id = NAMES[who] || String(who).replace(/^north_/, '')
  return Object.hasOwn(CAST, id) ? CAST[id](art) : undefined
}
export function person(art, c, who, u, v, face, o = {}) {
  const { rect, line } = art, small = who === 'tang' ? .8 : .95
  const front = face === 0 || face === 1 || face === 7, back = face === 3 || face === 4 || face === 5, side = face < 4 ? -1 : 1
  c.save()
  c.translate(u, v - (o.lift || 0))
  if (o.lean) c.transform(1, 0, o.lean, 1, 0, 0)
  // Pass real coordinates: talk.watchCast finds a speaker by where hero draws them.
  c.translate(-u, -v); art.hero(CAST[who](art), u, v, face, o.step ?? null, small, null, o.low || null); c.translate(u, v)
  if (who === 'mubo') {
    // Grey beard, old scarf, walking stick. The scarf is gone once he has given it to Machamp.
    if (!back) { rect(front ? -4 : side > 0 ? 1 : -6, -8, front ? 8 : 5, 3, '#f3efe6'); rect(front ? -2 : side > 0 ? 2 : -5, -5, front ? 4 : 3, 2, '#dcd6ca') }
    if (!o.bare) { rect(-7, -19, 14, 4, '#8f3427'); rect(-6, -20, 12, 3, '#c4553b'); rect(-7, -19, 14, 1, '#dd7a58'); const w = sway(o.t || 0) * 5; line(back ? 0 : -7, -17, (back ? 0 : -9) + w, -11, '#c4553b', 2.2) }
    if (o.cane !== false) { const x = o.step ? 9 + Math.sin(o.step) * 3 : 10; line(x, -11, x + 1, 1, INK, 3); line(x, -11, x + 1, 0, '#a8733f', 1.6); rect(x - 3, -13, 5, 2, '#a8733f') }
    if (o.carve && front) { const k = Math.sin((o.t || 0) * 3) * 1.5; rect(-3, -5, 7, 4, '#352536'); rect(-2, -5, 5, 3, '#dcb27c'); rect(2, -7, 2, 3, '#dcb27c'); line(5, -5 + k, 9, -7 + k, '#cfd9e0', 1.6) }
    if (o.rub && front) { const k = Math.sin((o.t || 0) * 11) * 1.4; rect(-3 + k, -5, 3, 2, '#f0c3a0'); rect(0 - k, -4, 3, 2, '#e3ad88') }
  } else if (who === 'tie') {
    if (!back) { rect(front ? -4 : side > 0 ? 1 : -5, -8, front ? 8 : 4, 3, '#4a3636'); if (face === 0) { rect(-4, -5, 8, 4, '#7a4f36'); rect(-4, -5, 8, 1, '#a06a47') } }
    if (o.hammer) { const a = -.5 - Math.abs(Math.sin((o.t || 0) * 5)) * 1.1; c.save(); c.translate(8, -9); c.rotate(a); rect(0, -1, 11, 2, WOOD); rect(9, -4, 5, 8, '#55616d'); c.restore() }
  } else if (who === 'nuan') {
    if (front) { rect(-4, -5, 8, 5, '#fff4e0'); rect(-4, -5, 8, 1, '#e58e6a') }
    if (o.ladle) { line(7, -5, 12, -13, '#8d939c', 2); rect(10, -16, 5, 4, '#b6bcc4') }
  } else if (who === 'mom' && front) {
    // A shawl she has knitted herself.
    rect(-6, -9, 12, 3, '#4d86c4'); rect(-6, -9, 12, 1, '#8fb8de'); rect(3, -7, 3, 5, '#4d86c4'); rect(3, -3, 3, 1, '#f0e6d4')
  } else if (who === 'qiu' && !back) {
    rect(-6, -7, 12, 2, '#fff7e8'); rect(-5, -6, 3, 4, '#fff7e8')
  }
  if (o.lamp) { rect(8, -12, 5, 7, INK); rect(9, -11, 3, 5, '#ffd98a'); art.glow(11, -8, 15, '#ffd58a77') }
  if (o.wave) {
    // Xiaotang on tiptoe, waving both hands.
    const k = Math.sin((o.t || 0) * 9) * 3
    line(-6, -6, -10 + k, -16, '#dd87a4', 2.6); line(6, -6, 10 + k, -16, '#dd87a4', 2.6)
    rect(-12 + k, -19, 4, 4, '#e2607c'); rect(8 + k, -19, 4, 4, '#e2607c')
  }
  c.restore()
}
const scaleOf = (art, id, size) => {
  const b = art.imgs[id + 'Idle']?.bounds
  return b ? clamp(size / Math.max(b.width, b.height), .4, 2.2) : 1
}
export function mon(art, ids, form, u, v, face, size, t, anim = 'Idle') {
  art.sprite(ids[form], u, v, face, anim, scaleOf(art, ids[form], size), t, false, true)
}
// Helpers are the same size as followers in world/motion.js.
export const mateSize = (art, id) => { const b = art.imgs[id + 'Idle']?.bounds; return b ? clamp(34 / Math.max(b.width, b.height), .72, .95) : .9 }
// Machamp's four arms come from its sprite. Worried: swaying from side to side. Happy: flexing.
// Supporting someone: a step, then a pause.
export function machamp(art, c, ids, u, v, face, pose, t, scarf) {
  const panic = pose === 'flail', flex = pose === 'flex', beat = Math.abs(Math.sin(t * 4))
  art.oval(u, v + 1, 14, 4, '#3b516055')
  c.save()
  c.translate(u + (panic ? Math.sin(t * 24) * 1.8 : pose === 'push' ? Math.sin(t * 13) * .7 : 0), v - (panic ? Math.abs(Math.sin(t * 12)) * 3 : 0))
  if (panic) c.transform(1, 0, Math.sin(t * 17) * .13, 1, 0, 0)
  if (flex) c.scale(1 + beat * .1, 1 + beat * .06)
  if (pose === 'lift') c.scale(1, 1 + Math.sin(t * 3) * .03)
  c.translate(-u, -v)
  // Flexing only reads from the front; switch sides.
  mon(art, ids, 'machamp', u, v, flex ? 0 : panic ? [face, (face + 1) % 8, face, (face + 7) % 8][Math.floor(t * 7) % 4] : face, 42, panic ? t * 2.4 : t, panic || pose === 'walk' || pose === 'guard' ? 'Walk' : 'Idle')
  c.restore()
  if (panic) for (const s of [-1, 1]) for (const n of [0, 1]) {
    const k = Math.sin(t * 19 + n * 2) * 2
    art.line(u + s * (21 + n * 3), v - 34 + n * 13 + k, u + s * (25 + n * 3), v - 31 + n * 13 + k, '#fff6dccc', 1.5)
  }
  if (flex) for (const s of [-1, 1]) { const k = 3 + beat * 4; art.line(u + s * 22, v - 36, u + s * (22 + k), v - 36 - k * .6, '#ffe27a', 1.6); art.line(u + s * 24, v - 27, u + s * (24 + k), v - 27, '#ffe27a', 1.6) }
  if (scarf) knot(art, u + 11, v - 19, t)
}
// Mubo's old scarf around its arm; world.js uses it for the follower too.
export function knot(art, u, v, t) {
  art.rect(u - 3, v - 2, 7, 4, '#8f3427'); art.rect(u - 3, v - 2, 7, 2, '#c4553b')
  art.line(u + 3, v, u + 8 + sway(t) * 4, v + 5, '#c4553b', 2)
}
export function heart(art, x, y, s = 1) {
  art.oval(x - 2 * s, y, 2.4 * s, 2.4 * s, '#ef6b82'); art.oval(x + 2 * s, y, 2.4 * s, 2.4 * s, '#ef6b82')
  art.rect(x - 3 * s, y, 6 * s, 2.4 * s, '#ef6b82'); art.rect(x - 1.5 * s, y + 2 * s, 3 * s, 2 * s, '#ef6b82')
}
export function call(art, u, v, t) {
  const y = v - 46 - Math.abs(Math.sin(t * 4)) * 5
  art.rect(u - 4, y - 2, 8, 17, '#253342'); art.rect(u - 3, y - 1, 6, 15, '#ffda4a'); art.rect(u - 3, y + 8, 6, 2, '#253342')
}
export function flag(art, c, u, v, h, colors, t, n = 0) {
  const { rect } = art
  rect(u - 1, v - h, 3, h, INK); rect(u, v - h, 1, h, '#b98452')
  const push = sway(t, n), dir = push < 0 ? -1 : 1, open = clamp(Math.abs(push), .15, 1.2)
  for (let i = 0; i < 7; i++) {
    const x = u + dir * i * (1.4 + open * 1.4), y = v - h + 2 + i * (1.6 - Math.min(1.4, open * 1.4)) + Math.sin(t * 9 - i) * open * 1.2
    rect(x - (dir < 0 ? 2 : 0), y, 3, 8, colors[i % colors.length])
  }
}
// beside: (u, v) is the face of the speaker, and the words stand to the right of it.
export function bubble(c, u, v, text, k = 1, beside = false) {
  onTop(c, () => {
    c.globalAlpha = k
    c.font = 'bold 9px system-ui'; c.textAlign = 'center'
    const w = c.measureText(text).width + 14
    if (beside) u += 15 + w / 2
    c.fillStyle = '#253342'; c.beginPath(); c.roundRect(u - w / 2 - 1, v - 17, w + 2, 18, 7); c.fill()
    c.fillStyle = '#fffaf0'; c.beginPath(); c.roundRect(u - w / 2, v - 16, w, 16, 6); c.fill()
    c.beginPath()
    if (beside) { c.moveTo(u - w / 2 + 1, v - 12); c.lineTo(u - w / 2 + 1, v - 4); c.lineTo(u - w / 2 - 6, v - 7) } else { c.moveTo(u - 4, v - 1); c.lineTo(u + 4, v - 1); c.lineTo(u, v + 5) }
    c.fill()
    c.fillStyle = '#3a2a35'; c.fillText(text, u, v - 5)
  }, SAYS)
}
