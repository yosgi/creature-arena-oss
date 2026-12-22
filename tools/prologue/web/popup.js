import { keycap } from './pad.js'
// Modal transitions and screen-sized pages. The game state closes a modal
// immediately; on older WebKit a temporary visual copy supplies the exit.
const reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches
const nativeClose = HTMLDialogElement.prototype.close
const nativeShowModal = HTMLDialogElement.prototype.showModal
const nativeMotion = CSS.supports('overlay', 'auto') && CSS.supports('transition-behavior', 'allow-discrete')

export function exitCopy(dialog) {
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
  const fromRight = document.documentElement.dataset.couch === '2'
  const animation = ghost.animate([
    { transform: 'translateX(0)', opacity: 1 },
    { transform: 'translateX(' + (fromRight ? 105 : -105) + '%)', opacity: 0 },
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
  if (root.querySelector('#wardrobe')) {
    return singles(list(root, '.wardrobeChoices > button'))
  }
  if (root.querySelector('#releaseAsk')) {
    return singles(list(root, '.askMons > *, .askGain > li'))
  }
  if (root.querySelector('#crew')) {
    const lines = list(root, '#wildList > .partyLine')
    const units = lines.map(line => unit([line, line.nextElementSibling?.matches('.monMenu') ? line.nextElementSibling : null]))
    const profile = root.querySelector('#profile:has(.memberDetail)')
    if (profile) units.push([profile])
    return units
  }
  if (root.querySelector('#inventory')) {
    const units = list(root, '#inventory > .itemRow').map(row => unit([row, row.nextElementSibling?.matches('.feedRow') ? row.nextElementSibling : null]))
    const stops = list(root, '#exits > button')
    const heading = root.querySelector('.areaTime')
    if (stops.length) {
      units.push(unit([heading, stops[0]]), ...singles(stops.slice(1)))
    } else if (heading) units.push([heading])
    const rest = list(root, '#camp, #invitation')
    if (rest.length) units.push(rest)
    return units
  }
  if (root.querySelector('#shop')) return singles(list(root, '#shop > .itemRow'))
  if (root.querySelector('#guide')) {
    return singles(list(root, '.paths > button, #discoveries > *, .personCard, .keepsake, .travelNotes > p, .tripPhoto, .medals, #guideBody > p:not(:empty)'))
  }
  if (root.querySelector('#wildList')) return singles(list(root, '#wildList > button'))
  if (root.querySelector('#point')) return singles(list(root, '#point > p, .pointButtons > button'))
  if (root.querySelector('#conversation')) return singles(list(root, '#conversation > p, #conversation > .wares'))
  return []
}

const states = new WeakMap()
let pickerPage = 0
const hidden = (el, yes) => el.toggleAttribute('data-page-hidden', yes)
function show(state) {
  state.pages.forEach((page, n) => page.flat().forEach(el => hidden(el, n !== state.index)))
  state.label.textContent = (state.index + 1) + ' / ' + state.pages.length
  state.bar.hidden = state.pages.length <= 1
  state.root.scrollTop = 0
  state.root.scrollLeft = 0
}
function change(state, dir) {
  if (!state || state.pages.length < 2) return false
  state.manual = true
  state.index = (state.index + dir + state.pages.length) % state.pages.length
  if (state.root.id === 'grid') pickerPage = state.index
  show(state)
  const host = state.root.closest('dialog, .card')
  host.querySelector('.pad-focus[data-page-hidden], [data-page-hidden] .pad-focus')?.classList.remove('pad-focus')
  return true
}
export function turnPopup(root, dir) {
  const state = [root, ...root.querySelectorAll('[data-paged]')].map(el => states.get(el)).find(s => s && s.pages.length > 1)
  return change(state, dir)
}

export function advancePopupPage(root) {
  const state = [root, ...root.querySelectorAll('[data-paged]')].map(el => states.get(el)).find(s => s && s.pages.length > 1)
  return !!state && state.index < state.pages.length - 1 && change(state, 1)
}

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
  bar.setAttribute('aria-label', '内容分页')
  bar.innerHTML = '<button type="button" aria-label="上一页">' + keycap('LT') + ' ‹</button><span aria-live="polite"></span><button type="button" aria-label="下一页">› ' + keycap('RT') + '</button>'
  anchor.after(bar)
  const state = { root, bar, label: bar.querySelector('span'), pages: [], index: root.id === 'grid' ? pickerPage : 0 }
  bar.firstElementChild.onclick = () => change(state, -1)
  bar.lastElementChild.onclick = () => change(state, 1)
  root.dataset.paged = ''
  states.set(root, state)
  return state
}

function paginate(root, units, anchor = root) {
  if (!root.clientHeight) return
  let state = states.get(root)
  if (!state) {
    if (units.length < 2) return
    state = makeState(root, anchor)
  }
  const section = root.id === 'sheetBody' ? (root.querySelector('#inventory,#wardrobe,#crew,#wildList,#guide,#fullMap,#prefs,#shop')?.id || '') : root.className
  if (state.section !== section) { state.section = section; state.pages = []; state.manual = false; state.index = root.id === 'grid' ? pickerPage : 0 }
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
  const profile = root.querySelector('#profile:has(.memberDetail)')
  const visibleProfile = profile ? state.pages.findIndex(p => p.flat().includes(profile)) : -1
  const focusPage = confirmation ? state.index : visibleProfile >= 0 ? visibleProfile : state.pages.findIndex(p => p.flat().some(el => el === focused || el.contains(focused)))
  const keyPage = oldKey ? state.pages.findIndex(p => p.flat().some(el => (el.dataset.key || el.querySelector('[data-key]')?.dataset.key) === oldKey)) : -1
  state.index = focusPage >= 0 ? focusPage : keyPage >= 0 ? keyPage : Math.min(state.index, state.pages.length - 1)
  show(state)
}

function fitMap(root) {
  const frame = root.querySelector('.regionMapFrame')
  if (!frame) return
  const board = frame.querySelector('.regionMap')
  const scale = root.getBoundingClientRect().height / root.offsetHeight || 1
  const top = (frame.getBoundingClientRect().top - root.getBoundingClientRect().top) / scale
  const height = Math.max(100, Math.floor(root.clientHeight - top - 12))
  frame.style.height = height + 'px'
  const rows = Number(board.style.getPropertyValue('--map-rows'))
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
    splitOverflowText(body, '#point:not(.storyDialogue) > p, #conversation:not(.storyDialogue):not(:has(#shop)) > p')
    paginate(body, fieldUnits(body))
    fitMap(body)
  }
  for (const root of document.querySelectorAll('dialog[open] .book-list, .center.card #grid, .battle-result .gainList')) {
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
  if (records.some(r => (r.type === 'attributes' ? r.attributeName === 'open' || r.attributeName === 'data-half' || r.attributeName === 'data-pad-hint' || (r.target.id === 'prefLeaveAsk') : [...r.addedNodes, ...r.removedNodes].some(node => node.nodeType === 1 && !node.matches('.popup-pages, .popup-exit')) && !!r.target.closest?.('dialog, .center.card')))) schedule()
})
observer.observe(document.body, { subtree: true, childList: true, attributes: true, attributeFilter: ['open', 'hidden', 'data-half', 'data-pad-hint'] })
addEventListener('resize', schedule)
schedule()
