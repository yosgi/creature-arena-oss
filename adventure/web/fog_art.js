// 城外雾林《雾是谁的家》的人和景：栖婆婆（站着梳毛、歇着、睡着、去世）、雾面狐（跟着人、陷在沟里、梳毛）、
// 双弹瓦斯和幼崽、湖东雾桥的桥栏、人挖的浅沟。人物用像素表，第一次用到时烤成小图；动作只看时间和人的位置，不存状态。

const INK = { 0: '#3a2b38', 1: '#f1eeee', 2: '#c3bcc8', 3: '#f4cba6', 4: '#d9a07e', 5: '#8a5674', 6: '#64405c', 7: '#f8edd0', 8: '#d9c49c', 9: '#c58536', a: '#4f8f8c', b: '#376a6d', c: '#ec9d8c', d: '#54382f' }
const HEAD = [
  '......000000......',
  '.....01111110.....',
  '.....01211210.....',
  '....0022222200....',
  '...011111111110...',
  '..01111111111110..',
  '.0111121111211110.',
  '.0112233333322110.',
  '.0123333333333210.',
  '001233033330332100',
  '012233033330332210',
  '0123cc333333cc3210',
  '.0123333443333210.',
  '..00133333333100..',
  '...000444444000...',
]
// 闭着眼睛的头只换两行。
const SHUT = HEAD.map((row, n) => n === 9 ? '001233333333332100' : n === 10 ? '012230033330032210' : row)
const BODY = [
  '..0aa03333330aa0..',
  '.0aaaaa0000aaaaa0.',
  '0aabaaaaaaaaaabaa0',
  '0aa5baaaaaaaab5aa0',
  '0aa50baaaaaab05aa0',
  '0b55077777777055b0',
  '055507777777705550',
  '033007777777700330',
  '.0007777777777000.',
  '..05777777777750..',
  '..05777788777750..',
  '..05788888888750..',
  '..06666666666660..',
  '...00dd0000dd00...',
  '....0000..0000....',
]
// 坐着：裙摆铺开，手放在膝上。
const LAP = [
  '..0aa03333330aa0..',
  '.0aaaaa0000aaaaa0.',
  '0aabaaaaaaaaaabaa0',
  '0aabbaaaaaaaabbaa0',
  '0a55077777777055a0',
  '055507733337705550',
  '066077744447770660',
  '.0557777777777550.',
  '055777777777777550',
  '056888888888888650',
  '.0666dd0000dd6660.',
  '..000000..000000..',
]
// 雾面狐的两个姿势取自它自己的精灵图（趴下、挣扎），朝左；趴着的不画腿。
const LYING = [
  '.....0..................',
  '....010.............00..',
  '...00230...........0450.',
  '..046620..........07850.',
  '.0496330000000..007aa80.',
  '.0b9632266666600633aa70.',
  '06cd666663333333333370..',
  '02eb21776633333333360...',
  '.08f21gga66632236610....',
  '..0000hig6662ji20000....',
  '....00000000000000......',
]
const LYING_INK = { 0: '#18121c', 1: '#8e7d9e', 2: '#62546c', 3: '#d8cdf1', 4: '#f2f4f8', 5: '#fafcff', 6: '#b8a8d0', 7: '#ece6f4', 8: '#7d7e81', 9: '#eceaf5', a: '#f7f4ff', b: '#dcdae5', c: '#bebdc7', d: '#e5e4ef', e: '#aeacb6', f: '#a5a3ab', g: '#7c767f', h: '#6b5980', i: '#a499c3', j: '#8a7aa8', k: '#4a3b57' }
const TRAPPED = [
  '.......0.................',
  '......010................',
  '......020................',
  '...000020................',
  '..0345620...........0....',
  '.07845620..........090...',
  '02a3455620.........09b00.',
  '.0c3222200000.....0defbb0',
  '..0g61215555200.00hdijc0.',
  '...006655555555022hddi0..',
  '....012225555552222hdh0..',
  '....0h1222255551222200...',
  '....0kh1122222221100.....',
  '...0kl000611111000.......',
  '...0kl0..00kk00..........',
  '...0kl0...0kl0...........',
  '....00....0ml0...........',
  '...........0m0...........',
  '............0............',
]
const TRAPPED_INK = { 0: '#18121c', 1: '#8e7d9e', 2: '#b8a8d0', 3: '#dcdae5', 4: '#eceaf5', 5: '#d8cdf1', 6: '#62546c', 7: '#b7b5c0', 8: '#e5e4ef', 9: '#f2f4f8', a: '#bebdc7', b: '#fafcff', c: '#7d7e81', d: '#ece6f4', e: '#c5c4ca', f: '#f9faff', g: '#b7b9bc', h: '#b4aeb9', i: '#f7f4ff', j: '#f3f4fa', k: '#4a3b57', l: '#8a7aa8', m: '#6b5980' }

const baked = new Map()
function image(art, name, rows, ink) {
  if (!baked.has(name)) baked.set(name, art.bake(rows[0].length, rows.length, g => rows.forEach((row, y) => [...row].forEach((k, x) => {
    if (k === '.') return
    g.fillStyle = ink[k]
    g.fillRect(x, y, 1, 1)
  }))))
  return baked.get(name)
}
// 底边中点放在 (x, y)，放大 k 倍；flip 左右翻，lean 是绕底边中点转的角度。
function stamp(art, c, name, rows, ink, x, y, { k = 1, flip = false, lean = 0 } = {}) {
  c.save()
  c.imageSmoothingEnabled = false
  c.translate(Math.round(x * 2) / 2, Math.round(y * 2) / 2)
  c.rotate(lean)
  c.scale(flip ? -k : k, k)
  c.drawImage(image(art, name, rows, ink), -rows[0].length / 2, -rows.length)
  c.restore()
}
const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), mix = (a, b, k) => a + (b - a) * k
const ease = k => { k = clamp(k, 0, 1); return k * k * (3 - 2 * k) }

function comb(art, x, y) {
  const { rect } = art
  rect(x - 5, y - 1, 10, 2, '#7a4b22'); rect(x - 4, y - 1, 8, 1, '#c58536')
  for (let n = -4; n < 5; n += 2) rect(x + n, y + 1, 1, 3, '#c58536')
}
// 头上飘的小 z：只有睡着才画。
function snore(c, x, y, t) {
  c.save()
  c.textAlign = 'left'
  c.fillStyle = '#fff8cc'
  for (let n = 0; n < 2; n++) {
    const k = (t * .35 + n * .5) % 1
    c.globalAlpha = Math.sin(k * Math.PI)
    c.font = 'bold ' + Math.round(7 + k * 4) + 'px system-ui'
    c.fillText('z', x + k * 9 + n * 2, y - k * 15)
  }
  c.restore()
}

// 栖婆婆。pose：stand 站着；rest 坐着歇，闭着眼；sleep 睡着，呼吸一起一伏、手搭在雾面狐背上；
// gone 去世了：头低低垂着，不再有呼吸和小 z，手松开落在身边，梳子掉在手旁。
// tool：手里有没有梳子。站着时她总在一下一下地梳，这是她的习惯动作；没有梳子，手也还在那样动。
export function granny(art, c, u, v, { pose = 'stand', tool = false, pet = false } = {}, t = 0) {
  art.figure?.(9, u, v)
  art.oval(u, v, 9, 2.6, '#14263455')
  if (pose === 'stand') {
    const swing = Math.sin(t * 2.6)
    stamp(art, c, 'body', BODY, INK, u, v)
    stamp(art, c, 'head', HEAD, INK, u, v - 14)
    if (pet) return comb(art, u + 14 + swing * 5, v - 8)
    // 一手托着从雾面狐身上梳下来的一撮毛，一手梳。
    art.oval(u - 2, v - 6, 5.5, 3, '#3a2b38'); art.oval(u - 2, v - 6.5, 4.5, 2.2, '#d8cdf1')
    if (tool) comb(art, u + swing * 4, v - 10 + Math.abs(swing))
    art.oval(u + 3 + swing * 4, v - 9, 2, 1.8, '#f4cba6')
    return
  }
  const breath = pose === 'gone' ? 0 : Math.sin(t * 1.5) * .6
  stamp(art, c, 'lap', LAP, INK, u, v + 2)
  if (pose === 'gone') {
    stamp(art, c, 'shut', SHUT, INK, u - 1, v - 5, { lean: -.09 })
    art.line(u - 8, v - 5, u - 13, v + 1, '#64405c', 3)
    art.oval(u - 14, v + 2, 2.2, 1.7, '#e8c4a8')
    comb(art, u - 23, v + 2)
    return
  }
  stamp(art, c, 'shut', SHUT, INK, u + (pose === 'sleep' ? 1 : 0), v - 8 + breath, { lean: pose === 'sleep' ? .08 : 0 })
  if (pose === 'sleep') {
    comb(art, u - 3, v - 4)
    snore(c, u + 10, v - 27, t)
  }
}
// 睡着的栖婆婆搭在雾面狐背上的那只手，画在雾面狐之后。
export function restingHand(art, u, v) {
  art.line(u + 8, v - 7, u + 17, v - 6, '#8a5674', 3.4)
  art.oval(u + 18, v - 6, 2.4, 1.9, '#f4cba6')
}
// 对话框里栖婆婆的头像。画布内坐标 48×48。
export function grannyPortrait(art, canvas) {
  const g = canvas.getContext('2d')
  g.imageSmoothingEnabled = false
  g.clearRect(0, 0, canvas.width, canvas.height)
  g.drawImage(image(art, 'body', BODY, INK), -1, 34, 45, 37)
  g.drawImage(image(art, 'head', HEAD, INK), -1, 1, 45, 37)
}

// 趴着的雾面狐。它的习惯动作：眼睛不好，趴下时总要把下巴搁在熟悉的人的鞋上。(x, y) 是下巴的位置，right 表示头朝右。
export function lyingFox(art, c, x, y, right = false, t = 0) {
  const u = x + (right ? -13 : 13)
  art.oval(u, y + 1, 15, 3, '#18273950')
  stamp(art, c, 'lying', LYING, LYING_INK, u, y + 1 + Math.sin(t * 1.7) * .4, { k: 1.25, flip: right })
}
// 跟着人走的雾面狐。人一站住，它就自己走到那个人脚边趴下；身上缠着的泥和枯叶一簇簇画出来，梳一下掉一簇。
// 位置按座位记（heel），两个镜头画同一只时同一刻只推进一次。trail 是随行位置，at 是带着它的人的脚下，moving 是人在不在走。
const heels = new Map()
export function heel(seat, trail, at, moving, t) {
  const old = heels.get(seat), far = old && Math.hypot(old.x - trail[0], old.y - trail[1]) > 170
  const right = at[0] > (old && !far ? old.x : trail[0])
  const [gx, gy] = moving ? trail : [at[0] + (right ? -20 : 20), at[1] + 2]
  const s = !old || far || t < old.t ? { x: trail[0], y: trail[1], face: 0 } : old, dt = clamp(t - (s.t ?? t), 0, .1)
  const dx = gx - s.x, dy = gy - s.y, d = Math.hypot(dx, dy), step = Math.min(d, (moving ? 170 : 90) * dt)
  if (d > .01) { s.x += dx / d * step; s.y += dy / d * step }
  if (d > 3) s.face = (Math.round(Math.atan2(-dx, dy) * 4 / Math.PI) + 8) % 8
  s.t = t
  s.lying = !moving && d <= 3
  s.right = at[0] > s.x
  heels.set(seat, s)
  return s
}
export function followFox(art, c, id, s, care, t) {
  const { x, y, lying } = s
  if (lying) lyingFox(art, c, x + (s.right ? 13 : -13), y, s.right, t)
  else art.sprite(id, x, y, s.face, 'Walk', 1.15, t, false, true)
  if (!care) return
  const back = lying ? y - 8 : y - 14
  for (let n = 0; n < care.left; n++) {
    const a = x - 7 + n * 7, b = back + (n % 2) * 3
    art.oval(a, b, 2.8, 2.2, '#5a4128'); art.line(a - 2, b - 1, a + 3, b - 4, n % 2 ? '#a8713a' : '#6f7f3c', 1.6)
  }
  if (!care.stroke) return
  comb(art, x + Math.sin(t * 9) * 9, back - 3)
  for (let n = 0; n < 3; n++) {
    const k = (t * 1.6 + n / 3) % 1
    art.oval(x - 8 + n * 8, back + k * 14, 1.5, 1.2, '#a8713a')
  }
}

// 人挖的浅沟：从河边一直挖到洼地，沟底还有一点泥水。(u, v) 是陷住雾面狐的那一头。画在地面上。
export function ditch(art, u, v) {
  const { oval, rect } = art
  // 先画整条沟沿，再画沟壁和沟底，免得一节一节叠成木头的样子。
  const run = (r, h, dy, color) => { for (let n = 0; n < 44; n++) oval(u - 86 + n * 2, v + dy + Math.sin(n * .22) * 2.5, r, h, color) }
  run(9, 9, 1, '#8a6a44'); oval(u + 4, v, 19, 11.5, '#8a6a44')
  run(7.5, 7, 0, '#5b4229'); oval(u + 4, v - .5, 17, 9.5, '#5b4229')
  run(6.5, 3.6, 1.5, '#33291f')
  oval(u + 4, v + 1, 14, 6, '#33291f'); oval(u + 2, v + 2.5, 9, 2.6, '#4d6a6d'); oval(u - 1, v + 2, 3.5, .8, '#8fb3b2')
  // 沟沿上翻出来的土块和一截旧木桩：看得出是人挖的。
  for (const [x, y] of [[-62, -11], [-40, 11], [-18, -12], [18, -13], [26, 8]]) { oval(u + x, v + y, 4, 2.4, '#6f5233'); oval(u + x - 1, v + y - 1, 2.6, 1.3, '#a5845a') }
  rect(u - 53, v - 21, 4, 14, '#3f2f22'); rect(u - 52, v - 21, 2, 12, '#96724a'); rect(u - 56, v - 19, 10, 2, '#c94f3d')
}
// 陷在沟里的雾面狐：后腿没在泥里，一下一下往外挣；人走近就往后缩。
export function trappedFox(art, c, u, v, me, t) {
  const d = Math.hypot(me[0] - u, me[1] - v), shy = clamp((70 - d) / 40, 0, 1)
  const pull = Math.max(0, Math.sin(t * 3.4)) * (Math.sin(t * .9) > -.3 ? 1 : 0)
  c.save()
  c.beginPath(); c.rect(u - 40, v - 50, 80, 52); c.clip()
  stamp(art, c, 'trapped', TRAPPED, TRAPPED_INK, u + 2 + shy * 3 * Math.sign(u - me[0] || 1) - pull * 1.5, v + 9 - pull * 1.5, { k: 1.35, lean: .16 - pull * .05 })
  c.restore()
  // 前沿的泥盖住没进去的腿。
  art.oval(u + 5, v + 5, 15, 4.6, '#5b4229'); art.oval(u + 5, v + 6.5, 14, 3.4, '#7a5c39')
  if (pull > .4) for (const n of [-1, 0, 1]) art.oval(u + 10 + n * 6, v - 3 - pull * 6 - Math.abs(n) * -2, 1.4, 1.4, '#4b3722')
}

// 双弹瓦斯和幼崽。它的习惯动作：有只小的总想往外飘，它绕到外面，把小的拢回身后。
// mood：guard 守着（人走近就挡到前面，小的全缩到它背后）；calm 认得你了，不再挡，小的会凑过来；
// left 它不在了，剩下的挤在一起，最前面空着；brave 最小的那只学着它挡在最前面。
const NEST = [[-20, -13], [18, -15], [-2, -22], [27, -3]]
export function herd(art, ids, u, v, me, mood, boss, t) {
  const dx = me[0] - u, dy = me[1] - v, d = Math.hypot(dx, dy) || 1, near = clamp((112 - d) / 36, 0, 1)
  const look = (Math.round(Math.atan2(-dx, dy) * 4 / Math.PI) + 8) % 8
  const alone = mood === 'left' || mood === 'brave', cycle = (t % 7) / 7
  // 跑远的那只（第 3 只）：0–.35 往外飘，.35–.5 它绕过去，.5–.75 一起回来。
  const out = mood === 'guard' ? (cycle < .35 ? ease(cycle / .35) : cycle < .5 ? 1 : 1 - ease((cycle - .5) / .25)) * (1 - near) : 0
  const fetch = mood === 'guard' ? (cycle < .3 ? 0 : cycle < .5 ? ease((cycle - .3) / .2) : cycle < .75 ? 1 - ease((cycle - .5) / .25) : 0) * (1 - near) : 0
  const items = []
  NEST.forEach(([a, b], n) => {
    let x = u + a, y = v + b, size = .5, bob = Math.sin(t * 1.6 + n * 2) * 2
    if (n === 3) { x += out * 26; y += out * 15 }
    if (mood === 'guard') {
      // 缩到它背后：人在哪边，就躲到另一边。
      x = mix(x, u - dx / d * 27 + (n - 1.5) * 19, near); y = mix(y, v - dy / d * 26 - 15 + (n % 2) * 7, near)
    } else if (mood === 'calm') {
      x = mix(x, u + dx * .55 + (n - 1.5) * 13, near * clamp(d / 40 - .4, 0, 1)); y = mix(y, v + dy * .55 - 6 + (n % 2) * 8, near * clamp(d / 40 - .4, 0, 1))
    } else {
      x = u + a * .62; y = v + b * .8; bob = Math.sin(t * 9 + n) * .5
      if (mood === 'brave' && n === 3) { x = u; y = v + 6; size = .56 + Math.max(0, Math.sin(t * 2.2)) * .09; bob = 0 }
    }
    items.push([y, () => art.sprite(ids.koffing, x, y + bob, mood === 'left' ? (a < 0 ? 2 : 6) : near || mood === 'brave' ? look : n % 2 ? 6 : 2, 'Idle', size)])
  })
  if (!alone) {
    const x = mix(u + fetch * 66, u + dx / d * 10, mood === 'guard' ? near : 0), y = mix(v + fetch * 16, v + dy / d * 7, mood === 'guard' ? near : 0)
    items.push([y, () => {
      if (boss) art.glow(x, y - 12, 35, '#ffb05755')
      const size = art.imgs[ids.weezing + 'Idle']?.bounds
      art.sprite(ids.weezing, x, y + Math.sin(t * 2) * 2, near ? look : fetch > .1 ? 6 : 0, 'Idle', size ? Math.min(2, 50 / Math.max(size.width, size.height)) : 1.4)
    }])
  } else if (mood === 'left') {
    // 它原来的位置：只剩一圈散不开的薄雾。
    for (let n = 0; n < 4; n++) art.oval(u + Math.sin(t * .5 + n * 1.6) * 13, v + 5 + Math.cos(t * .4 + n) * 4, 10, 3, '#e6eef02e')
  }
  items.sort((a, b) => a[0] - b[0]).forEach(i => i[1]())
}

// 背风的老树根：雾面狐躲在这里。画在地面上，它走了以后树根还在。
export function roots(art, u, v) {
  const { oval, rect, line } = art
  oval(u, v + 2, 27, 8, '#14263440'); oval(u, v + 1, 20, 6, '#6a5334'); oval(u - 3, v, 14, 4, '#8f7443')
  rect(u - 13, v - 31, 26, 27, '#3b2a20'); rect(u - 11, v - 30, 22, 25, '#6d4d35'); rect(u - 9, v - 30, 3, 25, '#8c6747'); rect(u + 4, v - 30, 2, 25, '#4f3727')
  oval(u, v - 31, 13, 5, '#3b2a20'); oval(u, v - 31.5, 11, 3.8, '#b48a5d'); oval(u, v - 31.5, 6, 2, '#8a6241')
  for (const side of [-1, 1]) {
    line(u + side * 9, v - 13, u + side * 25, v + 1, '#3b2a20', 8); line(u + side * 9, v - 13, u + side * 25, v + 1, '#6d4d35', 5)
  }
  oval(u, v - 7, 9, 8, '#241912')
}
// 头上跳的感叹号：下一步该找谁，不看字也知道。
export function callMark(art, u, y, t) {
  const v = y - Math.abs(Math.sin(t * 4)) * 5
  art.rect(u - 4, v - 2, 8, 17, '#253342'); art.rect(u - 3, v - 1, 6, 15, '#ffda4a'); art.rect(u - 3, v + 8, 6, 2, '#253342')
}
// 剧情地点（life.landmarks 每个地点问一次）。返回 true 表示画完了。
export function landmark(art, c, s, u, v, me, t, ids) {
  if (s.young) herd(art, ids, u, v, me, s.mood, s.kind === 'boss', t)
  else if (s.id === 'fog_ditch') trappedFox(art, c, u, v, me, t)
  else if (s.id === 'fog_hollow') lyingFox(art, c, u - 12, v + 3, false, t)
  else if (s.pose) {
    const beside = s.pet && s.pose === 'stand'
    if (beside) lyingFox(art, c, u + 12, v + 1, false, t)
    granny(art, c, u, v, { pose: s.pose, tool: s.tool, pet: beside }, t)
    if (s.pet && !beside) {
      lyingFox(art, c, u + (s.pose === 'gone' ? 8 : 6), v + (s.pose === 'gone' ? 5 : 0), false, t)
      if (s.pose === 'sleep') restingHand(art, u, v)
    }
  } else if (s.pet) {
    // 走远路以后：雾面狐守在桥头，身边是那把梳子。听见熟悉的脚步，它会挪过来把下巴搁到你的鞋上。
    const d = Math.hypot(me[0] - u, me[1] - v), k = s.known ? ease((62 - d) / 26) : 0, right = me[0] > u
    comb(art, u + (right ? -24 : 24), v + 3)
    lyingFox(art, c, mix(u + (right ? 13 : -13), me[0] + (right ? -5 : 5), k), mix(v, me[1] + 1, k), right, t)
  } else return false
  if (s.call && !art.talking) callMark(art, u, v - (s.form === 'weezing' ? 56 : s.pose === 'stand' ? 48 : 42), t)
  return true
}

// 湖东雾桥的桥栏：上下两道，桥头往外撇开，柱顶挂着雾灯。x0..x1 是桥面的左右，y0 / y1 是上下两边。
function post(art, x, y, tall, lamp, t) {
  const { rect, oval, glow } = art
  oval(x, y, 4, 1.6, '#14263455')
  rect(x - 3, y - tall, 6, tall + 1, '#33241d'); rect(x - 2, y - tall + 1, 4, tall - 1, '#8a6241'); rect(x - 2, y - tall + 1, 1, tall - 1, '#b98a5c')
  if (!lamp) return
  glow(x, y - tall - 4, 17 + Math.sin(t * 2 + x) * 1.5, '#ffe2a066')
  rect(x - 4, y - tall - 9, 8, 9, '#33241d'); rect(x - 3, y - tall - 7, 6, 6, '#ffe6a4'); rect(x - 5, y - tall - 10, 10, 2, '#5a4030')
}
function rail(art, x0, y0, x1, y1) {
  for (const [up, w, color] of [[12, 4, '#33241d'], [12, 2.4, '#a5794f'], [5, 3.4, '#33241d'], [5, 2, '#8a6241']]) art.line(x0, y0 - up, x1, y1 - up, color, w)
}
export function bridgeRails(art, objects, [x0, x1, y0, y1], t) {
  objects.push([y0, () => {
    rail(art, x0, y0, x1, y0)
    for (let x = x0 + 12; x < x1 - 6; x += 24) post(art, x, y0, 14, false, t)
    post(art, x1, y0, 21, true, t)
  }])
  // 撇开的那一段在后面：靠着它坐的人要画在前面。
  objects.push([y0 - 20, () => {
    rail(art, x1, y0, x1 + 14, y0 - 20); rail(art, x1 + 14, y0 - 20, x1 + 62, y0 - 20)
    post(art, x1 + 38, y0 - 20, 14, false, t); post(art, x1 + 62, y0 - 20, 16, false, t); post(art, x1 + 14, y0 - 20, 16, false, t)
  }])
  objects.push([y1 + 3, () => {
    rail(art, x0, y1, x1, y1); rail(art, x1, y1, x1 + 16, y1 + 14)
    for (let x = x0 + 12; x < x1 - 6; x += 24) post(art, x, y1, 14, false, t)
    post(art, x1 + 16, y1 + 14, 15, false, t); post(art, x1, y1, 21, true, t)
  }])
}
// 这片区域一直都在的景物（regions.ZONE_LOOK 的 scenery）：地面上的先画，立着的按前后放进 objects。
export function scenery(art, objects, list, view, t) {
  for (const [kind, ...at] of list || []) {
    if (kind === 'ditch') {
      const u = at[0] * 24 + 12, v = at[1] * 24 + 12
      if (u > view.x - 40 && u < view.x + view.w + 110 && v > view.y - 30 && v < view.y + view.h + 40) ditch(art, u, v)
    } else if (kind === 'roots') roots(art, at[0] * 24 + 12, at[1] * 24 + 6)
    else if (kind === 'bridge') bridgeRails(art, objects, at.map(n => n * 24), t)
  }
}

// ---- 「另一边」：单人时把镜头切到同伴那一处 ----
// 雾先涌上来盖住画面，盖满的时候换地方，再散开；说完用同样的办法回来。
const COVER = .45, asides = new Map()
export function asideCamera(trip, me, cx, cy, t) {
  const want = trip?.aside || null
  let a = asides.get(me)
  if (!a) { if (!want) return [cx, cy]; asides.set(me, a = { at: null, next: want, since: t }) }
  if (String(want) !== String(a.next)) { a.next = want; a.since = t }
  if (a.at !== a.next && t - a.since >= COVER) { a.at = a.next; a.since = t; }
  a.k = a.at === a.next ? Math.max(0, 1 - (t - a.since) / .7) : Math.min(1, (t - a.since) / COVER)
  if (!a.at && !a.next && !a.k) { asides.delete(me); return [cx, cy] }
  return a.at ? [a.at[0] * 24 + 26, a.at[1] * 24 + 34] : [cx, cy]
}
// 走散的同伴本来不在这份状态里（位置被雾遮着），这时候让人看见他站在那儿听。
export function asidePartner(art, objects, me, look, t) {
  const at = asides.get(me)?.at
  if (!at) return
  const x = at[0] * 24 + 12 + 31, y = at[1] * 24 + 12 + 5
  objects.push([y, () => { art.oval(x, y, 9, 3, '#00000030'); art.hero(look, x, y, 2, null, 1) }])
}
export function asideMist(c, me, v, t) {
  const k = asides.get(me)?.k
  if (!k) return
  c.globalAlpha = k * k * (3 - 2 * k)
  c.fillStyle = '#dfe9ea'
  c.fillRect(v.x - 1, v.y - 1, v.w + 2, v.h + 2)
  c.globalAlpha = 1
}
