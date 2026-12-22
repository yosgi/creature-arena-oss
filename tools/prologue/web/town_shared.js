// 同屏双人一起玩枫桥镇的同一局小活动：主机（couch.js）把两边一样的面板合成正中一个大的。
// 画面仍由座位页画（town_games.js 的 frame），这里每帧拷过来；下面一人一栏，写各自真正要按的键和各自的话。
// 谁按 B 只有谁走：剩下的那位马上回到自己那半边的面板。
import { actionKey, sayKeys } from './pad.js'

// 两边是不是在玩同一局（同一局的 id 一样；各玩各的、一边暂停或已经走开就不合）。
export const samePlay = (a, b) => !!(a && b && a.id === b.id && a.region === b.region)

export function createTownBox(press) {
  const box = document.createElement('section')
  box.id = 'sharedTown'
  box.hidden = true
  box.setAttribute('aria-label', '两人一起的小活动')
  const side = n => '<div class="seat' + n + '"><b>' + n + 'P</b><p aria-live="polite"></p><span></span></div>'
  box.innerHTML = '<header><strong></strong><small></small></header><canvas hidden></canvas><p class="how"></p><footer>' + side(1) + side(2) + '</footer>'
  // 焦点留在原处：移到这里会让座位页失焦，清掉两人按住的键。
  box.addEventListener('pointerdown', e => e.preventDefault())
  document.body.appendChild(box)
  const [header, canvas, how, foot] = box.children, [title, clock] = header.children, g = canvas.getContext('2d')
  const put = (el, text) => { if (el.textContent !== text) el.textContent = text }
  function buttons(root, seat, list, pad) {
    const key = JSON.stringify([list, pad])
    if (root.dataset.key === key) return
    root.dataset.key = key
    root.replaceChildren(...list.map(([k, label]) => {
      const b = document.createElement('button'), hint = actionKey(k, seat, pad)
      b.type = 'button'
      b.tabIndex = -1
      b.className = 'tp-' + k
      if (hint) { const cap = document.createElement('kbd'); cap.textContent = hint; b.append(cap) }
      b.append(label)
      b.onpointerdown = () => press(seat, k)
      return b
    }))
  }
  return {
    hide() { if (!box.hidden) box.hidden = true },
    show(a, b) {
      box.hidden = false
      if (box.dataset.shape !== a.shape) box.dataset.shape = a.shape
      if (box.dataset.kind !== a.kind) box.dataset.kind = a.kind
      put(title, a.title)
      put(clock, a.clock)
      put(how, sayKeys(a.how, k => [...new Set([actionKey(k, 1, a.pad), actionKey(k, 2, b.pad)])].join(' / ')))
      ;[a, b].forEach((s, i) => {
        put(foot.children[i].children[1], s.line)
        buttons(foot.children[i].children[2], i + 1, s.bar, s.pad)
      })
      canvas.hidden = a.shape !== 'full'
      if (canvas.hidden || !a.canvas.width) return
      if (canvas.width !== a.canvas.width) { canvas.width = a.canvas.width; canvas.height = a.canvas.height }
      g.clearRect(0, 0, canvas.width, canvas.height)
      g.drawImage(a.canvas, 0, 0)
    },
  }
}
