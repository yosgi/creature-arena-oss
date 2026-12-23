// Geometry of merged and split couch cameras.

// Each player has half of the view. Close together, both cameras stay at the midpoint and match
// exactly; further apart, each moves towards its own player.
export function splitCamera(a, b, w, h) {
  const dx = b[0] - a[0], dy = b[1] - a[1], d = Math.hypot(dx, dy)
  if (d < 1) return { cx: a[0], cy: a[1], ux: 1, uy: 0, apart: 0 }
  const ux = dx / d, uy = dy / d
  const reach = .25 * Math.min(Math.abs(ux) > 1e-3 ? w / Math.abs(ux) : 1e9, Math.abs(uy) > 1e-3 ? h / Math.abs(uy) : 1e9)
  const k = Math.min(d / 2, reach)
  return { cx: a[0] + ux * k, cy: a[1] + uy * k, ux, uy, apart: d / 2 - reach }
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
// With several cameras, clips to this one's part: a polygon in world pixels from the camera's upper
// left corner.
export function clipTo(c,poly) {
  c.beginPath()
  poly.forEach(([u,v],i)=>i?c.lineTo(u,v):c.moveTo(u,v))
  c.closePath()
  c.clip()
}
