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
// The half of a screen rectangle where (p - centre)·u >= 0.
export function halfPlane(w, h, ux, uy) {
  const corners = [[0, 0], [w, 0], [w, h], [0, h]], out = []
  const side = ([x, y]) => (x - w / 2) * ux + (y - h / 2) * uy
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
// both show the same place.
export function halves(P, w, h, inside) {
  const cams = [splitCamera(P[0], P[1], w, h), splitCamera(P[1], P[0], w, h)], at = cams.map(k => inside(k.cx, k.cy))
  const same = Math.abs(at[0][0] - at[1][0]) < .01 && Math.abs(at[0][1] - at[1][1]) < .01
  return cams.map((k, i) => ({ at: at[i], half: same ? null : halfPlane(w, h, -k.ux, -k.uy) }))
}
// With several cameras, clips to this one's part: a polygon in world pixels from the camera's upper
// left corner.
export function clipTo(c,poly) {
  c.beginPath()
  poly.forEach(([u,v],i)=>i?c.lineTo(u,v):c.moveTo(u,v))
  c.closePath()
  c.clip()
}
