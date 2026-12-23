// The same Maple Bridge minigame played by both couch seats: the host (couch.js) merges the two
// panels into one large one in the middle. A seat page still draws the picture (frame in
// town_games.js), copied here every frame; below, each player has a column with their own keys and
// text. Pressing B only takes that player out, and the other returns to the panel in their half at
// once.
import { tr } from './i18n.js'
import { actionKey, buttonFace, sayKeys } from './pad.js'

// Whether both play the same round: equal ids, neither paused nor gone.
export const samePlay = (a, b) => !!(a && b && a.id === b.id && a.region === b.region)

export function createTownBox(press) {
  const box = document.createElement('section')
  box.id = 'sharedTown'
  box.hidden = true
  box.setAttribute('aria-label', tr('两人一起的小活动'))
  const side = n => '<div class="seat' + n + '"><b>' + n + 'P</b><p aria-live="polite"></p><span></span></div>'
  box.innerHTML = '<header><strong></strong><small></small></header><canvas hidden></canvas><p class="how"></p><footer>' + side(1) + side(2) + '</footer>'
  // Keep the focus where it is: taking it blurs the seat page, which drops both players' held keys.
  box.addEventListener('pointerdown', e => e.preventDefault())
  document.body.appendChild(box)
  const [header, canvas, how, foot] = box.children, [title, clock] = header.children, g = canvas.getContext('2d')
  const put = (el, text) => { if (el.textContent !== text) el.textContent = text }
  function buttons(root, seat, list, pad) {
    const key = JSON.stringify([list, pad])
    if (root.dataset.key === key) return
    root.dataset.key = key
    root.replaceChildren(...list.map(([k, label]) => {
      const b = document.createElement('button'), [hint, words] = buttonFace(k, label, seat, pad)
      b.type = 'button'
      b.tabIndex = -1
      b.className = 'tp-' + k
      if (hint) { const cap = document.createElement('kbd'); cap.textContent = hint; b.append(cap) }
      b.append(words)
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
      // What both read is said once, in the middle.
      const same = a.line && a.line === b.line ? a.line : ''
      put(how, [same, a.together].filter(Boolean).join('　') || sayKeys(a.how, k => [...new Set([actionKey(k, 1, a.pad), actionKey(k, 2, b.pad)])].join(' / ')))
      ;[a, b].forEach((s, i) => {
        put(foot.children[i].children[1], same ? '' : s.line)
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
