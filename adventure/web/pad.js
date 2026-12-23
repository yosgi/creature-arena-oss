// 浏览器或嵌入页禁用手柄时，保留键鼠和触屏控制。
export function gamepads() {
  try { return navigator.getGamepads?.() || [] } catch { return [] }
}

// 标准手柄布局：0 A, 1 B, 2 X, 3 Y, 4 LB, 5 RB, 8 Back, 9 Start, 10 L3（按下左摇杆）, 12-15 十字键。LT/RT 内容分页。
export const BUTTONS = { a: 0, b: 1, x: 2, y: 3, lb: 4, rb: 5, lt: 6, rt: 7, back: 8, start: 9, l3: 10 }
// 同屏两人共用一块键盘时，各座位的键（和 couch.js 的 KEYS 一致，test_couch.py 核对）。菜单在键盘上是 Start 那个键。
export const COUCH_KEYS = {
  1: { A: 'F', B: 'G', X: 'R', Y: 'T', LB: 'Q', RB: 'E', LT: 'Z', RT: 'C', L3: 'Tab', Start: 'Tab' },
  2: { A: 'K', B: 'L', X: 'I', Y: 'O', LB: 'U', RB: 'P', LT: 'J', RT: 'M', L3: '回车', Start: '回车' },
}
// 单人用键盘时菜单里的换页键（game.js 的 menuKey）。野外按钮上的键由 style.css 标。
const SOLO_KEYS = { LB: 'Q', RB: 'E', LT: 'Z', RT: 'C' }
// 界面上该写哪个键：手柄写 A / B / X / Y；同屏的座位正用键盘时写键盘上真正要按的那个。
export function keyName(key) {
  const root = globalThis.document?.documentElement
  if (!root?.dataset || root.hasAttribute('data-gamepad')) return key
  return (root.dataset.couch ? COUCH_KEYS[root.dataset.couch] : SOLO_KEYS)?.[key] || key
}
// 单人用键盘打战斗：E 换人（A）、Q 护盾（B）、F / R 出另外两张牌，空格放绝招。
export const BATTLE_KEYS = { e: 'a', q: 'b', f: 'x', r: 'y', ' ': 'lb' }
const SOLO_BATTLE = { A: 'E', B: 'Q', X: 'F', Y: 'R', LB: '空格', Start: '' }
export function battleKey(key) {
  const root = globalThis.document?.documentElement
  if (!root?.dataset || root.hasAttribute('data-gamepad') || root.dataset.couch) return keyName(key)
  return SOLO_BATTLE[key] ?? key
}
// 不走焦点、直接按键的面板（枫桥镇的小活动）：手柄写 A / B / X / Y；同屏的座位（1、2）用键盘时写各自真正要按的；
// 单人键盘写 E / Esc / F / Y（game.js 的 onkeydown）。左右不写。
export const actionKey = (k, couch, onPad) => k === 'left' || k === 'right' ? '' :
  onPad ? k.toUpperCase() : couch ? COUCH_KEYS[couch][k.toUpperCase()] : { a: 'E', b: 'Esc', x: 'F', y: 'Y' }[k]
// 服务端写的玩法说明里的 A / B / X / Y，换成这台设备上真正要按的键。
// 不用后行断言（?<!）：旧一点的 Safari 在解析时就报错，整个客户端都打不开。
export const sayKeys = (text, name) => text.replace(/(^|[^A-Za-z])([ABXY])(?![A-Za-z])/g, (_, before, k) => before + name(k.toLowerCase()))
// 写死在界面里的键位小标：data-keycap 记手柄上的名字，换了设备时由 refreshKeycaps 改字。
export const keycap = key => '<kbd data-keycap="' + key + '">' + keyName(key) + '</kbd>'
export function refreshKeycaps(root = document) {
  for (const el of root.querySelectorAll('[data-keycap]')) el.textContent = keyName(el.dataset.keycap)
}
export function readPad(g) {
  const dead = v => (Math.abs(v) < 0.22 ? 0 : v)
  const b = n => !!g.buttons[n]?.pressed
  let x = dead(g.axes[0] || 0), y = dead(g.axes[1] || 0)
  const dx = b(15) - b(14), dy = b(13) - b(12)
  if (dx || dy) { x = dx; y = dy }
  const out = { x, y, held: {} }
  for (const [k, n] of Object.entries(BUTTONS)) out.held[k] = b(n)
  return out
}

export function inputState(last = {}) {
  return { last, dir: '', next: 0 }
}
function direction(x, y) {
  if (Math.max(Math.abs(x), Math.abs(y)) < 0.55) return ''
  return Math.abs(x) > Math.abs(y) ? (x > 0 ? 'right' : 'left') : (y > 0 ? 'down' : 'up')
}
export function sample(s, raw, now) {
  const press = {}
  for (const k of Object.keys(BUTTONS)) press[k] = raw.held[k] && !s.last[k]
  s.last = raw.held
  const dir = direction(raw.x, raw.y)
  let nav = ''
  if (dir !== s.dir) { s.dir = dir; nav = dir; s.next = now + 380 }
  else if (dir && now >= s.next) { nav = dir; s.next = now + 140 }
  return { x: raw.x, y: raw.y, nav, press, held: { ...raw.held } }
}

// 手柄在菜单里的焦点导航。只挑看得见、能点的控件，按方向找最近的一个。
// 手柄打不了字，文字输入框不进焦点循环。
const PICK = 'button, input[type=checkbox], input[type=radio], input[type=range], select, summary, a[href]:not([target=_blank]), [tabindex]:not([tabindex="-1"])'

export function visible(el) {
  if (!el || el.hidden || el.disabled || el.closest('[hidden], [data-page-hidden]')) return false
  const r = el.getBoundingClientRect()
  if (!r.width || !r.height) return false
  const s = getComputedStyle(el)
  return s.visibility !== 'hidden' && s.display !== 'none' && s.pointerEvents !== 'none'
}

export function candidates(root) {
  return [...root.querySelectorAll(PICK)].filter(visible)
}

function centre(el) {
  const r = el.getBoundingClientRect()
  return [r.left + r.width / 2, r.top + r.height / 2, r]
}

// 选默认焦点：金色主按钮优先，其次第一个可点的。分页标签和复制链接这类次要按钮排在后面。
export function preferred(list) {
  // 购买按钮也不给默认焦点，免得连按 A 过对话时花掉金币。
  const minor = el => el.closest('.tripTabs') || el.matches('[data-buy], #purchase') || /^(复制|扫码)/.test(el.textContent.trim()) || (el.closest('#pause') && /^返回标题/.test(el.textContent.trim()))
  // 批量放生勾选时翻了页：焦点给这一页的第一只，不给「放生所选」。
  // 整页都不能放生时也停在第一行（按 A 只会说明原因）。
  const row = list.find(el => el.matches('.monRow[aria-pressed]')) || list.some(el => el.id === 'bulkGo') && list.find(el => el.matches('.monRow'))
  if (row) return row
  const first = list.find(el => el.classList.contains('gold') && !minor(el)) || list.find(el => !minor(el)) || null
  // 整页只剩「返回」能停（手记）：停在正看着的那一页的标签上，不然刚打开按 A 就关掉了。
  return first?.id === 'closeSheet' && list.find(el => el.matches('.tripTabs > .gold')) || first
}

export function step(list, from, dir) {
  const [x, y, a] = centre(from)
  const [vx, vy] = { up: [0, -1], down: [0, 1], left: [-1, 0], right: [1, 0] }[dir]
  const inList = from.closest('#crew #wildList')
  let best = null, score = Infinity
  for (const el of list) {
    if (el === from) continue
    const [u, v, b] = centre(el)
    // 用边缘距离判断方向，宽按钮也能左右切换。
    const along = vx ? (vx > 0 ? b.left - a.right : a.left - b.right) : (vy > 0 ? b.top - a.bottom : a.top - b.bottom)
    const centreAlong = (u - x) * vx + (v - y) * vy
    if (centreAlong <= 2 && along < -4) continue
    const across = vx ? Math.abs(v - y) : Math.abs(u - x)
    // 伙伴列表自己会滚：先走完列表里的，再跳到外面的按钮（滚出去的那几行和外面的按钮位置会重叠）。
    const s = Math.max(0, along) + across * 2.2 + (inList && !inList.contains(el) ? 400 : 0)
    if (s < score) { score = s, best = el }
  }
  // 「返回」在最底下，再按下就绕回这一页的第一项（商店默认停在返回，不绕就像按了没反应）。
  if (!best && dir === 'down' && from.id === 'closeSheet')
    return list.find(el => el !== from && !el.closest('#fieldMenuTabs, .tripTabs')) || null
  return best
}

let ring = null
export function mark(el) {
  if (ring && ring !== el) ring.classList.remove('pad-focus')
  ring = el
  if (!el) return
  el.classList.add('pad-focus')
  // 同屏模式不移动真实焦点：焦点在两个 iframe 之间跳会触发失焦，清掉另一人按住的键。
  if (!document.documentElement.dataset.couch) el.focus({ preventScroll: true })
  if (el.closest('#wildList, #guideBody') || !el.closest('[data-paged], dialog')) el.scrollIntoView({ block: 'nearest', inline: 'nearest' })
}
export function marked() {
  return ring && ring.isConnected && visible(ring) ? ring : null
}
export function clear() {
  mark(null)
}
