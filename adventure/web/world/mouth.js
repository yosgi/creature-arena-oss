// Where the mouth of a creature is when it is seen from the side, for whatever it carries or drinks.
// The tip of the face is the pixel furthest forward in the upper part of its first frame.
const HIGH = .6
// Some have something else in front: feelers, a crest or a chest. [from the tip, from the top] in
// parts of width and height.
export const OWN = { butterfree: [.22, .55], altaria: [.03, .3], 'ho-oh': [0, .7], mareep: [.1, .62] }
const known = new Map()
// [dx, dy] from the feet, looking left at full size; null until the picture is there. key: as for
// art.sprite, form: the name of the creature. phase: the one given to art.sprite, which puts the feet of every
// frame on the same spot, so that the mouth goes up and down with a beat of the wings.
export function mouth(art, key, form, phase = 0) {
  const sheet = key + 'Idle', im = art.imgs[sheet], cell = art.sheets?.[sheet]
  if (!im?.bounds || !cell) return null
  const [w, h, n = 1] = cell, k = ((Math.floor(phase * 6) % n) + n) % n
  if (known.has(sheet)) return known.get(sheet)[k]
  const row = Math.min(6, Math.floor(im.height / h) - 1), canvas = document.createElement('canvas')
  canvas.width = w; canvas.height = h
  const g = canvas.getContext('2d', { willReadFrequently: true })
  const pixels = i => { g.clearRect(0, 0, w, h); g.drawImage(im, i * w, row * h, w, h, 0, 0, w, h); return g.getImageData(0, 0, w, h).data }
  const own = OWN[form], place = px => { const [x, y] = tip(px, w, h, own), [mid, foot] = middle(px, w, h); return [x + mid, y + foot, mid, foot] }
  const all = Array.from({ length: n }, (_, i) => place(pixels(i))), [[x0, y0]] = all
  // The head hardly moves: whatever is far from the mouth in the first frame is a wing before it.
  const at = all.map(([x, y, mid, foot]) => own || Math.hypot(x - x0, y - y0) > 5 ? [x0 - mid, y0 - foot] : [x - mid, y - foot])
  known.set(sheet, at)
  return at[k]
}
// The middle and the feet of what is drawn in a frame.
function middle(px, w, h) {
  let l = w, r = -1, b = -1
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) if (px[(y * w + x) * 4 + 3] > 128) { l = Math.min(l, x); r = Math.max(r, x); b = y }
  return [(l + r + 1) / 2, b + 1]
}
export function tip(px, w, h, own = null) {
  let l = w, r = -1, t = h, b = -1
  const on = (x, y) => px[(y * w + x) * 4 + 3] > 128
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) if (on(x, y)) { l = Math.min(l, x); r = Math.max(r, x); t = Math.min(t, y); b = Math.max(b, y) }
  if (r < 0) return [0, 0]
  const mid = (l + r + 1) / 2, foot = b + 1
  if (own) return [l + own[0] * (r - l + 1) - mid, t + own[1] * (b - t + 1) - foot]
  let x0 = w, sum = 0, n = 0
  const low = t + (b - t) * HIGH
  for (let y = t; y <= low; y++) for (let x = l; x < x0; x++) if (on(x, y)) x0 = x
  for (let y = t; y <= low; y++) if (on(x0, y) || x0 + 1 < w && on(x0 + 1, y)) { sum += y; n++ }
  return [x0 - mid, sum / n + .5 - foot]
}
