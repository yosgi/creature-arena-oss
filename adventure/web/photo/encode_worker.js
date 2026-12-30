// Turns a finished picture into JPEG away from the page, so that taking it never holds up a frame.
// In: { id, bitmap, thumb: { w, h } }. Out: { id, photo, thumb, small } or { id, error }.
self.onmessage = async ({ data: { id, bitmap, thumb: { w: tw, h: th } } }) => {
  try {
    const { width: w, height: h } = bitmap
    const full = new OffscreenCanvas(w, h), g = full.getContext('2d', { alpha: false })
    g.drawImage(bitmap, 0, 0)
    bitmap.close()
    const half = new OffscreenCanvas(tw * 2, th * 2), little = new OffscreenCanvas(tw, th)
    // In two steps: shrinking pixel art at once would skip pixels and sparkle.
    for (const [from, to] of [[full, half], [half, little]]) {
      const c = to.getContext('2d', { alpha: false })
      c.imageSmoothingQuality = 'high'
      c.drawImage(from, 0, 0, to.width, to.height)
    }
    const small = await createImageBitmap(little)
    const [photo, thumb] = await Promise.all([full.convertToBlob({ type: 'image/jpeg', quality: .92 }), little.convertToBlob({ type: 'image/jpeg', quality: .8 })])
    self.postMessage({ id, photo, thumb, small }, [small])
  } catch (e) {
    self.postMessage({ id, error: String(e) })
  }
}
