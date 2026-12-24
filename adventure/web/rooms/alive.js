// What moves in a room. Each function takes the environment E of rooms.js and a place in world
// pixels, and puts itself in line with the people by the y it stands on:
//   E.t time in seconds, E.minutes of the day, E.S the light outside (daylight.js), E.people the
//   positions of the trainers here, E.put(y, draw), E.image(key, () => Pix) a picture painted once,
//   E.rect, E.c the canvas, E.since(of) seconds since piece `of` was used, E.count(of) how often
// Movements follow from the time alone, so both halves of a screen agree.
import { Pix, K, clamp, hash3, flame, RED, GOLD, DARK, CREAM } from './pieces.js'

const at = (E, picture, x, y) => E.c.drawImage(picture.canvas, Math.round(x - picture.ax), Math.round(y - picture.ay))
const wrap = a => a - Math.floor(a)

// A fire of w x h whose embers lie at x, y. sort: the y of the thing it burns in.
export function fire(E, x, y, w = 24, h = 18, sort = y) {
  const f = Math.floor(E.t * 7), key = `fire${w}x${h}`
  const picture = E.image(key + f % 6, () => {
    const p = new Pix(w + 8, h + 12, (w >> 1) + 4, h + 6)
    for (let i = -w / 2; i < w / 2; i++) for (let j = 0; j < 4; j++) { const e = hash3(i >> 1, j, f % 6 + 3); if (Math.abs(i) < w / 2 - j) p.set(i, -j + 1, e < .3 ? [120, 44, 34] : e < .75 ? [226, 92, 44] : [255, 190, 84]) }
    const n = Math.max(2, Math.round(w / 9))
    for (let k = 0; k < n; k++) flame(p, Math.round(-w / 2 + (k + .5) * w / n), -1, h * (.55 + .4 * hash3(k, f % 6, 4)) * (k === n >> 1 ? 1.1 : .85), f + k * 2)
    return p
  })
  E.put(sort + .1, () => {
    at(E, picture, x, y)
    for (let k = 0; k < 3; k++) { const q = wrap(E.t * .5 + k / 3); E.c.globalAlpha = 1 - q; E.rect(x + Math.sin(E.t * 2 + k * 4) * w * .3, y - 4 - q * h * 1.2, 1, 1, '#ffd98a') }
    E.c.globalAlpha = 1
  })
}
export function steam(E, x, y, { rise = 18, n = 4, y: sort = y, alpha = .5 } = {}) {
  E.put(sort + .2, () => {
    for (let k = 0; k < n; k++) { const q = wrap(E.t * .32 + k / n), r = 1 + q * 3; E.c.globalAlpha = alpha * Math.sin(q * Math.PI); const u = x + Math.sin(E.t * 1.1 + k * 2.1) * 3 * q, v = y - q * rise; E.rect(u - r, v - r * .6, r * 2, r * 1.2, '#fffdf4'); E.rect(u - r * .6, v - r, r * 1.2, r * 2, '#fffdf4') }
    E.c.globalAlpha = 1
  })
}
// Dust in a shaft of light, only where the sun comes in.
export function dust(E, x, y, w, h, lean = 0) {
  const power = E.S.power * (1 - E.S.night)
  if (power < .3) return
  E.put(9990, () => {
    for (let k = 0; k < 9; k++) { const a = wrap(hash3(k, x | 0, 3) + E.t * .012 * (1 + k % 3)), b = wrap(hash3(k, y | 0, 7) + E.t * .017), u = x + lean * b + a * w; E.c.globalAlpha = .55 * power * Math.sin(b * Math.PI) * (.6 + .4 * Math.sin(E.t * 1.7 + k)); E.rect(u, y + b * h, 1, 1, '#fff6d4') }
    E.c.globalAlpha = 1
  })
}
// Curtains at both sides of a window; they move with the wind.
export function curtains(E, w) {
  const wind = .35 + E.S.wet * .9, f = Math.round((Math.sin(E.t * 1.3 + w.x) * .5 + .5 * Math.sin(E.t * .7 + w.x * 2)) * wind * 2)
  const h = w.h + 9
  const picture = E.image(`cloth${w.cloth}${w.w}x${w.h}:${f}`, () => {
    const p = new Pix(w.w + 24, h + 6, 12, 7), R = K(w.cloth)
    p.fill(-9, -6, w.w + 18, 2, DARK, 3); p.fill(-9, -6, w.w + 18, 1, DARK, 5)
    for (const side of [0, 1]) for (let j = 0; j < h; j++) {
      const k = j / h, open = 4.5 - Math.sin(k * 3.1) * 2.6 + Math.max(0, k - .55) * 3, move = f * k * 1.6 * (side ? 1 : .7)
      for (let i = -6; i < open; i++) { const u = side ? w.w - 1 - i + move : i + move, fold = (i + 12 + Math.round(move * .4)) % 4; p.set(u, -4 + j, j > h - 3 ? K(CREAM)[side ? 3 : 4] : Math.abs(k - .55) < .04 ? K(GOLD)[4] : R[fold === 0 ? 1 : fold === 2 ? 4 : 3]) }
    }
    return p.edge()
  })
  at(E, picture, w.x, w.y)
}
// A wall clock with the time of the game. pendulum: its length.
export function clock(E, x, y, { r = 8, hex = '#8a5638', pendulum = 0 } = {}) {
  const c = E.c, m = E.minutes
  if (pendulum) { const a = Math.sin(E.t * 3.1) * .32, u = x + Math.sin(a) * pendulum, v = y + r + Math.cos(a) * pendulum; for (let k = 0; k <= 8; k++) E.rect(x + (u - x) * k / 8, y + r + (v - y - r) * k / 8, 1, 1, '#c08a35'); E.rect(u - 2, v - 1, 4, 4, '#edb83c') }
  at(E, E.image(`clock${r}${hex}`, () => { const p = new Pix(r * 2 + 6, r * 2 + 6, r + 3, r + 3); p.ball(0, 0, r, r, hex); p.ball(0, 0, r - 2, r - 2, '#fff6de', { flat: .9, lo: 4 }); for (let k = 0; k < 12; k++) p.set(Math.sin(k / 6 * Math.PI) * (r - 3), -Math.cos(k / 6 * Math.PI) * (r - 3), K(DARK)[k % 3 ? 4 : 1]); return p.edge() }), x, y)
  const hand = (a, long, hex) => { for (let k = 0; k <= long; k++) E.rect(x + Math.round(Math.sin(a) * k), y - Math.round(Math.cos(a) * k), 1, 1, hex) }
  c.globalAlpha = 1; hand(m / 720 * Math.PI * 2, r - 5, '#3a2734'); hand(m / 60 * Math.PI * 2, r - 3, '#6a4a4a')
}
// A small house cat, asleep in a curl. It lifts its head when somebody comes, and purrs when the
// piece it lies on is touched.
export function cat(E, x, y, { y: sort = y, of, hex = '#8c8a92', belly = '#f4e6cf' } = {}) {
  const near = E.people.some(([a, b]) => Math.hypot(a - x, b - sort) < 58), purr = E.since(of) < 3.2, awake = near || purr
  const breath = Math.sin(E.t * (purr ? 5 : 1.7)) > 0 ? 1 : 0, tail = awake ? Math.round(Math.sin(E.t * 2.2) * 1.4) : 0, blink = E.t % 4.3 < .16 || purr
  const picture = E.image(`cat${hex}${awake}${breath}${tail}${blink}`, () => {
    const p = new Pix(36, 30, 18, 24), R = K(hex)
    p.ball(1, -5, 10, 5.4 + breath * .5, hex); for (let k = -6; k <= 7; k += 4) for (let j = 0; j < 3; j++) p.set(k + 2, -10 - breath * .5 + j + Math.abs(k) * .22, R[1])
    for (let k = 0; k <= 12; k++) { const a = k / 12 * 2.5; p.ball(11 - Math.sin(a) * 1 - k * .9, -1 - Math.sin(a * .5) + (k < 3 ? tail - 1 : 0), 1.7, 1.6, k > 9 ? belly : hex) }
    const hy = awake ? -11 : -6
    if (awake) p.ball(-6, -7, 4.6, 4, hex)
    p.ball(-8, hy, 5, 4.2, hex); for (const s of [-1, 1]) { p.set(-8 + s * 3, hy - 4, R[3]); p.set(-8 + s * 4, hy - 4, R[4]); p.set(-8 + s * 4, hy - 5, R[3]); p.set(-8 + s * 3, hy - 3, K('#e79a92')[4]) }
    p.ball(-8, hy + 2, 2.4, 1.5, belly); p.set(-8, hy + 1, K('#d8706a')[3])
    if (awake && !blink) for (const s of [-2, 2]) { p.set(-8 + s, hy, K(DARK)[0]); p.set(-8 + s, hy - 1, K(DARK)[0]) }
    else for (const s of [-1, 1]) { p.set(-8 + s * 2, hy, K(DARK)[1]); p.set(-8 + s * 3, hy, K(DARK)[1]) }
    return p.edge()
  })
  E.put(sort + .2, () => {
    at(E, picture, x, y)
    if (purr) for (let k = 0; k < 2; k++) { const q = wrap(E.since(of) * .6 + k * .5), u = Math.round(x - 8 + Math.sin(q * 5 + k * 3) * 4), v = Math.round(y - 20 - q * 14); E.c.globalAlpha = 1 - q; for (const [a, b, n] of [[-2, 0, 2], [1, 0, 2], [-2, 1, 5], [-1, 2, 3], [0, 3, 1]]) E.rect(u + a, v + b, n, 1, '#ef5d72') }
    E.c.globalAlpha = 1
    if (!awake) { const q = wrap(E.t * .3); E.c.globalAlpha = Math.sin(q * Math.PI) * .8; const u = x - 14 - q * 5, v = y - 14 - q * 9; E.rect(u, v, 3, 1, '#fffaf0'); E.rect(u + 1, v + 1, 1, 1, '#fffaf0'); E.rect(u, v + 2, 3, 1, '#fffaf0'); E.c.globalAlpha = 1 }
  })
}
// Fish between x0 and x1; `quick` when somebody taps the glass.
export function swim(E, x0, x1, y0, y1, sort, { n = 4, hues = ['#f08a4a', '#f4c64a', '#e2697a', '#5fb7d8'], of } = {}) {
  const quick = of != null && E.since(of) < 2.5 ? E.since(of) : 0
  E.put(sort + .2, () => {
    for (let k = 0; k < n; k++) {
      const long = x1 - x0 - 8, q = wrap(E.t * (.03 + k * .009) + quick * .22 + hash3(k, 2, 5)) * 2, back = q > 1, u = Math.round(x0 + 4 + (back ? 2 - q : q) * long), v = Math.round(y0 + 3 + hash3(k, 4, 1) * (y1 - y0 - 6) + Math.sin(E.t * 1.4 + k * 2) * 1.5), d = back ? -1 : 1, hue = hues[k % hues.length]
      E.rect(u - 2, v - 1, 5, 3, hue); E.rect(u - 1, v - 2, 3, 1, hue); E.rect(u - d * 3 - (d < 0 ? 0 : 0), v - (Math.floor(E.t * 6 + k) % 2 ? 2 : 1), 1, 3, hue); E.rect(u + d * 2, v - 1, 1, 1, '#2b2333')
    }
    for (let k = 0; k < 3; k++) { const q = wrap(E.t * .35 + k / 3); E.c.globalAlpha = .7; E.rect(x1 - 9 + Math.sin(q * 9 + k) * 1.5, y1 - q * (y1 - y0), 1, 1, '#e8fbff') }
    E.c.globalAlpha = 1
  })
}
// Small tones that rise from something that rings.
export function notes(E, x, y, age, hue = '#ffe48a') {
  if (age > 2.6) return
  E.put(9980, () => { for (let k = 0; k < 3; k++) { const q = (age - k * .3) / 2; if (q < 0 || q > 1) continue; const u = Math.round(x + (k - 1) * 9 + Math.sin(q * 6 + k) * 3), v = Math.round(y - q * 22); E.c.globalAlpha = 1 - q; E.rect(u, v, 3, 2, hue); E.rect(u + 2, v - 5, 1, 6, hue); E.rect(u + 3, v - 5, 2, 1, hue) } E.c.globalAlpha = 1 })
}
// Rain that runs down the glass, and the flash of lightning.
export function wetGlass(E, w) {
  const { wet, snow } = E.S
  if (wet > .02) for (let n = 0; n < 2 + wet * 5; n++) { const q = wrap(E.t * (snow ? .25 : .5 + hash3(n, w.x, 2) * .6) + hash3(n, w.x, 5)), u = 1 + Math.floor(hash3(n, w.x, 8) * (w.w - 2)), long = snow ? 1 : 2 + Math.floor(hash3(n, 3, 4) * 3); E.c.globalAlpha = .7; if (w.shape !== 'round' && !(w.shape === 'arch' && q * w.h < w.w / 2)) E.rect(w.x + u, w.y + q * (w.h - long), 1, long, snow ? '#ffffff' : '#dff1ff') }
  if (E.flash) { E.c.globalAlpha = .75 * E.flash; E.rect(w.x, w.y + (w.shape ? w.w * .3 : 0), w.w, w.h - (w.shape ? w.w * .3 : 0), '#e6edff') }
  E.c.globalAlpha = 1
}
export { at }
