// North Wind Mountain: what lies on top of everything: gusts, light, bubbles, gauges, and the sounds.
import { tr } from '../i18n.js'
import { RAIN } from '../weather.js'
import { gauge, swing } from './north_wind_bridge.js'
import { DECK, DECK_BOTTOM, DECK_TOP, INK, TILE, clamp, clock, drift, ease, lowSun, span, wind } from './north_wind_kit.js'
import { bubble, heart } from './north_wind_people.js'
import { WALK, sky, track } from './north_wind_story.js'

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
// The narrator, in one line at the lower edge.
function caption(c, u, v, text) {
  c.font = 'bold 10px system-ui'; c.textAlign = 'center'
  const w = c.measureText(text).width + 22
  c.fillStyle = '#253342dd'; c.beginPath(); c.roundRect(u - w / 2, v - 14, w, 20, 10); c.fill(); c.fillStyle = '#fff6e2'; c.fillText(text, u, v)
}
// Falling snow. White on white cannot be seen, so each flake near the eye has a blue-grey lower edge.
let falls = 0, fell = 0
function snowing(c, art, trip, view, t) {
  const want = RAIN[trip.sky] || 0, dt = t - fell
  fell = t
  falls = dt > 2 || dt < 0 ? want : falls + (want - falls) * (1 - Math.exp(-dt * .8))
  if (falls < .02) return
  const { x, y, w, h } = view, n = Math.round(w * h / 1500 * falls), wide = w + 40, tall = h + 40
  const wrap = (v, size) => (v % size + size) % size
  c.save(); c.globalAlpha = .9
  for (const [drop, color] of [[1, '#8fa9c4'], [0, '#ffffff']]) {
    c.fillStyle = color; c.beginPath()
    for (let i = 0; i < n; i++) {
      const size = i % 7 ? i % 3 ? 2 : 3 : 4, pace = 20 + size * 11
      c.rect(Math.round(x - 20 + wrap(art.rnd(i + 401) * wide - t * (8 + falls * 14) + drift[0] * .6 + Math.sin(t * 1.4 + i) * 6 - x, wide)),
        Math.round(y - 20 + wrap(art.rnd(i + 433) * tall + t * pace + drift[1] * .3 - y, tall)) + drop, size, size)
    }
    c.fill()
  }
  c.restore()
}
const LASTS = { heart: 1.6, home: 1.6, baa: 1.6, spin: 1.6, gift: 2.6, flex: 1.6, bonk: 1.1, burp2: 2.4, snow: 1.1 }
// How high a line lies at the lower edge of the view: where it covers neither a trainer with the name over the head,
// nor a partner, nor one of the village. people: where all of them stand.
export function captionAt({ x, y, w, h }, half, people) {
  const covers = v => people.filter(([a, b]) => Math.abs(a - x - w / 2) < half + 14 && b > y && b - 48 < v + 6 && b + 6 > v - 14).length
  let best = y + h - 34, least = covers(best)
  for (let v = best - 12; least && v > y + 34; v -= 12) if (covers(v) < least) { best = v; least = covers(v) }
  return best
}
// Whose blow is next: an arrow beside that trainer, in the colour of "1P" or "2P". Above the head it lay on the gauge
// for one of them and outside the picture for the other. Where a partner or Machamp hammers it points down at the post,
// in white. Returns [x, y, colour, aside]: the end it starts from.
export function turnMark(north, trainers) {
  const at = trainers[north.turn]
  return at ? [at[0] - 38, at[1] - 22, ['#ffcf4d', '#6fd0ff'][north.turn], true] : [DECK, north.studs % 2 ? DECK_TOP - 34 : DECK_BOTTOM - 40, '#f4f9fb']
}
// people: where the trainers and their partners stand.
// trainers: where each seat stands, or null.
export function overlay(art, c, trip, view, t, ids, people = [], trainers = []) {
  const north = trip?.north
  if (!north) return
  const { x, y, w, h } = view
  if (!north.nest) sky(art, c, north, t, ids)
  snowing(c, art, trip, view, t)
  // A gust: flakes in handfuls that fly with it, mist of snow low over the ground, and a few curls.
  if (wind.force > .4) {
    const k = span(wind.force, .4, 1), n = Math.round(w * h / 5200 * (.4 + k)), wide = w + 80, tall = h + 80
    for (let i = 0; i < n; i++) {
      const u = x - 40 + ((art.rnd(i + 5) * wide + drift[0] * (1.2 + i % 3 * .3) + t * 9) % wide + wide) % wide, v = y - 40 + ((art.rnd(i + 77) * tall + drift[1] * (1.2 + i % 3 * .3) + t * 26 + Math.sin(t * 3 + i) * 7) % tall + tall) % tall, r = i % 5 ? 1.4 : 2.2
      art.oval(u, v + 1, r, r, '#9db6cc88'); art.oval(u, v, r, r, '#ffffff')
    }
    for (let i = 0; i < 7; i++) {
      const far = w + 320, u = x - 160 + ((art.rnd(i + 201) * far + drift[0] * .8) % far + far) % far, v = y + ((art.rnd(i + 222) * tall + drift[1] * .8) % tall + tall) % tall
      c.save(); c.globalAlpha = k * .34; for (let q = 0; q < 4; q++) art.oval(u - q * 26 * Math.sign(wind.x || 1), v + Math.sin(t * 2 + q + i) * 3, 36 - q * 5, 4 - q * .6, '#ffffff'); c.restore()
    }
  }
  if (wind.phase === 'gust') for (let i = 0; i < 3; i++) {
    const wide = w + 200, tall = h + 160, u = x - 100 + ((art.rnd(i + 301) * wide + drift[0]) % wide + wide) % wide, v = y - 80 + ((art.rnd(i + 333) * tall + drift[1]) % tall + tall) % tall
    c.save(); c.translate(u, v); c.rotate(Math.atan2(wind.y, wind.x)); c.globalAlpha = span(wind.force, .5, 1) * .7
    for (const [dy, color, width] of [[1.5, '#7f9fb8', 2.6], [0, '#ffffff', 1.8]]) { c.strokeStyle = color; c.lineWidth = width; c.lineCap = 'round'; c.beginPath(); c.moveTo(-54, dy); c.quadraticCurveTo(-20, dy - 5, 10, dy); c.arc(12, dy - 8, 8, Math.PI / 2, -Math.PI, true); c.stroke(); c.beginPath(); c.moveTo(-40, dy + 9); c.quadraticCurveTo(-14, dy + 5, 22, dy + 8); c.stroke() }
    c.restore()
  }
  // The low sun: gold, in the morning rose, from the side where it stands; blue shade on the other.
  const [low, morning] = north.step === 'walk' || north.step === 'soup' ? [0] : lowSun(north, trip.sky)
  if (low) {
    const g = c.createLinearGradient(morning ? x + w : x, y, morning ? x : x + w, y + h)
    g.addColorStop(0, morning ? '#ff9f8c' : '#ff9a3c'); g.addColorStop(.6, morning ? '#e8a4b8' : '#f08a5a'); g.addColorStop(1, '#8a7ad0')
    c.save(); c.globalCompositeOperation = 'soft-light'; c.globalAlpha = low * .75; c.fillStyle = g; c.fillRect(x, y, w, h)
    c.globalCompositeOperation = 'source-over'; c.globalAlpha = low * .1; c.fillRect(x, y, w, h); c.restore()
  }
  // Words over their heads: called across the gorge, or said on the bridge.
  const says = (u, v, text, k, from, to, beside = false) => { if (k > from && k < to) bubble(c, beside ? u : clamp(u, x + 80, x + w - 80), clamp(v, y + (north.step === 'walk' ? 18 : 52), y + h - 14), text, Math.min(span(k, from, from + .25), 1 - span(k, to - .25, to)), beside) }
  const of = key => { const p = north.folk.find(q => q[0] === key); return p ? [p[1], p[2] - 34] : null }
  if (north.step === 'walk') {
    // The wind has dropped and the sun reaches the mountain.
    const k = clock('walk', north.walk, t), glow = Math.min(span(k, 0, 4), 1) * .8
    c.save()
    c.globalAlpha = glow * .13; art.rect(x, y, w, h, '#ffb469')
    for (let n = 0; n < 4; n++) {
      c.globalAlpha = glow * (.1 + Math.sin(t * .6 + n) * .03)
      const a = x + w * (.05 + n * .27)
      c.beginPath(); c.moveTo(a + 60, y); c.lineTo(a + 110, y); c.lineTo(a + 20, y + h); c.lineTo(a - 70, y + h); c.closePath(); c.fillStyle = '#fff0b8'; c.fill()
    }
    c.restore()
    for (const [who, from, to, text] of [['mubo', 2.6, 5.2, tr('我自己走。')], ['tang', 12.1, 14.9, tr('爷爷！你看，十个了！')], ['mubo', 15, 17.9, tr('走，爷爷陪你堆第十一个。')]]) { const [u, v] = track(WALK[who], k); const over = v - (who === 'tang' ? 46 : 40), high = over - 18 > y && from !== 15; says(u, high ? over : v - 16, text, k, from, to, !high) }
    if (k > 12 && k < 15.5) for (let n = 0; n < 4; n++) heart(art, 780 + (n % 2 ? 1 : -1) * (25 + n * 3 + Math.sin(t * 3 + n) * 2), 236 - ((k - 12) * 9 + n * 7) % 28, .9)
  } else if (north.show?.[0] === 'nest') {
    const k = clock('nest', north.show[1], t), p = of('north_tang')
    if (p) says(...p, tr('它也是在修自己的家呀。'), k, 2, 5)
    c.save(); c.globalAlpha = Math.min(span(k, 5.4, 5.8), 1 - span(k, 8.6, 9)); if (c.globalAlpha > 0) { const text = tr('怪力把剩下的绳子全捧了上去。'); c.font = 'bold 10px system-ui'; caption(c, x + w / 2, captionAt(view, c.measureText(text).width / 2 + 11, [...people, ...north.folk.map(q => [q[1], q[2]])]), text) } c.restore()
  } else if (north.step === 'bird' && north.since < 4) {
    const p = of('north_mubo'); if (p) says(...p, tr('哎！我的绳子！'), clock('bird', north.since, t), .8, 3.8)
  } else if (north.cry) {
    const [what, age] = north.cry, k = clock('cry' + what, age, t), p = of('north_tang')
    if (p) says(...p, { north_tang: tr('爷爷——！我今天又堆了一个雪人——！'), north_rope: tr('是绳子——！'), stone: tr('是钉子——！'), timber: tr('好大一根木头——！'), north_man: tr('那边也有一个——！') }[what] || '', k, 0, 3.3)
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
      if (north.studs < 8) {
        const [u, b, color, aside] = turnMark(north, trainers), hop = Math.abs(Math.sin(t * 6)) * 6
        const at = (along, across) => aside ? [u - hop + along, b + across] : [u + across, b - hop + along]
        for (const [r, fill] of [[3, INK], [0, color]]) { c.fillStyle = fill; c.beginPath(); c.moveTo(...at(-r, -11 - r)); c.lineTo(...at(-r, 11 + r)); c.lineTo(...at(13 + r * 1.4, 0)); c.fill() }
      }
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
