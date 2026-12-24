// The twelve people of Tide Town without a shop (server/stories/tide_folk.py): their looks and what
// their hands do. (u, v) is the ground point; everything moves on the clock of the page.
import { DRESS } from './tide_folk_looks.js'

const K = '#2a2030'
export const folkLook = (art, name) => DRESS[name] && art.dressed(...DRESS[name])
// Children are smaller, and somebody who works in the rain holds no umbrella.
export const folkSize = name => name === '滴滴' || name === '哒哒' ? .78 : name === '小枣' ? .9 : 1
export const isFolk = name => name in DRESS
export const holdsUmbrella = act => !['crate', 'carry', 'splash', 'net', 'fish', 'letters', 'post'].includes(act)

// Paints what somebody holds or does. hop: how far the figure itself is lifted now (folkHop).
export function folkHop(kind, u, t) {
  if (kind === 'hop' || kind === 'splash') return Math.abs(Math.sin(t * 5 + u)) * 6
  if (kind === 'laugh') return Math.abs(Math.sin(t * 9 + u)) * 2
  return 0
}
export function folkAct(art, c, kind, u, v, t) {
  const r = (x, y, w, h, color) => { c.fillStyle = color; c.fillRect(u + x, v + y, w, h) }
  const line = (a, b, d, e, color, w = 1) => { c.strokeStyle = color; c.lineWidth = w; c.beginPath(); c.moveTo(u + a, v + b); c.lineTo(u + d, v + e); c.stroke() }
  const bar = (a, b, d, e, color) => { line(a, b, d, e, K, 4); line(a, b, d, e, color, 2) }
  const box = (x, y, w, h, color, top) => { r(x - 1, y - 1, w + 2, h + 2, K); r(x, y, w, h, color); r(x, y, w, 2, top) }
  const fish = (x, y, color = '#8cc8de') => { art.oval(u + x, v + y, 6, 3.4, K); art.oval(u + x, v + y, 5, 2.4, color); r(x + 5, y - 3, 3, 6, K); r(x + 5, y - 2, 2, 4, color); r(x - 3, y - 1, 1, 1, K) }
  const s = Math.sin(t * 4 + u)
  switch (kind) {
    case 'fish': { // slaps one down, holds one up
      const k = (t + u) % 5
      if (k < 3.4) { fish(1, -6 + s); if (k % 1.1 < .3) line(9, -12, 12, -15, '#dff6ff') } else fish(1, -29 - Math.sin((k - 3.4) * 2) * 3, '#f0a07a')
      break
    }
    case 'weigh': line(-9, -13, 9, -13 + s, K, 2); line(-8, -13, -8, -7, K); line(8, -13 + s, 8, -7 + s, K); art.oval(u - 8, v - 6, 4, 2, '#c3c9d3'); art.oval(u + 8, v - 6 + s, 4, 2, '#c3c9d3'); break
    case 'basket': case 'apples': {
      art.oval(u, v - 6, 9, 5, K); art.oval(u, v - 6, 8, 4, '#c08a55'); art.oval(u, v - 8, 7, 2.6, '#7d5238')
      if (kind === 'apples') for (const [x, y] of [[-4, -9], [0, -10], [4, -9]]) { art.oval(u + x, v + y, 2.8, 2.6, K); art.oval(u + x, v + y, 2, 1.8, '#e2524a') }
      else for (const x of [-3, 3]) fish(x, -9)
      break
    }
    case 'crate': // resting on the crate he has put down, wiping his forehead
      box(10, -10, 14, 10, '#c08a55', '#e0b070'); r(10, -6, 14, 1, '#7d5238'); r(16, -10, 1, 10, '#7d5238')
      if ((t + u) % 4 < 1.6) r(3 + s * 2, -23, 4, 3, '#fff8e6')
      break
    case 'carry': box(-8, -24, 16, 10, '#c08a55', '#e0b070'); r(-8, -20, 16, 1, '#7d5238'); r(-1, -24, 1, 10, '#7d5238'); break
    case 'skewer': bar(4, -10, 12, -16, '#d9b27a'); for (const n of [0, 1, 2]) { art.oval(u + 6 + n * 2.6, v - 12 - n * 2, 2.4, 2.2, K); art.oval(u + 6 + n * 2.6, v - 12 - n * 2, 1.6, 1.4, n % 2 ? '#e2524a' : '#a5622f') } break
    case 'hungry': { // no fire, no skewer: a rumbling belly
      const k = (t + u) % 3.2
      if (k < 1.5) for (const n of [0, 1, 2]) { const x = 9 + n * 4 + k * 3, y = -10 + Math.sin(t * 22 + n * 2); c.globalAlpha *= 1 - k / 1.6; line(x, y - 3, x + 2, y, '#fff8e6', 2); line(x + 2, y, x, y + 3, '#fff8e6', 2); c.globalAlpha /= 1 - k / 1.6 }
      bar(-6, -13, 0, -8 + s, '#a5744f'); break
    }
    case 'net': {
      for (let n = -3; n <= 3; n++) { line(n * 3, -9, n * 5 + 3, 2, '#e9dcb8'); line(n * 3, -9, n * 5 - 3, 2, '#e9dcb8') }
      const k = Math.sin(t * 3); line(k * 7, -8, k * 7 + 5, -12 - Math.abs(k) * 5, '#f0b92f', 2)
      break
    }
    case 'rope': { // coils it hand over hand
      const k = (t * .8) % 1
      c.strokeStyle = K; c.lineWidth = 4; c.beginPath(); c.ellipse(u, v - 7, 7, 4, 0, 0, 7); c.stroke()
      c.strokeStyle = '#e0c48a'; c.lineWidth = 2; c.beginPath(); c.ellipse(u, v - 7, 7, 4, 0, 0, 7); c.stroke()
      line(6, -8, 10 + k * 3, 1, '#e0c48a', 2)
      break
    }
    case 'lantern': bar(6, -9, 12, -18, '#7d5238'); art.glow(u + 13, v - 11, 26, '#ffd58a99'); box(10, -17, 6, 8, '#ffe58a', '#fff8e6'); break
    case 'hoe': { const a = Math.max(0, Math.sin(t * 2.4)) * 12; bar(3, -10, 13, -2 - a, '#c08a55'); r(12, -3 - a, 6, 3, '#7f8896'); if (a < 1) for (const n of [0, 1, 2]) r(12 + n * 3, 1 - (t * 9 + n) % 4, 1, 1, '#7d5238'); break }
    case 'water': box(4, -13, 8, 7, '#7f8896', '#c3c9d3'); line(12, -9, 17, -12, K, 3); for (const n of [0, 1, 2]) { const k = (t * 1.6 + n / 3) % 1; r(17 + k * 5, -12 + k * 13, 1, 3, '#8cc8de') } break
    case 'pick': { const up = (t + u) % 4; bar(4, -13, 8, -26 - (up < 2 ? s : 0), '#f1c9a2'); if (up < 2.6) { art.oval(u + 9, v - 28, 3.4, 3.2, K); art.oval(u + 9, v - 28, 2.4, 2.2, '#e2524a') } break }
    case 'laugh': for (const x of [-11, 11]) line(x, -24, x * 1.3, -27 - s * 2, '#fff8e6', 2); break
    case 'chalk': // a drawing on the paving, one line more every few seconds
      ;[[-14, 4, -14, 10], [-14, 4, -8, 4], [-8, 4, -8, 10], [-2, 9, 4, 3], [4, 3, 10, 9]].slice(0, 1 + Math.floor((t * 1.7 + u) % 5)).forEach(q => line(...q, '#ffd6e4', 2))
      bar(5, -7, 9 + s * 2, -1, '#ffffff')
      break
    case 'fan': { // the skewer cook and his charcoal
      const a = Math.sin(t * 9) * 5
      bar(5, -11, 12, -13 + a, '#c08a55'); art.oval(u + 15, v - 15 + a, 5.5, 6.5, K); art.oval(u + 15, v - 15 + a, 4.5, 5.5, '#f6d08c'); line(15, -20 + a, 15, -10 + a, '#c08a55')
      break
    }
    case 'hop': break
    case 'splash': { const k = (t * 5 + u) % Math.PI / Math.PI; art.oval(u, v + 1, 12, 4, '#8cc8de88'); for (const d of [-1, 1]) for (const n of [0, 1, 2]) r(d * (6 + k * (6 + n * 3)), -Math.sin(k * Math.PI) * (5 + n * 4), 2, 2, '#dff6ff'); break }
    case 'wash': { // shakes out a shirt
      const w = Math.sin(t * 5) * 2
      r(-9, -18 + w, 18, 5, K); r(-6, -14 + w, 12, 11, K); r(-8, -17 + w, 16, 3, '#f58a6b'); r(-5, -14 + w, 10, 10, '#f58a6b'); r(-5, -9 + w, 10, 2, '#fff8e6')
      break
    }
    case 'call': if ((t + u) % 5 < 2) for (const n of [0, 1, 2]) { c.strokeStyle = '#fff8e6'; c.lineWidth = 2; c.beginPath(); c.arc(u - 6, v - 18, 7 + n * 5 + (t * 6) % 5, Math.PI * .85, Math.PI * 1.25); c.stroke() } break
    case 'knit': r(-6, -10, 12, 8, K); r(-5, -9, 10, 7, '#d8503f'); r(-5, -7, 10, 2, '#fff8e6'); bar(-7 + s, -13, 3, -9, '#c3c9d3'); bar(7 - s, -13, -3, -9, '#c3c9d3'); art.oval(u + 13, v - 1, 4, 3.6, K); art.oval(u + 13, v - 1, 3, 2.6, '#d8503f'); line(6, -4, 11, -2, '#d8503f'); break
    case 'post': { const k = Math.min(1, ((t + u) % 9) / 1.2); box(2, -14 - k * 5, 10, 7, '#fff8e6', '#ffffff'); r(6, -11 - k * 5, 2, 2, '#d8503f'); break }
    case 'letters': for (const n of [0, 1, 2]) { r(-6 + n, -9 - n * 2, 12, 3, K); r(-5 + n, -8 - n * 2, 10, 1, '#fff8e6') } if (s > .5) r(-2, -18, 8, 5, '#fff8e6'); break
    case 'harmonica': {
      r(-5, -16, 10, 4, K); r(-4 + s, -15, 8, 2, '#c3c9d3')
      for (const n of [0, 1, 2]) { const k = (t * .35 + n / 3) % 1, x = 10 + Math.sin(k * 6 + n) * 4 + k * 8, y = -20 - k * 22; c.globalAlpha *= 1 - k; r(x, y, 1, 7, '#fff8e6'); art.oval(u + x - 1, v + y + 7, 2.2, 1.7, '#fff8e6'); c.globalAlpha /= 1 - k }
      break
    }
    case 'hammer': { const a = Math.abs(Math.sin(t * 4)) * 8; bar(-4, -11, -12, -10 - a, '#c08a55'); r(-16, -13 - a, 5, 6, K); r(-15, -12 - a, 3, 4, '#c3c9d3'); if (a < 1.5) for (const n of [0, 1, 2]) r(-18 - n * 2, -8 - n * 3, 2, 2, '#ffe58a'); break }
    case 'plane': { const a = Math.sin(t * 3) * 5; box(-18 + a, -9, 9, 5, '#c08a55', '#e0b070'); bar(-4, -11, -10 + a, -8, '#f1c9a2'); if (Math.cos(t * 3) < 0) art.oval(u - 20 + a, v - 9, 2, 2, '#f6d08c'); break }
  }
}
