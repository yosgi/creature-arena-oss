// Two pages and the host of couch play without a browser, for talks: the real web/field/dialogue.js twice, each
// in a world of its own, and the real shareTalk of web/couch.js between them. Started by test_couch_talk.py with the
// folder of the pages and --experimental-vm-modules. One line in per tick: {now, trips, players, keys, click}; one line
// out: what the pages sent, the rows on screen and the small print.
import vm from 'node:vm'
import { readFileSync } from 'node:fs'
import { createInterface } from 'node:readline'

const web = 'file://' + process.argv[2] + '/'
let clock = 0
// ---- As much of a document as the talks use: a tree, innerHTML and simple selectors ----
const camel = s => s.replace(/-(\w)/g, (_, c) => c.toUpperCase())
class Node {
  constructor(tag = 'div') {
    Object.assign(this, { tagName: tag.toUpperCase(), kids: [], parent: null, attrs: {}, dataset: {}, id: '', hidden: false, own: '', onclick: null, names: new Set(), pinned: false })
    this.style = { setProperty() {}, removeProperty() {} }
    const names = this.names
    this.classList = { add: (...a) => a.forEach(k => names.add(k)), remove: (...a) => a.forEach(k => names.delete(k)), contains: k => names.has(k),
      toggle: (k, on = !names.has(k)) => { names[on ? 'add' : 'delete'](k); return on } }
  }
  get className() { return [...this.names].join(' ') }
  set className(s) { this.names.clear(); s.split(/\s+/).filter(Boolean).forEach(k => this.names.add(k)) }
  get ownerDocument() { return { createElement: tag => new Node(tag) } }
  get isConnected() { return this.pinned || !!this.parent?.isConnected }
  get children() { return this.kids }
  get childNodes() { return this.kids }
  get childElementCount() { return this.kids.length }
  get firstChild() { return this.kids[0] ?? null }
  get lastChild() { return this.kids.at(-1) ?? null }
  get firstElementChild() { return this.firstChild }
  get lastElementChild() { return this.lastChild }
  get textContent() { return this.own + this.kids.map(k => k.textContent).join('') }
  set textContent(s) { this.replaceChildren(); this.own = String(s ?? '') }
  set innerHTML(html) {
    this.textContent = ''
    let at = this
    for (const [, close, tag, rest, text] of html.matchAll(/<(\/?)(\w+)([^>]*)>|([^<]+)/g)) {
      if (text) at.own += text
      else if (close) at = at.parent
      else {
        const el = new Node(tag)
        for (const [, k, v = ''] of rest.matchAll(/([\w-]+)(?:="([^"]*)")?/g)) el.setAttribute(k, v)
        at.append(el)
        if (!/^(br|img|input)$/.test(tag)) at = el
      }
    }
  }
  setAttribute(k, v) {
    if (k === 'class') this.className = v
    else if (k === 'id') this.id = v
    else if (k === 'hidden') this.hidden = true
    else if (k.startsWith('data-')) this.dataset[camel(k.slice(5))] = String(v)
    else this.attrs[k] = String(v)
  }
  getAttribute(k) { return this.attrs[k] ?? null }
  hasAttribute(k) { return k in this.attrs || k.startsWith('data-') && camel(k.slice(5)) in this.dataset }
  removeAttribute(k) { delete this.attrs[k] }
  append(...a) { for (const k of a) if (k instanceof Node) { k.remove(); k.parent = this; this.kids.push(k) } else this.own += k }
  appendChild(k) { this.append(k); return k }
  before(...a) { for (const k of a) { k.remove(); k.parent = this.parent; this.parent.kids.splice(this.parent.kids.indexOf(this), 0, k) } }
  replaceChildren(...a) { for (const k of this.kids) k.parent = null; this.kids = []; this.own = ''; this.append(...a) }
  remove() { if (this.parent) this.parent.kids.splice(this.parent.kids.indexOf(this), 1); this.parent = null }
  contains(e) { for (; e; e = e.parent) if (e === this) return true; return false }
  matches(q) { return q.split(/,(?![^(]*\))/).some(one => fits(this, one.trim())) }
  closest(q) { for (let e = this; e; e = e.parent) if (e.matches(q)) return e; return null }
  querySelectorAll(q) { return this.kids.flatMap(k => [...k.matches(q) ? [k] : [], ...k.querySelectorAll(q)]) }
  querySelector(q) { return this.querySelectorAll(q)[0] ?? null }
  getBoundingClientRect() { return { left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0 } }
  getContext() { return new Proxy({}, { get: (o, k) => k in o ? o[k] : () => ({ width: 9, addColorStop() {} }), set: (o, k, v) => (o[k] = v, true) }) }
  addEventListener(kind, fn) { (this.hears ??= {})[kind] = fn } removeEventListener() {} focus() {} blur() {} animate() {}
  click() { this.onclick?.({}) }
}
function fits(el, q) {
  const steps = q.match(/(?:[^\s(]|\([^)]*\))+/g), last = steps.pop()
  if (!alone(el, last)) return false
  if (!steps.length) return true
  for (let e = el.parent; e; e = e.parent) if (fits(e, steps.join(' '))) return true
  return false
}
function alone(el, q) {
  for (const [, no] of q.matchAll(/:not\(([^)]*)\)/g)) if (el.matches(no)) return false
  return [...q.replace(/:not\([^)]*\)/g, '').matchAll(/([.#]?)([\w-]+)|\[([\w-]+)(?:="?([^"\]]*)"?)?\]/g)].every(([, sign, name, attr, value]) =>
    attr ? attr === 'hidden' ? el.hidden : el.hasAttribute(attr) && (value === undefined || (el.dataset[camel(attr.slice(5))] ?? el.attrs[attr]) === value)
      : sign === '.' ? el.names.has(name) : sign === '#' ? el.id === name : el.tagName === name.toUpperCase())
}

// ---- A page: its own globals and its own copy of every module ----
async function open(parent) {
  const byId = new Map(), frames = [], pinned = el => Object.assign(el, { pinned: true })
  const get = id => { if (!byId.has(id)) byId.set(id, pinned(Object.assign(new Node(), { id }))); return byId.get(id) }
  const none = () => {}
  const document = Object.assign(new Node(), { documentElement: pinned(new Node('html')), body: pinned(new Node('body')), head: new Node(), activeElement: null,
    hasFocus: () => true, getElementById: get, createElement: tag => new Node(tag), createTextNode: s => Object.assign(new Node(), { own: s }), createDocumentFragment: () => new Node() })
  document.querySelector = q => /^#[\w-]+$/.test(q) ? get(q.slice(1)) : null
  document.querySelectorAll = () => []
  const world = { document, console, URL, URLSearchParams, TextEncoder, TextDecoder, setTimeout: none, clearTimeout: none, setInterval: () => 0, clearInterval: none, queueMicrotask,
    performance: { now: () => clock, timeOrigin: 0 }, requestAnimationFrame: f => frames.push(f), cancelAnimationFrame: none,
    addEventListener: none, removeEventListener: none, dispatchEvent: none, matchMedia: () => ({ matches: false, addEventListener: none }), navigator: { language: 'zh', languages: ['zh'], getGamepads: () => [], userAgent: '' },
    location: { href: 'http://localhost/', search: '', hash: '', origin: 'http://localhost', protocol: 'http:', host: 'localhost' }, localStorage: { getItem: () => null, setItem: none, removeItem: none },
    innerWidth: 1280, innerHeight: 720, devicePixelRatio: 1, getComputedStyle: () => ({ getPropertyValue: () => '' }), Image: Node, Audio: Node, Element: Node, HTMLElement: Node,
    ResizeObserver: class { observe() {} disconnect() {} }, MutationObserver: class { observe() {} disconnect() {} }, fetch: async () => ({ ok: false, json: async () => ({}) }) }
  world.window = world.self = world.globalThis = world
  world.parent = world.top = parent || world
  const context = vm.createContext(world), made = new Map()
  const module = url => {
    if (!made.has(url)) made.set(url, new vm.SourceTextModule(readFileSync(new URL(url), 'utf8'), { context, identifier: url,
      initializeImportMeta: meta => { meta.url = url }, importModuleDynamically: name => load(new URL(name, url).href) }))
    return made.get(url)
  }
  const load = async url => {
    const m = module(url)
    if (m.status === 'unlinked') await m.link((name, from) => module(new URL(name, from.identifier).href))
    await m.evaluate()
    return m
  }
  return { world, get, load: async path => (await load(web + path)).namespace, frame: () => frames.splice(0).forEach(f => f(clock)) }
}

const host = await open()
const seats = [], sent = [], lines = createInterface({ input: process.stdin })[Symbol.asyncIterator]()
const fixed = JSON.parse((await lines.next()).value) // first line: the static data of the world
for (const n of [0, 1]) {
  const page = await open(host.world), context = await page.load('field/context.js'), world = await page.load('world.js')
  world.initWorld({ field: fixed.world, partners: [] }, { dressed: () => null, imgs: {}, loadWild: async () => {} })
  Object.assign(page, { context, talk: await page.load('field/dialogue.js') })
  page.world.document.documentElement.dataset.couch = String(n + 1)
  page.get('storyDialogue').hidden = true
  context.bindPage({ send: (...message) => sent.push([n, ...message]), beep() {}, toast() {}, portrait() {} })
  // The names used by web/game/couch_api.js
  const t = page.talk
  page.api = { talk: t.talkInfo, cardWaits: () => false, talkWaits: t.talkWaits, talkTogether: t.talkTogether, talkGo: t.talkGo, talkShown: t.talkShown, talkComing: t.talkComing,
    talkPartner: t.talkPartner, talkPress: t.talkPress, holdChoice: t.holdChoice, holds: () => ({ view: t.holdView(), names: t.holdNames(), hint: both => t.holdHint(t.holdView(), both), own: t.holdsAlone(), stuck: t.pressStuck() }), leaveTalk: () => t.leaveChoices(),
    talkNow: t.talkNow, choosing: t.choosing }
  seats.push(page)
}
// The function itself, from the page of the host, which cannot be loaded without a browser.
const source = readFileSync(new URL(web + 'couch.js'), 'utf8'), from = source.indexOf('let oneTalk = false'), end = source.indexOf('\n}\n', source.indexOf('function shareTalk', from))
const talks = await host.load('talk.js')
const shown = { rows: [], say: '' }
const talkBox = { hide() { shown.rows = [] }, show(a, b) { real.show(a, b); shown.rows = (a.picks || b.picks)?.rows.map(r => r[0]) || [] } }
const real = talks.createTalk(i => seats[0].api.talkPress(i), () => seats.map(s => s.api))
const shareTalk = new Function('talkBox', 'guard', ...['sharedStage', 'waitsForCard', 'goOnFrom', 'friendMove'], source.slice(from, end + 3) + '\nreturn shareTalk')(
  talkBox, f => f(), talks.sharedStage, talks.waitsForCard, talks.goOnFrom, talks.friendMove)

let down = [{}, {}], clicked = null
for await (const line of lines) {
  const s = JSON.parse(line)
  clock = s.now * 1000
  seats.forEach((page, n) => {
    page.context.setState({ players: s.players, scene: { trip: s.trips[n] }, solo: false }, n)
    page.talk.updatePledges(s.trips[n].pledges)
    page.talk.updateStory(s.trips[n].point)
  })
  shareTalk(seats[0].api, seats[1].api, { joined: true, code: 'x', me: 0 }, { joined: true, code: 'x', me: 1 })
  seats.forEach((page, n) => {
    const keys = s.keys[n], fresh = Object.keys(keys).some(k => keys[k] && !down[n][k])
    if (page.talk.choosing()) page.talk.choiceKeys({ ...keys, fresh })
    else if (fresh && keys.a) page.talk.talkNext()?.click()
    page.frame()
  })
  if (s.click != null && clicked == null) host.world.document.body.querySelectorAll('.pick')[s.click].hears.pointerdown({ preventDefault() {} })
  if (s.click == null && clicked != null) host.world.document.body.querySelectorAll('.pick')[clicked]?.hears.pointerleave()
  clicked = s.click
  host.frame()
  const box = host.world.document.body.querySelector('section')
  shown.say = box.hidden ? '' : box.querySelector('.pickFoot small')?.textContent || ''
  down = s.keys
  console.log(JSON.stringify({ sent: sent.splice(0), rows: shown.rows, say: shown.say, open: seats.map(p => p.talk.storyActive()) }))
}
