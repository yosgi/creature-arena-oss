// 电视模式：?tv=1 强制开启，?tv=0 强制关闭；否则在「接了手柄 + 窗口 ≥ 1600px + 粗指针或无指针」时自动开启。
// 同屏 iframe 跟随父页面（iframe 只有半屏宽，不能自己按宽度判断）。电脑接电视时浏览器常报精细指针，那种情况用 ?tv=1。
;(function tvMode() {
  const q = new URLSearchParams(location.search), root = document.documentElement
  const parentTv = () => { try { return window.parent !== window && parent.document.documentElement.classList.contains('tv') } catch { return false } }
  const padOn = () => [...(navigator.getGamepads?.() || [])].some(g => g && g.connected)
  // 设置里记住的「开 / 关」，两个座位共用这一个（同一块屏幕）。?tv= 仍然优先。
  const pref = () => { try { return localStorage.getItem('couch.prologue.tv') } catch { return null } }
  const want = () => q.get('tv') === '1' || parentTv() ||
    (q.get('tv') !== '0' && window.parent === window && (pref() === 'on' || (pref() !== 'off' && innerWidth >= 1600 &&
     matchMedia('(pointer: coarse), (pointer: none)').matches && padOn())))
  const apply = () => root.classList.toggle('tv', want())
  apply()
  window.prologueTv = apply
  for (const e of ['gamepadconnected', 'gamepaddisconnected', 'resize', 'storage']) addEventListener(e, apply)
  if (window.parent !== window) setInterval(apply, 2000)
})()
// 同屏双人：两个同源 iframe 各占一个座位。这里读手柄和键盘，每帧把输入和镜头交给两边。
// 两人在同一片野外时画面合成一张，离远了沿两人连线的中垂线自动分屏；进屋、换区域或对战时左右各半。
const frames = [document.getElementById('p1'), document.getElementById('p2')]
const api = i => {
  try { return frames[i].contentWindow?.couchApi || null } catch { return null }
}

// 标准手柄布局：0 A, 1 B, 2 X, 3 Y, 4 LB, 5 RB, 8 Back, 9 Start, 10 L3（按下左摇杆）, 12-15 十字键。LT/RT 不用。
const BUTTONS = { a: 0, b: 1, x: 2, y: 3, lb: 4, rb: 5, back: 8, start: 9, l3: 10 }
// 一块键盘两个人：1P 左手 WASD、右手 F G R T；2P 右手方向键、左手 K L I O，两人的手不交叉。
const KEYS = [
  { up: 'KeyW', down: 'KeyS', left: 'KeyA', right: 'KeyD', a: ['KeyF', 'Space'], b: 'KeyG', x: 'KeyR', y: 'KeyT',
    lb: 'KeyQ', rb: 'KeyE', l3: 'ShiftLeft', back: 'Digit1', start: 'Tab' },
  { up: 'ArrowUp', down: 'ArrowDown', left: 'ArrowLeft', right: 'ArrowRight', a: 'KeyK', b: 'KeyL', x: 'KeyI', y: 'KeyO',
    lb: 'KeyU', rb: 'KeyP', l3: 'ShiftRight', back: 'Digit0', start: ['Enter', 'NumpadEnter'] },
]
const KEY_HELP = ['键盘 WASD · F/G/R/T = A/B/X/Y · Q/E = LB/RB · Tab 菜单', '键盘 方向键 · K/L/I/O = A/B/X/Y · U/P = LB/RB · 回车 菜单']
// taps 记住这一帧内按下又松开的键，短按也不会漏。
const held = new Set(), taps = new Set()
function bound(code) {
  return KEYS.some(map => Object.values(map).some(v => v === code || (Array.isArray(v) && v.includes(code))))
}
function keyEvent(e, down) {
  // 松键一律处理：按着 Cmd/Ctrl 时松开的键也要清掉，否则人物会一直走。
  if (!down) held.delete(e.code)
  if (e.metaKey || e.ctrlKey || e.altKey || !bound(e.code)) return
  e.preventDefault()
  if (down) {
    held.add(e.code)
    if (!e.repeat) taps.add(e.code)
  }
}
// 焦点只是在本页的两个 iframe 之间移动时不算离开；整页真正失焦才清掉按住的键。
function release() {
  setTimeout(() => {
    if (document.hasFocus()) return
    held.clear()
    taps.clear()
  }, 0)
}
window.couchHost = { key: keyEvent, blur: release }
addEventListener('keydown', e => keyEvent(e, true))
addEventListener('keyup', e => keyEvent(e, false))
addEventListener('blur', release)
document.addEventListener('visibilitychange', () => document.hidden && release())

const down1 = k => held.has(k) || taps.has(k)
const keyDown = v => (Array.isArray(v) ? v.some(down1) : down1(v))
function readKeys(map) {
  const out = { x: keyDown(map.right) - keyDown(map.left), y: keyDown(map.down) - keyDown(map.up), held: {} }
  for (const k of Object.keys(BUTTONS)) out.held[k] = keyDown(map[k])
  return out
}
function readPad(g) {
  const dead = v => (Math.abs(v) < 0.22 ? 0 : v)
  const b = n => !!g.buttons[n]?.pressed
  let x = dead(g.axes[0] || 0), y = dead(g.axes[1] || 0)
  const dx = b(15) - b(14), dy = b(13) - b(12)
  if (dx || dy) { x = dx; y = dy }
  const out = { x, y, held: {} }
  for (const [k, n] of Object.entries(BUTTONS)) out.held[k] = b(n)
  return out
}

const last = [{}, {}], navState = [{ dir: '', next: 0 }, { dir: '', next: 0 }]
function direction(x, y) {
  if (Math.max(Math.abs(x), Math.abs(y)) < 0.55) return ''
  return Math.abs(x) > Math.abs(y) ? (x > 0 ? 'right' : 'left') : (y > 0 ? 'down' : 'up')
}
function input(i, raw, now) {
  const press = {}
  for (const k of Object.keys(BUTTONS)) press[k] = raw.held[k] && !last[i][k]
  // Back 只用来再看一次键位说明，不交给游戏。
  if (press.back) showLegend(now)
  press.back = false
  last[i] = raw.held
  const dir = direction(raw.x, raw.y), s = navState[i]
  let nav = ''
  if (dir !== s.dir) { s.dir = dir; nav = dir; s.next = now + 380 }
  else if (dir && now >= s.next) { nav = dir; s.next = now + 140 }
  return { x: raw.x, y: raw.y, nav, press, held: { ...raw.held } }
}

// 手柄按 gamepad.index 固定绑定座位：先按键的手柄先占 1P，拔掉后只空出自己的座位，不会串到另一人。
const seats = [null, null], keyboardAt = [-Infinity, -Infinity]
function bindPads(now) {
  const all = navigator.getGamepads?.() || []
  const live = i => all[i] && all[i].connected
  seats.forEach((index, s) => { if (index != null && !live(index)) seats[s] = null })
  for (const g of all) {
    if (!g || !g.connected || seats.includes(g.index)) continue
    const woke = g.buttons.some(b => b.pressed) || g.axes.some(v => Math.abs(v) > 0.5)
    // 优先占一个最近 10 秒没人用键盘的空座位，不把正在用键盘的人挤掉。
    const open = [0, 1].filter(s => seats[s] == null)
    const free = open.find(s => now - keyboardAt[s] > 10000) ?? open[0]
    if (woke && free != null) {
      seats[free] = g.index
      last[free] = readPad(g).held // 唤醒手柄的那一下不算操作
    }
  }
  return seats.map(index => (index == null ? null : all[index]))
}

let joinAt = 0, joinWait = 3000, labels = ['', ''], quietAt = performance.now() + 6000
function showLegend(now) {
  quietAt = now + 6000
}
function frame(now) {
  requestAnimationFrame(frame)
  try {
    step(now)
  } catch (e) {
    console.error(e)
  }
}
function guard(fn) {
  try {
    return fn()
  } catch (e) {
    console.error(e)
    return null
  }
}
function step(now) {
  const pads = bindPads(now)
  const raws = [0, 1].map(i => (pads[i] ? readPad(pads[i]) : readKeys(KEYS[i])))
  raws.forEach((r, i) => { if (!pads[i] && (r.x || r.y || Object.values(r.held).some(Boolean))) keyboardAt[i] = now })
  const sources = [0, 1].map(i => (pads[i] ? '手柄 ' + (pads[i].index + 1) : KEY_HELP[i]))
  sources.forEach((label, i) => {
    if (label !== labels[i]) {
      labels[i] = label
      document.getElementById('pad' + (i + 1)).textContent = (i ? '2P · ' : '1P · ') + label
      quietAt = now + 6000
    }
  })
  document.getElementById('pads').classList.toggle('quiet', now > quietAt)
  taps.clear()
  const a = api(0), b = api(1)
  const one = a && guard(() => a.info()), two = b && guard(() => b.info())
  const p1 = input(0, raws[0], now), p2 = input(1, raws[1], now)
  if (a) guard(() => a.input(p1))
  if (b) guard(() => b.input(p2))
  // 1P 真正进了房间，2P 才跟进；加入失败（单人存档、座位被占）就逐次拉长间隔，最多 60 秒试一次。
  if (one?.joined && two && !two.online && now > joinAt) {
    joinAt = now + joinWait
    joinWait = Math.min(60000, joinWait * 2)
    b.join(one.code)
  }
  if (two?.joined) joinWait = 3000
  if (one && !one.online && two?.online) b.leave()
  const f1 = one?.field, f2 = two?.field
  const merged = !!(f1 && f2 && f1.pos && !one.fight && !two.fight && f1.region === f2.region && f1.region >= 0 &&
    !f1.indoor && !f2.indoor && one.code === two.code)
  document.body.className = merged ? 'merged' : 'fixed'
  const prompts = merged ? { [one.me]: f1.act || '', [two.me]: f2.act || '' } : null
  // 动作目标的轮廓也一样：两层都画两个人的（上层只画自己那一半，接缝另一边的轮廓不能丢）。
  const focus = merged ? { [one.me]: f1.focus || null, [two.me]: f2.focus || null } : null
  const tags = one?.joined && two?.joined && one.code === two.code && one.me !== two.me ? { [one.me]: '1P', [two.me]: '2P' } : null
  if (a) guard(() => {
    a.camera(merged ? { pts: f1.pos, tags, prompts, focus, top: false } : { tags })
    a.half(merged ? 'left' : '')
  })
  if (b) guard(() => {
    b.camera(merged ? { pts: f1.pos, tags, prompts, focus, top: true, holes: (a && guard(() => a.hud())) || [] } : { tags, top: true })
    b.half(merged ? 'right' : '')
  })
}
requestAnimationFrame(frame)
