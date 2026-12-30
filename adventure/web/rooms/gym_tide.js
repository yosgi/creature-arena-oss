// The puzzle and the leader of the Tide gym in its wave (tide_gym.js). State: scene.gym, see
// server/activities/gym_puzzles.py. High and low water are two pictures of the floor; light from the
// water moves over the basins and the wall.
import { floors, headOf, skyOf, moving } from './rooms.js'
import { T, mid, clamp, smooth, seen, face, each, toward, burst, badge, mon, l3, parts, put, turned, swung } from './gym_play.js'
import { badgePicture } from '../town_props.js'
import { stamp } from '../town_pixels.js'
import { K, step, bayer, hash3, ROPE, bell, wheel, ropes, range, patch } from './gym_kit.js'
import { crest } from './tide_gym.js'
import { Pix, WOOD, DARK, CREAM, RED, IRON, BRASS } from './pieces.js'

const ID = 'room.tide_gym', NET = 96, RAFTED = 7, HANG = [276, 14]
const P = parts(), { still, turning, swinging } = P
// The net of light below moving water, one tile that repeats: bright where two cells meet.
const NETTED = still('gym:net', [NET, NET, 0, 0], function* (p) {
  const dots = []; range(17, k => dots.push([hash3(k, 1, 31) * NET, hash3(k, 2, 31) * NET]))
  for (let y = 0; y < NET; y++) {
    if (y % 12 === 11) yield
    for (let x = 0; x < NET; x++) {
      let a = 1e9, b = 1e9; const u = x + Math.sin(y / NET * 12.566) * 4, v = y + Math.sin(x / NET * 12.566) * 4
      for (const [i, j] of dots) { let dx = Math.abs(u - i) % NET, dy = Math.abs(v - j) % NET; dx = Math.min(dx, NET - dx); dy = Math.min(dy, NET - dy); const d = dx * dx + dy * dy; if (d < a) { b = a; a = d } else if (d < b) b = d }
      const k = 1 - (Math.sqrt(b) - Math.sqrt(a)) / 5; if (k > 0) p.set(x, y, [222, 252, 240], (Math.floor(k * 3 + bayer(x & 3, y & 3)) / 3) * 190)
    }
  }
})
const stone = n => p => {
  const S = K('#b4bcb2')
  for (let y = -8; y <= 9; y++) for (let x = -11; x <= 11; x++) {
    const w = 1 + (patch(Math.atan2(y, x) * 4 + 40, n * 9 + 9, 3, n + 2) - .5) * .2, d = Math.hypot(x / 11, y / 7.4) / w, e = Math.hypot(x / 11, (y - 3) / 7.4) / w
    if (d < 1) p.set(x, y, step(S, 4.4 - (d > .82 ? (y > 0 ? .2 : -.7) : 0) - x / 22 + (hash3(x + 40 >> 1, y + 40 >> 1, n) < .16 ? -1 : 0)))
    else if (e < 1) p.set(x, y, step(S, 1.2 - x / 16))
  }
  range(3, k => p.set(-6 + k * 5 + n % 2 * 2, -3 + k * 2, K('#6fa06a')[3])); p.edge(.3)
}
const logs = p => {
  range(4, k => { const y = -9 + k * 5; for (let j = 0; j < 5; j++) for (let x = -23; x < 24; x++) p.set(x, y + j, step(K('#d6a56c'), [4.6, 4, 3, 2.2, 1][j] - (hash3((x + k * 9) >> 2, j, 6) < .16 ? .8 : 0))); p.ball(-23, y + 2, 1.6, 2, '#e8c48c', { flat: .8 }); p.ball(23, y + 2, 1.6, 2, '#a87848', { flat: .8 }) })
  for (const u of [-15, 13]) for (let y = -10; y < 11; y++) { p.set(u, y, K(ROPE)[y & 1 ? 5 : 3]); p.set(u + 1, y, K(ROPE)[y & 1 ? 4 : 2]) }
  p.edge()
}
const RAFT = still('gym:raft', [54, 26, 27, 12], logs)
// At low water it lies on the sand in pieces: turned, sunk in and heaped up, with a gap at both decks.
// [cells from the first of the way, turned by, moved by x and y]
const AGROUND = [[0, .42, -9, 17], [1, -.3, 7, 8], [2, .22, -5, -3], [3, -.5, 8, -17]]
const WRECK = AGROUND.map(([n, lean]) => turning('gym:wreck' + n + ':', 6, 1.2, [68, 60, 34, 30], (p, k) => {
  const q = new Pix(...RAFT.size), a = lean * k, s = Math.sin(a), e = Math.cos(a); logs(q)
  for (let y = -29; y < 30; y++) for (let x = -33; x < 34; x++) { const u = Math.round(x * e + y * s) + q.ax, v = Math.round(y * e - x * s) + q.ay, o = (v * q.w + u) * 4; if (u >= 0 && v >= 0 && u < q.w && v < q.h && q.data[o + 3] > 200) p.set(x, y, [q.data[o], q.data[o + 1], q.data[o + 2]]) }
  p.shadow(0, 8, 24, 5)
}))
// Ropes with pennants close the raft at both decks while it is aground.
const BARRED = still('gym:barred', [64, 34, 7, 26], p => { ropes(p, { at: [0, 48], post: RED }); range(4, k => { for (let j = 0; j < 6; j++) for (let i = j >> 1; i < 7 - (j >> 1); i++) p.set(5 + k * 11 + i, -10 + j + (k === 1 || k === 2 ? 1 : 0), K(k % 2 ? '#fff1d0' : RED)[4]) }) })
const STONES = [0, 1, 2, 3].map(n => still('gym:stone' + n, [28, 24, 13, 11], stone(n)))
const STAND = still('gym:stand', [52, 36, 26, 28], p => { for (const u of [-20, 15]) { p.post(u, -22, 5, 24, '#7a5a48', .1); p.fill(u - 2, 0, 9, 3, '#9aa7a8', 3); p.fill(u, -24, 5, 3, BRASS, 4) } p.edge().shadow(0, 2, 24, 4) })
const buoy = hex => p => { p.ball(0, -5, 7, 6, hex); p.fill(-6, -6, 13, 2, CREAM, 4); p.fill(-1, -17, 2, 7, IRON, 3); p.ball(0, -18, 2.4, 2.4, '#ffe39a', { lo: 4 }); p.edge() }
const crestWave = f => p => {   // the wave that carries 潮音 onto her stage
  for (let x = -44; x <= 44; x++) { const k = (x + 44) / 88, h = (6 + k ** 2.2 * 22 + Math.sin(x / 5 + f * 1.57) * 1.6) * Math.min(1, Math.sqrt((1 - k) * 9)); for (let y = 0; y < h; y++) { const q = y / h; p.set(x, 8 - y, q > .82 ? (hash3(x + f * 7 >> 1, y >> 1, 4) < .25 ? K('#9fdbe0')[4] : [246, 253, 250]) : step(K('#3f9dbb'), 1.4 + q * 3 + (Math.sin(y * .9 - x * .16 + f) > .7 ? 1 : 0))) } }
  range(7, k => { const a = k * .7 + f; p.ball(38 + Math.cos(a) * 7, -17 + Math.sin(a) * 5, 2.2, 2.2, '#f4fffa', { lo: 4 }) }); p.edge(.5)
}
const WHEEL = turning('gym:wheel', 8, Math.PI / 4, [48, 48, 24, 24], (p, a) => wheel(p, { r: 17, a }))
const HAND = turning('gym:hand', 24, Math.PI * 2, [32, 32, 16, 16], (p, q) => { p.line(-Math.cos(q) * 4, -Math.sin(q) * 4, Math.cos(q) * 12, Math.sin(q) * 12, RED, 3, 2); p.ball(0, 0, 2.6, 2.6, DARK) })
const BELL = swinging('gym:tidebell', 6, .5, [64, 52, 32, 6], (p, a) => bell(p, { r: 13, a }))
const BUOY = Object.fromEntries([RED, '#f2b03c'].map(hex => [hex, still('gym:buoy' + hex, [24, 34, 12, 26], buoy(hex))]))
const RING = still('gym:ring', [34, 22, 17, 12], p => { for (let y = -8; y <= 7; y++) for (let x = -14; x <= 14; x++) { const d = Math.hypot(x / 14, y / 7.4); if (d < 1 && d > .5) p.set(x, y, step(K(Math.floor((Math.atan2(y * 1.9, x) + 6.7) / .785) % 2 ? CREAM : RED), 4 - y / 6)) } p.edge() })
const WAVES = [0, 1, 2, 3].map(n => still('gym:wave' + n, [104, 48, 50, 34], crestWave(n)))
moving(ID, P.list)
function shine(c, view, x0, y0, x1, y1, t, alpha) {
  x0 = Math.max(x0, view.x - 1); y0 = Math.max(y0, view.y - 1); x1 = Math.min(x1, view.x + view.w + 1); y1 = Math.min(y1, view.y + view.h + 1)
  if (alpha < .02 || x0 >= x1 || y0 >= y1) return
  c.globalCompositeOperation = 'screen'
  for (const [dx, dy, k] of [[7, 4, 1], [-5, 6, .7]]) {
    c.globalAlpha = alpha * k
    const u = Math.round(t * dx + Math.sin(t * .5) * 5) % NET, v = Math.round(t * dy) % NET
    for (let y = Math.floor((y0 - v) / NET) * NET + v; y < y1; y += NET) for (let x = Math.floor((x0 - u) / NET) * NET + u; x < x1; x += NET) put(c, NETTED, x, y)
  }
}
// The wet cells as a path, in runs along the rows.
function basins(c, rows) { c.beginPath(); rows.forEach((row, y) => { for (const m of row.matchAll(/[~=+]+/g)) c.rect(m.index * T, y * T, m[0].length * T, T) }) }

export const tide = {
  ground(art, c, R, g, view, t) {
    const F = floors(ID), rows = R.map.rows; if (!F) return
    const { rect: r } = art, up = headOf(ID), S = skyOf(ID), light = S ? .16 + S.power * .3 : .4
    const ebb = toward('ebb' + R.z, g.low && !g.open ? 1 : 0, t, 1.6), dry = toward('dry' + R.z, g.low || g.open ? 1 : 0, t, 1.6), rise = 1 - ebb
    c.drawImage(F.empty.canvas, 0, -up)
    if (ebb > 0) { c.save(); c.globalAlpha = ebb; c.drawImage(F.second.canvas, 0, -up); c.restore() }
    // Light of the water: over the basins, and weaker on the tiles of the wall.
    c.save(); basins(c, rows); c.clip(); shine(c, view, T, 3 * T, 22 * T, 18 * T, t, light * (.25 + rise * .75)); c.restore()
    if (view.y < 50) { c.save(); c.beginPath(); c.moveTo(15, 50); for (let x = 15; x <= 537; x += 18) c.lineTo(x, 72 - crest(x) + 6); c.lineTo(537, 50); c.closePath(); c.clip(); shine(c, view, 15, -96, 537, 50, -t * .8, light * .55 * (.4 + rise * .6)); c.restore() }
    each(rows, '~', (x, y) => {
      if (ebb > .8 || (x * 7 + y * 3) % 4 || !seen(view, x * T, y * T, 24)) return
      const k = Math.sin(t * 1.3 + x * 2 + y)
      if (k > 0) { c.globalAlpha = k * .8 * rise; r(Math.round(x * T + 4 + k * 5), y * T + 11, 9, 1, '#e8fffb'); r(Math.round(x * T + 7 + k * 5), y * T + 13, 4, 1, '#e8fffb'); c.globalAlpha = 1 }
    })
    if (dry > 0) {
      c.save(); c.globalAlpha = dry
      each(rows, '=', (x, y) => { const u = mid(x) + (y % 2 ? 1 : -1), v = mid(y); put(c, STONES[(x + y * 2) % 4], u, v); if (rise > .5) { r(u - 11 + Math.round(Math.sin(t * 2 + y) * 2), v + 10, 20, 1, '#e8fffb'); r(u - 13, v + 7, 3, 1, '#e8fffb') } })
      c.restore()
    }
    each(rows, '+', (x, y) => {
      if (x % 2 === 0) return
      const u = (x + 1) * T, v = mid(y) + Math.round(Math.sin(t * 2 + y * 1.7) * 1.4 * rise), [n, , dx, dy] = AGROUND[y - RAFTED]
      if (ebb > .1) return turned(c, WRECK[n], ebb, u + dx * ebb, v + dy * ebb)
      put(c, RAFT, u, v)
      if (rise > .5) { r(u - 24, v + 12, 48, 1, '#f0fbf7'); r(u - 20 + Math.round(Math.sin(t * 2 + y) * 3), v + 14, 30, 1, '#9fdbe0') }
    })
    // The water is about to change: the way that will close blinks.
    if (g.turning != null && Math.sin(t * 16) > 0) each(rows, g.low ? '=' : '+', (x, y) => { c.strokeStyle = '#ffe07a'; c.lineWidth = 2; c.strokeRect(x * T + 2, y * T + 2, T - 4, T - 4) })
  },
  live(art, c, objects, R, g, view, t, ids) {
    const { rect: r, oval: o } = art, rows = R.map.rows, rise = 1 - toward('ebb' + R.z, g.low && !g.open ? 1 : 0, t, 1.6)
    let n = 0
    each(rows, 'w', (x, y) => {
      const i = n++, u = mid(x), v = mid(y), held = g.open || g.wheels[y > 14 ? 0 : 1]
      if (!seen(view, u, v)) return
      const turn = toward('wheel' + R.z + i, held ? 1 : 0, t, 3), e = (this.spun ||= {})[i] ||= { a: 0, t }
      if (t > e.t) e.a += Math.min(.1, t - e.t) * (.25 + turn * 2.4); e.t = t
      objects.push([v + 6, () => {
        put(c, STAND, u, v + 9)
        turned(c, WHEEL, e.a, u, v - 9)
        if (turn > .2) for (let k = 0; k < 6; k++) { const q = (t * 1.8 + k / 6) % 1; r(Math.round(u - 19 + k * 7), Math.round(v - 6 + q * 15), 2, 3, k % 2 ? '#dffaf8' : '#8fd8d6') }
      }])
    })
    if (rise < .5) for (const y of [170, 268]) objects.push([y, () => put(c, BARRED, 312, y)])
    // Sea water runs out of the two shells, less when the tide is low.
    objects.push([73, () => { for (const x of [60, 492]) { const w = 2 + Math.round(rise * 5), end = 82 + Math.round((1 - rise) * 8); for (let y = 58; y < end; y += 2) { const k = Math.round(Math.sin(y * .5 - t * 9) * .8); r(x - (w >> 1) + k, y, w, 2, '#7fcfe0'); r(x - (w >> 1) + k + 1, y, Math.max(1, w >> 2), 2, '#effcfa') } for (let k = 0; k < 5; k++) { const q = (t * 1.5 + k / 5) % 1; c.globalAlpha = 1 - q; r(Math.round(x + (k - 2) * 5 * q), Math.round(end - Math.sin(q * 3.1) * 6), 2, 2, '#f4fffa') } c.globalAlpha = rise * .7; const q = t * .8 % 1; r(Math.round(x - 6 - q * 12), end + 3, 6, 1, '#f4fffa'); r(Math.round(x + q * 12), end + 3, 6, 1, '#f4fffa'); c.globalAlpha = 1 } }])
    // Hand of the tide clock. The bell swings before a change, and the leader rings it on entering.
    const clock = R.map.furniture.find(f => f[0] === '潮位钟')
    if (clock) {
      const k = toward('hand' + R.z, g.low && !g.open ? 1 : 0, t, .9), a = -Math.PI / 2 + k * Math.PI, u = clock[1] * T + 24, v = clock[2] * T - 7
      objects.push([clock[2] * T + 46, () => turned(c, HAND, a, u, v)])
    }
    const [, sy] = R.map.gym.stage, s = g.stage, [bx, by] = HANG
    const ring = Math.max(0, g.turning != null ? 1 : s.state === 'enter' && s.age > 1.5 ? 1 - (s.age - 1.5) / 1.1 : s.state === 'lost' && s.age < 2 ? 1 - s.age / 2 : 0)
    objects.push([mid(sy) - 28, () => {
      const a = Math.sin(t * 13) * .5 * ring + Math.sin(t * 1.3) * .03
      swung(c, BELL, a, bx, by)
      for (let y = 0; y < 14; y += 2) r(Math.round(bx - Math.sin(a) * (30 + y)), by + 30 + y, 2, 2, y & 2 ? '#d9bd86' : '#fff1d0')
      if (ring) for (let i = 0; i < 3; i++) { const k = (t * 1.6 + i / 3) % 1; c.strokeStyle = 'rgba(255,240,180,' + (.8 - k * .8) + ')'; c.lineWidth = 1.5; for (const q of [0, Math.PI]) { c.beginPath(); c.arc(bx, by + 14, 18 + k * 22, q - .6, q + .6); c.stroke() } }
    }])
    // Floats at their chains, and regulars in the water: Psyduck on a lifebuoy, Marill peeking out.
    for (const [x, y, hex] of [[62, 178, RED], [470, 402, '#f2b03c'], [104, 392, '#f2b03c'], [494, 214, RED]]) if (seen(view, x, y)) objects.push([y, () => { const v = y + Math.round(Math.sin(t * 1.6 + x) * 1.6 * rise + (1 - rise) * 3); if (rise > .5) { r(x - 9, v, 18, 1, '#e8fffb') } put(c, BUOY[hex], x, v) }])
    for (const [key, a, b, f] of [['psyduck', 3, 9, 7], ['marill', 19, 12, 1], ['marill', 2, 13, 6]]) {
      const u = mid(a), v = mid(b) + Math.sin(t * 1.7 + a) * 2 * rise
      if (!seen(view, u, v)) continue
      objects.push([v, () => {
        if (rise > .5) { o(u, v, 13, 6, '#dffaf855'); if (key === 'psyduck') put(c, RING, u, v) }
        mon(art, ids, key, u, v, f, 22, t + a)
      }])
    }
  },
  // The leader rides a wave onto the stage and rings the bell; otherwise listens to the water.
  leader(art, c, objects, R, g, view, t, ids, me, spot) {
    const [sx, sy] = R.map.gym.stage, s = g.stage, x = mid(sx), y = mid(sy)
    const k = s.state === 'enter' ? smooth(s.age / 1.5) : 1
    const u = 3.5 * T + (x + 14 - 3.5 * T) * k, hop = s.state === 'lost' && s.age < 2.4 ? Math.abs(Math.sin(s.age * 6)) * 7 : 0
    const v = y + 1 - Math.sin(k * Math.PI) * 14, f = k < 1 ? 6 : face(u, v, ...me)
    objects.push([v, () => {
      if (k < 1) { put(c, WAVES[Math.floor(t * 9) % 4], u + 4, v + 6) }
      // on the side away from the trainers, who come up from the left and from below
      mon(art, ids, spot?.form || 'squirtle', u + 30, v + (k < 1 ? 4 : -4) - hop * .6, f, 34, t, k < 1 ? 'Walk' : 'Idle', 1.3)
      art.hero(16, u, v - hop, f, k < 1 ? null : hop ? t * 9 : null, .95)
      // Listening: rings of sound at the ear.
      if (k === 1 && s.state === 'idle' && t % 5 < 1.8) for (let i = 0; i < 2; i++) { c.strokeStyle = '#ffffffb0'; c.lineWidth = 1; c.beginPath(); c.arc(u + 8, v - 20, 4 + i * 4 + t % 5 * 2, -.9, .9); c.stroke() }
      if (s.state === 'enter' && s.age > 1.5) l3(art, u - 2, v - 20, x + 2, 56)
      if (s.state === 'won') { const q = clamp(s.age * 2, 0, 1); art.rect(u - 8, v - 14 + q * 4, 16, 7, '#fffdf4'); art.rect(u - 8, v - 11 + q * 4, 16, 1, '#6fc3cf') }
      if (s.state === 'lost') { burst(art, u - 8, v - 26, s.age / 1.6, ['#8fd6dc', '#f4fffa', '#4fb0c6']); badge(art, x, y + 8, s.age, '#4fb0c6', (a, b) => stamp(c, badgePicture('浪花徽章', 18), a, b)) } // i18n: skip
    }])
    return [u, v - 34 - hop]
  },
}
