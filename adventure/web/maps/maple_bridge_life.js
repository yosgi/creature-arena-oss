// What moves on the houses of Maple Town: smoke, clocks, light behind the panes. Everything follows from the
// time, so two cameras in one frame agree.
import { HOUSES } from './maple_bridge_houses.js'
import { SHAFT } from './maple_bridge_tall.js'

const TAU = Math.PI * 2, INK = '#3a2c34', at = (n, m) => ((n % m) + m) % m
const hash = (n, k = 1) => { const s = Math.sin(n * 127.1 + k * 311.7) * 43758.5453; return s - Math.floor(s) }

function smoke({ art, t }, u, v, seed, k = 1, color = '240,238,232') {
  for (let i = 0; i < 4; i++) { const q = (t * .16 + i / 4 + seed * .37) % 1; art.oval(u + Math.sin(q * 4 + seed) * 5 * q + q * 13, v - q * 34, 3 + q * 7 * k, 2.4 + q * 5 * k, `rgba(${color},${.42 * (1 - q) * Math.min(1, q * 6)})`) }
}
// Warm light behind the panes. Each room has its hours: late in the night only a few still burn.
function lit({ art, c, dark, minutes }, u, v, panes, seed) {
  if (!(dark > .05)) return
  const late = minutes > 1290 || minutes < 330, old = c.globalAlpha
  c.globalAlpha = old * Math.min(1, dark * 1.3)
  panes.forEach(([x, y, w, h, shape], n) => {
    if (hash(seed + n, 5) < (late ? .72 : .14)) return
    if (shape) art.oval(u + x + w / 2, v + y + h / 2, w / 2 - 1, h / 2 - 1, '#ffd98a55')
    else { art.rect(u + x, v + y, w, h, '#ffd98a55'); art.rect(u + x, v + y + h * .45, w, h * .55, '#ffe7ac44') }
    art.glow(u + x + w / 2, v + y + h / 2, Math.max(w, h), '#ffc76a55')
  })
  c.globalAlpha = old
}
function hands({ art, minutes = 720 }, x, y, r) {
  const a = minutes / 720 * TAU - TAU / 4, b = minutes / 60 * TAU - TAU / 4
  art.line(x, y, x + Math.cos(a) * r * .55, y + Math.sin(a) * r * .55, INK, 2.2)
  art.line(x, y, x + Math.cos(b) * r * .86, y + Math.sin(b) * r * .86, INK, 1.3)
  art.oval(x, y, 1.6, 1.6, '#c8453c')
}
const LANTERNS = [[-63, -32], [-36, -32], [36, -32], [63, -32]]
// The slit of the dome stands open from dusk till dawn: 0 shut, 1 open with the telescope out.
const slit = minutes => Math.max(0, Math.min(1, minutes > 720 ? (minutes - 1070) / 30 : (330 - minutes) / 30))
const LIVE = {
  town_inn(E, u, v) { smoke(E, u + 42, v - 166, 1) },
  town_tea(E, u, v) { smoke(E, u + 30, v - 110, 3, .8) },
  town_bread(E, u, v) {
    smoke(E, u + 42, v - 124, 5, 1.2); smoke(E, u + 50, v - 124, 6.4, 1.1)
    E.art.glow(u + 53, v - 5, 14 + Math.sin(E.t * 7) * 1.6 + Math.sin(E.t * 11.3), '#ff9a4a77')
  },
  town_candy(E, u, v) { smoke(E, u + 36, v - 103, 7, .9, '246,190,210') },
  town_toy({ art, t }, u, v) {
    // The train goes once through the window, vanishes in the hill and waits there a little.
    const k = at(t * .13, 1.4), x = u - 14 - k * 33
    if (k < 1) for (const [d, w, h, color] of [[0, 6, 5, '#c8453c'], [7, 5, 4, '#e2b03c'], [13, 5, 4, '#4f8fae']]) { const q = x + d; if (q < u - 46 || q > u - 19 || q > u - 36 && q < u - 25) continue; art.rect(q, v - 15 - h, w, h, color); art.rect(q, v - 15 - h, w, 1, '#ffffff66'); art.rect(q, v - 15, w, 1, INK) }
  },
  town_star(E, u, v) {
    const { art, t, minutes } = E, k = slit(minutes)
    if (!k) return
    for (let j = 0; j < 31; j++) { const w = (4.6 - j * .06) * k; art.rect(u + 7 - w - j * .16, v - 103 - j, w * 2, 1.2, '#241f38') }
    const a = -1.02 + Math.sin(t * .05) * .12, x = u + 5, y = v - 112, long = 25 * k
    art.line(x, y, x + Math.cos(a) * long, y + Math.sin(a) * long, INK, 7); art.line(x, y, x + Math.cos(a) * long, y + Math.sin(a) * long, '#c9d0dc', 4.6)
    art.line(x + Math.cos(a) * long * .7, y + Math.sin(a) * long * .7 , x + Math.cos(a) * long * .82, y + Math.sin(a) * long * .82, '#c9a24a', 5)
    if (k === 1) art.oval(x + Math.cos(a) * (long + 1), y + Math.sin(a) * (long + 1), 2.4, 2.4, '#9fd4f0')
  },
  town_lantern({ art, dark, t }, u, v) {
    if (dark > .05) LANTERNS.forEach(([x, y], n) => { art.glow(u + x, v + y, (17 + Math.sin(t * 2.3 + n * 2) * 1.2) * Math.min(1, dark * 1.4), '#ffc25acc'); art.oval(u + x, v + y, 3, 4, '#fff0bd88') })
  },
  town_post({ art, t }, u, v) {
    // One of the letter birds comes home, sits a while and leaves again.
    const k = at(t * .045, 1), far = k < .14 ? 1 - k / .14 : k > .8 ? Math.min(1, (k - .8) / .16) : 0
    if (far >= 1) return
    const x = u + 14 + far * 150, y = v - 145 - Math.sin(far * 1.5) * 46, up = far > 0 ? Math.sin(t * 17) * 4 : 0
    art.oval(x, y, 4, 3, '#a98764'); art.oval(x - 3, y - 3, 2.4, 2.2, '#c9a47c'); art.rect(x - 7, y - 3, 2, 1, '#e58f9a')
    if (far) { art.line(x, y - 1, x + 4, y - 3 - up, '#c9a47c', 2.4); if (k > .8) { art.rect(x - 1, y + 3, 5, 4, '#fbf4e2'); art.line(x - 1, y + 3, x + 1.5, y + 5, '#c8453c', 1) } }
  },
  town_station(E, u, v) { hands(E, u, v - 90, 13); if (E.dark > .05) { E.art.glow(u, v - 90, 22 * E.dark, '#fff0c077'); E.art.glow(u, v - 60, 52 * E.dark, '#ffcf8044') } },
  town_clock(E, u, v) { hands(E, u, v - 138, 14); if (E.dark > .05) E.art.glow(u, v - 138, 24 * E.dark, '#fff3c899') },
  town_green({ art, dark }, u, v) { if (dark > .05) art.glow(u, v - 52, 62 * dark, '#c8f4c844') },
  sprout({ art, c, dark, t, minutes }, u, v) {
    // Every floor is lit alike, and goes dark at the same minute. Only the third stays on.
    if (dark > .05) for (let f = 0; f < 7; f++) {
      if ((minutes > 1290 || minutes < 330) && f !== 4) continue
      const old = c.globalAlpha
      c.globalAlpha = old * dark * .5
      art.rect(u - 49 + SHAFT, v - 194 + f * 20, 98, 13, '#eafff0')
      c.globalAlpha = old
    }
    if (dark > .05) art.oval(u + SHAFT, v - 148, 26, 24, `rgba(240,255,246,${.5 * dark})`)
    art.glow(u + 41 + SHAFT, v - 232, 5 + Math.sin(t * 1.6) * 2, '#ff8a7a99')
  },
}
export const houses = Object.fromEntries(Object.entries(HOUSES).map(([kind, h], n) => [kind, {
  paint: [...h.size, h.paint], plate: h.plate || null,
  lamps: h.lamps || (kind === 'sprout' ? [[SHAFT, -120, 92, '#d8fff0'], [0, -26, 84, '#e8fff0']] : h.panes.slice(0, 3).map(([x, y, w, q]) => [x + w / 2, y + q / 2, 34, '#ffc870'])),
  live(E, u, v) { if (kind !== 'sprout') lit(E, u, v, h.panes, n * 7); LIVE[kind]?.(E, u, v) },
}]))
