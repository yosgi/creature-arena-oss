// Sprites for Shipwreck Bay: huts in every stage of damage, flames, smoke, net, cage, barrel, mast
// and boat. Each is baked once on first use, because per-pixel work inside a frame causes stutter.
// Huts start from the town's house sheet and are sooted, burnt through and collapsed per pixel.

const canvas = (w, h, paint) => {
  // Also runs in sprite_worker.js, which has no document.
  const im = typeof document === 'undefined' ? new OffscreenCanvas(w, h) : document.createElement('canvas')
  im.width = w; im.height = h
  const g = im.getContext('2d', { willReadFrequently: true })
  g.imageSmoothingEnabled = false
  paint(g)
  return im
}
const box = (g, x, y, w, h, color) => { g.fillStyle = color; g.fillRect(Math.round(x), Math.round(y), Math.round(w), Math.round(h)) }
const disc = (g, x, y, a, b, color) => { g.fillStyle = color; g.beginPath(); g.ellipse(x, y, a, b, 0, 0, 7); g.fill() }
const stroke = (g, points, color, w) => {
  g.strokeStyle = color; g.lineWidth = w; g.lineJoin = g.lineCap = 'round'
  g.beginPath(); points.forEach(([x, y], n) => n ? g.lineTo(x, y) : g.moveTo(x, y)); g.stroke()
}
// Outlined timber: a thicker dark line first, then the wood and its lit upper edge.
function beam(g, x0, y0, x1, y1, w, color, light, dark = '#2a1a14') {
  stroke(g, [[x0, y0], [x1, y1]], dark, w + 2)
  stroke(g, [[x0, y0], [x1, y1]], color, w)
  if (light) stroke(g, [[x0, y0 - w * .25], [x1, y1 - w * .25]], light, Math.max(1, w * .3))
}

const rand = n => { const v = Math.sin(n * 127.1 + 311.7) * 43758.5453; return v - Math.floor(v) }
// Smooth noise. px and py are the periods in cells; whole numbers make it tile. A precomputed
// random table is much faster than hashing per pixel.
const TABLE = Float32Array.from({ length: 4096 }, (_, n) => rand(n))
const wrap = (n, size) => ((n % size) + size) % size
function noise(x, y, seed, px = 4096, py = 4096) {
  const i = Math.floor(x), j = Math.floor(y), a = x - i, b = y - j
  const i0 = wrap(i, px), i1 = wrap(i + 1, px), j0 = wrap(j, py) * 97 + seed * 389, j1 = wrap(j + 1, py) * 97 + seed * 389
  const u = a * a * (3 - 2 * a), v = b * b * (3 - 2 * b)
  const p = TABLE[(i0 * 31 + j0) & 4095], q = TABLE[(i1 * 31 + j0) & 4095], r = TABLE[(i0 * 31 + j1) & 4095], s = TABLE[(i1 * 31 + j1) & 4095]
  return (p + (q - p) * u) * (1 - v) + (r + (s - r) * u) * v
}

// ---- Flames ----
// FRAMES frames side by side, looping, in three sizes. One sprite pixel is one world pixel, like
// characters and creatures.
export const FRAMES = 14
export const FLAMES = { s: [14, 18], m: [24, 34], l: [38, 54] }
const HEAT = [[.8, [255, 246, 196]], [.52, [255, 214, 84]], [.28, [255, 156, 44]], [.1, [238, 92, 28]], [0, [160, 42, 22]]]
const flames = {}
export const hasFlame = size => !!flames[size]
export const keepFlame = (size, im) => { flames[size] ||= im }
export function flame(size) {
  if (flames[size]) return flames[size]
  const [w, h] = FLAMES[size]
  return flames[size] = canvas(w * FRAMES, h, g => {
    const im = g.createImageData(w * FRAMES, h)
    for (let f = 0; f < FRAMES; f++) for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
      const up = (h - y) / h, side = Math.abs((x + .5) / w * 2 - 1)
      const roll = f / FRAMES * 6
      // Every column has its own height, forming tongues that lean further out towards the top;
      // inner layers are shorter.
      const lean = (noise(y / h * 2.2 + roll, 3, w + 9, 6) - .5) * up * 9
      const top = (1 - Math.pow(side, 2.6)) * (.42 + .66 * noise((x + lean) / w * 4.2, roll / 2, w, 4096, 3))
      const heat = (top - up) * 1.2 + (noise(x / 3.4, y / 4.2 + roll * 2, w + 5, 4096, 12) - .5) * .3 - Math.max(0, .1 - up) * side * 5
      const step = HEAT.find(([least]) => heat > least)
      if (!step) continue
      const o = (y * w * FRAMES + f * w + x) * 4
      im.data[o] = step[1][0]; im.data[o + 1] = step[1][1]; im.data[o + 2] = step[1][2]
      im.data[o + 3] = heat < .1 ? 205 : 255
    }
    g.putImageData(im, 0, 0)
  })
}

// ---- Smoke and light ----
const puffs = {}
export function puff(kind) {
  return puffs[kind] ||= canvas(32, 32, g => {
    const [r, gr, b] = { dark: [48, 42, 44], white: [232, 238, 240], dust: [156, 132, 104] }[kind]
    const im = g.createImageData(32, 32)
    for (let y = 0; y < 32; y++) for (let x = 0; x < 32; x++) {
      const d = Math.hypot(x - 15.5, y - 15.5) / 15.5 + (noise(x / 6, y / 6, 91) - .5) * .7
      if (d > .95) continue
      const lit = (31 - y) / 31 * 34 - 12, o = (y * 32 + x) * 4
      im.data[o] = r + lit; im.data[o + 1] = gr + lit; im.data[o + 2] = b + lit
      im.data[o + 3] = d < .55 ? 205 : d < .78 ? 135 : 60
    }
    g.putImageData(im, 0, 0)
  })
}
const glows = {}
export function glow(color) {
  return glows[color] ||= canvas(64, 64, g => {
    const ramp = g.createRadialGradient(32, 32, 0, 32, 32, 32)
    ramp.addColorStop(0, color); ramp.addColorStop(.4, color + '88'); ramp.addColorStop(1, color + '00')
    g.fillStyle = ramp; g.fillRect(0, 0, 64, 64)
  })
}

// ---- Huts ----
// 240x240 sprite covering 120x120 world pixels, standing on (120, 212).
export const HUT = { size: 240, x: 120, y: 212 }
const W = 220, H = 196, LEFT = 10, TOP = 20
const SHEET = { thatch: [416, 413, 420, 397], tile: [413, 23, 414, 374] }
// Five huts: thatch or tiles, each with its own tile colour.
const KIND = [
  { sheet: 'thatch', seed: 3 }, { sheet: 'tile', seed: 7, roof: [70, 128, 140] }, { sheet: 'thatch', seed: 12, roof: [196, 150, 84] },
  { sheet: 'tile', seed: 18, roof: [168, 88, 62] }, { sheet: 'tile', seed: 25, roof: [92, 104, 148] },
]
// What remains after the fire: only posts of the third, the last keeps its roof, the others are
// half collapsed.
const RUIN = ['collapsed', 'collapsed', 'charred', 'collapsed', 'burning']
const huts = new Map()
export const hutKey = (n, state) => state === 'out' ? n + 'out' : n + state
export const hasHut = (n, state) => huts.has(hutKey(n, state))
export const keepHut = (n, state, im) => { if (!hasHut(n, state)) huts.set(hutKey(n, state), im) }
export function hut(sheet, n, state) {
  const key = hutKey(n, state)
  if (!huts.has(key)) huts.set(key, bakeHut(sheet, n, state))
  return huts.get(key)
}

const mix = (a, b, k) => a + (b - a) * k
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
// Upper edge of a collapsed roof, from a standing stub on the left down to the wall on the right,
// as a fraction of the height from the top.
function sag(x, seed) {
  const jag = (noise(x * 26, 1, seed) - .5) * .09 + (noise(x * 70, 4, seed) - .5) * .05
  const fall = x < .34 ? 0 : x < .5 ? (x - .34) / .16 * .44 : x < .86 ? .44 + (x - .5) * .22 : .52 - (x - .86) * .5
  return x < .34 ? jag * .4 + Math.max(0, .1 - x * .2) : fall + .1 + jag
}
function stub(x, seed) {
  // Only posts and a low stretch of wall.
  return .76 + (noise(x * 18, 2, seed) - .5) * .24 + (noise(x * 60, 3, seed) - .5) * .08
}

function bakeHut(sheet, n, state) {
  const kind = KIND[n], out = state === 'out', shape = out ? RUIN[n] : state
  const seed = kind.seed
  return canvas(HUT.size, HUT.size, g => {
    disc(g, 124, 206, 104, 15, '#163b3a4d')
    if (shape === 'collapsed' || shape === 'charred') {
      // A ring of scorched ground.
      disc(g, 120, 205, 112, 17, '#2a201c88')
      disc(g, 128, 207, 84, 12, '#191312aa')
    }
    const face = canvas(W, H, p => {
      p.imageSmoothingEnabled = true; p.imageSmoothingQuality = 'high'
      p.drawImage(sheet, ...SHEET[kind.sheet], 0, 0, W, H)
      const im = p.getImageData(0, 0, W, H), d = im.data
      for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
        const o = (y * W + x) * 4
        if (!d[o + 3]) continue
        const u = x / W, v = y / H
        let r = d[o], gr = d[o + 1], b = d[o + 2]
        const lum = (r * .3 + gr * .59 + b * .11) / 255
        // Recolour the roof: tiles are teal in the source, thatch is yellow.
        if (kind.roof && v < .64 && (kind.sheet === 'tile' ? gr > r + 14 && b > r : r > 120 && gr > 95 && b < gr - 25 && v < .58)) {
          const k = lum * 1.75
          r = kind.roof[0] * k; gr = kind.roof[1] * k; b = kind.roof[2] * k
        }
        const window = d[o] > 205 && d[o + 1] > 140 && d[o + 2] < 130 && v > .5
        const rough = noise(x / 13, y / 11, seed) * .6 + noise(x / 4.5, y / 4.5, seed + 2) * .4
        if (state === 'whole' || state === 'fixed' || state === 'mend') {
          if (state === 'mend') {
            const soot = clamp((rough - .5) * 2.4) * .6
            r = mix(r, 58, soot); gr = mix(gr, 46, soot); b = mix(b, 42, soot)
            if (window) { r = 58; gr = 52; b = 66 }
            if (v < sag(u, seed) + .02) d[o + 3] = 0
          }
          d[o] = r; d[o + 1] = gr; d[o + 2] = b
          continue
        }
        // Soot: heavy on the roof, light at the base, heavier on the collapsed half.
        let soot = shape === 'burning' ? clamp((rough - .47 + (.62 - v) * .6) * 2.4) * .88
          : shape === 'collapsed' ? clamp((rough - .3 + (u - .35) * .7 + (.6 - v) * .5) * 2) * .95 : clamp(.72 + rough * .4)
        if (out) soot = clamp(soot + .3)
        const coal = lum * 62 + 14
        r = mix(r, coal * 1.08, soot); gr = mix(gr, coal * .92, soot); b = mix(b, coal * .9, soot)
        if (window) {
          if (out || shape === 'charred') { r = 26; gr = 22; b = 28 }
          else { r = 255; gr = 150 + rough * 90; b = 40 + rough * 60 }
        }
        const edge = shape === 'collapsed' ? v - sag(u, seed) : shape === 'charred' ? v - stub(u, seed) : 1
        if (edge < 0) { d[o + 3] = 0; continue }
        if (shape === 'charred' && noise(x / 9, y / 12, seed + 8) > .62 && v < .93) { d[o + 3] = 0; continue }
        // Holes burnt through the roof, their rims still glowing.
        if (shape === 'burning' && v < .56) {
          const hole = noise(x / 17, y / 13, seed + 5)
          if (hole > .7) { r = 34; gr = 18; b = 16; if (hole < .735 && !out) { r = 255; gr = 128; b = 38 } }
        }
        const hot = shape === 'charred' ? .012 : .022
        if (edge < hot && !out && noise(x / 5, 9, seed) > .35) { r = 255; gr = 132 + rough * 60; b = 40 }
        else if (edge < hot * 1.6) { r *= .4; gr *= .36; b *= .36 }
        if (shape === 'charred' && !out && rough > .77) { r = 226; gr = 88; b = 30 }
        if (out && rough < .27) { r = r * .7 + 60; gr = gr * .7 + 62; b = b * .7 + 66 }
        d[o] = r; d[o + 1] = gr; d[o + 2] = b
      }
      p.putImageData(im, 0, 0)
    })
    const X = u => LEFT + u * W, Y = v => TOP + v * H
    const wood = out ? '#3a322e' : '#33221b', sheen = out ? '#5a524d' : '#a0471d'
    if (shape === 'collapsed') {
      // Behind the gap: the dark inside and rafters sticking up.
      g.fillStyle = '#1a100e'
      g.beginPath(); g.moveTo(X(.36), Y(.2)); g.lineTo(X(.5), Y(.42)); g.lineTo(X(.92), Y(.52)); g.lineTo(X(.92), Y(.72)); g.lineTo(X(.3), Y(.72)); g.fill()
      beam(g, X(.42), Y(.6), X(.56), Y(.12), 6, wood, sheen)
      beam(g, X(.6), Y(.64), X(.7), Y(.24), 5, wood, sheen)
      beam(g, X(.78), Y(.64), X(.83), Y(.33), 5, wood, sheen)
      beam(g, X(.38), Y(.26), X(.76), Y(.44), 5, wood, sheen)
    }
    if (shape === 'charred') {
      for (const [u, top, lean] of [[.08, .46, -3], [.3, .24, 2], [.52, .5, 0], [.7, .3, -4], [.93, .42, 4]])
        beam(g, X(u), Y(.97), X(u) + lean, Y(top), 8, wood, sheen)
      beam(g, X(.3), Y(.32), X(.7), Y(.44), 6, wood, sheen)
    }
    g.drawImage(face, LEFT, TOP)
    if (shape === 'collapsed') {
      // A fallen beam and a piece of roof against the wall, splinters by the door.
      beam(g, X(.44), Y(.4), X(.99), Y(.66), 8, wood, sheen)
      beam(g, X(.64), Y(.38), X(.86), Y(.86), 6, wood, sheen)
      beam(g, X(.84), Y(.99), X(1.02), Y(.9), 6, wood, sheen)
      beam(g, X(.56), Y(1.01), X(.72), Y(.98), 5, wood, sheen)
    }
    if (shape === 'charred') {
      disc(g, X(.5), Y(.97), 82, 13, '#2b2523'); disc(g, X(.4), Y(.95), 46, 10, '#4b4340'); disc(g, X(.7), Y(.97), 34, 8, '#5e5551')
      for (let k = 0; k < 7; k++) box(g, X(.16 + k * .11), Y(.93 + rand(k + seed) * .06), 9, 4, k % 2 ? '#1d1614' : '#3a2c26')
      if (!out) for (let k = 0; k < 16; k++) box(g, X(.14 + rand(k) * .74), Y(.9 + rand(k + 40) * .09), 3, 2, k % 3 ? '#ff7a2a' : '#ffc04a')
    }
    if (state === 'mend') mending(g, X, Y, seed)
    if (state === 'fixed') patched(g, X, Y, n)
  })
}

const PLANK = ['#e2b274', '#d6a263', '#edc48a']
function boards(g, x, y, w, count, tall = 7) {
  for (let k = 0; k < count; k++) {
    const slip = rand(k + x) * 8 - 4
    box(g, x + slip - 1, y + k * tall - 1, w + 2, tall + 1, '#7a4e2c')
    box(g, x + slip, y + k * tall, w, tall - 1, PLANK[k % 3])
    box(g, x + slip, y + k * tall, w, 1, '#ffe0ac')
    box(g, x + slip + 3, y + k * tall + 2, 2, 2, '#5b4632'); box(g, x + slip + w - 5, y + k * tall + 2, 2, 2, '#5b4632')
  }
}
function mending(g, X, Y, seed) {
  // The new frame: two pairs of rafters and a ridge, the first rows of boards already on.
  const wood = '#dca868', light = '#ffe0ac', dark = '#6d4426'
  beam(g, X(.38), Y(.56), X(.62), Y(.1), 7, wood, light, dark)
  beam(g, X(.9), Y(.58), X(.62), Y(.1), 7, wood, light, dark)
  beam(g, X(.52), Y(.3), X(.76), Y(.3), 6, wood, light, dark)
  beam(g, X(.24), Y(.08), X(.64), Y(.1), 6, wood, light, dark)
  boards(g, X(.46), Y(.44), 92, 4)
  boards(g, X(.66), Y(.7), 46, 3)
  // A ladder against the wall and a stack of new boards.
  const [lx, ly, ux, uy] = [X(.13), Y(1.02), X(.27), Y(.3)]
  for (const dx of [0, 15]) beam(g, lx + dx, ly, ux + dx, uy, 4, '#b98148', '#e8bd80', '#5b3a22')
  for (let k = 1; k < 9; k++) beam(g, mix(lx, ux, k / 9), mix(ly, uy, k / 9), mix(lx, ux, k / 9) + 15, mix(ly, uy, k / 9), 3, '#cf9857', null, '#5b3a22')
  boards(g, X(.68), Y(.93), 54, 3, 6)
}
function patched(g, X, Y, n) {
  // Repaired: visible new boards on wall and roof, small fish drying under the window.
  boards(g, X(.1), Y(.78), 28, 3, 6)
  boards(g, X([.6, .22, .56, .7, .3][n]), Y(.34), 34, 3, 6)
  const x0 = X(.62), x1 = X(.95), y = Y(.66)
  stroke(g, [[x0, y], [(x0 + x1) / 2, y + 5], [x1, y]], '#efe0b8', 1.5)
  for (let k = 0; k < 5; k++) {
    const x = mix(x0, x1, (k + .6) / 5.2), dy = y + 4 + Math.sin(k * 1.4) * 1.5
    disc(g, x, dy + 7, 3, 6, '#6d5038'); disc(g, x, dy + 6, 2, 5, '#c99a68'); box(g, x - 3, dy + 12, 6, 3, '#6d5038')
  }
}

// ---- The three traps ----
const parts = {}
const part = (name, w, h, paint) => parts[name] ||= canvas(w * 2, h * 2, g => { g.scale(2, 2); paint(g) })

// The bulging net over three fish: 84x44, bottom centre.
export const net = () => part('net', 84, 46, g => {
  g.save()
  g.beginPath(); g.moveTo(3, 42); g.quadraticCurveTo(8, 15, 27, 10); g.quadraticCurveTo(42, 3, 58, 10); g.quadraticCurveTo(78, 16, 81, 42)
  g.quadraticCurveTo(42, 47, 3, 42); g.closePath()
  g.fillStyle = '#d8c08a20'; g.fill(); g.clip()
  for (const [color, dy] of [['#4b3a2a', .8], ['#f0dcaa', 0]]) for (let k = -6; k < 13; k++) {
    stroke(g, [[k * 10 - 14, 48 + dy], [k * 10 + 12, 22 + dy], [k * 10 + 34, -6 + dy]], color, .8)
    stroke(g, [[k * 10 + 40, 48 + dy], [k * 10 + 14, 22 + dy], [k * 10 - 8, -6 + dy]], color, .8)
  }
  g.restore()
  // Thick rope and floats along the edge.
  for (const [color, w] of [['#4b3526', 3.4], ['#c99b5e', 1.8]]) stroke(g, [[3, 42], [22, 44], [42, 44.5], [62, 44], [81, 42]], color, w)
  for (const x of [12, 30, 54, 72]) { disc(g, x, 43.5, 3.4, 2.8, '#5a2a22'); disc(g, x, 43, 2.5, 2, '#e2603e'); box(g, x - 1, 42, 2, 1, '#ffd0a8') }
})
// The net lying flat on the sand once cut.
export const flatNet = () => part('flatNet', 84, 24, g => {
  g.save()
  g.beginPath(); g.ellipse(40, 13, 36, 9, 0, 0, 7); g.fillStyle = '#7a5a3826'; g.fill(); g.clip()
  for (const [color, dy] of [['#5b452f', .7], ['#e3cd9c', 0]]) for (let k = -3; k < 18; k++) {
    stroke(g, [[k * 6 - 8, 24 + dy], [k * 6 + 4, 12 + Math.sin(k) * 2 + dy], [k * 6 + 16, dy]], color, .8)
    stroke(g, [[k * 6 + 14, 24 + dy], [k * 6 + 2, 12 + Math.cos(k) * 2 + dy], [k * 6 - 10, dy]], color, .8)
  }
  g.restore()
  for (const [x, y] of [[9, 17], [27, 21], [58, 20], [70, 10]]) { disc(g, x, y, 3.2, 2.6, '#5a2a22'); disc(g, x, y - .5, 2.3, 1.8, '#e2603e') }
})
export function stake(art, x, y, loop) {
  art.oval(x + 1, y, 6, 2.4, '#00000033')
  art.rect(x - 3, y - 15, 6, 16, '#3d2819'); art.rect(x - 2, y - 14, 4, 15, '#a06c3e'); art.rect(x - 2, y - 14, 1, 15, '#d49a5e')
  art.oval(x, y - 14.5, 3, 1.6, '#e2b27a')
  if (loop) { art.rect(x - 4, y - 10, 8, 3, '#4b3526'); art.rect(x - 3, y - 10, 6, 2, '#e0bd83') }
}

// The broken mast leans from the sandbar over the water with the cage on its tip. Foot at (12, 78),
// tip at (113, 28).
export const mast = () => part('mast', 134, 96, g => {
  disc(g, 14, 79, 17, 5, '#5a412c66'); disc(g, 12, 78, 12, 4, '#c8995f')
  beam(g, 12, 76, 113, 28, 7, '#7d4c31', '#b9794c')
  for (const k of [.18, .42, .66, .86]) { const x = mix(12, 113, k), y = mix(76, 28, k); stroke(g, [[x - 2, y - 5], [x + 3, y + 4]], '#3b241a', 2) }
  // A snapped yard and a torn sail.
  beam(g, 50, 26, 72, 64, 4.5, '#6d432c', '#a86c43')
  g.fillStyle = '#4a3a30'; g.beginPath(); g.moveTo(51, 29); g.lineTo(71, 63); g.lineTo(62, 84); g.lineTo(57, 71); g.lineTo(49, 82); g.lineTo(46, 60); g.lineTo(38, 64); g.closePath(); g.fill()
  g.fillStyle = '#e9d5a6'; g.beginPath(); g.moveTo(51, 32); g.lineTo(69, 63); g.lineTo(61, 80); g.lineTo(57, 67); g.lineTo(49, 78); g.lineTo(47, 57); g.lineTo(40, 61); g.closePath(); g.fill()
  stroke(g, [[53, 41], [50, 62]], '#c9ae7a', 1.4); stroke(g, [[61, 54], [59, 66]], '#c9ae7a', 1.4)
  stroke(g, [[110, 23], [115, 33]], '#4b3526', 3)
  g.fillStyle = '#3b241a'; g.beginPath(); g.moveTo(112, 24); g.lineTo(125, 18); g.lineTo(120, 25); g.lineTo(129, 27); g.lineTo(115, 33); g.fill()
})
// Cage, 40x38: front and back bars are separate so the fish fits between them.
const bars = (g, y0, y1, dark, body, shine, xs) => {
  for (const x of xs) { box(g, x - 1.5, y0, 3.5, y1 - y0, dark); box(g, x - .5, y0, 1.6, y1 - y0, body); box(g, x - .5, y0, .6, y1 - y0, shine) }
}
export const cageBack = () => part('cageBack', 44, 40, g => {
  box(g, 3, 6, 38, 30, '#10202a55'); bars(g, 6, 32, '#1c2329', '#46535b', '#66757d', [8, 16, 24, 32, 38])
  box(g, 3, 4, 38, 4, '#1c2329'); box(g, 4, 5, 36, 2, '#5b6a72')
})
export const cageFront = () => part('cageFront', 44, 40, g => {
  bars(g, 8, 37, '#151b20', '#7f8d95', '#c4d0d4', [4, 40])
  for (const y of [6, 34]) { box(g, 1, y, 42, 5, '#151b20'); box(g, 2, y + 1, 40, 3, '#74828a'); box(g, 2, y + 1, 40, 1, '#c4d0d4') }
  for (const [x, y] of [[3, 7.5], [40, 7.5], [3, 35.5], [40, 35.5], [22, 7.5]]) box(g, x, y, 1.5, 1.5, '#33404a')
  for (const [x, y] of [[8, 9], [30, 10], [18, 36], [36, 34]]) box(g, x, y, 4, 2, '#a5583a')
})
export const cageDoor = () => part('cageDoor', 33, 30, g => {
  bars(g, 1, 28, '#151b20', '#7f8d95', '#c4d0d4', [2, 11, 20, 29]); for (const y of [0, 27]) { box(g, 0, y, 32, 3, '#151b20'); box(g, 1, y + 1, 30, 1, '#97a5ac') }
  box(g, 25, 9, 7, 9, '#3a2c1a'); box(g, 26, 10, 5, 7, '#d9a441'); box(g, 28, 12, 1, 3, '#3a2c1a')
})
export function chain(art, x0, y0, x1, y1) {
  const n = Math.max(2, Math.round(Math.hypot(x1 - x0, y1 - y0) / 3.4))
  for (let k = 0; k <= n; k++) {
    const x = mix(x0, x1, k / n), y = mix(y0, y1, k / n) + Math.sin(k / n * Math.PI) * 2
    if (k % 2) { art.rect(x - 1, y - 2, 2, 4, '#20282e'); art.rect(x - 1, y - 1, 1, 2, '#aab8be') } else { art.rect(x - 2, y - 2, 4, 4, '#20282e'); art.rect(x - 1, y - 1, 2, 2, '#8d9ba2') }
  }
}
// Barrel, 34x36: the back rim is separate so the smallest one can peek out.
export const barrelBack = () => part('barrelBack', 38, 40, g => { disc(g, 19, 9, 14, 5, '#2c1a12'); disc(g, 19, 9.5, 12, 4, '#2d5d78'); disc(g, 16, 9, 5, 1.4, '#7cc4dc') })
export const barrel = () => part('barrel', 38, 40, g => {
  g.save()
  g.beginPath(); g.moveTo(5, 9); g.bezierCurveTo(-1, 20, 1, 30, 7, 37); g.quadraticCurveTo(19, 41, 31, 37); g.bezierCurveTo(37, 30, 39, 20, 33, 9); g.quadraticCurveTo(19, 17, 5, 9); g.closePath()
  g.fillStyle = '#2f1c12'; g.fill(); g.clip()
  for (let k = 0; k < 7; k++) { box(g, 2 + k * 5, 8, 4.4, 32, ['#a9703f', '#96603a', '#b67c48'][k % 3]); box(g, 2 + k * 5, 8, 1, 32, '#d49a5e') }
  box(g, 27, 8, 12, 32, '#00000030')
  for (const y of [16, 29]) { stroke(g, [[-1, y], [19, y + 4], [39, y]], '#2b2f33', 4); stroke(g, [[-1, y - .6], [19, y + 3.4], [39, y - .6]], '#8d9aa0', 2) }
  g.restore()
  stroke(g, [[5, 9], [12, 13], [19, 14], [26, 13], [33, 9]], '#2f1c12', 2.4); stroke(g, [[5, 8.4], [12, 12], [19, 13], [26, 12], [33, 8.4]], '#d49a5e', 1.4)
})
export const stone = () => part('stone', 34, 22, g => {
  g.fillStyle = '#2f3436'; g.beginPath(); g.moveTo(2, 18); g.lineTo(4, 8); g.lineTo(12, 2); g.lineTo(24, 2); g.lineTo(32, 10); g.lineTo(32, 18); g.lineTo(26, 21); g.lineTo(8, 21); g.closePath(); g.fill()
  g.fillStyle = '#8b9290'; g.beginPath(); g.moveTo(4, 17); g.lineTo(6, 9); g.lineTo(13, 4); g.lineTo(23, 4); g.lineTo(30, 11); g.lineTo(30, 17); g.lineTo(25, 19); g.lineTo(9, 19); g.closePath(); g.fill()
  g.fillStyle = '#b9bfba'; g.beginPath(); g.moveTo(7, 9); g.lineTo(13, 4); g.lineTo(23, 4); g.lineTo(26, 8); g.lineTo(15, 10); g.closePath(); g.fill()
  stroke(g, [[15, 10], [17, 18]], '#666e6d', 1.2); stroke(g, [[26, 8], [27, 15]], '#666e6d', 1.2)
  for (const [x, y] of [[8, 15], [21, 14], [12, 7]]) box(g, x, y, 3, 1.5, '#6f8a5a')
})

// The leader's boat, 56x26, bottom centre.
export const boat = () => part('boat', 60, 28, g => {
  g.fillStyle = '#2b1b16'; g.beginPath(); g.moveTo(2, 8); g.quadraticCurveTo(30, 18, 58, 6); g.quadraticCurveTo(53, 25, 40, 26); g.lineTo(17, 26); g.quadraticCurveTo(6, 24, 2, 8); g.fill()
  g.fillStyle = '#4b4a58'; g.beginPath(); g.moveTo(5, 11); g.quadraticCurveTo(30, 20, 55, 9); g.quadraticCurveTo(50, 22, 39, 24); g.lineTo(18, 24); g.quadraticCurveTo(9, 22, 5, 11); g.fill()
  stroke(g, [[4, 9], [18, 13.5], [30, 14.5], [44, 12.5], [56, 7.5]], '#8d7bb0', 1.8)
  stroke(g, [[8, 17], [30, 21], [51, 16]], '#33323f', 1.2)
})
export const plank = () => part('plank', 34, 10, g => {
  box(g, 0, 1, 34, 8, '#3d2819'); box(g, 1, 2, 32, 5, '#b98148'); box(g, 1, 2, 32, 1, '#ecc48a'); box(g, 1, 5, 32, 1, '#94632f'); box(g, 4, 3, 2, 2, '#4b3526'); box(g, 28, 3, 2, 2, '#4b3526')
})

// ---- Village props ----
export const well = () => part('well', 48, 54, g => {
  disc(g, 24, 46, 19, 7, '#00000033')
  for (const x of [8, 37]) { box(g, x, 12, 4, 30, '#3d2819'); box(g, x + 1, 12, 2, 30, '#a06c3e') }
  g.fillStyle = '#3a1f1a'; g.beginPath(); g.moveTo(1, 15); g.lineTo(24, 1); g.lineTo(47, 15); g.lineTo(47, 18); g.lineTo(1, 18); g.fill()
  g.fillStyle = '#4e8a92'; g.beginPath(); g.moveTo(3, 15); g.lineTo(24, 3); g.lineTo(45, 15); g.lineTo(45, 16); g.lineTo(3, 16); g.fill()
  for (let k = 0; k < 6; k++) stroke(g, [[24, 4], [5 + k * 7.6, 15.5]], '#3a6d75', .8)
  stroke(g, [[24, 17], [24, 33]], '#e3cd9c', 1.2)
  box(g, 7, 34, 34, 13, '#3c4144'); for (let r = 0; r < 2; r++) for (let k = 0; k < 5; k++) box(g, 8 + k * 6.6 - (r ? 2 : 0), 38 + r * 4.4, 5.6, 3.6, ['#9aa19d', '#868e8b', '#aab0ab'][(k + r) % 3])
  disc(g, 24, 35, 17, 5.4, '#3c4144'); disc(g, 24, 34.4, 15.6, 4.6, '#b7bdb7'); disc(g, 24, 35, 12, 3.3, '#23333f'); disc(g, 22, 35.6, 6, 1.2, '#4f9cc0')
})
export const rack = () => part('rack', 56, 46, g => {
  disc(g, 28, 42, 25, 4, '#0000002e')
  for (const x of [5, 48]) { beam(g, x, 42, x + 1, 5, 3, '#a06c3e', '#d49a5e'); beam(g, x - 4, 43, x + 1, 20, 2, '#8a5a34', null) }
  for (const y of [8, 21]) beam(g, 3, y, 53, y, 2.4, '#b98148', '#e8bd80')
  for (let r = 0; r < 2; r++) for (let k = 0; k < 6; k++) {
    const x = 10 + k * 7.2, y = 10 + r * 13
    stroke(g, [[x, y - 2], [x, y + 1]], '#efe0b8', .8); disc(g, x, y + 5, 2.6, 4.8, '#54402f'); disc(g, x, y + 4.6, 1.8, 4, ['#c99a68', '#b9c0bd', '#d8ab74'][(k + r) % 3]); box(g, x - 2.5, y + 9, 5, 2, '#54402f')
  }
})
export const hay = () => part('hay', 52, 30, g => {
  disc(g, 26, 25, 24, 4.5, '#1d140f77'); disc(g, 26, 18, 21, 10, '#4a2f18'); disc(g, 26, 17, 19, 9, '#a8752f'); disc(g, 21, 13, 12, 6, '#d6a144')
  for (let k = 0; k < 22; k++) { const x = 9 + rand(k) * 34, y = 9 + rand(k + 9) * 14; stroke(g, [[x, y], [x + rand(k + 3) * 8 - 4, y - 5]], ['#f0c868', '#7a5020', '#3a2415'][k % 3], 1) }
  disc(g, 30, 14, 9, 4, '#241712')
})
export const ashes = () => part('ashes', 52, 30, g => {
  disc(g, 26, 24, 23, 5, '#1d140f88'); disc(g, 26, 22, 17, 5, '#3a302b'); disc(g, 23, 20, 9, 3, '#5d534d')
  for (let k = 0; k < 9; k++) box(g, 10 + rand(k) * 30, 18 + rand(k + 5) * 7, 4, 1.5, k % 2 ? '#1b1411' : '#746a62')
})
// Old wounds: scorch marks left on the sand for a while by the beam.
export const scorch = () => part('scorch', 30, 14, g => {
  disc(g, 15, 7, 13, 5, '#2a1a1466'); disc(g, 15, 7, 9, 3.4, '#1a0f0c99'); disc(g, 14, 6.6, 4, 1.6, '#0d0706aa')
})
// The wreck's hold: a bronze bell wrapped in cloth, a crate and the blanket behind it.
export const bell = () => part('bell', 40, 48, g => {
  disc(g, 20, 44, 17, 3.5, '#00000044')
  for (const x of [3, 34]) { box(g, x, 6, 4, 38, '#2f1c12'); box(g, x + 1, 6, 2, 38, '#8a5a34') }
  box(g, 1, 3, 38, 5, '#2f1c12'); box(g, 2, 4, 36, 2, '#a06c3e')
  g.fillStyle = '#3f2a10'; g.beginPath(); g.moveTo(14, 9); g.lineTo(26, 9); g.quadraticCurveTo(27, 22, 32, 29); g.lineTo(8, 29); g.quadraticCurveTo(13, 22, 14, 9); g.fill()
  g.fillStyle = '#c08a34'; g.beginPath(); g.moveTo(15, 10); g.lineTo(25, 10); g.quadraticCurveTo(26, 21, 30, 28); g.lineTo(10, 28); g.quadraticCurveTo(14, 21, 15, 10); g.fill()
  stroke(g, [[17, 12], [14, 26]], '#f0cd74', 1.6); box(g, 11, 24, 18, 1, '#8a5f1e')
  // The cloth around the clapper is still new.
  disc(g, 20, 32, 6, 5, '#4c4a52'); disc(g, 20, 31.5, 5, 4, '#e8e4da'); stroke(g, [[16, 30], [24, 33]], '#b9b3a6', 1); stroke(g, [[22, 35], [25, 40]], '#e8e4da', 2)
})
export const crate = () => part('crate', 34, 32, g => {
  disc(g, 17, 29, 16, 3, '#00000044'); box(g, 2, 3, 30, 26, '#2f1c12'); box(g, 3, 4, 28, 24, '#9a683c')
  for (const y of [4, 12, 20]) box(g, 3, y, 28, 1, '#d49a5e'); for (const y of [11, 19]) box(g, 3, y, 28, 1, '#5b3a22')
  beam(g, 5, 26, 29, 6, 3, '#b67c48', '#e2b27a'); box(g, 3, 4, 3, 24, '#7d5030'); box(g, 28, 4, 3, 24, '#7d5030')
})
export const blanket = open => part('blanket' + open, 38, 18, g => {
  disc(g, 19, 13, 18, 4, '#00000044')
  if (open) { disc(g, 12, 9, 11, 6, '#3b2c4e'); disc(g, 12, 8.4, 10, 5, '#7b6aa0'); stroke(g, [[4, 7], [20, 9]], '#c9bde0', 1.4); disc(g, 28, 12, 7, 3, '#8a7a5a') }
  else { disc(g, 19, 9, 17, 7.4, '#3b2c4e'); disc(g, 19, 8.4, 16, 6.4, '#7b6aa0'); for (const y of [5, 9, 12]) stroke(g, [[6, y], [19, y + 1.6], [32, y]], '#a99ac6', 1.2); disc(g, 27, 7, 4, 2.4, '#9c8cc0') }
})
export const oldPhoto = () => part('oldPhoto', 14, 12, g => {
  box(g, 0, 0, 14, 12, '#5a4a38'); box(g, 1, 1, 12, 10, '#f3e6c6'); box(g, 2, 2, 10, 7, '#7fa3a8'); box(g, 9, 2, 2, 7, '#f3efe2'); box(g, 9, 4, 2, 1, '#c8584a'); box(g, 4, 5, 3, 4, '#4a4452'); box(g, 6, 6, 3, 2, '#fff')
})
