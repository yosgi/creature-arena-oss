// The companion book of the title page and the page's memory of creatures met and befriended.
import * as art from '../art.js'
import * as world from '../world.js'
import { albumMark } from '../mounts.js'
import { storePrefix, $, safeGet, remember } from './page.js'
import { partners, me, state } from './session.js'
import { btn, on, retirePanel, openPanel } from './panels.js'
import { releaseKeys } from './walking.js'

// Only the names of past companions survive a new game. Never restore stats
// from the old profile cache, even when the same starter is chosen again.
export const discoveries = new Set()
export function loadDiscoveries() {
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

export function syncBook(next) {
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

export function journal(lead) {
  releaseKeys()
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
export const types = {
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
