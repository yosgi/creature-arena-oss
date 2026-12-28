// Things that stand in Shipwreck Bay, nearly all of them made from the great wreck. Where they stand is in
// server/world/maps/shipwreck_bay.py. Origin: the ground in the middle of the first cell.
import { K, WOOD, DARK, CREAM, IRON, RED, clamp, hash3, rock } from './pix.js'

import { DECK, FOREMAST, HELM, MASTS, MIZZEN, PLANK, RAIL } from './shipwreck_bay_wreck.js'

const TAR = '#5b5150', TEAL = '#5c8c8b', RUST = '#a8644f', SAIL = '#dccdaa', NEW = '#d9b47c', ROPE = '#c3a875', PALE = '#a99679', SALT = '#eef0ea', OLD = '#8f7257', INK = '#2b2126', GRASS = '#94a05a'
const rope = (p, x0, y0, x1, y1, sag = 0, v = 3) => { const n = Math.ceil(Math.hypot(x1 - x0, y1 - y0)) + 1; for (let i = 0; i <= n; i++) { const k = i / n; p.set(x0 + (x1 - x0) * k, y0 + (y1 - y0) * k + Math.sin(k * Math.PI) * sag, K(ROPE)[(i >> 1) % 3 ? v : v - 1]) } }
// A heap with a grainy, lit left side.
function heap(p, cx, foot, r, h, hex) {
  for (let y = 0; y <= h; y++) { const w = r * (1 - (y / h) ** 1.5); for (let x = -w; x <= w; x++) p.set(cx + x, foot - y, K(hex)[clamp(Math.round(3.6 - x / r * 1.7 + (hash3(cx + x + 300, y, 3) - .5)), 1, 5)]) }
}
function hull(p, cx, foot, r, h, hex) {   // a rowing boat, keel up
  for (let x = -r; x <= r; x++) { const k = x / r, top = foot - h * (1 - Math.abs(k) ** 2.7); for (let y = Math.round(top); y <= foot; y++) { const u = (y - top) / Math.max(1, foot - top), n = Math.floor(u * 4.99), f = u * 4.99 - n; p.set(cx + x, y, K(n === 3 ? TEAL : hex)[clamp(Math.round(4.3 - u * 2 + (f < .22 ? .9 : f > .8 ? -1.4 : 0)), 0, 5)]) } }
  for (let x = -r + 5; x <= r - 5; x++) p.set(cx + x, Math.round(foot - h * (1 - Math.abs(x / r) ** 2.7)) - 1, K(WOOD)[4])
}
const NAMES = [TEAL, RUST, '#7d8f55', '#5f7f9a', '#b58a3f', PALE]
// Torn places in the great sail, from its first spar on.
export const SAIL_HOLES = [[24, -58], [94, -34], [58, -30], [101, -60], [20, -33], [78, -62], [40, -45], [76, -44]]
export const BOTTLES = [[-2, -22, '#5f9a86'], [12, -22, '#7fa6b8'], [26, -22, '#b58a4a'], [41, -22, '#6f8f5a'], [5, -5, '#8aa8a0'], [20, -5, '#5f7f9a'], [36, -5, '#9a6a4a'], [48, -5, '#6fa79a']]
export const PROPS = {
  // ---- Salt works ----
  // The wheel with four little sails that lifts sea water into the first pan; its arms turn in `live`.
  sb_pump: [84, 104, 42, 96, p => {
    p.line(-15, 0, -4, -56, WOOD, 3, 4); p.line(15, 0, 4, -56, WOOD, 2, 4); p.plank(-13, -20, 27, 4, WOOD, 4); p.plank(-9, -40, 19, 3, WOOD, 4)
    p.fill(-5, -62, 11, 9, DARK, 3); p.ball(0, -58, 4, 4, IRON); p.post(-2, -52, 4, 50, OLD)
    p.plank(12, -11, 28, 3, PALE, 4); p.plank(12, -8, 28, 5, PALE, 2); p.fill(14, -10, 24, 2, '#6fa7a6', 4)
    p.edge().shadow(4, 1, 24, 5)
  }],
  sb_salt: [62, 40, 31, 33, (p, v) => { heap(p, v ? 2 : -7, 1, 17, 20 + v * 4, SALT); if (!v) heap(p, 14, 2, 11, 12, SALT); p.line(20, 1, 9, -24, WOOD, 4, 2); p.fill(5, -27, 9, 4, WOOD, 3); p.edge(.62).shadow(1, 2, 25, 4) }],
  // An open shed with sacks, roofed with a hatch cover.
  sb_shed: [106, 88, 30, 80, p => {
    for (const x of [-22, 60]) p.post(x, -50, 5, 51, OLD)
    p.fill(-17, -44, 77, 40, INK, 2); for (let x = -17; x < 60; x += 9) p.fill(x, -44, 1, 40, DARK, 1)
    for (const [x, y] of [[-6, 0], [14, 0], [34, 0], [4, -12], [24, -12], [48, 0]]) { p.ball(x, y - 7, 11, 8, '#cbb48a', { noise: .3 }); p.fill(x - 2, y - 17, 5, 4, '#cbb48a', 2); p.fill(x - 3, y - 14, 7, 1, RUST, 3) }
    p.poly([[-29, -44], [-18, -68], [57, -68], [69, -44]], PALE, (x, y) => (y + 90) % 8 === 0 ? 1 : (y + 90) % 8 === 1 ? 5 : (x + 90) % 23 === 0 ? 1 : 3); p.plank(-20, -70, 79, 3, WOOD, 4)
    p.edge().shadow(19, 1, 46, 6)
  }],
  // ---- Lookout ----
  // Boards with the names of everybody's boats; no letters, each has its own mark.
  // Two arms without a word: ship and houses to the right, fish and boat to the left.
  sb_way: [94, 78, 47, 70, p => {
    p.post(-3, -62, 6, 63, OLD); p.ball(0, -63, 4, 3, OLD)
    const arm = (x, y, s) => { for (let j = 0; j < 15; j++) for (let i = 0; i < 34 + (7 - Math.abs(j - 7)); i++) p.set(x + s * i, y + j, K(NEW)[j === 0 ? 5 : j === 14 ? 1 : hash3(i >> 3, j, 7) < .2 ? 2 : j === 7 && i < 30 ? 2 : 3]) }
    arm(-2, -59, 1); arm(2, -40, -1)
    const ink = '#3d5a73'
    p.poly([[6, -51], [12, -57], [18, -51]], ink, 1); p.fill(8, -51, 8, 5, ink, 1); p.fill(11, -49, 2, 3, CREAM, 5)
    p.poly([[21, -49], [35, -49], [32, -46], [24, -46]], ink, 1); p.fill(28, -57, 1, 9, ink, 1); p.poly([[29, -56], [34, -51], [29, -51]], ink, 1)
    p.ball(-17, -33, 7, 4, ink, { flat: 1, lo: 1 }); p.poly([[-11, -33], [-5, -37], [-5, -29]], ink, 1); p.set(-21, -34, K(CREAM)[5])
    p.edge().shadow(0, 1, 9, 3)
  }],
  sb_names: [130, 74, 30, 66, p => {
    for (const x of [-22, 33, 88]) p.post(x, -56, 5, 57, OLD)
    for (let r = 0; r < 4; r++) for (let q = 0; q < 3; q++) {
      const x = -26 + q * 40 + Math.round(hash3(q, r, 2) * 5), y = -54 + r * 12, hex = NAMES[(q * 2 + r) % 6], w = 33 + Math.round(hash3(r, q, 3) * 5)
      p.plank(x, y, w, 9, hex, 3); p.fill(x + 2, y + 4, 1, 1, INK, 0); p.fill(x + w - 3, y + 4, 1, 1, INK, 0)
      const m = (q + r * 3) % 4, u = x + 9
      if (m === 0) for (let k = 0; k < 3; k++) p.line(u + k * 6, y + 6, u + 3 + k * 6, y + 3, CREAM, 4)
      else if (m === 1) { p.ball(u + 4, y + 4, 3, 2.5, CREAM, { flat: 1, lo: 4 }); p.fill(u + 11, y + 4, 9, 1, CREAM, 4) }
      else if (m === 2) { p.poly([[u + 2, y + 6], [u + 8, y + 1], [u + 8, y + 6]], CREAM, 4); p.fill(u, y + 6, 14, 1, CREAM, 4) }
      else for (let k = 0; k < 5; k++) p.fill(u + k * 4, y + 3 + (k % 2) * 2, 2, 2, CREAM, 4)
    }
    p.plank(-28, -60, 122, 4, WOOD, 4); p.edge().shadow(33, 1, 58, 5)
  }],
  // The iron basket for the signal fire.
  sb_basket: [38, 72, 19, 65, p => { p.line(-9, 1, 0, -40, IRON, 3, 2); p.line(9, 1, 0, -40, IRON, 1, 2); p.line(0, 2, 0, -40, IRON, 2, 2); for (let k = 0; k < 5; k++) p.line(-9 + k * 4.5, -40, -12 + k * 6, -54, IRON, 3); p.plank(-13, -55, 27, 2, IRON, 4); p.plank(-10, -42, 21, 3, IRON, 2); for (let k = 0; k < 4; k++) p.line(-8, -46 - k * 2, 9, -49 + (k % 2) * 3 - k, WOOD, 2 + (k % 3), 2); p.edge().shadow(1, 1, 11, 3) }],
  sb_deck: DECK, sb_masts: MASTS, sb_foremast: FOREMAST, sb_helm: HELM, sb_mizzen: MIZZEN, sb_gangplank: PLANK, sb_farrail: RAIL,
  // ---- Dunes ----
  // Bottles the sea has brought, each with a slip of paper, on a shelf that faces the wind.
  sb_bottles: [88, 62, 18, 54, p => {
    for (const x of [-10, 54]) p.post(x, -44, 5, 45, OLD)
    for (const y of [-22, -5]) p.plank(-11, y, 71, 3, WOOD, 4)
    BOTTLES.forEach(([x, y, hex]) => { p.fill(x - 3, y - 11, 7, 11, hex, 3); p.fill(x - 3, y - 11, 2, 11, hex, 5); p.fill(x - 1, y - 15, 3, 4, hex, 2); p.fill(x - 1, y - 16, 3, 2, '#b58a5f', 4); p.fill(x, y - 8, 2, 6, CREAM, 4) })
    p.poly([[-15, -43], [-9, -51], [58, -51], [64, -43]], PALE, (x, y) => y < -49 ? 5 : (x + 90) % 13 === 0 ? 1 : 3); p.edge().shadow(24, 1, 38, 4)
  }],
  // Where sails dry and are mended: two spars and a yard. The cloth itself moves (shipwreck_bay_life.js).
  sb_sail: [150, 100, 14, 90, p => {
    for (const x of [-6, 121]) { p.post(x, -82, 6, 83, OLD); p.ball(x + 3, -83, 4, 3, OLD); p.line(x + (x < 0 ? -6 : 11), 1, x + 3, -24, OLD, 2, 3) }
    p.plank(-12, -78, 144, 5, WOOD, 4); for (let k = 0; k < 9; k++) p.fill(2 + k * 14, -79, 3, 8, ROPE, k % 2 ? 4 : 3)
    p.edge().shadow(61, 2, 66, 5)
  }],
  // Way to the sail yard: a patch with a needle in it, and an arrow; 0 points east, 1 north.
  sb_sew: [52, 58, 26, 50, (p, v) => {
    p.post(-3, -30, 5, 31, OLD); p.plank(-20, -45, 40, 21, NEW, 3); p.fill(-20, -45, 40, 1, NEW, 5); p.fill(-20, -25, 40, 1, NEW, 1)
    p.fill(-15, -41, 14, 13, INK, 1); p.fill(-14, -40, 12, 11, TEAL, 3); for (let k = 0; k < 4; k++) { p.fill(-13 + k * 3, -42, 1, 3, CREAM, 5); p.fill(-13 + k * 3, -30, 1, 3, CREAM, 5) }
    p.line(-11, -31, -1, -41, CREAM, 5, 2); p.line(-1, -41, 2, -38, RUST, 3)
    if (v) { p.poly([[11, -42], [17, -35], [5, -35]], INK, 1); p.fill(9, -35, 4, 7, INK, 1) } else { p.poly([[18, -34], [11, -40], [11, -28]], INK, 1); p.fill(4, -36, 7, 4, INK, 1) }
    p.edge().shadow(0, 1, 8, 3)
  }],
  // Rags for the sail, rolled up in a basket, and the big needle in its ball of thread.
  sb_scraps: [58, 46, 22, 38, p => {
    [[-9, TEAL], [-2, RUST], [5, '#7d8f55'], [11, '#d3a548']].forEach(([x, hex], k) => { p.post(x, -24 + k % 2 * 3, 6, 14, hex, 0); p.ball(x + 3, -24 + k % 2 * 3, 3, 1.8, hex, { flat: 1, lo: 4 }) })
    for (let y = -14; y <= 0; y++) for (let x = -13 - (y >> 2) * -1; x <= 19 + (y >> 2) * -1 - 1; x++) p.set(x, y, K('#b08a55')[y === -14 ? 5 : ((x >> 1) + (y >> 1)) % 2 ? 3 : 2])
    p.ball(24, -4, 5.5, 5, RED); p.line(20, -6, 28, -2, CREAM, 4); p.line(22, -8, 29, -20, CREAM, 5, 2); p.edge().shadow(5, 1, 21, 4)
  }],
  // Three breaths of wind in it: old canvas in long seams, slack at the foot. SAIL_HOLES are the torn places.
  sb_sailcloth: [124, 70, 0, 74, (p, v) => {
    for (let x = 4; x < 119; x++) {
      const u = (x - 4) / 114, top = -73 + Math.abs(Math.sin(u * Math.PI * 8)) * 3, low = -17 - Math.sin(u * Math.PI) * 7 + Math.sin(u * 11 + v * 1.7) * 1.8
      for (let y = Math.round(top); y < low; y++) {
        const k = (y - top) / (low - top), fold = Math.sin(u * 15 + k * 2.2 + v * .8) * k, seam = (x + Math.round(k * 2)) % 19 === 0
        p.set(x, y, K(SAIL)[clamp(Math.round(3.6 + fold * 1.1 - (k > .93 ? 1 : 0) - (seam ? 1.4 : 0) + (k < .08 ? 1 : 0) - (hash3(x >> 2, y >> 1, 77) < .05 ? .8 : 0)), 1, 5)])
      }
    }
    p.edge()
  }],
  // Ribs of a much older ship, half under the sand, with a swing between two of them.
  sb_ribs: [196, 104, 18, 94, p => {
    const old = '#a8a18f'
    for (let n = 0; n < 6; n++) for (const s of [0, 1]) {
      const x = n * 31, tall = [46, 66, 82, 82, 64, 40][n]
      for (let k = 0; k <= tall; k++) { const u = k / tall, bx = x + (s ? 9 : 0) + Math.sin(u * 1.7) * (s ? 9 : -7), w = 5 - u * 2; for (let i = 0; i < w; i++) p.set(bx + i, 1 - k - s * 5, K(s ? '#8a8474' : old)[clamp((i < 1 ? 5 : i < 3 ? 3 : 1) - (hash3(n, k >> 2, 4) < .2 ? 1 : 0), 0, 5)]) }
    }
    p.plank(48, -76, 68, 5, WOOD, 4); for (const x of [62, 100]) p.fill(x - 1, -78, 4, 9, ROPE, 3)
    p.plank(-9, -2, 176, 5, old, 2); p.edge().shadow(78, 3, 88, 6)
  }],
  // Rope walk: a wheel with a crank, trestles with the long strands between them, a sledge at the end.
  sb_wheel: [58, 68, 27, 60, p => {
    p.line(-15, 1, -2, -34, WOOD, 3, 4); p.line(15, 1, 2, -34, WOOD, 2, 4); p.plank(-13, -12, 27, 4, WOOD, 4)
    for (let a = 0; a < 120; a++) { const u = a / 120 * Math.PI * 2; for (let r = 17; r < 21; r++) p.set(Math.cos(u) * r, -34 + Math.sin(u) * r, K(WOOD)[r === 20 ? 4 : r === 17 ? 1 : 3]) }
    for (let a = 0; a < 3; a++) { const u = a * Math.PI / 3 + .3; p.line(-Math.cos(u) * 17, -34 - Math.sin(u) * 17, Math.cos(u) * 17, -34 + Math.sin(u) * 17, WOOD, 3, 2) }
    p.ball(0, -34, 4, 4, IRON); p.edge().shadow(1, 1, 18, 4)
  }],
  sb_strand: [30, 40, 15, 33, (p, v) => { if (v) { p.line(-6, 1, 0, -24, WOOD, 3, 3); p.line(6, 1, 0, -24, WOOD, 2, 3); p.plank(-8, -27, 17, 3, WOOD, 4) } for (let k = 0; k < 3; k++) for (let x = -13; x < 13; x++) p.set(x, -30 + k * 3 + (v ? 0 : 1), K(ROPE)[(x + 40 + k) % 4 < 2 ? 4 : 2]); p.edge(); if (v) p.shadow(1, 1, 9, 3) }],
  sb_coil: [38, 30, 19, 23, (p, v) => { for (let k = 0; k < 4; k++) { p.ball(0, -3 - k * 3.4, 12 - k * .8, 5, v ? '#b7a68c' : ROPE, { flat: .5 }); for (let x = -10; x < 11; x += 3) p.set(x, -1 - k * 3.4, K(DARK)[3]) } p.ball(0, -14, 5, 2, INK, { flat: 1, lo: 1 }); p.edge().shadow(1, 1, 13, 4) }],
  // ---- West beach ----
  // A boat on its side props: dry sand below, room for two.
  sb_shelter: [98, 60, 34, 52, p => { p.fill(-20, -20, 72, 21, INK, 1); p.poly([[-20, 1], [-8, -6], [40, -6], [52, 1]], '#cdb98f', 2); hull(p, 16, -17, 45, 28, TAR); for (const x of [-24, 52]) { p.post(x, -20, 4, 21, WOOD) } p.edge().shadow(16, 1, 44, 5) }],
  sb_boat: [84, 40, 30, 32, (p, v) => { hull(p, 11, 1, 35, 23, v ? OLD : '#6d7f86'); if (!v) p.fill(1, -15, 13, 7, NEW, 4); p.edge().shadow(11, 2, 37, 4) }],
  // Nets on poles, and split fish in rows.
  sb_nets: [84, 60, 16, 52, (p, v) => {
    for (const x of [-9, 23, 55]) p.post(x, -44, 4, 45, WOOD)
    for (let x = -7; x < 57; x++) { const k = ((x + 7) % 32) / 32, top = -41 + Math.sin(k * Math.PI) * 6; for (let y = 0; y < 26 + Math.sin(x / 7) * 4; y++) if ((x + y + 100) % 6 === 0 || (x - y + 200) % 6 === 0) p.set(x, top + y, K(v ? RUST : TEAL)[3]) }
    for (const x of [2, 13, 34, 46]) p.ball(x, -36, 2.5, 2.5, x % 2 ? RED : CREAM); p.edge().shadow(24, 1, 38, 4)
  }],
  sb_fish: [84, 56, 16, 48, p => { for (const x of [-9, 55]) { p.post(x, -40, 4, 41, WOOD) } for (const y of [-39, -21]) { p.plank(-11, y, 72, 2, WOOD, 4); for (let k = 0; k < 7; k++) { const x = -4 + k * 9; p.fill(x, y + 2, 5, 9, '#c9b9a2', 3); p.fill(x, y + 2, 2, 9, '#c9b9a2', 5); p.poly([[x, y + 11], [x + 4, y + 11], [x + 6, y + 15], [x - 2, y + 15]], '#a99a88', 3) } } p.edge().shadow(24, 1, 38, 4) }],
  // Only the poles and the line; the washing itself hangs there by day (shipwreck_bay_life.js).
  sb_wash: [84, 62, 16, 54, p => { for (const x of [-9, 55]) p.post(x, -48, 4, 49, WOOD); rope(p, -6, -45, 56, -45, 5); p.edge().shadow(24, 1, 38, 4) }],
  // ---- Village ----
  sb_post: [32, 74, 12, 66, p => { p.post(-3, -54, 5, 55, OLD); p.line(-1, -52, 12, -54, IRON, 3, 2); p.fill(8, -51, 9, 11, IRON, 2); p.fill(10, -49, 5, 7, '#ffd98a', 4); p.plank(6, -53, 13, 2, IRON, 4); p.edge().shadow(0, 1, 8, 3) }],
  sb_tub: [32, 40, 16, 33, (p, v) => { p.post(-10, -13, 20, 14, [WOOD, TEAL, OLD][v % 3]); p.fill(-10, -10, 20, 2, IRON, 2); p.ball(0, -13, 10, 3, '#6b5140', { flat: .6 }); for (let k = 0; k < 9; k++) p.ball((k % 5 - 2) * 4, -16 - (k % 3) * 4, 3, 3, k % 3 ? '#6f9a4f' : ['#e9b84a', '#e8857a', '#9db7dc'][v % 3]); p.edge().shadow(1, 1, 12, 3) }],
  sb_crates: [60, 48, 16, 40, (p, v) => { for (const [x, y, w] of v ? [[-10, 0, 19], [11, 0, 20], [2, -17, 18]] : [[-10, 0, 20], [12, 0, 18]]) { p.plank(x, y - 16, w, 16, WOOD, 3); p.fill(x, y - 11, w, 1, DARK, 1); p.fill(x, y - 5, w, 1, DARK, 1); p.fill(x, y - 16, 2, 16, WOOD, 4); p.fill(x + w - 2, y - 16, 2, 16, WOOD, 1) } p.edge().shadow(11, 1, 23, 4) }],
  sb_anchor: [48, 58, 22, 50, p => { p.line(0, -42, 0, -4, IRON, 3, 5); p.plank(-12, -35, 25, 4, WOOD, 3); for (let a = 0; a <= 40; a++) { const u = Math.PI * a / 40; p.ball(Math.cos(u) * 18, -13 + Math.sin(u) * 12, 2.4, 2.4, IRON) } p.poly([[-23, -10], [-13, -11], [-18, -20]], IRON, 3); p.poly([[23, -10], [13, -11], [18, -20]], IRON, 2); p.ball(0, -45, 4, 4, IRON); p.edge().shadow(1, 2, 20, 4) }],
  sb_rock: [52, 40, 26, 32, (p, v) => { rock(p, 0, -5, 18 - v * 4, 14 - v * 2, '#8b8784', v + 3); if (v !== 1) rock(p, 13, -2, 8, 6, '#8b8784', v + 6); p.edge().shadow(2, 2, 21, 4) }],
  sb_drift: [68, 26, 20, 19, (p, v) => { p.line(-16, -2, 42, -7 + v * 4, '#b8a88e', 3, 5); p.line(-16, -4, 42, -9 + v * 4, '#b8a88e', 5, 1); p.line(14, -6, 22, -14, '#b8a88e', 3, 2); p.edge().shadow(13, 1, 31, 3) }],
  sb_tuft: [34, 34, 17, 27, (p, v) => { for (let k = 0; k < 13; k++) { const x = -9 + k * 1.5, lean = 3 + (k % 5) - v, h = 11 + hash3(k, v, 5) * 11; for (let j = 0; j < h; j++) p.set(x + lean * (j / h) ** 2 * 1.6, 1 - j, K(GRASS)[clamp(1 + Math.round(j / h * 3) + (k % 3 === 0 ? 1 : 0), 1, 5)]) } p.edge(.5).shadow(1, 1, 11, 3) }],
  // ---- After the fire: which of these stand is decided by the server (trip.bay.things) ----
  sb_timber: [76, 36, 16, 28, p => { for (let r = 0; r < 4; r++) p.plank(-11 + (r % 2) * 3, -5 - r * 5, 62 - r * 4, 5, r % 3 ? NEW : PALE, 3); p.edge().shadow(20, 1, 34, 4) }],
  sb_horse: [66, 44, 20, 36, p => { for (const x of [-8, 24]) { p.line(x - 5, 1, x + 2, -18, WOOD, 3, 2); p.line(x + 8, 1, x + 1, -18, WOOD, 2, 2) } p.plank(-16, -22, 54, 5, NEW, 4); p.line(8, -23, 22, -34, IRON, 4, 2); p.fill(21, -37, 6, 6, RUST, 3); for (let k = 0; k < 14; k++) p.set(-4 + hash3(k, 1, 6) * 28, 1 + hash3(k, 2, 6) * 3, K(NEW)[4]); p.edge().shadow(9, 1, 24, 4) }],
  // A bank of smoke from the burning village, blown up as it drifts (pall in shipwreck_bay_life.js).
  sb_puff: [80, 64, 40, 32, (p, n) => {
    const blobs = [[[0, 0, 24], [-16, 6, 17], [16, 5, 18], [4, -12, 16]], [[-5, -2, 22], [15, 6, 19], [-19, 9, 14], [11, -11, 14]], [[5, 0, 22], [-15, -4, 19], [-4, 11, 17], [20, 9, 14]]][n]
    for (let y = -32; y < 32; y++) for (let x = -40; x < 40; x++) {
      let thick = 0, lit = 0
      for (const [a, b, r] of blobs) { const d = Math.max(0, 1 - ((x - a) / r) ** 2 - ((y - b) / r / .84) ** 2); thick += d; lit += d * ((b - y) / r) }
      if (thick > .03) p.set(x, y, K('#6a6062')[clamp(Math.round(2.6 + lit * 1.5 + (hash3(x >> 1, y >> 1, n) - .5) * .5), 1, 4)], Math.min(235, thick * 260))
    }
  }],
  // The long table for the evening soup: a hatch cover on barrels.
  sb_table: [98, 52, 16, 44, p => { for (const x of [-2, 46]) { p.post(x, -15, 12, 16, WOOD); p.fill(x, -11, 12, 2, IRON, 2) } p.plank(-12, -24, 80, 5, NEW, 4); p.plank(-12, -19, 80, 4, WOOD, 2); p.ball(27, -29, 9, 7, IRON); p.ball(27, -34, 8, 2.4, '#e6b765', { flat: 1, lo: 3 }); for (const x of [-4, 7, 45, 57]) { p.ball(x, -27, 4, 2.6, CREAM); p.fill(x - 3, -29, 7, 1, '#e6b765', 4) } p.edge().shadow(27, 1, 42, 5) }],
}
