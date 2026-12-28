// Things along the streets of Maple Town (server/world/maps/maple_bridge.py): what stands still is painted once,
// what moves after somebody touched it follows from the seconds since then.
import { K } from './pix.js'

const WOOD = '#a9764a', DARK = '#5a3f34', IRON = '#59616e', CREAM = '#fff2cf', GOLD = '#e8b54a', RED = '#c9483a', LEAF = '#6f9a4a', INK = '#3a2c34', NAVY = '#33495e', COVER = '#8a9094'
const range = (n, f) => Array.from({ length: n }, (_, k) => f(k)), TAU = Math.PI * 2
const ago = (E, id) => E.row(id)?.ago ?? 99, turn = (E, id) => E.row(id)?.n || 0

const props = {
  mb_flap: [44, 72, 13, 66, p => {
    for (const x of [-7, 22]) p.post(x, -20, 3, 21, IRON, .1)
    p.fill(-10, -60, 38, 43, NAVY, 2); p.fill(-10, -60, 38, 2, NAVY, 5); p.fill(-10, -19, 38, 2, NAVY, 0); p.fill(-7, -64, 32, 6, RED, 3); p.fill(-7, -64, 32, 1, RED, 5)
    for (let k = 0; k < 7; k++) p.fill(-4 + k * 4, -62, k % 3 === 2 ? 1 : 3, 2, CREAM, 5)
    p.edge().shadow(9, 0, 20, 4)
  }],
  mb_bell: [34, 58, 12, 52, p => {
    p.post(-3, -48, 4, 49, WOOD, .1); p.fill(-4, -50, 16, 3, WOOD, 4); p.line(-1, -38, 8, -47, WOOD, 2, 2); p.fill(-6, -2, 10, 3, IRON, 2)
    p.edge().shadow(0, 0, 9, 3)
  }],
  mb_crumbs: [4, 4, 2, 2, p => { p.set(0, 0, K('#e8cfa0')[4]) }],
  // The old gate over the road into town; its lantern hangs in the middle.
  mb_arch: [108, 92, 12, 84, p => {
    for (const x of [-4, 68]) { p.post(x, -70, 7, 71, '#a8463a', .1); p.fill(x - 2, -6, 11, 7, IRON, 3); p.fill(x - 2, -6, 11, 1, IRON, 5) }
    p.fill(-2, -52, 76, 5, '#a8463a', 3); p.fill(-2, -52, 76, 1, '#a8463a', 5)
    for (let x = -10; x < 82; x++) { const lift = Math.round(((x - 36) / 46) ** 2 * 6); p.fill(x, -74 - lift, 1, 8, NAVY, x % 5 ? 3 : 2); p.fill(x, -75 - lift, 1, 2, NAVY, 5); p.fill(x, -66 - lift, 1, 3, '#a8463a', 2) }
    p.fill(20, -65, 32, 13, DARK, 2); p.fill(22, -63, 28, 9, CREAM, 4); for (const x of [26, 36, 45]) { p.ball(x, -59, 2.6, 2.8, RED); p.set(x, -56, K(DARK)[2]) }
    p.line(8, -47, 8, -42, INK, 1); p.line(64, -47, 64, -42, INK, 1); for (const x of [8, 64]) { p.ball(x, -37, 4.4, 5.4, '#f08a3c'); p.fill(x - 2, -43, 5, 1, DARK, 1); p.fill(x - 2, -32, 5, 1, DARK, 1) }
    p.edge()
  }],
  mb_dock: [44, 48, 22, 42, p => {
    p.fill(-14, -4, 28, 5, IRON, 3); p.fill(-14, -4, 28, 1, IRON, 5); p.post(9, -36, 7, 33, '#7fb8b0', .1); p.fill(8, -38, 9, 3, '#7fb8b0', 5); p.fill(11, -31, 3, 6, '#dffff0', 5)
    p.edge().shadow(0, 0, 18, 4)
  }],
  mb_wagon: [52, 92, 26, 84, p => {
    for (const y of [-50, -7]) for (const x of [-16, 11]) { p.fill(x, y, 6, 9, INK, 2); p.fill(x + 1, y + 1, 2, 7, IRON, 4) }
    p.fill(-18, -62, 36, 60, DARK, 2); p.fill(-18, -14, 36, 12, '#6b4a3a', 3); for (let k = 0; k < 6; k++) p.fill(-17 + k * 6, -13, 5, 10, '#7c5744', k % 2 ? 3 : 4)
    // The grey cover, tied down with cords; one corner has come loose and shows a crate.
    for (let y = -76; y < -14; y++) { const w = 18 + (y > -20 ? 1 : 0) - (y < -72 ? (-72 - y) * 1.5 : 0); for (let x = -w; x <= w; x++) { const fold = Math.sin(x * .42 + y * .05) + Math.sin(y * .23) * .4; p.set(x, y, K(COVER)[y < -70 ? 5 : fold > .9 ? 4 : fold < -.9 ? 2 : 3]) } }
    for (const y of [-64, -46, -28]) p.line(-18, y, 18, y + 3, '#d8c39a', 3); for (const x of [-9, 8]) p.line(x, -72, x, -15, '#d8c39a', 3)
    p.fill(6, -24, 12, 10, WOOD, 3); p.fill(6, -24, 12, 1, WOOD, 5); p.poly([[9, -16], [15, -16], [12, -21]], '#f08a24', 4)
    p.edge().shadow(0, 0, 22, 4)
  }],
  mb_stop: [84, 54, 42, 48, p => {
    for (const x of [-31, 28]) p.post(x, -26, 4, 27, IRON, .1); for (let x = -36; x < 37; x++) for (let y = 0; y < 7; y++) p.set(x, -24 + y, K((x + y + 90) % 14 < 7 ? CREAM : RED)[y ? 4 : 5])
    p.fill(-1, -40, 3, 18, IRON, 3); p.ball(0, -41, 5, 5, INK); p.ball(0, -41, 3.4, 3.4, RED); p.edge().shadow(0, 0, 36, 3)
  }],
  // The retired engine: moss on the boiler, flowers in the chimney, an open cab for two.
  mb_engine: [118, 92, 62, 84, p => {
    for (const x of [-34, -12, 14, 34]) { p.ball(x, -8, 8, 8, IRON); p.ball(x, -8, 4, 4, '#8a4a40'); p.ball(x, -8, 1.6, 1.6, GOLD) }
    p.fill(-50, -20, 100, 7, '#5e2a2a', 3); p.fill(-50, -20, 100, 1, '#8a4a40', 5)
    p.fill(-46, -44, 44, 25, '#a8483c', 3); p.fill(-46, -44, 44, 2, '#a8483c', 5); p.fill(-42, -40, 36, 17, '#a8483c', 2); p.fill(-44, -30, 40, 1, GOLD, 3)
    for (const x of [-47, -4]) p.post(x, -72, 3, 30, '#5e2a2a', .1); p.fill(-52, -78, 56, 7, '#7c3530', 3); p.fill(-52, -78, 56, 2, '#7c3530', 5); p.fill(-49, -80, 50, 2, LEAF, 3); for (const x of [-40, -22, -8]) p.ball(x, -80, 5, 2, LEAF)
    for (let y = 0; y < 25; y++) { const k = y < 4 ? 5 : y < 14 ? 4 : y < 20 ? 3 : 2; p.fill(-1, -44 + y, 47, 1, '#a8483c', k) } for (const x of [10, 24, 38]) p.fill(x, -44, 2, 25, GOLD, 3)
    p.fill(44, -42, 5, 21, INK, 2); p.ball(48, -31, 4, 6, '#d8c39a'); p.fill(30, -60, 9, 17, IRON, 2); p.fill(28, -62, 13, 4, IRON, 4); for (const [x, y, c] of [[31, -66, '#f0c84a'], [35, -68, '#e58fa8'], [39, -65, CREAM]]) { p.line(x, y + 4, x, y, LEAF, 3); p.ball(x, y, 2, 2, c) }
    p.ball(16, -46, 5, 4, GOLD); for (let k = 0; k < 40; k++) { const x = -1 + (k * 37) % 46, y = -45 + (k * 13) % 7; if ((k * 7) % 5 < 3) p.set(x, y, K(LEAF)[k % 2 ? 3 : 4]) }
    for (let k = 0; k < 26; k++) p.line(-52 + k * 4, 0, -53 + k * 4 + k % 3, -4 - k % 4 * 2, LEAF, k % 3 + 2); p.edge().shadow(0, 0, 52, 4)
  }],
  // The side of the cab, before whoever sits in it.
  mb_engine_side: [118, 92, 62, 84, p => { p.fill(-46, -44, 44, 25, '#a8483c', 3); p.fill(-46, -44, 44, 2, '#a8483c', 5); p.fill(-42, -40, 36, 17, '#a8483c', 2); p.fill(-44, -30, 40, 1, GOLD, 3); p.edge() }],
  mb_books: [96, 74, 48, 66, p => {
    p.fill(-37, -54, 74, 51, '#3f6f78', 3); p.fill(-37, -54, 74, 2, '#3f6f78', 5); p.fill(-34, -44, 68, 24, DARK, 1); for (const x of [-26, 26]) { p.ball(x, -3, 6, 5, IRON); p.ball(x, -3, 2.4, 2.4, GOLD) }
    let x = -33; for (let k = 0; x < 31; k++) { const w = 2 + (k * 7) % 3, h = 8 + (k * 5) % 3; if (k % 9 !== 7) { p.fill(x, -33 - h + 1, w, h, [RED, '#5f86a2', GOLD, LEAF, '#8a6aa8', CREAM][k % 6], 4); p.fill(x, -33 - h + 1, 1, h, [RED, '#5f86a2', GOLD, LEAF, '#8a6aa8', CREAM][k % 6], 2) } x += w }
    x = -33; for (let k = 0; x < 31; k++) { const w = 2 + (k * 5) % 3, h = 7 + (k * 3) % 4; if (k % 8 !== 5) p.fill(x, -21 - h + 1, w, h, [GOLD, '#8a6aa8', '#7fb0c8', RED, CREAM, LEAF][k % 6], 3); x += w }
    p.fill(-34, -32, 68, 1, WOOD, 5); p.fill(-36, -20, 72, 6, WOOD, 4); p.fill(-36, -20, 72, 1, WOOD, 5); p.fill(-36, -15, 72, 1, WOOD, 1); range(5, k => { p.fill(-30 + k * 13, -23, 10, 3, [CREAM, RED, '#7fb0c8', LEAF, GOLD][k], 4); p.fill(-30 + k * 13, -21, 10, 1, CREAM, 5) })
    for (let k = 0; k < 10; k++) { p.fill(-41 + k * 8, -62, 8, 11, k % 2 ? CREAM : '#c9674a', 4); p.fill(-41 + k * 8, -62, 8, 2, k % 2 ? CREAM : '#c9674a', 5); p.ball(-37 + k * 8, -51, 4, 2.4, k % 2 ? CREAM : '#c9674a') }
    p.edge().shadow(0, 0, 40, 4)
  }],
  mb_beans: [66, 48, 18, 42, p => {
    p.fill(-14, -10, 52, 12, '#6e4a34', 3); for (let k = 0; k < 40; k++) p.set(-13 + (k * 17) % 50, -9 + (k * 7) % 10, K('#6e4a34')[k % 2 ? 2 : 4]); p.fill(-15, 1, 54, 2, WOOD, 3); p.fill(-15, -11, 54, 1, WOOD, 4)
    p.post(39, -20, 2, 22, WOOD, .1); p.fill(33, -26, 14, 8, CREAM, 4); p.fill(35, -24, 10, 1, DARK, 2); p.fill(35, -21, 7, 1, DARK, 2); p.edge()
  }],
}

const dove = (E, form, x, y, face, anim) => { if (E.wild) E.wild(form, x, y, face, anim, .55, E.t) }
const live = {
  mb_flap(E, u, v) {
    const a = ago(E, 'maple_flap')
    for (let r = 0; r < 4; r++) for (let k = 0; k < 6; k++) {
      const flips = a < 1.7 + r * .15 && Math.sin(a * 26 + k + r) > 0, x = u - 6 + k * 5, y = v - 53 + r * 8
      E.art.rect(x, y, 4, 6, r === 3 && k > 2 ? '#2a3b4c' : '#1f2d3a')
      if (flips) E.art.rect(x, y + 2, 4, 2, '#dfe8ea')
      else if (r < 3 || k < 2) E.art.rect(x + 1, y + 2 + (k * r) % 2, 2, 2, r === 3 ? '#f0a04a' : '#fff2cf')
      E.art.rect(x, y + 3, 4, 1, '#00000055')
    }
  },
  mb_bell(E, u, v) {
    const a = ago(E, 'maple_bell'), s = a < 3 ? Math.sin(a * 11) * (3 - a) * 1.6 : 0
    E.art.line(u + 9, v - 47, u + 9 + s, v - 41, '#5a3f34', 1.4); E.art.oval(u + 9 + s, v - 37, 5.4, 5.4, '#6a4a18'); E.art.oval(u + 9 + s, v - 37.6, 4.4, 4.4, '#e8b54a'); E.art.rect(u + 4 + s, v - 35, 11, 3, '#6a4a18'); E.art.rect(u + 5 + s, v - 35, 9, 2, '#f4d07a')
    E.art.oval(u + 9 + s * 1.5, v - 31, 1.6, 1.6, '#6a4a18'); E.art.line(u + 9 + s, v - 30, u + 9 + s * .4, v - 15, '#d8c39a', 1.4)
  },
  mb_crumbs(E, u, v) {
    const a = ago(E, 'maple_doves'), night = E.dark > .6
    if (night) return
    if (a < 12) for (let k = 0; k < 12; k++) { const q = Math.min(1, a * 1.8 + k % 3 * .1), left = 12 - a; if (k < left * 1.3) E.art.rect(Math.round(u + ((k * 29) % 58 - 29) * q), Math.round(v + 2 + (k * 7) % 11 - Math.sin(q * Math.PI) * 14), 2, 1, '#f6e2b4') }
    ;[['pidgey', -22, 3, 1], ['pidgey', 3, -5, 0], ['pidgey', 24, 5, 7]].forEach(([form, x, y, face], n) => {
      const pecks = a < 9 && a > .5 ? Math.max(0, Math.sin(a * 9 + n * 2)) * 3 : 0, hop = a < .6 ? Math.sin(a / .6 * Math.PI) * 9 : 0
      dove(E, form, u + x, v + y - hop + pecks, face, 'Idle')
    })
  },
  mb_arch(E, u, v) { if (E.dark > .1) for (const x of [8, 64]) E.art.glow(u + x, v - 37, 20, '#ffbe6a88') },
  mb_dock(E, u, v) {
    const a = ago(E, 'maple_robot'), both = E.row('maple_robot')?.two, span = both ? 2.4 : 1.2, q = a < span ? a / 1.2 * TAU : 0, x = u - 3, c = Math.cos(q), wipe = a < .5
    E.art.rect(x - 10, v - 27, 20, 23, INK); E.art.rect(x - 9, v - 26, 18, 21, '#f0ead8'); E.art.rect(x - 9, v - 9, 18, 4, '#d8a24e'); E.art.rect(x - 7, v - 5, 5, 3, INK); E.art.rect(x + 2, v - 5, 5, 3, INK)
    E.art.rect(x - 1, v - 32, 2, 5, INK); E.art.oval(x, v - 33, 2.2, 2.2, Math.sin(E.t * 2) > 0 ? '#8ff0c8' : '#4f9a86')
    if (c > 0) {
      const w = 13 * c; E.art.rect(x - w / 2 - 1, v - 23, w + 2, 11, INK); E.art.rect(x - w / 2, v - 22, w, 9, '#2f5a5c')
      const happy = a < 9, blink = E.t % 4.2 < .15
      for (const s of [-1, 1]) { const e = x + s * 3.4 * c; if (blink) E.art.rect(e - 1, v - 18, 2, 1, '#bfffe8'); else if (happy) { E.art.rect(e - 1, v - 20, 2, 1, '#bfffe8'); E.art.rect(e - 2, v - 19, 1, 1, '#bfffe8'); E.art.rect(e + 1, v - 19, 1, 1, '#bfffe8') } else E.art.rect(e - 1, v - 20, 2, 3, '#bfffe8') }
    }
    if (wipe) E.art.rect(x - 8 + a * 26, v - 21, 5, 7, '#e58fa8')
    E.art.line(x + 9, v - 12, u + 12, v - 16, INK, 1.4)
  },
  mb_stop(E, u, v) { if (E.dark > .1) E.art.glow(u, v - 41, 17, '#ff6a5a99') },
  mb_engine(E, u, v) { const a = E.rest.some(r => r && Math.abs(r[0] - u) < 60 && Math.abs(r[1] - v) < 70); if (a) for (let k = 0; k < 3; k++) { const q = (E.t * .35 + k / 3) % 1; E.art.rect(Math.round(u + 34 + Math.sin(q * 6 + k) * 5), Math.round(v - 70 - q * 22), 2, 2, ['#f0c84a', '#e58fa8', '#fff2cf'][k]) } },
  mb_beans(E, u, v) {
    const n = E.row('maple_beans')?.n || 0, a = ago(E, 'maple_beans')
    for (let k = 0; k < 5; k++) { const x = u - 9 + k * 10, h = 9 + n * 4 + k % 2 * 3, s = Math.sin(E.t * 1.2 + k) * .8; E.art.line(x, v - 3, x, v - 4 - h, '#c9a26a', 1.2); for (let j = 0; j < h; j += 4) E.art.oval(x + (j % 8 ? 2 : -2) + s * j / h, v - 5 - j, 2.8, 1.9, j % 8 ? '#6f9a4a' : '#88b45a'); if (n > 1) E.art.rect(x + 1, v - 2 - h / 2, 1, 4, '#b4d070') }
    if (a < 1.2) for (let k = 0; k < 12; k++) { const q = (a * 1.6 + k / 12) % 1; E.art.rect(Math.round(u + 36 - q * (12 + k * 3)), Math.round(v - 20 + q * q * 18), 1, 2, '#9fdcf0') }
  },
}

// The freight line, set into the paving: north from the loading bay, a bend onto the main line, a bend off it, and out
// through the cut in the wood. Rails like those of town.js, a little rustier.
const X = 54 * 24 + 12, Y = 8 * 24 + 12, CUT = 58 * 24 + 12, BEND = 34
const LINE = (() => {
  const out = []
  for (let y = 19 * 24; y > Y + BEND; y -= 4) out.push([X, y, -Math.PI / 2])
  for (let a = 0; a <= 90; a += 6) { const q = a * Math.PI / 180; out.push([X + BEND - Math.cos(q) * BEND, Y + BEND - Math.sin(q) * BEND, q - Math.PI / 2]) }
  for (let x = X + BEND; x < CUT - BEND; x += 4) out.push([x, Y, 0])
  for (let a = 0; a <= 90; a += 6) { const q = a * Math.PI / 180; out.push([CUT - BEND + Math.sin(q) * BEND, Y - BEND + Math.cos(q) * BEND, -q]) }
  for (let y = Y - BEND; y > -8; y -= 4) out.push([CUT, y, -Math.PI / 2])
  return out
})()
export function freight(art, c, seen) {
  let far = 9
  LINE.forEach(([x, y, a], n) => {
    const [i, j] = LINE[n - 1] || [x, y + 9]; far += Math.hypot(x - i, y - j)
    if (far < 8) return
    far = 0; if (!seen(x, y, 20)) return
    const u = Math.cos(a), v = Math.sin(a), street = y > 14 * 24
    if (street) return
    art.line(x - v * 11, y + u * 11 + 1, x + v * 11, y - u * 11 + 1, '#3d2b2a', 4.5); art.line(x - v * 11, y + u * 11, x + v * 11, y - u * 11, '#84583c', 3)
  })
  for (const side of [-7, 7]) for (const [w, color, dy] of [[4, '#3b3440', 1], [2.4, '#9c8a80', 0], [1, '#e8ddd0', -.6]]) {
    c.strokeStyle = color; c.lineWidth = w; c.beginPath()
    let on = false
    for (const [x, y, a] of LINE) { const u = x - Math.sin(a) * side, v = y + Math.cos(a) * side + dy; if (!seen(x, y, 40)) on = false; else if (on) c.lineTo(u, v); else { c.moveTo(u, v); on = true } }
    c.stroke()
  }
}

// What somebody put on the water: leaves in the fountain, and small boats on their way to the post in the lake.
const FOUNTAIN = [32 * 24 + 12, 21 * 24 + 12 - 3], POST = [13 * 24, 41 * 24 + 20]
export function scene(E) {
  const { art, c, objects, t } = E
  const n = Math.min(3, E.row('maple_wish') ? turn(E, 'maple_wish') + (ago(E, 'maple_wish') < 40 ? 1 : 0) : 0)
  if (n) objects.push([FOUNTAIN[1] + 12, () => { for (let k = 0; k < n; k++) { const a = t * .5 - k * .8, x = FOUNTAIN[0] + Math.cos(a) * 24, y = FOUNTAIN[1] - 1 + Math.sin(a) * 11; if (Math.sin(a) < -.75) continue; leaf(art, x, y, ['#d9532f', '#e88a35', '#c23a34'][k]) } }])
  objects.push([POST[1], () => { art.rect(POST[0] - 3, POST[1] - 17, 6, 18, INK); art.rect(POST[0] - 2, POST[1] - 16, 4, 16, '#a9764a'); art.rect(POST[0] - 2, POST[1] - 16, 4, 2, '#e8cfa0'); art.rect(POST[0] + 2, POST[1] - 15, 6, 4, '#c9483a') }])
  const a = ago(E, 'maple_boat'), two = E.row('maple_boat')?.two
  if (a < 16) for (let k = 0; k < (two ? 2 : 1); k++) {
    const q = Math.min(1, a / (11 + k * .6)), x = 19.4 * 24 + (POST[0] + 9 - 19.4 * 24) * q, y = 42 * 24 + 8 + k * 13 + (POST[1] - 42 * 24) * q * .6 + Math.sin(a * 2 + k) * 2
    objects.push([y, () => { c.globalAlpha = Math.min(1, 16 - a); art.oval(x, y + 2, 9, 2, '#d8f4f866'); leaf(art, x, y, k ? '#e88a35' : '#d9532f'); art.line(x, y - 1, x, y - 11, INK, 1); art.rect(x + 1, y - 11, 5, 6, '#fff2cf'); c.globalAlpha = 1 }])
  }
}
function leaf(art, x, y, color) { art.oval(x, y, 5, 2.6, INK); art.oval(x, y - .4, 4.2, 2, color); art.rect(x - 3, y - 1, 6, 1, '#ffe0a855') }

export { props, live }
export const lamps = { mb_arch: [[8, -37, 46, '#ffbe6a'], [64, -37, 46, '#ffbe6a']], mb_stop: [0, -41, 30, '#ff7a6a'] }
export const front = { mb_engine: ['mb_engine_side', 12] }
export const free = { mb_flap: [-11, -66, 29, 0], mb_dock: [-20, -38, 20, 0], mb_bell: [-6, -52, 18, 0] }
