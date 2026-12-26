// Connection to the room: joining, reconnecting, leaving, and what each packet from the server
// sets off. Which screen follows is decided by game.js (bindScreens).
import { tr, language } from '../i18n.js'
import { pageUrl, saveMode } from '../modes.js'
import { exitCopy } from '../popup.js'
import * as field from '../field.js'
import * as art from '../art.js'
import * as north from '../north.js'
import * as meadow from '../maps/windmill_meadow_story.js'
import * as lake from '../maps/starfall_lake_story.js'
import { answerCues } from '../maps/starfall_lake_answers.js'
import * as pad from '../pad.js'
import * as build from '../build.js'
import { couchSeat, storePrefix, ui, pause, $, safeGet, rawGet, remember } from './page.js'
import {
  roomRoute, roomUrl, clientBuild, ws, route, state, me, code, mode, updateSession, draft, wire,
  send, localSharedFight
} from './session.js'
import { beep, music } from './sound.js'
import { flashSave, toast, hideToast, btn, on, openPanel } from './panels.js'
import { releaseKeys, resetSteps } from './walking.js'
import { syncBook } from './companions.js'
import { noteTime } from './battle_start.js'
import { engine, warm } from './arena.js'
import { share } from './invite.js'
import { startChoice } from './partner_picker.js'

// After noticing that this page's code is old, no game data is handled any more.
let stale = false
let signature = '', nickRoom = ''
// There is no running. A save that still has it switched on is reset once on entering the field;
// the server keeps the run field for older clients.
let runSynced = false
function syncRun() {
  if (runSynced || state?.scene.kind !== 'field') return
  runSynced = true
  if (state.players[me]?.run) send('run', false)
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
  updateSession({ ws: null })
  old?.close()
  if (couchSeat === 1) parent.location.replace(pageUrl('./', parent.location.search) + '#' + id)
}
// The screens that follow the room (set by game.js): home shows the title, paint draws a new
// state's screen, update refreshes the current one.
let screens = null
export function bindScreens(next) {
  screens = next
}
export function reset() {
  field.reset()
  engine.stop()
  hideToast()
  route?.close()
  updateSession({ route: null })
  ui.removeAttribute('data-kind')
  ui.removeAttribute('data-step')
  releaseKeys()
  const old = ws
  updateSession({ ws: null })
  old?.close()
  updateSession({ state: null })
  signature = ''
  pause.hidden = true
  $('leave').hidden = true
  history.replaceState(null, '', location.pathname + location.search)
  music()
  screens.home()
}
$('leave').onclick = () => {
  // Ask in a panel of our own: controllers cannot reach the browser's confirm, and some app windows
  // do not show it.
  if (ui.querySelector('#leaveYes')) return
  const dlg = openPanel('<h3>' + tr('返回标题？') + '</h3>' + btn('leaveYes', tr('确认离开')))
  on('leaveYes', () => { dlg.close(); $('lobbyBack') ? leaveSetup() : reset() })
  const stay = $('lanClose')
  if (document.documentElement.hasAttribute('data-gamepad')) pad.mark(stay)
  else stay.focus()
}
// Back from the lobby to the title. This adventure has not started and must not take the place of
// "continue".
let fresh = null
export function leaveSetup() {
  if (fresh?.code === code) {
    remember('summer.last', fresh.last)
    try { localStorage.removeItem(storePrefix + 'wild.mode.' + code) } catch {}
  }
  fresh = null
  reset()
}
function overlay(text, invite = false) {
  pause.hidden = false
  pause.innerHTML =
    '<div class="card stack"><h3>' +
    text +
    '</h3>' +
    (invite ? '<strong>' + tr('邀请码 {code}', { code }) + '</strong>' + btn('copy2', tr('复制好友链接'), 'gold') : '') +
    btn('back', tr('返回标题'), 'lite') +
    '</div>'
  on('copy2', share)
  on('back', reset)
}
// sessionStorage may be unavailable (private mode, sandboxed iframes): treat it as empty, at worst
// reloading a few more times.
function tabStorage() {
  try { return window.sessionStorage } catch { return null }
}
// This page runs old code: leave the room, stop handling data, tell the player and reload (the
// whole couch page).
function outdated(verdict, socket) {
  stale = true
  updateSession({ ws: null })
  try { socket.close() } catch {}
  route?.close()
  updateSession({ route: null })
  pause.hidden = false
  pause.innerHTML = '<div class="card stack" id="buildStale" data-action="' + verdict.action + '"><h3>' + verdict.text + '</h3></div>'
  setTimeout(() => build.reloadTarget(window).location.reload(), verdict.delay)
}
export function connect(id) {
  if (stale) return
  route?.close()
  updateSession({ route: null, code: id })
  overlay(tr('正在连接冒险房间…'))
  const socket = new WebSocket(
    roomUrl || (location.protocol === 'https:' ? 'wss:' : 'ws:') + '//' + location.host + '/room',
  )
  updateSession({ ws: socket })
  let heartbeat
  socket.onopen = () => {
    socket.send(wire({ t: 'prologue', chapter: 'wild', code: id, key: safeGet('summer.' + id), lang: language }))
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
        updateSession({ refused: data.error })
        // Someone else has the other seat, so this is an online save; "continue" will open it with
        // the online page.
        if (data.reason === 'full' && !saveMode(id, rawGet)) try { localStorage.setItem('wild.mode.' + id, 'friends') } catch {}
      }
      if (safeGet('summer.last') === id && data.reason === 'missing') remember('summer.last', '')
      reset()
      toast(data.error)
      return
    }
    if (data.code) {
      updateSession({ refused: '' })
      const verdict = build.decide(clientBuild, data.build, tabStorage())
      if (verdict.action !== 'ok') return outdated(verdict, socket)
      build.settle(data.build, tabStorage())
      resumed()
      // Solo was chosen and the page reloaded before departure: stay in the solo lobby.
      if (!id && mode === 'solo') remember('wild.mode.' + data.code, 'solo')
      updateSession({ me: data.seat, code: data.code })
      if (nickRoom !== code) {
        nickRoom = code
        draft.nick = ''
        draft.edited = false
      }
      field.room(code)
      runSynced = false
      draft.look = me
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
        updateSession({ route: roomRoute(socket, receive, routeLabel) })
        route.start()
      }
      return
    }
    // The second place of a solo save belongs to an AI companion and 2P can never join: switch to
    // the solo page.
    if (couchSeat && data.solo) return leaveCouch()
    let old = state
    updateSession({ state: data, stateAt: performance.timeOrigin + performance.now() })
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
      art.loadWild(keys).catch(()=>toast(tr('部分伙伴图像加载失败')))
      for(const [cue,o] of [...north.sounds(state,me),...meadow.sounds(state,me),...lake.sounds(state,me),...answerCues(state,me)])beep(cue,0,0,o)
    }
    if (!state.solo && state.scene.kind !== 'lobby' && !state.online.every(Boolean) &&
        (state.scene.duel || state.scene.kind === 'pick'))
      overlay(tr('好友暂时离线，冒险已暂停'), true)
    else if (!pause.hidden) {
      const card = pause.querySelector('.card')
      if (card) exitCopy(card)
      pause.hidden = true
    }
    if (state.scene.kind === 'field') noteTime(state.scene.minutes ?? 720, state.scene.trip?.sky || '')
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
    // Whoever plays online sees a loading screen until their first place is painted.
    if (!couchSeat && state.scene.kind === 'field') warm.arrive(() => state?.scene.kind !== 'field' || !field.arriving())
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
        if (state.scene.kind === 'pick') startChoice()
        // Still walking in the field while only the story moved on: the player does not stop.
        resetSteps(state.scene.kind === 'field' && old?.scene.kind === 'field')
        if (state.scene.kind === 'wildResult') {
          if (state.scene.badge) beep('badge')
          else beep(state.scene.result === 'victory' ? 'knockDown' : state.scene.result === 'loss' ? 'loss' : 'confirm')
        } else beep('confirm')
      }
      signature = next
      screens.paint()
      music()
    } else if (state.scene.kind === 'field') music() // opening a story point may not change rev, so report the mood with every field packet
    screens.update()
  }
  socket.onclose = (e) => {
    clearInterval(heartbeat)
    if (ws !== socket) return
    route?.close()
    updateSession({ route: null })
    if (e.code === 4000) {
      reset()
      toast(tr('这个角色已在另一窗口打开'))
      return
    }
    if (!code) {
      reset()
      toast(tr('没有连上服务器，请重试'))
      return
    }
    overlay(tr('网络中断，正在重连…'))
    setTimeout(() => {
      if (ws === socket) connect(code)
    }, 1900)
  }
}
export function routeLabel() {
  const label = $('route')
  if (!route || !label) return
  const local = route.status === 'local'
  const paired = state?.online[1 - me]
  const peerLocal = paired && state.localSeats?.[1 - me]
  label.dataset.route = route.status
  label.textContent = route.status === 'checking' ? tr('正在尝试局域网直连…')
    : local && peerLocal ? tr('双方已通过局域网直连')
    : !paired ? (local ? tr('已通过局域网直连') : tr('在线连接'))
    : tr('我方{mine} · 好友{theirs}', { mine: local ? tr('局域网') : tr('在线'), theirs: peerLocal ? tr('局域网') : tr('在线') })
}
