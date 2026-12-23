// Where the figures in a sprite sheet stand, from its pixels ({ data, width, height }). Cells are w
// x h, n in a row.
const solid = 100   // alpha above this belongs to the figure, below it is shadow or glow

// Transparent margins vary considerably between families, so figures are placed by their feet:
// bounds is the box of the first frame. Some followers are also offset by several pixels from frame
// to frame; anchors holds the middle and the feet of every frame, row by row, so that walking,
// turning and idling share one position in the world.
export function measureSheet({ data, width, height }, w, h, n) {
  const box = (ox, oy) => {
    let l = w, r = -1, u = h, b = -1
    for (let y = 0; y < h; y++)
      for (let x = 0; x < w; x++)
        if (data[((oy + y) * width + ox + x) * 4 + 3] > solid) {
          if (x < l) l = x
          if (x > r) r = x
          if (y < u) u = y
          if (y > b) b = y
        }
    return { l, r: Math.max(r, 0), u, b: Math.max(b, 0), empty: b < 0 }
  }
  const { l, r, u, b } = box(0, 0)
  const bounds = { width: r - l + 1, height: b - u + 1, bottom: b + 1, mid: (r + l + 1) / 2 }
  const anchors = []
  for (let row = 0; row < Math.floor(height / h); row++)
    for (let k = 0; k < n; k++) {
      const cell = box(k * w, row * h)
      anchors.push(cell.empty ? bounds : { mid: (cell.l + cell.r + 1) / 2, bottom: cell.b + 1 })
    }
  return { bounds, anchors }
}
