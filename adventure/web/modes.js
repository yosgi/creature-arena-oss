// Play modes on the title page: solo, couch, online. Pure functions only, tested by test_modes.py
// in node.
import { tr, joined } from './i18n.js'
export const CODE = /^[A-Z2-9]{8}$/
export const MODE_NAMES = { solo: tr('单人'), couch: tr('同屏双人'), friends: tr('好友联机') }
// The confirm key of each couch seat, matching KEYS in couch.js.
export const CONFIRM_KEYS = { 1: 'F', 2: 'K' }

// How a save is played. Couch saves are recognised by 2P's key, proof that 2P really joined,
// whichever page opened them last; solo and online saves by a stored note. Empty when unknown (old
// saves). read takes raw localStorage keys, without seat prefix.
export function saveMode(code, read) {
  const mode = read('wild.mode.' + code)
  if (mode === 'solo') return 'solo'
  if (read('couch2.summer.' + code)) return 'couch'
  return mode === 'friends' ? 'friends' : ''
}

// Carry switches such as TV mode and the old render path to the next page, and nothing else.
export function pageUrl(page, search, extra = {}) {
  const from = new URLSearchParams(search), out = new URLSearchParams()
  for (const key of ['tv', 'core']) if (from.has(key)) out.set(key, from.get(key))
  for (const [key, value] of Object.entries(extra)) out.set(key, value)
  const query = out.toString() // out.size is missing before Safari 17
  return page + (query ? '?' + query : '')
}

// Saves the title page can continue. The couch page lists only saves two can play: the second place
// of a solo save is an AI, and that of an online save belongs to a friend, so 2P could join
// neither.
export function savesFor(couch, read) {
  const last = read('summer.last') || ''
  const fits = code => CODE.test(code) && (!couch || ['couch', ''].includes(saveMode(code, read)))
  const prior = fits(last) ? last : ''
  const seen = new Set([prior])
  const archive = (read('wild.saves') || '').split(',').filter(code => fits(code) && !seen.has(code) && seen.add(code))
  return { prior, archive }
}

export function saveLabel(code, read) {
  const mode = MODE_NAMES[saveMode(code, read)]
  return (mode ? mode + ' · ' : '') + code
}

// One line in the couch lobby telling this seat what to do now and which key to press.
// onPad: this seat holds a controller, so the keyboard needs no mention.
export function couchReadyLine(seat, mine, theirs, present, onPad = false) {
  const other = 3 - seat + 'P'
  const how = n => onPad && n === seat ? 'A' : tr('键盘 {key} 或手柄 A', { key: CONFIRM_KEYS[n] })
  if (!present) return tr('正在等 {other} 加入…', { other })
  if (mine) return tr('等 {other} 按「准备出发」（{how}）', { other, how: how(3 - seat) })
  return joined(theirs && tr('{other} 准备好了，就等你。', { other }), tr('按{how} 准备', { how: how(seat) }))
}
