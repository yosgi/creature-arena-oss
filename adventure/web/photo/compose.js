// Puts one picture together from what is on screen: the canvases of the map, the lines being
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
export function sizes(w, h, ratio = 1) {
  const k = Math.min(MOST_W / w, MOST_H / h, Math.max(1, ratio))
  const pw = Math.round(w * k), ph = Math.round(h * k), edge = Math.round(Math.max(10, Math.min(pw, ph) * .022))
  const foot = Math.round(Math.max(46, Math.min(pw, ph) * .088))
  return { k, pw, ph, edge, foot, w: pw + edge * 2, h: ph + edge + foot }
}
// The small picture for the album, in the proportions of the large one: usually as wide as its place there, and a tall one
// no higher than HIGH. The server takes none with a longer side than 640 (transport/photos.py).
const WIDE = 320, HIGH = 480
export function thumbSize(w, h) {
  const k = Math.min(WIDE / w, HIGH / h)
  return { w: Math.max(16, Math.round(w * k)), h: Math.max(16, Math.round(h * k)) }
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
// shot: { w, h, ratio, layers: [{ canvas, x, y, w, h, sharp, alpha }], talks: [{ x, y, w, h, speaker, text, face }],
// split, place, names, at } in CSS pixels of the page. Returns the canvas.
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
  for (const l of shot.layers) {
    if (!l.canvas.width || !l.canvas.height) continue
    c.globalAlpha = l.alpha ?? 1
    c.imageSmoothingEnabled = !l.sharp
    c.drawImage(l.canvas, l.x, l.y, l.w, l.h)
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
  return out
}

// What one page (this one, or a seat of the couch page) shows. x, y: where the page lies on screen.
const LAYERS = '#world, #townPlay.show canvas, #sharedTown:not([hidden]) canvas'
export function pageLayers(doc, x = 0, y = 0) {
  const out = [], win = doc.defaultView
  for (const el of doc.querySelectorAll(LAYERS)) {
    if (el.id === 'world' && doc.documentElement.hasAttribute('data-hosted')) continue
    const r = el.getBoundingClientRect()
    if (!r.width || !r.height || r.width * r.height < 4000) continue
    const css = win.getComputedStyle(el)
    if (css.visibility === 'hidden') continue
    out.push({ canvas: el, x: x + r.left, y: y + r.top, w: r.width, h: r.height, sharp: true, alpha: Number(css.opacity) })
  }
  return out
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
