// Pictures of the gear people carry: cells [x, y, colour] in the pixels of the character sheet, y up
// is negative. Hand-held things have their grip in the cells (0..1, 0..1). gear_art.js places them.
export const grid = (rows, x0 = 0, y0 = 0) => rows.flatMap((row, y) => [...row].flatMap((n, x) => n === '.' ? [] : [[x + x0, y + y0, n]]))
// A dark outline like the characters', readable on grass and snow alike.
export function outline(cells, ink) {
  const have = new Set(cells.map(([x, y]) => x + ',' + y)), edge = new Map()
  for (const [x, y] of cells) for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
    const k = (x + i) + ',' + (y + j)
    if (!have.has(k)) edge.set(k, [x + i, y + j, ink])
  }
  return [...edge.values(), ...cells]
}
export const paint = (cells, colors) => cells.map(([x, y, n]) => [x, y, colors[n] || n])
const only = cells => [...new Map(cells.map(c => [c[0] + ',' + c[1], c])).values()]

// Everything long is drawn along one straight line: at 45 degrees seen from front and back, level
// from the side, where it would cover the face. Any other slope is a staircase and looks bent.
// along counts half steps (0.7 pixels) from the hand to the tip, across those from the middle line,
// negative above. look returns a colour or nothing.
const LANES = { 1: [[0, -1], [1, 1]], 2: [[-1, -2], [0, 0], [1, 2]], 3: [[-2, -3], [-1, -2], [0, 0], [1, 2], [2, 3]], 5: [[-3, -5], [-2, -3], [-1, -1], [0, 0], [1, 1], [2, 3], [3, 5]] }
const HALF = Math.SQRT1_2
function straight(from, to, half, level, look) {
  const cells = []
  const add = (x, y, along, across) => { const colour = look(along, across); if (colour) cells.push([x, y, colour]) }
  if (level) for (let x = Math.round(from * HALF); x <= Math.round(to * HALF); x++) for (const [y, across] of LANES[half]) add(x, y, Math.min(to, Math.max(from, Math.round(x / HALF))), across)
  else for (let along = from; along <= to; along++) for (let across = -half; across <= half; across++) if (!((along + across) % 2)) add((along + across) / 2, -(along - across) / 2, along, across)
  return cells
}
// blade: [upper edge, light, middle, dark, lower edge]; wide 1 or 2.
const sword = ({ tip, wide = 2, blade, guard, gem, grip, ink, flames }) => level => outline(only([
  ...straight(4, tip, flames ? 3 : wide, level, (a, b) => {
    const left = tip - a, reach = Math.min(wide + (flames && a % 6 < 2 && left > 4 ? 1 : 0), left)
    if (Math.abs(b) > reach) return null
    return left < 2 ? blade[0] : b < -1 ? blade[0] : b < 0 ? blade[1] : b === 0 ? (a < tip - 5 ? blade[3] : blade[1]) : b === 1 ? blade[2] : blade[4]
  }),
  ...straight(2, 3, 5, level, (a, b) => b === 0 ? gem : b < 0 ? guard[0] : guard[1]),
  ...straight(-3, 1, 1, level, a => grip[a & 1]),
  ...straight(-5, -4, 1, level, (a, b) => b > 0 ? guard[1] : gem),
]), ink)
// A shaft with a head on its end, the middle of the head on the line.
const pole = ({ from = -4, to, shaft, head, colors, ink }) => level => {
  const [x, y] = level ? [Math.round(to * HALF), .5] : [to / 2, -to / 2]
  return outline(only([...straight(from, to, 1, level, (a, b) => shaft[b > 0 ? 1 : 0]), ...paint(grid(head, Math.round(x - (head[0].length - 1) / 2), Math.round(y - (head.length - 1) / 2)), colors)]), ink)
}
const STAR = ['...1...', '..121..', '1112333', '.12223.', '..223..', '.12.23.', '.3...3.']

export const ART = {
  __proto__: null,
  silver_sword: sword({ tip: 23, blade: ['#ffffff', '#d5ecfa', '#a5c9e6', '#8fb4d8', '#6f96c4'], guard: ['#ffe48a', '#d9982f'], gem: '#e8405a', grip: ['#8a4b43', '#5c2f34'], ink: '#26283f' }),
  flame_sword: sword({ tip: 26, flames: true, blade: ['#fff0a0', '#ffc548', '#f5823a', '#fff6c8', '#cf4334'], guard: ['#6d3a56', '#472443'], gem: '#ffd65a', grip: ['#593049', '#3a1d33'], ink: '#4a1a26' }),
  shadow_dagger: sword({ tip: 14, wide: 1, blade: ['#e9e4ff', '#c4b8f2', '#8474c4', '#a596e2', '#5d4f9c'], guard: ['#c8323f', '#8a2030'], gem: '#ff7a7a', grip: ['#3a3a52', '#26263a'], ink: '#1f1c33' }),
  star_wand: pole({ to: 12, shaft: ['#ffd6ee', '#dd8cc4'], head: STAR, colors: ['', '#fff6bd', '#ffd84f', '#eda12c'], ink: '#6b3a63' }),
  crystal_staff: pole({
    from: -8, to: 15, shaft: ['#b98a62', '#80573d'], ink: '#2b3558',
    head: ['....1....', '...113...', '..11233..', 'y.11223.y', 'yy12233yy', '.y12233y.', '.yy223yy.', '..yyyyy..'],
    colors: { 1: '#e9fbff', 2: '#8fdcf6', 3: '#4fa3dc', y: '#f3c65c' },
  }),
  candy_hammer: pole({
    from: -5, to: 14, shaft: ['#fff6ee', '#f28aa6'], ink: '#6b2f4c',
    head: ['..112211..', '.11223311.', '1122332211', '1223311223', '2233112233', '2331122332', '.31122332.', '..122332..'],
    colors: { 1: '#fff3f6', 2: '#ff9dbd', 3: '#e8587f' },
  }),
  // The string is a single line without an outline, with a gap to the wood.
  long_bow: () => [...Array.from({ length: 11 }, (_, n) => [-4, n - 5, '#f4f0dc']),
    ...outline(paint(grid(['yy....', '.112..', '..112.', '...112', '....12', '....33', '....33', '....33', '....12', '...112', '..112.', '.112..', 'yy....'], -4, -6), { 1: '#8fc85e', 2: '#4d8a42', 3: '#a8693c', y: '#ffe08a' }), '#24402c')],
  bouquet: () => outline(paint(grid(['..pp.yy..', '.pwpyoyb.', '.gppgybwb', 'vvgrrg.b.', 'vwvrwrgg.', '.vgcrgc..', '..ccccc..', '...ccc...', '...kkk...', '...ccc...', '..cc.cc..'], -4, -8),
    { p: '#ff9dc0', w: '#ffffff', y: '#ffe06a', o: '#f29a38', b: '#8fb8ff', g: '#5fa862', v: '#c39cf0', r: '#f2606e', c: '#fff1dc', k: '#e8587f' }), '#4a3350'),
  // An open parasol: its canopy stands behind the head.
  petal_parasol: () => outline(only([...Array.from({ length: 22 }, (_, n) => [0, n - 19, n & 1 ? '#c98d5a' : '#a86c42']),
    ...paint(grid(['..........y..........', '........ppwpp........', '.....ppppwwwpppp.....', '...pppqppwwwppqppp...', '..pppqpppwwwpppqppp..', '.pppqppppwwwppppqppp.', '.ppqpppwpwwwpwpppqpp.', 'pppqppppwwwwwppppqppp', 'qqqqqqqqqqqqqqqqqqqqq', '.qw..qw..qwq..wq..wq.'], -10, -28),
      { p: '#ffb0c6', q: '#ee7f9f', w: '#fff3f2', y: '#ffd76a' })]), '#7a3a58'),
  round_shield: () => outline(paint(grid(['..111..', '.15251.', '1523251', '1234321', '1623261', '.16261.', '..111..'], -3, -3),
    ['', '#aab4bd', '#a9743f', '#737f8c', '#f1f5f6', '#d9a566', '#8b5a31']), '#37241d'),
  crest_shield: () => outline(paint(grid(['1111115', '1325441', '1225461', '1225441', '1555551', '1445221', '.14522.', '..155..'], -3, -4),
    ['', '#f0c154', '#3b74c4', '#7db4f2', '#f4f7fb', '#c98a2b', '#dc4d57']), '#24294a'),
  petal_shield: () => outline(paint(grid(['..22.22..', '.2332332.', '233434332', '.23454332', '223555322', '233454332', '.2334332.', '.23.2.32.', '..2...2..'], -4, -4),
    ['', '', '#e8688a', '#ffb3c8', '#fff0f2', '#ffd65a']), '#7a2f50'),
  spell_book: () => outline(paint(grid(['.bbbbbb.', 'byBBBByb', 'bBByyBBb', 'bByyyyBb', 'bBByyBBb', 'byBBBByb', '.bbbbbbw', '..wwwwww'], -4, -4), { b: '#7a5bd0', B: '#5a3fae', y: '#ffd76a', w: '#fff6e2' }), '#2c1f54'),
  firefly_lantern: () => outline(paint(grid(['..kk..', '.k..k.', '.kkkk.', 'kyyyyk', 'yywwyy', 'ywwwwy', 'yywwyy', 'kyyyyk', '.kkkk.', '..rr..'], -3, -1), { k: '#8a5a34', y: '#ffd35c', w: '#fffbd8', r: '#e0633f' }), '#3f2a24'),
}
// Drawn behind the body, in every view.
export const BEHIND = new Set(['petal_parasol'])
// Shields show their back from behind; a book and a lantern look the same from everywhere.
export const TWO_SIDED = new Set(['spell_book', 'firefly_lantern'])

// Only the right wing, spreading right; the left is mirrored.
export const WINGS = {
  __proto__: null,
  angel_wings: { ink: '#5f7698', colors: ['', '#ffffff', '#e4eff8', '#a9c4dd', '#ffe6a8'], rows: [
    '...........1111.', '........11111111', '.....11111111111', '...1111111111112', '.111111111111112', '1111113111311132',
    '4111132113211322', '4411322132213222', '.443221322132223', '..33221322132223', '....321322132223', '......1322132223',
    '.......332132223', '.........3322223', '...........32223', '............333.'] },
  fairy_wings: { ink: '#6a4590', colors: ['', '#d778df', '#f7b8f1', '#a9dcfb', '#fff6c4', '#6fb7ec', '#dcf6ff'], rows: [
    '........11111...', '......112222211.', '....11222332221.', '...1122334433221', '..11223344433221', '.112223344332221', '.11222233332221.', '1122222222221...',
    '.115555511111...', '..15566655511...', '...1566446651...', '...1566446651...', '....156666551...', '.....1555551....', '......11111.....'] },
  bat_wings: { ink: '#221433', colors: ['', '#c79be6', '#8253a6', '#5c3a7c'], rows: [
    '............11..', '..........11221.', '........1122221.', '......112212221.', '....11222122221.', '..11222212222212',
    '1122222122222212', '2222221222222213', '3222221222222213', '.332221222222213', '...3321322223213', '.....31.3223.313',
    '......1..33...13', '...............3'] },
  leaf_wings: { ink: '#23482f', colors: ['', '#e2f7a0', '#a4dd74', '#5fae58', '#3c7a44'], rows: [
    '..........33333.', '.......333222213', '.....33222221223', '...3322222112233', '..3222221122233.', '.322211122222333', '3221122222223334', '112222222333344.',
    '.33333333344....', '..32222223......', '..321112223.....', '...32221122333..', '....332221122233', '......3332221123', '.........333333.'] },
  dragon_wings: { ink: '#4a1a26', colors: ['', '#ffb56a', '#e8663f', '#b23a3a', '#ffe08a'], rows: [
    '........4.......', '.......4224.....', '......42222444..', '....4422122222.4', '..44221222122222', '4422122221222212', '2221222212222122', '2212222122221222',
    '.312222132221232', '..31223.3221.323', '...3233..323..33', '....33...33....3', '.....3....3.....'] },
}
// [outline, dark, middle, light, hem, sparkle]
export const CAPES = {
  __proto__: null,
  red_cape: ['#5a1f30', '#96293f', '#c63f52', '#ec7279', '#f3c65c'],
  star_cape: ['#191c44', '#272c68', '#38408c', '#5a66bc', '#c9b0ff', '#ffe68a'],
}
// Worn on the back like a cape, but stiff: [front, side, back] with their places.
export const PACKS = {
  __proto__: null,
  bear_pack: {
    ink: '#4a2c22', colors: { b: '#c98a54', B: '#a26738', l: '#e8b57e', k: '#2e2028', w: '#fff0dc', r: '#e8586a' },
    front: [['b......b', 'b......b', 'B......B'], -4, -10],
    side: [['.bb.......', 'bllb......', 'bbbbbb....', 'bbbkbbb...', 'wwkbbbb...', 'wwwbbbB...', 'bbbbbbB...', '.rrrBB....'], -11, -13],
    back: [['.bb....bb.', 'bllb..bllb', 'bbbbbbbbbb', 'bbkbbbbkbb', 'bbbwwwwbbB', 'bbwwkkwwbB', '.bbwwwwbB.', '..rrrrrr..'], -5, -13],
  },
  quiver: {
    ink: '#2f2a22', colors: { b: '#4aa08c', B: '#2f7468', y: '#ffd76a', w: '#f6f6f0', g: '#8fd06c', r: '#ef6a5a', s: '#d8c49a' },
    front: [['.w.r.', 'wwrrg', '.s.sg', '.bbb.', '.yyy.'], 6, -14],
    side: [['.w.r.g.', 'wwrrgg.', '.s.s.s.', '.bbbbb.', '..yyyyy', '..bbbbB', '...bbbB', '...bbbB', '....yyy', '....bB.'], -10, -18],
    back: [['...w.r.g', '..wwrrgg', '...s.s.s', '...bbbbb', '..yyyyy.', '..bbbbB.', '.bbbbB..', '.bbbB...', 'yyyy....', 'bbB.....'], -3, -18],
  },
}

// ---- Headgear ----
// (0,0) is the middle of the top row of the head.
export const HEADS = {
  __proto__: null,
  gold_crown: () => outline(paint(grid(['3..1..3', '1.121.1', '1121211', '2242422', '3333333'], -4, -4), ['', '#fff0a8', '#ffcf4e', '#d18f2b', '#ec4f69']), '#7a4a1f'),
  flower_crown: () => [...paint(grid(['..11..22..11..', '.1331.24.1331.', '51111522511115', '.5.55.55.55.5.'], -7, -1), ['', '#ff9cc0', '#ffd257', '#fff3a8', '#fff8d8', '#4f8f57'])],
  maple_crown: () => outline(paint(grid(['......1......', '..1..121..1..', '.121132311121', '..1231113321.', '...44444444..'], -7, -4), ['', '#f0683c', '#ffb14c', '#ffe08a', '#a5672f']), '#7a2a22'),
  // Glasses are placed by the eyes: (0,0) is the middle, two rows above them.
  heart_glasses: () => paint(grid(['.11.11.11.11.', '1321221321221', '1222221222221', '.12221.12221.', '..121...121..'], -7), ['', '#a82f5c', '#ff8fb4', '#ffffff']),
  fox_ears: () => outline(paint(grid(['.1..........1.', '.11........11.', '1331......1331', '13331....13331', '112221..122211'], -7, -4), ['', '#f39a3e', '#c96a24', '#fff0dc']), '#5a2f22'),
  angel_halo: () => outline(paint(grid(['..111111..', '1122222211', '12......21', '1122222211', '..333333..'], -5, -7), ['', '#fff6bd', '#ffe06a', '#e8ac3a']), '#a8742c'),
  star_pins: () => outline(paint(grid(['..1.......', '.121......', '11211..1..', '.121..121.', '1...1..1..'], -7, 2), ['', '#ffd65a', '#fff6c4']), '#a86a22'),
  antlers: () => outline(paint(grid(['1..1......1..1', '11.1......1.11', '.111......111.', '..12.1..1.21..', '...2211.1122..', '....22..22....'], -7, -6), ['', '#d9a566', '#a87442']), '#4f3324'),
  sailor_hat: () => outline(paint(grid(['....11111111....', '..111111111122..', '.11111111111122.', '3333333333333333', '.44444444444444.'], -8, -4), ['', '#ffffff', '#d3e0ee', '#3f63b8', '#2c458a']), '#26305a'),
}
// From the side, looking right.
export const HEADS_SIDE = {
  __proto__: null,
  heart_glasses: () => paint(grid(['.....11.11.', '....1321221', '11111222221', '.....12221.', '......121..'], -4), ['', '#a82f5c', '#ff8fb4', '#ffffff']),
  fox_ears: () => outline(paint(grid(['.1....', '.11...', '1331..', '13331.', '112221'], -4, -4), ['', '#f39a3e', '#c96a24', '#fff0dc']), '#5a2f22'),
  antlers: () => outline(paint(grid(['1..1..', '11.1..', '.111.1', '..12.1', '...211', '...22.'], -5, -6), ['', '#d9a566', '#a87442']), '#4f3324'),
}
// Sits in the hair or above it, so hair and hat stay as they are.
export const LIGHT_HEADS = new Set(['heart_glasses', 'fox_ears', 'angel_halo', 'star_pins'])
// Rows from the feet for things placed by the face, not by the top of the head. Hidden from behind.
export const ON_FACE = { __proto__: null, heart_glasses: -17, star_pins: -23 }
