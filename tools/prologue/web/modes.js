// 标题页先选模式：单人冒险、同屏双人、好友联机。这里只有纯函数（test_modes.py 用 node 直接测）。
export const CODE = /^[A-Z2-9]{8}$/
export const MODE_NAMES = { solo: '单人', couch: '同屏双人', friends: '好友联机' }
// 同屏时两个座位「确认」的键，和 couch.js 的 KEYS 一致。
export const CONFIRM_KEYS = { 1: 'F', 2: 'K' }

// 这份存档上次是怎么玩的。旧存档没有记录：2P 座位留过钥匙的一定是同屏双人，其余为空（不知道）。
// read 直接读 localStorage 的原始键名（不带座位前缀）。
export function saveMode(code, read) {
  const mode = read('wild.mode.' + code)
  if (Object.hasOwn(MODE_NAMES, mode || '')) return mode
  return read('couch2.summer.' + code) ? 'couch' : ''
}

// 标题页能继续的存档。同屏双人页只列双人能玩的：单人存档的第二个位置是 AI 同伴，联机存档的在好友手里，2P 都进不去。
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

// 同屏准备页的一句话：告诉这个座位的人现在该做什么、按哪个键。
export function couchReadyLine(seat, mine, theirs, joined) {
  const other = 3 - seat + 'P'
  if (!joined) return '正在等 ' + other + ' 加入…'
  if (mine) return '等 ' + other + ' 按「准备出发」（键盘 ' + CONFIRM_KEYS[3 - seat] + ' 或手柄 A）'
  return (theirs ? other + ' 准备好了，就等你。' : '') + '按键盘 ' + CONFIRM_KEYS[seat] + ' 或手柄 A 准备'
}
