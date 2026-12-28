import { tr } from './i18n.js'
import { keycap } from './pad.js'
// Modal transitions and screen-sized pages. The game state closes a modal
// immediately; on older WebKit a temporary visual copy supplies the exit.
const reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches
const nativeClose = HTMLDialogElement.prototype.close
const nativeShowModal = HTMLDialogElement.prototype.showModal
const nativeMotion = CSS.supports('overlay', 'auto') && CSS.supports('transition-behavior', 'allow-discrete')

export function exitCopy(dialog, still = false) {
  if (reduced() || (dialog instanceof HTMLDialogElement && !dialog.open)) return
  const rect = dialog.getBoundingClientRect()
  if (!rect.width || !rect.height) return
  const copy = dialog.cloneNode(true)
  const originals = [dialog, ...dialog.querySelectorAll('*')]
  const copies = [copy, ...copy.querySelectorAll('*')]
  originals.forEach((original, i) => {
    const target = copies[i]
    if (i && original.closest('[hidden], [data-page-hidden]')) { target.remove(); return }
    const computed = getComputedStyle(original)
    for (let n = 0; n < computed.length; n++) {
      const key = computed[n]
      target.style.setProperty(key, computed.getPropertyValue(key))
    }
    target.removeAttribute('id')
    if (original instanceof HTMLCanvasElement) target.getContext('2d').drawImage(original, 0, 0)
    if (original instanceof HTMLInputElement) target.value = original.value
  })
  const ghost = document.createElement('div')
  ghost.className = 'popup-exit'
  ghost.inert = true
  ghost.setAttribute('aria-hidden', 'true')
  Object.assign(ghost.style, {
    left: rect.left + 'px', top: rect.top + 'px',
    width: rect.width + 'px', height: rect.height + 'px',
  })
  copy.removeAttribute('open')
  const scaleX = rect.width / dialog.offsetWidth
  const scaleY = rect.height / dialog.offsetHeight
  Object.assign(copy.style, {
    position: 'absolute', inset: 'auto', left: '0', top: '0', margin: '0',
    width: dialog.offsetWidth + 'px', height: dialog.offsetHeight + 'px',
    minWidth: '0', minHeight: '0', maxWidth: 'none', maxHeight: 'none',
    boxSizing: 'border-box', display: 'block', zoom: '1',
    transformOrigin: 'top left', transform: 'scale(' + scaleX + ',' + scaleY + ')',
    translate: 'none', scale: 'none', opacity: '1', animation: 'none', transition: 'none',
  })
  copy.style.display = getComputedStyle(dialog).display
  // A div is used because a closed dialog is hidden by user-agent styling.
  const face = document.createElement('div')
  face.style.cssText = copy.style.cssText
  while (copy.firstChild) face.append(copy.firstChild)
  ghost.append(face)
  document.body.append(ghost)
  const fromRight = document.documentElement.dataset.side === 'right'
  // still: a card in the middle of the picture fades where it is; pushed to the side it seems to jump.
  const animation = ghost.animate([
    { transform: 'translateX(0)', opacity: 1 },
    { transform: still ? 'scale(.98)' : 'translateX(' + (fromRight ? 105 : -105) + '%)', opacity: 0 },
  ], { duration: 240, easing: 'cubic-bezier(.4,0,.75,.35)', fill: 'forwards' })
  animation.finished.then(() => ghost.remove(), () => ghost.remove())
}

if (!nativeMotion) {
  HTMLDialogElement.prototype.close = function (...args) {
    exitCopy(this)
    return nativeClose.apply(this, args)
  }
  HTMLDialogElement.prototype.showModal = function (...args) {
    const result = nativeShowModal.apply(this, args)
    if (!this.dataset.popupCancel) {
      this.dataset.popupCancel = '1'
      this.addEventListener('cancel', event => {
        if (!event.defaultPrevented) {
          event.preventDefault()
          this.close()
        }
      })
    }
    return result
  }
}

// Page units keep related controls together, such as a partner and its action
// menu. Headers, previews and confirmation buttons stay available on each page.
const list = (root, selector) => [...root.querySelectorAll(selector)]
const unit = elements => elements.filter(Boolean)
const singles = elements => elements.map(el => [el])
function fieldUnits(root) {
  if (root.querySelector('.storyDialogue')) return []
  if (root.querySelector('#prefs')) return singles(list(root, '.prefGroup'))
  if (root.id === 'guideBody') {
    // Lists inside the journal break between their entries; the description below the portraits
    // stays on every page.
    const parts = [...root.children].flatMap(el => el.matches('#personInfo') ? [] : el.matches('.peopleGrid, #discoveries, .rideCards, .photoWall, .eggWall, .keepsakes, .travelNotes') ? [...el.children] : [el])
    // A heading goes with what follows it.
    return parts.reduce((units, el, n) => {
      if (n && parts[n - 1].matches('.guideHead')) units.at(-1).push(el)
      else units.push([el])
      return units
    }, [])
  }
  if (root.querySelector('#wardrobe')) {
    return singles(list(root, '.wardrobeChoices > button'))
  }
  if (root.querySelector('#inventory')) {
    const units = singles(list(root, '#inventory > .itemTile, #inventory > .feedRow'))
    // Time, places and rest belong together at the bottom.
    units.push(list(root, '.areaTime, #exits, #camp, #invitation'))
    return units
  }
  if (root.querySelector('#shop')) return singles(list(root, '#shop > .itemRow'))
  if (root.id === 'wildList') {
    // An open menu stays with its creature.
    return list(root, ':scope > .partyLine').map(row => unit([row, row.nextElementSibling?.matches('.monMenu') ? row.nextElementSibling : null]))
  }
  if (root.querySelector('#wildList')) return singles(list(root, '#wildList > button'))
  if (root.querySelector('#conversation')) return singles(list(root, '#conversation > p, #conversation > .wares'))
  return []
}

const states = new WeakMap()
let pickerPage = 0
// The page of the menu last shown. Lists there are rebuilt whenever something changes and return to
// it. enterLast: the next list was reached by turning back and opens at its end.
let menuPlace = { name: '', index: 0 }, enterLast = false
// The newest is in front there, and it grows for ever: it opens at its front from either side.
const NEWEST_FIRST = 'guide memory'
const hidden = (el, yes) => el.toggleAttribute('data-page-hidden', yes)
function show(state) {
  state.pages.forEach((page, n) => page.flat().forEach(el => hidden(el, n !== state.index)))
  state.label.textContent = state.name === NEWEST_FIRST ? tr('第 {n} 页，共 {all} 页 · 新的在前', { n: state.index + 1, all: state.pages.length })
    : (state.index + 1) + ' / ' + state.pages.length
  state.bar.hidden = state.pages.length <= 1
  state.root.scrollTop = 0
  state.root.scrollLeft = 0
  if (!state.name) return
  menuPlace = { name: state.name, index: state.index }
  // Between sub-pages LT and RT go on to the next one at either end: each key is shown only where
  // it leads.
  const tabbed = !!state.root.closest('#fieldSheet')?.querySelector('#sheetBody .tripTabs > .gold')
  state.bar.firstElementChild.classList.toggle('spent', tabbed && state.index === 0)
  state.bar.lastElementChild.classList.toggle('spent', tabbed && state.index === state.pages.length - 1)
  dispatchEvent(new CustomEvent('prologue:page', { detail: { index: state.index, count: state.pages.length } }))
}
function change(state, dir, stop) {
  if (!state || state.pages.length < 2) return false
  if (stop && !state.pages[state.index + dir]) return false
  state.manual = true
  state.index = (state.index + dir + state.pages.length) % state.pages.length
  if (state.root.id === 'grid') pickerPage = state.index
  show(state)
  const host = state.root.closest('dialog, .card')
  host.querySelector('.pad-focus[data-page-hidden], [data-page-hidden] .pad-focus')?.classList.remove('pad-focus')
  return true
}
// stop: do not go round from the last page to the first.
export function turnPopup(root, dir, stop = false) {
  const state = [root, ...root.querySelectorAll('[data-paged]')].map(el => states.get(el)).find(s => s && s.pages.length > 1)
  return change(state, dir, stop)
}
export function openAtEnd(yes) { enterLast = yes }

export function revealPopupElement(element) {
  const state = states.get(element.closest('[data-paged]'))
  if (!state || state.manual) return
  const page = state.pages.findIndex(groups => groups.flat().some(el => el === element || el.contains(element)))
  if (page >= 0 && page !== state.index) {
    state.index = page
    show(state)
  }
}

function makeState(root, anchor) {
  const bar = document.createElement('nav')
  bar.className = 'popup-pages'
  bar.setAttribute('aria-label', tr('内容分页'))
  bar.innerHTML = '<button type="button" aria-label="' + tr('上一页') + '">' + keycap('LT') + ' ‹</button><span aria-live="polite"></span><button type="button" aria-label="' + tr('下一页') + '">› ' + keycap('RT') + '</button>'
  anchor.after(bar)
  const state = { root, bar, label: bar.querySelector('span'), pages: [], index: root.id === 'grid' ? pickerPage : 0 }
  bar.firstElementChild.onclick = () => change(state, -1)
  bar.lastElementChild.onclick = () => change(state, 1)
  root.dataset.paged = ''
  states.set(root, state)
  return state
}

// What a list shows: another section starts at its first page.
function sectionOf(root) {
  if (root.id === 'guideBody') return 'guide ' + root.closest('#guide').dataset.tab
  if (root.id === 'wildList') return 'crew ' + (root.closest('.team') ? 'team' : 'box')
  if (root.id !== 'sheetBody') return root.className
  return (root.querySelector('#inventory,#wardrobe,#crew,#wildList,#guide,#fullMap,#prefs,#shop')?.id || '') + ' ' + (root.querySelector('#wardrobe')?.dataset.slot || '')
}

export function paginate(root, units, anchor = root) {
  if (!root.clientHeight) return
  let state = states.get(root)
  if (!state) {
    if (units.length < 2) { enterLast = false; return }
    state = makeState(root, anchor)
  }
  const section = sectionOf(root)
  let last = false
  if (state.section !== section) {
    state.section = section
    state.name = root.closest('#fieldSheet') ? section : ''
    state.pages = []
    state.manual = false
    state.index = root.id === 'grid' ? pickerPage : state.name && menuPlace.name === state.name ? menuPlace.index : 0
    last = enterLast && section !== NEWEST_FIRST
  }
  enterLast = false
  const focused = root.querySelector('.pad-focus') || (root.contains(document.activeElement) ? document.activeElement : null)
  // Preserve the current page on inventory updates; prefer the focused unit.
  const oldFirst = state.pages[state.index]?.[0]?.[0]
  const oldKey = oldFirst?.dataset.key || oldFirst?.querySelector('[data-key]')?.dataset.key
  // Check the whole list without a page strip first. This prevents an almost
  // full screen from gaining a second page purely because of the strip.
  units.flat().forEach(el => hidden(el, false))
  state.bar.hidden = true
  if (root.scrollHeight <= root.clientHeight + 2) {
    state.pages = [units]
    state.index = 0
    show(state)
    return
  }
  state.bar.hidden = false
  state.pages = []
  units.flat().forEach(el => hidden(el, true))
  let page = []
  for (const group of units) {
    group.forEach(el => hidden(el, false))
    if (page.length && root.scrollHeight > root.clientHeight + 2) {
      group.forEach(el => hidden(el, true))
      state.pages.push(page)
      page.flat().forEach(el => hidden(el, true))
      page = []
      group.forEach(el => hidden(el, false))
    }
    page.push(group)
  }
  if (page.length) state.pages.push(page)
  if (!state.pages.length) {
    state.pages = [[]]
    state.index = 0
  }
  const confirmation = root.querySelector('#prefLeaveAsk:not([hidden])')
  if (confirmation) state.index = Math.max(0, state.pages.findIndex(p => p.flat().some(el => el.contains(confirmation))))
  const focusPage = confirmation ? state.index : state.pages.findIndex(p => p.flat().some(el => el === focused || el.contains(focused)))
  const keyPage = oldKey ? state.pages.findIndex(p => p.flat().some(el => (el.dataset.key || el.querySelector('[data-key]')?.dataset.key) === oldKey)) : -1
  state.index = last ? state.pages.length - 1 : focusPage >= 0 ? focusPage : keyPage >= 0 ? keyPage : Math.min(state.index, state.pages.length - 1)
  show(state)
}

// This content no longer needs pages: remove what the last pagination left.
function unpaged(root) {
  const state = states.get(root)
  if (!state) return
  state.bar.hidden = true
  state.pages = []
  state.section = ''
}

function fitMap(root) {
  const frame = root.querySelector('.regionMapFrame')
  if (!frame) return
  const board = frame.querySelector('.regionMap')
  const scale = root.getBoundingClientRect().height / root.offsetHeight || 1
  const local = root.querySelector('#localMap')
  const page = root.querySelector('#fullMap')
  if (local) local.style.maxHeight = local.style.maxWidth = ''
  page?.classList.remove('mapSide')
  const top = (frame.getBoundingClientRect().top - root.getBoundingClientRect().top) / scale
  const rows = Number(board.style.getPropertyValue('--map-rows'))
  // The map of this place gives way until the map of all places below it can be read.
  const least = Math.max(100, rows * 40)
  let room = Math.floor(root.clientHeight - top - 12)
  if (local && local.getBoundingClientRect().top < frame.getBoundingClientRect().top) {
    const now = local.offsetHeight
    // With a large interface both do not fit below each other: side by side the map of this place keeps the
    // whole height and its names stay readable.
    if (room < least && now + room - least < root.clientHeight * .62) {
      const cols = Number(board.style.getPropertyValue('--map-cols'))
      page.classList.add('mapSide')
      local.style.maxWidth = Math.floor(page.clientWidth - Math.max(190, Math.min(cols * 66, page.clientWidth * .5))) + 'px'
      local.style.maxHeight = root.clientHeight - 8 + 'px'
      const below = (frame.getBoundingClientRect().top - root.getBoundingClientRect().top) / scale
      frame.style.height = Math.max(100, root.clientHeight - below - 12) + 'px'
      frame.classList.toggle('map-compact', frame.offsetHeight / rows < 55 || frame.offsetWidth / 150 < cols)
      return
    }
    if (room < least) local.style.maxHeight = Math.max(90, now + room - least) + 'px'
    room += now - local.offsetHeight
  }
  const height = Math.max(100, room)
  frame.style.height = height + 'px'
  frame.classList.toggle('map-compact', height / rows < 55)
}

// Ordinary dialogue is short. If a longer passage exceeds the available
// screen, break it at sentence boundaries before measuring the content pages.
function splitOverflowText(root, selector) {
  if (root.scrollHeight <= root.clientHeight + 2) return
  for (const paragraph of root.querySelectorAll(selector)) {
    if (paragraph.children.length || !paragraph.offsetHeight) continue
    const text = paragraph.textContent
    const chrome = Math.min(root.clientHeight * .55, root.scrollHeight - paragraph.offsetHeight)
    const budget = Math.max(root.clientHeight * .45, root.clientHeight - chrome - 42)
    if (paragraph.offsetHeight <= budget || text.length < 40) continue
    const maxChars = Math.max(20, Math.floor(text.length * budget / paragraph.offsetHeight))
    const chunks = []
    let rest = text
    while (rest.length > maxChars) {
      const head = rest.slice(0, maxChars)
      const boundary = Math.max(head.lastIndexOf('。'), head.lastIndexOf('！'), head.lastIndexOf('？'), head.lastIndexOf('\n')) + 1
      const cut = boundary >= maxChars * .55 ? boundary : maxChars
      chunks.push(rest.slice(0, cut))
      rest = rest.slice(cut)
    }
    chunks.push(rest)
    paragraph.textContent = chunks.shift()
    let previous = paragraph
    for (const chunk of chunks) {
      const next = paragraph.cloneNode(false)
      next.removeAttribute('id')
      next.textContent = chunk
      previous.after(next)
      previous = next
    }
  }
}

let pending = false
function refresh() {
  pending = false
  if (document.getElementById('ui')?.dataset.kind !== 'pick') pickerPage = 0
  const sheet = document.querySelector('#fieldSheet[open]')
  if (sheet) {
    const body = sheet.querySelector('#sheetBody')
    // The window's height in the sheet's own pixels (the interface size scales the sheet).
    const height = innerHeight / (parseFloat(getComputedStyle(sheet).getPropertyValue('--ui')) || 1)
    const room = height <= 720 ? 'low' : height >= 920 ? 'tall' : 'mid'
    // Phones and couch halves with a large interface: side by side becomes one above the other.
    const narrow = sheet.offsetWidth < 480
    sheet.dataset.room = narrow && room === 'tall' ? 'mid' : room
    sheet.toggleAttribute('data-narrow', narrow)
    sheet.toggleAttribute('data-short', !narrow && height <= 560)
    sheet.toggleAttribute('data-flat', height <= 430)
    // Team, box and journal keep their title and tabs and turn the list below them.
    const inner = body.querySelector('#crew:not(.asking) > #wildList, #guide > #guideBody')
    if (inner || body.querySelector('#crew')) unpaged(body)
    splitOverflowText(body, '#conversation:not(.storyDialogue):not(:has(#shop)) > p')
    if (inner) paginate(inner, fieldUnits(inner))
    else if (!body.querySelector('#crew')) paginate(body, fieldUnits(body))
    fitMap(body)
  } else menuPlace = { name: '', index: 0 }
  for (const root of document.querySelectorAll('dialog[open] .book-list, dialog[open] .albumGrid, .center.card #grid, .battle-result .gainList')) {
    paginate(root, singles([...root.children]))
  }
  for (const card of document.querySelectorAll('#ui:not([data-kind=lobby],[data-kind=pick]) > .center.card:not(#loading,.home,.couch-wait), #ui > .dialog.card, #pause:not([hidden]) > .card')) {
    if (card.querySelector('[data-paged]') || (!states.has(card) && card.scrollHeight <= card.clientHeight + 2)) continue
    if (card.matches('.dialog')) splitOverflowText(card, ':scope > p')
    const children = [...card.children].filter(el => !el.matches('h2,h3,.popup-pages,#ok,.badge,.badge-award'))
    paginate(card, singles(children), card.lastElementChild)
  }
  for (const dialog of document.querySelectorAll('dialog[open].lan-menu:not(:has(.book-list))')) {
    const stack = dialog.querySelector('.stack')
    const saves = list(stack, 'button[id^=save]')
    if (saves.length) paginate(stack, singles(saves), stack)
  }
}
function schedule() {
  if (!pending) {
    pending = true
    requestAnimationFrame(refresh)
  }
}
const observer = new MutationObserver(records => {
  if (records.some(r => r.target.id !== 'personInfo' && (r.type === 'attributes' ? r.attributeName === 'open' || r.attributeName === 'data-half' || r.attributeName === 'data-pad-hint' || (r.target.id === 'prefLeaveAsk') : [...r.addedNodes, ...r.removedNodes].some(node => node.nodeType === 1 && !node.matches('.popup-pages, .popup-exit')) && !!r.target.closest?.('dialog, .center.card')))) schedule()
})
observer.observe(document.body, { subtree: true, childList: true, attributes: true, attributeFilter: ['open', 'hidden', 'data-half', 'data-pad-hint'] })
addEventListener('resize', schedule)
schedule()
