// Battle intro: a ball closes over the field, your partners jog through local scenery while the
// opponent peeks from cover (a wild one) or stands there openly (everybody else), and once the arena is ready it jumps out and the ball opens on the
// battle. Visuals only; engine.update() decides when it is ready and which line to show.
//
// Starting the arena (Godot compile, scene setup) blocks the main thread for up to seconds, so:
// - everything is a Web Animation on transform / opacity, scheduled up front for the compositor;
// - walk cycles use held keyframes, because WebKit runs steps() on the main thread;
// - footprints light up on the timing of the last load, and the last one waits for the arena.
import { tr } from './i18n.js'
import { moodAt, skyAt } from './daylight.js'
import { parseHex, ramp as rgbRamp, toHex } from './palette.js'

export const TIMES = { close: 300, hold: 140, open: 320, hop: 180, shut: 220, reveal: 340 }
const PRINTS = 8
const ramp = hex => rgbRamp(hex).map(c => (typeof c === 'string' ? c : toHex(c)))
const DEFAULT_LOAD = 3000

// ---- Pure functions, tested through node by test_battle_intro.py ----

// Walk cycle keyframes: frame k holds at -k*w for 1/n of the cycle, then jumps.
export function heldFrames(n, w) {
  const out = []
  for (let k = 0; k < n; k++) {
    const transform = 'translateX(' + -k * w + 'px)'
    out.push({ offset: k / n, transform }, { offset: k === n - 1 ? 1 : (k + 1) / n - .0001, transform })
  }
  return out
}
// When footprint k lights up, in ms. Null for the last one, which waits for the arena.
export function printDelay(k, expected, n = PRINTS) {
  return k >= n - 1 ? null : Math.round(expected * (k + 1) / n)
}
// Remembered load time: average of old and new, clamped to 0.6-12 s so that one slow load does not
// freeze the footprints afterwards.
export function nextExpected(previous, measured) {
  const v = Number.isFinite(previous) && previous > 0 ? (previous + measured) / 2 : measured
  return Math.round(Math.max(600, Math.min(12000, v)))
}
// Screen pixels for one pixel of a creature that the battle draws at its plain size. All get the same, so that they
// are as large against each other as in the battle; the largest decides whether everybody fits.
export function castScale(team, foe, unit, w, h) {
  const fits = (mon, high, wide) => (mon?.sheet ? Math.min(h * high / mon.sheet.tall, w * wide / mon.sheet.w) / (mon.size || 1) : Infinity)
  return Math.min(unit * 2, ...team.map(mon => fits(mon, .17, .3)), fits(foe, .34, .5))
}
// Region look to scenery set. floor: the ground the battle will stand on (battle/scenery.py): the same one lies here.
export function sceneryFor(look = {}, indoor = false, beach = false, floor = '') {
  if (indoor) return floor === 'cave' ? 'cave' : 'indoor' // a room cut into the rock has no papered wall
  if (floor === 'water') return 'water'
  if (look.frost || look.detail === 'snow' || floor === 'snow') return 'snow'
  if (look.roof || look.music?.family === 'cave' || floor === 'cave') return 'cave'
  if (floor === 'stone') return 'paved'
  if (floor === 'sand' || floor === 'grass') return floor
  if (look.crystal) return 'rock' // crystals under the open sky: a red canyon, no cave
  if (look.detail === 'shells' || look.detail === 'driftwood' || look.detail === 'pebbles' || beach) return 'sand'
  return 'grass'
}
/* What grows behind a battle on a grassy map, so that the picture is of the place one comes from:
     far     colour of the hills    cover  colour of the bush a wild one hides in    specks  on the ground, or null
     trees   'pine', 'maple' or ''  thick  how many of them, 0-1                     mist    hangs between them */
export function wildsOf(look = {}) {
  const [r, g] = parseHex(look.land || '#9cc76e'), autumn = look.maple === 'all' || !!look.persimmon || !!look.maple && r >= g // the ranch has a maple as well, on green grass
  const mist = !!(look.mist || look.haze || look.veil)
  if (look.pine) return { far: '#5f8f86', cover: '#3f7a58', specks: ['#e8d9a8', '#c98a4a'], trees: 'pine', thick: 1, mist }
  if (autumn) return { far: '#c39a56', cover: '#cf7a35', specks: ['#e8743a', '#f2b544', '#c94f34'], trees: 'maple', thick: look.maple === 'all' ? 1 : .55, mist }
  return { far: '#86bfa0', cover: '#5aa84a', specks: null, trees: '', thick: 0, mist }
}
// What the wall behind a battle in a room is like: { kind, wall, low, trim, beam, floor }. spec: how the room itself
// is painted (rooms/rooms.js), whose colours it takes; the rest is told here.
const PAINTED = {
  'room.old_school': { wall: '#c9bb9d', low: '#6a7f77', trim: '#d9c8a0', beam: '#4a3a4c', floor: '#8f6f55' },
  'room.maple_gym': { wall: '#f3dfb6', low: '#b8674a', trim: '#b27a52', beam: '#7a4a34', floor: '#c98d58' },
}
export function wallOf(id = '', spec = null) {
  const kind = id.includes('school') ? 'school' : id.endsWith('_gym') ? 'gym' : 'shop', from = PAINTED[id] || {}
  const wall = from.wall || spec?.wall?.hex || '#ead9b8', low = from.low || spec?.wall?.low?.hex || '#a87448'
  return { kind, wall, low, trim: from.trim || spec?.wall?.rail || '#f0dcb0', beam: from.beam || spec?.wall?.beam || '#6f4c38',
    floor: from.floor || spec?.floor?.hex || '#a9774f' }
}
// The line shown while waiting, picked by fight id so that both seats show the same one.
// kind: who is met, see Trial.met on the server; 'wild' for the creatures of the field.
export function introLine(id, { mine, foe, kind = 'wild' }) {
  const ready = [tr('{mine}往前站了一步！', { mine }), tr('{mine}深吸了一口气！', { mine }), tr('{mine}摩拳擦掌……', { mine })]
  const lines = {
    duel: [tr('{mine}和{foe}面对面站好了！', { mine, foe }), tr('谁也不让谁，开始吧！'), tr('{mine}朝{foe}点了点头。', { mine, foe })],
    gym: [...ready, tr('馆主战，开始了！')],
    person: [...ready, tr('{foe}来到了对面！', { foe })],
    story: [...ready.slice(0, 2), tr('{foe}就在眼前……', { foe }), tr('{foe}看了过来！', { foe })],
  }[kind] || [tr('草丛里好像有什么……'), tr('{mine}摩拳擦掌……', { mine }), tr('{mine}竖起了耳朵！', { mine }), tr('{foe}在偷偷看这边……', { foe })]
  let h = 0
  for (const ch of String(id || '')) h = (h * 31 + ch.charCodeAt(0)) >>> 0
  return lines[h % lines.length]
}

// ---- Pixel scenery: low-resolution canvases scaled by CSS ----

function canvas(w, h, unit, className) {
  const el = document.createElement('canvas')
  el.width = Math.max(1, Math.round(w)); el.height = Math.max(1, Math.round(h))
  el.className = className || ''
  el.style.width = el.width * unit + 'px'
  el.style.height = el.height * unit + 'px'
  return el
}
const noise = n => { const v = Math.sin(n * 127.1 + 11.7) * 43758.5453; return v - Math.floor(v) }

const SKIES = {
  day: ['#7cc4e8', '#93d2ec', '#aedfee', '#cbebee', '#e4f4e4'],
  dawn: ['#8fa6d8', '#b9b4de', '#e3bfd2', '#fbd0bd', '#ffe6bd'],
  dusk: ['#6a6fb0', '#a87fae', '#e28d8f', '#f9ae7a', '#ffd596'],
  night: ['#18244a', '#1f3059', '#294069', '#365279', '#4a6787'],
  cave: ['#232035', '#2b2741', '#342f4e', '#3f395b', '#4b4468'],
}
// The hours between which one sky turns into the next, as the light in daylight.js.
const HOURS = [[0, 'night'], [4.7, 'night'], [5.9, 'dawn'], [7.3, 'day'], [16, 'day'], [17.8, 'dusk'], [18.4, 'dusk'], [20, 'night'], [24, 'night']]
const GREY = ['#8fa3b0', '#9aadb8', '#a8bac2', '#b8c8cc', '#c8d5d5'], CLOUDED = { 薄雾: .6, 小雨: .75, 阵雨: .85, 雷雨: 1 } // i18n: skip
const blend = (a, b, k) => a.map((v, i) => v + (b[i] - v) * k)
/* What hangs over the field at this minute and in this weather (its name on the server):
     bands  five colours from top to horizon      tint   how the hour colours the land, see moodAt
     stars  0-1    clouds  fair-weather clouds    fall   '', 'rain' or 'snow' */
export function skyOver(minutes = 720, weather = '', look = {}) {
  const hour = Math.max(0, Math.min(24, minutes / 60)), grey = CLOUDED[weather] || 0, { night } = skyAt(minutes)
  let n = 1
  while (HOURS[n][0] < hour) n++
  const [from, a] = HOURS[n - 1], [to, b] = HOURS[n], k = (hour - from) / (to - from)
  const wet = grey > .6, snow = look.particles === 'snow'
  const dim = 1 - .72 * night - (weather === '雷雨' ? .25 * (1 - night) : 0) // i18n: skip
  const bands = SKIES[a].map((hex, i) => {
    const clear = blend(parseHex(hex), parseHex(SKIES[b][i]), k), cloud = parseHex(GREY[i]).map((v, c) => v * dim * [.94, .98, 1.04][c])
    return toHex(blend(clear, cloud, grey * .9))
  })
  return { bands, tint: moodAt(minutes, undefined, { clear: 1 - grey, rain: wet ? 1 : 0, look }).land.slice(),
    stars: grey ? 0 : Math.max(0, night * 2 - 1), clouds: !grey && night < .5, fall: wet ? snow ? 'snow' : 'rain' : '' }
}
// Houses burn: smoke hangs over everything, red from below. By night it stays dark.
export function smoky(over) {
  const glow = [[52, 34, 40], [72, 42, 42], [104, 56, 44], [146, 76, 46], [186, 104, 54]], dark = .55 + .45 * Math.min(1, over.tint[1])
  return { ...over, stars: 0, clouds: false, tint: over.tint.map((v, i) => v * [.86, .66, .6][i]),
    bands: over.bands.map((hex, i) => toHex(blend(parseHex(hex).map(v => v * .4), glow[i].map(v => v * dark), .8))) }
}
export const tinted = (hex, tint) => toHex(parseHex(hex).map((v, i) => v * tint[i]))
function sky(w, h, bands, stars, unit) {
  const el = canvas(w, h, unit, 'biSky'), g = el.getContext('2d')
  bands.forEach((col, i) => {
    g.fillStyle = col
    g.fillRect(0, Math.floor(h * i / bands.length), w, Math.ceil(h / bands.length) + 1)
    // dither the edge between colour bands
    if (i) for (let x = i % 2; x < w; x += 2) g.fillRect(x, Math.floor(h * i / bands.length) - 1, 1, 1)
  })
  for (let i = 0; i < w / 7 * stars; i++) {
    g.fillStyle = i % 4 ? '#c9d6e8' : '#fff3c4'
    g.fillRect(Math.floor(noise(i) * w), Math.floor(noise(i + 90) * h * .7), 1, 1)
  }
  return el
}
// Rain or snow in front of everything. Falling by one tile it looks the same again.
const FALL = 48
function falling(w, h, unit, kind) {
  const el = canvas(w + FALL, h + FALL, unit, 'biFall'), g = el.getContext('2d'), snow = kind === 'snow'
  g.fillStyle = snow ? '#ffffffd9' : '#dff1ff8c'
  for (let x0 = 0; x0 < el.width; x0 += FALL) for (let y0 = -FALL; y0 < el.height; y0 += FALL) for (let i = 0; i < (snow ? 7 : 9); i++) {
    const x = x0 + Math.floor(noise(i + 300) * FALL), y = y0 + Math.floor(noise(i + 340) * FALL)
    if (snow) g.fillRect(x, y, 1 + i % 2, 1 + i % 2)
    else for (let n = 0; n < 5; n++) g.fillRect(x - (n >> 1), y + n, 1, 1)
  }
  return el
}
// A looping horizontal strip: paint(g, x0) draws one tile, repeated past w by one more.
function strip(w, h, tile, unit, className, paint) {
  const el = canvas(Math.ceil(w / tile) * tile + tile, h, unit, className), g = el.getContext('2d')
  for (let x = 0; x < el.width; x += tile) { g.save(); g.translate(x, 0); paint(g); g.restore() }
  return el
}
const wave = (x, tile, a, b) => Math.sin(x / tile * Math.PI * 2 * a + b) // a must be an integer for the ends to meet
function hills(w, h, tile, unit, color, edge, seed, rough) {
  return strip(w, h, tile, unit, 'biHills', g => {
    for (let x = 0; x < tile; x++) {
      const top = Math.round(h * .45 - wave(x, tile, 1, seed) * h * .22 - wave(x, tile, 3, seed * 2) * h * .12 -
        (rough ? Math.abs(wave(x, tile, 5, seed)) * h * .2 : 0))
      g.fillStyle = color; g.fillRect(x, top, 1, h - top)
      g.fillStyle = edge; g.fillRect(x, top, 1, 1 + (x + seed) % 2)
    }
  })
}
function clouds(w, h, unit) {
  const tile = 128
  return strip(w, h, tile, unit, 'biClouds', g => {
    for (const [x, y, s] of [[12, h * .3, 1], [74, h * .62, .75]]) {
      g.fillStyle = '#ffffffcc'
      for (const [dx, dy, dw, dh] of [[0, 4, 26, 4], [4, 1, 16, 4], [9, -1, 8, 3]]) {
        g.fillRect(Math.round(x + dx * s), Math.round(y + dy * s), Math.round(dw * s), Math.round(dh * s))
      }
    }
  })
}
// The wall of a room, with the hour in its windows: tall ones and a board in a school, pennants between the posts of a
// gym, shelves with goods in a shop or a home. One strip of 160 pixels, h high.
function wallStrip(w, h, unit, look, glass) {
  const wall = ramp(look.wall), low = ramp(look.low), beam = ramp(look.beam), trim = ramp(look.trim), foot = Math.round(h * .26), top = 7
  return strip(w, h, 160, unit, 'biHills', g => {
    const box = (x, y, bw, bh, col) => { g.fillStyle = col; g.fillRect(Math.round(x), Math.round(y), Math.round(bw), Math.round(bh)) }
    const pane = (x, y, bw, bh) => {
      box(x - 2, y - 2, bw + 4, bh + 5, beam[2]); box(x, y, bw, bh, glass[1]); box(x, y + bh * .55, bw, bh * .45, glass[3])
      box(x + bw / 2 - 1, y, 1, bh, beam[3]); box(x, y + bh / 2, bw, 1, beam[3]); box(x - 3, y + bh + 2, bw + 6, 2, trim[3])
    }
    box(0, 0, 160, h, wall[3]); box(0, top, 160, 3, wall[2])
    for (let i = 0; i < 26; i++) box(noise(i + 11) * 157, top + 5 + noise(i + 71) * (h - foot - top - 8), 3, 1, wall[i % 2 ? 4 : 2])
    for (let x = 0; x < 160; x += 8) { box(x, h - foot, 8, foot, low[noise(x) > .5 ? 3 : 2]); box(x, h - foot, 1, foot, low[1]) }
    box(0, h - foot - 2, 160, 2, trim[3]); box(0, h - 3, 160, 3, beam[1])
    const middle = top + 6, room = h - foot - middle - 6 // free height on the wall
    if (look.kind === 'school') {
      for (const x of [10, 38]) pane(x, middle + 2, 20, room * .78)
      box(80, middle + 3, 62, room * .74, beam[2]); box(82, middle + 5, 58, room * .74 - 4, '#3f5f52')
      for (const [x, y, bw] of [[88, .2, 22], [88, .34, 30], [120, .5, 12]]) box(x, middle + 5 + room * y, bw, 1, '#d8e4d2')
      box(82, middle + 3 + room * .74, 58, 2, trim[4])
    } else if (look.kind === 'gym') {
      for (const x of [6, 86]) { box(x, top, 6, h - top, beam[2]); box(x + 1, top, 1, h - top, beam[4]) }
      for (let k = 0; k < 9; k++) { const x = 14 + k * 8; for (let n = 0; n < 5; n++) box(x + n / 2, middle + 1 + n + Math.round(Math.sin(k / 8 * Math.PI) * 4), 5 - n, 1, k % 2 ? low[4] : trim[4]) }
      pane(100, middle + 3, 36, room * .7)
      box(38, middle + 16, 20, room - 18, low[3]); box(38, middle + 16, 20, 2, trim[4]); box(45, middle + 16 + (room - 18) * .35, 6, 6, trim[4])
    } else {
      pane(100, middle + 2, 40, room * .72)
      for (const y of [.36, .82]) {
        const at = middle + room * y
        box(12, at, 70, 3, beam[3]); box(12, at + 3, 70, 1, beam[1])
        for (let i = 0; i < 8; i++) { const high = 4 + Math.floor(noise(i + y * 50) * 6), col = [low, trim, wall, beam][i % 4]; box(15 + i * 8, at - high, 6, high, col[4]); box(15 + i * 8, at - high, 6, 1, col[5]) }
      }
    }
    box(0, 0, 160, top, beam[2]); box(0, top - 1, 160, 1, beam[1]); box(0, 0, 160, 1, beam[4])
  })
}
// A row of trees at the edge of the field: 160 pixels that repeat, h high. Whatever leans over one end comes in at the other.
const LEAVES = ['#d9602f', '#e88f36', '#c4482f', '#efb544']
function woods(w, h, unit, kind, thick, tint) {
  const lit = hex => ramp(tinted(hex, tint)), pine = lit('#3a6b52'), bark = lit('#6b4a38'), leaves = LEAVES.map(lit)
  const count = Math.round((kind === 'pine' ? 11 : 8) * thick), step = 160 / count
  return strip(w, h, 160, unit, 'biHills', g => {
    const dot = (x, y, bw, col) => { g.fillStyle = col; for (let i = 0; i < bw; i++) g.fillRect(((Math.round(x) + i) % 160 + 160) % 160, Math.round(y), 1, 1) }
    for (let k = 0; k < count; k++) {
      const x = k * step + noise(k + 500) * step * .5, high = h * (.62 + noise(k + 540) * .36), top = h - high
      if (kind === 'pine') {
        for (let y = top + high * .8; y < h; y++) dot(x - 1, y, 3, bark[2])
        for (let n = 0; n < 4; n++) { // four skirts of branches, each wider than the one above
          const from = top + high * .19 * n, long = high * .27, wide = high * (.1 + n * .045)
          for (let y = 0; y < long; y++) {
            const half = Math.max(.5, wide * y / long)
            dot(x - half, from + y, Math.ceil(half * 2), pine[n % 2 ? 2 : 1])
            dot(x - half, from + y, Math.ceil(half * .7), pine[3])
          }
        }
      } else {
        const col = leaves[k % leaves.length], rr = high * .34, cy = top + rr
        for (let y = cy + rr * .6; y < h; y++) dot(x - 1, y, 3, bark[2])
        for (const [dx, dy, part] of [[-.6, .3, .72], [.6, .35, .68], [0, 0, 1]]) for (let y = -Math.floor(rr * part); y <= rr * part; y++) for (let q = -Math.floor(rr * part); q <= rr * part; q++) {
          if (q * q + y * y > (rr * part) ** 2) continue
          const light = (-q - y * 1.4) / (rr * part), stray = noise((q + 40) * 7 + (y + 40) * 131 + k) > .84 // single leaves, as on the bush
          dot(x + dx * rr + q, cy + dy * rr + y, 1, col[stray ? light > .2 ? 5 : 1 : light > .9 ? 5 : light > .3 ? 4 : light > -.5 ? 3 : 2])
        }
      }
    }
  })
}
// Mist between the trees: three soft banks that drift, lying on the ground line.
function mistBank(w, h, unit) {
  return strip(w, h, 160, unit, 'biMist', g => {
    for (let x = 0; x < 160; x += 2) for (const [n, at, thick] of [[1, .22, .1], [2, .5, .16], [1, .8, .2]]) {
      const mid = h * (at + wave(x, 160, n, at * 9) * .06), half = h * thick * (.75 + .25 * wave(x, 160, n + 1, at * 5))
      for (const [part, alpha] of [[1, '38'], [.6, '40'], [.3, '48']]) { g.fillStyle = '#f2f6f1' + alpha; g.fillRect(x, Math.round(mid - half * part), 2, Math.round(half * part * 2)) }
    }
  })
}
function ground(w, h, unit, kind, r, fallen = null) {
  const tile = 96
  return strip(w, h, tile, unit, 'biGround', g => {
    g.fillStyle = r[3]; g.fillRect(0, 0, tile, h)
    g.fillStyle = r[5]; g.fillRect(0, 0, tile, 1)
    g.fillStyle = r[4]; g.fillRect(0, 1, tile, 2)
    if (kind === 'indoor') {
      g.fillStyle = r[2]
      for (let y = 8; y < h; y += 10) g.fillRect(0, y, tile, 1)
      for (let i = 0; i < 8; i++) g.fillRect(i * 12 + (i % 2) * 5, 3 + (i % 3) * 10, 1, 8)
      return
    }
    if (kind === 'paved') { // setts, row by row, each row moved a little
      for (let y = 3, n = 0; y < h; y += 7, n++) {
        g.fillStyle = r[2]; g.fillRect(0, y + 6, tile, 1)
        for (let x = n % 2 * 6; x < tile; x += 12) {
          g.fillStyle = r[2]; g.fillRect(x, y, 1, 6)
          if (noise(x + n * 37) > .6) { g.fillStyle = r[noise(x + n * 53) > .5 ? 4 : 5]; g.fillRect(x + 1, y, 11, 6) }
        }
      }
      return
    }
    // track: a pale path under the partners
    g.fillStyle = r[4]
    if (kind !== 'water') for (let x = 0; x < tile; x++) g.fillRect(x, 9 + (noise(x) > .5 ? 1 : 0), 1, 9)
    for (let i = 0; i < Math.ceil(h / 2); i++) {
      const x = Math.floor(noise(i + 3) * (tile - 4)), y = 4 + Math.floor(noise(i + 47) * (h - 6)), lit = i % 3
      g.fillStyle = lit ? r[2] : r[5]
      if (kind === 'grass') { g.fillRect(x, y - 2, 1, 3); g.fillRect(x + 2, y - 1, 1, 2) }
      else if (kind === 'snow') g.fillRect(x, y, 3, 1)
      else if (kind === 'water') g.fillRect(x, y, 5 + i % 4, 1)
      else if (kind === 'cave' || kind === 'rock') { g.fillRect(x, y, 3, 2); g.fillRect(x + 1, y - 1, 1, 1) }
      else g.fillRect(x, y, 2, 1)
    }
    const specks = fallen || { grass: ['#fff3f6', '#ffd35c', '#f58fa8'], sand: ['#fff2dc', '#f2a48f'], water: ['#e9fbff', '#bfeaf5'], snow: ['#ffffff'], cave: ['#b896ec', '#8fd9e8'], rock: ['#ff9d6b', '#ffd0a0'] }[kind]
    for (let i = 0; i < 9; i++) {
      g.fillStyle = specks[i % specks.length]
      g.fillRect(Math.floor(noise(i + 200) * (tile - 2)), 20 + Math.floor(noise(i + 260) * Math.max(1, h - 24)), 2, 1)
    }
  })
}
// Cover the opponent hides behind: bush, snow, rocks, or a curtain box in gyms.
function bush(unit, kind, r, tint = [1, 1, 1], leaf = '') {
  const base = leaf || { grass: '#5aa84a', snow: '#cfe1ea', sand: '#b08a5c', water: '#8fd0e0', cave: '#7c6aa6', rock: '#a44939', paved: '#c98a3c', indoor: '#b5524a' }[kind], tones = base ? ramp(tinted(base, tint)) : r
  const el = canvas(46, 26, unit, 'biBush'), g = el.getContext('2d')
  for (const [cx, cy, rr] of [[10, 17, 9], [22, 13, 12], [36, 17, 9]]) for (let y = -rr; y <= rr; y++) for (let x = -rr; x <= rr; x++) {
    if (x * x + y * y > rr * rr || cy + y > 25) continue
    const lit = (-x - y * 1.4) / rr
    g.fillStyle = tones[lit > .9 ? 5 : lit > .35 ? 4 : lit > -.4 ? 3 : 2]
    if (noise((cx + x) * 7 + (cy + y) * 131) > .86) g.fillStyle = tones[lit > .35 ? 5 : 2] // stray leaf tips
    g.fillRect(cx + x, cy + y, 1, 1)
  }
  g.fillStyle = tones[1]; g.fillRect(3, 25, 40, 1)
  return el
}
function print(unit) {
  const el = canvas(9, 8, unit, ''), g = el.getContext('2d')
  g.fillStyle = '#fff4cf'
  for (const [x, y, w, h] of [[3, 3, 4, 4], [2, 4, 6, 2], [0, 2, 2, 2], [2, 0, 2, 2], [5, 0, 2, 2], [7, 2, 2, 2]]) g.fillRect(x, y, w, h)
  return el
}
const box = (className, parent) => {
  const el = document.createElement('div')
  el.className = className
  parent?.append(el)
  return el
}

/* createIntro({ root, onReveal, reduced, since })
     root      #game; the intro sits above the field canvas, below the arena and the interface
     onReveal  called once the ball has closed and the arena may show
     reduced   () => whether the system asks for reduced motion: a still scene, no ball or jog
     since     (step) => ms since the other seat started that step, so a shared picture lines up */
export function createIntro({ root, onReveal, reduced = () => false, since = () => 0 }) {
  let el = null, id = '', phase = 'idle', began = 0, endAt = 0, opts = null, timers = [], loops = [], prints = [], parts = {}, built = ''
  const later = (ms, fn) => timers.push(setTimeout(fn, ms))
  const clear = () => { timers.forEach(clearTimeout); timers = [] }
  const run = (node, frames, options) => (reduced() ? null : node.animate(frames, options))
  // Loops follow the wall clock, so scenery and steps meet at the seam between two seats.
  const loop = (node, frames, duration) => {
    const a = run(node, frames, { duration, iterations: Infinity })
    if (a) { a.currentTime = Date.now() % duration; loops.push(a) }
    return a
  }

  // With side 'left' or 'right' the scene is two seats wide and this seat shows its half.
  function build(w, h) {
    loops.forEach(a => a.cancel()); loops = []
    parts.scene?.remove(); parts.foe = null
    built = w + 'x' + h
    const { look, indoor, room, beach, floor: under, smoke, minutes, weather, team, foe, side } = opts
    const W = side ? w * 2 : w, kind = sceneryFor(look, indoor, beach, under)
    const unit = Math.max(2, Math.min(5, Math.round(h / 210)))
    const uw = Math.ceil(W / unit), uh = Math.ceil(h / unit), horizon = Math.round(uh * .56)
    const open = !indoor && kind !== 'cave' && !look.roof, clear = open ? skyOver(minutes, weather, look) : null, over = clear && smoke ? smoky(clear) : clear
    const lit = hex => ramp(over ? tinted(hex, over.tint) : hex)
    const inside = kind === 'indoor' ? room || wallOf() : null
    const land = lit(inside ? inside.floor : kind === 'paved' ? '#bdae90' : kind === 'water' ? '#5fa9c9' : kind === 'sand' && (beach || under) ? '#e6cd92' : look.land || '#9cc76e')
    const wilds = kind === 'grass' ? wildsOf(look) : null
    const far = lit(wilds?.far || { cave: '#5a5275', rock: look.rock || '#a44939', snow: '#a9bfce' }[kind] || (look.maple === 'all' || look.maple && kind === 'paved' ? '#c39a56' : '#86bfa0'))
    const scene = parts.scene = box('biScene')
    parts.stage.prepend(scene) // text and footprints stay on top
    scene.style.width = W + 'px'
    if (side === 'right') scene.style.left = -w + 'px'
    if (!inside) scene.append(sky(uw, horizon + 2, over ? over.bands : SKIES.cave, over ? over.stars : 0, unit))
    const scroll = (node, tile, seconds) => loop(node, [{ transform: 'translateX(0)' }, { transform: 'translateX(' + -tile * unit + 'px)' }], seconds * 1000)
    if (over?.clouds) {
      const c = scene.appendChild(clouds(uw, Math.round(horizon * .5), unit))
      c.style.top = Math.round(horizon * .1) * unit + 'px'
      scroll(c, 128, 24)
    }
    const back = Math.round(horizon * .46), front = Math.round(horizon * .28)
    if (inside) scroll(scene.appendChild(wallStrip(uw, horizon + 1, unit, inside, skyOver(minutes, weather, look).bands)), 160, 7)
    else for (const [height, color, edge, seed, seconds] of [[back, far[3], far[4], 1.3, 13], [front, far[2], far[3], 4.1, 7]]) {
      const n = scene.appendChild(hills(uw, height, 160, unit, color, edge, seed, kind === 'cave' || kind === 'snow' || kind === 'rock'))
      n.style.top = (horizon - height + 1) * unit + 'px'
      scroll(n, 160, seconds)
    }
    if (wilds?.trees) {
      const high = Math.round(horizon * .42), n = scene.appendChild(woods(uw, high, unit, wilds.trees, wilds.thick, over?.tint || [1, 1, 1]))
      n.style.top = (horizon - high + 1) * unit + 'px'
      scroll(n, 160, 5)
    }
    if (wilds?.mist) {
      const high = Math.round(horizon * .5), n = scene.appendChild(mistBank(uw, high, unit))
      n.style.top = (horizon - Math.round(high * .92)) * unit + 'px'
      n.style.opacity = .35 + .5 * Math.min(1, over?.tint[1] ?? 1)
      scroll(n, 160, 11)
    }
    const floor = scene.appendChild(ground(uw, uh - horizon, unit, inside && under === 'stone' ? 'paved' : kind, land, wilds?.specks))
    floor.style.top = horizon * unit + 'px'
    scroll(floor, 96, 1.5)

    const line = (horizon + 14) * unit // the line the partners walk on
    const place = (node, x, bottom) => { node.style.left = Math.round(x) + 'px'; node.style.bottom = Math.round(h - bottom) + 'px' }
    const plain = castScale(team, foe, unit, W, h)
    team.forEach((mon, i) => {
      if (!mon.sheet) return
      const m = sprite(mon.sheet, plain * (mon.size || 1))
      const x = W * .3 - (i ? Math.min(W * .16, m.w * .8) : 0)
      place(m.wrap, x - m.w / 2, line + i * 3 * unit)
      m.wrap.style.zIndex = 3 + i
      scene.append(m.wrap)
      loop(m.strip, heldFrames(m.n, m.w), m.n * 100)
      loop(m.hop, [{ transform: 'translateY(0)' }, { transform: 'translateY(' + -2 * unit + 'px)', offset: .5 }, { transform: 'translateY(0)' }], m.n * 50)
    })
    const wild = (opts.kind || 'wild') === 'wild'
    const hide = bush(Math.round(unit * 1.5), kind, land, over?.tint, wilds?.cover), bw = parseFloat(hide.style.width), bh = parseFloat(hide.style.height)
    const wrap = parts.bush = box('biHide', wild ? scene : null)
    wrap.style.width = bw + 'px'
    place(wrap, W * .74 - bw / 2, line + 2 * unit)
    if (foe?.sheet) {
      const m = sprite(foe.sheet, plain * (foe.size || 1))
      place(m.wrap, W * (wild ? .74 : .7) - m.w / 2, line)
      m.wrap.style.zIndex = 2
      scene.append(m.wrap)
      loop(m.strip, heldFrames(m.n, m.w), m.n * 160)
      // It crouches behind the cover, peeks and ducks again. Everything below the ground line is
      // clipped so it never shows under the cover.
      m.wrap.classList.add('biFoe')
      if (wild) m.wrap.style.clipPath = 'inset(-300% -50% ' + 4 * unit + 'px)' // shaking lifts the bottom edge a little, so clip a few pixels more
      const y = up => 'translateY(' + Math.round(m.tall - up) + 'px)' // height of the head above ground
      const low = y(bh * .7), peek = y(bh * .8 + m.tall * .38)
      // Everybody else stands there in the open and only hops when it begins.
      const stand = 'translateY(0)'
      if (!wild) m.leap = [{ transform: stand }, { transform: 'translateY(' + -Math.round(m.tall * .3) + 'px)', offset: .5 }, { transform: stand }]
      else m.leap = [{ transform: low }, { transform: y(bh + m.tall * 1.15), offset: .6, easing: 'ease-in' }, { transform: y(bh * .75 + m.tall) }]
      if (!wild) m.hop.style.transform = stand
      else if (reduced()) m.hop.style.transform = peek
      else m.peek = loop(m.hop, [{ transform: low }, { transform: low, offset: .3 }, { transform: peek, offset: .42 }, { transform: peek, offset: .7 }, { transform: low, offset: .82 }, { transform: low }], 1700)
      parts.foe = m
    }
    loop(wrap, [{ transform: 'rotate(0)' }, { transform: 'rotate(-3deg)', offset: .25 }, { transform: 'rotate(3deg)', offset: .75 }, { transform: 'rotate(0)' }], 850)
    wrap.append(hide)
    if (over?.fall) {
      const drops = scene.appendChild(falling(uw, uh, unit, over.fall)), slow = over.fall === 'snow'
      drops.style.top = drops.style.left = -FALL * unit + 'px'
      drops.style.zIndex = 6
      loop(drops, [{ transform: 'translate(0,0)' }, { transform: 'translate(0,' + FALL * unit + 'px)' }], slow ? 3200 : 420)
    }
  }
  // A walk or idle strip inside a window one frame wide.
  function sprite(sheet, scale) {
    const s = Math.max(1, Math.round(scale * 2) / 2)
    const wrap = box('biMon'), hop = box('biHop', wrap), view = box('biView', hop), copy = document.createElement('canvas')
    copy.width = sheet.canvas.width; copy.height = sheet.canvas.height
    copy.getContext('2d').drawImage(sheet.canvas, 0, 0)
    const w = sheet.w * s
    copy.style.width = copy.width * s + 'px'; copy.style.height = copy.height * s + 'px'
    view.style.width = w + 'px'; view.style.height = copy.style.height
    wrap.style.width = w + 'px'
    view.append(copy)
    return { wrap, hop, strip: copy, w, n: sheet.n, tall: sheet.tall * s }
  }
  // The two halves of the ball: shut closes from outside to the middle, open reverses it.
  const HALF = { top: 'translateY(-104%)', bottom: 'translateY(104%)' }
  let skip = 0 // ms to catch up with the other seat
  const follow = step => { skip = opts.side && !reduced() ? Math.max(0, Math.min(500, since(id + step))) : 0 }
  function halves(shut, delay, duration, easing) {
    const list = []
    for (const k of ['top', 'bottom']) {
      const frames = [{ transform: HALF[k] }, { transform: 'translateY(0)' }]
      list.push(run(parts[k], shut ? frames : frames.reverse(), { duration, delay, easing, fill: 'forwards' }))
    }
    const dot = [{ transform: 'scale(0)', opacity: 0 }, { transform: 'scale(1)', opacity: 1 }]
    list.push(run(parts.dot, shut ? dot : dot.reverse(), { duration: duration * .7, delay: shut ? delay + duration * .5 : delay, easing: shut ? 'cubic-bezier(.3,1.7,.5,1)' : 'ease-in', fill: 'forwards' }))
    // A shared picture needs absolute start times: "next frame" by default differs between seats.
    if (opts.side) for (const a of list) if (a) a.startTime = performance.now() - skip
    return list.filter(Boolean)
  }
  let opening = []

  const api = {
    get id() { return id },
    // The intro still covers the arena.
    get busy() { return phase === 'closing' || phase === 'running' || phase === 'ending' },
    /* start({ id, width, height, shot, look, indoor, minutes, weather, team, foe, side, line, expected })
         shot       canvas with the field as the fight began, optional
         kind       'wild' (hides behind cover) or who else is met, see introLine
         team, foe  { sheet, size }: sheet from art.walkStrip, may be null; size: how large the battle draws it */
    start(o) {
      api.stop()
      opts = o; id = o.id; began = performance.now()
      el = box('battleIntro')
      el.setAttribute('aria-hidden', 'true')
      if (o.side) el.dataset.side = o.side
      parts = { stage: box('biStage', el) }
      build(o.width, o.height)
      if (o.shot) { o.shot.className = 'biShot'; el.append(o.shot) }
      const foot = box('biFoot', parts.stage)
      parts.line = box('biLine', foot)
      parts.line.textContent = o.line
      const row = box('biPrints', foot)
      prints = Array.from({ length: PRINTS }, (_, k) => {
        const p = box('biPrint', row)
        p.append(print(2))
        return p
      })
      for (const k of ['top', 'bottom', 'dot']) parts[k] = box('biHalf ' + k, el)
      parts.dot.className = 'biDot'
      root.insertBefore(el, root.querySelector('#ui'))
      const { close, hold, open } = TIMES
      if (reduced()) {
        o.shot?.remove()
        phase = 'running'
        prints.forEach((p, k) => { if (k < PRINTS - 1) p.style.opacity = 1 })
        return
      }
      phase = 'closing'
      follow(':close')
      began -= skip
      halves(true, 0, close, 'cubic-bezier(.5,0,.8,.4)')
      // At the moment it closes, the field shot is swapped for the scenery. All scheduled at once,
      // so it finishes even while the arena blocks the main thread.
      if (o.shot) run(o.shot, [{ opacity: 1 }, { opacity: 0 }], { duration: 1, delay: Math.max(0, close - skip), fill: 'forwards' })
      opening = halves(false, close + hold, open, 'cubic-bezier(.3,.7,.3,1)')
      prints.forEach((p, k) => {
        const delay = printDelay(k, o.expected || DEFAULT_LOAD)
        if (delay != null) p.fill = run(p, [{ opacity: .28, transform: 'scale(.7)' }, { opacity: 1, transform: 'scale(1.25)', offset: .6 }, { opacity: 1, transform: 'scale(1)' }],
          { duration: 260, delay: close + delay, fill: 'both' })
      })
      later(Math.max(0, close + hold - skip), () => { if (phase === 'closing') phase = 'running' })
    },
    // Replace the line (waiting for a friend, starting soon).
    say(text) { if (el && parts.line.textContent !== text) parts.line.textContent = text },
    // The view was resized (split view, rotation): lay the scenery out again. One or two pixels,
    // from rounding half a screen, do not count.
    resize(w, h) {
      const [bw, bh] = built.split('x').map(Number)
      if (el && phase !== 'done' && (Math.abs(w - bw) > 2 || Math.abs(h - bh) > 2)) build(w, h)
    },
    // A sprite sheet arrived late: add it and lay out again.
    cast(team, foe) { if (el && phase !== 'done') { Object.assign(opts, { team, foe }); build(...built.split('x').map(Number)) } },
    /* Asked repeatedly once the arena is ready; true means the arena may show. The first call
       starts the ending (opponent jumps out, ball closes) and onReveal follows. left is the time to
       the start of the fight in seconds. If the ending no longer fits, open right away; an ending
       under way is cut short only when timers ran late or the fight has begun, because nobody
       should take hits behind the intro. */
    ready(left = Infinity) {
      if (phase === 'idle' || phase === 'done') return true
      if (phase === 'ending' ? left <= 0 || performance.now() >= endAt : left * 1000 < TIMES.hop + TIMES.shut + 30 + TIMES.reveal) {
        clear()
        phase = 'done'
        return true
      }
      if (phase === 'ending') return false
      const finish = () => { phase = 'done'; onReveal() }
      const finishIn = ms => { endAt = performance.now() + ms; later(ms, finish) }
      if (reduced()) { phase = 'done'; api.open(); return true }
      // Use the time, not phase: a blocked main thread delays timers after the ball has really
      // opened.
      const past = api.elapsed(), early = past < TIMES.close + TIMES.hold
      phase = 'ending'
      clear()
      follow(':end')
      if (early) {
        // The arena was ready early: skip the jog and open as soon as the ball has closed.
        opening.forEach(a => a.cancel())
        finishIn(Math.max(0, TIMES.close - past) + 60)
        return false
      }
      prints.forEach(p => { p.fill?.finish(); p.style.opacity = 1 })
      run(prints[PRINTS - 1], [{ opacity: .28, transform: 'scale(.7)' }, { opacity: 1, transform: 'scale(1.5)' }, { opacity: 1, transform: 'scale(1)' }], { duration: TIMES.hop, fill: 'both' })
      if (parts.foe) {
        // Write the landing pose into the style and cancel the peek loop: with fill alone, WebKit
        // shows the peek again after the jump and the opponent blinks.
        const { hop, leap, peek } = parts.foe
        hop.style.transform = leap.at(-1).transform
        peek?.cancel()
        run(hop, leap, { duration: TIMES.hop + 60, easing: 'ease-out' })
      }
      halves(true, TIMES.hop, TIMES.shut, 'ease-in')
      finishIn(Math.max(0, TIMES.hop + TIMES.shut + 30 - skip))
      return false
    },
    /* Reveal: the ball opens (button: the round button shrinks along, or just hides), the arena, if
       any, unfolds from the middle, then the intro is removed. */
    open(arena, button = true) {
      if (!el || phase !== 'done') return
      const node = el, old = loops
      // The ball still covers everything: what lies above the field takes its place for the battle now, not when
      // the ball is gone (css/battle.css).
      node.dataset.opening = ''
      el = null; loops = []
      clear()
      const gone = () => { old.forEach(a => a.cancel()); node.remove() }
      if (reduced()) return gone()
      follow(':open')
      if (!button) parts.dot.style.visibility = 'hidden'
      parts.stage.remove()
      opts.shot?.remove()
      // A blurred field sits on both sides (battle_backdrop): show it as the ball opens, without a
      // jump when the intro is removed.
      if (root.querySelector(':scope > #battleBackdrop')) node.style.background = 'none'
      halves(false, 0, TIMES.reveal, 'cubic-bezier(.3,.6,.3,1)')
      // An enlarged arena is already cropped top and bottom (data-battle in CSS), so stop at that
      // crop.
      const open = arena && getComputedStyle(arena).clipPath
      arena?.animate([{ clipPath: 'inset(50% 0)' }, { clipPath: open && open !== 'none' ? open : 'inset(0)' }], { duration: TIMES.reveal, easing: 'cubic-bezier(.3,.6,.3,1)' })
      setTimeout(gone, TIMES.reveal + 40)
    },
    // Milliseconds since the start, to remember the load time.
    elapsed: () => performance.now() - began,
    stop() {
      clear()
      loops.forEach(a => a.cancel()); loops = []
      root.querySelectorAll(':scope > .battleIntro').forEach(n => n.remove())
      el = null; id = ''; phase = 'idle'; prints = []; parts = {}; opening = []; opts = null; built = ''
    },
  }
  return api
}
