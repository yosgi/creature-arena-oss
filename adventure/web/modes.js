// 标题页先选模式：单人冒险、同屏双人、好友联机。这里只有纯函数（test_modes.py 用 node 直接测）。
export const CODE = /^[A-Z2-9]{8}$/
export const MODE_NAMES = { solo: '单人', couch: '同屏双人', friends: '好友联机' }
// 同屏时两个座位「确认」的键，和 couch.js 的 KEYS 一致。
export const CONFIRM_KEYS = { 1: 'F', 2: 'K' }

// 这份存档怎么玩。同屏双人不靠记录，只看 2P 座位有没有真的进去过（留了钥匙）：从哪个页面打开过都不会改变它。
// 单人、联机看记录；都没有（旧存档）时为空，表示不知道。read 直接读 localStorage 的原始键名（不带座位前缀）。
export function saveMode(code, read) {
  const mode = read('wild.mode.' + code)
  if (mode === 'solo') return 'solo'
  if (read('couch2.summer.' + code)) return 'couch'
  return mode === 'friends' ? 'friends' : ''
}

// 换页时带上电视模式、旧画面路径这类开关，别的参数不带。
export function pageUrl(page, search, extra = {}) {
  const from = new URLSearchParams(search), out = new URLSearchParams()
  for (const key of ['tv', 'core']) if (from.has(key)) out.set(key, from.get(key))
  for (const [key, value] of Object.entries(extra)) out.set(key, value)
  const query = out.toString() // 不用 out.size：Safari 17 之前没有
  return page + (query ? '?' + query : '')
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
  const how = n => '键盘 ' + CONFIRM_KEYS[n] + ' 或手柄 A'
  if (!joined) return '正在等 ' + other + ' 加入…'
  if (mine) return '等 ' + other + ' 按「准备出发」（' + how(3 - seat) + '）'
  return (theirs ? other + ' 准备好了，就等你。' : '') + '按' + how(seat) + ' 准备'
}
