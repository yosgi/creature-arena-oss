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
// 构建号握手：服务端是新版、这页是旧代码时自己刷新（build.js、build_id.py）。
import * as build from './build.js'
import { albumMark } from './mounts.js'
// 电视模式：?tv=1 强制开启，?tv=0 强制关闭；其次看设置里记住的「开 / 关」；
// 都没有时在「接了手柄 + 窗口 ≥ 1600px + 粗指针或无指针」时自动开启。
// 同屏 iframe 跟随父页面（iframe 只有半屏宽，不能自己按宽度判断）。电脑接电视时浏览器常报精细指针，那种情况用 ?tv=1 或设置里选「开」。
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
// 同屏双人：couch.html 把两个本页放进同源 iframe，?couch=1 / ?couch=2 各占一个座位。
const couchSeat = Number(new URL(location.href).searchParams.get('couch')) || 0
const couchHost = () => (couchSeat && window.parent !== window ? window.parent.couchHost : null)
if (couchSeat) document.documentElement.dataset.couch = couchSeat
// 同屏主机画面（couch.html 默认，?core=0 关）：主机一块画布画两人的野外，本页只管连线、界面和声音。
// 主机在时（couchHost().core），落点圈、传送淡入、投球特效交给主机按本座位画；主机每帧交回镜头（couchApi.view）。
const coreHost = () => couchHost()?.core || null
let hostedAt = 0, hosted = false, stateAt = 0
// 本页这一帧会不会画野外（野外场景，没在对战，或对战画面还没盖上来）；主机只画这样的座位。
const fieldWorld = () => !!(state && ws && state.scene.kind === 'field' &&
  (!state.fight || (!engine.controlOnly && !engine.frame?.classList.contains('active'))))
// excluded：主机看到本页要画野外、却明说不画（两边房间不同）；worldSince：本页刚开始要画野外的时刻。
// 刚进野外那一帧主机可能还没交镜头（iframe 的 rAF 先于主页面跑），先等它 250 ms，免得本页先画一帧、开始建地形块。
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
  // 这页代码的构建号（info.json 的 build）；stale：发现自己是旧版以后不再处理任何游戏数据。
  clientBuild = '',
  stale = false
// mode：标题页选的模式（只有单人要改准备页）；refused：2P 上次被房间拒绝的原因。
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
// 野外区域数：运行时下标小于它的是野外，其余是室内（regions.py 按表生成）。
let outdoorCount = 12
// 每片野外的音乐属性（{family, variant}），由服务端的区域外观下发。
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
// 不带座位前缀：标题页要看 2P 座位有没有留过钥匙。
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

// 音效和野外配乐都由 audio.js 用 Web Audio 实时合成。同屏 2P 只放音效，配乐交给 1P，免得两份叠在一起。
const audio = createAudio({ role: couchSeat === 2 ? 'secondary' : 'primary', stereo: !!couchSeat, prefix: storePrefix + 'summer.audio.' })
if (new URL(location.href).searchParams.has('debug')) window.__audio = audio
const playMusic = musicPlayer(audio)
// 同屏主机模式（couch.html 默认）：声音由主机页一份放（couchHost().sound），本页不建 AudioContext，
// 音效、配乐、开关、解锁都带上座位交过去；本页的 audio 只记音量设置。?core=0 时没有，本页自己放。
const hostSound = () => couchHost()?.sound || null
const soundRunning = () => (hostSound() ? hostSound().state() : audio.stats().state) === 'running'
function unlockSound() {
  const h = hostSound()
  return (h ? h.unlock() : audio.unlock()).then(() => engine.mixAudio())
}
// beep('caught') 放命名音效；旧的 beep(频率, 时长, 延迟) 映射成音高不同的 ui 提示音。
function beep(hz = 580, sec = 0.1, delay = 0, opts) {
  if (!enabled) return
  const o = typeof hz === 'string' ? { delay, ...(opts || {}) } : { delay, pitch: Math.round(12 * Math.log2(hz / 580)) }
  const cue = typeof hz === 'string' ? hz : 'ui', h = hostSound()
  return h ? h.play(couchSeat, cue, o, audio.getVolumes()) : audio.play(cue, o)
}
// 野外、室内、钓鱼、野战和野战结算用合成配乐；序章剧情和道馆仍放原来的 mp3。
function fieldScene() {
  const k = state?.scene.kind
  if (!state || !['field', 'wildResult'].includes(k)) return null
  if (k === 'wildResult') return { mode: 'result' }
  const s = state.scene, region = state.players[me]?.region ?? 9
  const night = Math.abs((s.minutes ?? 720) / 60 - 12) > 5
  const sky = s.trip?.sky || '晴'
  // 雪地里下的是雪，没有雨声；洞里和屋里听见的是闷在外面的雨和雷。
  const land = zoneLooks[region] || {}, snow = land.particles === 'snow'
  const rain = sky === '雷雨' ? snow ? false : 'storm' : !snow && !['晴', '薄雾'].includes(sky)
  const near = !!s.trip?.spots?.some(p => p.id === 'raikou')
  if (s.lines?.[me]) return { mode: 'fishing', region, night, rain }
  // 第五章：基地出事后研究所一带换成极简配乐，峡谷下雷雨时加雷雨鼓（audio.chapterMusic）。
  const special = chapterMusic(zoneMusic[region], regionIds[region], s.trip?.chapter5, sky)
  const town = townSound(regionIds[region], state.players[me]?.pos)
  if (town?.music) return { mode: 'field', region, night: false, rain, muffled: true, ...town }
  if (region >= outdoorCount) return special ? { mode: 'field', region, night, rain, muffled: true, music: special } : { mode: 'indoor', region, rain }
  // 赤岩谷的旧村子：自己的曲子和声床，没有雨声，也不分昼夜。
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
  // 主机模式下 2P 不碰配乐（主机那一份放的是 1P 的）。
  if (couchSeat === 2) {
    if (!hostSound()) playMusic({})
    return
  }
  const h = hostSound(), apply = m => (h ? h.music(m, audio.getVolumes()) : playMusic(m))
  const tracks = [battleMusic(), otherBattleMusic]
  const sharedBattle = couchSeat ? (tracks.includes('battle_hard') ? 'battle_hard' : tracks.find(Boolean)) : ''
  const current = sharedBattle || 'menu'
  if (!enabled) return apply({})
  // 战斗引擎负责原有的战斗配乐。网页探索音乐在进入战斗后停止。
  // 进首领 / 道馆 / 传说战的那一包放一声开场短音（同一场只放一次）。
  const sting = battleMusic() && fightSting(state)
  if (sting) beep(sting.cue, 0, 0, sting)
  if (!couchSeat && battleMusic()) return apply({ reset: true })
  // 2P 在打、1P 在野外时放战斗曲，但剧情状态照记，免得 1P 接着开战时漏掉开场音。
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
// ---- 记住的设置 ----
// 音乐开关、音量、一直跑、电视模式都写进 localStorage，同屏时按座位分开存（storePrefix）。
// 电视模式是整块屏幕的事：单独打开时存 prologue.tv，同屏两座位共用父页面的 couch.prologue.tv。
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
// 跑步已去掉（玩家觉得多余、别扭）：界面上没有「跑」按钮和「一直跑」设置，Shift、左摇杆、摇杆推到底都不再加速。
// 以前存档里开着「一直跑」的，进野外时关掉一次。服务端的 run 字段保留，老客户端照样能连。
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
  // 贴在右上角按钮条的左边，不挡下面的互动按钮。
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
  // 开着面板时，普通层会被对话框盖住，提示就白说了：临时放到顶层（popover），收起时撤掉。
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
// 整个同屏页换成单人页，用网址里的房间号继续。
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
  // 用自己的小窗问：浏览器自带的确认框手柄按不到，有的应用窗口里也不会弹出来。
  if (ui.querySelector('#leaveYes')) return
  const dlg = openPanel('<h3>返回标题？</h3>' + btn('leaveYes', '确认离开'))
  on('leaveYes', () => { dlg.close(); $('lobbyBack') ? leaveSetup() : reset() })
  const stay = $('lanClose')
  if (document.documentElement.hasAttribute('data-gamepad')) pad.mark(stay)
  else stay.focus()
}
// 从准备页退回标题。这份冒险还没开始，不该占着「继续冒险」。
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
// 手机上两个人挤不下一块屏幕，不给同屏双人。
function canCouch() {
  return !(matchMedia('(pointer: coarse)').matches && Math.min(innerWidth, innerHeight) < 700)
}
// 同屏双人的存档要回到同屏页，2P 才能一起进来。
function resume(id) {
  if (!couchSeat && canCouch() && saveMode(id, rawGet) === 'couch') location.assign(pageUrl('./couch.html', location.search, { resume: id }))
  else connect(id)
}
function friendsMenu() {
  // Mac 应用里的本机冒险只有这台电脑连得上，和远处的好友玩要走线上。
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
// sessionStorage 在隐私模式、沙箱 iframe 里可能整个用不了：拿不到就当没有（最多多刷新几次，不会卡住）。
function session() {
  try { return window.sessionStorage } catch { return null }
}
// 这页是旧代码：断开房间、不再处理游戏数据，提示后刷新（同屏双人刷整页）。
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
        // 另一个位置在别人手里：是联机存档，选模式页的「继续冒险」会直接用联机页打开它。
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
      // 选了单人、还没出发就刷新或离开：回来仍是单人准备页。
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
      // 新开的房间先记下原来的「继续冒险」是哪份：还没出发就退回去时要换回来。
      if (!id) fresh = { code, last: safeGet('summer.last') || '' }
      else if (fresh?.code !== code) fresh = null // 准备页里断线重连的仍算新开的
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
    // 单人存档的第二个位置是 AI 同伴，2P 永远进不来：直接换到单人页继续这份存档。
    if (couchSeat && data.solo) return leaveCouch()
    let old = state
    state = data
    stateAt = performance.timeOrigin + performance.now()
    syncBook(state)
    syncRun()
    // 关键时刻（收服、进出门）存完档，右上角闪一下存档图标。
    if (old && typeof old.saveTick === 'number' && state.saveTick > old.saveTick) flashSave()
    if (state.scene.kind === 'field') {
      if(state.saved && (!old?.saved || old.scene.kind!=='field')){
        const records=(safeGet('wild.saves')||'').split(',').filter(k=>k && k!==code)
        remember('wild.saves',[code,...records].slice(0,20).join(','))
        // 同屏不记：2P 进去过就有钥匙（saveMode）。只从同屏页打开过、2P 没进去的联机存档不能算同屏（评审 B1）。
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
    // 预热（或上一场）载入失败的战场留着失败的 iframe，preload 会直接跳过：新一场开局时丢掉它重新载入。
    if (state.fight && !old?.fight && engine.failed && !engine.loaded) engine.releaseRenderer()
    if (state.fight && (!couchSeat || !localSharedFight() || engine.roleId === state.fight.id && !engine.controlOnly)) engine.preload()
    if (state.fight) engine.sync(data)
    // 单人网页（不是同屏座位，同屏由 couch.js 预热）：进冒险就预热战场，第一场对战不用现等引擎（见 warmup.js）。
    // 预热好的战场在对战外每秒只跑 4 帧（battle.html）。手机等粗指针设备不预热，省内存和流量。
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
        // 还在野外走着，只是剧情往前动了一下（机关打通、手记多一条）：按住的方向照旧，人不停步。
        // 触屏摇杆跟着页面重画换了新的，要重新按；walking 留着，下一拍会把停步发出去。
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
    } else if (state.scene.kind === 'field') music() // 剧情点开关不一定改 rev：每个野外包都报一次剧情情绪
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
  // 随机名字跟随所选形象；手动输入与从存档恢复的名字保留。
  if (!nick && !nickEdited) {
    nick = p.name || randomTrainerName(look)
    nickEdited = !!p.name
  }
  if (r[me]) {
    look = p.look
    nick = p.name
  }
  // 从标题页选了单人冒险：不谈邀请和准备，选好训练家就出发。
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
      // 选错了模式能退回去；手柄按 B 也是它。同屏由 1P 退，2P 跟着走。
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
// 播这一次结算里还没看过的进化：结算画面、电脑箱放生以后都用它。
function evolutions(result) {
  const queue = ceremony.pendingEvolutions(result, ceremoniesSeen)
  if (!queue.length) return Promise.resolve()
  ceremoniesSeen.add(result.id)
  return ceremony.playAll(queue, { name: field.formName, reduced: reducedMotion(), beep,
    paint: (c, k) => field.showPortrait(c, k, art.portrait), load: keys => art.loadWild(keys) })
}
function growthRows(a) {
  // 旧服务端没有 growth：用 before/after 拼出领队一行。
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
  // 胜负先用大横幅说清楚：没有徽章的首领（精英、传说、馆员、复赛）以前和落败长得一样，只有标题里两个小字不同。
  const verdict={victory:['胜利！','★'],caught:['收服成功！','★'],loss:['落败','✕'],draw:['平手','＝'],repelled:['击退！','≈']}[result]
  const badge=a.badge || (result==='victory' ? / · 获得([^·]+徽章)$/.exec(title)?.[1] : '')
  const loot=[a.coins?'金币 +'+a.coins:'',a.refill?'补给 +1 球':'',a.wallet!=null?'余额 '+a.wallet+' 金币':''].filter(Boolean).join('　')
  const rows=growthRows(a)
  const key=a.id||JSON.stringify([a.key,a.before?.xp,a.after?.xp,result])
  const pending=()=>ceremony.pendingEvolutions({id:key,growth:rows},ceremoniesSeen)
  // 同一份结算重绘（重连、版本号变了）：不重播经验条，直接显示结果。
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
  // 横幅已经写了胜负，标题里的「 · 胜利」就不再重复；徽章单独有框。
  ui.querySelector('.battle-result h3').textContent=(badge ? title.replace(/ · 获得[^·]+徽章$/,'') : title).replace(/ · (胜利|落败|平手|击退)(?= · |$)/,'')
  if (badge) ui.querySelector('.badge-award strong').textContent=badge
  const lines=rows.map(r=>ceremony.rowLines(r,field.formName))
  function icons() {
    if (state?.scene.kind!=='wildResult') return
    // 进化仪式播完之前先显示旧形态，留个悬念。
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
    // 一只一只来：经验条从之前走到之后，升级时先走满再从头走，配一声升级音。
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
  // 结算刚盖上来时，手上还在连按出牌的那一下不算，免得没看清就关掉。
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
// 战斗过场（battle_intro.js）。同屏时每个座位放自己的；两人同时进共同挑战时左右拼成一幅：左边两只伙伴，右边对手。
const intro = createIntro({ root: $('game'), onReveal: () => engine.update(), reduced: () => reducedMotion(),
  since: step => couchHost()?.introClock?.(step) || 0 })
let fieldMinutes = 720, introKey = ''
addEventListener('resize', () => intro.resize($('game').clientWidth, $('game').clientHeight))
function startIntro(a) {
  const id = state.fight?.id
  // 重连、重画界面时战场已经在放，或这一场的过场已经开始了：不再放。
  if (!id || intro.id === id || engine.frame?.classList.contains('active')) return
  const mine = state.players[me], other = state.players[1 - me], together = !!(a.coop || a.joining)
  // 另一半真的由另一个座位在放时才拼成一幅，否则会缺掉对手那半边。
  const side = couchSeat && a.trial && a.coop && !a.joining && !a.duel && !state.solo && couchHost()?.paired?.() ? (couchSeat === 1 ? 'left' : 'right') : ''
  const pals = side ? state.players : together && other ? [mine, other] : [mine]
  const foeKey = a.key
  const cast = () => [pals.map(p => ({ sheet: art.walkStrip(world.ids[p.lead], 6, 'Walk', p.shiny) })),
    { sheet: art.walkStrip(world.ids[foeKey], 2, 'Idle') }]
  const [team, foe] = cast()
  // 同屏的合屏切分屏要到下一帧才换版，先按半屏算好大小。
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
// 战场是竖的，宽屏两边会空出一大片：铺上开打那一刻的野外画面，缩得很小再放大就是虚的，不用每帧算模糊。
function battleBackdrop() {
  const game = $('game'), old = game.querySelector('#battleBackdrop'), id = String(state.fight?.id ?? '')
  if (localSharedFight()) return old?.remove()
  // 同一场里界面会重画（版本号变了、重连），那时野外画布已经清空：留着开打时的那张。
  if (old && id && old.dataset.fight === id) return
  const shot = fieldShot(true)
  // 取到空画面也留着上一张，总比一片空白好。
  if (!shot || !shot.getContext('2d').getImageData(shot.width >> 1, shot.height >> 1, 1, 1).data[3]) return
  old?.remove()
  const box = document.createElement('canvas'), small = document.createElement('canvas')
  box.id = 'battleBackdrop'; box.dataset.fight = id
  small.width = 40; small.height = Math.max(1, Math.round(40 * shot.height / shot.width))
  box.width = 320; box.height = small.height * 8
  const s = small.getContext('2d'), c = box.getContext('2d')
  s.imageSmoothingQuality = c.imageSmoothingQuality = 'high'
  // 一次缩到底会漏掉大半像素（闪点），分两步缩。
  c.drawImage(shot, 0, 0, box.width, box.height)
  s.drawImage(box, 0, 0, small.width, small.height)
  // 一倍一倍地放大比一次放到底柔和，看不出方格。
  c.drawImage(small, 0, 0, box.width, box.height)  // 模糊的边缘是半透明的，底下别留清楚的原图
  let from = small
  for (let n = 2; n <= 8; n *= 2) {
    const step = n === 8 ? box : document.createElement('canvas')
    if (n < 8) { step.width = small.width * n; step.height = small.height * n }
    const g = step.getContext('2d')
    g.imageSmoothingQuality = 'high'
    g.filter = 'blur(' + n / 2 + 'px)'  // 老 WebKit 没有 filter，忽略也只是没那么虚
    g.drawImage(from, 0, 0, step.width, step.height)
    g.filter = 'none'
    from = step
  }
  // 压暗，越靠中间越暗，眼睛留在战场上。
  const shade = c.createRadialGradient(box.width / 2, box.height / 2, box.height * .3, box.width / 2, box.height / 2, box.width * .56)
  shade.addColorStop(0, '#0e2229f2'); shade.addColorStop(1, '#0e222999')
  c.fillStyle = shade
  c.fillRect(0, 0, box.width, box.height)
  game.insertBefore(box, $('world').nextSibling)
}
// 开场那一刻的野外画面：主机在画就取主机画布上自己那一半，否则取本页画布。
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
// 战场可以露出来了吗：过场收尾（对手跳出来、精灵球合上）放完才行。没有过场时直接可以。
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
  // 合屏时两边正换成三栏，圆钮会单独悬在空底上。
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
    // 触屏：摇杆推到底就自动跑。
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
// 屏幕摇杆只给真的在用触屏的人：电脑上默认不画（style.css 的 data-touch）。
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
// 键盘在菜单、面板和标题页里和手柄一样用：方向键或 WASD 挪光标，E（或回车、空格）确认，Q / E 换菜单页，Esc 返回。
// 返回 true 表示这个键用掉了。站在野外、没开面板时不管（方向键走路）。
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
  // 光标正停在按钮上：回车和空格交给浏览器自己点。
  if (k !== 'e' && cur) return false
  if (e.repeat) return true
  const next = field.talkNext()
  if (next) next.click()
  else if (cur) cur.click()
  else if (dialog || !$('ok')) {
    // 还没有光标：先亮出来，下一下才算确认。
    const first = pad.preferred(list)
    if (first) pad.mark(first)
  } else return false
  return true
}
window.onkeydown = (e) => {
  // 分屏的键一律先交给主机分给两个人。进化画面的「继续」会把焦点抢进这一页，
  // 先看进化的话，两个人的键都会被吞掉，永远关不掉。
  if (couchHost() && e.target.tagName !== 'INPUT') return couchHost().key(e, true)
  if (ceremony.active()) {
    // 进化仪式：确认键先揭晓，再继续；其它键都不漏给野外。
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
  // 得到伙伴的大卡片先看完，对话再接着（样式里卡片在的时候对话先藏着，和手柄的顺序一样）。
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
  // 枫桥镇的小活动和小火车：E / 空格 = A，F = X，Y = Y，Esc / Q = B；方向键照常当摇杆。
  // 好友的邀请只等三十几秒，这时候 Y 先用来接受。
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
    // 再按一次同一个键（或 L）收起；菜单开着时按别的键直接翻到那一页。
    if (page && (k === 'l' || page === MENU_KEYS[k])) {
      $('fieldSheet').close()
      return
    }
    if ((page || !ui.querySelector('dialog[open]')) && !$('fieldMenu').disabled) {
      field.openMenu(MENU_KEYS[k])
      return
    }
  }
  // 野外的单一动作键：E 或空格做主键上的事，F 做小副键上的事。钓鱼时 E / 空格负责提竿。
  // 好友的邀请只认 Y（或点邀请条），免得按空格投球时误接了邀请。
  if ((k === 'e' || k === ' ' || k === 'f' || k === 'y') && $('actionDock') && !ui.querySelector('dialog[open]')) {
    e.preventDefault()
    if (e.repeat) return
    if (k === 'y') tapIf('joinWild') || tapIf('acceptTrip') || tapIf('journalQuick')
    else if (k !== 'f' && !$('reel').hidden) $('reel').click()
    else field.actionButton(k === 'f' ? 'chip' : 'primary')?.click()
    return
  }
  // 潜行和换球也有键，不用伸手去拿鼠标。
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
  // 野外每帧都画（一帧约 1 ms），站着不动时野生伙伴、水面也一样顺；低画质才降到 30 帧。
  const low = field.fx.quality === 'low'
  const gap = state?.scene.kind === 'field' ? (low ? 30 : 0) : 30
  // 主机在画本座位的野外：本页不画（不建地形块和精灵），页面透明露出主机画布。主机 250 ms 没交镜头就自己画。
  const wantWorld = !!couchSeat && fieldWorld(), at = performance.now()
  if (wantWorld && !wasWorld) worldSince = at
  wasWorld = wantWorld
  const host = !!couchSeat && !!coreHost() && (at - hostedAt < 250 || (wantWorld && !excluded && at - worldSince < 250))
  if (host !== hosted) {
    hosted = host
    document.documentElement.toggleAttribute('data-hosted', host)
    // 本页画布上留着交给主机之前画的画面（大厅、选伙伴），清掉；之后不再画，直到主机不画了。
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
    // 喂给 fx 的是这一帧自己画了多久，不是两帧间隔：60 Hz 屏幕的间隔本来就有 16.7 ms，
    // 偶尔一次卡顿（换区烘焙、GC）也不该把整局降到 low。持续超过 20 ms 才降，低于 9 ms 再升回来。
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
    // 转成竖屏：牌改由战场画布自己画，网页这一份要收走，不然停在画面上挡着（评审 R5-24）。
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
// 主机画面下战场在主页面里，本页刷新或关掉不会带走它：离开时交还主机，免得留一个没主人的战场一直跑（评审 N1）。
addEventListener('pagehide', () => {
  if (engine.slot || engine.frame) try { arenaHost()?.close(couchSeat, engine.frame) } catch {}
})
// 同屏主机模式：战场 iframe 由主机页开、主机页按本页的占位（.engine.slot，和以前战场一样的 CSS）摆位置；
// 本页照样经 frame.contentWindow 推战况帧、读手柄、调声音，战场的回调也照样回到这个 engine。?core=0 时没有。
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
  // hold：下载编译完先停在最后一步前（见 warmup.js），等 release 放行；真要开打时不带 hold 再调一次就会放行。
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
    clearTimeout(this.deadline) // 停着等的时间不算载入超时，放行后重新计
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
        // 主机的座位外壳还没载好时等一下；等的时候被放掉（只控制、出错重开）就不要了。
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
  // 战场 iframe 和占位一起去掉（主机开的交回主机关）。
  dropFrame() {
    if (this.slot) arenaHost()?.close(couchSeat, this.frame)
    else this.frame?.remove()
    this.slot?.remove()
    this.slot = null
    this.frame = null
  },
  // 显示 / 收起战场：占位跟着一起换，主机按占位摆。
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
    // 点过战场之后焦点留在战场窗口里：按键照样转给这一页，不然打完回到地图也走不动。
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
  // 过场放着的时候文字卡片藏在后面（仍留在页面上：读屏能读到，战场也靠它保持可见、继续渲染）；载入失败时照常显示。
  behind(msg = '') {
    $('loading').classList.toggle('behind', intro.busy && !this.failed)
    // 同屏时另一位就坐在旁边，不用说「等好友」。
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
    // 一定要是布尔值：共同挑战的 scene 没有 joining，算出 undefined 时 classList.toggle 会把战场来回翻开又藏起。
    const up = !!(f.id === this.showing && (f.mounted.every(Boolean) || (state.scene.joining && this.frame?.classList.contains('active'))))
    // 旧路径（core=0）合屏时战场只留 1px 给主页面拷贝，不能放揭幕动画，否则会盖过那条裁剪、从手牌后面露出来。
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
// 预热用的开关（warmup.js）：单人由本页用，同屏由 couch.js 拿 1P 的来用。
const warmEngine = {
  open: () => engine.preload(true),
  held: () => engine.held,
  go: () => engine.release(),
  loaded: () => engine.loaded,
  failed: () => engine.failed,
  fighting: () => !!state?.fight,
}
const warm = createWarmup(warmEngine)
// 单人用键盘出牌：和手柄走同一条路，牌面标出真正的键。触屏和手柄不受影响。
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
// 普通网页自己读手柄。同屏座位只收 couch.js 分配的输入，避免一只手柄控制两人。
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
    // 收线和收服确认是限时/明确的操作，切换输入设备时第一下也要响应。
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
  addEventListener('pointerdown', () => { releasePad(); pad.clear() }, true) // 换成鼠标：收起手柄、键盘的光标
  addEventListener('blur', () => { if (!document.hasFocus()) releasePad() })
  document.addEventListener('visibilitychange', () => { if (document.hidden) releasePad() })
}
let padWalking = false, padSentAt = 0, padArenaHint = '', padSneak = false
// 'primary' / 'chip' 是右下角动作区当前的主键和副键（field.actionButton），其余是按钮 id。
const padEl = (id) => (id === 'primary' || id === 'chip' ? field.actionButton(id) : $(id))
function tapIf(id, ignorePress = false) {
  const el = padEl(id)
  if (!el || !pad.visible(el)) return false
  if (!ignorePress) el.click()
  return true
}
// 手柄模式的按键提示：野外按钮挂键位角标，菜单底部挂一行操作说明。只改 data 属性，界面重绘后下一帧自动补上。
// 顺序和 padField 一致：同一个键按列表找第一个看得见的按钮；那个按钮已被别的键占了就不再标（比如 X 和 A 都能提竿）。
// 野外只剩一个动作键：A 是主键（对话、查看、进门、挑战、投球……），X 是小副键。
// 好友的邀请只认 Y 接受、B 婉拒，A 永远不会误接邀请。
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
  // A 要做的事同时写在自己头顶，分屏时不用把视线移到角落。
  const act = [...next].find(([, key]) => key === 'A')?.[0]
  // 骑在背上发呆时能做的（钓鱼、摸摸）只留在按钮上，不一直挂在头顶。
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
  // 按住 LB 潜行，松开站起来。潜行键在服务端是开关，所以按下和松开各点一次，只在本来没潜行时接管。
  const sneaking = $('sneak')?.getAttribute('aria-pressed') === 'true'
  if (p.held?.lb && !padSneak && !sneaking && tapIf('sneak')) padSneak = true
  if (!p.held?.lb) padSneakOff()
  if (e.l3 || e.start) tapIf('fieldMenu')
}
function padSneakOff() {
  if (!padSneak) return
  // 不看按钮是否可见：进屋或钓鱼时潜行键被藏起来，也必须把潜行关掉。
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
  // 只剩次要按钮（如重连时的「返回标题」）时不给默认焦点，免得误按 A；按十字键才选中。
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
  // 对话里不挂操作说明：A、B 直接标在按钮上（style.css 的 .talkBack 和 .pad-focus）。
  const talk = root.id === 'storyDialogue' || !!dlg?.querySelector('.storyDialogue')
  const back = (talk && list.find(el => el.matches('.talkBack'))) || list.find(el => /^(返回|关闭|取消)$/.test(el.textContent.trim()) || el.id === 'modes')
  const inFieldMenu = dlg?.id === 'fieldSheet' && field.menuPage()
  // LT / RT：有小分页的（队伍和电脑箱、手记）换小分页，别的翻内容。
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
  // 面板底下不写操作说明，位置留给内容：返回、换页、旋转的键都标在各自的按钮上。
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
    // 道馆学徒的约战问候一收起就开打，没有返回可按，B 不管用。
    else if (dlg && !dlg.querySelector('#gymGreeting')) dlg.close()
  }

}
function padInput(p) {
  // 同屏双人：对话刚被对方翻页或收起，这边晚了一点的确认键不算，免得跳过一句或又搭上话。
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
    // 战斗中 Start 触发撤退；A/B/X/Y 出牌，LB 释放绝招。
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
    // 只找剧情栏里的：和居民聊完，关掉的对话卡里还留着同名按钮，按到它选项就没反应。
    const next=field.talkNext()
    if(p.press.a && next){ next.click();pad.clear();return }
    return padMenu($('storyDialogue'),p)
  }
  const dlg = [...ui.querySelectorAll('dialog[open]')].pop()
  const free = !dlg && pause.hidden && $('stick') && !state.ready[me]
  if (free) {
    watchPadMenu(null)
    const mag = Math.hypot(p.x, p.y)
    // 量化到 16 个方向。方向只更新 stick，由每 88ms 一次的 steer 发出；只有起步和停下立刻发送，
    // 且两次立即发送至少隔 120ms，摇杆抖动也不会超出服务器每秒 45 条的限流。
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
  // 战场还在载入：屏幕上只有「撤退」。不给它光标，免得开战时还在连按 A 就直接撤退了；要撤退按 Start（上面已处理）。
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
      // 合屏换边时用：这些界面开着（含钓鱼收线、进化、收服奖励等不在 dialog 里的弹层）就不换边。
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
  // 正在看的对话：两人看的是同一段时主机合成一个（talk.js）。暂停、升级等盖在上面时不合。
  talk: () => (ws && state?.scene.kind === 'field' && pause.hidden && !ceremony.active() ? field.talkInfo() : null),
  talkTogether: picked => field.talkTogether(picked),
  talkGo: stage => field.talkGo(stage),
  talkPartner: (id, cmd) => field.talkPartner(id, cmd),
  talkPress: i => field.talkPress(i),
  // 正在玩的枫桥镇小活动：两人玩同一局时主机合成一个大面板（town_shared.js）。暂停、升级等盖在上面时不合。
  town: () => (ws && state?.scene.kind === 'field' && !state.fight && pause.hidden && !ceremony.active() ? field.townShared() : null),
  townShare: (on, steer) => field.townShare(on, steer),
  townPress: k => field.townPress(k),
  prewarmBattle: () => engine.preload(),
  warmEngine,
  chooseBattleRenderer: (id, render) => engine.chooseRenderer(id, render),
  arenaCanvas() {
    return engine.frame?.contentDocument?.getElementById('canvas') || null
  },
  // 主机模式：战场在本页该在的位置（占位的矩形、可见性，本页视口坐标），和盖在它上面的界面（倒计时、提示、弹窗），
  // 主机在战场上给这些挖洞，让它们照旧显示在战场上面、也照旧点得到。没开战场时为 null。
  arenaSlot() {
    const slot = engine.slot
    if (!slot) return null
    // 量位置会强制重排，主机每帧都问：同一状态下对战中 100 ms、闲着 250 ms 才重新量一次（同 hud()，评审 N5）。
    const at = performance.now(), key = slot.className + '|' + (document.body.dataset.sharedBattle || '') + (document.body.dataset.battle || '')
    if (slotCache && slotCache.key === key && at - slotCache.at < (slotCache.active ? 100 : 250)) return slotCache.out
    const r = slot.getBoundingClientRect(), css = getComputedStyle(slot), active = slot.classList.contains('active')
    const holes = [], taken = []
    // 战场盖在本页上面，本页压在战场上的界面要挖洞露出来：#ui 下的卡片、提示、暂停、存档小标，以及不在卡片里的打开的对话框（评审 N4）。
    // 已经挖过的元素里面的子元素不再挖（evenodd 下重叠的洞会互相抵消）。
    if (active) for (const el of document.querySelectorAll('#ui > :not([hidden]), #toast:not([hidden]), #pause:not([hidden]), #saveFlash.show, dialog[open]')) {
      // 手牌和对手一栏都在战场外面，不用挖。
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
  // 合屏时上层画面要给下层的按钮留出空洞，这里报出本页可见按钮的位置（CSS 像素）。
  hud() {
    // 每 250 ms 才重新量一次：getBoundingClientRect / getComputedStyle 会强制重排。
    const at = performance.now()
    if (at - hudAt < 250) return hudCache
    hudAt = at
    const out = (hudCache = [])
    for (const el of document.querySelectorAll('#ui button, #ui .stick, #fieldMoney, #wildFocus, #ui dialog[open], #toast, #requestBar, #nav button, #padHint, #episodeCard, #mapTag, #townPlay.show, #townBar.show')) {
      if (el.closest('dialog[open]') && el.tagName !== 'DIALOG') continue
      // 禁用的按钮也看得见，同样要露出来。
      if (el.hidden || el.closest('[hidden]') || getComputedStyle(el).visibility === 'hidden') continue
      const r = el.getBoundingClientRect()
      if (r.width && r.height) out.push([r.left, r.top, r.width, r.height])
    }
    return out
  },
  camera(c) {
    field.couchCamera(c)
  },
  // 主机画面：本座位最新的状态（at 是收到的时刻，跨页可比）和只有本页知道的画面信息。
  // world：本页这一帧会画野外（野外场景，没在对战，或对战画面还没盖上来），主机只画这样的座位。
  seatState() {
    if (!state || !ws) return null
    return { state, me, code, at: stateAt, world: fieldWorld(), ...field.drawInfo() }
  },
  // 主机每帧交来 {view, pos, z}：本座位的镜头（z 是镜头所在区域，区域还没进好时 view 为 null）和插值后的位置。
  // 交来 null 表示主机不画本座位了，本页自己画。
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
        // 换边后上层要立刻按新位置挖洞，不等 hud() 的 250 ms 缓存过期。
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
    // 记住的音乐开关。浏览器要等第一次点击或按键才出声（见文件末尾的解锁）。
    // 同屏 2P 不放音乐（1P 那边放），只留音效：不读 2P 存的音乐开关，免得菜单和对战的 mp3 放两遍。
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
    // 标题页点了同屏双人的存档：同屏页打开后 1P 直接继续它。进了房间（或被拒绝）才去掉参数，旧版页面自己刷新时不会丢。
    const id = couchSeat === 1 && parent !== window ? new URL(parent.location.href).searchParams.get('resume') || '' : ''
    if (CODE.test(id)) connect(id)
  }
}
boot()
window.addEventListener('hashchange', () => {
  const room = location.hash.slice(1).toUpperCase()
  if (!ws && /^[A-Z2-9]{8}$/.test(room)) connect(room)
})

// 浏览器要求先有一次用户操作才能出声：第一次点击或按键时解锁音频。
for (const type of ['pointerdown', 'keydown']) addEventListener(type, () => {
  if (!enabled) return
  engine.mixAudio()
  if (!soundRunning()) unlockSound()
}, {capture: true})
