// The puzzle and the leader of the Wind gym in its barn (ranch_gym.js). State: scene.gym, see
// server/activities/gym_puzzles.py. The wind is drawn everywhere at once: blades, chimes, pinwheels,
// rooster and grass all follow it.
import { floors, headOf, skyOf, moving } from './rooms.js'
import { T, mid, clamp, seen, face, each, toward, turnTo, arrow, WAYS, sparkle, burst, badge, mon, l3, parts, put, turned, swung } from './gym_play.js'
import { badgePicture } from '../town_props.js'
import { stamp } from '../town_pixels.js'
import { K, step, hash3, STRAW, ROPE, blades, bell, wheel, ropes, range } from './gym_kit.js'
import { CLOTH } from './ranch_gym.js'
import { WOOD, DARK, CREAM, RED, IRON, BRASS } from './pieces.js'

const ID = 'room.wind_gym', QUARTER = Math.PI / 2, TRENCH = [504, 192, 48, 192]
const walk = p => { for (let y = 0; y < 192; y++) for (let x = 0; x < 48; x++) { const b = y % 8, n = y >> 3; p.set(x, y, b === 7 ? K(DARK)[1] : (x === 4 || x === 43) && b === 3 ? K(IRON)[1] : step(K('#d6a56c'), (b === 0 ? 5 : 3.4) + (hash3(n, 2, 5) - .5) * 1.4 - (hash3((x + n * 7) >> 2, y, 4) < .14 ? .8 : 0))) } }
const roll = p => { for (let y = -13; y <= 0; y++) for (let x = -26; x < 26; x++) p.set(x, y, step(K('#c98f56'), 4.4 - Math.abs(y + 9) * .36 - (x % 8 === 0 ? 1.4 : 0))); for (const u of [-14, 12]) p.fill(u, -13, 2, 14, ROPE, 4); p.edge().shadow(0, 1, 28, 3) }
const chime = (hex, tail) => (p, a) => { const s = Math.sin(a), k = Math.cos(a), at = (d, e = a) => [Math.sin(e) * d, Math.cos(e) * d]; p.line(0, 0, s * 5, k * 5, ROPE, 4); const [u, v] = at(9); p.ball(u, v, 4, 3.6, hex); p.set(u - 1, v - 2, [255, 255, 255]); const [e, f] = at(14); p.line(u, v + 3, e, f, ROPE, 4); const lean = a * 1.7; range(7, j => p.fill(Math.round(e + Math.sin(lean) * j) - 1, Math.round(f + j * Math.cos(lean * .6)), 3, 1, tail, j < 1 ? 5 : 3)); p.edge() }
const sled = p => {
  // Seen from the side, nose to the right: two red runners that curl up in front, boards on struts,
  // a back rest, a cushion of hay to sit on and the rope to hold on to.
  for (const [y, v] of [[-3, 2], [6, 4]]) {
    p.fill(-24, y, 42, 3, RED, v); p.fill(-24, y, 42, 1, RED, v + 1)
    for (let a = 0; a < 4.2; a += .06) for (const d of [7, 8, 9]) p.set(18 + Math.sin(a) * d, y - 7 + Math.cos(a) * d, K(RED)[d === 7 ? v + 1 : v])
    for (const x of [-18, -2, 12]) p.fill(x, y - 6, 3, 6, WOOD, 3)
  }
  range(4, k => p.plank(-22, -11 + k * 3, 38, 3, '#e0a868', 4 + k % 2))
  p.fill(-24, -24, 4, 17, WOOD, 4); p.plank(-25, -25, 6, 4, '#e0a868', 5)
  for (let j = 0; j < 9; j++) for (let i = 0; i < 26; i++) if (hash3(i, j, 8) < .94 && (i > 0 && i < 25 || j > 2)) p.set(-19 + i, -17 + j, K(STRAW)[2 + Math.floor(hash3(i >> 1, j, 3) * 3)])
  range(9, k => p.line(-18 + k * 3, -16, -19 + k * 3 + k % 3, -20 - k % 2, STRAW, 4 + k % 2))
  for (const x of [-12, 0]) p.fill(x, -17, 2, 9, RED, 4)
  p.line(26, -9, 14, -14, ROPE, 5); p.line(14, -14, 6, -12, ROPE, 5); p.edge().shadow(0, 8, 25, 4)
}
const post = p => {   // the vane: a post with a wheel to turn and a dial below the rooster
  p.post(-2, -34, 5, 34, WOOD, .1); p.fill(-9, -8, 19, 8, '#9b8f84', 3); p.fill(-9, -8, 19, 2, '#9b8f84', 5); p.edge()
  p.ball(0, -17, 8, 8, '#8a5238', { flat: .4 }); p.ball(0, -17, 5, 5, '#5b3628', { flat: 1 }); range(4, k => { const a = k * QUARTER + .4; p.line(0, -17, Math.cos(a) * 10, -17 + Math.sin(a) * 10, WOOD, 4, 2) }); p.ball(0, -17, 2.4, 2.4, BRASS)
  p.edge().shadow(0, 0, 14, 4)
}
// The rooster over its dial, seen a little from above: beak and red comb point where the wind goes.
const rooster = (p, a) => {
  const c = Math.cos(a), s = Math.sin(a), at = (u, v) => [u * c - v * s, (u * s + v * c) * .78]
  const fill = (hex, v, test) => { for (let u = -24; u <= 28; u += .5) for (let w = -13; w <= 13; w += .5) if (test(u, w)) { const [x, y] = at(u, w); p.set(x, y, step(K(hex), v - w / 13 + (y < 0 ? .4 : 0))) } }
  fill(BRASS, 3.4, (u, w) => Math.abs(w) < 1.6 && u > -20 && u < 16)
  fill('#e8604a', 3.6, (u, w) => u > 12 && u < 27 && Math.abs(w) < (27 - u) * .72)
  fill('#fff1d0', 4, (u, w) => u < -9 && u > -23 && Math.abs(w) < (-u - 6) * .62 && u + Math.abs(w) * .7 < -10)
  fill(BRASS, 4, (u, w) => Math.hypot(u * .8, w) < 5.4); p.edge()
}
const pinwheel = hex => (p, a) => { blades(p, { r: 10, a, cloth: [hex, '#fff1d0'], wide: .62, bars: 0, wood: hex, hub: BRASS }) }
const CORNERS = [[20, 346, 0], [44, 306, 1], [22, 236, 2], [566, 250, 0], [566, 330, 2], [492, 226, 3]]

const P = parts(), { still, turning, swinging } = P
const WALK = still('gym:walk', [48, 192, 0, 0], walk), ROLL = still('gym:roll', [62, 24, 30, 18], roll), SLED = still('gym:sled', [64, 46, 30, 32], sled), POST = still('gym:post', [44, 54, 20, 44], post)
const SHUT = still('gym:shut', [66, 32, 9, 26], p => { ropes(p, { at: [0, 48], post: '#e8604a' }); range(4, k => { for (let j = 0; j < 6; j++) for (let i = j >> 1; i < 7 - (j >> 1); i++) p.set(5 + k * 11 + i, -10 + j + (k === 1 || k === 2 ? 1 : 0), K(k % 2 ? '#fff1d0' : '#e8604a')[4]) }) })
const SHADE = turning('gym:shade', 24, QUARTER, [150, 150, 75, 75], (p, a) => blades(p, { r: 70, a, dark: [24, 44, 30] }))
const GREAT = turning('gym:great', 24, QUARTER, [66, 66, 33, 33], (p, a) => blades(p, { r: 28, a, cloth: ['#e8604a', '#fff1d0'] }))
const MILLS = [['left', '#4f8fc0'], ['right', '#f2b45c']].map(([side, hex]) => turning('gym:' + side + 'mill', 16, QUARTER, [44, 44, 22, 22], (p, a) => blades(p, { r: 17, a, cloth: [hex, '#fff1d0'], bars: 5 })))
const CHIMES = ['#6fc3cf', '#f2b45c', '#e58aa8', '#9ccf7a'].map((hex, i) => swinging('gym:chime' + i + ':', 5, .8, [44, 34, 22, 3], chime(hex, ['#e8604a', '#fff1d0'][i % 2])))
const BELLS = Object.fromEntries([6, 9].map(r => [r, swinging('gym:bell' + r + ':', 5, .8, [44, 40, 22, 4], (p, a) => bell(p, { r, a }))]))
const ROOSTER = turning('gym:rooster', 32, Math.PI * 2, [68, 60, 34, 30], rooster)
const PINS = CLOTH.map((hex, n) => turning('gym:pin' + n + ':', 12, QUARTER, [30, 30, 15, 15], pinwheel(hex)))
moving(ID, P.list)

export const wind = {
  ground(art, c, R, g, view, t) {
    const F = floors(ID); if (!F) return
    c.drawImage(F.empty.canvas, 0, -headOf(ID))
    // The boardwalk lies rolled up at its near end until the way is open.
    const laid = toward('walk' + R.z, g.open ? 1 : 0, t, .9), [x, y, w, h] = TRENCH, n = Math.round(laid * h)
    if (n) { c.save(); c.beginPath(); c.rect(x, y + h - n, w, n); c.clip(); put(c, WALK, x, y); c.restore() }
    const S = skyOf(ID), sun = S ? S.power * (1 - S.night) : 0, turn = this.turn(R, g, t)
    // The great blades of the gable cross the light on the meadow.
    if (sun > .35 && seen(view, 268, 290, 60)) { c.globalAlpha = .13 * sun; turned(c, SHADE, turn * .5, 268 - (S.lean || 0) * 30, 290); c.globalAlpha = 1 }
    if (g.open) return
    // Straw and light grass drift along the wind; a gust draws long streaks.
    const [dx, dy] = WAYS[g.wind] || [0, 0], hard = g.run ? 2.4 : 1, bw = 15 * T, bh = 8 * T
    for (let i = 0; i < 20; i++) {
      const k = t * (34 + i % 4 * 7) * hard, u = 4 * T + ((i * 97 + dx * k) % bw + bw) % bw, v = 8 * T + ((i * 61 + dy * k) % bh + bh) % bh
      if (!seen(view, u, v, 10)) continue
      const long = (g.run ? 7 : 3) + i % 3, col = i % 4 ? '#e9f7c4' : '#f6d679'
      for (let q = 0; q < long; q++) { c.globalAlpha = (g.run ? .8 : .55) * (q + 1) / long; art.rect(Math.round(u + dx * q * 3 + (dx ? 0 : Math.sin(q + i))), Math.round(v + dy * q * 3 + (dy ? 0 : Math.sin(q * .8 + i) * 1.4)), dx ? 3 : 1, dy ? 3 : 1, col) }
    }
    c.globalAlpha = 1
  },
  // How far the blades have turned; faster while the wind blows hard.
  turn(R, g, t) { const fast = toward('gust' + R.z, g.run ? 1 : 0, t, 1.2), e = this.spun ||= { a: 0, t }; if (t > e.t) e.a += Math.min(.1, t - e.t) * (.7 + fast * 4.6); e.t = t; return e.a },
  live(art, c, objects, R, g, view, t, ids, pos) {
    const { rect: r, oval: o } = art, rows = R.map.rows, turn = this.turn(R, g, t)
    // The mills of the roof reach into the gable; behind everybody.
    objects.push([1, () => {
      turned(c, GREAT, turn * .5, 300, -30)
      turned(c, MILLS[0], turn, 175, -15)
      turned(c, MILLS[1], -turn * .9, 425, -15)
    }])
    // A loft full of chimes that ring before the wind rises.
    const ringing = !g.open && g.run && g.run.start > 0 || g.stage.state === 'enter' && g.stage.age > 1.2 || g.stage.state === 'lost' && g.stage.age < 3
    const sway = toward('chime' + R.z, ringing ? 1 : 0, t, 4), [dx] = WAYS[g.wind] || [0], lean = i => dx * .2 * (g.open ? 0 : 1) + Math.sin(t * (2 + sway * 12) + i * 1.3) * (.12 + sway * .55)
    objects.push([2, () => { for (let i = 0; i < 20; i++) { const u = 34 + i * 28; if (Math.abs(u - 300) > 78 && seen(view, u, 24, 20)) swung(c, CHIMES[i % 4], lean(i), u, 15 + i % 3 * 2) } }])
    objects.push([77.5, () => { for (const [i, u, q] of [[0, 262, 6], [1, 300, 9], [2, 338, 6]]) swung(c, BELLS[q], Math.sin(t * (1.4 + sway * 9) + i) * (.05 + sway * .5), u, 18) }])
    each(rows, 'v', (x, y) => {
      const u = mid(x), v = mid(y), a = turnTo('vane' + R.z, ({ right: 0, down: 1, left: 2, up: 3 }[g.wind] || 0) * QUARTER, t)
      objects.push([v + 8, () => { put(c, POST, u, v + 9); turned(c, ROOSTER, a + Math.sin(t * 2.3) * .05, u, v - 28) }])
    })
    for (const [u, v, n] of CORNERS) if (seen(view, u, v)) objects.push([v, () => { r(u, v - 30, 2, 30, '#7a4a34'); r(u, v - 30, 1, 30, '#c98f56'); turned(c, PINS[n], turn * 3 + n + u, u + 1, v - 31) }])
    // The way that is still shut: the roll of boards and a rope with pennants at both ends.
    const laid = toward('walk' + R.z, g.open ? 1 : 0, t, .9)
    if (laid < 1) {
      const edge = 384 - laid * 192
      objects.push([laid ? edge - 14 : 381, () => put(c, ROLL, 528, edge - 2)])
    }
    if (laid < .08) for (const y of [195, 391]) objects.push([y, () => put(c, SHUT, 504, y)])
    if (g.open) return
    // The sled follows its rider, or waits at the start.
    const on = g.rider != null && pos[g.rider], [u, v] = on || [mid(g.sled[0]), mid(g.sled[1])], slide = g.run && g.run.start <= 0 && g.run.start + g.run.span > 0
    objects.push([v - 2, () => {
      put(c, SLED, u, v + 1)
      if (slide) for (let i = 0; i < 10; i++) { const k = (t * 3 + i / 10) % 1, [a, b] = WAYS[g.wind] || [0, 0]; r(Math.round(u - a * (18 + k * 30) + (i % 6 - 3) * 5 * Math.abs(b)), Math.round(v - b * (10 + k * 24) + (i % 6 - 3) * 3 * Math.abs(a) - Math.sin(k * 3.1) * 9), 3, 2, i % 2 ? '#f6d679' : '#a9d46c') }
    }])
    if (on && g.run?.end === 'mud' && g.run.start + g.run.span <= 0) objects.push([v + 9, () => { for (let i = 0; i < 12; i++) { const k = clamp(-(g.run.start + g.run.span) * 1.6, 0, 1); r(Math.round(u + Math.cos(i * .55) * 28 * k), Math.round(v - Math.abs(Math.sin(i * .55)) * 26 * Math.sin(k * 3) + 4), 4, 3, i % 3 ? '#6e4c36' : '#4b3226') } }])
    if (on && g.wish) objects.push([v + 40, () => { o(u + 20, v - 38, 11, 10, '#253342'); o(u + 20, v - 38, 9.5, 8.5, '#fffaf0'); arrow(art, u + 20, v - 38, g.wish, 5, '#e8622c', 2) }])
    else if (on && !g.run && t % 2 < 1.2) objects.push([v + 40, () => { for (const way in WAYS) { const [a, b] = WAYS[way]; arrow(art, u + a * 25, v - 10 + b * 24, way, 3.5, '#352536', 4); arrow(art, u + a * 25, v - 10 + b * 24, way, 3.5, '#fffbe0', 2) } }])
  },
  // Where her Ampharos stands, for the partners of the visitors (world.js).
  beside: ([sx, sy]) => [mid(sx) - 20, mid(sy) + 1],
  // The leader jumps off a haystack; landing makes the chime on her head bounce.
  leader(art, c, objects, R, g, view, t, ids, me, spot) {
    const [sx, sy] = R.map.gym.stage, s = g.stage, x = mid(sx) + 14, y = mid(sy)
    const k = s.state === 'enter' ? clamp((s.age - .35) / .75, 0, 1) : 1
    const joy = s.state === 'lost' && s.age < 3 ? Math.abs(Math.sin(s.age * 5)) * 9 : 0, top = 3 * T - 14
    const u = 9 * T + (x - 9 * T) * k, v = top + (y - top) * k, air = Math.sin(k * Math.PI) * 34 + joy
    const spin = s.state === 'won' && s.age < 1.6 ? Math.floor(s.age * 9) % 8 : k < 1 ? 6 : face(u, v, ...me)
    objects.push([y + 1, () => {
      mon(art, ids, spot?.form || 'ampharos', x - 34, y + 1 - joy * .4, face(x - 34, y, ...me), 40, t, 'Idle', 1.3)
      art.hero(9, u, v - air, spin, k < 1 ? 1.2 : null, .95)
      if (s.state === 'enter' && k === 1) { const q = clamp((s.age - 1.1) / .5, 0, 1); for (let i = 0; i < 12; i++) art.rect(Math.round(u + (i - 6) * 5 * (1 + q)), Math.round(v - Math.sin(q * 3) * (9 + i % 3 * 4)), 3, 2, i % 2 ? '#f6d679' : '#b98a36'); if (s.age > 1.3) l3(art, u + 4, v - 22, u + 8, v - 38) }
      if (s.state === 'idle' && t % 4 < 1) sparkle(art, u + 9, v - 30, 2 + t % 4 * 3, '#fff6c0')
      if (s.state === 'lost') { burst(art, u, v - 34, s.age / 2, ['#f2d27c', '#fff0b0', '#ef6a4c'], 42); badge(art, mid(sx), y + 8, s.age, '#e2b35f', (a, b) => stamp(c, badgePicture('风铃徽章', 18), a, b)) } // i18n: skip
      if (s.state === 'won') for (let i = 0; i < 4; i++) sparkle(art, u + Math.cos(t * 3 + i * 1.6) * 20, v - 18 + Math.sin(t * 3 + i * 1.6) * 8, 3, '#dffcff')
    }])
    return [u, v - 34 - air]
  },
}
