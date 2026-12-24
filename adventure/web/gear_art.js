// Places gear on people: swords, wands, shields, wings, capes, headgear (pictures in gear_items.js), and draws the hats. Shared by characters (art.js)
// and the icons of shop and wardrobe (shop.js). One cell is one pixel of the character sheet, (0,0)
// the point between the feet, up is negative. Hand positions come from HANDS, so weapons swing with
// the arms. The sword stays in the right hand and the shield in the left in every direction: facing
// the camera both are in front, sword on the left of the picture; from behind the shield is mostly
// hidden; facing right the sword is on the near side, facing left the shield is.
import { drawMark } from './face_marks.js'
import { ART, BEHIND, CAPES, HEADS, HEADS_SIDE, LIGHT_HEADS, ON_FACE, PACKS, TWO_SIDED, WINGS, grid, outline, paint } from './gear_items.js'

export { LIGHT_HEADS }
const RIGHT = 0, UP = 1, LEFT = 2, DOWN = 3

// Hand positions per frame (top left of a 2x2 cell in the 16x32 sheet): [6 idle frames, 6 walk
// frames], identical for all four base characters. near and far apply to side views facing right
// (mirrored for left); l and r of front and back are picture left and right.
const HANDS = {
  near: [[[7, 26], [7, 26], [7, 26], [7, 25], [7, 26], [7, 26]], [[6, 26], [6, 25], [7, 26], [9, 25], [9, 24], [7, 26]]],
  far: [[[10, 25], [10, 25], [10, 25], [10, 24], [10, 25], [10, 25]], [[12, 25], [12, 23], [11, 25], [9, 25], [9, 24], [10, 25]]],
  frontL: [[[2, 25], [2, 25], [2, 25], [2, 24], [2, 25], [2, 25]], [[3, 24], [4, 26], [4, 24], [2, 23], [2, 23], [2, 24]]],
  frontR: [[[12, 25], [12, 25], [12, 25], [12, 24], [12, 25], [12, 25]], [[12, 23], [12, 23], [12, 24], [11, 24], [10, 26], [10, 24]]],
  backL: [[[2, 25], [2, 25], [2, 25], [2, 24], [2, 25], [2, 25]], [[2, 24], [2, 23], [2, 25], [2, 22], [2, 21], [2, 23]]],
  backR: [[[12, 25], [12, 25], [12, 25], [12, 24], [12, 25], [12, 25]], [[13, 22], [13, 21], [12, 23], [12, 24], [12, 23], [12, 25]]],
}
export function handAt(direction, walking, frame, hand) {
  const key = direction === DOWN ? (hand === 'right' ? 'frontL' : 'frontR') : direction === UP ? (hand === 'right' ? 'backR' : 'backL')
    : (direction === RIGHT) === (hand === 'right') ? 'near' : 'far'
  return HANDS[key][walking ? 1 : 0][frame]
}

// The back of a shield, seen from behind or across the body: boards, iron rim, arm strap.
const inside = cells => {
  const ink = cells[0][2], body = cells.filter(c => c[2] !== ink), have = new Set(body.map(([x, y]) => x + ',' + y))
  return cells.map(([x, y, col]) => {
    if (col === ink) return [x, y, col]
    const rim = [[1, 0], [-1, 0], [0, 1], [0, -1]].some(([i, j]) => !have.has((x + i) + ',' + (y + j)))
    return [x, y, rim ? '#8d8378' : y === 0 || y === -1 ? '#c39a62' : x & 1 ? '#6d4a33' : '#7d573b']
  })
}

// ---- Wings ----
// flap 0-2: tips up, level, down.
function wing(key, flap) {
  const { ink, colors, rows } = WINGS[key]
  const cells = grid(rows).map(([x, y, n]) => [x, y + Math.round((flap - 1) * x * .16), n])
  return outline(paint(cells, colors), ink)
}

// ---- Capes ----
// sway 0-2 moves the hem. view: front shows what is visible behind the body, back the whole cape,
// side the part trailing behind.
function cape(key, view, sway) {
  const CAPE = CAPES[key], cells = [], s = sway - 1
  if (view === 'side') {
    // Facing right, the cape spreads down and back from the shoulders and lifts at the hem while
    // walking.
    for (let y = 0; y < 11; y++) {
      const wide = 3 + Math.floor(y * (.42 + .16 * sway)), drop = 0
      for (let x = 0; x < wide; x++) cells.push([-3 - x, -12 + y + drop, y === 10 ? CAPE[4] : x === wide - 1 ? CAPE[1] : (x + (y >> 2)) % 3 === 1 ? CAPE[1] : x < 2 ? CAPE[2] : (x % 3 ? CAPE[2] : CAPE[3])])
    }
  } else {
    const long = view === 'back' ? 11 : 10
    for (let y = 0; y < long; y++) {
      const half = 6 + Math.floor(y / 4), dx = Math.round(s * y / 7)
      for (let x = -half; x < half; x++) {
        const fold = (x + half + (y > 5 ? s : 0)) % 4
        cells.push([x + dx, -12 + y, y === long - 1 ? CAPE[4] : y === 0 ? CAPE[3] : fold === 0 ? CAPE[1] : fold === 2 && y > 1 ? CAPE[3] : CAPE[2]])
      }
    }
  }
  if (CAPE[5]) for (const cell of cells) if ((cell[0] * 5 + cell[1] * 3 + 60) % 17 === 0 && cell[2] !== CAPE[4]) cell[2] = CAPE[5]
  return outline(cells, CAPE[0])
}
const clasp = key => clasped(CAPES[key])
const clasped = CAPE => outline([[-6, -9, CAPE[2]], [-5, -9, CAPE[3]], [-4, -9, CAPE[2]], [-3, -9, CAPE[3]], [-2, -9, CAPE[2]], [1, -9, CAPE[2]], [2, -9, CAPE[3]], [3, -9, CAPE[2]], [4, -9, CAPE[3]], [5, -9, CAPE[2]], [-1, -9, '#ffe9a0'], [0, -9, '#e0a030'], [-1, -8, '#e0a030'], [0, -8, '#a86c22']], CAPE[0]).filter(([, y]) => y > -10)

// ---- Drawing to a canvas ----
const stamps = new Map()
function stamp(key, make) {
  let s = stamps.get(key)
  if (s) return s
  const cells = make(), xs = cells.map(c => c[0]), ys = cells.map(c => c[1])
  const x = Math.min(...xs), y = Math.min(...ys), canvas = document.createElement('canvas')
  canvas.width = Math.max(...xs) - x + 1; canvas.height = Math.max(...ys) - y + 1
  const g = canvas.getContext('2d')
  for (const [u, v, col] of cells) { g.fillStyle = col; g.fillRect(u - x, v - y, 1, 1) }
  stamps.set(key, s = { canvas, x, y })
  return s
}
const put = (g, s, x, y) => g.drawImage(s.canvas, x + s.x, y + s.y)
const turned = {
  up: cells => cells,
  left: cells => cells.map(([x, y, c]) => [1 - x, y, c]),        // tip pointing up and left
  slung: cells => cells.map(([x, y, c]) => [1 - x, 1 - y, c]),   // on the back, hilt up and right
}
const held = (key, how) => stamp(key + ':' + how, () => how === 'ahead' ? ART[key](true) : turned[how](ART[key]()))
const pack = (key, view) => stamp(key + ':' + view, () => { const { ink, colors, [view]: [rows, x, y] } = PACKS[key]; return outline(paint(grid(rows, x, y), colors), ink) })

/* Draw one layer of gear. The origin of g is between the feet, already mirrored for left-facing
   characters. a is { hand, offhand, back, head }. stow puts sword and shield on the back (riding,
   hands busy). fist(hx, hy) redraws the hand over the grip so that it looks held. */
export function drawGear(g, a, { direction, layer, walking, frame, time = 0, headY = -25, bob = 0, stow = false, fist }) {
  const side = direction === RIGHT || direction === LEFT, front = layer === 'front'
  const at = hand => { const [x, y] = handAt(direction, walking, frame, hand); return [x - 8, y - 32] }
  // Capes and wings move with the steps, slowly while standing.
  const beat = walking ? [0, 1, 2, 2, 1, 0][frame] : [1, 1, 2, 1, 1, 0][Math.floor(time * 2.2) % 6]
  const behind = front === (direction === UP)      // back items are in front when seen from behind
  const view = side ? 'side' : direction === UP ? 'back' : 'front'
  if (front && a.drawn) drawMark(g, a.drawn, view, bob)
  if (CAPES[a.back]) {
    if (behind) put(g, stamp(a.back + ':' + view + beat, () => cape(a.back, view, beat)), 0, bob)
    if (front && direction === DOWN) put(g, stamp('clasp:' + a.back, () => clasp(a.back)), 0, bob)
  } else if (PACKS[a.back]) {
    // Straps and arrows show over the shoulders from the front.
    if (view === 'front' ? front === (a.back === 'bear_pack') : behind) put(g, pack(a.back, view), 0, bob)
  } else if (WINGS[a.back] && behind) {
    const s = stamp(a.back + beat, () => wing(a.back, beat)), y = (direction === UP ? -21 : side ? -22 : -24) + bob
    for (const dir of side ? [-1] : [-1, 1]) { g.save(); g.scale(dir, 1); put(g, s, side ? 4 : direction === UP ? 2 : 5, y); g.restore() }
  }
  if (stow) {
    if (behind) {
      if (ART[a.offhand]) put(g, stamp(a.offhand + ':back', ART[a.offhand]), side ? -6 : 0, -7 + bob)
      if (ART[a.hand]) put(g, held(a.hand, 'slung'), side ? -4 : direction === UP ? 4 : 7, (side ? -14 : direction === UP ? -13 : -17) + bob)
    }
  } else {
    // Shield on the left arm: in front when facing down or left, otherwise half hidden and seen
    // from the back.
    if (ART[a.offhand] && front === (direction === DOWN || direction === LEFT)) {
      const [x, y] = at('left')
      if (front) put(g, stamp(a.offhand, ART[a.offhand]), x + 1, y)
      else put(g, TWO_SIDED.has(a.offhand) ? stamp(a.offhand, ART[a.offhand]) : stamp(a.offhand + ':in', () => inside(ART[a.offhand]())), direction === UP ? x - 1 : x + 3, y)
    }
    if (ART[a.hand] && (BEHIND.has(a.hand) ? !front : front === (direction !== LEFT))) {
      const [x, y] = at('right'), how = side ? 'ahead' : direction === DOWN ? 'left' : 'up'
      put(g, held(a.hand, how), x, y)
      if (front) fist?.(x, y)
      shine(g, a.hand, how, x, y, time)
    }
  }
  if (front && HEADS[a.head] && !(ON_FACE[a.head] && direction === UP)) {
    const art = side && HEADS_SIDE[a.head] || HEADS[a.head]
    put(g, stamp(a.head + (art === HEADS[a.head] ? '' : ':side'), art), 0, ON_FACE[a.head] ? ON_FACE[a.head] + bob : headY)
  }
}
// Every few seconds a glint runs up a blade; wand and staff heads twinkle.
const BLADES = { __proto__: null, silver_sword: 23, flame_sword: 26, shadow_dagger: 14 }
const TWINKLES = { __proto__: null, star_wand: [[3, -8], [9, -5], [8, -10], [4, -3]], crystal_staff: [[6, -12], [10, -8], [9, -13], [5, -7]] }
function shine(g, key, how, x, y, time) {
  if (!time) return
  // Points are given on the 45 degree picture; level ones turn along.
  const ahead = how === 'ahead'
  const dot = (u, v, col) => { const [i, j] = ahead ? [Math.round((u - v) * Math.SQRT1_2), Math.round((u + v) * Math.SQRT1_2)] : turned[how]([[u, v]])[0]; g.fillStyle = col; g.fillRect(x + i, y + j, 1, 1) }
  const cross = (u, v, col, reach = 1) => { for (let n = 1; n <= reach; n++) for (const [i, j] of [[n, 0], [-n, 0], [0, n], [0, -n]]) dot(u + i, v + j, col) }
  const tip = BLADES[key]
  if (tip) {
    const n = Math.floor((time % 3.2) * 26), end = tip >> 1
    if (n + 6 < tip) { for (let across = -2; across <= 2; across++) if (!((n + 4 + across) % 2)) dot((n + 4 + across) / 2, -(n + 4 - across) / 2, '#ffffff') }
    else if (n < tip + 6) cross(end, -end, '#f2fbff', 2)
  } else if (TWINKLES[key]) {
    const spot = TWINKLES[key][Math.floor(time * 2) % 6]
    if (spot) { dot(...spot, '#ffffff'); if ((time * 4 | 0) & 1) cross(...spot, key === 'star_wand' ? '#fff3a6' : '#c8f4ff') }
  }
}

// Icon: the same pixels in a 24x24 cell. Empty string for unknown gear, and shop.js draws clothing
// instead.
const icons = new Map()
export function gearIcon(key) {
  if (icons.has(key)) return icons.get(key)
  let cells = ART[key] ? ART[key]() : HEADS[key] ? HEADS[key]() : null
  if (WINGS[key]) { const right = wing(key, 1).map(([x, y, c]) => [x + 1, y, c]); cells = [...right, ...right.map(([x, y, c]) => [-1 - x, y, c])] }
  if (PACKS[key]) cells = outline(paint(grid(PACKS[key].back[0]), PACKS[key].colors), PACKS[key].ink)
  if (CAPES[key]) cells = [...cape(key, 'back', 1), ...clasp(key).map(([x, y, c]) => [x, y - 1, c])]
  if (!cells) return ''
  const xs = cells.map(c => c[0]), ys = cells.map(c => c[1]), x0 = Math.min(...xs), y0 = Math.min(...ys)
  const w = Math.max(...xs) - x0 + 1, h = Math.max(...ys) - y0 + 1, k = 23 / Math.max(w, h)
  const last = new Map(cells.map(c => [c[0] + ',' + c[1], c]))
  const body = '<g stroke="none" shape-rendering="crispEdges" transform="translate(' + ((24 - w * k) / 2).toFixed(2) + ' ' + ((24 - h * k) / 2).toFixed(2) + ') scale(' + k.toFixed(3) + ')">' +
    [...last.values()].map(([x, y, col]) => '<rect x="' + (x - x0) + '" y="' + (y - y0) + '" width="1.04" height="1.04" fill="' + col + '"/>').join('') + '</g>'
  icons.set(key, body)
  return body
}

// ---- Hats ----
// Drawn into the character sheet by paintSheet in trainer_art.js, origin at the middle of row 6. Side views
// face right.
export function drawHat(g, style, direction) {
  const side = direction === 0 || direction === 2,
    back = direction === 1
  if (direction === 2) g.scale(-1, 1)
  const paint = (x, y, rows, colors) => {
    const palette = ['', '#393348', ...colors]
    rows.forEach((row, j) => {
      for (let i = 0; i < row.length; i++) {
        if (row[i] === '.') continue
        g.fillStyle = palette[Number(row[i])]
        g.fillRect(x + i, y + j, 1, 1)
      }
    })
  }
  if (style === 'conductor') {
    paint(-8, -2, ['..111111111111..','.13333333333331.','1333333443333331','1222222442222221',
      '1444444444444441','.11111111111111.'], ['#15354a','#356078','#ffca59'])
    if (!back) paint(side ? 1 : -6, 4, side ? ['122222221','.11111111'] : ['122222222221','111111111111'], ['#1a384e'])
  } else if (style === 'cap' || style === 'mail') {
    const capColors = style === 'mail' ? ['#1d5262','#32868b','#6ac4b7','#ffe1a1'] : ['#ac3946', '#ed5548', '#ff8861', '#fff1c6']
    paint(
      -8,
      -2,
      [
        '.....111111.....',
        '...1144433311...',
        '..144433333331..',
        '.14333333333321.',
        '.13333333333321.',
        '1333333333333221',
        '1222222222222221',
        '.11111111111111.',
      ],
      capColors,
    )
    if (back) paint(-3, 3, ['.1111.', '155551', '111111'], capColors)
    else {
      paint(side ? 2 : -2, 0, ['.55.', '5555', '5555', '.55.'], capColors)
      paint(
        side ? 0 : -7,
        4,
        [
          side ? '..1111111.' : '.111111111111.',
          side ? '1333333331' : '13333333333331',
          side ? '122222211.' : '12222222222221',
          side ? '.111111...' : '.111111111111.',
        ],
        capColors,
      )
    }
  } else if (style === 'beret') {
    paint(
      -9,
      -2,
      [
        '.......1111.......',
        '....1113443111....',
        '..11444433333311..',
        '.1444333333333321.',
        '143333333333333321',
        '133333333333332221',
        '.1222222222222111.',
        '..111111111111....',
      ],
      ['#206678', '#31a7a5', '#6ee3c3'],
    )
    paint(
      back ? 3 : -7,
      1,
      ['..2..', '.232.', '23432', '.232.', '..2..'],
      ['#fff2c5', '#ffdd87', '#fba038'],
    )
  } else if (style === 'phones') {
    paint(
      -7,
      -1,
      [
        '....111111....',
        '..1133333311..',
        '.133111111331.',
        '131........131',
        '12..........21',
        '12..........21',
        '12..........21',
        '12..........21',
      ],
      ['#4a4e69', '#9bbce8'],
    )
    for (const x of side ? [-4] : [-9, 5])
      paint(x, 6, ['.11.', '1331', '1431', '1221', '.11.'], ['#c37232', '#ffb02e', '#fff281'])
  } else if (style === 'goggles') {
    // Pushed up on the forehead, with the strap around the head.
    paint(side ? -8 : -8, 5, [back ? '2222222222222222' : side ? '2222222222......' : '22............22'], ['#e8c27a'])
    if (!back) paint(side ? 1 : -7, 3, side ? ['.111111', '1333331', '1354431', '1344431', '.11111.'] : ['.11111..11111.', '13333311333331', '13544322354431', '13444311344431', '.11111..11111.'], ['#7a4a38', '#f0b545', '#58c8e8', '#dff8ff'])
  } else if (style === 'blossom') {
    paint(back ? -8 : side ? -4 : 3, 0, ['.22.22.', '2332332', '2334332', '.24542.', '2334332', '2332332', '.22.22.'], ['#c9503f', '#ff8f6b', '#ffe08a', '#fff6d0'])
  } else if (style === 'star_pin') {
    if (!back) paint(side ? 0 : 1, 5, ['..2..', '.232.', '23432', '.232.', '.2.2.'], ['#d9902c', '#ffd65a', '#fff6c4'])
  } else if (style === 'beanie') {
    paint(-9, -5, ['.......1111.......', '......133321......', '......133221......', '....1111221111....', '...144443333331...', '..14444343433331..',
      '.1444434343433331.', '.1434343434343431.', '122222222222222221', '125252525252525251', '122222222222222221', '.1111111111111111.'], ['#b8494a', '#f6ead2', '#e06a5c', '#d8c8a8'])
  } else if (style === 'bucket') {
    paint(-9, -2, ['....1111111111....', '...144433333331...', '...133333333331...', '..11222222222211..',
      '.1333333333333331.', '122222222222222221', '.1111111111111111.'], ['#a8770f', '#efbf2e', '#ffe680'])
  } else if (style === 'toque') {
    paint(-7, -5, ['...11111111...', '..1444433331..', '.144333333331.', '.133333333331.', '..1333333331..',
      '.133333333331.', '.122222222221.', '.111111111111.'], ['#c6bfb1', '#f6f3ea', '#ffffff'])
  } else if (style === 'wizard') {
    paint(-9, -5, ['..........111.....', '........114431....', '.......1433331....', '......143331.1....', '.....1433331......', '....143355331.....',
      '...14333553331....', '..1433333333321...', '..1555555555551...', '.111111111111111..', '14444333333322221.', '.111111111111111..'],
      ['#2a1c45', '#55388f', '#8a66cc', '#ffd75a'])
  } else if (style === 'pith') {
    paint(-8, -3, ['.....111111.....', '...1144433311...', '..144333333331..', '.13333333333331.', '.12222222222221.',
      '1111111111111111', '1555555555555551', '.11111111111111.'], ['#7d6a3e', '#cdb479', '#efe0a8', '#5f4b2e'])
  } else if (style === 'flower') {
    paint(back ? -3 : side ? -5 : 2, 0, ['.2.2.', '23432', '.242.', '23432', '.2.2.'], ['#e85a8a', '#ffc0d4', '#ffe680'])
  } else if (style === 'visor') {
    const capColors = ['#c9c4b8', '#f4f1e8', '#ffffff', '#e0393f']
    paint(-8, -2, ['.....111111.....', '...1144433311...', '..144433333331..', '.14333333333321.', '.13333333333321.',
      '1333333333333221', '1555555555555551', '.11111111111111.'], capColors)
    if (!back)
      paint(side ? 0 : -7, 4, [side ? '..1111111.' : '.111111111111.', side ? '1555555551' : '15555555555551',
        side ? '122222211.' : '12222222222221', side ? '.111111...' : '.111111111111.'], capColors)
  } else if (style === 'bow') {
    paint(
      back ? 0 : -8,
      -1,
      ['.11...11.', '1431.1341', '143323341', '133323331', '122111221', '.11...11.'],
      ['#9a3f68', '#e96486', '#ffcc9b'],
    )
  } else if (style === 'glasses' && side) {
    paint(-2, 10, ['.....111.', '11111...1', '....1...1', '.....111.'], [])
  } else if (style === 'glasses' && direction === 3) {
    paint(-6, 10, ['.1111..1111.', '1....11....1', '1....11....1', '.1111..1111.'], [])
  } else if (style === 'bun') {
    paint(
      -4,
      -3,
      ['..1111..', '.144431.', '14333331', '13333331', '.122221.', '..3333..'],
      ['#805669', '#c9babb', '#f4e3d1'],
    )
  }
}
