import { keyName, refreshKeycaps } from './pad.js'
// 钓鱼：本地绘制浮漂和限时提示，结果由服务端根据当前提示与输入判定。
const KEYS = ['a','b','x','y']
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

const $ = id => document.getElementById(id)
let send, beep, names, line = null, game = null, cues = new Set(), raf = 0, haulSeen = null
export function mount(transmit, sound, formNames) {
  send = transmit
  beep = sound
  names = formNames
}
export function active() {
  return !!game
}
export function tap(key) {
  if (!game || game.pending || !KEYS.includes(key)) return
  game.pending = true
  const correct = key === game.key
  $('reelGame').querySelector('.rg-feedback').textContent = correct ? '拉住了！' : '按错键了'
  $('reelGame').dataset.feedback = correct ? 'hit' : 'miss'
  if (correct) beep?.('reel')
  send('fish', [line.id, game.turn, key])
}
export function biting() {
  return !!(line && line.phase === 'wait' && elapsed(line) >= line.bite)
}

// 钓竿按钮上的字：等待、轻点（别急）、猛沉（提竿）。
export function label(l) {
  const mode = bobber(l).mode
  return mode === 'bite' ? '咬钩了！提竿' : mode === 'nibble' ? '浮漂动了……别急' :
    (l.bait ? '香饵' : '普通竿') + ' · 等浮漂猛沉'
}

function buildUi() {
  let box = $('reelGame')
  if (box) return box
  box = document.createElement('section')
  box.id = 'reelGame'
  box.setAttribute('aria-label','收线')
  box.innerHTML = '<header><strong>收线</strong><span class="rg-progress"></span></header>'+
    '<p class="rg-prompt" aria-live="polite"></p><div class="rg-timer" aria-hidden="true"><i></i></div>'+
    '<div class="rg-keys">'+KEYS.map(key=>'<button type="button" data-fish-key="'+key+'" data-keycap="'+key.toUpperCase()+'"></button>').join('')+
    '</div><p class="rg-feedback" role="status"></p>'
  box.querySelectorAll('button').forEach(b=>{b.onclick=()=>tap(b.dataset.fishKey)})
  document.body.appendChild(box)
  return box
}

function showCue(box) {
  box.dataset.turn = game.turn
  box.dataset.key = game.key
  delete box.dataset.feedback
  box.querySelector('.rg-progress').textContent = (game.done + 1) + ' / ' + game.total
  refreshKeycaps(box)
  box.querySelector('.rg-prompt').textContent = '按 ' + keyName(game.key.toUpperCase())
  box.querySelector('.rg-feedback').textContent = game.retries ? '可容错一次' : '最后一次机会'
  for (const key of box.querySelectorAll('[data-fish-key]')) key.classList.toggle('gold',key.dataset.fishKey===game.key)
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
    const left = Math.max(0,game.deadline-now())
    $('reelGame').querySelector('.rg-timer i').style.transform = 'scaleX('+(left/game.window)+')'
  }
  raf = requestAnimationFrame(frame)
}

// field.js 每次收到快照调用：自己的钓线（或 null）和收获。
// 换了房间（别的存档）：收获序号是按房间记的，旧房间的序号不能拿来比（评审 C7）。
// 下一次视图重新当基准，不弹旧房间的卡，也不吞新房间的第一张。
export function forget() {
  haulSeen = null
  line = game = null
  cues.clear()
  $('reelGame')?.classList.remove('show')
}
export function update(mine, haul) {
  if (mine) sync(mine)
  const was = line
  line = mine
  if (mine?.phase === 'fight' && KEYS.includes(mine.game?.key)) {
    const cue=mine.game, id=lineKey(mine)
    const deadline=now()+cue.left
    if (!game || game.id!==id || cue.turn>game.turn) {
      const first=!game || game.id!==id
      game={...cue,id,deadline,pending:false}
      const box=buildUi()
      showCue(box)
      box.classList.add('show')
      beep?.(first?'signature':'fishNibble')
      navigator.vibrate?.(first?60:20)
    } else if (game.id===id && cue.turn===game.turn) {
      game.deadline=Math.min(game.deadline,deadline)
    }
  } else if (game) {
    game=null
    $('reelGame')?.classList.remove('show')
  }
  if (line && !raf) raf = requestAnimationFrame(frame)
  if (was && !line) for (const k of [...cues]) if (k.startsWith(lineKey(was) + ':')) cues.delete(k)
  showHaul(haul)
}

const LOOT_ICON = { coins: '金', bait: '饵', bread: '包', balls: '球' }
const RARITY_LABELS = {normal:'普通', rare:'稀有', 'very-rare':'非常稀有'}
function showHaul(haul) {
  // 刚连上时看到的旧收获不再弹。
  if (haulSeen === null) { haulSeen = haul ? haul[0] : 0; return }
  if (!haul || haul[0] === haulSeen) return
  haulSeen = haul[0]
  const [, , kind, key, , text, rarity] = haul
  let card = $('haulCard')
  if (!card) {
    card = document.createElement('div')
    card.id = 'haulCard'
    card.innerHTML = '<b></b><div><strong></strong><small></small></div>'
    card.onclick = () => card.classList.remove('show')
    document.body.appendChild(card)
  }
  card.dataset.kind = kind
  card.dataset.rarity = kind === 'mon' && RARITY_LABELS[rarity] ? rarity : ''
  card.querySelector('b').textContent = kind === 'loot' ? LOOT_ICON[key] || '?' : kind === 'mon' ? '!' : '~'
  card.querySelector('strong').textContent = kind === 'loot' ? '钓到了东西！' :
    kind === 'mon' ? '上钩了！' + (names?.[key] || '') + '被拽上了岸' : (names?.[key] || '') + '扑通一声跳回水里'
  card.querySelector('small').textContent = kind === 'mon' && RARITY_LABELS[rarity] ? RARITY_LABELS[rarity] + ' · ' + text : text
  card.classList.remove('show')
  void card.offsetWidth
  card.classList.add('show')
  beep?.(kind === 'loot' ? 'coin' : 'fishSplash')
  if (kind === 'mon') navigator.vibrate?.([60, 30, 60])
  clearTimeout(card.timer)
  card.timer = setTimeout(() => card.classList.remove('show'), kind === 'mon' ? 3600 : 2600)
}
