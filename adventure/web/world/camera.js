// Geometry of merged and split couch cameras.

// Each player has half of the view. Close together, both cameras stay at the midpoint and match
// exactly; further apart, each moves towards its own player.
export function splitCamera(a, b, w, h) {
  const dx = b[0] - a[0], dy = b[1] - a[1], d = Math.hypot(dx, dy)
  if (!d) return { cx: a[0], cy: a[1], ux: 1, uy: 0, apart: -Math.min(w, h) / 4 }
  const ux = dx / d, uy = dy / d
  const reach = .25 * Math.min(Math.abs(ux) > 1e-3 ? w / Math.abs(ux) : 1e9, Math.abs(uy) > 1e-3 ? h / Math.abs(uy) : 1e9)
  // The middle is the same number for both, or rounding could part them by half a pixel.
  if (d / 2 <= reach) return { cx: (a[0] + b[0]) / 2, cy: (a[1] + b[1]) / 2, ux, uy, apart: d / 2 - reach }
  return { cx: a[0] + ux * reach, cy: a[1] + uy * reach, ux, uy, apart: d / 2 - reach }
}
// In a hall the picture stays whole for as long as both trainers fit in it, so that no seam runs through
// whoever stands between them: their points move towards each other until one view holds both. From
// WHOLE of a view on they part, at APART they are where they are.
const WHOLE = .74, APART = .92
export function gather([a, b], w, h) {
  const q = Math.max(Math.abs(b[0] - a[0]) / w, Math.abs(b[1] - a[1]) / h)
  if (q <= .5 || q >= APART) return [a, b]
  const want = q <= WHOLE ? .499 : .5 + (q - WHOLE) / (APART - WHOLE) * (APART - .5), k = (1 - want / q) / 2
  const to = (p, o) => [p[0] + (o[0] - p[0]) * k, p[1] + (o[1] - p[1]) * k]
  return [to(a, b), to(b, a)]
}
// The half of a screen rectangle where (p - centre)·u >= off.
export function halfPlane(w, h, ux, uy, off = 0) {
  const corners = [[0, 0], [w, 0], [w, h], [0, h]], out = []
  const side = ([x, y]) => (x - w / 2) * ux + (y - h / 2) * uy - off
  corners.forEach((p, i) => {
    const q = corners[(i + 1) % 4], sp = side(p), sq = side(q)
    if (sp >= 0) out.push(p)
    if ((sp >= 0) !== (sq >= 0)) {
      const k = sp / (sp - sq)
      out.push([p[0] + (q[0] - p[0]) * k, p[1] + (q[1] - p[1]) * k])
    }
  })
  return out
}
// The two halves of the picture for the points P of both trainers: where each camera has its upper
// left corner (inside keeps it on the map), and the part of the screen that is its own, or null while
// both show the same place. centres: where a story leads them instead.
export function halves(P, w, h, inside, centres = null) {
  const cams = [splitCamera(P[0], P[1], w, h), splitCamera(P[1], P[0], w, h)], at = cams.map((k, i) => inside(...centres?.[i] || [k.cx, k.cy]))
  const same = Math.abs(at[0][0] - at[1][0]) < .01 && Math.abs(at[0][1] - at[1][1]) < .01
  const parts = cams.map((k, i) => ({ at: at[i], half: same ? null : halfPlane(w, h, -k.ux, -k.uy) }))
  return Object.assign(parts, { u: [cams[0].ux, cams[0].uy] }) // from the first trainer to the second
}
// In two halves, whoever stands before the stage of a hall (y above NEAR) also sees who is on it: their
// camera goes up to `top`, by LIFT at most and little by little as the two pictures part.
const NEAR = 236, LIFT = 64
export function lookUp(parts, P, top) {
  const [a, b] = parts.map(q => q.at), k = clamp01(Math.hypot(a[0] - b[0], a[1] - b[1]) / 60)
  const out = parts.map(({ at: [x, y], half }, i) => ({ half, at: [x, y - clamp01((NEAR - P[i][1]) / 40) * k * Math.min(LIFT, Math.max(0, y - top))] }))
  return Object.assign(out, { u: parts.u })
}
const clamp01 = v => Math.max(0, Math.min(1, v))
// With several cameras, clips to this one's part: a polygon in world pixels from the camera's upper
// left corner.
export function clipTo(c,poly) {
  c.beginPath()
  poly.forEach(([u,v],i)=>i?c.lineTo(u,v):c.moveTo(u,v))
  c.closePath()
  c.clip()
}
// How visible the line between the halves is: it comes and goes as the two cameras part and meet.
const PARTED = 40 // world pixels between them for the full line
const smooth = k => k * k * (3 - 2 * k)
// 0 while both cameras show the same place, 1 once they are well apart.
export const parted = ([a, b]) => smooth(clamp01(Math.hypot(a.at[0] - b.at[0], a.at[1] - b.at[1]) / 60))
export function seamShown(parts) {
  if (!parts?.[0].half) return 0
  const [a, b] = parts, k = Math.min(1, Math.hypot(a.at[0] - b.at[0], a.at[1] - b.at[1]) / PARTED)
  return k * k * (3 - 2 * k)
}
// The line itself, `off` pixels from the middle along the direction (ux, uy) from the first player to the
// second and across it: a thin golden thread, like the frames of the cards, between two dark edges.
const THREAD = [[6, '#10262c', .22], [3, '#173238', .8], [1, '#ffe5a5', .62]]
export function drawSeam(c, w, h, ux, uy, shown, off = 0) {
  if (!shown) return
  const far = Math.hypot(w, h) + 4, x = w / 2 + ux * off, y = h / 2 + uy * off
  c.save()
  c.lineCap = 'butt'
  for (const [wide, color, alpha] of THREAD) {
    c.globalAlpha = alpha * shown
    c.strokeStyle = color
    c.lineWidth = wide
    c.beginPath()
    c.moveTo(x - uy * far, y + ux * far)
    c.lineTo(x + uy * far, y - ux * far)
    c.stroke()
  }
  c.restore()
}
