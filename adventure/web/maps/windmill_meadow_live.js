// Windmill Meadow: what moves. LIVE is drawn on the props; scene() draws everything between them:
// grain, straw boats on the ditch, kites, and the wind itself.
import { Pix, K, clamp, CREAM, RED, BLUE, GOLD } from './pix.js'
import { sheaf } from './windmill_meadow_props.js'
import { rope } from './windmill_meadow_mill.js'
import { grain } from './windmill_meadow_grain.js'
import { T, TAU, at, inside, jitter, nearest, sprite, stamped, step, wind } from './windmill_meadow_art.js'

const COLORS = [RED, BLUE, GOLD, '#4faf8f']
const tone = (hex, v) => `rgb(${K(hex)[v].map(Math.round).join()})`
const pop = ago => ago < .35 ? 1 + Math.sin(ago / .35 * Math.PI) * .25 : 1
const drawn = kind => ({ n: kind?.n || 0, ago: kind?.ago ?? 99 })

function lantern({ art, t, dark, wet = 0 }, u, v, length = 7) {
  const a = Math.sin(t * 1.8 + u) * (.1 + wind(u, v, t, wet) * .3), x = u + Math.sin(a) * length, y = v + Math.cos(a) * length
  art.line(u, v, x, y, '#4a3028', 1)
  art.rect(x - 4, y, 8, 2, '#4a3a3a'); art.rect(x - 3, y + 2, 6, 7, dark > .1 ? '#ffd873' : '#cfe3e0'); art.rect(x - 1, y + 2, 1, 7, '#4a3a3a'); art.rect(x - 4, y + 9, 8, 2, '#4a3a3a')
  if (dark > .1) art.glow(x, y + 5, 17 + Math.sin(t * 4 + u), '#ffcf7a77')
}
// A big pinwheel with six frames to a sixth of a turn.
const pinwheel = (color, f) => () => {
  const p = new Pix(30, 50, 15, 45)
  p.post(-1, -28, 2, 29, CREAM, 0)
  for (let n = 0; n < 4; n++) { const a = f / 6 * TAU / 4 + n * TAU / 4, q = (r, o) => [Math.cos(a + o) * r, -30 + Math.sin(a + o) * r]; p.poly([[0, -30], q(12, 0), q(9, .8)], n % 2 ? CREAM : color, n < 2 ? 4 : 3) }
  p.ball(0, -30, 1.6, 1.6, GOLD)
  return p.edge().shadow(1, 0, 5, 2)
}

export const LIVE = {
  postlamp(E, u, v) { lantern(E, u + 14, v - 42) },
  millrope({ art, t, row }, u, v) {
    const pull = Math.max(0, 1 - Math.abs((row('mead_rope')?.ago ?? 9) - 1) / 1.2) * 9, sway = Math.sin(t * 1.6) * (pull ? 0 : 1.5)
    art.line(u + 10, v - 53, u - 40, v - 66, '#cdb27c', 1); art.line(u + 10, v - 52, u + 10 + sway, v - 22 + pull, '#cdb27c', 1.5)
    art.rect(u + 7 + sway, v - 22 + pull, 7, 9, tone(RED, 3)); art.rect(u + 7 + sway, v - 22 + pull, 7, 2, tone(RED, 5))
  },
  sluice({ art, t, row }, u, v) {
    const ago = row('mead_sluice')?.ago ?? 99, open = clamp(ago * 1.6, 0, 1) * clamp((9 - ago) * .8, 0, 1), y = v - 15 - open * 15
    for (let k = 0; k < 4; k++) { art.rect(u - 1 + k * 6, y, 6, 15, k % 2 ? '#a5673c' : '#b87a48'); art.rect(u + 4 + k * 6, y, 1, 15, '#6a4030') }
    art.rect(u - 1, y + 4, 24, 2, '#6d7480'); art.rect(u + 10, y - 24, 3, 24, '#59606c')
    const a = open * 5; for (let n = 0; n < 4; n++) art.line(u + 11, v - 39, u + 11 + Math.cos(a + n * TAU / 4) * 8, v - 39 + Math.sin(a + n * TAU / 4) * 8, '#59606c', 2)
    if (open > .1) for (let i = 0; i < 9; i++) { const k = (t * 2 + i / 9) % 1; art.rect(u - 4 - k * 18, v - 3 + (i % 5) * 3 - Math.sin(k * 3) * 4, 5, 2, i % 2 ? '#ffffffcc' : '#bfeaf5cc') }
  },
  // Dressed by whoever comes by, one thing after the other; fresh again every morning.
  strawman({ art, c, t, row, dark, wet = 0 }, u, v, o, k) {
    const { n, ago } = drawn(k ? null : row('mead_crow')), blow = wind(u, v, t, wet), has = i => k ? i < 2 : n >= i
    const drop = i => !k && n === i ? Math.max(0, 1 - ago * 3) * 16 : 0
    if (k === 2) {  // the one in the vegetables wears a pot, with a spoon to frighten the birds
      art.rect(u - 10, v - 63, 20, 9, '#6d7884'); art.rect(u - 10, v - 63, 20, 2, '#b5c0c8'); art.rect(u - 12, v - 55, 24, 2, '#4f5863'); art.rect(u + 10, v - 61, 8, 3, '#4f5863')
      const a = Math.sin(t * 2) * blow * .8; art.line(u + 28, v - 38, u + 28 + Math.sin(a) * 14, v - 38 + Math.cos(a) * 14, '#8d99a4', 2); art.oval(u + 28 + Math.sin(a) * 16, v - 38 + Math.cos(a) * 16, 3, 4, '#b5c0c8')
      return
    }
    if (has(1)) { const y = v - 63 - drop(1); art.oval(u, y + 5, 15, 4, '#b98a3a'); art.oval(u, y + 4, 14, 3, '#eec75f'); art.oval(u, y, 8, 6, '#e0b74e'); art.rect(u - 8, y + 1, 16, 3, '#c8453c') }
    if (has(2) && !k || k) { const y = v - 44 - drop(2); art.rect(u - 9, y, 18, 5, '#4faf8f'); art.rect(u - 9, y, 18, 1, '#9fe0c8'); for (let i = 0; i < 6; i++) art.rect(u + 6 + i * 4, y + 3 - blow * i * 1.4 + Math.sin(t * 6 - i) * blow * 2, 5, 5, i % 2 ? '#4faf8f' : '#f6efd9') }
    if (has(3)) { const y = v - 33 - drop(3); for (let i = 0; i < 6; i++) art.rect(u - 8 + Math.cos(i) * 3, y + Math.sin(i) * 3, 3, 3, '#e2452f'); art.rect(u - 7, y + 1, 2, 2, '#3a2438') }
    if (has(4)) stamped(c, sprite('pin1' + pinFrame(t, u, 5), t, pinwheel(COLORS[1], pinFrame(t, u, 5))), u + 29, v - 30 - drop(4))
    if (has(5)) { const beat = Math.floor(t * 1.5) % 2; for (const s of [-1, 1]) { const x = u + s * 27; art.oval(x, v - 47 - drop(5), 5, 4, s < 0 ? '#8a5a3c' : '#6d8fc0'); art.oval(x + s * 3, v - 51 - beat * (s > 0) - drop(5), 3, 3, s < 0 ? '#a87850' : '#8fb0dc'); art.rect(x + s * 6, v - 51 - beat * (s > 0) - drop(5), 2, 1, '#f2b23c') } }
    if (dark > .3 && k) lantern({ art, t, dark, wet }, u - 24, v - 38, 5)
  },
  stook({ c, t, row, art }, u, v) {
    const { n, ago } = drawn(row('mead_sheaf')), places = [[-13, 0], [13, 1], [0, 4], [-7, -6], [8, -6], [0, -9]]
    places.slice(0, n).map((q, i) => [...q, i]).sort((a, b) => a[1] - b[1]).forEach(([x, y, i]) => {
      const p = sprite('sheaf' + (x > 0 ? 1 : x < 0 ? -1 : 0), t, () => { const q = new Pix(40, 46, 20, 40); sheaf(q, 0, 0, 1, -Math.sign(x) * .45); return q.edge().shadow(1, 0, 8, 3) })
      if (!p) return
      const s = i === n - 1 ? pop(ago) : 1
      c.save(); c.translate(u + x, v + y); c.scale(2 - s, s); stamped(c, p, 0, 0); c.restore()
    })
    // The last one gets a ribbon that flies in the wind.
    if (n > 5) for (let i = 0; i < 7; i++) art.rect(u + 2 + i * 4, v - 46 + Math.sin(t * 5 - i * .8) * (1 + i * .5), 4, 4, i % 2 ? '#f6efd9' : '#d2483f')
  },
  pinrow({ c, t, row, people }, u, v, o) {
    const { n, ago } = drawn(row('mead_pins'))
    for (let i = 0; i < n; i++) {
      const x = u - 2 + (i % 2) * 15, y = v - 26 - i * 17
      // A new one sets off all the others, one after the other.
      const wave = Math.max(0, 1 - Math.abs(ago - (n - 1 - i) * .16 - .3) * .9), close = nearest(people, x, y) < 40 ? 1 : 0
      const spin = o['s' + i] ??= { a: i }, dt = step(spin, t)
      spin.v = (spin.v ?? 2) + ((2 + wind(x, y, t) * 9 + wave * 26 + close * 14) - (spin.v ?? 2)) * Math.min(1, dt * 5); spin.a += spin.v * dt
      const f = Math.floor(spin.a * 1.5) % 6, up = i === n - 1 ? Math.max(0, 1 - ago * 4) * 10 : 0
      stamped(c, sprite('pin' + i % 4 + f, t, pinwheel(COLORS[i % 4], f)), x, y - up)
    }
  },
  kitebench({ art, rest }, u, v) {
    const flying = rest.filter(r => r?.[5] === 'mead_kite').length
    for (let n = flying; n < 2; n++) kite(art, u - 15 + n * 56, v - 12, n, n ? -.3 : .3, .8)
  },
  sheaves({ art, t, wet = 0 }, u, v) { const b = wind(u, v, t, wet); for (let i = 0; i < 3; i++) if (b > .3 + i * .15) { const k = (t * .7 + i * .37) % 1; art.rect(u + k * 38, v - 28 + Math.sin(k * 6 + i) * 6 + k * 14, 3, 1, i % 2 ? '#f0d27a' : '#d6ad4a') } },
}
const pinFrame = (t, u, v) => Math.floor((t * (2 + v) + u) * 1.2) % 6

function kite(art, x, y, n, tilt, s = 1) {
  const q = (a, b) => [x + (a * Math.cos(tilt) - b * Math.sin(tilt)) * s, y + (a * Math.sin(tilt) + b * Math.cos(tilt)) * s]
  const [light, deep] = n ? ['#6fc3e8', '#3f86bd'] : ['#f58a6a', '#d2483f']
  // Rows of the diamond, light on the left.
  for (let j = -15; j <= 18; j++) { const w = j < -3 ? (j + 15) * .92 : (18 - j) * .53; const a = q(-w, j), m = q(0, j), b = q(w, j); art.line(...a, ...m, light, 1.6); art.line(...m, ...b, deep, 1.6) }
  art.line(...q(0, -15), ...q(0, 18), '#fff3d8', 1); art.line(...q(-11, -3), ...q(11, -3), '#fff3d8', 1)
}
function kites({ art, t, rest, objects, wet = 0, c }) {
  const hands = rest.filter(r => r?.[5] === 'mead_kite')
  hands.forEach((r, n) => {
    const color = r[0] > hands[1 - n]?.[0] || !hands[1 - n] && r[0] > 210 ? 1 : 0, together = hands.length > 1
    const [x, y] = [r[0] + 7, r[1] - 12], k = t * .8 + color * Math.PI
    // Two kites circle around each other; one alone draws slow eights.
    const u = x + 112 + (together ? Math.cos(k) * 36 : Math.sin(k) * 42), v = Math.max(26, y - 62 + (together ? Math.sin(k) * 20 : Math.sin(k * 2) * 13) + wet * 10)
    objects.push([1e5, () => {
      c.save(); c.strokeStyle = '#fff8e6cc'; c.lineWidth = 1; c.beginPath(); c.moveTo(x, y); c.quadraticCurveTo(x + 66, y - 10, u, v); c.stroke(); c.restore()
      for (let i = 1; i < 9; i++) { const a = u - 4 - i * 4 + Math.sin(t * 5 - i * .7) * 3, b = v + 14 + i * 5; art.rect(a, b, 3, 3, '#fff3d8'); if (i % 2) art.rect(a - 3, b, 9, 3, color ? '#edb83c' : '#4faf8f') }
      kite(art, u, v, color, .5 + Math.sin(k) * .25)
      art.oval(u - 30, y + 60, 9, 3, '#1b2a2c22')
    }])
  })
}

// Straw boats: each opening of the sluice sends one down the ditch, around the corner and into the
// pond. The path comes from the map.
const PACE = 78
function boats({ art, t, look, row, objects, view, people, o }) {
  const path = look.decals?.find(d => d[0] === 'flow')?.[5]
  if (!path) return
  const list = o.boats ??= [], ago = row('mead_sluice')?.ago
  if (ago !== undefined && ago < 39 && !list.some(b => Math.abs(b.at - (t - ago)) < 1.2)) list.push({ at: t - ago, n: o.launched = (o.launched || 0) + 1 })
  while (list.length && t - list[0].at > 60) list.shift()
  // Small ripples show which way the water runs.
  path.forEach(([x, y], n) => {
    if (n + 1 >= path.length) return
    const [x1, y1] = path[n + 1], len = Math.hypot(x1 - x, y1 - y), m = Math.ceil(len / 2)
    for (let i = 0; i < m; i++) { const k = (i + (t * .8) % 1) / m, u = (x + (x1 - x) * k) * T + 12, v = (y + (y1 - y) * k) * T + 12; if (inside(view, u, v, 10)) objects.push([-2.7, () => art.rect(u + jitter(n * 9 + i) * 8 - 4, v + jitter(n * 9 + i, 2) * 6 - 3, x1 === x ? 1 : 6, x1 === x ? 6 : 1, '#d8f4fb88')]) }
  })
  for (const b of list) {
    let left = (t - b.at - .7) * PACE
    if (left < 0) continue
    let spot = null
    for (let n = 0; n + 1 < path.length && !spot; n++) { const [x, y] = path[n], [x1, y1] = path[n + 1], len = Math.hypot(x1 - x, y1 - y) * T; if (left < len) spot = [(x + (x1 - x) * left / len) * T + 12, (y + (y1 - y) * left / len) * T + 12, x1 === x]; left -= len }
    const [x, y] = path.at(-1), [u, v, down] = spot || [x * T + 12 + Math.sin(t * .6 + b.n) * 14, y * T + 12 + Math.cos(t * .5 + b.n) * 7, false]
    if (!inside(view, u, v, 30)) continue
    const bob = Math.sin(t * 4 + b.n) * 1, chased = nearest(people, u, v) < 70
    objects.push([-2.6, () => {
      art.oval(u, v + 4, 11, 4, '#ffffff66'); art.oval(u, v + 2 + bob, down ? 6 : 10, down ? 8 : 4, '#a8783c'); art.oval(u, v + 1 + bob, down ? 4 : 8, down ? 6 : 3, '#eec75f')
      art.rect(u, v - 14 + bob, 1, 14, '#7d5238'); const sail = tone(COLORS[b.n % 4], 3); for (let j = 0; j < 9; j++) art.rect(u - 1 - j * .9, v - 13 + j + bob, 1 + j * .9, 1, sail)
      if (chased) for (let i = 0; i < 3; i++) art.rect(u - 8 + i * 7, v + 5 + Math.sin(t * 9 + i) * 2, 2, 2, '#ffffff')
    }])
  }
}

// The wind itself: thin curls and loose chaff that run east over the whole map.
function breeze({ art, t, view, objects, c, wet = 0 }) {
  if (wet > .5) return
  objects.push([1e5 - 1, () => {
    c.save(); c.lineWidth = 1.5; c.lineCap = 'round'
    for (let n = 0; n < 9; n++) {
      const life = 3.4, k0 = t / life + n * .37, k = k0 % 1, seed = Math.floor(k0) * 13 + n
      const u = Math.floor(view.x / 700) * 700 + jitter(seed) * 1400 + k * 170, v = Math.floor(view.y / 420) * 420 + jitter(seed, 1) * 840
      if (!inside(view, u, v, 80) || wind(u, v, t) < .12) continue
      c.strokeStyle = `rgba(255,255,244,${.42 * Math.sin(k * Math.PI)})`; c.beginPath(); c.moveTo(u - 54, v); c.quadraticCurveTo(u - 20, v - 7, u + 10, v)
      if (jitter(seed, 2) < .55) c.arc(u + 12, v - 6, 6, Math.PI / 2, -Math.PI, true)
      c.stroke()
    }
    c.restore()
    for (let n = 0; n < 16; n++) { const w = 760, u = view.x + ((jitter(n) * w + t * (34 + jitter(n, 1) * 30) - view.x) % w + w) % w, v = view.y + ((jitter(n, 2) * 460 + Math.sin(t * .8 + n) * 16 - view.y) % 460 + 460) % 460; if (inside(view, u, v, 0)) art.rect(u, v, 2 + n % 2, 1, n % 3 ? '#fbeeb8cc' : '#ffffffcc') }
  }])
}
// The bees fly a figure of eight over their boxes when somebody listens.
function bees({ art, t, row, objects, look, dark, wet = 0 }) {
  const ago = row('mead_bees')?.ago ?? 99, hives = (look.things || []).filter(q => q[0] === 'hive')
  if (ago > 7 || dark > .5 || wet > .3 || hives.length < 2) return
  const [u, v] = at(hives[1][1], hives[1][2])
  objects.push([v + 1, () => { for (let i = 0; i < 16; i++) { const a = t * 2.2 + i * .22, s = Math.min(1, ago, 7 - ago); art.rect(u + Math.sin(a) * 48 * s, v - 44 + Math.sin(a * 2) * 15 * s, 3, 2, '#f2c33c'); art.rect(u + Math.sin(a) * 48 * s + 1, v - 44 + Math.sin(a * 2) * 15 * s, 1, 2, '#3a2a20') } }])
}

export function scene(E) {
  rope.ago = E.row('mead_rope')?.ago ?? 99
  grain(E); boats(E); kites(E); bees(E); breeze(E)
}
