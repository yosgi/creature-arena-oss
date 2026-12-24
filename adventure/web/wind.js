// The breeze of a fair day over open country and the coast: grass leans and shines as a gust runs
// over it, a leaf tumbles along, and now and then a soft curl shows where it goes. Never strokes all
// over the screen, which would read as rain.
//
// Everything has a place in the world and follows from the time, so two cameras show the same gust.
const TAU = Math.PI * 2
const hash = (a, b = 0) => { const v = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return v - Math.floor(v) }

/* How strongly it blows here, 0-1: broad fronts that travel to the right. */
export function gustAt(x, y, t) {
  const k = Math.sin(x * .009 - t * .95 + Math.sin(y * .011) * .9) * .62 + Math.sin(x * .0037 - t * .41 + y * .004) * .38
  return k > 0 ? k * k : 0
}
// A curl is a gently waving line whose head rolls up. s runs from 0 to 1 along it.
const LONG = 74
export function curlPoint(s) {
  if (s < .62) { const k = s / .62; return [k * LONG, Math.sin(k * 2.6) * -5] }
  const k = (s - .62) / .38, a = Math.PI / 2 - k * TAU * .86, r = 8 * (1 - k * .55)
  return [LONG + Math.cos(a) * r, -5 * Math.sin(2.6) - 8 + Math.sin(a) * r]
}
const PATH = Array.from({ length: 41 }, (_, i) => curlPoint(i / 40))

// Drawn where the look has spray or wind. blow: a map's own gusts in place of the ones above.
export function draw(c, rows, look, view, env, t, low = false, blow = gustAt) {
  const calm = 1 - Math.min(1, (env?.wet || 0) * 3.4)
  if (look.particles !== 'spray' && !look.wind || calm <= .02) return
  const { x, y, w, h } = view, day = 1 - .55 * (env?.night || 0)
  c.save()
  // Grass: the tips of a few blades in every cell, leaning with the gust.
  c.fillStyle = '#f3ffd2'
  c.globalAlpha = .5 * calm * day
  c.beginPath()
  if (!low) for (let j = Math.max(0, Math.floor(y / 24)); j <= (y + h) / 24; j++) for (let i = Math.max(0, Math.floor(x / 24)); i <= (x + w) / 24; i++) {
    const k = rows[j]?.[i]
    if (k !== ',' && !(k === '.' && look.tufts)) continue
    const p = hash(i, j)
    if (p > (k === ',' ? .62 : .3)) continue
    const u = i * 24 + 3 + Math.floor(p * 97 % 17), v = j * 24 + 6 + Math.floor(p * 313 % 15), g = blow(u, v, t)
    if (g < .12) continue
    const lean = Math.round(g * 3)
    c.rect(u + lean, v - 3, 2, 1); c.rect(u + (lean >> 1), v - 2, 1, 1)
    if (g > .4) { c.rect(u + 5 + lean, v, 2, 1); c.rect(u + 5 + (lean >> 1), v + 1, 1, 1) }
  }
  c.fill()
  // Curls and leaves: at most one of each in a field of 340 x 260, at its own time.
  c.lineCap = 'round'; c.lineJoin = 'round'
  for (let j = Math.floor((y - 60) / 260); j <= (y + h) / 260; j++) for (let i = Math.floor((x - 160) / 340); i <= (x + w + 60) / 340; i++) {
    const seed = i * 31 + j * 57, turn = t / 8.5 + hash(seed, 1) * 9, n = Math.floor(turn), q = (turn - n) / .3
    if (q < 1 && hash(seed, n) < .55) {
      const u = i * 340 + hash(seed + 3, n) * 210 + q * 34, v = j * 260 + 30 + hash(seed + 5, n) * 200
      const to = Math.floor(Math.min(1, q * 1.6) * 40), from = Math.floor(Math.max(0, q * 1.5 - .5) * 40)
      if (to - from > 1) {
        c.strokeStyle = '#ffffff'
        c.beginPath()
        for (let k = from; k <= to; k++) c.lineTo(u + PATH[k][0], v + PATH[k][1])
        const a = Math.sin(q * Math.PI) * calm * day
        c.globalAlpha = .16 * a; c.lineWidth = 3; c.stroke()
        c.globalAlpha = .5 * a; c.lineWidth = 1; c.stroke()
      }
    }
    const f = t / 11 + hash(seed, 7), m = Math.floor(f), s = f - m
    if (look.detail === 'shells' || hash(seed, m + 40) > .6) continue
    const u = i * 340 - 60 + s * 460, v = j * 260 + 20 + hash(seed + 9, m) * 220 + Math.sin(s * 19) * 7 + s * 26
    c.globalAlpha = Math.min(1, s * 8, (1 - s) * 8) * calm
    c.fillStyle = ['#8fae4a', '#c9a24a', '#a9c25c'][Math.floor(hash(seed, m) * 3)]
    if (Math.sin(t * 7 + seed) > 0) c.fillRect(Math.round(u), Math.round(v), 3, 2)
    else c.fillRect(Math.round(u), Math.round(v), 2, 3)
  }
  c.restore()
}
