// What moves in Red Rock Valley apart from the village (web/valley.js): glow and sparks over the river of fire, steam
// at the springs, vents that puff in turn, and the things one can use. The state comes from the server
// (activities/valley_play.py); everything else follows from the clock, so two cameras agree.
import { JAR, LAYER } from './red_rock_valley_props.js'

const T = 24, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v)), hash = (n, k = 1) => { const s = Math.sin(n * 127.1 + k * 311.7) * 43758.5453; return s - Math.floor(s) }
const seen = ({ view: { x, y, w, h } }, u, v, m = 90) => u > x - m && u < x + w + m && v > y - m && v < y + h + m
const cloud = (art, x, y, r, a) => a > .01 && art.oval(x, y, r, r * .72, `rgba(255,244,232,${a.toFixed(3)})`)
// A plume of steam: `n` puffs that rise and spread.
function steam({ art, t }, u, v, n, high, wide, power = 1, seed = 0) {
  for (let k = 0; k < n; k++) { const q = (t * (.16 + hash(k, seed) * .06) + k / n) % 1; cloud(art, u + (hash(k, seed + 3) - .5) * wide + Math.sin(q * 5 + k) * 4 + q * 6, v - q * high, 3 + q * 9, Math.sin(q * Math.PI) * .3 * power) }
}

export const live = {
  // The basket hangs from the arm, goes down into the spring, and comes up with eggs.
  rv_basket(E, u, v) {
    const { art, t, row } = E, r = row('rr_boil'), ago = r?.ago ?? 99, down = r?.down !== undefined
    const k = down ? clamp(r.down * 1.8) : clamp(1 - ago * 1.8), sway = down ? 0 : Math.sin(t * 1.3) * 1.5, x = u + 30 + sway, y = v - 24 + k * 34
    art.rect(u + 29, v - 42, 1, y - v + 36, '#e6d3a8')
    if (y < v + 4) { art.oval(x, y, 9, 6, '#4a2c22'); art.oval(x, y - 1, 8, 5, '#b98a50'); art.oval(x, y - 3, 7, 3, '#7d5238') }
    else { const w = 1 + Math.sin(t * 7) * .1; art.oval(x, v + 10, 11 * w, 4, '#d8f4ec'); art.oval(x, v + 10, 7 * w, 2.4, '#8fc9c4'); for (let i = 0; i < 4; i++) { const q = (t * 1.4 + i / 4) % 1; art.oval(x - 7 + i * 5, v + 11 - q * 4, 1.6, 1.3, '#f4fffa') } }
    // Two eggs on the way out of the basket: runny, just right, or burst.
    if (!down && r?.egg !== undefined && ago < 5) for (const s of [-4, 4]) {
      const a = clamp(ago * 1.4 - .4), h = y - 5 - Math.sin(a * Math.PI) * 10
      art.oval(x + s, h, 4, 5, '#5a3a34'); art.oval(x + s, h, 3.2, 4.2, '#fff6e6'); if (r.egg !== 0) art.oval(x + s, h + .5, 1.8, 1.8, '#ffb52e'); else art.oval(x + s, h + 2, 2.6, 1.6, '#ffd98a')
      if (r.egg === 2) { art.rect(x + s - 2, h - 3, 4, 1, '#8a5a48'); art.rect(x + s, h - 3, 1, 4, '#8a5a48') }
      cloud(art, x + s, h - 9 - (t * 9 + s) % 8, 3, .4)
    }
  },
  rv_toy(E, u, v) {
    const { c, t, row } = E, r = row('rr_toy'), up = r?.n, ago = r?.ago ?? 99
    c.save(); c.translate(u, v + 1); if (up) c.rotate(Math.sin(t * 5) * .16 * clamp(1 - ago / 4)); E.sprite('rv_horse', up ? 1 : 0, 0, 0); c.restore()
  },
  // The wheel jerks a little on, further when two push, and dust and dry weed fall from it.
  rv_mill(E, u, v) {
    const { art, t, row } = E, r = row('rr_wheel'), ago = r?.ago ?? 99, n = r?.n ?? -1, far = r?.two ? Math.PI : .5
    const turn = (n + 1) * .5 + (ago < 2 ? -far * (1 - clamp(ago / 1.6)) ** 2 : 0) + Math.sin(t * .8) * .01
    const y = v - 38, at = (a, q) => [u + Math.cos(a) * q, y + Math.sin(a) * q]
    for (let k = 0; k < 24; k++) { const a = turn + k * Math.PI / 12, [p, q] = at(a, 28), [x, z] = at(a + Math.PI / 12, 28); art.line(p, q, x, z, '#3d2a28', 5); art.line(p, q, x, z, Math.sin(a) < 0 ? '#b78a62' : '#8d6448', 3) }
    for (let k = 0; k < 8; k++) { const a = turn + k * Math.PI / 4, [x, z] = at(a, 28); art.line(u, y, x, z, '#3d2a28', 3.4); art.line(u, y, x, z, '#9a7050', 1.8); const [p, q] = at(a + .16, 32); art.rect(p - 5, q - 4, 10, 7, '#3d2a28'); art.rect(p - 4, q - 3, 8, 5, k % 3 ? '#a87b56' : '#c49a6e') }
    art.oval(u, y, 4, 4, '#3d2a28'); art.oval(u, y, 2.6, 2.6, '#6d7480')
    if (ago < 2.4) for (let k = 0; k < (r?.two ? 34 : 12); k++) { const q = clamp(ago * .6 + hash(k, n + 2) * .2), z = y - 20 + hash(k, 5) * 30 + q * q * 48; if (z < v + 4) art.rect(u - 30 + hash(k, 7) * 60, z, k % 3 ? 1 : 3, 2, k % 3 ? '#e0b48c' : '#8f8a4a') }
  },
  rv_vent(E, u, v) {
    const { art, t, row } = E, r = row('rr_vent'), ago = r?.ago ?? 99
    art.glow(u, v - 4, 20 + Math.sin(t * 3) * 2, '#ff8a3a55'); steam(E, u, v - 6, 5, 40, 8, 1, 3)
    if (ago < 1.6) { art.oval(u + Math.sin(ago * 40) * .8, v - 6, 5, 3, '#7a3444'); return }
    // Out it jumps, with sparks.
    const n = r?.two || r?.n % 3 === 2 ? 2 : 1, q = (ago - 1.6) / .9
    if (q < 1) { for (let k = 0; k < n; k++) { const s = n > 1 ? (k ? 1 : -1) : 1, x = u + s * q * 17, y = v - 7 - Math.sin(q * Math.PI) * 42 + q * 22; art.oval(x, y, 6, 4, '#3a1a24'); art.oval(x, y, 5, 3, '#b0566a'); art.oval(x - 1, y - 1, 2, 1, '#f0b05a') } for (let k = 0; k < 12; k++) art.rect(u + (hash(k, 3) - .5) * 40 * q, v - 8 - hash(k, 4) * 46 * q, 2, 2, k % 2 ? '#ffd25e' : '#ff7a35') }
  },
  // Two bottles on a board: what each trainer has filled in stays, and the last spoonful runs in.
  rv_shelf(E, u, v) {
    const { art, row } = E, r = row('rr_sand'), jars = r?.jars || ['', ''], ago = r?.ago ?? 99
    for (const [n, x] of [JAR[0], JAR[2]].entries()) {
      const a = u + x, b = v - 22
      art.rect(a - 6, b - 21, 13, 22, '#4a3a40'); art.rect(a - 5, b - 20, 11, 20, '#dcece6'); art.rect(a - 3, b - 24, 7, 4, '#4a3a40'); if (jars[n].length >= 5) art.rect(a - 2, b - 24, 5, 3, '#c79a5c')
      ;[...jars[n]].forEach((k, i, all) => { const h = i === all.length - 1 && ago < .8 ? 4 * ago / .8 : 4; art.rect(a - 5, b - 4 - i * 4 + (4 - h), 11, h, LAYER[k]); art.rect(a - 5 + (i * 3) % 6, b - 4 - i * 4 + (4 - h), 3, 1, '#ffffff44') })
      art.rect(a - 4, b - 19, 2, 16, '#ffffff77')
    }
  },
  // The struck stone lights up and rings out in thin arcs.
  rv_lith({ art, row }, u, v) {
    const r = row('rr_lith'), ago = r?.ago ?? 99
    if (r?.k === undefined || ago > 1.6) return
    for (const k of r.two ? [r.k, (r.k + 2) % 5] : [r.k]) { const x = u + k * 24, h = 33 - k * 4, a = 1 - ago / 1.6; art.rect(x - 7, v - h, 15, h, `rgba(255,236,180,${(a * .6).toFixed(2)})`); art.glow(x, v - h / 2, 26, '#ffdf9a55'); for (let i = 0; i < 3; i++) { const q = ago * 26 + i * 6; art.rect(x - q / 2, v - h - 5 - q * .7, q, 1, `rgba(255,240,200,${(a * .7).toFixed(2)})`) } }
  },
  rv_scarepost(E, u, v) {
    const { c, t, row } = E, r = row('rr_row'), n = r?.n || 0, ago = r?.ago ?? 99
    c.save(); c.translate(u, v); c.rotate(Math.sin(t * 1.1) * .012 + (ago < .8 ? Math.sin(ago * 22) * .06 * (1 - ago / .8) : 0)); E.sprite('rv_scare', n, 0, 0); c.restore()
  },
  rv_fire({ art, t, wet }, u, v) {
    if (wet > .4) return
    for (let k = 0; k < 7; k++) { const q = (t * (1.1 + k * .08) + k * .37) % 1; art.rect(u - 5 + k * 1.6 - 1, v - 3 - q * 11, Math.max(1, 4 * (1 - q)), Math.max(1, 5 * (1 - q)), q < .35 ? '#ffe08a' : q < .7 ? '#ff9a3c' : '#e0542a') }
    art.glow(u, v - 8, 34 + Math.sin(t * 9) * 2, '#ffae5c55'); for (let k = 0; k < 3; k++) { const q = (t * .3 + k / 3) % 1; cloud(art, u + Math.sin(q * 5 + k) * 4, v - 24 - q * 26, 2 + q * 5, .4 * (1 - q)) }
  },
  rv_tree({ art, t }, u, v) { for (let k = 0; k < 7; k++) { const q = (t * .09 + hash(k, 8)) % 1, x = u - 48 + hash(k, 9) * 96 + Math.sin(q * 12 + k) * 7; art.rect(x, v - 74 + q * 78, 3, 2, k % 3 ? '#e0655a' : '#ffb39a') } },
}

// ---- The river of fire ----
// Points in the open middle, found once: bright streaks drift west there, bubbles burst, and the glow is laid on.
let river = null
function flow(rows) {
  if (river?.rows === rows) return river.at
  const at = [], hot = (i, j) => rows[j]?.[i] === '~'
  rows.forEach((line, j) => [...line].forEach((c, i) => c === '~' && at.push([i, j, hot(i - 1, j) && hot(i + 1, j) && hot(i, j - 1) && hot(i, j + 1)])))
  river = { rows, at }
  return at
}
const PRINTS = [[48, 17], [49, 18], [51, 18], [52, 20], [54, 19], [55, 18], [54, 16], [50, 20]]
const VENTS = [[48, 28], [56, 26], [57, 30]], SLAB = [[-22, -30], [24, -30]]
export function scene(E) {
  const { art, t, dark, wet, rows, view, objects, rest, o } = E, hot = flow(rows)
  const near = hot.filter(([i, j]) => seen(E, U(i), V(j), 60))
  if (near.length) objects.push([-3, () => {
    for (const [i, j, mid] of near) {
      const n = i * 7 + j * 31, x = i * T, y = j * T
      if (mid && hash(n, 2) < .55) { const q = (t * .07 + hash(n, 3)) % 1, a = Math.sin(q * Math.PI) * .55; art.rect(x + 24 - q * 34, y + 4 + hash(n, 4) * 16, 9 + hash(n, 5) * 9, 2, `rgba(255,232,150,${a.toFixed(2)})`) }
      if (hash(n, 6) < .09) { const q = (t * .35 + hash(n, 7)) % 1, r = q < .7 ? q * 7 : 5 + (q - .7) * 18; if (q < .7) { art.oval(x + 12, y + 12, r, r * .7, '#ff9a3c'); art.oval(x + 11, y + 11, r * .5, r * .35, '#ffe9a0') } else for (let k = 0; k < 5; k++) art.rect(x + 12 + Math.cos(k * 1.26) * r, y + 10 + Math.sin(k * 1.26) * r * .6 - (q - .7) * 12, 2, 2, '#ffd25e') }
    }
  }], [8e4, () => {
    for (const [i, j, mid] of near) {
      const n = i * 7 + j * 31, x = U(i), y = V(j) - 9
      if (hash(n, 11) < .16) { const q = (t * (.12 + hash(n, 12) * .1) + hash(n, 13)) % 1; art.rect(x + Math.sin(q * 8 + n) * 8, y - q * 52, q < .5 ? 2 : 1, q < .5 ? 2 : 1, `rgba(255,${170 + (hash(n, 14) * 60 | 0)},90,${(1 - q).toFixed(2)})`) }
      if (wet > .1 && mid && hash(n, 15) < .3) steam(E, x, y, 2, 34, 14, wet * 1.6, n)
    }
  }])
  // At night the fire lights its banks: a few broad lights rather than one for each cell.
  if (dark > .05) for (const [i, j, mid] of near) if (mid && i % 4 === 1 && j % 3 === 1) E.shine?.push({ x: U(i), y: V(j) - 9, r: 92, color: '#ff7a32', glow: .32 * dark })
  // Steam over the springs, thicker in the cool of the night.
  for (const [i, j, w, k] of [[25, 43, 60, 1], [37, 42, 80, 2], [42, 43, 70, 4]]) if (seen(E, U(i), V(j), 110)) objects.push([V(j) + 30, () => steam(E, U(i), V(j), 9, 54, w, .8 + dark * .5, k)])
  // The vents on the east slope blow one after the other.
  VENTS.forEach(([i, j], n) => {
    const u = U(i), v = V(j) - 6, q = (t + n * 11) % 33
    if (!seen(E, u, v)) return
    objects.push([-2, () => { art.oval(u, v, 9, 4, '#5a2f2c'); art.oval(u, v, 6, 2.4, '#2a1418'); art.oval(u, v, 3, 1.2, `rgba(255,140,60,${(.5 + Math.sin(t * 3 + n) * .3).toFixed(2)})`) }])
    if (q < 5) objects.push([v + 6, () => { for (let k = 0; k < 14; k++) { const s = clamp(q / 5 * 1.7 - hash(k, n) * .7); if (s > 0 && s < 1) cloud(art, u + (hash(k, 21) - .5) * 20 * s, v - s * 62, 3 + s * 9, .5 * (1 - s)) } }])
  })
  // Big footprints that burnt themselves into the round place in the river.
  for (const [n, [i, j]] of PRINTS.entries()) { const u = U(i), v = V(j) - 6; if (seen(E, u, v, 20)) objects.push([-2.5, () => { art.oval(u, v, 6, 4, '#7a3a2c88'); for (let k = -1; k < 2; k++) art.oval(u + k * 5, v - 5 - (k ? 0 : 1), 2, 1.8, '#7a3a2c88'); if (Math.sin(t * 1.3 + n) > .3) art.oval(u, v, 3, 1.6, '#ff8a3a55') }]) }
  // Whoever lay on the slab leaves a cool shape that slowly warms up again.
  const lying = rest.map(r => r && r[5] === 'rr_slab')
  SLAB.forEach(([dx, dy], n) => {
    o.cool ||= [-99, -99]; const x = U(38) + dx, y = V(21) - 9 + dy
    if (rest.some((r, k) => lying[k] && Math.abs(r[0] - x) < 12)) o.cool[n] = t
    const a = clamp(1 - (t - o.cool[n]) / 14)
    if (a > 0 && t >= o.cool[n]) objects.push([-2, () => { art.oval(x, y + 1, 19, 7, `rgba(66,58,78,${(a * .45).toFixed(2)})`); art.oval(x - 14, y, 6, 5, `rgba(66,58,78,${(a * .35).toFixed(2)})`) }])
  })
  if (seen(E, U(38), V(19), 100)) objects.push([V(20), () => steam(E, U(38), V(20), 5, 44, 110, .55 + wet, 9)])
}
