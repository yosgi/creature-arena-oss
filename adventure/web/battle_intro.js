// 战斗过场：精灵球合上盖住野外 → 伙伴在当地的风景里小跑（对手躲在草丛里探头）→ 战场好了，对手跳出来，
// 精灵球再合上、打开，露出战场。只管画面；什么时候算好、放什么文字由 game.js 的 engine.update() 决定。
//
// 战场启动（Godot 编译、建场景）会占住主线程好几百毫秒到几秒，所以：
//  - 动画全部用 Web Animations 的 transform / opacity，开场时一次排好，交给合成线程自己跑；
//  - 走路帧用「每帧停住」的关键帧，不用 steps()（WebKit 的 steps() 退回主线程，会一起卡住）；
//  - 脚印按上次载入的用时排好时间依次亮起，最后一个等战场真的好了才亮。
import { ramp as rgbRamp, toHex } from './palette.js'

export const TIMES = { close: 300, hold: 140, open: 320, hop: 180, shut: 220, reveal: 340 }
const PRINTS = 8
const ramp = hex => rgbRamp(hex).map(c => (typeof c === 'string' ? c : toHex(c)))
const DEFAULT_LOAD = 3000

// ---- 纯函数（test_battle_intro.py 用 node 直接测） ----

// 走路帧的关键帧：第 k 帧停在 -k*w，停满 1/n 再跳到下一帧。
export function heldFrames(n, w) {
  const out = []
  for (let k = 0; k < n; k++) {
    const transform = 'translateX(' + -k * w + 'px)'
    out.push({ offset: k / n, transform }, { offset: k === n - 1 ? 1 : (k + 1) / n - .0001, transform })
  }
  return out
}
// 第 k 个脚印（从 0 数）什么时候亮（毫秒）；最后一个返回 null，等战场好了再亮。
export function printDelay(k, expected, n = PRINTS) {
  return k >= n - 1 ? null : Math.round(expected * (k + 1) / n)
}
// 记住的载入用时：新旧各半，夹在 0.6–12 秒之间，免得一次特别慢之后脚印一直不走。
export function nextExpected(previous, measured) {
  const v = Number.isFinite(previous) && previous > 0 ? (previous + measured) / 2 : measured
  return Math.round(Math.max(600, Math.min(12000, v)))
}
// 区域外观 → 用哪套风景。
export function sceneryFor(look = {}, indoor = false) {
  if (indoor) return 'indoor'
  if (look.frost || look.detail === 'snow') return 'snow'
  if (look.music?.family === 'cave' || look.crystal) return 'cave'
  if (look.detail === 'shells' || look.detail === 'driftwood' || look.detail === 'pebbles') return 'sand'
  return 'grass'
}
// 等待时的一句话。同一场对战两边挑到同一句（按对战编号）。
export function introLine(id, { mine, foe, trial }) {
  const lines = trial
    ? ['前面就是' + trial + '……', mine + '深吸了一口气！', mine + '摩拳擦掌……']
    : ['草丛里好像有什么……', mine + '摩拳擦掌……', mine + '竖起了耳朵！', foe + '在偷偷看这边……']
  let h = 0
  for (const ch of String(id || '')) h = (h * 31 + ch.charCodeAt(0)) >>> 0
  return lines[h % lines.length]
}

// ---- 像素风景（低分辨率画布，CSS 放大） ----

function canvas(w, h, unit, className) {
  const el = document.createElement('canvas')
  el.width = Math.max(1, Math.round(w)); el.height = Math.max(1, Math.round(h))
  el.className = className || ''
  el.style.width = el.width * unit + 'px'
  el.style.height = el.height * unit + 'px'
  return el
}
const noise = n => { const v = Math.sin(n * 127.1 + 11.7) * 43758.5453; return v - Math.floor(v) }

const SKIES = {
  day: ['#7cc4e8', '#93d2ec', '#aedfee', '#cbebee', '#e4f4e4'],
  night: ['#18244a', '#1f3059', '#294069', '#365279', '#4a6787'],
  cave: ['#232035', '#2b2741', '#342f4e', '#3f395b', '#4b4468'],
  indoor: ['#5b4a5e', '#64526a', '#64526a', '#6d5a72', '#6d5a72'],
}
function sky(w, h, name, unit) {
  const el = canvas(w, h, unit, 'biSky'), g = el.getContext('2d'), bands = SKIES[name]
  bands.forEach((col, i) => {
    g.fillStyle = col
    g.fillRect(0, Math.floor(h * i / bands.length), w, Math.ceil(h / bands.length) + 1)
    // 色带交界撒一行抖动点，免得一条条太硬
    if (i) for (let x = i % 2; x < w; x += 2) g.fillRect(x, Math.floor(h * i / bands.length) - 1, 1, 1)
  })
  if (name === 'night') for (let i = 0; i < w / 7; i++) {
    g.fillStyle = i % 4 ? '#c9d6e8' : '#fff3c4'
    g.fillRect(Math.floor(noise(i) * w), Math.floor(noise(i + 90) * h * .7), 1, 1)
  }
  return el
}
// 一条横向循环的带子：paint(g, x0) 画一格（宽 tile），铺满 w 再多一格。
function strip(w, h, tile, unit, className, paint) {
  const el = canvas(Math.ceil(w / tile) * tile + tile, h, unit, className), g = el.getContext('2d')
  for (let x = 0; x < el.width; x += tile) { g.save(); g.translate(x, 0); paint(g); g.restore() }
  return el
}
const wave = (x, tile, a, b) => Math.sin(x / tile * Math.PI * 2 * a + b) // a 取整数，首尾才接得上
function hills(w, h, tile, unit, color, edge, seed, rough) {
  return strip(w, h, tile, unit, 'biHills', g => {
    for (let x = 0; x < tile; x++) {
      const top = Math.round(h * .45 - wave(x, tile, 1, seed) * h * .22 - wave(x, tile, 3, seed * 2) * h * .12 -
        (rough ? Math.abs(wave(x, tile, 5, seed)) * h * .2 : 0))
      g.fillStyle = color; g.fillRect(x, top, 1, h - top)
      g.fillStyle = edge; g.fillRect(x, top, 1, 1 + (x + seed) % 2)
    }
  })
}
function clouds(w, h, unit) {
  const tile = 128
  return strip(w, h, tile, unit, 'biClouds', g => {
    for (const [x, y, s] of [[12, h * .3, 1], [74, h * .62, .75]]) {
      g.fillStyle = '#ffffffcc'
      for (const [dx, dy, dw, dh] of [[0, 4, 26, 4], [4, 1, 16, 4], [9, -1, 8, 3]]) {
        g.fillRect(Math.round(x + dx * s), Math.round(y + dy * s), Math.round(dw * s), Math.round(dh * s))
      }
    }
  })
}
function ground(w, h, unit, kind, r) {
  const tile = 96
  return strip(w, h, tile, unit, 'biGround', g => {
    g.fillStyle = r[3]; g.fillRect(0, 0, tile, h)
    g.fillStyle = r[5]; g.fillRect(0, 0, tile, 1)
    g.fillStyle = r[4]; g.fillRect(0, 1, tile, 2)
    if (kind === 'indoor') {
      g.fillStyle = r[2]
      for (let y = 8; y < h; y += 10) g.fillRect(0, y, tile, 1)
      for (let i = 0; i < 8; i++) g.fillRect(i * 12 + (i % 2) * 5, 3 + (i % 3) * 10, 1, 8)
      return
    }
    // 跑道：伙伴脚下一条浅色小路
    g.fillStyle = r[4]
    for (let x = 0; x < tile; x++) g.fillRect(x, 9 + (noise(x) > .5 ? 1 : 0), 1, 9)
    for (let i = 0; i < Math.ceil(h / 2); i++) {
      const x = Math.floor(noise(i + 3) * (tile - 4)), y = 4 + Math.floor(noise(i + 47) * (h - 6)), lit = i % 3
      g.fillStyle = lit ? r[2] : r[5]
      if (kind === 'grass') { g.fillRect(x, y - 2, 1, 3); g.fillRect(x + 2, y - 1, 1, 2) }
      else if (kind === 'snow') g.fillRect(x, y, 3, 1)
      else if (kind === 'cave') { g.fillRect(x, y, 3, 2); g.fillRect(x + 1, y - 1, 1, 1) }
      else g.fillRect(x, y, 2, 1)
    }
    const specks = { grass: ['#fff3f6', '#ffd35c', '#f58fa8'], sand: ['#fff2dc', '#f2a48f'], snow: ['#ffffff'], cave: ['#b896ec', '#8fd9e8'] }[kind]
    for (let i = 0; i < 9; i++) {
      g.fillStyle = specks[i % specks.length]
      g.fillRect(Math.floor(noise(i + 200) * (tile - 2)), 20 + Math.floor(noise(i + 260) * Math.max(1, h - 24)), 2, 1)
    }
  })
}
// 对手藏身的草丛（按地形换成雪堆、岩石、道馆的幕布箱）。
function bush(unit, kind, r) {
  const tones = { grass: ramp('#5aa84a'), snow: ramp('#cfe1ea'), sand: ramp('#b08a5c'), cave: ramp('#7c6aa6'), indoor: ramp('#b5524a') }[kind] || r
  const el = canvas(46, 26, unit, 'biBush'), g = el.getContext('2d')
  for (const [cx, cy, rr] of [[10, 17, 9], [22, 13, 12], [36, 17, 9]]) for (let y = -rr; y <= rr; y++) for (let x = -rr; x <= rr; x++) {
    if (x * x + y * y > rr * rr || cy + y > 25) continue
    const lit = (-x - y * 1.4) / rr
    g.fillStyle = tones[lit > .9 ? 5 : lit > .35 ? 4 : lit > -.4 ? 3 : 2]
    if (noise((cx + x) * 7 + (cy + y) * 131) > .86) g.fillStyle = tones[lit > .35 ? 5 : 2] // 零星叶尖
    g.fillRect(cx + x, cy + y, 1, 1)
  }
  g.fillStyle = tones[1]; g.fillRect(3, 25, 40, 1)
  return el
}
function print(unit) {
  const el = canvas(9, 8, unit, ''), g = el.getContext('2d')
  g.fillStyle = '#fff4cf'
  for (const [x, y, w, h] of [[3, 3, 4, 4], [2, 4, 6, 2], [0, 2, 2, 2], [2, 0, 2, 2], [5, 0, 2, 2], [7, 2, 2, 2]]) g.fillRect(x, y, w, h)
  return el
}
const box = (className, parent) => {
  const el = document.createElement('div')
  el.className = className
  parent?.append(el)
  return el
}

/**
 * createIntro({ root, onReveal, reduced })
 *  root     #game：过场插在野外画布上面、战场和界面下面。
 *  onReveal 精灵球合好、可以露出战场时调一次（game.js 再跑一次 engine.update()）。
 *  reduced  () => 系统是否要求减少动画：不放开合和小跑，只留一张静止的风景。
 *  since    (哪一步) => 另一个座位这一步已经放了多少毫秒（两座位拼成一幅时用，后到的跟上先到的，中缝才对得齐）。
 */
export function createIntro({ root, onReveal, reduced = () => false, since = () => 0 }) {
  let el = null, id = '', phase = 'idle', began = 0, endAt = 0, opts = null, timers = [], loops = [], prints = [], parts = {}, built = ''
  const later = (ms, fn) => timers.push(setTimeout(fn, ms))
  const clear = () => { timers.forEach(clearTimeout); timers = [] }
  const run = (node, frames, options) => (reduced() ? null : node.animate(frames, options))
  // 循环动画按墙上时钟对齐：两个座位拼成一幅时，接缝两边的风景和脚步对得上。
  const loop = (node, frames, duration) => {
    const a = run(node, frames, { duration, iterations: Infinity })
    if (a) { a.currentTime = Date.now() % duration; loops.push(a) }
    return a
  }

  // side：'left' | 'right' 时风景有两个座位宽，本座位只露自己那一半。
  function build(w, h) {
    loops.forEach(a => a.cancel()); loops = []
    parts.scene?.remove(); parts.foe = null
    built = w + 'x' + h
    const { look, indoor, night, team, foe, side } = opts
    const W = side ? w * 2 : w, kind = sceneryFor(look, indoor)
    const unit = Math.max(2, Math.min(5, Math.round(h / 210)))
    const uw = Math.ceil(W / unit), uh = Math.ceil(h / unit), horizon = Math.round(uh * .56)
    const land = ramp(indoor ? '#a9774f' : look.land || '#9cc76e')
    const far = ramp(kind === 'cave' ? '#5a5275' : indoor ? '#7d6880' : night ? '#3f6272' : '#86bfa0')
    const scene = parts.scene = box('biScene')
    parts.stage.prepend(scene) // 文字和脚印在上面
    scene.style.width = W + 'px'
    if (side === 'right') scene.style.left = -w + 'px'
    scene.append(sky(uw, horizon + 2, kind === 'cave' ? 'cave' : indoor ? 'indoor' : night ? 'night' : 'day', unit))
    const scroll = (node, tile, seconds) => loop(node, [{ transform: 'translateX(0)' }, { transform: 'translateX(' + -tile * unit + 'px)' }], seconds * 1000)
    if (!indoor && kind !== 'cave' && !night) {
      const c = scene.appendChild(clouds(uw, Math.round(horizon * .5), unit))
      c.style.top = Math.round(horizon * .1) * unit + 'px'
      scroll(c, 128, 24)
    }
    const back = Math.round(horizon * .46), front = Math.round(horizon * .28)
    for (const [height, color, edge, seed, seconds] of [[back, far[3], far[4], 1.3, 13], [front, far[2], far[3], 4.1, 7]]) {
      const n = scene.appendChild(hills(uw, height, 160, unit, color, edge, seed, kind === 'cave' || kind === 'snow'))
      n.style.top = (horizon - height + 1) * unit + 'px'
      scroll(n, 160, seconds)
    }
    const floor = scene.appendChild(ground(uw, uh - horizon, unit, kind, land))
    floor.style.top = horizon * unit + 'px'
    scroll(floor, 96, 1.5)

    const line = (horizon + 14) * unit // 伙伴踩的那条线
    const place = (node, x, bottom) => { node.style.left = Math.round(x) + 'px'; node.style.bottom = Math.round(h - bottom) + 'px' }
    team.forEach((mon, i) => {
      if (!mon.sheet) return
      const m = sprite(mon.sheet, unit, h, .17)
      const x = W * .3 - (i ? Math.min(W * .16, m.w * .8) : 0)
      place(m.wrap, x - m.w / 2, line + i * 3 * unit)
      m.wrap.style.zIndex = 3 + i
      scene.append(m.wrap)
      loop(m.strip, heldFrames(m.n, m.w), m.n * 100)
      loop(m.hop, [{ transform: 'translateY(0)' }, { transform: 'translateY(' + -2 * unit + 'px)', offset: .5 }, { transform: 'translateY(0)' }], m.n * 50)
    })
    const hide = bush(Math.round(unit * 1.5), kind, land), bw = parseFloat(hide.style.width), bh = parseFloat(hide.style.height)
    const wrap = parts.bush = box('biHide', scene)
    wrap.style.width = bw + 'px'
    place(wrap, W * .74 - bw / 2, line + 2 * unit)
    if (foe?.sheet) {
      const m = sprite(foe.sheet, unit, h, .16)
      place(m.wrap, W * .74 - m.w / 2, line)
      m.wrap.style.zIndex = 2
      scene.append(m.wrap)
      loop(m.strip, heldFrames(m.n, m.w), m.n * 160)
      // 先蹲在草丛后面，探头看一眼，再缩回去。脚下那条线以下的部分裁掉，不会从草丛底下漏出来。
      m.wrap.classList.add('biFoe')
      m.wrap.style.clipPath = 'inset(-300% -50% ' + 4 * unit + 'px)' // 草丛摇晃时底边会翘起一点，多裁几格
      const y = up => 'translateY(' + Math.round(m.tall - up) + 'px)' // 头顶离地多高
      const low = y(bh * .7), peek = y(bh * .8 + m.tall * .38)
      m.leap = [{ transform: low }, { transform: y(bh + m.tall * 1.15), offset: .6, easing: 'ease-in' }, { transform: y(bh * .75 + m.tall) }]
      if (reduced()) m.hop.style.transform = peek
      else m.peek = loop(m.hop, [{ transform: low }, { transform: low, offset: .3 }, { transform: peek, offset: .42 }, { transform: peek, offset: .7 }, { transform: low, offset: .82 }, { transform: low }], 1700)
      parts.foe = m
    }
    loop(wrap, [{ transform: 'rotate(0)' }, { transform: 'rotate(-3deg)', offset: .25 }, { transform: 'rotate(3deg)', offset: .75 }, { transform: 'rotate(0)' }], 850)
    wrap.append(hide)
  }
  // 一张走路 / 待机长条放进只露一格的小窗。
  function sprite(sheet, unit, h, share) {
    const s = Math.max(1, Math.round(Math.min(unit * 2, h * share / sheet.tall) * 2) / 2)
    const wrap = box('biMon'), hop = box('biHop', wrap), view = box('biView', hop), copy = document.createElement('canvas')
    copy.width = sheet.canvas.width; copy.height = sheet.canvas.height
    copy.getContext('2d').drawImage(sheet.canvas, 0, 0)
    const w = sheet.w * s
    copy.style.width = copy.width * s + 'px'; copy.style.height = copy.height * s + 'px'
    view.style.width = w + 'px'; view.style.height = copy.style.height
    wrap.style.width = w + 'px'
    view.append(copy)
    return { wrap, hop, strip: copy, w, n: sheet.n, tall: sheet.tall * s }
  }
  // 精灵球两半：shut 从画面外合到中线，open 反过来。
  const HALF = { top: 'translateY(-104%)', bottom: 'translateY(104%)' }
  let skip = 0 // 这一步要跟上另一个座位多少毫秒
  const follow = step => { skip = opts.side && !reduced() ? Math.max(0, Math.min(500, since(id + step))) : 0 }
  function halves(shut, delay, duration, easing) {
    const list = []
    for (const k of ['top', 'bottom']) {
      const frames = [{ transform: HALF[k] }, { transform: 'translateY(0)' }]
      list.push(run(parts[k], shut ? frames : frames.reverse(), { duration, delay, easing, fill: 'forwards' }))
    }
    const dot = [{ transform: 'scale(0)', opacity: 0 }, { transform: 'scale(1)', opacity: 1 }]
    list.push(run(parts.dot, shut ? dot : dot.reverse(), { duration: duration * .7, delay: shut ? delay + duration * .5 : delay, easing: shut ? 'cubic-bezier(.3,1.7,.5,1)' : 'ease-in', fill: 'forwards' }))
    // 拼成一幅时按绝对时刻开始：默认是「下一次出画面才开始」，两边先后调用、同一帧开始，反而差出一截。
    if (opts.side) for (const a of list) if (a) a.startTime = performance.now() - skip
    return list.filter(Boolean)
  }
  let opening = []

  const api = {
    get id() { return id },
    // 过场还盖着（还不该露出战场）。
    get busy() { return phase === 'closing' || phase === 'running' || phase === 'ending' },
    /**
     * start({ id, width, height, shot, look, indoor, night, team, foe, side, line, expected })
     *  shot  开场那一刻的野外画面（canvas，可无）；team / foe 是 { sheet }，sheet 来自 art.walkStrip，可为 null。
     */
    start(o) {
      api.stop()
      opts = o; id = o.id; began = performance.now()
      el = box('battleIntro')
      el.setAttribute('aria-hidden', 'true')
      if (o.side) el.dataset.side = o.side
      parts = { stage: box('biStage', el) }
      build(o.width, o.height)
      if (o.shot) { o.shot.className = 'biShot'; el.append(o.shot) }
      const foot = box('biFoot', parts.stage)
      parts.line = box('biLine', foot)
      parts.line.textContent = o.line
      const row = box('biPrints', foot)
      prints = Array.from({ length: PRINTS }, (_, k) => {
        const p = box('biPrint', row)
        p.append(print(2))
        return p
      })
      for (const k of ['top', 'bottom', 'dot']) parts[k] = box('biHalf ' + k, el)
      parts.dot.className = 'biDot'
      root.insertBefore(el, root.querySelector('#ui'))
      const { close, hold, open } = TIMES
      if (reduced()) {
        o.shot?.remove()
        phase = 'running'
        prints.forEach((p, k) => { if (k < PRINTS - 1) p.style.opacity = 1 })
        return
      }
      phase = 'closing'
      follow(':close')
      began -= skip
      halves(true, 0, close, 'cubic-bezier(.5,0,.8,.4)')
      // 合上的一瞬间把野外截图换成风景，再打开。整段一次排好，之后主线程被战场占住也照样放完。
      if (o.shot) run(o.shot, [{ opacity: 1 }, { opacity: 0 }], { duration: 1, delay: Math.max(0, close - skip), fill: 'forwards' })
      opening = halves(false, close + hold, open, 'cubic-bezier(.3,.7,.3,1)')
      prints.forEach((p, k) => {
        const delay = printDelay(k, o.expected || DEFAULT_LOAD)
        if (delay != null) p.fill = run(p, [{ opacity: .28, transform: 'scale(.7)' }, { opacity: 1, transform: 'scale(1.25)', offset: .6 }, { opacity: 1, transform: 'scale(1)' }],
          { duration: 260, delay: close + delay, fill: 'both' })
      })
      later(Math.max(0, close + hold - skip), () => { if (phase === 'closing') phase = 'running' })
    },
    // 换一句话（等好友、马上开始）。
    say(text) { if (el && parts.line.textContent !== text) parts.line.textContent = text },
    // 画面大小变了（合屏切到分屏、转屏）：按新大小重铺风景。
    // 差一两个像素（半屏取整）不重铺。
    resize(w, h) {
      const [bw, bh] = built.split('x').map(Number)
      if (el && phase !== 'done' && (Math.abs(w - bw) > 2 || Math.abs(h - bh) > 2)) build(w, h)
    },
    // 伙伴的图晚到了：补上再铺一次。
    cast(team, foe) { if (el && phase !== 'done') { Object.assign(opts, { team, foe }); build(...built.split('x').map(Number)) } },
    /**
     * 战场好了就每次都问：返回 true 才露出战场。第一次问时收尾（对手跳出来、精灵球合上），合好了调 onReveal。
     * left：离开战还剩几秒。剩的时间放不完收尾和揭幕（主线程刚才卡住、消息到晚了）就不收尾，直接打开；
     * 收尾已经在放时让它放完，只有定时器晚到或已经开战才提前结束。不能让人看着过场挨打。
     */
    ready(left = Infinity) {
      if (phase === 'idle' || phase === 'done') return true
      if (phase === 'ending' ? left <= 0 || performance.now() >= endAt : left * 1000 < TIMES.hop + TIMES.shut + 30 + TIMES.reveal) {
        clear()
        phase = 'done'
        return true
      }
      if (phase === 'ending') return false
      const finish = () => { phase = 'done'; onReveal() }
      const finishIn = ms => { endAt = performance.now() + ms; later(ms, finish) }
      if (reduced()) { phase = 'done'; api.open(); return true }
      // 看时间不看 phase：主线程卡住时定时器会晚到，精灵球其实已经打开了。
      const past = api.elapsed(), early = past < TIMES.close + TIMES.hold
      phase = 'ending'
      clear()
      follow(':end')
      if (early) {
        // 战场早就好了：不放小跑，精灵球合上（第一段动画自己放完、停住）后直接打开。
        opening.forEach(a => a.cancel())
        finishIn(Math.max(0, TIMES.close - past) + 60)
        return false
      }
      prints.forEach(p => { p.fill?.finish(); p.style.opacity = 1 })
      run(prints[PRINTS - 1], [{ opacity: .28, transform: 'scale(.7)' }, { opacity: 1, transform: 'scale(1.5)' }, { opacity: 1, transform: 'scale(1)' }], { duration: TIMES.hop, fill: 'both' })
      if (parts.foe) {
        // 落点写进样式、停掉探头循环：只靠 fill 停住时，WebKit 在跳完后会露出下面还在放的探头动画，对手会消失一下。
        const { hop, leap, peek } = parts.foe
        hop.style.transform = leap.at(-1).transform
        peek?.cancel()
        run(hop, leap, { duration: TIMES.hop + 60, easing: 'ease-out' })
      }
      halves(true, TIMES.hop, TIMES.shut, 'ease-in')
      finishIn(Math.max(0, TIMES.hop + TIMES.shut + 30 - skip))
      return false
    },
    /** 露出战场：精灵球打开（button：圆钮跟着缩小，还是直接藏掉），战场（arena，可无）从中线向上下展开，放完把过场拿掉。 */
    open(arena, button = true) {
      if (!el || phase !== 'done') return
      const node = el, old = loops
      el = null; loops = []
      clear()
      const gone = () => { old.forEach(a => a.cancel()); node.remove() }
      if (reduced()) return gone()
      follow(':open')
      if (!button) parts.dot.style.visibility = 'hidden'
      parts.stage.remove()
      opts.shot?.remove()
      // 两侧有虚化的野外垫着（game.js battleBackdrop）：精灵球一打开就露出来，不等过场拿掉再跳一下。
      if (root.querySelector(':scope > #battleBackdrop')) node.style.background = 'none'
      halves(false, 0, TIMES.reveal, 'cubic-bezier(.3,.6,.3,1)')
      // 放大的战场本来就裁掉了上下两条（style.css 的 data-battle），揭幕也停在那个裁剪上。
      const open = arena && getComputedStyle(arena).clipPath
      arena?.animate([{ clipPath: 'inset(50% 0)' }, { clipPath: open && open !== 'none' ? open : 'inset(0)' }], { duration: TIMES.reveal, easing: 'cubic-bezier(.3,.6,.3,1)' })
      setTimeout(gone, TIMES.reveal + 40)
    },
    // 从开始到现在多久（毫秒），用来记住载入用时。
    elapsed: () => performance.now() - began,
    stop() {
      clear()
      loops.forEach(a => a.cancel()); loops = []
      root.querySelectorAll(':scope > .battleIntro').forEach(n => n.remove())
      el = null; id = ''; phase = 'idle'; prints = []; parts = {}; opening = []; opts = null; built = ''
    },
  }
  return api
}
