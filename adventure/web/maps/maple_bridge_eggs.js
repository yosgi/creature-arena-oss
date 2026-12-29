// Things of the easter eggs of Maple Town (server/stories/maple_eggs.py): the coins on the stall, and the one lamp
// on the roof of the engine under which the stars come out again.
const COINS = [[-7, 0], [-2, -2], [3, 1], [8, -1], [0, 3]]
const money = ({ c }, x, y) => {
  for (const [dx, dy] of COINS) {
    c.fillStyle = '#6a4218'; c.fillRect(x + dx - 2, y + dy - 15, 5, 4)
    c.fillStyle = '#f2c14a'; c.fillRect(x + dx - 1, y + dy - 15, 3, 3)
    c.fillStyle = '#fff0b0'; c.fillRect(x + dx - 1, y + dy - 15, 1, 1)
  }
}
// Stars in the river on both sides of the bridge; each has its own beat.
const STARS = Array.from({ length: 70 }, (_, n) => {
  const a = Math.sin(n * 127.1) * 43758.5, b = Math.sin(n * 311.7) * 24634.6
  return [(a - Math.floor(a)) * 3.4 - 1.2, (b - Math.floor(b)) * 22 - 10, n]
})
export const lampOn = trip => (trip?.eggs?.props || []).some(([key, , , state]) => key === 'maple_dark_train.lamp' && state)
let since = 0
// town.js draws it after the night tint, at the place of the engine (x, y): in the dark the stars are brighter than all else.
export function starsOut(art, c, x, y, now) {
  if (now - since > 80 || now < since) since = now
  const come = Math.min(1, (now - since) / 5), u = x + 11, v = y - 66
  art.glow(u, v, 40, '#ffd68a77')
  c.fillStyle = '#4a3320'; c.fillRect(u - 4, v - 5, 8, 10)
  c.fillStyle = '#ffdf8e'; c.fillRect(u - 3, v - 4, 6, 8)
  c.fillStyle = '#fff8dc'; c.fillRect(u - 1, v - 2, 2, 4)
  for (const [i, j, n] of STARS) {
    if (n / STARS.length > come || Math.abs(j) < 2.6) continue
    const k = .55 + .45 * Math.sin(now * (1 + n % 5 * .3) + n), px = Math.round(x + i * 24), py = Math.round(y + j * 24)
    if (k < .15) continue
    c.globalAlpha = k
    c.fillStyle = n % 4 ? '#f4f7ff' : '#ffe9b0'
    c.fillRect(px, py, 2, 2)
    if (n % 3 === 0) { c.globalAlpha = k * .6; c.fillRect(px - 2, py, 6, 1); c.fillRect(px, py - 2, 1, 6) }
  }
  c.globalAlpha = 1
}
// What comes to the end of the conveyor. Each new thing rides in on the belt and drops into the mouth.
let food = '', came = 0
function tasting({ art, t }, x, y, state) {
  if (state !== food || t < came) { food = state; came = t }
  const q = (t - came) / 1.4
  if (!state || q > 1) return
  const u = Math.round(x - 44 + q * 74), v = y - 36 + (q > .8 ? (q - .8) * 60 : 0)
  if (state === 'carrot') { art.oval(u, v, 6, 3.6, '#7a3f1c'); art.oval(u, v, 5, 2.7, '#f08a3c'); art.rect(u - 8, v - 2, 4, 3, '#5f9a4a') }
  if (state === 'rice') { art.oval(u, v - 1, 6, 5, '#5a4a48'); art.oval(u, v - 1, 5, 4, '#fffaf0'); art.rect(u - 3, v, 6, 4, '#33495e') }
  if (state === 'leaf') { art.oval(u, v, 6, 3, '#6a2a1c'); art.oval(u, v, 5, 2.2, '#d9532f'); art.line(u + 4, v, u + 8, v - 2, '#6a2a1c', 1) }
}
// The badge of the taster, pinned to the end of the counter until the next morning.
function badge({ art }, x, y) { art.rect(x - 8, y - 17, 17, 13, '#5a4a48'); art.rect(x - 7, y - 16, 15, 11, '#fffaf0'); art.rect(x - 1, y - 18, 3, 3, '#e2563f'); art.rect(x - 5, y - 13, 10, 1, '#7a6a68'); art.rect(x - 5, y - 10, 7, 1, '#7a6a68'); art.oval(x + 5, y - 9, 1.6, 1.6, '#4f8f92') }
// The same paper on the round belly of the taster itself, who faces the picture.
function pinned({ art }, x, y) { const v = y - 40; art.rect(x - 6, v, 12, 9, '#5a4a48'); art.rect(x - 5, v + 1, 10, 7, '#fffaf0'); art.rect(x - 1, v - 1, 2, 2, '#e2563f'); art.rect(x - 3, v + 3, 6, 1, '#7a6a68'); art.rect(x - 3, v + 5, 4, 1, '#7a6a68') }
// A small print of a nose on the glass of the photo.
function nose({ art, t }, x, y) { const k = .5 + .2 * Math.sin(t * 1.4); art.oval(x + 3, y - 44, 2.6, 2, `rgba(255,255,255,${k})`); art.oval(x + 3, y - 47.5, 1.2, 1, `rgba(255,255,255,${k * .8})`) }
export default { 'maple_rogues.money': money, 'maple_dark_train.lamp': () => {}, 'maple_taster.food': tasting, 'maple_taster.note': badge, 'maple_taster.belly': pinned, 'sprout_nose.mark': nose }
