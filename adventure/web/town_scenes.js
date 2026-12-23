// Backgrounds of the Maple Bridge minigames, 320 x 184 pixels, painted once each with the painter
// of town_pixels.js. Moving layers (water light, belt, windmill, clouds) are small sprites of
// their own, so a frame only copies pictures.
import { Pixels, tones, noise, sprite, glow, OUTLINE } from './town_pixels.js'
import { leaf } from './town_props.js'

const W = 320, H = 184, PI = Math.PI
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
const WOOD = tones('#b5794a'), PALE = tones('#d8a970'), DARKWOOD = tones('#7a4a34'), RED = tones('#cf4a3a'), CREAM = tones('#f3e2bd', { at: 4 }), GOLD = tones('#eab545'), VELVET = tones('#a8344a'),
  STEEL = tones('#9fb0bd'), WHITE = tones('#f4f1ea', { at: 4 }), TEAL = tones('#45a89c'), GRASS = tones('#86b65c'), STONE = tones('#a9a294'), LEAF = tones('#4f8f4a')
export const AUTUMN = [tones('#d9532f'), tones('#e88a35'), tones('#c23a34'), tones('#efb03e')]
const NIGHT = '#5b6fae'
const scene = (key, paint, dark) => sprite('scene' + key + (dark ? 'n' : ''), W, H, 0, 0, p => { paint(p, dark); if (dark) p.tint(NIGHT, .8) })
// Bands of a gradient with a checked edge between two tones.
function sky(p, list, y0, y1) {
  const n = list.length - 1
  p.fill(0, y0, W, y1, (x, y) => { const v = (y - y0) / (y1 - y0) * n, k = Math.floor(v), f = v - k; return list[Math.min(n, k + (f > .75 || f > .5 && (Math.floor(x) + Math.floor(y)) % 2 ? 1 : 0))] })
}
const water = (r, base = 3) => (x, y) => { const v = Math.sin(x * .09 + Math.sin(y * .21) * 2) + Math.sin(y * .33 - x * .04); return r[clamp(Math.floor(base + v * .42), 0, 5)] }

export const POND = tones('#3aa0bd')
export const pond = () => scene('pond', p => {
  for (const y of [0, 169]) p.boards(0, y, W, 15, WOOD, { size: 13, length: 90, seed: y })
  for (const x of [0, 315]) p.boards(x, 13, 5, 156, WOOD, { size: 5, length: 60, upright: true })
  p.rect(3, 9, 314, 164, OUTLINE); p.block(4, 10, 312, 162, PALE, { edge: 2 }); p.rect(8, 14, 304, 154, OUTLINE)
  p.fill(10, 16, 310, 166, (x, y) => {
    const edge = Math.min(x - 10, 310 - x, (y - 16) * .8, 166 - y)
    return POND[edge < 4 ? 1 : edge < 9 && (Math.floor(x) + Math.floor(y)) % 2 ? 1 : clamp(Math.floor(2.75 + Math.sin(x * .031 + y * .02) * .5 + Math.sin(y * .05) * .4 + ((Math.floor(x) + Math.floor(y)) % 2 ? .13 : -.13)), 2, 3)]
  })
  // Pebbles and weed at the bottom, seen through the water.
  for (let k = 0; k < 34; k++) { const x = 18 + noise(k, 1) * 284, y = 26 + noise(k, 2) * 132, s = 2 + noise(k, 3) * 3; p.disc(x + 1, y + 1, s, s * .7, POND[1]); p.ball(x, y, s, s * .7, noise(k, 4) > .5 ? tones('#62aebf') : tones('#4d97b0')) }
  for (let k = 0; k < 9; k++) { const x = 20 + noise(k, 11) * 280, y = k % 2 ? 34 + noise(k, 12) * 16 : 158; for (let n = -2; n < 3; n++) p.line(x + n, y, x + n * 3, y - 8 - noise(k, n + 20) * 7, tones('#3f8f86')[2 + (n & 1)]) }
  // Lily pads in the corners.
  for (const [x, y, s] of [[26, 30, 9], [40, 24, 6], [294, 154, 10], [278, 160, 6], [298, 28, 7]]) { p.disc(x + 2, y + 3, s, s * .7, POND[1]); p.ball(x, y, s, s * .7, LEAF, { shift: .4, paint: (c, nx, ny) => Math.abs(Math.atan2(ny, nx) - .5) < .22 ? null : c }); p.line(x, y, x - s * .7, y - 1, LEAF[2]) }
  p.ball(297, 151, 4, 3, tones('#f3a3b8')); p.ball(297, 150, 2, 1.6, tones('#fbd9e0'))
  leaf(p, 60, 21, .5, AUTUMN[0], .6); leaf(p, 252, 162, .45, AUTUMN[3], 2)
  for (const x of [10, 306]) for (const y of [12, 169]) p.ball(x, y, 1.7, 1.7, GOLD)
})
// Light on the water: 4 frames, drawn twice while drifting.
export const ripples = n => sprite('ripples' + n, 300, 150, 0, 0, p => {
  for (let k = 0; k < 30; k++) {
    const x = noise(k, 31) * 300, y = noise(k, 32) * 146 + 2, w = 7 + noise(k, 33) * 14 + Math.sin(n / 4 * PI * 2 + k) * 3
    p.fill(x, y - 2, x + w, y + 3, (u, v) => { const q = (u - x) / w, d = v - y - Math.sin(q * PI) * -1.6; return Math.abs(d) < .6 ? '#dff8ff' : null }, .42)
  }
})
export const shade = () => sprite('shade', 26, 12, 13, 6, p => { p.disc(13, 6, 12, 5, '#0b3a5a', .38) })

export const awning = (a = 'red') => sprite('awning' + a, W, 38, 0, 0, p => {
  const list = [a === 'red' ? RED : TEAL, WHITE]
  p.fill(0, 0, W, 34, (x, y) => {
    const k = Math.floor(x / 20), u = (x - k * 20) / 20 * 2 - 1
    if (y > 24 + Math.sqrt(Math.max(0, 1 - u * u)) * 8) return null
    return list[k % 2][clamp(Math.floor(3.9 - y * .035 - u * .8 + (y > 24 ? .4 : 0) - (y > 21.5 && y < 23.5 ? 1.2 : 0)), 0, 5)]
  })
  p.outline(); p.rect(0, 0, W, 2, DARKWOOD[2])
})
export const stall = () => scene('stall', p => {
  p.cloth(0, 0, W, 70, tones('#6a3b52'), { fold: 26 })
  // Three shelves that rise to the back, wide in front.
  const edges = [[62, 40, 280], [92, 28, 292], [121, 15, 305], [152, 2, 318]]
  p.fill(0, 60, W, H, (x, y) => {
    const n = edges.findIndex(([b]) => y < b + 0), k = n < 0 ? 3 : n - 1
    if (k < 0) return null
    const [y0, l, r] = edges[k], y1 = edges[k + 1]?.[0] ?? H, q = (y - y0) / (y1 - y0)
    const l1 = edges[k + 1]?.[1] ?? -12, r1 = edges[k + 1]?.[2] ?? 332, a = l + (l1 - l) * q, b = r + (r1 - r) * q
    if (x < a || x > b) return null
    const face = q > .74 && k < 3, u = (x - W / 2) / (1 - (184 - y) * .0021), plank = Math.floor((u + 400) / 26), grain = Math.sin(y * 1.1 + plank * 3 + Math.sin(u * .1)) > .9
    if (face) return RED[q < .79 ? 5 : q > .96 ? 0 : Math.floor((u + 400) / 13) % 2 ? 3 : 2]
    return PALE[(u + 400) % 26 < 1 ? 1 : clamp((noise(plank, k) > .6 ? 3 : 4) - (grain ? 1 : 0) - (q < .12 ? 1 : 0), 0, 5)]
  })
  p.outline(); p.fill(0, 0, W, H, (x, y) => p.solid(Math.floor(x), Math.floor(y)) ? null : DARKWOOD[x < W / 2 ? 2 : 1])
})

// The show curtain with a valance. floor: height of the boards in front.
const curtain = (p, floor) => {
  p.cloth(0, 0, W, H - floor + 4, VELVET, { fold: 21, hem: GOLD })
  p.fill(0, 0, W, 30, (x, y) => { const k = Math.floor(x / 64), u = (x - k * 64) / 64 * 2 - 1, end = 14 + Math.sqrt(Math.max(0, 1 - u * u)) * 12, d = end - y; return d < 0 ? null : d < 2.6 ? GOLD[d < 1 ? 1 : 4] : RED[clamp(Math.floor(3.4 - u * .7 + Math.sin(y * .8 + u * u * 4) * .8 - (y < 4 ? 1 : 0)), 0, 5)] })
  p.rect(0, H - floor, W, 1, OUTLINE); p.boards(0, H - floor + 1, W, floor, WOOD, { size: 9, length: 80 }); p.rect(0, H - floor + 1, W, 2, PALE[5])
}
export const drumStage = () => scene('drums', p => {
  curtain(p, 40)
  // Two lanes for the beans.
  for (const [x, r] of [[108, tones('#e59a35')], [212, TEAL]]) p.fill(x - 24, 0, x + 24, 150, (u, y) => Math.abs(u - x) > 22.6 ? r[4] : (Math.floor(u) + Math.floor(y)) % 2 && Math.abs(u - x) > 19 ? r[3] : r[1], .56)
  for (let x = 0; x < W; x++) p.put(x, 5 + Math.sin(x / 56 * PI) ** 2 * 2, DARKWOOD[0])
})
export const showStage = () => scene('show', p => { curtain(p, 44) })
export const halo = () => glow('halo', 60, 60, (g, w) => { const q = g.createRadialGradient(w / 2, w / 2, 6, w / 2, w / 2, w / 2); q.addColorStop(0, '#fff0a8d0'); q.addColorStop(.5, '#ffd36b70'); q.addColorStop(1, '#ffd36b00'); g.fillStyle = q; g.fillRect(0, 0, w, w) })
export const spark = n => sprite('spark' + n, 44, 36, 22, 18, p => { for (let k = 0; k < 4; k++) { const x = 6 + noise(k, 91) * 32, y = 5 + noise(k, 92) * 26, r = [0, 1, 2, 1][(n + k) % 4]; if (!r) continue; p.line(x - r, y, x + r, y, '#ffe98a').line(x, y - r, x, y + r, '#ffe98a'); p.put(x, y, '#ffffff') } })
export const beam = () => glow('beam', 110, 160, (g, w, h) => {
  const q = g.createLinearGradient(0, 0, 0, h); q.addColorStop(0, '#fff6c066'); q.addColorStop(1, '#fff6c01c')
  g.fillStyle = q; g.beginPath(); g.moveTo(w / 2 - 9, 0); g.lineTo(w / 2 + 9, 0); g.lineTo(w / 2 + 46, h - 8); g.lineTo(w / 2 - 46, h - 8); g.fill()
  g.fillStyle = '#ffeeb066'; g.beginPath(); g.ellipse(w / 2, h - 9, 44, 8, 0, 0, 7); g.fill()
})

// Behind the viewfinder: the river, maples on both banks and the red bridge.
export const bridge = night => scene('bridge', (p, dark) => {
  sky(p, dark ? ['#3f5796', '#566fae', '#7d8ec2', '#a7b0d6'] : ['#7cc4ea', '#9ad4ee', '#c0e5ee', '#fdeccb'], 0, 92)
  if (dark) for (let k = 0; k < 26; k++) p.put(noise(k, 51) * W, noise(k, 52) * 44, '#ffffff')
  else for (const [x, y, s] of [[50, 22, 1], [236, 30, 1.2]]) for (let k = -2; k < 3; k++) p.disc(x + k * 9 * s, y - (2 - Math.abs(k)) * 2.4, 8 * s, (6 - Math.abs(k)) * s, '#f7fbf6')
  p.fill(0, 60, W, 96, (x, y) => y > 74 - Math.sin(x * .024) * 8 - Math.sin(x * .07) * 3 ? tones('#86a7a0')[Math.floor(x + y) % 7 ? 3 : 4] : null)
  for (let k = 0; k < 13; k++) { const x = 6 + k * 26 + noise(k, 53) * 9, y = 76 + noise(k, 54) * 8, r = AUTUMN[Math.floor(noise(k, 55) * 4)]; p.bar(x, y, x, 98, 2, DARKWOOD); p.foliage(x, y - 6, 17 + noise(k, 56) * 6, 15 + noise(k, 57) * 5, r, k) }
  p.fill(0, 96, W, 142, water(tones('#4fa9c6'))); p.rect(0, 96, W, 2, tones('#4fa9c6')[1])
  for (let k = 0; k < 26; k++) { const x = noise(k, 58) * W, y = 100 + noise(k, 59) * 36; p.rect(x, y, 6 + noise(k, 60) * 14, 1, '#d8f4f8', .6) }
  for (let k = 0; k < 6; k++) leaf(p, noise(k, 61) * W, 102 + noise(k, 62) * 30, .4, AUTUMN[k % 4], k)
  p.rect(0, 140, W, 44, OUTLINE); p.boards(0, 141, W, 43, tones('#b85540'), { size: 13, length: 60, upright: true })
  const paint = tones('#d8493a')
  for (const y of [108, 124]) { p.rect(0, y - 1, W, 8, OUTLINE); p.bar(-8, y + 2.5, W + 8, y + 2.5, 3, paint) }
  for (let k = 0; k < 9; k++) { const x = k * 40; p.rect(x - 5, 100, 10, 43, OUTLINE); p.block(x - 4, 101, 8, 41, paint, { tone: 3 }); p.rect(x - 2, 102, 1, 38, paint[4]); p.rect(x - 6, 97, 12, 5, OUTLINE); p.block(x - 5, 98, 10, 3, GOLD, { tone: 4 }) }
}, night)

// ---- View from the Ferris wheel ----
export const skyView = when => sprite('sky' + when, W, H, 0, 0, p => sky(p, { day: ['#63b6e6', '#7cc5ea', '#9dd6ee', '#c3e8ef', '#e6f6f0'], dusk: ['#56559a', '#7d63a0', '#b9779c', '#ee9a84', '#ffc387'], night: ['#141f42', '#1b2a52', '#26386a', '#334b7e', '#40598c'] }[when], 0, 128))
export const cloud = n => sprite('cloud' + n, 60, 24, 30, 14, p => { for (let k = -2; k < 3; k++) p.ball(30 + k * 10, 14 - (2 - Math.abs(k)) * 2.6, 9, 7 - Math.abs(k), WHITE, { shift: 1.3 }); if (n) p.ball(40, 8, 8, 6, WHITE, { shift: 1.4 }) })
const HILLS = 480
export const hills = night => sprite('hills' + +!!night, HILLS, 90, HILLS / 2, 20, p => {
  const a = tones('#6fae7c'), b = tones('#8fc070')
  const top = x => 14 - Math.sin(x / HILLS * PI * 6) * 7 - Math.sin(x / HILLS * PI * 14) * 3, near = x => 26 - Math.sin(x / HILLS * PI * 8 + 2) * 6
  p.fill(0, 0, HILLS, 90, (x, y) => y > near(x) ? b[clamp(Math.floor(4.4 - (y - near(x)) * .16 + (noise(Math.floor(x / 3), Math.floor(y / 2)) > .86 ? 1 : 0)), 2, 5)] : y > top(x) ? a[clamp(Math.floor(4.2 - (y - top(x)) * .18), 2, 4)] : null)
  for (let k = 0; k < 30; k++) { const x = noise(k, 71) * HILLS; p.foliage(x, near(x) - 1, 5 + noise(k, 72) * 4, 4 + noise(k, 73) * 2, k % 3 ? LEAF : AUTUMN[k % 4], k) }
  if (night) p.tint(NIGHT, .85)
})
export const sea = night => sprite('sea' + +!!night, W, 26, 0, 8, p => { p.fill(0, 0, W, 26, water(tones('#4a9fcb'), 3)); p.rect(0, 0, W, 1, '#d8f2f6', .8); if (night) p.tint(NIGHT, .85) })
const PLACES = {
  lighthouse(p) { p.ball(32, 57, 20, 7, STONE); p.fill(22, 14, 42, 56, (x, y) => { const u = (x - 32) / (5 + (y - 14) * .07); return Math.abs(u) > 1 ? null : (Math.floor((y - 14) / 8) % 2 ? RED : WHITE)[clamp(Math.floor(4.2 - u * 1.4), 0, 5)] }); p.block(25, 11, 14, 3, STEEL, { tone: 2 }); p.block(28, 4, 8, 8, GOLD, { tone: 5 }); p.polygon([[26, 5], [32, 0], [38, 5]], RED[3]); p.outline() },
  lake(p) { p.disc(32, 52, 30, 8, LEAF[2]); p.disc(32, 51, 27, 6.4, '#7fd0ea'); p.disc(26, 49, 15, 2.6, '#c4f0f8'); for (const [x, y] of [[14, 50], [30, 53], [46, 50], [38, 47]]) { p.rect(x - 1, y, 3, 1, '#ffffff'); p.rect(x, y - 1, 1, 3, '#ffffff') } for (const x of [4, 58]) p.foliage(x, 46, 6, 7, LEAF, x) },
  mill(p) { for (const [x, y, s] of [[17, 22, 1], [47, 28, .9]]) { p.fill(x - 9, y, x + 9, 58, (u, v) => { const w = (4 + (v - y) * .13) * s, q = (u - x) / w; return Math.abs(q) > 1 ? null : CREAM[clamp(Math.floor(4.3 - q * 1.3), 1, 5)] }); p.polygon([[x - 6, y + 1], [x, y - 6], [x + 6, y + 1]], u => RED[u < x ? 4 : 2]); p.rect(x - 1, 50, 3, 7, DARKWOOD[2]) } p.outline() },
  wreck(p) { p.bar(28, 48, 34, 14, 1.5, DARKWOOD); p.line(20, 24, 42, 28, DARKWOOD[2]); p.polygon([[34, 18], [44, 29], [31, 40]], (x, y) => noise(Math.floor(x / 3), Math.floor(y / 3)) > .8 ? null : CREAM[3]); p.polygon([[6, 42], [56, 36], [48, 58], [14, 58]], (x, y) => Math.floor(y - x * -.12) % 5 === 0 ? WOOD[1] : WOOD[y < 44 ? 4 : 3 - (x > 40 ? 1 : 0)]); for (const x of [20, 30, 40]) p.disc(x, 50, 2, 2, DARKWOOD[0]); p.outline(); p.rect(2, 57, 60, 1, '#e4f8fb') },
  peak(p) { const top = [[0, 58], [22, 10], [34, 30], [44, 18], [64, 58]]; p.polygon(top, (x, y) => { const lightSide = x < 22 + (y - 10) * .16 || x > 34 && x < 44 + (y - 18) * .1; return (y < 24 + Math.sin(x * 1.3) * 4 ? WHITE : tones('#8398b5'))[lightSide ? 4 : 2] }); p.outline() },
}
export const place = (kind, night) => sprite('place' + kind + +!!night, 64, 62, 32, 57, p => { PLACES[kind](p); if (night) p.tint(NIGHT, .7) })
export const blades = n => sprite('blades' + n, 32, 32, 16, 16, p => { for (let k = 0; k < 4; k++) { const a = (n / 8 + k) * PI / 2, c = Math.cos(a), s = Math.sin(a); p.polygon([[16 + c * 2, 16 + s * 2], [16 + c * 14 - s * 1, 16 + s * 14 + c * 1], [16 + c * 14 - s * 4.6, 16 + s * 14 + c * 4.6], [16 + c * 4 - s * 3.6, 16 + s * 4 + c * 3.6]], '#fbf4e2'); p.line(16, 16, 16 + c * 14, 16 + s * 14, DARKWOOD[2]) } p.disc(16, 16, 1.6, 1.6, DARKWOOD[1]) })
const ROOFS = ['#c8553a', '#d8912c', '#3f7a86', '#7a5a9a', '#b5517a']
export const house = (n, night) => sprite('house' + n + +!!night, 34, 34, 17, 32, p => {
  const r = tones(ROOFS[n % 5]), wall = CREAM
  p.block(6, 17, 22, 15, wall, { tone: 4 }); p.fill(3, 4, 31, 19, (x, y) => { const w = 6 + (y - 5) * .72; return y < 5 || Math.abs(x - 17) > w ? null : r[Math.floor(y) % 4 === 0 ? 1 : (Math.floor(x + Math.floor(y / 4) * 3) % 6 === 0 ? 2 : x < 17 ? 4 : 3)] }); p.block(22, 1, 4, 7, STONE)
  p.outline(); p.rect(14, 24, 6, 8, DARKWOOD[2]); p.put(18, 28, GOLD[5])
  if (night) p.tint(NIGHT, .75)
  for (const x of [8, 22]) { p.rect(x, 21, 5, 5, OUTLINE); p.rect(x + 1, 22, 3, 3, night ? '#ffe08a' : '#bfe6ef') }
})
export const tree = (n, night) => sprite('tree' + n + +!!night, 30, 34, 15, 32, p => { p.bar(15, 20, 15, 32, 2.2, DARKWOOD); p.foliage(15, 13, 12, 11, n < 4 ? AUTUMN[n] : LEAF, n + 5); p.outline(); if (night) p.tint(NIGHT, .75) })
export const wagon = n => sprite('wagon' + n, 18, 14, 9, 12, p => { const r = tones(['#c23a34', '#2d8f86', '#d8912c', '#7a5aa6', '#c4572f'][n]); p.block(2, 3, 14, 7, r); p.rect(1, 2, 16, 2, r[1]); for (const x of [4, 8, 12]) p.rect(x, 5, 3, 3, '#ffe9a8'); if (!n) p.block(12, 0, 3, 3, DARKWOOD); for (const x of [5, 13]) p.ball(x, 11, 2, 2, STEEL); p.outline() })
export const cabin = () => sprite('cabin', W, H, 0, 0, p => {
  const r = tones('#cf553c')
  p.boards(0, H - 32, W, 32, tones('#9a4634'), { size: 10, length: 70 })
  p.rect(0, H - 34, W, 7, OUTLINE); p.bar(-6, H - 31, W + 6, H - 31, 3, PALE)
  p.rect(0, 0, W, 13, OUTLINE); p.block(0, 0, W, 11, r, { edge: 2 }); p.rect(0, 9, W, 2, GOLD[4])
  for (const [x, w] of [[0, 9], [W / 2 - 4, 8], [W - 9, 9]]) { p.rect(x - 1, 11, w + 2, H - 44, OUTLINE); p.block(x, 11, w, H - 45, r, { edge: 2 }) }
  for (let k = 0; k < 11; k++) p.ball(5 + k * 31, 5, 1.6, 1.6, GOLD)
  // Reflections on the glass.
  for (const x of [22, 180]) for (const [d, w] of [[0, 9], [16, 4]]) p.polygon([[x + d + 34, 13], [x + d + 34 + w, 13], [x + d + w - 6, 70], [x + d - 6, 70]], '#ffffff', .13)
})

// ---- Rooms ----
export const lab = () => scene('lab', p => {
  const wall = tones('#d5e6e7', { at: 4 })
  p.fill(0, 0, W, 134, (x, y) => wall[x % 32 < 1 || y % 26 < 1 ? 2 : x % 32 < 2 || y % 26 < 2 ? 5 : 4]); p.rect(0, 104, W, 3, TEAL[3]); p.rect(0, 107, W, 1, TEAL[1])
  p.rect(0, 134, W, 1, OUTLINE); p.fill(0, 135, W, H, (x, y) => { const u = (x - W / 2) / (1 + (y - 135) * .012); return tones('#b9cdd2')[(u + 640) % 40 < 1 || Math.floor(y) === 150 || Math.floor(y) === 169 ? 2 : 4] })
  // Shelves with jars on the left and a chart on the right.
  for (const y of [44, 76]) { p.rect(13, y, 80, 5, OUTLINE); p.block(14, y + 1, 78, 3, WOOD); for (let k = 0; k < 5; k++) { const x = 18 + k * 15, r = [tones('#dc4836'), TEAL, tones('#4a86d0'), GOLD, tones('#b27ac0')][(k + y) % 5]; p.rect(x - 1, y - 17, 12, 17, OUTLINE); p.block(x, y - 13, 10, 13, tones('#cfe9ee', { at: 4 }), { tone: 4 }); p.block(x + 1, y - 8, 8, 7, r); p.block(x, y - 16, 10, 3, DARKWOOD); p.rect(x + 1, y - 12, 1, 9, '#ffffff') } }
  p.rect(226, 34, 74, 50, OUTLINE); p.block(227, 35, 72, 48, WHITE, { tone: 4 }); p.rect(227, 35, 72, 8, TEAL[3]); for (let k = 0; k < 4; k++) { p.rect(234 + k * 16, 76 - [16, 24, 12, 28][k], 9, [16, 24, 12, 28][k], [tones('#dc4836'), tones('#4a86d0')][k % 2][3]); p.rect(234 + k * 16, 76 - [16, 24, 12, 28][k], 2, [16, 24, 12, 28][k], [tones('#dc4836'), tones('#4a86d0')][k % 2][5]) } p.rect(231, 76, 64, 1, OUTLINE)
  // Frame of the conveyor; the belt itself moves.
  p.rect(W / 2 - 29, 0, 58, 122, OUTLINE); p.block(W / 2 - 28, 0, 56, 120, STEEL, { edge: 2 }); p.rect(W / 2 - 23, 0, 46, 118, OUTLINE); for (let y = 8; y < 118; y += 18) for (const x of [W / 2 - 26, W / 2 + 25]) p.ball(x, y, 1.6, 1.6, GOLD)
  p.rect(W / 2 - 31, 114, 62, 11, OUTLINE); p.bar(W / 2 - 26, 119, W / 2 + 26, 119, 4, STEEL)
})
export const belt = () => sprite('belt', 44, 130, 22, 0, p => { const r = tones('#4a6670'); p.fill(0, 0, 44, 130, (x, y) => { const v = y % 13; return r[v < 1 ? 0 : v < 2.2 ? 5 : v > 11 ? 2 : Math.abs(x - 22) > 19 ? 2 : (Math.floor(x) + Math.floor(y)) % 6 === 0 ? 2 : 3] }) })
// The examination room with the round platform.
export const ward = () => scene('ward', p => {
  const wall = tones('#cfe6e2', { at: 4 }); p.fill(0, 0, W, 128, (x, y) => wall[x % 28 < 1 || y % 28 < 1 ? 2 : 4]); p.rect(0, 98, W, 4, TEAL[3]); p.rect(0, 102, W, 1, TEAL[1])
  p.rect(0, 128, W, 1, OUTLINE); p.fill(0, 129, W, H, (x, y) => { const u = (x - W / 2) / (1 + (y - 129) * .012); return tones('#b9cdd2')[(u + 640) % 40 < 1 || Math.floor(y) === 146 || Math.floor(y) === 167 ? 2 : 4] })
  // A height chart, a cabinet and a pulse screen.
  p.rect(23, 16, 20, 92, OUTLINE); p.block(24, 17, 18, 90, CREAM, { tone: 4 }); for (let k = 0; k < 9; k++) p.rect(24, 24 + k * 9, k % 2 ? 6 : 10, 1, DARKWOOD[2]); p.ball(35, 22, 3, 3, GOLD)
  p.rect(238, 60, 62, 70, OUTLINE); p.block(239, 61, 60, 68, WHITE, { tone: 4 }); for (const y of [64, 86, 108]) { p.block(242, y, 54, 19, STEEL, { tone: 5 }); p.rect(265, y + 8, 9, 2, STEEL[1]) } p.rect(248, 46, 14, 14, OUTLINE); p.block(249, 49, 12, 11, TEAL); p.block(270, 51, 18, 9, RED); p.rect(277, 52, 4, 7, '#ffffff'); p.rect(275, 54, 8, 3, '#ffffff'); p.fill(269, 50, 289, 60, (x, y) => x < 270 || x > 288 || y < 51 ? OUTLINE : null)
  p.rect(62, 22, 60, 38, OUTLINE); p.block(63, 23, 58, 36, STEEL); p.rect(66, 26, 52, 30, '#17363c'); let y0 = 44; for (let x = 67; x < 117; x++) { const q = x % 25, y = q > 9 && q < 13 ? 44 - (q - 9) * 4 : q > 12 && q < 16 ? 30 + (q - 12) * 6 : 44; p.line(x - 1, y0, x, y, '#7ff0d8'); y0 = y }
  // The platform.
  p.disc(W / 2, 158, 76, 20, OUTLINE); p.ball(W / 2, 156, 74, 18, STEEL, { shift: -.6 }); p.disc(W / 2, 149, 68, 15, OUTLINE); p.ball(W / 2, 148, 66, 13.5, WHITE, { shift: .3 }); p.hoop(W / 2, 148, 52, 10, 1.4, TEAL)
})
export const scanner = half => sprite('scanner' + half, 120, 36, 60, 18, p => { p.hoop(60, 18, 52, 13, 2.6, tones('#7ff0d8', { at: 4 }), { half }) })
export const clinic = () => scene('clinic', p => {
  const wall = tones('#cfe6e2', { at: 4 }); p.fill(0, 0, W, H, (x, y) => wall[x % 28 < 1 || y % 28 < 1 ? 3 : 4])
  p.rect(41, 13, 244, 168, '#234a50', .28); p.rect(36, 6, 248, 172, OUTLINE); p.block(37, 7, 246, 170, WOOD, { edge: 2 }); p.fill(43, 12, 277, 172, (x, y) => noise(Math.floor(x / 2), Math.floor(y / 2)) > .95 ? '#f1eee2' : '#fdfcf6'); p.block(43, 12, 234, 21, TEAL)
  p.rect(136, 1, 48, 12, OUTLINE); p.block(137, 2, 46, 9, STEEL); p.ball(160, 5, 3, 3, GOLD)
  for (const x of [52, 262]) { p.rect(x, 18, 9, 9, '#ffffff'); p.rect(x + 3, 19, 3, 7, RED[3]); p.rect(x + 1, 21, 7, 3, RED[3]) }
})
// Striped paper on a wall, for pictures and the stamp card.
export const parlour = (name, base) => scene('parlour' + name, p => {
  const r = tones(base); p.fill(0, 0, W, 154, (x, y) => { const k = x % 28; return (Math.floor(x) - 7) % 14 === 0 && Math.floor(y) % 14 === 5 ? r[5] : r[k < 14 ? 4 : 3] })
  p.rect(0, 153, W, 1, OUTLINE); p.block(0, 154, W, 6, WOOD, { edge: 2 }); p.boards(0, 160, W, 24, WOOD, { size: 24, length: 26, shift: 0 }); p.rect(0, 160, W, 1, WOOD[0])
})
export const board = () => scene('board', p => {
  p.fill(0, 0, W, H, (x, y) => RED[(x + y * .5) % 18 < 9 ? 3 : 2]); p.rect(12, 6, 296, 172, OUTLINE); p.block(13, 7, 294, 170, WOOD, { edge: 2 }); p.fill(17, 11, 303, 173, (x, y) => noise(Math.floor(x / 2), Math.floor(y / 2)) > .93 ? '#f3e3bf' : '#fdf3dc'); p.block(17, 11, 286, 19, RED)
  for (const [x, y] of [[26, 164], [294, 164]]) leaf(p, x, y, .7, AUTUMN[1], x < 99 ? -.4 : .4)
})
export const slot = () => sprite('slot', 48, 48, 24, 24, p => { p.disc(24, 24, 21, 21, '#f0ddb4'); for (let k = 0; k < 28; k += 2) { const a = k / 28 * PI * 2, b = (k + 1) / 28 * PI * 2; p.line(24 + Math.cos(a) * 21, 24 + Math.sin(a) * 21, 24 + Math.cos(b) * 21, 24 + Math.sin(b) * 21, '#c4a274') } })
// Ink that did not take everywhere.
export const ink = n => sprite('ink' + n, 48, 48, 24, 24, p => { p.fill(0, 0, 48, 48, (x, y) => { const q = Math.hypot(x - 24, y - 24); return q > 22.5 || noise(Math.floor(x / 2), Math.floor(y / 2) + n * 9) > .955 ? null : q > 19.5 || q > 16.4 && q < 17.6 ? '#c23a34' : '#fbeccb' }) })
export const meadow = () => scene('meadow', p => {
  sky(p, ['#86cbea', '#a4d9ee', '#c9ebee'], 0, 50)
  for (let k = 0; k < 11; k++) p.foliage(k * 32 + noise(k, 81) * 10, 48, 20, 15, k % 3 ? LEAF : AUTUMN[k % 4], k)
  p.fill(0, 54, W, H, (x, y) => GRASS[noise(Math.floor(x), Math.floor(y / 2)) > .93 ? 4 : Math.floor((y - 54) / 18) % 2 ? 3 : 2]); p.rect(0, 53, W, 1, GRASS[0])
  // Bunting between two posts.
  for (const x of [8, 312]) { p.bar(x, 12, x, 70, 2.4, WOOD); p.ball(x, 11, 3.4, 3.4, GOLD) }
  for (let k = 0; k < 16; k++) { const x = 16 + k * 19, y = 18 + Math.sin(k / 15 * PI) * 14; p.line(x - 9, 18 + Math.sin((k - .5) / 15 * PI) * 14, x + 10, 18 + Math.sin((k + .5) / 15 * PI) * 14, DARKWOOD[1]); p.polygon([[x - 5, y], [x + 6, y], [x, y + 11]], u => [RED, GOLD, TEAL][k % 3][u < x ? 4 : 3]) }
  const clay = tones('#cf7450'); p.disc(W / 2, 151, 152, 23, OUTLINE); p.ball(W / 2, 150, 151, 22, clay, { paint: (c, nx, ny, x, y) => clay[noise(Math.floor(x), Math.floor(y)) > .92 ? 4 : 3] }); for (const s of [.9, .74]) p.hoop(W / 2, 150, 151 * s, 22 * s, .7, CREAM)
})
