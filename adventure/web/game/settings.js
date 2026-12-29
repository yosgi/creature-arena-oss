// Settings page of the field menu: sound, interface size and leaving.
import { tr } from '../i18n.js'
import * as pad from '../pad.js'
import { couchSeat, couchHost, $ } from './page.js'
import { state } from './session.js'
import { uiSize, sizeRange, setUiSize, STEP } from '../ui_size.js'
import { enabled, audio, beep, music, setMusic } from './sound.js'
import { engine } from './arena.js'
import * as timing from './timing.js'
import { reset } from './connection.js'
import { languageRow, fillLanguages } from './language_choice.js'

const VOLUMES = [['master', tr('总音量')], ['music', tr('音乐音量')], ['sfx', tr('音效音量')]]
let prefsBox = null
export function refreshPrefs() {
  if (prefsBox?.isConnected) fillPrefs(prefsBox)
}
function fillPrefs(box) {
  prefsBox = box
  const vol = VOLUMES.map(([kind]) => Math.round(audio.getVolumes()[kind] * 100))
  const row = (name, control, about = '') => '<div class="prefRow"><span>' + name + (about ? '<small>' + about + '</small>' : '') + '</span>' + control + '</div>'
  if (!box.hasChildNodes()) box.innerHTML = '<section class="prefGroup"><h4>' + tr('声音') + '</h4>' +
    (couchSeat === 2 ? '' : row(tr('音乐'), '<button id="prefMusic"></button>')) +
    VOLUMES.map(([kind, label]) => couchSeat === 2 && kind === 'music' ? '' : row(label, '<button id="' + kind + 'Down" aria-label="' + label + ' －">－</button><i class="volBar" id="' + kind +
      'Bar"><b></b></i><button id="' + kind + 'Up" aria-label="' + label + ' ＋">＋</button>')).join('') + '</section><section class="prefGroup"><h4>' + tr('显示和操作') + '</h4>' +
    row(tr('界面大小'), '<button id="sizeDown" aria-label="' + tr('界面大小') + ' －">－</button><i class="volBar" id="sizeBar"><b></b></i><button id="sizeUp" aria-label="' + tr('界面大小') + ' ＋">＋</button>') +
    (state?.scene.kind === 'field' ? row(tr('看准时机出牌'), '<button id="prefTiming">' + timing.MODES[timing.mode()] + '</button>', tr('牌亮起来时，等牌边走满一圈再按：挡得更多，还退回一些能量。关掉后，双人对战里两边也不能一起放大招。')) : '') +
    (couchSeat === 2 ? '' : row(tr('语言'), languageRow())) +
    '</section><section class="prefGroup"><div class="prefRow pref-exit"><span>' + tr('返回标题画面') +
    '</span><button id="prefLeave">' + tr('返回标题') + '</button></div><section id="prefLeaveAsk" hidden><p>' +
    (couchSeat ? tr('结束本地双人冒险并返回标题？') : tr('结束冒险并返回标题？')) + '</p><div class="prefRow"><button id="prefLeaveCancel">' + tr('取消') +
    '</button><button id="prefLeaveConfirm">' + tr('确认离开') + '</button></div></section></section>'
  fillLanguages(box)
  if ($('prefMusic')) {
    $('prefMusic').textContent = enabled ? tr('开') : tr('关')
    $('prefMusic').setAttribute('aria-pressed', enabled)
    $('prefMusic').onclick = () => setMusic(!enabled)
  }
  const size = uiSize(), { min, max } = sizeRange()
  $('sizeBar').firstChild.style.width = Math.round((size - min) / (max - min) * 100) + '%'
  $('sizeBar').dataset.value = Math.round(size * 100) + '%'
  for (const [id, d] of [['sizeDown', -STEP], ['sizeUp', STEP]]) {
    $(id).setAttribute('aria-disabled', d < 0 ? size <= min : size >= max)
    $(id).onclick = () => {
      // Another page of this screen may have changed it since. At the end a press changes nothing, or
      // it would replace a larger choice that only this window is too small for.
      const now = uiSize(), range = sizeRange()
      if (d < 0 ? now <= range.min : now >= range.max) return
      setUiSize(now + d)
      refreshPrefs()
      beep()
    }
  }
  VOLUMES.forEach(([kind], i) => {
    if (!$(kind + 'Bar')) return
    $(kind + 'Bar').firstChild.style.width = vol[i] + '%'
    $(kind + 'Bar').dataset.value = vol[i] + '%'
    for (const [id, d] of [['Down', -0.1], ['Up', 0.1]]) {
      const button = $(kind + id)
      // Not disabled at the end: the cursor would jump away.
      button.setAttribute('aria-disabled', d < 0 ? vol[i] <= 0 : vol[i] >= 100)
      button.onclick = () => {
        audio.setVolumes({ [kind]: Math.round(Math.min(1, Math.max(0, audio.getVolumes()[kind] + d)) * 10) / 10 })
        engine.mixAudio()
        music()
        refreshPrefs()
        beep()
      }
    }
  })
  if ($('prefTiming')) $('prefTiming').onclick = () => {
    const order = Object.keys(timing.MODES), next = order[(order.indexOf(timing.mode()) + 1) % order.length]
    timing.setMode(next)
    $('prefTiming').textContent = timing.MODES[next]
  }
  $('prefLeave').onclick = () => {
    $('prefLeaveAsk').hidden = false
    $('prefLeave').parentElement.hidden = true
    pad.mark($('prefLeaveCancel'))
  }
  $('prefLeaveCancel').onclick = () => {
    $('prefLeaveAsk').hidden = true
    $('prefLeave').parentElement.hidden = false
    pad.mark($('prefLeave'))
  }
  $('prefLeaveConfirm').onclick = () => {
    if (couchSeat && couchHost()) couchHost().leave()
    else reset()
  }
}
addEventListener('prologue:prefs', (e) => fillPrefs(e.detail))
// The size changes with the window, and when the other player sets it.
addEventListener('resize', refreshPrefs)
