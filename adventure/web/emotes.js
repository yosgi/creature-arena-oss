// 野生伙伴头顶的小气泡表情（像素风，和 art.js 的 rect 辅助函数同一种画法）。
// 编码与 temperament.py 的 EMOTE_CODES 一致：视图元组里只传一个小整数，0 = 没有。
export const EMOTES = { none: 0, heart: 1, question: 2, alert: 3, sleep: 4, note: 5 }

// 5x5 / 3x5 像素字形，'#' 是前景色，'o' 是高光。
const GLYPHS = {
  [EMOTES.heart]: ['.#.#.', '#o###', '#####', '.###.', '..#..'],
  [EMOTES.question]: ['.###.', '#...#', '...#.', '..#..', '.....', '..#..'],
  [EMOTES.alert]: ['##', '##', '##', '##', '..', '##'],
  [EMOTES.note]: ['..###', '..#.#', '..#..', '###..', '##...'],
  [EMOTES.sleep]: ['####', '..#.', '.#..', '####'],
}
// [气泡底色, 描边, 字形色, 高光]
const COLORS = {
  [EMOTES.heart]: ['#fff7f4', '#3b2431', '#ef4d6b', '#ffd0d9'],
  [EMOTES.question]: ['#f6fbff', '#22324a', '#3e7fe0', '#bcd8ff'],
  [EMOTES.alert]: ['#ffe14d', '#b3121f', '#e3132a', '#fff6b0'],
  [EMOTES.note]: ['#fbf7ff', '#2c2440', '#8a5be0', '#d9c8ff'],
  [EMOTES.sleep]: ['#eef6ff', '#2a3a52', '#6f9fd8', '#ffffff'],
}

function px(g, x, y, w, h, col) {
  g.fillStyle = col
  g.fillRect(Math.floor(x), Math.floor(y), Math.ceil(w), Math.ceil(h))
}

function glyph(g, rows, x, y, ink, shine, s = 1) {
  rows.forEach((row, j) => {
    for (let i = 0; i < row.length; i++) {
      if (row[i] === '#') px(g, x + i * s, y + j * s, s, s, ink)
      else if (row[i] === 'o') px(g, x + i * s, y + j * s, s, s, shine)
    }
  })
}

// 圆角像素气泡：w×h 内部，1px 描边，底部居中一个小尾巴指向精灵。
function bubble(g, x, y, w, h, fill, edge) {
  px(g, x + 1, y - 1, w - 2, 1, edge)
  px(g, x + 1, y + h, w - 2, 1, edge)
  px(g, x - 1, y + 1, 1, h - 2, edge)
  px(g, x + w, y + 1, 1, h - 2, edge)
  px(g, x, y, 1, 1, edge)
  px(g, x + w - 1, y, 1, 1, edge)
  px(g, x, y + h - 1, 1, 1, edge)
  px(g, x + w - 1, y + h - 1, 1, 1, edge)
  px(g, x + 1, y, w - 2, h, fill)
  px(g, x, y + 1, w, h - 2, fill)
  const m = x + Math.floor(w / 2)
  px(g, m - 1, y + h, 3, 1, fill)
  px(g, m - 2, y + h, 1, 1, edge)
  px(g, m + 2, y + h, 1, 1, edge)
  px(g, m, y + h + 1, 1, 1, fill)
  px(g, m - 1, y + h + 1, 1, 1, edge)
  px(g, m + 1, y + h + 1, 1, 1, edge)
  px(g, m, y + h + 2, 1, 1, edge)
}

/**
 * 在精灵头顶画表情。
 * @param g      CanvasRenderingContext2D（field.js 的世界坐标系，已 translate 到相机）
 * @param code   EMOTES 里的整数；0 / 未知编码什么都不画
 * @param x, y   精灵脚下的位置（和 sprite() 的 u, v 相同）
 * @param t      秒，用于上下浮动和闪烁
 * @param lift   气泡离脚下的高度，默认 34（约在 24px 高的精灵头顶上方）
 */
export function drawEmote(g, code, x, y, t, lift = 34) {
  const rows = GLYPHS[code]
  if (!rows) return
  const [fill, edge, ink, shine] = COLORS[code]
  g.save()
  g.imageSmoothingEnabled = false
  const phase = x * 0.037 // 不同个体错开浮动节奏
  if (code === EMOTES.alert) {
    // 预警要显眼：先弹出一下，再快速抖动；外圈红黄闪烁。
    const pop = Math.abs(Math.sin(t * 9))
    const w = 8, h = 10
    const bx = Math.round(x - w / 2 + Math.sin(t * 40) * 0.8)
    const by = Math.round(y - lift - h - pop * 2)
    const flash = Math.floor(t * 8) % 2 ? '#ff3b30' : '#ffd400'
    px(g, bx - 3, by - 3, w + 6, 1, flash)
    px(g, bx - 3, by + h + 2, w + 6, 1, flash)
    px(g, bx - 3, by - 3, 1, h + 6, flash)
    px(g, bx + w + 2, by - 3, 1, h + 6, flash)
    bubble(g, bx, by, w, h, fill, edge)
    glyph(g, rows, bx + 3, by + 2, ink, shine, 1)
    px(g, bx + 1, by + 1, 2, 1, shine)
    // 两侧的冲击线
    px(g, bx - 6, by + 2, 2, 1, '#e3132a')
    px(g, bx - 5, by + 5, 2, 1, '#e3132a')
    px(g, bx + w + 4, by + 2, 2, 1, '#e3132a')
    px(g, bx + w + 3, by + 5, 2, 1, '#e3132a')
  } else if (code === EMOTES.sleep) {
    // Zz：一大一小两个 Z 往上飘，循环出现。
    for (let k = 0; k < 2; k++) {
      const p = (t * 0.6 + k * 0.5 + phase) % 1
      const s = k ? 1 : 2
      const zx = Math.round(x + 4 + p * 6 + k * 3)
      const zy = Math.round(y - lift + 6 - p * 12 - k * 6)
      if (p > 0.85) continue // 飘到顶就消失，下一轮再从底部出现
      glyph(g, rows, zx + 1, zy + 1, edge, edge, s)
      glyph(g, rows, zx, zy, k ? ink : fill, shine, s)
    }
  } else {
    const bob = Math.round(Math.sin(t * 3.2 + phase) * 1.5)
    const w = rows[0].length + 4, h = rows.length + 4
    const bx = Math.round(x - w / 2), by = Math.round(y - lift - h + bob)
    bubble(g, bx, by, w, h, fill, edge)
    let gx = bx + 2, gy = by + 2
    if (code === EMOTES.heart) {
      // 心跳：每隔一会儿放大一点
      const beat = (t * 1.6 + phase) % 1 < 0.15
      if (beat) { gx -= 1; gy -= 1 }
      glyph(g, rows, gx, gy, ink, shine, 1)
    } else if (code === EMOTES.note) {
      glyph(g, rows, gx + Math.round(Math.sin(t * 6 + phase)), gy, ink, shine, 1)
    } else {
      glyph(g, rows, gx, gy, ink, shine, 1)
    }
  }
  g.restore()
}
