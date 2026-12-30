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
  // A goods wagon seen from the side: wheels on the rail, wooden sides, the grey cover tied down over the load. One corner
  // has come loose and shows a crate with a leaf.
  mb_wagon: [122, 66, 60, 56, p => {
    for (const x of [-38, -24, 22, 36]) { p.ball(x, 1, 6, 6, INK); p.ball(x, 1, 4, 4, IRON); p.ball(x, 1, 1.5, 1.5, CREAM) }
    p.fill(-52, -8, 104, 5, INK, 3); p.fill(-52, -8, 104, 1, IRON, 4); for (const x of [-57, 52]) { p.fill(x, -9, 5, 4, IRON, 3); p.fill(x < 0 ? x - 1 : x + 4, -11, 2, 8, IRON, 4) }
    for (let y = 0; y < 3; y++) p.plank(-50, -26 + y * 6, 100, 6, '#9a5a3c', 3 - (y > 1)); for (const x of [-50, -26, -1, 24, 47]) p.fill(x, -27, 3, 19, '#6b4a3a', 2)
    for (let x = -47; x < 48; x++) {
      const top = -46 + Math.round(Math.abs(Math.sin((x + 47) / 95 * Math.PI * 3)) * -4 + (Math.abs(x) > 42 ? (Math.abs(x) - 42) * 1.4 : 0)), low = x > 26 ? -36 + (x - 26) * .1 : -23 + Math.round(Math.sin(x * .3))
      for (let y = top; y < low; y++) { const fold = Math.sin(x * .36 + y * .12) + Math.sin(x * .11) * .5; p.set(x, y, K(COVER)[y < top + 3 ? 5 : fold > .9 ? 4 : fold < -.9 ? 2 : 3]) }
    }
    p.fill(28, -36, 17, 11, WOOD, 3); p.fill(28, -36, 17, 1, WOOD, 5); p.fill(28, -31, 17, 1, WOOD, 1); p.ball(34, -31, 3, 2, '#57b79c'); p.ball(39, -32, 3, 2, '#7fd0a8')
    for (const x of [-34, -10, 14]) { p.line(x, -48, x - 2, -20, '#d8c39a', 4); p.fill(x - 4, -21, 4, 2, '#d8c39a', 3) }
    // A board with an arrow: it goes to the north, up the line.
    p.fill(-46, -20, 15, 11, CREAM, 4); for (const [x, y] of [[-39, -18], [-40, -17], [-39, -17], [-38, -17], [-41, -16], [-39, -16], [-37, -16], [-39, -15], [-39, -14], [-39, -13], [-39, -12]]) p.set(x, y, K(RED)[2])
    p.edge().shadow(0, 5, 56, 4)
  }],
  // A wooded hill with the stone mouth of a tunnel in its side.
  mb_tunnel: [92, 92, 58, 72, p => {
    for (let x = -56; x < 20; x++) { const h = 58 * Math.sqrt(Math.max(0, 1 - ((x + 22) / 42) ** 2)); for (let y = 12; y > 12 - h; y--) p.set(x, y, K('#8f9a5a')[y < 14 - h + 3 ? 5 : (x * 7 + y * 13) % 11 < 2 ? 2 : x > 6 ? 2 : 3]) }
    p.leaves([[-40, -44, 15], [-20, -50, 17], [0, -38, 13], [-48, -26, 12]], '#c8642f', 5); p.leaves([[-30, -30, 11], [6, -28, 9]], '#7f9a45', 8)
    for (let y = -30; y < 15; y++) { const w = y < -14 ? 15 * Math.sqrt(1 - ((y + 14) / 17) ** 2) : 15; for (let x = Math.round(12 - w); x <= 12 + w; x++) p.set(x, y, K('#a8a098')[(Math.floor(y / 5) * 3 + Math.floor((x + (Math.floor(y / 5) % 2) * 4) / 8)) % 3 + 2]) }
    for (let y = -24; y < 13; y++) { const w = y < -12 ? 10 * Math.sqrt(1 - ((y + 12) / 13) ** 2) : 10; for (let x = Math.round(14 - w); x <= 14 + w; x++) p.set(x, y, K('#241c2c')[x < 10 ? 1 : 2]) }
    p.fill(9, -34, 6, 7, '#c8c0b4', 4); p.edge()
  }],
  mb_signal: [24, 66, 10, 60, p => {
    p.post(-1, -46, 4, 47, IRON, .1); p.fill(-4, -2, 10, 3, IRON, 2); p.fill(-6, -58, 13, 24, INK, 2); p.fill(-6, -58, 13, 1, IRON, 4)
    p.ball(0, -52, 4, 4, '#7a2f2a'); p.ball(0, -41, 4, 4, '#2f6a4a'); for (const y of [-26, -18, -10]) p.fill(-4, y, 10, 1, IRON, 4); p.edge().shadow(0, 0, 9, 3)
  }],
  // The signal cabin: a brick foot with levers' rods, a room of glass above, a stove pipe and a flower box.
  mb_cabin: [92, 96, 46, 88, p => {
    for (let y = -34; y < 1; y++) for (let x = -30; x < 31; x++) p.set(x, y, K('#a8553f')[y % 5 === 0 || (x + (Math.floor(y / 5) & 1) * 5) % 10 === 0 ? 1 : (x * 3 + y * 7) % 9 < 2 ? 4 : 3])
    p.fill(-30, -2, 61, 3, '#a8a098', 3); p.fill(-22, -22, 14, 13, INK, 2); p.fill(-21, -21, 12, 11, '#f6cf7a', 3); p.fill(-15, -21, 1, 11, INK, 2); p.fill(-21, -16, 12, 1, INK, 2)
    p.fill(4, -26, 15, 26, '#33495e', 2); p.fill(5, -25, 13, 25, '#3f6a80', 3); p.fill(8, -21, 7, 7, '#f6cf7a', 4); p.fill(15, -12, 2, 2, GOLD, 4)
    p.fill(-36, -60, 73, 27, CREAM, 3); p.fill(-36, -37, 73, 4, WOOD, 2); for (let k = 0; k < 6; k++) { const x = -33 + k * 11.4; p.fill(x, -57, 10, 18, INK, 2); p.fill(x + 1, -56, 8, 16, k % 5 ? '#f6cf7a' : '#a8d0d8', 3); p.line(x + 2, -46, x + 7, -54, '#ffffff', 4) }
    // The man on duty and his levers.
    p.ball(-4, -48, 4, 4, '#4a3432'); p.fill(-8, -45, 9, 5, '#33495e', 1); for (const x of [10, 14, 18, 24]) { p.line(x, -40, x + 1, -49, x === 14 ? RED : IRON, 3); p.set(x + 1, -50, K(CREAM)[5]) }
    p.poly([[-44, -60], [-32, -80], [32, -80], [44, -60]], '#4f6a86', (x, y) => y % 5 === 0 ? 1 : (x + (Math.floor(y / 5) & 1) * 4) % 8 === 0 ? 2 : y < -74 ? 4 : 3); p.fill(-44, -60, 89, 3, '#33495e', 2); p.fill(-32, -81, 65, 2, '#7f9ab4', 4)
    p.fill(20, -87, 6, 12, IRON, 2); p.fill(18, -88, 10, 2, IRON, 4); for (let k = 0; k < 7; k++) { p.ball(-31 + k * 4, -33, 2.4, 2, LEAF); p.set(-31 + k * 4, -35, K(k % 2 ? RED : '#f0c84a')[4]) }
    p.edge().shadow(0, 0, 38, 5)
  }],
  mb_ties: [62, 34, 38, 28, p => {
    for (let row = 0; row < 4; row++) for (let k = 0; k < 6 - row; k++) { const x = -35 + row * 5 + k * 9, y = -6 - row * 6; p.fill(x, y, 8, 6, '#84583c', 3 - row % 2); p.fill(x, y, 8, 1, '#84583c', 5); p.fill(x + 3, y + 2, 2, 2, '#84583c', 1) }
    p.edge().shadow(-6, 0, 32, 4)
  }],
  // A hand trolley beside the track, with a lunch on its deck.
  mb_trolley: [68, 44, 22, 36, p => {
    for (const x of [-6, 30]) { p.ball(x, -5, 6, 6, INK); p.ball(x, -5, 3.6, 3.6, IRON); p.set(x, -5, K(CREAM)[4]) }
    p.plank(-16, -14, 57, 5, '#c89a55'); p.post(10, -29, 4, 16, IRON, .1); p.line(-6, -31, 29, -25, RED, 3, 2); p.fill(-9, -33, 5, 3, WOOD, 4); p.fill(27, -26, 5, 3, WOOD, 4)
    p.fill(31, -20, 8, 6, '#6fa8c8', 3); p.fill(31, -20, 8, 1, '#6fa8c8', 5); p.edge().shadow(12, 0, 30, 4)
  }],
  // Cosmos beside the railway, low enough to walk through.
  mb_cosmos: [76, 34, 38, 26, (p, n) => {
    for (let k = 0; k < 30; k++) {
      const x = -34 + (k * 37 + n * 11) % 69, y = 5 - (k * 13 + n * 5) % 15, h = 7 + (k * 7 + n) % 6, c = ['#f2a8c4', '#fff4f0', '#e0709a', '#f0c84a'][(k + n) % 4]
      p.line(x, y, x + (k % 3 - 1), y - h, LEAF, k % 2 + 2); p.set(x + 1, y - 3, K(LEAF)[4]); p.set(x - 1, y - 5, K(LEAF)[3]); p.ball(x + (k % 3 - 1), y - h, 2.4, 2, c); p.set(x + (k % 3 - 1), y - h, K(GOLD)[4])
    }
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
    if (a < 12) for (let k = 0; k < 12; k++) { const q = Math.min(1, a * 1.8 + k % 3 * .1), left = 12 - a; if (k < left * 1.3) E.art.rect(Math.round(u + ((k * 29) % 58 - 29) * q), Math.round(v - 8 + (k * 7) % 11 - Math.sin(q * Math.PI) * 14), 2, 1, '#f6e2b4') }
    ;[['pidgey', -28, -12, 1], ['pidgey', -9, -4, 0], ['pidgey', 11, -13, 7]].forEach(([form, x, y, face], n) => {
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
  mb_signal(E, u, v) { const red = u < 400; E.art.oval(u, v - (red ? 52 : 41), 3, 3, red ? '#ff6a5a' : '#8ff0a8'); if (E.dark > .1) E.art.glow(u, v - (red ? 52 : 41), 13, red ? '#ff6a5a88' : '#8ff0a888') },
  mb_cabin(E, u, v) {
    for (let k = 0; k < 3; k++) { const q = (E.t * .22 + k / 3) % 1; E.art.oval(u + 23 + q * 9, v - 90 - q * 16, 2 + q * 3, 1.6 + q * 2.4, `rgba(240,240,240,${.5 * (1 - q)})`) }
    if (E.dark > .1) { E.art.glow(u, v - 48, 44, '#ffd98a77'); E.art.glow(u - 15, v - 15, 18, '#ffd98a66') }
  },
  mb_stop(E, u, v) { if (E.dark > .1) E.art.glow(u, v - 41, 17, '#ff6a5a99') },
  mb_engine(E, u, v) { const a = E.rest.some(r => r && Math.abs(r[0] - u) < 60 && Math.abs(r[1] - v) < 70); if (a) for (let k = 0; k < 3; k++) { const q = (E.t * .35 + k / 3) % 1; E.art.rect(Math.round(u + 34 + Math.sin(q * 6 + k) * 5), Math.round(v - 70 - q * 22), 2, 2, ['#f0c84a', '#e58fa8', '#fff2cf'][k]) } },
  mb_beans(E, u, v) {
    const n = E.row('maple_beans')?.n || 0, a = ago(E, 'maple_beans')
    for (let k = 0; k < 5; k++) { const x = u - 9 + k * 10, h = 9 + n * 4 + k % 2 * 3, s = Math.sin(E.t * 1.2 + k) * .8; E.art.line(x, v - 3, x, v - 4 - h, '#c9a26a', 1.2); for (let j = 0; j < h; j += 4) E.art.oval(x + (j % 8 ? 2 : -2) + s * j / h, v - 5 - j, 2.8, 1.9, j % 8 ? '#6f9a4a' : '#88b45a'); if (n > 1) E.art.rect(x + 1, v - 2 - h / 2, 1, 4, '#b4d070') }
    if (a < 1.2) for (let k = 0; k < 12; k++) { const q = (a * 1.6 + k / 12) % 1; E.art.rect(Math.round(u + 36 - q * (12 + k * 3)), Math.round(v - 20 + q * q * 18), 1, 2, '#9fdcf0') }
  },
}

// The freight line: off the main line by a set of points, past the siding, a bend, and out through the cut in the wood.
// Rails like those of town.js, a little rustier.
const MAIN = 8 * 24 + 12, Y = 7 * 24 + 9, FROM = 45 * 24, OFF = 49 * 24, CUT = 58 * 24 + 12, BEND = 40
const LINE = (() => {
  const out = []
  for (let x = FROM; x < OFF; x += 4) { const q = (x - FROM) / (OFF - FROM), s = q * q * (3 - 2 * q); out.push([x, MAIN + (Y - MAIN) * s, Math.atan2((Y - MAIN) * 6 * q * (1 - q), OFF - FROM)]) }
  for (let x = OFF; x < CUT - BEND; x += 4) out.push([x, Y, 0])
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
    const u = Math.cos(a), v = Math.sin(a)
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
    const q = Math.min(1, a / (11 + k * .6)), x = 19.4 * 24 + (POST[0] + 9 - 19.4 * 24) * q, y = 40 * 24 + 8 + k * 13 + (POST[1] - 40 * 24) * q * .6 + Math.sin(a * 2 + k) * 2
    objects.push([y, () => { c.globalAlpha = Math.min(1, 16 - a); art.oval(x, y + 2, 9, 2, '#d8f4f866'); leaf(art, x, y, k ? '#e88a35' : '#d9532f'); art.line(x, y - 1, x, y - 11, INK, 1); art.rect(x + 1, y - 11, 5, 6, '#fff2cf'); c.globalAlpha = 1 }])
  }
}
function leaf(art, x, y, color) { art.oval(x, y, 5, 2.6, INK); art.oval(x, y - .4, 4.2, 2, color); art.rect(x - 3, y - 1, 6, 1, '#ffe0a855') }

export { props, live }
export const lamps = { mb_arch: [[8, -37, 46, '#ffbe6a'], [64, -37, 46, '#ffbe6a']], mb_stop: [0, -41, 30, '#ff7a6a'], mb_cabin: [0, -46, 56, '#ffd98a'] }
export const front = { mb_engine: ['mb_engine_side', 12] }
export const free = { mb_flap: [-11, -66, 29, 0], mb_dock: [-20, -38, 20, 0], mb_bell: [-6, -52, 18, 0] }
