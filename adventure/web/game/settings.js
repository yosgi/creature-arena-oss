// Settings page of the field menu: sound, TV mode and leaving.
import { tr } from '../i18n.js'
import * as pad from '../pad.js'
import { couchSeat, couchHost, $ } from './page.js'
import { state } from './session.js'
import { TV_LABEL, tvPref, setTv } from './tv_mode.js'
import { enabled, audio, beep, music, setMusic } from './sound.js'
import { engine } from './arena.js'
import * as timing from './timing.js'
import { reset } from './connection.js'
import { languageRow, fillLanguages } from './language_choice.js'

let prefsBox = null
export function refreshPrefs() {
  if (prefsBox?.isConnected) fillPrefs(prefsBox)
}
function fillPrefs(box) {
  prefsBox = box
  const vol = Math.round(audio.getVolumes().master * 100)
  if (!box.hasChildNodes()) box.innerHTML = '<h3>' + tr('设置') + '</h3><section class="prefGroup"><h4>' + tr('声音') + '</h4>' +
    (couchSeat === 2 ? '' : '<div class="prefRow"><span>' + tr('音乐') + '</span><button id="prefMusic" aria-pressed="' + enabled + '">' + (enabled ? tr('开') : tr('关')) + '</button></div>') +
    '<div class="prefRow"><span>' + tr('音量') + ' <b id="prefVolume">' + vol + '%</b></span><button id="volDown" aria-label="' + tr('音量减小') +
    '">－</button><button id="volUp" aria-label="' + tr('音量增大') + '">＋</button></div></section><section class="prefGroup"><h4>' + tr('显示') +
    '</h4><div class="prefRow"><span>' + tr('电视模式') + '</span><button id="prefTv">' + TV_LABEL[tvPref()] +
    '</button></div>' + (state?.scene.kind === 'field' ? '<div class="prefRow"><span>' + tr('战斗按键时机') + '</span><button id="prefTiming">' + timing.MODES[timing.mode()] + '</button></div>' : '') +
    (couchSeat === 2 ? '' : '<div class="prefRow"><span>' + tr('语言') + '</span>' + languageRow() + '</div>') +
    '</section><section class="prefGroup"><h4>' + tr('冒险') + '</h4><div class="prefRow pref-exit"><span>' + tr('返回标题画面') +
    '</span><button id="prefLeave">' + tr('返回标题') + '</button></div><section id="prefLeaveAsk" hidden><p>' +
    (couchSeat ? tr('结束本地双人冒险并返回标题？') : tr('结束冒险并返回标题？')) + '</p><div class="prefRow"><button id="prefLeaveCancel">' + tr('取消') +
    '</button><button id="prefLeaveConfirm">' + tr('确认离开') + '</button></div></section></section>'
  fillLanguages(box)
  if ($('prefMusic')) {
    $('prefMusic').textContent = enabled ? tr('开') : tr('关')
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
  if ($('prefTiming')) $('prefTiming').onclick = () => {
    const order = Object.keys(timing.MODES), next = order[(order.indexOf(timing.mode()) + 1) % order.length]
    timing.setMode(next)
    $('prefTiming').textContent = timing.MODES[next]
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
