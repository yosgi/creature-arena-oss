// 人物的像素画：圆头、大眼睛、粗轮廓；主角都围一条会飘的围巾。全部是自己画的，不用现成的底图。
//
// 一张人物表 24 列 × 2 行，每格 24×32：列 = 朝向（右、上、左、下）× 6 帧，第一行站着呼吸，第二行走路。
// 坐标：x 以人物中线为 0（-12..11），y 是格子里的行（0..31），脚底在第 31 行。
// 手的位置和 gear_art.js 用同一张表，所以剑和盾一定握在手上。朝左由朝右镜像。
import { handAt } from './gear_art.js'

export const INK = '#2a2338'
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

// ---- 每个人的样子 ---- 0–7 是玩家可选的外观（8 个主角都有围巾），8 以后是镇上的人。
const WEAR = { boot: '#5b3b35', belt: '#4a3230', accent: '#fff1c6' }
const someone = (style, hat, skin, hair, eye, top, bottom, extra = {}) => ({ ...WEAR, style, hat, skin, hair, eye, top, bottom, ...extra })
export const PEOPLE = [
  someone('spiky', 'cap', '#ffd3ae', '#8a5446', '#7a4a2c', ['#a93a40', '#e2524a', '#ff8462'], ['#33406a', '#4a5d92'], { scarf: '#ffc94f' }),
  someone('long', 'beret', '#d99a74', '#6d3f52', '#2f8f86', ['#1f7a7c', '#33aa9f', '#74dcc2'], ['#46527c', '#6374a6'], { scarf: '#ff8f6b' }),
  someone('neat', 'phones', '#ffdcc0', '#3f5f9e', '#3b6fd0', ['#3459b0', '#4f83e2', '#8fc3ff'], ['#35384f', '#4d5270'], { scarf: '#f4f1e6' }),
  someone('bob', 'bow', '#ffd9bd', '#f0985a', '#c25a7e', ['#a03f68', '#dc6390', '#ff9dbb'], ['#70405e', '#93557a'], { scarf: '#8fdcc0' }),
  someone('spiky', null, '#ffd3ae', '#6f7d4a', '#5a7a3a', ['#6d5080', '#9a72ab', '#c39ccf'], ['#4b5338', '#6a7550'], { scarf: '#f3b04d' }),
  someone('long', null, '#ffd3ae', '#b0784a', '#8a5a34', ['#96476c', '#c4648a', '#ea93ae'], ['#8a4c38', '#b9704e'], { scarf: '#7fc6d8' }),
  someone('neat', null, '#f0bf98', '#4a4a5a', '#4a5a86', ['#59607e', '#a9a6c6', '#dcd8ea'], ['#383b4e', '#53586f'], { scarf: '#d8545c' }),
  someone('bob', null, '#ffd9bd', '#9a5c40', '#8a4a3a', ['#8a2f42', '#bd4552', '#e27a78'], ['#4f566f', '#737f9c'], { scarf: '#f1e4c4' }),
  someone('neat', 'glasses', '#ffdcc0', '#e6dccb', '#5a6a86', ['#b9c2b4', '#ecedd6', '#fffbea'], ['#5f6a78', '#828e9c']),
  someone('neat', 'bun', '#ffd3ae', '#cbbfc6', '#5a5571', ['#346067', '#4f8a88', '#79b2aa'], ['#5a5571', '#77719a']),
  someone('neat', 'conductor', '#ffd3ae', '#7d4038', '#5a3a34', ['#183e53', '#255875', '#3f7ea0'], ['#25334c', '#3a4c6c'], { accent: '#ffca59' }),
  someone('bob', 'bow', '#ffd9bd', '#a8663e', '#5a7a4a', ['#315f43', '#4f9168', '#83c28e'], ['#315648', '#47745f']),
  someone('spiky', 'mail', '#ffd3ae', '#7a8048', '#4a6a5a', ['#245f6f', '#3a8c9a', '#74bfc4'], ['#29505e', '#3f7280']),
  someone('long', 'bun', '#ffd3ae', '#a97a50', '#7a4a5a', ['#744059', '#a4647f', '#cf93a6'], ['#7d4a3a', '#a86c50']),
  someone('neat', 'glasses', '#eec3a0', '#2c2d3a', '#c8434a', ['#20212c', '#31323f', '#4b4c5e'], ['#1b1c26', '#2a2b38'], { accent: '#c8434a' }),
  someone('neat', 'conductor', '#f0c6a6', '#4a3440', '#765f89', ['#201f2c', '#34324a', '#524f70'], ['#1a1a26', '#2a2938'], { accent: '#a58ac0' }),
]
const hex = c => '#' + c
/** 第 look 个人穿上某套衣服（art.js 的 OUTFIT_LOOKS）以后的样子；bare 摘掉帽子（戴了别的头饰时）。 */
export function lookOf(look, outfit = null, bare = false) {
  const who = PEOPLE[look]
  if (!outfit) return { ...who, bare, hat: bare ? null : who.hat }
  const top = [outfit.top0, outfit.top1, outfit.top2].map(hex), bottom = [outfit.bottom0, outfit.bottom1].map(hex)
  return { ...who, top, bottom, accent: hex(outfit.accent1), bare, hat: bare ? null : outfit.hat, skirt: outfit.skirt, armor: outfit.armor }
}

// 一格画布，四周各多留 12 格，画出格子的部分最后不搬过去。用数字下标：进枫桥镇时要一口气画好多套衣服。
const WIDE = 48, TALL = 56, at = (x, y) => (y + 12) * WIDE + x + 24
class Pixels {
  constructor() { this.dots = new Array(WIDE * TALL).fill('') }
  set(x, y, c) { this.dots[at(x, y)] = c }
  has(x, y) { return this.dots[at(x, y)] !== '' }
  // 一个部件：先描一圈粗轮廓，再填颜色；后画的部件盖住先画的，接缝处自然有一条线。
  part(cells, ink = INK) {
    if (ink) for (const [x, y] of cells) { const n = at(x, y); this.dots[n + 1] = this.dots[n - 1] = this.dots[n + WIDE] = this.dots[n - WIDE] = ink }
    for (const [x, y, c] of cells) this.dots[at(x, y)] = c
  }
}
const grid = (rows, x0, y0, colors) => rows.flatMap((row, y) => [...row].flatMap((n, x) => n === '.' ? [] : [[x + x0, y + y0, colors[n] || n]]))
const box = (x, y, w, h, c) => Array.from({ length: w * h }, (_, n) => [x + n % w, y + (n / w | 0), typeof c === 'function' ? c(n % w, n / w | 0) : c])

// ---- 头 ---- 每种发型三个角度，16 格宽（x -8..7），从头顶往上一行开始画。H 亮、h 中、d 暗。
const HAIR = {
  spiky: {
    front: ['.....hh...hh....', '...hhHHhhhHhh...', '.hhHHHHHHhhhhh..', '.hHHHHHhhhhhhhd.', 'hhHHHhhhhhhhhhdd', 'hhHhhhhhhhhhhhdd', 'hhhhhhdhhhhdhhdd', 'hhdhd..hhd..hddd', 'hd............dd', 'd..............d'],
    side: ['....hh...hh.....', '..hhHHhhhHHhh...', '.hhHHHHHHHhhhh..', 'hhHHHHHhhhhhhhh.', 'hhHHhhhhhhhhhhh.', 'hhHhhhhhhhhhhhhh', 'dhhhhhhhhdhhdhh.', 'dhhhhhhhd..h..h.', 'ddhhhhhd........', '.ddhhhd.........', '..dddd..........', '...dd...........'],
    back: ['....hh...hh.....', '...hhHHhhHHhh...', '.hhHHHHHHhhhhh..', '.hHHHHHhhhhhhhd.', 'hhHHHhhhhhhhhhdd', 'hhHhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'dhhhhhhhhhhhhhdd', '.dhhdhhhdhhhdhd.', '..dddhhddhhddd..', '....dd..dd......'],
  },
  long: {
    front: ['................', '...hhhhhhhhhh...', '.hhHHHHHhhhhhh..', '.hHHHHHhhhhhhhd.', 'hhHHHhhhhhhhhhdd', 'hhHhhhhhhhhhhhdd', 'hhhhhhhhdhhhhhdd', 'hhhhd..dd.hhhhdd', 'hhh..........hdd', 'hhd..........hdd', 'hhd..........hdd', 'hhd..........hdd', 'hhhd........hhdd', 'hhhh........hhdd', '.hhd........hdd.'],
    side: ['................', '...hhhhhhhhh....', '.hhHHHHHhhhhhh..', 'hhHHHHhhhhhhhhh.', 'hHHHhhhhhhhhhhh.', 'hHHhhhhhhhhhhhhh', 'hHhhhhhhhhhhdhh.', 'hhhhhhhhhd...h..', 'hhhhhhhhd.......', 'hhhhhhhhd.......', 'hhhhhhhhd.......', 'dhhhhhhhd.......', 'dhhhhhhd........', 'ddhhhhhd........', '.ddhhhd.........', '..dddd..........'],
    back: ['................', '...hhhhhhhhhh...', '.hhHHHHHhhhhhh..', '.hHHHHHhhhhhhhd.', 'hhHHHhhhhhhhhhdd', 'hhHhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhdhhhhhhhdhhdd', 'hhhdhhhhhhhdhhdd', '.hhddhhhhhddhdd.', '..hdddhhhdddhd..', '....ddddddd.....'],
  },
  neat: {
    front: ['................', '...hhhhhhhhhh...', '.hhHHHHHHhhhhh..', '.hHHHHHHHhhhhhd.', 'hhHHHHHhhhhhhhdd', 'hhHHhhhhhhhhhhdd', 'hhhhhhhhhhd.hhdd', 'hhhhhhhd.....hdd', 'hd............dd'],
    side: ['................', '...hhhhhhhhh....', '.hhHHHHHHhhhhh..', 'hhHHHHHHhhhhhhh.', 'hhHHHhhhhhhhhhh.', 'hhHhhhhhhhhhhhhh', 'dhhhhhhhhhhhdhh.', 'dhhhhhhhd.......', 'ddhhhhhd........', '.ddhhhd.........', '..dddd..........'],
    back: ['................', '...hhhhhhhhhh...', '.hhHHHHHHhhhhh..', '.hHHHHHhhhhhhhd.', 'hhHHHhhhhhhhhhdd', 'hhHhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'dhhhhhhhhhhhhhdd', '.dhhhhhhhhhhhdd.', '..ddddddddddd...'],
  },
  bob: {
    front: ['.......h........', '...hhhhhhhhhh...', '.hhHHHHHhhhhhh..', '.hHHHHHhhhhhhhd.', 'hhHHHhhhhhhhhhdd', 'hhHhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhdhd.dd.dhdhdd', 'hhd..........hdd', 'hhd..........hdd', 'hhhd........hhdd', '.hhh........hdd.', '..hd........hd..'],
    side: ['......h.........', '...hhhhhhhhh....', '.hhHHHHHhhhhhh..', 'hhHHHHhhhhhhhhh.', 'hHHHhhhhhhhhhhh.', 'hHHhhhhhhhhhhhhh', 'hHhhhhhhhhhhhhh.', 'hhhhhhhhhdhhdhd.', 'hhhhhhhhd.......', 'hhhhhhhhd.......', 'dhhhhhhhhd......', 'ddhhhhhhd.......', '.dddddddd.......'],
    back: ['.......h........', '...hhhhhhhhhh...', '.hhHHHHHhhhhhh..', '.hHHHHHhhhhhhhd.', 'hhHHHhhhhhhhhhdd', 'hhHhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'hhhhhhhhhhhhhhdd', 'dhhhhhhhhhhhhhdd', '.dhhhhhhhhhhhdd.', '..ddddddddddd...'],
  },
}
const SKULL = {
  front: ['...ssssssss...', '.ssssssssssss.', ...Array(8).fill('ssssssssssssss'), '.ssssssssssst.', '..tsssssssst..'],
  side: ['...ssssssss...', '.ssssssssssss.', ...Array(7).fill('ssssssssssssss'), 'ssssssssssssss', '.tssssssssss..', '...ttsssssst..'],
}
// 头盔：把头发和耳朵整个包住，只留脸。L 亮、m 中、D 暗、g 描金、G 描金暗面、o 盔缝、r/R 羽饰。
const HELM = {
  front: ['......rRR.......', '.....rrrRR......', '.....rrrRR......', '....gggggggg....', '..LLLLmgGmmmDD..', '.LLLLLmgGmmmmDD.', 'LLLLmmmgGmmmmmDD', 'LLLmmmmgGmmmmmDD', 'gggggggggggggggG', 'LLoooooooooooomD', 'LLo..........omD', 'LLm..........mmD', 'LLm..........mmD', 'LmmL........LmDD', '.mmmL......LmDD.', '..mmmm....mmDD..'],
  side: ['..rrrRR.........', '.rrrrrRRR.......', 'rrRR.rrRRR......', 'rR..gggggggg....', '.LLLLLLmmmmmmD..', 'LLLLLLmmmmmmmmD.', 'LLLLmmmmmmmmmmDD', 'LLLmmmmmmmmmmmmD', 'gggggggggggggggG', 'LLmmmmmmoooooooo', 'LLmmgGmmo.......', 'LmmmGGmmL.......', 'LmmmmmmmL.......', 'DmmmmmmmmL......', '.DDmmmmmmmmL....', '...DDDDmmmmm....'],
  back: ['......RRr.......', '.....RRrrr......', '.....RRrrr......', '....ggRrrggg....', '..LLLLRrrmmmDD..', '.LLLLLRrrmmmmDD.', 'LLLLmmRrrmmmmmDD', 'LLLmmmRRrmmmmmDD', 'gggggggRgggggggG', 'LLmmmmmmmmmmmmDD', 'LLmmmmmmmmmmmmDD', 'LmmmmmmmmmmmmmDD', 'LmmmmmmmmmmmmDDD', 'DmmmmmmmmmmmmDDD', '.DmmDmmmDmmmDDD.', '..DDDDDDDDDDDD..'],
}
function head(p, s, view, top) {
  const skin = { s: s.skin, t: shade(s.skin, -.16) }, hair = { H: shade(s.hair, .22), h: s.hair, d: shade(s.hair, -.28) }, helm = s.armor
  const metal = helm && { L: s.top[2], m: s.top[1], D: s.top[0], o: shade(s.top[0], -.45), g: helm.trim, G: shade(helm.trim, -.3), r: helm.plume, R: shade(helm.plume, -.28) }
  const cover = helm && !s.bare ? HELM[view] : null
  if (view === 'back') return p.part(cover ? grid(cover, -8, top - 4, metal) : grid(HAIR[s.style].back, -8, top - 1, hair))
  p.part(grid(SKULL[view], -7, top, skin))
  // 眼睛两格宽、三格高：上面一点高光，下面透出每个人自己的眼睛颜色。
  const eye = (x, y) => { p.set(x, y, '#ffffff'); p.set(x + 1, y, INK); p.set(x, y + 1, INK); p.set(x + 1, y + 1, INK); p.set(x, y + 2, s.eye); p.set(x + 1, y + 2, INK) }
  const blush = shade(s.skin, -.02).replace(/^#(..)(..)(..)$/, (_, r, g, b) => '#' + r + Math.round(parseInt(g, 16) * .82).toString(16).padStart(2, '0') + Math.round(parseInt(b, 16) * .82).toString(16).padStart(2, '0'))
  if (view === 'front') {
    eye(-4, top + 6); eye(2, top + 6)
    for (const x of [-6, -5, 4, 5]) p.set(x, top + 9, blush)
    p.set(-1, top + 10, shade(s.skin, -.32)); p.set(0, top + 10, shade(s.skin, -.32))
  } else {
    eye(3, top + 6)
    p.set(1, top + 9, blush); p.set(2, top + 9, blush); p.set(5, top + 10, shade(s.skin, -.32))
  }
  if (cover) p.part(grid(cover, -8, top - 4, metal))
  else p.part(grid(HAIR[s.style][view], -8, top - 1, hair), null), rim(p, grid(HAIR[s.style][view], -8, top - 1, hair))
}
// 头发只在外侧描边：压在脸上的发梢不描，脸才干净。
function rim(p, cells) {
  for (const [x, y] of cells) for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) if (!p.has(x + i, y + j)) p.set(x + i, y + j, INK)
}

// ---- 身体 ----
const lerp = (a, b, k) => Math.round(a + (b - a) * k)
function arm(p, s, from, hand, back = false) {
  const [x0, y0] = from, [x1, y1] = hand, cells = [], n = Math.max(1, y1 - y0)
  const col = back ? s.top[0] : s.top[1], lit = back ? s.top[0] : s.top[2]
  for (let k = 0; k < n; k++) { const x = lerp(x0, x1, k / n); cells.push([x, y0 + k, lit], [x + 1, y0 + k, col]) }
  const glove = s.armor ? s.top[2] : s.skin
  cells.push(...box(x1, y1, 2, 2, (u, v) => v || back ? shade(glove, -.14) : glove))
  p.part(cells, s.line)
}
function leg(p, s, x, lift, dx, w = 3, back = false) {
  const c = back ? s.bottom[0] : s.bottom[1], boot = s.armor ? s.top[1] : s.boot
  p.part([...box(x + (dx >> 1), 27, w, 2, c), ...box(x + dx, 29 - lift, w + (dx > 0 ? 1 : 0), 2, (u, v) => v ? shade(boot, -.25) : boot)])
}
// 步子：0、1 帧左脚（侧面是近的那条）往前，3、4 帧换右脚，2、5 帧两脚并拢。
const STEP = [1, 1, 0, -1, -1, 0]
function frame(spec, direction, walking, n) {
  // 胳膊、衣服里面的线用衣服自己的深色，只有最外圈是墨色。
  const s = { ...spec, line: shade(spec.top[0], -.42) }
  const p = new Pixels(), view = direction === DOWN ? 'front' : direction === UP ? 'back' : 'side'
  const lifted = walking ? n % 3 === 1 : n === 2 || n === 3, bob = lifted ? -1 : 0, step = walking ? STEP[n] : 0
  const hand = who => { const [x, y] = handAt(direction === LEFT ? RIGHT : direction, walking, n, who); return [x - 8, y] }
  const top = 9 + bob, sway = walking ? [0, 1, 2, 1, 0, 1][n] : [0, 0, 1, 1, 0, 0][n]
  const [d, m, l] = s.top, dress = s.skirt
  const cloth = (x, y) => x < 2 ? l : x > 5 ? d : m
  const scarf = s.scarf && { a: s.scarf, b: shade(s.scarf, -.25), c: shade(s.scarf, .28) }
  const body = w => {
    const x0 = -w / 2
    p.part(box(x0, 21 + bob, w, 6 - bob, (x, y) => cloth(x * 8 / w, y)))
    if (view !== 'side') for (let x = x0; x < x0 + w; x++) p.set(x, 26, s.armor ? shade(d, -.3) : s.belt)
    if (s.armor) {
      // 胸甲：中间一道棱、金边和一颗宝石。
      if (view === 'front') { for (let y = 22; y < 26; y++) p.set(0, y + bob, d); p.set(-1, 23 + bob, s.armor.trim); p.set(0, 23 + bob, s.armor.plume); p.set(-1, 24 + bob, s.armor.trim); p.set(0, 24 + bob, shade(s.armor.trim, -.3)) }
      if (view === 'back') for (let y = 22; y < 26; y++) p.set(0, y + bob, d)
    } else if (view === 'front' && !dress) { p.set(-1, 23 + bob, s.accent); p.set(0, 23 + bob, s.accent); p.set(0, 24 + bob, shade(s.accent, -.2)) }
  }
  const skirt = () => {
    if (!dress) return
    const cells = []
    for (let y = 0; y < 5; y++) { const half = 4 + (y + 1 >> 1); for (let x = -half; x < half; x++) cells.push([x + (y > 2 ? step : 0) * (view === 'side' ? 1 : 0), 25 + y, y === 4 ? dress[2] : (x + 12) % 3 === 0 ? dress[0] : dress[1]]) }
    p.part(cells)
  }
  // 护肩：一边一块圆的，压在胳膊上。
  const pauldron = x => s.armor && p.part([...box(x, 21 + bob, 4, 2, (u, v) => u < 2 && !v ? l : m), ...box(x, 23 + bob, 4, 1, s.armor.trim)])
  const wrap = () => {
    if (!scarf || s.armor) return
    if (view === 'back') p.part([...box(-5, 20 + bob, 10, 2, (x, y) => y ? scarf.b : scarf.a), ...box(1 + (sway > 1), 22 + bob, 2, 4, (x, y) => y === 3 ? scarf.c : scarf.a), ...box(-2 + (sway > 0), 22 + bob, 2, 3, (x, y) => y === 2 ? scarf.c : scarf.b)])
    else {
      const cells = box(view === 'side' ? -4 : -5, 21 + bob, view === 'side' ? 8 : 10, 2, (x, y) => y ? scarf.b : x < 5 ? scarf.c : scarf.a)
      p.part(cells, null); rim(p, cells)
      if (view === 'front') p.part(box(2, 23 + bob, 2, 3, (x, y) => y === 2 ? scarf.c : x ? scarf.b : scarf.a), s.line)
    }
  }
  // 侧面时围巾的尾巴往后飘，走路飘得更高。
  const tail = () => {
    if (!scarf || s.armor || view !== 'side') return
    const cells = []
    for (let k = 0; k < (walking ? 6 : 4); k++) { const y = 21 + bob + (walking ? Math.round(Math.sin((k + sway) * 1.1) * .8) : k >> 1); cells.push([-5 - k, y, k > 3 || !walking && k === 3 ? scarf.c : scarf.a], [-5 - k, y + 1, scarf.b]) }
    p.part(cells)
  }
  if (view === 'side') {
    const near = -step, far = step
    leg(p, s, -1 + far, 0, far * 2, 3, true)
    arm(p, s, [1, 22 + bob], hand('left'), true)
    leg(p, s, -2 + near, lifted && walking ? 1 : 0, near * 2)
    tail(); body(6); skirt()
    head(p, s, view, top); wrap()
    arm(p, s, [-1, 22 + bob], hand('right')); pauldron(-3)
  } else {
    leg(p, s, -4, step > 0 && lifted ? 1 : 0, 0); leg(p, s, 1, step < 0 && lifted ? 1 : 0, 0)
    const [a, b] = view === 'front' ? ['right', 'left'] : ['left', 'right']
    body(8)
    arm(p, s, [-6, 22 + bob], hand(a)); arm(p, s, [4, 22 + bob], hand(b))
    skirt(); pauldron(-8); pauldron(4)
    if (view === 'back') wrap()
    head(p, s, view, top)
    if (view === 'front') {
      wrap()
      // 甩到身前的手压在围巾上面。
      for (const who of [a, b]) for (const [x, y, c] of box(...hand(who), 2, 2, (u, v) => shade(s.armor ? s.top[2] : s.skin, v ? -.14 : 0))) p.set(x, y, c)
    }
  }
  return p
}

/** 画一整张人物表。s：{ skin, hair, style, eye, top:[暗,中,亮], bottom:[暗,亮], boot, belt, accent, scarf, skirt, armor:{trim,plume}, bare }。 */
export function paintTrainer(g, s) {
  for (const walking of [false, true]) for (const direction of [RIGHT, UP, DOWN]) for (let n = 0; n < 6; n++) {
    const { dots } = frame(s, direction, walking, n), y0 = walking ? 32 : 0, x0 = (direction * 6 + n) * 24 + 12, left = (LEFT * 6 + n) * 24 + 11
    for (let y = 0; y < 32; y++) for (let x = -12; x < 12; x++) {
      const c = dots[at(x, y)]
      if (!c) continue
      g.fillStyle = c; g.fillRect(x0 + x, y0 + y, 1, 1)
      if (direction === RIGHT) g.fillRect(left - x, y0 + y, 1, 1)
    }
  }
}
