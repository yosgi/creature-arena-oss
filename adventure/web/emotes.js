// Speech-bubble emotes above wild creatures, in pixels like rect in art.js. Codes match EMOTE_CODES
// in temperament.py: the view tuple carries one small integer, 0 for none.
import { onTop } from './world/on_top.js'

export const EMOTES = { none: 0, heart: 1, question: 2, alert: 3, sleep: 4, note: 5 }

// 5x5 and 3x5 glyphs: '#' is the foreground, 'o' the highlight.
const GLYPHS = {
  [EMOTES.heart]: ['.#.#.', '#o###', '#####', '.###.', '..#..'],
  [EMOTES.question]: ['.###.', '#...#', '...#.', '..#..', '.....', '..#..'],
  [EMOTES.alert]: ['##', '##', '##', '##', '..', '##'],
  [EMOTES.note]: ['..###', '..#.#', '..#..', '###..', '##...'],
  [EMOTES.sleep]: ['####', '..#.', '.#..', '####'],
}
// [bubble fill, edge, glyph, highlight]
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

// Rounded bubble of w x h with a 1 px edge and a small tail pointing at the sprite.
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

/* Draw an emote above a sprite. It is painted after the light, with the names (world/on_top.js).
     g     2D context, already translated to the camera
     code  value from EMOTES; 0 and unknown codes draw nothing
     x, y  the sprite's feet, as for sprite()
     t     seconds, for floating and blinking
     lift  height above the feet; the default 34 clears a 24 px sprite */
export function drawEmote(g, code, x, y, t, lift = 34) {
  if (GLYPHS[code]) onTop(g, () => emote(g, code, x, y, t, lift))
}
function emote(g, code, x, y, t, lift) {
  const rows = GLYPHS[code]
  const [fill, edge, ink, shine] = COLORS[code]
  g.save()
  g.imageSmoothingEnabled = false
  const phase = x * 0.037 // individuals float out of step
  if (code === EMOTES.alert) {
    // Alerts must stand out: pop in, then shake fast with a red and yellow rim.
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
    // impact lines on both sides
    px(g, bx - 6, by + 2, 2, 1, '#e3132a')
    px(g, bx - 5, by + 5, 2, 1, '#e3132a')
    px(g, bx + w + 4, by + 2, 2, 1, '#e3132a')
    px(g, bx + w + 3, by + 5, 2, 1, '#e3132a')
  } else if (code === EMOTES.sleep) {
    // Zz: one large and one small Z float up in a loop.
    for (let k = 0; k < 2; k++) {
      const p = (t * 0.6 + k * 0.5 + phase) % 1
      const s = k ? 1 : 2
      const zx = Math.round(x + 4 + p * 6 + k * 3)
      const zy = Math.round(y - lift + 6 - p * 12 - k * 6)
      if (p > 0.85) continue // gone at the top, back at the bottom next round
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
      // heartbeat: a brief enlargement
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
