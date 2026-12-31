// Title page: continuing or starting an adventure, saves, and the menus for playing with friends.
import { tr } from '../i18n.js'
import { CODE, pageUrl, saveLabel, saveMode, savesFor } from '../modes.js'
import { couchSeat, $, ui, rawGet } from './page.js'
import { partners, roomRoute, lanOrigin, roomUrl, refused, updateSession } from './session.js'
import { toast, btn, on, retirePanel, openPanel } from './panels.js'
import { discoveries, journal } from './companions.js'
import { connect } from './connection.js'
import { languageRow, fillLanguages } from './language_choice.js'
import { openAlbum } from './album.js'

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
function networkMenu() {
  if (lanOrigin) {
    openPanel(
      '<h2>' + tr('局域网直连') + '</h2><span class="lan-host">' + new URL(lanOrigin).host + '</span><small>' + tr('同一 Wi-Fi 下可扫码或凭邀请码加入。请保持主机运行。') + '</small>',
    )
    return
  }
  const automatic = roomRoute
    ? '<h2>' + tr('局域网优先') + '</h2><small>' + tr('连上主机所在的 Wi-Fi，允许浏览器访问本地网络。无法直连时自动切回在线连接。') + '</small><details><summary>' + tr('备用入口 · 独立局域网房间') +
      '</summary><div class="stack"><small>' + tr('独立房间的邀请码与本页不通用。') + '</small>'
    : '<h2>' + tr('局域网联机') + '</h2><small>' + tr('请连接主机所在的 Wi-Fi。') + '</small>'
  const dialog = openPanel(
    automatic + btn('lanHost', tr('在这台电脑上打开'), 'gold') + '<form class="stack"><label>' + tr('加入好友的局域网') + '<input id="lanAddress" placeholder="' +
      tr('主机地址或邀请链接') + '" autocomplete="off" autocapitalize="off" spellcheck="false" maxlength="80"></label><button type="submit" id="lanJoin">' +
      tr('连接主机') + '</button><div class="hint" role="status" id="lanHelp"></div></form>' + (roomRoute ? '</div></details>' : ''),
  )
  on('lanHost', () => location.assign('http://127.0.0.1:8870/'))
  dialog.querySelector('form').onsubmit = (event) => {
    event.preventDefault()
    const address = localDestination($('lanAddress').value)
    if (address) location.assign(address)
    else $('lanHelp').textContent = tr('请填写房主显示的局域网地址或完整邀请链接')
  }
}
export function home() {
  if (couchSeat === 2) {
    ui.innerHTML = '<section class="center card stack couch-wait"><h2>2P</h2>' + (refused
      ? '<p>' + refused + '</p><small>' + tr('这份存档 2P 进不来。想接着玩：1P 点「离开」→「返回选模式」→「继续冒险」。想两个人同屏：点「离开」后开始新冒险。') + '</small></section>'
      : '<p>' + tr('等 1P 选好存档或开新冒险，这边会自动加入。') + '</p><small>' + tr('插上第二个手柄后按任意键即可接管 2P。') + '</small></section>')
    return
  }
  updateSession({ mode: '' })
  // Only the Mac app contains the battle arena. Its window opens in place of this one.
  const arena = window.webkit?.messageHandlers?.arena
  const { prior, archive } = savesFor(couchSeat === 1, rawGet)
  const saves = archive.length ? btn('archives', (prior ? tr('其他存档') : tr('存档')) + ' · ' + archive.length, 'lite') : ''
  // Whoever has an adventure already goes on with it: the ways to begin another, what was collected
  // and the languages wait behind one button each.
  ui.innerHTML = '<div class="home">' + (couchSeat
    ? '<h3>' + tr('同屏双人') + '</h3>' + (prior ? btn('resume', tr('继续冒险') + ' · ' + prior, 'gold') : '') +
      btn('explore', tr('开始新冒险'), prior ? '' : 'gold') + saves + btn('openAlbum', tr('相册'), 'lite') + btn('modes', tr('返回选模式'), 'lite') + languageRow()
    : '<h3>' + tr('潮汐镇') + '</h3>' + (prior
      ? pick('resume', tr('继续冒险'), saveLabel(prior, rawGet), 'gold') +
        pick('newTrip', tr('开始新冒险'), canCouch() ? tr('单人、同屏双人、好友联机') : tr('单人、好友联机'))
      : modePicks('gold')) +
      (arena ? pick('openArena', tr('对战竞技场'), tr('组队闯关、孵蛋、收集图鉴')) : '') + '<div class="row">' + saves +
      btn('collected', tr('收藏'), 'lite') + (prior ? btn('languages', tr('语言'), 'lite') : '') + '</div>' + (prior ? '' : languageRow())) +
    '</div>' + (couchSeat ? '<p class="couchNote"><b>2P</b>' + tr('会自动加入 · 第二个手柄按任意键就能接管') + '</p>' : '')
  fillLanguages(ui)
  on('openAlbum', () => openAlbum())
  on('newTrip', () => {
    openPanel('<h3>' + tr('开始新冒险') + '</h3>' + modePicks())
    onModes()
  })
  on('collected', () => {
    const dlg = openPanel('<h3>' + tr('收藏') + '</h3>' +
      btn('journal', tr('首发伙伴　{seen} / {all}', { seen: discoveries.size, all: partners.length })) + btn('openAlbum', tr('相册')))
    for (const [id, open] of [['journal', journal], ['openAlbum', openAlbum]]) on(id, () => { dlg.close(); retirePanel(dlg); open() })
  })
  on('languages', () => fillLanguages(openPanel('<h3>' + tr('语言') + '</h3>' + languageRow())))
  on('archives',()=>{
    const dlg=openPanel('<h3>' + tr('冒险存档') + '</h3>' + archive.map(k=>btn('save'+k,saveLabel(k,rawGet))).join(''))
    for(const k of archive)on('save'+k,()=>{dlg.close();retirePanel(dlg);resume(k)})
  })
  on('explore', () => connect(''))
  on('resume', () => resume(prior))
  on('modes', () => parent.location.assign(pageUrl('./', parent.location.search)))
  onModes()
  on('openArena', () => arena.postMessage(''))
}
const pick = (id, name, note, cls = '') =>
  '<button id="' + id + '" class="mode ' + cls + '"><b>' + name + '</b><small>' + note + '</small></button>'
// The ways to begin an adventure, on the title page itself or in a panel over it.
const modePicks = (first = '') => pick('modeSolo', tr('单人冒险'), tr('AI 同伴陪你一起'), first) +
  (canCouch() ? pick('modeCouch', tr('同屏双人'), tr('一台电脑两个人')) : '') + pick('modeFriends', tr('好友联机'), tr('各用各的设备'))
function onModes() {
  const leave = () => {
    const dlg = $('modeSolo').closest('dialog')
    if (dlg) { dlg.close(); retirePanel(dlg) }
  }
  on('modeSolo', () => {
    leave()
    updateSession({ mode: 'solo' })
    connect('')
  })
  on('modeCouch', () => location.assign(pageUrl('./couch.html', location.search)))
  on('modeFriends', () => { leave(); friendsMenu() })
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
    '<h3>' + tr('好友联机') + '</h3>' + (inApp ? '<small>' + tr('和不在身边的好友玩：点屏幕顶部菜单「冒险 → 线上冒险」（⌘2），再选好友联机。') + '</small>' : '') +
      btn('explore', lanOrigin ? tr('创建局域网房间') : tr('创建房间'), 'gold') + '<div class="row"><input id="invite" maxlength="8" autocomplete="off" placeholder="' +
      tr('好友邀请码') + '" aria-label="' + tr('邀请码') + '">' + btn('join', tr('加入房间')) + '</div>' +
      (roomUrl ? '' : btn('lan', lanOrigin ? tr('局域网直连') : roomRoute ? tr('局域网优先') : tr('局域网联机'), lanOrigin ? 'lite local' : 'lite')),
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
    if (!CODE.test(s)) return toast(tr('请填写 8 位邀请码'))
    go(s)
  })
  $('invite').onkeydown = (e) => {
    if (e.key === 'Enter') $('join').click()
  }
}
