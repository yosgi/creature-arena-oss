// The album on the title page: a grid of the pictures taken, one of them large, turning to the next,
// deleting after a question.
import { tr } from '../i18n.js'
import * as pad from '../pad.js'
import { stamp } from '../photo/compose.js'
import { store, reason } from '../photo/store.js'
import { ui } from './page.js'
import { beep } from './sound.js'
import { toast, retirePanel } from './panels.js'

const esc = v => String(v).replace(/[&<>"']/g, c => '&#' + c.charCodeAt(0) + ';')
let box = null, kept = null, photos = [], at = -1, asking = false

export async function openAlbum() {
  if (box?.open) return
  box = document.createElement('dialog')
  box.id = 'album'
  box.className = 'card'
  const mine = box
  box.onclose = () => { retirePanel(mine); mine.removeAttribute('id'); if (box === mine) box = null; pad.clear() }
  box.addEventListener('cancel', e => { if (back()) e.preventDefault() })
  box.addEventListener('keydown', e => {
    // Left and right turn pictures directly.
    if (at < 0 || asking || e.repeat && photos.length < 2) return
    const by = { ArrowLeft: -1, ArrowRight: 1, a: -1, d: 1, PageUp: -1, PageDown: 1 }[e.key]
    if (!by) return
    e.preventDefault()
    e.stopPropagation()
    turnAlbum(by)
  })
  ui.append(box)
  at = -1
  asking = false
  photos = []
  frame('', '<div class="albumEmpty">' + tr('正在翻开相册…') + '</div>', '')
  box.showModal()
  try {
    kept = await store()
    photos = await kept.list()
  } catch { if (box === mine) toast(tr('相册打不开，稍后再试。')) }
  if (box === mine && mine.open) grid()
}
function frame(count, body, buttons) {
  box.innerHTML = '<header><h3>' + tr('相册') + '</h3><small>' + count + '</small></header>' + body +
    '<footer>' + buttons + '<button class="lite" data-back>' + tr('返回') + '</button></footer>'
  box.querySelector('[data-back]').onclick = () => { beep('back'); if (!back()) box.close() }
}
// From the question to the picture, from the picture to the grid; false on the grid itself.
function back() {
  if (asking) { asking = false; one(); return true }
  if (at >= 0) { const from = at; at = -1; grid(from); return true }
  return false
}
function grid(from = 0) {
  frame(photos.length ? tr('{n} 张', { n: photos.length }) : '', photos.length ? '<div class="albumGrid"></div>'
    : '<div class="albumEmpty"><b>' + tr('还没有照片') + '</b><span>' + (pad.fingers() ? tr('冒险时点左边的相机，就能拍一张。') : tr('冒险时点左边的相机，或按相机上标的键、手柄中间靠左的小键，就能拍一张。')) + '</span></div>',
  kept?.openFolder ? '<button class="lite" id="albumFolder">' + tr('打开照片文件夹') + '</button>' : '')
  const list = box.querySelector('.albumGrid')
  photos.forEach((p, i) => {
    const b = document.createElement('button')
    b.innerHTML = '<b>' + (esc(p.place) || tr('照片')) + '</b><small>' + stamp(p.at) + '</small>'
    b.prepend(kept.picture(p.id, true))
    b.onclick = () => { beep('confirm'); at = i; one() }
    list.append(b)
  })
  const folder = box.querySelector('#albumFolder')
  if (folder) folder.onclick = () => kept.openFolder().catch(() => toast(tr('文件夹打不开。')))
  pad.clear()
  if (list) { const b = list.children[Math.min(from, photos.length - 1)]; b.scrollIntoView({ block: 'center' }); pad.mark(b) }
}
function one() {
  const p = photos[at]
  frame((at + 1) + ' / ' + photos.length + '　' + (p.place ? esc(p.place) + '　' : '') + stamp(p.at) + (p.names.length ? '　' + p.names.map(esc).join(' & ') : ''), '<div class="albumOne"></div>' +
    (asking ? '<p class="albumAsk">' + tr('删掉这张照片吗？删了就找不回来了。') + '</p>' : ''), asking
    ? '<button id="albumDelete" class="gold">' + tr('删掉') + '</button>'
    : photos.length > 1 ? '<button id="albumPrev">' + tr('‹ 上一张') + '</button><button id="albumNext" class="gold">' + tr('下一张 ›') + '</button><button id="albumAsk" class="lite">' + tr('删除') + '</button>'
      : '<button id="albumAsk" class="lite">' + tr('删除') + '</button>')
  const picture = kept.picture(p.id, false)
  if ('alt' in picture) picture.alt = p.place + ' ' + stamp(p.at)
  box.querySelector('.albumOne').append(picture)
  const on = (id, run) => { const el = box.querySelector('#' + id); if (el) el.onclick = run }
  on('albumPrev', () => turnAlbum(-1))
  on('albumNext', () => turnAlbum(1))
  on('albumAsk', () => { beep('confirm'); asking = true; one() })
  on('albumDelete', remove)
  pad.clear()
  // A question starts on "back", so that pressing on never deletes.
  pad.mark(box.querySelector(asking ? '[data-back]' : '#albumNext, [data-back]'))
}
// Turns to the picture before or after; false when no single picture is open.
export function turnAlbum(by) {
  if (!box?.open || at < 0 || asking || photos.length < 2) return false
  at = (at + by + photos.length) % photos.length
  const key = by < 0 ? '#albumPrev' : '#albumNext'
  one()
  pad.mark(box.querySelector(key))
  beep('pageTurn')
  return true
}
async function remove() {
  const mine = box, p = photos[at]
  this.disabled = true
  try {
    await kept.remove(p.id)
  } catch (e) {
    // Gone already, for instance deleted in the Finder: take it off the page all the same.
    if (e?.code !== 'missing') { toast(reason(null)); if (box === mine) { asking = false; one() } return }
  }
  photos = photos.filter(q => q !== p)
  if (box !== mine) return
  asking = false
  if (photos.length) { at = Math.min(at, photos.length - 1); one() } else { at = -1; grid() }
}
