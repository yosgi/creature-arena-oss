// What moves on the ranch. Nearly everything is driven by the gusts of ranch_wind.js.
import { gust, fronts } from './ranch_wind.js'
import { h2 } from './ranch_houses.js'
import flock, { lambs } from './ranch_flock.js'

const T = 24, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const alpha = k => Math.round(clamp(k) * 255).toString(16).padStart(2, '0')
const step = (o, t) => { const d = o.at === undefined ? 0 : clamp(t - o.at, 0, .1); o.at = t; return d }
const note = (art, x, y, hue) => { art.oval(x, y, 2.4, 1.9, hue); art.rect(x + 1.5, y - 9, 1, 9, hue); art.rect(x + 2, y - 9, 4, 2, hue) }
const lampAt = (E, x, y, r = 16) => { if (E.dark > .1) { E.art.rect(x - 2, y - 3, 5, 6, '#ffe6a0'); E.art.glow(x, y, r + Math.sin(E.t * 5 + x) * 1.2, '#ffcf7a77') } }
const tuft = (art, x, y, r = 5) => { art.oval(x, y, r + 1, r * .85 + 1, '#6b5a6455'); art.oval(x, y + 1, r, r * .8, '#ddd2c4'); art.oval(x - 1, y - 1, r * .85, r * .62, '#fffaf0') }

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
    const last = row('ranch_harp')?.ago ?? 99, n = row('ranch_harp')?.n || 0, two = row('ranch_harp')?.two, blow = gust(u, t)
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
    const n = row('ranch_line')?.n || 0, fresh = row('ranch_line')?.ago ?? 99, x0 = u + 3, x1 = u + 4 * T - 3, y = v - 46
    const sag = k => Math.sin(k * Math.PI) * 6, at = k => [x0 + (x1 - x0) * k, y + sag(k)]
    for (let i = 0; i < 12; i++) { const [a, b] = at(i / 12), [p, q] = at((i + 1) / 12); art.line(a, b, p, q, '#f1e4c4', 1) }
    if (!((wet || 0) > .3)) for (let i = 0; i < 22; i++) { const [x, b] = at(.07 + i * .0105), blow = gust(x, t), dx = Math.sin(t * 5 - i * .35) * blow * 3 + blow * 7, len = 21 - blow * 4 + Math.sin(t * 4 - i * .5) * blow * 2; art.line(x, b, x + dx * .5, b + len / 2, i % 6 < 3 ? '#c9574a' : '#f6e4c4', 1.6); art.line(x + dx * .5, b + len / 2, x + dx, b + len, i % 6 < 3 ? '#b14a40' : '#e6d0ac', 1.6) }
    for (let i = 0; i < n; i++) { const [x, b] = at(.46 + i * .115), blow = gust(x, t), a = Math.sin(t * (2 + blow * 5) + i) * .15 + blow * .8, pop = i === n - 1 ? 1 + Math.max(0, .5 - fresh) : 1, p = x + Math.sin(a) * 11, q = b + Math.cos(a) * 11; art.line(x, b - 2, p, q - 4, '#c9b38a', 1); art.rect(x - 1, b - 2, 2, 4, '#a4623f'); tuft(art, p, q, 6 * pop); if (fresh < 3 && i === n - 1 && !(t * 3 % 2 < 1)) art.rect(p, q + 6 + (t * 20) % 14, 1, 3, '#8fd0f0') }
  },
  linepost() {},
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
    const last = row('ranch_bucket')?.ago ?? 99, a = last < 1.4 ? Math.sin(t * 26) * .5 : Math.sin(t * 1.6) * .06 + gust(u, t) * .2, x = u + 13, y = v - 27, p = x + Math.sin(a) * 12, q = y + Math.cos(a) * 12
    art.line(x, y, p, q, '#d8c49a', 1); art.rect(p - 6, q, 12, 10, '#4b4552'); art.rect(p - 5, q, 10, 9, '#aeb6c0'); art.rect(p - 5, q, 3, 9, '#dde3ea'); art.rect(p - 5, q + 1, 10, 2, '#d8b25e')
    if (last < 1.6) for (let i = 0; i < 9; i++) { const k = clamp(last * 1.3 - i * .06); if (k > 0 && k < 1) art.rect(p + (h2(i, 1) - .5) * 60 * k, q + k * 26 - Math.sin(k * Math.PI) * 15, 2, 2, '#e0b04a') }
  },
  churn({ art, t, row }, u, v) {
    const last = row('ranch_churn')?.ago ?? 99, n = row('ranch_churn')?.n || 0, y = last < 1.3 ? Math.abs(Math.sin(last * 7.2)) * 13 : 4
    art.line(u, v - 30, u, v - 42 - y, '#5b4038', 4); art.line(u, v - 30, u, v - 42 - y, '#c79a66', 2); art.rect(u - 5, v - 45 - y, 11, 3, '#8f6a44')
    if (last < 1.3) for (let i = 0; i < 5; i++) { const k = (last * 1.4 + i * .21) % 1; art.rect(u + (h2(i, 4) - .5) * 26 * k, v - 33 - Math.sin(k * Math.PI) * 12, 2, 2, '#fffdf2') }
    if (n >= 5) { art.oval(u - 17, v + 1, 8, 3.4, '#6b5a64'); art.oval(u - 17, v, 7, 2.8, '#f3ece0'); art.oval(u - 17, v - 3, 5, 3.4, '#e6b93f'); art.oval(u - 18, v - 4, 4, 2, '#ffe88a') }
  },
  cellar({ art, t, row, dark }, u, v) {
    const last = row('ranch_cheese')?.ago ?? 99, n = (row('ranch_cheese')?.n || 0) % 4
    if (last < .9) for (let i = 0; i < (n === 1 ? 2 : 1); i++) { const k = clamp((last - i * .22) * 2.4); if (k > 0 && k < 1) for (let a = 0; a < 5; a++) { const b = -2.6 + a * .52, r = 7 + k * 9; art.line(u + 12 + Math.cos(b) * r, v - 16 + Math.sin(b) * r, u + 12 + Math.cos(b) * (r + 4), v - 16 + Math.sin(b) * (r + 4), '#fff4c8' + alpha(1 - k), 2) } }
    // Somebody lives in there after all.
    if (n === 3 && last > .7 && last < 3.4 && !((last * 3 | 0) === 5)) for (const x of [9, 15]) { art.rect(u + x - 1, v - 25, 3, 3, '#ffe27a'); art.rect(u + x, v - 24, 1, 1, '#33252a') }
    if (dark > .1) art.glow(u + 12, v - 23, 11, '#ffcf7a55')
    if (gust(u, t) > .7) art.rect(u - 4 + (t * 40) % 30, v - 2, 2, 1, '#d8c49a88')
  },
  herbtable({ art, t, row }, u, v) {
    const last = row('ranch_herbs')?.ago ?? 99, hue = ['#bff0d0', '#cdb6f2', '#ffd98a'][(row('ranch_herbs')?.n || 0) % 3]
    if (last < 2.6) for (let i = 0; i < 9; i++) { const k = clamp(last * .6 - i * .05); if (k > 0 && k < 1) { const a = i * 2.4; art.oval(u + Math.cos(a) * (5 + k * 17), v - 28 - k * 22 + Math.sin(a) * 5, 1.4 + k * 1.6, 1.2 + k, hue + alpha(1.2 - k * 1.2)) } }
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
  sheepwash({ art, t }, u, v) {
    for (let i = 0; i < 2; i++) { const k = (t * .35 + i / 2) % 1; art.oval(u + 14 + i * 6, v - 17 - i * 8, 3 + k * 13, 1.5 + k * 6, '#dff4f8' + alpha((1 - k) * .45)) }
    const s = Math.sin(t * .8); art.rect(u + 8 + s * 5, v - 24, 9, 1, '#e8fbff'); art.oval(u + 21 + s * 2, v - 11, 3, 2, '#fffaf0cc')
  },
  // The sheaves tied today stand in front of the trestle.
  reedbench({ art, t, row }, u, v) {
    const n = row('ranch_reeds')?.n || 0, last = row('ranch_reeds')?.ago ?? 99
    for (let i = 0; i < n; i++) { const x = u + 44 + i * 7, y = v - 1 + (i & 1) * 4, pop = i === n - 1 ? Math.max(0, .4 - last) * 18 : 0; for (let j = -2; j < 3; j++) art.line(x + j, y - pop, x + j * 1.7 + 2, y - 23 - pop - (j & 1) * 3, j & 1 ? '#a8954e' : '#dcca80', 1.8); art.rect(x - 2, y - 12 - pop, 6, 2, '#7a5a3c') }
    if (last < 1.2) for (let i = 0; i < 8; i++) { const k = clamp(last - i * .04); art.rect(u + 12 + (h2(i, 7) - .5) * 60 * k, v - 22 - Math.sin(k * Math.PI) * 18 + k * 14, 4, 1, '#dcca80' + alpha(1.3 - k)) }
  },
  // The branch that keeps kites also has old tails from other years.
  kitetree({ art, t }, u, v) { ;[[-24, -48, '#e4574a'], [22, -56, '#f2bf45']].forEach(([x, y, hue], n) => { let a = u + x, b = v + y; for (let i = 0; i < 7; i++) { const blow = gust(a, t), k = .15 + blow * 1.2 + Math.sin(t * 4 - i * .8 + n) * .2, p = a + Math.sin(k) * 3.4, q = b + Math.cos(k) * 3.4; art.line(a, b, p, q, i % 2 ? '#fff1d0' : hue, 2); a = p; b = q } }) },
  punt({ art, t }, u, v) { const k = (t * .4) % 1; art.oval(u + 15, v + 3, 32 + k * 5, 4 + k * 2, '#dff4f8' + alpha(.25 * (1 - k))) },
  trough({ art, t }, u, v) { const k = (t * .5) % 1; art.oval(u + 6 + Math.sin(u) * 9, v - 10, 2 + k * 7, .8 + k, '#dff4f8' + alpha(.8 - k)) },
  yardlamp(E, u, v) { lampAt(E, u, v - 52, 26) },
  kennel({ art, t, dark }, u, v) { if (dark > .4) { const k = (t * .35) % 1; for (const [y, w] of [[0, 5], [2, 1], [4, 5]]) art.rect(u + 3 + k * 8, v - 16 - k * 16 + y, w, 1, '#ffffff' + alpha(1 - k)) } },
  woolheap({ art, t, rest }, u, v) { const in_ = (rest || []).filter(r => r && Math.hypot(r[0] - u - 12, r[1] - v) < 50).length; for (let i = 0; i < in_ * 4 + 1; i++) { const k = (t * .45 + i * .27) % 1, x = u + 12 + (h2(i, 3) - .5) * 44 + k * 14 + gust(u, t) * 30 * k; art.oval(x, v - 28 - Math.sin(k * Math.PI) * 19, 1.9, 1.5, '#fffaf0' + alpha(1.1 - k)) } },
}
export const front = { woolheap: ['woolfront', 20] }
export const lamps = { yardlamp: [0, -52, 74, '#ffd08a'], stable: [83, -50, 54, '#ffcf7a'], cellar: [12, -23, 26, '#ffcf7a'] }

// ---- Skipping stones over the pond ----
const HOPS = [3, 1, 5, 2, 7, 4]
function stones(E) {
  const { art, objects } = E, row = E.row('ranch_stones'), last = row?.ago ?? 99
  if (last > 5) return
  const throwOne = (n, age, dy) => {
    let s = age, x = U(47) + 8, y = V(31) - 16 + dy
    for (let i = 0; i <= n; i++) {
      const far = i === n ? 0 : (i ? 26 - i * 2 : 40), span = Math.max(.16, .34 - i * .03), nx = x + far, ny = V(31) - 6 + dy
      if (s < 0) return
      if (i) { const k = s / 1.5; if (k < 1) for (const w of [1, .6]) objects.push([-1, () => art.oval(x, ny, (3 + k * 14) * w, (1.2 + k * 4.5) * w, '#e8fbff' + alpha(.55 * (1 - k)))]) }
      if (i === n) { if (s < .5) objects.push([5e3, () => { for (const d of [-1, 0, 1]) art.rect(x + d * 6 * s * 2, ny - Math.sin(s * 2 * Math.PI) * 11, 2, 3, '#dff6ff') }]); return }
      if (s < span) { const k = s / span; objects.push([5e3, () => { const a = x + far * k, b = y + (ny - y) * k - Math.sin(k * Math.PI) * (i ? 9 - i : 7); art.oval(a, b, 3, 1.7, '#4a4450'); art.oval(a, b - .5, 2, 1, '#b8b2ac') }]); return }
      s -= span; x = nx; y = ny
    }
  }
  const n = HOPS[(row.n || 0) % HOPS.length]
  throwOne(n, last - .1, 0); if (row.two) throwOne(HOPS[(row.n + 1) % HOPS.length] + 1, last - .35, 12)
}

// ---- The wind over the grass, and the valley below ----
function wind(E) {
  const { art, view: { x, y, w, h }, rows, t, objects } = E
  for (const [front, n] of fronts(x, x + w, t)) {
    // Blades bow in a silver band that travels over the lawns.
    objects.push([-1, () => {
      for (let j = Math.floor(y / T); j <= (y + h) / T; j++) for (let i = Math.floor((front - 120) / T); i <= (front + 60) / T; i++) {
        const kind = rows[j]?.[i]
        if (kind !== '.' && kind !== ',') continue
        for (let k = 0; k < 3; k++) { const a = i * T + h2(i, j, k + 20) * 22, b = j * T + 4 + h2(i, j, k + 30) * 19, p = gust(a, t); if (p > .15) { art.line(a, b, a + 3 + p * 6, b - 3 + p * 2, '#e6f5b0' + alpha(p * .75), 1.4); if (!k) art.line(a - 2, b + 2, a + 5, b + 2, '#5f8f45' + alpha(p * .5), 1) } }
      }
    }])
    objects.push([1e5, () => { for (let k = 0; k < 4; k++) { const b = y + (h2(n + 200, k, 4) * 1.1 - .05) * h, s = front - 40 + k * 23, l = 46 + h2(n + 200, k, 5) * 40; for (let i = 0; i < 9; i++) { const q = i / 9; art.line(s + q * l, b + Math.sin(q * 4 + t * 2 + k) * 4, s + (q + .12) * l, b + Math.sin((q + .11) * 4 + t * 2 + k) * 4, '#ffffff' + alpha(Math.sin(q * Math.PI) * .42), 1.3) } } }])
  }
}
function valley(E) {
  const { art, view: { x, y, h }, t, dark, objects, wet = 0 } = E
  if (x > 5 * T || y > 44 * T || y + h < 28 * T) return
  objects.push([-1.5, () => {
    // The mills of the windmill meadow, seen from above and far away, and the shadow of a cloud.
    for (const [a, b, s] of [[74, 33 * T, 1], [31, 37.5 * T, .75], [82, 40 * T, .7]]) { art.rect(a - 3 * s, b - 12 * s, 7 * s, 13 * s, '#efe6d4'); art.rect(a + 1, b - 12 * s, 3 * s, 13 * s, '#c9bba6'); art.rect(a - 4 * s, b - 15 * s, 9 * s, 4 * s, '#b96a52'); for (let i = 0; i < 4; i++) { const q = t * (1 + s * .4) + i * Math.PI / 2; art.line(a, b - 13 * s, a + Math.cos(q) * 10 * s, b - 13 * s + Math.sin(q) * 10 * s, '#fffaf0', 1.6) } if (dark > .2) { art.rect(a - 1, b - 6 * s, 2, 3, '#ffdf8a'); art.glow(a, b - 5 * s, 9, '#ffcf7a99') } }
    if (dark > .3) for (const [a, b] of [[52, 31.5 * T], [20, 34 * T], [90, 36 * T], [56, 41 * T], [38, 35.4 * T]]) { art.rect(a, b, 2, 2, '#ffdf8a'); art.glow(a, b, 5, '#ffcf7a77') }
    if (dark < .5) for (let i = 0; i < 2; i++) { const v = 29 * T + ((t * 9 + i * 190) % (17 * T)); for (const [dx, dy, r] of [[0, 0, 22], [20, 5, 15], [-18, 4, 13]]) if (v + dy < 42.5 * T) art.oval(44 + i * 9 + dx * .8, v + dy, r * .8, r * .4, '#31566a22') }
    if (wet > .1) for (let i = 0; i < 5; i++) art.oval(20 + i * 18, (30 + i * 2.7) * T + Math.sin(t * .4 + i) * 8, 26, 13, '#eef4f4' + alpha(wet * .3))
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
export const scene = E => { valley(E); puddles(E); wind(E); stones(E); fireflies(E) }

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
