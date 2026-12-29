// Entry point of the game page: loads the server's facts and pictures, chooses the screen for each
// room state and connects the modules in game/ to each other. Everything a screen does itself
// lives in those modules.
import { tr, localized, translatePage } from './i18n.js'
import { CODE } from './modes.js'
import { exitCopy } from './popup.js'
import * as field from './field.js'
import * as art from './art.js'
import { startPainter } from './world.js'
import * as ceremony from './ceremony.js'
import { couchSeat, couchHost, ui, pause, $, safeGet } from './game/page.js'
import './ui_size.js'
import { setServerInfo, ws, state, me, send } from './game/session.js'
import { enabled, soundRunning, onSoundSwitch, unlockSound, beep, setMusic } from './game/sound.js'
import { toast, hideToast, btn, on, panel } from './game/panels.js'
import { bindStick } from './game/walking.js'
import './game/host_view.js'
import { battleBackdrop } from './game/battle_backdrop.js'
import { intro, startIntro } from './game/battle_start.js'
import { engine, warm } from './game/arena.js'
import './game/controller.js'
import './game/keyboard.js'
import './game/couch_api.js'
import { loadDiscoveries } from './game/companions.js'
import { picker } from './game/partner_picker.js'
import { bindScreens, connect, routeLabel } from './game/connection.js'
import { home } from './game/title.js'
import { lobby } from './game/lobby.js'
import { evolutions, resultAsked, wildResult } from './game/result_screen.js'
import { refreshPrefs } from './game/settings.js'
import { draw } from './game/frame.js'
import { refreshCamera } from './game/photo.js'

function paint() {
  const a = state.scene, k = a.kind
  if (ui.dataset.kind && ui.dataset.kind !== k && !['lobby','pick','field'].includes(ui.dataset.kind)) {
    const previous = ui.querySelector(':scope > .dialog.card, :scope > .center.card:not(#loading)')
    if (previous) exitCopy(previous, ui.dataset.kind === 'wildResult')
  }
  ui.dataset.kind = k
  if (k !== 'field') field.leaveTown()
  if (k !== 'wildFight') intro.stop()
  if (k === 'lobby') return lobby()
  if (k === 'pick') return picker()
  if (k === 'field') {
    field.mount(ui, send, toast, beep, art.portrait, evolutions, hideToast)
    bindStick()
    return
  }
  if (k === 'wildResult') return wildResult(a)
  if (k === 'wildFight') {
    hideToast()
    ui.innerHTML = '<div class="center card stack behind" id="loading"><h2>' +
      (a.trial || tr('野外对战 · {mon}', { mon: field.formName(a.key) })) +
      '</h2><div id="progress"></div></div>'
    field.battleUI(ui, a, send)
    battleBackdrop()
    startIntro(a, engine)
    engine.update()
  }
}
function update() {
  refreshCamera()
  routeLabel()
  if (state.scene.kind === 'field') {
    field.update(state, me)
    return
  }
  if (state.scene.kind === 'wildResult') resultAsked(state.scene)
  if (state.scene.kind === 'wildFight') field.updateBattle(state.scene)
  if (state.fight) engine.update()
}
field.bindTitles({
  blocked: () => !ws || !pause.hidden || ceremony.active() || warm.covered || !!couchHost()?.covered?.(),
  host: couchHost,
  seat: couchSeat,
})
translatePage()
async function boot() {
  try {
    if (!couchSeat) startPainter()
    const data = await (await fetch(localized('./info.json'))).json()
    let direct
    if (data.direct && !data.lanOrigin) {
      try {
        direct = (await import('./direct.js')).roomRoute
      } catch {
        // The regular connection works even without the optional LAN transport.
      }
    }
    setServerInfo(data, direct)
    loadDiscoveries()
    await art.init(data)
    if (couchSeat === 2) $('sound').hidden = true
    // The remembered music switch; browsers stay silent until the first click or key (see the
    // unlock below). Seat 2 plays no music and ignores its stored switch, or the mp3s would play
    // twice.
    if (couchSeat !== 2 && safeGet('prologue.music') === '1') setMusic(true)
  } catch {
    panel('<p>' + tr('素材加载中断') + '</p>' + btn('reload', tr('重新载入')))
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
bindScreens({ home, paint, update })
onSoundSwitch(refreshPrefs)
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
