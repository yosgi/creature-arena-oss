// Text of the page in the player's language. tr('等待{name}…', { name }) looks the Chinese source up in
// the catalogue; without a translation the source is shown. Texts of the server arrive translated.
// The rules for placeholders are those of server/i18n/lines.py, and docs/translating.md is the
// guide.
//
// The language is fixed while a page is open: module constants may call tr(), and changing the
// language reloads the page, which returns to the room.
export const SOURCE = 'zh'
const KEY = 'prologue.language'
const page = typeof location === 'undefined' ? null : location

function stored() {
  try { return localStorage.getItem(KEY) || '' } catch { return '' }
}
// The browser's language when the game has it, Chinese for all its variants, otherwise English.
export function pickLanguage(saved, wanted, known) {
  if (known.includes(saved)) return saved
  for (const code of wanted) {
    const base = String(code).toLowerCase().split('-')[0]
    if (known.includes(base)) return base
  }
  return known.includes('en') ? 'en' : SOURCE
}
const PLURALS = {
  other: () => 0,
  one: n => (n === 1 ? 0 : 1),
  zero_one: n => (n === 0 || n === 1 ? 0 : 1),
  slavic: n => (n % 10 === 1 && n % 100 !== 11 ? 0 : n % 10 >= 2 && n % 10 <= 4 && !(n % 100 >= 12 && n % 100 <= 14) ? 1 : 2),
}
export function fill(template, values = {}, plural = 'one') {
  return template.replace(/\{(\w+)((?:\|[^{}|]*)*)\}/g, (all, name, forms) => {
    if (!(name in values)) return all
    if (!forms) return String(values[name])
    const words = forms.slice(1).split('|')
    return words[Math.min(PLURALS[plural](Number(values[name]) || 0), words.length - 1)]
  })
}

const getFile = async file => (await fetch(new URL('./i18n/' + file + '.json', import.meta.url))).json()
async function load() {
  const source = { id: SOURCE, html: 'zh-CN', battle: 'zh_CN', plural: 'one', texts: {} }
  if (!page || typeof fetch === 'undefined') return source
  const saved = stored(), wanted = navigator.languages || [navigator.language || '']
  // Chinese needs no catalogue, so nothing is fetched for it.
  if (saved === SOURCE || (!saved && String(wanted[0]).toLowerCase().startsWith(SOURCE))) return source
  try {
    const known = Object.keys(await getFile('languages'))
    const id = pickLanguage(saved, wanted, known)
    return id === SOURCE ? source : { id, ...await getFile(id) }
  } catch {
    return source
  }
}
const current = await load()
export const language = current.id
// Locale of the battle core (scripts/i18n/loc.gd).
export const battleLocale = current.battle
if (typeof document !== 'undefined' && document.documentElement) document.documentElement.lang = current.html

const BREAK = /([\n\u3000]+| · )/
function piece(source, values, context) {
  const found = (context && current.texts[context + '\x04' + source]) || current.texts[source]
  return fill(found || source, values, found ? current.plural : 'one')
}
// A line break, wide space or dot separates texts that are translated on their own, as on the server.
export function tr(source, values, context = '') {
  if (language === SOURCE) return fill(source, values)
  return source.split(BREAK).map((part, at) => (at % 2 || !part ? part : piece(part, values, context))).join('')
}
// Finished sentences one after another. Chinese needs no space between them, other languages do.
export const joined = (...texts) => texts.filter(Boolean).join(language === SOURCE ? '' : ' ')
// Names in one enumeration.
export const listing = names => names.join(tr('、'))
// The file of static facts in this language: './info.json' becomes './info.en.json'.
export const localized = file => (language === SOURCE ? file : file.replace(/\.json$/, '.' + language + '.json'))
// The name a person or thing has in the source language, which identifies it in every language.
export const idOf = (thing, name = thing?.name) => thing?.who ?? name

// {id: its own name} of all languages; empty when the list cannot be loaded.
let names = null
export const languageNames = () => (names ||= getFile('languages').catch(() => { names = null; return {} }))
export function setLanguage(id) {
  if (id === language) return
  try { localStorage.setItem(KEY, id) } catch {}
  // Couch seats are frames of one page and share the language.
  let top = window
  try { if (window.parent !== window && parent.location.origin === location.origin) top = parent } catch {}
  top.location.reload()
}
// Translates the fixed text of an HTML page: data-t for its text, data-t-label for aria-label.
export function translatePage(root = document) {
  if (language === SOURCE) return
  for (const el of root.querySelectorAll('[data-t]')) el.textContent = tr(el.textContent.trim())
  for (const el of root.querySelectorAll('[data-t-label]')) el.setAttribute('aria-label', tr(el.getAttribute('aria-label')))
}
