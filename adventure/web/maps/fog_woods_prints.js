// The tracks of the Hazefox, laid in wet mud so that they can be read by day, at night and in the rain. A whole
// row of them, so that whoever stands on the place to look at (fog_data.py: PRINTS) covers only one or two.
const T = 24
// Where it went, in cells: out of the wood into the stream; out of the stream again and on to the south.
export const TRACKS = {
  fog_print0: [[36.7, 13.7], [37.6, 13.1], [38.5, 12.5], [39.1, 11.9], [39.9, 11.5]],
  fog_print1: [[46.2, 34.7], [47.2, 35.1], [48.3, 35.7], [48.5, 36.8], [48.1, 38.1]],
}
const STEP = 9, SIDE = 3.4 // world pixels from print to print, and to the left and right of the way
// Every print as [x, y, along x, along y, how far beside the way], worked out once.
const walk = points => {
  const out = []
  let left = STEP / 2
  for (let n = 1; n < points.length; n++) {
    const [[a, b], [c, d]] = [points[n - 1], points[n]].map(p => p.map(v => v * T)), far = Math.hypot(c - a, d - b), u = (c - a) / far, v = (d - b) / far
    for (; left < far; left += STEP) { const s = out.length % 2 ? SIDE : -SIDE; out.push([a + u * left - v * s, b + v * left + u * s, u, v, s]) }
    left -= far
  }
  return out
}
export const PRINTS = Object.fromEntries(Object.entries(TRACKS).map(([id, way]) => [id, walk(way)]))

export function tracks({ art, trip, view, objects }) {
  for (const spot of trip?.spots || []) {
    const row = PRINTS[spot.id]
    if (!row) continue
    const [x, y] = row[row.length >> 1]
    if (x < view.x - 70 || x > view.x + view.w + 70 || y < view.y - 70 || y > view.y + view.h + 70) continue
    objects.push([-1, () => {
      // Trodden mud, hardly lighter than the ground and thin at its edge, uneven like a path nobody made.
      for (const [r, h, hue] of [[12, 6.6, '#66563e55'], [9.5, 5, '#7a684c88'], [7, 3.6, '#85725499']]) row.forEach(([a, b, u, v, s], n) =>
        art.oval(a + v * s + Math.sin(n * 2.3) * 1.6, b - u * s + Math.cos(n * 1.7) * 1.2, r + Math.sin(n * 3.1) * 1.8, h + Math.cos(n * 2.7) * .8, hue))
      row.forEach(([a, b, u, v], n) => {
        const hue = n % 4 === 3 ? '#57452f' : '#3b2c20' // three deep ones and a light one: it spares one leg
        art.oval(a, b, 2.4, 2, hue)
        for (const s of [-2.1, 0, 2.1]) { const f = s ? 2.8 : 3.8; art.oval(a + u * f - v * s, b + v * f + u * s, 1, .9, hue) }
      })
    }])
  }
}
