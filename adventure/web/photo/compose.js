// Puts one picture together from what is on screen: map and battle canvases, the lines being
// spoken, and a paper frame with place, date and both names.
import { tr, language } from '../i18n.js'

const PAPER = '#fbf4e2', INK = '#2b3a40', FAINT = '#7d7a6a', FONT = "'PingFang SC',system-ui,sans-serif"
const MOST_W = 1920, MOST_H = 1200

// The time of a picture as players read it: always UTC+8, wherever the computer is.
export function stamp(at) {
  const d = new Date(new Date(at).getTime() + 8 * 3600e3)
  if (Number.isNaN(d.getTime())) return ''
  const two = n => String(n).padStart(2, '0'), clock = two(d.getUTCHours()) + ':' + two(d.getUTCMinutes())
  return language === 'zh' ? d.getUTCFullYear() + '年' + (d.getUTCMonth() + 1) + '月' + d.getUTCDate() + '日 ' + clock // i18n: skip
    : d.getUTCFullYear() + '-' + two(d.getUTCMonth() + 1) + '-' + two(d.getUTCDate()) + ' ' + clock
}
// The part of a box left visible by a CSS clip-path of the arena: inset(...), or a path whose first
// rectangle is the outline (holesPath in couch.js). Returns [x, y, w, h].
export function clipBox(css, w, h) {
  let m = /^inset\(([^)]*)\)/.exec(css || '')
  if (m) {
    const v = m[1].split(' round ')[0].trim().split(/\s+/)
    const [t, r = t, b = t, l = r] = v
    const px = (s, whole) => (s.endsWith('%') ? parseFloat(s) / 100 * whole : parseFloat(s) || 0)
    return [px(l, w), px(t, h), w - px(l, w) - px(r, w), h - px(t, h) - px(b, h)]
  }
  m = /M\s*0[ ,]+([\d.]+)\s*H\s*([\d.]+)\s*V\s*([\d.]+)/.exec(css || '')
  if (m) return [0, Number(m[1]), Math.min(w, Number(m[2])), Number(m[3]) - Number(m[1])]
  return [0, 0, w, h]
}
export function sizes(w, h, ratio = 1) {
  const k = Math.min(MOST_W / w, MOST_H / h, Math.max(1, ratio))
  const pw = Math.round(w * k), ph = Math.round(h * k), edge = Math.round(Math.max(10, Math.min(pw, ph) * .022))
  const foot = Math.round(Math.max(46, Math.min(pw, ph) * .088))
  return { k, pw, ph, edge, foot, w: pw + edge * 2, h: ph + edge + foot }
}
export function wrap(c, text, most) {
  const rows = []
  for (const line of text.split('\n')) {
    let row = ''
    for (const part of line.match(/[\u2e80-\uffff]|[^\s\u2e80-\uffff]+\s*|\s+/g) || ['']) {
      if (row && c.measureText(row + part).width > most && !/^[，。！？、…～：；」』）]/.test(part)) { rows.push(row.trim()); row = '' }
      row += part
    }
    rows.push(row.trim())
  }
  return rows
}
function talkBox(c, t) {
  const u = t.unit, w = Math.min(t.w * .94, u * 760), x = t.x + (t.w - w) / 2, pad = u * 20
  c.font = '500 ' + u * 20 + 'px ' + FONT
  const rows = wrap(c, t.text, w - pad * 2).slice(0, 5), h = pad * 1.6 + u * 32 + rows.length * u * 31, y = t.y + t.h - h - u * 14
  c.fillStyle = '#142528'
  c.beginPath(); c.roundRect(x - u * 2, y - u * 2, w + u * 4, h + u * 4, u * 12); c.fill()
  c.fillStyle = '#1b383d'
  c.beginPath(); c.roundRect(x, y, w, h, u * 10); c.fill()
  c.strokeStyle = '#e5c784'
  c.lineWidth = u * 1.5
  c.stroke()
  let left = x + pad
  if (t.face) {
    c.imageSmoothingEnabled = false
    c.drawImage(t.face, left - u * 6, y + u * 6, u * 44, u * 44)
    left += u * 44
  }
  c.textAlign = 'left'
  c.textBaseline = 'middle'
  c.fillStyle = '#ffe58a'
  c.font = '800 ' + u * 19 + 'px ' + FONT
  c.fillText(t.speaker, left, y + u * 29, w - pad * 2 - u * 44)
  c.fillStyle = '#fff6dc'
  c.font = '500 ' + u * 20 + 'px ' + FONT
  rows.forEach((row, i) => c.fillText(row, x + pad, y + pad * .8 + u * 32 + u * 31 * (i + .5)))
}
// shot: { w, h, ratio, layers: [{ canvas, x, y, w, h, clip, alpha }], talks: [{ x, y, w, h, speaker, text, face }],
// split, place, names, at } in CSS pixels of the page. Returns { canvas, arena }.
export function compose(shot, make) {
  const s = sizes(shot.w, shot.h, shot.ratio), out = make(s.w, s.h), c = out.getContext('2d', { alpha: false })
  c.fillStyle = PAPER
  c.fillRect(0, 0, s.w, s.h)
  c.save()
  c.beginPath()
  c.rect(s.edge, s.edge, s.pw, s.ph)
  c.clip()
  c.fillStyle = '#132b33'
  c.fillRect(s.edge, s.edge, s.pw, s.ph)
  c.translate(s.edge, s.edge)
  c.scale(s.k, s.k)
  let arena = null
  for (const l of shot.layers) {
    if (!l.canvas.width || !l.canvas.height) continue
    const [cx, cy, cw, ch] = l.clip || [0, 0, l.w, l.h], fx = l.canvas.width / l.w, fy = l.canvas.height / l.h
    c.globalAlpha = l.alpha ?? 1
    c.imageSmoothingEnabled = !l.sharp
    if (l.cover) {
      // Fills its box and keeps its shape, like object-fit: cover.
      const z = Math.max(l.w / l.canvas.width, l.h / l.canvas.height), sw = l.w / z, sh = l.h / z
      c.drawImage(l.canvas, (l.canvas.width - sw) / 2, (l.canvas.height - sh) / 2, sw, sh, l.x, l.y, l.w, l.h)
    } else c.drawImage(l.canvas, cx * fx, cy * fy, cw * fx, ch * fy, l.x + cx, l.y + cy, cw, ch)
    if (l.arena) arena = [s.edge + (l.x + cx) * s.k, s.edge + (l.y + cy) * s.k, cw * s.k, ch * s.k]
  }
  c.globalAlpha = 1
  if (shot.split) { c.fillStyle = '#dfd2a1'; c.fillRect(shot.w / 2 - 2, 0, 4, shot.h) }
  for (const t of shot.talks) talkBox(c, { ...t, unit: Math.max(.8, Math.min(1.6, shot.h / 800)) })
  c.restore()
  // The frame: a thin line around the picture, then place and names on the left, date on the right.
  c.strokeStyle = '#c9b98e'
  c.lineWidth = Math.max(1, s.edge * .12)
  c.strokeRect(s.edge * .5, s.edge * .5, s.w - s.edge, s.h - s.edge)
  c.strokeStyle = INK
  c.strokeRect(s.edge, s.edge, s.pw, s.ph)
  const mid = s.edge + s.ph + (s.foot - s.edge * .5) / 2, big = Math.round(s.foot * .36), small = Math.round(s.foot * .27)
  c.textBaseline = 'middle'
  c.textAlign = 'right'
  c.fillStyle = FAINT
  c.font = '600 ' + small + 'px ' + FONT
  const date = stamp(shot.at), right = s.w - s.edge * 1.6, room = right - c.measureText(date).width - s.edge * 3
  c.fillText(date, right, mid)
  c.textAlign = 'left'
  c.fillStyle = INK
  c.font = '800 ' + big + 'px ' + FONT
  const at = s.edge * 1.6, wide = Math.min(room * .55, c.measureText(shot.place).width)
  c.fillText(shot.place, at, mid, wide)
  c.fillStyle = FAINT
  c.font = '600 ' + small + 'px ' + FONT
  const names = shot.names.filter(Boolean).join(' & ')
  if (names) c.fillText(names, at + wide + s.edge * 1.2, mid, Math.max(20, room - wide - s.edge * 1.2))
  return { canvas: out, arena }
}

// What one page (this one, or a seat of the couch page) shows. x, y: where the page lies on screen.
const LAYERS = '#world, #battleBackdrop, #townPlay.show canvas, #sharedTown:not([hidden]) canvas'
export function pageLayers(doc, x = 0, y = 0) {
  const out = [], win = doc.defaultView
  for (const el of doc.querySelectorAll(LAYERS)) {
    if (el.id === 'world' && doc.documentElement.hasAttribute('data-hosted')) continue
    const r = el.getBoundingClientRect()
    if (!r.width || !r.height || r.width * r.height < 4000) continue
    const css = win.getComputedStyle(el)
    if (css.visibility === 'hidden') continue
    out.push({ canvas: el, x: x + r.left, y: y + r.top, w: r.width, h: r.height, sharp: el.id !== 'battleBackdrop', cover: el.id === 'battleBackdrop', alpha: Number(css.opacity) })
  }
  return out
}
// The arena iframe with its canvas. holder: the element whose CSS places and clips it.
export function arenaLayer(holder, frame, x = 0, y = 0) {
  const canvas = frame?.contentDocument?.getElementById('canvas')
  if (!canvas || !holder) return null
  const css = holder.ownerDocument.defaultView.getComputedStyle(holder), r = holder.getBoundingClientRect()
  if (css.visibility === 'hidden' || Number(css.opacity) < .05 || !r.width || r.right < 0) return null
  return { canvas, arena: true, win: frame.contentWindow, x: x + r.left, y: y + r.top, w: r.width, h: r.height, clip: clipBox(css.clipPath, r.width, r.height) }
}
// The dialogue being read, as text: textContent needs no layout, and includes words still to
// appear.
export function pageTalk(doc, box) {
  const el = doc.querySelector('#sharedTalk:not([hidden]), #storyDialogue:not([hidden]), dialog[open] .storyDialogue')
  const text = el?.querySelector('.storyLine, p')?.textContent.trim()
  if (!text) return null
  const face = el.querySelector('header canvas:not([hidden])'), who = el.querySelector('header h3, header strong')
  // The name without the seat mark behind it.
  const speaker = [...who?.childNodes || []].filter(n => n.nodeType === 3).map(n => n.data).join('').trim() || who?.textContent.trim() || ''
  return { ...box, speaker, text, face: face?.width ? face : null }
}
