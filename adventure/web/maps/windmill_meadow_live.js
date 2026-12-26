// Windmill Meadow: what moves. LIVE is drawn on the props; scene() draws everything between them:
// grain, straw boats on the ditch, kites, and the wind itself.
import { Pix, K, clamp, CREAM, RED, BLUE, GOLD } from './pix.js'
import { greenman, sheaf } from './windmill_meadow_props.js'
import { rope } from './windmill_meadow_mill.js'
import { TIED, TOSS, hands as HANDS, pulling, wheel, worker } from './windmill_meadow_hands.js'
import { grain } from './windmill_meadow_grain.js'
import { T, TAU, at, inside, jitter, nearest, sprite, stamped, step, wind } from './windmill_meadow_art.js'

const COLORS = [RED, BLUE, GOLD, '#4faf8f']
const tone = (hex, v) => `rgb(${K(hex)[v].map(Math.round).join()})`
const pop = ago => ago < .35 ? 1 + Math.sin(ago / .35 * Math.PI) * .25 : 1
const drawn = kind => ({ n: kind?.n || 0, ago: kind?.ago ?? 99 })

function lantern({ art, t, dark, wet = 0 }, u, v, length = 7, alone = false) {
  const a = Math.sin(t * 1.8 + u) * (.1 + wind(u, v, t, wet) * .3), x = u + Math.sin(a) * length, y = v + Math.cos(a) * length
  art.line(u, v, x, y, '#4a3028', 1)
  art.rect(x - 4, y, 8, 2, '#4a3a3a'); art.rect(x - 3, y + 2, 6, 7, dark > .1 ? '#ffd873' : '#cfe3e0'); art.rect(x - 1, y + 2, 1, 7, '#4a3a3a'); art.rect(x - 4, y + 9, 8, 2, '#4a3a3a')
  // The lamps of the map (`lamps` of the map file) give the light; one that is not among them glows itself.
  if (alone && dark > .1) art.glow(x, y + 5, 17 + Math.sin(t * 4 + u), '#ffcf7a77')
}
// A big pinwheel with six frames to a sixth of a turn.
const pinwheel = (color, f) => () => {
  const p = new Pix(30, 50, 15, 45)
  p.post(-1, -28, 2, 29, CREAM, 0)
  for (let n = 0; n < 4; n++) { const a = f / 6 * TAU / 4 + n * TAU / 4, q = (r, o) => [Math.cos(a + o) * r, -30 + Math.sin(a + o) * r]; p.poly([[0, -30], q(12, 0), q(9, .8)], n % 2 ? CREAM : color, n < 2 ? 4 : 3) }
  p.ball(0, -30, 1.6, 1.6, GOLD)
  return p.edge().shadow(1, 0, 5, 2)
}

const smallest = () => {
  const p = new Pix(26, 24, 13, 20), SKIN = '#e58a2e'
  for (const [d, w] of [[-4, 4], [4, 4], [0, 4.4]]) p.ball(d, -5, w, 5.4, SKIN)
  p.line(-2, -9, -2, -1, SKIN, 1); p.line(3, -9, 3, -1, SKIN, 1); p.fill(-1, -13, 2, 4, '#4f8f45', 2)
  // The blue rosette with its two ends.
  p.fill(-5, -4, 2, 5, BLUE, 2); p.fill(-2, -4, 2, 5, BLUE, 3); p.ball(-3, -5, 3, 3, BLUE); p.fill(-4, -6, 2, 2, CREAM, 5)
  return p.edge()
}

// What the scarecrow is given, each with its place in the middle: hat, scarf, poppy, pinwheel.
const GIFTS = [null,
  ({ art }, u, y) => { art.oval(u, y + 5, 15, 4, '#b98a3a'); art.oval(u, y + 4, 14, 3, '#eec75f'); art.oval(u, y, 8, 6, '#e0b74e'); art.rect(u - 8, y + 1, 16, 3, '#c8453c') },
  ({ art, t }, u, y, blow) => { art.rect(u - 9, y, 18, 5, '#4faf8f'); art.rect(u - 9, y, 18, 1, '#9fe0c8'); for (let i = 0; i < 6; i++) art.rect(u + 6 + i * 4, y + 3 - blow * i * 1.4 + Math.sin(t * 6 - i) * blow * 2, 5, 5, i % 2 ? '#4faf8f' : '#f6efd9') },
  ({ art }, u, y) => { for (let i = 0; i < 6; i++) art.rect(u - 8 + Math.cos(i) * 3, y + Math.sin(i) * 3, 3, 3, '#e2452f'); art.rect(u - 7, y + 1, 2, 2, '#3a2438') },
  ({ c, t, u: at }, u, v) => { const f = pinFrame(t, at, 5); stamped(c, sprite('pin1' + f, t, pinwheel(COLORS[1], f)), u, v) },
]
// A gift comes from whoever gives it.
const gift = who => [who.x + (who.face < 4 ? -1 : 1) * 10, who.y - 14]
export const hands = HANDS
export const LIVE = {
  postlamp(E, u, v) { lantern(E, u + 14, v - 42) },
  // The smallest pumpkin hops on its stand when somebody cheers for it. By night it has a handkerchief over
  // it, in the rain a big leaf.
  champion({ art, c, t, dark, wet = 0, row }, u, v) {
    const ago = row('mead_champion')?.ago ?? 99, hop = ago < 1.4 ? Math.abs(Math.sin(ago * 6.8)) * 6 * (1 - ago / 1.4) : 0, tilt = ago < 1.4 ? Math.round(Math.sin(ago * 13.6) * 2 * (1 - ago / 1.4)) : 0, y = v - 11 - hop
    stamped(c, sprite('champion', t, smallest), u + tilt, y)
    if (wet > .1) { art.oval(u + tilt, y - 12, 12, 4, '#3f7d3c'); art.oval(u + tilt - 1, y - 13, 10, 3, '#6fae55'); art.line(u + tilt - 9, y - 12, u + tilt + 9, y - 13, '#a5d17f', 1) } else if (dark > .3) {
      art.oval(u + tilt, y - 9, 8, 4, '#f3e6d2'); art.rect(u + tilt - 8, y - 9, 16, 4, '#f3e6d2'); for (let k = 0; k < 4; k++) art.rect(u + tilt - 7 + k * 4, y - 9 + k % 2 * 2, 2, 2, '#d8586b')
    }
  },
  // The lamp somebody leaves on the cloth for the night.
  picnic({ art, dark }, u, v) {
    if (dark <= .1) return
    const x = u - 13, y = v - 18
    art.oval(x, y, 7, 2, '#2a203055'); art.rect(x - 2, y - 14, 5, 1, '#3a2f3c'); art.rect(x - 3, y - 13, 1, 3, '#3a2f3c'); art.rect(x + 3, y - 13, 1, 3, '#3a2f3c')
    art.rect(x - 4, y - 10, 9, 2, '#4a3a3a'); art.rect(x - 3, y - 8, 7, 7, '#ffd873'); art.rect(x - 1, y - 6, 3, 4, '#fff6cf'); art.rect(x - 4, y - 1, 9, 2, '#4a3a3a')
  },
  millrope({ art, t, row }, u, v) {
    const pull = pulling(row('mead_rope')?.ago ?? 99), sway = Math.sin(t * 1.6) * (pull ? 0 : 1.5)
    art.line(u + 10, v - 53, u - 40, v - 66, '#cdb27c', 1); art.line(u + 10, v - 52, u + 10 + sway, v - 14 + pull, '#8a6a3c', 3); art.line(u + 10, v - 52, u + 10 + sway, v - 14 + pull, '#dcc48c', 1.5)
    // A red tassel at the end, below the hands.
    const x = u + 7 + sway, y = v - 14 + pull; art.rect(x, y, 7, 9, tone(RED, 1)); art.rect(x + 1, y, 5, 8, tone(RED, 3)); art.rect(x + 1, y, 5, 2, tone(GOLD, 4)); art.rect(x + 2, y + 3, 1, 5, tone(RED, 5)); art.rect(x + 4, y + 3, 1, 4, tone(RED, 2))
  },
  // The wheel turns, the gate rises, and the river falls into the ditch.
  sluice({ art, t, row }, u, v) {
    const ago = row('mead_sluice')?.ago ?? 99, open = clamp(ago * 1.6, 0, 1) * clamp((9 - ago) * .8, 0, 1), y = v - 21 - open * 15, a = wheel(ago) - (1 - clamp((9 - ago) * .8, 0, 1)) * 9
    for (let i = 0; i < 4; i++) { const k = (t * .6 + i / 4) % 1; art.rect(u - 8 + i * 5, v + 1 + k * 14, 3, 1, '#d8f4fb77') }  // a little always leaks through
    if (open > .1) {
      art.rect(u - 10, v - 16 * open, 21, 16 * open + 4, '#8fd6ea')
      for (let i = 0; i < 16; i++) { const k = (t * 2.4 + i / 16) % 1; art.rect(u - 10 + (i * 7) % 20, v - 14 * open + k * (14 * open + 8), 2, 5, i % 2 ? '#ffffffcc' : '#c8eef8cc') }
      for (let i = 0; i < 14; i++) { const k = (t * 1.6 + i * .37) % 1; art.oval(u - 9 + (i * 5) % 19 + Math.sin(i * 3) * k * 7, v + 5 + k * 13, 2 + k * 3, 1 + k * 1.6, `rgba(255,255,255,${.8 * (1 - k)})`) }
    }
    for (let k = 0; k < 4; k++) { art.rect(u - 10 + k * 5.25, y, 5.25, 21, k % 2 ? '#a5673c' : '#b87a48'); art.rect(u - 10 + k * 5.25, y, 1, 21, '#6a4030') }
    art.rect(u - 10, y + 4, 21, 2, '#6d7480'); art.rect(u - 10, y + 15, 21, 2, '#6d7480'); art.rect(u - 1, v - 54, 3, y - v + 54, '#59606c')
    art.oval(u - 24, v - 21, 9, 9, '#3f444f'); art.oval(u - 24, v - 21, 7, 7, '#a79a88'); for (let n = 0; n < 4; n++) art.line(u - 24, v - 21, u - 24 + Math.cos(a + n * TAU / 4) * 11, v - 21 + Math.sin(a + n * TAU / 4) * 11, '#59606c', 2)
    art.oval(u - 24, v - 21, 2.5, 2.5, '#c9ced6')
  },
  // Ropes one can see, and a board that is worn pale. The angle has to be that of sit() in map_detail.js.
  oak({ art, t, rest, dark }, u, v) {
    for (const [n, [dx, top]] of [[-34, -68], [58, -72]].entries()) {
      const busy = rest.some(r => r && r[2] === 'swing' && Math.abs(r[0] - u - dx) < 30), a = Math.sin(t * 2.1 + n) * (busy ? .34 : .05), L = -22 - top, x = u + dx + Math.sin(a) * L, y = v + top + Math.cos(a) * L
      art.oval(u + dx + Math.sin(a) * L, v + 4, 12, 3, '#1b2a2c55')
      for (const s of [-9, 9]) {
        art.line(u + dx + s, v + top, x + s, y + 1, '#4a3222', 4); art.line(u + dx + s, v + top, x + s, y + 1, dark > .3 ? '#cdb892' : '#e9cf98', 2)
        for (let k = 1; k < 8; k++) art.rect(u + dx + s + (x - u - dx) * k / 8 - 1, v + top + (y - v - top) * k / 8, 2, 1, '#a07c4a')
        art.oval(u + dx + s, v + top, 3, 2.5, '#4a3222')
      }
      art.rect(x - 14, y - 1, 28, 7, '#3f2a20'); art.rect(x - 13, y, 26, 5, '#8a5a38'); art.rect(x - 13, y, 26, 2, '#d9a56c')
    }
  },
  honeycart({ art, t, dark }, u, v) {
    for (let i = 0; i < 4 && dark < .4; i++) { const a = t * (1.1 + i * .2) + i * 2, x = u + 14 + Math.cos(a) * (18 + i * 4), y = v - 34 + Math.sin(a * 1.6) * 10; art.rect(x, y, 3, 2, '#f2c33c'); art.rect(x + 1, y, 1, 2, '#3a2a20') }
  },
  haybarn(E, u, v) { lantern(E, u + 40, v - 57, 4) },
  // Dressed by whoever comes by, one thing after the other; fresh again every morning.
  strawman({ art, c, t, row, dark, wet = 0 }, u, v, o, k) {
    const { n, ago } = drawn(k ? null : row('mead_crow')), blow = wind(u, v, t, wet), has = i => k ? i < 2 : n >= i
    // What it gets now flies over in an arc. (x, y): how far it still is from its place.
    const who = k ? null : worker(row('mead_crow')), fly = clamp((ago - TOSS) / .32, 0, 1), [hx, hy] = who ? gift(who) : [0, 0]
    const gap = (i, x, y) => k || n !== i || ago > 2 ? [0, 0] : who ? [(hx - x) * (1 - fly), (hy - y) * (1 - fly) - Math.sin(fly * Math.PI) * 9] : [0, -Math.max(0, 1 - ago * 3) * 16]
    const put = (i, x, y) => { if (who && n === i && ago < TOSS) return; const [a, b] = gap(i, x, y); GIFTS[i]({ art, c, t, u }, Math.round(x + a), Math.round(y + b), blow) }
    if (k === 2) {
      // The one in the vegetables wears a pot, with a spoon on its handle to frighten the birds. It sways when it is greeted.
      const since = row('mead_green')?.ago ?? 99, a = Math.sin(t * 2) * blow * .8
      c.save(); c.translate(u, v); if (since < 3) c.rotate(Math.sin(since * 9) * .1 * Math.exp(-since * 1.5))
      stamped(c, sprite('greenman', t, greenman), 0, 0)
      art.rect(-10, -63, 20, 9, '#6d7884'); art.rect(-10, -63, 20, 2, '#b5c0c8'); art.rect(-12, -55, 24, 2, '#4f5863'); art.rect(10, -61, 8, 3, '#4f5863')
      art.line(16, -59, 16 + Math.sin(a) * 9, -59 + Math.cos(a) * 9, '#8d99a4', 2); art.oval(16 + Math.sin(a) * 11, -59 + Math.cos(a) * 11, 3, 4, '#b5c0c8')
      c.restore()
      return
    }
    if (has(1)) put(1, u, v - 63)
    if (has(2) && !k || k) put(2, u, v - 44)
    if (has(3)) put(3, u, v - 33)
    if (has(4)) put(4, u + 29, v - 30)
    if (has(5)) { const beat = Math.floor(t * 1.5) % 2; const fall = !k && n === 5 ? Math.max(0, 1 - ago * .9) * 34 : 0; for (const s of [-1, 1]) { const x = u + s * (27 + fall); art.oval(x, v - 47 - fall, 5, 4, s < 0 ? '#8a5a3c' : '#6d8fc0'); art.oval(x + s * 3, v - 51 - beat * (s > 0) - fall, 3, 3, s < 0 ? '#a87850' : '#8fb0dc'); art.rect(x + s * 6, v - 51 - beat * (s > 0) - fall, 2, 1, '#f2b23c') } }
    if (dark > .3 && k) lantern({ art, t, dark, wet }, u - 24, v - 38, 5, true)
  },
  stookmat({ c, t, row, art }, u, v) {
    const { n, ago } = drawn(row('mead_sheaf')), places = [[-13, 0], [13, 1], [0, 4], [-7, -6], [8, -6], [0, -9]]
    const who = worker(row('mead_sheaf')), way = who?.face < 4 ? -1 : 1
    places.slice(0, n).map((q, i) => [...q, i]).sort((a, b) => a[1] - b[1]).forEach(([x, y, i]) => {
      const p = sprite('sheaf' + (x > 0 ? 1 : x < 0 ? -1 : 0), t, () => { const q = new Pix(40, 46, 20, 40); sheaf(q, 0, 0, 1, -Math.sign(x) * .45); return q.edge().shadow(1, 0, 8, 3) })
      if (!p) return
      // In the arms of whoever ties it, loose at first; then it hops over to the others.
      const last = i === n - 1 && who && ago < 1.6, k = last ? clamp((ago - TIED) / .3, 0, 1) : 1, loose = last ? 1 - clamp(ago / TIED, 0, 1) : 0
      const s = i === n - 1 ? pop(last ? k < 1 ? 9 : ago - TIED - .3 : ago) : 1, x0 = last ? who.x + way * 16 : u + x, y0 = last ? who.y + 1 : v + y
      c.save(); c.translate(x0 + (u + x - x0) * k, y0 + (v + y - y0) * k - Math.sin(k * Math.PI) * 12); c.scale((2 - s) * (1 + loose * .3), s); stamped(c, p, 0, 0); c.restore()
    })
    // The last one gets a ribbon that flies in the wind.
    if (n > 5 && !(who && ago < TIED + .3)) for (let i = 0; i < 7; i++) art.rect(u + 2 + i * 4, v - 46 + Math.sin(t * 5 - i * .8) * (1 + i * .5), 4, 4, i % 2 ? '#f6efd9' : '#d2483f')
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
// The kites stand high in the wind. The strings leave the raised hands (`held`) upwards, clear of both faces.
function kites({ art, t, rest, objects, wet = 0, c, keep }) {
  const hands = rest.filter(r => r?.[5] === 'mead_kite')
  hands.forEach((r, n) => {
    const color = r[0] > hands[1 - n]?.[0] || !hands[1 - n] && r[0] > 210 ? 1 : 0, together = hands.length > 1
    const [x, y] = [r[0] + (color ? 11 : -11), r[1] - 5 + Math.round(Math.sin(t * 3))], k = t * .8 + color * Math.PI
    // Two kites circle around each other; one alone draws slow eights. Both stay between the bench
    // and Grandpa Pu, who stands five cells to the right of it, with their tails clear of the faces.
    const mid = r[0] + (color ? 60 : 86), u = mid + (together ? Math.cos(k) : Math.sin(k)) * 24, v = r[1] - 50 + (together ? Math.sin(k) * 13 : Math.sin(k * 2) * 9) + wet * 12
    // Where the two circle, so that no text jumps out of their way every second.
    keep?.([mid - 38, r[1] - 82, mid + 38, r[1] - 18])
    objects.push([1e5, () => {
      c.save(); c.strokeStyle = '#fff8e6cc'; c.lineWidth = 1; c.beginPath(); c.moveTo(x, y); c.quadraticCurveTo(x + (color ? 14 : -2), y - 62, u, v); c.stroke(); c.restore()
      for (let i = 1; i < 9; i++) { const a = u - 4 - i * 2 + Math.sin(t * 5 - i * .7) * 3, b = v + 14 + i * 5; art.rect(a, b, 3, 3, '#fff3d8'); if (i % 2) art.rect(a - 3, b, 9, 3, color ? '#edb83c' : '#4faf8f') }
      kite(art, u, v, color, .5 + Math.sin(k) * .25)
      art.oval(u - 8, r[1] + 46, 8, 2.6, '#1b2a2c22')
    }])
  })
}
// Pinwheels along the road, one for every time somebody planted one. The wind carries a new one to
// its place; then all turn one after the other, and so they do when somebody runs past.
const spins = []
function pins({ c, t, row, look, people, objects, view, art, keep, wet = 0 }) {
  const { n, ago } = drawn(row('mead_pins')), spots = look.decals?.find(d => d[0] === 'pins')?.[5] || [], barrel = look.things?.find(q => q[0] === 'pinrow')
  spots.slice(0, n).forEach(([a, b], i) => {
    const x = a * T + 12, y = b * T + 16
    if (!inside(view, x, y, 80)) return
    const wave = Math.max(0, 1 - Math.abs(ago - 1 - (n - 1 - i) * .16) * .9), close = nearest(people, x, y) < 44 ? 1 : 0
    const spin = spins[i] ??= { a: i }, dt = step(spin, t)
    spin.v = (spin.v ?? 2) + ((2 + wind(x, y, t, wet) * 9 + wave * 26 + close * 26) - (spin.v ?? 2)) * Math.min(1, dt * (close ? 9 : 1.6)); spin.a += spin.v * dt
    const f = Math.floor(spin.a * 1.5) % 6, last = i === n - 1 && barrel, k = last ? clamp((ago - TOSS) / .8, 0, 1) : 1
    if (last && ago < TOSS) return // still in the barrel
    const from = barrel ? at(barrel[1], barrel[2]) : [x, y]
    const u = from[0] + (x - from[0]) * k, w = from[1] - 16 + (y - from[1] + 16) * k, lift = Math.sin(k * Math.PI) * 46
    if (ago < 6) keep?.([x - 14, y - 46, x + 14, y])  // everybody looks at the row now
    objects.push([k < 1 ? 1e5 : y, () => { if (k < 1) art.oval(u, w, 5, 2, '#1b2a2c33'); stamped(c, sprite('pin' + i % 4 + f, t, pinwheel(COLORS[i % 4], f)), u, w - lift) }])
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
// Three Oddish hide between the vegetables; only their leaves are too long. Come close and one
// after the other jumps up and ducks again. At night they dance on the bed.
export const oddishBed = (x, y) => ({ forms: ['oddish'], draw(E) {
  const { t, dark, objects, people, art, o } = E, [u0, v0] = at(x, y)
  if (!inside(E.view, u0, v0, 90)) return
  const close = nearest(people, u0, v0) < 80, night = dark > .4
  if (close && !(t - o.seen < 9)) o.seen = t
  for (let i = 0; i < 3; i++) {
    const u = u0 - 36 + i * 36, v = v0 + (i % 2) * 8, k = clamp((t - (o.seen ?? -99) - i * .7) / 1.6, 0, 1), up = night ? 1 : Math.sin(k * Math.PI), hop = night ? Math.abs(Math.sin(t * 3 + i)) * 6 : up * 9
    objects.push([v + 2, () => {
      if (up > .12) { E.wild('oddish', u, v - hop, night ? Math.floor(t * 2 + i) % 8 : 0, 'Idle', .56, t + i); if (!night) art.oval(u, v + 1, 9, 3, '#7a5230') }
      else { const shy = Math.sin(t * (close ? 20 : 1.5) + i) * .9; for (const [dx, h] of [[-6, 8], [-2, 12], [3, 11], [6, 7]]) { art.line(u, v, u + dx + shy, v - h, '#2f6a3a', 3); art.line(u, v - 1, u + dx * .9 + shy, v - h + 1, '#6fbf6a', 1) } }
    }])
  }
} })
// The bees write a large 8 beside their boxes when somebody listens, one after the other.
function bees({ art, t, row, objects, look, dark, keep, wet = 0 }) {
  const ago = row('mead_bees')?.ago ?? 99, hives = (look.things || []).filter(q => q[0] === 'hive')
  if (ago > 9 || dark > .5 || wet > .3 || hives.length < 2) return
  const [u, v] = at(hives[1][1], hives[1][2]), s = clamp(Math.min(ago * .9, (9 - ago) * .9), 0, 1), gone = 1 - s * s * (3 - 2 * s)
  keep?.([u + 24, v - 104, u + 70, v - 44])
  objects.push([1e5 - 2, () => { for (let i = 0; i < 44; i++) {
    const a = t * .7 + i / 44 * TAU, big = Math.cos(a) > 0 ? 17 : 14, home = hives[i % hives.length], [hu, hv] = at(home[1], home[2])
    const x = u + 46 + Math.sin(a * 2) * big, y = v - 74 - Math.cos(a) * 25 + Math.sin(t * 9 + i) * .7, x1 = x + (hu - x) * gone, y1 = y + (hv - 18 - y) * gone
    art.rect(x1 - 1, y1 - 1, 5, 4, '#3a2a20'); art.rect(x1, y1, 3, 2, '#ffd23c'); art.rect(x1 + 1, y1, 1, 2, '#3a2a20'); art.rect(x1, y1 - 2, 3, 1, '#ffffffcc')
  } }])
}

export function scene(E) {
  rope.pulled(E.row('mead_rope')?.ago ?? 99, E.t)
  grain(E); boats(E); pins(E); kites(E); bees(E); breeze(E)
}
