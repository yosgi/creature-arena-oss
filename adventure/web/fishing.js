import { tr } from './i18n.js'
import { battleKey as keyName, fingers } from './pad.js'
// Fishing: the float and timed prompts are drawn locally; the server judges the input.
const KEYS = ['a','b','x','y']
const now = () => performance.now() / 1000
// Local clock of the float: the server's elapsed time t in the latest snapshot plus the time since
// it arrived. A busy server runs slower than wall time, so syncing only once would let this page
// run ahead and draw the bite too early, scaring the fish away. It may lag by about one network
// delay, which the server's grace period covers, but never runs ahead or backwards. The key
// includes the timetable, because line ids restart after a server restart or a loaded save.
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
  // Extrapolate at most 0.5 s between snapshots; without snapshots, wait.
  const e = Math.max(c.shown, c.t + Math.min(0.5, now() - c.at))
  c.shown = e
  return e
}
// Float state: 'nibble' (a light tap, fading 1 to 0), 'bite' (pulled under), 'fight' or 'wait'.
export function bobber(line) {
  if (line.phase === 'fight') return { mode: 'fight', k: 1 }
  const e = elapsed(line)
  if (e >= line.bite) return { mode: 'bite', k: Math.min(1, (e - line.bite) / 0.12) }
  for (const n of line.nib) if (e >= n && e < n + 0.35) return { mode: 'nibble', k: 1 - (e - n) / 0.35 }
  return { mode: 'wait', k: 0 }
}

const $ = id => document.getElementById(id)
let send, beep, names, line = null, helper = false, game = null, cues = new Set(), raf = 0, haulSeen = null
export function mount(transmit, sound, formNames) {
  send = transmit
  beep = sound
  names = formNames
}
export function active() {
  return !!game
}
// Reeling in the friend's fish.
export function helping() {
  return !!game && helper
}
// Right after the bite the key that pulled the rod up may still be going up and down: E, A, or X on a
// controller. Where it is not the answer it does not count then; a quick right answer does.
const HASTY = 0.5
let pull = 'a'
export function pulled(key) { pull = key }
export function hasty() { return !!game && now() - game.since < HASTY }
export function tap(key) {
  if (!game || game.pending || !KEYS.includes(key)) return
  if (key !== game.key && (key === 'a' || key === pull) && hasty()) return
  game.pending = true
  const correct = key === game.key
  $('reelGame').querySelector('.rg-feedback').textContent = correct ? tr('拉住了！') : tr('按错了')
  $('reelGame').dataset.feedback = correct ? 'hit' : 'miss'
  if (correct) beep?.('reel')
  send('fish', [line.id, game.turn, key])
  // A wrong key of the helper changes nothing on the server, so the same prompt can be tried again.
  if (!correct && helper) { const beat = game; setTimeout(() => { if (game === beat) { beat.pending = false; showCue($('reelGame')) } }, 500) }
}
// The player took another device: name its keys, in the middle of a beat too.
export function keysChanged() {
  if (!game || game.pending) return
  const before = game.shown
  showCue($('reelGame'))
  if (before !== game.shown) Object.assign(game, { before, changed: now() })
}
// The very press that changed the device was still made after the old words: its letter counts.
export function lateKey(letter) {
  return !!game && now() - game.changed < 0.05 && letter === game.before?.toLowerCase() ? game.key : ''
}
export function biting() {
  return !!(line && line.phase === 'wait' && elapsed(line) >= line.bite)
}

// Text on the rod button: waiting, nibble (do not hurry), bite (pull).
export function label(l) {
  const mode = bobber(l).mode
  return mode === 'bite' ? tr('咬钩了！提竿') : mode === 'nibble' ? tr('浮漂动了……别急') :
    (l.bait ? tr('香饵') : tr('普通竿')) + ' · ' + tr('等浮漂猛沉')
}

// What fingers see on the buttons instead of letters.
const SHAPES = '●▲■◆'
function buildUi() {
  let box = $('reelGame')
  if (box) return box
  box = document.createElement('section')
  box.id = 'reelGame'
  box.setAttribute('aria-label',tr('收线'))
  box.innerHTML = '<header><strong>' + tr('收线') +
    '</strong><span class="rg-progress"></span></header><p class="rg-prompt" aria-live="polite"></p><div class="rg-timer" aria-hidden="true"><i></i></div><div class="rg-keys">' +
    KEYS.map(key=>'<button type="button" data-fish-key="'+key+'"></button>').join('') +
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
  for (const b of box.querySelectorAll('[data-fish-key]'))
    b.textContent = fingers() ? SHAPES[KEYS.indexOf(b.dataset.fishKey)] : keyName(b.dataset.fishKey.toUpperCase())
  const key = game.shown = keyName(game.key.toUpperCase()), touch = fingers()
  box.classList.toggle('helping', helper)
  box.classList.toggle('mates', !!game.mate && !game.mine)
  box.querySelector('strong').textContent = game.mate ? tr('和{name}一起收线', { name: game.mate }) : tr('收线')
  box.querySelector('.rg-prompt').textContent = touch ? game.mate && !game.mine ? tr('轮到{name}了', { name: game.mate }) : tr('点亮起来的那个') : !game.mate ? tr('按 {key}', { key }) : game.mine ? tr('轮到你：按 {key}', { key }) : tr('轮到{name}：{key}', { name: game.mate, key })
  box.querySelector('.rg-feedback').textContent = game.mate && !game.mine ? tr('你也可以帮忙按') : game.retries ? tr('可容错一次') : tr('最后一次机会')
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
    // Cues and rumble follow the local clock: one light pulse for a nibble, a series for a bite.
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

// Called by the field interface on every snapshot with the own line (or null) and the catch. Catch
// numbers are per room, so after switching saves the next view is a new baseline: neither an old
// card nor a lost first one.
export function forget() {
  haulSeen = null
  line = game = null
  cues.clear()
  $('reelGame')?.classList.remove('show')
}
export function update(mine, haul, assist = false) {
  if (mine) sync(mine)
  const was = line
  line = mine
  helper = !!mine && assist
  if (mine?.phase === 'fight' && KEYS.includes(mine.game?.key)) {
    const cue=mine.game, id=lineKey(mine)
    const deadline=now()+cue.left
    if (!game || game.id!==id || cue.turn>game.turn) {
      const first=!game || game.id!==id
      game={...cue,id,deadline,pending:false,since:first?now():game.since}
      const box=buildUi()
      showCue(box)
      box.classList.add('show')
      beep?.(first?'signature':'fishNibble')
      navigator.vibrate?.(first?60:20)
    } else if (game.id===id && cue.turn===game.turn) {
      game.deadline=Math.min(game.deadline,deadline)
      // The friend came over or walked away during this beat.
      if ((game.mate||'')!==(cue.mate||'')) { Object.assign(game,{mate:cue.mate,mine:cue.mine}); if(!game.pending) showCue($('reelGame')) }
    }
  } else if (game) {
    game=null
    $('reelGame')?.classList.remove('show')
  }
  if (line && !raf) raf = requestAnimationFrame(frame)
  if (was && !line) for (const k of [...cues]) if (k.startsWith(lineKey(was) + ':')) cues.delete(k)
  showHaul(haul)
}

const LOOT_ICON = { coins: tr('金'), bait: tr('饵'), bread: tr('包'), balls: tr('球') }
const RARITY_LABELS = {normal:tr('普通'), rare:tr('稀有'), 'very-rare':tr('非常稀有')}
function showHaul(haul) {
  // A catch already there on connecting does not pop up.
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
  const things = kind === 'loot' || kind === 'found' // on the hook, or with one's own hands (sea_life.py)
  card.dataset.kind = things ? 'loot' : kind
  card.dataset.rarity = kind === 'mon' && RARITY_LABELS[rarity] ? rarity : ''
  card.querySelector('b').textContent = things ? LOOT_ICON[key] || '?' : kind === 'mon' ? '!' : '~'
  card.querySelector('strong').textContent = things ? kind === 'found' ? tr('找到了东西！') : tr('钓到了东西！') :
    kind === 'mon' ? tr('上钩了！{name}被拽上了岸', { name: names?.[key] || '' }) : tr('{name}扑通一声跳回水里', { name: names?.[key] || '' })
  card.querySelector('small').textContent = kind === 'mon' && RARITY_LABELS[rarity] ? RARITY_LABELS[rarity] + ' · ' + text : text
  card.classList.remove('show')
  void card.offsetWidth
  card.classList.add('show')
  beep?.(things ? 'coin' : 'fishSplash')
  if (kind === 'mon') navigator.vibrate?.([60, 30, 60])
  clearTimeout(card.timer)
  card.timer = setTimeout(() => card.classList.remove('show'), kind === 'mon' ? 3600 : 2600)
}
