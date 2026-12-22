// 战场预热：Godot 启动的最后一步（callMain）会一口气占住主线程两三秒，中间没法让出来。
// 以前排在进野外 2.5 秒后，正好是刚开始走路的时候；同屏时排在选伙伴的时候，整页都点不动。
// 现在分两步：下载和编译不占主线程，先悄悄做；最后一步挑玩家看不出来的时候做。
//  - 本机（Mac 应用、本地服务）：进冒险时盖一张加载画面，全部在它后面做完，之后走路、第一场对战都不再停。
//  - 线上：几十 MB 要下很久，不拦着玩家；下好以后等玩家停手 1.5 秒再做，最多等 20 秒。开打了就马上做。
// 加载画面的动画只用 transform / opacity，交给合成线程，主线程被占住时照样在动（同 battle_intro.js）。

export const TIMING = { paint: 350, giveUp: 4000, longest: 10000, idle: 1500, patience: 20000 }

/**
 * 现在该做什么（纯函数，test_warmup.py 用 node 直接测）。
 *  s: { phase:'files'|'boot', covered, held, loaded, failed, fighting, since, heldFor, idleFor }，时间都是毫秒。
 *  返回 { boot, uncover, done }。
 */
export function nextStep(s, T = TIMING) {
  if (s.loaded || s.failed) return { boot: false, uncover: s.covered, done: true }
  // 已经开打：过场会盖住，不用这张画面；之后的载入归 game.js 的对战流程管。
  if (s.fighting) return { boot: s.phase === 'files', uncover: s.covered, done: true }
  if (s.covered) {
    // 画面真的画出来以后再占主线程。文件迟迟不来就先放玩家进去，之后按停手的办法做。
    if (s.phase === 'files' && s.held && s.since >= T.paint) return { boot: true, uncover: false, done: false }
    return { boot: false, uncover: s.since >= (s.phase === 'files' ? T.giveUp : T.longest), done: false }
  }
  return { boot: s.phase === 'files' && s.held && (s.idleFor >= T.idle || s.heldFor >= T.patience), uncover: false, done: false }
}
export const isLocal = host => host === 'localhost' || host === '127.0.0.1' || host === '[::1]'

// 16×16 的精灵球，放大显示。
function ball() {
  const c = document.createElement('canvas'), g = c.getContext('2d')
  c.width = c.height = 16
  for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
    const dx = x - 7.5, dy = y - 7.5, d = Math.hypot(dx, dy)
    if (d > 7.9) continue
    const button = Math.hypot(dx, dy)
    g.fillStyle = d > 6.9 ? '#1b2733' : button < 1.6 ? '#fffdf2' : button < 2.9 ? '#1b2733' : Math.abs(dy) < 1 ? '#1b2733'
      : dy < 0 ? (dx + dy < -7 ? '#ff9d8c' : dx > 3.4 ? '#b8322f' : '#e14b41') : (dx > 3.4 ? '#c9cdbd' : '#f6f1de')
    g.fillRect(x, y, 1, 1)
  }
  return c
}
function curtain(reduced) {
  const el = document.createElement('div')
  el.id = 'warmup'
  el.setAttribute('role', 'status')
  el.style.cssText = 'position:fixed;inset:0;z-index:99;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:22px;' +
    'background:radial-gradient(circle at 50% 42%,#2b5a63,#10272c 70%);color:#fff2cf;font:600 20px/1.4 system-ui,"PingFang SC",sans-serif;letter-spacing:.08em;cursor:progress'
  const c = ball(), text = document.createElement('div'), dots = document.createElement('div')
  c.style.cssText = 'width:112px;height:112px;image-rendering:pixelated;transform-origin:50% 92%'
  text.textContent = '正在收拾背包，准备出发'
  dots.style.cssText = 'display:flex;gap:10px'
  dots.setAttribute('aria-hidden', 'true')
  for (let i = 0; i < 3; i++) dots.appendChild(document.createElement('i')).style.cssText = 'width:9px;height:9px;border-radius:2px;background:#f4c95d'
  el.append(c, text, dots)
  document.body.appendChild(el)
  if (!reduced) {
    const turn = d => ({ transform: 'rotate(' + d + 'deg)' })
    c.animate([turn(0), { ...turn(-20), offset: .12 }, { ...turn(16), offset: .28 }, { ...turn(-9), offset: .42 }, { ...turn(0), offset: .54 }, turn(0)],
      { duration: 1300, iterations: Infinity, easing: 'ease-in-out' })
    ;[...dots.children].forEach((d, i) => d.animate([{ opacity: .25 }, { opacity: 1, offset: .3 }, { opacity: .25, offset: .7 }, { opacity: .25 }],
      { duration: 1200, delay: i * 200 - 1200, iterations: Infinity }))
    el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 160 })
  }
  return el
}

/**
 * createWarmup(engine, { local })
 *  engine: { open(), held(), go(), loaded(), failed(), fighting() }。open 开始下载编译但停在最后一步前，go 放行。
 *  begin() 进冒险时调（重复调没关系）；touch() 玩家有操作时调；covered 时外面不要把按键和手柄交给游戏。
 */
export function createWarmup(engine, { local = isLocal(location.hostname) } = {}) {
  let phase = '', el = null, timer = 0, began = 0, heldAt = 0, touched = 0
  const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches
  // 盖着的时候按键不能漏给后面的界面（松开照常放过去，免得方向键一直按着）。
  // 带 Cmd / Ctrl / Alt 的是系统和浏览器的快捷键，不拦。
  addEventListener('keydown', e => {
    touched = performance.now()
    if (!el || e.metaKey || e.ctrlKey || e.altKey) return
    e.stopImmediatePropagation()
    e.preventDefault()
  }, true)
  addEventListener('pointerdown', () => { touched = performance.now() }, true)
  function uncover() {
    const old = el
    el = null
    if (!old) return
    old.style.pointerEvents = 'none'
    if (reduced) return old.remove()
    old.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 240, fill: 'forwards' })
    setTimeout(() => old.remove(), 260)
  }
  function tick() {
    const now = performance.now(), held = engine.held()
    if (held && !heldAt) heldAt = now
    const step = nextStep({ phase, covered: !!el, held, loaded: engine.loaded(), failed: engine.failed(), fighting: engine.fighting(),
      since: now - began, heldFor: heldAt ? now - heldAt : 0, idleFor: now - touched })
    if (step.uncover) uncover()
    if (step.boot) { phase = 'boot'; engine.go() }
    if (step.done) { phase = 'done'; clearInterval(timer) }
  }
  return {
    get covered() { return !!el },
    get started() { return !!phase },
    touch() { touched = performance.now() },
    begin() {
      if (phase) return
      phase = 'files'
      began = touched = performance.now()
      if (local && !engine.loaded() && !engine.fighting()) el = curtain(reduced)
      // 先开计时再下载：open 万一抛错，幕布也会按时限撤掉，不会一直拦着按键。
      timer = setInterval(tick, 50)
      engine.open()
    },
  }
}
