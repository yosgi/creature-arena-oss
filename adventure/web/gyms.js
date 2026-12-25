// Gyms with their own rooms: facade, interior, puzzle animation, the leader's entrance and
// reactions, plus the action candidates and sounds for the field interface. Rules are in gyms.py,
// floor plans in gym_plans.py (which explains the cell letters); a room's rows carry the plan.
// Drawing only: puzzle state comes from scene.gym and is merely eased here. Static parts are baked
// once (facade, interior); each frame draws only moving parts inside the camera. To add a gym, add
// an entry to EXTERIORS and to ROOMS ({ paint, live, leader }); world.js needs no change. The insides of
// the Tide and the Wind gym are rooms of rooms/ (tide_gym.js, ranch_gym.js) with their own light; what
// moves in them is in rooms/gym_tide.js and gym_wind.js. New gyms should be made like those.
import { tr } from './i18n.js'
import { above, person, partner, keepFree, mine } from './world/labels.js'
import { watcher } from './world/watcher.js'
import { rowsOf } from './world/bond.js'
import { T, INK, CREAM, mid, clamp, smooth, seen, face, each, toward, sparkle, burst, badge, mon } from './rooms/gym_play.js'
import { tide } from './rooms/gym_tide.js'
import { wind } from './rooms/gym_wind.js'

const WOOD = '#985337'

// Time since an id changed (a finished lunch box); the first sight of it does not count as a
// change.
const marks = new Map()
function since(key, value, t) {
  const m = marks.get(key)
  if (!m || t < m.t) { marks.set(key, { value, t: -9 }); return Infinity }
  if (m.value !== value) { m.value = value; m.t = t }
  return t - m.t
}

// ---- Facades ----
// Origin: ground in the middle of the door. The canvas spans 72 to each side and 128 up.
function tideHall({ rect: r, oval: o, line: l }, c) {
  const deep = '#1f5f7a', wall = '#e9efe2', trim = '#2f86a0', foam = '#f4fffa'
  o(0, 2, 70, 8, '#183c3b70')
  // White wall with a blue band, on a row of rocks.
  r(-62, -66, 124, 66, deep); r(-60, -66, 120, 63, wall)
  for (let y = -58; y < -6; y += 7) r(-60, y, 120, 1, '#c5d6cd')
  r(-60, -30, 120, 5, trim); r(-60, -26, 120, 1, '#8fd0d8')
  for (let i = 0; i < 9; i++) o(-60 + i * 15, 0, 9, 5 + i % 3, ['#6d7f86', '#82949a', '#596c74'][i % 3])
  // Water behind the round windows.
  for (const x of [-44, 44]) {
    o(x, -45, 12, 12, INK); o(x, -45, 10, 10, '#f0c777'); o(x, -45, 8, 8, '#246f8e')
    r(x - 6, -43, 12, 5, '#4fa9c0'); r(x - 5, -44, 5, 1, foam); r(x + 2, -41, 4, 1, foam)
    r(x - 1, -53, 2, 16, '#f0c77788')
  }
  // Shell-shaped canopy and double doors.
  r(-20, -44, 40, 44, INK); r(-18, -42, 36, 42, '#3f8ea6'); r(-1, -42, 2, 42, INK)
  for (const x of [-10, 10]) { o(x, -25, 5, 6, '#bdeef0'); r(x + (x < 0 ? 6 : -8), -18, 2, 6, '#f0c777') }
  for (let i = -3; i <= 3; i++) l(0, -40, i * 7, -57 + Math.abs(i) * 2, i % 2 ? '#ffd9c4' : '#f7a98c', 6)
  o(0, -42, 6, 4, '#f7a98c')
  // The roof is a breaking wave, curling over on the right.
  const crest = x => -74 - 10 * Math.sin((x + 72) / 17) - Math.max(0, x + 10) * .36
  for (let x = -70; x < 56; x += 2) {
    const y = crest(x)
    r(x, y, 2, -60 - y, '#1c5d7d'); r(x, y + 2, 2, (-60 - y) * .72, '#2b83a3'); r(x, y + 4, 2, (-60 - y) * .4, '#4fb0c6')
    r(x, y, 2, 3, foam)
    if (x % 8 === 0) r(x, y + 9, 5, 1, '#a6e4e6')
  }
  c.strokeStyle = '#1c5d7d'; c.lineWidth = 15; c.beginPath(); c.arc(50, -89, 15, Math.PI * .95, Math.PI * 2.35); c.stroke()
  c.strokeStyle = '#4fb0c6'; c.lineWidth = 9; c.beginPath(); c.arc(50, -89, 15, Math.PI * .95, Math.PI * 2.3); c.stroke()
  c.strokeStyle = foam; c.lineWidth = 3; c.beginPath(); c.arc(50, -89, 21, Math.PI * 1.02, Math.PI * 2.3); c.stroke()
  for (const [x, y, n] of [[62, -76, 4], [56, -71, 3], [66, -84, 3], [48, -73, 2]]) o(x, y, n, n, foam)
  r(-70, -62, 134, 4, deep); r(-70, -63, 134, 2, foam)
  // A lifebuoy and a tide gauge beside the door.
  o(-28, -12, 7, 7, '#e85d4a'); o(-28, -12, 3, 3, wall); r(-29, -19, 2, 4, foam); r(-29, -9, 2, 4, foam)
  r(27, -26, 5, 26, INK); r(28, -25, 3, 25, foam); for (let y = -23; y < 0; y += 4) r(28, y, y % 8 ? 2 : 3, 1, '#e85d4a')
}
function windBarn({ rect: r, oval: o, line: l }) {
  const straw = '#d9ab4a', light = '#f2d27c', dark = '#8d6428', board = '#a9603c'
  o(0, 2, 70, 8, '#183c3b70')
  r(-58, -58, 116, 58, INK); r(-56, -58, 112, 56, board)
  for (let x = -56; x < 56; x += 8) { r(x, -58, 1, 56, '#7d4128'); r(x + 1, -58, 2, 56, '#c07a4f') }
  // A thick thatched roof in layers.
  for (let j = 0; j < 56; j++) {
    const y = -112 + j, w = j < 22 ? 16 + j * 1.5 : 49 + (j - 22) * .62
    r(-w, y, w * 2, 1, j % 9 > 6 ? dark : j % 9 < 2 ? light : straw)
  }
  for (let i = 0; i < 70; i++) {
    const j = (i * 37) % 54, w = j < 22 ? 14 + j * 1.5 : 47 + (j - 22) * .62, x = ((i * 53) % 100) / 50 - 1
    l(x * w, -111 + j, x * w + x * 3, -106 + j, i % 3 ? '#b98a36' : light, 1)
  }
  for (let x = -70; x < 70; x += 5) l(x, -57, x + (x % 2 ? 2 : -1), -50 - x % 3, x % 3 ? straw : dark, 3)
  r(-18, -115, 36, 6, dark); r(-16, -116, 32, 4, light)
  // Hay bales bulging out of the loft.
  r(-15, -88, 30, 22, INK); r(-13, -86, 26, 19, '#4a2c22'); o(-4, -71, 9, 7, straw); o(6, -70, 8, 6, light); r(-15, -67, 30, 3, WOOD)
  // Barn doors with crossed planks.
  r(-24, -44, 48, 44, INK); r(-22, -42, 44, 42, '#7f3f2c')
  for (const x of [-22, 1]) {
    r(x, -42, 21, 3, CREAM); r(x, -3, 21, 3, CREAM); r(x, -42, 2, 42, CREAM); r(x + 19, -42, 2, 42, CREAM)
    l(x + 1, -40, x + 20, -3, CREAM, 2); l(x + 20, -40, x + 1, -3, CREAM, 2)
  }
  // Bales and fences on both sides and a crate of wind-chime parts.
  for (const [x, w] of [[-46, 13], [42, 12]]) { o(x, -6, w, 9, dark); o(x, -7, w - 1, 8, straw); o(x, -7, 6, 5, light); o(x, -7, 3, 2.5, dark) }
  for (const x of [-69, -62]) { r(x, -16, 4, 17, INK); r(x + 1, -15, 2, 15, CREAM) } r(-71, -11, 14, 3, CREAM)
  for (const x of [58, 65]) { r(x, -16, 4, 17, INK); r(x + 1, -15, 2, 15, CREAM) } r(56, -11, 15, 3, CREAM)
}
function bentoShop({ rect: r, oval: o, line: l }) {
  const wall = '#f3dfb6', tile = '#b5443a', dark = '#7c2c2d'
  o(0, 2, 70, 8, '#183c3b70')
  r(-64, -56, 128, 56, INK); r(-62, -56, 124, 54, wall)
  for (const x of [-62, -28, 25, 59]) { r(x, -56, 4, 54, '#7a4a34'); r(x + 1, -56, 1, 54, '#b27a52') }
  r(-62, -20, 124, 20, '#8f5a3c'); for (let x = -62; x < 62; x += 6) r(x, -20, 1, 18, '#6d4030')
  // A tiled roof with upturned ends and a row of lantern hooks.
  for (let j = 0; j < 26; j++) {
    const w = 46 + j * .95
    r(-w, -84 + j, w * 2, 1, j % 6 === 5 ? dark : j % 6 < 2 ? '#d86550' : tile)
  }
  for (let x = -66; x < 66; x += 9) for (let j = 0; j < 3; j++) r(x + j * 3, -80 + j * 8, 1, 6, dark)
  r(-72, -60, 144, 5, dark); r(-72, -61, 144, 2, '#e98b6a'); r(-73, -65, 6, 6, dark); r(67, -65, 6, 6, dark)
  r(-47, -88, 94, 5, dark); r(-47, -89, 94, 2, '#e98b6a')
  // The sign is a huge open lunch box: rice, omelette, sausage and a maple leaf.
  r(-34, -120, 68, 32, INK); r(-32, -118, 64, 28, '#4a2420'); r(-32, -118, 64, 2, '#a5564a')
  r(-29, -114, 26, 21, '#fffaf0'); for (let i = 0; i < 9; i++) r(-27 + (i * 11) % 22, -112 + (i * 7) % 17, 2, 1, '#e4dccb')
  o(-16, -104, 4, 4, '#d8403a')
  r(0, -114, 14, 9, '#ffd451'); r(1, -112, 12, 1, '#fff0a6'); r(1, -108, 12, 1, '#e9ad32')
  for (const y of [-101, -96]) { o(4, y, 5, 2, '#c94a3c'); r(1, y - 1, 5, 1, '#f08a72') }
  o(22, -110, 5, 4, '#5f9a4a'); o(19, -107, 4, 3, '#83bd5f')
  leaf(l, o, 22, -97, 6, '#e8622c')
  // The display window on the right holds two identical lunch boxes.
  r(31, -46, 26, 22, INK); r(33, -44, 22, 18, '#ffe6a0')
  for (const x of [35, 45]) { r(x, -35, 9, 7, '#4a2420'); r(x + 1, -34, 4, 5, '#fff'); r(x + 5, -34, 3, 2, '#ffd451'); r(x + 5, -31, 3, 2, '#d8403a') }
  r(-54, -46, 22, 22, INK); r(-52, -44, 18, 18, '#ffe6a0'); r(-44, -44, 2, 18, '#7a4a34'); r(-52, -36, 18, 2, '#7a4a34')
  // Door and door curtain.
  r(-20, -48, 40, 48, INK); r(-18, -46, 36, 46, '#5a2f28'); r(-15, -30, 30, 30, '#ffce7a'); r(-1, -30, 2, 30, '#5a2f28')
  r(-23, -49, 46, 3, '#7a4a34')
  for (let i = 0; i < 4; i++) { r(-20 + i * 10, -46, 9, 17, '#2f4f7a'); r(-20 + i * 10, -46, 9, 2, '#4f78a8') }
  leaf(l, o, 0, -38, 6, '#ffe9b8')
  // The exhaust pipe at the back; breathe draws its steam.
  r(46, -101, 8, 22, '#6d6a70'); r(44, -104, 12, 4, '#8d8a90')
}
function leaf(l, o, x, y, n, col) {
  for (const a of [-2.5, -1.95, -1.57, -1.19, -.64]) l(x, y + n * .3, x + Math.cos(a) * n, y + n * .3 + Math.sin(a) * n, col, n * .42)
  l(x, y, x, y + n, col, 1)
}
const EXTERIORS = { gym_tide: tideHall, gym_wind: windBarn, gym_maple: bentoShop }
// Returns true if drawn; prop() in world/props.js caches the result.
export function facade(art, c, kind) {
  const paint = EXTERIORS[kind]
  if (paint) paint(art, c)
  return !!paint
}
const CHIMES = [[-52, -47], [-34, -46], [34, -46], [52, -47]]
// Moving parts of facades: sea spray, chimes and vanes, steam. (u, v) is the ground at the door.
export function breathe(art, c, kind, u, v, t) {
  const { rect: r, oval: o, line: l } = art
  if (kind === 'gym_tide') {
    for (let i = 0; i < 4; i++) { const k = (t * .5 + i / 4) % 1; o(u + 62 + i * 2, v - 76 + k * 34, 2 - k, 2 - k, '#f4fffacc') }
    r(u - 26 + Math.sin(t * 1.4) * 18, v - 72, 14, 1, '#f4fffa99')
  } else if (kind === 'gym_wind') {
    for (const [x, y] of CHIMES) chime(art, u + x, v + y, Math.sin(t * 1.9 + x) * .22)
    pinwheel(art, c, u - 60, v - 74, 11, t * 2.2); pinwheel(art, c, u + 60, v - 74, 11, t * 2.6 + 1); pinwheel(art, c, u, v - 121, 6, t * 3.1)
  } else if (kind === 'gym_maple') {
    steam(art, c, u + 50, v - 104, t, 6)
    for (const x of [-66, 66]) {
      const s = Math.sin(t * 1.3 + x) * 1.2
      l(u + x, v - 56, u + x + s, v - 50, INK, 1); o(u + x + s, v - 43, 5, 7, '#d8403a'); r(u + x + s - 5, v - 44, 10, 1, '#ffb08a'); r(u + x + s - 2, v - 37, 4, 2, '#ffd98a')
    }
  }
}
function pinwheel({ oval: o, line: l }, c, x, y, n, a) {
  l(x, y, x, y + n * 2, WOOD, 2)
  c.save(); c.translate(x, y); c.rotate(a)
  for (let i = 0; i < 4; i++) {
    c.rotate(Math.PI / 2)
    c.fillStyle = i % 2 ? '#ef6a4c' : '#fff1c4'
    c.beginPath(); c.moveTo(0, 0); c.lineTo(n, -n * .55); c.lineTo(n * .85, 0); c.closePath(); c.fill()
  }
  c.restore(); o(x, y, 1.6, 1.6, '#e0a83a')
}
function chime({ oval: o, line: l }, x, y, a) {
  const u = x + Math.sin(a) * 8, v = y + Math.cos(a) * 8
  l(x, y, u, v, '#fff4cf', 1); o(u, v, 4, 3.4, '#6fc3cf'); o(u - 1, v - 1, 1.6, 1.2, '#dffcff')
  const p = u + Math.sin(a * 1.8) * 9, q = v + Math.cos(a * 1.8) * 9
  l(u, v + 2, p, q, '#fff4cf', 1); l(p, q - 2, p + Math.sin(a * 2.4) * 5, q + 5, '#ef6a4c', 3)
}
function steam({ oval: o }, c, x, y, t, n = 5, size = 1) {
  c.save()
  for (let i = 0; i < n; i++) {
    const k = (t * .32 + i / n) % 1
    c.globalAlpha = .5 * Math.sin(k * Math.PI)
    o(x + Math.sin(t * 1.1 + i * 2) * 3 * k * size, y - k * 26 * size, (2 + k * 5) * size, (2 + k * 4) * size, '#fffdf4')
  }
  c.restore()
}

// ---- Small parts ----
function planks({ rect: r, rnd }, x, y, colors) {
  for (let j = 0; j < 3; j++) {
    r(x, y + j * 8, T, 8, colors[Math.floor(rnd(x * 7 + y * 13 + j) * colors.length)])
    r(x, y + j * 8, T, 1, '#ffffff26'); r(x, y + j * 8 + 7, T, 1, '#00000024')
    if ((x / T + j + y / T) % 3 === 0) r(x, y + j * 8, 1, 8, '#00000030')
  }
}
function shadowUnder({ rect: r }, rows, x, y) {
  if (rows[y - 1]?.[x] === '#') { r(x * T, y * T, T, 5, '#00000038'); r(x * T, y * T + 5, T, 3, '#0000001c') }
}
export const FOOD = {
  rice({ rect: r, oval: o }, x, y) { o(x, y, 7, 5, '#d9d2c2'); o(x, y - 1, 6.5, 5, '#fffdf5'); r(x - 2, y - 4, 4, 5, '#2f3a38'); r(x - 4, y - 3, 1, 1, '#e6dfd0'); r(x + 3, y - 1, 1, 1, '#e6dfd0') },
  egg({ rect: r }, x, y) { r(x - 7, y - 4, 14, 8, '#d99a26'); r(x - 7, y - 5, 14, 7, '#ffd451'); r(x - 5, y - 3, 10, 1, '#fff0a6'); r(x - 5, y - 1, 10, 1, '#f0b438') },
  sausage({ rect: r, oval: o }, x, y) { o(x, y, 7, 3.6, '#8f2d2a'); o(x, y - 1, 6.5, 3, '#d2523f'); for (const d of [-3, 0, 3]) r(x + d, y - 3, 1, 3, '#f6a184') },
  carrot({ oval: o, line: l }, x, y) { for (let i = 0; i < 5; i++) o(x + Math.cos(i * 1.257) * 3.4, y - 1 + Math.sin(i * 1.257) * 3, 2.8, 2.6, '#e87a26'); o(x, y - 1, 2, 2, '#ffc070'); l(x + 3, y - 5, x + 6, y - 7, '#5f9a4a', 2) },
  leaf({ oval: o, line: l }, x, y) { leaf(l, o, x, y - 2, 7, '#d9672c') },
  acorn({ rect: r, oval: o }, x, y) { o(x, y, 4, 5, '#a8702f'); o(x, y - 3, 5, 3, '#6d4524'); r(x, y - 8, 1, 3, '#6d4524') },
}
export function bubble(c, x, y, text, _view, tint = '#fffaf0') {
  if (!mine('room' + text, x, y + 26)) return
  // Lines break between words (world/bond.js).
  const said = rowsOf(c, text, 9, 117), { rows } = said, w = Math.ceil(said.w) + 12, h = rows.length * 12 + 8
  const [left, top] = above('room' + text, x, y - 6, w, h)
  // The tail points to the speaker: down, or from beside and below them.
  const below = top > y + 30, beside = !below && top + h > y + 4 && (left > x || left + w < x), side = left > x ? 0 : 1
  const tail = grow => {
    c.beginPath()
    if (beside) { const u = left + side * w, v = clamp(y + 12, top + 8, top + h - 8), d = side * 2 - 1; c.moveTo(u, v - 6 + grow); c.lineTo(u, v + 6 - grow); c.lineTo(u + d * (8 - grow * 2), v) }
    else { const u = clamp(x, left + 9, left + w - 9), v = below ? top : top + h, d = below ? -1 : 1; c.moveTo(u - 6 + grow, v); c.lineTo(u + 6 - grow, v); c.lineTo(u, v + d * (8 - grow * 2)) }
    c.fill()
  }
  c.save()
  c.fillStyle = '#253342'; c.beginPath(); c.roundRect(left - 1.5, top - 1.5, w + 3, h + 3, 6); c.fill()
  tail(0)
  c.fillStyle = tint; c.beginPath(); c.roundRect(left, top, w, h, 5); c.fill()
  tail(1.5)
  c.fillStyle = '#253342'; c.font = '600 9px system-ui'; c.textAlign = 'left'; c.textBaseline = 'top'
  rows.forEach((row, i) => c.fillText(row, left + 6, top + 5 + i * 12))
  c.restore()
}
// The frame of a room: side and bottom walls, leaving the doorway open.
function frame({ rect: r }, rows, door, wall, light) {
  const W = rows[0].length * T, end = (rows.length - 2) * T
  r(0, 0, W, 12, INK); r(0, 0, T, rows.length * T, wall); r(W - T, 0, T, rows.length * T, wall); r(T - 3, 12, 3, end, INK); r(W - T, 12, 3, end, INK)
  r(0, end, W, 2 * T, wall); r(0, end, W, 4, INK); r(0, end + 4, W, 3, light)
  r(door * T - 4, end, T + 8, 2 * T, INK); r(door * T, end, T, T + 6, '#e8d3a0'); r(door * T, end, T, 3, '#fff3cf')
}
function board({ rect: r }, [x, y], paper, ink) {
  const u = x * T, v = y * T
  r(u + 3, v + 4, 3, 18, INK); r(u + 18, v + 4, 3, 18, INK); r(u - 4, v - 12, 32, 22, INK); r(u - 2, v - 10, 28, 18, WOOD); r(u, v - 8, 24, 14, paper)
  for (let i = 0; i < 4; i++) r(u + 3, v - 6 + i * 3, 10 + (i * 7) % 9, 1, ink)
}

// ---- Maple doubles gym ----
const STATIONS = ['rice', 'egg', 'sausage', 'carrot'], CUT_X = [5, 8, 11, 14], PACK_X = 19
const maple = {
  paint(art, rows, map) {
    const { rect: r, oval: o, line: l } = art, W = rows[0].length * T
    r(0, 0, W, rows.length * T, '#3a2220')
    const wall = (y, col, low) => { r(T, y, W - 2 * T, low, col); for (let x = T; x < W - T; x += 48) { r(x, y, 5, low, '#7a4a34'); r(x + 1, y, 1, low, '#b27a52') } r(T, y + low - 5, W - 2 * T, 5, '#7a4a34') }
    // Dining room above, with warm walls, menus and lanterns; tiled kitchen below.
    wall(12, '#f3dfb6', 60)
    for (let i = 0; i < 8; i++) { const x = 62 + i * 68; if (Math.abs(x - W / 2) < 44) continue; r(x - 6, 24, 12, 27, '#7a4a34'); r(x - 5, 25, 10, 25, '#fffaf0'); for (let j = 0; j < 3; j++) r(x - 2, 28 + j * 7, 4, 4, INK) }
    leaf(l, o, W / 2, 38, 17, '#e8622c')
    rows.forEach((row, y) => [...row].forEach((k, x) => {
      const u = x * T, v = y * T
      if (y < 3 || k === '#' && (x === 0 || x === row.length - 1 || y >= rows.length - 2)) return
      if (y < 8) { planks(art, u, v, ['#c98d58', '#d39a63', '#be804e']); shadowUnder(art, rows, x, y) }
      else if (y > 8) { r(u, v, T, T, (x + y) % 2 ? '#e4e0d0' : '#c9d2c6'); r(u, v, T, 1, '#ffffff55'); if (y === 9) r(u, v, T, 6, '#00000030') }
    }))
    r(T, 8 * T - 14, W - 2 * T, T + 14, '#d8dfd6'); r(T, 8 * T - 14, W - 2 * T, 5, '#7a4a34'); for (let x = T; x < W - T; x += 12) r(x, 8 * T - 9, 1, 32, '#aebbb2'); for (const y of [2, 13]) r(T, 8 * T + y, W - 2 * T, 1, '#aebbb2'); r(T, 9 * T - 4, W - 2 * T, 4, '#6c4a3a')
    // The serving hatch, where the twins call out the orders.
    r(15 * T - 2, 8 * T - 12, 52, 26, INK); r(15 * T, 8 * T - 10, 48, 22, '#6b3a2c'); r(15 * T - 4, 8 * T + 12, 56, 4, '#c08a55')
    r(17 * T + 10, 8 * T - 13, 88, 30, INK); r(17 * T + 12, 8 * T - 11, 84, 26, '#2f4a42'); r(17 * T + 12, 8 * T - 11, 84, 2, '#5f8272')
    // Stoves, pots, hanging ladles.
    each(rows, 'o', (x, y) => { const u = x * T, v = y * T; r(u, v - 2, T, 24, INK); r(u, v, T, 20, '#77706f'); r(u, v, T, 3, '#b4aca6'); r(u + 3, v + 12, 18, 6, '#3a3233'); r(u + 6, v + 14, 12, 3, '#ff9a3c'); if (x % 2) { o(u + 12, v + 1, 10, 6, INK); o(u + 12, v - 1, 9, 5, '#c9523f'); o(u + 12, v - 2, 7, 3, x % 4 === 1 ? '#fff3d8' : '#e8a24a') } })
    each(rows, 'k', (x, y) => { const u = x * T, v = y * T; r(u, v + 1, T, 22, INK); r(u, v + 3, T, 15, '#54575d'); r(u, v + 1, T, 3, '#c9b28a'); r(u, v + 18, T, 4, '#c9b28a') })
    each(rows, 'c', (x, y) => { const u = x * T, v = y * T; r(u, v, T, 22, '#7a4a34'); r(u, v, T, 11, '#e2b980'); r(u, v, T, 2, '#fbe0ae'); r(u, v + 11, T, 2, '#5a3328'); r(u + 11, v + 14, 1, 8, '#5a3328') })
    CUT_X.forEach((x, i) => { const u = mid(x), v = 13 * T; r(u - 13, v - 1, 26, 10, '#5a3328'); r(u - 12, v - 2, 24, 9, '#fff1d0'); r(u - 10, v + 11, 20, 11, INK); r(u - 9, v + 12, 18, 9, '#fffaf0'); FOOD[STATIONS[i]](small(art, .72, u, v + 17), 0, 0) })
    r(PACK_X * T - 14, 13 * T - 3, 52, 14, '#5a3328'); r(PACK_X * T - 13, 13 * T - 4, 50, 13, '#8f3a32'); r(PACK_X * T - 13, 13 * T - 4, 50, 2, '#d86550')
    // The pass, behind which the leaders pop up.
    each(rows, 't', (x, y) => { const u = x * T, v = y * T; r(u, v - 4, T, 27, INK); r(u, v - 3, T, 9, '#d39a63'); r(u, v - 3, T, 2, '#f7d6a0'); r(u, v + 7, T, 14, '#8f3a32'); if (x % 2) leaf(l, o, u + 12, v + 13, 5, '#ffce7a') })
    const [sx, sy] = map.gym.stage, a = mid(sx), b = mid(sy)
    r(a - 58, b - 2, 116, 22, '#7c2c2d'); r(a - 55, b, 110, 18, '#c9523f'); r(a - 55, b + 3, 110, 1, CREAM); r(a - 55, b + 14, 110, 1, CREAM)
    for (const [x, y] of [[4, 6], [20, 6]]) { o(mid(x), mid(y) + 6, 14, 6, '#00000030') }
    const door = map.gates[0].x
    r(door * T - 14, 17 * T + 18, 52, 26, '#2f4f7a'); r(door * T - 11, 17 * T + 21, 46, 20, '#4f78a8'); leaf(l, o, door * T + 12, 17 * T + 30, 7, CREAM)
    frame(art, rows, door, '#6b3a2c', '#b27a52')
    for (const [name, x, y, w, h] of map.furniture) {
      const u = x * T, v = y * T
      if (name === '保温柜') { r(u + 1, v - 14, w * T - 2, h * T + 12, INK); r(u + 3, v - 12, w * T - 6, h * T + 7, '#b4aca6'); r(u + 6, v - 8, w * T - 12, 30, '#ffdf94'); for (let i = 0; i < 2; i++) { r(u + 8 + i * 17, v + 8, 14, 10, '#4a2420'); r(u + 9 + i * 17, v + 9, 6, 7, '#fff'); r(u + 16 + i * 17, v + 9, 5, 3, '#ffd451'); r(u + 16 + i * 17, v + 13, 5, 3, '#d2523f') } }
      else if (name === '长凳') { r(u + 2, v + 6, w * T - 4, 13, INK); r(u + 3, v + 6, w * T - 6, 8, '#c08a55'); r(u + 8, v + 14, 4, 8, INK); r(u + w * T - 12, v + 14, 4, 8, INK); r(u + 18, v + 4, 15, 7, '#d8403a'); r(u + 38, v + 4, 15, 7, '#2f4f7a'); r(u + 35, v + 5, 1, 8, CREAM) }
      else { r(u + 4, v - 16, w * T - 8, 34, INK); r(u + 6, v - 14, w * T - 12, 28, '#2f4a42'); for (let i = 0; i < 4; i++) r(u + 9, v - 10 + i * 6, 14 + i * 5 % 12, 2, i ? '#fff4cf' : '#ffce7a') }
    }
    board(art, map.inspect, '#fff4cf', '#c9523f')
  },
  ground(art, c, R, g, view, t) {
    const { rect: r } = art, rows = R.map.rows, run = g.open ? 0 : t * 48
    // The ribs of the conveyor keep moving right.
    const y = rows.findIndex(q => q.includes('k')) * T, x0 = rows[y / T].indexOf('k') * T, x1 = (rows[y / T].lastIndexOf('k') + 1) * T
    for (let x = x0 + run % 12; x < x1; x += 12) r(x, y + 4, 2, 13, '#6f737a')
  },
  live(art, c, objects, R, g, view, t, ids) {
    const { rect: r, oval: o, line: l } = art, rows = R.map.rows, top = 8 * T
    const y = rows.findIndex(q => q.includes('k')) * T + 9
    // The dining room doors slide open once solved; the curtain stays.
    const open = toward('door' + R.z, g.open ? 1 : 0, t, 1.4)
    each(rows, '=', (x, q) => {
      const u = x * T, v = q * T
      objects.push([v + 22, () => {
        r(u - 5, v - 20, 34, 5, '#7a4a34'); r(u - 5, v - 16, 5, 40, '#7a4a34'); r(u + 24, v - 16, 5, 40, '#7a4a34')
        if (open < 1) { r(u - 11 * open, v - 14, 12 * (1 - open * .8), 37, '#a5684a'); r(u + 12 + 9.6 * open + 1.4 * open, v - 14, 12 * (1 - open * .8), 37, '#a5684a'); if (open < .3) { r(u + 11, v - 14, 2, 37, INK); r(u + 7, v + 3, 2, 6, '#f0c777'); r(u + 15, v + 3, 2, 6, '#f0c777') } }
        for (let i = 0; i < 3; i++) r(u + i * 8 + Math.sin(t * 1.5 + i) * .6, v - 15, 7, 12, '#2f4f7a')
      }])
    })
    each(rows, 'o', (x, q) => { if (x % 2 && seen(view, mid(x), q * T, 30)) objects.push([q * T + 10, () => steam(art, c, mid(x), q * T - 5, t + x, 3, .8)]) })
    if (g.open) return
    // The twins in the hatch and the menu board.
    const ago = since('box' + R.z, g.last?.[0], t), shout = g.last?.[1] === 'spill' && ago < 1.4
    objects.push([top + 2, () => {
      c.save(); c.beginPath(); c.rect(15 * T, top - 24, 48, 36); c.clip()
      art.hero(17, 15 * T + 14, top + 22 + Math.sin(t * 3) * 1.5, 0, null, .95); art.hero(11, 15 * T + 34, top + 22 + Math.sin(t * 3 + 2) * 1.5, 0, null, .95); c.restore()
      r(15 * T - 4, top + 12, 56, 4, '#c08a55')
      if (shout) { c.fillStyle = '#ffe07a'; c.font = 'bold 13px system-ui'; c.textAlign = 'center'; c.fillText('！', 15 * T + 24, top - 14) }
      g.menu.forEach((kind, i) => {
        const u = 17 * T + 28 + i * 27, v = top + 3
        r(u - 11, v - 10, 22, 20, '#fffaf0'); FOOD[kind]?.(art, u, v)
        if (g.box.includes(kind)) { l(u - 7, v, u - 2, v + 6, '#2f9a5a', 3); l(u - 2, v + 6, u + 9, v - 8, '#2f9a5a', 3) }
      })
    }])
    // Dishes on the belt and the half-filled lunch box.
    for (const [id, kind, x] of g.belt) {
      const at = slide('belt' + R.z + id, x, t), u = at * T + 12
      if (at < 21.6) objects.push([y + 6, () => { o(u, y + 5, 7, 2.5, '#00000045'); FOOD[kind]?.(art, u, y) }])
    }
    const u = mid(PACK_X), v = 13 * T + 1
    objects.push([v + 9, () => {
      r(u - 17, v - 8, 34, 14, INK); r(u - 16, v - 9, 32, 13, '#4a2420'); r(u - 14, v - 7, 28, 9, '#6b3a2c')
      g.box.forEach((kind, i) => FOOD[kind](art, u - 9 + i * 9, v - 2))
      if (['pack', 'done'].includes(g.last?.[1]) && ago < .6) burst(art, u, v - 8, ago / .6, ['#ffe07a', '#fffaf0'], 18)
    }])
    for (const [who, n] of g.cuts) {
      const a = mid(CUT_X[n]), b = 13 * T + 2, k = Math.abs(Math.sin(t * 16 + String(who).length)) * 8
      objects.push([b + 10, () => { FOOD[STATIONS[n]](art, a - 2, b); r(a + 3, b - 10 - k, 9, 7, '#dfe6ea'); r(a + 3, b - 4 - k, 9, 1, '#fff'); r(a + 11, b - 10 - k, 6, 3, '#5a3328') }])
    }
  },
  // If the wall menu is not fully in view (at the cutting board, or split screen), pin an order
  // slip to the top of the view so the missing items stay readable.
  pin(art, c, g, view) {
    if (g.open || !g.menu?.length || view.x <= 17 * T + 14 && view.x + view.w >= 17 * T + 98 && view.y <= 8 * T - 10) return
    const { rect: r, line: l } = art, w = g.menu.length * 25 + 38, x = view.x + view.w / 2 - w / 2, y = view.y + 5
    c.save()
    r(x - 1.5, y - 1.5, w + 3, 27, '#253342'); r(x, y, w, 24, '#fffaf0'); r(x, y, w, 3, '#e8622c')
    c.fillStyle = '#7a3a1c'; c.font = 'bold 10px system-ui'; c.textAlign = 'left'; c.textBaseline = 'middle'; c.fillText(tr('菜单'), x + 7, y + 14)
    g.menu.forEach((kind, i) => {
      const u = x + 46 + i * 25, v = y + 13, done = g.box.includes(kind)
      c.globalAlpha = done ? .45 : 1
      FOOD[kind]?.(art, u, v)
      c.globalAlpha = 1
      if (done) { l(u - 6, v, u - 2, v + 5, '#2f9a5a', 3); l(u - 2, v + 5, u + 7, v - 7, '#2f9a5a', 3) }
    })
    c.restore()
  },
  // The twins pop up behind the pass one after the other and clap hands; otherwise they pass a
  // lunch box back and forth.
  leader(art, c, objects, R, g, view, t, ids, me, spot) {
    const [sx, sy] = R.map.gym.stage, s = g.stage, x = mid(sx), y = (sy - 1) * T + 2
    const up = late => s.state === 'enter' ? smooth((s.age - late) / .35) : 1
    const joy = s.state === 'lost' && s.age < 3 ? s.age : 0
    const meet = s.state === 'enter' ? clamp((s.age - 1.2) / .3, 0, 1) - clamp((s.age - 2) / .4, 0, 1) : 0
    objects.push([y - 6, () => {
      c.save(); c.beginPath(); c.rect(x - 90, y - 70, 180, 66); c.clip()
      for (const [look, side, late] of [[7, -1, .15], [11, 1, .55]]) {
        const k = up(late), hop = joy ? Math.abs(Math.sin(joy * 6 + side)) * 6 : 0
        art.hero(look, x + side * (18 - meet * 8), y + 4 + (1 - k) * 34 - hop, meet > .2 ? (side < 0 ? 6 : 2) : 0, null, .98)
      }
      c.restore()
      if (meet > .8) { sparkle(art, x, y - 20, 7, '#fff6c0'); burst(art, x, y - 20, (s.age - 1.45) / .6, ['#ffe07a', '#e8622c'], 20) }
    }])
    objects.push([y + 12, () => {
      if (s.state !== 'enter') {
        const k = s.state === 'won' ? 0 : Math.sin(t * 1.4), u = x + clamp(k * 1.6, -1, 1) * 17, v = s.state === 'won' ? y + 4 : y - 4 - Math.max(0, 1 - Math.abs(k * 1.6)) * 5
        r2(art, u, v); if (s.state === 'won') steam(art, c, u, v - 6, t, 4, .8)
      }
      if (s.state === 'lost') { burst(art, x, y - 26, s.age / 1.8, ['#e8622c', '#ffce7a', '#d8403a'], 44); badge(art, x, y + 26, s.age, '#e8622c') }
    }])
    for (const [key, side] of [[spot?.form || 'emberstag', -1], ['mapleling', 1]]) { const u = x + side * 104, v = mid(sy) - 2; if (g.stage.state !== 'enter' || s.age > .8) objects.push([v, () => mon(art, ids, key, u, v - (joy ? Math.abs(Math.sin(joy * 5)) * 5 : 0), face(u, v, ...me), key === 'mapleling' ? 30 : 44, t, 'Idle', 1.5)]) }
    return [x, y - 34]
  },
}
function r2({ rect: r }, u, v) { r(u - 9, v - 7, 18, 9, INK); r(u - 8, v - 8, 16, 8, '#8f3a32'); r(u - 6, v - 7, 6, 5, '#fffaf0'); r(u + 1, v - 7, 5, 2, '#ffd451'); r(u + 1, v - 4, 5, 2, '#d2523f') }
// Drawn smaller, for counter labels.
function small(art, k, u, v) {
  const at = (x, y) => [u + x * k, v + y * k]
  return { rect: (x, y, w, h, col) => art.rect(...at(x, y), w * k, h * k, col), oval: (x, y, w, h, col) => art.oval(...at(x, y), w * k, h * k, col), line: (x, y, a, b, col, w) => art.line(...at(x, y), ...at(a, b), col, (w || 1) * k) }
}
// Dishes move at constant speed and snapshots only correct them slowly, so they do not stutter.
const rolling = new Map()
function slide(key, x, t) {
  let e = rolling.get(key)
  if (!e) { if (rolling.size > 60) rolling.clear(); rolling.set(key, e = { x, t, from: x, got: t }) }
  if (e.from !== x) { e.from = x; e.got = t }
  const want = e.from + (t - e.got) * 2
  if (t > e.t) { e.x += (t - e.t) * 2; e.x += (want - e.x) * Math.min(1, (t - e.t) * 6); e.t = t }
  return e.x
}

const ROOMS = { tide, wind, maple }
const SPOT = { tide: 'tide', tide_rematch: 'tide', wind: 'wind', wind_rematch: 'wind', maple: 'maple' }
// Seconds until a leader who enters has their head in the picture and both feet on the ground.
const LANDS = { tide: .5, wind: 1.1 }, HEARD = 3.4
const coming = g => g.stage.state === 'enter' && g.stage.age < (LANDS[g.id] || 0)
// Nobody challenges a leader who is still in the air.
export const enters = (scene, id) => id in SPOT && !!scene.gym && SPOT[id] === scene.gym.id && coming(scene.gym)
const RID = { 'room.tide_gym': 'tide', 'room.wind_gym': 'wind', 'room.maple_gym': 'maple' }

// ---- Interface for world.js and life.js ----
// Room background, or null for rooms not handled here or painted by rooms/. `enter` tells R its gym.
export const enter = (id, R) => { R.gym = RID[id] || null }
export function interior(art, id, map) {
  const room = ROOMS[RID[id]]
  if (!room?.paint) return null
  const size = [map.rows[0].length * T, map.rows.length * T]
  return art.bake(...size, () => room.paint(art, map.rows, map))
}
// Leaders at these spots are drawn here and skipped by landmarks in life.js.
export const drawsSpot = id => id in SPOT
export const drawsRoom = id => id in RID
// The lead partner is busy helping: hide the follower, since it is drawn at the puzzle.
export const helping = (scene, i) => !!scene.gym?.mates?.some(m => m[0] === i)
export function ground(art, c, R, scene, view, t) {
  if (R.gym && scene.gym) ROOMS[R.gym].ground(art, c, R, scene.gym, view, t)
}
const PET = { 'gym_staff:tide:0': 'krabby', 'gym_staff:wind:0': 'mareep', 'gym_staff:wind:1': 'flaaffy', 'gym_staff:maple:0': 'tapwren', 'gym_staff:maple:1': 'nestkeeper' }
let greeted = null
// lens is talk.js's camera helper, which needs to know where the leader is drawn. Returns bubbles
// to draw last.
export function draw(art, lens, c, objects, R, s, view, pos, t, ids) {
  const g = s.scene.gym
  if (!R.gym || !g) return null
  const room = ROOMS[R.gym]
  room.live(art, c, objects, R, g, view, t, ids, pos)
  for (const [i, x, y] of g.mates || []) {
    const p = s.players[i], u = mid(x) + 1, v = mid(y) + 3
    if (p) objects.push([v, () => { mon(art, ids, p.lead, u, v - Math.abs(Math.sin(t * 7)) * 3, 4, 30, t, 'Walk', .95); if (t % 1 < .5) art.oval(u + 11, v - 24, 1.5, 2.5, '#bfeff0') }])
  }
  const talks = []
  for (const npc of s.scene.gymStaff || []) {
    const [u, v] = npc.pos
    person(u, v).forEach(keepFree)
    objects.push([v - 1, () => mon(art, ids, PET[npc.id], u + 18, v + 2, face(u + 18, v, ...watcher(u, v)), 24, t)])
    if (g.say?.key === npc.id) talks.push([u, v - 32, g.say.text])
    else if (!g.open && !pos.some(p => p && Math.abs(p[0] - u) < 16 && p[1] < v && p[1] > v - 34)) objects.push([v + 60, () => { const y = v - 42 + Math.sin(t * 3) * 1.5; art.oval(u, y, 7, 6, '#253342'); art.oval(u, y, 6, 5, '#fffaf0'); for (const d of [-3, 0, 3]) art.rect(u + d - .5, y - .5, 2, 2, '#253342') }])
  }
  if (g.stage.state !== 'away') {
    const spot = s.scene.trip?.spots?.find(q => SPOT[q.id] === R.gym)
    const [sx, sy] = R.map.gym.stage, at = room.leader(lens, c, objects, R, g, view, t, ids, watcher(mid(sx), mid(sy)), spot)
    // Nothing is written over the leader and the creature beside them.
    person(at[0], at[1] + 34).forEach(keepFree); partner(at[0] - 32, at[1] + 36).forEach(keepFree)
    // The first words are said after the landing and stay long enough to be read.
    if (g.stage.line && !coming(g)) greeted = g.stage.state === 'enter' ? { id: g.id, line: g.stage.line, until: t + HEARD - Math.max(0, g.stage.age - (LANDS[g.id] || 0)) } : null
    const line = coming(g) ? '' : g.stage.line || (greeted?.id === g.id && g.stage.state === 'idle' && t < greeted.until && t > greeted.until - HEARD ? greeted.line : '')
    if (line) talks.push([...at, line])
  }
  return talks.length || room.pin ? () => { room.pin?.(art, c, g, view); for (const [x, y, text] of talks) if (seen(view, x, y, 60)) bubble(c, x, y, text, view) } : null
}
// Room lights for fx.js.
export function lights(map) {
  const [x, y] = map.gym.stage
  return [[[map.gates[0].x, map.gym.entry - 1], 90], [[x, y], 116], [[4, 11], 84], [[map.rows[0].length - 5, 11], 84]]
    .map(([[a, b], r]) => ({ x: mid(a), y: b * T + 4, r, color: '#fff1bb' }))
}

// ---- Interface for field.js ----
// Puzzles and trainees within reach: [x, y, value to send, kind, detail, talk?, distance, verb].
export function offers(scene, pos) {
  const g = scene.gym
  if (!g) return []
  const cell = pos.map(n => Math.floor(n / T)), away = g.held === 'sled' || g.held === 'vane'
  const out = g.devices.map(([n, x, y, verb]) => [...(away ? cell : [x, y]), { gym: { use: n } }, 'gym', '', false, 34, verb])
  if (!away) for (const npc of scene.gymStaff || []) out.push([...npc.pos.map(n => Math.floor(n / T)), { gym: { talk: npc.id } }, 'apprentice', npc.name, true, undefined, tr('对话')])
  return out
}
// On the sled or at the vane, a tap anywhere sets the direction.
export const steering = scene => ['sled', 'vane'].includes(scene.gym?.held)
// Tap on a puzzle or trainee: returns the value to send.
export function tapped(scene, x, y) {
  const g = scene.gym
  if (!g) return null
  for (const npc of scene.gymStaff || []) if (Math.abs(npc.pos[0] - x) < 14 && y > npc.pos[1] - 34 && y < npc.pos[1] + 8) return { talk: npc.id }
  const d = g.devices.find(([, a, b]) => Math.abs(mid(a) - x) < 16 && y > mid(b) - 38 && y < mid(b) + 12)
  return d ? { use: d[0] } : null
}
// Sounds, only at the moment something changes.
let last = {}
export function update(scene, beep) {
  const g = scene.gym
  if (!g) { last = {}; return }
  const p = last, fresh = p.id !== g.id
  last = { id: g.id, turning: g.turning != null, low: g.low, run: g.run && g.run.to.join() + g.wind, end: g.run?.end, serial: g.last?.[0], open: g.open, stage: g.stage.state, cuts: g.cuts?.length || 0, wheel: JSON.stringify(g.wheels), held: g.held }
  if (fresh) return
  if (last.turning && !p.turning) { beep('shopBell'); beep('shopBell', 0, .32); beep('shopBell', 0, .64) }
  if (g.low !== p.low) beep('splash')
  if (last.wheel !== p.wheel || last.held !== p.held) beep('step')
  if (last.run && last.run !== p.run) { beep('shopBell', 0, 0, { pitch: 7 }); beep('shopBell', 0, .16, { pitch: 12 }); beep('rustle', 0, .5) }
  if (!last.run && p.run && !g.open) beep(p.end === 'mud' ? 'splash' : 'bump')
  if (last.serial !== p.serial && g.last) {
    beep({ pack: 'confirm', spill: 'error', done: 'questAccept', eat: 'ui' }[g.last[1]])
  }
  if (last.cuts > p.cuts) for (let i = 0; i < 3; i++) beep('step', 0, i * .16)
  if (g.open && !p.open) beep('questComplete')
  if (last.stage !== p.stage) {
    if (last.stage === 'enter') { beep(g.id === 'tide' ? 'splash' : 'jump'); beep(g.id === 'maple' ? 'confirm' : 'shopBell', 0, 1.5) }
    if (last.stage === 'lost') { beep('jump'); beep('jump', 0, .5) }
    if (last.stage === 'won') beep('talk')
  }
}
