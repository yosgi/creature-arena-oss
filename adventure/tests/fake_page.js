// A page for tests of the interface without a browser: every id exists, elements keep what is
// written to them, and a click runs their handler. Styles and layout are not there.
import { readFileSync } from 'node:fs'

const none = () => {}
const byId = new Map()
class El {
  constructor(id = '') {
    this.id = id
    this.hidden = false
    this.disabled = false
    this.textContent = ''
    this.innerHTML = ''
    this.dataset = {}
    this.kids = []
    this.attrs = {}
    this.on = {}
    const names = new Set()
    this.classList = { add: (...a) => a.forEach(k => names.add(k)), remove: (...a) => a.forEach(k => names.delete(k)), contains: k => names.has(k),
      toggle: (k, on = !names.has(k)) => { names[on ? 'add' : 'delete'](k); return on } }
    this.style = { setProperty: none, removeProperty: none }
  }
  get childNodes() { return this.kids }
  get children() { return this.kids }
  get firstChild() { return this.kids[0] ??= new El() }
  get lastChild() { return this.kids.at(-1) ?? this.firstChild }
  get lastElementChild() { return this.lastChild }
  get firstElementChild() { return this.firstChild }
  get isConnected() { return true }
  append(...a) { this.kids.push(...a) }
  appendChild(a) { this.kids.push(a); return a }
  replaceChildren(...a) { this.kids = a }
  setAttribute(k, v) { this.attrs[k] = String(v) }
  getAttribute(k) { return this.attrs[k] ?? null }
  removeAttribute(k) { delete this.attrs[k] }
  hasAttribute(k) { return k in this.attrs }
  toggleAttribute(k, on) { if (on) this.attrs[k] = ''; else delete this.attrs[k] }
  addEventListener(k, f) { (this.on[k] ||= []).push(f) }
  removeEventListener(k, f) { this.on[k] = (this.on[k] || []).filter(g => g !== f) }
  click() { this.clicked = (this.clicked || 0) + 1; this.onclick?.({}) }
  getBoundingClientRect() { return { left: 0, top: 0, right: 50, bottom: 50, width: 50, height: 50 } }
  getContext() { return new Proxy({}, { get: (o, k) => k in o ? o[k] : k === 'measureText' ? () => ({ width: 9 }) : k === 'getImageData' ? (x, y, w, h) => ({ data: new Uint8ClampedArray(w * h * 4) }) : /^create/.test(k) ? () => ({ addColorStop: none, data: [] }) : none, set: (o, k, v) => (o[k] = v, true) }) }
  matches() { return false }
  contains(e) { return e === this || this.kids.includes(e) }
  closest() { return null }
  querySelector(q) { return /\[|:/.test(q) ? null : (this.found ||= {})[q] ??= new El() }
  querySelectorAll() { return [] }
  focus() {} blur() {} remove() {} close() { this.open = false } showModal() { this.open = true } scrollIntoView() {} insertBefore(a) { this.kids.push(a) } prepend(a) { this.kids.unshift(a) } insertAdjacentHTML() {}
}
export const el = id => { if (!byId.has(id)) byId.set(id, new El(id)); return byId.get(id) }
export const slots = {} // the buttons of the action area by slot
const listen = {}
let waiting = []
export const frame = () => waiting.splice(0).forEach(f => f(performance.now()))
Object.assign(globalThis, {
  document: Object.assign(new El(), {
    documentElement: Object.assign(new El(), { lang: 'zh' }), body: new El(), head: new El(), hidden: false, activeElement: null, hasFocus: () => true,
    getElementById: el, createElement: () => new El(), createTextNode: s => ({ textContent: s }), createDocumentFragment: () => new El(),
    querySelector: q => { const slot = /data-slot="(\w+)"/.exec(q)?.[1]; return slot ? slots[slot] ?? null : /^#[\w-]+$/.test(q) ? el(q.slice(1)) : null },
  }),
  location: { href: 'http://localhost/', search: '', hash: '', origin: 'http://localhost', protocol: 'http:', host: 'localhost' },
  history: { replaceState: none, state: null }, localStorage: { getItem: () => null, setItem: none, removeItem: none },
  matchMedia: () => ({ matches: false, addEventListener: none, addListener: none }), requestAnimationFrame: f => waiting.push(f), cancelAnimationFrame: none,
  getComputedStyle: () => ({ visibility: 'visible', display: 'block', getPropertyValue: () => '' }),
  addEventListener: (k, f) => { (listen[k] ||= []).push(f) }, removeEventListener: none, dispatchEvent: none,
  innerWidth: 1280, innerHeight: 720, devicePixelRatio: 1, screen: { width: 1280, height: 720 },
  MutationObserver: class { observe() {} disconnect() {} }, ResizeObserver: class { observe() {} disconnect() {} }, IntersectionObserver: class { observe() {} disconnect() {} },
  Image: class extends El {}, Audio: class extends El { play() { return Promise.resolve() } pause() {} }, Node: { ELEMENT_NODE: 1 }, HTMLElement: El, HTMLDialogElement: El, Element: El,
  setInterval: () => 0, CSS: { supports: () => false },
})
globalThis.window = globalThis
window.parent = window.top = window
export const read = path => JSON.parse(readFileSync(path, 'utf8'))
export const press = (key, more = {}) => window.onkeydown({ key, code: '', target: new El(), preventDefault: none, ...more })
export const letGo = key => window.onkeyup({ key, target: new El() })
