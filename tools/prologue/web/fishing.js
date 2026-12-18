// 钓鱼的客户端：浮漂的本地时钟（轻点 / 猛沉按服务端发来的时间表本地画），拉线小游戏，收获小卡片。
// 拉线模拟和 fishing.py 的 Reel 一模一样（整数运算 + xorshift32），服务端用同一份「按住 / 松开」重放判定结果。
const BAR = 1000, FULL = 1000, BATCH = 24, SEND_EVERY = 0.2

export class Reel {
  constructor(seed, p) {
    ;[this.speed, this.dart, this.rmin, this.rmax, this.size, this.gain, this.drain,
      this.lift, this.gravity, this.vmax, this.limit, this.progress] = p
    this.x = (seed >>> 0) || 1
    this.fish = BAR / 2
    this.target = this.fish
    this.wait = 0
    this.fast = false
    this.zone = 0
    this.vel = 0
    this.t = 0
    this.result = null
  }
  rand(n) {
    let x = this.x
    x = (x ^ (x << 13)) >>> 0
    x = (x ^ (x >>> 17)) >>> 0
    x = (x ^ (x << 5)) >>> 0
    this.x = x
    return x % n
  }
  step(hold) {
    if (this.result) return this.result
    if (this.wait <= 0) {
      this.target = this.rand(BAR + 1)
      this.wait = this.rmin + this.rand(this.rmax - this.rmin + 1)
      this.fast = this.rand(100) < this.dart
    }
    this.wait -= 1
    const s = this.speed * (this.fast ? 2 : 1)
    this.fish += Math.max(-s, Math.min(s, this.target - this.fish))
    this.vel = Math.max(-this.vmax, Math.min(this.vmax, this.vel + (hold ? this.lift : -this.gravity)))
    this.zone += this.vel
    if (this.zone < 0) { this.zone = 0; this.vel = 0 }
    else if (this.zone > BAR - this.size) { this.zone = BAR - this.size; this.vel = 0 }
    const inside = this.zone <= this.fish && this.fish <= this.zone + this.size
    this.progress = Math.max(0, Math.min(FULL, this.progress + (inside ? this.gain : -this.drain)))
    this.t += 1
    if (this.progress >= FULL) this.result = 'win'
    else if (this.progress <= 0) this.result = 'lose'
    else if (this.t >= this.limit) this.result = 'timeout'
    return this.result
  }
}

const now = () => performance.now() / 1000
// 浮漂的本地时钟：按最近一次快照里服务端的已过秒数 t，加上收到之后过去的时间往前推。
// 服务端时钟忙时会比墙钟慢，只在开头对一次表会让本地跑到服务端前面（猛沉画早了，提竿反而吓跑鱼）。
// 只落后不超前：误差约一次单程延迟，由服务端的宽限时间兜住。时钟只往前走，不回跳。
// 键里带上时间表：服务端重启、读档后钓线编号会重新数，不能拿旧编号的时钟。
const clocks = new Map()
const lineKey = line => line.id + '/' + line.bite + '/' + line.nib.join(',')
export function sync(line) {
  if (!line) return
  const key = lineKey(line), c = clocks.get(key)
  if (!c || line.t !== c.t) clocks.set(key, { t: line.t, at: now(), shown: c ? c.shown : 0 })
  if (clocks.size > 16) clocks.delete(clocks.keys().next().value)
}
export function elapsed(line) {
  const c = clocks.get(lineKey(line))
  if (!c) return line.t
  // 两次快照之间最多往前推 0.5 秒，快照断了就停下等。
  const e = Math.max(c.shown, c.t + Math.min(0.5, now() - c.at))
  c.shown = e
  return e
}
// 浮漂状态：'nibble'（轻点，0～1 衰减）、'bite'（猛沉）、'fight'（拉线）或 'wait'。
export function bobber(line) {
  if (line.phase === 'fight') return { mode: 'fight', k: 1 }
  const e = elapsed(line)
  if (e >= line.bite) return { mode: 'bite', k: Math.min(1, (e - line.bite) / 0.12) }
  for (const n of line.nib) if (e >= n && e < n + 0.35) return { mode: 'nibble', k: 1 - (e - n) / 0.35 }
  return { mode: 'wait', k: 0 }
}

let send, beep, toast, names, $ = id => document.getElementById(id)
let line = null, game = null, holding = false, lastSend = 0, cues = new Set(), raf = 0, haulSeen = null
export function mount(transmit, sound, message, formNames) {
  send = transmit
  beep = sound
  toast = message
  names = formNames
}
export function active() {
  return !!(game && line && line.phase === 'fight')
}
export function hold(on) {
  if (!active()) { holding = false; return }
  if (on && !holding) beep?.('reel')
  holding = !!on
  $('reelGame')?.classList.toggle('holding', holding)
}
// 本地是否已经看到真咬钩（按钮变金色、提示提竿）。
export function biting() {
  return !!(line && line.phase === 'wait' && elapsed(line) >= line.bite)
}

// 钓竿按钮上的字：等待、轻点（别急）、猛沉（提竿）、拉线（按住）。
export function label(l) {
  const mode = bobber(l).mode
  return mode === 'fight' ? '按住收线' : mode === 'bite' ? '咬钩了！提竿' : mode === 'nibble' ? '浮漂动了……别急' :
    (l.bait ? '香饵' : '普通竿') + ' · 等浮漂猛沉'
}

function buildUi() {
  let box = $('reelGame')
  if (box) return box
  box = document.createElement('div')
  box.id = 'reelGame'
  box.innerHTML = '<div class="rg-track"><div class="rg-zone"></div><div class="rg-fish"><svg viewBox="0 0 24 14" width="26" height="15">' +
    '<path d="M2 7 L7 2 L7 5 C10 1 18 1 22 7 C18 13 10 13 7 9 L7 12 Z" fill="#ffd36b" stroke="#3a2420" stroke-width="1.2"/>' +
    '<circle cx="17.5" cy="6" r="1.2" fill="#3a2420"/></svg></div></div>' +
    '<div class="rg-meter"><i></i></div><p class="rg-hint"></p>'
  document.body.appendChild(box)
  return box
}

function render() {
  const box = buildUi()
  const sim = game.sim
  const track = box.querySelector('.rg-track')
  const h = track.clientHeight || 260
  box.querySelector('.rg-zone').style.cssText = 'height:' + (sim.size / BAR * 100) + '%;bottom:' + (sim.zone / BAR * 100) + '%'
  const fish = box.querySelector('.rg-fish')
  fish.style.bottom = 'calc(' + (sim.fish / BAR * 100) + '% - 8px)'
  const inside = sim.zone <= sim.fish && sim.fish <= sim.zone + sim.size
  box.classList.toggle('inside', inside)
  box.querySelector('.rg-meter i').style.height = (sim.progress / FULL * 100) + '%'
  box.querySelector('.rg-meter').classList.toggle('low', sim.progress < 250)
  // 测试和自动化读这几个数（wild_smoke 的拉线机器人）。
  box.dataset.fish = sim.fish
  box.dataset.zone = sim.zone
  box.dataset.size = sim.size
  box.dataset.vel = sim.vel
  box.dataset.progress = sim.progress
  box.dataset.result = sim.result || ''
  const left = Math.max(0, Math.ceil((sim.limit - sim.t) * game.dt))
  box.querySelector('.rg-hint').textContent = sim.result === 'win' ? '收线中……' : sim.result ? '它要跑了……' :
    (inside ? '稳住！' : (matchMedia('(pointer: fine)').matches ? '按住空格' : '按住') + '让框上升，松开下落') + '　' + left + ' 秒'
  void h
}

function flush() {
  if (!game) return
  // 每 0.2 秒最多一包（房间对每个连接有每秒 45 包的上限，服务端还有自己的令牌桶）。
  const t = now()
  if (t - lastSend < SEND_EVERY) return
  const from = Math.min(game.ack, game.hist.length)
  const count = Math.min(BATCH, game.hist.length - from)
  if (count <= 0) return
  lastSend = t
  let bits = 0
  for (let k = 0; k < count; k++) if (game.hist[from + k]) bits |= 1 << k
  send('fish', [line.id, from, count, bits])
}

function frame() {
  raf = 0
  if (!line) return
  const reelButton = $('reel')
  if (reelButton) {
    const mode = bobber(line).mode
    if (reelButton.dataset.bob !== mode) {
      reelButton.dataset.bob = mode
      reelButton.textContent = label(line)
      reelButton.classList.toggle('gold', mode === 'bite' || mode === 'fight')
    }
  }
  if (line.phase === 'wait') {
    // 浮漂的提示音和震动按本地时钟放：轻点轻震一下，猛沉连震。
    const e = elapsed(line)
    line.nib.forEach((n, i) => {
      const key = lineKey(line) + ':n' + i
      if (e >= n && e < n + 0.5 && !cues.has(key)) { cues.add(key); beep?.('fishNibble'); navigator.vibrate?.(25) }
    })
    const key = lineKey(line) + ':bite'
    if (e >= line.bite && e < line.bite + line.win + 0.3 && !cues.has(key)) {
      cues.add(key)
      beep?.('fishBite')
      navigator.vibrate?.([90, 40, 140])
    }
  } else if (game) {
    const target = Math.floor((now() - game.startLocal) / game.dt)
    while (game.sim.t < target && !game.sim.result) {
      game.hist.push(holding ? 1 : 0)
      game.sim.step(holding)
    }
    render()
    flush()
  }
  raf = requestAnimationFrame(frame)
}

// field.js 每次收到快照调用：自己的钓线（或 null）和收获。
// 换了房间（别的存档）：收获序号是按房间记的，旧房间的序号不能拿来比（评审 C7）。
// 下一次视图重新当基准，不弹旧房间的卡，也不吞新房间的第一张。
export function forget() {
  haulSeen = null
}
export function update(mine, haul) {
  if (mine) sync(mine)
  const was = line
  line = mine
  if (mine && mine.phase === 'fight' && mine.game) {
    if (!game || game.id !== lineKey(mine)) {
      game = { id: lineKey(mine), sim: new Reel(mine.game.seed, mine.game.p), hist: [], ack: 0, dt: mine.game.dt,
        startLocal: now() - mine.game.at }
      // 服务端已经算过的几拍（开局到这次视图之间）：照它记下的按 / 松先补齐，画面和判定保持一致。
      // 注意：拉线中途断线、刷新会让服务端直接断线（wild.py stop），不会从这里接着打。
      for (const c of mine.game.holds || '') { const h = c === '1' ? 1 : 0; game.hist.push(h); game.sim.step(h) }
      holding = false
      beep?.('signature')
      navigator.vibrate?.(60)
      buildUi().classList.add('show')
    }
    game.ack = mine.game.ack
  } else if (game) {
    game = null
    holding = false
    $('reelGame')?.classList.remove('show', 'holding')
  }
  if (line && !raf) raf = requestAnimationFrame(frame)
  if (was && !line) for (const k of [...cues]) if (k.startsWith(lineKey(was) + ':')) cues.delete(k)
  showHaul(haul)
}

const LOOT_ICON = { coins: '金', bait: '饵', bread: '包', balls: '球' }
function showHaul(haul) {
  // 刚连上时看到的旧收获不再弹。
  if (haulSeen === null) { haulSeen = haul ? haul[0] : 0; return }
  if (!haul || haul[0] === haulSeen) return
  haulSeen = haul[0]
  const [, , kind, key, , text] = haul
  let card = $('haulCard')
  if (!card) {
    card = document.createElement('div')
    card.id = 'haulCard'
    card.innerHTML = '<b></b><div><strong></strong><small></small></div>'
    card.onclick = () => card.classList.remove('show')
    document.body.appendChild(card)
  }
  card.dataset.kind = kind
  card.querySelector('b').textContent = kind === 'loot' ? LOOT_ICON[key] || '?' : kind === 'mon' ? '!' : '~'
  card.querySelector('strong').textContent = kind === 'loot' ? '钓到了东西！' :
    kind === 'mon' ? '上钩了！' + (names?.[key] || '') + '被拽上了岸' : (names?.[key] || '') + '扑通一声跳回水里'
  card.querySelector('small').textContent = text
  card.classList.remove('show')
  void card.offsetWidth
  card.classList.add('show')
  beep?.(kind === 'loot' ? 'coin' : 'fishSplash')
  if (kind === 'mon') navigator.vibrate?.([60, 30, 60])
  clearTimeout(card.timer)
  card.timer = setTimeout(() => card.classList.remove('show'), kind === 'mon' ? 3600 : 2600)
}
