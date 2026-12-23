// Turns a finished picture into JPEG away from the page, so that taking it never holds up a frame.
// In: { id, bitmap, arena } with arena = [x, y, w, h] of the battle picture, or null.
// Out: { id, photo, thumb, small, dark } or { id, error }. dark: the battle picture came out black.
const THUMB = 320
self.onmessage = async ({ data: { id, bitmap, arena } }) => {
  try {
    const { width: w, height: h } = bitmap
    const full = new OffscreenCanvas(w, h), g = full.getContext('2d', { alpha: false })
    g.drawImage(bitmap, 0, 0)
    bitmap.close()
    let dark = false
    if (arena) {
      const probe = new OffscreenCanvas(12, 12), p = probe.getContext('2d', { willReadFrequently: true })
      p.drawImage(full, ...arena, 0, 0, 12, 12)
      dark = p.getImageData(0, 0, 12, 12).data.every((v, i) => i % 4 === 3 || v < 5)
    }
    const th = Math.max(16, Math.round(THUMB * h / w)), half = new OffscreenCanvas(THUMB * 2, th * 2), little = new OffscreenCanvas(THUMB, th)
    // In two steps: shrinking pixel art at once would skip pixels and sparkle.
    for (const [from, to] of [[full, half], [half, little]]) {
      const c = to.getContext('2d', { alpha: false })
      c.imageSmoothingQuality = 'high'
      c.drawImage(from, 0, 0, to.width, to.height)
    }
    const small = await createImageBitmap(little)
    const [photo, thumb] = await Promise.all([full.convertToBlob({ type: 'image/jpeg', quality: .92 }), little.convertToBlob({ type: 'image/jpeg', quality: .8 })])
    self.postMessage({ id, photo, thumb, small, dark }, [small])
  } catch (e) {
    self.postMessage({ id, error: String(e) })
  }
}
