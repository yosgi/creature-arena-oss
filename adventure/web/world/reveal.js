// A trainer behind a house or a tree: the picture stays whole and only a soft spot around them lets
// them show through, with everything in front of them, such as a fence before the house. It opens
// only when painted pixels really cover the body.
const CELL = 4 // px of the world per entry of a mask
const W = 60, H = 72, FEET = 58 // the spot, and how far its upper edge is above the feet
const OPEN = .35, STAY = .18, SHOWS = .72

// ---- Masks ----
const masks = new WeakMap()
let small = null
export function maskOf(img, w, h) {
  const old = masks.get(img)
  if (old) return old
  const cols = Math.ceil(w / CELL), rows = Math.ceil(h / CELL)
  small ||= document.createElement('canvas').getContext('2d', { willReadFrequently: true })
  if (small.canvas.width < cols || small.canvas.height < rows) { small.canvas.width = Math.max(cols, small.canvas.width); small.canvas.height = Math.max(rows, small.canvas.height) }
  small.clearRect(0, 0, cols, rows)
  small.drawImage(img, 0, 0, cols, rows)
  const data = small.getImageData(0, 0, cols, rows).data, solid = new Uint8Array(cols * rows)
  for (let i = 0; i < solid.length; i++) solid[i] = data[i * 4 + 3] > 150 ? 1 : 0
  const out = { cols, rows, solid }
  masks.set(img, out)
  return out
}
// front: { v, left, top, w, h, mask } of everything drawn; a missing mask means a full rectangle.
// Returns the share of the body at (x, y), the feet, that is covered, and the first and last v.
export function covered(x, y, front, body = 24) {
  const near = front.filter(q => q.v > y && q.left < x + 8 && q.left + q.w > x - 8 && q.top < y && q.top + q.h > y - body)
  if (!near.length) return { share: 0 }
  const used = new Set()
  let hit = 0, all = 0
  for (let u = -6; u <= 6; u += 3) for (let v = 3; v <= body; v += 3.5) {
    all++
    let any = false
    for (const q of near) {
      const i = Math.floor((x + u - q.left) / CELL), j = Math.floor((y - v - q.top) / CELL), m = q.mask
      if (m ? i >= 0 && j >= 0 && i < m.cols && j < m.rows && m.solid[j * m.cols + i] : x + u >= q.left && x + u < q.left + q.w && y - v >= q.top && y - v < q.top + q.h) { any = true; used.add(q) }
    }
    if (any) hit++
  }
  const vs = [...used].map(q => q.v)
  return { share: hit / all, first: Math.min(...vs), last: Math.max(...vs) }
}

// ---- The spot ----
let stamp = null
const pads = [], states = new Map()
function soft() {
  if (stamp) return stamp
  const g = document.createElement('canvas').getContext('2d')
  g.canvas.width = W; g.canvas.height = H
  const r = g.createRadialGradient(0, 0, 0, 0, 0, 1)
  r.addColorStop(0, '#000'); r.addColorStop(.62, '#000'); r.addColorStop(1, '#0000')
  g.translate(W / 2, H / 2); g.scale(W / 2, H / 2)
  g.fillStyle = r; g.fillRect(-1, -1, 2, 2)
  return stamp = g.canvas
}
function take(c, n, x, y, big) {
  const m = c.getTransform(), g = pads[n] ||= document.createElement('canvas').getContext('2d'), w = Math.round(W * big * m.a), h = Math.round(H * big * m.d)
  if (g.canvas.width < w || g.canvas.height < h) { g.canvas.width = w; g.canvas.height = h }
  const px = Math.round(x * m.a + m.e), py = Math.round(y * m.d + m.f), l = Math.max(0, px), t = Math.max(0, py), r = Math.min(c.canvas.width, px + w), b = Math.min(c.canvas.height, py + h)
  g.globalCompositeOperation = 'source-over'
  g.clearRect(0, 0, g.canvas.width, g.canvas.height)
  if (r <= l || b <= t) return null
  g.drawImage(c.canvas, l, t, r - l, b - t, l - px, t - py, r - l, b - t)
  g.globalCompositeOperation = 'destination-in'
  g.drawImage(soft(), 0, 0, w, h)
  return [g.canvas, w, h, px, py]
}
// Per view. front(v, img, left, top, w, h) for every sprite somebody may stand behind (img null: a
// full rectangle); then add(c, objects, people): people are [x, y feet, key, big];
// big: how many times the room of a trainer on foot they take, such as on a horse.
export function begin(view, t) {
  const list = []
  return {
    front(v, img, left, top, w, h) {
      if (left < view.x + view.w && left + w > view.x && top < view.y + view.h && top + h > view.y) list.push({ v, img, left, top, w, h })
    },
    add(c, objects, people) {
      people.forEach(([x, y, key, big = 1], n) => {
        const near = list.filter(q => q.v > y && Math.abs(q.left + q.w / 2 - x) < q.w / 2 + 8 && q.top < y)
        for (const q of near) if (q.img) q.mask ||= maskOf(q.img, q.w, q.h)
        const s = states.get(key) || { k: 0, t, on: false }, is = covered(x, y, near, 24 * big)
        const dt = Math.max(0, Math.min(.1, t - s.t))
        s.on = is.share >= (s.on ? STAY : OPEN)
        s.k = Math.max(0, Math.min(1, s.k + (s.on ? dt : -dt) / .18))
        s.t = t
        states.set(key, s)
        if (!s.k || !is.share) return
        let shot = null
        // Always after the body itself: someone who walks up to a row ends a hair above its depth, and a picture
        // taken without them would be laid over them and wipe them out.
        objects.push([Math.max(is.first - .01, (y + is.first) / 2), () => { shot = take(c, n, x - W * big / 2, y - FEET * big, big) }], [is.last + .01, () => {
          if (!shot) return
          const [img, w, h, px, py] = shot
          c.save()
          c.setTransform(1, 0, 0, 1, 0, 0)
          c.globalAlpha = SHOWS * s.k
          c.drawImage(img, 0, 0, w, h, px, py, w, h)
          c.restore()
        }])
      })
    },
  }
}
