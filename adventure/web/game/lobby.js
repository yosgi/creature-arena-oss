// Lobby before departure: trainer, name, invitation and start.
import { tr } from '../i18n.js'
import { couchReadyLine, saveMode } from '../modes.js'
import * as art from '../art.js'
import { couchSeat, $, rawGet } from './page.js'
import {
  roomRoute, lanOrigin, trainerNames, state, me, code, mode, draft, send, ok
} from './session.js'
import { toast, btn, on, panel, openPanel } from './panels.js'
import { share, lanInvitation } from './invite.js'
import { leaveSetup } from './connection.js'

function randomTrainerName(appearance, previous = '') {
  const pool = trainerNames[appearance % 2] || []
  const other = state?.players?.[1 - me]?.name
  const options = pool.filter(name => name !== previous && name !== other)
  const available = options.length ? options : pool
  return available[Math.floor(Math.random() * available.length)] || (appearance % 2 ? tr('小薇') : tr('阿曜'))
}
let previewStep = -1,
  previewStarted = 0
export function lobby() {
  const r = state.ready,
    other = state.players[1 - me],
    p = state.players[me]
  // Random names follow the chosen look; typed names and those from a save stay.
  if (!draft.nick && !draft.edited) {
    draft.nick = p.name || randomTrainerName(draft.look)
    draft.edited = !!p.name
  }
  if (r[me]) {
    draft.look = p.look
    draft.nick = p.name
  }
  // Solo from the title page: no invitation and no ready state, just choose a trainer and start.
  const alone = !couchSeat && state.canSolo && (mode === 'solo' || saveMode(code, rawGet) === 'solo')
  const inviting = lanOrigin && state.canSolo && !alone
  panel(
    (alone || couchSeat ? '' : '<div class="invite">' +
      (lanOrigin ? '<small class="network-tag">' + tr('局域网') + '</small>' : '') +
      (roomRoute ? '<div class="room-line">' : '') +
      '<strong id="roomcode">' +
      code +
      '</strong>' +
      (roomRoute ? '<small id="route" role="status"></small></div>' : '') +
      (inviting ? btn('showqr', tr('扫码邀请')) : '') +
      btn('copy', inviting ? tr('复制链接') : tr('复制邀请链接')) +
      '</div>') +
      (inviting ? lanInvitation() : '') + '<h2>' + tr('{what} · 选择训练家', { what: alone ? tr('单人冒险') : couchSeat ? couchSeat + 'P' : tr('好友联机') }) +
      '</h2><div class="faces">' +
      Array.from(
        { length: 8 },
        (_, i) =>
          '<button aria-label="' + (i % 2 ? tr('女性形象') : tr('男性形象')) + ' ' +
          (i + 1) +
          '" id="look' +
          i +
          '"><canvas width="56" height="68"></canvas></button>',
      ).join('') +
      '</div><div class="trainer-name-row"><input id="name" maxlength="8" placeholder="' + tr('你的名字') + '" aria-label="' + tr('你的名字') +
      '" autocomplete="off">' + btn('randomName', tr('随机名字')) + '</div><small id="friend">' +
      (alone
        ? tr('AI 同伴会一路跟着你，一起打野外战斗和道馆')
        : couchSeat
        ? couchReadyLine(couchSeat, r[me], r[1 - me], state.online[1 - me], document.documentElement.hasAttribute('data-gamepad'))
        : state.canSolo
        ? tr('等待好友加入…')
        : !state.online[1 - me]
          ? tr('等待对方重新连接')
          : r[1 - me]
            ? tr('{name} 已经准备好', { name: other.name })
            : tr('好友正在选择角色')) +
      '</small><div class="row">' +
      (alone ? '' : btn(
        'ready',
        r[me] ? tr('取消准备') : state.canSolo && !couchSeat ? tr('双人准备') : tr('准备出发'),
        r[me] || (state.canSolo && !couchSeat) ? '' : 'gold',
      )) +
      (state.canSolo && !couchSeat ? btn('solo', alone ? tr('出发') : tr('开始单人'), 'gold') : '') + '</div>' +
      (couchSeat === 2 ? '' : btn('lobbyBack', tr('返回'), 'lite')),
    inviting ? 'lan-lobby' : '',
  )
  function faces() {
    previewStarted = performance.now()
    previewStep = -1
    for (let i = 0; i < 8; i++) {
      const b = $('look' + i)
      b.className = draft.look === i ? 'selected' : ''
      b.disabled = r[me] && i !== draft.look
      b.setAttribute('aria-pressed', String(draft.look === i))
      art.previewTrainer(b.firstChild, i)
      on(b.id, () => {
        if (i !== draft.look && !draft.edited) {
          draft.nick = randomTrainerName(i, draft.nick)
          $('name').value = draft.nick
        }
        draft.look = i
        faces()
      })
    }
  }
  faces()
  $('name').value = draft.nick
  $('name').disabled = r[me]
  $('name').oninput = (e) => {
    draft.nick = e.target.value
    draft.edited = true
  }
  $('randomName').disabled = r[me]
  on('randomName', () => {
    draft.nick = randomTrainerName(draft.look, draft.nick)
    draft.edited = false
    $('name').value = draft.nick
  })
  on('lobbyBack', leaveSetup)
  on('copy', share)
  on('showqr', () => openPanel(lanInvitation() + '<strong>' + tr('房间码　{code}', { code }) + '</strong>'))
  on('solo', () => {
    const name = draft.nick.trim() || randomTrainerName(draft.look)
    if (!/^[\p{L}\p{N} ·_-]{1,8}$/u.test(name)) return toast(tr('取一个 1 至 8 字的名字吧'))
    send('solo', { name, look: draft.look })
  })
  on('ready', () => {
    if (r[me]) return send('cancel')
    const name = draft.nick.trim() || randomTrainerName(draft.look)
    if (!/^[\p{L}\p{N} ·_-]{1,8}$/u.test(name)) return toast(tr('取一个 1 至 8 字的名字吧'))
    ok({ name, look: draft.look })
  })
}
// The chosen trainer turns round once after being picked (called every frame in the lobby).
export function animatePreview(now) {
  const frame = Math.min(6, Math.max(0, Math.floor((now - previewStarted) / 110)))
  if (frame === previewStep) return
  const preview = $('look' + draft.look)
  if (preview) art.previewTrainer(preview.firstChild, draft.look, frame < 6 ? frame : null)
  previewStep = frame
}
