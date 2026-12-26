// What moves at Starfall Lake: windows that answer a knock, smoke over the hut, light in the panes.
import { clamp } from './pix.js'

// The windows of the divided house, from the ground in the middle: [x, y, width, height], and who looks out.
const HALVES = { lake_halves_blue: [-28, -33, 14, 12, '#d9d2c8', '#5f8fb0'], lake_halves_red: [14, -31, 14, 12, '#8d8780', '#b96a56'] }
// After a knock somebody comes to the window, looks left and right, and goes again.
function answer({ art, c, t, row }, u, v) {
  for (const [id, [x, y, w, h, hair, curtain]] of Object.entries(HALVES)) {
    const ago = (row(id)?.ago ?? 99) - .5
    if (ago < 0 || ago > 4.4) continue
    const up = clamp(Math.min(ago * 3, (4.2 - ago) * 3), 0, 1), a = u + x + w / 2, b = v + y + h + 9 - up * 11, look = Math.sin(t * 2.2) * 1.4
    c.save(); c.beginPath(); c.rect(u + x, v + y, w, h); c.clip()
    art.rect(u + x, v + y, w, h, '#ffe2a0'); art.oval(a, b - 3, 5.5, 6, hair); art.oval(a, b - 2, 4, 4.4, '#e9bf98'); art.rect(a - 4, b - 7, 8, 2, hair)
    if (t % 2.1 > .12) { art.rect(a - 3 + look, b - 3, 1.5, 2, '#3a2a30'); art.rect(a + 1.5 + look, b - 3, 1.5, 2, '#3a2a30') }
    art.rect(a - 3, b, 6, 1.5, hair); art.rect(u + x, v + y, 2, h, curtain); art.rect(u + x + w - 2, v + y, 2, h, curtain)
    c.restore()
  }
}
const panes = (E, u, v, list) => { if (E.dark > .05) for (const [x, y, w, h] of list) { E.c.save(); E.c.globalAlpha *= Math.min(1, E.dark); E.art.rect(u + x, v + y, w, h, '#ffd98a'); E.art.rect(u + x + (w >> 1), v + y, 1, h, '#8a6a4a'); E.c.restore() } }
function smoke({ art, t }, u, v) {
  for (let n = 0; n < 5; n++) { const k = (t * .16 + n / 5) % 1; art.oval(u + Math.sin(k * 5 + n) * 4 + k * 9, v - k * 34, 2 + k * 4, 2 + k * 3, `rgba(242,239,230,${(.42 * (1 - k)).toFixed(2)})`) }
}
export const live = {
  // The glass is clear by day; the flame in it is lit with the light of the lamp.
  sl_lamp({ art, t, dark }, u, v) {
    if (dark < .05) return
    const k = Math.min(1, dark)
    art.oval(u + 14, v - 38, 5, 5.5, `rgba(255,232,170,${(.92 * k).toFixed(2)})`); art.rect(u + 13, v - 42 - Math.sin(t * 7 + u), 2, 7, '#fffbe6'); art.glow(u + 14, v - 38, 17 + Math.sin(t * 5 + u), '#ffd98a55')
  },
  sl_hut(E, u, v) { panes(E, u, v, [[27, -31, 11, 10]]); smoke(E, u, v - 116) },
  sl_halves(E, u, v) { panes(E, u, v, Object.values(HALVES)); answer(E, u, v) },
  sl_star(E, u, v) { panes(E, u, v, [[-24, -25, 9, 9]]) },
}
