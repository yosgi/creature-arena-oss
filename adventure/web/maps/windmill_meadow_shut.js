// The ways out of the meadow that the story has not opened yet: a fallen tree in the west, the planks
// of the northern boardwalk taken off, a pier without its boat. The words on the boards and the cells
// their things lie on: SHUT in server/stories/meadow_data.py. Gone as soon as the road is open.
import { Pix, clamp, hash3, K, WOOD, DARK, CREAM, RED, BLUE, IRON } from './pix.js'

const T = 24, BARK = '#7a5a40', FRESH = '#e8c48c', LEAF = '#6a9e47', INK = '#4a3438'
const RAMP = K(BARK)

// A board on a post; pattern: rows of a small drawing, # dark, r red, b blue.
function board(p, x, y, pattern) {
  const w = pattern[0].length + 6, h = pattern.length + 5, c = { '#': INK, r: RED, b: BLUE }
  p.post(x - 2, y - 24, 4, 24, DARK)
  p.plank(x - (w >> 1), y - 24 - h + 6, w, h, CREAM, 4)
  p.fill(x - (w >> 1), y - 25 + 6, w, 1, WOOD, 2)
  pattern.forEach((row, j) => [...row].forEach((k, i) => c[k] && p.fill(x - (w >> 1) + 3 + i, y - 28 - pattern.length + 8 + j, 1, 1, c[k], 2)))
}
const SAW = ['.........##..', '########r..#.', '#######.r..r.', '.#.#.#..#rr..'], BOAT = ['.....#.....', '....b#.....', '...bb#b....', '..bbb#bb...', '#####r#####', '.#########.', '..#######..']
const GUST = ['..####.....', '.#....#.##.', '......##..#', '########..#', '.........#.', '.######....', '.......#...', '.....##....']

// The trunk lies slantwise over the road, its crown in the grain, half sawn through. `at` gives the
// point k of the way down the trunk, d pixels beside its middle (up the right side for d > 0).
const TOP = [-30, -46], END = [27, 34], LONG = Math.hypot(END[0] - TOP[0], END[1] - TOP[1])
const ALONG = [(END[0] - TOP[0]) / LONG, (END[1] - TOP[1]) / LONG]
const at = (k, d = 0) => [TOP[0] + (END[0] - TOP[0]) * k + d * ALONG[1], TOP[1] + (END[1] - TOP[1]) * k - d * ALONG[0]]
function fallen(p) {
  for (let k = 0; k <= 1; k += .1) { const [x, y] = at(k, -8); p.shadow(x, y + 3, 13, 9) }
  // Torn roots behind the end, then the trunk, lit along its upper side.
  for (const [x, y] of [[40, 22], [47, 32], [45, 44], [34, 52], [20, 50]]) p.line(27, 35, x, y, BARK, 2, 4)
  for (let y = -60; y <= 52; y++) for (let x = -46; x <= 46; x++) {
    const u = x - TOP[0], v = y - TOP[1], l = u * ALONG[0] + v * ALONG[1], d = u * ALONG[1] - v * ALONG[0], half = 8 + l * .035
    if (l < 0 || l > LONG || Math.abs(d) > half) continue
    const groove = hash3(Math.round(d) >> 1, l / 13 | 0, 9) < .28
    p.set(x, y, RAMP[clamp(Math.round(2.6 + d / half * 2.1 - (groove ? 1 : 0)), 0, 5)])
  }
  p.ball(28, 36, 12, 11, BARK, { noise: .4 }); p.ball(29, 37, 9, 8, FRESH, { flat: .7 }); p.ball(29, 37, 6, 5, WOOD, { flat: .7 }); p.ball(29, 37, 4, 3, FRESH, { flat: .7 }); p.ball(29, 37, 1.5, 1, WOOD)
  // Stumps of branches.
  for (const [k, d] of [[.36, 1], [.8, 1], [.5, -1]]) { const a = at(k, d * 8), b = at(k - .06, d * 17); p.line(...a, ...b, BARK, d > 0 ? 4 : 2, 5); p.ball(...b, 2.6, 2.6, FRESH) }
  // The cut, and the saw that still sticks in it.
  for (let d = -2; d <= 10; d++) { const [x, y] = at(.62, d); p.fill(x - 1, y - 1, 3, 3, FRESH, 4) }
  { const a = at(.62, 3), b = at(.62, 27), h = at(.62, 31); p.line(...a, ...b, IRON, 4, 4); p.line(a[0] + 1, a[1] + 2, b[0] + 1, b[1] + 2, IRON, 2); p.ball(...h, 5, 5, RED); p.ball(...h, 2, 2, INK) }
  p.leaves([[-38, -48, 13], [-26, -58, 14], [-14, -50, 12], [-34, -36, 11], [-22, -42, 14]], LEAF, 21)
  p.edge()
  for (let n = 0; n < 16; n++) p.set(22 + n * 7 % 17, 4 + n * 5 % 11, K(FRESH)[4])  // sawdust
  board(p, 31, -24, SAW)
}
// Bare beams where the boards of the walk are missing, those that are left in a pile, and a rope.
function planks(p) {
  p.fill(-34, -44, 68, 38, '#9a7a4c', 2); for (let n = 0; n < 40; n++) p.set(-32 + n * 17 % 64, -42 + n * 11 % 34, K('#9a7a4c')[1 + n % 3])
  for (const x of [-26, 0, 24]) p.plank(x - 2, -44, 5, 38, DARK, 2)
  for (const [x, y, w] of [[-34, -44, 68], [-34, -36, 68], [-31, -20, 40]]) p.plank(x, y, w, 7, WOOD, 3)
  p.edge(); p.shadow(0, 1, 40, 4)
  for (const x of [-38, 36]) { p.post(x - 3, -22, 6, 24, DARK); p.fill(x - 4, -24, 8, 3, WOOD, 4) }
  for (let x = -35; x <= 33; x++) { const y = -17 + Math.round((1 - (x / 35) ** 2) * 8); p.fill(x, y, 1, 2, CREAM, (x >> 1) % 2 ? 4 : 2) }
  for (const x of [-20, 18]) { const y = -10; p.poly([[x - 3, y], [x + 4, y], [x + 1, y + 7]], RED, 3) }
  for (const [x, y] of [[-29, -3], [-26, -7]]) p.plank(x, y, 30, 5, WOOD, 4)
  p.edge(); board(p, 14, 2, GUST)
}
// A board at the end of the pier, and the rope the boat left behind.
function away(p) {
  board(p, 0, 0, BOAT)
  p.post(-17, -9, 5, 10, DARK); p.fill(-18, -10, 7, 2, IRON, 4); p.line(-13, -5, -7, 1, CREAM, 3, 2); p.ball(-4, 1, 5, 2.4, CREAM, { flat: .4 }); p.ball(-4, 1, 2.4, 1, DARK)
  p.edge()
}
// [paint, size, ground point, foot for sorting]
const THINGS = {
  shut_west: [fallen, [100, 134, 50, 74], [3 * T + 14, 24 * T + 12], 26 * T + 8],
  shut_north: [planks, [100, 66, 50, 52], [32 * T + 12, 5 * T + 20], 5 * T + 20],
  shut_ferry: [away, [54, 50, 27, 44], [48 * T - 10, 33 * T + 22], 33 * T + 6],
}
export function shutRoads(c, objects, ways, near, picture, put, front) {
  for (const way of ways || []) {
    const [paint, size, [x, y], foot] = THINGS[way]
    if (!near(x, y, 110)) continue
    const img = picture(way, () => { const p = new Pix(...size); paint(p); return p })
    front?.(foot, img, x - img.ax, y - img.ay, img.width, img.height)
    objects.push([foot, () => put(c, img, x, y)])
  }
}
