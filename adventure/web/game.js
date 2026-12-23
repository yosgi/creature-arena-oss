import { CODE, couchReadyLine, pageUrl, saveLabel, saveMode, savesFor } from './modes.js'
import { advancePopupPage, exitCopy, revealPopupElement, turnPopup } from './popup.js'
import * as field from './field.js'
import * as art from './art.js'
import * as world from './world.js'
import { overhead } from './actions.js'
import * as north from './north.js'
import * as pad from './pad.js'
import { SharedHand, battleShape } from './shared-hand.js'
import * as ceremony from './ceremony.js'
import { createIntro, introLine, nextExpected } from './battle_intro.js'
import { createWarmup } from './warmup.js'
import { createAudio, chapterMusic, musicPlayer } from './audio.js'
import { storyScene, fightSting, townSound, villageSound } from './story_music.js'
// Build id handshake: a page with old code reloads itself when the server is newer (build.js,
// build_id.py).
import * as build from './build.js'
import { albumMark } from './mounts.js'
// TV mode: ?tv=1 forces it on, ?tv=0 off; then the remembered setting; otherwise on with a
// controller, a window >= 1600 px and a coarse or no pointer. Couch iframes follow the parent page,
// since each is only half as wide. A computer connected to a TV often reports a fine pointer; use
// ?tv=1 or the setting there.
;(function tvMode() {
  const q = new URLSearchParams(location.search), root = document.documentElement
  const parentTv = () => { try { return window.parent !== window && parent.document.documentElement.classList.contains('tv') } catch { return false } }
  const padOn = () => [...pad.gamepads()].some(g => g && g.connected)
  const pref = () => { try { return localStorage.getItem('prologue.tv') } catch { return null } }
  const want = () => q.get('tv') === '1' || parentTv() ||
    (q.get('tv') !== '0' && window.parent === window && (pref() === 'on' || (pref() !== 'off' && innerWidth >= 1600 &&
     matchMedia('(pointer: coarse), (pointer: none)').matches && padOn())))
  const apply = () => root.classList.toggle('tv', want())
  apply()
  window.prologueTv = apply
  for (const e of ['gamepadconnected', 'gamepaddisconnected', 'resize', 'storage']) addEventListener(e, apply)
  if (window.parent !== window) setInterval(apply, 2000)
})()
// Couch play: couch.html embeds this page twice in same-origin iframes, ?couch=1 and ?couch=2 for
// each seat.
const couchSeat = Number(new URL(location.href).searchParams.get('couch')) || 0
const couchHost = () => (couchSeat && window.parent !== window ? window.parent.couchHost : null)
if (couchSeat) document.documentElement.dataset.couch = couchSeat
// Couch host picture (default in couch.html, off with ?core=0): the host draws both players' fields
// on one canvas, and this page keeps connection, interface and sound. While the host exists
// (couchHost().core), tap markers, travel fades and throws are passed on for it to draw, and it
// returns the camera every frame (couchApi.view).
const coreHost = () => couchHost()?.core || null
let hostedAt = 0, hosted = false, stateAt = 0
// Whether this page shows the field in this frame (in the field, not in a battle or the battle not
// covering it yet); the host draws only such seats.
const fieldWorld = () => !!(state && ws && state.scene.kind === 'field' &&
  (!state.fight || (!engine.controlOnly && !engine.frame?.classList.contains('active'))))
// excluded: the host knows that this page wants the field but does not draw it (the two are in
// different rooms). worldSince: when it started to want it. In the first frame the host may not
// have given a camera yet (iframe rAF runs before the main page's), so wait up to 250 ms instead of
// drawing one frame and building terrain here.
let excluded = false, worldSince = 0, wasWorld = false
if (couchSeat) world.forward((kind, ...args) => {
  const host = coreHost()
  if (host && state) host[kind](me, world.region, ...args)
})
const storePrefix = couchSeat === 2 ? 'couch2.' : ''
// Retire old mode links without dropping a room invitation or other query flags.
const entryUrl = new URL(location.href)
if (entryUrl.searchParams.has('chapter') || entryUrl.searchParams.has('world')) {
  entryUrl.searchParams.delete('chapter')
  entryUrl.searchParams.delete('world')
  history.replaceState(history.state, '', entryUrl)
}
const $ = (id) => document.getElementById(id),
  ui = $('ui'),
  pause = $('pause')
let partners,
  roomRoute,
  route,
  roomUrl = '',
  lanOrigin = '',
  // Build id of this page's code (build in info.json). stale: after noticing that the code is old,
  // no game data is handled any more.
  clientBuild = '',
  stale = false
// mode: chosen on the title page (only solo changes the lobby); refused: why the room rejected 2P
// last time.
let mode = '', refused = ''
let ws,
  code = '',
  me = 0,
  state = null,
  signature = '',
  look = 0,
  nick = '',
  nickEdited = false,
  nickRoom = '',
  choice = []
// Number of outdoor regions: lower runtime indices are outdoors, the others rooms (regions.py).
let outdoorCount = 12
// Music of each outdoor region ({family, variant}), from the looks sent by the server.
let zoneLooks = [], zoneMusic = []
let regionIds = []
let enabled = false,
  ctx,
  timer,
  pressed = {},
  stick = null,
  touchDash = false,
  stepAt = 0,
  walking = false
const safeGet = (k) => {
  try {
    return localStorage.getItem(storePrefix + k)
  } catch {
    return ''
  }
}
// Without the seat prefix: the title page checks whether 2P's seat has a key.
const rawGet = (k) => {
  try {
    return localStorage.getItem(k)
  } catch {
    return ''
  }
}
function remember(k, v) {
  try {
    localStorage.setItem(storePrefix + k, v)
  } catch {}
}
// Only the names of past companions survive a new game. Never restore stats
// from the old profile cache, even when the same starter is chosen again.
const discoveries = new Set()
function loadDiscoveries() {
  try {
    const saved = JSON.parse(safeGet('prologue.companions') || '[]')
    if (Array.isArray(saved))
      for (const id of saved) if (partners.some(p => p.id === id)) discoveries.add(id)
    const old = JSON.parse(safeGet('prologue.book') || '{}')
    for (const i of Object.keys(old || {})) {
      if (partners[i]?.id) discoveries.add(partners[i].id)
    }
    remember('prologue.companions', JSON.stringify([...discoveries]))
    localStorage.removeItem(storePrefix + 'prologue.book')
  } catch {}
}

function syncBook(next) {
  for (const id of next.players[me].owned) {
    if (next.journal?.[id] && !discoveries.has(partners[id].id)) {
      discoveries.add(partners[id].id)
      remember('prologue.companions', JSON.stringify([...discoveries]))
    }
  }

}

function memories() {
  try {
    return JSON.parse(safeGet('journey.album') || '[]').filter(m =>
      m?.players?.length === 2 && m.players.every(p => typeof p.name === 'string' &&
        Number.isInteger(p.look) && p.look >= 0 && p.look < 8 && partners[p.owned?.[0]]))
  } catch { return [] }
}

function album() {
  const pages = memories()
  if (!pages.length) return
  const book = openPanel('<h3>冒险纪念册</h3><canvas class="album-image" width="320" height="174"></canvas>' +
    '<strong></strong><div class="entries"></div><div class="row">' +
    btn('older','上一段旅程') + btn('newer','下一段旅程') + '</div>')
  let i = 0
  const show = () => {
    const m = pages[i]
    art.photo(book.querySelector('canvas'),m.players,m.votes,false)
    book.querySelector('strong').textContent = m.players.map(p => p.name).join(' 和 ') + ' · 潮汐镇'
    const entries = ['第一场对战　' + (m.win < 0 ? '平手' : m.players[m.win].name + '胜出'),
      '一起完成了 ' + Object.keys(m.results || m.victories || {}).length + ' 场对战']
    m.tickets.forEach((note,seat) => entries.push(m.players[seat].name + '　「' + note + '」'))
    if (m.decisions.length) {
      entries.push(m.keeper == null ? '栗子搬进了阿枫的小院。' : '栗子跟着' + m.players[m.keeper].name + '出发了。')
    }
    book.querySelector('.entries').textContent = entries.join('\n')
    $('older').disabled = i === pages.length - 1
    $('newer').disabled = !i
    book.querySelector('.row').hidden = pages.length < 2
  }
  on('older', () => { i++; show() })
  on('newer', () => { i--; show() })
  show()
}

function levelProgress({ level, xp, floor, next }) {
  if (next == null) return { value: 1, max: 1, label: '满级' }
  return { value: xp - floor, max: next - floor, label: '距 Lv.' + (level + 1) + ' 还差 ' + (next - xp) + ' EXP' }
}

function journal(lead) {
  pressed = {}
  stick = null
  const ids = partners.map((_, i) => i).filter(i => discoveries.has(partners[i].id))
  if (ids.includes(lead)) ids.unshift(...ids.splice(ids.indexOf(lead), 1))
  const dialog = openPanel(
    '<div class="book-title"><h2>伙伴册</h2><b>' + ids.length + ' / ' + partners.length +
    '</b></div><div class="book-list"></div>',
  )
  if (memories().length) {
    dialog.querySelector('.book-list').insertAdjacentHTML('beforebegin',btn('album','冒险纪念册','lite'))
    on('album', () => { dialog.close(); retirePanel(dialog); album() })
  }
  dialog.classList.add('journal')
  const list = dialog.querySelector('.book-list')
  if (!ids.length) list.textContent = '还没有同行过的伙伴'
  for (const i of ids) {
    const growth = state?.journal?.[i], mon = partners[i]
    const entry = document.createElement('article')
    entry.style.setProperty('--tone', types[mon.type][1])
    entry.innerHTML = '<canvas width="48" height="48"></canvas><div><strong></strong></div>'
    art.portrait(entry.firstChild, i, true)
    list.append(entry)
    if (!growth) {
      entry.querySelector('strong').textContent = mon.name
      const type = document.createElement('small')
      type.textContent = types[mon.type][0]
      entry.lastChild.append(type)
      continue
    }
    entry.lastChild.insertAdjacentHTML('beforeend', '<small></small><progress></progress><div class="stages"></div>')
    entry.querySelector('strong').textContent = mon.name + '　Lv.' + growth.level
    const { value, max, label } = levelProgress(growth)
    const bar = entry.querySelector('progress')
    bar.max = max
    bar.value = value
    bar.setAttribute('aria-label', mon.name + '经验')
    entry.querySelector('small').textContent = label
    mon.stages.slice(1).forEach((name, j) => {
      const stage = document.createElement('span')
      const lock = growth.gates?.[j]
      stage.textContent = lock ? 'Lv.' + lock + ' ？' : name
      stage.classList.toggle('locked', !!lock)
      if (!lock) stage.insertAdjacentHTML('afterbegin', albumMark(world.index, name))
      entry.querySelector('.stages').append(stage)
    })
  }
}

function wire(packet) {
  return JSON.stringify(packet).replace(/[^\x00-\x7F]/g,
    ch => '\\u' + ch.charCodeAt(0).toString(16).padStart(4, '0'))
}

// Effects and field music are synthesised by audio.js. In couch play 2P plays only effects and
// leaves music to 1P.
const audio = createAudio({ role: couchSeat === 2 ? 'secondary' : 'primary', stereo: !!couchSeat, prefix: storePrefix + 'summer.audio.' })
if (new URL(location.href).searchParams.has('debug')) window.__audio = audio
const playMusic = musicPlayer(audio)
// Couch host mode (default in couch.html): the host page plays all sound (couchHost().sound) and
// this page creates no AudioContext. Effects, music, switches and unlocking are passed on with the
// seat, and audio here only keeps the volume settings. Absent with ?core=0, where this page plays
// by itself.
const hostSound = () => couchHost()?.sound || null
const soundRunning = () => (hostSound() ? hostSound().state() : audio.stats().state) === 'running'
function unlockSound() {
  const h = hostSound()
  return (h ? h.unlock() : audio.unlock()).then(() => engine.mixAudio())
}
// beep('caught') plays a named effect; beep(frequency, duration, delay) becomes a ui blip of that
// pitch.
function beep(hz = 580, sec = 0.1, delay = 0, opts) {
  if (!enabled) return
  const o = typeof hz === 'string' ? { delay, ...(opts || {}) } : { delay, pitch: Math.round(12 * Math.log2(hz / 580)) }
  const cue = typeof hz === 'string' ? hz : 'ui', h = hostSound()
  return h ? h.play(couchSeat, cue, o, audio.getVolumes()) : audio.play(cue, o)
}
// Field, rooms, fishing, wild battles and their results use synthesised music; the prologue and
// gyms use mp3 files.
function fieldScene() {
  const k = state?.scene.kind
  if (!state || !['field', 'wildResult'].includes(k)) return null
  if (k === 'wildResult') return { mode: 'result' }
  const s = state.scene, region = state.players[me]?.region ?? 9
  const night = Math.abs((s.minutes ?? 720) / 60 - 12) > 5
  const sky = s.trip?.sky || '晴'
  // In snow regions it snows silently; caves and rooms hear muffled rain and thunder from outside.
  const land = zoneLooks[region] || {}, snow = land.particles === 'snow'
  const rain = sky === '雷雨' ? snow ? false : 'storm' : !snow && !['晴', '薄雾'].includes(sky)
  const near = !!s.trip?.spots?.some(p => p.id === 'raikou')
  if (s.lines?.[me]) return { mode: 'fishing', region, night, rain }
  // Chapter 5: sparse music around the lab after the incident, storm drums in the canyon
  // (audio.chapterMusic).
  const special = chapterMusic(zoneMusic[region], regionIds[region], s.trip?.chapter5, sky)
  const town = townSound(regionIds[region], state.players[me]?.pos)
  if (town?.music) return { mode: 'field', region, night: false, rain, muffled: true, ...town }
  if (region >= outdoorCount) return special ? { mode: 'field', region, night, rain, muffled: true, music: special } : { mode: 'indoor', region, rain }
  // The old village in Red Rock Valley has its own tune and beds, without rain or day and night.
  const village = villageSound(s.trip?.valley)
  if (village) return { mode: 'field', region, night: village.music ? false : night, rain: village.music ? false : rain, near, music: village.music || special, beds: village.music || !rain && !night ? village.beds : undefined }
  return { mode: 'field', region, night, rain, near, muffled: !!land.roof, music: special, fog: sky === '薄雾', voice: town?.voice }
}
let otherBattleMusic = ''
function battleMusic() {
  return state?.fight || state?.scene.kind === 'wildFight'
    ? (state.scene.trial ? 'battle_hard' : 'battle') : ''
}
function music() {
  // In host mode 2P leaves the music alone, because the host plays 1P's.
  if (couchSeat === 2) {
    if (!hostSound()) playMusic({})
    return
  }
  const h = hostSound(), apply = m => (h ? h.music(m, audio.getVolumes()) : playMusic(m))
  const tracks = [battleMusic(), otherBattleMusic]
  const sharedBattle = couchSeat ? (tracks.includes('battle_hard') ? 'battle_hard' : tracks.find(Boolean)) : ''
  const current = sharedBattle || 'menu'
  if (!enabled) return apply({})
  // The battle engine plays battle music, so the web music stops on entering one. The packet that
  // enters a boss, gym or legend battle plays its opening sting once.
  const sting = battleMusic() && fightSting(state)
  if (sting) beep(sting.cue, 0, 0, sting)
  if (!couchSeat && battleMusic()) return apply({ reset: true })
  // While 2P fights and 1P is in the field the battle music plays, but the story state is still
  // recorded, so that 1P's own battle does not miss its sting.
  const story = storyScene(fieldScene(), state, me, regionIds), scene = sharedBattle ? null : story
  if (scene) return apply({ scene, rest: !!state.resting })
  const volumes = audio.getVolumes()
  apply({ track: current, cut: !!sharedBattle, volume: sharedBattle ? volumes.master * volumes.music * .5 :
    (state?.resting ? .045 : .24) * volumes.master })
}
$('sound').onclick = () => {
  setMusic(!enabled)
  beep()
}
function setMusic(on, shared = false) {
  if (couchSeat === 2 && !shared) {
    couchHost()?.setSound(on)
    return
  }
  if (enabled === on && shared) return
  enabled = on
  if (couchSeat !== 2) remember('prologue.music', on ? '1' : '0')
  audio.setEnabled(enabled)
  hostSound()?.enable(enabled)
  if (enabled) unlockSound()
  engine.mixAudio()
  engine.push({ mute: !enabled })
  $('sound').textContent = enabled ? '音乐 开' : '音乐 关'
  music()
  refreshPrefs()
}
// ---- Remembered settings ----
// Music, volumes and TV mode are in localStorage, separate per seat in couch play (storePrefix). TV
// mode concerns the whole screen: prologue.tv alone, couch.prologue.tv shared by both seats.
const tvKey = couchSeat ? 'couch.prologue.tv' : 'prologue.tv'
const TV_LABEL = { auto: '自动', on: '开', off: '关' }
function tvPref() {
  try { return TV_LABEL[localStorage.getItem(tvKey)] ? localStorage.getItem(tvKey) : 'auto' } catch { return 'auto' }
}
function setTv(mode) {
  try { localStorage.setItem(tvKey, mode) } catch {}
  window.prologueTv?.()
  try { if (couchSeat) parent.prologueTv?.() } catch {}
}
// There is no running. A save that still has it switched on is reset once on entering the field;
// the server keeps the run field for older clients.
let runSynced = false
function toggleRun() {}
function syncRun() {
  if (runSynced || state?.scene.kind !== 'field') return
  runSynced = true
  if (state.players[me]?.run) send('run', false)
}
function runIndicator() {}
let prefsBox = null
function refreshPrefs() {
  if (prefsBox?.isConnected) fillPrefs(prefsBox)
}
function fillPrefs(box) {
  prefsBox = box
  const vol = Math.round(audio.getVolumes().master * 100)
  if (!box.hasChildNodes()) box.innerHTML = '<h3>设置</h3><section class="prefGroup"><h4>声音</h4>' +
    (couchSeat === 2 ? '' : '<div class="prefRow"><span>音乐</span><button id="prefMusic" aria-pressed="' + enabled + '">' + (enabled ? '开' : '关') + '</button></div>') +
    '<div class="prefRow"><span>音量 <b id="prefVolume">' + vol + '%</b></span><button id="volDown" aria-label="音量减小">－</button><button id="volUp" aria-label="音量增大">＋</button></div>' +
    '</section><section class="prefGroup"><h4>显示</h4><div class="prefRow"><span>电视模式</span><button id="prefTv">' + TV_LABEL[tvPref()] + '</button></div>' +
    '</section><section class="prefGroup"><h4>冒险</h4><div class="prefRow pref-exit"><span>返回标题画面</span><button id="prefLeave">返回标题</button></div>' +
    '<section id="prefLeaveAsk" hidden><p>' + (couchSeat ? '结束本地双人冒险并返回标题？' : '结束冒险并返回标题？') +
    '</p><div class="prefRow"><button id="prefLeaveCancel">取消</button><button id="prefLeaveConfirm">确认离开</button></div></section></section>'
  if ($('prefMusic')) {
    $('prefMusic').textContent = enabled ? '开' : '关'
    $('prefMusic').setAttribute('aria-pressed', enabled)
  }
  $('prefVolume').textContent = vol + '%'
  $('prefTv').textContent = TV_LABEL[tvPref()]
  if ($('prefMusic')) $('prefMusic').onclick = () => setMusic(!enabled)
  const step = (d) => {
    audio.setVolumes({ master: Math.round(Math.min(1, Math.max(0, audio.getVolumes().master + d)) * 10) / 10 })
    engine.mixAudio()
    music()
    refreshPrefs()
    beep()
  }
  $('volDown').onclick = () => step(-0.1)
  $('volUp').onclick = () => step(0.1)
  $('volDown').disabled = vol <= 0
  $('volUp').disabled = vol >= 100
  $('prefTv').onclick = () => {
    const order = ['auto', 'on', 'off']
    setTv(order[(order.indexOf(tvPref()) + 1) % 3])
    refreshPrefs()
  }
  $('prefLeave').onclick = () => {
    $('prefLeaveAsk').hidden = false
    $('prefLeave').disabled = true
    pad.mark($('prefLeaveCancel'))
  }
  $('prefLeaveCancel').onclick = () => {
    $('prefLeaveAsk').hidden = true
    $('prefLeave').disabled = false
    pad.mark($('prefLeave'))
  }
  $('prefLeaveConfirm').onclick = () => {
    if (couchSeat && couchHost()) couchHost().leave()
    else reset()
  }
}
addEventListener('prologue:prefs', (e) => fillPrefs(e.detail))
let saveTimer = 0
function flashSave() {
  beep('save')
  const el = $('saveFlash')
  if (!el) return
  el.hidden = false
  // To the left of the button row at the upper right, clear of the action buttons below.
  const nav = $('nav').getBoundingClientRect()
  if (nav.width) {
    el.style.right = Math.round(innerWidth - nav.left + 6) + 'px'
    el.style.top = Math.round(nav.top + nav.height / 2 - el.offsetHeight / 2) + 'px'
  }
  el.classList.remove('show')
  void el.offsetWidth
  el.classList.add('show')
  clearTimeout(saveTimer)
  saveTimer = setTimeout(() => { el.hidden = true; el.classList.remove('show') }, 1100)
}
function toast(str) {
  hideToast()
  const el = $('toast')
  el.textContent = str
  el.hidden = false
  // An open dialog covers normal layers, so the toast moves to the top layer (popover) while it
  // shows.
  if (el.showPopover && document.querySelector('dialog[open]')) {
    el.popover = 'manual'
    el.showPopover()
  }
  timer = setTimeout(hideToast, 2400)
}
function hideToast() {
  clearTimeout(timer)
  $('toast').hidden = true
  $('toast').removeAttribute('popover')
}
function btn(id, text, cls = '') {
  return '<button id="' + id + '" class="' + cls + '">' + text + '</button>'
}
function on(id, fn) {
  if ($(id))
    $(id).onclick = () => {
      beep('confirm')
      fn()
    }
}
function panel(html, cls = '') {
  ui.innerHTML = '<section class="center card stack ' + cls + '">' + html + '</section>'
}
function send(action, value) {
  if (!state || ws?.readyState !== WebSocket.OPEN) return
  warm.touch()
  const command = { action, value, rev: state.rev }
  if (route) route.send(command)
  else ws.send(wire(command))
}
function ok(val) {
  send('ok', val)
}
function share() {
  const link = (lanOrigin || location.origin) + location.pathname + location.search + '#' + code
  if (navigator.clipboard)
    navigator.clipboard
      .writeText(link)
      .then(() => toast('已复制邀请链接'))
      .catch(() => prompt('复制邀请链接', link))
  else prompt('复制邀请链接', link)
}

// A public page must never learn the host's private address automatically.
// Guests can navigate to a private address supplied by the person hosting.
function localDestination(raw) {
  const m = raw
    .trim()
    .match(/^(?:http:\/\/)?(\d{1,3}(?:\.\d{1,3}){3})(?::(\d{1,5}))?\/?(?:#([A-Z2-9]{8}))?$/i)
  if (!m) return
  const parts = m[1].split('.').map(Number)
  const [a, b] = parts
  const port = Number(m[2] || 8870)
  if (port < 1024 || port > 65535 || parts.some((part) => part > 255)) return
  if (!(a === 10 || (a === 192 && b === 168) || (a === 172 && b >= 16 && b <= 31))) return
  return 'http://' + parts.join('.') + ':' + port + '/' + (m[3] ? '#' + m[3].toUpperCase() : '')
}
function retirePanel(dialog) {
  if (dialog.dataset.retiring) return
  dialog.dataset.retiring = '1'
  // Release IDs immediately so a new panel can open before the exit completes.
  for (const child of dialog.querySelectorAll('[id]')) child.removeAttribute('id')
  const delay = matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 200
  setTimeout(() => { if (!dialog.open) dialog.remove() }, delay)
}
function openPanel(contents) {
  const dialog = document.createElement('dialog')
  dialog.className = 'card lan-menu'
  dialog.innerHTML = '<div class="stack">' + contents + btn('lanClose', '返回', 'lite') + '</div>'
  ui.appendChild(dialog)
  dialog.onclose = () => retirePanel(dialog)
  on('lanClose', () => dialog.close())
  dialog.showModal()
  return dialog
}
function resumed() {
  if (couchSeat !== 1 || parent === window) return
  const url = new URL(parent.location.href)
  if (!url.searchParams.has('resume')) return
  url.searchParams.delete('resume')
  parent.history.replaceState(null, '', url)
}
// Replaces the couch page with the solo page, which continues with the room code in the URL.
function leaveCouch() {
  const id = code
  remember('wild.mode.' + id, 'solo')
  const old = ws
  ws = null
  old?.close()
  if (couchSeat === 1) parent.location.replace(pageUrl('./', parent.location.search) + '#' + id)
}
function networkMenu() {
  if (lanOrigin) {
    openPanel(
      '<h2>局域网直连</h2><span class="lan-host">' +
        new URL(lanOrigin).host +
        '</span><small>同一 Wi-Fi 下可扫码或凭邀请码加入。请保持主机运行。</small>',
    )
    return
  }
  const automatic = roomRoute
    ? '<h2>局域网优先</h2><small>连上主机所在的 Wi-Fi，允许浏览器访问本地网络。无法直连时自动切回在线连接。</small>' +
      '<details><summary>备用入口 · 独立局域网房间</summary><div class="stack"><small>独立房间的邀请码与本页不通用。</small>'
    : '<h2>局域网联机</h2><small>请连接主机所在的 Wi-Fi。</small>'
  const dialog = openPanel(
    automatic +
      btn('lanHost', '在这台电脑上打开', 'gold') +
      '<form class="stack"><label>加入好友的局域网<input id="lanAddress" placeholder="主机地址或邀请链接" autocomplete="off" autocapitalize="off" spellcheck="false" maxlength="80"></label>' +
      '<button type="submit" id="lanJoin">连接主机</button><div class="hint" role="status" id="lanHelp"></div></form>' +
      (roomRoute ? '</div></details>' : ''),
  )
  on('lanHost', () => location.assign('http://127.0.0.1:8870/'))
  dialog.querySelector('form').onsubmit = (event) => {
    event.preventDefault()
    const address = localDestination($('lanAddress').value)
    if (address) location.assign(address)
    else $('lanHelp').textContent = '请填写房主显示的局域网地址或完整邀请链接'
  }
}
function lanInvitation() {
  return (
    '<div class="lan-invite"><img alt="扫码加入本房间" src="/invite/' +
    code +
    '.png"><div><strong>同一 Wi-Fi 扫码加入</strong>' +
    '<span class="lan-host">' +
    new URL(lanOrigin).host +
    '</span></div></div>'
  )
}
function reset() {
  field.reset()
  engine.stop()
  hideToast()
  route?.close()
  route = null
  ui.removeAttribute('data-kind')
  ui.removeAttribute('data-step')
  pressed = {}
  stick = null
  const old = ws
  ws = null
  old?.close()
  state = null
  signature = ''
  pause.hidden = true
  $('leave').hidden = true
  history.replaceState(null, '', location.pathname + location.search)
  music()
  home()
}
$('leave').onclick = () => {
  // Ask in a panel of our own: controllers cannot reach the browser's confirm, and some app windows
  // do not show it.
  if (ui.querySelector('#leaveYes')) return
  const dlg = openPanel('<h3>返回标题？</h3>' + btn('leaveYes', '确认离开'))
  on('leaveYes', () => { dlg.close(); $('lobbyBack') ? leaveSetup() : reset() })
  const stay = $('lanClose')
  if (document.documentElement.hasAttribute('data-gamepad')) pad.mark(stay)
  else stay.focus()
}
// Back from the lobby to the title. This adventure has not started and must not take the place of
// "continue".
let fresh = null
function leaveSetup() {
  if (fresh?.code === code) {
    remember('summer.last', fresh.last)
    try { localStorage.removeItem(storePrefix + 'wild.mode.' + code) } catch {}
  }
  fresh = null
  reset()
}
function home() {
  if (couchSeat === 2) {
    ui.innerHTML = '<section class="center card stack couch-wait"><h2>2P</h2>' + (refused
      ? '<p>' + refused + '</p><small>这份存档 2P 进不来。想接着玩：1P 点「离开」→「返回选模式」→「继续冒险」。想两个人同屏：点「离开」后开始新冒险。</small></section>'
      : '<p>等 1P 选好存档或开新冒险，这边会自动加入。</p><small>插上第二个手柄后按任意键即可接管 2P。</small></section>')
    return
  }
  mode = ''
  const { prior, archive } = savesFor(couchSeat === 1, rawGet)
  const saves = archive.length ? btn('archives', (prior ? '其他存档 · ' : '存档 · ') + archive.length, 'lite') : ''
  const pick = (id, name, note, cls = '') =>
    '<button id="' + id + '" class="mode ' + cls + '"><b>' + name + '</b><small>' + note + '</small></button>'
  ui.innerHTML = '<div class="home">' + (couchSeat
    ? '<h3>同屏双人</h3>' +
      (prior ? btn('resume', '继续冒险 · ' + prior, 'gold') : '') +
      btn('explore', '开始新冒险', prior ? '' : 'gold') +
      saves + btn('modes', '返回选模式', 'lite')
    : '<h3>潮汐镇</h3>' +
      (prior ? pick('resume', '继续冒险', saveLabel(prior, rawGet), 'gold') : '') +
      pick('modeSolo', '单人冒险', 'AI 同伴陪你一起', prior ? '' : 'gold') +
      (canCouch() ? pick('modeCouch', '同屏双人', '一台电脑两个人') : '') +
      pick('modeFriends', '好友联机', '各用各的设备') +
      '<div class="row">' + saves + btn('journal', '伙伴册　' + discoveries.size + ' / ' + partners.length, 'lite') + '</div>') +
    '</div>'
  on('journal', () => journal())
  on('archives',()=>{
    const dlg=openPanel('<h3>冒险存档</h3>'+archive.map(k=>btn('save'+k,saveLabel(k,rawGet))).join(''))
    for(const k of archive)on('save'+k,()=>{dlg.close();retirePanel(dlg);resume(k)})
  })
  on('explore', () => connect(''))
  on('resume', () => resume(prior))
  on('modes', () => parent.location.assign(pageUrl('./', parent.location.search)))
  on('modeSolo', () => {
    mode = 'solo'
    connect('')
  })
  on('modeCouch', () => location.assign(pageUrl('./couch.html', location.search)))
  on('modeFriends', friendsMenu)
}
// A phone screen is too small for two players.
function canCouch() {
  return !(matchMedia('(pointer: coarse)').matches && Math.min(innerWidth, innerHeight) < 700)
}
// Couch saves go back to the couch page, so that 2P can join.
function resume(id) {
  if (!couchSeat && canCouch() && saveMode(id, rawGet) === 'couch') location.assign(pageUrl('./couch.html', location.search, { resume: id }))
  else connect(id)
}
function friendsMenu() {
  // A local adventure in the Mac app is reachable only on this computer; playing with distant
  // friends needs the online server.
  const inApp = !!window.rumblefieldControllers && location.hostname === '127.0.0.1'
  const dlg = openPanel(
    '<h3>好友联机</h3>' +
      (inApp ? '<small>和不在身边的好友玩：点屏幕顶部菜单「冒险 → 线上冒险」（⌘2），再选好友联机。</small>' : '') +
      btn('explore', lanOrigin ? '创建局域网房间' : '创建房间', 'gold') +
      '<div class="row"><input id="invite" maxlength="8" autocomplete="off" placeholder="好友邀请码" aria-label="邀请码">' +
      btn('join', '加入房间') + '</div>' +
      (roomUrl ? '' : btn('lan', lanOrigin ? '局域网直连' : roomRoute ? '局域网优先' : '局域网联机', lanOrigin ? 'lite local' : 'lite')),
  )
  const go = (id) => {
    dlg.close()
    retirePanel(dlg)
    connect(id)
  }
  on('lan', () => {
    dlg.close()
    retirePanel(dlg)
    networkMenu()
  })
  on('explore', () => go(''))
  on('join', () => {
    const s = $('invite').value.trim().toUpperCase()
    if (!CODE.test(s)) return toast('请填写 8 位邀请码')
    go(s)
  })
  $('invite').onkeydown = (e) => {
    if (e.key === 'Enter') $('join').click()
  }
}
function overlay(text, invite = false) {
  pause.hidden = false
  pause.innerHTML =
    '<div class="card stack"><h3>' +
    text +
    '</h3>' +
    (invite ? '<strong>邀请码 ' + code + '</strong>' + btn('copy2', '复制好友链接', 'gold') : '') +
    btn('back', '返回标题', 'lite') +
    '</div>'
  on('copy2', share)
  on('back', reset)
}
// sessionStorage may be unavailable (private mode, sandboxed iframes): treat it as empty, at worst
// reloading a few more times.
function session() {
  try { return window.sessionStorage } catch { return null }
}
// This page runs old code: leave the room, stop handling data, tell the player and reload (the
// whole couch page).
function outdated(verdict, socket) {
  stale = true
  ws = null
  try { socket.close() } catch {}
  route?.close()
  route = null
  pause.hidden = false
  pause.innerHTML = '<div class="card stack" id="buildStale" data-action="' + verdict.action + '"><h3>' + verdict.text + '</h3></div>'
  setTimeout(() => build.reloadTarget(window).location.reload(), verdict.delay)
}
function connect(id) {
  if (stale) return
  route?.close()
  route = null
  code = id
  overlay('正在连接冒险房间…')
  const socket = (ws = new WebSocket(
    roomUrl || (location.protocol === 'https:' ? 'wss:' : 'ws:') + '//' + location.host + '/room',
  ))
  let heartbeat
  socket.onopen = () => {
    socket.send(wire({ t: 'prologue', chapter: 'wild', code: id, key: safeGet('summer.' + id) }))
    if (roomUrl) heartbeat = setInterval(() => {
      if (socket.readyState === WebSocket.OPEN) socket.send('{"action":"ping"}')
    }, 8000)
  }
  socket.onmessage = (ev) => receive(JSON.parse(ev.data))
  function receive(data) {
    if (socket !== ws || stale) return
    if (route && !route.accept(data)) return
    if (data.error) {
      resumed()
      if (couchSeat === 2) {
        refused = data.error
        // Someone else has the other seat, so this is an online save; "continue" will open it with
        // the online page.
        if (data.error.includes('已满') && !saveMode(id, rawGet)) try { localStorage.setItem('wild.mode.' + id, 'friends') } catch {}
      }
      if (safeGet('summer.last') === id && data.error.includes('不存在')) remember('summer.last', '')
      reset()
      toast(data.error)
      return
    }
    if (data.code) {
      refused = ''
      const verdict = build.decide(clientBuild, data.build, session())
      if (verdict.action !== 'ok') return outdated(verdict, socket)
      build.settle(data.build, session())
      resumed()
      // Solo was chosen and the page reloaded before departure: stay in the solo lobby.
      if (!id && mode === 'solo') remember('wild.mode.' + data.code, 'solo')
      me = data.seat
      code = data.code
      if (nickRoom !== code) {
        nickRoom = code
        nick = ''
        nickEdited = false
      }
      field.room(code)
      runSynced = false
      look = me
      engine.started = ''
      remember('summer.' + code, data.key)
      // A new room first remembers which save "continue" pointed to, to restore it when leaving
      // before departure.
      if (!id) fresh = { code, last: safeGet('summer.last') || '' }
      else if (fresh?.code !== code) fresh = null // reconnecting in the lobby still counts as new
      remember('summer.last', code)
      history.replaceState(null, '', location.pathname + location.search + '#' + code)
      $('leave').hidden = false
      signature = ''
      if (roomRoute) {
        route = roomRoute(socket, receive, routeLabel)
        route.start()
      }
      return
    }
    // The second place of a solo save belongs to an AI companion and 2P can never join: switch to
    // the solo page.
    if (couchSeat && data.solo) return leaveCouch()
    let old = state
    state = data
    stateAt = performance.timeOrigin + performance.now()
    syncBook(state)
    syncRun()
    // After saving at key moments (catches, doors) a save icon flashes at the upper right.
    if (old && typeof old.saveTick === 'number' && state.saveTick > old.saveTick) flashSave()
    if (state.scene.kind === 'field') {
      if(state.saved && (!old?.saved || old.scene.kind!=='field')){
        const records=(safeGet('wild.saves')||'').split(',').filter(k=>k && k!==code)
        remember('wild.saves',[code,...records].slice(0,20).join(','))
        // Not recorded in couch play, where 2P has a key once they joined (saveMode): an online
        // save merely opened from the couch page without 2P must not count as couch.
        if (state.solo || !couchSeat) remember('wild.mode.' + code, state.solo ? 'solo' : 'friends')
      }
      const keys=new Set(state.scene.wild.map(m=>m[1]))
      for (const p of state.players) keys.add(p.lead)
      for (const k of field.storyForms(state.scene.trip)) keys.add(k)
      if(state.scene.trip){keys.add('dragonite');keys.add('beedrill');keys.add('pikachu');keys.add('machop');for(const k of north.forms(state.scene.trip))keys.add(k)}
      if(old?.scene.book?.length!==state.scene.book.length) {
        for(const item of state.scene.book) keys.add(item.form)
      }
      art.loadWild(keys).catch(()=>toast('部分伙伴图像加载失败'))
      for(const [cue,o] of north.sounds(state,me))beep(cue,0,0,o)
    }
    if (!state.solo && state.scene.kind !== 'lobby' && !state.online.every(Boolean) &&
        (state.scene.duel || state.scene.kind === 'pick'))
      overlay('好友暂时离线，冒险已暂停', true)
    else if (!pause.hidden) {
      const card = pause.querySelector('.card')
      if (card) exitCopy(card)
      pause.hidden = true
    }
    if (state.scene.kind === 'field') fieldMinutes = state.scene.minutes ?? 720
    if (old?.fight && !state.fight) engine.stop()
    // If loading failed (warm-up or last battle) the failed iframe remains and preload would skip
    // it: drop it when a new battle starts and load again.
    if (state.fight && !old?.fight && engine.failed && !engine.loaded) engine.releaseRenderer()
    if (state.fight && (!couchSeat || !localSharedFight() || engine.roleId === state.fight.id && !engine.controlOnly)) engine.preload()
    if (state.fight) engine.sync(data)
    // Solo page (couch.js does this for couch seats): warm up the arena on entering the adventure,
    // so the first battle does not wait for the engine (warmup.js). Between battles a warm arena
    // runs 4 frames a second (battle.html). Devices with coarse pointers skip it to save memory and
    // data.
    if (!couchSeat && ['pick', 'field'].includes(state.scene.kind) && matchMedia('(pointer: fine)').matches) warm.begin()
    const next = JSON.stringify([
      state.rev,
      state.ready,
      state.canSolo,
      state.online,
      state.fight?.id,
    ])
    if (signature !== next) {
      if (state.rev !== old?.rev) {
        if (state.scene.kind === 'pick')
          choice = [...(state.scene.pending || state.players[me].team)]
        // Still walking in the field while only the story moved on: the held direction stays, so
        // the player does not stop. The touch stick is replaced by the redraw and must be pressed
        // again; walking stays set, so the next tick sends the stop.
        if (state.scene.kind !== 'field' || old?.scene.kind !== 'field') {
          pressed = {}
          walking = false
        }
        stick = null
        stepAt = Date.now()
        if (state.scene.kind === 'wildResult') {
          if (state.scene.badge) beep('badge')
          else beep(state.scene.result === 'victory' ? 'knockDown' : state.scene.result === 'loss' ? 'loss' : 'confirm')
        } else beep('confirm')
      }
      signature = next
      paint()
      music()
    } else if (state.scene.kind === 'field') music() // opening a story point may not change rev, so report the mood with every field packet
    update()
  }
  socket.onclose = (e) => {
    clearInterval(heartbeat)
    if (ws !== socket) return
    route?.close()
    route = null
    if (e.code === 4000) {
      reset()
      toast('这个角色已在另一窗口打开')
      return
    }
    if (!code) {
      reset()
      toast('没有连上服务器，请重试')
      return
    }
    overlay('网络中断，正在重连…')
    setTimeout(() => {
      if (ws === socket) connect(code)
    }, 1900)
  }
}
function routeLabel() {
  const label = $('route')
  if (!route || !label) return
  const local = route.status === 'local'
  const paired = state?.online[1 - me]
  const peerLocal = paired && state.localSeats?.[1 - me]
  label.dataset.route = route.status
  label.textContent = route.status === 'checking' ? '正在尝试局域网直连…'
    : local && peerLocal ? '双方已通过局域网直连'
    : !paired ? (local ? '已通过局域网直连' : '在线连接')
    : '我方' + (local ? '局域网' : '在线') + ' · 好友' + (peerLocal ? '局域网' : '在线')
}
let trainerNames = []
function randomTrainerName(appearance, previous = '') {
  const pool = trainerNames[appearance % 2] || []
  const other = state?.players?.[1 - me]?.name
  const options = pool.filter(name => name !== previous && name !== other)
  const available = options.length ? options : pool
  return available[Math.floor(Math.random() * available.length)] || (appearance % 2 ? '小薇' : '阿曜')
}
let previewStep = -1,
  previewStarted = 0
function lobby() {
  const r = state.ready,
    other = state.players[1 - me],
    p = state.players[me]
  // Random names follow the chosen look; typed names and those from a save stay.
  if (!nick && !nickEdited) {
    nick = p.name || randomTrainerName(look)
    nickEdited = !!p.name
  }
  if (r[me]) {
    look = p.look
    nick = p.name
  }
  // Solo from the title page: no invitation and no ready state, just choose a trainer and start.
  const alone = !couchSeat && state.canSolo && (mode === 'solo' || saveMode(code, rawGet) === 'solo')
  const inviting = lanOrigin && state.canSolo && !alone
  panel(
    (alone || couchSeat ? '' : '<div class="invite">' +
      (lanOrigin ? '<small class="network-tag">局域网</small>' : '') +
      (roomRoute ? '<div class="room-line">' : '') +
      '<strong id="roomcode">' +
      code +
      '</strong>' +
      (roomRoute ? '<small id="route" role="status"></small></div>' : '') +
      (inviting ? btn('showqr', '扫码邀请') : '') +
      btn('copy', inviting ? '复制链接' : '复制邀请链接') +
      '</div>') +
      (inviting ? lanInvitation() : '') +
      '<h2>' + (alone ? '单人冒险' : couchSeat ? couchSeat + 'P' : '好友联机') + ' · 选择训练家</h2><div class="faces">' +
      Array.from(
        { length: 8 },
        (_, i) =>
          '<button aria-label="' + (i % 2 ? '女性形象 ' : '男性形象 ') +
          (i + 1) +
          '" id="look' +
          i +
          '"><canvas width="56" height="68"></canvas></button>',
      ).join('') +
      '</div>' +
      '<div class="trainer-name-row"><input id="name" maxlength="8" placeholder="你的名字" aria-label="你的名字" autocomplete="off">' +
      btn('randomName', '随机名字') + '</div>' +
      '<small id="friend">' +
      (alone
        ? 'AI 同伴会一路跟着你，一起打野外战斗和道馆'
        : couchSeat
        ? couchReadyLine(couchSeat, r[me], r[1 - me], state.online[1 - me])
        : state.canSolo
        ? '等待好友加入…'
        : !state.online[1 - me]
          ? '等待对方重新连接'
          : r[1 - me]
            ? other.name + ' 已经准备好'
            : '好友正在选择角色') +
      '</small>' +
      '<div class="row">' +
      (alone ? '' : btn(
        'ready',
        r[me] ? '取消准备' : state.canSolo && !couchSeat ? '双人准备' : '准备出发',
        r[me] || (state.canSolo && !couchSeat) ? '' : 'gold',
      )) +
      (state.canSolo && !couchSeat ? btn('solo', alone ? '出发' : '开始单人', 'gold') : '') +
      // Way back after choosing the wrong mode, also with B. In couch play 1P leaves and 2P
      // follows.
      '</div>' + (couchSeat === 2 ? '' : btn('lobbyBack', '返回', 'lite')),
    inviting ? 'lan-lobby' : '',
  )
  function faces() {
    previewStarted = performance.now()
    previewStep = -1
    for (let i = 0; i < 8; i++) {
      const b = $('look' + i)
      b.className = look === i ? 'selected' : ''
      b.disabled = r[me] && i !== look
      b.setAttribute('aria-pressed', String(look === i))
      art.previewTrainer(b.firstChild, i)
      on(b.id, () => {
        if (i !== look && !nickEdited) {
          nick = randomTrainerName(i, nick)
          $('name').value = nick
        }
        look = i
        faces()
      })
    }
  }
  faces()
  $('name').value = nick
  $('name').disabled = r[me]
  $('name').oninput = (e) => {
    nick = e.target.value
    nickEdited = true
  }
  $('randomName').disabled = r[me]
  on('randomName', () => {
    nick = randomTrainerName(look, nick)
    nickEdited = false
    $('name').value = nick
  })
  on('lobbyBack', leaveSetup)
  on('copy', share)
  on('showqr', () => openPanel(lanInvitation() + '<strong>房间码　' + code + '</strong>'))
  on('solo', () => {
    const name = nick.trim() || randomTrainerName(look)
    if (!/^[\p{L}\p{N} ·_-]{1,8}$/u.test(name)) return toast('取一个 1 至 8 字的名字吧')
    send('solo', { name, look })
  })
  on('ready', () => {
    if (r[me]) return send('cancel')
    const name = nick.trim() || randomTrainerName(look)
    if (!/^[\p{L}\p{N} ·_-]{1,8}$/u.test(name)) return toast('取一个 1 至 8 字的名字吧')
    ok({ name, look })
  })
}
const types = {
  fire: ['火', '#ffa17e'],
  water: ['水', '#7bdafa'],
  grass: ['草', '#90df96'],
  electric: ['电', '#fee281'],
  normal: ['一般', '#ddc7ac'],
  dragon: ['龙', '#a7adff'],
  psychic: ['超能', '#ffabc8'],
  ghost: ['幽灵', '#cfaff6'],
  rock: ['岩石', '#ecc383'],
}
function picker() {
  const mine = state.ready[me]
  const scroll = $('grid')?.scrollTop || 0
  if (mine && Array.isArray(state.scene.pending)) choice = [...state.scene.pending]
  panel(
    '<div class="picker-top"><div class="badge">海风研究所' +
    '</div><h2>选一只同行的伙伴</h2></div>' +
      '<div class="picks" id="grid">' +
      partners
        .map(
          (p, i) =>
            '<button id="pick' +
            i +
            '" style="--tone:' +
            types[p.type][1] +
            '"><canvas width="48" height="48"></canvas><span>' +
            p.name +
            '</span><b>' +
            types[p.type][0] +
            '</b></button>',
        )
        .join('') +
      '</div><div class="pick-actions">' +
      '<div id="detail" role="status"></div>' +
      btn('ok', '确定', 'gold') +
      '</div>',
    'selection',
  )
  function toggle(i) {
    if (mine) return
    choice = [i]
    refresh()
  }
  function refresh() {
    partners.forEach((item, i) => {
      const b = $('pick' + i),
        active = choice.includes(i)
      b.classList.toggle('selected', active)
      b.setAttribute('aria-pressed', active)
      b.disabled = mine
      b.querySelector('b').textContent = (active ? '✓ ' : '') + types[item.type][0]
    })
    $('detail').textContent = mine ? '等待' + state.players[1 - me].name + '…' : ''
    $('ok').disabled = !choice.length
    $('ok').textContent = mine
      ? '重新选择'
      : choice.length
        ? '就选' + partners[choice[0]].name
        : '确定'
  }
  partners.forEach((p, i) => {
    art.portrait($('pick' + i).firstChild, i, true)
    on('pick' + i, () => toggle(i))
  })
  refresh()
  $('grid').scrollTop = scroll
  on('ok', () => (mine ? send('cancel') : ok(choice)))
}
// Plays the evolutions of this result not seen yet, on the result screen and after a release from
// the box.
function evolutions(result) {
  const queue = ceremony.pendingEvolutions(result, ceremoniesSeen)
  if (!queue.length) return Promise.resolve()
  ceremoniesSeen.add(result.id)
  return ceremony.playAll(queue, { name: field.formName, reduced: reducedMotion(), beep,
    paint: (c, k) => field.showPortrait(c, k, art.portrait), load: keys => art.loadWild(keys) })
}
function growthRows(a) {
  // Older servers send no growth: build the leader's row from before / after.
  if (a.growth) return a.growth
  if (!a.before || a.result === 'loss') return []
  const b = a.before, f = a.after
  return [{ slot: 0, old: b.form, form: f.form, prior: b.level, level: f.level, gained: a.gained, fought: true, lead: true,
    levelled: f.level > b.level, evolved: f.form !== b.form, capped: f.next == null,
    bar: [b.xp, b.floor ?? b.xp, b.next, f.xp, f.floor ?? f.xp, f.next] }]
}
function growthRow(r, i) {
  const name = field.formName(r.old)
  const tag = r.fought ? '<em class="role fought">上场</em>' : '<em class="role bench">跟队</em>'
  const level = r.levelled ? '<span class="lvUp">Lv.' + r.prior + ' → <b>' + r.level + '</b></span>' : '<span>Lv.' + r.level + '</span>'
  const gain = r.gained > 0 ? '+' + r.gained + ' EXP' : r.capped ? '已到上限' : '+0 EXP'
  return '<li class="gainRow' + (r.lead ? ' lead' : '') + '" id="gain' + i + '"><canvas width="48" height="48"></canvas>' +
    '<div class="gainBody"><div class="gainHead"><strong>' + name + '</strong>' + tag + level + '<b class="gainXp">' + gain + '</b></div>' +
    '<div class="xpBar" role="progressbar" aria-label="' + name + '的经验" aria-valuemin="0" aria-valuemax="100"><i></i></div>' +
    '<small class="gainLine" aria-live="polite"></small><span class="gainAnnouncement" aria-live="polite"></span></div></li>'
}
const ceremoniesSeen = ceremony.seenStore((() => { try { return sessionStorage } catch { return null } })(), storePrefix + 'prologue.ceremonies')
const resultsAnimated = new Set()
let resultRun = null
const reducedMotion = () => matchMedia("(prefers-reduced-motion: reduce)").matches

const RESULT_HOLD = 500
function wildResult(a) {
  const {result}=a
  const caught=a.eliteCapture||(result==='caught'?a:null)
  const titles={victory:'击败了', caught:'收服了', loss:'败给了', draw:'对手是', error:'战斗连接中断', repelled:'击退了'}
  const title=a.trial||titles[result]+(result==='error'?'':field.formName(a.key))
  // A large banner tells the result first, since bosses without a badge (elites, legends, staff,
  // rematches) otherwise look the same whether won or lost.
  const verdict={victory:['胜利！','★'],caught:['收服成功！','★'],loss:['落败','✕'],draw:['平手','＝'],repelled:['击退！','≈']}[result]
  const badge=a.badge || (result==='victory' ? / · 获得([^·]+徽章)$/.exec(title)?.[1] : '')
  const loot=[a.coins?'金币 +'+a.coins:'',a.refill?'补给 +1 球':'',a.wallet!=null?'余额 '+a.wallet+' 金币':''].filter(Boolean).join('　')
  const rows=growthRows(a)
  const key=a.id||JSON.stringify([a.key,a.before?.xp,a.after?.xp,result])
  const pending=()=>ceremony.pendingEvolutions({id:key,growth:rows},ceremoniesSeen)
  // The same result drawn again (reconnect, new rev): show it without replaying the experience
  // bars.
  if (resultRun) { if (resultRun.key===key) resultsAnimated.add(key); resultRun.cancel() }
  panel((verdict?'<div class="verdict'+(resultsAnimated.has(key)?' still':'')+'" data-result="'+result+'"><i aria-hidden="true">'+verdict[1]+'</i><strong>'+verdict[0]+'</strong><i aria-hidden="true">'+verdict[1]+'</i></div>':'')+'<h3></h3>'+
    (badge?'<section class="badge-award" aria-label="获得徽章"><i aria-hidden="true">◆</i><span>获得徽章</span><strong></strong></section>':'')+
    (caught?'<div class="newCatch"><canvas width="48" height="48" id="caughtIcon"></canvas>'+
      (a.eliteCapture?'已收服 · ':'')+'Lv.'+caught.level+'　'+(caught.boxed?'队伍已满，已自动送入电脑箱':'加入队伍')+'</div>':'')+
    (result==='victory' && a.down?'<p class="downHint">'+field.formName(a.key)+(a.afloat?'没力气了，浮在水面上':'趴在地上了')+'。点「继续探索」后 '+a.down+' 秒内投球，比平时好抓得多。</p>':'')+
    (rows.length?'<ol class="gainList">'+rows.map(growthRow).join('')+'</ol>':'')+
    (a.rule?'<p class="shareRule">'+a.rule+'</p>':'')+
    (a.capHint?'<p class="capHint">'+a.capHint+'</p>':'')+
    (a.coinsLost!=null?'<p class="gymLoss">落败扣款 <strong>−'+a.coinsLost+' 金币</strong></p>':'')+
    (loot?'<small class="wallet">'+loot+'</small>':'')+btn('ok','继续探索','gold'),'battle-result')
  // The banner already tells the result, so remove it from the title; the badge has its own frame.
  ui.querySelector('.battle-result h3').textContent=(badge ? title.replace(/ · 获得[^·]+徽章$/,'') : title).replace(/ · (胜利|落败|平手|击退)(?= · |$)/,'')
  if (badge) ui.querySelector('.badge-award strong').textContent=badge
  const lines=rows.map(r=>ceremony.rowLines(r,field.formName))
  function icons() {
    if (state?.scene.kind!=='wildResult') return
    // Show the old form until the evolution has played, for suspense.
    const waiting=pending().length>0
    rows.forEach((r,i)=>{ const c=$('gain'+i)?.querySelector('canvas'); if (c) field.showPortrait(c,r.evolved && waiting?r.old:r.form,art.portrait) })
    if ($('caughtIcon')) field.showPortrait($('caughtIcon'),a.key,art.portrait)
  }
  function settle(i) {
    const li=$('gain'+i), r=rows[i]
    if (!li) return
    const segs=ceremony.barSegments(r.bar,r.levelled)
    li.querySelector('.xpBar i').style.width=(segs[segs.length-1].to*100)+'%'
    li.querySelector('.xpBar').setAttribute('aria-valuenow',Math.round(segs[segs.length-1].to*100))
    li.querySelector('.gainLine').textContent=r.evolved?'即将进化！':r.levelled?'等级提升！':''
    li.querySelector('.gainAnnouncement').textContent=lines[i].join('。')
    li.classList.add('done')
    if (r.levelled) li.classList.add('levelled')
    if (r.evolved) li.classList.add('evolving')
  }
  function finishAll() {
    if (resultRun?.key===key) resultRun.cancel()
    rows.forEach((_,i)=>settle(i))
    resultsAnimated.add(key)
    label()
    icons()
  }
  function label() {
    if (!$('ok')) return
    const animating=resultRun?.key===key
    $('ok').textContent=animating?'快进 ›':pending().length?'继续 ›':'继续探索'
  }
  icons()
  art.loadWild([a.key,...rows.flatMap(r=>[r.old,r.form])]).then(icons).catch(()=>toast('伙伴图像加载失败'))
  if (resultsAnimated.has(key) || reducedMotion() || !rows.length) finishAll()
  else animateRows()
  function animateRows() {
    // One at a time: the bar runs from before to after, filling up and restarting at each level
    // with a sound.
    let cancelled=false, raf=0
    resultRun={key,cancel(){ cancelled=true; cancelAnimationFrame(raf); resultRun=null }}
    label()
    const segTime=480
    let i=0, seg=0, began=performance.now()+260
    const step=now=>{
      if (cancelled || !$('gain'+i)) return
      const r=rows[i], segs=ceremony.barSegments(r.bar,r.levelled), li=$('gain'+i)
      if (!li.classList.contains('active')) revealPopupElement(li)
      const t=Math.max(0,Math.min(1,(now-began)/segTime))
      const s=segs[seg]
      li.classList.add('active')
      li.querySelector('.xpBar i').style.width=((s.from+(s.to-s.from)*t)*100)+'%'
      li.querySelector('.gainAnnouncement').textContent=lines[i].slice(0,seg+1).join('。')
      if (t>=1) {
        if (seg===0 && r.levelled) beep('levelUp')
        if (seg+1<segs.length) { seg++; began=now+120 }
        else { li.classList.remove('active'); settle(i); i++; seg=0; began=now+200
          if (i>=rows.length) { resultsAnimated.add(key); resultRun=null; label(); return } }
      }
      raf=requestAnimationFrame(step)
    }
    raf=requestAnimationFrame(step)
  }
  // A press that was still meant for a card when the result appeared does not close it.
  const openedAt=performance.now()
  on('ok',()=>{
    if (performance.now()-openedAt<RESULT_HOLD) return
    if (resultRun?.key===key) return finishAll()
    const queue=pending()
    if (!queue.length) return ok()
    evolutions({id:key,growth:rows}).then(()=>{
      if (state?.scene.kind==='wildResult' && state.scene.id===a.id) ok()
    })
  })
}
function paint() {
  const a = state.scene, k = a.kind
  if (ui.dataset.kind && ui.dataset.kind !== k && !['lobby','pick','field'].includes(ui.dataset.kind)) {
    const previous = ui.querySelector(':scope > .dialog.card, :scope > .center.card:not(#loading)')
    if (previous) exitCopy(previous)
  }
  ui.dataset.kind = k
  if (k !== 'field') field.leaveTown()
  if (k !== 'wildFight') intro.stop()
  if (k === 'lobby') return lobby()
  if (k === 'pick') return picker()
  if (k === 'field') {
    field.mount(ui, send, toast, beep, art.portrait, evolutions)
    bindStick()
    return
  }
  if (k === 'wildResult') return wildResult(a)
  if (k === 'wildFight') {
    hideToast()
    ui.innerHTML = '<div class="center card stack behind" id="loading"><h2>' +
      (a.trial || '野外对战 · ' + field.formName(a.key)) +
      '</h2><div id="progress"></div></div>'
    field.battleUI(ui, a, send)
    battleBackdrop()
    startIntro(a)
    engine.update()
  }
}
// Battle intro (battle_intro.js). In couch play each seat shows its own; entering a co-op challenge
// together they form one picture, creatures on the left and the opponent on the right.
const intro = createIntro({ root: $('game'), onReveal: () => engine.update(), reduced: () => reducedMotion(),
  since: step => couchHost()?.introClock?.(step) || 0 })
let fieldMinutes = 720, introKey = ''
addEventListener('resize', () => intro.resize($('game').clientWidth, $('game').clientHeight))
function startIntro(a) {
  const id = state.fight?.id
  // Reconnected or redrawn while the arena is already showing or this battle's intro has started:
  // do not play it.
  if (!id || intro.id === id || engine.frame?.classList.contains('active')) return
  const mine = state.players[me], other = state.players[1 - me], together = !!(a.coop || a.joining)
  // Only one picture when the other seat really shows the other half, or the opponent would be
  // missing.
  const side = couchSeat && a.trial && a.coop && !a.joining && !a.duel && !state.solo && couchHost()?.paired?.() ? (couchSeat === 1 ? 'left' : 'right') : ''
  const pals = side ? state.players : together && other ? [mine, other] : [mine]
  const foeKey = a.key
  const cast = () => [pals.map(p => ({ sheet: art.walkStrip(world.ids[p.lead], 6, 'Walk', p.shiny) })),
    { sheet: art.walkStrip(world.ids[foeKey], 2, 'Idle') }]
  const [team, foe] = cast()
  // The switch from merged to split view happens in the next frame, so compute for half a screen
  // already.
  const w = couchSeat ? Math.floor(parent.innerWidth / 2) : $('game').clientWidth
  introKey = 'intro.ms.' + (engine.loaded ? 'warm' : 'cold')
  let expected = NaN
  try { expected = +localStorage.getItem(storePrefix + introKey) } catch {}
  const region = mine.region ?? 9
  intro.start({
    id, side, team, foe, width: w, height: $('game').clientHeight, expected, shot: fieldShot(),
    look: world.look(region), indoor: region >= outdoorCount, night: Math.abs(fieldMinutes / 60 - 12) > 5,
    line: introLine(id, { mine: field.formName((side ? state.players[0] : mine).lead), foe: foeKey ? field.formName(foeKey) : '对手', trial: a.duel ? '' : a.trial }),
  })
  if (team.some(m => !m.sheet) || !foe.sheet) {
    art.loadWild([...pals.map(p => p.lead), foeKey].filter(Boolean), ['Walk', 'Idle'])
      .then(() => { if (intro.id === id) intro.cast(...cast()) }).catch(() => {})
  }
}
// The arena is portrait and leaves the sides of wide screens empty: fill them with the field at the
// moment the battle starts, shrunk and enlarged again, which blurs it without a filter every frame.
function battleBackdrop() {
  const game = $('game'), old = game.querySelector('#battleBackdrop'), id = String(state.fight?.id ?? '')
  if (localSharedFight()) return old?.remove()
  // Redrawn during the same battle (new rev, reconnect) when the field canvas is already cleared:
  // keep the picture.
  if (old && id && old.dataset.fight === id) return
  const shot = fieldShot(true)
  // If the picture is empty keep the previous one.
  if (!shot || !shot.getContext('2d').getImageData(shot.width >> 1, shot.height >> 1, 1, 1).data[3]) return
  old?.remove()
  const box = document.createElement('canvas'), small = document.createElement('canvas')
  box.id = 'battleBackdrop'; box.dataset.fight = id
  small.width = 40; small.height = Math.max(1, Math.round(40 * shot.height / shot.width))
  box.width = 320; box.height = small.height * 8
  const s = small.getContext('2d'), c = box.getContext('2d')
  s.imageSmoothingQuality = c.imageSmoothingQuality = 'high'
  // Shrinking in one step would skip most pixels and sparkle; use two.
  c.drawImage(shot, 0, 0, box.width, box.height)
  s.drawImage(box, 0, 0, small.width, small.height)
  // Doubling step by step is softer than enlarging at once and shows no blocks.
  c.drawImage(small, 0, 0, box.width, box.height)  // blurred edges are translucent; do not leave the sharp original below
  let from = small
  for (let n = 2; n <= 8; n *= 2) {
    const step = n === 8 ? box : document.createElement('canvas')
    if (n < 8) { step.width = small.width * n; step.height = small.height * n }
    const g = step.getContext('2d')
    g.imageSmoothingQuality = 'high'
    g.filter = 'blur(' + n / 2 + 'px)'  // old WebKit has no filter; without it the picture is only less blurred
    g.drawImage(from, 0, 0, step.width, step.height)
    g.filter = 'none'
    from = step
  }
  // Darker towards the middle, to keep the eyes on the arena.
  const shade = c.createRadialGradient(box.width / 2, box.height / 2, box.height * .3, box.width / 2, box.height / 2, box.width * .56)
  shade.addColorStop(0, '#0e2229f2'); shade.addColorStop(1, '#0e222999')
  c.fillStyle = shade
  c.fillRect(0, 0, box.width, box.height)
  game.insertBefore(box, $('world').nextSibling)
}
// The field at that moment: this seat's part of the host canvas if the host draws, otherwise this
// page's canvas.
function fieldShot(still) {
  if (!still && reducedMotion()) return null
  if (hosted) return couchHost()?.snapshot?.(couchSeat) || null
  const src = $('world')
  if (!src?.width) return null
  const out = document.createElement('canvas')
  out.width = src.width; out.height = src.height
  out.getContext('2d').drawImage(src, 0, 0)
  return out
}
// Whether the arena may show: only after the end of the intro (the opponent jumps out, the ball
// closes), or at once without an intro.
function introDone(id, arena) {
  if (intro.id !== id) return true
  if (introKey) {
    const key = introKey
    introKey = ''
    let before = NaN
    try { before = +localStorage.getItem(storePrefix + key) } catch {}
    remember(key, nextExpected(before, intro.elapsed()))
  }
  if (!intro.ready(state.fight.count)) return false
  // while merged halves turn into three columns, the round button would hang over nothing
  intro.open(arena, !localSharedFight())
  return true
}
function bindStick() {
  const pad = $('stick')
  function drag(e) {
    const b = pad.getBoundingClientRect(),
      radius = b.width * 0.29
    const x = e.clientX - b.left - b.width / 2,
      y = e.clientY - b.top - b.height / 2,
      dist = Math.hypot(x, y)
    const r = Math.max(radius, dist)
    stick = dist < radius * 0.16 ? [0, 0] : [x / r, y / r]
    // On touch the stick pushed to its edge means running.
    touchDash = dist >= radius
    pad.firstChild.style.transform = 'translate(' + stick[0] * 31 + 'px,' + stick[1] * 31 + 'px)'
  }
  pad.onpointerdown = (e) => {
    if (state.ready[me] || !e.isPrimary) return
    pad.setPointerCapture(e.pointerId)
    drag(e)
    steer()
  }
  pad.onpointermove = (e) => {
    if (pad.hasPointerCapture(e.pointerId)) drag(e)
  }
  pad.onlostpointercapture = () => {
    stick = null
    touchDash = false
    pad.firstChild.style.transform = ''
    steer()
  }
}
function update() {
  routeLabel()
  if (state.scene.kind === 'field') {
    field.update(state, me)
    return runIndicator()
  }
  if (state.scene.kind === 'wildFight') field.updateBattle(state.scene)
  if (state.fight) engine.update()
}
// The on-screen stick is only for people who use touch; computers hide it (data-touch in
// style.css).
addEventListener('pointerdown', e => { if (e.pointerType === 'touch') document.documentElement.dataset.touch = '' }, true)
$('world').onpointerdown = (e) => {
  if(field.storyActive())return
  if ($('throwBall') && pause.hidden) return field.tap(e)
}
function steer() {
  if (field.storyActive() || ui.querySelector('dialog[open]') || !$('stick') || !pause.hidden || state.ready[me]) return
  const down = (a, b) => Number(!!(pressed[a] || pressed[b]))
  const [dx, dy] = stick || [
    down('d', 'arrowright') - down('a', 'arrowleft'),
    down('s', 'arrowdown') - down('w', 'arrowup'),
  ]
  field.townSteer(dx)
  if (dx || dy || walking) {
    send('axis', [dx, dy])
    walking = !!(dx || dy)
  }
}
const directions = ['w', 'a', 's', 'd', 'arrowup', 'arrowleft', 'arrowdown', 'arrowright']
const MENU_KEYS = { l: 'bag', b: 'bag', j: 'journal', m: 'map' }
const ARROWS = { w: 'up', a: 'left', s: 'down', d: 'right', arrowup: 'up', arrowleft: 'left', arrowdown: 'down', arrowright: 'right' }
// In menus, panels and the title page the keyboard works like a controller: arrows or WASD move the
// cursor, E, Enter or space confirm, Q / E change menu pages, Esc goes back. Returns true if the
// key was used. Not in the field without a panel, where the arrows walk.
function menuKey(e, k, root) {
  const dialog = root.tagName === 'DIALOG'
  if (!dialog && ($('stick') || state?.fight)) return false
  if (dialog && field.menuPage() && (k === 'q' || k === 'e')) {
    if (!e.repeat) {
      field.turnMenu(k === 'e' ? 1 : -1)
      beep(640, 0.04, 0, 0.04)
    }
    return true
  }
  const list = pad.candidates(root).filter(el => !el.matches('[data-menu-page]'))
  const at = pad.marked() || document.activeElement
  const cur = root.contains(at) && list.includes(at) ? at : null
  if (ARROWS[k]) {
    const next = cur ? pad.step(list, cur, ARROWS[k]) : pad.preferred(list) || list[0]
    if (dialog && field.scrollGuide(ARROWS[k], next)) return true
    if (next) pad.mark(next)
    return true
  }
  if (k !== 'e' && k !== 'enter' && k !== ' ') return false
  // The cursor is on a button: let the browser click it for Enter and space.
  if (k !== 'e' && cur) return false
  if (e.repeat) return true
  const next = field.talkNext()
  if (next) next.click()
  else if (cur) cur.click()
  else if (dialog || !$('ok')) {
    // No cursor yet: show it first, the next press confirms.
    const first = pad.preferred(list)
    if (first) pad.mark(first)
  } else return false
  return true
}
window.onkeydown = (e) => {
  // In couch play the host distributes all keys to the two players first. "Continue" on the
  // evolution screen takes the focus into this page; handling evolution before this would swallow
  // both players' keys for good.
  if (couchHost() && e.target.tagName !== 'INPUT') return couchHost().key(e, true)
  if (ceremony.active()) {
    // Evolution: the confirm key reveals first, then continues; no other key reaches the field.
    const k = e.key.toLowerCase()
    if (k === ' ' || k === 'e' || k === 'enter' || k === 'escape') {
      e.preventDefault()
      if (!e.repeat) ceremony.confirm()
    }
    return
  }
  if (e.target.tagName === 'INPUT' || !pause.hidden || e.metaKey || e.ctrlKey || e.altKey) return
  const k = e.key.toLowerCase()
  if (battleKeyDown(e, k)) return
  // The reward card comes before the dialogue, which the styles hide while the card shows (same
  // order as controllers).
  if (field.storyActive() && ['e',' ','enter','escape'].includes(k) && document.querySelector('#catchReward.show')) {
    e.preventDefault()
    if (!e.repeat) field.dismissReward(false)
    return
  }
  if (field.storyActive()){
    e.preventDefault();if(!e.repeat)field.storyKey(k);return
  }
  if ((k === 'enter' || k === ' ' || k === 'e') && !e.repeat &&
      !ui.querySelector('dialog[open]') && (field.dismissReward(false) || field.titleSkip())) {
    e.preventDefault()
    return
  }
  // Maple Bridge minigames and train: E / space = A, F = X, Y = Y, Esc / Q = B; arrows act as the
  // stick. A friend's invitation lasts only some thirty seconds, so Y accepts it first.
  if (field.townActive() && !ui.querySelector('dialog[open]')) {
    if (k === 'y' && !e.repeat && tapIf('acceptTrip')) return e.preventDefault()
    const key = { e: 'a', ' ': 'a', enter: 'a', f: 'x', y: 'y', escape: 'b', q: 'b', a: 'left', arrowleft: 'left', d: 'right', arrowright: 'right' }[k]
    if (key) {
      e.preventDefault()
      if (!e.repeat) field.townTap(key)
    }
    if (key && !directions.includes(k) || field.townPlaying() && !directions.includes(k)) return
  }
  if (field.reelActive()) {
    if (['a','b','x','y','escape'].includes(k)) {
      e.preventDefault()
      if (!e.repeat) {
        if (k === 'escape') tapIf('cutLine')
        else field.reelTap(k)
      }
    }
    return
  }
  if ((k === ' ' || k === 'e' || k === 'enter') && tapIf('reel', e.repeat)) {
    e.preventDefault()
    return
  }
  if (MENU_KEYS[k] && $('fieldMenu') && !e.repeat) {
    const page = field.menuPage()
    // The same key (or L) again closes the menu; another menu key turns to its page.
    if (page && (k === 'l' || page === MENU_KEYS[k])) {
      $('fieldSheet').close()
      return
    }
    if ((page || !ui.querySelector('dialog[open]')) && !$('fieldMenu').disabled) {
      field.openMenu(MENU_KEYS[k])
      return
    }
  }
  // Action keys in the field: E or space does the primary action, F the secondary; while fishing E
  // / space strikes. Only Y (or a tap) accepts an invitation, so that throwing with space never
  // does.
  if ((k === 'e' || k === ' ' || k === 'f' || k === 'y') && $('actionDock') && !ui.querySelector('dialog[open]')) {
    e.preventDefault()
    if (e.repeat) return
    if (k === 'y') tapIf('joinWild') || tapIf('acceptTrip') || tapIf('journalQuick')
    else if (k !== 'f' && !$('reel').hidden) $('reel').click()
    else field.actionButton(k === 'f' ? 'chip' : 'primary')?.click()
    return
  }
  // Sneaking and changing balls have keys too.
  if ((k === 'q' || k === 'r') && $('actionDock') && !ui.querySelector('dialog[open]')) {
    e.preventDefault()
    if (!e.repeat) tapIf(k === 'q' ? 'sneak' : 'quickBall')
    return
  }
  const pageRoot = [...ui.querySelectorAll('dialog[open]')].pop() || ui
  const turn = { pageup: -1, z: -1, pagedown: 1, c: 1 }[k]
  if (turn && (pageRoot.id === 'fieldSheet' && field.turnTab(turn) || turnPopup(pageRoot, turn))) {
    e.preventDefault()
    beep(640, 0.04, 0, 0.04)
    return
  }
  if (menuKey(e, k, pageRoot)) { e.preventDefault(); return }
  if (directions.includes(k) && $('stick')) {
    e.preventDefault()
    if (!pressed[k]) {
      pressed[k] = true
      steer()
    }
    return
  }
  if ((k === ' ' || k === 'enter' || k === 'e') && $('ok')) {
    if (e.target.matches('button:focus-visible') && e.target !== $('ok')) return
    e.preventDefault()
    if (!e.repeat && Date.now() - stepAt > 160) $('ok').click()
  }
}
window.onkeyup = (e) => {
  if (couchHost()) return couchHost().key(e, false)
  const k = e.key.toLowerCase()
  if (pressed[k]) {
    delete pressed[k]
    steer()
  }
}
window.onblur = () => {
  if (couchHost()) return couchHost().blur()
  pressed = {}
  stick = null
  if ($('stick')) $('stick').firstChild.style.transform = ''
  steer()
}
setInterval(steer, 88)
let lastDraw = 0, lastNow = 0
function draw(now = 0) {
  if (!couchSeat) pollPad(now)
  const interval = now - lastNow
  lastNow = now
  // The field is drawn every frame (about 1 ms), so creatures and water stay smooth while standing;
  // only low quality drops to 30 fps.
  const low = field.fx.quality === 'low'
  const gap = state?.scene.kind === 'field' ? (low ? 30 : 0) : 30
  // The host draws this seat's field: draw nothing here (no terrain, no sprites) and let the page
  // be transparent. After 250 ms without a camera from the host, draw it here.
  const wantWorld = !!couchSeat && fieldWorld(), at = performance.now()
  if (wantWorld && !wasWorld) worldSince = at
  wasWorld = wantWorld
  const host = !!couchSeat && !!coreHost() && (at - hostedAt < 250 || (wantWorld && !excluded && at - worldSince < 250))
  if (host !== hosted) {
    hosted = host
    document.documentElement.toggleAttribute('data-hosted', host)
    // Clear what this canvas showed before the host took over (lobby, starter choice).
    if (host) {
      const g = $('world').getContext('2d')
      g.save()
      g.setTransform(1, 0, 0, 1, 0, 0)
      g.clearRect(0, 0, $('world').width, $('world').height)
      g.restore()
    }
  }
  if (couchSeat || now - lastDraw >= gap || !now) {
    const began = performance.now()
    if (!hosted && (!state?.fight || (!engine.controlOnly && !engine.frame?.classList.contains('active')))) art.draw(state, me)
    // fx gets the time spent drawing, not the interval between frames: at 60 Hz the interval is
    // 16.7 ms anyway, and a single stall (baking, GC) must not lower the quality for the whole
    // session. It drops when frames stay above 20 ms and rises again below 9 ms.
    if (!hosted && state?.scene.kind === 'field' && interval > 0 && interval < 250 && !document.hidden) field.fx.frame(performance.now() - began)
    if (state?.scene.kind === 'lobby' && !state.ready[me]) {
      const frame = Math.min(6, Math.max(0, Math.floor((now - previewStarted) / 110)))
      if (frame !== previewStep) {
        const preview = $('look' + look)
        if (preview) art.previewTrainer(preview.firstChild, look, frame < 6 ? frame : null)
        previewStep = frame
      }
    }
    lastDraw = now
  }
  requestAnimationFrame(draw)
}
let hudCache = [], hudAt = 0
const sharedHand = new SharedHand((action, value) => {
  beep('confirm')
  send(action, value)
}, couchSeat, {
  load: key => art.loadWild([key]),
  paint: (canvas, key) => field.showPortrait(canvas, key, art.portrait),
  name: key => field.formName(key)
})
function shapeBattle() {
  const shape = state?.fight && state.scene.kind === 'wildFight' && !engine.controlOnly && engine.lastFrame?.controls &&
    document.body.dataset.sharedBattle !== '1' ? battleShape($('game').clientWidth, $('game').clientHeight) : ''
  if ((document.body.dataset.battle || '') === shape) return shape
  slotCache = null
  if (shape) document.body.dataset.battle = shape
  else {
    // Turned to portrait: the arena canvas draws the cards itself, so remove the HTML ones.
    delete document.body.dataset.battle
    if (document.body.dataset.sharedBattle !== '1') sharedHand.clear()
  }
  return shape
}
addEventListener('resize', () => { shapeBattle(); engine.update() })
function localSharedFight() {
  return !!(couchSeat && state?.fight && !state.solo && (state.scene.coop || state.scene.duel || state.scene.joining))
}
let slotCache = null
// In host mode the arena is in the main page and survives a reload of this one: give it back on
// leaving, or it would run on without an owner.
addEventListener('pagehide', () => {
  if (engine.slot || engine.frame) try { arenaHost()?.close(couchSeat, engine.frame) } catch {}
})
// Couch host mode: the host page opens the arena iframe and places it over this page's placeholder
// (.engine.slot, with the arena's CSS). This page still pushes frames, reads controllers and sets
// volume through frame.contentWindow, and the arena still calls back to this engine. Absent with
// ?core=0.
const arenaHost = () => couchHost()?.arenas || null
const engine = (window.prologueEngine = {
  frame: null,
  slot: null,
  loaded: false,
  failed: false,
  started: '',
  showing: '',
  lastFrame: null,
  loading: null,
  recoveries: 0,
  bytes: 0,
  // hold: download and compile, but stop before the last step (warmup.js) until release; calling
  // again without hold for a real battle also lets it continue.
  holding: false,
  held: false,
  release() {
    this.holding = this.held = false
    this.go?.()
    this.go = null
  },
  gate(source) {
    if (!this.holding || source !== this.frame?.contentWindow) return
    this.held = true
    clearTimeout(this.deadline) // waiting on hold does not count towards the loading timeout, which restarts afterwards
    return new Promise(resolve => {
      this.go = () => {
        this.deadline = setTimeout(() => this.error(source), 35000)
        resolve()
      }
    })
  },
  preload(hold = false) {
    if (!hold) this.release()
    if (this.controlOnly || this.frame || this.loading) return
    this.holding = hold
    const start = () => new Promise(resolve => {
      if (this.controlOnly || this.frame) { resolve(); return }
      this.finishLoad = resolve
      const src = roomUrl ? './arena/' : './arena/index.html'
      const mount = el => {
        this.frame = el
        this.deadline = setTimeout(() => this.error(el.contentWindow), 35000)
      }
      const arenas = arenaHost()
      if (arenas) {
        // Wait until the host's shell for this seat is loaded; drop it if it was given up meanwhile
        // (controls only, retry).
        arenas.open(couchSeat, src, this).then(el => {
          if (this.finishLoad !== resolve) return arenas.close(couchSeat, el)
          this.slot = $('game').appendChild(document.createElement('div'))
          this.slot.className = 'engine slot'
          mount(el)
        }, error => {
          console.error(error)
          if (this.finishLoad !== resolve) return
          this.completeLoad()
          this.failed = true
          this.update()
        })
        return
      }
      const el = document.createElement('iframe')
      el.title = '对战场'
      el.className = 'engine'
      el.src = src
      el.allow = 'autoplay'
      $('game').appendChild(el)
      mount(el)
    })
    const host = couchHost()
    this.loading = (host ? host.queueArena(start, couchSeat) : start()).finally(() => {
      this.loading = null
    })
  },
  roleId: '',
  controlOnly: false,
  chooseRenderer(id, render) {
    if (state?.fight?.id !== id) return
    const control = !render
    if (this.roleId === id && this.controlOnly === control) return
    const wasControl = this.controlOnly
    this.roleId = id
    this.controlOnly = control
    document.body.toggleAttribute('data-control-only', control)
    if (control) {
      // A preloaded WASM instance is also released, including its WebGL context.
      this.releaseRenderer()
      this.sync({fight: state.fight})
    } else {
      sharedHand.clear()
      if (wasControl) {
        this.started = ''
        this.showing = ''
      }
      this.failed = false
      this.preload()
      if (this.loaded) {
        this.sync({fight: state.fight})
        if (this.lastFrame?.id === id && this.showing !== id) this.push(this.lastFrame)
      }
    }
    this.update()
  },
  releaseRenderer() {
    this.completeLoad()
    this.dropFrame()
    this.loaded = false
    this.failed = false
    this.bytes = 0
    this.started = ''
    this.showing = ''
  },
  // Removes arena iframe and placeholder (the host closes the one it opened).
  dropFrame() {
    if (this.slot) arenaHost()?.close(couchSeat, this.frame)
    else this.frame?.remove()
    this.slot?.remove()
    this.slot = null
    this.frame = null
  },
  // Shows or hides the arena; the placeholder changes with it and the host follows.
  showFrame(on) {
    this.frame?.classList.toggle('active', !!on)
    this.slot?.classList.toggle('active', !!on)
  },
  completeLoad() {
    this.holding = this.held = false
    this.go = null
    clearTimeout(this.deadline)
    this.finishLoad?.()
    this.finishLoad = null
  },
  ready(source) {
    if (source !== this.frame?.contentWindow) return
    this.loaded = true
    // After a click the focus stays in the arena window: forward its keys, or the player could not
    // walk after the battle.
    if (!couchSeat && !source.keysShared) {
      source.keysShared = true
      source.addEventListener('keydown', e => { releasePad(); window.onkeydown?.(e) }, true)
      source.addEventListener('keyup', e => window.onkeyup?.(e), true)
    }
    this.completeLoad()
    this.push({ mute: !enabled })
    this.mixAudio()
    if (state?.fight) {
      send('load')
      this.started = state.fight.id
      if (this.lastFrame?.id === state.fight.id) this.push(this.lastFrame)
    }
    this.update()
  },
  mount(id, source) {
    if (source !== this.frame?.contentWindow || state?.fight?.id !== id) return
    this.showing = id
    send('mount', id)
    this.update()
  },
  push(msg) {
    if (this.loaded) this.frame.contentWindow.arenaPush(msg)
  },
  mixAudio() {
    const volume=audio.getVolumes()
    this.frame?.contentWindow?.arenaAudioSettings?.({
      enabled, unlocked:soundRunning(), volume:volume.master*volume.sfx, musicVolume:couchSeat ? 0 : volume.master*volume.music
    })
  },
  battleSfx(priority) {
    if(window.__audio)window.__battleSound={priority,count:(window.__battleSound?.count||0)+1}
  },
  pad(input) {
    if (this.loaded)
      this.frame.contentWindow.arenaPad?.({
        nav: input.nav, ...input.press, hint: input.hint || '', color: couchSeat === 2 ? '8fe6ff' : 'ffe27a',
        names: Object.fromEntries(['A', 'B', 'X', 'Y', 'LB'].filter(k => pad.battleKey(k) !== k).map(k => [k.toLowerCase(), pad.battleKey(k)])),
      })
  },
  sync({ fight, frame }) {
    if ((this.loaded || this.controlOnly) && this.started !== fight.id) {
      send('load')
      this.started = fight.id
      if (this.showing === fight.id) send('mount', fight.id)
    }
    if (frame) {
      frame.evolutionLocked = true
      frame.battleMusic = state.scene.trial ? 'battle_hard' : 'battle'
      this.lastFrame = frame
      if (!this.controlOnly) this.push(frame)
    }
    if (this.controlOnly && this.lastFrame?.id === fight.id && this.lastFrame.controls && this.showing !== fight.id) {
      this.showing = fight.id
      send('mount', fight.id)
    }
  },
  stop() {
    intro.stop()
    this.showFrame(false)
    this.push({ stop: true })
    this.started = ''
    this.showing = ''
    this.lastFrame = null
    this.recoveries = 0
    this.roleId = ''
    this.controlOnly = false
    document.body.removeAttribute('data-control-only')
    delete document.body.dataset.sharedBattle
    delete document.body.dataset.battle
    sharedHand.clear()
    $('game').classList.remove('combat')
  },
  play(value) {
    send('card', value)
  },
  next() {
    toast('结算中…')
  },
  options() {
    $('sound').click()
    toast(enabled ? '声音已开启' : '声音已关闭')
  },
  progress(n, source) {
    if (source !== this.frame?.contentWindow) return
    this.bytes = n
    this.update()
  },
  error(source) {
    if (source !== this.frame?.contentWindow) return
    this.completeLoad()
    this.loaded = false
    this.showing = ''
    this.showFrame(false)
    this.failed = true
    this.update()
  },
  contextLost(source) {
    if (!couchSeat || source !== this.frame?.contentWindow) return
    this.error(source)
    if (this.recoveries++ > 0) return
    if (this.lastFrame) this.lastFrame = { ...this.lastFrame, events: [] }
    this.dropFrame()
    this.started = ''
    this.bytes = 0
    this.failed = false
    const retry = () => this.preload()
    if (this.loading) this.loading.finally(retry)
    else retry()
    this.update()
  },
  // During the intro the text card stays behind it: screen readers still find it, and it keeps the
  // arena visible and rendering. If loading fails it shows as usual.
  behind(msg = '') {
    $('loading').classList.toggle('behind', intro.busy && !this.failed)
    // no "waiting for your friend" in couch play, where they sit side by side
    if (intro.busy && !couchSeat && /^等好友/.test(msg)) intro.say(msg)
  },
  update() {
    if (!state?.fight || !$('progress')) return
    const f = state.fight
    if (this.controlOnly) {
      const visible = this.showing === f.id && f.mounted.every(Boolean) && introDone(f.id, null)
      this.behind()
      $('progress').textContent = visible ? (f.count ? '准备　' + Math.ceil(f.count) : '') : '正在同步双方阵容…'
      $('loading').hidden = visible && !f.count
      $('loading').classList.toggle('countdown', visible)
      $('game').classList.toggle('combat', visible)
      sharedHand.update(this.lastFrame, visible && f.count === 0 && !state.scene.ending, ui)
      return
    }
    // Must be a boolean: co-op scenes have no joining, and with undefined classList.toggle would
    // flip the arena on and off.
    const up = !!(f.id === this.showing && (f.mounted.every(Boolean) || (state.scene.joining && this.frame?.classList.contains('active'))))
    // With ?core=0 a merged battle leaves only 1 px of the arena for the main page to copy; the
    // reveal animation would override that clipping and show behind the cards.
    const visible = up && introDone(f.id, localSharedFight() && !arenaHost() ? null : this.frame)
    const msg = this.failed
      ? '加载失败，刷新可重连'
      : !this.loaded
        ? '正在载入战场…'
        : (state.scene.joining && !f.mounted.every(Boolean)) || !f.loaded[1 - me]
          ? '等好友载入战场…'
          : !visible
            ? '正在同步双方阵容…'
            : f.count > 0
              ? '准备　' + Math.ceil(f.count)
              : ''
    $('progress').textContent = msg
    $('loading').hidden = visible && !msg
    $('loading').classList.toggle('countdown', visible)
    this.behind(msg)
    this.showFrame(visible)
    if (visible) battleKeyHint()
    $('game').classList.toggle('combat', visible)
    if (shapeBattle() || document.body.dataset.sharedBattle === '1') {
      sharedHand.update(this.lastFrame, visible && f.count === 0 && !state.scene.ending, ui)
    }
  },
})
// Controls for the warm-up (warmup.js): used by this page alone, and by couch.js through 1P's page.
const warmEngine = {
  open: () => engine.preload(true),
  held: () => engine.held,
  go: () => engine.release(),
  loaded: () => engine.loaded,
  failed: () => engine.failed,
  fighting: () => !!state?.fight,
}
const warm = createWarmup(warmEngine)
// Solo keyboard play of cards: same path as the controller, with the real keys on the cards.
let keyHintFor = null
const keysPlay = () => !couchSeat && !couchHost() && !!state?.fight && !!engine.frame?.classList.contains('active') &&
  !document.documentElement.hasAttribute('data-gamepad') && !document.documentElement.hasAttribute('data-touch')
function battleKeyHint(again) {
  if (!keysPlay() || (!again && keyHintFor === state.fight.id)) return
  keyHintFor = state.fight.id
  engine.pad({ press: {}, hint: 'E / Q / F / R 出牌 · 空格 绝招' })
}
function battleKeyDown(e, k) {
  const key = pad.BATTLE_KEYS[k], nav = { arrowleft: 'left', arrowright: 'right' }[k]
  if (!key && !nav || !keysPlay() || ui.querySelector('dialog[open]')) return false
  e.preventDefault()
  if (e.repeat) return true
  if (document.body.dataset.battle) {
    sharedHand.input(key ? { [key]: true } : {}, nav)
    return true
  }
  battleKeyHint(true)
  engine.pad({ nav, press: key ? { [key]: true } : {}, hint: 'E / Q / F / R 出牌 · 空格 绝招' })
  return true
}
// The normal page reads controllers itself. Couch seats only take what couch.js assigns, or one
// controller would move both players.
let activePad = null, controls = null
function pollPad(now) {
  if (warm.covered) return releasePad()
  if (document.hidden || !document.hasFocus()) return releasePad()
  const all = pad.gamepads()
  if (activePad !== null && !all[activePad]?.connected) releasePad()
  if (activePad === null) {
    const g = all.find(g => g?.connected &&
      (g.buttons.some(b => b.pressed) || Math.hypot(g.axes[0] || 0, g.axes[1] || 0) > 0.32))
    if (!g) return
    activePad = g.index
    // Reeling and the reward card are timed or explicit, so the first press after switching device
    // must count.
    const immediate = field.reelActive() || document.querySelector('#catchReward.show') ||
      state?.fight
    controls = pad.inputState(immediate ? {} : pad.readPad(g).held)
    document.documentElement.dataset.gamepad = 'on'
    field.keysChanged()
  }
  const p = pad.sample(controls, pad.readPad(all[activePad]), now)
  if (p.press.back) toast('左摇杆移动 · A 动作 · B 返回 · X 副键 · Y 手记/接受邀请 · LB 潜行 · RB 换球 · L3 菜单')
  padInput(p)
}
function releasePad() {
  if (activePad === null) return
  activePad = null
  controls = null
  delete document.documentElement.dataset.gamepad
  field.keysChanged()
  if (padWalking) {
    padWalking = false
    stick = null
    if ($('stick')) $('stick').firstChild.style.transform = ''
    steer()
  }
  padSneakOff()
  if (padArenaHint) engine.pad({ press: {} })
  if (padArenaHint) keyHintFor = null
  padArenaHint = ''
  pad.clear()
  padBadges(false)
  padHint('')
}
if (!couchSeat) {
  addEventListener('keydown', releasePad, true)
  addEventListener('pointerdown', () => { releasePad(); pad.clear() }, true) // mouse used: put the cursor of controller and keyboard away
  addEventListener('blur', () => { if (!document.hasFocus()) releasePad() })
  document.addEventListener('visibilitychange', () => { if (document.hidden) releasePad() })
}
let padWalking = false, padSentAt = 0, padArenaHint = '', padSneak = false
// 'primary' / 'chip' are the current keys of the action area (field.actionButton); others are
// button ids.
const padEl = (id) => (id === 'primary' || id === 'chip' ? field.actionButton(id) : $(id))
function tapIf(id, ignorePress = false) {
  const el = padEl(id)
  if (!el || !pad.visible(el)) return false
  if (!ignorePress) el.click()
  return true
}
// Hints in controller mode: key badges on field buttons and a line of help at the bottom of menus.
// Only data attributes change, so a redraw is completed in the next frame. Same order as padField:
// each key goes to the first visible button in the list, and a button already taken gets no second
// badge (X and A can both strike). In the field A is the primary key and X the small secondary one.
// Only Y accepts a friend's invitation and B declines, never A.
const PAD_KEYS = [
  ['A', ['reel', 'primary', 'go', 'ok']],
  ['B', ['declineTrip']],
  ['X', ['reel', 'chip']],
  ['Y', ['joinWild', 'acceptTrip', 'journalQuick']],
  ['LB', ['sneak']],
  ['RB', ['quickBall']],
  ['L3', ['fieldMenu']],
  ['Start', ['cutLine']],
]
let badged = []
function padBadges(on) {
  if (!on && !badged.length) return
  const next = new Map()
  if (on)
    for (const [key, ids] of PAD_KEYS) {
      const el = ids.map(padEl).find(pad.visible)
      if (el && !next.has(el)) next.set(el, key)
    }
  // What A does is also shown above the player's head, so nobody has to look into a corner of a
  // split screen.
  const act = [...next].find(([, key]) => key === 'A')?.[0]
  // Things to do while riding along (fishing, petting) stay on the button only.
  const label = act?.querySelector(':scope > span')
  field.couchPrompt(!act || act.dataset.quiet==='1' ? '' : overhead(pad.keyName('A'), (label || act).textContent, label ? act.querySelector(':scope > small')?.textContent : ''))
  for (const el of badged) if (!next.has(el)) delete el.dataset.pad
  for (const [el, button] of next) {
    const key = pad.keyName(button)
    if (el.dataset.pad !== key) {
      el.dataset.pad = key
      if (getComputedStyle(el).position === 'static') el.style.position = 'relative'
    }
  }
  badged = [...next.keys()]
}
let hintBar = null
function padHint(text) {
  if (!hintBar) {
    hintBar = document.createElement('div')
    hintBar.id = 'padHint'
    document.body.appendChild(hintBar)
  }
  if (hintBar.textContent !== text) hintBar.textContent = text
  if (hintBar.hidden === !!text) hintBar.hidden = !text
}
function padField(p) {
  const e = p.press
  if (field.townActive()) {
    if (e.start && !field.townPlaying()) return void tapIf('fieldMenu')
    if (e.y && tapIf('acceptTrip')) return
    const key = ['a','b','x','y'].find(key => e[key]) || (['left','right'].includes(p.nav) ? p.nav : '')
    if (key) field.townTap(key)
    return
  }
  if (field.reelActive()) {
    if (e.start) tapIf('cutLine')
    else {
      const key = ['a','b','x','y'].find(key => e[key])
      if (key) field.reelTap(key)
    }
    return
  }
  if (e.a) tapIf('reel') || tapIf('primary') || tapIf('go') || tapIf('ok')
  if (e.b) tapIf('declineTrip')
  if (e.x) tapIf('reel') || tapIf('chip')
  if (e.rb) tapIf('quickBall')
  if (e.y) tapIf('joinWild') || tapIf('acceptTrip') || tapIf('journalQuick')
  // Holding LB sneaks. Sneaking is a toggle on the server, so press and release each click once,
  // and only if the player was not sneaking already.
  const sneaking = $('sneak')?.getAttribute('aria-pressed') === 'true'
  if (p.held?.lb && !padSneak && !sneaking && tapIf('sneak')) padSneak = true
  if (!p.held?.lb) padSneakOff()
  if (e.l3 || e.start) tapIf('fieldMenu')
}
function padSneakOff() {
  if (!padSneak) return
  // Regardless of visibility: the button is hidden in rooms and while fishing, but sneaking must
  // still end.
  padSneak = false
  const el = $('sneak')
  if (el) el.click()
  else send('sneak')
}
let menuRoot = null, menuDirty = true
// The field clock and labels can update while a panel is open. Recheck the
// controls only when their structure or availability changes.
const menuChanges = new MutationObserver(records => {
  if (records.some(record => record.type === 'attributes' ||
      [...record.addedNodes, ...record.removedNodes].some(node => node.nodeType === Node.ELEMENT_NODE))) menuDirty = true
})
function watchPadMenu(root) {
  if (root === menuRoot) return
  menuChanges.disconnect()
  menuRoot = root
  menuDirty = true
  if (root) menuChanges.observe(root, {
    subtree: true, childList: true, attributes: true,
    attributeFilter: ['disabled', 'hidden', 'open', 'data-page-hidden'],
  })
}
addEventListener('resize', () => { menuDirty = true })
function padMenu(root, p) {
  watchPadMenu(root)
  if (!menuDirty && !p.nav && !Object.values(p.press).some(Boolean)) return
  menuDirty = false
  const list = pad.candidates(root).filter(el => !el.matches('[data-menu-page]'))
  let cur = pad.marked()
  if (cur && !root.contains(cur)) cur = null
  if (!cur) {
    cur = pad.preferred(list)
    if (cur) pad.mark(cur)
  }
  // With only secondary buttons (such as "back to title" while reconnecting) there is no default
  // focus, to avoid an accidental A; the D-pad selects one.
  if (p.nav && !cur && list[0]) {
    pad.mark((cur = list[0]))
    beep(640, 0.04, 0, 0.04)
  } else if (p.nav && cur) {
    const next = pad.step(list, cur, p.nav)
    if (root.id === 'fieldSheet' && field.scrollGuide(p.nav, next)) beep(640, 0.04, 0, 0.04)
    else if (next) {
      pad.mark(next)
      beep(640, 0.04, 0, 0.04)
    }
  }
  const e = p.press
  const dlg = root.tagName === 'DIALOG' ? root : null
  // No help line in dialogues: A and B are on the buttons (.talkBack and .pad-focus in style.css).
  const talk = root.id === 'storyDialogue' || !!dlg?.querySelector('.storyDialogue')
  const back = (talk && list.find(el => el.matches('.talkBack'))) || list.find(el => /^(返回|关闭|取消)$/.test(el.textContent.trim()) || el.id === 'modes')
  const inFieldMenu = dlg?.id === 'fieldSheet' && field.menuPage()
  // LT / RT turn sub-pages where there are any (team and box, journal), otherwise scroll.
  if ((e.lt || e.rt) && (inFieldMenu && field.turnTab(e.rt ? 1 : -1) || turnPopup(root, e.rt ? 1 : -1))) return beep(640, 0.04, 0, 0.04)
  if (dlg && !inFieldMenu && (e.lb || e.rb) && turnPopup(root, e.rb ? 1 : -1)) return beep(640, 0.04, 0, 0.04)
  if (inFieldMenu && (e.l3 || e.start)) return dlg.close()
  if (inFieldMenu && (e.lb || e.rb)) {
    field.turnMenu(e.rb ? 1 : -1)
    return beep(640, 0.04, 0, 0.04)
  }
  if (inFieldMenu==='team' && (e.x || e.y) && field.crewShortcut(e.x ? 'x' : 'y')) return beep(640, 0.04, 0, 0.04)
  if (inFieldMenu==='wardrobe' && (e.x || e.y)) return tapIf(e.x?'wardrobeLeft':'wardrobeRight')
  if (e.a && dlg?.querySelector('#point') && !list.some(el => el.matches('[data-resolve]')) && advancePopupPage(dlg)) return beep('confirm')
  padBadges(false)
  const k = pad.keyName
  // No help line at the bottom of panels either: the keys are on their buttons.
  if (dlg && !talk) for (const [id, key] of [['closeSheet', 'B'], ['lanClose', 'B'], ['wardrobeLeft', 'X'], ['wardrobeRight', 'Y'], ['bulkRelease', 'X'], ['bulkTwins', 'X'], ['bulkGo', 'Y']]) {
    const el = $(id)
    if (!el || el.dataset.pad === k(key)) continue
    el.dataset.pad = k(key)
    el.style.position = 'relative'
  }
  padHint(list.length && !couchSeat && !talk && !dlg ? '✛ 选择 · A 确认' + (back ? ' · B 返回' : '') : '')
  if (e.a && cur) ((talk && field.talkNext()) || cur).click()
  if (e.b) {
    if (back) back.click()
    // A gym trainee's challenge starts the battle when closed and has no way back, so B does
    // nothing.
    else if (dlg && !dlg.querySelector('#gymGreeting')) dlg.close()
  }

}
function padInput(p) {
  // Couch: a confirm just after the partner paged or closed the dialogue does not count, or it
  // would skip a line or start talking again.
  if (couchSeat && p.press.a && field.talkHeld()) p = { ...p, press: { ...p.press, a: false } }
  if (couchSeat && enabled && Object.values(p.press || {}).some(Boolean) && !soundRunning()) unlockSound()
  if (ceremony.active()) {
    padBadges(false)
    padHint(pad.keyName('A') + ' 继续')
    if (p.press.a || p.press.b) ceremony.confirm()
    return
  }
  if (!state) {
    const root = [...ui.querySelectorAll('dialog[open]')].pop() || ui
    return padMenu(root, p)
  }
  if (p.press.a && state.scene.kind === 'field' && pause.hidden &&
      !ui.querySelector('dialog[open]') && (field.dismissReward(false) || field.titleSkip())) return
  if (!p.held?.lb) padSneakOff()
  if (state.fight && p.press.start && tapIf('retreat')) return
  if (state.fight && (engine.controlOnly || document.body.dataset.sharedBattle === '1' || document.body.dataset.battle)) {
    watchPadMenu(null)
    padBadges(false)
    padHint('')
    if (p.nav || p.press.a || p.press.b || p.press.x || p.press.y || p.press.lb) sharedHand.input(p.press, p.nav)
    return
  }
  if (state.fight && engine.frame?.classList.contains('active')) {
    watchPadMenu(null)
    // In battle Start retreats, A/B/X/Y play cards and LB uses the ultimate.
    padBadges(false)
    padHint('')
    padSneakOff()
    const k = pad.keyName
    const hint = [['A', 'B', 'X', 'Y'].map(k).join('/') + ' 出牌', k('LB') + ' 绝招']
    if (pad.visible($('retreat'))) hint.push(k('Start') + ' 撤退')
    const text = hint.join(' · ')
    const e = p.press
    if (p.nav || e.a || e.b || e.x || e.y || e.lb || text !== padArenaHint) {
      padArenaHint = text
      engine.pad({ nav: p.nav, press: { a: e.a, b: e.b, x: e.x, y: e.y, lb: e.lb }, hint: text })
    }
    return
  }
  padArenaHint = ''
  if(field.storyActive() && pause.hidden){
    if(padWalking){padWalking=false;stick=null}
    // Search only the story box: the closed dialogue card still has buttons with the same ids.
    const next=field.talkNext()
    if(p.press.a && next){ next.click();pad.clear();return }
    return padMenu($('storyDialogue'),p)
  }
  const dlg = [...ui.querySelectorAll('dialog[open]')].pop()
  const free = !dlg && pause.hidden && $('stick') && !state.ready[me]
  if (free) {
    watchPadMenu(null)
    const mag = Math.hypot(p.x, p.y)
    // Quantised to 16 directions. This only updates stick, which steer sends every 88 ms. Starting
    // and stopping are sent at once, at least 120 ms apart, so a jittering stick stays below the
    // server's limit of 45 messages a second.
    let next = null
    if (mag > (padWalking ? 0.22 : 0.32)) {
      const angle = Math.round(Math.atan2(p.y, p.x) / (Math.PI / 8)) * (Math.PI / 8)
      next = [Math.round(Math.cos(angle) * 100) / 100, Math.round(Math.sin(angle) * 100) / 100]
    }
    if (next || padWalking) {
      const started = !!next !== padWalking
      stick = next
      touchDash = false
      padWalking = !!next
      $('stick').firstChild.style.transform = next ? 'translate(' + next[0] * 31 + 'px,' + next[1] * 31 + 'px)' : ''
      const now = performance.now()
      if (started && now - padSentAt >= 120) {
        padSentAt = now
        steer()
      }
    }
    pad.clear()
    padBadges(true)
    padHint('')
    return padField(p)
  }
  if (padWalking) {
    padWalking = false
    stick = null
    steer()
  }
  // The arena is still loading and only "retreat" is on screen: give it no cursor, or repeated
  // presses of A would retreat. Start still does (handled above).
  if (state.fight && !dlg && pause.hidden && pad.candidates(ui).every(el => el.id === 'retreat')) {
    watchPadMenu(null)
    pad.clear()
    padBadges(false)
    padHint('')
    return
  }
  padMenu(dlg || (pause.hidden ? ui : pause), p)
}
field.bindTitles({
  blocked: () => !ws || !pause.hidden || ceremony.active() || warm.covered || !!couchHost()?.covered?.(),
  host: couchHost,
  seat: couchSeat,
})
window.couchApi = {
  info() {
    return {
      code,
      me,
      online: !!ws,
      joined: !!(ws && state),
      refused: !!refused,
      kind: state?.scene.kind || '',
      fight: !!state?.fight,
      fightId: state?.fight?.id || '',
      rendererActive: !!engine.frame?.classList.contains('active'),
      rendererLoaded: engine.loaded,
      controlsOnly: engine.controlOnly,
      controlsAvailable: state?.fight && engine.lastFrame?.id === state.fight.id &&
        (!state.scene.joining || state.scene.coop && engine.lastFrame.state.mode !== '1v1')
        ? !!engine.lastFrame.controls : null,
      hasRenderer: !!engine.frame || !!engine.loading,
      sharedReady: !!(state?.fight && engine.showing === state.fight.id && state.fight.mounted.every(Boolean) && !(intro.id === state.fight.id && intro.busy)),
      sharedMatch: localSharedFight() ? {
        id: state.fight.id, duel: !!state.scene.duel,
      } : null,
      field: state?.scene.kind === 'field' ? field.couchInfo() : null,
      // For swapping halves in the merged view: not while any of these is open, including overlays
      // outside dialogs such as reeling, evolution and rewards.
      menu: field.storyActive() || !!ui.querySelector('dialog[open]') || !pause.hidden || ceremony.active() ||
        !!document.querySelector('#reelGame.show, #townPlay.show, #evoCeremony.open, #catchReward.show, #signCard.show, #haulCard.show'),
    }
  },
  join(room) {
    if (!ws && /^[A-Z2-9]{8}$/.test(room)) connect(room)
  },
  leave() {
    if (!ws && !refused) return
    refused = ''
    reset()
  },
  input(p, usingController) {
    if (typeof usingController === 'boolean' &&
        document.documentElement.hasAttribute('data-gamepad') !== usingController) {
      document.documentElement.toggleAttribute('data-gamepad', usingController)
      hudAt = 0
      menuDirty = true
      field.keysChanged()
    }
    padInput(p)
  },
  // The dialogue being read; if both read the same, the host shows one (talk.js). Not while pause,
  // evolution or others cover it.
  talk: () => (ws && state?.scene.kind === 'field' && pause.hidden && !ceremony.active() ? field.talkInfo() : null),
  talkTogether: picked => field.talkTogether(picked),
  talkGo: stage => field.talkGo(stage),
  talkPartner: (id, cmd) => field.talkPartner(id, cmd),
  talkPress: i => field.talkPress(i),
  // The current Maple Bridge minigame; if both play the same round, the host shows one panel
  // (town_shared.js). Not while pause, evolution or others cover it.
  town: () => (ws && state?.scene.kind === 'field' && !state.fight && pause.hidden && !ceremony.active() ? field.townShared() : null),
  townShare: (on, steer) => field.townShare(on, steer),
  townPress: k => field.townPress(k),
  prewarmBattle: () => engine.preload(),
  warmEngine,
  chooseBattleRenderer: (id, render) => engine.chooseRenderer(id, render),
  arenaCanvas() {
    return engine.frame?.contentDocument?.getElementById('canvas') || null
  },
  // Host mode: where the arena belongs in this page (rectangle and visibility of the placeholder,
  // in viewport coordinates) and what lies above it (countdown, toast, dialogs). The host cuts
  // holes for those, so they stay visible and clickable. null without an arena.
  arenaSlot() {
    const slot = engine.slot
    if (!slot) return null
    // Measuring forces a reflow and the host asks every frame: measure again only on a change, or
    // every 100 ms in battle and 250 ms otherwise (like hud()).
    const at = performance.now(), key = slot.className + '|' + (document.body.dataset.sharedBattle || '') + (document.body.dataset.battle || '')
    if (slotCache && slotCache.key === key && at - slotCache.at < (slotCache.active ? 100 : 250)) return slotCache.out
    const r = slot.getBoundingClientRect(), css = getComputedStyle(slot), active = slot.classList.contains('active')
    const holes = [], taken = []
    // The arena covers this page, so everything above it needs a hole: cards, toast, pause and save
    // icon under #ui, and open dialogs outside the cards. Children of an element already cut are
    // skipped, since overlapping holes cancel out under evenodd.
    if (active) for (const el of document.querySelectorAll('#ui > :not([hidden]), #toast:not([hidden]), #pause:not([hidden]), #saveFlash.show, dialog[open]')) {
      // the hand and the opponents' column are outside the arena
      if (el === sharedHand.root || el === sharedHand.info || taken.some(t => t.contains(el))) continue
      const b = el.getBoundingClientRect()
      if (!b.width || !b.height || b.right <= r.left || b.left >= r.right || b.bottom <= r.top || b.top >= r.bottom) continue
      const look = getComputedStyle(el)
      if (look.display === 'none' || look.visibility === 'hidden') continue
      taken.push(el)
      holes.push([b.left, b.top, b.width, b.height, parseFloat(look.borderTopLeftRadius) || 0])
    }
    const out = { rect: [r.left, r.top, r.width, r.height], visible: css.visibility === 'visible', opacity: css.opacity, active, holes, crop: !!document.body.dataset.battle }
    slotCache = { key, at, active, out }
    return out
  },
  mixAudio: () => engine.mixAudio(),
  sharedBattleLayout(on) {
    const value = on ? '1' : ''
    if (document.body.dataset.sharedBattle !== value) {
      document.body.dataset.sharedBattle = value
      engine.frame?.contentWindow?.arenaSharedAudio?.(on)
      if (!on && !engine.controlOnly) sharedHand.clear()
      engine.update()
    }
  },
  soundState: () => ({ enabled, battle: battleMusic() }),
  setSound: (on) => setMusic(on, true),
  sharedBattle(track) {
    if (otherBattleMusic === track) return
    otherBattleMusic = track
    music()
  },
  // In a merged view the upper layer leaves holes for the buttons of the lower one; these are the
  // visible buttons here (CSS pixels).
  hud() {
    // Measured at most every 250 ms: getBoundingClientRect / getComputedStyle force a reflow.
    const at = performance.now()
    if (at - hudAt < 250) return hudCache
    hudAt = at
    const out = (hudCache = [])
    for (const el of document.querySelectorAll('#ui button, #ui .stick, #fieldMoney, #wildFocus, #ui dialog[open], #toast, #requestBar, #nav button, #padHint, #episodeCard, #mapTag, #townPlay.show, #townBar.show')) {
      if (el.closest('dialog[open]') && el.tagName !== 'DIALOG') continue
      // disabled buttons are visible too
      if (el.hidden || el.closest('[hidden]') || getComputedStyle(el).visibility === 'hidden') continue
      const r = el.getBoundingClientRect()
      if (r.width && r.height) out.push([r.left, r.top, r.width, r.height])
    }
    return out
  },
  camera(c) {
    field.couchCamera(c)
  },
  // For the host picture: this seat's latest state (at is when it arrived, comparable across pages)
  // and what only this page knows. world: this page shows the field in this frame (in the field,
  // not in a battle or the battle not covering it yet); the host draws only such seats.
  seatState() {
    if (!state || !ws) return null
    return { state, me, code, at: stateAt, world: fieldWorld(), ...field.drawInfo() }
  },
  // The host passes {view, pos, z} every frame: this seat's camera (z is its region; view is null
  // until the region is ready) and interpolated positions. null means the host no longer draws this
  // seat and this page does.
  view(cam) {
    if (!cam) {
      hostedAt = 0
      excluded = fieldWorld()
      return
    }
    excluded = false
    hostedAt = performance.now()
    world.hostView(cam.view, cam.pos, cam.z)
  },
  half(side) {
    if (side) {
      if (document.body.dataset.half !== side) {
        document.body.dataset.half = side
        // after swapping halves the holes must follow at once, without waiting for the 250 ms cache
        // of hud()
        hudAt = 0
      }
    } else if (document.body.hasAttribute('data-half')) {
      delete document.body.dataset.half
    }
  },
}
async function boot() {
  try {
    const data = await (await fetch('./info.json')).json()
    roomUrl = data.roomUrl || ''
    clientBuild = data.build || ''
    lanOrigin = data.lanOrigin || ''
    if (data.direct && !lanOrigin) {
      try {
        roomRoute = (await import('./direct.js')).roomRoute
      } catch {
        // The regular connection works even without the optional LAN transport.
      }
    }
    outdoorCount = data.field?.zones?.length ?? outdoorCount
    zoneLooks = data.field?.looks || []
    zoneMusic = zoneLooks.map(look => look.music)
    regionIds = data.field?.regionIds || []
    partners = data.partners
    trainerNames = data.field?.trainerNames || []
    loadDiscoveries()
    await art.init(data)
    if (couchSeat === 2) $('sound').hidden = true
    // The remembered music switch; browsers stay silent until the first click or key (see the
    // unlock below). Seat 2 plays no music and ignores its stored switch, or the mp3s would play
    // twice.
    if (couchSeat !== 2 && safeGet('prologue.music') === '1') setMusic(true)
  } catch {
    panel('<p>素材加载中断</p>' + btn('reload', '重新载入'))
    on('reload', () => location.reload())
    return
  }
  draw()
  const room = location.hash.slice(1).toUpperCase()
  if (/^[A-Z2-9]{8}$/.test(room)) connect(room)
  else {
    home()
    // A couch save chosen on the title page: 1P continues it once the couch page is open. The
    // parameter is removed only after entering the room (or being refused), so a page reloading for
    // a new build does not lose it.
    const id = couchSeat === 1 && parent !== window ? new URL(parent.location.href).searchParams.get('resume') || '' : ''
    if (CODE.test(id)) connect(id)
  }
}
boot()
window.addEventListener('hashchange', () => {
  const room = location.hash.slice(1).toUpperCase()
  if (!ws && /^[A-Z2-9]{8}$/.test(room)) connect(room)
})

// Browsers need a user action before playing sound: unlock at the first click or key.
for (const type of ['pointerdown', 'keydown']) addEventListener(type, () => {
  if (!enabled) return
  engine.mixAudio()
  if (!soundRunning()) unlockSound()
}, {capture: true})
