// 装备的像素画：剑、法杖、盾、翅膀、披风、头饰。人物（art.js）和商店、衣柜的图标（shop.js）都从这里取。
//
// 坐标：一格是人物底图的一个像素。人物脚底中点是 (0,0)，往上是负数。手的位置用 HANDS 里量好的那张表，
// 所以走路时剑和盾跟着手摆，不是固定飘在身边。右手拿剑、左手拿盾，八个朝向都不换手：
//   面朝镜头：剑在画面左边，盾在右边，都在身前；背对镜头：剑在右边，盾在身子另一侧，露出边；
//   朝右：剑在近的一侧；朝左：盾在近的一侧，剑被身子挡住一截。
const RIGHT = 0, UP = 1, LEFT = 2, DOWN = 3

// 手在一帧里的位置（16×32 底图里 2×2 那一格的左上角），[待机 6 帧, 走路 6 帧]。四个底图人物的动作一样。
// near / far 是侧面时离镜头近、远的手（朝右时的坐标，朝左镜像）；front / back 的 l、r 是画面左、右。
const HANDS = {
  near: [[[7, 26], [7, 26], [7, 26], [7, 25], [7, 26], [7, 26]], [[6, 26], [6, 25], [7, 26], [9, 25], [9, 24], [7, 26]]],
  far: [[[10, 25], [10, 25], [10, 25], [10, 24], [10, 25], [10, 25]], [[12, 25], [12, 23], [11, 25], [9, 25], [9, 24], [10, 25]]],
  frontL: [[[1, 25], [1, 25], [1, 25], [1, 24], [1, 25], [1, 25]], [[2, 24], [3, 26], [3, 24], [1, 23], [1, 23], [1, 24]]],
  frontR: [[[13, 25], [13, 25], [13, 25], [13, 24], [13, 25], [13, 25]], [[13, 23], [13, 23], [13, 24], [12, 24], [11, 26], [11, 24]]],
  backL: [[[1, 25], [1, 25], [1, 25], [1, 24], [1, 25], [1, 25]], [[1, 24], [1, 23], [1, 25], [1, 22], [1, 21], [1, 23]]],
  backR: [[[13, 25], [13, 25], [13, 25], [13, 24], [13, 25], [13, 25]], [[14, 22], [14, 21], [13, 23], [13, 24], [13, 23], [13, 25]]],
}
export function handAt(direction, walking, frame, hand) {
  const key = direction === DOWN ? (hand === 'right' ? 'frontL' : 'frontR') : direction === UP ? (hand === 'right' ? 'backR' : 'backL')
    : (direction === RIGHT) === (hand === 'right') ? 'near' : 'far'
  return HANDS[key][walking ? 1 : 0][frame]
}

const grid = (rows, x0 = 0, y0 = 0) => rows.flatMap((row, y) => [...row].flatMap((n, x) => n === '.' ? [] : [[x + x0, y + y0, n]]))
// 一圈描边：和人物一样的深色轮廓，草地、雪地上都看得清。
function outline(cells, ink) {
  const have = new Set(cells.map(([x, y]) => x + ',' + y)), edge = new Map()
  for (const [x, y] of cells) for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
    const k = (x + i) + ',' + (y + j)
    if (!have.has(k)) edge.set(k, [x + i, y + j, ink])
  }
  return [...edge.values(), ...cells]
}
const paint = (cells, colors) => cells.map(([x, y, n]) => [x, y, colors[n] || n])

// ---- 剑 ---- 大剑身、大剑格、剑尾一颗宝石。握柄在 (0..1, 0..1)；steep 立着往外斜（正面、背面），否则 45 度指向前上方（侧面）。
function sword({ length, white, light, mid, dark, guard, gem, grip, ink }, steep = true) {
  const cells = [], lean = steep ? .5 : 1, at = n => Math.floor(n * lean)
  for (let n = 0; n < length; n++) {
    const x = at(n + 2), y = -3 - n, left = length - n, wide = Math.min(4, left)
    const tones = [light, white, mid, dark]
    for (let k = 4 - wide; k < 4; k++) cells.push([x - 1 + k, y, left <= 2 ? white : tones[k]])
  }
  // 剑脊上一道浅槽。
  for (let n = 1; n < length - 4; n++) cells.push([at(n + 2) + 1, -3 - n, dark])
  if (steep) for (let t = -3; t <= 4; t++) cells.push([t, -2, t < 0 ? guard[1] : guard[0]], [t, -1, t === 0 || t === 1 ? gem : guard[2]])
  else for (let t = -3; t <= 3; t++) cells.push([1 + t, -1 + t, t < 0 ? guard[1] : guard[0]], [2 + t, -1 + t, t === 0 ? gem : guard[2]])
  if (steep) cells.push([-3, -3, guard[1]], [4, -3, guard[0]])
  const d = steep ? 0 : 1
  for (let n = 0; n < 3; n++) cells.push([-n * d, n, grip[n & 1]], [1 - n * d, n, grip[n & 1 ^ 1]])
  cells.push([-2 * d, 3, gem], [1 - 2 * d, 3, guard[2]])
  return outline([...new Map(cells.map(c => [c[0] + ',' + c[1], c])).values()], ink)
}
const SWORDS = {
  __proto__: null,
  silver_sword: { length: 14, white: '#ffffff', light: '#d5ecfa', mid: '#a5c9e6', dark: '#6f96c4', guard: ['#f0b13c', '#ffe48a', '#b9742a'], gem: '#e8405a', grip: ['#8a4b43', '#5c2f34'], ink: '#26283f' },
}
// ---- 法杖 ---- 杖头是一颗星或一弯月。
function wand(head, colors, shaft, ink) {
  const cells = []
  for (let n = -2; n < 7; n++) { const x = n < 0 ? 0 : n >> 1, y = -n - 1; cells.push([x, y + 1, shaft[n & 1 ? 1 : 0]]) }
  cells.push([-1, 3, colors[1]], [0, 3, colors[2]])
  return outline([...cells, ...paint(grid(head, 1, -13), colors)], ink)
}
const STAR = ['...1...', '..121..', '1112333', '.12223.', '..223..', '.12.23.', '.3...3.']

const ART = {
  __proto__: null,
  silver_sword: () => sword(SWORDS.silver_sword),
  star_wand: () => wand(STAR, ['', '#fff6bd', '#ffd84f', '#eda12c'], ['#ffd6ee', '#dd8cc4'], '#6b3a63'),
  round_shield: () => outline(paint(grid(['..111..', '.15251.', '1523251', '1234321', '1623261', '.16261.', '..111..'], -3, -3),
    ['', '#aab4bd', '#a9743f', '#737f8c', '#f1f5f6', '#d9a566', '#8b5a31']), '#37241d'),
  crest_shield: () => outline(paint(grid(['1111115', '1325441', '1225461', '1225441', '1555551', '1445221', '.14522.', '..155..'], -3, -4),
    ['', '#f0c154', '#3b74c4', '#7db4f2', '#f4f7fb', '#c98a2b', '#dc4d57']), '#24294a'),
}
// 盾的背面（从背后看、或在身子另一侧时）：木板、铁箍和臂带。
const inside = cells => {
  const ink = cells[0][2], body = cells.filter(c => c[2] !== ink), have = new Set(body.map(([x, y]) => x + ',' + y))
  return cells.map(([x, y, col]) => {
    if (col === ink) return [x, y, col]
    const rim = [[1, 0], [-1, 0], [0, 1], [0, -1]].some(([i, j]) => !have.has((x + i) + ',' + (y + j)))
    return [x, y, rim ? '#8d8378' : y === 0 || y === -1 ? '#c39a62' : x & 1 ? '#6d4a33' : '#7d573b']
  })
}

// ---- 翅膀 ---- 只画右边一只（往右展开），左边镜像。flap 0–2：翅尖抬起、放平、压下。
const WINGS = {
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
}
function wing(key, flap) {
  const { ink, colors, rows } = WINGS[key]
  const cells = grid(rows).map(([x, y, n]) => [x, y + Math.round((flap - 1) * x * .16), n])
  return outline(paint(cells, colors), ink)
}

// ---- 披风 ---- sway 0–2：下摆往哪边飘。view：front 从正面看露在身后的、back 背面整片、side 侧面拖在后面。
const CAPE = ['#5a1f30', '#96293f', '#c63f52', '#ec7279', '#f3c65c']
function cape(view, sway) {
  const cells = [], s = sway - 1
  if (view === 'side') {
    // 朝右时披风在左后方：从肩膀往后下方散开，走起来下摆扬起。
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
  return outline(cells, CAPE[0])
}
const clasp = () => outline([[-6, -9, CAPE[2]], [-5, -9, CAPE[3]], [-4, -9, CAPE[2]], [-3, -9, CAPE[3]], [-2, -9, CAPE[2]], [1, -9, CAPE[2]], [2, -9, CAPE[3]], [3, -9, CAPE[2]], [4, -9, CAPE[3]], [5, -9, CAPE[2]], [-1, -9, '#ffe9a0'], [0, -9, '#e0a030'], [-1, -8, '#e0a030'], [0, -8, '#a86c22']], CAPE[0]).filter(([, y]) => y > -10)

// ---- 头饰 ---- (0,0) 是头顶那一行的中线。
const HEADS = {
  __proto__: null,
  gold_crown: () => outline(paint(grid(['3..1..3', '1.121.1', '1121211', '2242422', '3333333'], -4, -4), ['', '#fff0a8', '#ffcf4e', '#d18f2b', '#ec4f69']), '#7a4a1f'),
  flower_crown: () => [...paint(grid(['..11..22..11..', '.1331.24.1331.', '51111522511115', '.5.55.55.55.5.'], -7, -1), ['', '#ff9cc0', '#ffd257', '#fff3a8', '#fff8d8', '#4f8f57'])],
  maple_crown: () => outline(paint(grid(['......1......', '..1..121..1..', '.121132311121', '..1231113321.', '...44444444..'], -7, -4), ['', '#f0683c', '#ffb14c', '#ffe08a', '#a5672f']), '#7a2a22'),
  // 眼镜按眼睛那一行摆，(0,0) 是眼睛上面两行的中线。
  heart_glasses: () => paint(grid(['.11.11.11.11.', '1321221321221', '1222221222221', '.12221.12221.', '..121...121..'], -7), ['', '#a82f5c', '#ff8fb4', '#ffffff']),
}

// ---- 画到画布 ----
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
  left: cells => cells.map(([x, y, c]) => [1 - x, y, c]),        // 剑尖朝左上
  slung: cells => cells.map(([x, y, c]) => [1 - x, 1 - y, c]),   // 背在背上，剑柄朝右上
}
// 法杖侧着拿：平举，杖头朝前。
const tilted = cells => cells.map(([x, y, c]) => [1 - y, 1 - x, c])
const held = (key, how) => stamp(key + ':' + how, () => how === 'ahead' ? SWORDS[key] ? sword(SWORDS[key], false) : tilted(ART[key]()) : turned[how](ART[key]()))

/**
 * 画一层装备。g 的原点在脚底中点，朝左时由调用方镜像好（所以这里只管朝右）。
 * a 是 {hand, offhand, back, head}；stow 时（骑着坐骑、手上有别的事）剑和盾背在背上。
 * fist(hx, hy) 把那只手重新盖在剑柄上，看起来是握着的。
 */
export function drawGear(g, a, { direction, layer, walking, frame, time = 0, headY = -25, bob = 0, stow = false, fist }) {
  const side = direction === RIGHT || direction === LEFT, front = layer === 'front'
  const at = hand => { const [x, y] = handAt(direction, walking, frame, hand); return [x - 8, y - 32] }
  // 披风和翅膀的摆动：走路跟着步子，站着慢慢动。
  const beat = walking ? [0, 1, 2, 2, 1, 0][frame] : [1, 1, 2, 1, 1, 0][Math.floor(time * 2.2) % 6]
  const behind = front === (direction === UP)      // 背上的东西：背对镜头时在身前这一层，其余在身后
  if (a.back === 'red_cape') {
    if (behind) put(g, stamp('cape:' + (side ? 'side' : direction === UP ? 'back' : 'front') + beat, () => cape(side ? 'side' : direction === UP ? 'back' : 'front', beat)), 0, bob)
    if (front && direction === DOWN) put(g, stamp('clasp', clasp), 0, bob)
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
    // 盾在左臂：正面和朝左在身前，背面和朝右被身子挡住一半，看到的是背面。
    if (ART[a.offhand] && front === (direction === DOWN || direction === LEFT)) {
      const [x, y] = at('left')
      if (front) put(g, stamp(a.offhand, ART[a.offhand]), x + 1, y)
      else put(g, stamp(a.offhand + ':in', () => inside(ART[a.offhand]())), direction === UP ? x - 1 : x + 3, y)
    }
    if (ART[a.hand] && front === (direction !== LEFT)) {
      const [x, y] = at('right')
      put(g, held(a.hand, side ? 'ahead' : direction === DOWN ? 'left' : 'up'), x, y)
      if (front) fist?.(x, y)
      shine(g, a.hand, side ? 'ahead' : direction === DOWN ? 'left' : 'up', x, y, time)
    }
  }
  if (front && HEADS[a.head] && !(a.head === 'heart_glasses' && direction === UP)) {
    if (a.head === 'heart_glasses' && side) {
      // 侧面只看得到近的一片镜片，镜腿往后。
      put(g, stamp('glasses:side', () => paint(grid(['.....11.11.', '....1321221', '11111222221', '.....12221.', '......121..'], -4), ['', '#a82f5c', '#ff8fb4', '#ffffff'])), 0, -18 + bob)
    } else put(g, stamp(a.head, HEADS[a.head]), 0, a.head === 'heart_glasses' ? -18 + bob : headY)
  }
}
// 银剑隔几秒有一道光从剑格滑到剑尖；法杖头上一闪一闪。
function shine(g, key, how, x, y, time) {
  if (!time) return
  const flip = ([u, v]) => how === 'ahead' ? [1 - v, 1 - u] : turned[how]([[u, v]])[0]
  const dot = (u, v, col) => { const [i, j] = flip([u, v]); g.fillStyle = col; g.fillRect(x + i, y + j, 1, 1) }
  if (key === 'silver_sword') {
    const n = Math.floor((time % 3.2) * 18), lean = how === 'ahead' ? 1 : .5, spot = (u, v, col) => { const i = how === 'left' ? 1 - u : u; g.fillStyle = col; g.fillRect(x + i, y + v, 1, 1) }
    const at = k => Math.floor((k + 2) * lean)
    if (n < 11) for (const k of [-1, 0, 1, 2]) spot(at(n) + k, -3 - n, '#ffffff')
    else if (n < 15) { const u = at(13) + 2; for (const [i, j] of [[0, -2], [0, 2], [-2, 0], [2, 0], [0, -1], [0, 1], [-1, 0], [1, 0]]) spot(u + i, -16 + j, '#f2fbff') }
  } else if (key.endsWith('_wand')) {
    const n = Math.floor(time * 2) % 6, spot = [[0, -13], [8, -10], [7, -14], [1, -9]][n]
    if (spot) { const [u, v] = spot, col = '#fff3a6'; dot(u, v, '#ffffff'); if ((time * 4 | 0) & 1) for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) dot(u + i, v + j, col) }
  }
}

// 图标：同一幅像素画铺进 24×24 的格子。没有这件装备时返回空串，由 shop.js 画衣服图标。
const icons = new Map()
export function gearIcon(key) {
  if (icons.has(key)) return icons.get(key)
  let cells = ART[key] ? ART[key]() : HEADS[key] ? HEADS[key]() : null
  if (WINGS[key]) { const right = wing(key, 1).map(([x, y, c]) => [x + 1, y, c]); cells = [...right, ...right.map(([x, y, c]) => [-1 - x, y, c])] }
  if (key === 'red_cape') cells = [...cape('back', 1), ...clasp().map(([x, y, c]) => [x, y - 1, c])]
  if (!cells) return ''
  const xs = cells.map(c => c[0]), ys = cells.map(c => c[1]), x0 = Math.min(...xs), y0 = Math.min(...ys)
  const w = Math.max(...xs) - x0 + 1, h = Math.max(...ys) - y0 + 1, k = 23 / Math.max(w, h)
  const last = new Map(cells.map(c => [c[0] + ',' + c[1], c]))
  const body = '<g stroke="none" shape-rendering="crispEdges" transform="translate(' + ((24 - w * k) / 2).toFixed(2) + ' ' + ((24 - h * k) / 2).toFixed(2) + ') scale(' + k.toFixed(3) + ')">' +
    [...last.values()].map(([x, y, col]) => '<rect x="' + (x - x0) + '" y="' + (y - y0) + '" width="1.04" height="1.04" fill="' + col + '"/>').join('') + '</g>'
  icons.set(key, body)
  return body
}

// ---- 帽子 ---- 画进人物表里（art.js 的 addSheet），原点在格子第 6 行的中线；侧面按朝右画，朝左镜像。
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
    paint(-2, 8, ['.....111.', '....1...1', '11111...1', '....1...1', '.....111.'], [])
  } else if (style === 'glasses' && direction === 3) {
    paint(-6, 8, ['.1111..1111.', '1....11....1', '1....11....1', '1....11....1', '.1111..1111.'], [])
  } else if (style === 'bun') {
    paint(
      -4,
      -3,
      ['..1111..', '.144431.', '14333331', '13333331', '.122221.', '..3333..'],
      ['#805669', '#c9babb', '#f4e3d1'],
    )
  }
}
