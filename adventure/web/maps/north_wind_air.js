// North Wind Mountain: what lies on top of everything: gusts, light, bubbles, gauges, and the sounds.
import { tr } from '../i18n.js'
import { joinedPicture } from '../world/watcher.js'
import { gauge, swing } from './north_wind_bridge.js'
import { DECK, DECK_BOTTOM, DECK_TOP, INK, TILE, at, clamp, clock, drift, ease, span, wind } from './north_wind_kit.js'
import { bubble, heart } from './north_wind_people.js'
import { TANG_CALL, WALK, sky, track } from './north_wind_story.js'

const POP = {
  heart: (art, x, y, k) => { for (let n = 0; n < 3; n++) heart(art, x - 9 + n * 9 + Math.sin(k * 6 + n) * 2, y - 34 - k * 16 - n % 2 * 6, .9) },
  home: (art, x, y, k) => POP.heart(art, x, y - 12, k),
  baa: (art, x, y, k) => POP.heart(art, x, y - 8, k),
  spin: (art, x, y, k) => POP.heart(art, x, y - 8, k),
  twirl: (art, x, y, k) => { for (let n = 0; n < 6; n++) art.oval(x + Math.cos(k * 8 + n) * (8 + k * 12), y - 10 + Math.sin(k * 8 + n) * 5, 1.8, 1.8, '#bff0a5') },
  nail: (art, x, y, k) => { for (let n = 0; n < 4; n++) art.rect(x - 1 + Math.cos(n * 1.6) * k * 24, y - 8 + Math.sin(n * 1.6) * k * 18, 2, 2, '#fff1a8') },
  clang: (art, x, y, k) => { for (let n = 0; n < 7; n++) art.rect(x + Math.cos(n * .9) * k * 40, y - 6 + Math.sin(n * .9) * k * 26, 3, 2, n % 2 ? '#ffe27a' : '#ffffff') },
  clank: (art, x, y, k) => POP.clang(art, x, y, k * .6),
  gate: (art, x, y, k) => POP.clang(art, x, y - 8, k * .4),
  push: (art, x, y, k) => { for (const s of [-1, 1]) art.line(x + s * (22 + k * 14), y - 12, x + s * (28 + k * 14), y - 15, '#fff6dc', 2) },
  catch: (art, x, y, k) => { for (let n = 0; n < 8; n++) art.line(x + Math.cos(n * .785) * (8 + k * 20), y - 8 + Math.sin(n * .785) * (8 + k * 14), x + Math.cos(n * .785) * (13 + k * 24), y - 8 + Math.sin(n * .785) * (11 + k * 18), '#ffe27a', 2) },
  plop: (art, x, y, k) => { for (let n = 0; n < 5; n++) art.oval(x - 14 + n * 7, y - Math.sin(k * 3) * 9 + n % 2 * 3, 3, 2.4, '#eef5f8aa') },
  dash: (art, x, y, k) => POP.plop(art, x, y, k),
  bonk: (art, x, y, k) => { for (let n = 0; n < 3; n++) art.rect(732 - 12 + n * 12 + Math.sin(k * 14 + n) * 2, 372 - 50 - k * 8, 4, 4, '#ffda4a') },
  burp: (art, x, y, k) => { art.oval(x - 12 - k * 9, y - 13 - k * 7, 4 + k * 4, 3 + k * 3, '#f4f9fb99') },
  burp2: (art, x, y, k) => { if (k > 1.4) POP.burp(art, x, y, k - 1.4) },
  snow: (art, x, y, k) => { for (let n = 0; n < 7; n++) art.oval(x + Math.cos(n) * k * 26, y - 14 + Math.sin(n) * k * 14 + k * k * 12, 2.6, 2.6, '#ffffff') },
  gift: (art, x, y, k) => POP.heart(art, x, y - 24, k),
  flex: (art, x, y, k) => { for (let n = 0; n < 4; n++) { const a = n * 1.57 + k * 2; art.rect(x + Math.cos(a) * 27, y - 26 + Math.sin(a) * 17, 3, 3, '#ffe27a') } },
}
const LASTS = { heart: 1.6, home: 1.6, baa: 1.6, spin: 1.6, gift: 2.6, flex: 1.6, bonk: 1.1, burp2: 2.4, snow: 1.1 }
export function overlay(art, c, trip, view, t, ids) {
  const north = trip?.north
  if (!north) return
  const { x, y, w, h } = view
  if (!north.nest) sky(art, c, north, t, ids)
  // Snow slants before a gust, then turns into white streaks.
  if (wind.force > .4) {
    const k = span(wind.force, .4, 1), n = Math.round(w * h / 3400 * (.5 + k)), wide = w + 80, tall = h + 80
    for (let i = 0; i < n; i++) {
      const u = x - 40 + ((art.rnd(i + 5) * wide + drift[0] * 1.6 + t * 9) % wide + wide) % wide, v = y - 40 + ((art.rnd(i + 77) * tall + drift[1] * 1.6 + t * 30) % tall + tall) % tall
      const long = 6 + k * 24 * (.5 + art.rnd(i + 9))
      art.line(u, v + 1.5, u - wind.x * long, v + 1.5 - wind.y * long, '#6f9cb477', 1 + k)
      art.line(u, v, u - wind.x * long, v - wind.y * long, '#ffffff', 1 + k * .5)
    }
  }
  if (wind.phase === 'gust') for (let i = 0; i < 4; i++) {
    // Large curling gusts show the direction at a glance.
    const wide = w + 200, tall = h + 160, u = x - 100 + ((art.rnd(i + 301) * wide + drift[0]) % wide + wide) % wide, v = y - 80 + ((art.rnd(i + 333) * tall + drift[1]) % tall + tall) % tall
    c.save(); c.translate(u, v); c.rotate(Math.atan2(wind.y, wind.x)); c.globalAlpha = span(wind.force, .5, 1) * .85
    for (const [dy, color, width] of [[1.5, '#6f9cb4', 3], [0, '#ffffff', 2]]) { c.strokeStyle = color; c.lineWidth = width; c.lineCap = 'round'; c.beginPath(); c.moveTo(-54, dy); c.quadraticCurveTo(-20, dy - 5, 10, dy); c.arc(12, dy - 8, 8, Math.PI / 2, -Math.PI, true); c.stroke(); c.beginPath(); c.moveTo(-40, dy + 9); c.quadraticCurveTo(-14, dy + 5, 22, dy + 8); c.stroke() }
    c.restore()
  }
  if (north.step === 'walk') {
    // The wind has dropped and the sun reaches the mountain.
    const k = clock('walk', north.walk, t), glow = Math.min(span(k, 0, 3), 1) * .8
    c.save()
    c.globalAlpha = glow * .13; art.rect(x, y, w, h, '#ffb469')
    for (let n = 0; n < 4; n++) {
      c.globalAlpha = glow * (.1 + Math.sin(t * .6 + n) * .03)
      const a = x + w * (.05 + n * .27)
      c.beginPath(); c.moveTo(a + 60, y); c.lineTo(a + 110, y); c.lineTo(a + 20, y + h); c.lineTo(a - 70, y + h); c.closePath(); c.fillStyle = '#fff0b8'; c.fill()
    }
    c.restore()
    for (const [who, from, to, text] of [['mubo', .3, 2.8, tr('我自己走。')], ['tang', 8.3, 11, tr('爷爷！你看，十个了！')], ['mubo', 11.2, 14.2, tr('走，爷爷陪你堆第十一个。')]])
      if (k > from && k < to) { const [u, v] = track(WALK[who], k); bubble(c, clamp(u, x + 70, x + w - 70), Math.max(y + 24, v - (who === 'tang' ? 32 : 34)), text, Math.min(span(k, from, from + .25), 1 - span(k, to - .25, to))) }
    if (k > 9.2 && k < 12) for (let n = 0; n < 4; n++) heart(art, 760 + n * 13 + Math.sin(t * 3 + n) * 3, 226 - (k - 9.2) * 8 - n % 2 * 7, .9)
  } else if (north.step === 'gather' && t % TANG_CALL < 2.2) {
    const [u, v] = at(36, 8)
    if (u > x && u < x + w && v > y - 30 && v < y + h) bubble(c, clamp(u, x + 50, x + w - 50), Math.max(y + 22, v - 32), tr('爷爷——！'), Math.min(1, (2.2 - t % TANG_CALL) * 4))
  }
  for (const [n, kind, u, v, age] of north.fx) {
    const k = clock('fx' + n, age, t)
    if (POP[kind] && k < (LASTS[kind] || .7)) { c.save(); c.globalAlpha = clamp(((LASTS[kind] || .7) - k) * 4, 0, 1); POP[kind](art, u, v, k); c.restore() }
  }
  // The strength gauge for building.
  if (north.ready) {
    // Gauges have fixed positions on the bridge, so that both halves of a merged view join into
    // one.
    if (north.rope && north.rope[0] === 'ready') gauge(art, c, DECK, clamp(DECK_BOTTOM - 52, y + 40, y + h - 60), 74, swing(0, clock('mark', north.rope[1], t)), .28, .72)
    if (north.beam) {
      const [tilt, grow] = north.beam, [, k] = ease('tilt', 0, tilt * 40, t), u = DECK, v = clamp(DECK_TOP + 44, y + 40, y + h - 60)
      art.rect(u - 41, v - 2, 82, 11, INK); art.rect(u - 39, v, 78, 7, '#5d6f7c'); art.rect(u - 19, v, 38, 7, '#7ed08a'); art.oval(u + clamp(k, -36, 36), v + 3.5, 5, 5, INK); art.oval(u + clamp(k, -36, 36), v + 3.5, 3.8, 3.8, Math.abs(tilt) < .5 ? '#fffbe0' : '#ffb14a')
      art.rect(u - 41, v + 12, 82, 6, INK); art.rect(u - 40, v + 13, 80 * grow, 4, '#ffe27a')
    }
    if (north.studs !== undefined) {
      const v = clamp(DECK_TOP + 50, y + 40, y + h - 60)
      art.rect(DECK - 52, v - 5, 104, 14, INK)
      for (let n = 0; n < 8; n++) { art.oval(DECK - 43 + n * 12.3, v + 2, 4.4, 4.4, '#5d6f7c'); if (n < north.studs) art.oval(DECK - 43 + n * 12.3, v + 2, 3.6, 3.6, '#ffe27a') }
      const turn = north.studs % 2, b = (turn ? DECK_TOP - 34 : DECK_BOTTOM - 40) - Math.abs(Math.sin(t * 6)) * 6
      if (north.studs < 8) { c.fillStyle = joinedPicture() || turn === north.side ? '#ffe27a' : '#cfdbe3'; c.beginPath(); c.moveTo(DECK - 8, b); c.lineTo(DECK + 8, b); c.lineTo(DECK, b + 10); c.fill() }
    }
  }
  if (north.got !== undefined && north.pot && north.nails?.length + north.got > 0) {
    // Nails collected.
    const u = north.pot[0], v = north.pot[1] - 36
    art.rect(u - 26, v - 5, 52, 12, INK); for (let n = 0; n < 8; n++) art.rect(u - 23 + n * 6, v - 2, 3, 6, n < north.got ? '#e3eaef' : '#55636f')
  }
}

// ---- Sound: short existing cues, played only by the nearest seat, so couch play does not double
// them ----
const CUES = {
  nail: ['rockSearch', 7], clang: ['shopBell', -4], clank: ['rockSearch', -3], gate: ['door', 0], home: ['itemGet', 0], catch: ['confirm', 3],
  plop: ['bump', -5], burp: ['bump', 6], burp2: ['bump', 6], bonk: ['bump', 0], push: ['ui', 4], dash: ['rustle', 5], twirl: ['treeShake', 5],
  spin: ['treeShake', 7], baa: ['talk', -3], heart: ['ui', 9], snow: ['rustle', 0], flex: ['jump', -4], gift: ['itemGet', 2],
}
let heard = -1, phase = ''
export function sounds(state, me) {
  const north = state.scene.trip?.north, out = []
  if (!north) { phase = ''; return out }
  const mine = state.players[me], gap = (p, x, y) => Math.hypot(p.pos[0] - x, p.pos[1] - y)
  const nearest = (x, y) => gap(mine, x, y) < 330 && !state.players.some((p, i) => i !== me && p && !state.solo && p.region === mine.region && gap(p, x, y) < gap(mine, x, y) - 1)
  if (north.fx.length && north.fx.at(-1)[0] < heard) heard = -1 // the server restarted and counts from the beginning
  for (const [id, kind, x, y, age] of north.fx) {
    if (id <= heard) continue
    heard = id
    if (CUES[kind] && age < 1.2 && nearest(x, y)) out.push([CUES[kind][0], { pitch: CUES[kind][1] }])
  }
  // A rising gust is only heard on the snow slope; the wind calms once the bridge stands.
  if (north.wind[0] !== phase) { phase = north.wind[0]; if (phase === 'warn' && nearest(16 * TILE, 32 * TILE)) out.push(['rustle', { pitch: -7 }]) }
  return out
}
