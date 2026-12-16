// 手柄在菜单里的焦点导航。只挑看得见、能点的控件，按方向找最近的一个。
// 手柄打不了字，文字输入框不进焦点循环。
const PICK = 'button, input[type=checkbox], input[type=radio], input[type=range], select, summary, a[href]:not([target=_blank]), [tabindex]:not([tabindex="-1"])'

export function visible(el) {
  if (!el || el.hidden || el.disabled || el.closest('[hidden]')) return false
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
  return list.find(el => el.classList.contains('gold') && !minor(el)) || list.find(el => !minor(el)) || null
}

export function step(list, from, dir) {
  const [x, y, a] = centre(from)
  const [vx, vy] = { up: [0, -1], down: [0, 1], left: [-1, 0], right: [1, 0] }[dir]
  let best = null, score = Infinity
  for (const el of list) {
    if (el === from) continue
    const [u, v, b] = centre(el)
    // 用边缘距离判断方向，宽按钮也能左右切换。
    const along = vx ? (vx > 0 ? b.left - a.right : a.left - b.right) : (vy > 0 ? b.top - a.bottom : a.top - b.bottom)
    const centreAlong = (u - x) * vx + (v - y) * vy
    if (centreAlong <= 2 && along < -4) continue
    const across = vx ? Math.abs(v - y) : Math.abs(u - x)
    const s = Math.max(0, along) + across * 2.2
    if (s < score) { score = s, best = el }
  }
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
  el.scrollIntoView({ block: 'nearest', inline: 'nearest' })
}
export function marked() {
  return ring && ring.isConnected && visible(ring) ? ring : null
}
export function clear() {
  mark(null)
}
