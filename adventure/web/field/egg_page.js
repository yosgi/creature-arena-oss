// The journal page 路上的事: one small picture for each easter egg found (stories/eggs.py), with the
// very partner that did it. It never says how many there are.
import { index, art, ids, look } from '../world.js'
import { single, lampsAt } from '../map_detail.js'
import { all } from '../maps/index.js'
import { esc } from './context.js'

const W = 160, H = 100, FAR = 40
const BACKDROPS = all('eggPictures')
export const eggKey = a => (a.eggs?.found || []).map(row => row.join()).join('/')

export function eggPage(body, found) {
  const rows = found.filter(([id, take]) => index.eggs?.[id]?.takes[take])
  body.innerHTML = '<div class="eggWall">' + rows.map(([id, take]) => {
    const egg = index.eggs[id]
    return '<figure class="eggCard" data-egg="' + esc(id + '.' + take) + '"><canvas width="' + W * 2 + '" height="' + H * 2 + '"></canvas><figcaption><strong>' + esc(egg.name) + '</strong><span>' + esc(egg.takes[take].note) + '</span></figcaption></figure>'
  }).join('') + '</div>'
  const cards = [...body.querySelectorAll('.eggCard canvas')]
  let left = rows.map((row, n) => [cards[n], row]), tries = 0
  // Sprites and props may still be on their way; those pictures are painted again.
  const paint = () => {
    left = left.filter(([canvas, row]) => canvas.isConnected && !paintEgg(canvas, ...row))
    if (left.length && tries++ < 40) setTimeout(paint, 150)
  }
  paint()
  const forms = rows.flatMap(([id, take, form]) => [form, ...index.eggs[id].takes[take].cast.map(row => row[0])]).filter(form => typeof form === 'string' && ids[form] !== undefined)
  art.loadWild([...new Set(forms)], ['Idle']).catch(() => {})
}

// ---- The picture ----
const SKY = {
  day: ['#a9d9e2', '#cfeae0', '#eef4d8'], dusk: ['#e59a86', '#f5bd8e', '#fbe0ae'], night: ['#1f3154', '#31496f', '#4d6789'],
}
const GROUND = {
  sand: ['#ecd49a', '#d9ba7c', '#f7e6b8'], grass: ['#93bf6a', '#79a855', '#b4d687'], wood: ['#c79f6c', '#a67c4d', '#dbb884'], stone: ['#b4ab9c', '#978d80', '#cec6b8'],
  snow: ['#e8eff4', '#cbd9e4', '#ffffff'], dirt: ['#c2a074', '#a58459', '#d8ba90'], water: ['#5fb0bd', '#4797a8', '#a8dfe2'],
}
const mix = (a, b, k) => '#' + [1, 3, 5].map(n => Math.round(parseInt(a.slice(n, n + 2), 16) * (1 - k) + parseInt(b.slice(n, n + 2), 16) * k).toString(16).padStart(2, '0')).join('')
function groundOf(kind, z) {
  if (GROUND[kind]) return [kind, GROUND[kind]]
  const l = look(z)
  if (l.frost) return ['snow', GROUND.snow]
  if (/^#[0-9a-f]{6}$/i.test(l.land || '')) return ['grass', [l.land, mix(l.land, '#3f5a3a', .2), mix(l.land, '#fffbe0', .35)]]
  return ['grass', GROUND.grass]
}
function backdrop({ rect: r, rnd }, kind, [base, dark, light], sky) {
  const tones = SKY[sky], far = mix(dark, tones[1], .45)
  for (let y = 0; y < FAR; y += 2) r(0, y, W, 2, y < FAR * .4 ? mix(tones[0], tones[1], y / FAR / .4) : mix(tones[1], tones[2], (y / FAR - .4) / .6))
  if (sky === 'night') for (let i = 0; i < 16; i++) r(rnd(i) * W, rnd(i + 30) * 26, 1, 1, '#e8edc8')
  else for (const [x, y, w] of [[22, 9, 24], [104, 14, 30]]) { r(x, y, w, 3, mix(tones[1], '#ffffff', .55)); r(x + 5, y - 2, w - 12, 2, mix(tones[1], '#ffffff', .55)) }
  if (kind === 'wood') {  // a room: wall and skirting board
    r(0, 0, W, FAR, '#e6cfa4')
    for (let x = 0; x < W; x += 20) r(x, 0, 1, FAR, '#d2b888')
    r(0, FAR - 4, W, 4, '#9a7146')
  } else if (kind !== 'water') for (let x = 0; x < W; x += 2) {
    const h = 6 + Math.sin(x * .045 + 1) * 4 + Math.sin(x * .13) * 2
    r(x, FAR - h, 2, h, far)
  }
  r(0, FAR, W, H - FAR, base)
  if (kind === 'wood') for (let y = FAR; y < H; y += 10) { r(0, y, W, 1, dark); for (let x = (y * 7) % 46; x < W; x += 46) r(x, y, 1, 10, dark) }
  else for (let i = 0; i < 46; i++) {
    const x = rnd(i + 3) * W, y = FAR + 3 + rnd(i + 60) * (H - FAR - 5), c = i % 3 ? dark : light
    if (kind === 'water') r(x, y, 7 + rnd(i) * 9, 1, light)
    else if (kind === 'grass') { r(x, y, 1, 3, c); r(x + 2, y + 1, 1, 2, c) }
    else if (kind === 'stone') r(x, y, 7, 1, dark)
    else r(x, y, 3, 1, c)
  }
}
const size = (id, most) => { const b = art.imgs[id + 'Idle']?.bounds; return b ? Math.min(1, most / Math.max(b.width, b.height)) : 1 }
// Returns whether everything was there to paint.
export function paintEgg(canvas, id, take, form, shiny) {
  const egg = index.eggs[id], p = egg.takes[take], g = canvas.getContext('2d'), E = { art, c: g, t: .4, dark: p.sky === 'night' ? 1 : 0 }
  let whole = true
  g.setTransform(2, 0, 0, 2, 0, 0)
  g.imageSmoothingEnabled = false
  g.clearRect(0, 0, W, H)
  art.drawOn(g, () => {
    const own = BACKDROPS[id + '.' + take]
    if (own) { if (own(E, W, H) === false) whole = false }
    else backdrop(art, ...groundOf(p.ground, egg.z), p.sky)
    const rows = p.things.map(([kind, x, y, v]) => [y, () => { if (single(E, kind, x, y, v || 0) === false) whole = false }])
    const mon = (key, x, y, face, bright, large = 1) => {
      const at = ids[key]
      if (!art.imgs[at + 'Idle']?.bounds) { whole = false; return }
      art.oval(x, y, 10 * large, 2.6 * large, '#18273950')
      art.sprite(at, x, y, face, 'Idle', size(at, 38) * large, 0, bright, true)
    }
    for (const [who, outfit, x, y, face] of p.cast) rows.push([y, () => {
      if (typeof who === 'string') return mon(who, x, y, face, false)
      art.oval(x, y, 9, 2.6, '#18273950')
      art.hero(outfit ? art.dressed(who, outfit, {}) : who, x, y, face, null, 1.1)
    }])
    if (p.partner) rows.push([p.partner[1], () => mon(form, p.partner[0], p.partner[1], p.partner[2], shiny, egg.grown.includes(form) ? 1.5 : 1)])
    rows.sort((a, b) => a[0] - b[0]).forEach(row => row[1]())
    if (p.sky !== 'day' && !own) {
      art.rect(0, 0, W, H, p.sky === 'night' ? '#1b2c5a5c' : '#ff8f4a1f')
      for (const [kind, x, y] of p.things) for (const l of lampsAt(kind, x, y)) art.glow(l.x, l.y, l.r * .6, l.color + '66')
    }
  })
  return whole
}
