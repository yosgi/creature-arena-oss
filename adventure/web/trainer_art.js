// Pixel art of people: round heads, large eyes, thick outlines, and a fluttering scarf for every
// hero. Drawn entirely in code. A sheet has 24 columns x 2 rows of 36x32: column = direction
// (right, up, left, down) x 6 frames; the first row breathes, the second walks. x is 0 at the
// centre line (-18..17), y the row in the cell (0..31) with the feet at 31. Hands use the same
// table as gear_art.js, so sword and shield are always held. Left is the mirror image of right.
import { drawHat, handAt } from './gear_art.js'
import { HAIR } from './hair_art.js'
import { COSTUMES, HOODS } from './outfit_art.js'
import { FOLK_LOOKS } from './tide_folk_looks.js'
import { FOLK_LOOKS as LAKE_LOOKS } from './lake_folk_looks.js'
import { FOLK_LOOKS as MAPLE_LOOKS } from './maps/maple_bridge_looks.js'

export const INK = '#2a2338'
// Width of a cell, wide enough for pigtails, ears and tails, and of a sheet.
export const CELL = 36, SHEET = 24 * CELL
const RIGHT = 0, UP = 1, LEFT = 2, DOWN = 3
const shades = new Map()
const shade = (hex, k) => {
  const key = hex + k
  if (!shades.has(key)) shades.set(key, mixed(hex, k))
  return shades.get(key)
}
const mixed = (hex, k) => '#' + [1, 3, 5].map(i => {
  const v = parseInt(hex.slice(i, i + 2), 16)
  return Math.round(k < 0 ? v * (1 + k) : v + (255 - v) * k).toString(16).padStart(2, '0')
}).join('')

// ---- What everyone looks like ----
// 0-7 are the players' choices (all with scarves), from 8 on residents. ribbon ties the hair,
// streak is a lock of another colour.
const WEAR = { boot: '#5b3b35', belt: '#4a3230', accent: '#fff1c6' }
// Faces: round, oval, heart (pointed chin), slim, firm (strong jaw); see FACES.
const someone = (face, style, hat, skin, hair, eye, top, bottom, extra = {}) => ({ ...WEAR, face, style, hat, skin, hair, eye, top, bottom, ...extra })
export const PEOPLE = [
  someone('round', 'tousled', 'goggles', '#ffd3ae', '#96543c', '#c26a2c', ['#a93a40', '#e2524a', '#ff8462'], ['#33406a', '#4a5d92'], { scarf: '#ffc94f' }),
  someone('oval', 'puffs', 'blossom', '#d99a74', '#6d3f52', '#2fa99c', ['#1f7a7c', '#33aa9f', '#74dcc2'], ['#46527c', '#6374a6'], { scarf: '#ff8f6b', ribbon: '#ffc65c' }),
  someone('slim', 'swept', 'phones', '#ffdcc0', '#3f66b4', '#3f86ee', ['#3459b0', '#4f83e2', '#8fc3ff'], ['#35384f', '#4d5270'], { scarf: '#f4f1e6' }),
  someone('heart', 'twintails', null, '#ffd9bd', '#f59a52', '#d4567e', ['#a03f68', '#dc6390', '#ff9dbb'], ['#70405e', '#93557a'], { scarf: '#8fdcc0', ribbon: '#e8577f' }),
  someone('firm', 'flame', null, '#ffd3ae', '#7fa044', '#5a9a34', ['#6d5080', '#9a72ab', '#c39ccf'], ['#4b5338', '#6a7550'], { scarf: '#f3b04d', ribbon: '#e0633f' }),
  someone('heart', 'ponytail', 'star_pin', '#ffd3ae', '#b9763e', '#a85f28', ['#96476c', '#c4648a', '#ea93ae'], ['#8a4c38', '#b9704e'], { scarf: '#7fc6d8', ribbon: '#4aa9c4' }),
  someone('round', 'curtain', null, '#f0bf98', '#4c4d66', '#6a6ad0', ['#59607e', '#a9a6c6', '#dcd8ea'], ['#383b4e', '#53586f'], { scarf: '#d8545c', ribbon: '#d8545c', streak: '#dfe4f4' }),
  someone('oval', 'plaits', 'beanie', '#ffd9bd', '#b4553c', '#a34a34', ['#8a2f42', '#bd4552', '#e27a78'], ['#4f566f', '#737f9c'], { scarf: '#f1e4c4', ribbon: '#f3b04d' }),
  someone('oval', 'neat', 'glasses', '#ffdcc0', '#e6dccb', '#5a6a86', ['#b9c2b4', '#ecedd6', '#fffbea'], ['#5f6a78', '#828e9c']),
  someone('round', 'neat', 'bun', '#ffd3ae', '#cbbfc6', '#5a5571', ['#346067', '#4f8a88', '#79b2aa'], ['#5a5571', '#77719a']),
  someone('firm', 'neat', 'conductor', '#ffd3ae', '#7d4038', '#5a3a34', ['#183e53', '#255875', '#3f7ea0'], ['#25334c', '#3a4c6c'], { accent: '#ffca59' }),
  someone('slim', 'bob', 'bow', '#ffd9bd', '#a8663e', '#5a7a4a', ['#315f43', '#4f9168', '#83c28e'], ['#315648', '#47745f']),
  someone('heart', 'spiky', 'mail', '#ffd3ae', '#7a8048', '#4a6a5a', ['#245f6f', '#3a8c9a', '#74bfc4'], ['#29505e', '#3f7280']),
  someone('slim', 'long', 'bun', '#ffd3ae', '#a97a50', '#7a4a5a', ['#744059', '#a4647f', '#cf93a6'], ['#7d4a3a', '#a86c50']),
  someone('slim', 'neat', 'glasses', '#eec3a0', '#2c2d3a', '#c8434a', ['#20212c', '#31323f', '#4b4c5e'], ['#1b1c26', '#2a2b38'], { accent: '#c8434a' }),
  someone('heart', 'neat', 'conductor', '#f0c6a6', '#4a3440', '#765f89', ['#201f2c', '#34324a', '#524f70'], ['#1a1a26', '#2a2938'], { accent: '#a58ac0' }),
  // Haiyin, Asui, Xiaosui, her brother Doubao and old Mubo.
  someone('oval', 'long', null, '#f0bf98', '#3f8f9c', '#2f9aa6', ['#2c5f7e', '#4a93b4', '#a4dfe6'], ['#2f4a66', '#466a8c'], { scarf: '#e9f4ee' }),
  someone('round', 'bob', 'toque', '#ffd9bd', '#9a5c40', '#b0603a', ['#8a2f42', '#bd4552', '#e27a78'], ['#4f566f', '#737f9c'], { scarf: '#f1e4c4' }),
  someone('heart', 'long', 'bow', '#ffd3ae', '#b0784a', '#a8682e', ['#96476c', '#c4648a', '#ea93ae'], ['#8a4c38', '#b9704e'], { scarf: '#7fc6d8' }),
  someone('round', 'spiky', null, '#ffd9bd', '#f0985a', '#c4683a', ['#a8641f', '#eba753', '#ffd48a'], ['#46627c', '#6386a6'], { scarf: '#8fdcc0' }),
  someone('firm', 'neat', 'beanie', '#f0bf98', '#cfc8c2', '#5a6a86', ['#4f4a5e', '#7d768e', '#b3abc0'], ['#383b4e', '#53586f'], { scarf: '#a5523f', ribbon: '#8a9a5a' }),
  // Xiaopeng of the wind gym, with hair like the wool of a Flaaffy, and Xiaomang with the paper parasol.
  someone('round', 'tousled', null, '#ffd9bd', '#ee9fb4', '#a8567a', ['#96692a', '#dba63f', '#f8d985'], ['#3f6a72', '#5b909a'], { scarf: '#c8ecf2' }),
  someone('slim', 'bob', null, '#f0c6a6', '#4d4270', '#7c5cae', ['#59467c', '#8871b0', '#bba6da'], ['#3a3d52', '#555a74'], { accent: '#f2d49a', boot: '#4a3a4e' }),
]
// ---- Outfits ----
// Keys match shop.OUTFITS on the server. Hats are drawn by drawHat in gear_art.js.
export const OUTFIT_LOOKS = {
  trainer: { hat: 'visor', top0: 'a42c3a', top1: 'd8434a', top2: 'f2564c', bottom0: '2c3b62', bottom1: '3c5288', accent0: 'e9e3d4', accent1: 'ffffff' },
  fisher: { hat: 'bucket', top0: 'c2841a', top1: 'e6b229', top2: 'ffd84a', bottom0: '28465a', bottom1: '386076', accent0: 'fff09a', accent1: 'fff8cf' },
  baker: { hat: 'toque', top0: 'bdb6aa', top1: 'e6e1d6', top2: 'fbf8f0', bottom0: '664636', bottom1: '7d5d48', accent0: 'e0a249', accent1: 'f4c67c' },
  wizard: { hat: 'wizard', top0: '35225a', top1: '52358a', top2: '7550b4', bottom0: '2a1c45', bottom1: '3a2862', accent0: 'f5c94a', accent1: 'fff0a6' },
  explorer: { hat: 'pith', top0: '857042', top1: 'ad9459', top2: 'cbb27a', bottom0: '5a472c', bottom1: '725e3b', accent0: '5c874a', accent1: '7fac5f' },
  knight: { hat: null, top0: '6f7c93', top1: 'a9b6c8', top2: 'eef4fb', bottom0: '474e62', bottom1: '67708a', accent0: 'c43f3a', accent1: 'e8665a', armor: { trim: '#f2b63f', plume: '#e2423f' } },
  festival: { hat: 'flower', top0: '212d66', top1: '314597', top2: '4b66c2', bottom0: '212d66', bottom1: '314597', accent0: 'ee7aa0', accent1: 'ffc2d6' },
}
Object.assign(OUTFIT_LOOKS, {
  rose_dress: {hat:'flower', top0:'923e65',top1:'dc6793',top2:'f5a7c2',bottom0:'923e65',bottom1:'dc6793',accent0:'fff1dc',accent1:'fff7eb',skirt:['#923e65','#e77fa5','#fff1dc']},
  blue_dress: {hat:'bow',top0:'364985',top1:'5884c8',top2:'a4d3ef',bottom0:'364985',bottom1:'5884c8',accent0:'cce6ff',accent1:'f5fbff',skirt:['#263d72','#70a1e0','#d9f1ff']},
  green_dress: {hat:'flower',top0:'36634c',top1:'6a9e65',top2:'bada8a',bottom0:'36634c',bottom1:'6a9e65',accent0:'e5ed9d',accent1:'f5f2b2',skirt:['#396449','#83ae6b','#dced9c']},
  purple_dress: {hat:'bow',top0:'55336b',top1:'8b61ac',top2:'c6a2de',bottom0:'55336b',bottom1:'8b61ac',accent0:'f0b7e2',accent1:'fff0f5',skirt:['#4e315e','#9e71bc','#efd1ed']},
  gold_armor: {hat:null,top0:'a8641f',top1:'e6a637',top2:'ffe39a',bottom0:'6e3b22',bottom1:'955630',accent0:'9f4147',accent1:'ed7867',armor:{trim:'#b8323f',plume:'#7a5bd0'}},
})
// Worn by the people of Maple Bridge and never sold: lab coats, suits, uniforms, aprons.
Object.assign(OUTFIT_LOOKS, {
  labcoat: {hat:'glasses',top0:'b7c9cd',top1:'e6f1f1',top2:'ffffff',bottom0:'4a6a72',bottom1:'5f838b',accent0:'57b79c',accent1:'8fe0c8'},
  suit: {hat:'none',top0:'2f5a62',top1:'3f7680',top2:'5a98a0',bottom0:'2a3f48',bottom1:'38525c',accent0:'e8f4f2',accent1:'ffffff'},
  conductor: {hat:'conductor',top0:'23344f',top1:'31507a',top2:'4a74a6',bottom0:'23344f',bottom1:'2c4266',accent0:'ffca59',accent1:'ffe89d'},
  granny: {hat:'bun',top0:'7a4a6a',top1:'a8688e',top2:'c98aac',bottom0:'5a3a52',bottom1:'74506a',accent0:'fff6e4',accent1:'ffffff'},
  grandpa: {hat:'beret',top0:'6a4a32',top1:'8f6a48',top2:'b08a62',bottom0:'4a4038',bottom1:'62564a',accent0:'d9b06a',accent1:'f0d9a8'},
})
Object.assign(OUTFIT_LOOKS, COSTUMES, FOLK_LOOKS, LAKE_LOOKS, MAPLE_LOOKS)
// Grandparents wear their own hair whoever plays them.
Object.assign(OUTFIT_LOOKS.granny, { own: { style: 'neat', hair: '#cbbfc6' } })
Object.assign(OUTFIT_LOOKS.grandpa, { own: { style: 'neat', hair: '#d8d0c8' } })
const hex = c => '#' + c
/* Person look wearing an outfit (an entry of OUTFIT_LOOKS); bare takes the hat off for other
   headgear. */
export function lookOf(look, outfit = null, bare = false) {
  const who = PEOPLE[look]
  if (!outfit) return { ...who, bare, hat: bare ? null : who.hat }
  const top = [outfit.top0, outfit.top1, outfit.top2].map(hex), bottom = [outfit.bottom0, outfit.bottom1].map(hex)
  const { own, boot = who.boot, pal, hood, hoodPal, bits, chest, gown, mantle, mask, metal, wideSleeves, bareArms } = outfit
  return {
    ...who, ...own, top, bottom, accent: hex(outfit.accent1), bare, hat: bare ? null : outfit.hat, skirt: outfit.skirt, armor: outfit.armor, boot,
    pal, hood, hoodPal, bits, chest, gown, mantle, mask, metal, wideSleeves, bareArms, scarf: outfit.noScarf ? null : who.scarf,
  }
}

// A cell with a margin of 12 on every side; what lies outside is not copied. Indexed by number for
// speed: entering Maple Bridge paints many outfits at once.
const WIDE = 48, TALL = 56, at = (x, y) => (y + 12) * WIDE + x + 24
class Pixels {
  // down: how much lower everything is painted from now on (see LOW).
  constructor() { this.dots = new Array(WIDE * TALL).fill(''); this.down = 0 }
  set(x, y, c) { this.dots[at(x, y + this.down)] = c }
  is(x, y, c) { return this.dots[at(x, y + this.down)] === c }
  has(x, y) { return this.dots[at(x, y + this.down)] !== '' }
  // A part: a thick outline first, then the fill. Later parts cover earlier ones, which leaves a
  // line at the seam.
  part(cells, ink = INK) {
    if (ink) for (const [x, y] of cells) { const n = at(x, y + this.down); this.dots[n + 1] = this.dots[n - 1] = this.dots[n + WIDE] = this.dots[n - WIDE] = ink }
    for (const [x, y, c] of cells) this.dots[at(x, y + this.down)] = c
  }
}
const grid = (rows, x0, y0, colors) => rows.flatMap((row, y) => [...row].flatMap((n, x) => n === '.' ? [] : [[x + x0, y + y0, colors[n] || n]]))
const box = (x, y, w, h, c) => Array.from({ length: w * h }, (_, n) => [x + n % w, y + (n / w | 0), typeof c === 'function' ? c(n % w, n / w | 0) : c])

// ---- Head ----
// Face shapes, the lower six rows (7-12): eyes to row 9, the mouth in 10, the tip of the chin in 12.
// front: width of each row, a curve that closes faster towards the chin. side: first and last x of
// each row, looking right: brow, eyes, the tip of the nose in row 9, lips, chin. Behind the jaw the
// neck is part of the picture (NECK), in shade, so that the jaw has a line of its own.
export const FACES = {
  round: { front: [14, 14, 14, 12, 10, 6], side: [[-7, 5], [-6, 5], [-4, 6], [-4, 5], [-4, 5], [-3, 3]] },
  oval: { front: [14, 14, 14, 12, 8, 4], side: [[-7, 5], [-6, 5], [-4, 6], [-4, 5], [-4, 5], [-3, 4]] },
  heart: { front: [14, 14, 12, 10, 8, 4], side: [[-7, 5], [-6, 5], [-4, 6], [-4, 5], [-3, 4], [-3, 3]] },
  slim: { front: [14, 12, 12, 12, 10, 4], side: [[-7, 5], [-6, 5], [-4, 6], [-4, 5], [-3, 4], [-2, 4]] },
  firm: { front: [14, 14, 12, 10, 10, 6], side: [[-7, 5], [-6, 6], [-4, 6], [-4, 5], [-4, 5], [-3, 5]] },
}
const NECK = { 10: -3, 11: -2, 12: -1 }  // the last x of the neck in the rows of the jaw, from the side
const rowOf = (from, to) => Array.from({ length: 14 }, (_, n) => n < from + 7 || n > to + 7 ? '.' : 's').join('')
const CROWN = ['...ssssssss...', '.ssssssssssss.', ...Array(5).fill('ssssssssssssss')]
const SKULLS = Object.fromEntries(Object.entries(FACES).map(([name, { front, side }]) => {
  const rows = { front: front.map(w => rowOf(-w / 2, w / 2 - 1)), side: side.map(([a, b]) => rowOf(a, b)) }
  // Shade below, on the side away from the light: the back from the side, the right from the front.
  for (const n of [3, 4]) rows.front[n] = rows.front[n].replace(/s(\.*)$/, 't$1')
  rows.front[5] = rows.front[5].replace(/s(\.*)$/, 't$1')
  for (const n in NECK) rows.side[n - 7] = [...rows.side[n - 7]].map((c, x) => c === 's' && x - 7 <= NECK[n] ? 'n' : c).join('')
  return [name, { front: [...CROWN, ...rows.front], side: [...CROWN, ...rows.side] }]
}))
// Helmets cover hair and ears and leave the face. L light, m middle, D dark, g gold trim, G its
// shade, o visor slit, r/R plume.
const HELM = {
  front: ['......rRR.......', '.....rrrRR......', '.....rrrRR......', '....gggggggg....', '..LLLLmgGmmmDD..', '.LLLLLmgGmmmmDD.', 'LLLLmmmgGmmmmmDD', 'LLLmmmmgGmmmmmDD', 'gggggggggggggggG', 'LLoooooooooooomD', 'LLo..........omD', 'LLm..........mmD', 'LLm..........mmD', 'LmmL........LmDD', '.mmmL......LmDD.', '..mmmm....mmDD..'],
  side: ['..rrrRR.........', '.rrrrrRRR.......', 'rrRR.rrRRR......', 'rR..gggggggg....', '.LLLLLLmmmmmmD..', 'LLLLLLmmmmmmmmD.', 'LLLLmmmmmmmmmmDD', 'LLLmmmmmmmmmmmmD', 'gggggggggggggggG', 'LLmmmmmmoooooooo', 'LLmmgGmmo.......', 'LmmmGGmmL.......', 'LmmmmmmmL.......', 'DmmmmmmmmL......', '.DDmmmmmmmmL....', '...DDDDmmmmm....'],
  back: ['......RRr.......', '.....RRrrr......', '.....RRrrr......', '....ggRrrggg....', '..LLLLRrrmmmDD..', '.LLLLLRrrmmmmDD.', 'LLLLmmRrrmmmmmDD', 'LLLmmmRRrmmmmmDD', 'gggggggRgggggggG', 'LLmmmmmmmmmmmmDD', 'LLmmmmmmmmmmmmDD', 'LmmmmmmmmmmmmmDD', 'LmmmmmmmmmmmmDDD', 'DmmmmmmmmmmmmDDD', '.DmmDmmmDmmmDDD.', '..DDDDDDDDDDDD..'],
}
const hairColors = s => ({ H: shade(s.hair, .22), h: s.hair, d: shade(s.hair, -.28), w: s.streak || s.hair, r: s.ribbon || s.accent, R: shade(s.ribbon || s.accent, -.28), g: '#8ed45c', G: '#4c9440' })
// Under a hat or other headgear hair lies flat: nothing above the crown, and nothing beside it as
// far down as a brim reaches.
const capped = s => s.bare || s.hat && !LOOSE.has(s.hat) || s.bits?.front?.some(b => b.cap)
const DOME = [[-5, 4], [-7, 5], [-7, 6]]
const LOOSE = new Set(['goggles', 'blossom', 'phones', 'star_pin', 'glasses', 'none', 'flower'])
function locksOf(s, view, top, colors, air = 0) {
  const { x0 = -8, y0 = -1, [view]: rows } = HAIR[s.style]
  const cells = grid(rows, x0, top + y0, colors)
  const shape = capped(s) ? cells.filter(([x, y]) => { const [from, to] = DOME[y - top] || [-8, 7]; return y >= top && (y > top + 4 || x >= from && x <= to) }) : cells
  // Loose ends lag behind the steps: they lift backwards from the side, spread and drop otherwise.
  if (!air) return shape
  const ends = shape.filter(([x, y]) => y > top + 4 && (view === 'side' ? x < -4 : Math.abs(x + .5) > 6))
  return [...shape, ...ends.map(([x, y, c]) => view === 'side' ? [x - 1, y, c] : [x + (x < 0 ? -1 : 1), y, c])]
}
/* Parts of hair and costume: ponytails, ears, tails. over picks those in front of the head. */
function bitsOf(p, s, view, top, over, sway, walking) {
  const draw = (list, colors) => {
    for (const { x, y, rows, swing = 0, over: front = false, hat, at: origin, when, ink } of list?.[view] || []) {
      if (front !== over || hat && s.bare || when && when !== (walking ? 'walk' : 'idle')) continue
      const y0 = origin === 'body' ? top + 12 : top
      p.part(rows.flatMap((row, n) => grid([row], x + Math.round(swing * sway * n / rows.length), y0 + y + n, colors)), colors[ink])
    }
  }
  if (!s.armor && !s.hood || s.bare) draw(HAIR[s.style].bits, hairColors(s))
  draw(s.bits, { ...hairColors(s), ...s.pal, s: s.skin, t: shade(s.skin, -.16), T: shade(s.skin, -.45) })
}
const onChin = (s, view, x) => !['.', undefined].includes((SKULLS[s.face] || SKULLS.oval)[view][12][x + 7])
function head(p, s, view, top, air, bow = false) {
  const skin = { s: s.skin, t: shade(s.skin, -.16), n: shade(s.skin, -.24) }, hair = hairColors(s), helm = s.armor
  const metal = helm && { L: s.top[2], m: s.top[1], D: s.top[0], o: shade(s.top[0], -.45), g: helm.trim, G: shade(helm.trim, -.3), r: helm.plume, R: shade(helm.plume, -.28) }
  const hood = s.hood && !s.bare && HOODS[s.hood]
  const cover = s.bare ? null : helm ? HELM[view] : hood?.[view]
  const plate = helm ? metal : hood && { ...hair, ...s.pal, L: s.hoodPal[0], m: s.hoodPal[1], D: s.hoodPal[2], g: s.hoodPal[3] }, lift = helm ? 4 : 2
  if (view === 'back') return p.part(cover ? grid(cover, -8, top - lift, plate) : locksOf(s, view, top, hair, air))
  // Every helmet has the same opening, cut for the round face, and closes under the mouth.
  const name = cover ? 'round' : FACES[s.face] ? s.face : 'oval', face = FACES[name], wide = face.front[3] / 2
  p.part(grid(SKULLS[name][view].slice(0, cover ? 12 : 13), -7, top, skin))
  // Eyes are two wide and three high: a dark lid, then the person's own colour with a highlight.
  // Bowed over something: the lids are down, and only a line of the eye shows.
  const eye = bow ? (x, y) => { p.set(x, y + 1, skin.t); p.set(x + 1, y + 1, skin.t); p.set(x, y + 2, INK); p.set(x + 1, y + 2, INK) }
    : (x, y) => { p.set(x, y, INK); p.set(x + 1, y, INK); p.set(x, y + 1, '#ffffff'); p.set(x + 1, y + 1, shade(s.eye, -.45)); p.set(x, y + 2, shade(s.eye, -.12)); p.set(x + 1, y + 2, shade(s.eye, .18)) }
  const tint = (r, g, b) => '#' + [r, g, b].map((k, i) => Math.round(parseInt(s.skin.slice(1 + i * 2, 3 + i * 2), 16) * k).toString(16).padStart(2, '0')).join('')
  const blush = tint(.98, .8, .8), lips = tint(.74, .52, .5)
  if (view === 'front') {
    eye(-4, top + 7); eye(2, top + 7)
    for (const x of [-wide + 1, -wide + 2, wide - 3, wide - 2]) p.set(x, top + 10, blush)
    p.set(-1, top + 10, lips); p.set(0, top + 10, lips)
  } else {
    eye(3, top + 7)
    p.set(1, top + 10, blush); p.set(2, top + 10, blush); p.set(face.side[3][1], top + 10, lips)
    // The ear; long hair covers it.
    p.set(-2, top + 8, skin.t); p.set(-3, top + 8, skin.t); p.set(-3, top + 9, skin.t); p.set(-2, top + 9, skin.n); p.set(-3, top + 10, skin.n)
  }
  if (s.mask) for (let y = top + 10; y < top + 13; y++) for (let x = -7; x < 7; x++) if (p.has(x, y) && !p.is(x, y, INK)) p.set(x, y, s.mask[y === top + 10 ? 0 : x > 2 ? 1 : 0])
  if (cover) {
    const shell = grid(cover, -8, top - lift, plate)
    // A hood has its own light edge: no thick outline over the face.
    p.part(shell, helm ? INK : null)
    if (!helm) rim(p, shell)
  }
  else {
    const locks = locksOf(s, view, top, hair, air)
    p.part(locks, null); rim(p, locks)
    // Between a chin and locks beside it lies the shadow of the hair, not the thick outline.
    if (view === 'front') for (const [x, y] of locks) for (const way of [1, -1]) {
      if (y < top + 8 || y > top + 11 || x * way > 0) continue
      for (let i = x + way; i * way < 0 && p.is(i, y, INK); i += way) p.set(i, y, shade(s.hair, -.45))
    }
  }
}
// Hair is outlined only outside; locks over the face are not, which keeps the face clean.
function rim(p, cells) {
  for (const [x, y] of cells) for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) if (!p.has(x + i, y + j)) p.set(x + i, y + j, INK)
}

// ---- Body ----
const lerp = (a, b, k) => Math.round(a + (b - a) * k)
function arm(p, s, from, hand, back = false) {
  const [x0, y0] = from, [x1, y1] = hand, cells = [], n = Math.max(1, y1 - y0)
  // Bare arms show skin; wide sleeves open towards the hand.
  const [dark, mid, light] = s.bareArms ? [shade(s.skin, -.2), shade(s.skin, -.12), s.skin] : s.top, col = back ? dark : mid, lit = back ? dark : light
  for (let k = 0; k < n; k++) { const x = lerp(x0, x1, k / n); cells.push([x, y0 + k, lit], [x + 1, y0 + k, col]); if (s.wideSleeves && k > 0) cells.push([x - 1, y0 + k, k === n - 1 ? s.wideSleeves : col], [x + 2, y0 + k, k === n - 1 ? s.wideSleeves : dark]) }
  hold(p, s, cells, x1, y1, back)
}
function hold(p, s, cells, x, y, back) {
  const glove = s.armor || s.metal ? s.top[2] : s.skin
  cells.push(...box(x, y, 2, 2, (u, v) => v || back ? shade(glove, -.14) : glove))
  p.part(cells, s.line)
}
// An arm that reaches for something: the same two pixels wide, bent at the elbow. Towards a hand
// above the shoulder it rises slantwise, a little steeper from the elbow on, past the face.
function reachArm(p, s, [x0, y0], [x1, y1], back = false) {
  const [dark, mid, light] = s.bareArms ? [shade(s.skin, -.2), shade(s.skin, -.12), s.skin] : s.top, cells = [], up = y1 < y0
  const elbow = up ? [lerp(x0, x1, .6), lerp(y0, y1, .35)] : [lerp(x0, x1, .5), Math.min(26, Math.max(y0, y1) + 1)]
  const joint = (x, y, q) => cells.push(...box(x, y, 2, 2, (u, v) => back ? dark : u + v === 0 || !q && !v ? light : u + v === 2 ? dark : mid))
  for (const [[a, b], [c, d]] of [[[x0, y0], elbow], [elbow, [x1, y1]]]) {
    const n = Math.max(1, Math.abs(c - a), Math.abs(d - b))
    for (let k = 0; k < n; k++) joint(lerp(a, c, k / n), lerp(b, d, k / n), Math.abs(d - b) > Math.abs(c - a))
  }
  // The cuff keeps sleeve and hand apart.
  if (up && !s.bareArms) cells.push(...box(x1, y1 + 2, 2, 1, dark))
  if (s.wideSleeves) for (const [x, y] of [[x1 - (x1 > x0 ? 1 : -1), y1 + (up ? 3 : 0)]]) cells.push(...box(x, y, 2, 2, s.wideSleeves))
  hold(p, s, cells, x1, y1, back)
}
function leg(p, s, x, lift, dx, w = 2, back = false) {
  const c = back ? s.bottom[0] : s.bottom[1], boot = s.armor ? s.top[1] : s.boot
  p.part([...box(x + (dx >> 1), 27, w, 2, c), ...box(x + dx, 29 - lift, w + (dx > 0 ? 1 : 0), 2, (u, v) => v ? shade(boot, -.25) : boot)])
}
// Low on the ground: the whole upper body sinks by `down`, and the folded legs lie in front of it.
// crouch: on one knee; sit: legs crossed, or stretched out seen from the side; write: sitting with the
// head bowed over what lies in the lap.
export const LOW = { crouch: { down: 3 }, sit: { down: 3 }, write: { down: 3, bow: 1 } }
function lap(p, s, view, low, back) {
  const down = p.down, [dark, pants] = s.bottom, boot = s.armor ? s.top[1] : s.boot, shoe = (x, y, w, h = 2) => box(x, y, w, h, (u, v) => v === h - 1 ? shade(boot, -.25) : boot)
  p.down = 0
  if (view === 'side') {
    if (low === 'crouch') p.part(back ? [...box(-4, 28, 4, 2, dark), ...shoe(-6, 29, 3)] : [...box(-2, 27, 6, 2, pants), ...box(2, 29, 2, 1, dark), ...shoe(1, 30, 5)])
    else p.part(back ? [...box(-1, 27, 8, 2, dark), ...shoe(7, 26, 2, 3)] : [...box(-3, 28, 8, 3, (u, v) => v > 1 ? dark : pants), ...shoe(5, 27, 3, 4)])
  } else if (view === 'back') {
    p.part(low === 'crouch' ? [...box(-4, 28, 8, 2, (u, v) => u === 4 || v ? dark : pants), ...shoe(-4, 30, 3), ...shoe(1, 30, 3)]
      : [...shoe(-7, 29, 2), ...shoe(5, 29, 2), ...box(-5, 28, 10, 3, (u, v) => v > 1 ? dark : pants)])
  } else if (low === 'crouch') {
    // One knee up in front, the other on the ground beside it.
    p.part([...box(1, 28, 6, 2, (u, v) => v ? dark : pants), ...shoe(4, 30, 3)])
    p.part([...box(-6, 26, 4, 3, (u, v) => u === 3 ? dark : pants), ...box(-5, 29, 3, 1, dark), ...shoe(-6, 30, 4)])
  } else for (const d of [-1, 1]) {
    // Crossed legs: the knees point outwards, the boots meet in the middle.
    p.part([...box(d < 0 ? -9 : 2, 28, 7, 1, pants), ...box(d < 0 ? -9 : 1, 29, 8, 2, (u, v) => v ? dark : pants)])
    p.part(shoe(d < 0 ? -4 : 0, 30, 4))
  }
  p.down = down
}
// Steps: in frames 0 and 1 the left foot (the near one from the side) is in front, in 3 and 4 the
// right, in 2 and 5 they are together.
const STEP = [1, 1, 0, -1, -1, 0]
// reach: { right, left }: where a hand is, in pixels of the frame, instead of beside the body.
// low: see LOW.
function frame(spec, direction, walking, n, reach = null, low = null) {
  // Lines inside arms and clothes use a dark shade of the clothes; only the outermost ring is ink.
  const s = { ...spec, line: shade(spec.top[0], -.42) }
  const p = new Pixels(), view = direction === DOWN ? 'front' : direction === UP ? 'back' : 'side'
  const { down = 0, bow = 0 } = LOW[low] || {}
  const lifted = low ? false : walking ? n % 3 === 1 : n === 2 || n === 3, bob = lifted ? -1 : 0, step = walking ? STEP[n] : 0
  const hand = who => { if (reach?.[who]) return [reach[who][0], reach[who][1] - down]; const [x, y] = handAt(direction === LEFT ? RIGHT : direction, walking, n, who); return [x - 8, y] }
  const limb = (from, who, back) => (reach?.[who] ? reachArm : arm)(p, s, from, hand(who), back)
  // A hand beside the head lies over the hair, so that arm is painted after the head; from the side
  // it is raised beyond the face, which stays free.
  const raised = who => reach?.[who] && hand(who)[1] < 19
  const top = 9 + bob + bow, sway = walking ? [0, 1, 2, 1, 0, 1][n] : [0, 0, 1, 1, 0, 0][n]
  const air = walking ? +(n % 3 !== 0) : 0
  const [d, m, l] = s.top, dress = s.skirt
  const cloth = x => x < 2 ? l : x > 5 ? d : m
  const scarf = s.scarf && { a: s.scarf, b: shade(s.scarf, -.25), c: shade(s.scarf, .28) }
  const picture = s.chest?.[view]
  const body = w => {
    const x0 = -w / 2
    p.part(box(x0, 21 + bob, w, 6 - bob, x => cloth(x * 8 / w)))
    if (view !== 'side') for (let x = x0; x < x0 + w; x++) p.set(x, 26, s.armor ? shade(d, -.3) : s.belt)
    if (s.armor) {
      // Breastplate: a ridge in the middle, gold trim and a gem.
      if (view === 'front') { for (let y = 22; y < 26; y++) p.set(0, y + bob, d); p.set(-1, 23 + bob, s.armor.trim); p.set(0, 23 + bob, s.armor.plume); p.set(-1, 24 + bob, s.armor.trim); p.set(0, 24 + bob, shade(s.armor.trim, -.3)) }
      if (view === 'back') for (let y = 22; y < 26; y++) p.set(0, y + bob, d)
    } else if (picture) for (const [x, y, c] of grid(picture, -3, 21 + bob, { ...s.pal, s: s.skin })) p.set(x, y, c)
    else if (view === 'front' && !dress && !s.chest) { p.set(-1, 23 + bob, s.accent); p.set(0, 23 + bob, s.accent); p.set(0, 24 + bob, shade(s.accent, -.2)) }
  }
  // Low on the ground a skirt lies over the knees, and the tips of the boots look out below.
  const hem = draw => { p.down = Math.min(down, 1); draw(); p.down = down }
  const skirt = () => {
    if (!dress) return
    const cells = []
    for (let y = 0; y < 5; y++) { const half = 3 + (y + 1 >> 1); for (let x = -half; x < half; x++) cells.push([x + (y > 2 ? step : 0) * (view === 'side' ? 1 : 0), 25 + y, y === 4 ? dress[2] : (x + 12) % 3 === 0 ? dress[0] : dress[1]]) }
    p.part(cells)
  }
  // Long skirts, robes and coat tails. Folds run from the waist, the hem swings with the steps.
  const gown = () => {
    const w = s.gown
    if (!w) return
    const cells = [], [dark, mid, hem] = w.colors, side = view === 'side'
    for (let y = 0; y < w.rows; y++) {
      const last = y === w.rows - 1, half = Math.round(w.from + (w.to - w.from) * (y + 1) / w.rows) - (side ? 1 : 0), dx = y > 2 ? step * (side ? 1 : 0) : 0
      for (let x = -half; x < half; x++) {
        if (w.open && view === 'front' && x > -2 && x < 1) continue            // an open coat
        const fold = Math.abs(x * w.rows * 2 / (y + w.rows)) % 3 | 0
        let c = last ? hem : x > half - 3 ? dark : fold === 2 ? dark : mid
        if (w.overskirt && !last && !side && Math.abs(x + .5) > 1.5 + y * .5 && fold !== 2) c = w.overskirt
        if (w.front && view === 'front' && (x === -1 || x === 0) && !last) c = s.pal[w.front] || hem
        if (w.sparkle && !last && (x * 7 + y * 11 + 60) % 13 === (walking ? n % 2 : 0)) c = w.sparkle
        cells.push([x + dx, 25 + y, c])
      }
    }
    p.part(cells)
  }
  // A short cape over the shoulders.
  const mantle = () => {
    if (!s.mantle) return
    const [light, mid, dark, hem] = s.mantle, half = view === 'side' ? 4 : 6
    p.part(Array.from({ length: 3 }, (_, y) => box(-half + (y ? 0 : 1), 21 + bob + y, half * 2 - (y ? 0 : 2), 1, x => y === 2 ? hem : x < 4 ? light : x > half * 2 - 4 ? dark : mid)).flat())
  }
  // Pauldrons: one round piece on each arm.
  const pauldron = x => s.armor && p.part([...box(x, 21 + bob, 4, 2, (u, v) => u < 2 && !v ? l : m), ...box(x, 23 + bob, 4, 1, s.armor.trim)])
  // An end hanging down from the knot; its tip swings from side to side.
  const loose = (x, y, long, late = 0) => Array.from({ length: long }, (_, k) => {
    const swing = Math.round((walking ? Math.sin((n - late) * Math.PI / 3 - k * .6) * 1.3 : sway * .8) * k / long)
    return box(x + swing, y + bob + k, 2, 1, u => k === long - 1 ? scarf.c : u ? scarf.b : scarf.a)
  }).flat()
  const wrap = () => {
    if (!scarf || s.armor) return
    if (view === 'back') { p.part(box(-5, 20 + bob, 10, 2, (x, y) => y ? scarf.b : scarf.a)); p.part(loose(1, 22, 5)); p.part(loose(-3, 22, 4, 1)) }
    else {
      const cells = box(view === 'side' ? -4 : -5, 21 + bob, view === 'side' ? 8 : 10, 2, (x, y) => y ? scarf.b : x < 5 ? scarf.c : scarf.a).filter(([x, y]) => y > top + 12 || !onChin(s, view, x))
      p.part(cells, null); rim(p, cells)
      // A line under the chin keeps the face apart from the scarf.
      for (const [x, y] of cells) if (onChin(s, view, x) && y === top + 13 || y === top + 12 && (onChin(s, view, x - 1) || onChin(s, view, x + 1))) p.set(x, y, shade(s.scarf, -.5))
      if (view === 'front') p.part(loose(1, 23, 4), s.line)
    }
  }
  // The scarf's loose end, from the side: standing it hangs down the back and stirs a little, walking
  // it trails behind and a wave runs along it, larger towards the tip.
  const tail = () => {
    if (!scarf || s.armor || view !== 'side') return
    const cells = [], y0 = 21 + bob
    if (walking) for (let k = 0; k < 7; k++) {
      const y = y0 + Math.round(k * .55 + Math.sin(k * .95 - n * Math.PI / 3) * Math.min(1.6, k * .4))
      cells.push([-5 - k, y, k === 6 ? scarf.c : scarf.a], [-5 - k, y + 1, k === 6 ? scarf.c : scarf.b])
    } else for (let k = 0; k < 6; k++) {
      const x = -5 - (k > 0) - (k > 3 && sway ? 1 : 0)
      cells.push([x, y0 + k, k === 5 ? scarf.c : scarf.a], [x + 1, y0 + k, k === 5 ? scarf.c : scarf.b])
    }
    p.part(cells)
  }
  p.down = down
  bitsOf(p, s, view, top, false, sway - 1, walking)
  if (view === 'side') {
    const near = -step, far = step
    if (low) lap(p, s, view, low, true); else leg(p, s, -1 + far, 0, far * 2, 3, true)
    limb([reach?.left ? 3 : 1, 22 + bob], 'left', true)
    if (!low) leg(p, s, -2 + near, lifted && walking ? 1 : 0, near * 2)
    tail(); body(6); if (low) lap(p, s, view, low)
    hem(skirt); hem(gown)
    if (raised('right')) limb([3, 22 + bob], 'right')
    head(p, s, view, top, air, !!bow); wrap()
    if (!raised('right')) limb([-1, 22 + bob], 'right')
    mantle(); pauldron(-3)
  } else {
    if (!low) { leg(p, s, -3, step > 0 && lifted ? 1 : 0, 0); leg(p, s, 1, step < 0 && lifted ? 1 : 0, 0) }
    const [a, b] = view === 'front' ? ['right', 'left'] : ['left', 'right']
    body(6)
    if (low) { lap(p, s, view, low); hem(skirt); hem(gown) }
    const both = up => { for (const [x, who] of [[-5, a], [3, b]]) if (!!raised(who) === up) limb([x, 22 + bob], who) }
    both(false)
    if (!low) { skirt(); gown() }
    mantle(); pauldron(-7); pauldron(3)
    if (view === 'back') wrap()
    head(p, s, view, top, air, !!bow)
    both(true)
    if (view === 'front') {
      wrap()
      // A hand swung to the front covers the scarf.
      for (const who of [a, b]) for (const [x, y, c] of box(...hand(who), 2, 2, (u, v) => shade(s.armor || s.metal ? s.top[2] : s.skin, v ? -.14 : 0))) p.set(x, y, c)
    }
  }
  bitsOf(p, s, view, top, true, sway - 1, walking)
  for (const who of ['left', 'right']) if (raised(who) && (view !== 'side' || who === 'right')) hold(p, s, [], ...hand(who))  // in front of the hair
  return p
}

/* Every pixel of a sheet as dot(x, y, colour). s: { skin, face, hair, style, eye, top:[dark,middle,light],
   bottom:[dark,light], boot, belt, accent, scarf, skirt, armor:{trim,plume}, bare }. */
function eachPixel(s, dot) {
  for (const walking of [false, true]) for (const direction of [RIGHT, UP, DOWN]) for (let n = 0; n < 6; n++) {
    const { dots } = frame(s, direction, walking, n), y0 = walking ? 32 : 0, x0 = (direction * 6 + n) * CELL + CELL / 2, left = (LEFT * 6 + n) * CELL + CELL / 2 - 1
    for (let y = 0; y < 32; y++) for (let x = -CELL / 2; x < CELL / 2; x++) {
      const c = dots[at(x, y)]
      if (!c) continue
      dot(x0 + x, y0 + y, c)
      if (direction === RIGHT) dot(left - x, y0 + y, c)
    }
  }
}
export function paintTrainer(g, s) {
  eachPixel(s, (x, y, c) => { g.fillStyle = c; g.fillRect(x, y, 1, 1) })
}
// The same as RGBA bytes of SHEET x 64: a sheet has some 13,000 pixels, and as many fillRect calls
// take 10-20 ms.
export function trainerPixels(s) {
  const bytes = new Uint8ClampedArray(SHEET * 64 * 4), known = new Map()
  eachPixel(s, (x, y, c) => {
    let rgb = known.get(c)
    if (!rgb) known.set(c, rgb = [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16)))
    const o = (y * SHEET + x) * 4
    bytes[o] = rgb[0]; bytes[o + 1] = rgb[1]; bytes[o + 2] = rgb[2]; bytes[o + 3] = 255
  })
  return bytes
}
// One frame with the hands at `hands`, pixels from the feet: [near, far] seen from the side,
// [left, right] on the picture otherwise; null for a hand that hangs down. step: the frame while walking, null for standing.
// low: on the ground, see LOW. Painted into one cell of a sheet.
export function paintReach(g, spec, direction, hands, step = null, low = null) {
  const flip = direction === LEFT, names = direction === UP ? ['left', 'right'] : ['right', 'left']
  const reach = Object.fromEntries((hands || []).flatMap((h, i) => h ? [[names[i], [Math.round(flip ? -h[0] : h[0]) - 1, Math.round(h[1]) + 31]]] : []))
  const { dots } = frame(spec, flip ? RIGHT : direction, step !== null, step ?? 0, reach, low)
  for (let y = 0; y < 32; y++) for (let x = -CELL / 2; x < CELL / 2; x++) {
    const c = dots[at(x, y)]
    if (c) { g.fillStyle = c; g.fillRect(CELL / 2 + (flip ? -1 - x : x), y, 1, 1) }
  }
  if (!spec.hat || spec.armor) return
  g.save(); g.translate(CELL / 2, 6 + (LOW[low]?.down || 0) + (LOW[low]?.bow || 0)); drawHat(g, spec.hat, direction); g.restore()
}
// A finished sheet, hat included.
export function paintSheet(g, spec) {
  g.putImageData(new ImageData(trainerPixels(spec), SHEET, 64), 0, 0)
  if (!spec.hat || spec.armor) return
  // Hats bob with the head: frames 1 and 4 (walking) or 2 and 3 (standing) are one pixel up.
  for (let row = 0; row < 2; row++)
    for (let col = 0; col < 24; col++) {
      const n = col % 6, up = row ? n % 3 === 1 : n === 2 || n === 3
      g.save()
      g.beginPath(); g.rect(col * CELL, row * 32, CELL, 32); g.clip()
      g.translate(col * CELL + CELL / 2, row * 32 + 6 - up)
      drawHat(g, spec.hat, Math.floor(col / 6))
      g.restore()
    }
}
