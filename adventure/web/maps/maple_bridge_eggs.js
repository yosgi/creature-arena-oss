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
export default { 'maple_rogues.money': money, 'maple_dark_train.lamp': () => {} }
