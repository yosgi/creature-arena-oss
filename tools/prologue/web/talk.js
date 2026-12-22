// 同屏双人的合并对话：两人在看同一段对话时，主机（couch.js）把两边的对话框合成屏幕底部正中的一个。
// 两边的对话仍各自留着（只是藏起来），翻页、选择照旧走各自的代码；这里只决定能不能合、对方按了之后这边跟着做什么，再把内容画出来。

// 两边的对话能不能合成一个。能合时返回现在该停在第几步（两边取靠后的那个），不能合返回 -1。
// rows：每页「谁说的 + 内容」；stage：第几步（选项在最后一页之后另开一步的，会等于页数）；ends：最后的选项。
// 前面相同、后面因人而异的（面包带够没有），相同的部分一起看，到了不同的地方就分开。
// 道馆学徒的约战问候（gymGreeting）不合：看完就开打，一个人按了不能替另一个人应战（评审 B1）。
export function sharedStage(a, b) {
  if (!a || !b || a.id !== b.id || a.id === 'gymGreeting') return -1
  const stage = Math.max(a.stage, b.stage), short = Math.min(a.rows.length, b.rows.length)
  let same = 0
  while (same < short && a.rows[same] === b.rows[same]) same++
  const sameEnd = same === a.rows.length && same === b.rows.length && a.ends === b.ends
  return sameEnd || stage < Math.min(same, short - 1) ? stage : -1
}

// 一个人选了 cmd，另一个人这边怎么办：'same' 一起选，'close' 收起（事情已经替两人办了），'' 各选各的。
// 只有影响两个人的才一起算；花自己的东西、开自己的对战、伙伴归自己的，都不能替对方选。
const TOGETHER = {
  dismiss: 'same', continue: 'same', coop: 'close',
  'tide_quest:accept': 'close', 'tide_quest:later': 'same', 'lamplight:meet_dragon': 'close',
}
export const partnerMove = (id, cmd) => TOGETHER[id + ':' + cmd] || TOGETHER[cmd] || ''

// 画面：一个对话框，press(seat, i) 是鼠标或触屏点了第 i 个按钮（-1 是「继续」）。
export function createTalk(press) {
  const box = document.createElement('section')
  box.id = 'sharedTalk'
  box.hidden = true
  box.setAttribute('role', 'region')
  box.setAttribute('aria-label', '两人一起的对话')
  box.innerHTML = '<header><canvas width="56" height="56" hidden></canvas><strong></strong><small></small></header>' +
    '<p aria-live="polite"></p><footer></footer>'
  // 焦点留在原处：移到这里会让座位页失焦，清掉两人按住的键。
  box.addEventListener('pointerdown', e => e.preventDefault())
  document.body.appendChild(box)
  const [face, name, count] = box.firstChild.children, line = box.children[1], foot = box.lastChild
  let drawn = ''
  function button(label, i, gold, who) {
    const b = document.createElement('button')
    b.type = 'button'
    b.tabIndex = -1
    b.textContent = label
    b.classList.toggle('gold', gold)
    for (const seat of who) {
      const tag = document.createElement('i')
      tag.className = 'seat' + seat
      tag.textContent = seat + 'P'
      b.append(tag)
    }
    b.onclick = () => press(i)
    foot.append(b)
  }
  return {
    hide() {
      if (!box.hidden) box.hidden = true
      drawn = ''
    },
    show(a, b) {
      const at = Math.min(a.stage, a.rows.length - 1), [who, ...text] = a.rows[at].split('\n')
      const key = JSON.stringify([a.id, at, who, text, a.choices, a.cmds, a.focus, b.focus, !!a.face])
      if (key === drawn) return
      drawn = key
      name.textContent = who
      line.textContent = text.join('\n')
      count.textContent = a.rows.length > 1 ? at + 1 + ' / ' + a.rows.length : ''
      face.hidden = !a.face
      if (a.face) {
        const c = face.getContext('2d')
        c.imageSmoothingEnabled = false
        c.clearRect(0, 0, 56, 56)
        c.drawImage(a.face, 0, 0, 56, 56)
      }
      foot.textContent = ''
      const hint = document.createElement('span')
      // 「返回」没有命令：只是自己先走开，不算要各自选的。
      const real = a.cmds.filter(Boolean)
      hint.textContent = real.some(cmd => !partnerMove(a.id, cmd)) ? '各自选择' : real.length > 1 ? '谁选都算两个人的' : '谁按确认都行'
      foot.append(hint)
      if (a.choices.length) a.choices.forEach((label, i) => button(label, i, i === 0, a.choices.length > 1 ? [1, 2].filter(s => (s === 1 ? a : b).focus === i) : []))
      else button('继续　›', -1, true, [])
      box.hidden = false
    },
  }
}
