import * as art from './art.js'
const $ = (id) => document.getElementById(id),
  ui = $('ui'),
  pause = $('pause')
let partners,
  roomRoute,
  route,
  roomUrl = '',
  lanOrigin = ''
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
let enabled = false,
  song = new Audio(),
  ctx,
  track = '',
  timer,
  pressed = {},
  stick = null,
  stepAt = 0,
  walking = false
const safeGet = (k) => {
  try {
    return localStorage.getItem(k)
  } catch {
    return ''
  }
}
function remember(k, v) {
  try {
    localStorage.setItem(k, v)
  } catch {}
}
const profile = (() => {
  const saved = safeGet('prologue.profile')
  if (/^[0-9a-f]{64}$/.test(saved)) return saved
  const bytes = crypto.getRandomValues(new Uint8Array(32))
  const key = Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('')
  remember('prologue.profile', key)
  return key
})()

// Cached for the title screen only. The server calculates levels and cards.
let book = {}
try {
  book = JSON.parse(safeGet('prologue.book') || '{}') || {}
} catch {}
let bookVersion = ''
function syncBook(before, next) {
  if (!next.journal) return
  const version = JSON.stringify(next.journal)
  if (bookVersion === version) return
  bookVersion = version
  book = next.journal
  remember('prologue.book', version)
  if (before && !next.fight) {
    const p = next.players[me]
    const changed = p.team.filter(i => book[i]?.xp > before.journal?.[i]?.xp)
    if (changed.length) {
      const i = changed[0]
      const gain = book[i].xp - before.journal[i].xp
      toast((changed.length > 1 ? '全队' : partners[i].name) + '　经验 +' + gain + '　Lv.' + book[i].level)
    }
  }
}

function journal(lead) {
  pressed = {}
  stick = null
  const ids = partners.map((_, i) => i).filter(i => Number.isInteger(book[i]?.level))
  if (ids.includes(lead)) ids.unshift(...ids.splice(ids.indexOf(lead), 1))
  const dialog = openPanel(
    '<div class="book-title"><h2>伙伴册</h2><b>' + ids.length + ' / ' + partners.length +
    '</b></div><div class="book-list"></div>',
  )
  dialog.classList.add('journal')
  const list = dialog.querySelector('.book-list')
  if (!ids.length) list.textContent = '还没有同行过的伙伴'
  for (const i of ids) {
    const growth = book[i], mon = partners[i]
    const entry = document.createElement('article')
    entry.style.setProperty('--tone', types[mon.type][1])
    entry.innerHTML = '<canvas width="48" height="48"></canvas>' +
      '<div><strong></strong><small></small><progress></progress><div class="stages"></div></div>'
    art.portrait(entry.firstChild, i, true)
    entry.querySelector('strong').textContent = mon.name + '　Lv.' + growth.level
    const total = growth.next ? growth.next - growth.start : 1
    const current = growth.next ? growth.xp - growth.start : 1
    const bar = entry.querySelector('progress')
    bar.max = total
    bar.value = current
    bar.setAttribute('aria-label', mon.name + '经验')
    entry.querySelector('small').textContent = growth.next ? current + ' / ' + total + ' EXP' : '满级'
    mon.stages.slice(1).forEach((name, j) => {
      const stage = document.createElement('span')
      const lock = growth.gates?.[j]
      stage.textContent = lock ? 'Lv.' + lock + ' ？' : name
      stage.classList.toggle('locked', !!lock)
      entry.querySelector('.stages').append(stage)
    })
    list.append(entry)
  }
}

function wire(packet) {
  return JSON.stringify(packet).replace(/[^\x00-\x7F]/g,
    ch => '\\u' + ch.charCodeAt(0).toString(16).padStart(4, '0'))
}

function beep(hz = 580, sec = 0.1) {
  if (!enabled || !ctx) return
  const o = ctx.createOscillator(),
    g = ctx.createGain()
  o.connect(g).connect(ctx.destination)
  o.frequency.value = hz
  g.gain.value = 0.09
  g.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + sec)
  o.start()
  o.stop(ctx.currentTime + sec)
}
function music() {
  const current = state?.fight ? (state.scene.kind === 'duel' ? 'battle' : 'battle_hard') : 'menu'
  if (!enabled) {
    song.pause()
    return
  }
  if (current !== track) {
    song.src = './' + current + '.mp3'
    song.volume = 0.24
    song.loop = true
    track = current
  }
  if (song.paused) song.play().catch(() => {})
}
$('sound').onclick = () => {
  enabled = !enabled
  if (enabled) {
    ctx ??= new AudioContext()
    ctx.resume()
  }
  engine.push({ mute: !enabled })
  $('sound').textContent = enabled ? '音乐 开' : '音乐 关'
  music()
  beep()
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
      beep()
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
  const link = (lanOrigin || location.origin) + location.pathname + '#' + code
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
  engine.stop()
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
  history.replaceState(null, '', location.pathname)
  music()
  home()
}
$('leave').onclick = () => {
  if (confirm('返回标题？')) reset()
}
function home() {
  const prior = safeGet('summer.last')
  ui.innerHTML =
    (roomUrl ? '' : '<button id="lan" class="network-button chip' +
    (lanOrigin ? ' local' : '') +
    '">' +
    '<svg viewBox="0 0 20 20" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M2 7Q10 0 18 7M5 10Q10 5.5 15 10M8 13Q10 11 12 13M10 16h.1"/></svg>' +
    (lanOrigin ? '局域网直连' : roomRoute ? '局域网优先' : '局域网联机') +
    '</button>') +
    '<div class="home"><h3>冒险 · 序章</h3>' +
    btn('create', lanOrigin ? '创建局域网房间' : '创建冒险', 'gold') +
    '<div class="row"><input id="invite" maxlength="8" autocomplete="off" placeholder="好友邀请码" aria-label="邀请码">' +
    btn('join', '加入房间') +
    '</div>' +
    (prior ? btn('resume', '继续冒险 · ' + prior) : '') +
    btn('journal', '伙伴册　' + Object.keys(book).length + ' / ' + partners.length, 'lite') +
    '</div><div class="foot">潮汐镇<br>人物美术 · <a href="https://limezu.itch.io/moderninteriors" target="_blank" rel="noopener noreferrer">LimeZu</a></div>'
  on('lan', networkMenu)
  on('journal', () => journal())
  on('create', () => connect(''))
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
function connect(id) {
  route?.close()
  route = null
  code = id
  overlay('正在连接潮汐镇…')
  const socket = (ws = new WebSocket(
    roomUrl || (location.protocol === 'https:' ? 'wss:' : 'ws:') + '//' + location.host + '/room',
  ))
  let heartbeat
  socket.onopen = () => {
    socket.send(wire({ t: 'prologue', code: id, key: safeGet('summer.' + id), profile }))
    if (roomUrl) heartbeat = setInterval(() => {
      if (socket.readyState === WebSocket.OPEN) socket.send('{"action":"ping"}')
    }, 8000)
  }
  socket.onmessage = (ev) => receive(JSON.parse(ev.data))
  function receive(data) {
    if (socket !== ws) return
    if (route && !route.accept(data)) return
    if (data.error) {
      if (safeGet('summer.last') === id && data.error.includes('不存在')) remember('summer.last', '')
      reset()
      toast(data.error)
      return
    }
    if (data.code) {
      me = data.seat
      code = data.code
      look = me
      engine.started = ''
      remember('summer.' + code, data.key)
      remember('summer.last', code)
      history.replaceState(null, '', location.pathname + '#' + code)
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
    syncBook(old, state)
    if (!state.solo && state.scene.kind !== 'lobby' && !state.online.every(Boolean))
      overlay('好友暂时离线，冒险已暂停', true)
    else pause.hidden = true
    if (old?.fight && !state.fight) engine.stop()
    if (
      state.fight ||
      ['pick', 'recruit'].includes(state.scene.kind) ||
      (state.players[me].partner >= 0 && !state.atPier && !state.marill)
    )
      engine.preload()
    if (state.fight) engine.sync(data)
    const next = JSON.stringify([
      state.rev,
      state.ready,
      state.canSolo,
      state.online,
      state.scene.lit,
      state.fight?.id,
    ])
    if (signature !== next) {
      if (state.rev !== old?.rev) {
        if (['pick', 'recruit'].includes(state.scene.kind))
          choice = [...(state.scene.pending || state.players[me].team)]
        pressed = {}
        stick = null
        walking = false
        stepAt = Date.now()
        beep(800, 0.16)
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
  nick = nick || p.name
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
      '<h2>选择训练家</h2><div class="faces">' +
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
        r[me] ? '取消准备' : state.canSolo ? '双人准备' : '准备出发',
        r[me] || state.canSolo ? '' : 'gold',
      ) +
      (state.canSolo ? btn('solo', '开始单人', 'gold') : '') +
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
  const second = state.scene.kind === 'recruit',
    mine = state.ready[me],
    p = state.players[me]
  const scroll = $('grid')?.scrollTop || 0
  if (mine && Array.isArray(state.scene.pending)) choice = [...state.scene.pending]
  panel(
    '<div class="picker-top"><div class="badge">' +
      (second ? '旧灯塔' : '海风研究所') +
      '</div><h2>' +
      (second ? '带上帮手吗？' : '选一只同行的伙伴') +
      '</h2></div><div class="picks" id="grid">' +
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
      (second && !mine ? '<div id="lineup" role="group"></div>' : '') +
      '<div id="detail" role="status"></div>' +
      btn('ok', '确定', 'gold') +
      '</div>',
    'selection',
  )
  function toggle(i) {
    if (mine || p.owned.includes(i)) return
    if (!second) choice = [i]
    else if (choice.includes(i)) choice = choice.filter((n) => n !== i)
    else if (choice.length === 3) return toast('队伍已满')
    else choice.push(i)
    refresh()
  }
  function refresh() {
    partners.forEach((item, i) => {
      const b = $('pick' + i),
        active = choice.includes(i)
      b.classList.toggle('selected', active)
      b.setAttribute('aria-pressed', active)
      b.disabled = mine || p.owned.includes(i)
      b.querySelector('b').textContent = p.owned.includes(i)
        ? '同行'
        : (active ? '✓ ' : '') + (book[i] ? 'Lv.' + book[i].level : types[item.type][0])
    })
    const lineup = $('lineup')
    if (lineup) {
      lineup.setAttribute('aria-label', '队伍 ' + choice.length + ' / 3')
      lineup.replaceChildren()
      for (let j = 0; j < 3; j++) {
        const id = choice[j]
        const locked = p.owned.includes(id)
        const slot = document.createElement(id == null || locked ? 'span' : 'button')
        lineup.append(slot)
        if (id == null) {
          slot.className = 'empty'
          slot.setAttribute('aria-hidden', 'true')
          continue
        }
        slot.innerHTML = '<canvas width="48" height="48"></canvas>'
        art.portrait(slot.firstChild, id, true)
        if (locked) slot.setAttribute('role', 'img')
        slot.setAttribute('aria-label', (locked ? '同行的' : '移除') + partners[id].name)
        if (!locked) slot.onclick = () => {
          beep()
          toggle(id)
        }
      }
    }
    $('detail').textContent = mine ? '等待' + state.players[1 - me].name + '…' : ''
    $('ok').disabled = !choice.length
    $('ok').textContent = mine
      ? '重新选择'
      : second
        ? '出发'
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
  const p = state.players[me],
    party = $('party')
  if (!party) return
  if (party.dataset.team === p.team.join()) return
  party.dataset.team = p.team.join()
  party.innerHTML = p.team
    .map(
      (id, j) =>
        '<button id="lead' +
        id +
        '" aria-label="' +
        (j ? '设为首发' : '当前首发') +
        partners[id].name +
        '"><canvas width="48" height="48"></canvas>' +
        '<span>Lv.' + (book[id]?.level || 1) + '</span>' +
        '</button>',
    )
    .join('')
  p.team.forEach((id, j) => {
    art.portrait($('lead' + id).firstChild, id, true)
    on('lead' + id, () => {
      if (!j) return journal(id)
      send('lead', id)
    })
  })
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
  if (k === 'pick' || k === 'recruit') return picker()
  if (k === 'retry') {
    // Older live rooms append a tactics tutorial after the first sentence.
    panel('<h3>' + a.text.split('。', 1)[0] + '</h3>' + btn('ok', mine ? wait : '再试一次', 'gold'))
    $('ok').disabled = mine
    on('ok', () => ok())
    return
  }
  if (k === 'talk') {
    ui.innerHTML =
      '<section class="dialog card"><h3>' +
      (a.speaker != null ? '<canvas id="speaker" width="48" height="48"></canvas>' : '') +
      a.who +
      '</h3><p>' +
      a.text +
      '</p>' +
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
  if (k === 'vote') {
    panel(
      '<h3>' +
        a.text +
        '</h3><div class="choice">' +
        (mine ? '<p>' + wait + '</p>' : a.options.map((o, i) => btn('v' + i, o)).join('')) +
        '</div>',
    )
    on('v0', () => ok(0))
    on('v1', () => ok(1))
    return
  }
  if (k === 'photo' || k === 'end') {
    const end = k === 'end',
      p = state.players
    panel(
      (end ? '<h2>出发日</h2>' : '') +
        '<div class="photo"><canvas id="pic" width="320" height="174"></canvas>' +
        p[0].name +
        '　&　' +
        p[1].name +
        '　·　潮汐镇</div>' +
        (end
          ? '<div class="sep">' +
            state.notes.map((v, i) => '<p>' + p[i].name + '　「' + v + '」</p>').join('') +
            '</div><strong>序章 完</strong>'
          : '') +
        '<div class="row">' +
        btn('save', '保存合照') +
        btn('ok', end ? '返回标题' : wait, 'gold') +
        '</div>',
    )
    art.photo($('pic'), p, state.motto)
    $('ok').disabled = mine
    on('save', () => {
      const out = document.createElement('canvas')
      out.width = 960
      out.height = end ? 750 : 620
      const g = out.getContext('2d')
      g.fillStyle = '#fff6d8'
      g.fillRect(0, 0, out.width, out.height)
      g.imageSmoothingEnabled = false
      g.drawImage($('pic'), 18, 18, 924, 502)
      g.fillStyle = '#293644'
      g.font = 'bold 32px sans-serif'
      g.textAlign = 'center'
      g.fillText(p[0].name + ' & ' + p[1].name + '　·　潮汐镇', 480, 582, 890)
      if (end)
        state.notes.forEach((v, i) => g.fillText(p[i].name + '　「' + v + '」', 480, 642 + i * 56, 890))
      const link = document.createElement('a')
      link.href = out.toDataURL()
      link.download = '潮汐镇的合照.png'
      link.click()
    })
    on('ok', () => (end ? reset() : ok()))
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
    ui.innerHTML =
      '<div class="center card stack" id="loading"><h2>' +
      (k === 'duel' ? '劲敌战' : '码头救援') +
      '</h2><div id="progress"></div></div>'
    engine.update()
    return
  }
  const name = places[a.target][2]
  const task = k === 'split' ? (me ? '取回灯芯' : '取回透镜') : a.goal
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
  const pad = $('stick')
  function drag(e) {
    const b = pad.getBoundingClientRect(),
      radius = b.width * 0.29
    const x = e.clientX - b.left - b.width / 2,
      y = e.clientY - b.top - b.height / 2,
      dist = Math.hypot(x, y)
    const r = Math.max(radius, dist)
    stick = dist < radius * 0.16 ? [0, 0] : [x / r, y / r]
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
  if (state.fight) engine.update()
}
$('world').onpointerdown = (e) => {
  if (!$('go') || state.ready[me] || !pause.hidden) return
  const dest = art.position(e.clientX, e.clientY, state.scene.target)
  if (dest === 'goal' && near()) ok()
  else if (dest) send('move', dest)
}
function steer() {
  if (ui.querySelector('dialog[open]') || !$('go') || !pause.hidden || state.ready[me]) return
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
  if (e.target.tagName === 'INPUT' || !pause.hidden || e.metaKey || e.ctrlKey || e.altKey) return
  const k = e.key.toLowerCase()
  if (directions.includes(k) && $('go')) {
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
  const k = e.key.toLowerCase()
  if (pressed[k]) {
    delete pressed[k]
    steer()
  }
}
window.onblur = () => {
  pressed = {}
  stick = null
  if ($('stick')) $('stick').firstChild.style.transform = ''
  steer()
}
setInterval(steer, 88)
let lastDraw = 0
function draw(now = 0) {
  if (now - lastDraw >= (walking || state?.scene.dest ? 14 : 30) || !now) {
    if (!state?.fight || !engine.frame?.classList.contains('active')) art.draw(state, me)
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
      frame.evolutionLocked = !growth || !!growth.gates[unit.evolution_stage - 1]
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
async function boot() {
  try {
    const data = await (await fetch('./info.json')).json()
    roomUrl = data.roomUrl || ''
    lanOrigin = data.lanOrigin || ''
    if (data.direct && !lanOrigin) {
      try {
        roomRoute = (await import('./direct.js')).roomRoute
      } catch {
        // The regular connection works even without the optional LAN transport.
      }
    }
    places = data.places
    partners = data.partners
    await art.init(data)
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
