// 新手故事教程：林博士带着收服第一只伙伴，一步一步教走动、潜行、对战、出牌、投球、菜单和互动。
// 不挡游戏：根节点 pointer-events:none，只有「下一步」「跳过」两个按钮能点；画面照常能看能玩。
// 宿主把玩家真正做出的动作喂进来：controller.step({ type: 'move' | 'sneak' | 'battle' | 'card' | 'won' | 'caught' | 'menu' })。
// 另外认三个辅助事件：{ type: 'next' }（手柄 RB 之类，相当于点「下一步」）、
// { type: 'back', down: true|false }（B 按下/松开，按住 0.8 秒跳过）、{ type: 'skip' }。

const PREFIX = 'summer.tutorial.'
const HOLD_SKIP_MS = 800
const DONE_FLASH_MS = 750

// 记一下教程看过没有。隐私模式或存储满了会抛错，一律吞掉，当作没看过/写不进去。
export function tutorialSeen(key) {
  try {
    return localStorage.getItem(PREFIX + key) === '1'
  } catch {
    return false
  }
}
export function markTutorialSeen(key) {
  try {
    localStorage.setItem(PREFIX + key, '1')
  } catch {}
}

// 各输入方式的键位。全部对照 README「试玩操作」和 couch.js 的 KEYS、game.js 的键盘处理，不自造键。
// 单人键盘：WASD/方向键走，E 或空格按右下角的动作键（对话、挑战、投球……），F 按小副键，B 背包，J 手记；潜行、出牌用鼠标点。
// 手柄：A 动作键（对话、挑战、投球……）、X 小副键、B 返回、按住 LB 潜行、Start 菜单、LB/RB 翻页、Back 看键位。
// 同屏键盘：1P F/G/R/T = A/B/X/Y、Q/E = LB/RB、Tab 菜单、1 键位说明；2P K/L/I/O、U/P、回车、0。
const PAD = { a: 'A', b: 'B', x: 'X', y: 'Y', lb: 'LB', rb: 'RB', start: 'Start', back: 'Back', move: '左摇杆' }
const COUCH1 = { a: 'F', b: 'G', x: 'R', y: 'T', lb: 'Q', rb: 'E', start: 'Tab', back: '1', move: 'WASD' }
const COUCH2 = { a: 'K', b: 'L', x: 'I', y: 'O', lb: 'U', rb: 'P', start: '回车', back: '0', move: '方向键' }

// 手柄类（真手柄和同屏键盘）共用一套说法，只换键名。
function padLike(m, isPad) {
  return {
    move: [[m.move, '走动']],
    interact: [[m.a, '互动']],
    sneak: [['按住 ' + m.lb, '潜行']],
    // 挑战、投球不一定在主按钮上（身边有人时主按钮是「对话」，挑战挪到副键）：只说键是哪个，按钮上写着做什么（评审 C6）。
    battle: [[m.a, '主按钮'], [m.x, '副键'], ['看按钮上的字', '挑战']],
    caught: [[m.a, '主按钮'], [m.x, '副键'], ['看按钮上的字', '投球']],
    menu: [[m.start, '打开菜单'], [m.lb + '/' + m.rb, '翻页']],
    card: [[[m.a, m.b, m.x, m.y].join('/'), '出牌'], [m.lb, '绝招'], ['按住 ' + m.start, '撤退']],
    next: m.rb,
    skip: '长按 ' + m.b + (isPad ? '' : ' 或 Esc'),
    legend: m.back,
  }
}
const GLYPHS = {
  keyboard: {
    move: [['WASD', '走动'], ['方向键', '也行']],
    interact: [['E / 空格', '互动']],
    sneak: [['点「潜行」', '潜行']],
    battle: [['E / 空格', '主按钮'], ['F', '副键'], ['点「挑战」', '也行']],
    caught: [['E / 空格', '主按钮'], ['F', '副键'], ['点「投球」', '也行']],
    menu: [['B', '背包'], ['J', '手记']],
    card: [['点手牌', '出牌']],
    next: '',
    skip: 'Esc',
    legend: '',
  },
  touch: {
    move: [['左下摇杆', '走动']],
    interact: [['点右下角的动作键', '互动']],
    sneak: [['点「潜行」', '潜行']],
    battle: [['点写着「挑战」的按钮', '挑战']],
    caught: [['点写着「投球」的按钮', '投球']],
    menu: [['点左上「背包」', '打开菜单']],
    card: [['点手牌', '出牌']],
    next: '',
    skip: '',
    legend: '',
  },
  pad: padLike(PAD, true),
  couch1: padLike(COUCH1, false),
  couch2: padLike(COUCH2, false),
}

// 一段小故事：林博士带你收服第一只伙伴，顺手把走动、潜行、对战、出牌、投球、菜单都教一遍。
// wait 是要等的动作；canNext 的步骤眼下可能做不到（身边没有合适的野生伙伴、对战输了），给一个「下一步」。
// 'caught' 由宿主在自己收服成功时喂进来；'won' 在打赢野战、对手趴下时喂进来。
const SPEAKER = '林博士'
const STEPS = [
  { id: 'move', wait: ['move'], title: '出发！', text: '「这只伙伴就交给你了。镇口草丛里有野生伙伴在闹腾，我们去收服你的第一只伙伴吧——先走两步。」' },
  { id: 'sneak', wait: ['sneak'], canNext: true, title: '轻一点', text: '「看到头顶冒问号的那只了吗？它们容易受惊。潜行着慢慢靠近，别把它吓跑。」' },
  { id: 'battle', wait: ['battle'], canNext: true, title: '先较量一下', text: '「它和你的伙伴差不多强，直接投球会被弹开。先挑战它！只有你的伙伴高出 3 级以上，才能直接投球。」' },
  { id: 'card', wait: ['card', 'won'], canNext: true, title: '看准时机出牌', text: '「伙伴会自己打。你在旁边出牌帮它：护盾、换人、绝招，每张牌角上标着键。」' },
  { id: 'caught', wait: ['caught'], canNext: true, title: '趁现在投球！', text: '「赢了！它趴下了，20 秒内只有你能抓它，投球的成功率高得多。输了也没关系，再找一只挑战。」' },
  { id: 'menu', wait: ['menu'], canNext: true, title: '你的第一只伙伴', text: '「干得漂亮！队伍、背包、手记和地图都在菜单里。走到人、门或发光处，右下角的动作键就会变成能做的事，目标会亮一圈边。去冒险吧！」' },
]

function el(tag, cls, text) {
  const n = document.createElement(tag)
  if (cls) n.className = cls
  if (text != null) n.textContent = text
  return n
}

// 模块自己带样式：页面没引 tutorial.css 时补一个 <link>，宿主不用记着加。
function ensureStyle() {
  try {
    if (document.querySelector('link[data-tutorial-css]')) return
    const link = document.createElement('link')
    link.rel = 'stylesheet'
    link.href = new URL('./tutorial.css', import.meta.url).href
    link.dataset.tutorialCss = ''
    document.head.appendChild(link)
  } catch {}
}

/**
 * 开始教程。
 * @param {object} o
 * @param {'keyboard'|'touch'|'pad'|'couch1'|'couch2'} o.input 输入方式，决定显示哪套键名
 * @param {HTMLElement} [o.container] 挂在哪；默认 document.body
 * @param {(r:{skipped:boolean, completed:string[]})=>void} [o.onDone] 结束（走完或跳过）时回调一次
 * @param {1|2} [o.seat] 同屏座位，只影响配色；couch1/couch2 会自动推出来
 * @param {'top'|'bottom'} [o.position] 提示条贴上沿还是下沿，默认上沿（下沿有摇杆和动作按钮）
 * @param {number} [o.start] 从第几步开始（调试用）
 * @returns {{ step(e:{type:string, down?:boolean}):boolean, skip():void, done:Promise<{skipped:boolean, completed:string[]}>, readonly current:string|null }}
 */
export function startTutorial({ input = 'keyboard', container, onDone, seat, position = 'top', start = 0 } = {}) {
  const glyphs = GLYPHS[input] || GLYPHS.keyboard
  if (seat == null) seat = input === 'couch2' ? 2 : input === 'couch1' ? 1 : 0
  const host = container || document.body
  ensureStyle()

  const root = el('div', 'tut-root')
  root.dataset.pos = position === 'bottom' ? 'bottom' : 'top'
  root.dataset.input = input
  if (seat) root.dataset.seat = String(seat)
  if (host !== document.body) root.classList.add('tut-in-box')
  root.setAttribute('role', 'region')
  root.setAttribute('aria-label', '新手教程')

  const card = el('div', 'tut-card')
  const head = el('div', 'tut-head')
  const dots = el('div', 'tut-dots')
  const count = el('span', 'tut-count')
  const title = el('div', 'tut-title')
  const who = el('span', 'tut-who', SPEAKER)
  head.append(who, dots, count)
  const text = el('div', 'tut-text')
  const keys = el('div', 'tut-keys')
  const foot = el('div', 'tut-foot')
  const skipHint = el('span', 'tut-skip-hint')
  const nextBtn = el('button', 'tut-btn tut-next', '下一步')
  const skipBtn = el('button', 'tut-btn tut-skip', '跳过')
  nextBtn.type = skipBtn.type = 'button'
  // 不抢焦点：同屏模式里焦点在两个 iframe 间跳会清掉另一人按住的键（见 pad.js mark）。
  nextBtn.tabIndex = skipBtn.tabIndex = -1
  foot.append(skipHint, nextBtn, skipBtn)
  const live = el('div', 'tut-live')
  live.setAttribute('aria-live', 'polite')
  card.append(head, title, text, keys, foot, live)
  root.append(card)
  for (let i = 0; i < STEPS.length; i++) dots.append(el('i'))
  host.append(root)

  let index = Math.max(0, Math.min(STEPS.length - 1, start | 0))
  let finished = false
  let advancing = null
  let holdTimer = null
  const completed = []
  let resolveDone
  const done = new Promise(r => (resolveDone = r))

  function chip(k, label) {
    const c = el('span', 'tut-chip')
    c.append(el('kbd', null, k), el('span', null, label))
    return c
  }

  function render() {
    const s = STEPS[index]
    root.dataset.step = s.id
    card.classList.remove('tut-ok')
    ;[...dots.children].forEach((d, i) => (d.className = i < index ? 'on' : i === index ? 'now' : ''))
    count.textContent = index + 1 + ' / ' + STEPS.length
    title.textContent = s.title
    text.textContent = s.text
    keys.replaceChildren(...glyphs[s.id].map(([k, label]) => chip(k, label)))
    // 最后一步顺带告诉手柄玩家：Back 能再看一次键位。
    if (s.id === 'menu') keys.append(...glyphs.interact.map(([k, label]) => chip(k, label)))
    if (s.id === 'menu' && glyphs.legend) keys.append(chip(glyphs.legend, '看键位'))
    nextBtn.hidden = !s.canNext
    nextBtn.textContent = index === STEPS.length - 1 ? '完成' : '下一步'
    if (glyphs.next) nextBtn.dataset.key = glyphs.next
    else delete nextBtn.dataset.key
    skipHint.textContent = glyphs.skip ? glyphs.skip + ' 跳过' : ''
    live.textContent = s.title + '。' + s.text
  }

  function finish(skipped) {
    if (finished) return
    finished = true
    clearTimeout(advancing)
    clearTimeout(holdTimer)
    removeEventListener('keydown', onKey, true)
    root.classList.add('tut-leave')
    setTimeout(() => root.remove(), 260)
    const result = { skipped, completed: completed.slice() }
    resolveDone(result)
    try {
      onDone?.(result)
    } catch (err) {
      console.error(err)
    }
  }

  // 做对了先亮一下「做到了」，再翻到下一步；最后一步做完就收起。
  function advance(how) {
    if (finished || advancing) return
    const s = STEPS[index]
    if (how === 'action') {
      completed.push(s.id)
      card.classList.add('tut-ok')
      title.textContent = '做到了！'
      live.textContent = '做到了'
    }
    advancing = setTimeout(
      () => {
        advancing = null
        if (finished) return
        if (index >= STEPS.length - 1) return finish(false)
        index++
        render()
      },
      how === 'action' ? DONE_FLASH_MS : 0,
    )
  }

  function step(e) {
    if (finished || !e) return false
    const type = typeof e === 'string' ? e : e.type
    if (type === 'skip') return finish(true), true
    if (type === 'back') {
      // B 长按跳过：按下起表，松开取消。短按 B 照常交给游戏当「返回」。
      clearTimeout(holdTimer)
      holdTimer = null
      if (e.down !== false) holdTimer = setTimeout(() => finish(true), HOLD_SKIP_MS)
      return true
    }
    // 收服是故事的终点之一，赶上「做到了」闪一下的空档也不能丢：等闪完再补喂一次。
    if (advancing) {
      if (type === 'caught') setTimeout(() => step(e), DONE_FLASH_MS + 20)
      return false
    }
    const s = STEPS[index]
    if (type === 'next') {
      if (!s.canNext) return false
      advance('next')
      return true
    }
    if (!s.wait.includes(type)) {
      // 跳步：玩家提前开打、打赢或直接收服（比如等级碾压直接投球），故事跟着往前跳，不卡在旧步骤。
      const j = ['battle', 'won', 'caught'].includes(type) ? STEPS.findIndex((t, k) => k > index && t.wait.includes(type)) : -1
      if (j < 0) return false
      index = j
      render()
    }
    advance('action')
    return true
  }

  function onKey(e) {
    // 关背包、关对话框用的 Esc 不算跳过教程。
    if (e.key === 'Escape' && !e.repeat && !document.querySelector('dialog[open]')) {
      finish(true)
    }
  }
  addEventListener('keydown', onKey, true)
  nextBtn.addEventListener('click', () => step({ type: 'next' }))
  skipBtn.addEventListener('click', () => finish(true))

  render()
  return {
    step,
    skip: () => finish(true),
    done,
    get current() {
      return finished ? null : STEPS[index].id
    },
  }
}

// 供测试和宿主查表用。
export const TUTORIAL_STEPS = STEPS.map(s => ({ id: s.id, wait: s.wait.slice(), canNext: !!s.canNext }))
