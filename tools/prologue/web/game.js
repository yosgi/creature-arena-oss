import * as field from './field.js'
import * as art from './art.js'
import * as pad from './pad.js'
import * as ceremony from './ceremony.js'
import { startTutorial, tutorialSeen, markTutorialSeen } from './tutorial.js'
import { createAudio, chapterMusic } from './audio.js'
// 构建号握手：服务端是新版、这页是旧代码时自己刷新（build.js、build_id.py）。
import * as build from './build.js'
// 电视模式：?tv=1 强制开启，?tv=0 强制关闭；其次看设置里记住的「开 / 关」；
// 都没有时在「接了手柄 + 窗口 ≥ 1600px + 粗指针或无指针」时自动开启。
// 同屏 iframe 跟随父页面（iframe 只有半屏宽，不能自己按宽度判断）。电脑接电视时浏览器常报精细指针，那种情况用 ?tv=1 或设置里选「开」。
;(function tvMode() {
  const q = new URLSearchParams(location.search), root = document.documentElement
  const parentTv = () => { try { return window.parent !== window && parent.document.documentElement.classList.contains('tv') } catch { return false } }
  const padOn = () => [...(navigator.getGamepads?.() || [])].some(g => g && g.connected)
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
const lamps = ['金', '蓝', '红'],
  colors = ['#ffce53', '#80e1ff', '#ff9685']
let ws,
  code = '',
  me = 0,
  state = null,
  places,
  signature = '',
  look = 0,
  nick = '',
  choice = []
// 野外区域数：运行时下标小于它的是野外，其余是室内（regions.py 按表生成）。
let outdoorCount = 12
// 每片野外的音乐属性（{family, variant}），由服务端的区域外观下发。
let zoneMusic = []
let regionIds = []
let enabled = false,
  song = new Audio(),
  ctx,
  track = '',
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
  if (!next.preview && next.results?.duel && ['photo','tickets','end'].includes(next.scene.kind)) {
    const memory = {
      code, players: next.players.map(({name, look, owned}) => ({name, look, owned:[owned[0]]})),
      votes: next.motto, win: next.win, tickets: next.tickets, decisions: next.decisions,
      keeper: next.keeper, results: next.results
    }
    remember('journey.album', JSON.stringify([memory, ...memories().filter(m => m.code !== code)]))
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
    on('album', () => { dialog.close(); dialog.remove(); album() })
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
// beep('caught') 放命名音效；旧的 beep(频率, 时长, 延迟) 映射成音高不同的 ui 提示音。
function beep(hz = 580, sec = 0.1, delay = 0, opts) {
  if (!enabled) return
  if (typeof hz === 'string') return audio.play(hz, { delay, ...(opts || {}) })
  audio.play('ui', { delay, pitch: Math.round(12 * Math.log2(hz / 580)) })
}
// 野外、室内、钓鱼、野战和野战结算用合成配乐；序章剧情和道馆仍放原来的 mp3。
function fieldScene() {
  const k = state?.scene.kind
  if (!state || !['field', 'wildFight', 'wildResult'].includes(k)) return null
  if (k === 'wildFight') return { mode: state.scene.trial ? 'boss' : 'battle' }
  if (k === 'wildResult') return { mode: 'result' }
  const s = state.scene, region = state.players[me]?.region ?? 9
  const night = Math.abs((s.minutes ?? 720) / 60 - 12) > 5
  const sky = s.trip?.sky || '晴'
  const rain = sky === '雷雨' ? 'storm' : !['晴', '薄雾'].includes(sky)
  if (s.lines?.[me]) return { mode: 'fishing', region, night, rain }
  // 第五章：基地出事后研究所一带换成极简配乐，峡谷下雷雨时加雷雨鼓（audio.chapterMusic）。
  const special = chapterMusic(zoneMusic[region], regionIds[region], s.trip?.chapter5, sky)
  if (region >= outdoorCount) return special ? { mode: 'field', region, night, rain: false, music: special } : { mode: 'indoor', region }
  return { mode: 'field', region, night, rain, music: special, fog: sky === '薄雾' }
}
function music() {
  const current = state?.fight ? (state.scene.kind === 'duel' ? 'battle' : 'battle_hard') : 'menu'
  if (!enabled) {
    song.pause()
    audio.music(null)
    return
  }
  const scene = fieldScene()
  if (scene) {
    song.pause()
    track = ''
    audio.music(scene)
    if (state.resting) audio.duck(0.8, 1)
    return
  }
  audio.music(null)
  if (current !== track) {
    song.src = './' + current + '.mp3'
    song.loop = true
    track = current
  }
  song.volume = (state?.scene.kind === 'letter' || state?.resting ? .045 : .24) * audio.getVolumes().master
  if (song.paused) song.play().catch(() => {})
}
$('sound').onclick = () => {
  setMusic(!enabled)
  beep()
}
function setMusic(on) {
  enabled = on
  remember('prologue.music', on ? '1' : '0')
  if (enabled) audio.unlock()
  audio.setEnabled(enabled)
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
  box.innerHTML = '<h3>设置</h3>' +
    (couchSeat === 2 ? '' : '<div class="prefRow"><span>音乐</span><button id="prefMusic" aria-pressed="' + enabled + '">' + (enabled ? '开' : '关') + '</button></div>') +
    '<div class="prefRow"><span>音量 <b id="prefVolume">' + vol + '%</b></span><button id="volDown" aria-label="音量减小">－</button><button id="volUp" aria-label="音量增大">＋</button></div>' +
    '<div class="prefRow"><span>电视模式</span><button id="prefTv">' + TV_LABEL[tvPref()] + '</button></div>'
  if ($('prefMusic')) $('prefMusic').onclick = () => setMusic(!enabled)
  const step = (d) => {
    audio.setVolumes({ master: Math.round(Math.min(1, Math.max(0, audio.getVolumes().master + d)) * 10) / 10 })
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
}
addEventListener('prologue:prefs', (e) => fillPrefs(e.detail))
let saveTimer = 0
function flashSave() {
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
  $('toast').textContent = str
  $('toast').hidden = false
  clearTimeout(timer)
  timer = setTimeout(() => ($('toast').hidden = true), 2400)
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
function openPanel(contents) {
  const dialog = document.createElement('dialog')
  dialog.className = 'card lan-menu'
  dialog.innerHTML = '<div class="stack">' + contents + btn('lanClose', '返回', 'lite') + '</div>'
  ui.appendChild(dialog)
  dialog.onclose = () => dialog.remove()
  on('lanClose', () => dialog.close())
  dialog.showModal()
  return dialog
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
  clearTimeout(timer)
  $('toast').hidden = true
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
  if (confirm('返回标题？')) reset()
}
function home() {
  if (couchSeat === 2) {
    ui.innerHTML = '<section class="center card stack couch-wait"><h2>2P</h2><p>等 1P 选好存档或开新冒险，这边会自动加入。</p><small>插上第二个手柄后按任意键即可接管 2P。</small></section>'
    return
  }
  const prior = /^[A-Z2-9]{8}$/.test(safeGet('summer.last'))?safeGet('summer.last'):''
  const archive=(safeGet('wild.saves')||'').split(',').filter(s=>s!==prior && /^[A-Z2-9]{8}$/.test(s))
  ui.innerHTML =
    (roomUrl ? '' : '<button id="lan" class="network-button chip' +
    (lanOrigin ? ' local' : '') +
    '">' +
    '<svg viewBox="0 0 20 20" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M2 7Q10 0 18 7M5 10Q10 5.5 15 10M8 13Q10 11 12 13M10 16h.1"/></svg>' +
    (lanOrigin ? '局域网直连' : roomRoute ? '局域网优先' : '局域网联机') +
    '</button>') +
    '<div class="home"><h3>潮汐镇</h3>' +
    btn('explore', lanOrigin ? '创建局域网房间' : '自由探索', 'gold') +
    '<div class="row"><input id="invite" maxlength="8" autocomplete="off" placeholder="好友邀请码" aria-label="邀请码">' +
    btn('join', '加入房间') +
    '</div>' +
    (prior ? btn('resume', '继续探索 · ' + prior) : '') +
    (archive.length?btn('archives','其他存档 · '+archive.length,'lite'):'')+
    btn('journal', '伙伴册　' + discoveries.size + ' / ' + partners.length, 'lite') +
    '</div><div class="foot">人物美术 · <a href="https://limezu.itch.io/moderninteriors" target="_blank" rel="noopener noreferrer">LimeZu</a></div>'
  on('lan', networkMenu)
  on('journal', () => journal())
  on('archives',()=>{
    const dlg=openPanel('<h3>冒险存档</h3>'+archive.map(k=>btn('save'+k,'继续 · '+k)).join(''))
    for(const k of archive)on('save'+k,()=>{dlg.close();dlg.remove();connect(k)})
  })
  on('explore', () => connect(''))
  on('resume', () => connect(prior))
  on('join', () => {
    const s = $('invite').value.trim().toUpperCase()
    if (!/^[A-Z2-9]{8}$/.test(s)) return toast('请填写 8 位邀请码')
    connect(s)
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
      if (safeGet('summer.last') === id && data.error.includes('不存在')) remember('summer.last', '')
      reset()
      toast(data.error)
      return
    }
    if (data.code) {
      const verdict = build.decide(clientBuild, data.build, session())
      if (verdict.action !== 'ok') return outdated(verdict, socket)
      build.settle(data.build, session())
      me = data.seat
      code = data.code
      field.room(code)
      runSynced = false
      look = me
      engine.started = ''
      remember('summer.' + code, data.key)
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
    let old = state
    state = data
    syncBook(state)
    syncRun()
    // 关键时刻（收服、进出门）存完档，右上角闪一下存档图标。
    if (old && typeof old.saveTick === 'number' && state.saveTick > old.saveTick) flashSave()
    if (state.scene.kind === 'field') {
      if(state.saved && (!old?.saved || old.scene.kind!=='field')){
        const records=(safeGet('wild.saves')||'').split(',').filter(k=>k && k!==code)
        remember('wild.saves',[code,...records].slice(0,20).join(','))
      }
      const keys=new Set(state.scene.wild.map(m=>m[1]))
      for (const p of state.players) keys.add(p.lead)
      for (const s of state.scene.trip?.spots||[])if(s.form)keys.add(s.form)
      if(state.scene.trip){keys.add('dragonite');keys.add('beedrill');keys.add('pikachu');keys.add('machop')}
      if(old?.scene.book?.length!==state.scene.book.length) {
        for(const item of state.scene.book) keys.add(item.form)
      }
      art.loadWild(keys).catch(()=>toast('部分伙伴图像加载失败'))
    }
    if (!state.solo && state.scene.kind !== 'lobby' && !state.online.every(Boolean) &&
        (!state.explore || state.scene.duel || state.scene.kind==='pick'))
      overlay('好友暂时离线，冒险已暂停', true)
    else pause.hidden = true
    if (old?.fight && !state.fight) engine.stop()
    const storyPreload = !state.explore && (state.scene.kind === 'pick' ||
      (state.players[me].partner >= 0 && !state.atPier && !state.marill))
    if (state.fight || storyPreload) engine.preload()
    if (state.fight) engine.sync(data)
    const next = JSON.stringify([
      state.rev,
      state.ready,
      state.canSolo,
      state.online,
      state.scene.lit,
      state.scene.track,
      state.fight?.id,
    ])
    if (signature !== next) {
      if (state.rev !== old?.rev) {
        if (state.scene.kind === 'pick')
          choice = [...(state.scene.pending || state.players[me].team)]
        pressed = {}
        stick = null
        walking = false
        stepAt = Date.now()
        if (state.scene.cue === 'hatch') {
          beep('evolve')
        } else if (state.scene.kind === 'letter' || state.scene.cue === 'lastGone') {
          if (enabled) audio.duck(0.6, 3)
          beep('loss')
        } else if (state.scene.cue === 'knock') {
          beep('door')
        } else if (['depart','lastCall','arrival'].includes(state.scene.cue) || state.scene.connected) {
          beep('notice')
        } else if (state.scene.cue === 'alarm') {
          for (const beat of [0, 0.32, 0.64]) beep('notice', 0, beat)
        } else if (state.outcome?.evolutions.length) {
          beep('evolve')
        } else if (state.scene.kind === 'wildResult') {
          beep(state.scene.result === 'victory' ? 'knockDown' : state.scene.result === 'loss' ? 'loss' : 'confirm')
        } else beep('confirm')
      }
      signature = next
      if (state.rev !== old?.rev || !$('go')) paint()
      music()
    }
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
let previewStep = -1,
  previewStarted = 0
function lobby() {
  const r = state.ready,
    other = state.players[1 - me],
    p = state.players[me]
  // 手柄打不了字，同屏双人先给两个默认名字。
  nick = nick || p.name || (couchSeat ? ['', '小林', '小海'][couchSeat] : '')
  if (r[me]) {
    look = p.look
    nick = p.name
  }
  const inviting = lanOrigin && state.canSolo
  panel(
    '<div class="invite">' +
      (lanOrigin ? '<small class="network-tag">局域网</small>' : '') +
      (roomRoute ? '<div class="room-line">' : '') +
      '<strong id="roomcode">' +
      code +
      '</strong>' +
      (roomRoute ? '<small id="route" role="status"></small></div>' : '') +
      (inviting ? btn('showqr', '扫码邀请') : '') +
      btn('copy', inviting ? '复制链接' : '复制邀请链接') +
      '</div>' +
      (inviting ? lanInvitation() : '') +
      '<h2>' + (state.explore ? '自由探索 · ' : '') + '选择训练家</h2><div class="faces">' +
      Array.from(
        { length: 8 },
        (_, i) =>
          '<button aria-label="形象 ' +
          (i + 1) +
          '" id="look' +
          i +
          '"><canvas width="56" height="56"></canvas></button>',
      ).join('') +
      '</div>' +
      '<input id="name" maxlength="8" placeholder="你的名字" aria-label="你的名字" autocomplete="off">' +
      '<small id="friend">' +
      (state.canSolo
        ? '等待好友加入…'
        : !state.online[1 - me]
          ? '等待对方重新连接'
          : r[1 - me]
            ? other.name + ' 已经准备好'
            : '好友正在选择角色') +
      '</small>' +
      '<div class="row">' +
      btn(
        'ready',
        r[me] ? '取消准备' : state.canSolo && !couchSeat ? '双人准备' : '准备出发',
        r[me] || (state.canSolo && !couchSeat) ? '' : 'gold',
      ) +
      (state.canSolo && !couchSeat ? btn('solo', '开始单人', 'gold') : '') +
      '</div>',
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
        look = i
        faces()
      })
    }
  }
  faces()
  $('name').value = nick
  $('name').disabled = r[me]
  $('name').oninput = (e) => (nick = e.target.value)
  on('copy', share)
  on('showqr', () => openPanel(lanInvitation() + '<strong>房间码　' + code + '</strong>'))
  on('solo', () => {
    const name = nick.trim() || '小林'
    if (!/^[\p{L}\p{N} ·_-]{1,8}$/u.test(name)) return toast('取一个 1 至 8 字的名字吧')
    send('solo', { name, look })
  })
  on('ready', () => {
    if (r[me]) return send('cancel')
    if (!/^[\p{L}\p{N} ·_-]{1,8}$/u.test(nick.trim())) return toast('取一个 1 至 8 字的名字吧')
    ok({ name: nick.trim(), look })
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
    '<div class="picker-top"><div class="badge">' + (state.preview ? '枫桥镇' : '海风研究所') +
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
function fieldTeam() {
  const id = state.players[me].partner
  const party = $('party')
  if (!party || id < 0 || party.firstChild) return
  const name = partners[id].name
  party.innerHTML = '<button id="lead' + id + '" aria-label="查看' + name + '">' +
    '<canvas width="48" height="48"></canvas><span>Lv.' + state.journal[id].level + '</span></button>'
  art.portrait(party.firstChild.firstChild, id, true)
  on('lead' + id, () => journal(id))
}
// ---- 野外 / 挑战的结算：逐只列出经验、升级、进化，再播进化仪式 ----
const ceremoniesSeen = ceremony.seenStore((() => { try { return sessionStorage } catch { return null } })(), storePrefix + 'prologue.ceremonies')
const resultsAnimated = new Set()
let resultRun = null
const reducedMotion = () => matchMedia('(prefers-reduced-motion: reduce)').matches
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
  const tag = r.release ? '<em class="role fought">同行</em>' : r.fought ? '<em class="role fought">上场</em>' : '<em class="role bench">跟队</em>'
  const level = r.levelled ? '<span class="lvUp">Lv.' + r.prior + ' → <b>Lv.' + r.level + '</b></span>' : '<span>Lv.' + r.level + '</span>'
  const gain = r.gained > 0 ? '+' + r.gained + ' EXP' : r.capped ? '已到上限' : '+0 EXP'
  return '<li class="gainRow' + (r.lead ? ' lead' : '') + '" id="gain' + i + '"><canvas width="48" height="48"></canvas>' +
    '<div class="gainBody"><div class="gainHead"><strong>' + name + '</strong>' + tag + level + '<b class="gainXp">' + gain + '</b></div>' +
    '<div class="xpBar" role="progressbar" aria-label="' + name + '的经验" aria-valuemin="0" aria-valuemax="100"><i></i></div>' +
    '<small class="gainLine" aria-live="polite"></small></div></li>'
}
function wildResult(a) {
  const {result}=a
  const titles={victory:'击败了', caught:'收服了', loss:'败给了', draw:'平手 · ', error:'战斗连接中断'}
  const title=a.trial||titles[result]+(result==='error'?'':field.formName(a.key))
  const loot=[a.coins?'金币 +'+a.coins:'',a.refill?'补给 +1 球':''].filter(Boolean).join('　')
  const rows=growthRows(a)
  const key=a.id||JSON.stringify([a.key,a.before?.xp,a.after?.xp,result])
  const pending=()=>ceremony.pendingEvolutions({id:key,growth:rows},ceremoniesSeen)
  // 同一份结算重绘（重连、版本号变了）：不重播经验条，直接显示结果。
  if (resultRun) { if (resultRun.key===key) resultsAnimated.add(key); resultRun.cancel() }
  panel('<h3>'+title+'</h3>'+
    (result==='caught'?'<div class="newCatch"><canvas width="48" height="48" id="caughtIcon"></canvas>Lv.'+a.level+'　'+(a.boxed?'已送到电脑箱':'加入队伍')+'</div>':'')+
    // 放生：一只一句「○○ 回到了 XX 的原野。」
    (a.farewell?.length?'<div class="farewell">'+a.farewell.map(line=>'<p>'+line+'</p>').join('')+'</div>':'')+
    (result==='victory' && a.down?'<p class="downHint">'+field.formName(a.key)+'趴在地上了。点「继续探索」后 '+a.down+' 秒内投球，比平时好抓得多。</p>':'')+
    (rows.length?'<ol class="gainList">'+rows.map(growthRow).join('')+'</ol>':'')+
    (a.rule?'<p class="shareRule">'+a.rule+'</p>':'')+
    (a.capHint?'<p class="capHint">'+a.capHint+'</p>':'')+
    (loot?'<small class="wallet">'+loot+'</small>':'')+btn('ok','继续探索','gold'),'battle-result')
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
    li.querySelector('.gainLine').textContent=lines[i].join('\n')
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
      const t=Math.max(0,Math.min(1,(now-began)/segTime))
      const s=segs[seg]
      li.classList.add('active')
      li.querySelector('.xpBar i').style.width=((s.from+(s.to-s.from)*t)*100)+'%'
      li.querySelector('.gainLine').textContent=lines[i].slice(0,seg+1).join('\n')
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
  on('ok',()=>{
    if (resultRun?.key===key) return finishAll()
    const queue=pending()
    if (!queue.length) return ok()
    ceremoniesSeen.add(key)
    ceremony.playAll(queue,{ name:field.formName, reduced:reducedMotion(), beep,
      paint:(c,k)=>field.showPortrait(c,k,art.portrait), load:keys=>art.loadWild(keys) }).then(()=>{
      if (state?.scene.kind==='wildResult' && state.scene.id===a.id) ok()
    })
  })
}
function battleResult(mine, wait) {
  const { scene, outcome } = state
  const retry = scene.kind === 'retry'
  const title = retry ? scene.text.split('。', 1)[0] :
    scene.winner ? (scene.battle === 'post' ? '邮路练习' : '果园小径') +
      ({A:'　胜利',B:'　落败'}[scene.winner] || '　平手') :
    scene.battle === 'gym' ? '获得枫桥徽章' : scene.battle === 'rescue' ? '救援成功' : '劲敌战结束'
  const id = state.players[me].partner
  const mon = partners[id]
  let summary = ''
  if (outcome) {
    const { start, level, gained, evolutions } = outcome
    const { value, max, label } = levelProgress(state.journal[id])
    const previous = level > start ? '<span>Lv.' + start + ' → </span>' : ''
    const gain = gained ? '+' + gained + ' EXP' : ''
    const row = evolutions.map(j =>
      '<div class="evolution"><b>进化</b><span>' +
      mon.stages[j] + ' → ' + mon.stages[j + 1] + '</span></div>'
    ).join('')
    summary = '<div class="growth"><canvas id="partner" width="48" height="48"></canvas>' +
      '<div><strong>' + mon.name + '</strong><div class="level">' + previous + '<b>Lv.' + level + '</b></div></div>' +
      '</div><div class="experience"><div><span>' + gain + '</span><span>' +
      label + '</span></div>' +
      '<progress aria-label="伙伴经验" max="' + max + '" value="' + value + '"></progress></div>' + row
  }
  panel('<h3>' + title + '</h3>' + summary +
    btn('ok', retry && !mine ? '再试一次' : wait, 'gold'), 'battle-result')
  if (outcome) art.portrait($('partner'), id, true)
  $('ok').disabled = mine
  on('ok', () => ok())
}
function rails(a, mine, wait) {
  const edges = ['上、右', '右、下', '下、左', '左、上']
  const tiles = a.track.map((angle, i) => {
    const own = (i % 4 < 2 ? 0 : 1) === me
    return '<button id="rail' + i + '" data-angle="' + angle + '" aria-label="轨道 ' +
      (i + 1) + '，' + edges[angle] + '"' + (own && !a.connected ? '' : ' disabled') +
      '><svg viewBox="0 0 60 60" style="transform:rotate(' + angle*90 + 'deg)" aria-hidden="true">' +
      '<path d="M30 0 A30 30 0 0 0 60 30" stroke="#241e22" stroke-width="17" stroke-dasharray="4 4" fill="none"/>' +
      '<path d="M25 0 A35 35 0 0 0 60 35 M35 0 A25 25 0 0 0 60 25" stroke="currentColor" stroke-width="3" fill="none"/>' +
      '</svg></button>'
  }).join('')
  const cart = a.connected ? '<svg class="cart" viewBox="0 0 240 120" aria-hidden="true">' +
    '<g><rect x="-11" y="-8" width="22" height="16" rx="3" stroke="#4a221a" stroke-width="2" fill="#e85838"/>' +
    '<rect x="-6" y="-5" width="12" height="10" fill="#ffda8c"/>' +
    '<animateMotion dur="1.65s" fill="freeze" rotate="auto" path="M0 30 Q30 30 30 60 C30 100 90 100 90 60 C90 20 150 20 150 60 C150 100 210 100 210 60 Q210 30 240 30"/></g></svg>' : ''
  panel('<strong>' + (a.connected ? '道岔接通' : '转动弯轨，接通两端') +
    '</strong><div class="rail-names"><span>' + state.players[0].name + '</span><span>' +
    state.players[1].name + '</span></div><div class="rails">' + tiles + cart +
    '</div>' + (a.connected ? btn('ok', wait, 'gold') : ''), 'switchboard')
  for (let i=0; i<8; i++) on('rail'+i, () => send('turn', {tile:i, angle:a.track[i]}))
  if (a.connected) {
    $('ok').disabled = mine
    on('ok', () => ok())
  }
}

function ticketPage(mine, wait) {
  panel('<strong>第一章　第一次离开家</strong>' +
    '<canvas id="souvenir" width="900" height="738" aria-label="枫桥徽章和两张回程票"></canvas>' +
    '<div class="row">' + btn('save','保存车票') + btn('ok',mine ? wait : '进入第二章','gold') + '</div>', 'ticket-page')
  // The trainer who paid for the ice bought ticket 01 first.
  const seats = state.win === 0 ? [1, 0] : [0, 1]
  art.tickets($('souvenir'), seats.map(i => state.players[i]), seats.map(i => state.tickets[i]))
  on('save', () => {
    const link = document.createElement('a')
    link.href = $('souvenir').toDataURL()
    link.download = '枫桥站 · 六点十分.png'
    link.click()
  })
  $('ok').disabled = mine
  on('ok', () => ok())
}

function chapterEnd() {
  const {players, keeper, pet, decisions} = state
  const outcome = keeper == null ? '栗子在阿枫家住下了。' : '栗子加入了' + players[keeper].name + '的队伍。'
  panel('<strong>第二章　被遗弃的伙伴</strong>' +
    '<canvas id="souvenir" width="900" height="600" aria-label="栗子的明信片"></canvas>' +
    '<div class="letters">' + players.map((p,i) => '<div>' + p.name +
        (decisions[i] === 0 ? '　邀栗子一起旅行' : '　想送栗子去阿枫家') + '</div>').join('') + '</div>' +
    '<div class="row">' + btn('save','保存明信片') + btn('ok','返回标题','gold') + '</div>', 'ticket-page station-end')
  art.farewell($('souvenir'),players,pet,keeper,outcome)
  on('save', () => {
    const link = document.createElement('a')
    link.href = $('souvenir').toDataURL()
    link.download = '枫桥站 · 栗子.png'
    link.click()
  })
  on('ok', reset)
}

function paint() {
  const a = state.scene,
    k = a.kind,
    mine = state.ready[me],
    other = state.players[1 - me].name
  ui.dataset.kind = k
  ui.dataset.step = state.step
  const wait = mine ? '等待' + other + '…' : '继续　›'
  if (k === 'lobby') return lobby()
  if (k === 'pick') return picker()
  if (k === 'field') {
    field.mount(ui, send, toast, beep, art.portrait)
    bindStick()
    return beginTutorial()
  }
  if (k === 'wildResult') return wildResult(a)
  if (k === 'result' || k === 'retry') return battleResult(mine, wait)
  if (k === 'talk') {
    ui.innerHTML =
      '<section class="dialog card"><h3>' +
      (a.speaker != null ? '<canvas id="speaker" width="48" height="48"></canvas>' : '') +
      a.who +
      '</h3><p>' +
      a.text + '</p>' +
      (a.cue === 'exchange' ? '<div class="letters">' + state.tickets.map((v,i) =>
        '<div>' + state.players[i].name + '　<span>「' + v + '」</span></div>').join('') + '</div>' : '') +
      btn('ok', wait, 'gold') +
      '</section>'
    $('ok').disabled = mine
    if (a.speaker != null) art.portrait($('speaker'), a.speaker)
    on('ok', () => ok())
    ui.querySelector('.dialog').onclick = (e) => {
      if (!e.target.closest('button') && Date.now() - stepAt > 160) $('ok').click()
    }
    return
  }
  if (k === 'rails') return rails(a, mine, wait)
  if (k === 'tickets') return ticketPage(mine,wait)
  if (k === 'end') return chapterEnd()
  if (k === 'letter') {
    panel('<article class="station-letter"><small>枫桥站　亲启</small><p></p><strong>阿禾</strong></article>' +
      btn('ok',wait,'gold'), 'envelope')
    ui.querySelector('article p').textContent = a.text
    $('ok').disabled = mine
    on('ok', () => ok())
    return
  }
  if (['vote','ticket','inspect','homeChoice'].includes(k)) {
    panel(
      (k === 'ticket' ? '<div class="stub"><strong>枫桥　→　潮汐镇</strong><b>18:10</b></div>' : '') +
      '<h3>' + a.text +
        '</h3><div class="choice">' +
        (mine ? '<p>' + wait + '</p>' : a.options.map((o, i) => btn('v' + i, o)).join('')) +
        '</div>',
    )
    on('v0', () => ok(0))
    on('v1', () => ok(1))
    return
  }
  if (k === 'photo' || k === 'postcard') {
    const end = k === 'postcard',
      p = state.players
    const notes = state.notes.map((v, i) => p[i].name + '　「' + v + '」')
    if (end && state.notes[0] === state.notes[1])
      notes.splice(0, 2, '「' + state.notes[0] + '」')
    panel(
      (end ? '<h2>出发日</h2>' : '') +
        '<div class="photo"><canvas id="pic" width="320" height="174"></canvas>' +
        p[0].name +
        '　&　' +
        p[1].name +
        '　·　潮汐镇</div>' +
        (end
          ? '<div class="sep">' +
            notes.map(v => '<p>' + v + '</p>').join('') +
            '</div><strong>序章 完</strong>'
          : '') +
        '<div class="row">' +
        btn('save', '保存合照') +
        btn('ok', end && !mine ? '进入第一章' : wait, 'gold') +
        '</div>',
    )
    art.photo($('pic'), p, state.motto, end)
    $('ok').disabled = mine
    on('save', () => {
      const out = document.createElement('canvas')
      out.width = 960
      out.height = 620 + notes.length * 56
      const g = out.getContext('2d')
      g.fillStyle = '#fff6d8'
      g.fillRect(0, 0, out.width, out.height)
      g.imageSmoothingEnabled = false
      g.drawImage($('pic'), 18, 18, 924, 502)
      g.fillStyle = '#293644'
      g.font = 'bold 32px sans-serif'
      g.textAlign = 'center'
      g.fillText(p[0].name + ' & ' + p[1].name + '　·　潮汐镇', 480, 582, 890)
      notes.forEach((v, i) => g.fillText(v, 480, 642 + i * 56, 890))
      const link = document.createElement('a')
      link.href = out.toDataURL()
      link.download = '潮汐镇的合照.png'
      link.click()
    })
    on('ok', () => ok())
    return
  }
  if (k === 'signal') {
    const read = a.role === 'read',
      lit = a.lit,
      show = read ? a.color : lit[0]
    const pressedLamp = lit[read ? 0 : 1]
    panel(
      '<div class="badge">旧灯塔　' +
        a.done +
        ' / 6</div><h2>' +
        (read ? (lit.length === 1 ? '等待回应…' : '发信号') : '转动透镜') +
        '</h2>' +
        '<div class="signal" style="background:' +
        (colors[show] || '#80949e') +
        '">' +
        (show == null ? '等待灯光…' : lamps[show] + '色') +
        '</div>' +
        '<div class="row lamps">' +
        lamps
          .map(
            (v, i) => '<button id="lamp' + i + '" style="background:' + colors[i] + '">' + v + '</button>',
          )
          .join('') +
        '</div>' +
        (lit.length === 2 ? '<small role="status">信号没对上</small>' : ''),
    )
    lamps.forEach((_, i) => {
      $('lamp' + i).setAttribute('aria-pressed', pressedLamp === i)
      on('lamp' + i, () => {
        send('lamp', i)
        beep(360 + i * 170, 0.4)
      })
      $('lamp' + i).disabled = !read && !lit.length
    })
    return
  }
  if (state.fight) {
    clearTimeout(timer)
    $('toast').hidden=true
    ui.innerHTML =
      '<div class="center card stack" id="loading"><h2>' +
      (k === 'wildFight' ? a.trial || '野外对战 · ' + field.formName(a.key) : k === 'duel' ? '劲敌战' : k === 'gym' ? '枫桥道馆' : k === 'post' ? '邮路练习' : k === 'orchardBattle' ? '果园小径' : '码头救援') +
      '</h2><div id="progress"></div></div>'
    if (k === 'wildFight') field.battleUI(ui,a,send)
    engine.update()
    return
  }
  const name = places[a.target][2]
  const task = k === 'split' ? (me ? '取回灯片' : '取回透镜') : a.goal
  ui.innerHTML =
    '<button class="mission" id="objective"><strong>' +
    (a.target === 'yard' ? '去广场会合' : task) +
    '</strong></button>' +
    '<div id="party"></div><div class="stick" id="stick"><div></div></div><div class="actions">' +
    (state.solo ? '' : btn('follow', '找 ' + other)) +
    btn('go', '前往 ' + name, 'gold') +
    '</div>'
  on('follow', () => send('move', 'friend'))
  on('objective', () => $('go').click())
  on('go', () => {
    if (state.ready[me]) return send('cancel')
    if (near()) return ok()
    send('move', 'goal')
  })
  bindStick()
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
function near() {
  const [x, y] = state.players[me].pos,
    [a, b] = places[state.scene.target]
  // Let the shortcut finish its last steps. A manual interaction never repositions anyone.
  const dest = state.scene.dest
  if (dest && Math.hypot(dest[0] - a, dest[1] - b) <= 16) return false
  return Math.hypot(a - x, b - y) <= 36
}
function update() {
  routeLabel()
  tutorialTick()
  if (state.scene.kind === 'field') {
    field.update(state, me)
    return runIndicator()
  }
  if ($('go')) {
    const a = state.scene
    $('go').textContent = state.ready[me]
      ? state.solo
        ? '等同伴 · 取消'
        : '等待好友 · 取消'
      : near()
        ? a.button
        : '前往 ' + places[a.target][2]
    $('go').classList.toggle('arrived', near() && !state.ready[me])
    $('stick').classList.toggle('inactive', state.ready[me])
    fieldTeam()
    for (const b of $('party').children) b.disabled = state.ready[me]
    if ($('follow')) {
      $('follow').disabled = state.ready[me]
      $('follow').textContent = (state.ready[1 - me] ? '已到 · 找 ' : '找 ') + state.players[1 - me].name
    }
  }
  if (state.scene.kind === 'wildFight') field.updateBattle(state.scene)
  if (state.fight) engine.update()
}
$('world').onpointerdown = (e) => {
  if ($('throwBall') && pause.hidden) return field.tap(e)
  if (!$('go') || state.ready[me] || !pause.hidden) return
  const dest = art.position(e.clientX, e.clientY, state.scene.target, state.maple)
  if (dest === 'goal' && near()) ok()
  else if (dest) send('move', dest)
}
function steer() {
  if (ui.querySelector('dialog[open]') || !$('stick') || !pause.hidden || state.ready[me]) return
  const down = (a, b) => Number(!!(pressed[a] || pressed[b]))
  const [dx, dy] = stick || [
    down('d', 'arrowright') - down('a', 'arrowleft'),
    down('s', 'arrowdown') - down('w', 'arrowup'),
  ]
  if (dx || dy || walking) {
    send('axis', [dx, dy])
    walking = !!(dx || dy)
  }
}
const directions = ['w', 'a', 's', 'd', 'arrowup', 'arrowleft', 'arrowdown', 'arrowright']
window.onkeydown = (e) => {
  if (ceremony.active()) {
    // 进化仪式：确认键先揭晓，再继续；其它键都不漏给野外。
    const k = e.key.toLowerCase()
    if (k === ' ' || k === 'enter' || k === 'escape') {
      e.preventDefault()
      if (!e.repeat) ceremony.confirm()
    }
    return
  }
  if (couchHost() && e.target.tagName !== 'INPUT') return couchHost().key(e, true)
  if (e.target.tagName === 'INPUT' || !pause.hidden || e.metaKey || e.ctrlKey || e.altKey) return
  const k = e.key.toLowerCase()
  // 拉线小游戏：空格或 E 按住收线，松开放线。
  if ((k === ' ' || k === 'e') && field.reelActive?.()) {
    e.preventDefault()
    field.reelHold(true)
    return
  }
  // 拉线时 Esc 或 B 剪线（和点「剪线」一样）；这时 B 不开背包（评审 C3）。
  if ((k === 'escape' || k === 'b') && field.reelActive?.() && !ui.querySelector('dialog[open]')) {
    e.preventDefault()
    if (!e.repeat) tapIf('cutLine')
    return
  }
  // 拉线时不开日志：开了以后 Esc 会剪线而不是关日志（评审 C10）。
  if(k==='j' && $('tripButton') && !$('tripButton').hidden && !e.repeat && !ui.querySelector('dialog[open]') && !field.reelActive?.()){
    $('tripButton').click()
    return
  }
  if (k === 'b' && $('clock') && !e.repeat && !ui.querySelector('dialog[open]')) {
    $('clock').click()
    return
  }
  // 野外的单一动作键：E 或空格做主键上的事，F 做小副键上的事。钓鱼时 E / 空格照旧收线。
  // 好友的邀请只认 Y（或点邀请条），免得按空格投球时误接了邀请。
  if ((k === 'e' || k === ' ' || k === 'f' || k === 'y') && $('actionDock') && !ui.querySelector('dialog[open]')) {
    e.preventDefault()
    if (e.repeat) return
    if (k === 'y') tapIf('acceptTrip')
    else if (k !== 'f' && !$('reel').hidden) $('reel').click()
    else field.actionButton(k === 'f' ? 'chip' : 'primary')?.click()
    return
  }
  // 队伍面板里方向键像手柄十字键一样挪焦点（Enter / 空格确认，Esc 一层层退）。
  if (k.startsWith('arrow') && $('crew') && $('fieldSheet').open) {
    e.preventDefault()
    const root = $('fieldSheet'), list = pad.candidates(root)
    const cur = pad.marked() || (root.contains(document.activeElement) && list.includes(document.activeElement) ? document.activeElement : null)
    const next = cur ? pad.step(list, cur, k.slice(5)) : pad.preferred(list)
    if (next) pad.mark(next)
    return
  }
  if (directions.includes(k) && $('stick')) {
    e.preventDefault()
    if (!pressed[k]) {
      pressed[k] = true
      steer()
    }
    return
  }
  if ((k === ' ' || k === 'enter') && ($('go') || $('ok'))) {
    if (e.target.matches('button:focus-visible') && e.target !== $('go') && e.target !== $('ok')) return
    e.preventDefault()
    if (!e.repeat && Date.now() - stepAt > 160) ($('ok') || $('go')).click()
  }
}
window.onkeyup = (e) => {
  if (couchHost()) return couchHost().key(e, false)
  const k = e.key.toLowerCase()
  if (k === ' ' || k === 'e') field.reelHold?.(false)
  if (pressed[k]) {
    delete pressed[k]
    steer()
  }
}
window.onblur = () => {
  if (couchHost()) return couchHost().blur()
  field.reelHold?.(false)
  pressed = {}
  stick = null
  if ($('stick')) $('stick').firstChild.style.transform = ''
  steer()
}
setInterval(steer, 88)
let lastDraw = 0, lastNow = 0
function draw(now = 0) {
  const interval = now - lastNow
  lastNow = now
  // 野外每帧都画（一帧约 1 ms），站着不动时野生伙伴、水面也一样顺；低画质才降到 30 帧。
  const low = field.fx.quality === 'low'
  const gap = state?.scene.kind === 'field' ? (low ? 30 : 0) : walking || state?.scene.dest ? 14 : 30
  if (couchSeat || now - lastDraw >= gap || !now) {
    const began = performance.now()
    if (!state?.fight || !engine.frame?.classList.contains('active')) art.draw(state, me)
    // 喂给 fx 的是这一帧自己画了多久，不是两帧间隔：60 Hz 屏幕的间隔本来就有 16.7 ms，
    // 偶尔一次卡顿（换区烘焙、GC）也不该把整局降到 low。持续超过 20 ms 才降，低于 9 ms 再升回来。
    if (state?.scene.kind === 'field' && interval > 0 && interval < 250 && !document.hidden) field.fx.frame(performance.now() - began)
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
const engine = (window.prologueEngine = {
  frame: null,
  loaded: false,
  failed: false,
  started: '',
  showing: '',
  buffer: null,
  bytes: 0,
  preload() {
    if (this.frame) return
    const el = (this.frame = document.createElement('iframe'))
    el.title = '对战场'
    el.className = 'engine'
    el.src = roomUrl ? './arena/' : './arena/index.html'
    el.allow = 'autoplay'
    $('game').appendChild(el)
  },
  ready() {
    this.loaded = true
    this.push({ mute: !enabled })
    if (state?.fight) {
      send('load')
      this.started = state.fight.id
    }
    if (this.buffer) {
      this.push(this.buffer)
      this.buffer = null
    }
    this.update()
  },
  mount(id) {
    this.showing = id
    send('mount', id)
    this.update()
  },
  push(msg) {
    if (this.loaded) this.frame.contentWindow.arenaPush(msg)
  },
  pad(input) {
    if (this.loaded)
      this.frame.contentWindow.arenaPad?.({
        nav: input.nav, ...input.press, hint: input.hint || '', color: couchSeat === 2 ? '8fe6ff' : 'ffe27a',
      })
  },
  sync({ fight, frame }) {
    if (this.loaded && this.started !== fight.id) {
      send('load')
      this.started = fight.id
      if (this.showing === fight.id) send('mount', fight.id)
    }
    if (frame) {
      // Always bind the visible hand to the active party slot, including on reconnect.
      const unit = frame.state.units[frame.state.active[frame.side]]
      const index = unit && state.players[me].team[unit.slot]
      const growth = state.journal?.[index]
      frame.evolutionLocked = state.explore || growth?.gates?.[unit?.evolution_stage - 1] !== 0
      if (this.loaded) this.push(frame)
      else this.buffer = frame
    }
  },
  stop() {
    this.frame?.classList.remove('active')
    this.push({ stop: true })
    this.started = ''
    this.showing = ''
    this.buffer = null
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
  progress(n) {
    this.bytes = n
    this.update()
  },
  error() {
    this.failed = true
    this.update()
  },
  update() {
    if (!state?.fight || !$('progress')) return
    const f = state.fight,
      visible = f.id === this.showing && f.mounted.every(Boolean)
    const msg = this.failed
      ? '加载失败，刷新可重连'
      : !this.loaded
        ? '正在载入战场　' + Math.floor(this.bytes / 1048576) + ' MB'
        : !f.loaded[1 - me]
          ? '等好友载入战场…'
          : !visible
            ? '正在同步双方阵容…'
            : f.count > 0
              ? '准备　' + Math.ceil(f.count)
              : ''
    $('progress').textContent = msg
    $('loading').hidden = visible && !msg
    $('loading').classList.toggle('countdown', visible)
    this.frame.classList.toggle('active', visible)
    $('game').classList.toggle('combat', visible)
  },
})
// ---- 同屏双人：手柄输入 ----
// couch.js 每帧送来 {x, y, nav, press:{a,b,x,y,lb,rb,l3,back,start}}。nav 已带长按连发。
let padWalking = false, padSentAt = 0, padArenaHint = '', padRetreatAt = 0, padSneak = false
// 'primary' / 'chip' 是右下角动作区当前的主键和副键（field.actionButton），其余是按钮 id。
const padEl = (id) => (id === 'primary' || id === 'chip' ? field.actionButton(id) : $(id))
function tapIf(id) {
  const el = padEl(id)
  if (!el || !pad.visible(el)) return false
  el.click()
  return true
}
// 同屏模式的按键提示：野外按钮挂键位角标，菜单底部挂一行操作说明。只改 data 属性，界面重绘后下一帧自动补上。
// 顺序和 padField 一致：同一个键按列表找第一个看得见的按钮；那个按钮已被别的键占了就不再标（比如收线时 X 和 A 都是收线）。
// 野外四个面板：手记、队伍、背包、地图。Start 打开第一个，菜单里肩键依次翻。
const PANELS = ['tripButton', 'wildBook', 'clock', 'atlas']
// 野外只剩一个动作键：A 是主键（对话、查看、进门、挑战、投球……），X 是小副键。
// 好友的邀请只认 Y 接受、B 婉拒，A 永远不会误接邀请。
const PAD_KEYS = [
  ['A', ['reel', 'primary', 'go', 'ok']],
  ['B', ['declineTrip']],
  ['X', ['reel', 'chip']],
  ['Y', ['acceptTrip']],
  ['LB', ['sneak']],
  ['Start', PANELS],
]
let badged = []
function padBadges(on) {
  const next = new Map()
  if (on)
    for (const [key, ids] of PAD_KEYS) {
      const el = ids.map(padEl).find(pad.visible)
      if (el && !next.has(el)) next.set(el, key)
    }
  // A 要做的事同时写在自己头顶，分屏时不用把视线移到角落。
  const act = [...next].find(([, key]) => key === 'A')?.[0]
  field.couchPrompt(act ? 'A ' + act.textContent.replace(/\s+/g, ' ').trim().slice(0, 10) : '')
  for (const el of badged) if (!next.has(el)) delete el.dataset.pad
  for (const [el, key] of next)
    if (el.dataset.pad !== key) {
      el.dataset.pad = key
      if (getComputedStyle(el).position === 'static') el.style.position = 'relative'
    }
  badged = [...next.keys()]
}
let hintBar = null
function padHint(root, text) {
  if (!hintBar) {
    hintBar = document.createElement('div')
    hintBar.id = 'padHint'
    document.body.appendChild(hintBar)
  }
  // 模态对话框在顶层，页面里的提示条会被盖住，所以对话框的提示写在它自己身上。
  const inDialog = root?.tagName === 'DIALOG'
  if (inDialog && root.dataset.padHint !== text) root.dataset.padHint = text
  const bar = inDialog ? '' : text
  if (hintBar.textContent !== bar) hintBar.textContent = bar
  hintBar.hidden = !bar
}
function padField(p) {
  const e = p.press
  // 拉线小游戏：按住 A（或 X）收线，松开放线，B 剪线；这时别的键都不交给野外。
  if (field.reelActive()) {
    field.reelHold(!!(p.held?.a || p.held?.x))
    // B 剪线（同屏键盘的 G / L 也是 B）。
    if (e.b) tapIf('cutLine')
    return
  }
  if (e.a) tapIf('reel') || tapIf('primary') || tapIf('go') || tapIf('ok')
  if (e.b) tapIf('declineTrip')
  if (e.x) tapIf('reel') || tapIf('chip')
  if (e.y) tapIf('acceptTrip')
  // 按住 LB 潜行，松开站起来。潜行键在服务端是开关，所以按下和松开各点一次，只在本来没潜行时接管。
  const sneaking = $('sneak')?.getAttribute('aria-pressed') === 'true'
  if (p.held?.lb && !padSneak && !sneaking && tapIf('sneak')) padSneak = true
  if (!p.held?.lb) padSneakOff()
  if (e.start) {
    const first = panelsReady()[0]
    if (first) $(first).click()
  }
}
function padSneakOff() {
  if (!padSneak) return
  // 不看按钮是否可见：进屋或钓鱼时潜行键被藏起来，也必须把潜行关掉。
  padSneak = false
  const el = $('sneak')
  if (el) el.click()
  else send('sneak')
}
function padMenu(root, p) {
  const list = pad.candidates(root)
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
    if (next) {
      pad.mark(next)
      beep(640, 0.04, 0, 0.04)
    }
  }
  const e = p.press
  const dlg = root.tagName === 'DIALOG' ? root : null
  const back = list.find(el => /^(返回|关闭|取消)$/.test(el.textContent.trim()))
  padBadges(false)
  if (list.length)
    padHint(root, '✛ 选择 · A 确认' + (back || dlg ? ' · B 返回' : '') + (currentPanel() || root.querySelector('.tripTabs') ? ' · LB/RB 翻页' : '') + (currentPanel() ? ' · Start 关闭' : ''))
  else {
    if (dlg) delete dlg.dataset.padHint
    padHint(null, '')
  }
  if (e.a && cur) cur.click()
  if (e.b) {
    if (back) back.click()
    else if (dlg) dlg.close()
  }
  // 肩键翻页：先在本页的分页标签里走，走到头就换到下一个面板（手记 → 队伍 → 背包 → 地图）。
  const strip = root.querySelector('.tripTabs')
  const panel = currentPanel()
  if (e.lb || e.rb) {
    const dir = e.rb ? 1 : -1
    // 只认真正的分页标签（id 以 Tab / Page 结尾）。队伍页的同一行里还有「自动编队」「寄存」这类操作按钮，不能被肩键点到。
    const tabs = strip ? [...strip.querySelectorAll('button')].filter(t => /(Tab|Page)$/.test(t.id) && pad.visible(t)) : []
    const at = tabs.findIndex(t => t.classList.contains('gold') || t.getAttribute('aria-selected') === 'true')
    const inside = at >= 0 && tabs[at + dir]
    if (inside) tabs[at + dir].click()
    else if (panel) switchPanel(panel, dir)
    else if (tabs.length) tabs[at < 0 ? (dir > 0 ? 0 : tabs.length - 1) : (at + dir + tabs.length) % tabs.length].click()
  }
  if (e.start && panel) $('fieldSheet').close()
}
// 野外的四个面板共用一个对话框，按里面的内容认出现在开着哪个。
function currentPanel() {
  const sheet = $('fieldSheet'), body = $('sheetBody')
  if (!sheet?.open || !body) return ''
  if (body.querySelector('#guide')) return 'tripButton'
  if (body.querySelector('#fullMap')) return 'atlas'
  if (body.querySelector('#camp, #inventory')) return 'clock'
  if (body.querySelector('#wildList, #crew')) return 'wildBook'
  return ''
}
function panelsReady() {
  return PANELS.filter(id => {
    const el = $(id)
    return el && !el.hidden && !el.disabled && !el.closest('[hidden]')
  })
}
function switchPanel(from, dir) {
  const list = panelsReady()
  if (!list.length) return
  const at = list.indexOf(from)
  const next = list[at < 0 ? 0 : (at + dir + list.length) % list.length]
  if (next === from) return
  $('fieldSheet').close()
  pad.clear()
  $(next).click()
  beep(640, 0.04, 0, 0.04)
}
function padInput(p) {
  if (ceremony.active()) {
    padBadges(false)
    padHint(null, 'A 继续')
    if (p.press.a || p.press.b) ceremony.confirm()
    return
  }
  if (!state) {
    const root = [...ui.querySelectorAll('dialog[open]')].pop() || ui
    return padMenu(root, p)
  }
  if (!p.held?.lb) padSneakOff()
  if (state.fight && engine.frame?.classList.contains('active')) {
    // 战斗里：A/B/X/Y 各出一张手牌、LB 出绝招（交给战场），左右换一组牌；按住 Start 0.8 秒撤退。
    padBadges(false)
    padHint(null, '')
    padSneakOff()
    // 只认战斗中新按下的 Start；撤退过一次就锁住，松开前不再触发。
    const now = performance.now()
    if (!p.held?.start) padRetreatAt = 0
    else if (p.press.start && pad.visible($('retreat'))) padRetreatAt = now
    else if (padRetreatAt > 0 && now - padRetreatAt >= 800) {
      padRetreatAt = -1
      tapIf('retreat')
    }
    // 战场里出牌区上方的提示按当前能做的事拼出来；变了就推一次。
    const hint = ['A/B/X/Y 出牌', 'LB 绝招']
    if (pad.visible($('retreat'))) hint.push(padRetreatAt > 0 ? '继续按住…撤退' : '按住 Start 撤退')
    const text = hint.join(' · ')
    const e = p.press
    if (tut && (e.a || e.b || e.x || e.y || e.lb)) tut.step({ type: 'card' })
    if (p.nav || e.a || e.b || e.x || e.y || e.lb || text !== padArenaHint) {
      padArenaHint = text
      engine.pad({ nav: p.nav, press: { a: e.a, b: e.b, x: e.x, y: e.y, lb: e.lb }, hint: text })
    }
    return
  }
  padArenaHint = ''
  padRetreatAt = 0
  if (tut) {
    if (p.press.rb) tut.step({ type: 'next' })
    if (!!p.held?.b !== tutBack) tut.step({ type: 'back', down: (tutBack = !!p.held?.b) })
  }
  const dlg = [...ui.querySelectorAll('dialog[open]')].pop()
  const free = !dlg && pause.hidden && $('stick') && !state.ready[me]
  if (free) {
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
    padHint(null, '')
    return padField(p)
  }
  // 菜单或对话框盖住时松开收线，免得按着 A 打开菜单后一直算「按住」。
  field.reelHold(false)
  if (padWalking) {
    padWalking = false
    stick = null
    steer()
  }
  padMenu(dlg || (pause.hidden ? ui : pause), p)
}
window.couchApi = {
  info() {
    return {
      code,
      me,
      online: !!ws,
      joined: !!(ws && state),
      kind: state?.scene.kind || '',
      fight: !!(state?.fight && engine.frame?.classList.contains('active')),
      field: state?.scene.kind === 'field' ? field.couchInfo() : null,
      menu: !!ui.querySelector('dialog[open]') || !pause.hidden,
    }
  },
  join(room) {
    if (!ws && /^[A-Z2-9]{8}$/.test(room)) connect(room)
  },
  leave() {
    if (ws) reset()
  },
  input: padInput,
  // 合屏时上层画面要给下层的按钮留出空洞，这里报出本页可见按钮的位置（CSS 像素）。
  hud() {
    // 每 250 ms 才重新量一次：getBoundingClientRect / getComputedStyle 会强制重排。
    const at = performance.now()
    if (at - hudAt < 250) return hudCache
    hudAt = at
    const out = (hudCache = [])
    for (const el of document.querySelectorAll('#ui button, #ui .stick, #wildFocus, #ui dialog[open], #toast, #requestBar, #nav button, #padHint')) {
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
  half(side) {
    if ((document.body.dataset.half || '') !== side) document.body.dataset.half = side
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
    places = data.places
    outdoorCount = data.field?.zones?.length ?? outdoorCount
    zoneMusic = (data.field?.looks || []).map(look => look.music)
    regionIds = data.field?.regionIds || []
    partners = data.partners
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
  else home()
}
boot()
window.addEventListener('hashchange', () => {
  const room = location.hash.slice(1).toUpperCase()
  if (!ws && /^[A-Z2-9]{8}$/.test(room)) connect(room)
})

// —— 新手故事教程 ——
// 第一次进野外、伙伴册里还只有初始伙伴时，林博士带你收服第一只伙伴，按输入方式显示对应键位。
// 键盘、触屏、手柄最终都会点到同一批按钮，所以在 document 上捕获点击就能认出玩家做了什么。
let tut = null, tutBack = false, tutFrom = null, tutKey = ''
const TUT_CLICKS = {
  inspectPlace: 'interact', counter: 'interact', reel: 'interact', peerDuel: 'interact',
  sneak: 'sneak', throwBall: 'throw', challenge: 'battle',
  tripButton: 'menu', wildBook: 'menu', clock: 'menu', atlas: 'menu',
}
document.addEventListener('click', (e) => {
  const id = tut && e.target.closest?.('button')?.id
  if (id && TUT_CLICKS[id]) tut.step({ type: TUT_CLICKS[id] })
}, true)
addEventListener('prologue:caught', () => tut?.step({ type: 'caught' }))
function inputKind() {
  if (couchSeat) return 'couch' + couchSeat
  if ([...(navigator.getGamepads?.() || [])].some(Boolean)) return 'pad'
  return matchMedia('(pointer: coarse)').matches ? 'touch' : 'keyboard'
}
function beginTutorial() {
  if (tut) return
  const kind = inputKind()
  tutKey = 'story.' + kind + (couchSeat === 2 ? '.2' : '')
  if (tutorialSeen(tutKey)) return
  // 已经自己收服过伙伴的老存档不再从「第一只伙伴」讲起。
  if ((state.scene.book?.length || 0) > 1) return markTutorialSeen(tutKey)
  tutFrom = null
  tut = startTutorial({
    input: kind,
    // 竖屏手机左上角是地图、队伍、背包，教程卡放到下面（tutorial.css 会让开摇杆和动作按钮）。
    position: innerWidth < 700 ? 'bottom' : 'top',
    onDone: () => {
      markTutorialSeen(tutKey)
      tut = null
    },
  })
}
function tutorialTick() {
  const root = document.querySelector('.tut-root')
  if (!tut || !root) return
  // 只在野外和野战里显示；对话、结算、菜单之外的场景先藏起来，回到野外接着教。
  const kind = state.scene.kind
  root.hidden = !(kind === 'field' || state.fight)
  // 被好斗的伙伴扑上来也算开打；打赢、对手趴下就跳到投球那一步。
  if (state.fight) tut.step({ type: 'battle' })
  if (kind === 'wildResult' && state.scene.down) { tut.step({ type: 'battle' }); tut.step({ type: 'won' }) }
  const pos = state.players[me]?.pos
  if (kind === 'field' && pos) {
    tutFrom ??= pos.slice()
    if (Math.hypot(pos[0] - tutFrom[0], pos[1] - tutFrom[1]) > 24) tut.step({ type: 'move' })
    // 走动时卡片变淡，停下 0.6 秒后恢复。
    const now = performance.now()
    if (tutLast && Math.hypot(pos[0] - tutLast[0], pos[1] - tutLast[1]) > 1) tutMovedAt = now
    tutLast = pos.slice()
    root.classList.toggle('tut-dim', now - tutMovedAt < 600)
  } else {
    // 离开野外（比如边走边被扑进战斗）就恢复不透明，回来时重新算。
    root.classList.remove('tut-dim')
    tutLast = null
  }
}
let tutLast = null, tutMovedAt = -1e9

// 浏览器要求先有一次用户操作才能出声：第一次点击或按键时解锁音频。
for (const type of ['pointerdown', 'keydown']) addEventListener(type, () => { if (enabled) audio.unlock() }, { once: true, capture: true })
