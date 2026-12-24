// What moves on the ranch. Nearly everything is driven by the gusts of ranch_wind.js.
import { gust } from './ranch_wind.js'
import { river, WINDOWS, footAt, wallAt } from './ranch_ground.js'
import { h2 } from './ranch_houses.js'
import flock, { lambs, milk, TEAT } from './ranch_flock.js'

const T = 24, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const alpha = k => Math.round(clamp(k) * 255).toString(16).padStart(2, '0')
const step = (o, t) => { const d = o.at === undefined ? 0 : clamp(t - o.at, 0, .1); o.at = t; return d }
const note = (art, x, y, hue) => { art.oval(x, y, 2.4, 1.9, hue); art.rect(x + 1.5, y - 9, 1, 9, hue); art.rect(x + 2, y - 9, 4, 2, hue) }
const lampAt = (E, x, y, r = 16) => { if (E.dark > .1) { E.art.rect(x - 2, y - 3, 5, 6, '#ffe6a0'); E.art.glow(x, y, r + Math.sin(E.t * 5 + x) * 1.2, '#ffcf7a77') } }
const tuft = (art, x, y, r = 5) => { art.oval(x, y, r + 1, r * .85 + 1, '#6b5a6455'); art.oval(x, y + 1, r, r * .8, '#ddd2c4'); art.oval(x - 1, y - 1, r * .85, r * .62, '#fffaf0') }

// Seconds since a thing was used. The server counts in steps; in between the time runs on here.
const starts = new Map()
function since(row, t, id) {
  const ago = row(id)?.ago
  if (ago === undefined) return 99
  if (!(Math.abs(t - (starts.get(id) ?? -99) - ago) < .4)) starts.set(id, t - ago)
  return Math.max(0, t - starts.get(id))
}
// Movements that a thing shares with the hands on it (see `hands` below).
const dash = s => s < 1.4 ? Math.abs(Math.sin(s * 6.7)) * 5 : 1
const HANG = .75
const bucket = (s, t, u) => { const a = s < 1.5 ? Math.sin(s * 24) * .42 * Math.min(1, (1.5 - s) * 3) : Math.sin(t * 1.6) * .06 + gust(u, t) * .2; return [Math.sin(a) * 12, Math.cos(a) * 12] }
const HUNG = i => .1 + i * .105
// The tuft that somebody on this side has just hung up.
const hung = (side, row) => TUFTS(Math.max(0, (row.n || 1) - ((row.by || []).length > 1 && !side ? 2 : 1)))
const TUFTS = i => [17 * T + 15 + (4 * T - 6) * HUNG(i), V(27) - 36 + Math.sin(HUNG(i) * Math.PI) * 6]
const BUNCH = [['#7f9f4a', '#dff0c8'], ['#7f8fa0', '#a98ae0'], ['#8f9a3a', '#ffc94a']]
const bunchAt = (art, x, y, n) => { const [leaf, bloom] = BUNCH[n % 3]; art.rect(x - 1, y, 2, 4, '#a98a5a'); for (const [a, b] of [[-3, -3], [0, -5], [3, -3], [-2, -6], [2, -7]]) { art.oval(x + a, y + b, 2.4, 2.4, leaf); art.rect(x + a - 1, y + b - 2, 2, 2, bloom) } }

export const live = {
  // The birds on their poles beat their wings with the wind.
  windbird({ art, t }, u, v, o, k) {
    const dt = step(o, t); o.a = (o.a || k) + dt * (2 + gust(u, t) * 17)
    for (const s of [0, Math.PI]) { const y = Math.cos(o.a + s), l = 11 * y; art.line(u + 1, v - 44, u + 1 + Math.sin(o.a + s) * 4, v - 44 - l, '#fff1d0', 4); art.line(u + 1, v - 44, u + 1 + Math.sin(o.a + s) * 4, v - 44 - l, '#d8bd92', 1) }
    art.rect(u, v - 45, 3, 3, '#5b4038')
  },
  chimepost({ art, t }, u, v, o, k) {
    const blow = gust(u, t)
    for (let i = 0; i < 3; i++) { const a = Math.sin(t * (2 + blow * 6) + i * 1.4 + k) * (.1 + blow * .55), x = u + 6 + i * 6, y = v - 49, l = 11 + (i * 5 + k * 3) % 8, p = x + Math.sin(a) * l, q = y + Math.cos(a) * l; art.line(x, y, p, q, '#f4ead2', 1); art.rect(p - 2, q, 4, 9, ['#c9ced6', '#e0a83a', '#8fc4cf'][(i + k) % 3]); art.rect(p - 2, q, 1, 9, '#ffffff') }
    if (blow > .5) { const s = (t * .8) % 1; note(art, u + 20 + s * 24, v - 48 - Math.sin(s * 4) * 6 - s * 10, '#fffbe6' + alpha(1 - s)) }
  },
  // Seven strings. They hum with every gust, and when somebody plucks them.
  windharp({ art, t, row }, u, v) {
    const last = since(row, t, 'ranch_harp'), n = row('ranch_harp')?.n || 0, two = row('ranch_harp')?.two, blow = gust(u, t)
    for (let i = 0; i < 7; i++) {
      const x = u - 5 + i * 6, top = v - 52 - (i < 4 ? i * 2.4 : (7 - i) * 3.2 - 1), hit = last < 2.4 ? Math.max(0, 1 - Math.abs(last * 5 - i)) + (1 - last / 2.4) * .5 : 0, a = (blow * 1.2 + hit * 2.6) * Math.sin(t * 34 + i)
      art.line(x, top, x + a, (top + v - 8) / 2, '#fff4d2', 1); art.line(x + a, (top + v - 8) / 2, x, v - 8, '#fff4d2', 1)
    }
    const hues = ['#ffe27a', '#ffb0a0', '#a8e6d8']
    if (last < 2.6) for (let i = 0; i < (two ? 8 : 4); i++) { const s = clamp(last - i * .16, 0, 2.2) / 2.2; if (s > 0 && s < 1) note(art, u + 2 + i % 4 * 9 + s * 56, v - 44 - s * 28 - Math.sin(s * 6 + i + n) * 7 - (i > 3 ? 14 : 0), hues[(i + n) % 3] + alpha(1.3 - s * 1.3)) }
    else if (blow > .6) { const s = (t * .7) % 1; note(art, u + 14 + s * 34, v - 46 - s * 14, '#fffbe6' + alpha(1 - s)) }
  },
  // The washing line: one old blanket, and as many tufts as were hung up today. Rain: taken in.
  woolline({ art, t, row, wet }, u, v) {
    const n = row('ranch_line')?.n || 0, fresh = since(row, t, 'ranch_line'), x0 = u + 3, x1 = u + 4 * T - 3, y = v - 36
    const sag = k => Math.sin(k * Math.PI) * 6, at = k => [x0 + (x1 - x0) * k, y + sag(k)]
    for (let i = 0; i < 12; i++) { const [a, b] = at(i / 12), [p, q] = at((i + 1) / 12); art.line(a, b, p, q, '#f1e4c4', 1) }
    if (!((wet || 0) > .3)) for (let i = 0; i < 22; i++) { const [x, b] = at(.67 + i * .0105), blow = gust(x, t), dx = Math.sin(t * 5 - i * .35) * blow * 3 + blow * 7, len = 21 - blow * 4 + Math.sin(t * 4 - i * .5) * blow * 2; art.line(x, b, x + dx * .5, b + len / 2, i % 6 < 3 ? '#c9574a' : '#f6e4c4', 1.6); art.line(x + dx * .5, b + len / 2, x + dx, b + len, i % 6 < 3 ? '#b14a40' : '#e6d0ac', 1.6) }
    // What is still in somebody's hands does not hang yet.
    for (let i = 0; i < n - (fresh < HANG ? row('ranch_line')?.two ? 2 : 1 : 0); i++) { const [x, b] = at(HUNG(i)), blow = gust(x, t), a = Math.sin(t * (2 + blow * 5) + i) * .15 + blow * .8, pop = i === n - 1 ? 1 + Math.max(0, .5 - fresh) : 1, p = x + Math.sin(a) * 11, q = b + Math.cos(a) * 11; art.line(x, b - 2, p, q - 4, '#c9b38a', 1); art.rect(x - 1, b - 2, 2, 4, '#a4623f'); tuft(art, p, q, 6 * pop); if (fresh < 3 && i === n - 1 && !(t * 3 % 2 < 1)) art.rect(p, q + 6 + (t * 20) % 14, 1, 3, '#8fd0f0') }
  },
  linepost() {},
  valleylights({ art, dark }, u, v) { if (dark > .25) for (const [x, y] of lamps.valleylights) { art.rect(u + x - 1, v + y - 1, 3, 3, '#fff0b0') } },
  loneoak(E, u, v) {
    const { art, t } = E, blow = gust(u, t)
    // Ribbons: one for every sheep that came back late.
    ;[[38, -58, '#e4574a'], [58, -66, '#f2bf45'], [-4, -64, '#5aa0c8']].forEach(([x, y, hue], n) => { let a = u + x, b = v + y; for (let i = 0; i < 6; i++) { const k = .2 + blow * 1.1 + Math.sin(t * 3 - i * .7 + n) * .25, p = a + Math.sin(k) * 4, q = b + Math.cos(k) * 4; art.line(a, b, p, q, hue, 2.4); a = p; b = q } })
    for (let i = 0; i < 7; i++) { const k = (t * .22 + i / 7) % 1, x = u - 20 + i * 18 + k * k * 130, y = v - 86 + k * 82 + Math.sin(t * 3 + i) * 4; if (gust(x, t) > .12 || i < 2) art.rect(x, y, 3, 2, ['#8dc05a', '#c9b04c', '#6b9f45'][i % 3] + alpha(1.4 - k * 1.4)) }
  },
  // A pony looks over the half door, and dozes there at night.
  stable(E, u, v) {
    const { art, c, t, people, dark } = E, d = people.reduce((m, p) => Math.min(m, Math.hypot(p[0] - u - 13, p[1] - v)), 999), nod = d < 70 && dark < .6 ? Math.sin(t * 5) * 2 : Math.sin(t * 1.1) * .8
    c.save(); c.beginPath(); c.rect(u - 6, v - 49, 38, 25); c.clip(); E.wild('ponyta', u + 14, v - 10 + nod + (dark > .6 ? 4 : 0), d < 70 ? 0 : 7, 'Idle', .9, t); c.restore()
    if (d < 60 && dark < .6) for (let i = 0; i < 2; i++) { const k = (t * .7 + i / 2) % 1; art.oval(u + 14 + (i ? 5 : -5) * (1 + k), v - 24 + k * 5, 1.5 + k * 2, 1 + k, '#ffffff' + alpha(.5 - k * .5)) }
    lampAt(E, u + 83, v - 50, 18)
  },
  haycart({ art, t }, u, v) { const blow = gust(u, t); if (blow > .2) for (let i = 0; i < 6; i++) { const k = (t * .8 + i / 6) % 1; art.line(u + 30 + k * 90, v - 44 + k * 26 - Math.sin(k * 5 + i) * 9, u + 34 + k * 90, v - 45 + k * 26 - Math.sin(k * 5 + i) * 9, '#e9c765' + alpha(blow * (1.3 - k)), 1) } },
  feedpost({ art, t, row }, u, v) {
    const last = since(row, t, 'ranch_bucket'), [dx, dy] = bucket(last, t, u), x = u - 13, y = v - 27, p = x + dx, q = y + dy
    art.line(x, y, p, q, '#d8c49a', 1); art.rect(p - 6, q, 12, 10, '#4b4552'); art.rect(p - 5, q, 10, 9, '#aeb6c0'); art.rect(p - 5, q, 3, 9, '#dde3ea'); art.rect(p - 5, q + 1, 10, 2, '#d8b25e')
    if (last < 1.6) for (let i = 0; i < 9; i++) { const k = clamp(last * 1.3 - i * .06); if (k > 0 && k < 1) art.rect(p + (h2(i, 1) - .5) * 60 * k, q + k * 26 - Math.sin(k * Math.PI) * 15, 2, 2, '#e0b04a') }
  },
  churn({ art, t, row }, u, v) {
    const last = since(row, t, 'ranch_churn'), n = row('ranch_churn')?.n || 0, y = dash(last)
    art.line(u, v - 15, u, v - 22 - y, '#5b4038', 4); art.line(u, v - 15, u, v - 22 - y, '#c79a66', 2); art.rect(u - 7, v - 25 - y, 14, 4, '#5b4038'); art.rect(u - 6, v - 24 - y, 12, 2, '#b98a58')
    if (last < 1.4) for (let i = 0; i < 6; i++) { const k = (last * 1.4 + i * .17) % 1; art.rect(u + (h2(i, 4) - .5) * 26 * k, v - 16 - Math.sin(k * Math.PI) * 9, 2, 2, '#fffdf2') }
    if (n >= 5) { art.oval(u + 1, v + 9, 8, 3.4, '#6b5a64'); art.oval(u + 1, v + 8, 7, 2.8, '#f3ece0'); art.oval(u + 1, v + 5, 5, 3.4, '#e6b93f'); art.oval(u, v + 4, 4, 2, '#ffe88a') }
  },
  cellar({ art, t, row, dark }, u, v) {
    const last = since(row, t, 'ranch_cheese'), n = (row('ranch_cheese')?.n || 0) % 4
    if (last < .9) for (let i = 0; i < (n === 1 ? 2 : 1); i++) { const k = clamp((last - i * .22) * 2.4); if (k > 0 && k < 1) for (let a = 0; a < 5; a++) { const b = -2.6 + a * .52, r = 7 + k * 9; art.line(u + 12 + Math.cos(b) * r, v - 16 + Math.sin(b) * r, u + 12 + Math.cos(b) * (r + 4), v - 16 + Math.sin(b) * (r + 4), '#fff4c8' + alpha(1 - k), 2) } }
    // The door shakes in its frame and dust runs out of the cracks.
    if (last < .9) { const j = Math.sin(last * 60) * (1 - last) * 1.6; for (const y of [-22, -8]) art.rect(u + j, v + y, 22, 2, '#5a606c'); art.oval(u + 20 + j, v - 14 + Math.abs(j), 2.4, 2.4, '#dfe6ee'); for (let i = 0; i < 5; i++) art.rect(u + i * 5.5, v - 30 + (last * 34 + i * 7) % 28, 2, 1, '#e8d6b4') }
    // Somebody lives in there after all.
    if (n === 3 && last > .7 && last < 3.4 && !((last * 3 | 0) === 5)) for (const x of [9, 15]) { art.rect(u + x - 1, v - 25, 3, 3, '#ffe27a'); art.rect(u + x, v - 24, 1, 1, '#33252a') }
    if (dark > .1) art.glow(u + 12, v - 23, 11, '#ffcf7a55')
    if (gust(u, t) > .7) art.rect(u - 4 + (t * 40) % 30, v - 2, 2, 1, '#d8c49a88')
  },
  herbtable({ art, t, row }, u, v) {
    const last = since(row, t, 'ranch_herbs'), hue = ['#bff0d0', '#cdb6f2', '#ffd98a'][(row('ranch_herbs')?.n || 0) % 3]
    if (last > .5 && last < 3) for (let i = 0; i < 9; i++) { const k = clamp((last - .5) * .6 - i * .05); if (k > 0 && k < 1) { const a = i * 2.4; art.oval(u + Math.cos(a) * (5 + k * 17), v - 28 - k * 22 + Math.sin(a) * 5, 1.4 + k * 1.6, 1.2 + k, hue + alpha(1.2 - k * 1.2)) } }
  },
  herbbed({ art, t, dark }, u, v, o, k) { if (dark < .5) for (let i = 0; i < 2; i++) { const a = t * (.9 + i * .2) + i * 3 + k, x = u + 11 + Math.sin(a) * 24, y = v - 24 + Math.sin(a * 2.3) * 7, w = 1 + Math.abs(Math.sin(t * 13 + i)) * 3; art.rect(x - w, y - 1, w, 3, ['#fff2b0', '#cfe6ff'][i]); art.rect(x + 1, y - 1, w, 3, ['#fff2b0', '#cfe6ff'][i]); art.rect(x, y - 1, 1, 4, '#4a3444') } },
  windpump({ art, t }, u, v, o) {
    const dt = step(o, t); o.a = (o.a || 0) + dt * (1.2 + gust(u, t) * 5.5)
    art.line(u, v - 101, u + 22, v - 104, '#5b6370', 2); for (let i = 0; i < 9; i++) art.rect(u + 16 + i, v - 104 - i * .8, 1, 3 + i * 1.6, i % 4 < 2 ? '#d9604a' : '#f6e4c4')
    for (let i = 0; i < 12; i++) { const a = o.a + i * Math.PI / 6, x = Math.cos(a), y = Math.sin(a); art.line(u + x * 6, v - 101 + y * 6, u + x * 18, v - 101 + y * 18, '#4b5260', 5); art.line(u + x * 7, v - 101 + y * 7, u + x * 17, v - 101 + y * 17, i % 3 ? '#cfd6de' : '#f2f5f8', 3) }
    art.oval(u, v - 101, 4, 4, '#4b5260'); art.oval(u - 1, v - 102, 2, 2, '#e0a83a'); const p = Math.sin(o.a) * 4; art.rect(u - 1, v - 60 + p, 3, 12, '#d9604a')
  },
  hayrack({ art, t }, u, v) { const blow = gust(u, t); for (let i = 0; i < 5; i++) art.line(u - 6 + i * 9, v - 10 - i % 3 * 9, u - 3 + i * 9 + blow * 6 + Math.sin(t * 5 + i) * blow * 2, v - 12 - i % 3 * 9, '#f0d67c', 1) },
  willow({ art, t }, u, v) { for (let i = 0; i < 15; i++) { const x = u - 34 + i * 5, blow = gust(x, t), top = v - 58 + Math.abs(i - 7) * 2; let a = x, b = top; for (let j = 0; j < 8; j++) { const p = a + blow * j * .8 + Math.sin(t * 2 - j * .5 + i) * .6, q = b + 5; art.line(a, b, p, q, i % 3 ? '#a4cc6a' : '#6f9f4a', 1.4); a = p; b = q } } },
  reeds({ art, t }, u, v, o, k) { if (k > 2) return; for (let i = 0; i < 7; i++) { const x = u - 12 + i * 5, blow = gust(x, t), h = 26 + h2(i, k, 7) * 14, dx = 3 + blow * 14 + Math.sin(t * 2.2 + i) * (1 + blow * 2); art.line(x, v, x + dx * .3, v - h * .55, '#6f8f48', 2); art.line(x + dx * .3, v - h * .55, x + dx, v - h * (1 - blow * .12), '#b3c776', 1.4) } },
  sheepwash({ art, t, row, dark, wet }, u, v) {
    const shine = clamp(dark * 2 - .8) * clamp(1 - (wet || 0) * 5), last = since(row, t, 'ranch_wash')
    if (!shine) for (let i = 0; i < 2; i++) { const k = (t * .35 + i / 2) % 1; art.oval(u + 14 + i * 6, v - 17 - i * 8, 3 + k * 13, 1.5 + k * 6, '#dff4f8' + alpha((1 - k) * .45)) }
    const s = Math.sin(t * .8); if (!shine) art.rect(u + 8 + s * 5, v - 24, 9, 1, '#e8fbff'); art.oval(u + 21 + s * 2, v - 11, 3, 2, '#fffaf0cc')
    // The moon in the water. A hand breaks it into strips that drift apart and find together again.
    if (shine) {
      const apart = last < .25 ? last * 4 : clamp(1 - (last - .6) / 3), a = u + 13, b = v - 29
      art.oval(a, b, 9, 7, '#bfe0ee' + alpha(shine * .22 * (1 - apart)))
      for (let y = -5; y <= 5; y++) {
        const w = Math.sqrt(30 - y * y), off = Math.sin(t * 5 + y * 2.3) * 7 * apart
        art.rect(Math.round(a - w * (1 - apart * .45) + off), b + y * (1 + apart * .55), Math.round(w * (2 - apart * .9)), 1, (y & 1 ? '#fff3cf' : '#fdfbe9') + alpha(shine * (1 - apart * .35)))
      }
      if (last < 2.4) for (let i = 0; i < 2; i++) { const k = last / 1.6 - i * .4; if (k > 0 && k < 1) art.oval(a, b, 4 + k * 15, 2 + k * 9, '#dff4f8' + alpha((1 - k) * .35)) }
    }
  },
  // The sheaves tied today stand in front of the trestle.
  reedbench({ art, t, row }, u, v) {
    const n = row('ranch_reeds')?.n || 0, last = since(row, t, 'ranch_reeds')
    for (let i = 0; i < n; i++) { if (i === n - 1 && last < 1.3) continue; const x = u + 44 + i * 7, y = v - 1 + (i & 1) * 4, pop = i === n - 1 ? Math.max(0, 1.6 - last) * 30 : 0; for (let j = -2; j < 3; j++) art.line(x + j, y - pop, x + j * 1.7 + 2, y - 23 - pop - (j & 1) * 3, j & 1 ? '#a8954e' : '#dcca80', 1.8); art.rect(x - 2, y - 12 - pop, 6, 2, '#7a5a3c') }
    if (last < 1.2) for (let i = 0; i < 8; i++) { const k = clamp(last - i * .04); art.rect(u + 12 + (h2(i, 7) - .5) * 60 * k, v - 22 - Math.sin(k * Math.PI) * 18 + k * 14, 4, 1, '#dcca80' + alpha(1.3 - k)) }
  },
  // Five times raked, and a paper windmill on top. In the rain it has a cover.
  haycock({ art, t, row, wet }, u, v) {
    const n = row('ranch_hay')?.n || 0, last = since(row, t, 'ranch_hay'), k = n - (last < 1 ? 1 - clamp(last * 1.6 - .5) : 0)
    if (k > 0) {
      const w = 13 + k * 1.4, h = 6 + k * 4.4
      for (const [grow, hue] of [[1, '#6b4a2a'], [0, '#dba63a']]) for (let y = 0; y <= h; y += 2) { const q = w * Math.sqrt(Math.max(0, 1 - (y / (h + 2)) ** 2)) + grow; art.rect(u - q, v - y - 2 - grow, q * 2, 2 + grow, hue) }
      for (let i = 0; i < 7 * k; i++) { const y = h2(i, 5) * h * .9, q = w * Math.sqrt(1 - (y / (h + 2)) ** 2) * .85, x = (h2(i, 9) * 2 - 1) * q; art.rect(u + x - 3, v - y - 3, 6, 1, x < q * .2 ? '#f6d777' : '#b9812a') }
      if ((wet || 0) > .3) { art.oval(u, v - h * .72, w * .82, h * .42, '#2f5d5a'); art.oval(u, v - h * .76, w * .78, h * .38, '#4f8f86') }
      if (n >= 5 && k > 4.8) { const a = t * (1 + gust(u, t) * 9), y = v - h - 13; art.line(u, v - h + 2, u, y, '#6b4a2a', 2); for (let i = 0; i < 4; i++) { const b = a + i * Math.PI / 2; art.line(u + Math.cos(b + .5) * 3, y + Math.sin(b + .5) * 3, u + Math.cos(b) * 7, y + Math.sin(b) * 7, i & 1 ? '#e4574a' : '#fff1d0', 4) } art.rect(u - 1, y - 1, 2, 2, '#f2bf45') }
    }
    if (last < 1.2) for (let i = 0; i < 8; i++) { const q = clamp(last * 1.2 - i * .05); if (q > 0 && q < 1) art.rect(u + (h2(i, 3) - .5) * 60 * (1 - q * .5), v - 4 - Math.sin(q * Math.PI) * (12 + i * 2), 4, 1, '#f0d67c') }
  },
  // The boots: they rock with every snore, and pull back when they are tickled.
  napstack({ art, t, row, dark }, u, v) {
    const last = since(row, t, 'ranch_boots'), two = row('ranch_boots')?.two, away = last < 1.6 ? Math.sin(clamp(last / 1.6) * Math.PI) * 5 : 0
    for (const [i, x] of [[0, 5], [1, 17]]) {
      const pull = i && !two ? away * .4 : away, a = Math.sin(t * 1.3 + i * .5) * .8 + (last < 1 ? Math.sin(last * 30 + i) * 1.5 : 0), y = v - 6 - pull
      art.oval(u + x + a, y, 5, 7 - pull * .4, '#2a2338'); art.oval(u + x + a, y, 4, 6 - pull * .4, '#7a4f32'); art.oval(u + x + a, y - 2, 2.6, 2.4, '#a8764c'); art.rect(u + x + a - 3, y + 3 - pull * .3, 6, 2, '#553522')
    }
    if (last < 1.4) for (let i = 0; i < (two ? 12 : 6); i++) { const k = clamp(last - i * .05); if (k > 0) art.rect(u + (h2(i, 6) - .2) * 40, v - 30 + k * 26, 4, 1, '#f0d67c' + alpha(1.3 - k)) }
    else { const k = (t * .3) % 1; for (const [y, w] of [[0, 5], [2, 1], [4, 5]]) art.rect(u + 26 + k * 9 + (y === 2 ? 2 : 0), v - 38 - k * 15 + y, w === 1 ? 2 : w, 1, '#ffffff' + alpha(1 - k)) }
    if (dark > .3) { art.rect(u + 44, v - 9, 7, 9, '#4b3328'); lampAt({ art, t, dark }, u + 47, v - 5, 14) }
  },
  // The branch that keeps kites also has old tails from other years.
  kitetree({ art, t }, u, v) { ;[[-24, -48, '#e4574a'], [22, -56, '#f2bf45']].forEach(([x, y, hue], n) => { let a = u + x, b = v + y; for (let i = 0; i < 7; i++) { const blow = gust(a, t), k = .15 + blow * 1.2 + Math.sin(t * 4 - i * .8 + n) * .2, p = a + Math.sin(k) * 3.4, q = b + Math.cos(k) * 3.4; art.line(a, b, p, q, i % 2 ? '#fff1d0' : hue, 2); a = p; b = q } }) },
  trough({ art, t }, u, v) { const k = (t * .5) % 1; art.oval(u + 6 + Math.sin(u) * 9, v - 10, 2 + k * 7, .8 + k, '#dff4f8' + alpha(.8 - k)) },
  yardlamp(E, u, v) { lampAt(E, u, v - 52, 26) },
  kennel({ art, t, dark }, u, v) { if (dark > .4) { const k = (t * .35) % 1; for (const [y, w] of [[0, 5], [2, 1], [4, 5]]) art.rect(u + 3 + k * 8, v - 16 - k * 16 + y, w, 1, '#ffffff' + alpha(1 - k)) } },
  woolheap({ art, t, rest }, u, v) { const in_ = (rest || []).filter(r => r && Math.hypot(r[0] - u - 12, r[1] - v) < 50).length; for (let i = 0; i < in_ * 4 + 1; i++) { const k = (t * .45 + i * .27) % 1, x = u + 12 + (h2(i, 3) - .5) * 44 + k * 14 + gust(u, t) * 30 * k; art.oval(x, v - 28 - Math.sin(k * Math.PI) * 19, 1.9, 1.5, '#fffaf0' + alpha(1.1 - k)) } },
}
export const front = { woolheap: ['woolfront', 3] }
// The mills of the windmill meadow, seen from the hill: x, y, size.
const MILLS = [[84, 33.6 * T, 1.5], [140, 37.6 * T, .9], [30, 39.4 * T, 1.1], [132, 45.4 * T, .8]]
// The lights of the valley cut through the night like every lamp: a prop with nothing to see at (0, 29).
const far = (x, y, r) => [Math.round(x) - U(0), Math.round(y) - V(29), r, '#ffcf7a']
// One moves along the line of wool with every tuft.
export const places = { ranch_line: (side, row) => hung(side, row)[0] - way(side) * 13 }
export const lamps = { napstack: [47, -6, 34, '#ffcf7a'], valleylights: [...MILLS.map(([a, b, s]) => far(a, b - 8 * s, 13 * s)), ...WINDOWS.map(([a, b]) => far(a, 29 * T + b, 9))], yardlamp: [0, -52, 74, '#ffd08a'], stable: [83, -50, 54, '#ffcf7a'], cellar: [12, -23, 26, '#ffcf7a'] }

// ---- Skipping stones over the pond ----
const HOPS = [3, 1, 5, 2, 7, 4]
function stones(E) {
  const { art, objects } = E, row = E.row('ranch_stones'), last = since(E.row, E.t, 'ranch_stones')
  if (last > 5) return
  const throwOne = (n, age, dx, dy) => {
    let s = age, x = U(47) + 16 + dx, y = V(31) - 11 + dy
    for (let i = 0; i <= n; i++) {
      const far = i === n ? 0 : (i ? 26 - i * 2 : 40 - dx), span = Math.max(.16, .34 - i * .03), nx = x + far, ny = V(31) - 6 + dy
      if (s < 0) return
      if (i) { const k = s / 1.5; if (k < 1) for (const w of [1, .6]) objects.push([-1, () => art.oval(x, ny, (3 + k * 14) * w, (1.2 + k * 4.5) * w, '#e8fbff' + alpha(.55 * (1 - k)))]) }
      if (i === n) { if (s < .5) objects.push([5e3, () => { for (const d of [-1, 0, 1]) art.rect(x + d * 6 * s * 2, ny - Math.sin(s * 2 * Math.PI) * 11, 2, 3, '#dff6ff') }]); return }
      if (s < span) { const k = s / span; objects.push([5e3, () => { const a = x + far * k, b = y + (ny - y) * k - Math.sin(k * Math.PI) * (i ? 9 - i : 7); art.oval(a, b, 3, 1.7, '#4a4450'); art.oval(a, b - .5, 2, 1, '#b8b2ac') }]); return }
      s -= span; x = nx; y = ny
    }
  }
  const n = HOPS[(row.n || 0) % HOPS.length]
  throwOne(n, last - .5, 4, 0); if (row.two) throwOne(HOPS[(row.n + 1) % HOPS.length] + 1, last - .75, -16, 27)
}

// ---- Hands ----
// What somebody does at each thing: x, y are the feet, s the seconds since they began. People stand
// beside things and turn to them; hands: [near, far] from the side, [left, right] from the front.
// They stay below the face or in front of it, 10 px from the middle of the body at most.
const way = side => side ? -1 : 1
export const hands = {
  ranch_churn: (E, x, y, s, side) => { const d = way(side), bar = V(12) - 23 - dash(s); return { hands: [[x + d * 10, bar], [x + d * 9, bar + 3]] } },
  // Two at the line hang up a tuft each, the one on the left the left one.
  ranch_line: ({ art, t }, x, y, s, side, row) => {
    const d = way(side), [u, v] = hung(side, row), k = clamp(s * 2.4 - .5), lift = k * k * (3 - 2 * k) * 7, down = clamp(s * 3 - 2.6) * 6
    return { hands: [[u - d * 3, y - 10 - lift + down], [u - d * 4, y - 7 - lift + down]], over() { if (s < HANG) tuft(art, u + d * 1.5, v + 21 - lift, 5.5) } }
  },
  ranch_bucket: ({ art, t }, x, y, s, side) => {
    if (!side) { const [dx, dy] = bucket(s, t, U(18)), p = U(18) - 13 + dx, q = V(31) - 27 + dy; return { lean: [dx * .7, 0], hands: [[Math.max(p - 6, x + dx * .7 + 9), q + 6], [Math.max(p - 5, x + dx * .7 + 9), q + 9]] } }
    // The other one throws beans in a wide arc.
    const k = (s * 1.5) % 1, a = Math.sin(clamp(k * 1.6) * Math.PI / 2)
    return { hands: [[x - 3 - a * 7, y - 7 - Math.sin(k * Math.PI) * 3], [x - 4, y - 7]], over() { for (let i = 0; i < 7; i++) { const f = clamp(k * 1.5 - .4 - i * .03); if (f > 0 && f < 1) art.rect(x - 11 - f * (14 + i * 5), y - 13 + f * 16 - Math.sin(f * Math.PI) * 11 + i, 2, 2, '#e0b04a') } } }
  },
  // One string after another, up and down.
  ranch_harp: (E, x, y, s, side) => { const d = way(side), a = Math.sin(s * 5.5); return { hands: [[x + d * 10, y - 14 + a * 3], [x + d * 8, y - 11 - a * 2]] } },
  ranch_cheese: ({ art }, x, y, s, side, row) => {
    // Both face the door and knock with the hand on its side.
    const d = way(side), knock = s < .95 ? Math.max(0, Math.sin(s * 14)) * 4 : 4, ripe = (row.n || 0) % 4 === 2 && s > .9, fist = [x + d * 11, y - 17 + knock]
    if (!ripe) return { hands: d < 0 ? [fist, null] : [null, fist] }
    return { face: 0, hands: [[x - 6, y - 7], [x + 6, y - 7]], over() { art.oval(x, y - 7, 7, 5, '#7a4a1e'); art.oval(x, y - 8, 6, 4, '#e3a63a'); art.oval(x, y - 8.5, 5, 2.8, '#ffe07a'); art.oval(x - 2, y - 9, 1.2, .8, '#c98a2c'); art.oval(x + 2, y - 8, 1, .7, '#c98a2c'); for (const a of [-7, 6]) art.rect(x + a, y - 8, 2, 2, '#fff1d0') } }
  },
  // A bunch is taken from the board, held under the nose, and put back.
  ranch_herbs: ({ art }, x, y, s, side, row) => {
    const d = way(side), near = clamp(s * 3 - .6) * clamp((1.6 - s) * 5), n = row.n || 0, sneeze = n % 3 === 2 && s > .95 && s < 1.3, u = x + d * 11, v = y - 9 - near * 3
    return { lean: sneeze ? [d * 3, 1] : [0, 0], hands: [[u, v], null], over() { bunchAt(art, u + d * 2, v - 3, n); if (sneeze) for (let i = 0; i < 6; i++) { const k = (s - .95) * 3; art.rect(x + d * (12 + k * (10 + i * 3)), y - 15 + (i - 2.5) * k * 4, 2, 2, '#ffffff') } } }
  },
  // Down on one knee with a small bottle before the chest, held downwards to the lamb (TEAT); the face
  // stays free. The arms are drawn over it, so the hand lies round the end of the glass.
  ranch_bottle: ({ art, c, t }, x, y, s, side) => {
    const d = side ? 1 : -1, rise = clamp(s * 3 - .3), full = milk(s), gulp = s > 1.2 && full > 0 ? Math.sin(t * 10) * .5 : 0, [tx, ty] = [x + d * TEAT[0], y + TEAT[1] + (1 - rise) * 2 + gulp]
    return { face: d < 0 ? 2 : 6, low: 'crouch', hands: [[x + d * 10, y - 7 + gulp], [x + d * 9, y - 5 + gulp]], under() {
      const r = (a, b, w, h, hue) => { c.fillStyle = hue; c.fillRect(a, b, w, h) }
      c.save(); c.translate(tx, ty); c.scale(d, 1); c.rotate(.34)
      // From the teat backwards: rubber, ring, glass. What is empty is dark, so that the milk is seen going down.
      r(-2, -1.5, 3, 3, '#7a4632'); r(-2, -.5, 2, 1.5, '#f0a070')
      r(-4, -2.5, 2, 5, '#2f5874')
      r(-12, -3, 8, 6, '#34405c'); r(-11, -2, 7, 4, '#6fb0cc')
      const w = 7 * full; r(-4 - w, -2, w, 4, '#fffdf4'); r(-4 - w, 1, w, 1, '#e3d5b8')
      r(-11, -2, 7, 1, '#ffffff88')
      c.restore()
    } }
  },
  // Arm back, a flat swing, and the hand follows the stone.
  ranch_stones: ({ art }, x, y, s) => {
    const k = s < .35 ? 0 : clamp((s - .35) / .16), a = s < .35 ? clamp(s * 5) : 1, u = k ? x - 9 + k * 19 : x + 2 - a * 11, v = y - 8 + Math.sin(k * Math.PI) * 2 - a * (1 - k) * 2 - k * 2
    return { lean: [k ? k * 3 : -a, 0], hands: [[u, v], [x + (k ? 2 : 7), y - 8]], over() { if (s < .5) { art.oval(u, v - 2, 3, 1.8, '#4a4450'); art.oval(u, v - 2.5, 2, 1, '#b8b2ac') } } }
  },
  // The rake comes in with small strokes.
  ranch_hay: ({ art }, x, y, s, side) => {
    // The handle lies along the body and behind the arms, never before the face.
    const d = way(side), a = Math.sin(s * 9) * 3, x0 = x + d * (1 + a * .5), x1 = x + d * (20 + a), on = q => [x0 + (x1 - x0) * q, y - 11 + 9 * q]
    return { lean: [d * a * .3, 0], hands: [on(.54), on(.3)], under() { art.line(x0, y - 11, x1, y - 2, '#4b3328', 3); art.line(x0, y - 11, x1, y - 2, '#c79a66', 1.4); art.line(x1 - d * 2, y - 5, x1 + d * 2, y + 1, '#4b3328', 3) } }
  },
  // At the very edge, a hand over the eyes.
  ranch_view: (E, x, y) => ({ hands: [[x - 10, y - 17], null] }),
  ranch_boots: (E, x, y, s, side) => { const d = way(side), a = s < 1.3 ? Math.sin(s * 22) * 1.5 : 0; return { hands: [[x + d * 10, y - 6 + a], null] } },
  // Loose stalks are gathered, the twine goes round twice, and the sheaf joins the others.
  ranch_reeds: ({ art }, x, y, s, side) => {
    const d = way(side), m = x + d * 13, tight = clamp(s * 1.6), up = clamp((s - 1.15) * 3) * 6, w = 4.5 - tight * 2.5, h = y - 10 - up + Math.sin(s * 13)
    return { hands: [[x + d * 10, h], [x + d * 9, h + 4]], under() {
      if (s > 1.45) return
      for (let j = -3; j < 4; j++) art.line(m + j * (1 + (1 - tight) * .5), y - up, m + j * w * .6, y - 24 - up - (j & 1) * 3, j & 1 ? '#a8954e' : '#dcca80', 1.8)
      if (s > .45) { art.rect(m - 4, h, 8, 2, '#7a5a3c'); const q = s * 16; art.rect(m + Math.cos(q) * 5 - 1, h - 1 + Math.sin(q) * 2, 3, 2, '#f0d8a0') }
    } }
  },
}

// ---- Gates across the roads that are not open yet ----
// The thing to look at is only in `play` while the road is closed (`until` in ranch.py).
function gates(E) {
  const { art, t, objects, row, view: { x, y, w, h } } = E
  for (const [id, v, sort] of [['ranch_north', 3 * T + 14, 3 * T + 30], ['ranch_south', 43 * T + 16, 46 * T]]) {
    const u = U(32)
    if (!row(id) || u < x - 40 || u > x + w + 40 || v < y - 10 || v > y + h + 50) continue
    objects.push([sort, () => {
      art.oval(u, v + 1, 27, 4, '#1b2a2c44')
      const bar = (a, b, p, q, s) => { art.line(a, b, p, q, '#4b3328', s + 2); art.line(a, b, p, q, '#b98a58', s); art.line(a, b - s * .3, p, q - s * .3, '#dcb27c', 1) }
      for (let i = 0; i < 4; i++) bar(u - 21, v - 5 - i * 6, u + 21, v - 5 - i * 6, 3)
      bar(u - 20, v - 4, u + 20, v - 23, 2.4)
      for (const d of [-24, 24]) { art.rect(u + d - 4, v - 33, 8, 34, '#4b3328'); art.rect(u + d - 3, v - 32, 6, 32, '#8f6644'); art.rect(u + d - 3, v - 32, 2, 32, '#b98a58'); art.rect(u + d - 5, v - 35, 10, 4, '#4b3328'); art.rect(u + d - 4, v - 34, 8, 2, '#dcb27c') }
      art.rect(u + 15, v - 17, 9, 3, '#5a606c'); art.rect(u + 15, v - 17, 9, 1, '#c3cad4')
      if (id === 'ranch_south') { const a = Math.sin(t * (2 + gust(u, t) * 6)) * (.1 + gust(u, t) * .4), p = u - 7 + Math.sin(a) * 9, q = v - 23 + Math.cos(a) * 9; art.line(u - 7, v - 23, p, q, '#e4574a', 2); art.oval(p, q + 3, 5, 5, '#7a5a1e'); art.oval(p, q + 2.5, 4, 4, '#e6b93f'); art.oval(p - 1, q + 1, 1.6, 1.6, '#fff0a8'); art.rect(p - 1, q + 6, 2, 3, '#7a5a1e') }
    }])
  }
}

// The road to the lake runs east, so its gate is seen from the side: a rope with strips of cloth from
// post to post, and reeds tied to every post.
function rope(E) {
  const { art, t, objects, row, view: { x, y, w, h } } = E, u = 61 * T + 6
  if (!row('ranch_east') || u < x - 40 || u > x + w + 40 || 22 * T > y + h + 50 || 28 * T < y - 50) return
  const posts = [23.1, 24.5, 25.9].map(j => j * T + 14)
  posts.forEach((v, n) => objects.push([v, () => {
    art.oval(u, v + 1, 9, 3, '#1b2a2c44')
    for (let i = -3; i < 4; i++) art.line(u + 6 + i, v, u + 6 + i * 2.2, v - 25 - (i & 1) * 4, i & 1 ? '#a8954e' : '#dcca80', 1.8)
    art.rect(u + 2, v - 11, 8, 2, '#7a5a3c')
    art.rect(u - 4, v - 28, 7, 29, '#4b3328'); art.rect(u - 3, v - 27, 5, 27, '#8f6644'); art.rect(u - 3, v - 27, 2, 27, '#b98a58'); art.rect(u - 4, v - 30, 7, 3, '#dcb27c')
    const to = posts[n + 1]
    if (!to) return
    const sag = k => [u - 1 - Math.sin(k * Math.PI) * 7, v - 23 + (to - v) * k + Math.sin(k * Math.PI) * 5]
    for (let i = 0; i < 6; i++) art.line(...sag(i / 6), ...sag((i + 1) / 6), '#4b3328', 3)
    for (let i = 0; i < 6; i++) art.line(...sag(i / 6), ...sag((i + 1) / 6), '#e9d7ac', 1.4)
    for (let i = 1; i < 4; i++) {
      const [a, b] = sag(i / 4), wind = gust(a, t), k = Math.sin(t * (3 + wind * 5) + i * 2 + n) * (1 + wind * 3) - 3 - wind * 5
      for (const [width, color] of [[5, '#4b3328'], [3, ['#e4574a', '#f6ead0', '#4f8fc0'][(i + n) % 3]]]) art.line(a, b, a + k, b + 10, color, width)
    }
  }]))
  objects.push([posts[1] + 1, () => { const v = posts[1] - 8; art.rect(u - 19, v - 17, 19, 12, '#4b3328'); art.rect(u - 18, v - 16, 17, 10, '#c99f68'); for (let i = 0; i < 2; i++) art.rect(u - 16, v - 14 + i * 4, 13 - i * 4, 1.4, '#6b4a34') }])
}

// ---- The valley below ----
function valley(E) {
  const { art, view: { x, y, h }, t, dark, objects, wet = 0 } = E
  if (x > 7 * T || y > 48 * T || y + h < 29 * T) return
  objects.push([-1.5, () => {
    const day = clamp(1 - dark * 2), top = 29 * T
    // Shadows of clouds wander over the fields; the sun glitters on the river.
    if (day) for (let i = 0; i < 2; i++) { const v = top + 74 + ((t * 7 + i * 170) % 330), u = 60 + i * 34; for (const [dx, dy, r] of [[0, 0, 24], [22, 5, 16], [-20, 4, 14]]) if (v + dy < 46.5 * T) art.oval(u + dx, v + dy, r, r * .42, '#31566a' + alpha(.15 * day * Math.min(1, (v - top - 74) / 40))) }
    if (day) for (let i = 0; i < 16; i++) { const v = 74 + h2(i, 3, 5) * 330, k = Math.sin(t * 2.4 + i * 2.1); if (k > .55) art.rect(river(v) + (h2(i, 4, 5) - .5) * 5, top + v, 2, 1, '#ffffff' + alpha((k - .4) * day)) }
    for (const [a, b, s] of MILLS) {
      art.oval(a + 5 * s, b + 1, 7 * s, 2.4 * s, '#3f6a4c55')
      for (let j = 0; j < 15 * s; j++) { const w = (3 + j * .13 / s) ; art.rect(a - w * s, b - 15 * s + j, w * s, 1, '#fbf3e2'); art.rect(a, b - 15 * s + j, w * s, 1, '#d6c6ac') }
      art.oval(a, b - 15 * s, 4.4 * s, 3.4 * s, '#b75f4c'); art.oval(a - s, b - 16 * s, 2.6 * s, 1.6 * s, '#d98468'); art.rect(a - s, b - 4 * s, 2 * s, 4 * s, '#7a5040')
      for (let i = 0; i < 4; i++) { const q = t * (.7 + s * .2) + i * Math.PI / 2, c = Math.cos(q), z = Math.sin(q); art.line(a, b - 14 * s, a + c * 13 * s, b - 14 * s + z * 13 * s, '#7a5b4a', 1); art.line(a + c * 4 * s - z * 1.6 * s, b - 14 * s + z * 4 * s + c * 1.6 * s, a + c * 13 * s - z * 1.6 * s, b - 14 * s + z * 13 * s + c * 1.6 * s, '#fffaf0', 2.2 * s) }
    }
    // Smoke from two chimneys, and birds that fly lower than the person who watches them.
    if (wet < .2) for (const [a, b] of [[104, 122], [118, 160]]) for (let i = 0; i < 5; i++) { const k = (t * .16 + i / 5) % 1; art.oval(a + k * 16 + Math.sin(t + i) * 1.5, top + b - k * 18, 1.2 + k * 2.6, 1 + k * 2, '#ffffff' + alpha(.55 * (1 - k))) }
    if (day && wet < .2) for (let i = 0; i < 5; i++) { const q = t * .22 + i * .16, u = 82 + Math.cos(q) * 62, v = top + 150 + Math.sin(q * 2) * 46 + i * 5, f = Math.sin(t * 7 + i) * 2.4; art.oval(u + 9, v + 26, 3, 1, '#3f6a4c44'); art.line(u - 4, v - f, u, v, '#ffffff', 1.6); art.line(u, v, u + 4, v - f, '#ffffff', 1.6) }
    // In the rain all of it goes white, the mills last seen as shadows.
    if (wet > .02) {
      const white = '#e4ecee' + alpha(Math.min(1, wet * 5) * .77), wide = 7 * T, inner = wide - 36, end = 48 * T
      for (let X = 0; X < inner; X += 4) { const v = Math.round(footAt(X)); art.rect(X, top + v, 4, end - top - v, white) }
      const from = Math.round(footAt(inner))
      for (let Y = from; Y < end - top; Y += 4) art.rect(inner, top + Y, Math.max(0, Math.round(wallAt(Y, wide)) - inner), 4, white)
    }
    // Mist lies in the shade of the cliff and thickens in the rain.
    for (let i = 0; i < 6; i++) { const u = (t * (3 + i % 3) + i * 47) % 220 - 30; if (u < 158) art.oval(Math.min(u, 130), top + 62 + i * 9 + (wet > .1 ? i * 34 : 0), 26, 5 + wet * 9, '#f4fafa' + alpha((.16 + wet * .3) * Math.min(1, (190 - u) / 60))) }
  }])
}
const fireflies = E => { const { art, t, dark, objects, view: { x, w }, wet = 0 } = E; if (dark < .5 || wet > .3 || x + w < 46 * T) return; objects.push([8e3, () => { for (let i = 0; i < 14; i++) { const u = U(48 + h2(i, 1, 9) * 13) + Math.sin(t * .5 + i * 2) * 20, v = V(27 + h2(i, 2, 9) * 14) + Math.sin(t * .8 + i) * 11, k = Math.max(0, Math.sin(t * 1.6 + i * 1.9)); if (k > .1) { art.rect(u, v, 2, 2, '#f4ff9a' + alpha(k)); art.glow(u, v, 5 + k * 4, '#dcff7a' + alpha(k * .5)) } } }]) }
// When it rains the ruts fill up; the water stays a while and shows rings.
const pools = new Map()
function puddles(E) {
  const { art, look, rows, view: { x, y, w, h }, t, objects, wet = 0 } = E
  if (wet < .05) return
  if (!pools.has(look)) { const list = []; (look.decals || []).filter(d => d[0] === 'ruts').forEach((d, n) => d[5].forEach(([a, b], i, all) => { const q = all[i + 1]; if (!q || (i * 7 + n) % 5) return; const l = Math.hypot(q[0] - a, q[1] - b) || 1, s = i & 1 ? .5 : -.5, u = (a + .5 - (q[1] - b) / l * s) * T, v = (b + .5 + (q[0] - a) / l * s) * T; if (rows[v / T | 0]?.[u / T | 0] === '=') list.push([u, v, 8 + h2(i, n, 3) * 9, 3 + h2(i, n, 4) * 2]) })); pools.set(look, list) }
  objects.push([-2, () => {
    for (const [u, v, a, b] of pools.get(look)) {
      if (u < x - 30 || u > x + w + 30 || v < y - 20 || v > y + h + 20) continue
      const k = clamp(wet * 1.4), A = a * (.5 + k * .5)
      art.oval(u, v, A + 1.5, b + 1, '#8f6c48' + alpha(k * .8)); art.oval(u + a * .5, v + 1.5, A * .6 + 1, b * .8, '#8f6c48' + alpha(k * .8)); art.oval(u, v, A, b, '#7fa9b8' + alpha(k * .9)); art.oval(u + a * .5, v + 1.5, A * .6, b * .7, '#7fa9b8' + alpha(k * .9)); art.rect(u - A * .5, v - 1, A * .7, 1, '#dff2f6' + alpha(k * .8))
      const s = (t * .9 + u * .37) % 1; art.oval(u + 3, v, 1 + s * A * .7, .6 + s * b * .7, '#e8f8fc' + alpha((1 - s) * .6 * k))
    }
  }])
}
// The ribbons of the pole in the riding ring. They blow far out, so they hang behind everybody who rides
// round it, and never lie across a rider.
function ribbons({ art, t, objects, view }) {
  const u = U(25), v = V(36)
  if (u < view.x - 60 || u > view.x + view.w + 60 || v < view.y - 20 || v > view.y + view.h + 110) return
  objects.push([v - RING, () => ['#e4574a', '#fff1d0', '#5aa0c8', '#f2bf45', '#7fae6b'].forEach((hue, n) => { let a = u + (n - 2) * 3, b = v - 66; for (let i = 0; i < 8; i++) { const k = .12 + (n - 2) * .16 + gust(a, t) * 1.1 + Math.sin(t * 3 - i * .6 + n) * .16, p = a + Math.sin(k) * 5, q = b + Math.cos(k) * 5; art.line(a, b, p, q, hue, 2.2); a = p; b = q } })])
}
const RING = 96
export const scene = E => { valley(E); gates(E); rope(E); ribbons(E); puddles(E); stones(E); fireflies(E) }

// ---- Creatures ----
// A Hoppip family that never lands for long: the gusts take it across the whole farm.
const seeds = { forms: ['hoppip', 'skiploom'], draw(E) {
  const { t, objects, art, dark, view: { x, y, w, h } } = E
  if (dark > .6) return
  for (let i = 0; i < 4; i++) { const span = 64 * T + 200, u = (t * 23 + i * 41) % span - 100, v = V(18) + Math.sin(u * .006 + i * .8) * 80 + i * 16, up = 26 + Math.sin(t * 1.3 + i) * 7 + gust(u, t) * 24; if (u > x - 40 && u < x + w + 40 && v > y && v < y + h + 60) objects.push([v, () => { art.oval(u, v, 6, 2, '#1b2a2c33'); E.wild(i ? 'hoppip' : 'skiploom', u, v - up, 6, 'Idle', .56, t + i) }]) }
} }
const only = (test, critter) => ({ ...critter, draw: E => test(E) && critter.draw(E) })
export const critters = ({ family, still, flock: birds }) => [
  flock, lambs, seeds,
  // Ducks: by day one file from the well to the pond side of the yard, at night on the water.
  only(E => !(E.wet > .3), family('psyduck', [[26, 26.4], [31, 25.6], [33, 23.6], [28, 22.6]], [.6, .42, .4, .38], { speed: 13, gap: 15 })),
  still('farfetchd', 52, 31, { bob: 1, scale: .7 }), still('poliwag', 54, 32, { bob: 1.2, scale: .5 }), still('golduck', 50.6, 32.6, { bob: .8, scale: .66 }),
  still('wooper', 58.4, 36.4, { scale: .56 }), still('wooper', 59.4, 37, { scale: .44, face: 6 }), still('psyduck', 56.8, 40.4, { scale: .5, face: 7 }), still('psyduck', 57.4, 40.9, { scale: .36, face: 6 }),
  still('teddiursa', 51.2, 13.2, { scale: .62, face: 2 }), family('sentret', [[7, 10], [10, 7.4], [6, 5]], [.56, .42, .4], { speed: 20 }),
  still('kangaskhan', 46, 9, { scale: .95 }), family('ledyba', [[53, 9.6], [58, 12.6]], [.42, .38], { speed: 12 }),
  still('meowth', 40, 19, { scale: .6, face: 1 }), still('igglybuff', 6, 21, { scale: .5 }), birds('pidgey', 24, 17, 4),
]
